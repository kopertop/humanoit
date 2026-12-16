import {timingSafeEqual} from 'node:crypto'

/** Cookie the native app sets in the WebView before the first load. */
export const COOKIE_NAME = 'humanoit_launch'

/**
 * Parses a Cookie header.
 * @param {string | undefined} header
 * @returns {Map<string, string>}
 */
export const parseCookies = (header = '') => new Map(header.split(';')
	.map((part) => part.trim())
	.filter(Boolean)
	.map((part) => {
		const at = part.indexOf('=')
		return at < 0 ? [part, ''] : [part.slice(0, at), part.slice(at + 1)]
	}))

/**
 * Admits only requests addressed to this server that carry the launch secret.
 * Services keep their own Origin and loopback checks on top of this.
 * @param {{headers: Record<string, string | undefined>}} req
 * @param {{secret: string, port: number}} options
 * @returns {null | [number, string]} null to proceed, else [status, message]
 */
export const checkRequest = (req, {secret, port}) => {
	if (req.headers.host !== '127.0.0.1:' + port) return [421, 'Misdirected request']
	const presented = Buffer.from(parseCookies(req.headers.cookie).get(COOKIE_NAME) ?? '')
	const expected = Buffer.from(secret)
	if (presented.length !== expected.length || !timingSafeEqual(presented, expected)) return [403, 'Forbidden']
	return null
}
