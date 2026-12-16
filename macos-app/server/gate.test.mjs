import assert from 'node:assert/strict'
import {describe, it} from 'node:test'
import {COOKIE_NAME, checkRequest, parseCookies} from './gate.mjs'

const secret = 'a'.repeat(64)
const request = (headers) => ({headers})

describe('parseCookies', () => {
	it('splits name=value pairs and trims whitespace', () => {
		const cookies = parseCookies('x=1;  humanoit_launch=abc ; y=')
		assert.equal(cookies.get('humanoit_launch'), 'abc')
		assert.equal(cookies.get('y'), '')
	})

	it('returns an empty map without a header', () => {
		assert.equal(parseCookies(undefined).size, 0)
	})
})

describe('checkRequest', () => {
	it('allows the exact host with the launch cookie', () => {
		const req = request({host: '127.0.0.1:5874', cookie: COOKIE_NAME + '=' + secret})
		assert.equal(checkRequest(req, {secret, port: 5874}), null)
	})

	it('rejects a different host with 421', () => {
		const req = request({host: 'localhost:5874', cookie: COOKIE_NAME + '=' + secret})
		assert.deepEqual(checkRequest(req, {secret, port: 5874}), [421, 'Misdirected request'])
	})

	it('rejects a missing cookie with 403', () => {
		assert.deepEqual(checkRequest(request({host: '127.0.0.1:5874'}), {secret, port: 5874}), [403, 'Forbidden'])
	})

	it('rejects a wrong cookie of the same length with 403', () => {
		const req = request({host: '127.0.0.1:5874', cookie: COOKIE_NAME + '=' + 'b'.repeat(64)})
		assert.deepEqual(checkRequest(req, {secret, port: 5874}), [403, 'Forbidden'])
	})
})
