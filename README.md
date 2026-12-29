<p align="center"><img src="artwork/leafgram.png" alt="A folded white leaf taking flight" width="144"></p>

# LeafGram

**Your chats, on paper.** An unofficial Telegram client for the Xteink X4 Classic and Pro. LeafGram uses the Telegram API through [LuaGram](https://github.com/octoleo/luagram/releases/tag/v0.1.0). The reader talks directly to Telegram over HTTPS. There is no messaging relay.

## Try the preview

The public preview works without an account. Select **Explore sample chats** to read messages and compose a sample reply. On Classic, move with the directional keys, select with OK and return with Back. On Pro, tap a row. Sample replies stay on the reader and disappear when you leave the preview.

**Test connection** asks a Telegram data center for a response containing a fresh random value. It uses saved Wi-Fi and requires a valid clock. A match checks connectivity only. The check never authenticates or fetches messages.

**Link with Telegram** shows the current login status. The public build cannot yet sign in. The [engineering notes](docs/reader.md) describe what works in a private test, why secure session access during sleep is still open and what needs physical validation.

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

GitHub Actions runs offline tests with 32-bit Lua 5.5 and uploads **leafgram-studio-source**. Extract the artifact and use its manifest directory with the [official international XTApp Studio plugin](https://github.com/linchuanXu/xtapp-studio-mcp-intl). Select `x4_classic` and `x4_pro` in turn. A source archive needs Studio to package it for an actual reader.

## Contributing

Keep secrets, device identifiers, Studio session links, Telegram account data and recordings of real QR codes out of issues, tests and commits. Use fake peers or a dedicated private test device. Run `tools/check` before opening a pull request.

[Apache License 2.0](LICENSE) · [Original icon](artwork/leafgram.svg) · [Reader design and test plan](docs/reader.md)
