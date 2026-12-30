-- Drive the packaged entry point on a new installation with no credentials.
-- The public probe uses synthetic HTTP responses. For the credential-free
-- diagnostic, stub only LuaGram's complete authenticated exchange job.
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
            "Unlock code", "Open preview", "PRIVATE_ERROR"}) do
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

local complete, cancelled
package.loaded["luagram.authorize"] = {
    check = function(adapter, dc, done)
        assert(dc == 2 and adapter.protocol() == "HTTPS" and not complete)
        complete = function(ok, reason)
            complete = nil
            done(ok, reason)
        end
        return {cancel = function() cancelled = true end}
    end,
}

local function launch(model, pointer)
    ctx.device.model, ctx.input.pointer = model, pointer
    on_load(ctx)
    see("Papergram", "Your chat on paper.", "Telegram for Xteink", "Sign in")
    local count = 0
    for _ in pairs(drawn) do count = count + 1 end
    assert(count == 4, "Unexpected welcome copy")
    if pointer then tap(600) else press("ok") end
    see("This build is missing its Telegram app credentials.")
    see("Sign-in unavailable", "Check connection", "Back")
    assert(not ctx.net.finish and not next(ctx.state))
end

-- A connection check creates a key without a login. The result must not imply
-- that an account was authorized or contain the server's raw response.
local function check(result, ...)
    press("ok")
    see("Checking Telegram…")
    complete(not result, result)
    see(...)
    assert(not drawn["Chats"] and not next(ctx.state))
    press("back")
    see("Sign-in unavailable", "Check connection", "Back")
end

launch("x4_classic", false)
check("http_403", "Telegram request failed", "HTTP status 403")
check("no_network", "The reader reported no network.")
local invalid = "The Telegram response was incomplete or invalid."
check("unexpected_response", invalid)
check("key_exchange_failed", "Papergram could not start a secure Telegram connection.")
check("ping_failed", invalid)
check("PRIVATE_ERROR", "Telegram request failed")
check(nil, "Telegram responded", "Telegram confirmed a new encryption key. No login was attempted.\n\nHTTPS")
press("down")
press("ok")
see("About & support", "How it works", "Privacy & security", "Report an issue")
press("back")
see("Sign-in unavailable")
press("up")
press("ok")
see("Sign in")
on_leave(ctx)

-- On Pro, the only welcome target opens sign-in. A cancelled network check
-- must not replace that screen if its completion arrives late.
launch("x4_pro", true)
tap(532)
see("Checking Telegram…")
press("back")
assert(cancelled)
complete(true)
see("Sign-in unavailable", "Check connection", "Back")
tap(684)
see("Sign in")
on_leave(ctx)
-- The authenticated load still checks the PIN. The envelope header
-- selects the welcome label without opening a network connection.
function ctx.storage:exists() return true end
for _, version in ipairs({"LGS1", "LGS2", "LGP1", "LGP2"}) do
    local protected = version:sub(3,3) == "P"
    function ctx.storage:read()
        return version .. ("e"):rep(294 + (protected and 48 or 0))
    end
    on_load(ctx)
    see(protected and "Unlock" or "Open")
    assert(not drawn[protected and "Open" or "Unlock"] and not drawn["App PIN"] and not drawn["Sign in"])
    on_leave(ctx)
end
print("Single-action sign-in, Classic keys, Pro taps and Telegram probe outcomes passed")
