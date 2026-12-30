#!/usr/bin/env bash
# Exercise the final artifact with synthetic registration and an isolated
# recipient. Always leave the default CI artifact unconfigured.
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export LUA_PATH='dist/papergram/?.lua;;'
export PAPERGRAM_SEALED_FILE="$work/preview"
PAPERGRAM_STUDIO_PUBLIC_KEY=$(node -e 'const c=require("node:crypto");process.stdout.write(c.generateKeyPairSync("x25519").publicKey.export({type:"spki",format:"der"}).subarray(-32).toString("hex"))') \
    PAPERGRAM_API_ID=217638119 PAPERGRAM_API_HASH=6a558a97ee1438fd51d8af38bcf97da9 \
    node tools/seal-studio.mjs "$PAPERGRAM_SEALED_FILE"
PAPERGRAM_STUDIO_INPUT=1 bash tools/bundle
test ! -e dist/papergram/docs/studio.configuration.json
bash tools/bundle --verify-studio
printf '\n-- drift\n' >> dist/papergram/inbox.lua
if bash tools/bundle --verify-studio >/dev/null; then exit 1; fi
if grep -Eq '217638119|6a558a97ee1438fd51d8af38bcf97da9|__APP_CONFIG_' dist/papergram/provider.lua; then
    echo "Found plaintext or configuration markers in private provider." >&2
    exit 1
fi
"${LUA:-lua}" - <<'LUA'
local prompt = require("provider")
local sealed = require("studio_key")
local ctx = {files = {size = function() error("Sealed builds must not request a card file.") end}}
local calls = 0
sealed.open = function(_, envelope)
    assert(#envelope > 120 and envelope:match("^%x+$"))
    calls = calls+1
    return "PAPERGRAM_API_ID=123\nPAPERGRAM_API_HASH=" .. ("af"):rep(16)
        .. "\nPAPERGRAM_VAULT_KEY=" .. ("bc"):rep(32)
end
local function open(saved)
    local result, reason
    prompt.open(ctx, saved, function(r, err) result, reason = r, err end)
    return result, reason
end
local login = assert(open(false))
assert(login.login.api_id == 123 and login.login.api_hash == ("af"):rep(16))
local unlock = assert(open(true))
assert(not unlock.login and unlock.key == login.key and #unlock.key == 32 and calls == 2)
ctx.lock = {net = true}
assert(prompt.unlock_key(ctx) == unlock.key)
ctx.lock = nil
sealed.open = function() return nil, "auth_failed" end
assert(not prompt.unlock_key(ctx))
assert(select(2, open(false)) == "preview_recipient")
LUA
echo 'invalid' > "$PAPERGRAM_SEALED_FILE"
if PAPERGRAM_STUDIO_INPUT=1 bash tools/bundle; then exit 1; fi
unset PAPERGRAM_SEALED_FILE
bash tools/bundle
test -f dist/papergram/docs/studio.configuration.json
test ! -e dist/papergram/studio_key.lua
cmp app/provider.lua dist/papergram/provider.lua
echo "Encrypted preview packaging, private sign-in and clean public rebuild passed"
