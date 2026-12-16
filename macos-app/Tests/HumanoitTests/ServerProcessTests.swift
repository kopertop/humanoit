import Foundation
import Testing
@testable import Humanoit

@Suite("ReadyLine")
struct ReadyLineTests {
	@Test func parsesPort() {
		#expect(ReadyLine.port(from: "READY 5874") == 5874)
		#expect(ReadyLine.port(from: "READY 5874\n") == 5874)
	}

	@Test func rejectsOtherLines() {
		#expect(ReadyLine.port(from: "listening") == nil)
		#expect(ReadyLine.port(from: "READY") == nil)
		#expect(ReadyLine.port(from: "READY 0") == nil)
		#expect(ReadyLine.port(from: "READY 70000") == nil)
		#expect(ReadyLine.port(from: "READY 12 extra") == nil)
	}
}

@Suite("LaunchSecret")
struct LaunchSecretTests {
	@Test func isSixtyFourLowercaseHexCharacters() {
		let secret = LaunchSecret()
		#expect(secret.value.count == 64)
		#expect(secret.value.allSatisfy { $0.isHexDigit && !$0.isUppercase })
	}

	@Test func isUniquePerLaunch() {
		#expect(LaunchSecret().value != LaunchSecret().value)
	}

	@Test func cookieIsHttpOnlyStrictOnLoopback() throws {
		let cookie = try #require(LaunchSecret(value: String(repeating: "a", count: 64)).cookie())
		#expect(cookie.name == "humanoit_launch")
		#expect(cookie.domain == "127.0.0.1")
		#expect(cookie.path == "/")
		#expect(cookie.isHTTPOnly)
		#expect(cookie.sameSitePolicy == .sameSiteStrict)
	}
}
