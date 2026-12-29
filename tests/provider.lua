-- Test the actual provider with an XTApp boundary that accepts only the exact
-- SHA-256 and AES-GCM inputs produced by the provisioning side of the test.
local provider = dofile("tools/development.lua")
local session = require("luagram.session")
local hash = ("ab"):rep(16)
local private = "leafgram.dev"

local function reader(data, code, key, plain)
    local ctx = {files = {data = data}, input = {}, hash = {}, crypto = {}}
    function ctx.files:size(file)
        assert(file == private)
        return self.data and #self.data
    end
    function ctx.files:read(file, offset, length)
        assert(file == private and offset == 0 and length > 0 and length <= 65536)
        if not self.data then return nil, "not_found" end
        return self.data:sub(1, length)
    end
    function ctx.files:remove(file)
        assert(file == private)
        self.data = nil
        return true
    end
    function ctx.hash:sha256(text)
        if text == "LeafGram unlock v1:" .. code then return key end
        return ("!"):rep(32)
    end
    function ctx.crypto:aes_gcm_decrypt(k, iv, ciphertext, aad)
        if k == key and iv == data:sub(5, 16) and ciphertext == data:sub(17)
            and aad == "LeafGram developer " .. data:sub(1, 4) then return plain end
        return nil, "auth_failed"
    end
    function ctx.input:text(opts, complete)
        assert(opts.secret and opts.max_bytes == 48 and utf8.len(opts.title) and #opts.title <= 64)
        if self.busy then return nil, "busy" end
        self.complete = complete
    end
    function ctx:open(text, saved)
        local access, error_code, finished
        self.input.complete = nil
        provider.open(self, saved, function(value, err)
            assert(not finished)
            finished, access, error_code = true, value, err
        end)
        if self.input.complete then self.input.complete(self, text) end
        assert(finished)
        return access, error_code
    end
    return ctx
end

local function assert_bundle(ctx, code, key, multiple)
    local access = assert(ctx:open(code:upper():sub(1, 8) .. " - " .. code:sub(9)))
    local login = access.login
    assert(access.key == key and login.dc == (multiple and 2 or 4))
    assert(login.api_id == 1234 and login.api_hash == hash)
    for dc = 1, 5 do
        local called
        login.key(dc, function(value, err)
            called = true
            if multiple or dc == 4 then
                assert(value.dc == dc and value.api_id == 1234 and not value.test)
                assert(value.auth_key == string.char(dc):rep(256))
            else
                assert(not value and err == "key_unavailable")
            end
        end)
        assert(called)
    end
    return access
end

-- Python has already authenticated these synthetic bytes using AESGCM. Pass
-- them by pipe so tests never write a key to the terminal or command line.
if arg[1] == "--handoff" then
    local code, key = io.read(26), io.read(32)
    local plain, data = io.read(5 * 266 + 32), io.read("*a")
    local ctx = reader(data, code, key, plain)
    assert(assert_bundle(ctx, code, key, true).cleanup())
    return
end

local function record(dc, api, key, test)
    return session.encode({dc = dc, api_id = api or 1234, auth_key = key or string.char(dc):rep(256), test = test})
end
local function envelope(version, plain)
    return version .. ("i"):rep(12) .. ("c"):rep(#plain) .. ("t"):rep(16)
end

local code, key = ("a"):rep(26), ("K"):rep(32)
local legacy = record(4) .. hash
local old = reader(envelope("LGD1", legacy), code, key, legacy)
assert(assert_bundle(old, code, key, false).cleanup())
assert(not old.files.data)
assert(select(2, old:open(code)) == "missing_file")
local unlocked = assert(old:open(code, true))
assert(unlocked.key == key and not unlocked.login and not unlocked.cleanup)
assert(not provider.unlock_key())

local prefix = record(2) .. record(1) .. record(3) .. record(4)
local plain = prefix .. record(5) .. hash
local data = envelope("LGD2", plain)
local ctx = reader(data, code, key, plain)
assert(select(2, ctx:open(nil)) == "cancelled")
assert(select(2, ctx:open("abcd")) == "locked")
assert(select(2, ctx:open(("z"):rep(26))) == "locked")
ctx.input.busy = true
assert(select(2, ctx:open(code)) == "keyboard_unavailable")
ctx.input.busy = false
local access = assert_bundle(ctx, code, key, true)
assert(ctx.files.data == data)
for _, invalid in ipairs({"LGD3" .. data:sub(5), data .. "x", data:sub(1, -2), data:sub(1, -2) .. "x"}) do
    ctx.files.data = invalid
    assert(select(2, ctx:open(code)) == "locked")
    assert(not access.cleanup() and ctx.files.data == invalid)
end
ctx.files.data = data
assert(access.cleanup() and not ctx.files.data)
assert(access.cleanup())

for _, invalid in ipairs({
    record(2) .. hash, record(5, 1111) .. hash, record(5, nil, nil, true) .. hash,
    record(5, nil, string.char(2):rep(256)) .. hash, record(5, nil, ("\0"):rep(256)) .. hash,
    record(5) .. ("z"):rep(32),
}) do
    local rejected = reader(data, code, key, prefix .. invalid)
    assert(select(2, rejected:open(code)) == "locked" and rejected.files.data == data)
end
print("Single and multi-DC reader setup, migration keys, cleanup and unlock passed")
