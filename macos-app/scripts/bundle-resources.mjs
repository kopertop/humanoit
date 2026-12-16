// Xcode pre-build step. Usage: node bundle-resources.mjs <CONFIGURATION>
// Debug reuses outputs that already exist (set HUMANOIT_REBUILD=1 to force); Release always rebuilds.
import {execFile} from 'node:child_process'
import {createHash} from 'node:crypto'
import {createReadStream, createWriteStream, existsSync} from 'node:fs'
import {chmod, cp, mkdir, mkdtemp, readFile, rename, rm, writeFile} from 'node:fs/promises'
import {dirname, join, relative, resolve} from 'node:path'
import {pipeline} from 'node:stream/promises'
import {fileURLToPath, pathToFileURL} from 'node:url'
import {promisify} from 'node:util'

const run = promisify(execFile)
const here = dirname(fileURLToPath(import.meta.url))
const repo = resolve(here, '../..')
const out = resolve(here, '../build')
const full = process.argv[2] === 'Release' || process.env.HUMANOIT_REBUILD === '1'

const SERVICE_ENTRIES = ['epic-local', 'package-service', 'api-keys', 'projects', 'motion-local',
	'hair-studio', 'cloth-bake', 'lips', 'speech'].map((name) => 'services/' + name + '.mjs')
// Data the services read by path rather than import. services/ is copied whole for its *.py/*.json/*.txt.
const EXTRA_PATHS = ['services', 'scripts/cloth-bake', 'scripts/speech', 'public/hair-bust']
// Build tools must never be needed at runtime; tracing one means a service import chain is wrong.
const FORBIDDEN_PACKAGES = new Set(['vite', 'esbuild', 'rollup', 'playwright-core'])
const NODE_VERSION = 'v24.24.0'
const importFrom = (path) => import(pathToFileURL(path).href)

const sha256 = async (file) => {
	const hash = createHash('sha256')
	for await (const chunk of createReadStream(file)) hash.update(chunk)
	return hash.digest('hex')
}

/** Runs npm ci when node_modules is missing or older than the lockfile. */
const ensureDependencies = async () => {
	const stamp = join(repo, 'node_modules', '.humanoit-app-lock')
	const lock = await sha256(join(repo, 'package-lock.json'))
	if (existsSync(stamp) && (await readFile(stamp, 'utf8')) === lock) return
	console.log('npm ci')
	await run('npm', ['ci', '--no-audit', '--no-fund'], {cwd: repo, maxBuffer: 64 << 20})
	await writeFile(stamp, lock)
}

/** Non-web (desktop) vite build into build/editor. */
const buildEditor = async () => {
	const target = join(out, 'editor')
	if (!full && existsSync(join(target, 'editor.html'))) return
	process.env.VITE_HUMANOIT_APP = '1'
	const {build} = await importFrom(join(repo, 'node_modules/vite/dist/node/index.js'))
	process.chdir(repo)
	await build({root: repo, configFile: join(repo, 'vite.config.js'), mode: 'production', logLevel: 'warn',
		build: {outDir: target, emptyOutDir: true}})
	for (const required of ['editor.html', 'hair-solver/solve.html', 'hair-solver/mesh_to_groom.wasm']) {
		if (!existsSync(join(target, required))) throw Error('Editor build is missing ' + required)
	}
}

/** Copies a package and its dependencies into build/repo/node_modules. */
const copyPackage = async (name, stage, seen) => {
	if (seen.has(name)) return
	if (FORBIDDEN_PACKAGES.has(name)) throw Error('A service imports build tool "' + name + '"')
	seen.add(name)
	const source = join(repo, 'node_modules', name)
	await cp(source, join(stage, 'node_modules', name), {recursive: true, dereference: true})
	const manifest = JSON.parse(await readFile(join(source, 'package.json'), 'utf8'))
	for (const dependency of Object.keys(manifest.dependencies ?? {})) await copyPackage(dependency, stage, seen)
}

