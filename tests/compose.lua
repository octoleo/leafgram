local compose = require("compose")

local function reader(touch)
    local t = { input = { pointer = touch }, dialog = {}, changes = 0, ends = 0 }
    function t.dialog:toast(text) t.toast = text end

    function t.input:edit(options)
        assert(touch and options.enter == "done" and options.multiline)
        assert(not options.rect and options.max_chars == 256)
        if t.busy then return nil, "busy" end
        t.options, t.text = options, options.text
        return {
            set_text = function(_, text) t.text = text; return true end,
            close = function() t.closed = true; return t.text end,
        }
    end

    function t.input:text(options, done)
        assert(not touch and options.max_bytes == 256)
        assert(utf8.len(options.title) and #options.title <= 64)
        if t.busy then return nil, "busy" end
        t.options, t.submit = options, function(text) done(t, text) end
    end

    function t:start(draft, title)
        return compose.start(self, draft, function(text, reason)
            self.changes = self.changes + 1
            self.draft, self.warning = text, reason
        end, function(text, reason)
            self.ends = self.ends + 1
            self.final, self.error = text, reason
        end, title)
    end
    return t
end

local full = ("🌱"):rep(64)
for _, touch in ipairs({false, true}) do
    local t = reader(touch)
    assert(select(2, t:start(full .. "!")) == "limit_exceeded")
    assert(select(2, t:start("\xff")) == "invalid_argument" and not t.options)
    t.busy = true
    assert(select(2, t:start("")) == "busy" and t.ends == 0)
end

-- Classic shows the native picker. A title can carry a short UTF-8 excerpt.
local classic = reader(false)
assert(classic:start("Draft", ("語"):rep(40)))
assert(classic.options.title:sub(-3) == "…" and classic.options.text == "Draft")
classic.submit(full)
assert(classic.draft == full and classic.final == full and classic.ends == 1)
local cancelled = reader(false)
assert(cancelled:start("Kept", "Reply to Anna"))
assert(cancelled.options.title == "Reply to Anna")
cancelled.submit(nil)
assert(cancelled.ends == 1 and not cancelled.final and cancelled.changes == 0)
local cleared = reader(false)
assert(cleared:start("Delete me"))
cleared.submit("")
assert(cleared.final == "" and cleared.draft == "")
local interrupted = reader(false)
local modal = assert(interrupted:start("Leave"))
assert(not modal:close())
interrupted.submit("Late")
assert(interrupted.ends == 0 and interrupted.changes == 0)

-- Pro leaves rendering to the app and can deliver unsent edits with Done.
local pro = reader(true)
local editor = assert(pro:start("Hello"))
pro.options.on_change(pro, "Hello\nagain")
assert(pro.draft == "Hello\nagain" and pro.ends == 0)
pro.options.on_end(pro, "Hello\nagain!", "enter")
assert(pro.final == "Hello\nagain!" and pro.ends == 1 and not editor:close())
local back = reader(true)
assert(back:start("Keep"))
back.options.on_change(back, "Discard")
back.options.on_end(back, "Discard", "back")
assert(back.ends == 1 and not back.final and not back.error)

-- A multibyte edit can fit max_chars but exceed the byte budget.
local over = reader(true)
assert(over:start(full))
over.text = full .. "!"
over.options.on_change(over, over.text)
assert(over.text == full and over.draft == full and over.warning == "limit_exceeded")
assert(over.toast and over.ends == 0)
over.options.on_end(over, full .. "!", "enter")
assert(not over.final and over.error == "limit_exceeded")

-- A direct button tap must see the latest native text, never a stale draft.
local tap = reader(true)
editor = assert(tap:start("first"))
tap.text = "latest"
assert(editor:close() == "latest" and tap.closed and tap.ends == 0)
tap.options.on_end(tap, "late", "enter")
assert(not editor:close() and tap.ends == 0)
local rejected = reader(true)
editor = assert(rejected:start(""))
rejected.text = full .. "!"
assert(select(2, editor:close()) == "limit_exceeded" and not rejected.final)
print("Classic and Pro draft editing, cancellation and UTF-8 byte limits passed")
