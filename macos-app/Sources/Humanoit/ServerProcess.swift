import AppKit
import Foundation
import Observation

/// Parses the server's readiness line: READY <port>.
enum ReadyLine {
	static func port(from line: String) -> Int? {
		let parts = line.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: " ")
		guard parts.count == 2, parts[0] == "READY", let port = Int(parts[1]), (1...65535).contains(port) else {
			return nil
		}
		return port
	}
}

enum ServerState: Equatable {
	case starting
	case ready(port: Int)
	case failed(String)
}

/// Owns the bundled Node helper that runs server/app-server.mjs.
@MainActor
@Observable
final class ServerProcess {
	static let logURL = FileManager.default.homeDirectoryForCurrentUser
		.appending(path: "Library/Logs/Humanoit/App.log")

	/// Must match PREFERRED_PORT in server/app-server.mjs. Web storage is keyed by this origin.
	static let preferredPort = 5874

	private(set) var state: ServerState = .starting
	let secret = LaunchSecret()
	@ObservationIgnored var onReady: ((Int) -> Void)?
	@ObservationIgnored var onExit: (() -> Void)?
	@ObservationIgnored private var process: Process?
	@ObservationIgnored private var input: Pipe?
	@ObservationIgnored private var stopping = false

	func start() {
		guard process == nil else { return }
		stopping = false
		state = .starting
		let contents = Bundle.main.bundleURL.appending(path: "Contents")
		let resources = contents.appending(path: "Resources")
		let task = Process()
		task.executableURL = contents.appending(path: "Helpers/node")
		task.arguments = [resources.appending(path: "server/app-server.mjs").path]
		task.currentDirectoryURL = resources.appending(path: "repo")
		task.environment = Self.environment()
		let input = Pipe()
		let output = Pipe()
		task.standardInput = input
		task.standardOutput = output
		task.standardError = (try? Self.openLog()) ?? FileHandle.nullDevice
		task.terminationHandler = { [weak self] finished in
			let status = finished.terminationStatus
			Task { @MainActor in self?.exited(status: status) }
		}
		do {
			try task.run()
			try input.fileHandleForWriting.write(contentsOf: Data((secret.value + "\n").utf8))
		} catch {
			state = .failed("Could not start the editor server: \(error.localizedDescription)")
			return
		}
		process = task
		self.input = input
		Task { [weak self] in
			// Keep draining stdout after READY so a chatty service never blocks on a full pipe.
			do {
				for try await line in output.fileHandleForReading.bytes.lines {
					guard let self else { return }
					if case .starting = self.state, let port = ReadyLine.port(from: line) {
						self.state = .ready(port: port)
						self.onReady?(port)
					}
				}
			} catch {
				// A read error means the process is gone; terminationHandler reports it.
			}
		}
	}

	/// Lets the page fetch one file opened from Finder. Returns the one-time token, or nil if the server isn't running.
	func registerFile(_ url: URL) -> String? {
		guard let input, process?.isRunning == true else { return nil }
		let token = LaunchSecret.hex(byteCount: 16)
		let path = Data(url.path.utf8).base64EncodedString()
			.replacingOccurrences(of: "+", with: "-")
			.replacingOccurrences(of: "/", with: "_")
			.replacingOccurrences(of: "=", with: "")
		do {
			try input.fileHandleForWriting.write(contentsOf: Data("OPEN \(token) \(path)\n".utf8))
		} catch {
			return nil
		}
		return token
	}

	/// SIGTERM, then SIGKILL if the server is still running after the grace period.
	func stop(grace: TimeInterval = 3) {
		guard let task = process, task.isRunning else { return }
		stopping = true
		task.terminate()
		let deadline = Date().addingTimeInterval(grace)
		while task.isRunning && Date() < deadline {
			RunLoop.current.run(until: Date().addingTimeInterval(0.05))
		}
		if task.isRunning { kill(task.processIdentifier, SIGKILL) }
	}

	private func exited(status: Int32) {
		process = nil
		input = nil
		onExit?()
		if stopping { return }
		state = .failed("The editor server stopped unexpectedly (exit \(status)).")
	}

	private static func environment() -> [String: String] {
		var env = ProcessInfo.processInfo.environment
		let home = FileManager.default.homeDirectoryForCurrentUser.path
		// Finder-launched apps get a minimal PATH; services look for uv, git and gcloud here.
		env["PATH"] = "\(home)/.local/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
		env["NODE_OPTIONS"] = nil
		env["NODE_PATH"] = nil
		env["PYTHONDONTWRITEBYTECODE"] = "1"
		return env
	}

	private static func openLog() throws -> FileHandle {
		try FileManager.default.createDirectory(
			at: logURL.deletingLastPathComponent(), withIntermediateDirectories: true)
		let fd = open(logURL.path, O_CREAT | O_APPEND | O_WRONLY | O_NOFOLLOW | O_CLOEXEC, 0o600)
		guard fd >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
		let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
		try handle.write(contentsOf: Data("\n[\(Date())] Humanoit\n".utf8))
		return handle
	}
}
