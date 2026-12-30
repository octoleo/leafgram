-- A missing registration must be detected before starting authorization.
-- Simulated storage and entropy are the only inputs besides the app build.
local provider = require("provider")
local function new(seed)
    local t = {storage = {}, random = {}, state = {}, writes = 0}
    function t.storage:exists(name)
        assert(name == "session.lgs")
        if t.fault == "exists" then return nil, "io_error" end
        return t.saved == true
    end
    function t.storage:read(name)
        assert(name == "session.key")
        if t.fault == "read" then return nil, "io_error" end
        if not t.key then return nil, "not_found" end
        return t.key
    end
    function t.storage:write(name, bytes)
        assert(name == "session.key" and not t.key)
        t.writes = t.writes + 1
        if t.fault == "write" then return nil, "io_error" end
        if t.fault ~= "lost" then t.key = bytes end
        return true
    end
    function t.random:bytes(n)
        assert(n == 32)
        if t.fault == "entropy" then return nil end
        return seed:rep(n)
    end
    function t:open(saved, expected)
        local called, access
        provider.open(self, saved, function(value, err)
            assert(not called and err == expected)
            called, access = true, value
        end)
        assert(called and not next(self.state))
        return access
    end
    return t
end

local a, b = new("a"), new("b")
local hash = ("a2"):rep(16)
for _, registration in ipairs({{}, {api_id = -1, api_hash = hash, dc = 2},
    {api_id = 1, api_hash = "invalid", dc = 2}, {api_id = 1, api_hash = hash, dc = 0}}) do
    package.loaded.app_registration = registration
    assert(not a:open(false, "setup_required") and a.writes == 0)
end
package.loaded.app_registration = {api_id = 123, api_hash = hash, dc = 2}
local first, second = a:open(false), b:open(false)
assert(first.login == second.login and first.login.api_id == 123 and first.login.api_hash == hash)
assert(first.key ~= second.key and a:open(false).key == first.key and a.writes == 1)
a.saved = true
local restored = a:open(true)
assert(restored.key == first.key and not restored.login)
a.lock = {}
assert(not a:open(true, "inactive") and not a:open(false, "inactive"))
assert(provider.unlock_key(a) == first.key)
local missing = new("x")
missing.saved = true
assert(not missing:open(true, "locked") and not provider.unlock_key(missing))
assert(not missing:open(false, "invalid_key") and missing.writes == 0)
for _, fault in ipairs({"exists", "read", "write", "lost", "entropy"}) do
    local t = new("x")
    t.fault = fault
    assert(not t:open(false, "invalid_key") and not t.key)
end
for _, damaged in ipairs({"", "short", ("\0"):rep(32), ("X"):rep(33)}) do
    local t = new("x")
    t.key = damaged
    assert(not t:open(false, "invalid_key") and not provider.unlock_key(t) and t.writes == 0)
end
assert(not new("\0"):open(false, "invalid_key"))
print("One app registration, separate durable session keys, storage failures and standby passed")
