-- Real entry point, navigation, provider and vault. Stub the phone exchange
-- and all host operations. No network or Telegram credentials are used.
local function noop() end
local origin = "https://pair.example.org"
local registration = {api_id = 123, api_hash = ("a"):rep(32), dc = 2}
local session = {api_id = 123, dc = 4, auth_key = ("k"):rep(256)}
local starts, direct = 0, 0
package.loaded.phone_config = {url = origin, relay = origin}
package.loaded.app_registration = registration
package.loaded.login = {
    configured = function(r) return r == registration end,
    start = function(ctx, reg, notify)
        assert(reg == registration and notify, "standalone login prewarmed before user choice")
        direct = direct + 1
        return {cancel = function() ctx.direct_cancelled = true end}
    end,
}
package.loaded.phone_login = {start = function(ctx, reg, events)
    starts = starts + 1
    assert(reg == registration)
    ctx.events = events
    events("pair", ctx.url or origin .. "/#private-fixture")
    return {cancel = function()
        assert(not ctx.cancelled)
        ctx.cancelled = true
        events("error", "cancelled") -- may be synchronous
    end}
end}
package.loaded.chats = {open = function(ctx, ui, client)
    assert(client == ctx.client)
    assert(ctx.storage:exists("account.lgs") and ctx.verified, "inbox before vault verification")
    ctx.opened = true
end}
require("index")

