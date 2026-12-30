local fixture = dofile("tests/support/reader.lua")
local chats = require("chats")
assert(not package.searchpath("sample", "dist/papergram/?.lua"), "Sample chats were packaged")
assert(not pcall(chats.open, {}, {}, nil), "Inbox opened without a client")

-- A failed Telegram request must leave the reader on the error page.
local failed = fixture(true)
failed:finish("request", nil)
assert(failed:draw():find("Could not load") and not failed.page.rows and not failed.pending)
failed:key("back")
assert(failed.closed)

-- Both readers exercise the same asynchronous dialog, history and send
-- callbacks. No reply is shown until the server returns the new history.
local alice = {kind = "user", title = "Alice", id = "1"}
local group = {kind = "chat", title = "Group A", id = "2"}
local news = {kind = "channel", broadcast = true, title = "News", id = "3"}
local incoming = {id = 42, kind = "text", text = "See you at six?", from = alice}
local outgoing = {id = 43, kind = "text", text = "Yes, thanks!", outgoing = true}
local history = {items = {incoming, {id = 41, kind = "text", text = "Next meeting"}}}

local t = fixture(true)
assert(t.pending.method == "request" and t.pending[1]._ == "messages.getDialogs")
t:finish("request", {items = {{peer = alice}, {peer = group, latest = incoming, unread = 1}, {peer = news}}})
assert(t.page.label == "Papergram" and t.page.rows == 3)
assert(t.page.actions[2].detail == "1" and t.page.actions[2].subtitle == "Alice · See you at six?")
t:tap("Settings")
t.resume()
t:finish("request", {items = {{peer = alice}, {peer = group, latest = incoming, unread = 1}, {peer = news}}})
t:tap("Group A")
assert(t.pending[1] == group)
t:finish("history", history)
local rendered = t:draw()
assert(rendered:find("See you") and rendered:find("Next meeting"))
t:tick()
t:finish("read", true)
t:touch(120, 744)
t:type(outgoing.text)
assert(t:draw():find("See you") and t.draft == outgoing.text)
t:touch(423, 402)
assert(t.pending.method == "send" and t.pending[1] == group and t.pending[2] == outgoing.text)
t:finish("send", true)
t:finish("history", {items = {outgoing, incoming}})
assert(t:draw():find(outgoing.text, 1, true) and not t.pending)
t:touch(100, 230, "swipe_down")
assert(not t:draw():find(outgoing.text, 1, true))
t:touch(100, 230, "swipe_up")
assert(t:draw():find(outgoing.text, 1, true))
t.state.reverseScroll = true
t:key("down")
assert(not t:draw():find(outgoing.text, 1, true))
t:key("up")
t:key("back")
t:finish("request", {items = {{peer = group, latest = outgoing}, {peer = alice}, {peer = news}}})
assert(t.page.actions[1].text == "Group A" and t.page.actions[1].subtitle == "You · " .. outgoing.text)
t:tap("News")
t:finish("history", {items = {{id = 40, kind = "text", text = "Press release"}}})
assert(t:draw():find("Read%-only channel") and t:draw():find("Press release") and not t.pending)
t:key("back")
t:finish("request", {items = {}})
assert(t:draw():find("No chats on this page."))
t:key("back")
assert(t.closed)

-- Classic can compose in one key press and sends only on explicit OK.
t = fixture(false)
t:finish("request", {items = {{peer = alice, read_id = incoming.id}}})
t:key("ok")
t:finish("history", history)
t:draw()
t:key("ok")
assert(t.title == incoming.text)
t.submit(outgoing.text)
assert(t:draw():find("OK to send") and not t.pending)
t:key("ok")
assert(t.pending[1] == alice and t.pending[2] == outgoing.text)
t:finish("send", true)
t:finish("history", {items = {outgoing, incoming}})
assert(t:draw():find(outgoing.text, 1, true))
t:key("back")
t:finish("request", {items = {{peer = alice, latest = outgoing}}})
assert(t.page.actions[1].subtitle == "You · " .. outgoing.text)

