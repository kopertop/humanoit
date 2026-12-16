import AppKit
import WebKit

/// WKWebView with title-bar behaviour: the project bar's empty space drags the window,
/// and WebKit's browser-only context menu items are removed.
final class HumanoitWebView: WKWebView {
	var dragLayout: () -> DragLayout = { DragLayout() }
	/// Starts the window drag; replaceable so debug builds can observe it.
	var startDrag: (NSWindow, NSEvent) -> Void = { window, event in window.performDrag(with: event) }

	override func mouseDown(with event: NSEvent) {
		let local = convert(event.locationInWindow, from: nil)
		let point = isFlipped ? local : CGPoint(x: local.x, y: bounds.height - local.y)
		if let window, dragLayout().isDraggable(point) {
			if event.clickCount == 2 {
				Self.titleBarDoubleClick(window)
			} else {
				startDrag(window, event)
			}
			return
		}
		super.mouseDown(with: event)
	}

	override func willOpenMenu(_ menu: NSMenu, with event: NSEvent) {
		super.willOpenMenu(menu, with: event)
		ContextMenuFilter.clean(menu)
	}

	/// Follows System Settings → Desktop & Dock → "Double-click a window's title bar to".
	static func titleBarDoubleClick(_ window: NSWindow) {
		switch UserDefaults.standard.string(forKey: "AppleActionOnDoubleClick") {
		case "Minimize": window.miniaturize(nil)
		case "None": break
		default: window.zoom(nil)
		}
	}
}

/// Removes browser navigation items (Reload, Back, open/download link…) from WebKit context menus.
enum ContextMenuFilter {
	static var hidden: Set<String> {
		var items: Set<String> = [
			"WKMenuItemIdentifierReload", "WKMenuItemIdentifierGoBack", "WKMenuItemIdentifierGoForward",
			"WKMenuItemIdentifierOpenLinkInNewWindow", "WKMenuItemIdentifierDownloadLinkedFile",
			"WKMenuItemIdentifierOpenImageInNewWindow", "WKMenuItemIdentifierDownloadImage",
			"WKMenuItemIdentifierOpenMediaInNewWindow", "WKMenuItemIdentifierDownloadMedia",
			"WKMenuItemIdentifierOpenFrameInNewWindow",
		]
		#if !DEBUG
		items.insert("WKMenuItemIdentifierInspectElement")
		#endif
		return items
	}

	static func clean(_ menu: NSMenu) {
		let hidden = hidden
		for item in menu.items where hidden.contains(item.identifier?.rawValue ?? "") {
			menu.removeItem(item)
		}
		// Drop leading, trailing and repeated separators left behind.
		var previousWasSeparator = true
		for item in menu.items {
			if item.isSeparatorItem && previousWasSeparator { menu.removeItem(item) } else { previousWasSeparator = item.isSeparatorItem }
		}
		if menu.items.last?.isSeparatorItem == true { menu.removeItem(at: menu.items.count - 1) }
	}
}
