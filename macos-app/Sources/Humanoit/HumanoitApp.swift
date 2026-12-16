import AppKit
import SwiftUI

@main
struct HumanoitApp: App {
	@NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

	var body: some Scene {
		Window("Humanoit", id: "editor") {
			ContentView()
				.environment(delegate.server)
				.frame(minWidth: 1100, minHeight: 700)
		}
		.commands {
			CommandGroup(after: .toolbar) {
				Button("Reload Editor") {
					NotificationCenter.default.post(name: .humanoitReload, object: nil)
				}
				.keyboardShortcut("r")
			}
			CommandGroup(replacing: .help) {
				Button("Show Log") { NSWorkspace.shared.open(ServerProcess.logURL) }
				Button("Open Projects Folder") { AppDelegate.openProjects() }
			}
		}
	}
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
	let server = ServerProcess()

	func applicationDidFinishLaunching(_ notification: Notification) {
		// Hosted unit tests launch the app; don't start the editor server under XCTest.
		guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return }
		server.start()
	}

	func applicationWillTerminate(_ notification: Notification) {
		server.stop()
	}

	func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
		true
	}

	static func openProjects() {
		let folder = FileManager.default.homeDirectoryForCurrentUser.appending(path: "Humanoit/Projects")
		try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
		NSWorkspace.shared.open(folder)
	}
}
