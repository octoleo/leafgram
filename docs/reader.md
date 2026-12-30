# Papergram on Xteink

## Private publisher preview

The reader creates its own [MTProto key](https://core.telegram.org/mtproto/auth_key) on each production data center. The publisher supplies an app registration. Every account gets its own authorization. No user session, phone number or Telegram password belongs in the project.

### Encrypted Studio build

The [private GitHub workflow](development.md#encrypted-github-build) seals the publisher registration separately for the simulator and an optional hardware reader. Each installation keeps its own private key and Telegram session. A sealed build never imports credentials from the card.

On a new reader, choose **Sign in**. If **Reader activation** appears, scan it with your phone camera. This QR contains only the reader’s public key, 64 lowercase hexadecimal characters. Send that value to the publisher for [private enrollment](development.md#enroll-a-private-reader). Install the updated build on the same reader without clearing app data, then choose **Sign in** again. Scan the subsequent Telegram login QR inside Telegram.

If the build includes a vault key, reopening Papergram loads the saved session and refreshes the inbox immediately. With an app PIN, choose **Unlock** first. A session without a vault key lasts only until you close the app.

### Developer file import

This alternative is available only in the unsealed private Studio template.

1. Download [Papergram-Setup.html](../tools/Papergram-Setup.html) and open it locally in your browser. It runs offline. Paste the publisher’s Telegram API ID and API hash and choose **Download papergram.txt**. Leave **Include a new session key** checked for encrypted session restore. Each download with that option checked generates a new random key.
2. Keep the original file private. In Studio, choose the gear next to **Running**, then **Card folder → Add files**. Select the file named exactly `papergram.txt`. If the browser added a number to the filename, rename it first.
3. Press **Sign in** on the reader. Papergram validates the file and removes the imported copy from the simulated card before contacting Telegram. It keeps the registration in memory for retries until authorization, a rejected registration or exit. Replace or remove invalid files yourself.
4. To resume after closing, add the **same file** before reopening the app. If you set an app PIN, choose **Unlock**. Only the session key is needed for restoring the session. A blank key makes the session temporary.

The file contains plaintext secrets. The simulated card is accessible to an authorized Studio connection. Use a private browser session with trusted access only. Never put this file in the editor, project assets, a Git checkout, chat or a public package. Never include a Telegram password or session. Losing the key requires revoking the reader in Telegram and signing in again.

Alternatively save this as UTF-8 plain text, with the values after the equals signs and no quotation marks.

```ini
PAPERGRAM_API_ID=
PAPERGRAM_API_HASH=
PAPERGRAM_VAULT_KEY=
```

Use a positive decimal ID, a 32-character hexadecimal hash, and optionally a separate random key of 64 hexadecimal characters.

### Standard development bundle

The standard build uses Studio’s preview configuration instead. Values are injected into the preview copy and can be extracted from a filled package. Never distribute a configured preview.

### Link your account

Choose **Sign in** and let the reader request a [Telegram QR](https://core.telegram.org/api/qr-login). On an already signed-in phone, choose **Telegram → Settings → Devices → Link Desktop Device** and scan the reader. Never share the QR image. If Telegram requires [two-step verification](https://core.telegram.org/api/srp), use the reader’s masked keyboard. The client submits an SRP proof. XTApp's secret input uses the English keyboard and has a 256-byte limit. The portable 100,000-round calculation can take time. Cancelling discards the current attempt.

These enrollment steps are for private development. Never distribute the enrolled package as a general release.

## Connecting to production

**Refresh** and **Send** use your signed-in Telegram connection and the reader’s saved Wi-Fi network. They work with **Standby** off. Refresh the inbox or an open conversation to check for new messages. Papergram can retry a chat list or history request once after a transient failure. It never automatically replays a send. If a send is unconfirmed, refresh the conversation and check whether the message arrived before sending again.

Papergram selects [Telegram’s production endpoints](https://core.telegram.org/mtproto/transports#tls-uri-format) by data center. In the foreground it tries HTTPS first and can use Telegram’s secure WebSocket endpoint if the initial handshake fails. Route selection happens before the encrypted operation. Studio may forward requests through its own infrastructure.

## Session storage and standby

The saved session uses AES-256-GCM with a fresh nonce for each write. The enrolled installation opens its publisher envelope with its private key. Papergram keeps conversations, drafts and photos in memory. If you enable [widget previews](#dynamic-desk), Xteink also saves a short excerpt outside the vault. Anyone who controls the device or its running code could use the session.

### App PIN

With no app PIN, **Back** from the inbox closes Papergram immediately. Anyone using the reader can reopen the saved session. The first time you choose **Settings → Exit**, select **Set PIN** to create one and lock, or **No, exit without a PIN** to close and skip future offers. **Cancel** returns to Settings without saving a choice.

In a saved session, open **Settings → App PIN**, choose 4 to 12 digits and enter them twice. Leading zeros count. The eye shows or hides the current entry. **Settings → Lock Papergram** closes the inbox and disconnects. After locking or reopening Papergram, select **Unlock** and enter the PIN. Changing or removing it requires the current PIN.

The PIN protects the foreground interface. The vault stores a salted verifier inside the encrypted session. Telegram two-step verification and the session encryption key remain independent. The third incorrect attempt starts a five-second delay. Further failures double it up to five minutes. The delay survives reopening the app. A forgotten PIN requires clearing the app’s private data, re-enrolling the device and signing in again. Revoke the previous session in Telegram’s **Settings → Devices**.

### Standby

The separate lock-screen process can still open the encrypted session to refresh the unread count while the app is locked. The lock screen only displays counts and times.

On a timer-capable reader with a sealed session, the inbox requests the system lock-screen confirmation once. Accept it to start standby. Declining or switching **Settings → Standby** off preserves the choice across restarts. To enable it later, use that switch and approve the system prompt. If another app becomes the lock screen, Papergram does not reclaim it automatically. Sessions held only in memory, manual card imports and public template builds lack unattended key access.

On eligible wakes the scheduler requests a count over HTTPS at most once per ten minutes. Network errors increase the delay. The host may skip a wake when Wi-Fi or power is unavailable. See the [XTApp contract](https://github.com/linchuanXu/xtapp-studio-mcp-intl/blob/main/knowledge/index.json), sections 9, 15 and 26.

## Dynamic Desk

Add **Latest message** in **1×1**, **2×1** or **2×2**. It updates when Papergram refreshes the first inbox page. Tap the widget to open Papergram through the usual PIN check. Standby updates the lock-screen count separately.

The widget shows the unread count by default. If more chats exist, Papergram asks Telegram for the account total. If that request fails, a plus sign marks a lower bound. For example, **5+** means at least five unread messages.

With a saved session and no PIN, choose **Settings → Widget previews → Enable previews** to show the newest chat’s name and a short text excerpt. Xteink stores the snapshot outside Papergram’s encrypted vault. Anyone who can see Dynamic Desk can read it. Protected or disappearing messages, spoilers and Telegram service notifications fall back to the count. Papergram never displays message previews on the lock screen. Turn previews off in Settings or set an app PIN to clear them.

## Chats

The header uses the signed-in Telegram peer. If the dialog response omits it, one users.getUsers request with inputUserSelf fills the header. A missing picture falls back to an outline icon. Conversations are ordered by latest message date, including pinned chats. The inbox displays six entries per page and reads history five messages at a time. It matches each preview by peer and message ID. Protected and disappearing content is omitted from previews. The newest page refreshes every 12 seconds when idle. Scrolling through older messages, quoting or drafting prevents automatic jumps. Drawing the last part of an incoming message schedules a read receipt.

- **Touch controls** — Tap a chat and swipe down for older messages or up for newer ones. Tap the message field to compose, or select a bubble for **Reply**, **Reactions** or **Delete** where allowed. Deletion requires confirmation of its scope. Tap an image to enlarge it. The send arrow submits the draft.
- **Classic controls** — Use the directional keys and OK to open a chat. Left selects the bottom message for a reply. OK opens the text picker. Confirm the draft, then press OK to send or Right to edit.
- **Photos** — An embedded preview can appear first. Visible images sharpen automatically when Telegram supplies a supported thumbnail of up to 64 KiB from the active data center. Tap to enlarge a photo. The viewer can request up to 96 KiB. The software decoder accepts baseline JPEGs up to 320 × 320, filters before dithering and uses four shades where available. The software image layer is bounded to 128,000 pixels. Spoilers and protected photos are excluded.
- **Limits** — Text is limited to 256 UTF-8 bytes. An unconfirmed send is never retried automatically. Supported media can link to Telegram by QR. Broadcast posts are read-only. Unsupported service events are hidden. See the [emoji coverage notes](emoji.md).

## Live checks before release

1. Start with a clean install and verify the reader creates a new key, renews expired QR codes and handles a data center change. Use dedicated accounts with and without two-step verification. Confirm the correct account opens.
2. Verify recent chats against a second Telegram client. Send and receive a reply, check read status, interrupt a send and reconnect. Confirm restart restores the session and revocation stops further access.
3. Exercise each device with its own controls. Verify saved Wi-Fi reconnects with standby off, then test timer wakes, backoff and opt-out with standby enabled. Measure memory use, response time and battery drain.
4. Check all three Dynamic Desk sizes. Verify a partial count, preview consent, sensitive-content filtering and preview removal after enabling a PIN.

The [offline tests](development.md) cover these components in isolation. They cannot establish live account access or physical device behavior.
