// Paired with app/phone_channel.lua. Never log the fragment or derive a
// credential from the visible six-digit comparison code.
const enc = new TextEncoder()
const dec = new TextDecoder('utf-8', { fatal: true })
export const hex = bytes => Array.from(bytes, b => b.toString(16).padStart(2, '0')).join('')
export function check(ok) {
  if (!ok) throw new Error('Invalid pairing data')
}
export function bytes(s) {
  check(/^(?:[a-f0-9]{2})+$/.test(s))
  return Uint8Array.from(s.match(/../g), pair => parseInt(pair, 16))
}
export async function pair(fragment) {
  check(/^1\.[0-9a-f]{32}\.04[0-9a-f]{128}\.[0-9a-f]{64}$/.test(fragment))
  const [version, room, reader, secret] = fragment.split('.')
  const { subtle } = crypto
  const curve = { name: 'ECDH', namedCurve: 'P-256' }
  const local = await subtle.generateKey(curve, false, ['deriveBits'])
  const peer = await subtle.importKey('raw', bytes(reader), curve, false, [])
  const pub = hex(new Uint8Array(await subtle.exportKey('raw', local.publicKey)))
  const transcript = 'Papergram/' + [version, room, reader, pub].join('.')
  const auth = await subtle.importKey('raw', bytes(secret), { name: 'HMAC', hash: 'SHA-256' }, false, ['sign'])
  const mac = await subtle.sign('HMAC', auth, enc.encode(transcript))
  const dh = await subtle.deriveBits({ name: 'ECDH', public: peer }, local.privateKey, 256)
  const base = await subtle.importKey('raw', dh, 'HKDF', false, ['deriveBits', 'deriveKey'])
  new Uint8Array(dh).fill(0)
  const scope = label => ({
    name: 'HKDF', hash: 'SHA-256', salt: bytes(secret), info: enc.encode(transcript + '/' + label),
  })
  const key = (name, use) => subtle.deriveKey(scope(name), base, { name: 'AES-GCM', length: 256 }, false, [use])
  const send = await key('phone', 'encrypt')
  const recv = await key('reader', 'decrypt')
  const compare = new Uint8Array(await subtle.deriveBits(scope('compare'), base, 24))
  const code = String(parseInt(hex(compare), 16) % 1000000).padStart(6, '0')
  let rx = 0, tx = 0
  const number = n => n.toString(16).padStart(8, '0')
  function meta(role, seq) {
    return {
      name: 'AES-GCM',
      iv: bytes('0000000000000000' + seq),
      additionalData: enc.encode(transcript + '/' + role + '/' + seq),
    }
  }
  return {
    code, room, hello: 'H' + pub + hex(new Uint8Array(mac)),
    async seal(text) {
      const data = enc.encode(text)
      check(tx < 64 && data.length && data.length <= 2000)
      const seq = number(++tx)
      const ct = await subtle.encrypt(meta('phone', seq), send, data)
      return 'D' + seq + hex(new Uint8Array(ct))
    },
    async open(message) {
      check(typeof message === 'string' && message.length >= 43 && message.length <= 4096 &&
        /^D[0-9a-f]+$/.test(message))
      const seq = message.slice(1, 9)
      const n = parseInt(seq, 16)
      check(n >= 1 && n <= 64)
      if (n <= rx) return null
      check(n === rx + 1)
      const plain = await subtle.decrypt(meta('reader', seq), recv, bytes(message.slice(9)))
      check(plain.byteLength > 0 && plain.byteLength <= 2000)
      rx = n
      return dec.decode(plain)
    },
  }
}
