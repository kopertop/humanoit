import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuItemValidation, NSMenuDelegate {
	static let projectsFolder = FileManager.default.homeDirectoryForCurrentUser.appending(path: "Humanoit/Projects")
	private static let backgroundKey = "EditorBackground"

	let server = ServerProcess()
	let bridge = NativeBridge()
	private(set) var windowController: MainWindowController?
	private var pendingOpens: [URL] = []
	private var quitConfirmed = false
	private var confirmingQuit = false
	private var isTesting: Bool { ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil }

	func applicationWillFinishLaunching(_ notification: Notification) {
		NSApp.mainMenu = MainMenu.build(delegate: self)
	}

	func applicationDidFinishLaunching(_ notification: Notification) {
		guard !isTesting else { return }
		let controller = MainWindowController(server: server, bridge: bridge, background: Self.storedBackground)
		windowController = controller
		bridge.onStateChange = { [weak self] previous, state in self?.editorChanged(from: previous, to: state) }
		bridge.onReady = { color in
			// Every page load (including in-page navigation) needs the traffic-light inset again.
			controller.layoutTrafficLights(resendInset: true)
			guard let color else { return }
			UserDefaults.standard.set(color.hexString, forKey: Self.backgroundKey)
			controller.window?.backgroundColor = color
		}
		server.onReady = { [weak self] port in self?.warnIfPortChanged(port) }
		server.onExit = { [weak self] in self?.bridge.reset() }
		controller.showWindow(nil)
		server.start()
		#if DEBUG
		DebugHarness.shared.install(self)
		#endif
	}

	func applicationWillTerminate(_ notification: Notification) {
		server.stop()
	}

	func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool { true }

	func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

	// MARK: Quitting with unsaved changes

	func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
		if quitConfirmed || !bridge.state.ready || bridge.state.unsaved.isEmpty { return .terminateNow }
		// Not .terminateLater: while AppKit waits for that reply it spins a modal run loop that
		// starves main-actor tasks, so the prompt would never appear. Ask, then quit again.
		if !confirmingQuit {
			confirmingQuit = true
			Task { @MainActor in
				let proceed = await confirmQuit()
				confirmingQuit = false
				if proceed {
					quitConfirmed = true
					NSApp.terminate(nil)
				}
			}
		}
		return .terminateCancel
	}

	private func confirmQuit() async -> Bool {
		let state = bridge.state
		let alert = NSAlert()
		if state.unsaved.count == 1 {
			alert.messageText = "Do you want to save the changes made to “\(state.unsaved[0])”?"
			alert.informativeText = "Your changes will be lost if you don’t save them."
			alert.addButton(withTitle: "Save")
			alert.addButton(withTitle: "Cancel")
			let discard = alert.addButton(withTitle: "Don’t Save")
			discard.keyEquivalent = "d"
			discard.keyEquivalentModifierMask = .command
			switch await present(alert) {
			case .alertFirstButtonReturn: return await bridge.run(state.dirty ? "save" : "reviewUnsaved")
			case .alertThirdButtonReturn: return true
			default: return false
			}
		}
		alert.messageText = "You have \(state.unsaved.count) Humanoit projects with unsaved changes. Do you want to review these changes before quitting?"
		alert.informativeText = "If you don’t review your projects, all your changes will be lost."
		alert.addButton(withTitle: "Review Changes…")
		alert.addButton(withTitle: "Cancel")
		alert.addButton(withTitle: "Discard Changes")
		switch await present(alert) {
		case .alertFirstButtonReturn: return await bridge.run("reviewUnsaved")
		case .alertThirdButtonReturn: return true
		default: return false
		}
	}

	private func present(_ alert: NSAlert) async -> NSApplication.ModalResponse {
		if let window = windowController?.window, window.isVisible {
			return await alert.beginSheetModal(for: window)
		}
		return alert.runModal()
	}

	// MARK: Editor state

	private func editorChanged(from previous: EditorState, to state: EditorState) {
		windowController?.apply(state, projectsFolder: Self.projectsFolder)
		if let file = state.file, file != previous.file {
			NSDocumentController.shared.noteNewRecentDocumentURL(Self.projectsFolder.appending(path: file))
		}
		if state.ready && !previous.ready {
			windowController?.layoutTrafficLights(resendInset: true)
		}
		// Files opened while the editor was loading or showing a dialog run once it is free.
		if state.ready && !state.busy && (!previous.ready || previous.busy) && !pendingOpens.isEmpty {
			let opens = pendingOpens
			pendingOpens.removeAll()
			opens.forEach(open)
		}
	}

	// MARK: Opening files (Finder, Dock, Open Recent)

	func application(_ application: NSApplication, open urls: [URL]) {
		urls.forEach(open)
	}

	private func open(_ url: URL) {
		guard bridge.state.ready, !bridge.state.busy else {
			pendingOpens.append(url)
			return
		}
		NSDocumentController.shared.noteNewRecentDocumentURL(url)
		switch OpenTarget.classify(url, projectsFolder: Self.projectsFolder) {
		case .project(let file):
			Task { if await !bridge.run("openRecent", file) { requeueIfBusy(url) } }
		case .external(let file):
			guard let token = server.registerFile(file) else { return }
			Task { if await !bridge.run("openExternal", ["token": token, "name": file.lastPathComponent]) { requeueIfBusy(url) } }
		}
		windowController?.window?.makeKeyAndOrderFront(nil)
	}

	/// The editor refuses file commands while busy; try again when it is free instead of dropping the file.
	private func requeueIfBusy(_ url: URL) {
		if bridge.state.busy { pendingOpens.append(url) }
	}

	/// Web storage is per origin. On another port, earlier presets, settings and recents are hidden.
	private func warnIfPortChanged(_ port: Int) {
		guard port != ServerProcess.preferredPort, let window = windowController?.window else { return }
		let alert = NSAlert()
		alert.alertStyle = .warning
		alert.messageText = "Another app is using port \(ServerProcess.preferredPort)"
		alert.informativeText = "Humanoit started on port \(port) instead, so presets saved in the app, settings and recent "
			+ "projects from earlier sessions are hidden this time. Projects in ~/Humanoit/Projects are unaffected. "
			+ "Quit the other app and restart Humanoit to see them again."
		alert.beginSheetModal(for: window)
	}

	func menuNeedsUpdate(_ menu: NSMenu) {
		menu.removeAllItems()
		let urls = NSDocumentController.shared.recentDocumentURLs.filter { FileManager.default.fileExists(atPath: $0.path) }
		for url in urls {
			let item = NSMenuItem(title: url.deletingPathExtension().lastPathComponent,
								  action: #selector(openRecentDocument(_:)), keyEquivalent: "")
			item.target = self
			item.representedObject = url
			item.image = NSWorkspace.shared.icon(forFile: url.path)
			item.image?.size = NSSize(width: 16, height: 16)
			item.toolTip = url.path
			menu.addItem(item)
		}
		if !urls.isEmpty { menu.addItem(.separator()) }
		let clear = NSMenuItem(title: "Clear Menu", action: #selector(clearRecentDocuments(_:)), keyEquivalent: "")
		clear.target = self
		menu.addItem(clear)
	}

	@objc func openRecentDocument(_ sender: NSMenuItem) {
		if let url = sender.representedObject as? URL { open(url) }
	}

	@objc func clearRecentDocuments(_ sender: Any?) {
		NSDocumentController.shared.clearRecentDocuments(sender)
	}

	// MARK: Menu actions

	@objc func performCommand(_ sender: NSMenuItem) {
		guard let name = sender.representedObject as? String, let command = EditorCommand(rawValue: name) else { return }
		// ⌘W closes a secondary window (such as the hair solver) before the project.
		if command == .closeProject, let key = NSApp.keyWindow, key !== windowController?.window {
			key.performClose(nil)
			return
		}
		Task { await bridge.run(command.rawValue) }
	}

	@objc func showAbout(_ sender: Any?) {
		let credits = NSAttributedString(
			string: "A 3D character editor. Licenses and credits are in Help → Licenses and Credits.",
			attributes: [.font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize),
						 .foregroundColor: NSColor.secondaryLabelColor])
		NSApp.orderFrontStandardAboutPanel(options: [.credits: credits])
	}

	@objc func showLog(_ sender: Any?) {
		NSWorkspace.shared.open(ServerProcess.logURL)
	}

	@objc func showProjectsFolder(_ sender: Any?) {
		try? FileManager.default.createDirectory(at: Self.projectsFolder, withIntermediateDirectories: true)
		NSWorkspace.shared.open(Self.projectsFolder)
	}

	@objc func reloadEditor(_ sender: Any?) {
		bridge.reset()
		NotificationCenter.default.post(name: .humanoitReload, object: nil)
	}

	func validateMenuItem(_ item: NSMenuItem) -> Bool {
		guard item.action == #selector(performCommand(_:)) else { return true }
		guard let name = item.representedObject as? String, let command = EditorCommand(rawValue: name) else { return false }
		if command == .closeProject, let key = NSApp.keyWindow, key !== windowController?.window { return true }
		return command.isEnabled(in: bridge.state)
	}

	private static var storedBackground: NSColor {
		UserDefaults.standard.string(forKey: backgroundKey).flatMap(NSColor.init(hex:))
			?? NSColor(srgbRed: 0.11, green: 0.106, blue: 0.102, alpha: 1)
	}
}

extension NSColor {
	convenience init?(hex: String) {
		guard hex.count == 7, hex.hasPrefix("#"), let value = Int(hex.dropFirst(), radix: 16) else { return nil }
		self.init(srgbRed: CGFloat((value >> 16) & 0xff) / 255, green: CGFloat((value >> 8) & 0xff) / 255,
				  blue: CGFloat(value & 0xff) / 255, alpha: 1)
	}

	var hexString: String {
		let color = usingColorSpace(.sRGB) ?? self
		return String(format: "#%02x%02x%02x", Int(color.redComponent * 255), Int(color.greenComponent * 255),
					  Int(color.blueComponent * 255))
	}
}
