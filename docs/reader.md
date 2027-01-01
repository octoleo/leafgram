# Papergram on Xteink

## Sign in with Telegram

The standalone Xteink package and the Studio simulator use the same sign-in flow. Papergram targets X4 Pro, X4 Classic, NEO, X6 and X4 Ultra. Physical device testing is still pending.

### With a trusted phone

1. Connect to Wi-Fi, open Papergram and choose **Sign in → Sign in with phone**. This option is present in builds with a [configured helper](cloudflare.md).
2. Scan the first QR with the normal camera. Use a full browser, such as Safari or Chrome. Check the exact website printed on the reader. Only proceed if the six digits match. Confirm on both screens. Never use a pairing link someone sends you.
3. Keep the tab open. The next QR is a [Telegram login code](https://core.telegram.org/api/qr-login). Scan it on the reader in **Telegram → Settings → Devices → Link Desktop Device**. Approve Papergram and return to the same tab. Keep it open through any data center change.
4. Only enter a two-step password on the verified helper when your own reader requests it. Your phone prepares a proof. Papergram sends it directly to Telegram. Verify your account name and ID on the reader before continuing. On Classic, move from **Cancel** to the confirmation button and press OK.
5. Once the inbox is open you may close the browser tab. The phone cannot detect when you open the inbox. If the pairing times out, the tab closes or the wrong account is shown, cancel on the reader. In **Telegram → Devices**, revoke any unfinished Papergram sign-in before pairing again. Starting on a different reader always requires a fresh pairing.

A trusted phone handles the new connection key before authorization. Whoever serves the helper can change the browser code. Read the [privacy and trust model](phone.md) or use reader-only sign-in if you prefer to keep that key on the reader.

### On the reader alone

1. Connect to Wi-Fi, open Papergram and choose **Sign in**, then **Use reader only** if offered. Papergram requests a [login QR code](https://core.telegram.org/api/qr-login) from Telegram.
2. On a phone already signed in to Telegram, open **Telegram → Settings → Devices → Link Desktop Device**. Scan the code on the reader with Telegram. Keep the QR image private.
3. If Telegram requests your [two-step verification password](https://core.telegram.org/api/srp), enter it on the reader. Otherwise your inbox opens after approval. Papergram never asks you to create an app PIN during sign-in.

The masked password field uses XTApp’s English keyboard and accepts up to 256 bytes. The client calculates an SRP proof on the reader. The 100,000 rounds of computation can take time. Cancelling discards the current attempt.

On your next visit, Papergram opens and refreshes the inbox automatically. If you have enabled an [app PIN](#app-pin), choose **Unlock** and enter it first.

### What the package contains

The only credentials shared across installations are the publisher’s Telegram app ID and API hash. They identify Papergram to Telegram. The reader keeps the API hash. Each installation uses a dedicated [MTProto authorization key](https://core.telegram.org/mtproto/auth_key) for each production data center it uses and links its own Telegram session.

Anyone who obtains the package can recover the app ID and API hash and use them to identify another client as Papergram. The registration alone cannot open your account. The package contains no user session, password or local encryption key.

## Connecting to production

With a helper configured, the reader waits for a route selection before opening any connection. In standalone builds the signed-out welcome screen starts the Telegram connection and requests one QR token. The first request wakes saved Wi-Fi. **Sign in** uses that token if it is still valid or waits for the request already in progress. An expired token is replaced before display. In standalone builds **Forget this reader** starts a fresh request. Papergram keeps the token in memory and starts checking for a scan only when the code is visible.

**Refresh** and **Send** use your signed-in Telegram connection and the reader’s saved Wi-Fi network. They work with **Standby** off. Refresh the inbox or an open conversation to check for new messages. Papergram can retry a chat list or history request once after a transient failure. It never automatically replays a send. If a send is unconfirmed, refresh the conversation and check whether the message arrived before sending again.

Papergram selects [Telegram’s production endpoints](https://core.telegram.org/mtproto/transports#tls-uri-format) by data center. In the foreground it tries HTTPS first and can use Telegram’s secure WebSocket endpoint if the initial handshake fails. Route selection happens before the encrypted operation. Studio may forward requests through its own infrastructure.

## Session storage and standby

On first sign-in, each installation generates a random 32-byte key. Papergram encrypts the saved session with AES-256-GCM and a fresh nonce for every write. XTApp stores the key and the encrypted session in separate app-private files on the same reader. This storage has no hardware keystore protection. Anyone who obtains both files can recover the session. If you lose the reader, end its session in **Telegram → Settings → Devices** on your phone.

Papergram keeps conversations, drafts and photos in memory. If you enable [widget previews](#dynamic-desk), Xteink also saves a short excerpt outside the vault. Anyone who controls the device or its running code could use the session.

### App PIN

With no app PIN, **Back** from the inbox closes Papergram immediately. Anyone using the reader can reopen the saved session. The first time you choose **Settings → Exit**, select **Set PIN** to create one and lock, or **No, exit without a PIN** to close and skip future offers. **Cancel** returns to Settings without saving a choice.

In a saved session, open **Settings → App PIN**, choose 4 to 12 digits and enter them twice. Leading zeros count. The eye shows or hides the current entry. **Settings → Lock Papergram** closes the inbox and disconnects. After locking or reopening Papergram, select **Unlock** and enter the PIN. Changing or removing it requires the current PIN.

The PIN protects the foreground interface. The vault stores a salted verifier inside the encrypted session. Telegram two-step verification and the session encryption key remain independent. The third incorrect attempt starts a five-second delay. Further failures double it up to five minutes. The delay survives reopening the app. A forgotten PIN requires clearing the app’s private data and signing in again. Revoke the previous session in Telegram’s **Settings → Devices**.

### Standby

The separate lock-screen process can still open the encrypted session to refresh the unread count while the app is locked. The lock screen only displays counts and times.

Standby is on by default. Sign-in goes straight to the inbox. Papergram never asks to change your lock screen. On a timer-capable reader, Xteink schedules checks only when you select Papergram under **Settings → Off wallpaper**. You can turn checks off or on in **Papergram → Settings → Standby** without changing that selection. Turning standby off also clears the saved unread count.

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

1. Install the same package on two fresh readers. Verify that each creates a distinct session key and that both configured sign-in routes work. Test the two scans with Android Chrome and iOS Safari. Cancel at each stage and switch networks during approval. Check that the reader renews expired QR codes and handles a data center change. Use dedicated accounts with and without two-step verification. Confirm the correct account opens.
2. Verify recent chats against a second Telegram client. Send and receive a reply, check read status, interrupt a send and reconnect. Confirm restart restores the session and revocation stops further access.
3. Exercise each device with its own controls. Verify saved Wi-Fi reconnects with standby off, then test timer wakes, backoff and opt-out with standby enabled. Measure memory use, response time and battery drain.
4. Check all three Dynamic Desk sizes. Verify a partial count, preview consent, sensitive-content filtering and preview removal after enabling a PIN.

The [offline tests](development.md) cover these components in isolation. They cannot establish live account access or physical device behavior.
