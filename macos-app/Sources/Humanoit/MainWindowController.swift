import AppKit
import SwiftUI

/// The editor window: a full-height content area with the traffic lights inset into
/// the editor's own project bar, like a unified title bar.
@MainActor
final class MainWindowController: NSWindowController, NSWindowDelegate {
	/// Height of the editor's project bar (--head in src/app/editor.css).
	static let headerHeight: CGFloat = 46
	private let bridge: NativeBridge

	init(server: ServerProcess, bridge: NativeBridge, background: NSColor) {
		self.bridge = bridge
		let window = NSWindow(
			contentRect: NSRect(x: 0, y: 0, width: 1440, height: 900),
			styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
			backing: .buffered, defer: false)
		window.title = "Humanoit"
		window.titleVisibility = .hidden
		window.titlebarAppearsTransparent = true
		window.backgroundColor = background
		window.minSize = NSSize(width: 1100, height: 700)
		window.tabbingMode = .disallowed
		window.isReleasedWhenClosed = false
		let root = ContentView(background: Color(nsColor: background))
			.environment(server)
			.environment(bridge)
			.ignoresSafeArea()
		window.contentView = NSHostingView(rootView: root)
		super.init(window: window)
		window.delegate = self
		window.setFrameAutosaveName("HumanoitMain")
		if !window.setFrameUsingName("HumanoitMain") { window.center() }
	}

	@available(*, unavailable)
	required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

	override func showWindow(_ sender: Any?) {
		super.showWindow(sender)
		layoutTrafficLights()
	}

	/// Window title, unsaved-changes dot and represented file follow the editor.
	func apply(_ state: EditorState, projectsFolder: URL) {
		guard let window else { return }
		window.title = state.name.isEmpty ? "Humanoit" : state.name
		window.isDocumentEdited = !state.unsaved.isEmpty
		window.representedURL = state.file.map { projectsFolder.appending(path: $0) }
	}

	/// Centers the traffic lights in the project bar and tells the page how much room they need.
	func layoutTrafficLights() {
		guard let window else { return }
		if window.styleMask.contains(.fullScreen) {
			bridge.setInset(0)
			return
		}
		let kinds: [NSWindow.ButtonType] = [.closeButton, .miniaturizeButton, .zoomButton]
		let buttons = kinds.compactMap { window.standardWindowButton($0) }
		guard let first = buttons.first, let container = first.superview?.superview else { return }
		let height = Self.headerHeight
		var frame = container.frame
		frame.size.height = height
		frame.origin.y = window.frame.height - height
		container.frame = frame
		for button in buttons {
			button.setFrameOrigin(NSPoint(x: button.frame.minX, y: ((height - button.frame.height) / 2).rounded()))
		}
		bridge.setInset((buttons.last?.frame.maxX ?? 70) + 14)
	}

	func windowDidResize(_ notification: Notification) { layoutTrafficLights() }
	func windowDidBecomeKey(_ notification: Notification) { layoutTrafficLights() }
	func windowDidExitFullScreen(_ notification: Notification) { layoutTrafficLights() }
	func windowWillEnterFullScreen(_ notification: Notification) { bridge.setInset(0) }

	/// Closing the editor window quits through the app's unsaved-changes check.
	func windowShouldClose(_ sender: NSWindow) -> Bool {
		NSApp.terminate(nil)
		return false
	}
}
