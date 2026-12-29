-- One conversation. Telegram returns the newest message first. Render in
-- reading order, anchored at the bottom just above the input field.
local compose = require("compose")
local line = require("screen").line
local icons = require("luagram.icons")
local M = {}
local width, gap = 355, 4

local function fragment(font, blocks, msg, text, name)
    local wrap = "word"
    for word in text:gmatch("%S+") do
        if #word > 8192 or (font:measure(word) or width + 1) > width then wrap = "char" break end
    end
    local at = 1
    while at <= #text do
        local stop = at + 8192
        if stop <= #text then stop = utf8.offset(text, 0, stop) end
        local _, height, used = font:layout(text:sub(at, stop - 1), width, 142,
            {line_gap = gap, wrap = wrap})
        if not used or used < 1 then return false end
        blocks[#blocks + 1] = {msg = msg, text = text:sub(at, at + used - 1), wrap = wrap,
            h = height + 54, name = at == 1 and name or name .. "  …", last = at + used > #text}
        at = at + used
    end
    return true
end

local function layout(ctx, messages, options)
    local result = {}
    for i = #messages, 1, -1 do
        local msg = messages[i]
        local text = msg.text or ""
        if msg.ttl or (msg.media and msg.media.ttl_seconds) then
            text = "Disappearing message"
        elseif msg.kind ~= "text" then
            text = icons.label(msg.kind) .. " " .. text
        end
        local name = msg.outgoing and "You" or options.caption(msg.from or options.chat.peer)
        if text == "" or not utf8.len(text) or not fragment(ctx.fonts.medium, result, msg, text, name) then
            result[#result + 1] = {msg = msg, name = name, text = "Open in Telegram", h = 84}
        end
    end
    return result
end

local function stamp(ctx, msg)
    if not msg.date then return "" end
    local minute = (msg.date // 60 + (ctx.clock:now().offset_minutes or 0)) % 1440
    return string.format("%02d:%02d", minute // 60, minute % 60)
end

local function bubble(ctx, g, b, top, selected)
    local x = b.msg.outgoing and 77 or 16
    local fonts = ctx.fonts
    g:rect(x, top, 387, b.h, {radius = 17, line_width = selected and 4 or 1})
    if b.msg.outgoing then g:rect(x + 373, top + 16, 5, b.h - 32, {fill = true, radius = 2}) end
    line(g, fonts.small, x + 16, top + 7, 272, 24, b.name, {bold = true})
    line(g, fonts.small, x + 289, top + 7, 80, 24, stamp(ctx, b.msg), {align = "right"})
    g:text_box(x + 16, top + 36, width, b.h - 54, b.text,
        {font = fonts.medium, line_gap = gap, wrap = b.wrap or "word"})
    return {x = x, y = top, msg = b.msg, h = b.h}
end

local function draft_tail(text, font)
    -- After Done, keep the end of a long draft visible in the collapsed field.
    local last = text:gsub("%s+", " ")
    if (font:measure(last) or 0) <= 300 then return last end
    local lo, hi = 1, utf8.len(last)
    while lo < hi do
        local mid = (lo + hi) // 2
        local s = "…" .. last:sub(utf8.offset(last, mid))
        if (font:measure(s) or 0) > 300 then lo = mid + 1 else hi = mid end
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
    local function input_top()
        return 710 - (editor and ctx.input.keyboard_h or 0)
    end
    local function refresh()
        if ui:active(page) then ctx:invalidate() end
    end
    local function render(batch, oldest)
        if ctx.budget then ctx.budget:extend() end
        range = batch
        blocks = layout(ctx, batch.items, opt)
        tail = oldest and math.min(#blocks, 1) or #blocks
        if oldest then
            local h = 0
            for i, b in ipairs(blocks) do
                if h + b.h + 12 > 550 then break end
                h, tail = h + b.h + 12, i
            end
        end
        refresh()
    end

    local function load(target, cursor, oldest)
        if busy then return end
        busy, status = true, "Loading…"
        refresh()
        opt.history(page, cursor, function(batch)
            if not ui:active(page) then return end
            busy, status = false, nil
            if not batch then status = "Could not refresh this chat"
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
            draft, status = text, err and "Message limit is 256 bytes" or nil
            refresh()
        end
        local function finish(text, err)
            editor = nil
            update(text or old, err)
        end
        local rect
        if ctx.input.pointer then
            rect = {x = 38, y = 725 - ctx.input.keyboard_h, w = 306, h = 48}
        end
        editor = compose.start(ctx, draft, update, finish, title, rect)
        if not editor then status = "Keyboard unavailable" end
        refresh()
    end

    local function send()
        if busy or peer.broadcast then return end
        if editor then
            local text = editor:close()
            editor = nil
            if not text then status = "Check your message" return refresh() end
            draft = text
        end
        if not draft:find("%S") then return refresh() end
        busy, status = true, "Sending…"
        refresh()
        opt.send(page, draft, quote and quote.id, function(ok)
            if not ui:active(page) then return end
            busy = false
            if not ok then
                status = "Unconfirmed · check before resending"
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
            if ev.gesture == "swipe_down" then move(-direction)
            elseif ev.gesture == "swipe_up" then move(direction)
            elseif ev.gesture ~= "tap" then return false
            elseif ev.y < 80 and not editor then
                if ev.x < 75 then opt.back()
                elseif ev.x > 398 then move(1)
                elseif ev.x > 320 then move(-1) end
            elseif ev.y >= input_top() then
                if ev.x >= 376 then send() else edit() end
            elseif not editor and not busy then
                for _, r in ipairs(visible or {}) do
                    if ev.x >= r.x and ev.x < r.x + 387 and ev.y >= r.y and ev.y < r.y + r.h then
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
        local top = input_top()
        g:polyline({44,25,28,41,44,57}, {line_width = 4})
        line(g, fonts.large, 72, 6, 248, 43, page.title, {bold = true})
        line(g, fonts.small, 72, 47, 250, 28, page.label)
        g:polyline({340,47,354,33,368,47}, {line_width = 3})
        g:polyline({416,33,430,47,444,33}, {line_width = 3})
        g:line(16, 82, 464, 82, {line_width = 2})
        local hint = status or page.hint
        if not hint and quote then hint = "Replying to " .. (quote.outgoing and "yourself" or opt.caption(quote.from or peer)) end
        if not hint and not ctx.input.pointer and not peer.broadcast then
            hint = draft:find("%S") and "OK to send   ·   Right to edit" or "Up / Down to scroll   ·   OK to write"
        end
        local y = top - 8
        if hint then
            line(g, fonts.small, 18, y - 28, 444, 26, hint, {align = "center"})
            y = y - 32
        end
        local read_id
        visible = {}
        for i = tail, 1, -1 do
            local b = blocks[i]
            if y - b.h < 94 then break end
            y = y - b.h
            visible[#visible + 1] = bubble(ctx, g, b, y, quote == b.msg)
            if not b.msg.outgoing and b.last and not read_id then read_id = b.msg.id end
            y = y - 12
        end
        if #blocks == 0 then line(g, fonts.medium, 24, 146, 430, 50, "No messages yet") end
        if peer.broadcast then
            line(g, fonts.small, 24, top, 432, 78, "Read-only channel", {align = "center"})
        else
            g:rect(16, top + 5, 350, 68, {radius = 34, line_width = editor and 3 or 2})
            if not editor then
                local placeholder = quote and "Write a reply…" or "Message…"
                local value = draft ~= "" and draft_tail(draft, fonts.medium) or placeholder
                line(g, fonts.medium, 38, top + 5, 306, 68, value)
            end
            local active = draft:find("%S") ~= nil
            g:circle(427, top + 39, 34, {fill = active, line_width = 2})
            local pen = {line_width = 4, color = active and 0 or 15}
            g:polyline({414,top+37,427,top+24,440,top+37}, pen)
            g:line(427, top + 24, 427, top + 54, pen)
        end
        acknowledge(read_id)
    end

    ui:show(page)
    render(opt.batch)
end

return M
