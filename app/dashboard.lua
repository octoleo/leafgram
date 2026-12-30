-- The system persists a desk snapshot outside the app's encrypted vault.
-- Export only the same four short display strings for every layout. A tap
-- takes the normal startup path, with no message or authentication data.
local tr = require("i18n").tr
local vault = require("vault")
local M = {}
local id = "latest"
-- A PIN or account change can clear a widget outside the settings page.
-- Keep the foreground cache scoped to that reader and clear it as well.
local pages = setmetatable({}, {__mode="k"})

local function available(ctx)
    local widget = ctx.widget
    return not ctx.lock and widget ~= nil and type(widget.publish) == "function"
        and type(widget.clear) == "function"
end

local function invoke(method, host, ...)
    local ok, result = pcall(method, host, ...)
    return ok and result == true
end

function M.clear(ctx)
    pages[ctx] = nil
    if not available(ctx) then return true end
    if invoke(ctx.widget.clear, ctx.widget, id) then return true end
    return nil, "widget_clear_failed"
end

local function can_preview(ctx)
    local ok, allowed = pcall(vault.can_preview, ctx)
    return ok and allowed == true
end

-- Keep the count meaningful for a paginated inbox, including on readers
-- with 32-bit integers. Never suggest an exact total for a partial page.
local function unread(items, more, total)
    if math.type(total) == "integer" and total >= 0 then
        more = false
    else
        total = 0
        for _,item in ipairs(items) do
            local n = item.unread
            if math.type(n) == "integer" and n > 0 then
                if n > math.maxinteger - total then
                    total, more = math.maxinteger, true
                    break
                end
                total = total + n
            end
        end
    end
    local value = tostring(total) .. (more and "+" or "")
    local badge = total == 0 and "" or (total > 99 and "99+" or value)
    return {title=tr("{count} unread", {count=value}), time="", body="", badge=""}, badge
end

local function hidden(p)
    return p.protected or p.noforwards or p.unavailable or p.minimal or p.restricted
        or p.left or p.migrated or p.deleted or p.ttl or p.ttl_period or p.spoiler
        or (p.kind == "user" and tostring(p.id) == "777000")
end

local function same_chat(p, peer)
    return p and p.id == peer.id and p.kind == peer.kind and not hidden(p)
end

local function text(value, limit)
    if type(value) ~= "string" or not utf8.len(value) then return "" end
    value = value:gsub("[%c%s]+", " "):match("^%s*(.-)%s*$")
    if #value <= limit then return value end
    return value:sub(1, utf8.offset(value, 0, limit-2)-1) .. "…"
end

-- Never skip a sensitive first row to reveal an unrelated older chat.
local function preview(item, action, badge)
    if not item or not action or not item.peer or not item.latest then return end
    local msg, peer = item.latest, item.peer
    if hidden(item) or hidden(peer) or hidden(msg) or (msg.from and hidden(msg.from)) then return end
    if msg.kind ~= "text" and msg.kind ~= "link" then return end
    if msg.media and (msg.media.ttl_seconds or msg.media.spoiler) then return end
    if not peer.id or not peer.kind or not msg.id or item.top_id ~= msg.id then return end
    if not same_chat(msg.peer, peer) or not same_chat(action.peer, peer) then return end
    local title, body = text(action.text, 160), text(action.subtitle, 320)
    if title == "" or body == "" then return end
    return {title=title, time=text(action.stamp, 32), body=body, badge=badge}
end

function M.new(ctx)
    local desk = {}
    function desk:available()
        return available(ctx)
    end

    function desk:clear()
        return M.clear(ctx)
    end

    local function publish()
        local page = pages[ctx]
        if not page then return M.clear(ctx) end
        local show = ctx.state.widgetPreview == true and page.latest and can_preview(ctx)
        if invoke(ctx.widget.publish, ctx.widget, id, show and page.latest or page.count) then return true end
        -- A failed replacement must not silently leave an old chat visible.
        M.clear(ctx)
        return nil, "widget_publish_failed"
    end

    function desk:update(items, actions, next_page, total_unread)
        if not available(ctx) then return true end
        local count, badge = unread(items, next_page, total_unread)
        local latest = can_preview(ctx) and preview(items[1], actions[1], badge)
        pages[ctx] = {count=count, latest=latest}
        return publish()
    end

    function desk:toggle(enabled)
        if not available(ctx) or type(enabled) ~= "boolean" then return nil, "widget_unavailable" end
        if enabled and not can_preview(ctx) then
            M.clear(ctx)
            return nil, "widget_locked"
        end
        ctx.state.widgetPreview = enabled
        local saved = invoke(ctx.save_state, ctx)
        if not saved then
            ctx.state.widgetPreview = false
            M.clear(ctx)
            return nil, "widget_save_failed"
        end
        local ok, err = publish()
        if not ok and enabled then
            ctx.state.widgetPreview = false
            invoke(ctx.save_state, ctx)
        end
        return ok, err
    end
    return desk
end

return M
