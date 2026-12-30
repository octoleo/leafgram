# Build and test LeafGram

Run these commands from the LeafGram repository root. The build uses Bash, GNU coreutils, OpenSSL and Lua 5.4 or 5.5. Git is needed to fetch LuaGram. The test suite needs no Telegram account or credentials.

## Prepare dependencies once

On Ubuntu, install the tools and fetch the same LuaGram commit used in CI.

```bash
sudo apt-get update
sudo apt-get install -y bash coreutils git lua5.4 openssl
git init .tools/luagram
git -C .tools/luagram fetch --depth=1 https://github.com/octoleo/luagram.git e6e31dd7bf17b8bea240eaee1e44bd32b98b08b0
git -C .tools/luagram checkout --detach FETCH_HEAD
```

Alternatively set `LUAGRAM_ROOT` to a checkout of that commit containing `luagram.lua`. The released 0.1.0 package does not include native authorization.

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

The reader test double never connects to a live account. The dedicated connection check proves a fresh exchange and an encrypted ping. See the [private Studio and live account checks](reader.md) for QR approval, session persistence and device tests.

Keep application credentials, QR images, authorization keys, session data, private Studio links and real chats out of fixtures, logs and issue reports.

## Private Studio touch preview

When the browser's configuration form cannot accept keyboard input, use
`LEAFGRAM_STUDIO_INPUT=1 LUA=lua5.4 bash tools/bundle` for the private Studio
project only. The build replaces the public provider with a numeric and
hexadecimal keypad from `tools/studio-input.lua`. Studio configuration fields
become optional and the build contains no filled values. The keypad never
writes the publisher registration to disk. It clears the in-memory copy on
successful authorization, on leaving the app and when registration fails.
See [the reader guide](reader.md) for session key handling.

The normal CI artifact does not include the keypad. The automated tests
exercise both variants, including taps through the real screen dispatcher.
Do not share a Studio preview link during login, take screenshots of account
data or place the author’s credentials in the public source.
