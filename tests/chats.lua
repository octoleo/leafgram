-- Exercise real screen selection, rendering and deferred read receipts. Only
-- the device services and live Telegram client are stand-ins.
local screen, chats = require("screen"), require("chats")
local function noop() end
local canvas = {clear = noop, line = noop, rect = noop}
function canvas:text_box(_, _, _, _, text)
    assert(utf8.len(text) and #text <= 8192 and not text:find("PRIVATE_ERROR"))
end

local function fixture(live)
    local t = {input = {}, fonts = {medium = {}}, invalidate = noop}
    function t.fonts.medium:measure(text) return utf8.len(text) * 12 end
    function t.fonts.medium:layout(text, width, height, options)
        assert(width == 432 and height <= 281 and options.line_gap == 6)
        if t.bad_layout then return nil, "invalid_argument" end
        local stop = utf8.offset(text, 65) or (#text + 1)
        return 1, 30, stop - 1
    end
    function t:after(ms, callback)
        assert(ms == 1 and not self.timer)
        self.timer = callback
        return {}
    end
    function t:tick()
        local fn = assert(self.timer)
        self.timer = nil
        fn()
    end
    function t.input:text(options, done)
        assert(utf8.len(options.title) and #options.title <= 64 and options.max_bytes == 256)
        t.submit = function(text) done(t, text) end
    end

    local ui = screen.new(t)
    local show = ui.show
    function ui:show(page)
        t.page = page
        return show(self, page)
    end
    function t:draw() ui:draw(canvas) end
    function t:back() assert(ui:input({type = "key", phase = "up", key = "back"})) end
    function t:find(text)
        for i, action in ipairs(self.page.actions) do if action.text == text then return i end end
    end
    function t:tap(item)
        local i = type(item) == "number" and item or assert(self:find(item), item)
        assert(ui:input({type = "pointer", phase = "up", gesture = "tap",
            x = 50, y = self.page.top + (i - 1) * 76 + 10}))
    end
    local client = {}
    for _, name in ipairs({"dialogs", "history", "read", "send"}) do
        client[name] = function(_, ...)
            if t.pending then t.overlap = true end
            t.pending = {method = name, ...}
        end
    end
    function t:finish(method, value)
        local job = assert(self.pending)
        assert(job.method == method and not self.overlap)
        self.pending = nil
        job[#job](value, "PRIVATE_ERROR")
    end
    chats.open(t, ui, live and client or nil, function() ui:close() end)
    return t
end

local t = fixture(false)
t:tap("Anna")
t:tap(1)
t:draw()
assert(not t.timer)
t:tap("Reply")
t.submit("Hello")
t:tap("Preview reply")
assert(t.page.body == "Nothing was sent." and not t.pending)

-- Oversized pinned lists use local pages before the server's next cursor.
local peer = {kind = "user", id = "5", title = ("界"):rep(40)}
local chat = {peer = peer, read_id = 4}
local cursor = {id = 3, date = 8, peer = peer}
local dialogs = {items = {chat}, next_page = cursor}
for i = 2, 7 do dialogs.items[i] = {peer = {title = "Chat " .. i}} end
t = fixture(true)
assert(t.pending[1].limit == 5)
t:finish("dialogs", dialogs)
assert(#t.page.actions == 8)
t:tap("More chats")
assert(t:find("Chat 6") and t:find("Chat 7") and not t.pending)
t:tap("More chats")
assert(t.pending[1].cursor == cursor)
t:finish("dialogs", {items = {chat}, next_page = {id = 3, date = 8, peer = peer}})
assert(not t:find("More chats"))
t:tap(1)
local history = {items = {
    {kind = "text", id = 8, text = ("z"):rep(90)},
    {kind = "text", id = 7, text = "Outgoing", outgoing = true},
    {kind = "photo", id = 6, text = "PRIVATE_ERROR", media = {ttl_seconds = 10}},
    {kind = "text", id = 5, text = "Read me"},
    {kind = "text", id = 4, text = "Already read"},
}}
t:finish("history", history)
t:draw()
assert(not t.pending and not t.timer)
for _, i in ipairs({2, 3, 5}) do
    t:tap(i)
    t:draw()
    assert(not t.pending and not t.timer)
    t:back()
end

-- Never mark a preview, partial message or abandoned frame as read.
t:tap(1)
t:draw()
assert(t.page.wrap == "char" and not t.timer)
t:tap("Next page")
t:draw()
t:back()
t:tick()
assert(not t.pending)
t:tap(4)
t:draw()
t:draw()
assert(not t.pending)
t:tick()
assert(t.pending[1] == peer and t.pending[2] == 5)
t:finish("read", nil)
assert(t.page.hint == "Read status unconfirmed")
t:draw()
assert(not t.timer)
t:back()
t:tap(4)
t:draw()
t:tick()

-- A send confirmed during a pending receipt waits. Every byte, including a
-- multibyte boundary and line breaks, must be visible before Send is offered.
local reply = ("a"):rep(63) .. "界\n" .. ("b"):rep(189)
assert(#reply == 256)
t:tap("Reply")
t.submit(reply)
local seen = ""
while t:find("Next page") do
    assert(not t:find("Send reply") and t.page.wrap == "char")
    seen = seen .. t.page.body
    t:tap("Next page")
end
assert(seen .. t.page.body == reply)
t:tap("Send reply")
assert(t.pending.method == "read")
t:finish("read", true)
assert(chat.read_id == 5 and t.pending[1] == peer and t.pending[2] == reply and t.pending[3].reply_to == 5)
t:finish("send", nil)
t:draw()
assert(t.page.title == "Delivery unconfirmed" and not t.pending)
t:back()
t:draw()
assert(not t.timer)
t:tap("Reply")
t.bad_layout = true
t.submit("Cannot display this")
assert(not t:find("Send reply") and not t.pending)
t.bad_layout = false
t:back()
t:tap("Reply")
t.submit("Cancel this draft")
t:tap("Cancel")
assert(not t.pending)
t:tap("Reply")
t.submit("Ready")
t:tap("Send reply")
t:finish("send", true)
assert(t.pending[1] == peer)
t:finish("history", history)
assert(t:find("All chats") and not t.pending)

-- Locking while a request is in flight discards any waiting navigation.
t = fixture(true)
t:finish("dialogs", dialogs)
t:tap(1)
t:back()
t:back()
t:finish("history", history)
assert(not t.pending and not t.timer)
print("Offline chats, paging, read receipts and reply confirmation passed")
