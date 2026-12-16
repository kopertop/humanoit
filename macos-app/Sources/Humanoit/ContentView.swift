import SwiftUI

struct ContentView: View {
	@Environment(ServerProcess.self) private var server
	@Environment(NativeBridge.self) private var bridge
	let background: Color

	var body: some View {
		ZStack {
			background
			switch server.state {
			case .starting:
				VStack(spacing: 16) {
					Image(nsImage: NSApp.applicationIconImage)
						.resizable()
						.frame(width: 96, height: 96)
					ProgressView()
						.controlSize(.small)
				}
			case .ready(let port):
				EditorWebView(port: port, secret: server.secret, bridge: bridge)
			case .failed(let message):
				VStack(spacing: 14) {
					Image(systemName: "exclamationmark.triangle")
						.font(.system(size: 40))
					Text(message)
						.multilineTextAlignment(.center)
					HStack {
						Button("Restart") {
							bridge.reset()
							server.start()
						}
						.keyboardShortcut(.defaultAction)
						Button("Show Log") { NSWorkspace.shared.open(ServerProcess.logURL) }
					}
				}
				.foregroundStyle(.white)
				.padding(40)
			}
		}
		.preferredColorScheme(.dark)
	}
}
