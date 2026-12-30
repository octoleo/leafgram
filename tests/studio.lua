-- This input module is excluded from distributable builds. Drive its real
-- tap targets without browser text fields or the host keyboard.
local prompt = dofile("tools/studio-input.lua")
local ctx = {input={pointer=true}, fonts={small={},medium={},large={}}, state={}}
function ctx:invalidate() end
local rects = {}
local g = {rect=function() end}
local page, result, reason
function g:text_box(x,y,w,h,value)
    assert(not value:find(("a"):rep(8),1,true))
    assert(x>=0 and y>=0 and x+w<=480 and y+h<=800)
    rects[value] = {type="pointer",gesture="tap",x=x+w//2,y=y+h//2}
end
local function start(saved)
    page,result,reason = {},nil,nil
    return prompt.open(ctx,saved,function(v,err) result,reason=v,err end,page)
end
local function press(label, double)
    rects = {}
    page.draw(g)
    local ev = assert(rects[label],label)
    if double then ev.gesture="double_tap" end
    assert(page.input(ev))
end
start(false)
press("0"); press("Next"); press("Clear")
press("1"); press("2"); press("3"); press("Erase"); press("2",true); press("Next")
press("a"); press("Next")
for _ = 2,32 do press("a",true) end
press("Next"); press("Skip")
assert(result.login.api_id==122 and result.login.api_hash==("a"):rep(32) and not result.key)
assert(not next(ctx.state))
prompt.reset()
start(true)
for _ = 1,64 do press("b") end
press("Unlock")
assert(result.key==("\xbb"):rep(32) and not result.login)
start(false)
press("Back")
assert(not result and reason=="cancelled")
local job = start(false)
job:cancel()
assert(not page.input and not page.draw and not result)
print("Private Studio numeric and hex input, optional key, cancellation and unlock passed")

-- Drive the private entry point through the real screen dispatcher. The
-- publisher can use the touch pad even when browser text input is broken.
local ready, launched = false, false
package.loaded.provider = prompt
package.loaded.login = {start=function(_, registration, notify)
    assert(registration.dc==2 and registration.api_id==123 and registration.api_hash==("b"):rep(32))
    launched = true
    notify("connecting")
    return {cancel=function() ready=true end}
end}
require("index")
ctx.device,ctx.package = {model="x4_pro"},{}
ctx.storage = {exists=function() return false end}
function g:clear() end
function g:line() end
function g:polyline() end
function ctx.package:image() end
on_load(ctx)
local function tap(label)
    rects = {}
    on_draw(ctx,g)
    local ev = assert(rects[label],label)
    ev.phase = "up"
    assert(on_input(ctx,ev))
end
tap("Sign in")
tap("1");tap("2");tap("3");tap("Next")
for _ = 1,32 do tap("b") end
tap("Next");tap("Skip")
assert(launched and not next(ctx.state))
tap("Cancel")
assert(ready)
on_leave(ctx)
print("Private preview opens the native sign-in flow through reader taps")
