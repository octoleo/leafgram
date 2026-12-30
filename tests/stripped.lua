local stripped = require("stripped")
local read = dofile("tests/support/image.lua")
local fixtures = {}
for _, name in ipairs({"40x40","40x23","17x31","6x7","56x64"}) do
    local base = "stripped/" .. name
    local jpeg, reference = read(base..".jpg"), read(base..".raw")
    local data = string.char(1,jpeg:byte(165),jpeg:byte(167))..jpeg:sub(624,-3)
    local pixels,w,h = stripped.luma(data)
    assert(w*h == #reference and #pixels == w*h)
    for i=1,#pixels do assert(math.abs(pixels[i] - reference:byte(i)) <= 1) end
    assert(not stripped.luma(data:sub(1,-2)))
    assert(not stripped.luma(data .. "x"))
    fixtures[#fixtures+1] = data
end
assert(not stripped.luma("\1\0\16\1"))
assert(not stripped.luma("\1\99\16\1"))
assert(not stripped.luma("\1\16\16" .. ("a"):rep(4096)))
assert(not stripped.luma("\1\16\16\255\218"))
assert(not stripped.luma("not an image"))
assert(not stripped.luma(nil))

local ctx = {screen = {width = 480, height = 800, gray_still = 4}, fonts = {medium={}},
    layers = {}, capabilities = {image_decode = false}, image = {decode = function() error("unsupported") end}}
local held, peak, writes, draws = 0, 0, 0, 0
function ctx.layers:create(w,h)
    assert(w>0 and h>0 and w<=800 and h<=800)
    if held >= 4 then return nil end
    held, peak = held + 1, math.max(held+1,peak)
    local set = {}
    return {width=w,height=h,set=set, set_bits=function(self,data,y)
        assert(#data % ((w+7)//8)==0)
        local height = #data // ((w+7)//8)
        assert(y>=0 and y+height<=h)
        assert(#data>0)
        assert(not self.freed)
        set[y]=height
        writes = writes + 1
        return true
    end, release=function(self)
        assert(not self.freed)
        self.freed=true
        held=held-1
    end}
end
function ctx:invalidate() end
local ui,g,thread = {},{},{}
function ui:active(page) return self.current == page end
function ui:show(page) self.current=page end
function g:polyline() end
function g:text_box() end
function g:image(layer,x,y,opts)
    assert(not layer.freed and layer.set)
    assert(opts.src.x>=0 and opts.src.y>=0 and opts.src.x+opts.src.w<=layer.width
        and opts.src.y+opts.src.h<=layer.height)
    assert(opts.gray and opts.w > 0 and opts.h > 0 and x>=0 and y>=0)
    assert(x+opts.w<=ctx.screen.width and y+opts.h<=ctx.screen.height)
    self.box = opts
    draws=draws+1
end
local function noDownload(_,_,_,done) done(nil); return true end
local avatars = require("avatars")
local faces = avatars.new(ctx)
local page = {list="chats", rows=5, actions={}, avatar=noDownload, dc=2}
local batch = {}
for i,bytes in ipairs(fixtures) do
    page.actions[i] = {peer = {kind="user",id=tostring(i),hash=tostring(i),avatar = {
        stripped = bytes,id=("0"):rep(8),dc=2}}}
    batch[i] = {id=i,media={_="messageMediaPhoto",photo={id=("0"):rep(8),access_hash="h",
        dc_id=2,file_reference="f", sizes={{_="photoStrippedSize",type="i",bytes=bytes},
            {_="photoSize",w=320,h=160,size=12000,type="m"}}}}}
end
faces:bind(page)
assert(held==1 and writes==5)
for i,item in ipairs(page.actions) do
    assert(avatars.draw(ctx,g,item.avatar,44,i*96,35))
    assert(g.box.radius==35 and g.box.w==70 and g.box.h==70)
end
faces:clear()
assert(held==0)
local album=require("photos").new(ctx,ui,thread,{},noDownload,2,noDownload)
album:prepare(batch,320,140)
assert(held==1 and writes==10)
ui:show(thread)
for _,msg in ipairs(batch) do
    assert(album:has(msg))
    album:enhance(msg)
    album:draw(g,msg,12,80,320,140)
    local before=g.box
    assert(before.h<=140 and before.w<=320)
    assert(album:open(msg))
    ui.current.draw(g)
    assert(g.box.w>before.w and g.box.h>before.h)
    ui.current.back()
    assert(ui:active(thread))
end
assert(draws==15)
album:close()
assert(held==0 and peak<=4)

-- The software decoder must run after network buffers can be freed.
-- Returning to a different page cancels both thumbnail and zoom work.
local pending, transfers = nil, 0
function ctx:after(delay, fn)
    assert(delay > 0 and not pending)
    pending = fn
    return {cancel=function() assert(pending==fn); pending=nil end}
end
local function download(_,_,_,done)
    transfers = transfers+1
    done(read("jpeg/320x191-2x1.jpg"))
    return true
end
album = require("photos").new(ctx,ui,thread,{},download,2,download)
local msg = batch[1]
album:prepare({msg},320,140)
local before = writes
album:enhance(msg)
assert(pending and writes==before)
local render = pending
pending = nil
local create = ctx.layers.create
ctx.layers.create = function() return nil end
render()
assert(pending and writes == before and transfers == 1)
ctx.layers.create = create
render, pending = pending, nil
render()
assert(writes==before+1 and held==1 and transfers==1 and not pending)
album:draw(g,msg,12,80,320,140)
assert(g.box.w>g.box.h)
assert(album:open(msg) and transfers==1)
ui.current.back()
album:close()
album:prepare({msg},320,140)
assert(album:open(msg) and pending)
ui.current.back()
assert(not pending)
album:enhance(msg)
assert(pending)
album:close()
assert(not pending and held==0)
print("Stripped JPG 5-size luminance, malformed input, avatar atlas, inline and tap-to-zoom checks passed")
