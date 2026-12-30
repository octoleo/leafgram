-- The picker hands off a resolved user who has no existing dialog.
-- Drive the real inbox, thread, editors and LuaGram with an offline transport.
local tl = require("luagram.tl")
local Client = require("luagram.client")
local list, add = dofile("tests/support/dialogs.lua")
local peer = {kind = "user", title = "Ada", id = "4200000001", hash = "-1112345678912"}
local reader = dofile("tests/support/reader.lua")

local function check(pointer)
    local transport = {}
    function transport:call(data, done)
        assert(not self.done, "overlapping requests")
        local query = tl.decode(data)
        if query._ == "invokeWithLayer" then query = query.query.query end
        self.query, self.done = query, done
    end
    local function answer(method, result)
        local query, done = assert(transport.query, method), transport.done
        assert(query._ == method, query._)
        if method ~= "messages.getDialogs" and method ~= "contacts.getContacts" then
            assert(query.peer._ == "inputPeerUser" and query.peer.user_id == tl.long(peer.id))
            assert(query.peer.access_hash == tl.long(peer.hash))
        end
        transport.query, transport.done = nil, nil
        done(tl.encode(result, query))
    end

    local io = {random = function(n) return ("r"):rep(n) end}
    local session = {dc = 2, api_id = 1, auth_key = ("k"):rep(256)}
    local t = reader(pointer, Client.new(io, session, {transport = transport}))
    local dialogs = list()
    if not pointer then add(dialogs, 1, 101) end
    answer("messages.getDialogs", dialogs)
    t:draw()
    if pointer then t:tap("New chat") else t:key("down"); t:key("ok") end
    local id = tl.long(peer.id)
    answer("contacts.getContacts", {
        _ = "contacts.contacts", saved_count = 1,
        contacts = {{_ = "contact", user_id = id, mutual = false}},
        users = {{_ = "user", id = id, first_name = peer.title, access_hash = tl.long(peer.hash)}},
    })
    assert(t:draw():find("Ada") and not transport.query)
    if pointer then t:tap("Ada") else t:key("ok") end
    local history = {_ = "messages.messages", messages = {}, topics = {}, users = {}, chats = {}}
    assert(transport.query.offset_id == 0)
    answer("messages.getHistory", history)
    assert(t:draw():find("No messages yet") and not transport.query and not t.timer)

    -- Neither typing nor accepting the Classic editor should send anything.
    if pointer then
        t:touch(95, 740)
        t:type("Hello Ada")
        assert(not transport.query)
        t:touch(430, 400)
    else
        t:key("ok")
        assert(t.title == peer.title)
        t.submit("Hello Ada")
        assert(t:draw():find("Hello Ada") and not transport.query)
        t:key("ok")
    end
    local sent = assert(transport.query)
    assert(sent.message == "Hello Ada" and not sent.reply_to)
    answer("messages.sendMessage", {
        _ = "updateShortSentMessage", out = true, id = 10, date = 301, pts = 12, pts_count = 1,
    })
    history.messages[1] = {_ = "message", out = true, id = 10, date = 301,
        peer_id = {_ = "peerUser", user_id = tl.long(peer.id)}, message = sent.message}
    answer("messages.getHistory", history)
    assert(t:draw():find("Hello Ada") and not transport.query and not t.timer)
end

check(true)
check(false)
print("First message to a new contact on touch and Classic passed")
