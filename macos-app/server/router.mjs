/**
 * Minimal connect-compatible middleware stack. It matches the subset of Vite's
 * server.middlewares.use() that the Humanoit services rely on.
 * @returns {{use: (prefix: string | Function, handler?: Function) => void,
 *   handle: (req: object, res: object, done: (error?: Error) => void) => void}}
 */
export const createRouter = () => {
	const layers = []

	const use = (prefix, handler) => {
		if (typeof prefix === 'function') layers.push({prefix: '', handler: prefix})
		else layers.push({prefix, handler})
	}

	const matches = (url, prefix) => url === prefix || url.startsWith(prefix + '/') || url.startsWith(prefix + '?')

	const handle = (req, res, done) => {
		const originalUrl = req.url
		req.originalUrl = originalUrl
		let index = 0
		const next = (error) => {
			req.url = originalUrl
			if (error) return done(error)
			const layer = layers[index++]
			if (!layer) return done()
			if (layer.prefix) {
				if (!matches(originalUrl, layer.prefix)) return next()
				const rest = originalUrl.slice(layer.prefix.length)
				req.url = rest.startsWith('/') ? rest : '/' + rest
			}
			try {
				const result = layer.handler(req, res, next)
				if (result && typeof result.catch === 'function') result.catch(next)
			} catch (caught) {
				next(caught)
			}
		}
		next()
	}

	return {use, handle}
}
