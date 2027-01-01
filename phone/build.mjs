import { build } from 'esbuild'
import { createHash } from 'node:crypto'
import { copyFile, mkdir, rm, readFile, writeFile } from 'node:fs/promises'
import { execFileSync } from 'node:child_process'

const config = Object.fromEntries(execFileSync(process.execPath, ['../tools/phone-config.mjs', '--github-output'],
  { encoding: 'utf8' }).trim().split('\n').filter(Boolean).map(line => line.split('=')))
const relay = config.relay?.replace(/^https:/, 'wss:') || ''
const digest = (data, algo = 'sha256', encoding = 'hex') => createHash(algo).update(data).digest(encoding)
const read = name => readFile(name, 'utf8')
const save = (name, data) => writeFile('dist/' + name, data)
await rm('dist', { recursive: true, force: true })
await mkdir('dist')

async function asset(name, define = {}) {
  const [base, extension] = name.split('.')
  const { outputFiles: [output] } = await build({
    entryPoints: ['src/' + name], bundle: true, platform: 'browser',
    target: ['safari16', 'chrome110', 'firefox115'], define, minify: true,
    write: false, legalComments: 'inline', loader: { '.wasm': 'binary' },
  })
  const path = base + '-' + digest(output.contents).slice(0, 20) + '.' + extension
  await save(path, output.contents)
  return { path, integrity: 'sha384-' + digest(output.contents, 'sha384', 'base64') }
}

const worker = await asset('compute.js')
const page = await asset('main.js', {
  COMPUTE_URL: JSON.stringify('/' + worker.path),
  RELAY_ORIGIN: JSON.stringify(relay),
})
const css = await asset('style.css')
await save('index.html', (await read('src/index.html')).replace('STYLE_PATH', css.path)
  .replace('SCRIPT_PATH', page.path).replace('SCRIPT_INTEGRITY', page.integrity))
await copyFile('../artwork/papergram.png', 'dist/plane.png')
const licenses = ['@mtcute/core', '@mtcute/web', '@mtcute/wasm', '@mtcute/tl-runtime', '@mtcute/file-id',
  '@fuman/net', '@fuman/io', '@fuman/utils', 'long']
await save('licenses.txt', (await Promise.all(licenses.map(async name =>
  name + '\n' + await read('node_modules/' + name + '/LICENSE')))).join('\n\n'))

const telegram = ['pluto', 'venus', 'aurora', 'vesta', 'flora']
  .map(dc => 'wss://' + dc + '.web.telegram.org').join(' ')
const common = "default-src 'none'; frame-ancestors 'none'; form-action 'none'; base-uri 'none'; "
const client = common + "script-src 'self'; worker-src 'self'; style-src 'self'; img-src 'self'; connect-src " +
  (relay || "'self'")
await save('_headers', [
  '/*',
  '  Cache-Control: no-store',
  '  X-Content-Type-Options: nosniff',
  '  X-Frame-Options: DENY',
  '  Cross-Origin-Opener-Policy: same-origin',
  '  Cross-Origin-Resource-Policy: same-origin',
  '  Referrer-Policy: no-referrer',
  '  Permissions-Policy: camera=(), microphone=(), geolocation=(), payment=()',
  '/', '  Content-Security-Policy: ' + client,
  '/index.html', '  Content-Security-Policy: ' + client,
  '/' + worker.path,
  '  Content-Security-Policy: ' + common + "script-src 'wasm-unsafe-eval'; connect-src " + telegram,
  '',
].join('\n'))
