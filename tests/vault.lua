local vault = require("vault")
local key = string.rep("K", 32)
local session = { api_id = 42, dc = 3, auth_key = string.rep("A", 256) }
local ctx = { storage = {}, crypto = {}, random = {}, state = {} }
local saved

function ctx.storage:read(name)
    assert(name == "session.lgs")
    if not saved then return nil, "not_found" end
    return saved
end
function ctx.storage:exists(name) return self:read(name) ~= nil end
function ctx.storage:write(name, data)
    assert(name == "session.lgs" and data:sub(1, 4) == "LGS2")
    assert(not data:find(key, 1, true) and not data:find(session.auth_key, 1, true))
    if self.full then return nil, "io_error" end
    saved = data
    return true
end
function ctx.storage:remove(name)
    assert(name == "session.lgs")
    saved = nil
    return true
end
-- Emulate only the XTApp API boundary. Bind each successful encryption
-- to its original arguments, rejecting any modified parameter on decrypt.
local records, counter = {}, 0
function ctx.random:bytes(n)
    assert(n == 12)
    counter = counter + 1
    return string.rep(string.char(counter), n)
end
function ctx.crypto:aes_gcm_encrypt(k, nonce, data, aad)
    assert(k == key and #nonce == 12 and not records[nonce])
    assert(aad == "Papergram session LGS2" and data:sub(1, 4) == "LG01")
    local blob = string.rep("C", #data) .. string.rep("T", 16)
    records[nonce] = { plain = data, sealed = blob, aad = aad }
    return blob
end
function ctx.crypto:aes_gcm_decrypt(k, nonce, blob, aad)
    local record = records[nonce]
    if k ~= key or not record or record.sealed ~= blob or aad ~= record.aad then
        return nil, "auth_failed"
    end
    return record.plain
end

assert(not vault.exists(ctx) and not vault.load(ctx, key))
assert(not vault.seal(ctx, {}, key) and not vault.seal(ctx, session, key:sub(1, 16)))
assert(not vault.seal(ctx, {api_id = 42, dc = 2, auth_key = ("\0"):rep(256)}, key))
assert(not vault.seal(ctx, {api_id = 42, dc = 2, auth_key = session.auth_key, test = true}, key))
assert(vault.seal(ctx, session, key) and vault.exists(ctx) and #saved == 298)
assert(vault.load(ctx, key).auth_key == session.auth_key)
session.salt = "12345678"
assert(vault.seal(ctx, session, key) and #saved == 306)
assert(vault.load(ctx, key).salt == session.salt and counter == 2)
assert(not vault.load(ctx, nil) and not vault.load(ctx, key:rep(2)))
local original = saved
for _, bad in ipairs({
    "LG01" .. original:sub(5), "LGS1" .. original:sub(5), original:sub(1, -2), original .. "extra",
    "LGS2!" .. original:sub(6), original:sub(1, -2) .. "!",
}) do
    saved = bad
    assert(not vault.load(ctx, key) and saved == bad)
end
saved = original
assert(not vault.legacy(ctx))
-- A correctly authenticated legacy record remains readable. Relabeling an
-- LGS2 record by itself failed above because the old tag binds the version.
local record = records[original:sub(5,16)]
record.aad = "Papergram session LGS1"
saved = "LGS1" .. original:sub(5)
assert(vault.legacy(ctx) and vault.load(ctx, key).auth_key == session.auth_key)
saved, record.aad = original, "Papergram session LGS2"
assert(select(2, vault.load(ctx, string.rep("X", 32))) == "auth_failed")
ctx.storage.full = true
assert(not vault.seal(ctx, session, key) and saved == original)
ctx.storage.full = false
ctx.crypto.aes_gcm_encrypt = function() return nil, "unavailable" end
assert(not vault.seal(ctx, session, key) and saved == original)
ctx.random.bytes = function() return nil, "unavailable" end
assert(not vault.seal(ctx, session, key) and saved == original)
assert(vault.erase(ctx) and not vault.exists(ctx) and not next(ctx.state))
print("Encrypted session storage and tamper detection passed")
