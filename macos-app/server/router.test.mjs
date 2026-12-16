import assert from 'node:assert/strict'
import {describe, it} from 'node:test'
import {createRouter} from './router.mjs'

const run = (router, url) => new Promise((resolve) => {
	const req = {url}
	const res = {done: (value) => resolve({value, url: req.url})}
	router.handle(req, res, (error) => resolve({fellThrough: true, error, url: req.url}))
})

describe('createRouter', () => {
	it('strips a matching mount prefix', async () => {
		const router = createRouter()
		router.use('/api/keys', (req, res) => res.done(req.url))
		assert.equal((await run(router, '/api/keys/status')).value, '/status')
		assert.equal((await run(router, '/api/keys')).value, '/')
		assert.equal((await run(router, '/api/keys?x=1')).value, '/?x=1')
	})

	it('does not match a prefix that only shares characters', async () => {
		const router = createRouter()
		router.use('/api/keys', (req, res) => res.done('hit'))
		assert.equal((await run(router, '/api/keysmith')).fellThrough, true)
	})

	it('runs catch-all handlers in order and restores the url for the next layer', async () => {
		const router = createRouter()
		router.use('/api/a', (req, res, next) => next())
		router.use((req, res, next) => next())
		router.use((req, res) => res.done(req.url))
		assert.equal((await run(router, '/api/a/b')).value, '/api/a/b')
	})

	it('falls through to done when nothing handles the request', async () => {
		const result = await run(createRouter(), '/editor')
		assert.equal(result.fellThrough, true)
		assert.equal(result.url, '/editor')
	})

	it('passes thrown and rejected errors to done', async () => {
		const router = createRouter()
		router.use(async () => {
			throw Error('boom')
		})
		assert.equal((await run(router, '/x')).error.message, 'boom')
	})

	it('sets originalUrl like connect', async () => {
		const router = createRouter()
		router.use('/p', (req, res) => res.done(req.originalUrl))
		assert.equal((await run(router, '/p/q')).value, '/p/q')
	})
})
