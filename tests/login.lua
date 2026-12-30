-- Exercise the real auth API, client, TL codec, timers and update delivery.
-- Crypto jobs and the remote Telegram peer are simulated here.
local login = require("login")
local tl = require("luagram.tl")
local original = package.loaded["luagram.mtproto"]
local current
package.loaded["luagram.mtproto"] = { new = function(host, key)
    local t = current
    t.host, t.dc = host, key.dc
    return {
        call = function(_, raw, done)
            assert(not t.reply and not t.polled, "overlapping request")
            local q = tl.decode(raw)
            if q._ == "invokeWithLayer" then
                assert(q.query.device_model == "Papergram Xteink" and q.query.api_id == 123)
                q = q.query.query
            end
            t.query = q
            t.reply = function(value, err)
                t.reply = nil
                done(value and tl.encode(value, q), err)
            end
        end,
        poll = function(_, done)
            assert(not t.reply and not t.polled, "overlapping poll")
            t.polled = function(update, err)
                if update then host.update(tl.encode(update)) end
                t.polled = nil
                done(not err, err)
            end
        end,
    }
end }

local function key(dc)
    return { dc = dc, api_id = 123, auth_key = string.char(dc):rep(256) }
end

local function start(options)
    local t = { now = 100, count = 0 }
    t.device = {keep_awake = function(_, ms)
        t.hold, t.renewed = ms, t.now
    end}
    current = t
    t.clock = { now = function() return { valid = true, epoch_sec = t.now } end }
    function t:after(ms, callback)
        assert(ms == 1000 and not self.timer)
        local timer = { callback = callback }
        function timer:cancel() if t.timer == self then t.timer = nil end end
        self.timer = timer
        return timer
    end
    function t:tick(now)
        local timer = assert(self.timer)
        self.now, self.timer = now or self.now + 1, nil
        timer.callback()
    end
    options = options or {}
    local provider = { api_id = options.api_id or 123, api_hash = options.api_hash or ("a"):rep(32), dc = 2 }
    package.loaded["luagram.authorize"] = {
        create = function(adapter, dc, id, done)
            assert(adapter.now() == t.now and id == 123)
            if options.key then return options.key(dc, done, adapter) end
            done(key(dc))
        end,
        proof = function(_, params, password, done)
            assert(password == "test" or password == "retry")
            return options.proof(params, done)
        end,
    }
    t.flow = login.start(t, provider, function(status, value, dc)
        t.count, t.status, t.value, t.requested = t.count + 1, status, value, dc
    end)
    return t
end

local qr = { _ = "auth.loginToken", expires = 104, token = "\xfb\xff" }
local scan = { _ = "updateLoginToken" }
local migrate = { _ = "auth.loginTokenMigrateTo", dc_id = 4, token = "one-use" }
local auth = { _ = "auth.authorization", user = { _ = "user", self = true, id = tl.long("7") } }
local success = { _ = "auth.loginTokenSuccess", authorization = auth }
local hash = ("b"):rep(32)

-- Missing setup must work without any device services, credentials or network.
login.start({}, nil, function(status, err)
    assert(status == "error" and err == "setup_required")
end):cancel()
assert(start({ api_id = -1 }).value == "setup_required")
assert(start({ api_hash = "bad" }).value == "setup_required")
assert(start({ key = function() error("sensitive detail") end }).value == "key_unavailable")
assert(start({ key = function(_, done) done(key(4)) end }).value == "key_unavailable")
local bad = key(2)
bad.test = true
assert(start({ key = function(_, done) done(bad) end }).value == "key_unavailable")

local t = start()
assert(not t.status and t.query._ == "auth.exportLoginToken" and t.query.api_id == 123)
t.reply(qr)
assert(t.status == "qr" and t.value.url == "tg://login?token=-_8" and t.value.expires == 104)
t:tick()
t.polled({ _ = "updateShort", date = 101, update = scan })
assert(t.status == "signing_in" and not t.timer and t.query._ == "auth.exportLoginToken")
t.reply(migrate)
assert(t.dc == 4 and t.query._ == "auth.importLoginToken" and t.query.token == migrate.token)
t.host.salt("12345678")
t.reply(success)
assert(t.status == "authorized" and t.value.dc == 4 and t.value.auth_key == key(4).auth_key)
assert(t.value.salt == "12345678" and not t.value.api_hash)
assert(t.hold == 0)
assert(not t.host.update, "QR listener still decodes incoming messages after login")

-- A slow poll must not keep the expired code on screen or race the next export.
t = start()
t.reply(qr)
t:tick()
t:tick()
t:tick(104)
assert(t.status == "refreshing" and not t.reply and not t.timer)
t.polled()
assert(t.query._ == "auth.exportLoginToken")
t.reply({ _ = "auth.loginToken", expires = 120, token = "new" })
t:tick()
t.polled({ _ = "updates", date = 105, seq = 0, users = {}, chats = {}, updates = { scan } })
t.reply(success)
assert(t.status == "authorized" and not t.timer)

-- A late scan takes precedence over the local expiry timer.
t = start()
t.reply(qr)
t:tick()
t:tick(qr.expires)
assert(t.status == "refreshing")
t.polled(scan)
assert(t.status == "signing_in" and t.query._ == "auth.exportLoginToken")
t.reply(success)
assert(t.status == "authorized")

