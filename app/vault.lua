-- magic || 12-byte nonce || AES-256-GCM(payload) || 16-byte tag.
-- LGS1 (legacy unlock) and LGS2 (private key) hold the LG01 session.
-- LGP1 and LGP2 add a PIN verifier inside the same authenticated record.
-- Removing a separate settings file cannot turn a protected session into
-- an unprotected one. The PIN never replaces the reader's random key.
local codec = require("luagram.session")
local pin = require("pin_guard")
local M = {}
-- The private preview used session.lgs with a different key. Leave that record untouched.
local private, aad = "account.lgs", "Papergram session "
local min_size, max_size = 266 + 32, 274 + 32 -- LG01 with or without salt
-- Only a foreground authentication can authorize a desk preview. Retain
-- the encrypted record for comparison, never the PIN or decryption key.
local preview_record

local function valid_key(key)
    return type(key) == "string" and #key == 32
end

function M.exists(ctx)
    return ctx.storage:exists(private)
end

local function envelope(ctx)
    local bytes, err = ctx.storage:read(private)
    if not bytes then return nil, err end
    local version = bytes:sub(1, 4)
    local size = #bytes - (version:sub(3,3) == "P" and pin.size or 0)
    if (size ~= min_size and size ~= max_size) or not version:match("^LG[SP][12]$") then
        return nil, "invalid_envelope"
    end
    return bytes, version
end

function M.legacy(ctx)
    local bytes, version = envelope(ctx)
    return bytes ~= nil and version:sub(4) == "1"
end

function M.has_pin(ctx)
    local bytes, version = envelope(ctx)
    return bytes ~= nil and version:sub(3,3) == "P"
end

function M.can_preview(ctx)
    if ctx.lock or not preview_record or not ctx.storage then return false end
    local bytes, version = envelope(ctx)
    return bytes == preview_record and version:sub(3,3) == "S"
end

local function unlock(ctx, key, digits)
    if not valid_key(key) then return nil, "invalid_key" end
    local bytes, version = envelope(ctx)
    if not bytes then return nil, version end
    local plain, reason = ctx.crypto:aes_gcm_decrypt(key, bytes:sub(5,16), bytes:sub(17), aad .. version)
    if not plain then return nil, reason or "auth_failed" end
    if version:sub(3,3) == "P" then
        -- XTApp gives only the separate lock-screen VM a lock context.
        -- That VM can refresh the unread count, never open the inbox.
        if not ctx.lock then
            local ok, err, wait = pin.check(ctx, key, plain:sub(1,pin.size), digits)
            if not ok then return nil, err, wait end
        end
        plain = plain:sub(pin.size+1)
    end
    local session, err = codec.decode(plain)
    if not session then return nil, err end
    if session.test or session.auth_key == ("\0"):rep(256) then return nil, "invalid_session" end
    return session, nil, nil, bytes
end

function M.load(ctx, key, digits)
    local session, err, wait, bytes = unlock(ctx, key, digits)
    if not ctx.lock then preview_record = session and bytes or nil end
    return session, err, wait
end

local function write(ctx, session, key, version, guard)
    if not valid_key(key) then return nil, "invalid_key" end
    local ok, plain = pcall(codec.encode, session)
    if not ok or session.test or session.auth_key == ("\0"):rep(256) then return nil, "invalid_session" end
    plain = (guard or "") .. plain
    local nonce, err = ctx.random:bytes(12)
    if not nonce or #nonce ~= 12 then return nil, err or "random_failed" end
    local ciphertext, reason = ctx.crypto:aes_gcm_encrypt(key, nonce, plain, aad .. version)
    if not ciphertext or #ciphertext ~= #plain + 16 then return nil, reason or "encryption_failed" end
    local bytes = version .. nonce .. ciphertext
    local saved, why = ctx.storage:write(private, bytes)
    if not saved then return nil, why or "write_failed" end
    return true, nil, bytes
end

function M.seal(ctx, session, key)
    local ok, err = write(ctx, session, key, "LGS2")
    return ok, err
end

-- Authorize one edit against the exact record just authenticated. Never
-- retain the user's current PIN while they choose and confirm a new one.
function M.authorize_pin(ctx, key, current)
    if ctx.lock then return nil, "inactive" end
    local session, err, wait, original = unlock(ctx, key, current)
    if not session then return nil, err, wait end
    local used = false
    return function(digits)
        if used or ctx.lock or ctx.storage:read(private) ~= original then return nil, "inactive" end
        used = true
        local guard, reason
        if digits ~= nil then
            guard, reason = pin.create(ctx, key, digits)
            if not guard then return nil, reason end
        end
        local version = (guard and "LGP" or "LGS") .. original:sub(4,4)
        local ok, why, bytes = write(ctx, session, key, version, guard)
        if not ok then return nil, why end
        if ctx.storage:read(private) ~= bytes then return nil, "write_failed" end
        preview_record = digits == nil and bytes or nil
        return true
    end
end

-- A local deletion does not revoke a Telegram authorization.
function M.erase(ctx)
    preview_record = nil
    local ok, err = ctx.storage:remove(private)
    if ok then ctx.state.pin_delay = nil end
    return ok, err
end

return M
