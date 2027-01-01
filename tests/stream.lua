-- Exercise the real stream and wire codecs against a deterministic XTApp
-- host. Payloads only model MTProto envelope boundaries, not user sessions.
local stream, wire = require("stream"), require("wire")
local id = ("k"):rep(8)
local function packet(c) return id .. c:rep(64) end
local request, first, second, third = packet("Q"), packet("1"), packet("2"), packet("3")

local function host(dc)
    local t = {net = {}, clock = {}, random = {}, timers = {}, sockets = {}, results = {}}
    function t.clock:now() return {valid = true, epoch_sec = 100} end
    function t.random:bytes(n)
        if t.rng_failed then return nil end
        return ("s"):rep(n)
    end
    function t:after(delay, fire)
        assert(delay == 45000)
        if t.no_timer then return nil end
        local timer = {fire = fire}
        self.timers[#self.timers + 1] = timer
        function timer:cancel() self.cancelled = true end
        return timer
    end
    local io = require("luagram.xtapp").new(t)
    function t.net:websocket(options, cb)
        assert(options.protocol == "binary" and options.url == "wss://venus.web.telegram.org/apiws")
        if t.busy then return nil, "busy" end
        local ws = {sent = {}, closes = 0}
        t.sockets[#t.sockets + 1] = ws
        local peer = assert(wire.new(io, 2))
        -- The fixture server sends on the reader's receive stream.
        peer.encrypt = peer.decrypt
        function ws:open() cb.on_open(t, self) end
        function ws:send(data, binary)
            assert(binary and self.closes == 0)
            self.sent[#self.sent + 1] = data
            if #self.sent == t.fail_at then return nil, "busy" end
            return true
        end
        function ws:close() self.closes = self.closes + 1 end
        function ws:closed(err) cb.on_close(t, self, 1006, "private details", err) end
        function ws:encode(data) return assert(peer:encode(data)) end
        function ws:chunk(data, binary) cb.on_message(t, self, data, binary) end
        function ws:reply(...)
            local parts = {}
            for _, data in ipairs({...}) do parts[#parts + 1] = self:encode(data) end
            self:chunk(table.concat(parts), true)
        end
        return ws
    end
    t.channel = stream.new(t, io, dc or 2)
    function t:exchange(data, done)
        return self.channel:exchange(data or request, done or function(reply, err)
            self.results[#self.results + 1] = reply or assert(err)
        end)
    end
    return t
end

-- A batched reply can make LuaGram post again from inside the callback.
-- The caller must finish handling one packet before receiving the next.
local t, running = host(), false
local function consume(reply, err)
    assert(not running and not err)
    running = true
    t.results[#t.results + 1] = reply
    if reply ~= third then t:exchange(request, consume) end
    running = false
end
local job = t:exchange(request, consume)
local ws = t.sockets[1]
ws:open()
ws:open()
assert(#ws.sent == 2 and #ws.sent[1] == 64 and #ws.sent[2] == 73)
local split = ws:encode(first)
ws:chunk(split:sub(1, 3), true)
assert(not next(t.results))
ws:chunk(split:sub(4) .. ws:encode(second) .. ws:encode(third), true)
assert(#t.results == 3 and t.results[1] == first and t.results[2] == second and t.results[3] == third)
assert(#t.sockets == 1 and #ws.sent == 4 and ws.closes == 0)
for _, timer in ipairs(t.timers) do assert(timer.cancelled); timer.fire() end
job:cancel()
assert(ws.closes == 0)

-- An idle update is consumed after submitting the next outbound frame.
ws:reply(second)
assert(#t.results == 3)
t:exchange()
assert(t.results[4] == second and #ws.sent == 5)
t:exchange()
t:exchange()
assert(t.results[5] == "transport_busy" and #ws.sent == 6)
ws:reply(first)
assert(t.results[6] == first)
t:exchange(("x"):rep(72))
assert(t.results[7] == "invalid_body" and #ws.sent == 6)

-- Phone assistance temporarily needs the one WebSocket slot. XTApp still
-- reports busy while the previous socket is closing. Only on_close permits
-- the next connection, including when the previous close was already pending.
for _, closing in ipairs({false, true}) do
    t = host()
    t:exchange()
    ws = t.sockets[1]
    ws:open()
    ws:reply(first)
    if closing then ws:chunk("invalid", false) end
    t.busy = true
    local releases = 0
    t.channel:close(function()
        releases = releases + 1
        assert(not t.busy, "released XTApp slot before on_close")
    end)
    assert(ws.closes == 1 and releases == 0)
    ws:reply(second)
    assert(releases == 0 and #t.results == 1)
    t.busy = false
    ws:closed()
    ws:closed()
    assert(releases == 1 and #t.results == 1)
end
t = host()
local idle = false
t.channel:close(function() idle = true end)
assert(idle and #t.sockets == 0)

-- A failed request is never replayed. Only a new exchange opens a socket.
t = host()
t:exchange()
ws = t.sockets[1]
ws:open()
ws:closed("no_network")
assert(#t.results == 1 and t.results[1] == "no_network" and #t.sockets == 1)
t:exchange()
local next_ws = t.sockets[2]
ws:closed()
ws:reply(first)
t.timers[1].fire()
assert(#t.results == 1 and #next_ws.sent == 0)
next_ws:open()
next_ws:reply(second)
assert(t.results[2] == second and #next_ws.sent == 2)
next_ws:closed()
assert(#t.results == 2 and #t.sockets == 2)

-- Cancelling during opening, a timeout after sending, and explicit close.
t = host()
job = t:exchange()
ws = t.sockets[1]
job:cancel()
job:cancel()
ws:open()
t.timers[1].fire()
assert(#t.results == 0 and #ws.sent == 0 and ws.closes == 1)
t:exchange()
assert(t.results[1] == "transport_busy" and #t.sockets == 1)
ws:closed()
t:exchange()
ws = t.sockets[2]
ws:open()
t.timers[2].fire()
ws:reply(first)
ws:closed()
assert(#t.results == 2 and t.results[2] == "timeout" and ws.closes == 1)
t:exchange()
ws = t.sockets[3]
ws:open()
t.channel:close()
t.channel:close()
ws:closed()
t:exchange()
assert(ws.closes == 1 and #t.results == 3 and t.results[3] == "inactive")
assert(#t.sockets == 3)

for _, fail_at in ipairs({1, 2}) do
    t = host()
    t.fail_at = fail_at
    t:exchange()
    ws = t.sockets[1]
    ws:open()
    ws:closed()
    assert(#t.results == 1 and t.results[1] == "busy" and #ws.sent == fail_at and ws.closes == 1)
end
for _, field in ipairs({"busy", "no_timer", "rng_failed"}) do
    t = host()
    t[field] = true
    t:exchange()
    assert(#t.results == 1 and #t.sockets == 0)
end

for _, invalid in ipairs({
    function(s) s:chunk("text", false) end,
    function(s) s:reply(("x"):rep(72)) end,
    function(s) s:reply(string.pack("<i4", -404)) end,
    function(s) s:chunk(("x"):rep(131073), true) end,
}) do
    t = host()
    t:exchange()
    ws = t.sockets[1]
    ws:open()
    invalid(ws)
    assert(t.results[1] == "invalid_response" and ws.closes == 1)
end

t = host()
t:exchange()
ws = t.sockets[1]
ws:open()
ws:reply(first)
ws:reply(first, second, third, first)
ws:reply(second)
assert(ws.closes == 1 and #t.results == 1)
ws:closed()
t:exchange()
assert(#t.sockets == 2 and #t.results == 1)
t.channel:close()

t = host()
for _, invalid in ipairs({"short", ("\0"):rep(72), id .. ("z"):rep(80 - 8), ("x"):rep(65544)}) do
    t:exchange(invalid)
    assert(t.results[#t.results] == "invalid_body" and #t.sockets == 0)
end
t = host(6)
t:exchange()
assert(t.results[1] == "invalid_endpoint" and #t.sockets == 0)
print("Encrypted WSS stream ordering, bounds, disconnect, cancellation and lazy reconnect passed")

-- The same socket carries plain key setup and then encrypted traffic.
local function plain(tag, reply)
    local body = string.pack("<I4", tag) .. ("p"):rep(16)
    return ("\0"):rep(8) .. string.pack("<I4I4i4", reply and 5 or 4, 100, #body) .. body
end
t = host()
t:exchange(plain(0xabcdef01))
assert(t.results[1] == "invalid_body" and #t.sockets == 0)
t:exchange(plain(0xbe7e8ef1))
ws = t.sockets[1]
ws:open()
local response = plain(0x05162463, true)
ws:reply(response)
assert(t.results[2] == response)
t:exchange(plain(0xd712e4be))
ws:reply(plain(0xd0e8075c, true))
t:exchange(plain(0xf5045f1f))
ws:reply(plain(0x3bcbf734, true))
t:exchange()
ws:reply(first, second)
assert(t.results[5] == first and t.channel:queued())
local messages = #ws.sent
t.channel:receive(function(bytes) assert(bytes == second) end)
assert(#ws.sent == messages and not t.channel:queued())
t:exchange(plain(0xbe7e8ef1))
assert(t.results[6] == "invalid_body")
t:exchange()
ws:reply(response)
assert(t.results[7] == "invalid_response" and ws.closes == 1)
print("WSS key transition, passive reads and downgrade protection passed")
