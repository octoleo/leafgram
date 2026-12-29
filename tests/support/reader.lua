-- Drive the packaged UI through device events. Only the device, network and
-- clock are doubles. The separate dialogs suite exercises real TL projection.
local screen, chats = require("screen"), require("chats")
local function noop() end
local function fixture(live, pointer, connected, profile)
    local font = {line_height = 24}
    function font:measure(text) return utf8.len(text) * 12 end
    function font:layout(text, w, h, opts)
        local columns = w // 12
        local rows = math.min((utf8.len(text) + columns - 1) // columns, (h + opts.line_gap) // 28)
        return rows, rows * 28 - 4, (utf8.offset(text, columns * rows + 1) or #text + 1) - 1
    end
    profile = profile or {width = 480, height = 800, keyboard = pointer and 340 or 0}
    local t = {state = {}, screen = profile, input = {pointer = pointer, keyboard_h = profile.keyboard},
        fonts = {small = font, medium = font, large = font}, clock = {}, package = {}, device = {}, draws = 0}
    function t:invalidate() self.draws = self.draws + 1 end
    function t.package:image() return {width = 184, height = 184} end
    function t.device:display() return {dark = false} end

    -- Check the actual drawing coordinates independently of app/layout.lua.
    local function bounds(x, y, w, h)
        local edge = profile.occlusion or {}
        local bottom = profile.height - math.max(edge.bottom or 0, t.options and profile.keyboard or 0)
        assert(w > 0 and h > 0 and x >= (edge.left or 0) and x + w <= profile.width - (edge.right or 0)
            and y >= (edge.top or 0) and y + h <= bottom, ("out of bounds: %d %d %d %d"):format(x, y, w, h))
    end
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
        assert(utf8.len(options.title) and #options.title <= 64 and options.max_bytes == 256)
        t.title = options.title
        t.submit = function(text) done(t, text) end
    end
    function t.input:edit(options)
        assert(pointer)
        local r = assert(options.rect)
        t.options, t.draft = options, options.text
        bounds(r.x, r.y, r.w, r.h)
        assert(r.w > 150 and r.h >= font.line_height)
        return {
            set_text = function(_, text) t.draft = text end,
            close = function() t.options = nil return t.draft end,
        }
    end
    function t:type(text)
        self.draft = text
        self.options.on_change(self, text)
    end

    local canvas = {clear = noop}
    function canvas:rect(x, y, w, h) bounds(x, y, w, h) end
    function canvas:circle(x, y, r) bounds(x - r, y - r, r * 2 + 1, r * 2 + 1) end
    function canvas:line(x, y, xx, yy)
        bounds(x, y, 1, 1)
        bounds(xx, yy, 1, 1)
    end
    function canvas:polyline(points)
        for i = 1, #points, 2 do bounds(points[i], points[i + 1], 1, 1) end
    end
    function canvas:image(image, x, y)
        bounds(x, y, image.width, image.height)
        t.image_x = x
    end
    function canvas:text_box(x, y, w, h, text)
        bounds(x, y, w, h)
        assert(utf8.len(text) and #text <= 8192 and not text:find("PRIVATE_ERROR"))
        t.drawn[#t.drawn + 1] = text
    end
    local ui = screen.new(t)
    t.ui = ui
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
