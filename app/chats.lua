-- The inbox, history and send confirmations all come from LuaGram.
local tr = require("i18n").tr
local M = {}
local page_size = 5 -- History is independent of the number of inbox rows.
local categories = {private = "Private chat", group = "Group", channel = "Channel"}

local function shorten(text, limit)
    if not utf8.len(text) then return "" end
    if #text <= limit then return text end
    return text:sub(1, utf8.offset(text, 0, limit - 2) - 1) .. "…"
end

local function caption(peer)
    if peer.self then return tr("Saved Messages") end
    local title = shorten(peer.title or peer.username or "", 256):gsub("%c", " ")
    return title:find("%S") and title or tr("Chat")
end

local function add(items, text, run, icon, subtitle, detail)
    items[#items + 1] = {text = text, run = run, icon = icon, subtitle = subtitle, detail = detail}
end

local function summary(message)
    if message.ttl or (message.media and message.media.ttl_seconds) then
        return tr("Disappearing message")
    end
    local line = shorten(message.text, 160):gsub("%s+", " ")
    return line:find("%S") and line or tr(message.kind)
end

local function subtitle(item, icon)
    local msg = item.latest
    if not msg then return item.peer.self and tr("Personal notes") or tr(categories[icon]) end
    local line = summary(msg)
    if msg.kind == "service" then return line end
    if msg.outgoing and not item.peer.self then return tr("You") .. " · " .. line end
    if msg.from and icon == "group" then return caption(msg.from) .. " · " .. line end
    return line
end

local function timestamp(now, date)
    if not date or not now.epoch_sec then return end
    local age = math.max(0, now.epoch_sec - date)
    if age >= 86400 then return tr("{days}d", {days = age // 86400}) end
    local minute = (date // 60 + (now.offset_minutes or 0)) % 1440
    return string.format("%02d:%02d", minute // 60, minute % 60)
end

function M.open(ctx, ui, client, home, settings, receiver, on_ready)
    assert(client, "Telegram client required")
    local label = "Papergram"
    local inbox, account
    local profile = require("account")
    local dialogs = require("dialogs").new(client)
    local busy, queued
    local sponsored = require("sponsored").new(ctx, ui, client)

    local function notice(title, body, back)
        ui:show({label = label, title = title, body = body, back = back,
            actions = {{text = tr("Back"), run = back}}})
    end

    -- LuaGram accepts one request at a time. Back can change the active
    -- page during a request. Retain only the newest still-visible operation.
    local function run(page, start, complete)
        if not ui:active(page) then return end
        if receiver and not receiver:ready() then return complete(nil) end
        if busy then
            queued = function() run(page, start, complete) end
            return
        end
        busy = true
        local finished = false
        local function done(value, reason)
            if finished then return end
            local waiting = queued
            finished, busy, queued = true, false, nil
            if receiver and not receiver:observe(value ~= nil, reason) then return end
            complete(value, reason)
            if waiting then waiting() end
        end
        if ctx.budget then ctx.budget:extend() end
        -- A thrown adapter error may contain private request details.
        if not pcall(start, done) then done(nil) end
    end

    local function request(title, back, start, success)
        local page = ui:show({label = label, title = title, back = back, hint = tr("Back to cancel")})
        run(page, start, function(value, reason)
            if not ui:active(page) then return end
            if value then return success(value) end
            notice(tr("Could not load"), require("network")(reason), back)
        end)
    end

    local function show_link(message, back)
        local code = ctx.qr:encode(message.link, {size = 288})
        if not code then return notice(tr("QR unavailable"), tr("Open the chat on your phone."), back) end
        ui:show({label = label, title = tr("Open in Telegram"), qr = code, back = back,
            body = message.link_target == "message" and tr("Scan to open this message.") or tr("Scan to open this chat."),
            actions = {{text = tr("Back"), run = back}}})
    end

    local function mark_read(page, chat, id, done_read)
        run(page, function(done)
            if id <= (chat.read_id or 0) then return done(true) end
            client:read(chat.peer, id, done)
        end, function(ok)
            if ok then
                chat.read_id = math.max(chat.read_id or 0, id)
            end
            done_read(ok)
        end)
    end

    local function history(chat)
        local peer = chat.peer
        local function back() inbox() end
        local function fetch(before, done)
            client:history(peer, {limit = page_size, before = before}, done)
        end
        local function photo(viewer, msg, thumb, done)
            run(viewer, function(finish) require("photos").fetch(client, msg, thumb, finish) end, done)
        end
        local function show(batch)
            local thread = require("thread").open(ctx, ui, {
                chat = chat, label = label, batch = batch, back = back,
                photo = photo, dc = client.dc,
                background = function(target, msg, thumb, done)
                    if busy or queued or not ui:active(target) then return false end
                    photo(target, msg, thumb, done)
                    return true
                end,
                reactions = function(msg, return_to_chat)
                    require("reactions").open(ctx, ui, client, run, msg, return_to_chat)
                end,
                sponsored = peer.broadcast and sponsored or nil,
                caption = caption, summary = summary, link = show_link,
                delete = function(msg, back_to_chat)
                    require("deletion").open(ctx, ui, client, run, msg, back_to_chat)
                end,
                read = function(page, id, done) mark_read(page, chat, id, done) end,
                history = function(page, before, complete)
                    run(page, function(done) fetch(before, done) end, complete)
                end,
                send = function(page, text, reply_to, complete)
                    run(page, function(done)
                        client:send(peer, text, {reply_to = reply_to}, done)
                    end, complete)
                end,
            })
            if peer.broadcast then sponsored:load(thread, peer, run) end
            if receiver then
                receiver:watch(thread, function()
                    if not busy then thread.refresh() end
                end)
            end
        end
        request(tr("Opening chat…"), back, function(done) fetch(nil, done) end, show)
    end

    function inbox(cursor)
        local function listing(page, previous)
            account = page.account or account
            local actions = {}
            local now = ctx.clock:now()
            for _, item in ipairs(page.items) do
                local p = item.peer
                local icon = p.broadcast and "channel" or p.kind == "user" and "private" or "group"
                local count = item.unread and item.unread > 0 and tostring(item.unread) or nil
                add(actions, caption(p), function() history(item) end, icon, subtitle(item, icon), count)
                actions[#actions].stamp = timestamp(now, item.date)
                actions[#actions].peer = p
                actions[#actions].key = p.kind .. ":" .. p.id
            end
            local rows = #actions
            if page.next_page then add(actions, tr("More"), function() inbox(page.next_page) end, "more") end
            add(actions, cursor and tr("First") or tr("Refresh"), function() inbox() end, cursor and "first" or "refresh")
            if settings then add(actions, tr("Settings"), function() settings(function() inbox(cursor) end) end, "settings") end
            local visible = ui:show({label = label, title = profile.title(account), account = account,
                actions = actions, back = cursor and function() inbox() end or home,
                list = "chats", rows = rows, more = page.next_page and function() inbox(page.next_page) end,
                dc = client.dc, avatar = function(target, peer, done)
                    if busy or queued or not ui:active(target) then return false end
                    run(target, function(finish) require("avatars").fetch(client, peer, finish) end, done)
                    return true
                end,
                body = rows == 0 and tr("No chats on this page.") or nil}, previous)
            if on_ready then
                local ready = on_ready
                on_ready = nil
                ready()
            end
            if receiver then
                -- Show the list first. A failed profile lookup never blocks the inbox.
                if not account and not previous then
                    run(visible, function(done) profile.fetch(client, done) end, function(user)
                        if user and ui:active(visible) then
                            page.account = user
                            listing(page, true)
                        end
                    end)
                end
                if not ui:active(visible) then return end
                receiver:watch(visible, function()
                    if busy then return end
                    run(visible, function(done)
                        if cursor then return require("dialogs").refresh(client, page, done) end
                        dialogs(nil, done)
                    end, function(next_page)
                        if ui:active(visible) and require("receive").changed(page, next_page) then
                            listing(next_page, true)
                        end
                    end)
                end)
            end
        end
        request(tr("Refreshing chats…"), home, function(done) dialogs(cursor, done) end, listing)
    end

    inbox()
end

return M
