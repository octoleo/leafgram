<p align="center"><img src="artwork/leafgram.png" alt="A folded paper plane on blue" width="144"></p>

# LeafGram

**Your chats, on paper.** Telegram for Xteink, built with [LuaGram](https://github.com/octoleo/luagram/releases/tag/v0.1.0).

**A fresh installation cannot sign in to Telegram yet.** The reader needs to establish a new MTProto authorization key before it can request a Telegram login QR. The current build lacks that step. Entering a phone number or supplying account details cannot fix it.

## What you can try

Choose **Sign in** in [XTApp Studio](https://inkapp.xteink.com/studio). LeafGram sends a real initial MTProto request to Telegram DC 2. It checks the response structure, the random nonce and the advertised production key fingerprint. A successful first exchange reports that the remaining key exchange is unavailable. **Check connection** repeats the public request. Neither operation signs in or reads messages.

The chat interface uses LuaGram for recent conversations, message history, replies and read receipts. Automated tests exercise those paths with simulated Telegram responses. Live QR sign-in, account access after restart and standby synchronization still need verification on a reader.

## Device and language targets

LeafGram targets X4 Pro, X4 Classic, X4 Neo, X6 and Ultra with XTApp API 2.40 or later. The layout uses the reported screen area, keyboard and available controls. Hardware qualification is pending.

The interface includes Simplified Chinese, Traditional Chinese, English, Japanese, Korean, Russian, German, Spanish, French, Italian, Dutch, Polish, Czech, Swedish, Portuguese, Thai, Indonesian and Vietnamese. English is the fallback. Chat names and messages stay in their original language.

## Development

Follow the [build and test guide](docs/development.md) to prepare `dist/leafgram/` for Studio. The [reader notes](docs/reader.md) explain the sign-in requirements, interaction design and remaining release checks.

[Apache License 2.0](LICENSE) · [Original icon](artwork/leafgram.svg)
