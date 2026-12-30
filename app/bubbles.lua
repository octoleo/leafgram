-- Pagination and hit testing use the same rectangles, including the separate
-- photo and reaction targets. Telegram sends the newest message first.
local tr = require("i18n").tr
local emoji = require("emoji")
local reactions = require("reactions")
local line = require("screen").line
local M, gap = {}, 4

local function split(f, font, parts, text, msg, name, height)
    local wrap = "word"
    for word in text:gmatch("%S+") do
        if #word > 8192 or (emoji.measure(font, word) or f.body + 1) > f.body then
            wrap = "char"
            break
        end
    end
    local at = 1
    while at <= #text do
        local stop = at + 8192
        if stop <= #text then stop = utf8.offset(text, 0, stop) end
        local _, used_h, used = emoji.layout(font, text:sub(at, stop - 1), f.body, height,
            {line_gap = gap, wrap = wrap})
        if not used or used < 1 or not used_h or used_h < 1 then
            parts[#parts + 1] = {msg = msg, text = tr("Open in Telegram"), content = f.metadata, name = name}
            return
        end
        parts[#parts + 1] = {msg = msg, text = text:sub(at, at + used - 1), wrap = wrap,
            content = used_h, name = at == 1 and name or name .. " ..."}
        at = at + used
    end
end

function M.paginate(ctx, f, messages, opt, photos)
    local parts, by_id = {}, {}
    for _, msg in ipairs(messages) do if msg.id then by_id[msg.id] = msg end end
    for i = #messages, 1, -1 do
        local msg = messages[i]
        if msg.kind == "service" then
            local notice = not msg.ttl and require("service").text(msg)
            if notice and notice ~= "" then
                local start = #parts + 1
                split(f, ctx.fonts.small, parts, notice, msg, "", f.fragment)
                for n = start, #parts do parts[n].service = true end
                parts[#parts].last = true
            end
        else
            local text = msg.text or ""
            local name = msg.outgoing and tr("You") or opt.caption(msg.from or opt.chat.peer)
            local count = reactions.summary(msg)
            local has_photo = photos:has(msg)
            local hidden = msg.ttl or (msg.media and msg.media.ttl_seconds)
            if hidden then
                text, count = tr("Disappearing message"), ""
            elseif msg.kind == "sticker" and msg.alt then
                text = msg.alt .. " " .. text
            elseif msg.kind ~= "text" and not has_photo then
                text = "[" .. tr(msg.kind) .. "] " .. text
            end
            local strip = count ~= "" and f.metadata + 9 or 0
            -- With a tall docked keyboard we can still reach the complete
            -- counts in the picker, without pushing all text out of view.
            if f.fragment - strip < f.metadata then strip = 0 end
            local height = f.fragment - strip
            local first = #parts + 1
            local reply
            if msg.reply_to and not hidden and height >= 2 * f.metadata + 8 then
                local parent = by_id[msg.reply_to]
                reply = tr("In reply to") .. " · " .. (parent and opt.summary(parent) or ("#" .. msg.reply_to))
                height = height - f.metadata - 8
            end
            if has_photo then
                parts[#parts + 1] = {msg = msg, name = name, photo = true, content = height + (f.photo or f.fragment) - f.fragment}
            end
            if not utf8.len(text) or (text == "" and not has_photo) then text = tr("Open in Telegram") end
            if text ~= "" then split(f, ctx.fonts.medium, parts, text, msg, name, height) end
            local last = parts[#parts]
            if reply then parts[first].reply = reply end
            if strip > 0 then last.summary, last.strip = count, strip end
            last.last = true
        end
    end
    for _, b in ipairs(parts) do
        b.h = b.service and b.content + 12
            or b.content + f.metadata + 30 + (b.strip or 0) + (b.reply and f.metadata + 8 or 0)
    end
    return parts
end

local function stamp(ctx, msg)
    if not msg.date then return "" end
    local minute = (msg.date // 60 + (ctx.clock:now().offset_minutes or 0)) % 1440
    return string.format("%02d:%02d", minute // 60, minute % 60)
end

function M.draw(ctx, g, f, b, top, selected, photos)
    if b.service then
        local x = f.x + (f.w - f.body) // 2
        emoji.text_box(g, x, top + 6, f.body, b.content, b.text,
            {font = ctx.fonts.small, line_gap = gap, align = "center", wrap = b.wrap or "word"})
        return {service = true, msg = b.msg, x = x, y = top, w = f.body, h = b.h}
    end
    local x = f.x + 16 + (b.msg.outgoing and f.indent or 0)
    local fonts, time = ctx.fonts, f.metadata * 3 + 8
    local left, right = x + 16, x + 16 + f.body
    g:rect(x, top, f.bubble, b.h, {radius = 17, line_width = selected and 4 or 1})
    if b.msg.outgoing then g:rect(x + f.bubble - 11, top + 16, 3, b.h - 32, {fill = true, radius = 2}) end
    local active = reactions.available(b.msg) or b.summary
    local margin = active and 48 or 0
    local stamp_x = right - margin - time
    line(g, fonts.small, left, top + 7, stamp_x - left - 6, f.metadata, b.name, {bold = true})
    line(g, fonts.small, stamp_x, top + 7, time, f.metadata, stamp(ctx, b.msg), {align = "right"})
    if active then
        local cy = top + 7 + f.metadata // 2
        require("luagram.icons").draw(g, "sticker", right - 36, cy - 14, 28)
        g:line(right - 10, cy - 5, right, cy - 5, {line_width = 2})
        g:line(right - 5, cy - 10, right - 5, cy, {line_width = 2})
    end
    local y = top + f.metadata + 12
    if b.reply then
        g:rect(left, y, 3, f.metadata, {fill = true})
        line(g, fonts.small, left + 10, y, f.body - 10, f.metadata, b.reply)
        y = y + f.metadata + 8
    end
    if b.photo then
        photos:draw(g, b.msg, left, y, f.body, b.content)
    else
        emoji.text_box(g, left, y, f.body, b.content, b.text,
            {font = fonts.medium, line_gap = gap, wrap = b.wrap or "word"})
    end
    local row = y + b.content + 4
    if b.summary then
        line(g, fonts.small, left, row, f.body, b.strip, b.summary, {bold = true})
    end
    return {x = x, y = top, msg = b.msg, w = f.bubble, h = b.h, photo = b.photo,
        react = active and right - 45, counts = b.summary and row - 3, text_y = y}
end
return M