local function reader(pointer)
    local files = {}
    local t = {
        state = {}, storage = {}, package = {image = noop}, invalidate = noop,
        device = {model = pointer and "x4_pro" or "x4_classic", display = function() return {} end},
        screen = {width = 480, height = 800}, input = {pointer = pointer},
        fonts = {}, random = {}, crypto = {}, qr = {}, files = files,
        client = {io = {now = function() return 100 end}},
    }
    function t.client.io.close() t.closed = true end
    function t.input:text() error("Phone sign-in must never request a password here") end
    function t.storage:exists(path) return files[path] ~= nil end
    function t.storage:read(path) return files[path], "not_found" end
    function t.storage:write(path, bytes)
        assert(not files[path], "overwrote existing file")
        files[path] = bytes
        return true
    end
    function t.random:bytes(n) return ("r"):rep(n) end
    function t.crypto:aes_gcm_encrypt(key, nonce, plain, aad)
        assert(key == files["session.key"] and not plain:find(registration.api_hash, 1, true))
        self.nonce, self.plain, self.aad = nonce, plain, aad
        return ("c"):rep(#plain + 16)
    end
    function t.crypto:aes_gcm_decrypt(key, nonce, encrypted, aad)
        assert(key == files["session.key"] and self.nonce == nonce and self.aad == aad)
        assert(encrypted == ("c"):rep(#self.plain + 16))
        t.verified = true
        return self.plain
    end
    function t.qr:encode(url, opts)
        if t.qr_failure then error("image limit") end
        local image = {width = opts.size, height = opts.size, url = url}
        function image:release() assert(not self.released); self.released = true end
        t.image = image
        return image
    end
    function t:see(expected)
        local text = {}
        local g = {clear = noop, line = noop, rect = noop, polyline = noop}
        function g:text_box(x, y, w, h, s, opts)
            assert(x >= 0 and y >= 0 and x + w <= 480 and y + h <= 800)
            assert(not s:find("private-fixture", 1, true))
            if t.pair_body and t.pair_body == s then
                assert(opts.wrap == "char" and opts.font == t.fonts.small)
                assert(h >= t.body_height and w == 432, "trusted site name clipped")
                t.saw_host = true
            end
            text[#text + 1] = s
        end
        function g:image(image, x, y)
            assert(image == t.image and not image.released)
            assert(x >= 0 and y >= 0 and x + image.width <= 480 and y + image.height <= 800)
        end
        on_draw(self, g)
        local rendered = table.concat(text, "\n")
        assert(rendered:find(expected, 1, true), rendered .. " missing " .. expected)
    end
    function t:press(key)
        assert(on_input(self, {type = "key", phase = "up", key = key}))
    end
    function t:choose(y, second)
        if pointer then
            assert(on_input(self, {type = "pointer", phase = "up", x = 230, y = y, gesture = "tap"}))
        else
            if second then self:press("down") end
            self:press("ok")
        end
    end
    function t:assist()
        self:choose(530)
        self:see("pair.example.org")
        local image = self.image
        assert(image.url == origin .. "/#private-fixture")
        self.events("confirm", "001234", function() self.confirmed = true end)
        self:see("001234")
        assert(image.released and not self.confirmed)
        self:choose(680, true)
        assert(self.confirmed)
        self:see("001234") -- still comparable until the phone confirms
        self.events("preparing")
        self:see("Checking Telegram")
        self.events("qr", {url = "tg://login?token=YWJj"})
        self:see("same browser tab")
        assert(self.image.url == "tg://login?token=YWJj")
    end
    local before = starts
    on_load(t)
    t:see("Sign in")
    t:choose(600)
    t:see("Sign in with phone")
    t:see("Use reader only")
    assert(not next(files) and starts == before)
    return t
end

for _, pointer in ipairs({false, true}) do
    local t = reader(pointer)
    t:assist()
    t.events("signing_in")
    assert(t.image.released)
    if pointer then
        t.events("password")
        t:see("two-step verification")
    end
    t.events("confirm_account", "Reader test", function() t.events("authorized", session, t.client) end)
    t:see("Reader test")
    assert(not t.files["account.lgs"])
    t:choose(680, true)
    assert(t.opened and not t.closed and not t.cancelled)
    t.events("error", "uncertain")
    on_leave(t)
    assert(t.closed and not t.cancelled)

    t = reader(pointer)
    t:assist()
    t:choose(680) -- cancel with a potentially scanned Telegram QR
    t:see("If you approved this sign-in")
    t.events("authorized", session, t.client)
    assert(t.cancelled and not t.files["account.lgs"] and t.image.released)
    on_leave(t)

    t = reader(pointer)
    t:choose(600, true)
    t:see("Checking Telegram")
    on_leave(t)
    assert(t.direct_cancelled)
end
assert(direct == 2)

-- The longest supported origin must be legible in full, even if the
-- instructions select a taller system font and the hostname has no spaces.
for _, pointer in ipairs({false, true}) do
    local long = "https://" .. ("w"):rep(60) .. "." .. ("m"):rep(39) .. ".workers.dev"
    assert(#long == 120)
    package.loaded.phone_config.url = long
    local t = reader(pointer)
    t.url, t.fonts.small = long .. "/#private-fixture", {}
    function t.fonts.small:layout(text, width, _, opts)
        assert(opts.wrap == "char" and text:find(long:sub(9), 1, true))
        local columns, lines = width // 20, 0
        for line in text:gmatch("[^\n]+") do
            lines = lines + (utf8.len(line) + columns - 1) // columns
        end
        t.body_height = lines * 24 + (lines - 1) * opts.line_gap
        t.pair_body = text
        return lines, t.body_height, #text
    end
    t:choose(530)
    t:see(long:sub(9))
    assert(t.saw_host and t.image.width < 312 and t.image.width >= 243)
    on_leave(t)
    assert(t.cancelled and t.image.released)
    package.loaded.phone_config.url = origin
end

local t = reader(false)
t:press("ok")
t.events("confirm", "123456", function() error("Default selection accepted pairing") end)
t:press("ok")
assert(t.cancelled and not t.files["account.lgs"])
t:see("Your chat on paper.")
on_leave(t)

for _, reason in ipairs({"expired", "network_error", "invalid_clock", "login_failed", "uncertain"}) do
    t = reader(false)
    t:press("ok")
    t.events("error", reason)
    t:see(({expired = "Pairing expired", network_error = "No connection", invalid_clock = "Check the date",
        login_failed = "Telegram could not confirm", uncertain = "If you approved"})[reason])
    assert(t.cancelled and not t.files["account.lgs"])
    on_leave(t)
end

for _, url in ipairs({origin .. ".invalid/#private-fixture", origin .. "/#private-fixture"}) do
    t = reader(false)
    t.url = url
    t.qr_failure = url == origin .. "/#private-fixture"
    t:press("ok")
    t:see("QR unavailable")
    assert(t.cancelled and not t.image)
    on_leave(t)
end

t = reader(false)
t:press("ok")
t.events("qr", {url = "https://pair.example.org/other"})
t:see("QR unavailable")
assert(t.cancelled and t.image.released)
on_leave(t)

t = reader(false)
t:assist()
t.events("authorized", session, t.client) -- no user confirmation
t:see("Session not saved")
assert(t.closed and not t.opened and not t.files["account.lgs"])
on_leave(t)

t = reader(false)
t:assist()
t.events("confirm_account", "Test", function() t.events("authorized", session, t.client) end)
t.files["account.lgs"] = "existing record"
t:choose(680, true)
t:see("Session not saved")
assert(t.closed and not t.opened and t.files["account.lgs"] == "existing record")
on_leave(t)
print("Phone sign-in UI, confirmation, cancellation, QR handling and vault guard passed on Pro and Classic profiles")
