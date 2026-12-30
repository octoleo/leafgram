#!/usr/bin/env bash
# Exercise the final artifact with synthetic registration and an isolated
# recipient. Always leave the default CI artifact unconfigured.
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export LUA_PATH='dist/leafgram/?.lua;;'
export LEAFGRAM_SEALED_FILE="$work/preview"
LEAFGRAM_STUDIO_PUBLIC_KEY=$(node -e 'const c=require("node:crypto");process.stdout.write(c.generateKeyPairSync("x25519").publicKey.export({type:"spki",format:"der"}).subarray(-32).toString("hex"))') \
    LEAFGRAM_API_ID=217638119 LEAFGRAM_API_HASH=6a558a97ee1438fd51d8af38bcf97da9 \
    node tools/seal-studio.mjs "$LEAFGRAM_SEALED_FILE"
LEAFGRAM_STUDIO_INPUT=1 bash tools/bundle
test ! -e dist/leafgram/docs/studio.configuration.json
bash tools/bundle --verify-studio
printf '\n-- drift\n' >> dist/leafgram/inbox.lua
if bash tools/bundle --verify-studio >/dev/null; then exit 1; fi
if grep -Eq '217638119|6a558a97ee1438fd51d8af38bcf97da9|__APP_CONFIG_' dist/leafgram/provider.lua; then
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
    return "LEAFGRAM_API_ID=123\nLEAFGRAM_API_HASH=" .. ("af"):rep(16)
        .. "\nLEAFGRAM_VAULT_KEY=" .. ("bc"):rep(32)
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
echo 'invalid' > "$LEAFGRAM_SEALED_FILE"
if LEAFGRAM_STUDIO_INPUT=1 bash tools/bundle; then exit 1; fi
unset LEAFGRAM_SEALED_FILE
bash tools/bundle
test -f dist/leafgram/docs/studio.configuration.json
test ! -e dist/leafgram/studio_key.lua
cmp app/provider.lua dist/leafgram/provider.lua
echo "Encrypted preview packaging, private sign-in and clean public rebuild passed"
