-- All installations use one build-time Telegram application registration.
-- Only the installation's own random key may open its saved account.
local M = {}
local path, zero = "session.key", ("\0"):rep(32)

local function valid(key)
    return type(key) == "string" and #key == 32 and key ~= zero
end

local function read(ctx)
    local key, err = ctx.storage:read(path)
    if valid(key) then return key end
    if key == nil and err == "not_found" then return nil, err end
    return nil, "invalid_key"
end

-- Generate only on a new foreground login. Never replace a key because a
-- saved session or a key file became unreadable, even during standby.
local function initialize(ctx)
    local key, err = read(ctx)
    if key or err ~= "not_found" then return key end
    if require("vault").exists(ctx) ~= false then return end
    key = ctx.random:bytes(32)
    if valid(key) and ctx.storage:write(path, key) and read(ctx) == key then return key end
end

function M.open(ctx, saved, done)
    if ctx.lock then return done(nil, "inactive") end
    if saved then
        local key = read(ctx)
        if not key then return done(nil, "locked") end
        return done({key = key})
    end
    local login = require("app_registration")
    if not require("login").configured(login) then return done(nil, "setup_required") end
    local key = initialize(ctx)
    if not key then return done(nil, "invalid_key") end
    return done({login = login, key = key})
end

function M.unlock_key(ctx)
    return read(ctx)
end

return M
