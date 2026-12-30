<p align="center"><img src="artwork/papergram.png" alt="A folded paper plane on blue" width="144"></p>

# Papergram

**Your chat on paper.** Telegram for Xteink, built with [LuaGram](https://github.com/octoleo/luagram/tree/a169c0ef6f69f310e1260d11f75656117d81afe0).

## Private preview

The private [Studio](https://inkapp.xteink.com/studio) build supports an enrolled simulator and one [enrolled reader](docs/development.md#enroll-a-private-reader). If you see **Reader activation**, use your phone camera to scan the public key for the publisher. Install the updated private build before linking Telegram. Keep this build out of the store.

Choose **Sign in** on the reader and scan the QR code from **Telegram → Settings → Devices → Link Desktop Device**. If Telegram requests two-step verification, enter the password on the reader. Each reader negotiates its own session with Telegram.

The inbox shows your Telegram name and photo above the six most recent conversations. Read channels, reply to individual messages, react, or check a photo in a larger view. The private X4 Pro simulator has been tested with a real account, including session restore, photos and a reversible channel reaction. Hardware and unattended network wakes still need testing.

Without a PIN, a saved session opens and refreshes the inbox automatically. **Back** from the inbox closes the app immediately. **Settings → Exit** offers PIN setup once. To require **Unlock** before loading chats, set a 4–12 digit PIN there or in **Settings → App PIN**. **Refresh** and **Send** use your saved Wi-Fi connection even with standby off.

On eligible devices, the encrypted build asks for system approval to check unread counts every ten minutes during standby. The lock screen shows only counts and times. Change this under **Settings → Standby**.

Add **Latest message** to Dynamic Desk in three sizes. It shows unread counts by default. Without a PIN, you can opt into **Settings → Widget previews**. Xteink stores that text outside the encrypted vault. See the [reader guide](docs/reader.md#dynamic-desk) for details.

## About and support

Papergram is a project of Vast Development Method. **Settings → About & support** shows the installed version, how the reader works and which data it saves. Choose **Report an issue** and scan the QR code with your phone to open [GitHub Issues](https://github.com/octoleo/papergram/issues). Include the reader model, app version and steps to reproduce the problem. Omit login codes, passwords, session files and private chats.

## Device and language targets

Papergram targets X4 Pro, X4 Classic, X4 Neo, X6 and Ultra with XTApp API 2.40 or later. The layout uses the reported screen area, keyboard and available controls. Hardware qualification is pending.

The interface includes Simplified Chinese, Traditional Chinese, English, Japanese, Korean, Russian, German, Spanish, French, Italian, Dutch, Polish, Czech, Swedish, Portuguese, Thai, Indonesian and Vietnamese. English is the fallback. Chat names and messages stay in their original language.

## Development

Follow the [build and test guide](docs/development.md) to prepare `dist/papergram/` for Studio. The [reader notes](docs/reader.md) explain the sign-in requirements, interaction design and remaining release checks.

[Apache License 2.0](LICENSE) · [Original icon](artwork/papergram.svg)
