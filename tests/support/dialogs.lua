-- Build small, wire-encodable Telegram dialog responses for UI and paging tests.
local tl = require("luagram.tl")
local function list(more)
    return { _ = more and "messages.dialogsSlice" or "messages.dialogs",
        count = more and 20 or nil, dialogs = {}, messages = {}, users = {}, chats = {} }
end
local function add(page, n, date, pinned, channel)
    local id = tl.long(tostring(n))
    local peer
    if channel then
        peer = { _ = "peerChannel", channel_id = id }
        table.insert(page.chats, { _ = "channel", id = id, title = "News", broadcast = true,
            access_hash = id, date = 1, photo = { _ = "chatPhotoEmpty" } })
    else
        peer = { _ = "peerUser", user_id = id }
        table.insert(page.users, { _ = "user", id = id, access_hash = id, first_name = "Person " .. n })
    end
    table.insert(page.dialogs, { _ = "dialog", peer = peer, pinned = pinned,
        top_message = 9, read_inbox_max_id = 8, read_outbox_max_id = 0, unread_count = 1,
        unread_mentions_count = 0, unread_reactions_count = 0, unread_poll_votes_count = 0,
        notify_settings = { _ = "peerNotifySettings" } })
    local message = { _ = "message", peer_id = peer, from_id = peer, date = date,
        id = 9, message = channel and "Channel text" or "Message " .. n }
    table.insert(page.messages, message)
    return message
end

return list, add