t = start()
t.now = qr.expires
t.reply(qr)
assert(t.status == "refreshing" and t.reply and not t.timer)
t.reply(qr)
assert(t.value == "invalid_clock" and not t.reply)

t = start({ key = function(dc, done)
    local reused = key(2)
    reused.dc = dc
    done(reused)
end })
t.reply(migrate)
assert(t.value == "key_unavailable" and t.requested == 4 and not t.reply)
t = start()
t.reply(migrate)
t.reply(nil, "AUTH_TOKEN_EXPIRED")
assert(t.status == "refreshing" and t.dc == 4 and t.query._ == "auth.exportLoginToken")
t.reply(qr)
assert(t.status == "qr")
t.flow:cancel()
t = start()
t.reply(nil, "AUTH_TOKEN_EXPIRED")
t.reply(nil, "AUTH_TOKEN_EXPIRED")
assert(t.value == "login_failed" and not t.reply)
t = start()
t.reply(migrate)
t.reply(migrate)
assert(t.value == "login_failed")
t = start()
t.reply(nil, "SESSION_PASSWORD_NEEDED")
assert(t.status == "password" and not t.reply)
t.value:password(nil)
assert(t.value == "cancelled" and not t.reply)

-- Only the one-use SRP proof is sent on the wire.
t = start({ api_hash = hash,
    proof = function(p, done)
        done({ _ = "inputCheckPasswordSRP", srp_id = p.srp_id, A = ("A"):rep(256), M1 = ("M"):rep(32) })
    end })
assert(t.query.api_hash == hash)
t.reply(nil, "SESSION_PASSWORD_NEEDED")
assert(t.status == "password" and not t.reply)
t.value:password("test")
assert(t.status == "verifying" and t.query._ == "account.getPassword")
local unknown = { _ = "passwordKdfAlgoUnknown" }
local params = { _ = "account.password", has_password = true, current_algo = unknown,
    srp_B = "fixture", srp_id = tl.long("8"), new_algo = unknown,
    new_secure_algo = { _ = "securePasswordKdfAlgoUnknown" }, secure_random = "fixture" }
t.reply(params)
assert(t.query._ == "auth.checkPassword" and t.query.password.srp_id == tl.long("8"))
t.reply(nil, "PASSWORD_HASH_INVALID")
assert(t.status == "password" and t.requested == "incorrect" and not t.reply)
t.value:password("retry")
assert(t.query._ == "account.getPassword")
t.reply(params)
t.reply(nil, "SRP_ID_INVALID")
assert(t.status == "password" and t.requested == "expired" and not t.reply)
t.value:password("retry")
t.reply(params)
t.reply(auth)
assert(t.status == "authorized")
t = start({ proof = function() error("private") end })
t.reply(nil, "SESSION_PASSWORD_NEEDED")
t.value:password("test")
t.reply(params)
assert(t.value == "login_failed" and not t.reply)

local supply, stopped, worker
t = start({ key = function(_, done, adapter)
    supply, worker = done, adapter
    return {cancel = function() stopped = true end}
end })
assert(t.hold == 300000 and t.renewed == 100 and not t.timer)
t.now = 341
worker.after(1000, function() end):cancel()
assert(t.hold == 300000 and t.renewed == 341)
t.flow:cancel()
assert(t.hold == 0)
supply(key(2))
assert(stopped and not t.reply and t.count == 0)
stopped = false
t = start({proof = function(_, done)
    supply = done
    return {cancel = function() stopped = true end}
end})
t.reply(nil, "SESSION_PASSWORD_NEEDED")
t.value:password("test")
t.reply(params)
assert(t.status == "verifying" and not t.reply)
t.flow:cancel()
supply({ _ = "inputCheckPasswordSRP", srp_id = params.srp_id, A = ("A"):rep(256), M1 = ("M"):rep(32) })
assert(stopped and not t.reply and t.status == "verifying")
t = start({proof = function(_, done)
    done({ _ = "inputCheckPasswordSRP", srp_id = tl.long("11"), A = ("A"):rep(256), M1 = ("M"):rep(32) })
end})
t.reply(nil, "SESSION_PASSWORD_NEEDED")
t.value:password("test")
t.reply(params)
assert(t.value == "login_failed" and not t.reply)
t = start()
t.reply(nil, "API_ID_INVALID")
assert(t.value == "setup_required" and not t.reply)
t = start()
t.reply(qr)
t:tick()
t.flow:cancel()
t.polled(scan)
assert(not t.timer and not t.reply and t.count == 1)
t = start()
local cancelled = false
t.net = { request = function() return { cancel = function() cancelled = true end } end }
t.host.post("https://venus.web.telegram.org/apiw1", "fixture", function() error("late") end)
t.flow:cancel()
t.reply(success)
assert(cancelled and t.count == 0)
t = start()
t.reply(qr)
t:tick()
t.polled(nil, "private network error")
assert(t.value == "network_error" and not t.timer)
package.loaded["luagram.mtproto"] = original
print("QR login, expiry, migration, two-step verification and cancellation passed")
