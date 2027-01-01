# Phone-assisted sign-in

This is an optional way to link a new Xteink installation to an existing Telegram account. Read the [user instructions](reader.md) or the [Cloudflare deployment guide](cloudflare.md) first. The app, phone helper and relay are versioned together here. LuaGram remains the direct Telegram client. The shared library needs no Cloudflare configuration or coordinated release.

## Division of responsibility

1. On an explicit request the reader draws a local pairing QR. No Telegram key calculation or token request needs to finish before this first scan. The welcome screen does no prewarming when the helper is configured.
2. The phone opens a static HTTPS page. Both endpoints derive independent sending and receiving keys and display the same six digits. The user checks them on both devices. This scan is separate from Telegram approval.
3. In a disposable Web Worker, the browser creates a **fresh, unauthenticated** production connection using [mtcute](https://github.com/mtcute/mtcute). Its only explicit Telegram RPC is the public [help.getNearestDc](https://core.telegram.org/method/help.getNearestDc). It uses the requested DC and verifies the answering DC. The nearest DC in the reply does not determine the destination. No API hash or existing session is available to the helper. Storage is explicitly in memory.
4. The browser destroys the Telegram client before returning the unlinked connection key. The dedicated worker exits. The browser seals the result for the reader. The reader waits for relay socket closure, starts its own LuaGram transport and uses the normal authenticated server-salt correction and retry path. No QR or account login request has been sent yet.
5. The reader alone calls [auth.exportLoginToken](https://core.telegram.org/api/qr-login), draws the second QR and processes Telegram approval. A migration asks for a distinct fresh key on the destination DC before importing the token. One-use imports are never automatically replayed. If Telegram reports expiry, the reader can issue a new QR. Return promptly to the original browser tab after approval so the phone can continue to help.
6. If Telegram asks for a password, the reader fetches the [SRP parameters](https://core.telegram.org/api/srp), checks the supported algorithm, group and public value, and requests the proof through the encrypted link. The password stays in the phone browser. The worker uses native Web Crypto PBKDF2 and the pinned mtcute SRP implementation. The reader binds the response to its outstanding Telegram challenge. Only the reader submits auth.checkPassword. A retry obtains fresh parameters. The pairing caps proof submissions at four.
7. The reader checks Telegram’s authenticated self user, displays the account for confirmation and closes the pairing. It encrypts the session with its own local vault key and verifies readback. A failed or cancelled authorization may require revocation under Telegram → Devices. The helper has no inbox connection or access to the local vault.

The design deliberately avoids copying an already signed-in session between two active Telegram clients. The phone handles the exact fresh key that later becomes authorized. A malicious copy of that key would be a full account credential after sign-in. Do not assume that generating it before the scan makes the phone untrusted.

## Pairing and failure handling

The v1 QR contains a random 128-bit room, an ephemeral reader P-256 public key and a random 256-bit secret in the URL fragment. The browser removes that fragment from the address bar before opening a WebSocket. The room alone is visible in the relay path. QR scanner history, screenshots, synced history, clipboard data and unsafe embedded browsers can still expose the link. Treat the entire QR as private.

The phone authenticates its ephemeral public key with HMAC-SHA256 over the versioned transcript. Both sides combine ECDH and the QR secret with HKDF-SHA256. Distinct labels bind the two AES-256-GCM keys and comparison digits to the room and both public keys. The digits are a human check and never used as an encryption key. Direction and strict per-direction sequence numbers are authenticated. Each direction uses unique 96-bit counter nonces for the lifetime of its ephemeral key. Unknown message shapes, sequence gaps or failed authentication abort the attempt. Previously accepted sequences cannot trigger another operation. Only the last sealed frame may be retransmitted. This application protocol needs independent security review before a broad rollout.

One hibernating Durable Object manages two sockets and an expiry alarm. No payload queue, account database or persistent session store is needed. The relay can observe timing, sizes, IP addresses, public handshake material and opaque room IDs. It can block delivery. It has no channel decryption key. Server controls only signal connectivity. They cannot approve a pairing, submit a password or authorize an account.

XTApp allows only one WebSocket at a time. The reader pauses idle Telegram I/O when requesting phone work and waits for socket closure at each switch. A short HTTPS route probe sends only a public hello. The actual private operation is never used for route testing. The reader has an independent 180-second pairing deadline. The phone can be suspended in Telegram. The helper retries dropped sockets with bounded backoff while its state survives. Tab destruction, a reload or timeout requires a new pairing. A lost cancel message cannot override the reader deadline. Account confirmation has its own one-minute timeout. No background pairing or unbounded retries are permitted.

## Trust and release checks

The page publisher and browser are trusted participants. Control of the HTML, JavaScript or WebAssembly can change how keys and passwords are handled. Same-origin deployment is operationally convenient and places that trust in Cloudflare and the deployment pipeline. Independent static hosting can isolate compromise of the relay. A claim that even the publisher cannot access secrets would require an independently verified client or reader-only sign-in. Browser memory erasure cannot be guaranteed. Keep the standalone option available.

Automated checks include a real 32-bit Lua reader communicating with browser Web Crypto through synthetic host bindings, real LuaGram TL messages and simulated Telegram replies. Tests cover consent, tampering, replay, migration, expiration, disconnect, cancellation and incorrect-password retries. The phone checks the independent LuaGram SRP vector. Real Chromium exercises the built page, content security policy and WebAssembly worker. Local workerd checks WebSocket routing, role isolation, origin enforcement, reconnection and headers. The Telegram connection tests use a simulated public RPC. These checks cannot confirm live Telegram acceptance or e-ink performance.

For physical qualification use dedicated accounts and builds of the same commit. Record elapsed times and coarse result codes only. Do not log URLs, pairing frames, Telegram QR contents, passwords, session bytes or identifiers.

| Check | Required result |
| --- | --- |
| X4 Classic and X4 Pro with iOS Safari and Android Chrome | Both codes readable, controls reachable, no memory-limit warning and no automatic fallback to slow on-reader calculation. |
| Same DC and redirected account, 2FA off and on | Each scan yields the correct identity, only one new Telegram authorization per reader, wrong password and expired QR recover. |
| App switch, phone on cellular, Wi-Fi interruption, reload, cancellation | Recover within the deadline or show bounded failure. Inspect Telegram Devices and revoke any unfinished sign-in. No duplicate or overwritten vault. |
| Restart after login with relay unavailable | Direct chats, PIN, standby, sign-out, revocation and the reader-only path still work. |
| Verify the privacy boundary | Inspect isolated test traffic with synthetic markers. No secrets in server logs or browser storage. Confirm the published assets match the reviewed build. |

Provisional p95 targets are two seconds for the local pairing QR, five seconds from verified pairing to the first Telegram QR, and ten seconds to confirm the account after approval or password submission. Report human scan time, page download and failure rate separately. No physical measurements are implied.
