import { WebCryptoProvider } from '@mtcute/web'
import wasm from '@mtcute/wasm/mtcute.wasm'
import { freshKey, proof } from './telegram.js'

self.onmessage = async ({ data }) => {
  self.onmessage = null
  try {
    const provider = new WebCryptoProvider({ wasmInput: await WebAssembly.compile(wasm) })
    const result = data.request.startsWith('K:')
      ? await freshKey(provider, data.request)
      : await proof(provider, data.request, data.password)
    self.postMessage(result)
  } catch {
    self.postMessage(null)
  } finally {
    self.close()
  }
}
