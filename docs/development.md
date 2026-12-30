# Build and test LeafGram

Run these commands from the LeafGram repository root. The build uses Bash, GNU coreutils, OpenSSL and Lua 5.4 or 5.5. Git is needed to fetch LuaGram. The test suite needs no Telegram account or credentials.

## Prepare dependencies once

On Ubuntu, install the tools and fetch the pinned LuaGram release.

```bash
sudo apt-get update
sudo apt-get install -y bash coreutils git lua5.4 openssl
mkdir -p .tools
git clone --depth 1 --branch v0.1.0 https://github.com/octoleo/luagram.git .tools/luagram
```

If you already have the v0.1.0 source, set `LUAGRAM_ROOT` to the directory containing `luagram.lua` instead of cloning it.

## Build offline

With the dependencies present, run the following without network access.

```bash
LUA=lua5.4 bash tools/check
```

This stages the project, checks LuaGram against `tools/luagram.sha256` and runs the Lua tests against the staged files. After verifying upstream hashes, `tools/package-schema.lua` groups the generated declarations into modules below Studio’s file-size warning threshold. It loads the packaged tables and compares every bucket and layer number against the originals. To stage the project alone, run `bash tools/bundle`. Edit `app/` and rebuild whenever you change the source. The build replaces `dist/leafgram/` each time.

Point the [XTApp Studio plugin](https://github.com/linchuanXu/xtapp-studio-mcp-intl) at `dist/leafgram/`, the folder containing `manifest.json`. GitHub Actions also builds with the reader's 32-bit Lua numeric widths and publishes the Studio source as `leafgram-studio-source`.

## What the checks establish

- `tests/fingerprint.bash` checks the production public key. The wire, socket, stream and transport suites cover binary framing, cancellation, connection reuse and selection before private traffic.
- `tests/reader.lua` drives the entry point with keys and taps. It supplies HTTP responses for success, rejection, missing Wi-Fi, incomplete data and a mismatched nonce.
- `tests/layout.lua` checks the bounds of the welcome screen, QR display, conversation and keyboard. `tests/languages.lua` checks all 18 catalogs and their parameters.
- `tests/roundtrip.lua` starts with a test session and checks LuaGram requests for dialogs, history, a reply and the refreshed inbox. The transport returns controlled responses. No messages leave the test process.

To exercise the network separately, use **Sign in** in Studio or on hardware with a valid clock and saved Wi-Fi. A successful probe establishes connectivity only. See the [reader notes](reader.md) for the remaining live tests.

Keep application credentials, QR images, authorization keys, session data, private Studio links and real chats out of fixtures, logs and issue reports.
