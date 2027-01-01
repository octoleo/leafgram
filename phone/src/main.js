import { pair } from './channel.js'
import { flow } from './flow.js'

const messages = {
  start: ['Sign in on your reader', 'Open Papergram on your Xteink. Choose Sign in with phone, then scan the pairing code using your phone camera.'],
  connect: ['Connecting to your reader', 'Keep Papergram open on your Xteink.'],
  confirm: ['Check the six digits', 'Compare the number below with your own reader. Confirm on both screens only if they match.'],
  waiting: ['Confirm on your reader', 'Choose Codes match on the reader to start the secure connection.'],
  preparing: ['Preparing the connection', 'Keep this tab open while your phone sets up a fresh connection to Telegram.'],
  scan: ['Scan in Telegram', 'When a new code appears on the reader, open Telegram → Settings → Devices → Link Desktop Device. Scan the reader and return to this tab.'],
  migrated: ['Continue on the reader', 'Telegram redirected this sign-in. Return to Papergram and follow the instructions there. Only scan again if the reader displays a fresh Telegram code.'],
  password: ['Two-step verification', 'Continue only if your own reader asks for a password after you approved Papergram in Telegram. This page computes a proof on this phone.'],
  retry: ['Try your password again', 'Telegram needs another proof. Check your two-step password and confirm the reader is still asking for it.'],
  working: ['Checking your password', 'Keep this tab open. Only an encrypted proof goes to your reader.'],
  finish: ['Check your reader', 'Confirm your account on your Xteink. When the inbox opens, close this tab.'],
  complete: ['Pairing closed', 'You can close this tab. If your reader is still waiting, cancel there too. Check Telegram Devices for any incomplete sign-in.'],
  expired: ['Pairing has ended', 'If the inbox opened, you’re done. Otherwise check Telegram → Devices for an unfinished sign-in and start again on the reader.'],
  failed: ['Connection interrupted', 'Cancel on the reader. Check Telegram → Devices for an incomplete sign-in before starting again.'],
}

const el = id => document.getElementById(id)
let channel, session, socket, task, reconnect, expire, deadline, attempts = 0, ended = false
const isLive = () => !ended && Date.now() < deadline
function show(step) {
  if (ended && !['expired', 'failed', 'complete'].includes(step)) return
  const password = step === 'password' || step === 'retry'
  el('step').textContent = ['scan', 'finish', 'working'].includes(step) || password ? 'TELEGRAM' : 'DEVICE PAIRING'
  el('title').textContent = messages[step][0]
  el('message').textContent = messages[step][1]
  el('compare').hidden = step !== 'confirm'
  el('form').hidden = !password
  el('cancel').hidden = !channel || ended
  el('cancel').textContent = ['finish', 'scan', 'migrated'].includes(step) ? 'My inbox is open · Finish' : 'Cancel pairing'
  if (!password) el('password').value = ''
  if (step === 'confirm') el('digits').textContent = channel.code
  else el('digits').textContent = ''
}

function close(step) {
  if (ended) return
  ended = true
  clearTimeout(reconnect)
  clearTimeout(expire)
  session?.close()
  task?.cancel()
  const peer = socket
  if (peer?.readyState === WebSocket.OPEN && channel && (step === 'failed' || step === 'complete')) {
    // Best effort only. When Telegram owns the reader's socket the only
    // available cancellation is on the reader, with its own bounded expiry.
    const force = setTimeout(() => peer.close(), 500)
    channel.seal(step === 'failed' ? 'E' : 'C').then(frame => {
      if (peer.readyState === WebSocket.OPEN) peer.send(frame)
    }).catch(() => {}).finally(() => { clearTimeout(force); peer.close() })
  } else peer?.close()
  channel = session = socket = task = null
  el('network').hidden = true
  show(step)
}

function send(frame) {
  if (isLive() && socket?.readyState === WebSocket.OPEN) socket.send(frame)
}

function calculate(request, password) {
  return new Promise((resolve, reject) => {
    if (!isLive()) return reject()
    const worker = new Worker(COMPUTE_URL)
    let settled = false
    function finish(result) {
      if (settled) return
      settled = true
      clearTimeout(timeout)
      worker.terminate()
      task = null
      if (result && isLive()) resolve(result)
      else reject()
    }
    const timeout = setTimeout(() => finish(), 30000)
    task = { cancel: () => finish() }
    worker.onmessage = event => finish(event.data)
    worker.onerror = event => { event.preventDefault(); finish() }
    worker.onmessageerror = () => finish()
    worker.postMessage({ request, password })
  })
}

function connect() {
  clearTimeout(reconnect)
  if (!isLive()) return close('expired')
  const relay = RELAY_ORIGIN || 'wss://' + location.host
  const peer = new WebSocket(relay + '/v1/' + channel.room + '/phone')
  socket = peer
  peer.onopen = () => {
    if (peer === socket) el('network').hidden = true
  }
  peer.onmessage = ({ data }) => {
    if (peer !== socket) return
    if (!isLive()) return close('expired')
    if (data === '!away') return // Reader uses this same slot for Telegram.
    if (data === '!ready') {
      attempts = 0
      session.ready()
      if (el('title').textContent === messages.connect[0]) show('confirm')
      return
    }
    if (typeof data !== 'string' || data.length > 4096) return close('failed')
    session.receive(data)
  }
  peer.onclose = event => {
    if (socket !== peer || ended) return
    socket = null
    if (!isLive() || event.code === 4001) return close('expired')
    if (++attempts > 7 || [1008, 1009].includes(event.code)) return close('failed')
    el('network').hidden = false
    reconnect = setTimeout(connect, Math.min(4000, 250 * 2 ** attempts))
  }
}

async function start() {
  let fragment = location.hash.slice(1)
  if (!fragment && !location.search) return show('start')
  const bad = !!location.search || !window.isSecureContext || window.top !== window
  history.replaceState(null, '', '/')
  if (bad || !globalThis.crypto?.subtle || !globalThis.WebAssembly) return close('failed')
  deadline = Date.now() + 180000
  expire = setTimeout(() => close('expired'), 180000)
  show('connect')
  const paired = await pair(fragment)
  fragment = ''
  if (!isLive()) return close('expired')
  channel = paired
  session = flow(channel, { show, calculate, send, fail: () => close('failed') })
  el('cancel').hidden = false
  connect()
}

el('yes').onclick = () => { if (isLive()) session?.confirm() }
el('cancel').onclick = () => close('complete')
el('form').onsubmit = event => {
  event.preventDefault()
  if (isLive()) session?.submit(el('password').value)
  else close('expired')
  el('password').value = ''
}
addEventListener('pagehide', () => close('expired'))
document.addEventListener('visibilitychange', () => {
  if (document.hidden || !channel || ended) return
  if (!isLive()) return close('expired')
  if (!socket || socket.readyState >= WebSocket.CLOSING) connect()
})
start().catch(() => close('failed'))
