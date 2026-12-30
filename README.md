<p align="center"><img src="artwork/papergram.png" alt="A folded paper plane on blue" width="144"></p>

# Papergram

**Your chat on paper.** Telegram for Xteink, built with [LuaGram](https://github.com/octoleo/luagram/tree/a169c0ef6f69f310e1260d11f75656117d81afe0).

## Private Studio preview

The private [Studio](https://inkapp.xteink.com/studio) build can receive its publisher registration from [GitHub Actions](docs/development.md#encrypted-github-build). On an enrolled simulator the reader opens straight to **Sign in**. The [preview guide](docs/reader.md) also covers one-time file import for developers.

Choose **Sign in** on the reader and scan the QR code from **Telegram → Settings → Devices → Link Desktop Device**. If Telegram requests two-step verification, enter the password on the reader. Each reader negotiates its own session with Telegram.

The inbox shows your Telegram name and photo above the six most recent conversations. Read channels, reply to individual messages, react, or check a photo in a larger view. The private X4 Pro simulator has been tested with a real account, including session restore, photos and a reversible channel reaction. Hardware and unattended network wakes still need testing.

The first time you choose **Settings → Lock Papergram**, you can set a local PIN or choose **No, lock without PIN**. Papergram remembers a decline on this reader. To add or change the PIN later, open **Settings → App PIN**. Enter 4 to 12 digits twice and use the eye to check your entry.

The sealed preview offers standby after sign-in. Accept the system lock-screen prompt for a ten-minute unread-count check over Wi-Fi. Disable it in **Settings → Standby**. The lock screen only displays counts and times. Keep the Studio project private even with an app PIN.

## About and support

Papergram is an OctoLeo project, part of Vast Development Method. **Settings → About & support** shows the installed version, how the reader works and which data it saves. Choose **Report an issue** and scan the QR code with your phone to open [GitHub Issues](https://github.com/octoleo/papergram/issues). Include the reader model, app version and steps to reproduce the problem. Omit login codes, passwords, session files and private chats.

## Device and language targets

Papergram targets X4 Pro, X4 Classic, X4 Neo, X6 and Ultra with XTApp API 2.40 or later. The layout uses the reported screen area, keyboard and available controls. Hardware qualification is pending.

The interface includes Simplified Chinese, Traditional Chinese, English, Japanese, Korean, Russian, German, Spanish, French, Italian, Dutch, Polish, Czech, Swedish, Portuguese, Thai, Indonesian and Vietnamese. English is the fallback. Chat names and messages stay in their original language.

## Development

Follow the [build and test guide](docs/development.md) to prepare `dist/papergram/` for Studio. The [reader notes](docs/reader.md) explain the sign-in requirements, interaction design and remaining release checks.

[Apache License 2.0](LICENSE) · [Original icon](artwork/papergram.svg)
