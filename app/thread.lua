-- One conversation. Telegram returns the newest message first. Render in
-- reading order, anchored at the bottom just above the input field.
local tr = require("i18n").tr
local compose = require("compose")
local line = require("screen").line
local M = {}
local layout = require("layout")
local bubbles = require("bubbles")
local reactions = require("reactions")
local glyph = require("glyphs")
local emoji = require("emoji")
local function draft_tail(text, font, width)
    -- After Done, keep the end of a long draft visible in the collapsed field.
    local last = text:gsub("%s+", " ")
    if (emoji.measure(font, last) or 0) <= width then return last end
    local lo, hi = 1, utf8.len(last)
    while lo < hi do
        local mid = (lo + hi) // 2
        local s = "…" .. last:sub(utf8.offset(last, mid))
        if (emoji.measure(font, s) or 0) > width then lo = mid + 1 else hi = mid end
    end
    return "…" .. last:sub(utf8.offset(last, lo))
end

function M.open(ctx, ui, opt)
    local chat, peer = opt.chat, opt.chat.peer
    local page = {title = opt.caption(peer), back = opt.back, label = opt.label}
    local photos = require("photos").new(ctx, ui, page, peer, opt.photo, opt.dc, opt.background)
    local blocks, tail, range, visible, pendingRead, acknowledged
    local draft, editor, quote, status, busy = "", nil, nil, nil, false
    local pendingPhotos, reading, disposed
    function page.dispose()
        if disposed then return end
        disposed = true
        if pendingPhotos and pendingPhotos.cancel then pendingPhotos:cancel() end
        if pendingRead and pendingRead.cancel then pendingRead:cancel() end
        if editor then editor:close() end
        photos:close()
        draft, editor, quote, visible, blocks, range = "", nil, nil, {}, {}, nil
        opt.batch, opt.chat = nil, nil
    end
    function page.back()
        ui:release_thread()
        opt.back()
    end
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
        photos:prepare(batch.items, f.body, f.photo)
        blocks = bubbles.paginate(ctx, f, batch.items, opt, photos)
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
            if page.hint then refresh() end
            if #batch.items ~= #range.items then return render(batch) end
            for i, msg in ipairs(batch.items) do
                local old = range.items[i]
                if old.id ~= msg.id or old.edited ~= msg.edited or old.text ~= msg.text
                    or old.kind ~= msg.kind or old.protected ~= msg.protected or old.ttl ~= msg.ttl
                    or reactions.changed(old, msg) then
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
        elseif depth > 1 then load(depth - 1, offsets[depth - 1], true)
        elseif opt.sponsored and opt.sponsored:open(page, peer) then return end
        refresh()
    end

    -- Ask Telegram for the newest slice, even when reading older pages.
    -- Never close the native editor, discard a quote or submit a draft.
    local function latest()
        if not busy then load(1, nil, false) end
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

    local function react(msg)
        if not opt.reactions or busy or editor or not reactions.available(msg) then return end
        -- A new reaction strip can change the number of fragments in this
        -- message. Preserve the currently visible message and its end.
        local anchor, offset = blocks[tail], 0
        while blocks[tail + offset + 1] and blocks[tail + offset + 1].msg == anchor.msg do
            offset = offset + 1
        end
        opt.reactions(msg, function(changed)
            if changed then
                blocks = bubbles.paginate(ctx, layout.conversation(ctx), range.items, opt, photos)
                tail = #blocks
                for i = #blocks, 1, -1 do
                    if blocks[i].msg == anchor.msg then
                        tail = i
                        while offset > 0 and blocks[tail - 1] and blocks[tail - 1].msg == anchor.msg do
                            tail, offset = tail - 1, offset - 1
                        end
                        break
                    end
                end
            end
            ui:show(page)
        end)
    end

    local function actions(msg)
        if busy or editor then return end
        local items = {}
        local function back() ui:show(page) end
        local function item(title, icon, callback)
            items[#items + 1] = {text = title, icon = icon, run = function() back() callback() end}
        end
        if msg and msg.kind == "service" then msg = nil end
        if msg and not (msg.ttl or (msg.media and msg.media.ttl_seconds)) then
            if not peer.broadcast and msg.kind ~= "service" then
                item(tr("Reply"), "reply", function()
                    if quote == msg then quote = nil else quote = msg end
                    refresh()
                end)
            end
            if reactions.available(msg) then item(tr("Reactions"), "reaction", function() react(msg) end) end
            if photos:has(msg) then item(tr("View photo"), "photo", function() photos:open(msg) end) end
            if msg.link and not msg.protected and not peer.protected then
                item(tr("Open in Telegram"), "link", function() opt.link(msg, back) end)
            end
            if opt.delete and require("deletion").available(msg) then
                item(tr("Delete"), "delete", function()
                    opt.delete(msg, function(removed)
                        if disposed then return end
                        back()
                        if not removed then return end
                        if quote == msg then quote = nil end
                        for i, entry in ipairs(range.items) do
                            if entry == msg then table.remove(range.items, i) break end
                        end
                        render(range)
                        load(depth, offsets[depth], false)
                    end)
                end)
            end
        end
        item(tr("Refresh"), "refresh", latest)
        items[#items + 1] = {text = tr("Back"), icon = "back", run = back}
        ui:show({menu = true, title = tr("Message options"), body = msg and opt.summary(msg) or page.title,
            actions = items, back = back})
    end

    function page.input(ev)
        local direction = ctx.state.reverseScroll and -1 or 1
        if ev.type == "key" then
            if ev.key == "up" then move(-direction)
            elseif ev.key == "down" then move(direction)
            elseif ev.key == "left" and blocks[tail] then select_message(blocks[tail].msg)
            elseif ev.key == "right" then
                if draft:find("%S") or quote then edit() else actions(blocks[tail] and blocks[tail].msg) end
            elseif ev.key == "ok" then
                if peer.broadcast then actions(blocks[tail] and blocks[tail].msg)
                elseif draft:find("%S") then send() else edit() end
            elseif ev.key == "back" and quote then quote = nil refresh()
            else return false end
        elseif ev.type == "pointer" then
            local f = layout.conversation(ctx, editor)
            if ev.gesture == "swipe_down" then move(-direction)
            elseif ev.gesture == "swipe_up" then move(direction)
            elseif ev.gesture ~= "tap" then return false
            elseif ev.y < f.y + f.header then
                if ev.x < f.x + 72 and not editor then page.back()
                elseif ev.x >= f.right - 65 then move(1)
                elseif ev.x >= f.right - 130 then move(-1)
                elseif ev.x >= f.right - 196 then latest() end
            elseif ev.y >= f.top and ev.y < f.top + 2 * f.radius + 22 then
                if peer.broadcast then
                    if depth == 1 and tail == #blocks and opt.sponsored then opt.sponsored:open(page, peer) end
                elseif ev.x >= f.send_x - f.radius - 10 then send() else edit() end
            elseif not editor and not busy then
                for _, r in ipairs(visible or {}) do
                    if ev.x >= r.x and ev.x < r.x + r.w and ev.y >= r.y and ev.y < r.y + r.h then
                        if r.service then return true end
                        if r.react and ((ev.x >= r.react and ev.y <= r.text_y + 6)
                            or (r.counts and ev.y >= r.counts)) then react(r.msg)
                        elseif r.photo and ev.y >= r.text_y then photos:open(r.msg)
                        else actions(r.msg) end
                        break
                    end
                end
            end
        else return false end
        return true
    end

    -- Defer acknowledgements until a message has actually been drawn.
    local function acknowledge(id)
        if pendingRead or reading or not id or id <= (acknowledged or chat.read_id or 0) or busy then return end
        pendingRead = ctx:after(1, function()
            pendingRead = nil
            if ui:active(page) and not busy then
                reading = true
                opt.read(page, id, function(ok)
                    reading = false
                    if disposed then return end
                    if ok then acknowledged = id end
                    local before = page.hint
                    page.hint = not ok and tr("Read status unconfirmed") or nil
                    if before ~= page.hint then refresh() end
                end)
            end
        end)
    end

    local function visible_photo(msg)
        if not ui:active(page) then return false end
        for _, r in ipairs(visible or {}) do
            if r.msg == msg and r.photo then return true end
        end
        return false
    end

    local function enhance()
        if pendingPhotos or not opt.background then return end
        pendingPhotos = ctx:after(10, function()
            pendingPhotos = nil
            if not ui:active(page) then return end
            for _, r in ipairs(visible) do
                if r.photo then photos:enhance(r.msg, visible_photo) end
            end
        end)
    end

    function page.draw(g)
        local fonts = ctx.fonts
        local f = layout.conversation(ctx, editor)
        local x, top, mid = f.x, f.top, f.y + f.header // 2
        glyph(g, "back", x + 30, mid, 30)
        if ctx.input.pointer then
            line(g, fonts.medium, x + 56, f.y, f.w - 252, f.header, page.title, {bold = true})
        else
            line(g, fonts.medium, x + 56, f.y + 3, f.w - 252, f.header // 2, page.title, {bold = true})
            line(g, fonts.small, x + 56, mid, f.w - 252, f.header // 2, tr("Right for actions"))
        end
        glyph(g, "refresh", f.right - 162, mid, 28)
        glyph(g, "up", f.right - 98, mid, 30)
        glyph(g, "down", f.right - 36, mid, 30)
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
            visible[#visible + 1] = bubbles.draw(ctx, g, f, b, y, quote == b.msg, photos)
            if b.photo then enhance() end
            if not b.msg.outgoing and b.last and not read_id then read_id = b.msg.id end
            y = y - 12
        end
        if #blocks == 0 then line(g, fonts.medium, x + 24, f.first, f.w - 48, 50, tr("No messages yet")) end
        if peer.broadcast then
            local below = depth == 1 and tail == #blocks and opt.sponsored and opt.sponsored:label(peer)
            local footer = tr("Read-only channel") .. (below and "  ·  " .. below .. " ↓" or "")
            line(g, fonts.small, x + 24, top, f.w - 48, 78, footer, {align = "center"})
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
            glyph(g, "send", cx, cy, 32, active and 0 or 15)
        end
        acknowledge(read_id)
    end

    ui:release_thread()
    ui.thread = page
    ui:show(page)
    render(opt.batch)
    opt.batch = nil
    return page
end

return M
