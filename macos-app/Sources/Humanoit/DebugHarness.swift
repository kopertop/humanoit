#if DEBUG
import AppKit
import WebKit

/// Debug builds only: lets a local script drive and inspect the real menus, window and bridge
/// without Accessibility access. Post the distributed notification "dev.humanoit.debug" with
/// userInfo ["action": String, "arg": String]; the result is written to /tmp/humanoit-debug.json.
@MainActor
final class DebugHarness {
	static let shared = DebugHarness()
	private weak var app: AppDelegate?
	private let output = URL(filePath: "/tmp/humanoit-debug.json")

	func install(_ app: AppDelegate) {
		self.app = app
		DistributedNotificationCenter.default().addObserver(
			forName: Notification.Name("dev.humanoit.debug"), object: nil, queue: .main
		) { note in
			let action = note.userInfo?["action"] as? String ?? ""
			let arg = note.userInfo?["arg"] as? String ?? ""
			MainActor.assumeIsolated {
				Task { await DebugHarness.shared.handle(action, arg) }
			}
		}
	}

	private func handle(_ action: String, _ arg: String) async {
		guard let app else { return }
		var result: [String: Any] = ["action": action]
		switch action {
		case "menu":
			result["menu"] = menuDump(app)
		case "perform":
			result["performed"] = perform(path: arg)
			try? await Task.sleep(for: .milliseconds(1200))
			result["state"] = stateDump(app)
		case "state":
			result["state"] = stateDump(app)
		case "js":
			let value = try? await app.bridge.webView?.evaluateJavaScript(arg)
			result["value"] = value.map { String(describing: $0) } ?? "nil"
		case "drag":
			result["drag"] = dragProbe(app)
		case "doubleClick":
			result["doubleClick"] = await doubleClick(app)
		case "quit":
			NSApp.terminate(nil)
			try? await Task.sleep(for: .milliseconds(1000))
			result["state"] = stateDump(app)
		case "sheet":
			result["ended"] = endSheet(app, arg)
			try? await Task.sleep(for: .milliseconds(500))
			result["state"] = stateDump(app)
		default:
			result["error"] = "unknown action"
		}
		if let data = try? JSONSerialization.data(withJSONObject: result, options: [.prettyPrinted, .sortedKeys]) {
			try? data.write(to: output)
		}
	}

	private func menuDump(_ app: AppDelegate) -> [[String: Any]] {
		(NSApp.mainMenu?.items ?? []).compactMap { top in
			guard let menu = top.submenu else { return nil }
			if menu.delegate === app { app.menuNeedsUpdate(menu) }
			menu.update()
			let items: [[String: Any]] = menu.items.map { item in
				if item.isSeparatorItem { return ["separator": true] }
				var entry: [String: Any] = ["title": item.title, "enabled": item.isEnabled]
				if item.isAlternate { entry["alternate"] = true }
				if item.isHidden { entry["hidden"] = true }
				if !item.keyEquivalent.isEmpty {
					let mask = item.keyEquivalentModifierMask
					entry["key"] = (mask.contains(.control) ? "⌃" : "") + (mask.contains(.option) ? "⌥" : "")
						+ (mask.contains(.shift) ? "⇧" : "") + (mask.contains(.command) ? "⌘" : "") + item.keyEquivalent.uppercased()
				}
				if let submenu = item.submenu {
					if submenu.delegate === app { app.menuNeedsUpdate(submenu) }
					entry["submenu"] = submenu.items.map { $0.isSeparatorItem ? "—" : $0.title }
				}
				return entry
			}
			return ["menu": top.title, "items": items]
		}
	}

	/// Runs "Menu/Item" or "Menu/Submenu/Item" through the same path as a click, if enabled.
	private func perform(path: String) -> String {
		let parts = path.split(separator: "/").map(String.init)
		guard parts.count >= 2, var menu = NSApp.mainMenu?.items.first(where: { $0.title == parts[0] })?.submenu else {
			return "not found"
		}
		for title in parts.dropFirst().dropLast() {
			guard let next = menu.items.first(where: { $0.title == title })?.submenu else { return "not found" }
			if next.delegate === app { app?.menuNeedsUpdate(next) }
			menu = next
		}
		guard let index = menu.items.firstIndex(where: { $0.title == parts.last }) else { return "not found" }
		menu.update()
		guard menu.items[index].isEnabled else { return "disabled" }
		menu.performActionForItem(at: index)
		return "ok"
	}