/** Copies files referenced as new URL('./x', import.meta.url) next to staged modules. */
const copyUrlReferences = async (files, stage) => {
	const pattern = /new URL\((['"])(\.\.?\/[^'"]+)\1,\s*import\.meta\.url\)/g
	for (const file of files.filter((name) => /\.m?js$/.test(name))) {
		const text = await readFile(join(repo, file), 'utf8')
		for (const [, , reference] of text.matchAll(pattern)) {
			const target = relative(repo, resolve(repo, dirname(file), reference))
			if (target.startsWith('..') || !existsSync(join(repo, target))) {
				console.warn('warning: ' + file + ' references missing ' + reference)
				continue
			}
			await cp(join(repo, target), join(stage, target), {recursive: true, dereference: true})
		}
	}
}

/** Traces the services' static import graph and stages those files verbatim. */
const stageRepo = async () => {
	const stage = join(out, 'repo')
	if (!full && existsSync(join(stage, 'services/api-keys.mjs'))) return
	await rm(stage, {recursive: true, force: true})
	const {build} = await importFrom(join(repo, 'node_modules/esbuild/lib/main.js'))
	const result = await build({entryPoints: SERVICE_ENTRIES.map((entry) => join(repo, entry)), absWorkingDir: repo,
		bundle: true, write: false, metafile: true, platform: 'node', format: 'esm', packages: 'external',
		outdir: join(out, 'trace'), logLevel: 'silent'})
	const files = Object.keys(result.metafile.inputs)
	const packages = new Set()
	for (const input of Object.values(result.metafile.inputs)) {
		for (const imported of input.imports) {
			if (!imported.external || imported.path.startsWith('node:')) continue
			const parts = imported.path.split('/')
			packages.add(imported.path.startsWith('@') ? parts.slice(0, 2).join('/') : parts[0])
		}
	}
	for (const file of files) await cp(join(repo, file), join(stage, file), {dereference: true})
	for (const extra of EXTRA_PATHS) await cp(join(repo, extra), join(stage, extra), {recursive: true, dereference: true})
	await copyUrlReferences(files, stage)
	const seen = new Set()
	for (const name of packages) await copyPackage(name, stage, seen)
	// .js files under src/ are ESM; Node needs a package.json with type=module to load them.
	await writeFile(join(stage, 'package.json'), JSON.stringify({private: true, type: 'module'}, null, 2) + '\n')
	console.log('Staged ' + files.length + ' modules and packages: ' + [...seen].join(', '))
}

/** Downloads the pinned Node binary (hash from companion/runtimes.mjs) into build/helpers/node. */
const stageNode = async () => {
	const target = join(out, 'helpers', 'node')
	if (!full && existsSync(target)) return
	const {targets} = await importFrom(join(repo, 'companion/runtimes.mjs'))
	const {sha256: expected} = targets.find((item) => item.platform === 'macos' && item.arch === 'arm64')
	const name = 'node-' + NODE_VERSION + '-darwin-arm64'
	const cache = join(out, 'cache')
	const archive = join(cache, name + '.tar.gz')
	await mkdir(cache, {recursive: true})
	if (!existsSync(archive) || (await sha256(archive)) !== expected) {
		console.log('Downloading ' + name)
		const response = await fetch('https://nodejs.org/dist/' + NODE_VERSION + '/' + name + '.tar.gz',
			{redirect: 'error', signal: AbortSignal.timeout(180000)})
		if (!response.ok) throw Error('Node download failed: HTTP ' + response.status)
		const temp = archive + '.part'
		await pipeline(response.body, createWriteStream(temp))
		if ((await sha256(temp)) !== expected) throw Error('Node checksum mismatch')
		await rename(temp, archive)
	}
	const work = await mkdtemp(join(cache, 'extract-'))
	try {
		await run('tar', ['-xzf', archive, '-C', work, name + '/bin/node'])
		await mkdir(dirname(target), {recursive: true})
		await cp(join(work, name, 'bin/node'), target)
		await chmod(target, 0o755)
	} finally {
		await rm(work, {recursive: true, force: true})
	}
}

const main = async () => {
	await ensureDependencies()
	await buildEditor()
	await stageRepo()
	await stageNode()
}

main().catch((error) => {
	console.error('error: ' + error.message)
	process.exit(1)
})
