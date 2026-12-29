-- Drive the packaged UI through device events. Only the device, network and
-- clock are doubles. The separate dialogs suite exercises real TL projection.
local screen, chats = require("screen"), require("chats")
local function noop() end
local function fixture(live, pointer)
    local font = {line_height = 24}
    function font:measure(text) return utf8.len(text) * 12 end
    function font:layout(text, w, h, opts)
        local columns = w // 12
        local rows = math.min((utf8.len(text) + columns - 1) // columns, (h + opts.line_gap) // 28)
        return rows, rows * 28 - 4, (utf8.offset(text, columns * rows + 1) or #text + 1) - 1
    end
    local t = {state = {}, input = {pointer = pointer, keyboard_h = pointer and 340 or 0},
        fonts = {small = font, medium = font, large = font}, clock = {}, invalidate = noop}
    function t.clock:now() return {epoch_sec = 1700000000, offset_minutes = 120} end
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
        assert(not pointer and utf8.len(options.title) and #options.title <= 64 and options.max_bytes == 256)
        t.title = options.title
        t.submit = function(text) done(t, text) end
    end
    function t.input:edit(options)
        assert(pointer)
        local r = assert(options.rect)
        assert(r.x >= 16 and r.x + r.w <= 366 and r.y >= 375 and r.y + r.h <= 443)
        t.options, t.draft = options, options.text
        return {
            set_text = function(_, text) t.draft = text end,
            close = function() t.options = nil return t.draft end,
        }
    end
    function t:type(text)
        self.draft = text
        self.options.on_change(self, text)
    end

    local canvas = {clear = noop, line = noop, rect = noop, circle = noop, polyline = noop}
    function canvas:text_box(x, y, w, h, text)
        assert(x >= 0 and x + w <= 480 and y >= 0 and y + h <= (t.options and 460 or 800))
        assert(utf8.len(text) and #text <= 8192 and not text:find("PRIVATE_ERROR"))
        t.drawn[#t.drawn + 1] = text
    end
    local ui = screen.new(t)
    local show = ui.show
    function ui:show(page)
        t.page = page
        return show(self, page)
    end
    function t:draw()
        self.drawn = {}
        ui:draw(canvas)
        return table.concat(self.drawn, "\n")
    end
    function t:key(key) assert(ui:input({type = "key", phase = "up", key = key})) end
    function t:touch(x, y, gesture)
        assert(ui:input({type = "pointer", phase = "up", gesture = gesture or "tap", x = x, y = y}))
    end
    function t:tap(name)
        for i, action in ipairs(self.page.actions) do
            if action.text == name then
                local r = self.page.targets[i]
                return self:touch(r.x + r.w // 2, r.y + r.h // 2)
            end
        end
        error("Missing action " .. name)
    end
    local client = {}
    for _, name in ipairs({"request", "history", "read", "send"}) do
        client[name] = function(_, ...)
            if t.pending then t.overlap = true end
            t.pending = {method = name, ...}
        end
    end
    function t:finish(method, value)
        local job = assert(self.pending)
        assert(job.method == method and not self.overlap)
        self.pending = nil
        job[method == "request" and 2 or #job](value, "PRIVATE_ERROR")
    end
    chats.open(t, ui, live and client or nil, function()
        t.closed = true
        ui:close()
    end, function(resume) t.resume = resume end)
    return t
end

local t = fixture(false, true)
assert(t.page.label == "Preview" and t.page.rows == 5)
assert(t.page.actions[1].detail == "1" and t.page.actions[1].subtitle:find("saved your place"))
t:tap("Settings")
t.resume()
t:tap("Weekend walks")
local rendered = t:draw()
assert(rendered:find("trailhead") and rendered:find("coffee"))
t:tick()
t:touch(120, 744)
t:type("See you there!")
rendered = t:draw()
assert(rendered:find("trailhead") and t.draft == "See you there!")
t:touch(423, 402)
assert(t:draw():find("See you there!") and not t.pending)
t:touch(100, 230, "swipe_down")
assert(not t:draw():find("See you there!"))
t:touch(100, 230, "swipe_up")
assert(t:draw():find("See you there!"))
t.state.reverseScroll = true
t:key("down")
assert(not t:draw():find("See you there!"))
t:key("up")
t:key("back")
assert(t.page.actions[1].text == "Weekend walks" and t.page.actions[1].subtitle == "You · See you there!")
t:tap("The reading room")
assert(t:draw():find("Read%-only channel"))
t:touch(130, 740)
assert(not t.options)
t:key("back")
t:tap("Exit preview")
assert(t.closed)

-- Classic can compose in one key press and sends only on explicit OK.
t = fixture(false, false)
t:key("ok")
t:draw()
t:key("ok")
assert(t.title:find("saved your place"))
t.submit("I found it")
assert(t:draw():find("OK to send"))
t:key("ok")
assert(t:draw():find("I found it"))
t:key("back")
assert(t.page.actions[1].subtitle == "You · I found it")
local demo = require("sample").new(1700000000)
local second = demo.dialogs().items[2].peer
local sent = demo.send(second, "Hello", 2)
assert(demo.dialogs().items[1].peer == second and sent.reply_to == 2)
for i = 1, 25 do demo.send(second, tostring(i)) end
assert(#demo.history(second).items == 20 and demo.history(second).items[1].text == "25")

-- Network submissions are serialized with read receipts. Tapping a bubble
-- targets a specific reply. Tapping the field alone sends a plain message.
local peer = {kind = "user", title = "Alice", id = "5"}
local dialogs = {items = {{peer = peer, read_id = 4}}}
local batch = {before = 5, items = {
    {id = 8, kind = "text", text = "Last message"},
    {id = 7, kind = "photo", text = "PRIVATE_ERROR", media = {ttl_seconds = 5}},
    {id = 5, kind = "text", text = "Earlier message"},
}}
t = fixture(true, true)
t:finish("request", dialogs)
t:tap("Alice")
t:finish("history", batch)
assert(t:draw():find("Last message") and not t.pending)
t:tick()
assert(t.pending.method == "read" and t.pending[2] == 8)
t:touch(85, 665)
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

t = fixture(true, false)
t:finish("request", dialogs)
t:key("ok")
t:finish("history", {items = {{id = 12, kind = "text", text = ("語"):rep(400)}}})
t:draw()
t:key("back")
t:tick()
assert(t.pending.method == "request" and not t.overlap)
print("Inbox, scroll direction, conversation, Pro and Classic replies and receipts passed")
