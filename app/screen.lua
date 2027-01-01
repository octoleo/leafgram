-- Draw in the visible area reported by XTApp. Every action uses the same
-- rectangle for touch input as for drawing, including on touch-only readers.
local tr = require("i18n").tr
local layout = require("layout")
local glyph = require("glyphs")
local emoji = require("emoji")
local M = {}

function M.line(g, font, x, y, w, h, value, opts)
    opts = opts or {}
    opts.font, opts.wrap, opts.overflow = font, "none", "ellipsis"
    opts.valign = "middle"
    emoji.text_box(g, x, y, w, h, value, opts)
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
    if page.list then return require("inbox").targets(page, f) end
    local result, total = {}, #page.actions
    local step = math.min(96, f.h * 76 // 800)
    page.top = f.bottom - 72 - step * total
    if page.menu then
        step = math.min(step, (f.h - 174) // math.max(1, total))
        page.top = page.settings and f.y + 96 or f.bottom - 24 - step * total
    end
    for i = 1, total do
        result[i] = {x = f.x + 20, y = page.top + step * (i - 1), w = f.w - 40, h = step - 6}
    end
    return result
end

local function button_label(g, font, r, text, active, arrow)
    local inset = arrow and 24 or 8
    emoji.text_box(g, r.x + inset, r.y, r.w - inset * 2 - (arrow and 36 or 0), r.h, text,
        {font = font, wrap = "word", align = "center", valign = "middle", overflow = "ellipsis",
         color = active and 0 or 15, bold = arrow or false})
end

local function welcome(ctx, g, page, title, f)
    local icon, fonts = ctx.package:image("plane"), ctx.fonts
    local top = f.y
    if icon then
        g:image(icon, f.x + (f.w - icon.width) // 2, top + f.h * 19 // 80 - (icon.height or icon.width) // 2)
    end
    local x, w = f.x + 20, f.w - 40
    M.line(g, title, x, top + f.h * 37 // 100, w, f.h // 9, "Papergram", {bold = true, align = "center"})
    local center = {align = "center"}
    M.line(g, fonts.medium, x, top + f.h * 49 // 100, w, 48, tr("Your chat on paper."), center)
    local r = page.targets[#page.actions]
    g:rect(r.x, r.y, r.w, r.h, {radius = r.h // 2, fill = true})
    button_label(g, fonts.medium, r, page.actions[#page.actions].text, true, true)
    local ax, ay = r.x + r.w - 40, r.y + r.h // 2
    g:polyline({ax-22,ay,ax,ay,ax-10,ay-10,ax,ay,ax-10,ay+10}, {color = 0, line_width = 3})
    M.line(g, fonts.small, x, r.y + r.h + 22, w, 44, tr("Telegram for Xteink"), center)
end

local function menu_row(ctx, g, item, r, selected)
    local mid, right = r.y + r.h // 2, r.x + r.w
    if selected then g:rect(r.x, r.y, r.w, r.h, {line_width = 2, radius = 12}) end
    glyph(g, item.icon, r.x + 25, mid, 28)
    local toggle = item.toggle ~= nil
    local endspace = toggle and 78 or 44
    M.line(g, ctx.fonts.medium, r.x + 56, r.y, r.w - 56 - endspace, r.h, item.text)
    if toggle then
        g:rect(right - 65, mid - 14, 50, 28, {radius = 14, line_width = 2, fill = item.toggle})
        g:circle(right - (item.toggle and 29 or 51), mid, 9, {fill = true, color = item.toggle and 0 or 15})
    elseif item.icon ~= "back" then
        glyph(g, "next", right - 21, mid, 22)
    end
end

local function standard(ctx, g, page, focus, f)
    local fonts = ctx.fonts
    local x, w = f.x + 24, f.w - 48
    if page.list then return require("inbox").draw(ctx, g, page, focus, f, M.line) end
    if page.menu then
        glyph(g, "back", x + 8, f.y + 34, 30)
        x, w = x + 40, w - 40
    end
    M.line(g, fonts.medium, x, f.y, w, 68, page.title, {bold = true})
    x, w = f.x + 24, f.w - 48
    g:line(x, f.y + 68, f.right - 24, f.y + 68, {line_width = 2})
    local y = f.y + 90
    if page.qr then
        local code = page.qr
        -- Keep QR modules at the integer pixel size selected by the encoder.
        g:image(code, f.x + (f.w - code.width) // 2, y, {invert = ctx.device:display().dark})
        y = y + code.height + 18
    end
    if page.body then
        local limit = page.top
        if page.settings then
            local last = page.targets[#page.actions]
            y, limit = last.y + last.h + 22, f.bottom - 12
        end
        if limit > y + 12 then
            local font = page.body_font or (page.settings and fonts.small or fonts.medium)
            emoji.text_box(g, x, y, w, limit - y - 12, page.body, {font = font, line_gap = 5,
                wrap = page.body_wrap or "word", align = page.qr and "center" or "left", overflow = "ellipsis"})
        end
    end
    for i, item in ipairs(page.actions) do
        local r, chosen = page.targets[i], i == focus
        if page.menu then
            menu_row(ctx, g, item, r, chosen)
            if i < #page.actions then g:line(r.x + 56, r.y + r.h + 2, r.x + r.w - 12, r.y + r.h + 2) end
        else
            g:rect(r.x, r.y, r.w, r.h, {radius = r.h // 2, line_width = 2, fill = chosen})
            button_label(g, fonts.medium, r, item.text, chosen)
        end
    end
    if page.hint then
        M.line(g, fonts.small, x, f.bottom - 52, w, 40, page.hint, {align = "center"})
    end
end

function M.new(ctx)
    local current, focus, avatars, keyed
    local ui = {}
    local title, title_size

    function ui:show(page, preserve)
        if current and current ~= page and current.clear then current.clear() end
        if current and current.qr then current.qr:release() end
        local selected = preserve and current and current.actions[focus]
        current, focus = page, 1
        page.actions = page.actions or {}
        if selected then
            for i, action in ipairs(page.actions) do
                if (action.key or action.text) == (selected.key or selected.text) then focus = i break end
            end
        end
        assert(#page.actions <= (page.list and 10 or 8), "too many actions")
        page.targets = targets(page, layout.new(ctx))
        if page.list == "chats" and not avatars then avatars = require("avatars").new(ctx) end
        if avatars then avatars:bind(page) end
        if page.welcome then avatars = nil end
        ctx:invalidate()
        return page
    end

    function ui:active(page)
        return page == current
    end

    function ui:release_thread()
        local thread = self.thread
        self.thread = nil
        if thread then thread.dispose() end
    end

    function ui:close()
        self:release_thread()
        if current and current.clear then current.clear() end
        if current and current.qr then current.qr:release() end
        if avatars then avatars:clear(); avatars = nil end
        current = nil
    end

    function ui:mask()
        if current and current.mask then current.mask() end
    end

    function ui:input(ev)
        local page = current
        if not page then return false end
        if ev.phase ~= "up" then return ev.type == "key" end
        if ev.type == "key" then keyed = true
        elseif ev.type == "pointer" then keyed = false end
        if page.input and page.input(ev) then return true end
        if ev.type == "pointer" and ev.gesture == "swipe_up" and page.more then
            page.more()
            return true
        end
        if ev.type == "pointer" and ev.gesture == "tap" then
            if page.menu and page.back then
                local f = layout.new(ctx)
                if ev.y <= f.y + 68 and ev.x < f.x + 68 then page.back() return true end
            end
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
                title = ctx.fonts.size and ctx.fonts:size(size, "Papergram") or ctx.fonts.large
                title_size = size
                if title and title.line_height and title.line_height > f.h // 9 then title = ctx.fonts.large end
            end
            welcome(ctx, g, current, title, f)
        else
            local point = ctx.input and ctx.input.pointer and not keyed
            local hide = point and (current.list or current.menu)
            standard(ctx, g, current, hide and 0 or focus, f)
            if current.on_drawn then
                local callback = current.on_drawn
                current.on_drawn = nil
                callback()
            end
        end
    end
    return ui
end

return M
