import test from 'node:test'
import assert from 'node:assert/strict'
import { readFile } from 'node:fs/promises'
import { MemoryStorage, WebCryptoProvider } from '@mtcute/web'
import { parseChallenge, proof, freshKey } from '../src/telegram.js'

const wasm = await WebAssembly.compile(await readFile(new URL(import.meta.resolve('@mtcute/wasm/mtcute.wasm'))))
const input = 'P:1:3:01:02:' + '42'.repeat(256) + ':0000000000000001'

test('SRP: real WebAssembly and Web Crypto match LuaGram’s published offline fixture', async () => {
  // Same test as octoleo/luagram tests/srp.lua. No credentials or network.
  const provider = new WebCryptoProvider({ wasmInput: wasm })
  provider.randomBytes = length => new Uint8Array(length).fill(255)
  const b = '007172064433a49df47ee24ed1ec32b7ef39b54b011af11c55087b807ecbb1d8' +
    '312863e4cd4c40afe2b4a817334bce44eb42d8bd6cbdfc6df9b0fa79881c12d9' +
    '9d07a093a884d72f3e491baeaa840360b2297d66cc4680057218e3da6744797a' +
    'ff14cbdcda951015b41335824ebfe0d3c1b09229731abc62bd60a727557b30a6' +
    '91c2446cb2bf2efc7b5dd5ea80d428492209f8c043310c0636bb00825e022ed2' +
    '16f59cb20f3d3fa7c5aa2f310b1f0ce55c28f5aa2d8330f80078c8d5a20a9e85' +
    '60b12fdd39d19d6d6e9b587f9452694aac9e947fca1b47b00c58df08b23872f4' +
    '4a9234ffd523afacce6f0854449625fbb1a40e33fc6131f26306c35b40848860'
  const request = ['P','1','3','00ff'.repeat(56),Buffer.from('0123456789abcdef').toString('hex'),b,'ff31323334353637'].join(':')
  const response = await proof(provider, request, 'Süß 🍃')
  assert.match(response, /^P:[0-9a-f]{512}:d849d29d088bce0daeef93e91187b1b5539b430e7ca634838fdd82ddaec5d4ff$/)
})

test('SRP rejects unknown group, attempts, malformed salts and server values', () => {
  assert.equal(parseChallenge(input).srpB.length,256)
  for (const bad of [input.slice(0,-1),input.replace(':1:',':5:'),input.replace(':3:',':6:'),
    input.replace(':01:',':0:'),input.replace(':01:',':'+ 'ff'.repeat(257) + ':'),
    input.replace('42'.repeat(256),'00'.repeat(256)),input.replace('42'.repeat(256),'ff'.repeat(256))]) {
    assert.throws(() => parseChallenge(bad))
  }
})

test('only a new unlinked production connection is eligible, always destroyed before delivery', async () => {
  const stores = new Set()
  for (const scenario of ['ok','wrongDc','wrongLength','linked','offline','failedShutdown']) {
    let destroyed = false
    const result = freshKey({}, 'K:4:123', options => {
      assert(options.storage instanceof MemoryStorage)
      assert(!stores.has(options.storage))
      stores.add(options.storage)
      assert.equal(options.apiHash, undefined)
      assert.equal(options.apiId, 123)
      assert.equal(options.testMode, false)
      assert.equal(options.disableUpdates, true)
      assert.equal(options.defaultDcs.main.id,4)
      return {
        storage: { self: { fetch: async () => scenario === 'linked' ? { userId: 1 } : null } },
        async call(rpc) {
          assert.deepEqual(rpc,{ _: 'help.getNearestDc' })
          if (scenario === 'offline') throw Error('offline')
          await options.storage.authKeys.set(4, new Uint8Array(scenario === 'wrongLength' ? 128 : 256).fill(7))
          return { _: 'nearestDc', thisDc: scenario === 'wrongDc' ? 1 : 4 }
        },
        async destroy() {
          destroyed = true
          if (scenario === 'failedShutdown') throw Error('failed')
        }
      }
    })
    if (scenario === 'ok') assert.equal(await result,'K:4:' + '07'.repeat(256))
    else await assert.rejects(result)
    assert(destroyed)
  }
  for (const msg of ['K:0:1', 'K:6:123','K:2:0','K:2:2147483648','K:1:123:secret']) {
    await assert.rejects(freshKey({},msg), /Invalid pairing data/)
  }
})
