-- Draw in the visible area reported by XTApp. Every action uses the same
-- rectangle for touch input as for drawing, including on touch-only readers.
local tr = require("i18n").tr
local layout = require("layout")
local icons = require("luagram.icons")
local M = {}

function M.line(g, font, x, y, w, h, value, opts)
    opts = opts or {}
    opts.font, opts.wrap, opts.overflow = font, "none", "ellipsis"
    opts.valign = "middle"
    g:text_box(x, y, w, h, value, opts)
end

function M.contains(r, ev)
    return ev.x >= r.x and ev.x < r.x + r.w and ev.y >= r.y and ev.y < r.y + r.h
end


local function targets(page, f)
    if page.welcome then
        local inset = f.w // 9
        local button = {x = f.x + inset, y = f.y + f.h * 5 // 7, w = f.w - 2 * inset, h = f.h // 10}
        return {button}
    end
    local result, total = {}, #page.actions
    local step = math.min(100, f.h * 76 // 800)
    page.top = f.bottom - 72 - step * total
    local start = f.y + 108
    local footer = f.bottom - step - 27
    local row = (footer - start - 29) // 5
    for i = 1, total do
        if not page.list then
            result[i] = {x = f.x + 24, y = page.top + step * (i - 1), w = f.w - 48, h = step - 10}
        elseif i <= page.rows then
            result[i] = {x = f.x + 12, y = start + (i - 1) * row, w = f.w - 24, h = row - 4}
        else
            local span = (f.w - 32) // (total - page.rows)
            result[i] = {x = f.x + 22 + span * (i - page.rows - 1), y = footer, w = span - 12, h = step - 6}
        end
    end
    return result
end

local function button_label(g, font, r, text, active, arrow)
    local inset = arrow and 24 or 8
    g:text_box(r.x + inset, r.y, r.w - inset * 2 - (arrow and 36 or 0), r.h, text,
        {font = font, wrap = "word", align = "center", valign = "middle", overflow = "ellipsis",
         color = active and 0 or 15, bold = arrow or false})
end

local function welcome(ctx, g, page, title, f)
    local icon, fonts = ctx.package:image("leaf"), ctx.fonts
    local top = f.y
    if icon then
        g:image(icon, f.x + (f.w - icon.width) // 2, top + f.h * 19 // 80 - (icon.height or icon.width) // 2)
    end
    local x, w = f.x + 20, f.w - 40
    M.line(g, title, x, top + f.h * 37 // 100, w, f.h // 9, "LeafGram", {bold = true, align = "center"})
    local center = {align = "center"}
    M.line(g, fonts.medium, x, top + f.h * 49 // 100, w, 48, tr("Your chats, on paper."), center)
    local r = page.targets[#page.actions]
    g:rect(r.x, r.y, r.w, r.h, {radius = r.h // 2, fill = true})
    button_label(g, fonts.medium, r, page.actions[#page.actions].text, true, true)
    local ax, ay = r.x + r.w - 40, r.y + r.h // 2
    g:polyline({ax-22,ay,ax,ay,ax-10,ay-10,ax,ay,ax-10,ay+10}, {color = 0, line_width = 3})
    M.line(g, fonts.small, x, r.y + r.h + 22, w, 44, tr("Telegram for Xteink"), center)
end

local function row(g, fonts, r, item, selected)
    local cy = r.y + r.h // 2
    local radius = math.min(40, r.h * 27 // 100)
    local cx = r.x + 19 + radius
    local left, right = cx + radius + 17, r.x + r.w - 24
    if selected then
        g:rect(r.x, r.y, r.w, r.h, {line_width = 3, radius = 14})
    else
        g:line(left, r.y + r.h, right, r.y + r.h)
    end
    g:circle(cx, cy, radius, {line_width = 2})
    local half = radius * 4 // 7
    icons.draw(g, item.icon, cx - half, cy - half, half * 2)
    local width = right - left
    local stamp = item.stamp and math.max(72, width // 5) or 0
    M.line(g, fonts.medium, left, cy - 41, width - stamp, 40, item.text, {bold = true})
    if item.stamp then
        M.line(g, fonts.small, right - stamp, cy - 41, stamp, 40, item.stamp, {align = "right"})
    end
    local badge = item.detail and 62 or 0
    M.line(g, fonts.small, left, cy, width - badge, 38, item.subtitle or "")
    if item.detail then
        local count = #item.detail > 2 and "99+" or item.detail
        g:rect(right - 52, cy + 2, 52, 33, {radius = 16, fill = true})
        M.line(g, fonts.small, right - 52, cy + 2, 52, 33, count, {color = 0, align = "center"})
    end
end

local function standard(ctx, g, page, focus, f)
    local fonts = ctx.fonts
    local x, w = f.x + 24, f.w - 48
    local label = page.list and w * 3 // 8 or 0
    M.line(g, fonts.large, x, f.y + 24, w - label, 54, page.title, {bold = true})
    if page.list then
        M.line(g, fonts.small, f.right - 24 - label, f.y + 28, label, 46, page.label, {align = "right"})
    end
    g:line(x, f.y + 90, f.right - 24, f.y + 90, {line_width = 2})
    local y = f.y + 120
    if page.qr then
        local code = page.qr
        -- Keep QR modules at the integer pixel size selected by the encoder.
        g:image(code, f.x + (f.w - code.width) // 2, y, {invert = ctx.device:display().dark})
        y = y + code.height + 18
    end
    if page.body then
        local limit = page.list and f.bottom - 128 or page.top
        if limit > y + 12 then
            g:text_box(x, y, w, limit - y - 12, page.body, {font = fonts.medium, line_gap = 5,
                wrap = "word", align = page.qr and "center" or "left", overflow = "ellipsis"})
        end
    end
    for i, item in ipairs(page.actions) do
        local r, chosen = page.targets[i], i == focus
        if page.list and i <= page.rows then
            row(g, fonts, r, item, chosen)
        else
            g:rect(r.x, r.y, r.w, r.h, {radius = r.h // 2, line_width = 2, fill = chosen})
            button_label(g, page.list and fonts.small or fonts.medium, r, item.text, chosen)
        end
    end
    if page.hint then
        M.line(g, fonts.small, x, f.bottom - 52, w, 40, page.hint, {align = "center"})
    end
end

function M.new(ctx)
    local current, focus
    local ui = {}
    local title, title_size

    function ui:show(page, preserve)
        if current and current.qr then current.qr:release() end
        local selected = preserve and current and current.actions[focus]
        current, focus = page, 1
        page.actions = page.actions or {}
        if selected then
            for i, action in ipairs(page.actions) do
                if (action.key or action.text) == (selected.key or selected.text) then focus = i break end
            end
        end
        assert(#page.actions <= 8, "too many actions")
        page.targets = targets(page, layout.new(ctx))
        ctx:invalidate()
        return page
    end

    function ui:active(page)
        return page == current
    end

    function ui:close()
        if current and current.qr then current.qr:release() end
        current = nil
    end

    function ui:input(ev)
        local page = current
        if not page then return false end
        if ev.phase ~= "up" then return ev.type == "key" end
        if page.input and page.input(ev) then return true end
        if ev.type == "pointer" and ev.gesture == "swipe_up" and page.more then
            page.more()
            return true
        end
        if ev.type == "pointer" and ev.gesture == "tap" then
            for i, r in ipairs(page.targets) do
                if M.contains(r, ev) then page.actions[i].run() return true end
            end
        elseif ev.type == "key" then
            if ev.key == "back" then
                if page.back then page.back() else ctx:quit() end
                return true
            elseif ev.key == "ok" and page.actions[focus] then
                page.actions[focus].run()
                return true
            end
            local delta = ({up = -1, left = -1, down = 1, right = 1})[ev.key]
            if delta and #page.actions > 0 then
                focus = (focus - 1 + delta) % #page.actions + 1
                ctx:invalidate()
                return true
            end
        end
        return false
    end

    function ui:draw(g)
        g:clear()
        if not current then return end
        if current.draw then return current.draw(g) end
        local f = layout.new(ctx)
        current.targets = targets(current, f)
        if current.welcome then
            local size = math.min(80, f.w * 56 // 480)
            if title_size ~= size then
                title = ctx.fonts.size and ctx.fonts:size(size, "LeafGram") or ctx.fonts.large
                title_size = size
                if title and title.line_height and title.line_height > f.h // 9 then title = ctx.fonts.large end
            end
            welcome(ctx, g, current, title, f)
        else
            standard(ctx, g, current, focus, f)
        end
    end
    return ui
end

return M
