-- Drive the packaged entry point on a new installation with no credentials.
-- Exercise the public route selection with synthetic HTTP responses.
require("index")
local function noop() end
local ctx = {input = {}, clock = {}, device = {}, state = {}, storage = {}, fonts = {},
    net = {}, package = {}, random = {}, invalidate = noop}
function ctx.storage:exists() return false end
function ctx.package:image(key) assert(key == "plane") return {width = 184} end
function ctx.clock:now() return {valid = true, epoch_sec = 1700000000} end
function ctx.random:bytes(n) return ("r"):rep(n) end
function ctx.input:text() error("Unexpected keyboard prompt before QR login") end

local zero, nonce = ("\0"):rep(8), ("r"):rep(16)
local fields = "\x63\x24\x16\x05" .. nonce .. ("s"):rep(16)
local pq = "\8abcdefgh\0\0\0"
local vector = "\x15\xc4\xb5\x1c"
local production = "\x85\xfd\x64\xde\x85\x1d\x9d\xd0"
local fingerprints = vector .. string.pack("<i4", 2) .. "12345678" .. production
local function frame(payload)
    return zero .. string.pack("<I4I4I4", 1, 1700000000, #payload) .. payload
end
local valid = frame(fields .. pq .. fingerprints)

function ctx.net:request(req, callback)
    assert(not self.finish and req.method == "POST" and req.url == "https://venus.web.telegram.org/apiw1")
    assert(#req.body == 40 and req.body:sub(1, 8) == zero)
    local fraction, seconds, length = string.unpack("<I4I4I4", req.body, 9)
    assert(fraction ~= 0 and fraction % 4 == 0 and seconds == 1700000000 and length == 20)
    assert(req.body:sub(21) == "\xf1\x8e\x7e\xbe" .. nonce)
    self.finish = function(result)
        self.finish = nil
        callback(ctx, result or {ok = true, status = 200, body = valid})
    end
    return {cancel = function() self.cancelled = true end}
end

-- Exercise the real adapter with binary response fixtures. No malformed
-- frame may throw, even when the supplied vector count would overflow.
local probe = require("probe")
local function expect(body, expected)
    local result
    probe(ctx, function(ok, err)
        assert(result == nil)
        result = ok or err
    end)
    ctx.net.finish({ok = true, status = 200, body = body})
    assert(result == expected, tostring(result))
end
local function reject(body) expect(body, "unexpected_response") end
local mismatched = valid:sub(1, 24) .. ("x"):rep(16) .. valid:sub(41)
expect(valid, true)
expect(frame(fields .. "\7abcdefg" .. fingerprints), true)
expect(frame(fields .. "\3abc" .. vector .. string.pack("<i4", 1) .. production), true)
expect(frame(fields .. pq .. vector .. string.pack("<i4", 64) .. zero:rep(63) .. production), true)
reject(frame(fields .. pq .. vector .. string.pack("<i4", 1) .. "12345678"))
reject(frame(fields .. pq .. vector .. string.pack("<i4", 1) .. production:reverse()))
for i = 1, #valid - 1 do reject(valid:sub(1, i)) end
reject(mismatched)
reject("\1" .. valid:sub(2))                              -- nonzero auth_key_id
reject(zero .. "\4" .. valid:sub(10))                    -- client message ID
reject(frame("\0\0\0\0" .. fields:sub(5) .. pq .. fingerprints))
reject(frame(fields))                                   -- nonce echo alone
reject(frame(fields .. "\0\0\0\0" .. fingerprints))
reject(frame(fields .. "\9abcdefghi\0\0" .. fingerprints))
reject(frame(fields .. "\8abcdefgh\0\0!" .. fingerprints))
reject(frame(fields .. pq .. "\0\0\0\0" .. fingerprints:sub(5)))
for _, count in ipairs({-1, 0, 1, 3, 0x20000002}) do
    reject(frame(fields .. pq .. vector .. string.pack("<i4", count) .. fingerprints:sub(9)))
end
reject(frame(fields .. pq .. vector .. string.pack("<i4", 65) .. zero:rep(65)))
reject(valid .. "\0\0\0\0")

local g = {clear = noop, line = noop, rect = noop, image = noop, polyline = noop, circle = noop}
local drawn
function g:text_box(x, y, w, h, value)
    assert(x >= 0 and y >= 0 and x + w <= 480 and y + h <= 800)
    for _, banned in ipairs({"Phone number", "Waiting for setup", "computer", "tools/", "papergram.dev",
            "Unlock code", "Open preview", "PRIVATE_ERROR", "Reader activation", "public key"}) do
        assert(not value:find(banned, 1, true), "Unexpected text on sign-in screen")
    end
    drawn[value] = true
end
local function see(...)
    drawn = {}
    on_draw(ctx, g)
    for _, value in ipairs({...}) do assert(drawn[value], value) end
end
local function press(key)
    assert(on_input(ctx, {type = "key", key = key, phase = "down"}))
    assert(on_input(ctx, {type = "key", key = key, phase = "up"}))
end
local function tap(y)
    assert(on_input(ctx, {type = "pointer", x = 240, y = y, phase = "up", gesture = "tap"}))
end

local function launch(model, pointer)
    ctx.device.model, ctx.input.pointer = model, pointer
    on_load(ctx)
    see("Papergram", "Your chat on paper.", "Telegram for Xteink", "Sign in")
    local count = 0
    for _ in pairs(drawn) do count = count + 1 end
    assert(count == 4, "Unexpected welcome copy")
    if pointer then tap(600) else press("ok") end
    see("This build is missing its Telegram app credentials.")
    see("Sign-in unavailable", "About & support", "Back")
    assert(not drawn["Check connection"])
    assert(not ctx.net.finish and not next(ctx.state))
end

launch("x4_classic", false)
press("ok")
see("About & support", "How it works", "Privacy & security", "Report an issue")
press("back")
see("Sign-in unavailable")
press("up")
press("ok")
see("Sign in")
on_leave(ctx)

launch("x4_pro", true)
tap(684)
see("Sign in")
on_leave(ctx)

-- XTApp wakes saved Wi-Fi on the first request, even with the radio off.
-- Exercise the real entry point through to ctx.net without waiting for a tap.
package.loaded.app_registration = {dc = 2, api_id = 123, api_hash = ("a"):rep(32)}
function ctx.device:radios() return {wifi_on = false, wifi_connected = false} end
ctx.net.websocket = function() error("WebSocket before HTTPS completed") end
on_load(ctx)
see("Sign in")
assert(ctx.net.finish and not ctx.net.cancelled)
on_leave(ctx)
assert(ctx.net.cancelled)
ctx.net.finish = nil

-- A protected record always waits for a deliberate Unlock action.
-- Missing credentials cannot silently turn a saved session into a new login.
function ctx.storage:exists() return true end
local prompt
function ctx.input:text(options)
    assert(options.secret)
    prompt = options.title
end
for _, version in ipairs({"LGS2", "LGP2"}) do
    prompt = nil
    local protected = version:sub(3,3) == "P"
    function ctx.storage:read()
        return version .. ("e"):rep(294 + (protected and 48 or 0))
    end
    on_load(ctx)
    if protected then
        see("Unlock")
    else
        see("Could not link", "Try again", "Forget this reader")
    end
    assert(not drawn["Open"] and not drawn["App PIN"] and not drawn["Sign in"])
    assert(not prompt)
    on_leave(ctx)
end
print("Single-action sign-in, Classic keys, Pro taps and Telegram probe outcomes passed")
