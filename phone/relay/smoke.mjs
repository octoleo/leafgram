import { smokeBrowser } from '../tests/browser.mjs'
// Run only against a local, ephemeral Worker and synthetic messages.
import assert from 'node:assert/strict'
import { once } from 'node:events'
import { randomBytes } from 'node:crypto'
import { unstable_dev } from 'wrangler'
import WebSocket from 'ws'

const dev = await unstable_dev('relay/index.mjs', {
  config: 'relay/wrangler.jsonc',
  local: true, persist: false, logLevel: 'error',
  experimental: { disableDevRegistry: true, disableExperimentalWarning: true, watch: false }
})
const origin = 'http://127.0.0.1:' + dev.port
const url = origin.replace('http:', 'ws:') + '/v1/' + randomBytes(16).toString('hex')
const connections = []
function connect(role, source = role === 'phone' ? origin : undefined) {
  const socket = new WebSocket(url + '/' + role, { origin: source, handshakeTimeout: 4000 })
  connections.push(socket)
  return socket
}
const wait = (ws, event) => once(ws, event, { signal: AbortSignal.timeout(5000) })
async function expectText(socket, expected) {
  const [bytes, binary] = await wait(socket, 'message')
  assert.equal(binary, false)
  assert.equal(bytes.toString(), expected)
}
try {
  await smokeBrowser(origin)
  const health = await fetch(origin + '/health')
  assert.deepEqual(await health.json(), { ok: true, protocol: 1 })
  const page = await fetch(origin + '/')
  assert.equal(page.status, 200)
  assert.match(page.headers.get('Content-Type'), /text\/html/i)

  assert.equal(page.headers.get('X-Content-Type-Options'), 'nosniff')
  assert.equal(page.headers.get('Referrer-Policy'), 'no-referrer')
  assert.ok(page.headers.get('Content-Security-Policy'))

  await assert.rejects(wait(connect('phone', 'https://outside.invalid'), 'open'), /403/)
  const reader = connect('reader')
  await wait(reader, 'open')
  await assert.rejects(wait(connect('reader'), 'open'), /409/)

  const phone = connect('phone')
  await Promise.all([expectText(phone, '!ready'), expectText(reader, '!ready')])
  const hello = 'H04' + randomBytes(96).toString('hex')
  const frame = 'D00000001' + randomBytes(32).toString('hex')
  phone.send(hello)
  await expectText(reader, hello)
  reader.send(frame)
  await expectText(phone, frame)
  reader.close()
  await expectText(phone, '!away')

  const resumed = connect('reader', 'https://inkapp.xteink.com')
  await Promise.all([expectText(phone, '!ready'), expectText(resumed, '!ready')])
  phone.send(frame)
  await expectText(resumed, frame)
  resumed.send('!ready')
  const [code] = await wait(resumed, 'close')
  assert.equal(code, 1008)
  console.log('Local Worker passed asset, routing, reconnect and frame checks.')
} finally {
  for (const socket of connections) socket.terminate()
  await dev.stop()
}
