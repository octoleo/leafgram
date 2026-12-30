-- Drive the packaged UI and provider with a test registration in memory.
-- Simulate only the device, Telegram and the async crypto job boundaries.
local tl = require("luagram.tl")
local list, add = dofile("tests/support/dialogs.lua")
local key, hash = ("K"):rep(32), ("f"):rep(32)
local user = { _ = "user", self = true, id = tl.long("42") }
local authorization = { _ = "auth.authorization", user = user }
local success = { _ = "auth.loginTokenSuccess", authorization = authorization }
local password = "PRIVATE_TEST_PASSWORD"
local function parameters(id)
    local unknown = { _ = "passwordKdfAlgoUnknown" }
    return {
        _ = "account.password", has_password = true, current_algo = unknown,
        srp_B = ("B"):rep(256), srp_id = tl.long(id or "8"), new_algo = unknown,
        new_secure_algo = { _ = "securePasswordKdfAlgoUnknown" }, secure_random = "fixture",
    }
end

local pending, active
package.loaded.app_registration = {api_id = 123, api_hash = hash, dc = 2}
package.loaded["luagram.authorize"] = {
    create = function(adapter, dc, id, ready)
        assert((dc == 2 or dc == 4) and id == 123 and adapter.now() == 100)
        active.keys = active.keys + 1
        ready({api_id = id, dc = dc, auth_key = string.char(dc):rep(256)})
    end,
    proof = function(_, challenge, entered, ready)
        assert(entered == password and challenge.srp_id ~= active.proved)
        active.proved = challenge.srp_id
        ready({ _ = "inputCheckPasswordSRP", srp_id = challenge.srp_id,
            A = ("A"):rep(256), M1 = ("M"):rep(32) })
    end,
}
package.loaded["luagram.mtproto"] = {new = function(io, session)
    local current = active
    current.transports = current.transports + 1
    assert(session.dc == 2 or session.dc == 4)
    return {
        call = function(_, bytes, done)
            assert(not pending)
            current.calls = current.calls + 1
            assert(not bytes:find(password, 1, true), "cleartext password in an RPC")
            local query = tl.decode(bytes)
            if query._ == "invokeWithLayer" then query = query.query.query end
            pending = {dc = session.dc, query = query, done = done}
        end,
        poll = function(_, done)
            assert(not pending)
            current.scan = function()
                io.update(tl.encode({ _ = "updateLoginToken" }))
                current.scan = nil
                done(true)
            end
        end,
    }
end}
require("index")

local function answer(kind, value, err, dc)
    local req = assert(pending, "no request for " .. kind)
    pending = nil
    assert(req.query._ == kind and req.dc == dc, req.query._)
    req.done(value and tl.encode(value, req.query), err)
end

