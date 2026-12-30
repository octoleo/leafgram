-- Exercise the reader's vault policy offline. The host doubles check
-- argument binding and state transitions, not cryptographic strength.
local vault = require("vault")
local codec = require("luagram.session")
local key, other = ("K"):rep(32), ("X"):rep(32)
local session = {api_id=42, dc=3, auth_key=("A"):rep(256), salt="12345678"}
local pin, replacement = "0042", "000123456789"
local ctx = {storage={}, crypto={}, hash={}, random={}, state={}, clock={}}
local saved, persisted, now = nil, {}, 1700000000

local function copy(value)
    if type(value) ~= "table" then return value end
    local result = {}
    for k,v in pairs(value) do result[k] = copy(v) end
    return result
end

function ctx.clock:now() return {valid=not self.invalid, epoch_sec=now} end
function ctx:save_state()
    if self.fail_save then return nil, "io_error" end
    persisted = copy(self.state)
    return true
end
local function restart()
    ctx.state = copy(persisted)
    package.loaded.vault = nil
    vault = require("vault")
end
function ctx.storage:read(name)
    assert(name == "session.lgs")
    if not saved then return nil, "not_found" end
    return saved
end
function ctx.storage:exists(name) return self:read(name) ~= nil end
function ctx.storage:write(name, bytes)
    assert(name == "session.lgs")
    for _,secret in ipairs({key, session.auth_key, pin, replacement}) do
        assert(not bytes:find(secret, 1, true))
    end
    if self.full then return nil, "io_error" end
    saved = bytes
    return true
end
function ctx.storage:remove(name)
    assert(name == "session.lgs")
    saved = nil
    return true
end

-- Allocate distinct byte strings for distinct HMAC inputs. Repeated
-- calls must reproduce the same result even after reopening the app.
local records, tags, counter = {}, {}, 0
local function token(n)
    counter = counter+1
    return string.pack(">I4", counter) .. ("!"):rep(n-4)
end
function ctx.random:bytes(n) return token(n) end
function ctx.hash:hmac_sha256(k, data)
    assert(type(k) == "string" and type(data) == "string")
    tags[k] = tags[k] or {}
    tags[k][data] = tags[k][data] or token(32)
    return tags[k][data]
end
function ctx.crypto:aes_gcm_encrypt(k, nonce, plain, aad)
    assert(#k == 32 and #nonce == 12 and not records[nonce])
    local blob = token(#plain+16)
    records[nonce] = {key=k, plain=plain, aad=aad, blob=blob}
    return blob
end
function ctx.crypto:aes_gcm_decrypt(k, nonce, blob, aad)
    local record = records[nonce]
    if not record or record.key ~= k or record.blob ~= blob or record.aad ~= aad then
        return nil, "auth_failed"
    end
    return record.plain
end

local function denied(expected, result, err, remaining)
    assert(result == nil and err == expected, "expected "..expected..", got "..tostring(err))
    return remaining
end
local function grant(current)
    local apply = assert(vault.authorize_pin(ctx, key, current))
    assert(type(apply) == "function")
    return apply
end
local function unlocked(digits)
    local loaded = assert(vault.load(ctx, key, digits))
    assert(codec.encode(loaded) == codec.encode(session))
end

assert(not vault.has_pin(ctx) and not vault.authorize_pin(ctx, key))
-- Authenticate version-specific records from both pre-PIN formats.
for _,version in ipairs({"LGS1", "LGS2"}) do
    local nonce = ctx.random:bytes(12)
    saved = version .. nonce .. ctx.crypto:aes_gcm_encrypt(
        key, nonce, codec.encode(session), "Papergram session "..version)
    assert(not vault.has_pin(ctx))
    unlocked()
    assert(grant()(pin) and vault.has_pin(ctx))
    assert(vault.legacy(ctx) == (version == "LGS1"))
    unlocked(pin)
    assert(grant(pin)(nil) and saved:sub(1,4) == version)
end
local original = saved
for _,invalid in ipairs({"", "123", "1234567890123", "12a4", " 1234", "1234\n", 1234}) do
    assert(not grant()(invalid))
    assert(saved == original and not vault.has_pin(ctx))
end
local create = grant()
assert(create(pin) and vault.has_pin(ctx))
denied("inactive", create(nil))
restart()
assert(vault.has_pin(ctx))
denied("pin_required", vault.load(ctx, key))
denied("pin_required", vault.authorize_pin(ctx, key))
assert(not vault.load(ctx, other, pin))
denied("invalid_pin", vault.load(ctx, key, "42"))
denied("incorrect_pin", vault.load(ctx, key, "00042"))
unlocked(pin)

-- Foreground unlock and changing the PIN share a persistent failure
-- counter. Neither a restart nor a standby wake may reset the deadline.
denied("incorrect_pin", vault.load(ctx, key, "0420"))
restart()
denied("incorrect_pin", vault.authorize_pin(ctx, key, "1042"))
assert(denied("pin_wait", vault.load(ctx, key, "0043")) == 5)
restart()
assert(denied("pin_wait", vault.authorize_pin(ctx, key, pin)) == 5)
ctx.lock = {}
unlocked()
denied("inactive", vault.authorize_pin(ctx, key, pin))
ctx.lock = nil
now = now+4
assert(denied("pin_wait", vault.load(ctx, key, pin)) == 1)
now = now+1
for _,delay in ipairs({10,20,40,80,160,300,300}) do
    assert(denied("pin_wait", vault.load(ctx, key, "0043")) == delay)
    now = now+delay
end
unlocked(pin)
restart()

-- Invalid clocks and failed persistence may never grant access. Once
-- persistence fails, a later preferences save must not lock the app forever.
ctx.clock.invalid = true
denied("invalid_clock", vault.load(ctx, key, pin))
ctx.clock.invalid = false
ctx.fail_save = true
denied("pin_unavailable", vault.load(ctx, key, "9999"))
ctx.fail_save = false
assert(denied("pin_wait", vault.authorize_pin(ctx, key, pin)) == 300)
assert(ctx:save_state())
restart()
now = now+300
unlocked(pin)

-- Preserve the old envelope if a write fails. A successful change
-- invalidates every earlier grant, even one from the same session.
local previous = saved
local change = grant(pin)
ctx.storage.full = true
denied("io_error", change(replacement))
assert(saved == previous)
ctx.storage.full = false
denied("inactive", change(replacement))
unlocked(pin)
local stale = grant(pin)
assert(grant(pin)(replacement))
local changed = saved
assert(changed ~= previous and not stale(nil) and saved == changed)
denied("incorrect_pin", vault.load(ctx, key, pin))
unlocked(replacement)

-- Changing a byte, including a version downgrade, must never allow an
-- unattended read or grant a way to turn off the PIN.
for _,damaged in ipairs({
    "LGS2" .. changed:sub(5), "LGP1" .. changed:sub(5), changed:sub(1,-2), changed.."!",
    changed:sub(1,-2) .. string.char(changed:byte(-1) ~ 1),
}) do
    saved = damaged
    assert(not vault.load(ctx, key, replacement))
    assert(not vault.authorize_pin(ctx, key, replacement))
    ctx.lock = {}
    assert(not vault.load(ctx, key))
    ctx.lock = nil
    assert(saved == damaged)
end
saved = changed
unlocked(replacement)
assert(grant(replacement)(nil))
restart()
assert(not vault.has_pin(ctx))
unlocked()
local obsolete = grant()
assert(vault.erase(ctx))
assert(not obsolete(pin) and not vault.exists(ctx))
print("Vault PIN changes, persisted cooldown, standby isolation and stale grants passed")
