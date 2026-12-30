-- Run from the Studio staging directory. Real LuaGram action encoding and
-- Telegram update decoding, no network, account, card or credential access.
local R, tl, screen = require("reactions"), require("luagram.tl"), require("screen")
local function simple(text) return {_ = "reactionEmoji", emoticon = text} end
local like, heart, star = simple("👍"), simple("❤"), {_ = "reactionPaid"}
local custom = {_ = "reactionCustomEmoji", document_id = tl.long("8142")}
local function row(reaction, count, chosen_order)
    return {_ = "reactionCount", reaction = reaction, count = count, chosen_order = chosen_order}
end
local function reactions(...)
    return {_ = "messageReactions", results = {...}}
end
local function update(kind, reaction, id)
    local p = {user = "peerUser", channel = "peerChannel", chat = "peerChat"}
    local peer = {_ = p[kind], [kind .. "_id"] = tl.long("123")}
    local body = {_ = "updateShort", date = 123, update = {_ = "updateMessageReactions",
        peer = peer, msg_id = id or 456, reactions = reaction}}
    return tl.decode(tl.encode(body))
end
local function message(kind, counts)
    return {id = 456, peer = {id = "123", hash = "789", kind = kind}, reactions = counts}
end
local function fixture(msg, reply, touch)
    local font = {line_height = 28}
    function font:measure(s) return 14 * utf8.len(s) end
    local ctx = {fonts = {small = font, medium = font, large = font}, input = {pointer = touch},
        screen = {width = 480, height = 800}, invalidate = function() end}
    local client, ui = {}, screen.new(ctx)
    local test = {traffic = {}, labels = {}}
    local g = {clear = function() end, line = function() end, polyline = function() end}
    function g:rect(x, y, w, h) assert(x >= 0 and y >= 0 and w > 0 and h > 0 and x+w <= 480 and y+h <= 800) end
    function g:text_box(x, y, w, h, text) self:rect(x,y,w,h) test.labels[text] = true end
    function test.draw()
        test.labels = {}
        ui:draw(g)
        return test.labels
    end
    function client:actions() return require("luagram.actions").new(self) end
    function client:request(q, cb)
        local query = tl.decode(tl.encode(q))
        table.insert(test.traffic, query)
        reply(query, cb, #test.traffic)
    end
    local function run(page, start, done)
        assert(ui:active(page))
        start(done)
    end
    local function back(changed)
        test.changed = changed
        ui:close()
    end
    R.open(ctx, ui, client, run, msg, back)
    function test.key(key) ui:input({type = "key", phase = "up", key = key}) end
    function test.tap(x, y) ui:input({type = "pointer", phase = "up", gesture = "tap", x = x, y = y}) end
    return test
end

assert(not R.available({id=1, peer={}, kind="service"}))
assert(R.available({id=1, peer={}, kind="service", reactions_are_possible=true}))
assert(not R.available({id=1, peer={}, ttl=1}))
assert(not R.available({id=1, peer={}, media={ttl_seconds=5}}))
local a = message("user", reactions(row(like, 5, 0), row(heart, 3), row(star, 1)))
local b = message("user", reactions(row(like, 5, 0), row(heart, 3), row(star, 1)))
assert(not R.changed(a,b) and R.summary(a, 2) == "👍 5✓   ❤ 3   +1")
b.reactions.results[1].chosen_order = nil
assert(R.changed(a,b))
local t = fixture(a, function(q, done)
    assert(q._ == "messages.sendReaction" and q.peer._ == "inputPeerUser" and q.msg_id == 456)
    assert(q.reaction == nil)
    done(update("user", reactions(row(like, 4),row(heart, 3),row(star, 1))))
end)
assert(t.draw()["Remove reaction"])
t.key("ok")
assert(t.changed and R.summary(a) == "👍 4   ❤ 3   ⭐ 1")

-- Policy-filtered broadcast channels still allow reactions. Never send paid.
local channel = message("channel", reactions(row(star, 91), row(heart, 20)))
channel.peer.broadcast = true
t = fixture(channel, function(q, done, n)
    if n == 1 then
        assert(q._ == "channels.getFullChannel" and q.channel.channel_id == tl.long("123"))
        done({full_chat = {available_reactions = {_ = "chatReactionsSome", reactions = {heart, like}}}})
    elseif n == 2 then
        assert(q._ == "messages.sendReaction" and q.peer._ == "inputPeerChannel")
        assert(#q.reaction == 1 and q.reaction[1].emoticon == "👍")
        done(update("user", reactions(row(like, 923))))
    else
        assert(n == 3 and q._ == "messages.getMessagesReactions" and q.id[1] == 456)
        done(update("channel", reactions(row(like, 1, 0))))
    end
end, true)
t.tap(164,118)
assert(#t.traffic == 1 and t.draw()["Reaction unavailable"])
t.tap(316,118)
assert(t.changed and R.summary(channel) == "👍 1✓")

local group = message("chat", reactions(row(heart, 3, 0),row(like, 2, 1),row(custom, 7, 2)))
group.reactions.min = true
t = fixture(group, function(q, done, n)
    if n == 1 then
        assert(q._ == "messages.getMessagesReactions")
        done(update("chat", reactions(row(heart, 3, 0),row(like, 2, 1),row(custom, 7, 2))))
    elseif n == 2 then
        assert(q._ == "messages.getFullChat" and q.chat_id == tl.long("123"))
        done({full_chat = {reactions_limit = 3, available_reactions = {_ = "chatReactionsAll"}}})
    elseif n == 3 then
        assert(q._ == "messages.getCustomEmojiDocuments" and q.document_id[1] == custom.document_id)
        done({{id = custom.document_id, attributes = {{_ = "documentAttributeCustomEmoji", alt = "😍"}}}})
    else
        assert(n == 4 and q._ == "messages.sendReaction" and #q.reaction == 2)
        assert(q.reaction[1].emoticon == "❤" and q.reaction[2].document_id == custom.document_id)
        done(update("chat", reactions(row(like, 1), row(custom, 7, 2), row(heart, 3, 0))))
    end
end)
assert(R.summary(group):find("😍 7✓",1,true) and not t.draw()["1 / 2"])
t.key("right")
t.key("ok")
assert(t.changed and R.summary(group):find("👍 1   😍 7✓",1,true))

local private = message("user", reactions(row(heart, 1, 0)))
t = fixture(private, function(q, done)
    assert(q._ == "messages.sendReaction" and #q.reaction == 1 and q.reaction[1].emoticon == "👍")
    done(nil, "REACTION_INVALID")
end)
assert(t.draw()["1 / 2"])
t.key("right")
t.key("ok")
assert(t.draw()["Reaction unavailable"] and #t.traffic == 1 and R.summary(private) == "❤ 1✓")
t.key("back")
assert(t.changed == false)

local disabled = message("channel")
t = fixture(disabled, function(q,done)
    assert(q._ == "channels.getFullChannel")
    done({full_chat = {available_reactions = {_ = "chatReactionsNone"}}})
end)
assert(t.draw()["Reaction unavailable"])
t.key("ok")
assert(t.changed == false and #t.traffic == 1)
local pending
t = fixture(message("user"), function(q,done)
    assert(q._ == "messages.sendReaction")
    pending = done
end)
t.key("ok")
assert(t.draw()["Sending…"])
t.key("back")
pending(update("user",reactions(row(like,1,0))))
assert(t.changed == false and #t.traffic == 1)
print("Reaction summaries, picker input, restrictions, custom emoji, channel and group updates passed")
-- Restrict metadata fetches to twelve documents at a time even when an
-- entire large picker page is occupied by custom reaction documents.
local rows, total = {}, 0
for i=1,27 do
    rows[i] = row({_ = "reactionCustomEmoji", document_id = tl.long(tostring(i))}, i)
end
local many = message("user", reactions(table.unpack(rows)))
t = fixture(many, function(q,done)
    assert(q._ == "messages.getCustomEmojiDocuments" and #q.document_id <= 12)
    local docs = {}
    for i,id in ipairs(q.document_id) do
        total = total + 1
        docs[i] = {id=id, attributes={{_ = "documentAttributeCustomEmoji", alt="🕊"}}}
    end
    done(docs)
end)
assert(#t.traffic==3 and total==27 and R.summary(many):find("🕊",1,true))
t.key("back")
t = fixture(many, function() error("resolved metadata must not be refetched") end)
assert(#t.traffic==0)
t.key("back")
local unresolved = message("user", reactions(row(custom,5)))
t = fixture(unresolved,function(q,done)
    assert(q._ == "messages.getCustomEmojiDocuments")
    done(nil,"timeout")
end)
t.key("ok")
assert(t.draw()["Reaction unavailable"] and #t.traffic==1)
print("Bounded custom reaction lookups and unavailable glyph guard passed")
