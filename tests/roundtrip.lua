-- Exercise the UI and unmodified LuaGram together. Only the device and the
-- remote end of the transport are simulated. No account or network is used.
local tl = require("luagram.tl")
local Client = require("luagram.client")
local reader = dofile("tests/support/reader.lua")
local list, add = dofile("tests/support/dialogs.lua")
local transport = {}

function transport:call(data, done)
    assert(not self.done, "overlapping requests")
    local query = tl.decode(data)
    if query._ == "invokeWithLayer" then query = query.query.query end
    self.query, self.done = query, done
end

function transport:finish(method, result)
    local query, done = self.query, self.done
    self.query, self.done = nil, nil
    assert(query._ == method, query._)
    done(tl.encode(result, query))
end

local io = {random = function(n) return ("r"):rep(n) end}
local session = {dc = 2, api_id = 1, auth_key = ("k"):rep(256)}
local client = Client.new(io, session, {transport = transport})
local pro = reader(true, client)

-- Open the older chat. Its preview must never count as reading the message.
local dialogs = list()
local latest = add(dialogs, 1, 101)
add(dialogs, 2, 200)
transport:finish("messages.getDialogs", dialogs)
assert(pro.page.actions[1].text == "Person 2" and not transport.done)
pro:tap("Person 1")
local history = { _ = "messages.messages", messages = {latest}, topics = {}, users = dialogs.users, chats = {} }
transport:finish("messages.getHistory", history)
assert(not transport.done and pro:draw():find("Message 1"))
pro:tick()
assert(transport.query.max_id == 9)
transport:finish("messages.readHistory", { _ = "messages.affectedMessages", pts = 11, pts_count = 1 })

-- Select the message, type and send from the docked keyboard.
pro:touch(95, 670)
pro:tap("Reply")
pro:touch(95, 740)
pro:type("Got it!")
assert(not transport.done)
pro:touch(430, 400)
local query = transport.query
assert(query.message == "Got it!" and query.reply_to.reply_to_msg_id == 9)
assert(query.peer.user_id == latest.peer_id.user_id)
transport:finish("messages.sendMessage", {
    _ = "updateShortSentMessage", out = true, id = 10, date = 301, pts = 12, pts_count = 1,
})

-- The confirmed reply appears at the bottom and moves this chat to the top.
local sent = { _ = "message", out = true, id = 10, peer_id = latest.peer_id, date = 301, message = "Got it!" }
table.insert(history.messages, 1, sent)
transport:finish("messages.getHistory", history)
assert(pro:draw():find("Got it!"))
pro:key("back")
dialogs.dialogs[1].top_message = 10
dialogs.messages[1] = sent
transport:finish("messages.getDialogs", dialogs)
local first = pro.page.actions[1]
assert(first.text == "Person 1" and first.subtitle == "You · Got it!" and not transport.done)
print("Pro reply through LuaGram and refreshed inbox order passed")
