-- Route selection may retry the anonymous hello, never the account packet.
local mt = require("luagram.mtproto")
local sockets, streams, requests, closes = 0, 0, {}, 0
local outstanding, wsDone, streamDone, socketCancel
local ctx = {clock={},net={websocket=true},random={}}
local nonce = ("n"):rep(16)
local hello = ("\0"):rep(8) .. string.pack("<I4I4I4I4", 4, 1700000000, 20, 0xbe7e8ef1) .. nonce
local private = ("k"):rep(72)
local function reply(body)
    local payload = string.pack("<I4",0x05162463)..body:sub(25,40)..("s"):rep(16)
        .."\x03abc"..string.pack("<I4I4",0x1cb5c415,1).."\x85\xfd\x64\xde\x85\x1d\x9d\xd0"
    return ("\0"):rep(8)..string.pack("<I4I4I4",1,1700000000,#payload)..payload
end
function ctx.clock:now() return {valid=true,epoch_sec=1700000000} end
function ctx.random:bytes(n)
    nonce = string.char(nonce:byte()+1):rep(16)
    return nonce .. "abcd"
end
function ctx.net:request(req, callback)
    assert(not outstanding)
    requests[#requests+1] = req
    outstanding = function(status)
        outstanding = nil
        callback(ctx, {ok=true,status=status,body=reply(req.body),err=type(status)=="string" and status or nil})
    end
    return {cancel=function() outstanding=nil end}
end
package.loaded.socket = {request=function(_, _, dc, packet, done)
    local http = requests[#requests]
    assert(http.url==mt.endpoint(dc) and #http.body==40 and #packet==40)
    assert(packet:sub(25,40) ~= http.body:sub(25,40), "nonce reused across transports")
    sockets = sockets+1
    wsDone = function() done(reply(packet)) end
    return {cancel=function() socketCancel=true end}
end}
package.loaded.stream = {new=function(_, _, dc)
    assert(dc==2)
    return {
        exchange=function(_, packet, done)
            assert(packet == private or packet == hello)
            streams, streamDone = streams+1, done
            return {cancel=function() streamDone=nil end}
        end,
        close=function() closes=closes+1 end,
    }
end}
local io = require("transport").new(ctx)
local responses, status = 0
local function record(result,err) responses,status = responses+1,result or err end
io.post("https://invalid.example/apiw1",private,record)
assert(status=="invalid_endpoint" and #requests==0)
io.post(mt.endpoint(2),private,record)
assert(#requests==1 and sockets==0)
outstanding(404)
assert(sockets==1 and streams==0)
wsDone()
assert(streams==1)
streamDone("result")
assert(status=="result")
io.post(mt.endpoint(2),private,record)
assert(streams==2 and #requests==1)
streamDone(nil,"timeout")
assert(status=="timeout" and #requests==1 and closes==1)
io.post(mt.endpoint(4),private,record)
assert(requests[2].url==mt.endpoint(4))
outstanding(200)
assert(#requests==3 and requests[3].body==private and sockets==1)
outstanding(404)
assert(#requests==3 and sockets==1 and status=="http_404")
io.post(mt.endpoint(2),private,record)
outstanding(404)
local count=responses
io.close()
wsDone()
assert(socketCancel and responses==count and streams==2)
print("Direct DC selection, fresh WebSocket fallback and no private packet replay passed")

-- Sign-in sends the actual hello once. A successful HTTPS response
-- goes straight to LuaGram, with no extra request before it.
ctx.device = {radios = function() error("login must not query the radio") end}
local login = require("transport").new(ctx)
local first = #requests + 1
login.post(mt.endpoint(2), hello, record)
assert(requests[first].body == hello and requests[first].timeout_ms == 2000)
outstanding(200)
assert(status == reply(hello) and #requests == first and not outstanding)
login.post(mt.endpoint(2), private, record)
assert(requests[first+1].body == private and requests[first+1].timeout_ms == 30000)
outstanding(404)
assert(status == "http_404" and streams == 2)
login.close()

-- An unavailable HTTPS route falls back immediately using one socket.
for _, failure in ipairs({404, "timeout", "no_network", 503}) do
    login = require("transport").new(ctx)
    local probes = sockets
    login.post(mt.endpoint(2), hello, record)
    outstanding(failure)
    assert(sockets == probes and streamDone and not outstanding)
    streamDone(reply(hello))
    assert(status == reply(hello) and login.streaming())
    login.post(mt.endpoint(2), private, record)
    streamDone("result")
    assert(status == "result" and not outstanding)
    login.close()
end
ctx.device = nil
login = require("transport").new(ctx)
login.post(mt.endpoint(2), hello, record)
assert(requests[#requests].timeout_ms == 2000)
local late, before = outstanding, responses
login.close()
late(200)
assert(responses == before)
print("Single login request, Wi-Fi wake, prompt fallback and cancellation passed")

-- An assisted login starts with an encrypted RPC. Bound only its public
-- probe. On a timeout do not send a throwaway WebSocket or replay the RPC.
local assisted = require("transport").new(ctx)
assisted.assisted = true
local probes = sockets
assisted.post(mt.endpoint(2), private, record)
assert(requests[#requests].timeout_ms == 2000 and #requests[#requests].body == 40)
outstanding("timeout")
assert(sockets == probes and not outstanding and streamDone)
streamDone("authenticated")
assert(status == "authenticated" and assisted.streaming())
assisted.close()
