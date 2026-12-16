import AppKit
import Observation
import WebKit

/// Two-way bridge between the app and src/platform/native.js.
@MainActor
@Observable
final class NativeBridge: NSObject, WKScriptMessageHandler {
	static let handlerName = "humanoit"

	private(set) var state = EditorState()
	@ObservationIgnored private(set) var layout = DragLayout()
	@ObservationIgnored weak var webView: WKWebView?
	@ObservationIgnored var onStateChange: ((EditorState, EditorState) -> Void)?
	@ObservationIgnored var onReady: ((NSColor?) -> Void)?

	func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
		guard message.webView === webView, message.frameInfo.isMainFrame,
			  let body = message.body as? [String: Any], let type = body["type"] as? String else { return }
		switch type {
		case "state":
			if let next: EditorState = Self.decode(body["state"]) {
				let previous = state
				state = next
				onStateChange?(previous, next)
			}
		case "layout":
			if let next: DragLayout = Self.decode(body) { layout = next }
		case "ready":
			onReady?((body["background"] as? String).flatMap(Self.color))
		default:
			break
		}
	}

	/// Runs a menu command in the editor. Returns false if it was refused, cancelled or failed.
	@discardableResult
	func run(_ command: String, _ argument: Any? = nil) async -> Bool {
		guard let webView, state.ready else { return false }
		do {
			let result = try await webView.callAsyncJavaScript(
				"return await window.humanoitNative.run(name, arg)",
				arguments: ["name": command, "arg": argument ?? NSNull()],
				contentWorld: .page)
			return (result as? Bool) ?? false
		} catch {
			return false
		}
	}

	/// Leaves room for the traffic lights at the left of the project bar.
	func setInset(_ points: CGFloat) {
		webView?.evaluateJavaScript("window.humanoitNative?.setInset(\(Int(points.rounded())))")
	}

	/// Resets state when the page reloads or the server restarts.
	func reset() {
		state = EditorState()
		layout = DragLayout()
	}

	private static func decode<T: Decodable>(_ value: Any?) -> T? {
		guard let value, JSONSerialization.isValidJSONObject(value),
			  let data = try? JSONSerialization.data(withJSONObject: value) else { return nil }
		return try? JSONDecoder().decode(T.self, from: data)
	}

	/// Parses a CSS rgb()/rgba() color.
	nonisolated static func color(_ css: String) -> NSColor? {
		let numbers = css.split(whereSeparator: { !"0123456789.".contains($0) }).compactMap { Double($0) }
		guard numbers.count >= 3 else { return nil }
		return NSColor(srgbRed: numbers[0] / 255, green: numbers[1] / 255, blue: numbers[2] / 255, alpha: 1)
	}
}
