import {createReadStream} from 'node:fs'
import {pipeline} from 'node:stream'
import {stat} from 'node:fs/promises'
import {basename} from 'node:path'

const LINE = /^OPEN ([0-9a-f]{32}) ([A-Za-z0-9_-]+)$/
const ROUTE = /^\/__native\/open\/([0-9a-f]{32})$/

/**
 * One-shot file handoff for files opened from Finder. Only the app can register a
 * path (over the server's stdin); the page then fetches it once by token.
 * @param {{maxBytes?: number, ttlMs?: number}} options
 */
export const createNativeFiles = ({maxBytes = 256e6, ttlMs = 60000} = {}) => {
	const pending = new Map()

	/**
	 * Registers a file from an `OPEN <token> <base64url path>` line.
	 * @param {string} line
	 * @returns {boolean} whether the line was an OPEN command
	 */
	const register = (line) => {
		const found = line.trim().match(LINE)
		if (!found) return false
		const [, token, encoded] = found
		pending.set(token, Buffer.from(encoded, 'base64url').toString('utf8'))
		setTimeout(() => pending.delete(token), ttlMs).unref()
		return true
	}

	/**
	 * Serves a registered file once.
	 * @returns {Promise<boolean>} whether the request was a native file request
	 */
	const handle = async (req, res) => {
		const found = new URL(req.url, 'http://127.0.0.1').pathname.match(ROUTE)
		if (!found) return false
		const path = pending.get(found[1])
		pending.delete(found[1])
		if (req.method !== 'GET' || !path) {
			res.writeHead(404, {'Content-Type': 'text/plain'}).end('Not found')
			return true
		}
		const info = await stat(path).catch(() => null)
		if (!info?.isFile() || info.size > maxBytes) {
			res.writeHead(info ? 413 : 404, {'Content-Type': 'text/plain'}).end(info ? 'File too large' : 'Not found')
			return true
		}
		res.writeHead(200, {
			'Content-Type': 'application/octet-stream',
			'Content-Length': info.size,
			'Cache-Control': 'no-store',
			'X-File-Name': encodeURIComponent(basename(path)),
		})
		// The file can move or change permissions after stat; end the response, not the server.
		pipeline(createReadStream(path), res, () => {})
		return true
	}

	return {register, handle}
}
