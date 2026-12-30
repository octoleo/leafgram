-- Run the same release registration on isolated installations. Exercise the
-- real entry point, provider, vault, LuaGram auth and TL codec. Only device
-- primitives, expensive crypto jobs and Telegram transport are doubles.
local tl = require("luagram.tl")
local list, add = dofile("tests/support/dialogs.lua")
local registration = {api_id = 123, api_hash = ("f"):rep(32), dc = 2}
if arg[1] == "--packaged" then
    assert(require("app_registration").api_hash == registration.api_hash)
else
    package.loaded.app_registration = registration
end

local profiles = {
    {model = "x4_pro", width = 480, height = 800, pointer = true, keyboard = 340},
    {model = "x4_classic", width = 480, height = 800, pointer = false, keyboard = 0},
    {model = "x4_neo", width = 552, height = 768, pointer = true, keyboard = 394},
    {model = "x6", width = 758, height = 1024, pointer = true},
    -- The SDK omits Ultra geometry. Exercise a representative portrait
    -- viewport with a bezel, without assuming physical panel dimensions.
    {model = "x4_ultra", width = 688, height = 1144, pointer = true,
        occlusion = {left = 11, top = 20, right = 23, bottom = 29}},
}

local active, pending
local password, srp_id = "fixture-password", tl.long("8")
package.loaded["luagram.authorize"] = {
    create = function(_, dc, id, ready)
        assert(dc == registration.dc and id == registration.api_id)
        assert(not active.started, "Key exchange repeated after restart")
        active.started = true
        ready({api_id = id, dc = dc, auth_key = active.auth_key})
    end,
    proof = function(_, params, entered, ready)
        assert(active.challenge and params.srp_id == srp_id and entered == password)
        ready({_ = "inputCheckPasswordSRP", srp_id = srp_id, A = ("A"):rep(256), M1 = ("M"):rep(32)})
    end,
}
package.loaded["luagram.mtproto"] = {new = function(io, session)
    assert(session.auth_key == active.auth_key and session.api_id == registration.api_id)
    return {
        call = function(_, bytes, done)
            assert(not pending and not bytes:find(password, 1, true))
            local query = tl.decode(bytes)
            if query._ == "invokeWithLayer" then query = query.query.query end
            pending = {query = query, done = done}
        end,
        poll = function(_, done)
            assert(active.scanned)
            io.update(tl.encode({_ = "updateLoginToken"}))
            active.host = io
            done(true)
        end,
    }
end}
require("index")

local function answer(method, result, err)
    local req = assert(pending, "No request for " .. method)
    pending = nil
    assert(req.query._ == method, req.query._)
    if method == "auth.exportLoginToken" then
        assert(req.query.api_id == registration.api_id and req.query.api_hash == registration.api_hash)
    elseif method == "auth.checkPassword" then
        assert(req.query.password._ == "inputCheckPasswordSRP" and req.query.password.srp_id == srp_id)
    end
    req.done(result and tl.encode(result, req.query), err)
end

