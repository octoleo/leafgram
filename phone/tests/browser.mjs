// Exercise the actual optimized scripts and Worker CSP served by workerd.
// The external network is blocked. Only synthetic input is accepted here.
import { chromium } from 'playwright-core'
import { existsSync } from 'node:fs'
import { readdir } from 'node:fs/promises'
import { createECDH, randomBytes } from 'node:crypto'
import assert from 'node:assert/strict'

export async function smokeBrowser(origin) {
  const executablePath = [process.env.CHROME_BIN, '/usr/bin/google-chrome','/usr/bin/chromium','/usr/bin/chromium-browser']
    .find(p => p && existsSync(p))
  assert(executablePath, 'Install Chromium or supply CHROME_BIN')
  const browser = await chromium.launch({ executablePath, headless: true })
  try {
    const page = await browser.newPage({ viewport: { width: 360, height: 740 } })
    const failures = []
    await page.route('**/*', route => route.request().url().startsWith(origin + '/')
      ? route.continue() : route.abort())
    const frames = []
    await page.routeWebSocket('**/*', socket => {
      assert.match(socket.url(), /\/v1\/[a-f0-9]{32}\/phone$/)
      socket.onMessage(frame => frames.push(frame))
      socket.send('!ready')
    })
    page.on('pageerror', error => failures.push(error.message))
    page.on('console', msg => { if (msg.type() === 'error') failures.push(msg.text().slice(0,120)) })
    page.setDefaultTimeout(5000)
    const pub = createECDH('prime256v1').generateKeys().toString('hex')
    const fragment = '1.' + randomBytes(16).toString('hex') + '.' + pub + '.' + randomBytes(32).toString('hex')
    await page.goto(origin + '/#' + fragment)
    await page.locator('#digits').waitFor({ state: 'visible' })
    assert.match(await page.locator('#digits').textContent(),/^\d{6}$/)
    assert.equal(page.url(),origin + '/')
    await page.locator('#yes').click()
    await page.getByText('Confirm on your reader', {exact: true}).waitFor()
    const worker = (await readdir('dist')).find(file => /^compute-.*\.js$/.test(file))
    const reply = await page.evaluate(src => new Promise((resolve, reject) => {
      const w = new Worker('/' + src)
      const timeout = setTimeout(() => reject(new Error('SRP worker timed out')),5000)
      w.onmessage = event => { clearTimeout(timeout); resolve(event.data) }
      w.onerror = event => reject(new Error(event.message))
      w.postMessage({request: 'P:1:3:01:02:' + '42'.repeat(256) + ':0000000000000001',password:'fixture'})
    }),worker)
    assert.match(reply,/^P:[0-9a-f]{512}:[0-9a-f]{64}$/)
    assert.match(frames[0],/^H04/)
    assert.match(frames[1],/^D00000001/)
    assert.equal(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth),true)
    await page.locator('#cancel').click()
    await page.getByText('Pairing closed').waitFor()
    assert.deepEqual(await page.evaluate(async () =>
      [localStorage.length,sessionStorage.length,(await indexedDB.databases()).length]), [0,0,0])
    assert.deepEqual(failures,[])
    console.log('Chromium verified pairing, mobile layout, no persistent state and the bundled SRP worker.')
  } finally {
    await browser.close()
  }
}
