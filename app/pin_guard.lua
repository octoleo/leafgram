-- A local display lock, independent of Telegram's two-step password.
-- Only the encrypted session file carries the salt and verifier. Attempts
-- share a single persistent delay for unlocking, changing and removing a PIN.
local M = {size = 48}
local domain = "Papergram PIN v1\0"

function M.valid(digits)
    return type(digits) == "string" and #digits >= 4 and #digits <= 12
        and digits:match("^[0-9]+$") ~= nil
end

local function verifier(ctx, key, salt, digits)
    local derived = ctx.hash:hmac_sha256(key, domain .. salt)
    if not derived or #derived ~= 32 then return end
    local tag = ctx.hash:hmac_sha256(derived, digits)
    if tag and #tag == 32 then return tag end
end

function M.create(ctx, key, digits)
    if not M.valid(digits) then return nil, "invalid_pin" end
    local salt = ctx.random:bytes(16)
    if not salt or #salt ~= 16 then return nil, "random_failed" end
    local tag = verifier(ctx, key, salt, digits)
    if not tag then return nil, "pin_unavailable" end
    return salt .. tag
end

local function persist(ctx, state, epoch)
    ctx.state.pin_delay = state
    if ctx:save_state() then return true end
    -- A later preferences save may include this value. Keep the fallback
    -- bounded even if storage recovers before the reader restarts.
    ctx.state.pin_delay = {failed = 9, until_time = math.min(epoch, math.maxinteger - 300) + 300}
    return nil, "pin_unavailable"
end

function M.check(ctx, key, guard, digits)
    if digits == nil then return nil, "pin_required" end
    if not M.valid(digits) then return nil, "invalid_pin" end
    local now = ctx.clock:now()
    local epoch = now.epoch_sec
    if now.valid == false or not epoch then return nil, "invalid_clock" end
    local state = ctx.state.pin_delay
    if state and state.until_time > epoch then
        return nil, "pin_wait", math.min(300, state.until_time - epoch)
    end
    local tag = verifier(ctx, key, guard:sub(1,16), digits)
    if not tag then return nil, "pin_unavailable" end
    local diff = 0
    for i = 1, 32 do diff = diff | (tag:byte(i) ~ guard:byte(i+16)) end
    if diff == 0 then
        if state then return persist(ctx, nil, epoch) end
        return true
    end
    local failed = math.min(9, (state and state.failed or 0) + 1)
    local delay = failed < 3 and 0 or math.min(300, 5 << (failed - 3))
    local until_time = math.min(epoch, math.maxinteger - delay) + delay
    if not persist(ctx, {failed = failed, until_time = until_time}, epoch) then
        return nil, "pin_unavailable"
    end
    if delay > 0 then return nil, "pin_wait", delay end
    return nil, "incorrect_pin"
end

return M
