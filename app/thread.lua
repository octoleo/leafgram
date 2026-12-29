-- One conversation. Telegram returns the newest message first. Render in
-- reading order, anchored at the bottom just above the input field.
local tr = require("i18n").tr
local compose = require("compose")
local line = require("screen").line
local M = {}
local layout = require("layout")
local gap = 4

local function fragment(frame, font, blocks, msg, text, name)
    local width = frame.body
    local wrap = "word"
    for word in text:gmatch("%S+") do
        if #word > 8192 or (font:measure(word) or width + 1) > width then wrap = "char" break end
    end
    local at = 1
    while at <= #text do
        local stop = at + 8192
        if stop <= #text then stop = utf8.offset(text, 0, stop) end
        local _, height, used = font:layout(text:sub(at, stop - 1), width, frame.fragment,
            {line_gap = gap, wrap = wrap})
        if not used or used < 1 then return false end
        blocks[#blocks + 1] = {msg = msg, text = text:sub(at, at + used - 1), wrap = wrap,
            h = height + frame.metadata + 30, name = at == 1 and name or name .. "  …", last = at + used > #text}
        at = at + used
    end
    return true
end

local function paginate(ctx, frame, messages, options)
    local result = {}
    for i = #messages, 1, -1 do
        local msg = messages[i]
        local text = msg.text or ""
        if msg.ttl or (msg.media and msg.media.ttl_seconds) then
            text = tr("Disappearing message")
        elseif msg.kind ~= "text" then
            text = "[" .. tr(msg.kind) .. "]" .. " " .. text
        end
        local name = msg.outgoing and tr("You") or options.caption(msg.from or options.chat.peer)
        if text == "" or not utf8.len(text) or not fragment(frame, ctx.fonts.medium, result, msg, text, name) then
            result[#result + 1] = {msg = msg, name = name, text = tr("Open in Telegram"), h = frame.metadata * 2 + 30}
        end
    end
    return result
end

local function stamp(ctx, msg)
    if not msg.date then return "" end
    local minute = (msg.date // 60 + (ctx.clock:now().offset_minutes or 0)) % 1440
    return string.format("%02d:%02d", minute // 60, minute % 60)
end

local function bubble(ctx, g, f, b, top, selected)
    local x = f.x + 16 + (b.msg.outgoing and f.indent or 0)
    local fonts, time = ctx.fonts, f.metadata * 3 + 8
    g:rect(x, top, f.bubble, b.h, {radius = 17, line_width = selected and 4 or 1})
    if b.msg.outgoing then g:rect(x + f.bubble - 14, top + 16, 5, b.h - 32, {fill = true, radius = 2}) end
    line(g, fonts.small, x + 16, top + 7, f.body - time - 6, f.metadata, b.name, {bold = true})
    line(g, fonts.small, x + 16 + f.body - time, top + 7, time, f.metadata, stamp(ctx, b.msg), {align = "right"})
    g:text_box(x + 16, top + f.metadata + 12, f.body, b.h - f.metadata - 30, b.text,
        {font = fonts.medium, line_gap = gap, wrap = b.wrap or "word"})
    return {x = x, y = top, msg = b.msg, w = f.bubble, h = b.h}
end

local function draft_tail(text, font, width)
    -- After Done, keep the end of a long draft visible in the collapsed field.
    local last = text:gsub("%s+", " ")
    if (font:measure(last) or 0) <= width then return last end
    local lo, hi = 1, utf8.len(last)
    while lo < hi do
        local mid = (lo + hi) // 2
        local s = "…" .. last:sub(utf8.offset(last, mid))
        if (font:measure(s) or 0) > width then lo = mid + 1 else hi = mid end
    end
    return "…" .. last:sub(utf8.offset(last, lo))
end

function M.open(ctx, ui, opt)
    local chat, peer = opt.chat, opt.chat.peer
    local page = {title = opt.caption(peer), back = opt.back, label = opt.label}
    local blocks, tail, range, visible, pendingRead, acknowledged
    local draft, editor, quote, status, busy = "", nil, nil, nil, false
    -- Keep the newest page and at most 255 return offsets. After a very long
    -- read the last step back towards the present returns to the latest page.
    local offsets, depth = {0}, 1
    local function refresh()
        if ui:active(page) then ctx:invalidate() end
    end
    local function render(batch, oldest)
        if ctx.budget then ctx.budget:extend() end
        range = batch
        local f = layout.conversation(ctx)
        blocks = paginate(ctx, f, batch.items, opt)
        tail = oldest and math.min(#blocks, 1) or #blocks
        if oldest then
            local h = 0
            for i, b in ipairs(blocks) do
                if h + b.h + 12 > f.top - f.first - f.hint - 8 then break end
                h, tail = h + b.h + 12, i
            end
        end
        refresh()
    end

    -- Never steal the viewport from a reader who started typing or moved
    -- through history while the foreground poll was in flight.
    local refreshing = false
    function page.at_latest()
        return ui:active(page) and depth == 1 and tail == #blocks
            and not (refreshing or busy or editor or quote or status) and draft == ""
    end

    function page.refresh()
        if not page.at_latest() then return false end
        refreshing = true
        local previous = range
        opt.history(page, nil, function(batch)
            refreshing = false
            if not batch or range ~= previous or not page.at_latest() then return end
            if #batch.items ~= #range.items then return render(batch) end
            for i, msg in ipairs(batch.items) do
                local old = range.items[i]
                if old.id ~= msg.id or old.edited ~= msg.edited or old.text ~= msg.text
                    or old.kind ~= msg.kind or old.protected ~= msg.protected or old.ttl ~= msg.ttl then
                    return render(batch)
                end
            end
        end)
        return true
    end

    local function load(target, cursor, oldest)
        if busy then return end
        busy, status = true, tr("Loading…")
        refresh()
        opt.history(page, cursor, function(batch)
            if not ui:active(page) then return end
            busy, status = false, nil
            if not batch then status = tr("Could not refresh this chat")
            elseif #batch.items == 0 and target > depth then range.before = nil
            else
                depth = target
                offsets[depth] = cursor or 0
                if depth > 256 then
                    table.remove(offsets, 2)
                    depth = 256
                end
                render(batch, oldest)
            end
            refresh()
        end)
    end

    local function move(delta)
        if busy or editor then return end
        status = nil
        if delta < 0 then
            if tail > 1 then tail = tail - 1
            elseif range.before and range.before > 0 and range.before ~= offsets[depth] then
                load(depth + 1, range.before, false)
            end
        elseif tail < #blocks then tail = tail + 1
        elseif depth > 1 then load(depth - 1, offsets[depth - 1], true) end
        refresh()
    end

    local function edit()
        if peer.broadcast or busy or editor then return end
        local old = draft
        local target = quote or (blocks[tail] and blocks[tail].msg)
        local title = target and opt.summary(target) or page.title
        local function update(text, err)
            draft, status = text, err and tr("Message limit is 256 bytes.") or nil
            refresh()
        end
        local function finish(text, err)
            editor = nil
            update(text or old, err)
        end
        local rect = layout.conversation(ctx).editor or false
        editor = compose.start(ctx, draft, update, finish, title, rect)
        if not editor then status = tr("Keyboard unavailable") end
        refresh()
    end

    local function send()
        if busy or peer.broadcast then return end
        if editor then
            local text = editor:close()
            editor = nil
            if not text then status = tr("Check your message") return refresh() end
            draft = text
        end
        if not draft:find("%S") then return refresh() end
        busy, status = true, tr("Sending…")
        refresh()
        opt.send(page, draft, quote and quote.id, function(ok)
            if not ui:active(page) then return end
            busy = false
            if not ok then
                status = tr("Unconfirmed · check before resending")
                return refresh()
            end
            draft, quote, status = "", nil, nil
            load(1, nil, false)
        end)
    end

    local function select_message(msg)
        if msg.ttl or (msg.media and msg.media.ttl_seconds) then return end
        if msg.link and not msg.protected and not peer.protected then
            return opt.link(msg, function() ui:show(page) end)
        end
        if not peer.broadcast and msg.kind ~= "service" then
            if quote == msg then quote = nil else quote = msg end
            refresh()
        end
    end

    function page.input(ev)
        local direction = ctx.state.reverseScroll and -1 or 1
        if ev.type == "key" then
            if ev.key == "up" then move(-direction)
            elseif ev.key == "down" then move(direction)
            elseif ev.key == "left" and blocks[tail] then select_message(blocks[tail].msg)
            elseif ev.key == "right" then edit()
            elseif ev.key == "ok" then
                if draft:find("%S") then send() else edit() end
            elseif ev.key == "back" and quote then quote = nil refresh()
            else return false end
        elseif ev.type == "pointer" then
            local f = layout.conversation(ctx, editor)
            if ev.gesture == "swipe_down" then move(-direction)
            elseif ev.gesture == "swipe_up" then move(direction)
            elseif ev.gesture ~= "tap" then return false
            elseif ev.y < f.y + f.header and not editor then
                if ev.x < f.x + 72 then opt.back()
                elseif ev.x >= f.right - 82 then move(1)
                elseif ev.x >= f.right - 160 then move(-1) end
            elseif ev.y >= f.top and ev.y < f.top + 2 * f.radius + 22 then
                if ev.x >= f.send_x - f.radius - 10 then send() else edit() end
            elseif not editor and not busy then
                for _, r in ipairs(visible or {}) do
                    if ev.x >= r.x and ev.x < r.x + r.w and ev.y >= r.y and ev.y < r.y + r.h then
                        select_message(r.msg)
                        break
                    end
                end
            end
        else return false end
        return true
    end

    -- Defer acknowledgements until a message has actually been drawn.
    local function acknowledge(id)
        if pendingRead or not id or id <= (acknowledged or chat.read_id or 0) or busy then return end
        pendingRead = ctx:after(1, function()
            pendingRead = nil
            if ui:active(page) and not busy then
                acknowledged = id
                opt.read(page, id)
            end
        end)
    end

    function page.draw(g)
        local fonts = ctx.fonts
        local f = layout.conversation(ctx, editor)
        local x, top, mid = f.x, f.top, f.y + f.header // 2
        g:polyline({x+44,mid-16,x+28,mid,x+44,mid+16}, {line_width = 4})
        local title_h = f.header - f.metadata - 15
        line(g, fonts.large, x + 72, f.y + 6, f.w - 232, title_h, page.title, {bold = true})
        line(g, fonts.small, x + 72, f.y + 6 + title_h, f.w - 232, f.metadata + 4, page.label)
        local up, down = f.right - 126, f.right - 50
        g:polyline({up-14,mid+6,up,mid-8,up+14,mid+6}, {line_width = 3})
        g:polyline({down-14,mid-8,down,mid+6,down+14,mid-8}, {line_width = 3})
        g:line(x + 16, f.y + f.header, f.right - 16, f.y + f.header, {line_width = 2})
        local hint = status or page.hint
        if not hint and quote then
            hint = quote.outgoing and tr("Replying to yourself")
                or tr("Replying to {name}", {name = opt.caption(quote.from or peer)})
        end
        if not hint and not ctx.input.pointer and not peer.broadcast then
            hint = draft:find("%S") and tr("OK to send   ·   Right to edit") or tr("Up / Down to scroll   ·   OK to write")
        end
        local y = top - 8
        if hint then
            line(g, fonts.small, x + 18, y - f.hint, f.w - 36, f.hint, hint, {align = "center"})
            y = y - f.hint
        end
        local read_id
        visible = {}
        for i = tail, 1, -1 do
            local b = blocks[i]
            if y - b.h < f.first then break end
            y = y - b.h
            visible[#visible + 1] = bubble(ctx, g, f, b, y, quote == b.msg)
            if not b.msg.outgoing and b.last and not read_id then read_id = b.msg.id end
            y = y - 12
        end
        if #blocks == 0 then line(g, fonts.medium, x + 24, f.first, f.w - 48, 50, tr("No messages yet")) end
        if peer.broadcast then
            line(g, fonts.small, x + 24, top, f.w - 48, 78, tr("Read-only channel"), {align = "center"})
        else
            local h = 2 * f.radius
            g:rect(x + 16, top + 5, f.field_w, h, {radius = f.radius, line_width = editor and 3 or 2})
            if not editor then
                local placeholder = quote and tr("Write a reply…") or tr("Message…")
                local value = draft ~= "" and draft_tail(draft, fonts.medium, f.field_w - 50) or placeholder
                line(g, fonts.medium, x + 38, top + 5, f.field_w - 44, h, value)
            end
            local active = draft:find("%S") ~= nil
            local cx, cy = f.send_x, top + f.radius + 5
            g:circle(cx, cy, f.radius, {fill = active, line_width = 2})
            local pen = {line_width = 4, color = active and 0 or 15}
            g:polyline({cx-13,cy-2,cx,cy-15,cx+13,cy-2}, pen)
            g:line(cx, cy - 15, cx, cy + 15, pen)
        end
        acknowledge(read_id)
    end

    ui:show(page)
    render(opt.batch)
    return page
end

return M
