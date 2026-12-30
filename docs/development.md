# Build and test Papergram

Run these commands from the Papergram repository root. The build uses Bash, GNU coreutils, patch, GNU tar, OpenSSL and Lua 5.4 or 5.5. Git fetches LuaGram. Node.js runs the encrypted packaging tests. The offline suite needs no Telegram account or credentials.

## Prepare dependencies once

On Ubuntu, install the tools and fetch the same LuaGram commit used in CI.

```bash
sudo apt-get update
sudo apt-get install -y bash coreutils git lua5.4 nodejs openssl patch
git init .tools/luagram
git -C .tools/luagram fetch --depth=1 https://github.com/octoleo/luagram.git a169c0ef6f69f310e1260d11f75656117d81afe0
git -C .tools/luagram checkout --detach FETCH_HEAD
```

Alternatively set `LUAGRAM_ROOT` to a checkout of that commit containing `luagram.lua`.

## Build offline

With the dependencies present, run the following without network access.

```bash
LUA=lua5.4 bash tools/check
node tests/seal-studio.mjs
LUA=lua5.4 bash tests/private-preview.sh
```

This stages the project, checks LuaGram against `tools/luagram.sha256` and runs the Lua tests against the staged files. After verifying upstream hashes, `tools/package-schema.lua` groups the generated declarations into modules below Studio’s file-size warning threshold. It loads the packaged tables and compares every bucket and layer number against the originals. To stage the project alone, run `bash tools/bundle`. Edit `app/` and rebuild whenever you change the source. The build replaces `dist/papergram/` each time.