local function reader()
    local t = {clock = {}, input = {}, storage = {}, device = {model = "x4_classic"},
        state = {}, fonts = {}, package = {}, crypto = {}, random = {}, qr = {}, tasks = {},
        keys = 0, transports = 0, calls = 0}
    function t:invalidate() end
    function t.clock:now() return {epoch_sec = 100, valid = true} end
    function t.device:keep_awake(ms) t.awake = ms end
    function t.device:display() return {dark = false} end
    function t.package:image() end
    function t.input:text(opts, done)
        assert(not t.prompt, "overlapping keyboard prompts")
        t.prompt = opts
        t.submit = function(text)
            t.prompt, t.submit = nil, nil
            done(t, text)
        end
    end
    function t:after(delay, fn)
        assert(not self.tasks[delay])
        local timer = {fn = fn}
        self.tasks[delay] = timer
        function timer:cancel() t.tasks[delay] = nil end
        return timer
    end
    function t:tick(delay)
        local timer = assert(self.tasks[delay])
        timer:cancel()
        timer.fn(self)
    end
    function t.random:bytes(n) return n == 32 and key or ("r"):rep(n) end
    function t.storage:exists(path)
        if path == "session.key" then return self.key ~= nil end
        assert(path == "account.lgs")
        return self.saved ~= nil
    end
    function t.storage:write(path, data)
        if self.full then return nil, "io_error" end
        if path == "session.key" then
            assert(not self.key and data == key)
            self.key = data
            return true
        end
        assert(path == "account.lgs")
        self.saved = data
        return true
    end
    function t.storage:read(path)
        if path == "session.key" then
            if self.key then return self.key end
            return nil, "not_found"
        end
        assert(path == "account.lgs")
        t.reads = (t.reads or 0) + 1
        if self.saved then return self.saved end
        return nil, "not_found"
    end
    function t.crypto:aes_gcm_encrypt(k, _, data, aad)
        assert(k == key and not data:find(password, 1, true))
        assert(not data:find(hash, 1, true), "API hash persisted")
        self.saved, self.aad = data, aad
        return ("c"):rep(#data + 16)
    end
    function t.crypto:aes_gcm_decrypt(k, _, _, aad)
        if k ~= key then return nil end
        assert(aad == self.aad and aad == "Papergram session " .. t.storage.saved:sub(1, 4))
        t.verified = true
        return self.saved
    end
    function t.qr:encode(url)
        assert(url == "tg://login?token=YWJj")
        return {width = 300, height = 300, release = function() t.released = true end}
    end
    function t:press(key_name)
        assert(on_input(self, {type = "key", key = key_name or "ok", phase = "up"}))
    end
    local function noop() end
    local g = {clear = noop, line = noop, polyline = noop, image = noop, circle = noop, rect = noop}
    function g:text_box(_, _, _, _, text)
        assert(not text:find(password, 1, true) and not text:find(hash, 1, true))
        t.drawn[text] = true
    end
    function t:see(text)
        self.drawn = {}
        on_draw(self, g)
        if text == "Sign in" or text == "Link with Telegram" or text == "Telegram password" then
            for label in pairs(self.drawn) do
                assert(not label:find("PIN", 1, true), "Local PIN offered during Telegram sign-in")
            end
        end
        assert(self.drawn[text], text)
    end
    active = t
    return t
end

-- Forget starts a single fresh login. The welcome screen must not expose
-- or poll the token until Sign in, and cannot show a token past its expiry.
do
    local t = reader()
    t.storage.saved = "unreadable"
    function t:save_state() return true end
    function t.storage:remove(path)
        assert(path == "account.lgs")
        self.saved = nil
        return true
    end
    on_load(t)
    t:see("Forget this reader")
    t:press("down")
    t:press()
    t:see("Remove local session")
    assert(t.keys == 0 and not pending)
    t:press("down")
    t:press()
    t:see("Session removed")
    assert(not t.storage.saved and t.keys == 1)
    answer("auth.exportLoginToken", { _ = "auth.loginToken", expires = 110, token = "old" }, nil, 2)
    t:press()
    t:see("Sign in")
    assert(not pending and not next(t.tasks))
    function t.clock:now() return {epoch_sec = 110, valid = true} end
    t:press()
    assert(t.keys == 1 and not next(t.tasks))
    answer("auth.exportLoginToken", { _ = "auth.loginToken", expires = 140, token = "abc" }, nil, 2)
    t:see("Link with Telegram")
    assert(t.tasks[1000])
    t:press("back")
    t:see("Sign in")
    assert(not pending and not next(t.tasks) and t.released)
    on_leave(t)
end

local function scan()
    local t = reader()
    on_load(t)
    t:see("Sign in")
    assert(pending.query._ == "auth.exportLoginToken" and t.keys == 1 and t.transports == 1)
    assert(not t.storage.key and not t.storage.saved and not t.awake)
    t:press()
    assert(t.keys == 1 and t.transports == 1)
    assert(not t.prompt and pending.query.api_id == 123 and pending.query.api_hash == hash)
    assert(t.awake == 300000)
    answer("auth.exportLoginToken", { _ = "auth.loginToken", expires = 125, token = "abc" }, nil, 2)
    t:see("Link with Telegram")
    assert(t.storage.key == key and not t.storage.saved)
    t:tick(1000)
    t.scan()
    assert(t.released)
    return t
end

local function linked(t, dc)
    assert(t.awake == 0 and not next(t.state) and not t.prompt)
    assert(t.verified and t.storage.saved:sub(1, 4) == "LGS2" and t.reads == 1)
    assert(t.keys == (dc == 2 and 1 or 2) and t.transports == t.keys, "login socket replaced")
    local keys = t.keys
    function t:save_state() return true end
    t.widget = {}
    function t.widget:publish(id, view) assert(id=="latest"); t.tile = view; return true end
    function t.widget:clear(id) assert(id=="latest"); t.tile = nil; return true end
    local page = list()
    add(page, 1, 95)
    page.users[2] = {_ = "user", self = true, id = tl.long("42"), first_name = "Reader"}
    answer("messages.getDialogs", page, nil, dc)
    t:see("Person 1")
    assert(t.tile.title=="1 unread" and t.tile.body=="" and not t.state.widgetPreview)
    t:press("up")
    t:press()
    t:see("Settings")
    t:see("Exit")
    assert(not t.drawn["Test connection"])
    assert(not t.drawn["Lock Papergram"])
    t:see("About & support")
    t:see("Widget previews")
    t.device.lock_timer = true
    t.lockscreen = {
        is_default = function() return false end,
        set_default = function() error("Settings requested a lock screen change") end,
    }
    for _, enabled in ipairs({false, true}) do
        t:press("down")
        t:press()
        t:see("Settings")
        assert(require("standby").enabled(t) == enabled)
    end
    t:press("down")
    t:press("down")
    t:press()
    t:see("Enable previews")
    assert(t.tile.body=="" and not t.state.widgetPreview)
    t:press("down")
    t:press()
    t:see("Settings")
    assert(t.tile.body=="Message 1" and t.state.widgetPreview)
    t:press("up")
    t:press("up")
    t:press()
    t:see("Report an issue")
    t:press("back")
    t:see("Settings")
    t:press()
    assert(t.state.reverseScroll)
    t:press("back")
    answer("messages.getDialogs", page, nil, dc)
    t:see("Person 1")
    -- A new chat arrives on the foreground timer, with no tap or menu.
    t:tick(12000)
    add(page, 2, 99)
    answer("messages.getDialogs", page, nil, dc)
    t:see("Person 2")
    -- Back exits immediately. Reopening refreshes the inbox once without
    -- showing a welcome button or starting another QR exchange.
    function t:quit() self.exited = true end
    local calls, saved = t.calls, t.storage.saved
    t:press("back")
    assert(t.exited and not t.prompt and not pending and t.storage.saved == saved)
    on_leave(t)
    assert(not next(t.tasks))
    t.exited = false
    t.launch = {source = "widget", widget = "latest"}
    on_load(t)
    assert(not t.exited and not t.prompt and t.keys == keys and t.transports == keys + 1)
    assert(t.calls == calls + 1)
    answer("messages.getDialogs", page, nil, dc)
    t:see("Person 2")
    assert(not pending and t.calls == calls + 1)
    assert(t.tile.body=="Message 2" and t.state.widgetPreview)
    t:tick(12000)
    answer("messages.getDialogs", nil, "SESSION_REVOKED", dc)
    t:see("Session expired")
    assert(not t.tile and not next(t.tasks))
    on_leave(t)
end

-- A protected session must remain offline until the Classic keypad accepts
-- the local PIN. Exercise the actual vault and the registered app callbacks.
local function protected_restart()
    local t, vault = reader(), require("vault")
    t.hash = {}
    function t.hash:hmac_sha256(k, data)
        if k == key then return ("D"):rep(32) end
        assert(k == ("D"):rep(32))
        return data:rep(8)
    end
    function t:save_state() return true end
    assert(t.storage:write("session.key", key))
    assert(vault.seal(t, {api_id=123, dc=2, auth_key=("A"):rep(256)}, key))
    local enable = assert(vault.authorize_pin(t, key))
    assert(enable("1111"))
    t.launch = {source = "widget", widget = "latest"}
    on_load(t)
    t:see("Unlock")
    assert(not pending and not t.prompt and t.transports == 0)
    t:press()
    t:see("Enter PIN")
    local function enter(first)
        if first == 2 then t:press("down") end
        for _=1,4 do t:press() end
        for _=1,first+2 do t:press("up") end -- wrap to Submit
        t:press()
    end
    enter(2)
    t:see("Incorrect PIN. Try again.")
    assert(not pending and t.transports == 0 and t.keys == 0)
    enter(1)
    assert(t.calls == 1 and t.transports == 1 and t.keys == 0)
    local page = list()
    page.users[1] = {_ = "user", self = true, id = tl.long("42"), first_name = "Reader"}
    answer("messages.getDialogs", page, nil, 2)
    t:see("Reader")
    assert(not pending)
    on_leave(t)
end

local function challenge(migrate)
    local t = scan()
    if migrate then
        answer("auth.exportLoginToken", { _ = "auth.loginTokenMigrateTo", dc_id = 4, token = "new" }, nil, 2)
        assert(pending.query.token == "new")
        answer("auth.importLoginToken", nil, "SESSION_PASSWORD_NEEDED", 4)
    else
        answer("auth.exportLoginToken", nil, "SESSION_PASSWORD_NEEDED", 2)
    end
    assert(t.prompt.title == "Telegram password" and t.prompt.secret == true)
    assert(not pending and not t.storage.saved and not t.proved and not next(t.tasks))
    return t
end

local function submit(t, dc, challenge_id)
    local previous = t.proved
    t.submit(password)
    assert(t.proved == previous and not t.prompt)
    local params = parameters(challenge_id)
    answer("account.getPassword", params, nil, dc)
    local check = pending.query.password
    assert(t.proved == params.srp_id and check._ == "inputCheckPasswordSRP" and check.srp_id == t.proved)
    assert(check.A == ("A"):rep(256) and check.M1 == ("M"):rep(32))
    assert(not t.storage.saved and not next(t.state))
end

-- A regular scan opens Chats directly without any text prompt.
local t = scan()
answer("auth.exportLoginToken", success, nil, 2)
assert(not t.proved)
linked(t, 2)
protected_restart()

-- Two-step verification stays on the reader, including on the migrated DC.
t = challenge(true)
submit(t, 4)
answer("auth.checkPassword", nil, "PASSWORD_HASH_INVALID", 4)
assert(t.prompt.secret and not pending and not t.storage.saved)
submit(t, 4, "9")
answer("auth.checkPassword", authorization, nil, 4)
linked(t, 4)

-- A cancelled challenge must never request a proof or leave a timer running.
t = challenge(false)
t.submit(nil)
assert(not pending and not t.proved and not t.storage.saved and not next(t.tasks))
on_leave(t)

-- A delayed challenge after the app closes must not generate or submit a proof.
t = challenge(false)
t.submit(password)
on_leave(t)
answer("account.getPassword", parameters(), nil, 2)
assert(not pending and not t.proved and not t.storage.saved and not next(t.tasks))

-- Refuse an authorization for a user other than self after either path.
local invalid = { _ = "auth.authorization", user = { _ = "user", id = tl.long("57") } }
local function refused(t)
    t:see("Could not link")
    assert(not pending and not t.verified and not t.storage.saved and not next(t.tasks))
    assert(not t.drawn["Chats"] and not next(t.state))
    on_leave(t)
end

t = scan()
answer("auth.exportLoginToken", { _ = "auth.loginTokenSuccess", authorization = invalid }, nil, 2)
refused(t)

t = challenge(false)
submit(t, 2)
answer("auth.checkPassword", invalid, nil, 2)
refused(t)

t = scan()
t.storage.full = true
answer("auth.exportLoginToken", success, nil, 2)
t:see("Session not saved")
assert(not t.storage.saved and not pending)
on_leave(t)
print("Offline reader QR and password flow, identity checks, restart, refresh, revocation and full storage passed")
