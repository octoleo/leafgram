-- Only the MTProto peer is simulated. Exercise LuaGram's real auth API,
-- client, TL encoding and decoding, XTApp clock, timers and update delivery.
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
                assert(q.query.device_model == "LeafGram" and q.query.api_id == 123)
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
    local provider = { api_id = 123, api_hash = ("a"):rep(32), dc = 2,
        key = function(dc, done) done(key(dc)) end }
    for k, v in pairs(options or {}) do provider[k] = v end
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
assert(start({ key = false }).value == "setup_required")
assert(start({ api_hash = "bad" }).value == "setup_required")
assert(start({ key = function() error("sensitive detail") end }).value == "key_unavailable")
assert(start({ key = function(_, done) done(key(4)) end }).value == "key_unavailable")
local bad = key(2)
bad.test = true
assert(start({ key = function(_, done) done(bad) end }).value == "key_unavailable")

local t = start()
assert(t.status == "connecting" and t.query._ == "auth.exportLoginToken" and t.query.api_id == 123)
t.reply(qr)
assert(t.status == "qr" and t.value.url == "tg://login?token=-_8" and t.value.expires == 104)
t:tick()
t.polled({ _ = "updateShort", date = 101, update = scan })
assert(t.status == "connecting" and not t.timer and t.query._ == "auth.exportLoginToken")
t.reply(migrate)
assert(t.dc == 4 and t.query._ == "auth.importLoginToken" and t.query.token == migrate.token)
t.host.salt("12345678")
t.reply(success)
assert(t.status == "authorized" and t.value.dc == 4 and t.value.auth_key == key(4).auth_key)
assert(t.value.salt == "12345678" and not t.value.api_hash)

-- A slow poll must not keep the expired code on screen or race the next export.
t = start()
t.reply(qr)
t:tick()
t:tick()
t:tick(104)
assert(t.status == "connecting" and not t.reply and not t.timer)
t.polled()
assert(t.query._ == "auth.exportLoginToken")
t.reply({ _ = "auth.loginToken", expires = 120, token = "new" })
t:tick()
t.polled({ _ = "updates", date = 105, seq = 0, users = {}, chats = {}, updates = { scan } })
t.reply(success)
assert(t.status == "authorized" and not t.timer)

t = start()
t.now = qr.expires
t.reply(qr)
assert(t.status == "connecting" and t.reply and not t.timer)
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
t.reply(migrate)
assert(t.value == "login_failed")
t = start()
t.reply(nil, "SESSION_PASSWORD_NEEDED")
assert(t.value == "password_required" and not t.reply)

-- A computer handoff requires proof of the signed-in user on the reader.
t = start({computer = true})
t.reply(migrate)
t.reply(nil, "SESSION_PASSWORD_NEEDED")
assert(t.status == "password" and t.requested == 4 and not t.timer and not t.polled and not t.reply)
t.value:resume()
assert(t.query._ == "users.getUsers" and t.query.id[1]._ == "inputUserSelf")
t.flow:resume() -- duplicated press cannot trigger another request
t.reply(nil, "AUTH_KEY_UNREGISTERED")
assert(t.status == "password")
t.flow:resume()
t.reply({auth.user})
assert(t.status == "authorized" and t.value.dc == 4)

t = start({computer = true})
t.reply(nil, "SESSION_PASSWORD_NEEDED")
t.flow:resume()
t.reply({{ _ = "user", id = tl.long("12") }})
assert(t.status == "error")
t = start({computer = true})
t.reply(nil, "SESSION_PASSWORD_NEEDED")
t.flow:cancel()
t.flow:resume()
assert(not t.reply)

-- A native host can instead supply a verified SRP implementation.
t = start({ api_hash = false, auth = function(c) return c:auth(hash) end,
    proof = function(p)
        return { _ = "inputCheckPasswordSRP", srp_id = p.srp_id, A = "fixture", M1 = "fixture" }
    end })
assert(t.query.api_hash == hash)
t.reply(nil, "SESSION_PASSWORD_NEEDED")
assert(t.query._ == "account.getPassword")
local unknown = { _ = "passwordKdfAlgoUnknown" }
local params = { _ = "account.password", has_password = true, current_algo = unknown,
    srp_B = "fixture", srp_id = tl.long("8"), new_algo = unknown,
    new_secure_algo = { _ = "securePasswordKdfAlgoUnknown" }, secure_random = "fixture" }
t.reply(params)
assert(t.query._ == "auth.checkPassword" and t.query.password.srp_id == tl.long("8"))
t.reply(auth)
assert(t.status == "authorized")
t = start({ proof = function() error("private") end })
t.reply(nil, "SESSION_PASSWORD_NEEDED")
t.reply(params)
assert(t.value == "login_failed" and not t.reply)

local supply
t = start({ key = function(_, done) supply = done end })
t.flow:cancel()
supply(key(2))
assert(not t.reply and t.count == 1)
t = start()
t.reply(qr)
t:tick()
t.flow:cancel()
t.polled(scan)
assert(not t.timer and not t.reply and t.count == 2)
t = start()
local cancelled = false
t.net = { request = function() return { cancel = function() cancelled = true end } end }
t.host.post("https://venus.web.telegram.org/apiw1", "fixture", function() error("late") end)
t.flow:cancel()
t.reply(success)
assert(cancelled and t.count == 1)
t = start()
t.reply(qr)
t:tick()
t.polled(nil, "private network error")
assert(t.value == "network_error" and not t.timer)
package.loaded["luagram.mtproto"] = original
print("QR login, expiry, migration, two-step verification and cancellation passed")
