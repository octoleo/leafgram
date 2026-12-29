-- All positioning is in the 480 x 800 portrait coordinate space on both X4s.
-- Drawing and input share the same hit rectangles.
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

local function targets(page)
    if page.welcome then return {{x = 53, y = 572, w = 374, h = 78}} end
    local result, total = {}, #page.actions
    page.top = 728 - 76 * total
    for i = 1, total do
        if not page.list then
            result[i] = {x = 24, y = page.top + 76 * (i - 1), w = 432, h = 66}
        elseif i <= page.rows then
            result[i] = {x = 12, y = 108 + (i - 1) * 112, w = 456, h = 108}
        else
            local step = 448 // (total - page.rows)
            result[i] = {x = 22 + step * (i - page.rows - 1), y = 697, w = step - 12, h = 70}
        end
    end
    return result
end

local function welcome(ctx, g, page, title)
    local icon, fonts = ctx.package:image("leaf"), ctx.fonts
    if icon then g:image(icon, 240 - icon.width // 2, 98) end
    local center = {align = "center"}
    M.line(g, title, 20, 298, 440, 83, "LeafGram", {bold = true, align = "center"})
    M.line(g, fonts.medium, 20, 388, 440, 48, "Your chats, on paper.", center)
    local r = page.targets[1]
    g:rect(r.x, r.y, r.w, r.h, {radius = 39, fill = true})
    M.line(g, fonts.medium, 82, r.y, 288, r.h, page.actions[1].text,
        {align = "center", color = 0, bold = true})
    g:polyline({364,611,386,611,376,601,386,611,376,621}, {color = 0, line_width = 3})
    M.line(g, fonts.small, 20, 672, 440, 44, "Telegram for Xteink", center)
end

local function row(g, fonts, r, item, selected)
    local y = r.y
    if selected then
        g:rect(r.x, y, r.w, r.h, {line_width = 3, radius = 14})
    else
        g:line(106, y + r.h, 454, y + r.h)
    end
    g:circle(60, y + 54, 29, {line_width = 2})
    icons.draw(g, item.icon, 44, y + 38, 32)
    M.line(g, fonts.medium, 106, y + 13, 274, 40, item.text, {bold = true})
    if item.stamp then
        M.line(g, fonts.small, 375, y + 13, 68, 40, item.stamp, {align = "right"})
    end
    M.line(g, fonts.small, 106, y + 54, item.detail and 278 or 339, 38, item.subtitle or "")
    if item.detail then
        local count = #item.detail > 2 and "99+" or item.detail
        g:rect(390, y + 56, 52, 33, {radius = 16, fill = true})
        M.line(g, fonts.small, 390, y + 56, 52, 33, count, {color = 0, align = "center"})
    end
end

local function standard(ctx, g, page, focus)
    local f = ctx.fonts
    M.line(g, f.large, 25, 24, page.list and 265 or 430, 54, page.title, {bold = true})
    if page.list then
        M.line(g, f.small, 292, 28, 162, 46, page.label, {align = "right"})
    end
    g:line(24, 90, 456, 90, {line_width = 2})
    local y = 120
    if page.qr then
        local code = page.qr
        g:image(code, (480 - code.width) // 2, y, {invert = ctx.device:display().dark})
        y = y + code.height + 25
    end
    if page.body then
        g:text_box(24, y, 432, (page.list and 672 or page.top) - y - 12, page.body,
            {font = f.medium, line_gap = 6, wrap = "word", align = page.qr and "center" or "left",
             overflow = "ellipsis"})
    end
    for i, item in ipairs(page.actions) do
        local r, chosen = page.targets[i], i == focus
        if page.list and i <= page.rows then
            row(g, f, r, item, chosen)
        else
            g:rect(r.x, r.y, r.w, r.h, {radius = r.h // 2, line_width = 2, fill = chosen})
            M.line(g, page.list and f.small or f.medium, r.x + 6, r.y, r.w - 12, r.h,
                item.text, {align = "center", color = chosen and 0 or 15})
        end
    end
    if page.hint then M.line(g, f.small, 20, 748, 440, 40, page.hint, {align = "center"}) end
end

function M.new(ctx)
    local current, focus
    local ui = {}
    local title = ctx.fonts.size and ctx.fonts:size(56, "LeafGram") or ctx.fonts.large
    if title and title.line_height and title.line_height > 80 then title = ctx.fonts.large end

    function ui:show(page)
        if current and current.qr then current.qr:release() end
        current, focus = page, 1
        page.actions = page.actions or {}
        assert(#page.actions <= 8, "too many actions")
        page.targets = targets(page)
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
        if current.draw then current.draw(g)
        elseif current.welcome then welcome(ctx, g, current, title)
        else standard(ctx, g, current, focus) end
    end
    return ui
end

return M