local function noop() end
local function reader(profile, seed)
    local files, timers = {}, {}
    local w, h, edge = profile.width, profile.height, profile.occlusion or {}
    local t = {
        device = {model = profile.model, keep_awake = noop}, screen = profile,
        input = {pointer = profile.pointer, keyboard_h = profile.keyboard},
        clock = {}, storage = {}, random = {}, crypto = {}, qr = {}, fonts = {}, state = {},
        package = {image = noop}, invalidate = noop, auth_key = seed:rep(256),
    }
    t.device.lock_timer = true
    t.lockscreen = {
        is_default = function() return false end,
        set_default = function() t.asked = true end,
    }
    function t:save_state() return true end
    function t.clock:now() return {valid = true, epoch_sec = 100} end
    function t.device:display() return {dark = false} end
    function t:after(ms, fn)
        assert(not timers[ms])
        timers[ms] = fn
        return {cancel = function() timers[ms] = nil end}
    end
    function t:scan()
        assert(self.code and self.displayed and not self.scanned)
        self.scanned = true
        local tick = assert(timers[1000])
        timers[1000] = nil
        tick(self)
    end
    function t.qr:encode(text, opts)
        assert(text == "tg://login?token=YWJj" and not t.code, "Unexpected QR code")
        t.code = {width = opts.size, height = opts.size, release = noop}
        return t.code
    end
    function t.input:text(opts, done)
        assert(t.scanned and t.challenge and not t.submit, "Unexpected setup prompt")
        assert(opts.secret and opts.title == "Telegram password")
        t.submit = done
    end
    function t.random:bytes(n)
        if n == 32 then
            assert(not t.key, "Regenerated an installation key")
            t.key = ("key" .. seed):rep(8)
            return t.key
        end
        return ("r"):rep(n)
    end
    function t.storage:exists(path) return files[path] ~= nil end
    function t.storage:read(path)
        if files[path] then return files[path] end
        return nil, "not_found"
    end
    function t.storage:write(path, bytes)
        if path == "session.key" then
            assert(not files[path] and bytes == t.key)
        else
            assert(path == "account.lgs" and t.scanned and bytes:sub(1, 4) == "LGS2")
        end
        files[path] = bytes
        return true
    end
    function t.crypto:aes_gcm_encrypt(key, nonce, plain, aad)
        assert(key == files["session.key"] and not plain:find(registration.api_hash, 1, true))
        self.nonce, self.plain, self.aad = nonce, plain, aad
        self.ciphertext = ("c"):rep(#plain + 16)
        return self.ciphertext
    end
    function t.crypto:aes_gcm_decrypt(key, nonce, ciphertext, aad)
        assert(key == t.key and nonce == self.nonce and ciphertext == self.ciphertext and aad == self.aad)
        return self.plain
    end
    function t:see(label)
        local shown = {}
        local g = {clear = noop, line = noop, rect = noop, circle = noop, polyline = noop}
        local function bounds(x, y, width, height)
            assert(width > 0 and height > 0 and x >= (edge.left or 0) and y >= (edge.top or 0))
            assert(x + width <= w - (edge.right or 0) and y + height <= h - (edge.bottom or 0))
        end
        function g:image(image, x, y)
            assert(image == t.code)
            bounds(x, y, image.width, image.height)
            t.displayed = true
        end
        function g:text_box(x, y, width, height, text)
            bounds(x, y, width, height)
            shown[text] = true
        end
        on_draw(self, g)
        assert(shown[label], label)
    end
    return t
end

local user = {_ = "user", self = true, id = tl.long("42"), first_name = "Reader"}
local function inbox(t)
    local page = list()
    add(page, 1, 95)
    page.users[2] = user
    answer("messages.getDialogs", page)
    t:see("Person 1")
    assert(not pending and t.storage:exists("account.lgs"))
    assert(not t.asked, "Opening the inbox requested a lock screen change")
    assert(require("standby").enabled(t) and not t.state.luagram_standby)
    on_leave(t)
end

local function link(t, two_step)
    active = t
    on_load(t)
    t:see("Sign in")
    assert(t.started and not t.key and pending.query._ == "auth.exportLoginToken")
    local code = {_ = "auth.loginToken", expires = 125, token = "abc"}
    -- Tap both before and after the background request completes.
    if not two_step then answer("auth.exportLoginToken", code) end
    t:see("Sign in")
    assert(not t.code and not t.submit)
    local event = t.input.pointer and {type = "pointer", phase = "up", gesture = "tap",
        x = t.screen.width // 2, y = t.screen.height * 3 // 4}
        or {type = "key", phase = "up", key = "ok"}
    assert(on_input(t, event))
    if two_step then
        t:see("Checking Telegram…")
        answer("auth.exportLoginToken", code)
    end
    assert(not pending)
    t:see("Link with Telegram")
    assert(not t.storage:exists("account.lgs") and not t.submit)
    t:scan()
    t:see("Signing in…")
    local authorization = {_ = "auth.authorization", user = user}
    if two_step then
        t.challenge = true
        answer("auth.exportLoginToken", nil, "SESSION_PASSWORD_NEEDED")
        assert(t.submit and not t.storage:exists("account.lgs"))
        t:see("Telegram password")
        t.submit(t, password)
        local algo = {_ = "passwordKdfAlgoUnknown"}
        answer("account.getPassword", {
            _ = "account.password", has_password = true, current_algo = algo,
            srp_B = ("B"):rep(256), srp_id = srp_id, new_algo = algo,
            new_secure_algo = {_ = "securePasswordKdfAlgoUnknown"}, secure_random = "fixture",
        })
        answer("auth.checkPassword", authorization)
    else
        answer("auth.exportLoginToken", {_ = "auth.loginTokenSuccess", authorization = authorization})
    end
    assert(not t.host.update, "QR listener must stop before opening chats")
    inbox(t)
end

local devices, keys = {}, {}
for _, profile in ipairs(profiles) do
    for _, two_step in ipairs({false, true}) do
        local t = reader(profile, string.char(65 + #devices))
        link(t, two_step)
        assert(t.key and not keys[t.key], "The same session key was used by multiple installations")
        keys[t.key] = true
        devices[#devices + 1] = t
    end
end
for _, t in ipairs(devices) do
    active = t
    assert(t.storage:read("session.key") == t.key)
    on_load(t)
    inbox(t) -- The first RPC after a restart must already be getDialogs.
end
print("Five reader profiles, Telegram QR with and without two-step verification, and isolated restore passed")
