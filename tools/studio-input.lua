-- Private Studio and reader builds. The publisher can enroll two devices
-- without sharing a Telegram session or a local vault key.
local M = {}
local filename, limit = "papergram.txt", 1024
local cached
-- The private build embeds only authenticated ciphertext. An empty string
-- allows initial enrollment and the developer's one-time file import.
local envelope = ""
local reader_envelope = ""
local sealed = envelope ~= "" or reader_envelope ~= ""

function M.public_key(ctx)
    if ctx.lock then return nil, "inactive" end
    local ok, text, reason = pcall(require("studio_key").public, ctx)
    if not ok then return nil, "invalid_key" end
    return text, reason
end

function M.prepare(ctx)
    if ctx.lock or not ctx.storage or not ctx.storage.read then return end
    if sealed then
        local public, reason = M.public_key(ctx)
        if not public then return nil, reason end
        return true
    end
    return require("studio_key").prepare(ctx)
end

local function parse(text, saved)
    local fields = {}
    text = text:gsub("^\239\187\191", "") -- UTF-8 BOM from a text editor
    for line in text:gmatch("[^\r\n]+") do
        if line:find("%S") then
            local key, value = line:match("^%s*PAPERGRAM_([A-Z_]+)%s*=%s*(%x*)%s*$")
            if (key ~= "API_ID" and key ~= "API_HASH" and key ~= "VAULT_KEY")
                or fields[key] then return nil, "preview_format" end
            fields[key] = value
        end
    end

    local access = {}
    local hex = fields.VAULT_KEY or ""
    if hex ~= "" then
        if #hex ~= 64 or hex:match("^0+$") then return nil, "preview_key" end
        access.key = hex:gsub("..", function(pair) return string.char(tonumber(pair, 16)) end)
    end
    if saved then
        if not access.key then return nil, "preview_key" end
        return access
    end

    local raw, hash = fields.API_ID or "", fields.API_HASH or ""
    local id = raw:match("^[1-9]%d*$") and tonumber(raw)
    if math.type(id) ~= "integer" or id > 0x7fffffff or #hash ~= 32 then
        return nil, "preview_format"
    end
    access.login = {dc = 2, api_id = id, api_hash = hash:lower()}
    return access
end

-- A different recipient yields an authentication failure. Never retry a
-- storage or runtime error, and never import from the card in a sealed build.
local function sealed_access(ctx, saved)
    local studio = require("studio_key")
    for _, candidate in ipairs({envelope, reader_envelope}) do
        if candidate ~= "" then
            local ok, text, err = pcall(studio.open, ctx, candidate)
            if not ok then return nil, "preview_invalid" end
            if text then
                if type(text) ~= "string" or #text > limit then return nil, "preview_invalid" end
                local access = parse(text, false)
                if not access or ((saved or candidate == reader_envelope) and not access.key) then
                    return nil, "preview_invalid"
                end
                if saved then access.login = nil end
                return access
            end
            if err ~= "auth_failed" then return nil, "preview_invalid" end
        end
    end
    return nil, "preview_recipient"
end

function M.open(ctx, saved, done)
    if ctx.lock then return done(nil, "inactive") end
    if sealed then return done(sealed_access(ctx, saved)) end
    if not ctx.files then return done(nil, "preview_read") end
    local size, err = ctx.files:size(filename)
    if not size then
        if err ~= "not_found" then return done(nil, "preview_read") end
        -- A newly supplied file always wins over a cancelled connection.
        if not saved and cached then return done(cached) end
        return done(nil, saved and "preview_unlock" or "preview_missing")
    end
    cached = nil
    if size == 0 or size > limit then return done(nil, "preview_format") end
    local text = ctx.files:read(filename, 0, size)
    if not text or #text ~= size then return done(nil, "preview_read") end
    local access, reason = parse(text, saved)
    if not access then return done(nil, reason) end
    -- Only consume the exact preview file, after validation and before any RPC.
    if not ctx.files:remove(filename) then return done(nil, "preview_remove") end
    if not saved then cached = access end
    return done(access)
end

-- English-only publisher guidance. No path or submitted value is echoed.
local guidance = {
    preview_recipient = "This private build was made for another device.",
    preview_invalid = "Could not open the private registration. Check storage and the publisher build.",
    preview_missing = "Add papergram.txt in Studio’s Card folder, then choose Sign in again.",
    preview_unlock = "Add your original papergram.txt in Studio’s Card folder to unlock chats.",
    preview_format = "Check papergram.txt. Use a numeric app ID and a 32-character hexadecimal app hash. Replace the file and try again.",
    preview_key = "Use the original 64-character hexadecimal session key to unlock chats. For a new login, you can leave the key blank.",
    preview_read = "Studio could not read papergram.txt. Check the Card folder and try again.",
    preview_remove = "Studio could not clear the imported file. Remove it from the Card folder before trying again.",
}

function M.guidance(reason)
    return guidance[reason]
end

function M.reset()
    cached = nil
end

-- A network-enabled wake has no foreground UI. Never read a card file on a timer.
function M.unlock_key(ctx)
    if not sealed then return nil, "no_keystore" end
    local access, reason = sealed_access(ctx, true)
    if not access then return nil, reason end
    return access.key
end

return M
