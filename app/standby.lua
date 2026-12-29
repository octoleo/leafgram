-- The lock screen starts in a new VM. Only an unattended key provider can
-- unlock the vault there. Never save the foreground unlock key in ctx.state.
local provider = require("provider")
local vault = require("vault")
local standby = require("luagram.standby")
local interval = 600
local M = {}

local function unlock(ctx)
    local ok, key, err = pcall(provider.unlock_key, ctx)
    if not ok then return nil, "key_unavailable" end
    if not key then return nil, err or "key_unavailable" end
    return vault.load(ctx, key)
end

function M.enabled(ctx)
    local saved = ctx.state.luagram_standby
    return type(saved) == "table" and saved.interval == interval
        and ctx.lockscreen ~= nil and ctx.lockscreen:is_default()
end

-- A foreground action requests the system confirmation only after this
-- preflight returns confirmation_required. Check again on resume.
function M.enable(ctx)
    if not ctx.lockscreen or not ctx.device.lock_timer then return nil, "unsupported" end
    local session, err = unlock(ctx)
    if not session then return nil, err end
    return standby.enable(ctx, interval)
end

function M.disable(ctx)
    return standby.disable(ctx)
end

function M.start(ctx)
    return standby.start(ctx, unlock)
end

return M
