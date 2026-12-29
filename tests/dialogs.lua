-- Exercise actual LuaGram requests and responses over an in-memory transport.
local tl = require("luagram.tl")
local Client = require("luagram.client")
local transport, responses, queries = {}, {}, {}
function transport:call(data, done)
    local q = tl.decode(data)
    if q._ == "invokeWithLayer" then q = q.query.query end
    assert(q._ == "messages.getDialogs" and q.limit == 5 and q.hash == ("\0"):rep(8))
    queries[#queries + 1] = q
    local raw = assert(table.remove(responses, 1), "unexpected extra RPC")
    if type(raw) == "string" then return done(nil, raw, 400) end
    done(tl.encode(raw, q))
end
local client = Client.new({}, {dc = 2, api_id = 1, auth_key = ("k"):rep(256)}, {transport = transport})
local fetch = require("dialogs").new(client)
local function get(cursor, ...)
    responses = {...}
    local result, failure, called
    fetch(cursor, function(page, err)
        assert(not called)
        result, failure, called = page, err, true
    end)
    assert(called and #responses == 0)
    return result, failure
end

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

-- Equal IDs in different peers and different kinds must not share text.
local raw = list()
local top = add(raw, 1, 100)
add(raw, 1, 100, nil, true)
add(raw, 2, 96).ttl_period = 8
add(raw, 3, 95).noforwards = true
add(raw, 4, 94).media = { _ = "messageMediaPhoto", ttl_seconds = 10 }
add(raw, 5, 93)
raw.dialogs[#raw.dialogs].ttl_period = 60
local long = add(raw, 6, 92)
long.message, long.out = ("猫"):rep(80), true
table.insert(raw.messages, { _ = "message", peer_id = top.peer_id, date = 90, id = 8, message = "Older" })
local first = assert(get(nil, raw))
assert(first.items[1].latest.text == "Message 1" and first.items[1].latest.from.title == "Person 1")
for i = 2, 5 do assert(not first.items[i].latest) end
local last = assert(get(first.next_page))
assert(not last.items[1].latest and not last.next_page and #queries == 1)
local preview = last.items[2].latest
assert(preview.outgoing and utf8.len(preview.text) and #preview.text <= 160)

-- Merge a pin-only slice with the ordinary stream. The continuation must
-- reference the server's last ordinary entry, even if still outside the UI.
local pins, ordinary, older = list(true), list(true), list()
add(pins, 1, 31, true)
add(pins, 2, 79, true)
add(pins, 3, 98, true)
for i = 1, 5 do add(ordinary, i + 3, 110 - i * 10) end
add(older, 3, 98) -- a pin returned again without its flag
for i = 1, 4 do add(older, i + 8, 60 - i * 10) end
first = assert(get(nil, pins, ordinary))
assert(not queries[2].exclude_pinned and queries[3].exclude_pinned and queries[3].offset_id == 0)
local retry = first.next_page
assert(select(2, get(retry, "FLOOD_WAIT_15")) == "FLOOD_WAIT_15")
local second = assert(get(retry, older))
assert(queries[5].offset_peer.user_id == tl.long("8") and queries[5].offset_date == 60)
last = assert(get(second.next_page))
assert(not last.next_page and #queries == 5)
local dates = {}
for _, page in ipairs({first, second, last}) do
    assert(#page.items <= 5)
    for _, row in ipairs(page.items) do dates[#dates + 1] = row.date end
end
assert(table.concat(dates, ",") == "100,98,90,80,79,70,60,50,40,31,30,20")
local partial = list(true)
add(partial, 1, 1, true)
add(partial, 2, 99)
first = assert(get(nil, partial))
assert(#first.items == 1 and first.items[1].date == 99)
assert(select(2, get(first.next_page, partial)) == "repeated_dialog_cursor")
assert(get(first.next_page, list()).items[1].date == 1)
print("Dialog summaries, privacy, pinned ordering and cursor retries passed")
