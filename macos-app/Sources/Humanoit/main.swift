import AppKit

// Writing to the editor server's stdin after it exits must fail, not kill the app.
signal(SIGPIPE, SIG_IGN)

MainActor.assumeIsolated {
	let app = NSApplication.shared
	let delegate = AppDelegate()
	app.delegate = delegate
	withExtendedLifetime(delegate) { app.run() }
}
