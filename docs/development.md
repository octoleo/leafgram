# Build and test Papergram

Run these commands from the Papergram repository root. The build uses Bash, GNU coreutils, patch, GNU tar, OpenSSL and Lua 5.4 or 5.5. Git is needed to fetch LuaGram. The test suite needs no Telegram account or credentials.

## Prepare dependencies once

On Ubuntu, install the tools and fetch the same LuaGram commit used in CI.

```bash
sudo apt-get update
sudo apt-get install -y bash coreutils git lua5.4 openssl
git init .tools/luagram
git -C .tools/luagram fetch --depth=1 https://github.com/octoleo/luagram.git a169c0ef6f69f310e1260d11f75656117d81afe0
git -C .tools/luagram checkout --detach FETCH_HEAD
```

Alternatively set `LUAGRAM_ROOT` to a checkout of that commit containing `luagram.lua`.

## Build offline

With the dependencies present, run the following without network access.

```bash
LUA=lua5.4 bash tools/check
```

This stages the project, checks LuaGram against `tools/luagram.sha256` and runs the Lua tests against the staged files. After verifying upstream hashes, `tools/package-schema.lua` groups the generated declarations into modules below Studio’s file-size warning threshold. It loads the packaged tables and compares every bucket and layer number against the originals. To stage the project alone, run `bash tools/bundle`. Edit `app/` and rebuild whenever you change the source. The build replaces `dist/papergram/` each time.

Point the [XTApp Studio plugin](https://github.com/linchuanXu/xtapp-studio-mcp-intl) at `dist/papergram/`, the folder containing `manifest.json`. GitHub Actions also builds with the reader's 32-bit Lua numeric widths and publishes the Studio source as `papergram-studio-source`.

## What the checks establish

- `tests/fingerprint.bash` checks the production public key. The wire, socket, stream and transport suites cover binary framing, cancellation, connection reuse and selection before private traffic.
- `tests/reader.lua` drives the entry point with keys and taps. It supplies HTTP responses for success, rejection, missing Wi-Fi, incomplete data and a mismatched nonce.
- `tests/layout.lua` checks the bounds of the welcome screen, QR display, conversation and keyboard. `tests/languages.lua` checks all 18 catalogs and their parameters.
- `tests/roundtrip.lua` starts with a test session and checks LuaGram requests for dialogs, history, a reply and the refreshed inbox. The transport returns controlled responses. No messages leave the test process.

The reader test double never connects to a live account. The dedicated connection check proves a fresh exchange and an encrypted ping. See the [private Studio and live account checks](reader.md) for QR approval, session persistence and device tests.

Keep application credentials, QR images, authorization keys, session data, private Studio links and real chats out of fixtures, logs and issue reports.

## Keep Studio and GitHub aligned

Work from the Git checkout. Commit changes to the reader under `app/`. The two small diffs in `tools/patches/` expose additional peer and message fields after the pinned LuaGram files have passed checksum verification. Update the pin and retire the diffs once the dependency includes those fields. The [emoji inputs](emoji.md) also have their own checksums.

Run `tools/check` in a separate clean checkout if an enrolled preview is bound to `dist/papergram`. Normal builds replace that folder. Use the following read-only comparison in the bound checkout before and after a Studio sync.

```bash
LUA=lua5.4 LUAGRAM_ROOT=.tools/luagram bash tools/bundle --verify-studio
```

This rebuilds a private template in a temporary directory and compares it with the locally bound workspace. It excludes Studio binding metadata and the encrypted envelope value. The check fails on changed reader files, translations, images or provider logic. It does not contact the live editor. Use the official Studio plugin to check the project revision and sync the validated bundle. Do not commit the bound directory. Pull requests test both a matching build and deliberate drift.

## Private Studio preview

Build with `PAPERGRAM_STUDIO_INPUT=1 LUA=lua5.4 bash tools/bundle`. This variant stages `tools/studio-input.lua` as the provider and omits the browser configuration declarations. When switching an existing Studio project, sync the configuration change through the same plugin session so Studio clears its old injection markers. No application credentials or publisher files enter either bundle.

The [reader guide](reader.md) covers the offline publisher helper, file import and session restore. The standard CI artifact uses the normal provider. Tests exercise both providers and drive the private flow from the reader’s welcome button.

The launcher uses a plane for the 88 × 88 small icon and the plane above Papergram for the 200 × 150 large icon. Declare both keys explicitly in the manifest to prevent Studio from generating additional monogram assets.

## Encrypted GitHub build

1. Start the private preview on the intended simulator. It creates an X25519 key pair in app-private storage and writes **only the public key** to `papergram-public.txt` in the simulator’s Card folder. The same simulator reuses its private key across restarts.
2. In the Papergram repository, create the GitHub environment `papergram-studio` under **Settings → Environments**. Limit deployments to the protected `main` branch. Verify the recipient with the simulator owner, then set the environment **variable** `PAPERGRAM_STUDIO_PUBLIC_KEY` to the 64 lowercase hexadecimal characters from the public file. A substituted public key would let someone else read the build.
3. Set environment **secrets** `PAPERGRAM_API_ID` and `PAPERGRAM_API_HASH` for the publisher’s own Telegram application. For encrypted restore add `PAPERGRAM_VAULT_KEY`, an independent random 32-byte key in hexadecimal dedicated to this preview. Retain it when building updates. Without it, sessions last until the preview closes. GitHub needs no phone number, Telegram password, user session or QR token.
4. Run **Test and package Papergram** on `main`. A push to main also builds the private artifact when the recipient variable is set. The environment is never attached to pull request jobs. Only the Node sealing step receives the credentials.
5. Use the `papergram-studio-encrypted` artifact from the successful main run for the intended commit. Verify the provider checksum in the build summary. Transfer the extracted project to the same Studio preview with the existing Studio binding. The ordinary `papergram-studio-source` artifact remains an empty template. Neither artifact contains a Telegram user session.

The encrypted artifact expires after one day. Repository readers may be able to download it. Its contents are encrypted to one simulator using an ephemeral X25519 key, HKDF-SHA256 and AES-256-GCM. The recipient and sender keys are bound to the ciphertext. Encryption alone cannot identify the sender. Only accept a package from the trusted workflow and restrict access to the Studio project. Someone able to edit running app code can access decrypted data.

App-private simulator storage is not a hardware keystore. Clearing app data or moving to another browser may require re-enrollment. Never publish the preview build to the store. The optional preview key does not enable unattended lock-screen access.
