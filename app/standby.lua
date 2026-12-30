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
    -- A protected vault has already authenticated the provider key here.
    -- Only the actual lock-screen wake can read it without a foreground PIN.
    if not session and err ~= "pin_required" then return nil, err end
    local old = ctx.state.standbyOptOut
    ctx.state.standbyOptOut = nil
    local ok, reason = standby.enable(ctx, interval)
    if not ok then ctx.state.standbyOptOut = old end
    return ok, reason
end

-- A declined system prompt and an explicit opt-out both survive restart.
-- Keep the scheduler's existing failure/backoff data on ordinary opens.
function M.default(ctx)
    if ctx.state.standbyOptOut or ctx.state.luagram_standby then return end
    if not ctx.lockscreen or not ctx.device.lock_timer or not vault.exists(ctx) then return end
    local active, reason = M.enable(ctx)
    return not active and reason == "confirmation_required"
end

function M.decline(ctx)
    ctx.state.standbyOptOut = true
    return ctx:save_state()
end

local function stop(ctx, opt_out)
    local old = ctx.state.standbyOptOut
    ctx.state.standbyOptOut = opt_out
    local ok, err = standby.disable(ctx)
    if not ok then ctx.state.standbyOptOut = old end
    return ok, err
end

function M.disable(ctx)
    return stop(ctx, true)
end

-- Removing a session must not disable standby for the next sign-in.
function M.forget(ctx)
    return stop(ctx, nil)
end

function M.start(ctx)
    if ctx.state.standbyOptOut then return {status = "off"} end
    return standby.start(ctx, unlock)
end

return M
