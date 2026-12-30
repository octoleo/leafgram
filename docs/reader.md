# LeafGram on Xteink

## Private publisher preview

The reader creates its own [MTProto key](https://core.telegram.org/mtproto/auth_key) on each production data center. The publisher supplies an app registration. Every account gets its own authorization. No user session, phone number or Telegram password belongs in the project.

### Encrypted Studio build

Use the [private GitHub workflow](development.md#encrypted-github-build) to provision a specific simulator. The installed preview opens the encrypted registration in app memory. Choose **Sign in** and follow the phone instructions below. When a separate vault key was included, choose **Unlock chats** on later visits. The simulator does not need the text file, a desktop app, or a Telegram account session from GitHub.

### Developer file import

1. Download [LeafGram-Setup.html](../tools/LeafGram-Setup.html) and open it locally in your browser. It runs offline. Paste the publisher’s Telegram API ID and API hash and choose **Download leafgram.txt**. Leave **Include a new session key** checked for encrypted session restore. Each download with that option checked generates a new random key.
2. Keep the original file private. In Studio, choose the gear next to **Running**, then **Card folder → Add files**. Select the file named exactly `leafgram.txt`. If the browser added a number to the filename, rename it first.
3. Press **Sign in** on the reader. LeafGram validates the file and removes the imported copy from the simulated card before contacting Telegram. It keeps the registration in memory for retries until authorization, a rejected registration or exit. Replace or remove invalid files yourself.
4. To resume after closing, add the **same file** again and choose **Unlock chats**. Only the session key is needed for unlocking. A blank key makes the session temporary.

The file contains plaintext secrets. The simulated card is accessible to an authorized Studio connection. Use a private browser session with trusted access only. Never put this file in the editor, project assets, a Git checkout, chat or a public package. Never include a Telegram password or session. Losing the key requires revoking the reader in Telegram and signing in again.

Alternatively save this as UTF-8 plain text, with the values after the equals signs and no quotation marks.

```ini
LEAFGRAM_API_ID=
LEAFGRAM_API_HASH=
LEAFGRAM_VAULT_KEY=
```

Use a positive decimal ID, a 32-character hexadecimal hash, and optionally a separate random key of 64 hexadecimal characters.

### Standard development bundle

The standard build uses Studio’s preview configuration instead. Values are injected into the preview copy and can be extracted from a filled package. Never distribute a configured preview.

### Link your account

Choose **Sign in** and let the reader request a [Telegram QR](https://core.telegram.org/api/qr-login). On an already signed-in phone, choose **Telegram → Settings → Devices → Link Desktop Device** and scan the reader. Never share the QR image. If Telegram requires [two-step verification](https://core.telegram.org/api/srp), use the reader’s masked keyboard. The client submits an SRP proof. XTApp's secret input uses the English keyboard and has a 256-byte limit. The portable 100,000-round calculation can take time. Cancelling discards the current attempt.

This is a private development build. A release needs a publisher registration strategy that lets readers sign in without developer setup. Only the private Studio build accepts the registration file.

## Connecting to production

[Telegram specifies](https://core.telegram.org/mtproto/transports#tls-uri-format) a hostname for HTTPS and secure WebSocket connections on port 443. The raw TCP address published for DC 2 is `149.154.167.50:443`. XTApp exposes HTTPS and WebSockets, so LeafGram uses Telegram’s `venus.web.telegram.org` endpoint. DNS can return a different address. Data center selection follows the Telegram hostname mapping. The app uses production paths only.

1. Send the public `req_pq_multi` packet over HTTPS. A valid response selects HTTPS for that data center.
2. On an HTTP 403 or 404, timeout, I/O error or invalid frame, try a new public challenge through Telegram’s secure binary WebSocket at `/apiws`. Both addresses belong to Telegram. LeafGram adds no proxy. XTApp Studio can forward requests through its own infrastructure.
3. For both transports, require a matching nonce and a correctly framed list that includes the production key identifier `d09d1d85de64fd85`. The public key in the test fixture matches [TDLib’s production key](https://github.com/tdlib/td/blob/master/td/telegram/net/PublicRsaKeySharedMain.cpp). This selects a known public key. It does not prove possession of its private counterpart or create a session.
4. LuaGram creates a fresh key on the selected connection, verifies Telegram’s nonces, server parameters and final confirmation, and binds the encrypted stream to the key ID. The dedicated connection check then verifies an encrypted pong. It discards the key without signing in.
5. The foreground adapter selects a route with the public request before sending an encrypted operation. Never replay a private request on another transport after an ambiguous failure. Changing DC discards the old route.

Studio returned HTTP 404 to a binary POST. Two independent echo checks using an unrelated fixed 40-byte pattern each reported 80 bytes. The Pro simulator completed a production key exchange and received a verified encrypted pong over WSS. The echo result describes the tested simulator route only. It does not establish how physical readers send binary requests or where the simulator forwards them.

## Session storage and standby

The session format uses AES-256-GCM with a fresh nonce for each write. The vault requires a separate key. XTApp isolates private files from other apps, but its documented API leaves key storage to the app. Saving the key beside the session would expose both to anyone with a copy of the storage card. Secure unattended restore remains unresolved.

Standby needs a protected way to open the session during a network-enabled lock-screen wake. The scheduler targets one unread-count check every ten minutes on eligible devices. Standby stays off without secure session access. See the [XTApp contract](https://github.com/linchuanXu/xtapp-studio-mcp-intl/blob/main/knowledge/index.json), sections 9, 15 and 26.

## Chat behavior under test

The inbox orders chats by latest message date, including pinned chats. The inbox and conversations fetch five entries at a time. The newest page refreshes every 12 seconds when idle. Scrolling through older messages, quoting or drafting prevents automatic jumps. Drawing the last part of an incoming message schedules a read receipt.

- **Touch controls** — Tap a chat and swipe down for older messages or up for newer ones. Tap the message field to compose, or select a text bubble to reply to it. The send arrow submits the draft.
- **Classic controls** — Use the directional keys and OK to open a chat. Left selects the bottom message for a reply. OK opens the text picker. Confirm the draft, then press OK to send or Right to edit.
- **Limits** — Text is limited to 256 UTF-8 bytes. An unconfirmed send is never retried automatically. Supported media can link to Telegram by QR. Broadcast channel history and grayscale photo previews remain unavailable.

## Live checks before release

1. Start with a clean install and verify the reader creates a new key, renews expired QR codes and handles a data center change. Use dedicated accounts with and without two-step verification. Confirm the correct account opens.
2. Verify recent chats against a second Telegram client. Send and receive a reply, check read status, interrupt a send and reconnect. Confirm restart restores the session and revocation stops further access.
3. Exercise each target device with its own controls. Measure memory use, response time and battery drain. Once secure standby is available, verify timer wakes, network recovery, backoff and opt-out on hardware.

The [offline tests](development.md) cover these components in isolation. They cannot establish live account access or physical device behavior.
