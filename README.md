<p align="center"><img src="artwork/papergram.png" alt="A folded paper plane on blue" width="144"></p>

# Papergram

**Your chat on paper.** Telegram for Xteink, built with [LuaGram](https://github.com/octoleo/luagram/tree/a169c0ef6f69f310e1260d11f75656117d81afe0).

## Sign in with Telegram

Connect your Xteink to Wi-Fi, open Papergram and choose **Sign in**. On your phone, open **Telegram → Settings → Devices → Link Desktop Device** and scan the code on the reader. If Telegram requests your two-step verification password, enter it on the reader. The same steps apply in [Studio](https://inkapp.xteink.com/studio). You can set an optional app PIN later in Settings.

The standalone Xteink package connects directly to Telegram. The publisher includes the Telegram app ID and API hash at build time. You need no developer credentials, publisher approval or extra service. Each installation generates its own random 32-byte key in app-private storage and encrypts its Telegram session with AES-256-GCM. See [session storage](docs/reader.md#session-storage-and-standby) for the limits of this protection.

The inbox shows your Telegram name and photo above the six most recent conversations. Read channels, reply to individual messages, react, or check a photo in a larger view. The private X4 Pro simulator has been tested with a real account, including session restore, photos and a reversible channel reaction. Hardware and unattended network wakes still need testing.

Without a PIN, a saved session opens and refreshes the inbox automatically. **Back** from the inbox closes the app immediately. **Settings → Exit** offers PIN setup once. To require **Unlock** before loading chats, set a 4–12 digit PIN there or in **Settings → App PIN**. **Refresh** and **Send** use your saved Wi-Fi connection even with standby off.

Standby is on by default. On supported readers, Xteink schedules unread checks every ten minutes when you select Papergram under **Settings → Off wallpaper**. Papergram never changes your wallpaper. Turn off these checks in Papergram under **Settings → Standby**.

Add **Latest message** to Dynamic Desk in three sizes. It shows unread counts by default. Without a PIN, you can opt into **Settings → Widget previews**. Xteink stores that text outside the encrypted vault. See the [reader guide](docs/reader.md#dynamic-desk) for details.

## About and support

Papergram is a project of Vast Development Method. **Settings → About & support** shows the installed version, how the reader works and which data it saves. Choose **Report an issue** and scan the QR code with your phone to open [GitHub Issues](https://github.com/octoleo/papergram/issues). Include the reader model, app version and steps to reproduce the problem. Omit login codes, passwords, session files and private chats.

## Device and language targets

Papergram targets X4 Pro, X4 Classic, NEO, X6 and X4 Ultra with XTApp API 2.40 or later. The layout uses the reported screen area, keyboard and available controls. Hardware qualification is pending.

The interface includes Simplified Chinese, Traditional Chinese, English, Japanese, Korean, Russian, German, Spanish, French, Italian, Dutch, Polish, Czech, Swedish, Portuguese, Thai, Indonesian and Vietnamese. English is the fallback. Chat names and messages stay in their original language.

## Development

Anyone with the package can recover the shared app ID and API hash and reuse the app registration. The package contains no user sessions or session keys. Follow the [build and test guide](docs/development.md) to prepare `dist/papergram/` for Studio. The [reader notes](docs/reader.md) explain the sign-in requirements, interaction design and remaining release checks.

[Apache License 2.0](LICENSE) · [Original icon](artwork/papergram.svg)
