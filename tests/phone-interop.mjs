import assert from 'node:assert/strict'
import { spawn } from 'node:child_process'
import { createECDH, randomBytes, createHmac, createCipheriv, createDecipheriv } from 'node:crypto'
import { once } from 'node:events'
import { createInterface } from 'node:readline'
import { readFile } from 'node:fs/promises'
import { pair } from '../phone/src/channel.js'
import { flow } from '../phone/src/flow.js'
import { proof } from '../phone/src/telegram.js'
import { WebCryptoProvider } from '../phone/node_modules/@mtcute/web/index.js'

const wasm = await WebAssembly.compile(await readFile('phone/node_modules/@mtcute/wasm/mtcute.wasm'))
const hex = s => Buffer.from(s, 'hex')
const text = b => b.toString('hex')
const alter = value => value.slice(0, -1) + (value.at(-1) === '0' ? '1' : '0')

async function exercise(mode) {
  const reader = spawn(process.env.LUA || 'lua', ['tests/support/phone-host.lua', mode],
    { stdio: ['pipe', 'pipe', 'inherit'], timeout: 15000 })
  const completed = once(reader, 'close')
  const curve = createECDH('prime256v1')
  let channel, session, out, screen, calls = 0
  async function command(cmd, ...args) {
    const [a,b,c,d] = args
    switch (cmd) {
      case 'pair': {
        const pub = curve.generateKeys()
        return text(curve.getPrivateKey()).padStart(64, '0') + text(pub)
      }
      case 'random': return text(randomBytes(Number(a)))
      case 'dh':
        curve.setPrivateKey(hex(a))
        return text(curve.computeSecret(hex(b)))
      case 'hmac': return createHmac('sha256', hex(a)).update(hex(b)).digest('hex')
      case 'encrypt': {
        const cipher = createCipheriv('aes-256-gcm', hex(a), hex(b))
        cipher.setAAD(hex(d))
        return text(Buffer.concat([cipher.update(hex(c)), cipher.final(), cipher.getAuthTag()]))
      }
      case 'decrypt': {
        const cipher = createDecipheriv('aes-256-gcm', hex(a), hex(b))
        cipher.setAAD(hex(d))
        cipher.setAuthTag(hex(c).subarray(-16))
        try { return text(Buffer.concat([cipher.update(hex(c).subarray(0,-16)), cipher.final()])) }
        catch { return 'invalid' }
      }
      case 'qr': {
        const link = new URL(a)
        assert.equal(link.search, '')
        channel = await pair(link.hash.slice(1))
        session = flow(channel, {
          show: state => { screen = state },
          send: data => { out = data },
          fail: () => { throw new Error('Unexpected browser failure') },
          calculate: async (request, password) => {
            calls++
            if (request.startsWith('K:')) {
              assert.match(request, /^K:[24]:123$/)
              const dc = request[2]
              return 'K:' + dc + ':' + ('0' + dc).repeat(256)
            }
            assert.equal(password, 'fixture')
            return proof(new WebCryptoProvider({ wasmInput: wasm }), request, password)
          },
        })
        return 'ok'
      }
      case 'hello':
        return mode === 'invalid' ? alter(channel.hello) : channel.hello
      case 'code':
        assert.equal(channel.code, a)
        return 'ok'
      case 'confirm':
        if (mode === 'phone_cancel') return channel.seal('C')
        await session.confirm()
        return mode === 'tamper' ? alter(out) : out
      case 'request': {
        assert.match(a,/^D[0-9a-f]+$/)
        out = null
        await session.receive(a)
        if (screen === 'password' || screen === 'retry') await session.submit('fixture')
        assert(out)
        const response = out, operations = calls
        await session.receive(a)
        session.ready()
        assert.equal(out,response)
        assert.equal(calls,operations)
        return response
      }
      default: throw new Error('Unexpected fixture command')
    }
  }
  try {
    for await (const line of createInterface({ input: reader.stdout })) {
      const answer = await command(...line.split('\t'))
      reader.stdin.write(answer + '\n')
    }
    assert.equal((await completed)[0], 0, mode)
    assert.equal(calls, ({login:1, reconnect:1, migrate:2, password:4})[mode] || 0)
    console.log('Paired reader and browser passed:', mode)
  } finally {
    session?.close()
    if (reader.exitCode === null) reader.kill()
  }
}

for (const mode of ['login','migrate','password','reconnect','cancel','expiry','invalid','tamper','phone_cancel']) {
  await exercise(mode)
}
