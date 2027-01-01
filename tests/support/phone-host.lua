-- Real staged LuaGram client, authorization state machine and TL codec.
-- The Node harness supplies the XTApp crypto primitives and a paired browser.
io.stdout:setvbuf("no")
local wire = require("phone_channel")
local tl = require("luagram.tl")
local mode = arg[1]
local function ask(kind, ...)
    print(kind, ...)
    return assert(io.read("l"))
end

local ctx = {net={}, clock={}, device={}, random={}, hash={}, crypto={}, timers={}}
local epoch = 100
function ctx.device:keep_awake() end
function ctx.clock:now() return {valid=true, epoch_sec=epoch} end
function ctx.random:bytes(n) return wire.raw(ask("random", n)) end
function ctx.crypto:p256_keypair()
    local key = wire.raw(ask("pair"))
    return key:sub(1,32), key:sub(33)
end
function ctx.crypto:p256_ecdh(priv,pub) return wire.raw(ask("dh",wire.hex(priv),wire.hex(pub))) end
function ctx.hash:hmac_sha256(k,s) return wire.raw(ask("hmac",wire.hex(k),wire.hex(s))) end
function ctx.crypto:aes_gcm_encrypt(k,n,p,a)
    return wire.raw(ask("encrypt",wire.hex(k),wire.hex(n),wire.hex(p),wire.hex(a)))
end
function ctx.crypto:aes_gcm_decrypt(k,n,c,a)
    local reply = ask("decrypt",wire.hex(k),wire.hex(n),wire.hex(c),wire.hex(a))
    if reply ~= "invalid" then return wire.raw(reply) end
end

function ctx:after(ms, cb)
    assert(not self.timers[ms])
    local item = {callback=cb}
    self.timers[ms] = item
    function item:cancel() if ctx.timers[ms] == item then ctx.timers[ms] = nil end end
    return item
end
local function tick(ms)
    local item = assert(ctx.timers[ms])
    item:cancel()
    item.callback()
end

local socket, hooks, sent, rpc, poll, host, dc, result, detail, state, prompt
function ctx.net:websocket(opts, events)
    assert(not socket and opts.url:match("^wss://pair%.example%.org/v1/[a-f0-9]+/reader$"))
    hooks = events
    socket = {}
    function socket:send(data, binary)
        assert(not self.closing and not binary and not sent)
        sent = data
        return true
    end
    function socket:close() self.closing = true end
    return socket
end
local function receive(frame)
    hooks.on_message(ctx, socket, frame, false)
end
local function disconnect()
    local old = assert(socket)
    socket = nil
    hooks.on_close(ctx,old,1000)
end

package.loaded["luagram.mtproto"] = {new = function(io, key)
    assert(not socket, "Telegram opened before reader relay closed")
    host,dc = io,key.dc
    assert(key.auth_key == string.char(dc):rep(256))
    return {
        call = function(_, bytes, done)
            assert(not rpc and not poll and not socket)
            local q = tl.decode(bytes)
            if q._ == "invokeWithLayer" then q = q.query.query end
            rpc = {query=q, complete=done}
        end,
        poll = function(_, done) poll = done end
    }
end}
local function answer(name,value,err)
    local call = assert(rpc)
    rpc = nil
    assert(call.query._ == name, call.query._)
    call.complete(value and tl.encode(value, call.query),err)
end

local registration = {api_id=123,api_hash=("f"):rep(32),dc=2}
local app = require("phone_login").start(ctx,registration,function(status,value,extra)
    state,result,detail = status,value,extra
    if state == "pair" then
        assert(value:match("^https://papergram%.example%.org/#1%."))
        assert(ask("qr",value)=="ok")
    elseif state == "confirm" then
        assert(ask("code",value)=="ok")
        prompt = extra
    end
end)
local function ready()
    receive("!ready")
    local hello = ask("hello")
    receive(hello)
    if state ~= "error" then receive(hello) end
end
local function exchange()
    local frame = assert(sent)
    sent = nil
    local response = ask("request",frame)
    if mode == "reconnect" then
        disconnect()
        tick(250)
        ready()
        assert(sent == frame)
        sent = nil
    end
    receive(response)
    assert(socket.closing and not rpc, "must park before resuming Telegram")
    disconnect()
end

if mode == "expiry" then
    tick(180000)
    assert(state=="error" and result=="expired" and socket.closing)
    return
end
ready()
if mode == "invalid" then
    assert(state=="error" and not rpc and not sent)
    return
end
assert(state=="confirm" and prompt and not sent)
if mode == "cancel" then
    app:cancel()
    prompt()
    assert(not sent and not rpc and socket.closing)
    return
end
local ok = ask("confirm")
receive(ok)
if mode == "tamper" then
    assert(state=="error" and not sent and socket.closing)
    return
end
if mode == "phone_cancel" then
    assert(state=="error" and result=="cancelled" and socket.closing)
    return
end
assert(not sent, "wait for local consent")
prompt()
receive(ok)
exchange()
assert(dc==2)
local qr = {_="auth.loginToken",expires=130,token="test-token"}
answer("auth.exportLoginToken",{_="auth.loginToken",expires=104,token="old-token"})
assert(state=="refreshing")
answer("auth.exportLoginToken",qr)
assert(state=="qr" and result.url:match("^tg://login"))
tick(1000)
host.update(tl.encode({_="updateLoginToken"}))
local done = poll
poll = nil
done(true)
local auth = {_="auth.authorization",user={_="user",self=true,id=tl.long("42"),first_name="Test"}}
local success = {_="auth.loginTokenSuccess",authorization=auth}
if mode == "migrate" or mode=="password" then
    answer("auth.exportLoginToken",{_="auth.loginTokenMigrateTo",dc_id=4,token="one-use"})
    ready()
    exchange()
    assert(dc==4 and rpc.query.token=="one-use")
    if mode=="password" then
        answer("auth.importLoginToken",nil,"SESSION_PASSWORD_NEEDED")
        for attempt = 1,2 do
            assert(state=="password")
            local id = tl.long(tostring(attempt))
            local params = {
                _="account.password",has_password=true,srp_id=id,srp_B=("B"):rep(256),
                current_algo={_="passwordKdfAlgoSHA256SHA256PBKDF2HMACSHA512iter100000SHA256ModPow",
                    salt1="salt1",salt2="salt2",g=3,p=require("luagram.big").prime},
                new_algo={_="passwordKdfAlgoUnknown"},new_secure_algo={_="securePasswordKdfAlgoUnknown"},
                secure_random="test",
            }
            answer("account.getPassword",params)
            ready()
            exchange()
            assert(rpc.query.password.srp_id == id and #rpc.query.password.A == 256 and #rpc.query.password.M1 == 32)
            if attempt == 1 then answer("auth.checkPassword",nil,"PASSWORD_HASH_INVALID")
            else answer("auth.checkPassword", auth) end
        end
    else answer("auth.importLoginToken",success) end
else answer("auth.exportLoginToken",success) end
assert(state=="confirm_account" and result:find("42") and detail)
detail()
assert(state=="authorized" and result.dc==dc and detail.io and not next(ctx.timers))
app:cancel()
assert(not next(ctx.timers) and not socket)
