// The worker is blind to the encrypted protocol. A room is a routing label,
// never a credential. Peers must authenticate each other independently.
const path = /^\/v1\/([0-9a-f]{32})\/(phone|reader)$/
const lifetime = 180_000
const open = 1
const headers = { 'cache-control': 'no-store', 'x-content-type-options': 'nosniff' }

function reject(status) {
  return new Response(null, { status, headers })
}

export default {
  async fetch(request, env) {
    const url = new URL(request.url)
    if (request.method !== 'GET') return reject(405)
    if (url.search) return reject(400)
    if (url.pathname === '/health') {
      return Response.json({ ok: true, protocol: 1 }, { headers })
    }
    const match = path.exec(url.pathname)
    if (!match) return reject(404)
    if (url.protocol !== 'https:' && !(url.protocol === 'http:' && url.hostname === '127.0.0.1')) {
      return reject(403)
    }
    if (request.headers.get('Upgrade')?.toLowerCase() !== 'websocket') return reject(426)
    const [, id, role] = match
    const origin = request.headers.get('Origin')
    if (role === 'phone') {
      if (origin !== (env.HELPER_ORIGIN || url.origin)) return reject(403)
    } else if (origin !== null && origin !== url.origin && origin !== 'https://inkapp.xteink.com') {
      return reject(403)
    }

    // These limits are local to a Cloudflare location. Rate-limit before
    // allocating a room. Strip identifying headers at the object boundary.
    try {
      const ip = request.headers.get('CF-Connecting-IP') || 'unknown'
      if (!(await env.PER_SOURCE.limit({ key: ip })).success ||
          !(await env.PER_LOCATION.limit({ key: 'pair' })).success) return reject(429)
      const room = env.ROOMS.get(env.ROOMS.idFromName(id))
      return await room.fetch('https://pair.internal/' + role, {
        headers: { Upgrade: 'websocket' }
      })
    } catch {
      return reject(503)
    }
  }
}

function active(state, role) {
  return state.getWebSockets(role).find(socket => socket.readyState === open)
}

function opposite(role) {
  return role === 'phone' ? 'reader' : 'phone'
}

// The alarm is the only persistent state. Never extend the deadline on a
// reconnect. The storage input gate serializes arrivals during these awaits.
export async function admit(state, role) {
  let until = await state.storage.getAlarm()
  if (until === null) {
    until = Date.now() + lifetime
    await state.storage.setAlarm(until)
  }
  if (until <= Date.now()) return reject(410)
  if (active(state, role)) return reject(409)
  return until
}

function close(socket, code) {
  try { socket.close(code) } catch { /* already disconnected */ }
}

function send(socket, data) {
  try {
    socket.send(data)
    return true
  } catch {
    close(socket, 1011)
    return false
  }
}

export function attach(state, role, socket, until) {
  state.acceptWebSocket(socket, [role])
  socket.serializeAttachment({ role, until, count: 0 })
  const other = active(state, opposite(role))
  if (other && other.deserializeAttachment().until === until && send(other, '!ready')) {
    send(socket, '!ready')
  }
}

// Only the v1 public handshake and sealed envelopes belong here. This check
// prevents accidental plaintext forwarding. Authentication stays at the peers.
function envelope(role, data) {
  if (role === 'phone' && data.length === 195 && /^H04[0-9a-f]{192}$/.test(data)) return true
  // D + 8 hex sequence digits + hex of 1..2000 plaintext bytes and a 16-byte tag.
  if (data.length < 43 || data.length > 4041 || data.length % 2 !== 1 || !/^D[0-9a-f]+$/.test(data)) {
    return false
  }
  const sequence = parseInt(data.slice(1, 9), 16)
  return sequence > 0 && sequence <= 64
}

export function forward(state, socket, data) {
  if (socket.readyState !== open) return
  const meta = socket.deserializeAttachment()
  if (Date.now() >= meta.until) return close(socket, 4001)
  if (typeof data !== 'string') return close(socket, 1008)
  if (data.length > 4096) return close(socket, 1009)
  if (!envelope(meta.role, data) || ++meta.count > 96) return close(socket, 1008)
  socket.serializeAttachment(meta)
  const other = active(state, opposite(meta.role))
  // Dropping while the peer is away is deliberate. Only endpoints may
  // retain or retransmit sealed application data on the next !ready.
  if (other && other.deserializeAttachment().until === meta.until) send(other, data)
}

export function depart(state, socket) {
  const { role, until } = socket.deserializeAttachment()
  close(socket, 1000)
  // Do not report a stale close after a replacement has already paired.
  if (active(state, role) || Date.now() >= until) return
  const other = active(state, opposite(role))
  if (other && other.deserializeAttachment().until === until) send(other, '!away')
}

export async function expire(state) {
  // A delayed retry of an earlier alarm cannot terminate a new generation.
  if (await state.storage.getAlarm() !== null) return
  for (const socket of state.getWebSockets()) close(socket, 4001)
}
