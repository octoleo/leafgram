-- Each wake gets a new context. Only the summary survives sleep.
local key = string.rep("K", 32)
local unlocks, available = 0, false
package.loaded.provider = { unlock_key = function()
    unlocks = unlocks + 1
    if available then return key end
    return nil, "key_unavailable"
end }
package.loaded.vault = { exists = function() return true end, load = function(_, k)
    assert(k == key)
    return { api_id = 42, dc = 3, auth_key = string.rep("A", 256) }
end }
local standby = require("standby")
local state = {}
local app = { state = state, lockscreen = {}, device = { lock_timer = true } }
function app.lockscreen:is_default() return self.selected == true end
function app.lockscreen:clear_default() self.selected = false end
function app:save_state() return true end

assert(select(2, standby.enable(app)) == "key_unavailable" and not next(state))
local unlock = package.loaded.provider.unlock_key
package.loaded.provider.unlock_key = function() error("secure storage failed") end
assert(select(2, standby.enable(app)) == "key_unavailable" and not next(state))
package.loaded.provider.unlock_key = unlock
available = true
assert(select(2, standby.enable(app)) == "confirmation_required" and not next(state))
app.lockscreen.selected = true
assert(standby.enable(app) and standby.enabled(app) and state.luagram_standby.interval == 600)

local function wake(epoch, online)
    local ctx = {
        state = state, lock = { net = online }, net = {}, clock = {}, package = {},
        fonts = {}, screen = { width = 480, height = 800 },
    }
    function ctx.package:image() return nil end
    function ctx.clock:now() return { epoch_sec = epoch, offset_minutes = 120, valid = true } end
    function ctx:save_state() return true end
    function ctx.lock:set_interval(seconds) self.interval = seconds end
    function ctx.lock:done() self.done_called = true end
    function ctx:after(ms, cb)
        assert(ms == 24000)
        self.timeout = cb
        return { cancel = function() ctx.timeout = nil end }
    end
    return ctx
end

-- Use the real LuaGram standby scheduler and swap only the RPC boundary.
local complete
package.loaded["luagram.client"] = { new = function(io, session)
    assert(io.post and session.dc == 3)
    return { unread = function(_, done) complete = done end }
end }
require("lock")
local function render(ctx)
    local lines = {}
    local g = { clear = function() end, line = function() end }
    function g:text(_, _, text) lines[text] = true end
    on_draw(ctx, g)
    return lines
end
unlocks = 0
local offline = wake(900, false)
assert(standby.start(offline).status == "cached" and unlocks == 0)
local first = wake(3600, true)
on_load(first)
assert(render(first)["Checking for updates"] and unlocks == 1 and first.timeout)
complete(0)
local drawn = render(first)
assert(drawn["0 unread"] and drawn["Last update 03:00"] and first.lock.done_called)
assert(not first.timeout and first.lock.interval == 600)
for _, value in pairs(state.luagram_standby) do assert(type(value) == "number") end
assert(standby.start(wake(3900, true)).count == 0 and unlocks == 1)
available, complete = false, nil
local stale = wake(4200, true)
on_load(stale)
assert(render(stale)["Could not refresh"] and not complete and stale.lock.interval == 1200)
assert(standby.disable(app) and not standby.enabled(app) and state.standbyOptOut)
assert(not standby.default(app) and not state.luagram_standby)
assert(standby.start(wake(6000, true)).status == "off" and unlocks == 2)
available = true
assert(standby.forget(app) and not state.standbyOptOut)
assert(standby.default(app) and not standby.enabled(app))
assert(standby.decline(app) and not standby.default(app))
app.lockscreen.selected = true
assert(standby.enable(app) and not state.standbyOptOut)
state.luagram_standby.attempt = 42
assert(not standby.default(app) and state.luagram_standby.attempt == 42)
state.luagram_standby = nil
assert(not standby.default(app) and standby.enabled(app))
assert(standby.forget(app) and not state.luagram_standby and not state.standbyOptOut)
assert(standby.default(app), "Next sign-in must request standby again")
print("Standby consent, fresh wake, backoff and lock screen passed")
