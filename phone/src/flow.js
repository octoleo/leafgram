import { check } from './channel.js'

// Stop-and-wait. Keep only the last ciphertext for a reconnect. A duplicate
// request cannot start a second Telegram operation or submit a second proof.
export function flow(channel, { show, send, calculate, fail }) {
  let confirmed = false, closed = false, last, challenge, busy = false, count = 0
  let chain = Promise.resolve()
  const targets = new Set()
  function enqueue(work) {
    chain = chain.then(() => { if (!closed) return work() }).catch(() => {
      if (!closed) fail()
    })
    return chain
  }
  async function reply(text) {
    const frame = await channel.seal(text)
    if (!closed) send(last = frame)
  }
  async function compute(request, password) {
    busy = true
    const key = request.startsWith('K:')
    show(key ? 'preparing' : 'working')
    const response = await calculate(request, password)
    if (closed) return
    check(typeof response === 'string' && response.startsWith(key ? 'K:' : 'P:'))
    await reply(response)
    busy = false
    if (!closed) show(key ? (targets.size > 1 ? 'migrated' : 'scan') : 'finish')
  }
  return {
    ready() {
      if (closed) return
      send(channel.hello)
      if (last) send(last)
    },
    confirm() {
      if (closed || confirmed) return
      confirmed = true
      show('waiting')
      return enqueue(() => reply('OK'))
    },
    receive(frame) {
      return enqueue(async () => {
        const request = await channel.open(frame)
        if (closed || !request) return
        check(confirmed && !challenge && !busy)
        last = null
        if (/^K:[1-5]:[1-9]\d{0,9}$/.test(request)) {
          const dc = request.split(':')[1]
          check(!targets.has(dc) && count === 0)
          targets.add(dc)
          return compute(request)
        }
        check(targets.size > 0 && ++count <= 4 && request.startsWith('P:' + count + ':'))
        challenge = request
        show(count === 1 ? 'password' : 'retry')
      })
    },
    submit(value) {
      if (!challenge || !value || closed) return
      const request = challenge
      challenge = null
      return enqueue(() => compute(request, value))
    },
    close() {
      closed = true
      challenge = last = null
    }
  }
}
