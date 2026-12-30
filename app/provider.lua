-- XTApp substitutes these markers in the private Studio preview copy only.
-- The cloud project and repository contain the unfilled template. A filled
-- package contains plaintext credentials and must never be distributed.
local api_id = "__APP_CONFIG_PAPERGRAM_API_ID__"
local api_hash = "__APP_CONFIG_PAPERGRAM_API_HASH__"
local vault_key = "__APP_CONFIG_PAPERGRAM_VAULT_KEY__"

local tr = require("i18n").tr
local M = {}

local function registration()
    local id = api_id:match("^[1-9]%d*$") and tonumber(api_id)
    if math.type(id) ~= "integer" or id > 0x7fffffff
        or #api_hash ~= 32 or not api_hash:match("^%x+$") then return end
    return {api_id = id, api_hash = api_hash:lower(), dc = 2}
end

-- This is a separate, random 256-bit key for a single private preview.
-- It must never be derived from the application registration or device ID.
local function preview_key()
    if vault_key == "" or vault_key:match("^__APP_CONFIG_") then return end
    if #vault_key ~= 64 or not vault_key:match("^%x+$") then return nil, "invalid_key" end
    local bytes = vault_key:gsub("%x%x", function(pair) return string.char(tonumber(pair, 16)) end)
    if bytes == ("\0"):rep(32) then return nil, "invalid_key" end
    return bytes
end

-- Previously sealed vaults can still be opened locally. Do not import
-- Telegram sessions or ask for the publisher's credentials on the reader.
local function unlock_legacy(ctx, done)
    local _, err = ctx.input:text({title = tr("Unlock chats"), secret = true, max_bytes = 48},
        function(_, text)
            if not text then return done(nil, "cancelled") end
            local code = text:lower():gsub("[%s%-]", "")
            if #code ~= 26 or code:find("[^a-z2-7]") then return done(nil, "locked") end
            local key = ctx.hash:sha256("Papergram unlock v1:" .. code)
            if not key or #key ~= 32 then return done(nil, "locked") end
            done({key = key})
        end)
    if err then done(nil, "keyboard_unavailable") end
end

function M.open(ctx, saved, done)
    if ctx.lock then return done(nil, "inactive") end
    local key, err = preview_key()
    if err then return done(nil, err) end
    if saved then
        if key then return done({key = key}) end
        if not require("vault").legacy(ctx) then return done(nil, "locked") end
        return unlock_legacy(ctx, done)
    end
    local login = registration()
    if not login then return done(nil, "setup_required") end
    -- With no vault key, leave the session in RAM only.
    done({key = key, login = login})
end

function M.unlock_key()
    -- A preview setting is not a protected unattended keystore.
    return nil, "no_keystore"
end

return M
