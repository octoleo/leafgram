import { DurableObject } from 'cloudflare:workers'
import { admit, attach, depart, expire, forward } from './relay.mjs'

export { default } from './relay.mjs'

// Keep the runtime-specific upgrade here. Rate limiting and the only public
// route live in the Worker. This object receives neither user URLs nor headers.
export class PairRoom extends DurableObject {
  async fetch(request) {
    const role = new URL(request.url).pathname.slice(1)
    if (role !== 'phone' && role !== 'reader') return new Response(null, { status: 400 })
    const until = await admit(this.ctx, role)
    if (until instanceof Response) return until
    const [client, server] = Object.values(new WebSocketPair())
    attach(this.ctx, role, server, until)
    return new Response(null, { status: 101, webSocket: client })
  }

  webSocketMessage(socket, data) { forward(this.ctx, socket, data) }
  webSocketClose(socket) { depart(this.ctx, socket) }
  webSocketError(socket) { depart(this.ctx, socket) }
  alarm() { return expire(this.ctx) }
}
