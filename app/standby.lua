-- Standby is a Papergram preference. Only the reader controls its wallpaper.
local vault = require("vault")
local M = {}

function M.enabled(ctx)
    return not ctx.state.standbyOptOut
end

function M.set(ctx, enabled)
    local state = ctx.state
    local previous, summary = state.standbyOptOut, state.luagram_standby
    state.standbyOptOut = not enabled or nil
    state.luagram_standby = nil
    local ok, err = ctx:save_state()
    if not ok then state.standbyOptOut, state.luagram_standby = previous, summary end
    return ok, err
end

-- Clear this account's count and leave standby on for the next sign-in.
function M.forget(ctx)
    return M.set(ctx, true)
end

local function unlock(ctx)
    local key = require("provider").unlock_key(ctx)
    if key then return vault.load(ctx, key) end
end

-- XTApp only starts this process when the user has selected Papergram.
-- Keep the scheduler's counters and retry times between wakes.
function M.start(ctx)
    if not ctx.lock or not M.enabled(ctx) or not vault.exists(ctx) then
        return {status = "off"}
    end
    ctx.state.luagram_standby = ctx.state.luagram_standby or {interval = 600}
    return require("luagram.standby").start(ctx, unlock)
end

return M
