import SwiftUI

struct ContentView: View {
	@Environment(ServerProcess.self) private var server

	var body: some View {
		switch server.state {
		case .starting:
			ProgressView("Starting Humanoit…")
				.frame(maxWidth: .infinity, maxHeight: .infinity)
		case .ready(let port):
			EditorWebView(port: port, secret: server.secret)
		case .failed(let message):
			VStack(spacing: 14) {
				Image(systemName: "exclamationmark.triangle")
					.font(.system(size: 40))
				Text(message)
					.multilineTextAlignment(.center)
				HStack {
					Button("Restart") { server.start() }
						.keyboardShortcut(.defaultAction)
					Button("Show Log") { NSWorkspace.shared.open(ServerProcess.logURL) }
				}
			}
			.padding(40)
			.frame(maxWidth: .infinity, maxHeight: .infinity)
		}
	}
}
