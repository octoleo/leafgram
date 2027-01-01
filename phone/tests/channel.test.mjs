import { createECDH, randomBytes } from 'node:crypto'
import { test } from 'node:test'
import assert from 'node:assert/strict'
import { flow } from '../src/flow.js'
import { pair } from '../src/channel.js'

test('pairing is attempt-bound, directional, and authenticated', async () => {
  const key = createECDH('prime256v1')
  const link = '1.' + randomBytes(16).toString('hex') + '.' + key.generateKeys().toString('hex') +
    '.' + randomBytes(32).toString('hex')
  const first = await pair(link), second = await pair(link)
  assert.match(first.hello,/^H04[0-9a-f]{192}$/)
  assert.notEqual(first.hello,second.hello)
  assert.match(first.code,/^\d{6}$/)
  const frame = await first.seal('OK')
  assert.match(frame, /^D00000001[0-9a-f]+$/)
  await assert.rejects(first.open(frame))
  await assert.rejects(second.open(frame))
  await assert.rejects(first.open(await first.seal('OK')))
  for (const bad of [link.replace('1.','0.'),link.slice(0,-1),link + '?room=123', '1.' + '00'.repeat(16) + '.04' + '00'.repeat(64) + '.' + '01'.repeat(32)]) {
    await assert.rejects(pair(bad))
  }
})

test('rejects operations before consent and proofs before a key request', async () => {
  for (const confirmed of [true,false]) {
    let failure = 0
    const session = flow({open: async value => value, seal: async value => value}, {
      show() {}, send() {}, calculate() { assert.fail('unexpected operation') }, fail() { failure++ },
    })
    if (confirmed) await session.confirm()
    await session.receive(confirmed ? 'P:1:3:bad':'K:2:123')
    assert.equal(failure,1)
  }
})

test('late output after cancellation cannot be delivered', async () => {
  const { promise,resolve } = Promise.withResolvers()
  const messages = []
  const session = flow({ open: async v => v, seal: async v => v }, {
    show() {}, send: value => messages.push(value), calculate: () => promise, fail: assert.fail,
  })
  await session.confirm()
  const pending = session.receive('K:2:123')
  await new Promise(resolve => setImmediate(resolve))
  session.close()
  resolve('K:2:closed')
  await pending
  assert.deepEqual(messages,['OK'])
})
