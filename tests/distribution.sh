#!/usr/bin/env bash
# Every shipped file other than the encrypted module must be identical.
# Keep deterministic, synthetic registrations out of the source tree.
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export LUA_PATH='dist/test/?.lua;;'
unset PAPERGRAM_API_ID PAPERGRAM_API_HASH PAPERGRAM_STUDIO_PUBLIC_KEY
if node tools/seal-studio.mjs --release "$work/missing" > /dev/null 2>&1; then exit 1; fi
export PAPERGRAM_API_ID=123
export PAPERGRAM_API_HASH=ffffffffffffffffffffffffffffffff
export PAPERGRAM_VAULT_KEY=unused-never-ship
export PAPERGRAM_READER_PUBLIC_KEY=unused-never-ship
bash tools/bundle --test
rm dist/test/app_registration.lua
node tools/seal-studio.mjs --release dist/test/app_registration.lua
root=dist/test
test ! -e "$root/docs/studio.configuration.json"
test ! -e "$root/studio_key.lua"
if grep -rqE 'unused-never-ship|Reader activation|PAPERGRAM_VAULT_KEY|__APP_CONFIG_|papergram-public.txt' "$root"; then
    echo 'Unexpected setup path or sensitive value in app.' >&2
    exit 1
fi
"${LUA:-lua}" -e 'local r = require("app_registration"); assert(r.api_id == 123 and r.api_hash == ("f"):rep(32) and r.dc == 2 and not r.key)'
"${LUA:-lua}" tests/first_install.lua --packaged
mv "$root" "$work/release"
export PAPERGRAM_STUDIO_PUBLIC_KEY
PAPERGRAM_STUDIO_PUBLIC_KEY=$(node -e 'process.stdout.write(require("node:crypto").generateKeyPairSync("x25519").publicKey.export({type:"spki",format:"der"}).subarray(-32).toString("hex"))')
bash tools/bundle --sealed
root=dist/distribution
test -s "$root/app_registration.lua.sealed"
test ! -e "$root/app_registration.lua"
! grep -rqF "$PAPERGRAM_API_HASH" "$root" || exit 1
diff -qr --exclude=app_registration.lua --exclude=app_registration.lua.sealed "$work/release" "$root"
bash tools/bundle --test
echo "One registration for every supported device, sealed CI delivery and clean test rebuild passed"
