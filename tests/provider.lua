local fill = dofile("tests/support/registration.lua")
local hash = ("a2"):rep(16)
local key = ("00ff"):rep(16)
local ctx = { state = {} }
local function open(provider, saved, expected)
    local called, access
    provider.open(ctx, saved, function(value, err)
        assert(not called and err == expected)
        called, access = true, value
    end)
    assert(called and not next(ctx.state))
    return access
end

-- Missing credentials always allow a public connectivity check. An
-- unconfigured build never opens a Telegram account or asks for an API ID.
open(require("provider"), false, "setup_required")
open(fill(), false, "setup_required")
for _, invalid in ipairs({"-3", "0", " 1", "1e5", "512.6", "2147483648"}) do
    open(fill(invalid, hash), false, "setup_required")
end
open(fill("123", "invalid"), false, "setup_required")
open(fill("123", hash, "short"), false, "invalid_key")
open(fill("123", hash, ("0"):rep(64)), false, "invalid_key")

local temporary = open(fill("123", hash:upper()), false)
assert(temporary.login.api_id == 123 and temporary.login.api_hash == hash)
assert(not temporary.key and temporary.login.dc == 2)
local persistent = open(fill("123", hash, key), false)
assert(persistent.key == ("\0\xff"):rep(16))
local restored = open(fill("", "", key), true)
assert(restored.key == persistent.key and not restored.login)
local private = fill("123", hash, key)
assert(not private.unlock_key(ctx))
ctx.lock = {}
open(private, false, "inactive")
open(private, true, "inactive")
ctx.lock = nil

-- Older encrypted sessions retain their existing local unlock flow.
local stored = "LGS2" .. ("b"):rep(294)
ctx.storage = {read = function() return stored end}
open(fill(), true, "locked")
stored = "LGS1" .. stored:sub(5)
ctx.input = {text = function(_, opts, done)
    assert(opts.secret and opts.title == "Unlock chats")
    done(ctx, ("a"):rep(26))
end}
ctx.hash = {sha256 = function(_, data)
    assert(data == "Papergram unlock v1:" .. ("a"):rep(26))
    return ("z"):rep(32)
end}
assert(open(fill(), true).key == ("z"):rep(32))
print("Private preview registration, optional vault key and legacy unlock passed")
