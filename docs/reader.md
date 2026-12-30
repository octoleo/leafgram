# LeafGram on Xteink

## Private publisher preview

The reader creates its own [MTProto key](https://core.telegram.org/mtproto/auth_key) on each production data center. The publisher supplies an app registration. Every account gets its own authorization. No user session, phone number or Telegram password belongs in the project.

- In the **private touch preview**, open **Sign in**. Tap the numeric application ID and **Next**. Tap the 32 hexadecimal characters of the matching API hash, then **Next**. Hash and vault entry are masked. The third screen accepts an optional 64-character random hex key. Choose **Skip** for a memory-only session. The preview keeps the app registration only in memory for retries and clears it on success or exit.
- In the **standard development bundle**, the publisher can use Studio’s **Configure before running** dialog instead. Supply `LEAFGRAM_API_ID` and `LEAFGRAM_API_HASH`. Studio remembers preview values in the current browser. Values in a configured package are extractable. Never share the filled app, export it as a test package, or publish it to the store. Keep all configuration defaults empty.
- For persistence, use a password manager to generate a separate 256-bit key as 64 random hexadecimal characters. Keep that value safe. Use the same value for **Unlock chats** after restarting. It is independent of Telegram’s password and app registration. Never use an API hash as the key. Losing this key requires revoking the device and signing in again.

Choose **Sign in** and let the reader request a [Telegram QR](https://core.telegram.org/api/qr-login). On an already signed-in phone, choose **Telegram → Settings → Devices → Link Desktop Device** and scan the reader. Never share the QR image. If Telegram requires [two-step verification](https://core.telegram.org/api/srp), use the reader’s masked keyboard. The client submits an SRP proof. XTApp's secret input uses the English keyboard and has a 256-byte limit. The portable 100,000-round calculation can take time. Cancelling discards the current attempt.

This is a private development build. A release needs a publisher registration strategy that lets readers sign in without developer setup. The Studio keypad is excluded from the standard artifact.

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
