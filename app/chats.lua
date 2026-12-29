-- The client is absent in preview mode. Only explicit confirmation can send.
local M = {}
local page_size = 5 -- Reserve three controls below the five list rows.
local categories = {private = "Private chat", group = "Group", channel = "Channel"}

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

local function add(items, text, run, icon, subtitle, detail)
    items[#items + 1] = {text = text, run = run, icon = icon, subtitle = subtitle, detail = detail}
end

local function summary(message)
    if message.ttl or (message.media and message.media.ttl_seconds) then
        return "Disappearing message"
    end
    local line = shorten(message.text, 160):gsub("%s+", " ")
    return line:find("%S") and line or message.kind
end

local function subtitle(item, icon, sample)
    local msg = sample and item.messages[1] or item.latest
    if not msg then return item.peer.self and "Personal notes" or categories[icon] end
    local line = summary(msg)
    if msg.outgoing and not item.peer.self then return "You · " .. line end
    if msg.from and icon == "group" then return caption(msg.from) .. " · " .. line end
    return line
end

local function timestamp(now, date)
    if not date or not now.epoch_sec then return end
    local age = math.max(0, now.epoch_sec - date)
    if age >= 86400 then return tostring(age // 86400) .. "d" end
    local minute = (date // 60 + (now.offset_minutes or 0)) % 1440
    return string.format("%02d:%02d", minute // 60, minute % 60)
end

function M.open(ctx, ui, client, home, settings)
    local sample
    if not client then
        local now = ctx.clock and ctx.clock:now()
        sample = require("sample").new(now and now.epoch_sec)
    end
    local label = sample and "Preview" or "LeafGram"
    local inbox
    local dialogs = client and require("dialogs").new(client)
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

    local function request(title, back, start, success)
        local page = ui:show({label = label, title = title, back = back, hint = "Back to cancel"})
        run(page, start, function(value)
            if not ui:active(page) then return end
            if value then return success(value) end
            notice("Could not load", "Check Wi-Fi and try again. If your session expired, link this reader again.", back)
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
        if sample then
            chat.read_id, chat.unread = id, 0
            return
        end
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

    local function history(chat)
        local peer = chat.peer
        local function back() inbox() end
        if peer.broadcast and client then
            return notice("Broadcast channel", "Open this channel in Telegram. Channel support is in development.", back)
        end
        local function fetch(before, done)
            if sample then return done(sample.history(peer)) end
            client:history(peer, {limit = page_size, before = before}, done)
        end
        local function show(batch)
            require("thread").open(ctx, ui, {
                chat = chat, label = label, batch = batch, back = back,
                caption = caption, summary = summary, link = show_link,
                read = function(page, id) mark_read(page, chat, id) end,
                history = function(page, before, complete)
                    run(page, function(done) fetch(before, done) end, complete)
                end,
                send = function(page, text, reply_to, complete)
                    run(page, function(done)
                        if sample then return done(sample.send(peer, text, reply_to)) end
                        client:send(peer, text, {reply_to = reply_to}, done)
                    end, complete)
                end,
            })
        end
        if sample then return show(sample.history(peer)) end
        request("Opening chat…", back, function(done) fetch(nil, done) end, show)
    end

    function inbox(cursor)
        local function listing(page)
            local actions = {}
            local now = ctx.clock:now()
            for _, item in ipairs(page.items) do
                local p = item.peer
                local icon = p.broadcast and "channel" or p.kind == "user" and "private" or "group"
                local count = item.unread and item.unread > 0 and tostring(item.unread) or nil
                add(actions, caption(p), function() history(item) end, icon, subtitle(item, icon, sample), count)
                actions[#actions].stamp = timestamp(now, item.date)
            end
            local rows = #actions
            if page.next_page then add(actions, "More", function() inbox(page.next_page) end) end
            if client then
                add(actions, cursor and "First" or "Refresh", function() inbox() end)
            else
                add(actions, "Exit preview", home)
            end
            if settings then add(actions, "Settings", function() settings(function() listing(page) end) end) end
            ui:show({label = label, title = "Chats", actions = actions, back = home,
                list = "chats", rows = rows, more = page.next_page and function() inbox(page.next_page) end,
                body = rows == 0 and "No chats on this page." or nil})
        end
        if sample then return listing(sample.dialogs()) end
        request("Refreshing chats…", home, function(done) dialogs(cursor, done) end, listing)
    end

    inbox()
end

return M
