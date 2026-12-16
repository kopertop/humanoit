import {once} from 'node:events'
import {createServer} from 'node:http'
import {dirname, join, resolve} from 'node:path'
import {createInterface} from 'node:readline'
import {fileURLToPath, pathToFileURL} from 'node:url'
import {checkRequest} from './gate.mjs'
import {createNativeFiles} from './native-files.mjs'
import {createRouter} from './router.mjs'
import {SECURITY_HEADERS, createStatic} from './static.mjs'

/** Preferred port: keeps the origin, and so localStorage/IndexedDB, stable across launches. */
export const PREFERRED_PORT = 5874

/** Desktop services in vite.config.js order (non-web mode). */
const SERVICE_MODULES = [
	['services/epic-local.mjs', 'epicLocal'],
	['services/package-service.mjs', 'packageService'],
	['services/api-keys.mjs', 'apiKeys'],
	['services/projects.mjs', 'projects'],
	['services/motion-local.mjs', 'localMotion'],
	['services/hair-studio.mjs', 'hairService'],
	['services/cloth-bake.mjs', 'clothService'],
	['services/lips.mjs', 'lipService'],
	['services/speech.mjs', 'voiceService'],
]

/**
 * Imports the desktop services from a repo checkout or staged copy.
 * @param {string} repoRoot
 */
export const loadServices = (repoRoot) => Promise.all(SERVICE_MODULES.map(async ([path, name]) => {
	const module = await import(pathToFileURL(join(repoRoot, path)).href)
	if (!module[name]?.configureServer) throw Error(path + ' does not export ' + name)
	return module[name]
}))

/**
 * Builds the HTTP server: gate → services → static editor files.
 * @param {{secret: string, editorDir: string, services: Array<{configureServer: Function}>,
 *   nativeFiles?: ReturnType<typeof createNativeFiles>}} options
 */
export const createAppServer = async ({secret, editorDir, services, nativeFiles}) => {
	const router = createRouter()
	const httpServer = createServer()
	// The same shape Vite passes to configureServer. config stays undefined, so
	// api-keys falls back to process.env instead of loading Vite.
	const shim = {middlewares: {use: router.use}, httpServer, config: undefined}
	for (const service of services) service.configureServer(shim)
	const serveStatic = await createStatic(editorDir)

	const fail = (res, error) => {
		console.error(error)
		if (!res.headersSent) res.writeHead(500, {'Content-Type': 'text/plain'})
		res.end('Internal error')
	}

	httpServer.on('request', (req, res) => {
		for (const [name, value] of Object.entries(SECURITY_HEADERS)) res.setHeader(name, value)
		const denied = checkRequest(req, {secret, port: httpServer.address().port})
		if (denied) return res.writeHead(denied[0], {'Content-Type': 'text/plain'}).end(denied[1])
		// WebKit sends Origin: null on fetches made with mode:'same-origin' (Chrome sends the real
		// origin), and the services require the real one on writes. Supply it when the browser
		// says the request is same-origin, or sent no Origin at all. Opaque documents (data:,
		// sandboxed) are cross-site to this server, so their "null" is kept and rejected.
		const sameOrigin = req.headers['sec-fetch-site'] === 'same-origin'
		if (req.headers.origin === undefined || (req.headers.origin === 'null' && sameOrigin)) {
			req.headers.origin = 'http://127.0.0.1:' + httpServer.address().port
		}
		const route = () => router.handle(req, res, (error) => {
			if (error) return fail(res, error)
			serveStatic(req, res).catch((caught) => fail(res, caught))
		})
		if (nativeFiles && req.url.startsWith('/__native/')) {
			nativeFiles.handle(req, res).then((handled) => handled || route()).catch((error) => fail(res, error))
			return
		}
		route()
	})
	return httpServer
}

/**
 * Listens on 127.0.0.1 using the first free candidate port (0 = any).
 * @param {import('node:http').Server} server
 * @param {number[]} candidates
 * @returns {Promise<number>} the bound port
 */
export const listen = async (server, candidates) => {
	for (const port of candidates) {
		try {
			server.listen(port, '127.0.0.1')
			await once(server, 'listening')
			return server.address().port
		} catch (error) {
			if (error.code !== 'EADDRINUSE') throw error
		}
	}
	throw Error('No free port')
}

/**
 * Reads the first stdin line (the launch secret). Later lines are app commands
 * (see native-files.mjs), and stdin stays open as a liveness signal.
 * @param {(line: string) => void} onCommand
 */
const readSecret = (onCommand) => new Promise((resolveSecret, reject) => {
	const lines = createInterface({input: process.stdin})
	let secret = null
	lines.on('line', (line) => {
		if (secret === null) {
			secret = line.trim()
			resolveSecret(secret)
		} else onCommand(line)
	})
	lines.once('close', () => {
		if (secret === null) reject(Error('stdin closed before the launch secret arrived'))
	})
})

const main = async () => {
	const nativeFiles = createNativeFiles()
	const secret = await readSecret((line) => nativeFiles.register(line))
	if (!/^[0-9a-f]{64}$/.test(secret)) throw Error('Invalid launch secret')
	const resources = resolve(dirname(fileURLToPath(import.meta.url)), '..')
	const repoRoot = process.argv[2] ?? join(resources, 'repo')
	const editorDir = process.argv[3] ?? join(resources, 'editor')
	const server = await createAppServer({secret, editorDir, services: await loadServices(repoRoot), nativeFiles})
	const port = await listen(server, [PREFERRED_PORT, 0])
	process.stdout.write('READY ' + port + '\n')

	const stop = () => {
		server.close()
		server.closeAllConnections()
		setTimeout(() => process.exit(0), 2000).unref()
	}
	process.once('SIGTERM', stop)
	process.once('SIGINT', stop)
	// The app holds our stdin open. EOF means it quit or crashed, so exit too.
	process.stdin.once('end', stop)
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
	main().catch((error) => {
		console.error(error.message)
		process.exit(1)
	})
}
