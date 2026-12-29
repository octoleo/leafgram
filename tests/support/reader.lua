-- Drive the packaged UI through device events. Only the device, network and
-- clock are doubles. The separate dialogs suite exercises real TL projection.
local screen, chats = require("screen"), require("chats")
local function noop() end
local function fixture(live, pointer, connected)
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
    chats.open(t, ui, connected or (live and client or nil), function()
        t.closed = true
        ui:close()
    end, function(resume) t.resume = resume end)
    return t
end

return fixture