	private func stateDump(_ app: AppDelegate) -> [String: Any] {
		let state = app.bridge.state
		var dump: [String: Any] = [
			"ready": state.ready, "busy": state.busy, "name": state.name, "file": state.file ?? NSNull(),
			"dirty": state.dirty, "unsaved": state.unsaved, "mesh": state.mesh,
			"recent": NSDocumentController.shared.recentDocumentURLs.map(\.lastPathComponent),
			"windows": NSApp.windows.filter(\.isVisible).map(\.title),
		]
		if let window = app.windowController?.window {
			dump["title"] = window.title
			dump["edited"] = window.isDocumentEdited
			dump["frame"] = NSStringFromRect(window.frame)
			dump["fullScreen"] = window.styleMask.contains(.fullScreen)
			dump["trafficLights"] = [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton].compactMap { kind in
				window.standardWindowButton(kind).map { NSStringFromRect($0.convert($0.bounds, to: nil)) }
			}
			if let sheet = window.attachedSheet {
				let texts = Self.texts(in: sheet.contentView)
				dump["sheet"] = texts
			}
		}
		return dump
	}

	private static func texts(in view: NSView?) -> [String] {
		guard let view else { return [] }
		var found: [String] = []
		if let field = view as? NSTextField, !field.stringValue.isEmpty { found.append(field.stringValue) }
		if let button = view as? NSButton, !button.title.isEmpty { found.append("[" + button.title + "]") }
		return found + view.subviews.flatMap { texts(in: $0) }
	}

	private func dragProbe(_ app: AppDelegate) -> [String: Any] {
		let layout = app.bridge.layout
		guard let region = layout.region?.cgRect else { return ["region": "none"] }
		let y = region.midY
		let draggable = stride(from: region.minX, to: region.maxX, by: 4).filter { layout.isDraggable(CGPoint(x: $0, y: y)) }
		let blocked = layout.blocks.filter { layout.isDraggable(CGPoint(x: $0.cgRect.midX, y: $0.cgRect.midY)) }.count
		return ["region": NSStringFromRect(region), "controls": layout.blocks.count,
				"draggableSamples": draggable.count, "firstDraggableX": draggable.first ?? -1,
				"controlCentersDraggable": blocked]
	}

	/// Sends a real double-click NSEvent to the web view on an empty part of the project bar.
	private func doubleClick(_ app: AppDelegate) async -> [String: Any] {
		guard let window = app.windowController?.window, let webView = app.bridge.webView as? HumanoitWebView,
			  let region = app.bridge.layout.region?.cgRect else { return ["error": "not ready"] }
		let layout = app.bridge.layout
		guard let x = stride(from: region.minX, to: region.maxX, by: 4).first(where: {
			layout.isDraggable(CGPoint(x: $0, y: region.midY))
		}) else { return ["error": "no draggable point"] }
		let local = webView.isFlipped ? CGPoint(x: x, y: region.midY) : CGPoint(x: x, y: webView.bounds.height - region.midY)
		let point = webView.convert(local, to: nil)
		let before = window.frame
		guard let event = NSEvent.mouseEvent(with: .leftMouseDown, location: point, modifierFlags: [],
											 timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
											 context: nil, eventNumber: 0, clickCount: 2, pressure: 1) else { return ["error": "event"] }
		webView.mouseDown(with: event)
		try? await Task.sleep(for: .milliseconds(900))
		let after = window.frame
		return ["setting": UserDefaults.standard.string(forKey: "AppleActionOnDoubleClick") ?? "default (Zoom)",
				"before": NSStringFromRect(before), "after": NSStringFromRect(after),
				"miniaturized": window.isMiniaturized, "zoomed": window.isZoomed]
	}

	private func endSheet(_ app: AppDelegate, _ choice: String) -> String {
		guard let window = app.windowController?.window, let sheet = window.attachedSheet else { return "no sheet" }
		let code: NSApplication.ModalResponse = switch choice {
		case "save": .alertFirstButtonReturn
		case "discard": .alertThirdButtonReturn
		default: .alertSecondButtonReturn
		}
		window.endSheet(sheet, returnCode: code)
		return choice
	}
}
#endif
