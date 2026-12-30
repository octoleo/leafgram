-- The same geometry drives touch targets, focus movement and painting.
-- Keep an entire cell tappable, including the whitespace around each glyph.
local tr = require("i18n").tr
local screen = require("screen")
local layout = require("layout")
local emoji = require("emoji")
local M = {}

local function geometry(ctx)
    local f = layout.new(ctx)
    local fonts = ctx.fonts
    local icon, small = fonts.large.line_height or 32, fonts.small.line_height or 22
    f.header, f.footer = math.max(68, icon + 28), math.max(74, small * 2 + 18)
    f.top = f.y + f.header + 8
    local width, height = f.w - 24, f.h - f.header - f.footer - 16
    f.cols = math.max(1, math.min(9, width // math.max(72, icon + 24)))
    f.rows = math.max(1, math.min(9, height // math.max(74, icon + small + 12)))
    f.width, f.height = width // f.cols, math.min(112, height // f.rows)
    f.capacity = f.cols * f.rows
    return f
end

local function cell(f, count, i)
    local row, col = (i - 1) // f.cols, (i - 1) % f.cols
    local left = f.x + (f.w - math.min(f.cols, count) * f.width) // 2
    return left + col * f.width, f.top + row * f.height
end

local function arrow(g, cx, cy, direction)
    local x = cx - 6 * direction
    g:polyline({x,cy-10, x+10*direction,cy, x,cy+10}, {line_width = 2})
end

local function count_label(count, font, width)
    local value = tostring(count)
    if (font:measure(value) or width + 1) <= width then return value end
    if count >= 1000000000 then return (count // 1000000000) .. "B" end
    if count >= 1000000 then return (count // 1000000) .. "M" end
    if count >= 1000 then return (count // 1000) .. "K" end
    return value
end

local function paint(g, fonts, f, x, y, item, focus)
    local w, h = f.width, f.height
    if focus or item.mine then
        g:rect(x + 3, y + 3, w - 6, h - 6, {radius = 12, line_width = focus and 2 or 1})
    end
    if item.mine then
        g:polyline({x+w-20,y+14,x+w-16,y+18,x+w-9,y+10}, {line_width = 2})
    elseif not item.enabled then
        -- Display-only (e.g. Stars). No purchase flow exists in Papergram.
        local cx = x + w - 13
        g:polyline({cx-3,y+14,cx-3,y+10,cx+3,y+10,cx+3,y+14}, {line_width = 1})
        g:rect(cx-5,y+14,11,8,{radius=2, line_width=1})
    end
    local bottom = item.count and (fonts.small.line_height or 22) or 0
    emoji.text_box(g, x + 6, y + 5, w - 12, h - bottom - 10, item.label,
        {font = fonts.large, align = "center", valign = "middle", wrap = "none", overflow = "ellipsis"})
    if item.count then
        local label = count_label(item.count, fonts.small, w - 12)
        screen.line(g, fonts.small, x + 6, y + h - bottom - 6, w - 12, bottom,
            label, {align = "center", bold = item.mine or false})
    end
end

function M.new(ctx, ui, back, send)
    local page = {back = back}
    local f = geometry(ctx)
    local first, focus, entries, count = 1, 1, {}, 0
    local notice, message = nil, tr("Loading…")
    local unavailable = tr("Reaction unavailable")
    local keys = not ctx.input.pointer

    local function show(index)
        local start = 1 + (index - 1) // f.capacity * f.capacity
        local fetch = first ~= start or count == 0
        first, focus, notice = start, index, nil
        count = math.min(f.capacity, #entries - first + 1)
        if fetch and count > 0 and page.custom then page.custom(entries, first, first + count - 1) end
        ctx:invalidate()
    end

    function page.show(items)
        entries, count = items, 0
        message = #items == 0 and unavailable or nil
        show(1)
    end

    function page.wait(text)
        message, count, first, focus, entries = text, 0, 1, 1, {}
        ctx:invalidate()
    end

    function page.notice(text)
        if count == 0 then message = text else notice = text end
        ctx:invalidate()
    end

    local function move(delta)
        if #entries <= f.capacity then return end
        local pages = (#entries + f.capacity - 1) // f.capacity
        show(1 + ((first - 1) // f.capacity + delta) % pages * f.capacity)
    end

    local function select(index)
        local entry = entries[index]
        if not entry then return end
        focus = index
        if entry.enabled then send(entry) else page.notice(unavailable) end
    end

    local function touch(ev)
        if ev.y < f.y + f.header then
            if ev.x < f.x + 68 then back() end
        elseif ev.y >= f.bottom - f.footer then
            if ev.x < f.x + 72 then move(-1)
            elseif ev.x >= f.right - 72 then move(1) end
        elseif count > 0 then
            local x, y = cell(f, count, 1)
            local col, row = (ev.x - x) // f.width, (ev.y - y) // f.height
            local index = row * f.cols + col
            if col >= 0 and col < f.cols and row >= 0 and index < count then
                select(first + index)
            end
        end
    end

    function page.input(ev)
        if ev.type == "pointer" then
            if ev.gesture == "swipe_up" or ev.gesture == "swipe_left" then move(1)
            elseif ev.gesture == "swipe_down" or ev.gesture == "swipe_right" then move(-1)
            elseif ev.gesture == "tap" then touch(ev) end
        elseif ev.type == "key" then
            if ev.key == "back" or (ev.key == "ok" and count == 0) then back()
            elseif ev.key == "ok" then select(focus)
            elseif count > 0 then
                local n, cols = #entries, f.cols
                keys = true
                -- Preserve the physical column across pages, wrapping at
                -- the last occupied cell in a partial final row.
                if ev.key == "left" then show((focus - 2) % n + 1)
                elseif ev.key == "right" then show(focus % n + 1)
                elseif ev.key == "up" then
                    if focus > cols then show(focus - cols)
                    else show(focus + (n - focus) // cols * cols) end
                elseif ev.key == "down" then
                    if focus + cols <= n then show(focus + cols)
                    else show((focus - 1) % cols + 1) end
                else return false end
            end
        else return false end
        return true
    end

    function page.draw(g)
        local fonts, more = ctx.fonts, #entries > f.capacity
        local center = f.y + f.header // 2
        arrow(g, f.x + 32, center, -1)
        local right = more and 92 or 20
        screen.line(g, fonts.large, f.x + 62, f.y, f.w - 62 - right, f.header,
            tr("Reactions"), {bold = true})
        if more then
            local pages = (#entries + f.capacity - 1) // f.capacity
            local number = (first - 1) // f.capacity + 1
            screen.line(g, fonts.small, f.right - 92, f.y, 72, f.header,
                number .. " / " .. pages, {align = "right"})
        end
        g:line(f.x + 18, f.y + f.header, f.right - 18, f.y + f.header, {line_width = 1})
        if message then
            g:text_box(f.x + 24, f.top, f.w - 48, f.bottom - f.top - f.footer, message,
                {font = fonts.medium, wrap = "word", align = "center", valign = "middle", overflow = "ellipsis"})
            return
        end
        for i = 1, count do
            local x, y = cell(f, count, i)
            local index = first + i - 1
            if i > 1 and (i - 1) % f.cols == 0 then
                g:line(f.x + 24, y, f.right - 24, y, {line_width = 1})
            end
            paint(g, fonts, f, x, y, entries[index], keys and index == focus)
        end
        local bottom = f.bottom - f.footer
        g:line(f.x + 18, bottom, f.right - 18, bottom, {line_width = 1})
        if more then
            arrow(g, f.x + 36, bottom + f.footer // 2, -1)
            arrow(g, f.right - 36, bottom + f.footer // 2, 1)
        end
        local active = entries[focus]
        local hint = notice or (active.mine and tr("Remove reaction"))
            or (not active.enabled and unavailable) or tr("Select again to remove")
        local inset = more and 70 or 16
        g:text_box(f.x + inset, bottom, f.w - 2 * inset, f.footer, hint,
            {font = fonts.small, align = "center", valign = "middle", wrap = "word", overflow = "ellipsis"})
    end

    ui:show(page)
    return page
end

return M
