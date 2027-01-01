<p align="center"><img src="artwork/papergram.png" alt="A folded paper plane on blue" width="144"></p>

# Papergram

**Your chat on paper.** Telegram for Xteink, built with [LuaGram](https://github.com/octoleo/luagram/tree/a169c0ef6f69f310e1260d11f75656117d81afe0).

## Sign in with Telegram

Connect your reader to Wi-Fi and choose **Sign in**. Builds configured for [phone assistance](docs/cloudflare.md) offer two routes.

- **Sign in with phone** uses a trusted phone for the expensive connection setup and optional two-step verification. Scan the first QR with the phone camera. Check the website and match the six digits on both screens. In Telegram, open **Settings → Devices → Link Desktop Device** and scan the second code on your reader. Return to the same browser tab, then confirm your account on the reader.
- **Use reader only** does the work on the reader. Scan its Telegram QR in the Devices menu. If prompted, enter your password on the reader. This is the default for builds without a phone helper.

Only use a pairing QR from your own reader. The browser handles a fresh Telegram connection key and, when needed, your password. Trust in the page publisher matters. The relay forwards encrypted messages. Papergram sends the Telegram login requests directly and stores the resulting session in the reader’s local vault. After login, the phone and relay are unnecessary for messaging, standby and sign-in restoration.

See [sign-in and recovery](docs/reader.md), [trust and testing](docs/phone.md) and [Cloudflare and GitHub setup](docs/cloudflare.md).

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
