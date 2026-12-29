-- Exercise the packaged entry point through two realistic login paths and
-- a restart. Replace only MTProto I/O, the hardware and its secure primitives.
local tl = require("luagram.tl")
local list, add = dofile("tests/support/dialogs.lua")
local code, key = ("a"):rep(26), ("K"):rep(32)
local user = { _ = "user", self = true, id = tl.long("42") }
local pending, active
package.loaded["luagram.mtproto"] = {new = function(io, session)
    local current = active
    assert(session.dc == 2 or session.dc == 4)
    return {
        call = function(_, bytes, done)
            assert(not pending)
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
    local t = {clock = {}, input = {}, files = {}, storage = {}, device = {model = "x4_classic"},
        state = {}, fonts = {}, package = {}, hash = {}, crypto = {}, random = {}, qr = {}, tasks = {}}
    function t:invalidate() end
    function t.clock:now() return {epoch_sec = 100, valid = true} end
    function t.device:keep_awake(ms) t.awake = ms end
    function t.device:display() return {dark = false} end
    function t.package:image() end
    function t.input:text(opts, done)
        assert(opts.secret)
        t.submit = function(text) done(t, text) end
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
    local raw = {}
    for _, dc in ipairs({2, 1, 3, 4, 5}) do
        raw[#raw + 1] = require("luagram.session").encode({
            api_id = 123, auth_key = string.char(dc):rep(256), dc = dc,
        })
    end
    local plain = table.concat(raw) .. ("f"):rep(32)
    local transfer = "LGD2" .. ("n"):rep(12) .. ("z"):rep(#plain + 16)
    function t.files:size() return transfer and #transfer end
    function t.files:read() return transfer end
    function t.files:remove()
        assert(t.verified, "transfer removed before vault readback")
        transfer = nil
        return true
    end
    function t.hash:sha256(text)
        return text == "LeafGram unlock v1:" .. code and key or ("x"):rep(32)
    end
    function t.random:bytes(n) return ("r"):rep(n) end
    function t.storage:exists() return self.saved ~= nil end
    function t.storage:write(_, data)
        if self.full then return nil, "io_error" end
        self.saved = data
        return true
    end
    function t.storage:read() return self.saved end
    function t.crypto:aes_gcm_encrypt(k, _, data)
        assert(k == key)
        self.saved = data
        return ("c"):rep(#data + 16)
    end
    function t.crypto:aes_gcm_decrypt(k, _, _, aad)
        if k ~= key then return nil end
        if aad == "LeafGram developer LGD2" then return plain end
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
    function g:text_box(_, _, _, _, text) t.drawn[text] = true end
    function t:see(text)
        self.drawn = {}
        on_draw(self, g)
        assert(self.drawn[text], text)
    end
    active = t
    return t
end

local function scan()
    local t = reader()
    on_load(t)
    t:see("Link with Telegram")
    t:press()
    t.submit(code)
    assert(t.awake == 300000)
    answer("auth.exportLoginToken", { _ = "auth.loginToken", expires = 125, token = "abc" }, nil, 2)
    t:see("Link with Telegram")
    t:tick(1000)
    t.scan()
    assert(t.released)
    return t
end

local function linked(t, dc)
    assert(t.awake == 0 and not t.files:size() and not next(t.state))
    local page = list()
    add(page, 1, 95)
    answer("messages.getDialogs", page, nil, dc)
    t:see("Person 1")
    -- A new chat arrives on the foreground timer, with no tap or menu.
    t:tick(12000)
    add(page, 2, 99)
    answer("messages.getDialogs", page, nil, dc)
    t:see("Person 2")
    on_leave(t)
    assert(not next(t.tasks))
    on_load(t)
    t:see("Unlock chats")
    t:press()
    t.submit(code)
    answer("messages.getDialogs", page, nil, dc)
    t:see("Person 2")
    t:tick(12000)
    answer("messages.getDialogs", nil, "SESSION_REVOKED", dc)
    t:see("Session expired")
    assert(not next(t.tasks))
    on_leave(t)
end

local t = scan()
local success = { _ = "auth.loginTokenSuccess", authorization = { _ = "auth.authorization", user = user } }
answer("auth.exportLoginToken", success, nil, 2)
linked(t, 2)

t = scan()
answer("auth.exportLoginToken", { _ = "auth.loginTokenMigrateTo", dc_id = 4, token = "new" }, nil, 2)
answer("auth.importLoginToken", nil, "SESSION_PASSWORD_NEEDED", 4)
t:see("Finish on your computer")
assert(not pending and not next(t.tasks) and t.state.pending_link.dc == 4)
on_leave(t)
on_load(t)
t:press()
t.submit(code)
t:see("Finish on your computer")
assert(not pending)
t:press()
answer("users.getUsers", nil, "AUTH_KEY_UNREGISTERED", 4)
t:see("Finish on your computer")
t:press()
answer("users.getUsers", {user}, nil, 4)
linked(t, 4)

t = scan()
t.storage.full = true
answer("auth.exportLoginToken", success, nil, 2)
t:see("Session not saved")
assert(t.files:size() and not t.storage.saved and not pending)
on_leave(t)
print("Reader QR with and without two-step verification, resume, live refresh, revocation and full storage passed")