Point the [XTApp Studio plugin](https://github.com/linchuanXu/xtapp-studio-mcp-intl) at `dist/papergram/`, the folder containing `manifest.json`. GitHub Actions also builds with the reader's 32-bit Lua numeric widths and publishes the Studio source as `papergram-studio-source`.

## What the checks establish

- `tests/fingerprint.bash` checks the production public key. The wire, socket, stream and transport suites cover binary framing, cancellation, connection reuse and selection before private traffic.
- `tests/reader.lua` drives the entry point with keys and taps. `tests/pairing.lua` checks QR login, Telegram two-step verification, automatic inbox refresh on restart and the local PIN gate.
- `tests/layout.lua` checks the bounds of the welcome screen, QR display, conversation and keyboard. `tests/languages.lua` checks all 18 catalogs and their parameters.
- `tests/roundtrip.lua` starts with a test session and checks LuaGram requests for dialogs, history, a reply and the refreshed inbox. The transport returns controlled responses. No messages leave the test process.

The encrypted packaging tests exercise distinct Studio and reader recipients, key separation, update stability, rejection of mismatched envelopes and a clean public rebuild. The reader test double never connects to a live account. See the [private Studio and live account checks](reader.md) for QR approval, session persistence and device tests.

Keep application credentials, QR images, authorization keys, session data, private Studio links and real chats out of fixtures, logs and issue reports.

## Keep Studio and GitHub aligned

Work from the Git checkout. Commit changes to the reader under `app/`. The two small diffs in `tools/patches/` expose additional peer and message fields after the pinned LuaGram files have passed checksum verification. Update the pin and retire the diffs once the dependency includes those fields. The [emoji inputs](emoji.md) also have their own checksums.

Run `tools/check` in a separate clean checkout if an enrolled preview is bound to `dist/papergram`. Normal builds replace that folder. Use the following read-only comparison in the bound checkout before and after a Studio sync.

```bash
LUA=lua5.4 LUAGRAM_ROOT=.tools/luagram bash tools/bundle --verify-studio
```

This rebuilds a private template in a temporary directory and compares it with the locally bound workspace. It excludes Studio binding metadata and both encrypted envelope values. It checks reader files, translations, images, widget layouts and provider logic. Compare the complete `provider.lua` checksum with the trusted workflow summary separately. Use the official Studio plugin to check the live project revision and sync the validated bundle. Keep the binding and private build out of Git.

## Private Studio preview

Build with `PAPERGRAM_STUDIO_INPUT=1 LUA=lua5.4 bash tools/bundle`. This variant stages `tools/studio-input.lua` as the provider and omits the browser configuration declarations. When switching an existing Studio project, sync the configuration change through the same plugin session so Studio clears its old injection markers. Without sealed inputs, the template contains no application credentials.

The [reader guide](reader.md) covers the offline publisher helper, file import and session restore. The standard CI artifact uses the normal provider. Tests exercise both providers and drive the private flow from the reader’s welcome button.

The launcher uses a plane for the 88 × 88 small icon and the plane above Papergram for the 200 × 150 large icon. Declare both keys explicitly in the manifest to prevent Studio from generating additional monogram assets.

## Encrypted GitHub build

1. Start the unsealed private template on the intended simulator. It creates an X25519 key pair in app-private storage and writes **only the public key** to `papergram-public.txt` in the simulator’s Card folder. The same simulator reuses its private key across restarts.
2. In the Papergram repository, create the GitHub environment `papergram-studio` under **Settings → Environments**. Limit deployments to the protected `main` branch. Verify the recipient with the simulator owner, then set the environment **variable** `PAPERGRAM_STUDIO_PUBLIC_KEY` to the 64 lowercase hexadecimal characters from the public file. A substituted public key would let someone else read the build.
3. Set environment **secrets** `PAPERGRAM_API_ID` and `PAPERGRAM_API_HASH` for the publisher’s own Telegram application. For encrypted restore add `PAPERGRAM_VAULT_KEY`, an independent random 32-byte key in hexadecimal dedicated to this preview. Retain it when building updates. Without it, sessions last until the preview closes. GitHub needs no phone number, Telegram password, user session or QR token.
4. Run **Test and package Papergram** on `main`. A push to `main` also builds the private artifact when the Studio recipient is set. Confirm the encryption and upload steps ran. With no recipients, a push can pass while skipping those steps. Only the Node sealing step receives credentials. Pull requests have no access to this environment.
5. Use the `papergram-studio-encrypted` artifact from the successful main run for the intended commit. Verify the provider checksum in the build summary. Transfer the extracted project to the same Studio preview with the existing Studio binding. The ordinary `papergram-studio-source` artifact remains an empty template. Neither artifact contains a Telegram user session.

### Enroll a private reader

1. Install the private encrypted Studio build on the intended hardware reader. Choose **Sign in**. Scan **Reader activation** with a phone camera. Verify the 64 lowercase hexadecimal characters directly with the reader owner. This public key identifies the installation. The Telegram sign-in QR comes later.
2. Add the verified key as the **variable** `PAPERGRAM_READER_PUBLIC_KEY` in the same `papergram-studio` environment. Keep `PAPERGRAM_STUDIO_PUBLIC_KEY` unchanged. The two recipients must be distinct. A nonzero, randomly generated 32-byte `PAPERGRAM_VAULT_KEY` secret is required for this build. Preserve it across updates.
3. Run **Test and package Papergram** again on `main`. Verify and sync the new `papergram-studio-encrypted` artifact as above. Update the same reader without clearing its app storage. Choose **Sign in**, then scan the login QR in Telegram.

The CLI accepts `node tools/seal-studio.mjs STUDIO_PATH [READER_PATH]`. With the reader variable set, it requires the second path. The bundle uses `PAPERGRAM_SEALED_FILE` and `PAPERGRAM_READER_SEALED_FILE` for the two separate envelopes. Studio keeps its original vault key. HKDF-SHA256 derives the hardware vault key from that secret, the reader public key and the label `Papergram reader vault v1`. Rebuilding for the same device preserves its vault key while producing fresh ciphertext.

The artifact expires after one day. Repository readers may be able to download it. Each registration is encrypted with an ephemeral X25519 key, HKDF-SHA256 and AES-256-GCM. The sender and recipient keys are bound to the ciphertext. Encryption alone cannot identify the publisher. Only accept packages from the trusted workflow. Anyone able to edit the running app can access decrypted data.

Clearing app data or moving to another browser may require re-enrollment. On eligible installations the encrypted registration lets the lock-screen process reopen a saved session for unread counts after system consent. See [standby](reader.md#standby) and [Dynamic Desk privacy](reader.md#dynamic-desk). Never publish these private builds to the store or distribute them as a general release.
