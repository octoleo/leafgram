-- Each visit gets a fresh inbox. No sample message is saved in the module,
-- on disk or in the reader's persistent state.
local tr = require("i18n").tr
local M = {}

function M.new(now)
    local anna = {kind = "user", id = "1", title = "Anna"}
    local sam = {kind = "user", id = "2", title = "Sam"}
    local hikers = {kind = "chat", id = "3", title = tr("Weekend walks")}
    local books = {kind = "channel", id = "4", title = tr("The reading room"), broadcast = true}
    local notes = {kind = "user", id = "5", self = true}
    local chats = {
        {peer = anna, unread = 1, messages = {
            {id = 7, kind = "text", text = tr("I saved your place in the book. Look for the pressed leaf on page 47.")},
            {id = 6, kind = "text", outgoing = true, text = tr("Did I leave my bookmark at your place?")},
            {id = 5, kind = "photo", text = tr("The jacarandas are flowering again.")},
            {id = 4, kind = "text", text = tr("Under the trees by the gate?")},
            {id = 3, kind = "text", outgoing = true, text = tr("How about the garden this time?")},
            {id = 2, kind = "text", text = tr("Where shall we meet?")},
            {id = 1, kind = "text", outgoing = true, text = tr("I have your book. I’ll bring it this afternoon.")},
        }},
        {peer = hikers, unread = 2, messages = {
            {id = 3, kind = "text", from = anna, text = tr("Meet at the trailhead at six? We should catch the sunrise over Windhoek.")},
            {id = 2, kind = "voice", from = sam, text = tr("The ridge trail is open.")},
            {id = 1, kind = "text", outgoing = true, text = tr("I’ll bring coffee for everyone.")},
        }},
        {peer = books, unread = 1, messages = {
            {id = 2, kind = "text", text = tr("This week’s question\n\nWhich book felt completely different the second time you read it?")},
            {id = 1, kind = "text", text = tr("Our next meeting is at the library on Saturday at ten.")},
        }},
        {peer = sam, messages = {
            {id = 2, kind = "text", text = tr("Found the map! I’ll bring it tomorrow.")},
            {id = 1, kind = "text", outgoing = true, text = tr("Do you still have that old trail map?")},
        }},
        {peer = notes, messages = {
            {id = 1, kind = "text", outgoing = true, text = tr("Packing list\n\nWater, hat, binoculars, coffee and a spare mug.")},
        }},
    }
    -- Anchor the sample conversation to the reader's local clock when valid.
    local stamp = now or 1782907200
    local offsets = {120, 900, 3600, 21600, 86400}
    for i, chat in ipairs(chats) do
        chat.date = stamp - offsets[i]
        for j, message in ipairs(chat.messages) do
            message.date = chat.date - (j - 1) * 300
        end
    end

    local function find(peer)
        for i, chat in ipairs(chats) do
            if chat.peer == peer then return chat, i end
        end
        error("Unknown preview chat")
    end

    local instance = {}
    function instance.dialogs()
        return {items = chats}
    end

    function instance.history(peer)
        return {items = find(peer).messages}
    end

    function instance.send(peer, text, reply_to)
        local chat, i = find(peer)
        stamp = stamp + 1
        local message = {id = chat.messages[1].id + 1, outgoing = true,
            kind = "text", text = text, reply_to = reply_to, date = stamp}
        table.insert(chat.messages, 1, message)
        if #chat.messages > 20 then table.remove(chat.messages) end
        chat.unread, chat.date = 0, stamp
        table.remove(chats, i)
        table.insert(chats, 1, chat)
        return message
    end

    return instance
end

return M
