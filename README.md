<p align="center"><img src="artwork/leafgram.png" alt="A folded paper plane on blue" width="144"></p>

# LeafGram

**Your chats, on paper.** Telegram for Xteink, built with [LuaGram](https://github.com/octoleo/luagram/tree/e6e31dd7bf17b8bea240eaee1e44bd32b98b08b0).

## Private Studio preview

In the private [Studio](https://inkapp.xteink.com/studio) preview, the publisher adds one local registration file to the simulator’s **Card folder**. The [offline setup page](tools/LeafGram-Setup.html) generates that file. See the [preview guide](docs/reader.md) for instructions and the plain-text format.

Choose **Sign in** on the reader and scan the QR code from **Telegram → Settings → Devices → Link Desktop Device**. If Telegram requests two-step verification, enter the password on the reader. Each reader negotiates its own session with Telegram.

The reader lists recent chats and supports history, replies and read receipts. The X4 Pro simulator has verified a new Telegram key and an encrypted pong. Account approval, two-step verification and restart still require live account testing. This build is for private testing.

## Device and language targets

LeafGram targets X4 Pro, X4 Classic, X4 Neo, X6 and Ultra with XTApp API 2.40 or later. The layout uses the reported screen area, keyboard and available controls. Hardware qualification is pending.

The interface includes Simplified Chinese, Traditional Chinese, English, Japanese, Korean, Russian, German, Spanish, French, Italian, Dutch, Polish, Czech, Swedish, Portuguese, Thai, Indonesian and Vietnamese. English is the fallback. Chat names and messages stay in their original language.

## Development

Follow the [build and test guide](docs/development.md) to prepare `dist/leafgram/` for Studio. The [reader notes](docs/reader.md) explain the sign-in requirements, interaction design and remaining release checks.

[Apache License 2.0](LICENSE) · [Original icon](artwork/leafgram.svg)
