import AppKit
import SwiftUI
import WebKit

extension Notification.Name {
	static let humanoitReload = Notification.Name("humanoit.reload")
}

/// Hosts the editor. Only the loopback origin loads in-app; other links open in the browser.
struct EditorWebView: NSViewRepresentable {
	let port: Int
	let secret: LaunchSecret
	let bridge: NativeBridge

	func makeCoordinator() -> EditorCoordinator {
		EditorCoordinator(origin: "http://127.0.0.1:\(port)", bridge: bridge)
	}

	func makeNSView(context: Context) -> WKWebView {
		let configuration = WKWebViewConfiguration()
		configuration.preferences.isElementFullscreenEnabled = true
		configuration.userContentController.add(bridge, name: NativeBridge.handlerName)
		let webView = HumanoitWebView(frame: .zero, configuration: configuration)
		webView.underPageBackgroundColor = NSApp.mainWindow?.backgroundColor ?? .windowBackgroundColor
		webView.dragLayout = { [weak bridge] in bridge?.layout ?? DragLayout() }
		bridge.webView = webView
		context.coordinator.attach(webView)
		#if DEBUG
		webView.isInspectable = true
		#endif
		let url = URL(string: "http://127.0.0.1:\(port)/editor.html")!
		Task { @MainActor in
			if let cookie = secret.cookie() {
				await configuration.websiteDataStore.httpCookieStore.setCookie(cookie)
			}
			webView.load(URLRequest(url: url))
		}
		return webView
	}

	func updateNSView(_ nsView: WKWebView, context: Context) {}

	static func dismantleNSView(_ nsView: WKWebView, coordinator: EditorCoordinator) {
		nsView.configuration.userContentController.removeScriptMessageHandler(forName: NativeBridge.handlerName)
	}
}

@MainActor
final class EditorCoordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKDownloadDelegate, NSWindowDelegate {
	#if DEBUG
	static var debugDownloadDirectory: URL?
	#endif
	private let origin: String
	private weak var bridge: NativeBridge?
	private var popups: [NSWindow] = []
	private var reloadObserver: NSObjectProtocol?

	init(origin: String, bridge: NativeBridge) {
		self.origin = origin
		self.bridge = bridge
	}

	func attach(_ webView: WKWebView) {
		webView.navigationDelegate = self
		webView.uiDelegate = self
		reloadObserver = NotificationCenter.default.addObserver(
			forName: .humanoitReload, object: nil, queue: .main
		) { [weak webView] _ in
			MainActor.assumeIsolated { webView?.reload() }
		}
	}

	private func isLocal(_ url: URL) -> Bool {
		url.absoluteString == origin || url.absoluteString.hasPrefix(origin + "/")
	}

	// MARK: Navigation

