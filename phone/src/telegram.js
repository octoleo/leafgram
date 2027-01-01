// Run each operation in a new dedicated Worker. Never open an existing client,
// call an account login method or export a signed-in Telegram session.
import { BaseTelegramClient, MemoryStorage, WebPlatform } from '@mtcute/web'
import { computeSrpParams } from '@mtcute/core/utils.js'
import { bytes, check, hex } from './channel.js'

// Telegram's production group, also pinned by LuaGram. No peer-supplied
// moduli or authentication algorithm selection.
const prime =
  'c71caeb9c6b1c9048e6c522f70f13f73980d40238e3e21c14934d037563d930f' +
  '48198a0aa7c14058229493d22530f4dbfa336f6e0ac925139543aed44cce7c37' +
  '20fd51f69458705ac68cd4fe6b6b13abdc9746512969328454f18faf8c595f64' +
  '2477fe96bb2a941d5bcd1d4ac8cc49880708fa9b378e3c4f3a9060bee67cf9a4' +
  'a4a695811051907e162753b56b0f6b410dba74d8a84b2a14b3144e0ef1284754' +
  'fd17ed950d5965b4b9dd46582db1178d169c6bc465b0d6ff9ca3928fef5b9ae4' +
  'e418fc15e83ebea0f87fa9ff5eed70050ded2849f47bf959d956850ce929851f' +
  '0d8115f635b105ee2e4e15d04b2454bf6f4fadf034b10403119cd8e3b92fcc5b'

const production = ['149.154.175.50', '149.154.167.50', '149.154.175.100', '149.154.167.91', '149.154.171.5']

export function parseChallenge(request) {
  const fields = request.split(':')
  const [kind, attempt, g, salt1, salt2, b, id] = fields
  check(fields.length === 7 && kind === 'P' && /^[1-4]$/.test(attempt) &&
    /^[347]$/.test(g) && /^[a-f0-9]{512}$/.test(b) && /^[a-f0-9]{16}$/.test(id))
  check(salt1.length <= 512 && salt2.length <= 512)
  const margin = 1n << 1984n
  const value = BigInt('0x' + b)
  check(value > margin && value < BigInt('0x' + prime) - margin)
  return {
    currentAlgo: {
      _: 'passwordKdfAlgoSHA256SHA256PBKDF2HMACSHA512iter100000SHA256ModPow',
      salt1: bytes(salt1), salt2: bytes(salt2), g: Number(g), p: bytes(prime)
    },
    srpB: bytes(b),
    // The reader retains the authoritative opaque TL long. The library
    // echoes it without using it in the computation.
    srpId: bytes(id),
  }
}

export async function proof(crypto, request, password) {
  check(typeof password === 'string' && password.length > 0 && password.length <= 1024)
  const params = parseChallenge(request)
  await crypto.initialize()
  const answer = await computeSrpParams(crypto, params, password)
  check(answer.A.length === 256 && answer.M1.length === 32)
  return 'P:' + hex(answer.A) + ':' + hex(answer.M1)
}

export async function freshKey(crypto, request, create = opts => new BaseTelegramClient(opts)) {
  check(/^K:[1-5]:[1-9]\d{0,9}$/.test(request))
  const [, target, application] = request.split(':')
  const dc = Number(target)
  const apiId = Number(application)
  check(apiId <= 0x7fffffff)
  const main = { id: dc, ipAddress: production[dc - 1], port: 443 }
  const storage = new MemoryStorage()
  const platform = new WebPlatform()
  platform.log = () => {}
  const client = create({
    apiId, crypto, storage, platform, disableUpdates: true, logLevel: 0,
    testMode: false,
    defaultDcs: { main, media: { ...main, mediaOnly: true } },
    initConnectionOptions: { deviceModel: 'Papergram Xteink', systemVersion: 'XTApp' },
  })
  let material
  try {
    check(await storage.authKeys.get(dc) == null)
    // A public RPC ensures the fresh, unlinked connection is usable on the
    // requested DC. There is no login request, QR, API hash or user here.
    const reply = await client.call({ _: 'help.getNearestDc' }, { maxRetryCount: 1 })
    check(reply._ === 'nearestDc' && reply.thisDc === dc && !await client.storage.self.fetch())
    const fresh = await storage.authKeys.get(dc)
    check(fresh instanceof Uint8Array && fresh.length === 256 && fresh.some(x => x))
    material = fresh.slice()
  } finally {
    await client.destroy()
    await storage.authKeys.deleteAll()
  }
  const response = 'K:' + dc + ':' + hex(material)
  material.fill(0)
  return response
}