-- Network submissions are serialized with read receipts. Tapping a bubble
-- targets a specific reply. Tapping the field alone sends a plain message.
local peer = {kind = "user", title = "Alice", id = "5"}
local dialogs = {items = {{peer = peer, read_id = 4}}}
local batch = {before = 5, items = {
    {id = 8, kind = "text", text = "Last message"},
    {id = 7, kind = "photo", text = "PRIVATE_ERROR", media = {ttl_seconds = 5}},
    {id = 5, kind = "text", text = "Earlier message"},
}}
t = fixture(true)
t:finish("request", dialogs)
t:tap("Alice")
t:finish("history", batch)
assert(t:draw():find("Last message") and not t.pending)
t:tick()
assert(t.pending.method == "read" and t.pending[2] == 8)
t:touch(85, 665)
t:tap("Reply")
assert(t:draw():find("Replying to Alice"))
t:touch(120, 740)
local full = ("界"):rep(85) .. "!"
t:type(full)
t:touch(424, 400)
assert(t.pending.method == "read")
t:finish("read", true)
assert(t.pending.method == "send" and t.pending[2] == full and t.pending[3].reply_to == 8)
t:finish("send", true)
t:finish("history", batch)
t:key("up")
t:key("up")
t:key("up")
assert(t.pending[2].before == 5)
t:finish("history", {items = {{id = 4, kind = "text", text = "First message"}}})
assert(t:draw():find("First message"))
t:key("down")
t:finish("history", batch)
t:draw()
t:touch(150, 752)
t:type("Another")
t:touch(430, 415)
assert(t.pending.method == "send" and not t.pending[3].reply_to)
t:finish("send", nil)
assert(t:draw():find("Unconfirmed") and not t.pending)
t:key("back")
t:key("back")
t:finish("request", dialogs)
assert(t.closed and not t.timer)

t = fixture(false)
t:finish("request", dialogs)
t:key("ok")
t:finish("history", {items = {{id = 12, kind = "text", text = ("語"):rep(400)}}})
t:draw()
t:key("back")
t:tick()
assert(t.pending.method == "request" and not t.overlap)

-- A foreground refresh is silent, redraws actual changes and never replaces
-- the visible page while the user is scrolling, quoting or writing.
t = fixture(true)
t:finish("request", dialogs)
t:tap("Alice")
t:finish("history", batch)
local thread = t.page
local draws = t.draws
assert(thread.refresh() and not thread.refresh())
t:finish("history", batch)
assert(t.draws == draws and not t.pending)
assert(thread.refresh())
t:finish("history", nil)
assert(t.draws == draws and thread.at_latest())
local arrival = {items = {
    {id = 9, kind = "text", text = "New arrival"},
    batch.items[1],
}}
assert(thread.refresh())
t:key("up")
t:finish("history", arrival)
assert(not t:draw():find("New arrival") and not thread.refresh())
t:key("down")
assert(thread.refresh())
t:finish("history", arrival)
assert(t:draw():find("New arrival"))
t:tick()
assert(t.pending.method == "read" and t.pending[2] == 9)
t:finish("read", true)
t:touch(85, 665)
t:tap("Reply")
assert(not thread.refresh())
t:touch(85, 665)
t:tap("Reply")
assert(thread.refresh())
t:touch(120, 740)
t:type("Keep this draft")
t:finish("history", batch)
assert(t.draft == "Keep this draft" and t:draw():find("New arrival") and not thread.refresh())
t.options.on_end(t, t.draft, "enter")
t.options = nil
assert(not thread.refresh() and t:draw():find("Keep this draft"))
t:key("back")
assert(not thread.refresh())
print("Inbox, scroll direction, conversation, Pro and Classic replies and receipts passed")

-- Standby disabled, foreground refresh after a dropped connection. The
-- retry is a fresh read using the same client and is bounded to one try.
local wake = fixture(true)
local function disconnect(method, reason)
    local job = assert(wake.pending)
    assert(job.method == method and not wake.overlap)
    wake.pending = nil
    job[method == "request" and 2 or #job](nil, reason)
end
local rows = {items = {{peer = alice, read_id = incoming.id}}}
wake.state.standbyOptOut = true
wake:finish("request", rows)
wake:tap("Refresh")
disconnect("request", "no_network")
disconnect("request", "timeout")
assert(not wake.pending and wake:draw():find("Could not load"))
wake:tap("Refresh")
wake:finish("request", rows)
wake:tap("Alice")
disconnect("history", "io_error")
wake:finish("history", history)
wake:draw()
wake:touch(319,41)
disconnect("history", "transport_failed")
wake:finish("history", history)
wake:touch(120,744)
wake:type("Only once")
wake:touch(423,402)
disconnect("send", "timeout")
assert(not wake.pending and wake.state.standbyOptOut)
print("Foreground refresh reconnects with standby off and never repeats a send")
