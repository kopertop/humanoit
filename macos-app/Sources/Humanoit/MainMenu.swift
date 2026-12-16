import AppKit

/// The menu bar. Editor commands carry their EditorCommand name in representedObject.
@MainActor
enum MainMenu {
	static func build(delegate: AppDelegate) -> NSMenu {
		let main = NSMenu()
		let services = NSMenu(title: "Services")
		NSApp.servicesMenu = services
		main.addItem(menu("Humanoit", [
			action("About Humanoit", #selector(AppDelegate.showAbout(_:)), target: delegate),
			.separator(),
			command("Settings…", .settings, ",", delegate),
			.separator(),
			submenuItem("Services", services),
			.separator(),
			action("Hide Humanoit", #selector(NSApplication.hide(_:)), "h"),
			action("Hide Others", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option]),
			action("Show All", #selector(NSApplication.unhideAllApplications(_:))),
			.separator(),
			action("Quit Humanoit", #selector(NSApplication.terminate(_:)), "q"),
		]))

		let recent = NSMenu(title: "Open Recent")
		recent.delegate = delegate
		main.addItem(menu("File", [
			command("New Project", .newProject, "n", delegate),
			command("Open Project…", .openProject, "o", delegate),
			submenuItem("Open Recent", recent),
			.separator(),
			command("Import File…", .importFile, "i", delegate, [.command, .shift]),
			command("Conform Mesh…", .conformMesh, "", delegate),
			command("Custom Mesh…", .customMesh, "", delegate),
			.separator(),
			command("Rename Project…", .renameProject, "", delegate),
			command("Save", .save, "s", delegate),
			command("Save As…", .saveAs, "s", delegate, [.command, .shift]),
			command("Export Project…", .exportProject, "e", delegate, [.command, .shift]),
			.separator(),
			command("Close Project", .closeProject, "w", delegate),
			.separator(),
			action("Show Projects in Finder", #selector(AppDelegate.showProjectsFolder(_:)), target: delegate),
		]))

		main.addItem(menu("Edit", [
			command("Undo", .undo, "z", delegate),
			command("Redo", .redo, "z", delegate, [.command, .shift]),
			.separator(),
			action("Cut", #selector(NSText.cut(_:)), "x"),
			action("Copy", #selector(NSText.copy(_:)), "c"),
			action("Paste", #selector(NSText.paste(_:)), "v"),
			action("Select All", #selector(NSText.selectAll(_:)), "a"),
		]))

		main.addItem(menu("View", [
			command("Maximize Viewport", .maximize, "", delegate),
			command("Change Body Engine…", .changeEngine, "", delegate),
			.separator(),
			action("Reload Editor", #selector(AppDelegate.reloadEditor(_:)), "r", target: delegate),
			.separator(),
			action("Enter Full Screen", #selector(NSWindow.toggleFullScreen(_:)), "f", [.command, .control]),
		]))

		let window = menu("Window", [
			action("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m"),
			action("Zoom", #selector(NSWindow.performZoom(_:))),
			.separator(),
			action("Bring All to Front", #selector(NSApplication.arrangeInFront(_:))),
		])
		main.addItem(window)
		NSApp.windowsMenu = window.submenu

		let help = menu("Help", [
			command("Humanoit Shortcuts and Help", .help, "", delegate),
			command("Licenses and Credits", .licenses, "", delegate),
			.separator(),
			action("Show Log", #selector(AppDelegate.showLog(_:)), target: delegate),
		])
		main.addItem(help)
		NSApp.helpMenu = help.submenu
		return main
	}

	private static func menu(_ title: String, _ items: [NSMenuItem]) -> NSMenuItem {
		let submenu = NSMenu(title: title)
		items.forEach(submenu.addItem)
		return submenuItem(title, submenu)
	}

	private static func submenuItem(_ title: String, _ submenu: NSMenu) -> NSMenuItem {
		let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
		item.submenu = submenu
		return item
	}

	private static func action(_ title: String, _ selector: Selector, _ key: String = "",
							   _ modifiers: NSEvent.ModifierFlags = .command, target: AnyObject? = nil) -> NSMenuItem {
		let item = NSMenuItem(title: title, action: selector, keyEquivalent: key)
		item.keyEquivalentModifierMask = modifiers
		item.target = target
		return item
	}

	private static func command(_ title: String, _ command: EditorCommand, _ key: String, _ delegate: AppDelegate,
								_ modifiers: NSEvent.ModifierFlags = .command) -> NSMenuItem {
		let item = action(title, #selector(AppDelegate.performCommand(_:)), key, modifiers, target: delegate)
		item.representedObject = command.rawValue
		return item
	}
}
