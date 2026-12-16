import AppKit
import Foundation
import Testing
@testable import Humanoit

@Suite("EditorCommand")
struct EditorCommandTests {
	@Test func everythingIsDisabledBeforeTheEditorIsReady() {
		#expect(EditorCommand.allCases.allSatisfy { !$0.isEnabled(in: EditorState()) })
	}

	@Test func fileCommandsWaitForDialogsButHistoryDoesNot() {
		let busy = EditorState(ready: true, busy: true, mesh: true)
		#expect(!EditorCommand.save.isEnabled(in: busy))
		#expect(!EditorCommand.newProject.isEnabled(in: busy))
		#expect(EditorCommand.undo.isEnabled(in: busy))
		#expect(EditorCommand.help.isEnabled(in: busy))
	}

	@Test func meshToolsNeedTheMetaHumanBody() {
		#expect(!EditorCommand.conformMesh.isEnabled(in: EditorState(ready: true, mesh: false)))
		#expect(EditorCommand.customMesh.isEnabled(in: EditorState(ready: true, mesh: true)))
	}

	@Test func namesMatchTheJavaScriptBridge() {
		#expect(EditorCommand.saveAs.rawValue == "saveAs")
		#expect(EditorCommand.exportProject.rawValue == "exportProject")
	}
}

@Suite("OpenTarget")
struct OpenTargetTests {
	let projects = URL(filePath: "/Users/test/Humanoit/Projects", directoryHint: .isDirectory)

	@Test func projectsInTheProjectsFolderOpenInPlace() {
		let url = URL(filePath: "/Users/test/Humanoit/Projects/Petite 01.humanoit")
		#expect(OpenTarget.classify(url, projectsFolder: projects) == .project("Petite 01.humanoit"))
	}

	@Test func everythingElseIsImported() {
		let elsewhere = URL(filePath: "/Users/test/Desktop/Petite 01.humanoit")
		let model = URL(filePath: "/Users/test/Humanoit/Projects/body.obj")
		#expect(OpenTarget.classify(elsewhere, projectsFolder: projects) == .external(elsewhere))
		#expect(OpenTarget.classify(model, projectsFolder: projects) == .external(model))
	}
}

@Suite("DragLayout")
struct DragLayoutTests {
	let layout = DragLayout(
		region: .init(x: 0, y: 0, width: 1000, height: 46),
		blocks: [.init(x: 100, y: 10, width: 80, height: 26)])

	@Test func emptyBarAreaDrags() {
		#expect(layout.isDraggable(CGPoint(x: 500, y: 20)))
	}

	@Test func controlsAndContentDoNot() {
		#expect(!layout.isDraggable(CGPoint(x: 120, y: 20)))
		#expect(!layout.isDraggable(CGPoint(x: 500, y: 300)))
		#expect(!DragLayout().isDraggable(CGPoint(x: 1, y: 1)))
	}
}

@Suite("EditorState")
struct EditorStateTests {
	@Test func decodesTheBridgePayload() throws {
		let json = Data(#"{"ready":true,"busy":false,"name":"Petite 01","file":null,"dirty":true,"unsaved":["Petite 01"],"mesh":true}"#.utf8)
		let state = try JSONDecoder().decode(EditorState.self, from: json)
		#expect(state.ready && state.dirty && state.mesh)
		#expect(state.file == nil)
		#expect(state.unsaved == ["Petite 01"])
	}

	@Test func parsesCssColors() throws {
		let color = try #require(NativeBridge.color("rgb(28, 27, 26)"))
		#expect(color.hexString == "#1c1b1a")
		#expect(NSColor(hex: "#1c1b1a")?.hexString == "#1c1b1a")
	}
}

@Suite("ContextMenuFilter")
@MainActor
struct ContextMenuFilterTests {
	@Test func removesBrowserItemsAndTidiesSeparators() {
		let menu = NSMenu()
		let reload = NSMenuItem(title: "Reload", action: nil, keyEquivalent: "")
		reload.identifier = NSUserInterfaceItemIdentifier("WKMenuItemIdentifierReload")
		let copy = NSMenuItem(title: "Copy", action: nil, keyEquivalent: "")
		copy.identifier = NSUserInterfaceItemIdentifier("WKMenuItemIdentifierCopy")
		menu.addItem(reload)
		menu.addItem(.separator())
		menu.addItem(copy)
		menu.addItem(.separator())
		ContextMenuFilter.clean(menu)
		#expect(menu.items.map(\.title) == ["Copy"])
	}
}
