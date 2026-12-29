-- Smoke-test the packaged entry point, both input paths and direct probe.
require("index")
local function noop() end
local ctx = {input = {}, clock = {}, device = {}, state = {}, storage = {}, fonts = {},
    net = {}, package = {}, random = {}, invalidate = noop}
function ctx.storage:exists() return false end
function ctx.package:image(key) assert(key == "leaf") return {width = 184} end
function ctx.clock:now() return {valid = true, epoch_sec = 1700000000} end
function ctx.random:bytes(n) return ("r"):rep(n) end
function ctx.net:request(req, callback)
    assert(req.method == "POST" and req.url == "https://venus.web.telegram.org/apiw1")
    assert(#req.body == 40 and string.unpack("<I4", req.body, 21) == 0xbe7e8ef1)
    local nonce = req.body:sub(25)
    local reply = ("\0"):rep(16) .. string.pack("<I4I4", 36, 0x05162463) .. nonce .. nonce
    self.finish = function(valid)
        callback(ctx, {ok = true, status = 200, body = valid and reply or reply:gsub("r", "x")})
    end
    return {cancel = function() self.cancelled = true end}
end
local g = {clear = noop, line = noop, rect = noop, image = noop, polyline = noop, circle = noop}
local drawn
function g:text(_, _, value) drawn[value] = true end
function g:text_box(x, y, w, h, value)
    assert(x >= 0 and y >= 0 and x + w <= 480 and y + h <= 800)
    drawn[value] = true
end
local function see(value)
    drawn = {}
    on_draw(ctx, g)
    assert(drawn[value], value)
end
local function press(key)
    assert(on_input(ctx, {type = "key", key = key, phase = "down"}))
    assert(on_input(ctx, {type = "key", key = key, phase = "up"}))
end
local function tap(y)
    assert(on_input(ctx, {type = "pointer", x = 240, y = y, phase = "up", gesture = "tap"}))
end

-- A public build opens directly into the preview. Hidden developer actions
-- cannot be triggered by old touch coordinates or an extra keypress.
ctx.device.model = "x4_classic"
on_load(ctx)
see("LeafGram")
see("Your chats, on paper.")
see("Telegram for Xteink")
see("Open preview")
assert(not drawn["Test connection"] and not drawn["Session and standby"])
press("ok")
see("Preview")
see("Anna")
assert(not ctx.net.finish)
press("back")
on_leave(ctx)

ctx.device.model, ctx.input.pointer = "x4_pro", true
on_load(ctx)
assert(not on_input(ctx, {type = "pointer", x = 240, y = 470, phase = "up", gesture = "tap"}))
tap(614)
see("Anna")
assert(on_input(ctx, {type = "pointer", x = 352, y = 728, phase = "up", gesture = "tap"}))
see("Settings")
tap(600)
assert(ctx.state.reverseScroll)
press("back")
see("Chats")
press("back")
see("LeafGram")
assert(not ctx.net.finish)
on_leave(ctx)

-- The same package recognizes a file on the trusted reader.
ctx.files = {size = function(_, name) assert(name == "leafgram.dev") return 1394 end}
on_load(ctx)
see("Link with Telegram")
ctx.files = nil
function ctx.storage:exists() return true end
on_load(ctx)
see("Unlock chats")
on_leave(ctx)

local probe = require("probe")
local result
probe(ctx, function(ok) result = ok end)
ctx.net.finish(true)
assert(result)
probe(ctx, function(ok, err) result = ok or err end)
ctx.net.finish(false)
assert(result == "unexpected_response")
print("Classic keys, Pro taps, launch modes and direct probe passed")
