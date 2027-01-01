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

## Test offline

```bash
LUA=lua5.4 bash tools/check
node tests/seal-studio.mjs
LUA=lua5.4 bash tests/distribution.sh
```

The suite stages a credential-free tree under `dist/test`. It checks the upstream hashes and applies `tools/patches` only to the staged copy. A small set of pinned declarations covers the Telegram QR, scan, migration and password flow. The staged public-value validator reuses LuaGram’s group checks without initializing arithmetic tables for phone-assisted proofs. Other lookups load the full schema on demand. Every bucket must still match the pinned library.

At build time, `tools/package-loop.lua` expands the fixed inner loop of LuaGram’s 2048-bit product so Lua keeps the working values in local registers. All models run the same Lua code. The suite checks the staged implementation against LuaGram’s independent key exchange and two-step verification vectors. The [emoji inputs](emoji.md) also have checksums.

- `tests/first_install.lua` exercises the packaged app with isolated storage, the real LuaGram authorization and TL code, and simulated Telegram responses. Each profile runs with and without a two-step password. A fresh installation must show only Telegram login tokens as QR codes. Reopening must refresh the inbox without signing in again.
- `tests/pairing.lua` checks migration between Telegram data centers, cancellation, the local PIN gate, revocation and storage failure.
- `tests/layout.lua` checks key and touch controls, small screens, variable keyboards and bezel occlusion. The Ultra viewport is provisional. Device capabilities determine the layout at runtime.
- `tests/distribution.sh` exercises the generated application module, checks for retired activation paths and compares the local and encrypted packages. The encryption tests use synthetic credentials only.

## Build one app

Use one Telegram application registered for Papergram. On a trusted publisher machine, supply `PAPERGRAM_API_ID` and `PAPERGRAM_API_HASH` through the build environment. Never put them in Git. With the earlier dependencies installed, run

```bash
LUA=lua5.4 bash tools/bundle --release
```

Open `dist/papergram/` in [XTApp Studio](https://inkapp.xteink.com/studio). This same folder is the installation source for Pro, Classic, Neo, X6 and Ultra. It has no install form, reader registration or separate simulator provider. Each install generates a random 32-byte session key in its private storage. Never copy the simulator's private data into the app.

Only the generated `app_registration.lua` contains the shared application ID and API hash. As with other distributed client software, anyone with the package can recover them. Use application credentials dedicated to Papergram. Never include a Telegram authorization, password, vault key or QR image. Keep release trees, Studio metadata and local test files outside source control.

## GitHub build

On the protected main branch the `papergram-studio` environment supplies those two secrets and the publisher's `PAPERGRAM_STUDIO_PUBLIC_KEY` variable. No reader key or shared session key is used. Pull requests run the test suite without the publisher environment.

The `papergram-distribution` artifact carries the same release files. Because the repository is public, the workflow encrypts the generated module for delivery to the publisher. The archive expires after one day. This encryption ends during packaging, before preview or installation. The application itself has no build keys or decryption path for its registration.

1. Verify the commit, workflow run and artifact digest. Compare the files against the tested source, excluding only the generated registration module. Accept only trusted workflow output. Encryption to a public key does not authenticate the sender.
2. In the publisher's trusted Studio workspace, the build-only helper `tools/delivery.lua` uses `tools/studio-key.lua` to open the verified `app_registration.lua.sealed` payload. It accepts only the fixed application module format. For a new publisher workspace, `studio_key.prepare(ctx)` produces the public build key. Keep the private key in the workspace.
3. Save the result directly as `app_registration.lua` in the extracted release directory. Remove the temporary transfer file and the sealed input. Exclude all build helpers from the installation. The release must match a local build made with the same application credentials.
4. Run this directory in Studio, check the project revision and diagnostics, then push that same revision to the test reader. Never distribute the offline test tree. Keep the project binding when updating an existing workspace. See [reader checks](reader.md#live-checks-before-release) for hardware qualification.

## Optional phone sign-in

The browser, relay and device pairing UI live in Papergram. Follow the [deployment guide](cloudflare.md) to configure a build and the [phone protocol guide](phone.md) to verify it. Use Node 24 and a Chromium browser. Run the following after the ordinary suite, with the same Lua and LuaGram selections. To use a nonstandard browser location, set CHROME_BIN to its executable.

```bash
npm --prefix phone ci --ignore-scripts
npm --prefix phone test
LUA=lua5.4 bash tests/phone.sh
npm --prefix phone run build
npm --prefix phone run smoke
(cd phone && npx --no-install wrangler deploy --config relay/wrangler.jsonc --dry-run)
```

The interoperability test stages test-only public origins and synthetic account responses. Rebuild the intended package before delivery. For a local release set PAPERGRAM_PHONE_URL in the same shell that runs tools/bundle. Leave it unset to build a standalone package.
