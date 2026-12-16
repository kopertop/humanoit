import assert from 'node:assert/strict'
import {describe, it} from 'node:test'
import {FILE_COMMANDS, createCommands, isBusy, reviewUnsaved, snapshot} from '../../src/platform/native-bridge.js'

const fakeDoc = ({dialog = false, editing = false} = {}) => {
	const executed = []
	return {
		executed,
		querySelector: () => (dialog ? {} : null),
		activeElement: {matches: () => editing},
		execCommand: (name) => {
			executed.push(name)
			return true
		},
	}
}

const fakeCtx = () => {
	const calls = []
	const record = (name) => (...args) => {
		calls.push([name, ...args])
		return true
	}
	return {
		calls,
		loading: false,
		s: {name: 'Petite 01', engine: 'epic'},
		origin: {file: 'Petite 01.humanoit', folderId: 'local'},
		hairPreview: null,
		files: {
			fresh: record('fresh'), show: record('show'), save: record('save'), close: record('close'), open: record('open'),
			dirty: () => true, guard: record('guard'), switchTo: record('switchTo'),
			projects: () => [
				{session: 1, current: true, name: 'Petite 01', modified: false},
				{session: 2, current: false, name: 'Draft', modified: true},
				{session: 3, current: false, name: 'Clean', modified: false},
			],
		},
		importAny: record('importAny'), conformMesh: record('conformMesh'), customMesh: record('customMesh'),
		renameProject: record('renameProject'), downloadProject: record('downloadProject'), preferences: record('preferences'),
		changeEngine: record('changeEngine'), help: record('help'), maximize: record('maximize'), travel: record('travel'),
	}
}

describe('createCommands', () => {
	it('maps menu commands to the same editor actions as the in-page menu', async () => {
		const ctx = fakeCtx()
		const commands = createCommands(ctx, {doc: fakeDoc(), showAbout: () => ctx.calls.push(['about']), openExternal: async () => true})
		commands.saveAs()
		commands.save()
		commands.openRecent('A.humanoit')
		commands.licenses()
		assert.deepEqual(ctx.calls, [['save', true], ['save'], ['open', {file: 'A.humanoit'}], ['about']])
	})

	it('undoes text while typing and editor history otherwise', () => {
		const ctx = fakeCtx()
		const typing = fakeDoc({editing: true})
		createCommands(ctx, {doc: typing, showAbout() {}, openExternal() {}}).undo()
		assert.deepEqual(typing.executed, ['undo'])
		assert.deepEqual(ctx.calls, [])
		createCommands(ctx, {doc: fakeDoc(), showAbout() {}, openExternal() {}}).redo()
		assert.deepEqual(ctx.calls, [['travel', 1]])
	})

	it('ignores editor undo while a dialog is open', () => {
		const ctx = fakeCtx()
		assert.equal(createCommands(ctx, {doc: fakeDoc({dialog: true}), showAbout() {}, openExternal() {}}).undo(), false)
		assert.deepEqual(ctx.calls, [])
	})

	it('marks every file-menu command as busy-gated', () => {
		for (const name of ['save', 'saveAs', 'newProject', 'openExternal', 'closeProject']) assert(FILE_COMMANDS.has(name))
		assert(!FILE_COMMANDS.has('undo'))
	})
})

describe('isBusy', () => {
	it('is busy while loading or when a dialog is open', () => {
		assert.equal(isBusy({loading: true}, fakeDoc()), true)
		assert.equal(isBusy({}, fakeDoc({dialog: true})), true)
		assert.equal(isBusy({}, fakeDoc()), false)
	})
})

describe('snapshot', () => {
	it('reports the project file only when it lives in the local Projects folder', () => {
		const ctx = fakeCtx()
		assert.equal(snapshot(ctx, fakeDoc(), {projectFolderId: 'local'}).file, 'Petite 01.humanoit')
		assert.equal(snapshot(ctx, fakeDoc(), {projectFolderId: 'other'}).file, null)
	})

	it('lists every project with unsaved changes', () => {
		const state = snapshot(fakeCtx(), fakeDoc(), {projectFolderId: 'local'})
		assert.deepEqual(state.unsaved, ['Petite 01', 'Draft'])
		assert.equal(state.mesh, true)
		assert.equal(state.dirty, true)
	})
})

describe('reviewUnsaved', () => {
	it('prompts for each unsaved project and stops on cancel', async () => {
		const ctx = fakeCtx()
		assert.equal(await reviewUnsaved(ctx), true)
		assert.deepEqual(ctx.calls, [['guard'], ['switchTo', 2], ['guard']])
		const cancelling = fakeCtx()
		cancelling.files.guard = async () => false
		assert.equal(await reviewUnsaved(cancelling), false)
	})

	it('still reviews the originally active project after switching away from it', async () => {
		// Sessions: B parked with changes, A active with changes. Switching parks A as modified.
		const sessions = {A: {name: 'A', modified: false}, B: {name: 'B', modified: true}}
		let active = 'A'
		const saved = new Set()
		const ctx = {
			hairPreview: null,
			files: {
				projects: () => ['B', 'A'].map((id) => ({session: id, current: id === active, name: id, modified: sessions[id].modified})),
				dirty: () => !saved.has(active),
				switchTo: async (id) => {
					sessions[active].modified = !saved.has(active)
					active = id
					return true
				},
				guard: async () => {
					saved.add(active)
					sessions[active].modified = false
					return true
				},
			},
		}
		assert.equal(await reviewUnsaved(ctx), true)
		assert.deepEqual([...saved].sort(), ['A', 'B'])
	})
})
