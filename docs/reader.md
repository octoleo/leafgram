# LeafGram on the X4

## One login for the reader

The product goal is a single **Link with Telegram** action. The reader shows a changing QR. The user opens Telegram on their phone, goes to **Settings → Devices → Link Desktop Device**, scans it and completes two-step verification when required. LeafGram's publisher registers the application once. Users never supply a developer ID, API hash or existing Telegram session.

Three separate things make this work.

1. **The application registration** identifies LeafGram. Telegram requires the application ID and hash for [auth.exportLoginToken](https://core.telegram.org/method/auth.exportLoginToken). A private build can keep these out of Git. Anyone able to inspect the distributed Lua or instrument a running copy could recover embedded values. Studio's secret input only masks entry. It substitutes the value into the package.
2. **The transport key** secures a reader's connection to a Telegram data center before account login. LuaGram v0.1.0 requires an existing 256-byte key. A standalone reader needs a reviewed implementation of the initial exchange for every requested data center. The documented XTApp signing and curve APIs do not provide that exchange. A fresh key must belong to one installation. Never ship a shared transport key.
3. **The account authorization** is granted after the scan. The reader handles the [QR lifecycle](https://core.telegram.org/api/qr-login), including expiry, cancellation, login updates and migration to a new data center. The host must provide the new DC key and a trusted [two-step password SRP](https://core.telegram.org/api/srp) implementation. The included builds never request a Telegram password. Keep two-step verification enabled.

For a production build, seek Xteink support for protected storage and a trusted native implementation of transport setup and login. A host that must conceal the API hash has to perform the credential-bearing operations itself. Returning the hash to Lua exposes it again. `provider.open(ctx, saved, done)` separates that work from navigation. It supplies an unlock key and, for new logins, a provider with the app ID, initial DC, per-DC key callback and either an opaque authorization interface or a test API hash. Secure unattended access is a separate capability. The public provider fails closed.

## On the device

The foreground client uses the LuaGram XTApp adapter. It sends one binary HTTPS request at a time with a 64 KiB request limit and a 128 KiB response limit. It checks the clock, HTTP status and incomplete replies. The UI fetches five chats or messages per page and handles additional pinned dialogs locally. A long message uses the actual device font for pagination. Reading the last page of an incoming message schedules a read receipt. Telegram may mark earlier messages in that chat as read too.

The development path supports text replies in private chats and groups. Sending requires explicit confirmation, including all pages of a long draft. The device input limit is 256 bytes. Uncertain sends are never automatically retried. Other media use icons and, when permitted, a QR for a Telegram message or chat link. Protected and disappearing media do not get links. Grayscale photo previews, live broadcast channel reading, typing updates and durable update reconciliation are future work. [Telegram's terms](https://core.telegram.org/api/terms) require sponsored messages before enabling live channel content.

The reader stores only an AES-256-GCM encrypted LuaGram session in private storage. Each write uses a new random 12-byte nonce. The unlock key stays outside the file. Saved sessions reopen without a new Telegram scan if still valid. **Forget this reader** erases local state only. Revoke the authorization separately from **Devices** on Telegram, especially after losing a reader.

## Standby

The X4 cannot run a permanent background process. A network-enabled lock screen starts with fresh memory on each eligible wake. After user consent, the design requests one unread count every ten minutes. The host reconnects saved Wi-Fi and powers down after drawing. Only the count, time and retry state are persisted in app state. A count can reveal activity. No message text appears on the lock screen.

The documented platform lacks a protected unattended key store. Both supplied providers therefore keep standby off. The scheduler and consent paths run against simulated wakes in tests. Saving the key alongside the encrypted session would expose the account if the storage card were copied.

The host may suppress wakes below 20% battery off charge, after three consecutive connection failures or under a reading cover. The scheduler backs off after errors and respects Telegram flood waits. On unlock, opening the inbox fetches fresh dialogs. A count check cannot substitute for reconciling missed edits, reads and deletes.

## Qualification before release

- On both X4s running compatible Gancao firmware, verify the launcher, focus, touch, keyboard, clock and Wi-Fi recovery. Measure peak memory and elapsed time for a real dialogs page and a compressed response.
- On a dedicated account, verify a scan, expired code, DC migration, two-step verification, restart, revocation and removal. Exercise text replies, read status and an interrupted send. Check that errors and logs disclose no private data.
- After a secure wake provider exists, select the lock screen explicitly and observe two timed wakes, an unavailable network, backoff, low battery, opening the cover and opt-out. Measure battery drain on hardware.

See the [XTApp API contract](https://github.com/linchuanXu/xtapp-studio-mcp-intl/blob/main/knowledge/index.json), sections 1–4, 9, 14–15, 26–29 and appendix D, and [LuaGram's XTApp adapter](https://github.com/octoleo/luagram/blob/v0.1.0/docs/xtapp.md). The [private developer procedure](development.md) is for controlled testing only.