	func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
		guard let url = action.request.url else { return .cancel }
		if action.shouldPerformDownload { return .download }
		if isLocal(url) || ["blob", "data", "about"].contains(url.scheme ?? "") { return .allow }
		if ["http", "https", "mailto"].contains(url.scheme ?? "") { NSWorkspace.shared.open(url) }
		return .cancel
	}

	func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse) async -> WKNavigationResponsePolicy {
		response.canShowMIMEType ? .allow : .download
	}

	func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
		download.delegate = self
	}

	func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
		download.delegate = self
	}

	/// A new page (navigation, reload) starts with no editor state until native.js reports again.
	func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
		if webView === bridge?.webView { bridge?.reset() }
	}

	func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
		if webView === bridge?.webView { bridge?.reset() }
		webView.reload()
	}

	// MARK: Downloads

	func download(_ download: WKDownload, decideDestinationUsing response: URLResponse,
				  suggestedFilename: String) async -> URL? {
		#if DEBUG
		// Debug harness: save straight into a test folder (save panels run out of process and can't be driven).
		if let directory = Self.debugDownloadDirectory {
			let url = directory.appending(path: suggestedFilename)
			try? FileManager.default.removeItem(at: url)
			return url
		}
		#endif
		let panel = NSSavePanel()
		panel.nameFieldStringValue = suggestedFilename
		panel.canCreateDirectories = true
		guard await present(panel, from: download.webView) == .OK, let url = panel.url else { return nil }
		// The panel already confirmed replacement; WKDownload refuses to overwrite on its own.
		try? FileManager.default.removeItem(at: url)
		return url
	}

	// MARK: Panels, dialogs and popups

	func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters,
				 initiatedByFrame frame: WKFrameInfo) async -> [URL]? {
		let panel = NSOpenPanel()
		panel.allowsMultipleSelection = parameters.allowsMultipleSelection
		panel.canChooseDirectories = parameters.allowsDirectories
		panel.canChooseFiles = !parameters.allowsDirectories
		return await present(panel, from: webView) == .OK ? panel.urls : nil
	}

	/// Shows a file panel as a sheet on the page's window, as Mac apps do.
	private func present(_ panel: NSSavePanel, from webView: WKWebView?) async -> NSApplication.ModalResponse {
		guard let window = webView?.window ?? NSApp.keyWindow else { return panel.runModal() }
		return await withCheckedContinuation { continuation in
			panel.beginSheetModal(for: window) { continuation.resume(returning: $0) }
		}
	}

	func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
				 initiatedByFrame frame: WKFrameInfo) async {
		let alert = NSAlert()
		alert.messageText = message
		alert.runModal()
	}

	func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
				 initiatedByFrame frame: WKFrameInfo) async -> Bool {
		let alert = NSAlert()
		alert.messageText = message
		alert.addButton(withTitle: "OK")
		alert.addButton(withTitle: "Cancel")
		return alert.runModal() == .alertFirstButtonReturn
	}

	func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String,
				 defaultText: String?, initiatedByFrame frame: WKFrameInfo) async -> String? {
		let alert = NSAlert()
		alert.messageText = prompt
		let field = NSTextField(string: defaultText ?? "")
		field.frame = NSRect(x: 0, y: 0, width: 300, height: 24)
		alert.accessoryView = field
		alert.addButton(withTitle: "OK")
		alert.addButton(withTitle: "Cancel")
		return alert.runModal() == .alertFirstButtonReturn ? field.stringValue : nil
	}

	/// window.open (e.g. hair-solver/solve.html) gets a native window sharing the configuration.
	func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
				 for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
		if let url = action.request.url, !isLocal(url), url.absoluteString != "about:blank" {
			NSWorkspace.shared.open(url)
			return nil
		}
		let size = NSSize(width: windowFeatures.width?.doubleValue ?? 1000,
						  height: windowFeatures.height?.doubleValue ?? 760)
		let popup = WKWebView(frame: NSRect(origin: .zero, size: size), configuration: configuration)
		popup.navigationDelegate = self
		popup.uiDelegate = self
		let window = NSWindow(contentRect: popup.frame, styleMask: [.titled, .closable, .resizable, .miniaturizable],
							  backing: .buffered, defer: false)
		window.title = "Humanoit"
		window.contentView = popup
		window.isReleasedWhenClosed = false
		window.delegate = self
		window.center()
		window.makeKeyAndOrderFront(nil)
		popups.append(window)
		return popup
	}

	/// Closing a popup window (e.g. the hair solver) must stop its page and workers, not just hide it.
	func windowWillClose(_ notification: Notification) {
		guard let window = notification.object as? NSWindow, popups.contains(where: { $0 === window }) else { return }
		if let webView = window.contentView as? WKWebView {
			webView.stopLoading()
			webView.navigationDelegate = nil
			webView.uiDelegate = nil
		}
		window.contentView = nil
		popups.removeAll { $0 === window }
	}

	func webViewDidClose(_ webView: WKWebView) {
		popups.removeAll { window in
			guard window.contentView === webView else { return false }
			window.close()
			return true
		}
	}
}
