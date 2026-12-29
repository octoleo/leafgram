local receive = require("receive")
local ctx, ui = {clock = {time = 500}}, {}
function ctx.clock:now() return {epoch_sec = self.time} end
function ctx:after(delay, fn)
    assert(not self.timer)
    self.timer = {delay = delay, fn = fn, cancel = function() self.timer = nil end}
    return self.timer
end
function ctx:tick(seconds)
    local timer = assert(self.timer)
    assert(timer.delay == seconds * 1000)
    self.clock.time = self.clock.time + seconds
    self.timer = nil
    timer.fn()
end
local current, ticks, expired = {}, 0, 0
function ui:active(page) return page == current end
local receiver = receive.new(ctx, ui, function() expired = expired + 1 end)
receiver:watch(current, function() ticks = ticks + 1 end)
ctx:tick(12)
assert(ticks == 1 and receiver:observe(false, "FLOOD_WAIT_90"))
assert(not receiver:ready())
ctx:tick(60)
assert(ticks == 1 and not receiver:ready())
ctx:tick(30)
assert(ticks == 2 and receiver:ready())
assert(receiver:observe(true))
current = {}
ctx:tick(24)
assert(ticks == 2)
assert(not receiver:observe(false, "AUTH_KEY_UNREGISTERED"))
assert(expired == 1 and not ctx.timer)
assert(not receiver:observe(false, "SESSION_REVOKED") and expired == 1)

local function page(n)
    return {items = {{peer = {kind = "user", id = "4"}, unread = n}}}
end
assert(not receive.changed(page(1), nil) and not receive.changed(page(1), page(1)))
assert(receive.changed(page(1), page(2)))
print("Foreground refresh, flood waits, unchanged frames and revocation passed")
