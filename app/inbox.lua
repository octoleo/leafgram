-- Account bar, conversation rows and navigation share the same hit boxes.
local avatars = require("avatars")
local glyph = require("glyphs")
local icons = require("luagram.icons")
local capacity = require("dialogs").limit
local M = {}

function M.targets(page, f)
    local scale = math.min(140, f.w * 100 // 480, f.h * 100 // 760)
    local header = 72 * scale // 100
    local footer = 66 * scale // 100
    local top, bottom = f.y + header, f.bottom - footer
    page.account_size = 2 * (24 * scale // 100)
    page.avatar_size = 2 * (31 * scale // 100)
    page.bar, page.footer = header, bottom
    local rows, span, targets = page.rows, bottom - top, {}
    for i = 1, rows do
        local y = top + span * (i-1) // capacity
        targets[i] = {x = f.x + 8, y = y, w = f.w - 16, h = top + span * i // capacity - y}
    end
    local compose = page.actions[rows + 1]
    if compose and compose.icon == "new_chat" then
        -- The empty inbox defaults to a large, centered primary action.
        -- With conversations, the header owns a separate hit target so
        -- paging and settings keep their usual footer widths on Classic.
        rows = rows + 1
        if page.rows == 0 then
            local width = f.w * 3 // 4
            targets[rows] = {x=f.x + (f.w-width)//2, y=f.y + f.h//2 - header//2, w=width, h=header}
        else
            local width = math.min(176*scale//100, f.w*2//5)
            targets[rows] = {x=f.right-width-12, y=f.y+7, w=width, h=header-14}
        end
    end
    local count = #page.actions - rows
    for i = 1, count do
        local width = (f.w - 16) // count
        targets[rows+i] = {x = f.x + 8 + (i-1)*width, y = bottom, w = width, h = footer}
    end
    return targets
end

local function face(ctx, g, image, cx, cy, radius, kind)
    local drawn = avatars.draw(ctx, g, image, cx, cy, radius)
    g:circle(cx, cy, radius, {line_width = drawn and 1 or 2})
    if not drawn then
        local half = radius * 4 // 7
        icons.draw(g, kind, cx - half, cy - half, half * 2)
    end
end

local function row(ctx, g, page, target, item, selected, line, separator)
    local r = target
    local cy = r.y + r.h // 2
    local radius = page.avatar_size // 2
    local cx = r.x + 12 + radius
    local left, right = cx + radius + 16, r.x + r.w - 12
    if selected then
        g:rect(r.x, r.y + 3, r.w, r.h - 6, {line_width = 2, radius = 12})
    end
    if separator then g:line(left, r.y + r.h - 1, right, r.y + r.h - 1) end
    face(ctx, g, item.avatar, cx, cy, radius, item.icon)
    local fonts, width = ctx.fonts, right - left
    local stamp = item.stamp and math.max(72, width // 5) or 0
    local h = math.min(r.h // 2 - 4, math.max(36, (fonts.medium and fonts.medium.line_height or 24) + 8))
    line(g, fonts.medium, left, cy - h, width - stamp, h, item.text, {bold = true})
    if item.stamp then
        line(g, fonts.small, right - stamp, cy - h, stamp, h, item.stamp, {align = "right"})
    end
    local badge = item.detail and 58 or 0
    line(g, fonts.small, left, cy, width - badge, h, item.subtitle or "")
    if item.detail then
        local count = #item.detail > 2 and "99+" or item.detail
        local w = math.max(32, 14 + 12 * #count)
        g:rect(right - w, cy + 2, w, 32, {radius = 16, fill = true})
        line(g, fonts.small, right - w, cy + 2, w, 32, count, {color = 0, align = "center"})
    end
end

local function navigation(ctx, g, r, item, active, line)
    local font, cy = ctx.fonts.small, r.y + r.h // 2
    if active then g:rect(r.x + 4, r.y + 6, r.w - 8, r.h - 12, {fill = true, radius = 12}) end
    local color = active and 0 or 15
    local width = font and font.measure and font:measure(item.text) or r.w
    local label = math.min(width, r.w - 47)
    local x = r.x + (r.w - label - 31) // 2
    glyph(g, item.icon, x + 12, cy, 24, color)
    line(g, font, x + 31, r.y, label + 2, r.h, item.text, {color = color})
end

function M.draw(ctx, g, page, focus, f, line)
    local mid, radius = f.y + page.bar // 2, page.account_size // 2
    face(ctx, g, page.account_avatar, f.x + 20 + radius, mid, radius, "private")
    local x = f.x + 36 + 2 * radius
    local compose = page.actions[page.rows + 1]
    local header_action = page.rows > 0 and compose and compose.icon == "new_chat"
    local right = header_action and page.targets[page.rows+1].x - 6 or f.right - 64
    line(g, ctx.fonts.medium, x, f.y, right - x, page.bar, page.title, {bold = true})
    if not header_action then glyph(g, "plane", f.right - 34, mid, 30) end
    g:line(f.x + 16, f.y + page.bar, f.right - 16, f.y + page.bar, {line_width = 2})
    g:line(f.x + 16, page.footer, f.right - 16, page.footer, {line_width = 2})
    if page.body then line(g, ctx.fonts.medium, f.x + 18, mid + 74, f.w - 36, 50, page.body, {align="center"}) end
    for i, item in ipairs(page.actions) do
        local r = page.targets[i]
        if i <= page.rows then
            row(ctx, g, page, r, item, i == focus, line, i < page.rows)
        elseif item.icon == "new_chat" then
            local active = focus == i or (page.rows == 0 and focus == 0)
            if not active then
                g:rect(r.x+4, r.y+6, r.w-8, r.h-12, {radius=12, line_width=2})
            end
            navigation(ctx, g, r, item, active, line)
        else
            navigation(ctx, g, r, item, i == focus, line)
        end
    end
end

return M
