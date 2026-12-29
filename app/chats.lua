-- The client is absent in preview mode. Only explicit confirmation can send.
local M = {}
local page_size = 5 -- Eight action slots, including navigation and lock.

local function shorten(text, limit)
    if not utf8.len(text) then return "" end
    if #text <= limit then return text end
    return text:sub(1, utf8.offset(text, 0, limit - 2) - 1) .. "…"
end

local function caption(peer)
    if peer.self then return "Saved Messages" end
    local title = shorten(peer.title or peer.username or "", 256):gsub("%c", " ")
    return title:find("%S") and title or "Chat"
end

local function add(items, text, run, icon, detail)
    items[#items + 1] = {text = text, run = run, icon = icon, detail = detail}
end

-- Reserve space for four controls on every page. A long URL or unbroken
-- word can be clipped by word wrapping, so use character breaks in that case.
local function split(ctx, text, wrap)
    if not utf8.len(text) then return end
    local font = ctx.fonts.medium
    if not wrap then
        wrap = "word"
        for word in text:gmatch("%S+") do
            if #word > 8 and (font:measure(word) or 433) > 432 then
                wrap = "char"
                break
            end
        end
    end
    local pages, start = {}, 1
    while start <= #text do
        -- Both layout and drawing must accept the same UTF-8 slice.
        local stop = start + 8192
        if stop <= #text then stop = utf8.offset(text, 0, stop) end
        local _, _, used = font:layout(text:sub(start, stop - 1), 432, 280,
            {line_gap = 6, wrap = wrap})
        if not used or used <= 0 then return end
        pages[#pages + 1] = text:sub(start, start + used - 1)
        start = start + used
    end
    return pages, wrap
end

local function advances(cursor, next_page)
    if not next_page then return false end
    if not cursor or cursor.date ~= next_page.date or cursor.id ~= next_page.id then return true end
    local a, b = cursor.peer or {}, next_page.peer or {}
    return a.kind ~= b.kind or a.id ~= b.id
end

function M.open(ctx, ui, client, home)
    local sample = not client and require("sample")
    local label = sample and "SAMPLE  /  OFFLINE" or "LEAFGRAM"
    local inbox, history, read, compose
    local busy, queued

    local function notice(title, body, back)
        ui:show({label = label, title = title, body = body, back = back,
            actions = {{text = "Back", run = back}}})
    end

    -- LuaGram accepts one request at a time. Back can change the active
    -- page during a request. Retain only the newest still-visible operation.
    local function run(page, start, complete)
        if not ui:active(page) then return end
        if busy then
            queued = function() run(page, start, complete) end
            return
        end
        busy = true
        local finished = false
        local function done(value)
            if finished then return end
            local waiting = queued
            finished, busy, queued = true, false, nil
            complete(value)
            if waiting then waiting() end
        end
        if ctx.budget then ctx.budget:extend() end
        -- A thrown adapter error may contain private request details.
        if not pcall(start, done) then done(nil) end
    end

    local function request(title, back, start, success, ambiguous)
        local page = ui:show({label = label, title = title, actions = {}, back = back,
            hint = "Back to leave this screen"})
        run(page, start, function(value)
            if not ui:active(page) then return end
            if value then return success(value) end
            if ambiguous then
                return notice("Delivery unconfirmed", "Check the conversation before trying again.", back)
            end
            notice("Could not load", "Check Wi-Fi and try again. If your session expired, link this reader again.", back)
        end)
    end

    function compose(chat, message, back, source)
        local peer = chat.peer
        local title = shorten("Reply to " .. caption(peer), 64)
        ctx.input:text({title = title, max_bytes = 256}, function(_, text)
            if not ui:active(source) or not text or not text:find("%S") then return end
            local pages = split(ctx, text, "char")
            if not pages then return notice("Cannot preview", "Your reply was not sent.", back) end

            local function confirm()
                if sample then return notice("Sample reply", "Nothing was sent.", back) end
                request("Sending reply…", back, function(done)
                    client:send(peer, text, {reply_to = message.id}, done)
                end, function() history(chat) end, true)
            end

            local function review(n)
                local actions = {}
                if n < #pages then add(actions, "Next page", function() review(n + 1) end) end
                if n > 1 then add(actions, "Previous page", function() review(n - 1) end) end
                add(actions, "Cancel", back)
                if n == #pages then add(actions, sample and "Preview reply" or "Send reply", confirm, "reply") end
                local heading = sample and label or "CONFIRM REPLY"
                if #pages > 1 then heading = heading .. "   /   " .. n .. " of " .. #pages end
                ui:show({label = heading, title = caption(peer), body = pages[n], wrap = "char",
                    back = back, actions = actions})
            end
            review(1)
        end)
    end

    local function show_link(message, back)
        local code = ctx.qr:encode(message.link, {size = 288})
        if not code then return notice("QR unavailable", "Open the chat on your phone.", back) end
        ui:show({label = label, title = "Open in Telegram", qr = code, back = back,
            body = message.link_target == "message" and "Scan to open this message." or "Scan to open this chat.",
            actions = {{text = "Back", run = back}}})
    end

    local function mark_read(page, chat, id)
        run(page, function(done)
            if id <= (chat.read_id or 0) then return done(true) end
            client:read(chat.peer, id, done)
        end, function(ok)
            if ok then
                chat.read_id = math.max(chat.read_id or 0, id)
            elseif ui:active(page) then
                page.hint = "Read status unconfirmed"
                ctx:invalidate()
            end
        end)
    end

    function read(chat, message, back)
        if message.ttl or (message.media and message.media.ttl_seconds) then
            return notice("Disappearing message", "Open this message in Telegram.", back)
        end
        local peer = chat.peer
        local sender = message.outgoing and "You" or caption(message.from or peer)
        local text = message.text
        if message.kind ~= "text" then text = require("luagram.icons").label(message.kind) .. "\n" .. text end
        local pages, wrap = split(ctx, text ~= "" and text or "[message]")
        if not pages then return notice("Cannot display", "Open this message in Telegram.", back) end
        local function display(n)
            local function again() display(n) end
            local actions = {}
            local page = {label = label .. "   /   " .. n .. " of " .. #pages, title = sender,
                body = pages[n], wrap = wrap, actions = actions, back = back, hint = "Back to messages"}
            if n < #pages then add(actions, "Next page", function() display(n + 1) end) end
            if n > 1 then add(actions, "Previous page", function() display(n - 1) end) end
            if not peer.broadcast and message.kind ~= "service" then
                add(actions, "Reply", function() compose(chat, message, again, page) end, "reply")
            end
            if message.link and not message.protected and not peer.protected then
                add(actions, "Open in Telegram", function() show_link(message, again) end, "link")
            end
            if #actions == 0 then add(actions, "Back", back) end
            if client and n == #pages and not message.outgoing and message.id > (chat.read_id or 0) then
                page.after_draw = function() mark_read(page, chat, message.id) end
            end
            ui:show(page)
        end
        display(1)
    end

    function history(chat, before)
        local peer = chat.peer
        local function back() inbox() end
        if peer.broadcast and not sample then
            return notice("Broadcast channel", "Open this channel in Telegram. Channel support is in development.", back)
        end
        local function listing(page)
            local function show()
                local actions = {}
                for _, msg in ipairs(page.items) do
                    if #actions >= page_size then break end
                    local ephemeral = msg.ttl or (msg.media and msg.media.ttl_seconds)
                    local preview = ephemeral and "Disappearing message" or shorten(msg.text, 160):gsub("%s+", " ")
                    local name = msg.outgoing and "You" or caption(msg.from or peer)
                    add(actions, name .. "  ·  " .. (preview ~= "" and preview or msg.kind),
                        function() read(chat, msg, show) end, msg.kind)
                end
                if #actions == page_size and page.before and page.before ~= before then
                    add(actions, "Earlier messages", function() history(chat, page.before) end)
                end
                add(actions, "All chats", back)
                ui:show({label = label, title = caption(peer), actions = actions, back = back,
                    body = #page.items == 0 and "No messages here yet." or nil})
            end
            show()
        end
        if sample then return listing(sample.history(peer)) end
        request("Opening chat…", back, function(done)
            client:history(peer, {limit = page_size, before = before}, done)
        end, listing)
    end

    function inbox(cursor)
        -- Telegram can include extra pinned dialogs beyond the requested limit.
        local function listing(page, first)
            first = first or 1
            local actions = {}
            for i = first, math.min(first + page_size - 1, #page.items) do
                local item = page.items[i]
                local p = item.peer
                local icon = p.broadcast and "channel" or p.kind == "user" and "private" or "group"
                local count = item.unread and item.unread > 0 and tostring(item.unread) or nil
                add(actions, caption(p), function() history(item) end, icon, count)
            end
            if first + page_size <= #page.items then
                add(actions, "More chats", function() listing(page, first + page_size) end)
            elseif advances(cursor, page.next_page) then
                add(actions, "More chats", function() inbox(page.next_page) end)
            end
            if client then add(actions, (cursor or first > 1) and "First page" or "Refresh", function() inbox() end) end
            add(actions, sample and "End preview" or "Lock LeafGram", home)
            ui:show({label = label, title = "Chats", actions = actions, back = home,
                body = #page.items == 0 and "No chats on this page." or nil})
        end
        if sample then return listing(sample.dialogs()) end
        request("Refreshing chats…", home, function(done)
            client:dialogs({limit = page_size, cursor = cursor}, done)
        end, listing)
    end

    inbox()
end

return M
