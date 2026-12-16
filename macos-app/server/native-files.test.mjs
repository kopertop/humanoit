import assert from 'node:assert/strict'
import {once} from 'node:events'
import {mkdtemp, rm, writeFile} from 'node:fs/promises'
import {createServer} from 'node:http'
import {tmpdir} from 'node:os'
import {join} from 'node:path'
import {after, before, describe, it} from 'node:test'
import {createNativeFiles} from './native-files.mjs'

const token = 'ab'.repeat(16)

describe('createNativeFiles', () => {
	let dir
	let file
	let server
	let files
	let base

	before(async () => {
		dir = await mkdtemp(join(tmpdir(), 'humanoit-open-'))
		file = join(dir, 'My Body.obj')
		await writeFile(file, 'v 0 0 0')
		files = createNativeFiles()
		server = createServer(async (req, res) => {
			if (!(await files.handle(req, res))) res.writeHead(418).end()
		})
		server.listen(0, '127.0.0.1')
		await once(server, 'listening')
		base = 'http://127.0.0.1:' + server.address().port
	})

	after(async () => {
		await new Promise((resolve) => server.close(resolve))
		await rm(dir, {recursive: true, force: true})
	})

	it('accepts only well-formed OPEN lines', () => {
		const other = createNativeFiles()
		assert.equal(other.register('OPEN ' + token + ' ' + Buffer.from(file).toString('base64url')), true)
		assert.equal(other.register('OPEN short abc'), false)
		assert.equal(other.register('HELLO'), false)
	})

	it('serves a registered file exactly once', async () => {
		files.register('OPEN ' + token + ' ' + Buffer.from(file).toString('base64url'))
		const first = await fetch(base + '/__native/open/' + token)
		assert.equal(first.status, 200)
		assert.equal(await first.text(), 'v 0 0 0')
		assert.equal(decodeURIComponent(first.headers.get('x-file-name')), 'My Body.obj')
		assert.equal((await fetch(base + '/__native/open/' + token)).status, 404)
	})

	it('leaves other routes to the caller', async () => {
		assert.equal((await fetch(base + '/editor.html')).status, 418)
	})
})
