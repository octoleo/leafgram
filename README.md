<p align="center"><img src="artwork/leafgram.png" alt="A folded paper plane on blue" width="144"></p>

# LeafGram

**Your chats, on paper.** Telegram for Xteink. LeafGram uses the Telegram API through [LuaGram](https://github.com/octoleo/luagram/releases/tag/v0.1.0). A linked reader talks directly to Telegram over HTTPS. LeafGram is independent of Telegram and Xteink.

## Try the preview

Choose **Open preview**, then open Anna’s conversation. The newest chat comes first. Each row shows a time, a short excerpt and any unread count. Open **Weekend walks**, send a reply and go back to see it move to the top. The preview runs offline and clears the sample conversation changes when you exit.

![LeafGram welcome screen, newest-first chats, conversation and sent reply](docs/preview.png)

*Layout preview drawn from the app’s Lua rendering calls with substitute fonts. Line breaks and sizes can vary on the readers.*

- **X4 Pro** — Tap a chat. Swipe down for older messages and up for newer ones, or tap the arrows. Tap **Message…** to type above the keyboard with the conversation in view. Tap a text bubble to reply to that message. The send arrow sends the draft.
- **X4 Classic** — Choose a chat with the directional keys and OK. Use Up and Down to read. Left selects the message at the bottom for a reply. OK opens the system text picker with a short message excerpt in its title. Confirm the text, then press OK to send or Right to edit it.
- **Settings** — Reverse scrolling from the inbox. This changes the swipe and key directions inside a conversation. The on-screen arrows keep their original direction.

## Link a real Telegram account

The same Studio package opens **Link with Telegram** when it finds an encrypted transfer on a trusted reader. Use [the setup guide](docs/development.md) and `tools/pair` on Ubuntu. Both login paths start with a QR on the reader. When Telegram requests two-step verification, the pairing tool completes it locally before the reader checks the signed-in account. No credentials or sessions ship in the package.

After pairing, LeafGram talks to Telegram directly. It refreshes the visible inbox or newest messages while open and saves an encrypted session for the next launch. The separate unlock code is still required. The computer is only needed during setup. See the [engineering notes](docs/reader.md) for the hardware qualification plan, restrictions on broadcast channels and why standby remains disabled.

## Readers and languages

The layout uses the reported screen, safe area, keyboard and available controls. The target profiles are X4 Pro, X4 Classic, X4 Neo, X6 and Ultra. Hardware support depends on compatible Gancao firmware and XTApp API 2.40 or later. The offline suite includes an additional high-resolution profile for unknown screen sizes. A simulated layout test does not establish physical compatibility.

The interface follows the reader language. The package contains Simplified Chinese, Traditional Chinese, English, Japanese, Korean, Russian, German, Spanish, French, Italian, Dutch, Polish, Czech, Swedish, Portuguese, Thai, Indonesian and Vietnamese catalogs. The fallback is English. User names and real messages are never translated.

## Build the Studio project

Use Bash, Git, Lua 5.4 or 5.5 and Python 3 with a virtual environment. From this repository on Ubuntu, run

```bash
sudo apt-get update
sudo apt-get install -y git lua5.4 python3-venv
mkdir -p .tools
git clone --depth 1 --branch v0.1.0 https://github.com/octoleo/luagram.git .tools/luagram
python3 -m venv .venv
source .venv/bin/activate
python3 -I -m pip install -r tools/requirements.txt
LUA=lua5.4 tools/check
```

For a source-only build, run `tools/bundle` after cloning LuaGram. To reuse an existing checkout, set `LUAGRAM_ROOT` to its absolute path. The build checks the Lua files against the v0.1.0 checksums. Edit `app/` and rebuild. Studio receives **dist/leafgram/**, the directory with the complete manifest, modules and assets.

GitHub Actions runs offline tests with 32-bit Lua 5.5 and uploads **leafgram-studio-source**. Extract the artifact and use its manifest directory with the [official international XTApp Studio plugin](https://github.com/linchuanXu/xtapp-studio-mcp-intl). Select the available device profiles in turn. A source archive needs Studio to package it for an actual reader.

## Contributing

Keep secrets, device identifiers, Studio session links, Telegram account data and recordings of real QR codes out of issues, tests and commits. Use fake peers or a dedicated private test device. Run `tools/check` before opening a pull request.

[Apache License 2.0](LICENSE) · [Original icon](artwork/leafgram.svg) · [Reader design and test plan](docs/reader.md)
