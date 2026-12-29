-- Smoke-test the packaged entry point, both input paths and direct probe.
require("index")
local function noop() end
local ctx = {input = {}, clock = {}, device = {}, state = {}, storage = {}, fonts = {},
    net = {}, package = {}, random = {}, invalidate = noop}
function ctx.storage:exists() return false end
function ctx.package:image(key) assert(key == "leaf") return {width = 130} end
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

ctx.device.model = "x4_classic"
on_load(ctx)
see("LeafGram")
press("ok")
see("LEAFGRAM  /  PREVIEW")
assert(not ctx.net.finish)
press("back")
press("down")
press("ok")
see("SAMPLE  /  OFFLINE")
press("back")
on_leave(ctx)

ctx.device.model, ctx.input.pointer = "x4_pro", true
on_load(ctx)
tap(520)
see("Anna")
press("back")
tap(680)
see("Session and standby")
press("back")
tap(600)
ctx.net.finish(true)
see("Telegram responded")
press("back")
tap(600)
ctx.net.finish(false)
see("Could not connect")
press("back")
tap(600)
press("back")
assert(ctx.net.cancelled)
ctx.net.finish(true)
see("LeafGram")
assert(not next(ctx.state))
on_leave(ctx)
print("Classic keys, Pro taps, network probe and cancellation passed")
