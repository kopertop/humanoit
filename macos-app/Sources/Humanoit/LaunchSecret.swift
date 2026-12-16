import Foundation
import Security

/// Per-launch shared secret. The WebView presents it as a cookie on every request,
/// so no other local process can use the editor server.
struct LaunchSecret: Sendable {
	static let cookieName = "humanoit_launch"
	let value: String

	init() {
		value = Self.hex(byteCount: 32)
	}

	/// Cryptographically random lowercase hex.
	static func hex(byteCount: Int) -> String {
		var bytes = [UInt8](repeating: 0, count: byteCount)
		let status = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
		precondition(status == errSecSuccess, "SecRandomCopyBytes failed: \(status)")
		return bytes.map { String(format: "%02x", $0) }.joined()
	}

	init(value: String) {
		self.value = value
	}

	/// Session cookie for the loopback origin. HttpOnly keeps it out of page scripts.
	func cookie() -> HTTPCookie? {
		HTTPCookie(properties: [
			.name: Self.cookieName,
			.value: value,
			.domain: "127.0.0.1",
			.path: "/",
			HTTPCookiePropertyKey("HttpOnly"): "TRUE",
			.sameSitePolicy: HTTPCookieStringPolicy.sameSiteStrict.rawValue,
		])
	}
}
