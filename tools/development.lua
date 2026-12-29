-- One device, one encrypted file prepared by tools/provision.py. The reader
-- uses the first signed-out transport to request a QR. Telegram may ask it
-- to redeem that QR on a different DC using the matching independent key.
local session = require("luagram.session")
local tr = require("i18n").tr
local M = {development = true}
local file, record_size = "leafgram.dev", 266
local records = {LGD1 = 1, LGD2 = 5}
-- Version (4), nonce (12), records, ASCII hash (32) and AES-GCM tag (16).
-- Request one extra byte so even a valid file with trailing bytes is rejected.
local read_limit = 65 + records.LGD2 * record_size

local function decode(plain, count)
    if not plain or #plain ~= count * record_size + 32 then return end
    local hash = plain:sub(-32)
    if not hash:match("^%x+$") then return end
    local initial, by_dc, keys = nil, {}, {}
    for i = 1, count do
        local current = session.decode(plain:sub((i - 1) * record_size + 1, i * record_size))
        if not current or current.test or by_dc[current.dc]
            or (initial and current.api_id ~= initial.api_id)
            or keys[current.auth_key] or current.auth_key == ("\0"):rep(256) then return end
        initial = initial or current
        by_dc[current.dc], keys[current.auth_key] = current, true
    end
    return {
        api_id = initial.api_id, api_hash = hash, dc = initial.dc,
        key = function(dc, done)
            if by_dc[dc] then return done(by_dc[dc]) end
            done(nil, "key_unavailable")
        end,
    }
end

local function credentials(ctx, key)
    local data = ctx.files:read(file, 0, read_limit)
    if not data then return end
    local magic = data:sub(1, 4)
    local count = records[magic]
    if not count or #data ~= count * record_size + 64 then return end
    local plain = ctx.crypto:aes_gcm_decrypt(key, data:sub(5, 16), data:sub(17),
        "LeafGram developer " .. magic)
    local login = decode(plain, count)
    if not login then return end

    local function cleanup()
        -- A USB transfer might have replaced the file during the QR scan.
        local current, err = ctx.files:read(file, 0, read_limit)
        if not current then return err == "not_found" end
        if current ~= data then return false end
        return ctx.files:remove(file)
    end
    -- The public random nonce identifies this transfer across reader restarts.
    -- Neither a transport key nor an unlock code belongs in ctx.state.
    local id = data:sub(5, 16):gsub(".", function(c) return ("%02x"):format(c:byte()) end)
    return {key = key, login = login, cleanup = cleanup, transfer = id}
end

function M.open(ctx, saved, done)
    if not saved and not ctx.files:size(file) then return done(nil, "missing_file") end
    local _, err = ctx.input:text({title = tr("Unlock code"), secret = true, max_bytes = 48},
        function(_, text)
            if not text then return done(nil, "cancelled") end
            local code = text:lower():gsub("[%s%-]", "")
            if #code ~= 26 or code:find("[^a-z2-7]") then return done(nil, "locked") end
            local key = ctx.hash:sha256("LeafGram unlock v1:" .. code)
            if not key or #key ~= 32 then return done(nil, "locked") end
            if saved then return done({key = key}) end
            local access = credentials(ctx, key)
            if not access then return done(nil, "locked") end
            done(access)
        end)
    if err then done(nil, "keyboard_unavailable") end
end

-- The code is entered in the foreground only.
function M.unlock_key()
    return nil, "no_keystore"
end

return M
