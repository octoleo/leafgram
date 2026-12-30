-- One timer for the visible foreground view. Re-read the newest slice to
-- recover arrivals, edits and deletes even after the reader loses Wi-Fi.
-- This is separate from the lock screen, which never sees conversation text.
local M = {}
local interval = 12
local revoked = {AUTH_KEY_UNREGISTERED = true, SESSION_REVOKED = true,
    SESSION_EXPIRED = true, USER_DEACTIVATED = true, AUTH_KEY_DUPLICATED = true}

function M.new(ctx, ui, expired)
    local receiver = {}
    local page, refresh, timer, stopped
    local delay, until_time = interval, 0

    local function now()
        return ctx.clock:now().epoch_sec or 0
    end

    local function schedule()
        if stopped or timer then return end
        -- Short slices avoid overflow when Telegram requests a long wait.
        local wait = math.min(60, math.max(delay, until_time - now()))
        timer = ctx:after(wait * 1000, function()
            timer = nil
            if stopped then return end
            if ui:active(page) and now() >= until_time then refresh() end
            schedule()
        end)
    end

    function receiver:watch(target, callback)
        if stopped then return end
        page, refresh = target, callback
        schedule()
    end

    function receiver:cancel()
        stopped, page, refresh = true, nil, nil
        if timer then timer:cancel(); timer = nil end
    end

    function receiver:observe(ok, reason)
        if stopped then return false end
        if revoked[reason] then
            self:cancel()
            expired()
            return false
        end
        delay = ok and interval or math.min(60, 2 * delay)
        local seconds = type(reason) == "string" and tonumber(reason:match("^FLOOD_WAIT_(%d+)$"))
        if seconds then until_time = now() + math.min(seconds, 2147483647 - now()) end
        if timer and not ok then
            timer:cancel()
            timer = nil
            if page then schedule() end
        end
        return true
    end

    function receiver:ready()
        return not stopped and now() >= until_time
    end

    return receiver
end

-- Compare only visible data. Do not redraw e-paper on each unchanged poll.
function M.changed(before, after)
    if not after then return false end
    if #before.items ~= #after.items then return true end
    if after.account then
        local a, b = before.account or {}, after.account
        if a.title ~= b.title or (a.avatar or {}).id ~= (b.avatar or {}).id then return true end
    end
    if (before.next_page == nil) ~= (after.next_page == nil) then return true end
    for index, item in ipairs(after.items) do
        local old = before.items[index]
        local a, b = old.latest or {}, item.latest or {}
        local prev, next_photo = old.peer.avatar or {}, item.peer.avatar or {}
        if old.peer.id ~= item.peer.id or old.peer.kind ~= item.peer.kind
            or prev.id ~= next_photo.id or prev.stripped ~= next_photo.stripped
            or old.peer.title ~= item.peer.title or old.top_id ~= item.top_id
            or old.date ~= item.date or old.unread ~= item.unread
            or a.spoiler ~= b.spoiler or a.restricted ~= b.restricted
            or a.text ~= b.text or a.kind ~= b.kind or a.outgoing ~= b.outgoing
            or (a.from or {}).title ~= (b.from or {}).title then return true end
    end
    return false
end

return M
