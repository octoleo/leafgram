import assert from 'node:assert/strict'
import test from 'node:test'
import worker, { admit, attach, depart, expire, forward } from './relay.mjs'

const origin = 'https://pair.example'
const id = 'ab'.repeat(16)
const prefix = '/v1/' + id + '/'
const hello = 'H04' + 'ef'.repeat(96)
const frame = 'D00000001' + 'ab'.repeat(17)
const maxFrame = 'D00000040' + 'cd'.repeat(2016)
const req = (path, source, opts = {}) => new Request(origin + path, {
  headers: { Upgrade: 'websocket', ...(source && { Origin: source }), Cookie: 'private=1' },
  ...opts
})

function bindings() {
  const events = []
  return {
    events,
    PER_SOURCE: { limit: async () => ({ success: true }) },
    PER_LOCATION: { limit: async () => ({ success: true }) },
    ROOMS: {
      idFromName: name => name,
      get: name => ({
        fetch: async (url, init) => {
          events.push({ name, url, init })
          return new Response(null, { status: 204 })
        }
      })
    }
  }
}

test('health and invalid upgrades never allocate rooms', async () => {
  const env = bindings()
  const health = await worker.fetch(req('/health'), env)
  assert.deepEqual(await health.json(), { ok: true, protocol: 1 })
  assert.equal(health.headers.get('cache-control'), 'no-store')
  const cases = [
    [req(prefix + 'reader', undefined, { method: 'POST' }), 405],
    [req(prefix + 'phone', undefined, { headers: {} }), 426],
    [req(prefix + 'reader?data=x'), 400],
    [req('/v1/' + id.toUpperCase() + '/reader'), 404],
    [req('/v1/' + id.slice(1) + '/reader'), 404],
    [req(prefix + 'third'), 404],
    [req(prefix + 'phone'), 403],
    [req(prefix + 'phone', 'null'), 403],
    [req(prefix + 'phone', origin + '.elsewhere'), 403],
    [req(prefix + 'reader', 'https://other.example'), 403],
    [req(prefix + 'reader', 'https://inkapp.xteink.com.example'), 403],
    [req(prefix + 'phone', 'https://inkapp.xteink.com'), 403],
    [new Request('http://pair.example' + prefix + 'reader', { headers: { Upgrade: 'websocket' } }), 403]
  ]
  for (const [input, status] of cases) assert.equal((await worker.fetch(input, env)).status, status)
  assert.deepEqual(env.events, [])
})

test('only role reaches object, helper origin can be isolated', async () => {
  const env = bindings()
  const status = async (role, from) => (await worker.fetch(req(prefix + role, from), env)).status
  assert.equal(await status('reader'), 204)
  assert.equal(await status('reader', origin), 204)
  assert.equal(await status('reader', 'https://inkapp.xteink.com'), 204)
  assert.equal(await status('phone', origin), 204)
  env.HELPER_ORIGIN = 'https://independent.example'
  assert.equal(await status('phone', origin), 403)
  assert.equal(await status('phone', env.HELPER_ORIGIN), 204)
  assert.deepEqual(env.events, ['reader', 'reader', 'reader', 'phone', 'phone'].map(role => ({
    name: id, url: 'https://pair.internal/' + role, init: { headers: { Upgrade: 'websocket' } }
  })))
})

test('limit before allocating and fail closed on binding errors', async () => {
  for (const key of ['PER_LOCATION', 'PER_SOURCE']) {
    const env = bindings()
    env[key].limit = async () => ({ success: false })
    assert.equal((await worker.fetch(req(prefix + 'reader'), env)).status, 429)
    env[key].limit = async () => { throw Error('private details') }
    const error = await worker.fetch(req(prefix + 'reader'), env)
    assert.equal(error.status, 503)
    assert.equal(await error.text(), '')
    assert.deepEqual(env.events, [])
  }
})

