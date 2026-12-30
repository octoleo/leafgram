-- Private preview registration and unlock through the simulator Card folder.
local prompt = dofile("tools/studio-input.lua")
local file, error_code, truncated, busy, removed, result, reason
local ctx = {files={}, state={}, fonts={small={},medium={},large={}}, input={pointer=true}}
function ctx.files:size(name)
    assert(name=="papergram.txt")
    if error_code then return nil,error_code end
    if not file then return nil,"not_found" end
    return #file
end
function ctx.files:read(name, offset, size)
    assert(name=="papergram.txt" and offset==0 and size==#file and size<=1024)
    return truncated and file:sub(2) or file
end
function ctx.files:remove(name)
    assert(name=="papergram.txt" and file)
    if busy then return nil,"io_error" end
    file,removed = nil,true
    return true
end
local function check(text, saved, expected)
    file,removed,result,reason = text,false,nil,nil
    prompt.open(ctx,saved,function(access,err) result,reason=access,err end)
    assert(reason==expected, tostring(reason))
    assert(not next(ctx.state))
    if expected then
        assert(file==text and not removed and not result)
        assert(expected=="inactive" or prompt.guidance(expected))
    else
        assert(result and not file and (not text or removed))
    end
    return result
end

local hash, key = ("aB"):rep(16), ("bC"):rep(32)
local basic = "PAPERGRAM_API_ID=123\nPAPERGRAM_API_HASH="..hash.."\nPAPERGRAM_VAULT_KEY="
check(nil,false,"preview_missing")
check(nil,true,"preview_unlock")
for _,invalid in ipairs({"", "PAPERGRAM_API_ID=1", ("z"):rep(1025),basic.."\nPAPERGRAM_API_ID=2",
    basic.."\nother=1", (basic:gsub("123","0")), (basic:gsub("123","2147483648")),
    (basic:gsub(hash,"123")), (basic:gsub(hash,("g"):rep(32)))}) do
    check(invalid,false,"preview_format")
end
check(basic,true,"preview_key")
check(basic..("0"):rep(64),false,"preview_key")
check(basic.."ff",false,"preview_key")
error_code="io_error"; check(basic,false,"preview_read"); error_code=nil
truncated=true; check(basic,false,"preview_read"); truncated=false
busy=true; check(basic,false,"preview_remove"); busy=false
ctx.lock={}; check(basic,false,"inactive"); ctx.lock=nil
local temporary=check(basic,false)
assert(not temporary.key and temporary.login.api_id==123 and temporary.login.api_hash==hash:lower())
assert(check(nil,false)==temporary)
local copy="\239\187\191"..(basic..key.."\n"):gsub("\n","\r\n"):gsub("=", " = ")
local full=check(copy,false)
assert(full.key==("\xbc"):rep(32) and full.login.dc==2)
prompt.reset()
check(nil,false,"preview_missing")
local saved=check(copy,true)
assert(not saved.login and saved.key==full.key and not prompt.unlock_key(ctx))

-- Enter through the real welcome button. An absent file must never make
-- a network request. A valid file is consumed before the login starts.
local launched,cancelled=false,false
package.loaded.provider=prompt
package.loaded.login={start=function(_,registration,notify)
    assert(removed and not file and registration.api_id==123 and registration.api_hash==hash:lower())
    launched=true
    notify("connecting")
    return {cancel=function() cancelled=true end}
end}
require("index")
ctx.device,ctx.package={model="x4_pro"},{}
ctx.storage={exists=function() return false end}
function ctx:invalidate() end
function ctx.package:image() end
local rects={}
local g={clear=function() end,line=function() end,rect=function() end,polyline=function() end}
function g:text_box(x,y,w,h,value)
    assert(not value:lower():find(hash:lower(),1,true))
    rects[value]={type="pointer",gesture="tap",x=x+w//2,y=y+h//2,phase="up"}
end
local function tap(label)
    rects={}
    on_draw(ctx,g)
    assert(on_input(ctx,assert(rects[label],label)))
end
on_load(ctx)
tap("Sign in")
assert(not launched)
tap("Back")
file,removed=basic,false
tap("Sign in")
assert(launched and not next(ctx.state))
tap("Cancel")
assert(cancelled)
on_leave(ctx)
check(nil,false,"preview_missing")

-- A publisher enrolling a separate reader sees only that installation's
-- public key. This QR never contains a live login token or credentials.
local public = ("ab"):rep(32)
local released
ctx.qr = {}
function ctx.qr:encode(payload, options)
    assert(payload == public and options.size == 272)
    return {width=260, height=260, release=function() released=true end}
end
function ctx.device:display() return {dark=false} end
function g:image() end
function prompt.public_key() return public end
function prompt.open(_, _, done) done(nil, "preview_recipient") end
on_load(ctx)
tap("Sign in")
tap("Back")
assert(released and rects["Reader activation"] and not next(ctx.state))
on_leave(ctx)
print("Private Card folder import, cleanup, unlock, cancellation and native sign-in passed")
