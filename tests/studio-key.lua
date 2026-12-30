-- The Lua adapter must supply the same byte strings as the publisher.
-- RFC 7748 section 6.1 test keys only. The publisher's independent fixture
-- uses Alice as the preview and Bob as the ephemeral sender.
local studio = dofile("tools/studio-key.lua")
local function raw(hex)
    return (hex:gsub("..", function(pair) return string.char(tonumber(pair, 16)) end))
end
local function hex(bytes)
    return (bytes:gsub(".", function(c) return ("%02x"):format(c:byte()) end))
end
local private = raw("77076d0a7318a57d3c16c17251b26645df4c2f87ebc0992ab177fba51db92c2a")
local public = raw("8520f0098930a754748b7ddcb43ef75a0dbf3a0d26381af4eba4a98eaa9b4e6a")
local sender = raw("de9edb7d7b7dc1b4d35b61c2ece435373f8343c85b78674dadfc7e146f882b4f")
local shared = raw("4a5d9d5ba4ce2de1728e3bf480350f25e07e21c947d19e3376f09b3c1e161742")
local prk = raw("a0cc74dc5be2f9aa5606dd0b665edd3d0c948550bf2c821fa25f8ffba811b968")
local key = raw("5a28ee7a5c19b555380c1dfd4482f8de9457c08bbdede5a10cb97e922cb3d578")
local iv = raw("000102030405060708090a0b")
local ciphertext = raw("90e8a5263c5121f709e1454aa8b2e5c29bf4a6caf3af744316290738d9ff")
local envelope = hex(sender .. iv .. ciphertext)
local context = "Papergram distribution v1"

local ctx = {storage = {}, files = {}, crypto = {}, hash = {}, hex = {}, budget = {}}
local saved, card, fault
local created, writes, exports, extended = 0, 0, 0, 0
function ctx.storage:read(name)
    assert(name == "studio-x25519.key")
    if fault == "read" then return nil, "io_error" end
    if not saved then return nil, "not_found" end
    return saved
end
function ctx.storage:write(name, bytes)
    assert(name == "studio-x25519.key" and bytes == private and not saved)
    if fault == "write" then return nil, "limit_exceeded" end
    if fault == "dropped" then return true end
    saved, writes = bytes, writes + 1
    return true
end
function ctx.files:read(name, offset, count)
    assert(name == "papergram-public.txt" and offset == 0 and count == 65)
    if fault == "card_read" then return nil, "io_error" end
    if not card then return nil, "not_found" end
    return card:sub(1, count)
end
function ctx.files:write(name, text)
    assert(name == "papergram-public.txt" and text == hex(public))
    assert(saved == private and text ~= hex(private))
    if fault == "export" then return nil, "io_error" end
    card, exports = text, exports + 1
    return true
end
function ctx.hex:encode(bytes)
    if fault == "encode" then return hex(bytes):upper() end
    return hex(bytes)
end
function ctx.hex:decode(text) return raw(text) end
function ctx.budget:extend() extended = extended + 1 end
function ctx.crypto:x25519_keypair()
    created = created + 1
    if fault == "generate" then return nil, "random_failed" end
    if fault == "short" then return private:sub(2), public end
    return private, public
end
function ctx.crypto:x25519_public(secret)
    assert(secret == private)
    if fault == "public" then return nil, "invalid_argument" end
    return public
end
function ctx.crypto:x25519(secret, peer)
    assert(secret == private and extended > 0)
    if peer ~= sender then return nil, "invalid_argument" end
    if fault == "zero" then return ("\0"):rep(32) end
    return shared
end
function ctx.hash:hmac_sha256(k, data)
    if k == context then
        assert(data == shared)
        if fault == "extract" then return nil, "invalid_argument" end
        return prk
    end
    assert(k == prk and data == sender .. public .. "\1")
    if fault == "expand" then return "short" end
    return key
end
function ctx.crypto:aes_gcm_decrypt(k, nonce, ct, aad)
    assert(k == key and aad == context .. sender .. public)
    if nonce ~= iv or ct ~= ciphertext then return nil, "auth_failed" end
    return "Papergram test"
end

local function fails(expected, value, err)
    assert(value == nil and err == expected, tostring(err))
end
package.loaded.studio_key = studio
fails("not_found", studio.open(ctx, envelope))
assert(created == 0 and not card)
ctx.lock = {}
fails("inactive", studio.public(ctx))
ctx.lock = nil
for _, issue in ipairs({"read", "generate", "short", "write", "dropped"}) do
    fault = issue
    assert(not studio.public(ctx) and not saved and not card)
end
-- Build key generation works without a card. The public key must correspond to
-- the stored identity, even if a different public key is on the card.
fault = nil
local files = ctx.files
ctx.files = nil
assert(studio.public(ctx) == hex(public))
assert(saved == private and writes == 1 and not card)
ctx.files, card = files, hex(sender)
assert(studio.public(ctx) == hex(public) and card == hex(sender))
fault = "encode"
fails("invalid_key", studio.public(ctx))
card = nil
fault = "export"
fails("io_error", studio.prepare(ctx))
assert(saved == private and writes == 1 and not card)
local generations = created
fault = nil
assert(studio.prepare(ctx) and exports == 1)
-- A fresh module instance must recover its identity from private storage.
studio = dofile("tools/studio-key.lua")
package.loaded.studio_key = studio
assert(studio.public(ctx) == hex(public))
assert(studio.prepare(ctx) and exports == 1)
card = nil
assert(studio.prepare(ctx) and exports == 2)
card = hex(public) .. "\n"
assert(studio.prepare(ctx) and exports == 3 and card == hex(public))
for _, issue in ipairs({"read", "card_read", "public"}) do
    fault = issue
    assert(not studio.prepare(ctx))
end
fault, saved = nil, "truncated"
fails("invalid_key", studio.public(ctx))
fails("invalid_key", studio.prepare(ctx))
fails("invalid_key", studio.open(ctx, envelope))
saved = private
assert(studio.open(ctx, envelope) == "Papergram test")
for _, input in ipairs({false, "", ("0"):rep(118), envelope:upper(), envelope .. "0",
    envelope .. "\n\n", ("a"):rep(8194), ("0"):rep(64) .. envelope:sub(65)}) do
    fails("invalid_envelope", studio.open(ctx, input))
end
fails("invalid_key", studio.open(ctx, "ff" .. envelope:sub(3)))
fails("auth_failed", studio.open(ctx, envelope:sub(1, 64) .. "ff" .. envelope:sub(67)))
fails("auth_failed", studio.open(ctx, envelope:sub(1, -3) .. ("%02x"):format(ciphertext:byte(-1) ~ 1)))
for _, issue in ipairs({"zero", "extract", "expand", "public"}) do
    fault = issue
    fails("invalid_key", studio.open(ctx, envelope))
end
fault = "read"
fails("io_error", studio.open(ctx, envelope))
assert(writes == 1 and created == generations and exports == 3 and saved == private)
print("Private Studio key persistence, public export and publisher envelope checks passed")
