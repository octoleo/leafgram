-- Device and RPC endpoint are
-- local fixtures. The complete application, client and TL codecs run here.
local tl = require("luagram.tl")
local Client = require("luagram.client")
local reader = dofile("tests/support/reader.lua")
local list, add = dofile("tests/support/dialogs.lua")
local channel_id, access_hash = tl.long("5704290038"), tl.long("-8142893054930716258")
local transport = {calls = {}}

function transport:call(payload, callback)
    if self.pending then self.overlap = true end
    local query = tl.decode(payload)
    if query._ == "invokeWithLayer" then query = query.query.query end
    self.pending = {query = query, done = callback}
    self.calls[#self.calls + 1] = query._
end

function transport:expect(method)
    assert(not self.overlap, "overlapping Telegram requests")
    local q = assert(self.pending, "expected " .. method .. " but nothing was sent").query
    assert(q._ == method, ("expected %s, sent %s"):format(method, q._))
    local input = q.peer or q.channel
    if input then
        assert(input._ == (q.channel and "inputChannel" or "inputPeerChannel"))
        assert(input.channel_id == channel_id and input.access_hash == access_hash,
            "channel ID or signed 64-bit hash lost on " .. method)
    end
    return q
end

function transport:finish(method, response)
    local q = self:expect(method)
    local done = self.pending.done
    self.pending = nil
    done(tl.encode(response, q))
end

local session = {api_id = 1, dc = 2, auth_key = ("k"):rep(256)}
local client = Client.new({random = function(n) return ("r"):rep(n) end}, session, {transport = transport})
local pro = reader(true, client)
local like = {_ = "reactionEmoji", emoticon = "👍"}
local function counts(n, mine)
    return {_ = "messageReactions", results = {{_ = "reactionCount", count = n,
        reaction = like, chosen_order = mine and 0 or nil}}}
end
local dialogs = list()
local post = add(dialogs, "5704290038", 101, false, true)
dialogs.chats[1].access_hash = access_hash
post.post, post.reactions = true, counts(7)
local history = {_ = "messages.channelMessages", pts = 11, count = 1, messages = {post},
    chats = {{_ = "channel", id = channel_id, title = "News", broadcast = true,
        min = true, date = 1, photo = {_ = "chatPhotoEmpty"}}}, users = {}, topics = {}}
local full = {_ = "messages.chatFull", users = {}, chats = dialogs.chats,
    full_chat = {_ = "channelFull", id = channel_id, about = "Channel",
        read_inbox_max_id = 8, read_outbox_max_id = 0, unread_count = 1, pts = 11,
        chat_photo = {_ = "photoEmpty", id = tl.long("0")}, bot_info = {},
        notify_settings = {_ = "peerNotifySettings"},
        available_reactions = {_ = "chatReactionsSome", reactions = {like}}}}

transport:finish("messages.getDialogs", dialogs)
assert(pro.page.actions[1].text == "News" and pro.page.actions[1].subtitle == "Channel text")
assert(not transport.pending)
pro:tap("News")
local function history_response()
    assert(transport:expect("messages.getHistory").offset_id == 0)
    transport:finish("messages.getHistory", history)
end
history_response()
transport:expect("messages.getSponsoredMessages")
assert(not pro.timer, "post acknowledged before paint")
local function view(count, mine)
    -- The emoji renderer may emit separate glyph and count draws.
    local drawn = pro:draw():gsub("\n","")
    assert(drawn:find("Read-only channel", 1, true) and drawn:find("Channel text", 1, true), drawn)
    assert(drawn:find("👍 " .. count, 1, true), drawn)
    assert((drawn:find("✓", 1, true) ~= nil) == (mine or false), drawn)
end
view(7)
pro:tick()
-- Read acknowledgement waits for the sponsor request without blocking paint.
transport:finish("messages.getSponsoredMessages", {_ = "messages.sponsoredMessagesEmpty"})
assert(transport:expect("channels.readHistory").max_id == post.id)
transport:finish("channels.readHistory", true)
assert(not transport.pending)

-- Touch the visible counter, react, then remove the same choice through
-- the directional-key action menu. A minimized entity in the history must
-- inherit the full access hash from the earlier dialog.
local function pick(mine)
    transport:finish("channels.getFullChannel", full)
    assert(pro:draw():find("Reactions", 1, true))
    if mine then pro:touch(240,116) else pro:key("ok") end
    local sent = transport:expect("messages.sendReaction")
    assert(sent.msg_id == post.id)
    if mine then assert(#sent.reaction == 1 and sent.reaction[1].emoticon == "👍")
    else assert(sent.reaction == nil) end
    local n = mine and 8 or 7
    post.reactions = counts(n,mine)
    transport:finish("messages.sendReaction", {_ = "updates", seq = 1, date = 102,
        users = {}, chats = {}, updates = {{_ = "updateMessageReactions", peer = post.peer_id,
            msg_id = post.id, reactions = post.reactions}}})
    view(n,mine)
    assert(not transport.pending and not pro.timer)
end
pro:touch(100,678)
pick(true)
pro:key("right")
assert(pro.page.actions[1].text == "Reactions")
pro:key("ok")
pick(false)

-- A changed counter alone should trigger paint on both manual and periodic
-- refreshes, including one subsequent poll with no change at all.
post.reactions = counts(15)
pro:touch(318,48)
history_response()
view(15)
post.reactions = counts(21)
assert(pro.page.refresh())
history_response()
view(21)
local draws = pro.draws
assert(pro.page.refresh())
history_response()
assert(not transport.pending and not pro.timer and not transport.overlap and pro.draws == draws)
print("Channel history, sponsor queue, read, add/remove reactions and refresh passed (" ..
    #transport.calls .. " independent TL requests)")
