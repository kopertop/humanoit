import assert from 'node:assert/strict'
import {mkdtemp, mkdir, rm, symlink, writeFile} from 'node:fs/promises'
import {tmpdir} from 'node:os'
import {join} from 'node:path'
import {Writable} from 'node:stream'
import {after, before, describe, it} from 'node:test'
import {SECURITY_HEADERS, createStatic} from './static.mjs'

/** Collects what a handler writes, like a tiny ServerResponse. */
const fakeResponse = () => {
	const chunks = []
	const res = new Writable({write(chunk, encoding, callback) {
		chunks.push(chunk)
		callback()
	}})
	res.writeHead = (status, headers = {}) => {
		res.status = status
		res.headers = headers
		return res
	}
	res.finished = new Promise((resolve) => res.on('finish', resolve))
	res.body = () => Buffer.concat(chunks).toString()
	return res
}

const serve = async (handler, url, method = 'GET') => {
	const res = fakeResponse()
	await handler({url, method}, res)
	await res.finished
	return res
}

describe('createStatic', () => {
	let dir
	let outside
	let handler

	before(async () => {
		dir = await mkdtemp(join(tmpdir(), 'humanoit-static-'))
		outside = await mkdtemp(join(tmpdir(), 'humanoit-outside-'))
		await writeFile(join(dir, 'editor.html'), '<html>editor</html>')
		await writeFile(join(dir, 'index.html'), 'home')
		await mkdir(join(dir, 'assets'))
		await writeFile(join(dir, 'assets', 'a.wasm'), 'wasm')
		await writeFile(join(dir, '.secret'), 'no')
		await writeFile(join(outside, 'leak.txt'), 'leak')
		await symlink(join(outside, 'leak.txt'), join(dir, 'link.txt'))
		handler = await createStatic(dir)
	})

	after(async () => {
		await rm(dir, {recursive: true, force: true})
		await rm(outside, {recursive: true, force: true})
	})

	it('serves files with a MIME type', async () => {
		const res = await serve(handler, '/assets/a.wasm')
		assert.equal(res.status, 200)
		assert.equal(res.headers['Content-Type'], 'application/wasm')
	})

	it('maps / to index.html and an extensionless path to .html', async () => {
		assert.equal((await serve(handler, '/')).body(), 'home')
		assert.equal((await serve(handler, '/editor?preset=asian')).body(), '<html>editor</html>')
	})

	it('refuses traversal, dotfiles and symlinks that leave the root', async () => {
		assert.equal((await serve(handler, '/../etc/passwd')).status, 404)
		assert.equal((await serve(handler, '/%2e%2e/%2e%2e/etc/passwd')).status, 404)
		assert.equal((await serve(handler, '/.secret')).status, 404)
		assert.equal((await serve(handler, '/link.txt')).status, 404)
	})

	it('allows only GET and HEAD', async () => {
		assert.equal((await serve(handler, '/editor.html', 'POST')).status, 405)
		const head = await serve(handler, '/editor.html', 'HEAD')
		assert.equal(head.status, 200)
		assert.equal(head.body(), '')
	})

	it('exports cross-origin isolation headers', () => {
		assert.equal(SECURITY_HEADERS['Cross-Origin-Opener-Policy'], 'same-origin')
		assert.equal(SECURITY_HEADERS['Cross-Origin-Embedder-Policy'], 'require-corp')
		assert.match(SECURITY_HEADERS['Content-Security-Policy'], /'wasm-unsafe-eval'/)
	})
})
