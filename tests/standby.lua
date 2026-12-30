-- Each wake gets a new context. Only the summary survives sleep.
local key = string.rep("K", 32)
local unlocks, available, signed_in = 0, true, true
package.loaded.provider = { unlock_key = function()
    unlocks = unlocks + 1
    if available then return key end
    return nil, "key_unavailable"
end }
package.loaded.vault = { exists = function() return signed_in end, load = function(_, k)
    assert(k == key)
    return { api_id = 42, dc = 3, auth_key = string.rep("A", 256) }
end }
local standby = require("standby")
local state = {}
local app = { state = state, lockscreen = {}, device = { lock_timer = true } }
function app.lockscreen:set_default() error("Unexpected wallpaper request") end
function app.lockscreen:clear_default() error("Unexpected wallpaper change") end
function app:save_state() return not self.fail end
assert(standby.enabled(app) and not next(state))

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
local saved = state.luagram_standby
app.fail = true
assert(not standby.set(app, false) and standby.enabled(app) and state.luagram_standby == saved)
app.fail = false
assert(standby.set(app, false) and not standby.enabled(app) and not state.luagram_standby)
assert(standby.start(wake(6000, true)).status == "off" and unlocks == 2)
assert(standby.set(app, true) and standby.enabled(app))
assert(standby.start(wake(6000, false)).status == "cached")
assert(state.luagram_standby.interval == 600)
assert(standby.forget(app) and not next(state))
signed_in = false
assert(standby.start(wake(6600, true)).status == "off" and not next(state))
print("Silent standby preference, fresh wake, backoff and forget passed")
