-- A local numeric keyboard for the reader. Neither the native keyboard
-- nor the navigation page stores the PIN. Keep leading zeroes intact.
local layout = require("layout")
local screen = require("screen")
local glyph = require("glyphs")
local M = {}
local minimum, maximum = 4, 12
local erase, submit, back, eye = 11, 12, 13, 14

-- The grid and the hit boxes share the same occlusion-aware geometry.
-- The wide zero keeps its centre column usable on a telephone-style pad.
local function geometry(ctx)
    local f = layout.new(ctx)
    local inset, gap = f.w // 12, f.h // 64
    local width, left = f.w - 2 * inset, f.x + inset
    local w, h = (width - 2 * gap) // 3, (f.h // 2 - 3 * gap) // 4
    local button = f.h * 9 // 100
    local bottom = f.bottom - button - 2 * gap
    local top = bottom - 4 * h - 5 * gap
    local field = f.h // 10
    local header = math.max(64, f.h * 17 // 200)
    local cells = {}
    for i = 1, 9 do
        local col, row = (i - 1) % 3, (i - 1) // 3
        cells[i] = {x=left+col*(w+gap), y=top+row*(h+gap), w=w, h=h}
    end
    local last = top + 3 * (h + gap)
    cells[10] = {x=left, y=last, w=2*w+gap, h=h}
    cells[erase] = {x=left+2*(w+gap), y=last, w=w, h=h}
    cells[submit] = {x=left, y=bottom, w=width, h=button}
    cells[back] = {x=f.x, y=f.y, w=header, h=header}
    cells[eye] = {x=left+width-field, y=top-2*gap-field, w=field, h=field}
    return f, cells
end

local function visibility(g, x, y, visible, color)
    local stroke = {line_width=2, color=color}
    g:polyline({x-18,y, x-14,y-5, x-8,y-9, x-3,y-11, x+3,y-11, x+8,y-9,
        x+14,y-5, x+18,y, x+14,y+5, x+8,y+9, x+3,y+11, x-3,y+11,
        x-8,y+9, x-14,y+5, x-18,y}, stroke)
    g:circle(x, y, 5, {fill=true, color=color})
    if not visible then
        g:line(x-15, y-15, x+15, y+15, {line_width=6, color=15-color})
        g:line(x-15, y-15, x+15, y+15, stroke)
    end
end

local function backspace(g, x, y, color)
    local stroke = {line_width=2, color=color}
    g:polyline({x-18,y, x-8,y-12, x+17,y-12, x+17,y+12, x-8,y+12, x-18,y}, stroke)
    g:line(x-2, y-6, x+10, y+6, stroke)
    g:line(x-2, y+6, x+10, y-6, stroke)
end

local function field(ctx, g, cells, digits, visible)
    local r = cells[eye]
    local x, w = cells[1].x, cells[submit].w
    local cx, cy = x + w // 2, r.y + r.h // 2
    g:rect(x, r.y, w, r.h, {radius=16, line_width=2})
    glyph(g, "lock", x + r.w // 2, cy, 30)
    local space = w - 2 * r.w
    if visible and #digits > 0 then
        local font = ctx.fonts.large
        if (font:measure(digits) or space+1) > space then font = ctx.fonts.medium end
        g:text_box(x + r.w, r.y, space, r.h, digits, {
            font=font, align="center", valign="middle", wrap="none", tabular=true})
    else
        local n = math.max(minimum, #digits)
        local step = math.min(30, space // n)
        for i = 1, n do
            g:circle(cx + (2*i-1-n)*step//2, cy, math.min(7,step//3),
                {fill=i <= #digits, line_width=2})
        end
    end
end

function M.open(ctx, ui, options)
    local page = {}
    local f, cells = geometry(ctx)
    local focus, keyed = 1, not ctx.input.pointer
    local digits, visible = "", false

    function page.mask()
        if visible then
            visible = false
            if ui:active(page) then ctx:invalidate() end
        end
    end

    function page.clear()
        digits, visible, options = "", false, nil
    end

    local function finish(action, value)
        page.clear()
        action(value)
    end

    function page.back()
        if options and ui:active(page) then finish(options.back) end
    end

    local function select(i)
        if i == back then return page.back() end
        if i == submit then
            if #digits >= minimum then finish(options.done, digits) end
            return
        elseif i == eye then visible = not visible
        elseif i == erase then digits = digits:sub(1, -2)
        elseif #digits < maximum then digits = digits .. tostring(i % 10) end
        ctx:invalidate()
    end

    function page.input(ev)
        if not options or not ui:active(page) then return false end
        if ev.type == "pointer" then
            if ev.gesture == "tap" then
                keyed = false
                for i, r in ipairs(cells) do
                    if screen.contains(r, ev) then
                        focus = i
                        select(i)
                        break
                    end
                end
            end
        elseif ev.type == "key" then
            keyed = true
            -- Keep all controls reachable with just Up, Down and OK.
            if ev.key == "back" then page.back()
            elseif ev.key == "ok" then select(focus)
            elseif ev.key == "up" or ev.key == "left" then
                focus = (focus - 2) % #cells + 1
                ctx:invalidate()
            elseif ev.key == "down" or ev.key == "right" then
                focus = focus % #cells + 1
                ctx:invalidate()
            else return false end
        else return false end
        return true
    end

    function page.draw(g)
        if not options or not ui:active(page) then return end
        local header, fonts = cells[back].h, ctx.fonts
        screen.line(g, fonts.medium, f.x+header, f.y, f.w-header-16, header,
            options.title, {bold=true})
        g:line(f.x+16, f.y+header, f.right-16, f.y+header, {line_width=2})
        local hint = f.y + header + 6
        g:text_box(f.x+24, hint, f.w-48, cells[eye].y-hint-4, options.hint, {
            font=fonts.medium, align="center", valign="middle", wrap="word", overflow="ellipsis"})
        field(ctx, g, cells, digits, visible)
        for i, r in ipairs(cells) do
            local x, y = r.x + r.w // 2, r.y + r.h // 2
            local selected = keyed and focus == i
            local filled = i == submit and #digits >= minimum or i ~= submit and selected
            local color = filled and 0 or 15
            if i <= submit then
                g:rect(r.x, r.y, r.w, r.h, {radius=i == submit and r.h//2 or 16, fill=filled})
            elseif selected then
                g:circle(x, y, r.w//2-6, {fill=true})
            end
            if i == eye then visibility(g, x, y, visible, color)
            elseif i == back then glyph(g, "back", x, y, 32, color)
            elseif i == erase then backspace(g, x, y, color)
            elseif i == submit then
                if selected then
                    g:rect(r.x-5, r.y-5, r.w+10, r.h+10, {radius=r.h//2+5, line_width=2})
                end
                screen.line(g, fonts.medium, r.x+12, r.y, r.w-24, r.h, options.submit,
                    {align="center", color=color, bold=filled})
            else
                screen.line(g, fonts.large, r.x, r.y, r.w, r.h, tostring(i % 10),
                    {align="center", color=color})
            end
        end
    end

    ui:show(page)
    return page
end

return M
