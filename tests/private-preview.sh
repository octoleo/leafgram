#!/usr/bin/env bash
# Exercise the final artifact with synthetic registration and an isolated
# recipient. Always leave the default CI artifact unconfigured.
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export LUA_PATH='dist/papergram/?.lua;;'
export PAPERGRAM_SEALED_FILE="$work/preview"
unset PAPERGRAM_READER_PUBLIC_KEY PAPERGRAM_READER_SEALED_FILE PAPERGRAM_VAULT_KEY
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

# Exercise the bundled provider with two independently decrypted fixtures.
# No real credentials, private keys or sessions are used for these checks.
export PAPERGRAM_READER_SEALED_FILE="$work/reader"
rm "$PAPERGRAM_SEALED_FILE"
node --input-type=module <<'JS'
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { createDecipheriv, createPublicKey, diffieHellman, generateKeyPairSync, hkdfSync } from 'node:crypto';
import { readFileSync, writeFileSync } from 'node:fs';
const studio = generateKeyPairSync('x25519');
const reader = generateKeyPairSync('x25519');
const raw = pair => pair.publicKey.export({format:'der', type:'spki'}).subarray(-32);
const {PAPERGRAM_SEALED_FILE: first, PAPERGRAM_READER_SEALED_FILE: second} = process.env;
execFileSync(process.execPath, ['tools/seal-studio.mjs', first, second], {env: {
  PAPERGRAM_STUDIO_PUBLIC_KEY: raw(studio).toString('hex'),
  PAPERGRAM_READER_PUBLIC_KEY: raw(reader).toString('hex'),
  PAPERGRAM_API_ID: '123', PAPERGRAM_API_HASH: 'af'.repeat(16), PAPERGRAM_VAULT_KEY: 'bc'.repeat(32),
}});
function open(path, pair) {
  const bytes = Buffer.from(readFileSync(path, 'ascii'), 'hex');
  const sender = bytes.subarray(0, 32);
  const publicKey = createPublicKey({format:'jwk', key:{kty:'OKP', crv:'X25519', x:sender.toString('base64url')}});
  const shared = diffieHellman({privateKey:pair.privateKey, publicKey});
  const context = Buffer.from('Papergram Studio v1');
  const info = Buffer.concat([sender, raw(pair)]);
  const key = hkdfSync('sha256', shared, context, info, 32);
  const cipher = createDecipheriv('aes-256-gcm', key, bytes.subarray(32,44));
  cipher.setAAD(Buffer.concat([context, info]));
  cipher.setAuthTag(bytes.subarray(-16));
  const plain = Buffer.concat([cipher.update(bytes.subarray(44,-16)), cipher.final()]);
  writeFileSync(path + '.fixture', plain, {flag:'wx', mode:0o600});
}
assert.throws(() => open(first, reader));
assert.throws(() => open(second, studio));
open(first, studio);
open(second, reader);
JS
PAPERGRAM_STUDIO_INPUT=1 bash tools/bundle
bash tools/bundle --verify-studio
"${LUA:-lua}" - <<'LUA'
local provider, sealed = require("provider"), require("studio_key")
local ctx = {files = setmetatable({}, {__index=function() error("Unexpected card access") end})}
local function read(path)
    local file = assert(io.open(path, "rb"))
    local bytes = file:read("a")
    file:close()
    return bytes
end
local function open(saved)
    local result, reason
    provider.open(ctx, saved, function(access, err) result, reason = access, err end)
    return result, reason
end
for i,name in ipairs({"PAPERGRAM_SEALED_FILE", "PAPERGRAM_READER_SEALED_FILE"}) do
    local path = os.getenv(name)
    local expected, plaintext = read(path), read(path .. ".fixture")
    local calls = 0
    sealed.open = function(_, envelope)
        calls = calls+1
        if envelope == expected then return plaintext end
        return nil, "auth_failed"
    end
    local login = assert(open(false))
    assert(calls == i and login.login.api_id == 123 and login.login.api_hash == ("af"):rep(16))
    assert(#login.key == 32 and (login.key == ("\xbc"):rep(32)) == (i == 1))
    local restored = assert(open(true))
    assert(not restored.login and restored.key == login.key)
    ctx.lock = {}
    assert(provider.unlock_key(ctx) == login.key and calls == i*3)
    assert(select(2, open(true)) == "inactive")
    ctx.lock = nil
end
sealed.open = function() return nil, "auth_failed" end
assert(select(2, open(false)) == "preview_recipient" and not provider.unlock_key(ctx))
local calls = 0
sealed.open = function() calls = calls+1; return nil, "io_error" end
assert(select(2, open(true)) == "preview_invalid" and calls == 1)
sealed.open = function() return "untrusted" end
assert(not open(false) and not provider.unlock_key(ctx))
LUA
echo 'invalid' > "$PAPERGRAM_READER_SEALED_FILE"
if PAPERGRAM_STUDIO_INPUT=1 bash tools/bundle; then exit 1; fi
unset PAPERGRAM_READER_SEALED_FILE
echo 'invalid' > "$PAPERGRAM_SEALED_FILE"
if PAPERGRAM_STUDIO_INPUT=1 bash tools/bundle; then exit 1; fi
unset PAPERGRAM_SEALED_FILE
bash tools/bundle
test -f dist/papergram/docs/studio.configuration.json
test ! -e dist/papergram/studio_key.lua
cmp app/provider.lua dist/papergram/provider.lua
echo "Encrypted preview packaging, private sign-in and clean public rebuild passed"
