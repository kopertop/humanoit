import {createReadStream} from 'node:fs'
import {pipeline} from 'node:stream'
import {realpath, stat} from 'node:fs/promises'
import {extname, join, sep} from 'node:path'

const MIME_TYPES = {
	'.html': 'text/html; charset=utf-8',
	'.js': 'text/javascript; charset=utf-8',
	'.mjs': 'text/javascript; charset=utf-8',
	'.css': 'text/css; charset=utf-8',
	'.json': 'application/json',
	'.wasm': 'application/wasm',
	'.png': 'image/png',
	'.jpg': 'image/jpeg',
	'.webp': 'image/webp',
	'.svg': 'image/svg+xml',
	'.ico': 'image/x-icon',
	'.woff2': 'font/woff2',
	'.woff': 'font/woff',
	'.txt': 'text/plain; charset=utf-8',
	'.bin': 'application/octet-stream',
}

/**
 * Sent on every response, services included. COOP and COEP make the page
 * crossOriginIsolated, which the threaded hair solver (SharedArrayBuffer) needs.
 */
export const SECURITY_HEADERS = {
	'Cross-Origin-Opener-Policy': 'same-origin',
	'Cross-Origin-Embedder-Policy': 'require-corp',
	'Cross-Origin-Resource-Policy': 'same-origin',
	'X-Content-Type-Options': 'nosniff',
	'Referrer-Policy': 'no-referrer',
	'Content-Security-Policy': [
		"default-src 'self'",
		"script-src 'self' 'unsafe-inline' 'wasm-unsafe-eval' blob:",
		"style-src 'self' 'unsafe-inline'",
		"img-src 'self' data: blob:",
		"font-src 'self' data:",
		"media-src 'self' data: blob:",
		"connect-src 'self' data: blob: ws://127.0.0.1:*",
		"worker-src 'self' blob:",
		"frame-ancestors 'none'",
	].join('; '),
}

const reply = (res, status) => res.writeHead(status, {'Content-Type': 'text/plain'}).end(String(status))

/**
 * Serves files from one directory: GET/HEAD only, no dotfiles, and nothing outside the root
 * (symlinks are resolved first).
 * @param {string} dir
 * @returns {Promise<(req: {url: string, method: string}, res: object) => Promise<void>>}
 */
export const createStatic = async (dir) => {
	const root = await realpath(dir)

	const resolveFile = async (pathname) => {
		const candidates = extname(pathname) ? [pathname] : [pathname, pathname + '.html']
		for (const candidate of candidates) {
			try {
				const file = await realpath(join(root, candidate))
				if (!file.startsWith(root + sep)) return null
				const info = await stat(file)
				if (info.isFile()) return {file, size: info.size}
			} catch {
				// Try the next candidate.
			}
		}
		return null
	}

	return async (req, res) => {
		if (req.method !== 'GET' && req.method !== 'HEAD') return reply(res, 405)
		let pathname
		try {
			pathname = decodeURIComponent(new URL(req.url, 'http://127.0.0.1').pathname)
		} catch {
			return reply(res, 400)
		}
		if (pathname.endsWith('/')) pathname += 'index.html'
		if (pathname.split('/').some((part) => part.startsWith('.'))) return reply(res, 404)
		const found = await resolveFile(pathname)
		if (!found) return reply(res, 404)
		res.writeHead(200, {
			'Content-Type': MIME_TYPES[extname(found.file)] ?? 'application/octet-stream',
			'Content-Length': found.size,
			'Cache-Control': 'no-cache',
		})
		if (req.method === 'HEAD') return res.end()
		// A read error (file replaced or unreadable after stat) must end this response, not the server.
		pipeline(createReadStream(found.file), res, () => {})
	}
}
