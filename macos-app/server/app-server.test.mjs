import assert from 'node:assert/strict'
import {mkdtemp, rm, writeFile} from 'node:fs/promises'
import {tmpdir} from 'node:os'
import {join} from 'node:path'
import {after, before, describe, it} from 'node:test'
import {COOKIE_NAME} from './gate.mjs'
import {createAppServer, listen} from './app-server.mjs'

const secret = 'c'.repeat(64)
const close = (server) => new Promise((resolve) => server.close(resolve))

describe('createAppServer', () => {
	let dir
	let server
	let port
	const get = (path, {cookie = COOKIE_NAME + '=' + secret} = {}) =>
		fetch('http://127.0.0.1:' + port + path, {headers: cookie ? {cookie} : {}})

	before(async () => {
		dir = await mkdtemp(join(tmpdir(), 'humanoit-app-'))
		await writeFile(join(dir, 'editor.html'), 'editor')
		const passThrough = {configureServer: (shim) => shim.middlewares.use((req, res, next) => next())}
		const echoOrigin = {configureServer: (shim) => {
			shim.middlewares.use('/api/echo-origin', (req, res) => res.end(String(req.headers.origin)))
		}}
		const fakeKeys = {configureServer: (shim) => {
			assert.equal(typeof shim.httpServer.once, 'function')
			assert.equal(shim.config, undefined)
			shim.middlewares.use('/api/humanoit/keys', (req, res) => res.end('keys:' + req.url))
		}}
		server = await createAppServer({secret, editorDir: dir, services: [passThrough, echoOrigin, fakeKeys]})
		port = await listen(server, [0])
	})

	after(async () => {
		await close(server)
		await rm(dir, {recursive: true, force: true})
	})

	it('serves the editor with isolation headers', async () => {
		const res = await get('/editor')
		assert.equal(res.status, 200)
		assert.equal(await res.text(), 'editor')
		assert.equal(res.headers.get('cross-origin-embedder-policy'), 'require-corp')
	})

	it('routes service prefixes before static files', async () => {
		assert.equal(await (await get('/api/humanoit/keys/status')).text(), 'keys:/status')
	})

	it('supplies the page origin when WebKit omits it on a gated request', async () => {
		const res = await fetch('http://127.0.0.1:' + port + '/api/echo-origin', {
			method: 'POST',
			headers: {cookie: COOKIE_NAME + '=' + secret},
			body: 'x',
		})
		assert.equal(await res.text(), 'http://127.0.0.1:' + port)
	})

	it('keeps an origin the browser did send', async () => {
		const res = await fetch('http://127.0.0.1:' + port + '/api/echo-origin', {
			method: 'POST',
			headers: {cookie: COOKIE_NAME + '=' + secret, origin: 'http://elsewhere.test'},
			body: 'x',
		})
		assert.equal(await res.text(), 'http://elsewhere.test')
	})

	it('rejects requests without the launch cookie', async () => {
		assert.equal((await get('/editor', {cookie: null})).status, 403)
		assert.equal((await get('/api/humanoit/keys', {cookie: null})).status, 403)
	})
})

describe('listen', () => {
	it('falls back to the next candidate when a port is busy', async () => {
		const first = await createAppServer({secret, editorDir: tmpdir(), services: []})
		const busy = await listen(first, [0])
		const second = await createAppServer({secret, editorDir: tmpdir(), services: []})
		const chosen = await listen(second, [busy, 0])
		assert.notEqual(chosen, busy)
		await Promise.all([close(first), close(second)])
	})
})
