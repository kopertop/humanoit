import CoreGraphics
import Foundation

/// Editor state reported by src/platform/native.js.
struct EditorState: Codable, Equatable, Sendable {
	var ready = false
	var busy = false
	var name = ""
	var file: String?
	var dirty = false
	var unsaved: [String] = []
	var mesh = false
}

/// Commands the menu bar sends to the editor. Names match src/platform/native-bridge.js.
enum EditorCommand: String, CaseIterable, Sendable {
	case newProject, openProject, importFile, conformMesh, customMesh, renameProject
	case save, saveAs, exportProject, closeProject, settings, changeEngine
	case help, licenses, maximize, undo, redo

	/// Mirrors the in-page menu: file commands wait for loads and dialogs, mesh tools need the MetaHuman body.
	func isEnabled(in state: EditorState) -> Bool {
		guard state.ready else { return false }
		switch self {
		case .undo, .redo, .help, .licenses:
			return true
		case .conformMesh, .customMesh:
			return state.mesh && !state.busy
		default:
			return !state.busy
		}
	}
}

/// How a file opened from Finder, the Dock or Open Recent reaches the editor.
enum OpenTarget: Equatable {
	/// A .humanoit file in the Projects folder opens in place, so Save writes back to it.
	case project(String)
	/// Anything else is imported as a copy.
	case external(URL)

	static func classify(_ url: URL, projectsFolder: URL) -> OpenTarget {
		let file = url.standardizedFileURL.resolvingSymlinksInPath()
		let folder = projectsFolder.standardizedFileURL.resolvingSymlinksInPath()
		if file.pathExtension.lowercased() == "humanoit", file.deletingLastPathComponent().path == folder.path {
			return .project(file.lastPathComponent)
		}
		return .external(url)
	}
}

/// The editor's project bar, in view points with a top-left origin.
struct DragLayout: Codable, Equatable, Sendable {
	struct Rect: Codable, Equatable, Sendable {
		var x: Double
		var y: Double
		var width: Double
		var height: Double

		var cgRect: CGRect { CGRect(x: x, y: y, width: width, height: height) }
	}

	var region: Rect?
	var blocks: [Rect] = []

	/// True on the empty part of the bar, where a drag should move the window.
	func isDraggable(_ point: CGPoint) -> Bool {
		guard let region, region.cgRect.contains(point) else { return false }
		return !blocks.contains { $0.cgRect.contains(point) }
	}
}
