-- The wire suite checks the stream codec. This suite checks the XTApp socket
-- lifecycle with a deterministic codec and no network access.
local public = ("\0"):rep(8) .. string.pack("<I4I4I4I4", 4, 100, 20, 0xbe7e8ef1) .. ("n"):rep(16)
local header = ("h"):rep(64)
local codec, framing = require("wire"), {}
package.loaded["wire"] = framing
local socket = require("socket")

local function request(opts)
    opts = opts or {}
    local ctx = {net = {}, clock = {}, random = {}, sent = {}, calls = 0, closes = 0}
    function ctx.clock:now() return {valid = true, epoch_sec = 100} end
    function ctx.random:bytes(n) return ("r"):rep(n) end
    function ctx:after(delay, fire)
        assert(delay == 45000)
        if opts.no_timer then return nil end
        self.fire = fire
        return {cancel = function() ctx.cancelled = true end}
    end
    local io = require("luagram.xtapp").new(ctx)
    framing.new = function(adapter, dc)
        assert(adapter == io and dc == 2)
        if opts.codec then return codec.new(adapter, dc) end
        if opts.no_header then return nil, "random_failed" end
        local stream = {header = header, bytes = ""}
        function stream:encode(data)
            assert(data == public)
            if opts.bad_encode then error("private details") end
            return "frame"
        end
        function stream:feed(chunk)
            if chunk == "throw" then error("private details") end
            if chunk == "bad" then return nil, "invalid_frame" end
            if chunk == "two" then return {"first", "second"} end
            self.bytes = self.bytes .. chunk
            return self.bytes == "response" and {"resPQ"} or {}
        end
        return stream
    end
    local ws = {}
    function ws:send(data, binary)
        assert(binary and not ctx.cancelled)
        ctx.sent[#ctx.sent + 1] = data
        if #ctx.sent == opts.fail_send then return nil, "busy" end
        return true
    end
    function ws:close()
        ctx.closes = ctx.closes + 1
        if not opts.slow_close then ctx.close() end
    end
    function ctx.net:websocket(options, cb)
        assert(options.url == "wss://venus.web.telegram.org/apiws" and options.protocol == "binary")
        assert(not ctx.open, "unexpected retry")
        if opts.busy then return nil, "busy" end
        ctx.open = function() cb.on_open(ctx, ws) end
        ctx.feed = function(data, binary) cb.on_message(ctx, ws, data, binary) end
        ctx.close = function(err) cb.on_close(ctx, ws, 1006, "private details", err) end
        return ws
    end
    if opts.unavailable then ctx.net = nil end
    ctx.job = socket.request(ctx, io, opts.dc or 2, opts.data or public, function(reply, err)
        ctx.calls = ctx.calls + 1
        assert(ctx.calls == 1)
        ctx.reply, ctx.err = reply, err
    end)
    return ctx
end

local t = request({slow_close = true})
t.open()
t.feed("response", true)
assert(t.calls == 0 and t.closes == 1)
t.close()
assert(t.calls == 1 and t.reply == "resPQ")

t = request()
t.open()
t.open()
assert(#t.sent == 2 and t.sent[1] == header and t.sent[2] == "frame")
t.feed("res", true)
assert(t.calls == 0)
t.feed("ponse", true)
assert(t.reply == "resPQ" and not t.err and t.cancelled and t.closes == 1)
t.fire()
t.close("timeout")
t.feed("bad", true)
t.job:cancel()
assert(t.calls == 1 and t.closes == 1)

for _, case in ipairs({
    {{dc = "2"}, "invalid_endpoint"}, {{dc = 6}, "invalid_endpoint"},
    {{data = "short"}, "invalid_body"}, {{data = "x" .. public:sub(2)}, "invalid_body"},
    {{data = public:sub(1, 20) .. ("x"):rep(20)}, "invalid_body"},
    {{unavailable = true}, "network_unavailable"}, {{busy = true}, "busy"},
    {{no_header = true}, "random_failed"}, {{bad_encode = true}, "wire_error"},
    {{no_timer = true}, "timer_unavailable"},
}) do
    t = request(case[1])
    assert(t.calls == 1 and t.err == case[2] and not t.open)
    assert(not t.fire or t.cancelled)
end

for _, case in ipairs({
    {"response", false}, {"bad", true, "invalid_frame"}, {"throw", true},
    {"two", true}, {("x"):rep(1025), true},
}) do
    t = request()
    t.open()
    t.feed(case[1], case[2])
    assert(t.err == (case[3] or "unexpected_response") and t.cancelled and t.closes == 1)
end

for n = 1, 2 do
    t = request({fail_send = n})
    t.open()
    assert(t.err == "busy" and #t.sent == n and t.cancelled and t.closes == 1)
end

t = request()
t.job:cancel()
t.open()
t.fire()
t.feed("response", true)
assert(t.calls == 0 and #t.sent == 0 and t.cancelled and t.closes == 1)

t = request()
t.open()
t.feed("res", true)
t.fire()
t.feed("ponse", true)
assert(t.err == "timeout" and t.cancelled and t.closes == 1)

t = request()
t.close("no_network")
assert(t.err == "no_network" and t.cancelled and t.closes == 0)

-- Keep the actual codec interface covered, including the one-byte prefix.
t = request({codec = true})
t.open()
assert(#t.sent == 2 and #t.sent[1] == 64 and #t.sent[2] == 41)
t.job:cancel()
assert(t.calls == 0 and t.cancelled and t.closes == 1)
print("Public WSS request framing, errors, timeout and cancellation passed")