function room() {
  let deadline = null
  const sockets = []
  const state = {
    storage: {
      getAlarm: async () => deadline,
      setAlarm: async value => { deadline = value }
    },
    acceptWebSocket(socket, [role]) { sockets.push({ socket, role }) },
    getWebSockets(role) {
      return sockets.filter(entry => !role || entry.role === role).map(entry => entry.socket)
    }
  }
  return state
}

async function join(state, role) {
  const until = await admit(state, role)
  assert.equal(typeof until, 'number')
  let attachment
  const socket = {
    inbox: [], readyState: 1,
    serializeAttachment(value) { attachment = structuredClone(value) },
    deserializeAttachment() { return structuredClone(attachment) },
    send(data) { this.inbox.push(data) },
    close(code) { this.code ??= code; this.readyState = 2 }
  }
  attach(state, role, socket, until)
  return socket
}

test('phone may arrive first, reconnects preserve the deadline, no queued payloads', async () => {
  const state = room()
  const phone = await join(state, 'phone')
  const until = await state.storage.getAlarm()
  forward(state, phone, frame)
  const reader = await join(state, 'reader')
  assert.equal((await admit(state, 'phone')).status, 409)
  assert.equal((await admit(state, 'reader')).status, 409)
  forward(state, phone, hello)
  forward(state, phone, maxFrame)
  assert.deepEqual(reader.inbox, ['!ready', hello, maxFrame])
  assert.deepEqual(phone.deserializeAttachment(), { role: 'phone', until, count: 3 })
  depart(state, reader)
  forward(state, phone, frame)
  const next = await join(state, 'reader')
  depart(state, reader)
  forward(state, reader, maxFrame)
  forward(state, next, frame)
  assert.deepEqual(phone.inbox, ['!ready', '!away', '!ready', frame])
  assert.deepEqual(next.inbox, ['!ready'])
  depart(state, next)
  depart(state, phone)
  assert.deepEqual((await join(state, 'reader')).inbox, [])
  assert.deepEqual((await join(state, 'phone')).inbox, ['!ready'])
  assert.equal(await state.storage.getAlarm(), until)
})

test('reserved controls, binary, malformed and oversized frames rejected before delivery', async () => {
  for (const data of [
    '!away', '!ready', '', 'line\n', 'π', '\x7f', new ArrayBuffer(1), 'a'.repeat(4097),
    'plaintext', hello, frame.slice(0, -1), maxFrame + '00', frame.replace('1', '0'),
    maxFrame.replace('40', '41'), frame.toUpperCase()
  ]) {
    const state = room()
    const reader = await join(state, 'reader')
    const phone = await join(state, 'phone')
    forward(state, reader, data)
    assert.equal(reader.code, data.length === 4097 ? 1009 : 1008)
    assert.deepEqual(phone.inbox, ['!ready'])
  }
  const state = room()
  const phone = await join(state, 'phone')
  for (let i = 0; i < 97; i++) forward(state, phone, frame)
  assert.equal(phone.code, 1008)
})

test('deadline is enforced even if an alarm is delayed or retried', async t => {
  t.mock.timers.enable({ apis: ['Date'], now: 1000 })
  const state = room()
  const reader = await join(state, 'reader')
  assert.equal(await state.storage.getAlarm(), 181000)
  t.mock.timers.tick(179999)
  const phone = await join(state, 'phone')
  await expire(state) // stale alarm while the current one is still scheduled
  assert.equal(reader.readyState, 1)
  t.mock.timers.tick(1)
  assert.equal((await admit(state, 'reader')).status, 410)
  forward(state, reader, frame)
  assert.equal(reader.code, 4001)
  assert.deepEqual(phone.inbox, ['!ready'])
  await state.storage.setAlarm(null) // consumed by runtime
  await expire(state)
  assert.equal(phone.code, 4001)
  // A new room generation cannot receive queued events from stale peers.
  const newReader = await join(state, 'reader')
  forward(state, phone, frame)
  assert.deepEqual(newReader.inbox, [])
})
