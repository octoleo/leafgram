-- Composite the 1-bit opaque marks over the real midtone tiles. Studio
-- ignores tint for layers, so tests must reproduce that behavior.
local ctx = {screen = {width=480,height=800,gray_still=4},layers = {},capabilities={image_decode=false}}
local held, commands, draws, writes = 0,0,0,0
local output = {}
local function rect(self,x,y,w,h,opts)
    assert(opts.fill and (opts.color==0 or opts.color==15))
    assert(x>=0 and y>=0 and x+w<=self.width and y+h<=self.height)
    self.stroke = self.stroke + 1
    assert(self.stroke <= 480)
    for u=x,x+w-1 do self[y*self.width+u] = opts.color end
end
function ctx.layers:create(w,h)
    assert(w<=800 and h<=800 and held<4)
    held=held+1
    return {width=w,height=h,rect=rect,
        draw=function(self,f) self.stroke=0; f(self) end,
        release=function(self) assert(not self.closed); self.closed=true; held=held-1 end,
        set_bits=function(_,bytes,offset) writes=writes+1; return true end}
end
local g={}
function g:rect(x,y,w,h,opts)
    commands = commands+1
    assert(opts.fill and (opts.color==5 or opts.color==10))
    for v=y,y+h-1 do
        for u=x,x+w-1 do output[v*480+u] = opts.color end
    end
end
function g:image(layer,x,y,opts)
    assert(not layer.closed and opts.gray)
    local r=opts.src
    assert(r.x+r.w<=layer.width and r.y+r.h<=layer.height)
    for yi=0,r.h-1 do
        for xi=0,r.w-1 do
            local index=(yi+y)*480+xi+x
            local pixel=layer[(yi+r.y)*layer.width+xi+r.x]
            if pixel then output[index] = pixel end
        end
    end
    draws=draws+1
end
local ramp,w,h={},180,140
for i=1,w*h do ramp[i] = (i-1)%w*255//(w-1) end
local raster=require("raster")
local image=assert(raster.new(ctx,ramp,w,h))
assert(writes==0)
assert(image:paint(g,0,0,{w=w,h=h,gray=true}))
assert(draws==1 and commands>0 and commands<=360)
local normalized=require("luma").rows(ramp,w,h,w,h)
local distinct = {}
for x=0,w-1 do
    local total=0
    for y=0,h-1 do
        local value = assert(output[y*480+x])
        distinct[value] = true
        total = total + (15-value)*17
    end
    assert(math.abs(total/h-normalized[1]:byte(x+1))<38)
end
for _,v in ipairs({0,5,10,15}) do assert(distinct[v]) end
image:release()
assert(held==0)
local function makepeer(n)
    return {kind="user",id=tostring(n),avatar={id=("a"):rep(8),dc=2,stripped="\1\16\16\40\162\138\0"}}
end
local page={list="chats",rows=6,actions={},account=makepeer(7),avatar_size=62,account_size=48}
for i=1,6 do page.actions[i]={peer=makepeer(i)} end
local avatars=require("avatars")
local faces=avatars.new(ctx)
commands,draws=0,0
faces:bind(page)
assert(held==1 and page.account_avatar.width==48)
assert(avatars.draw(ctx,g,page.account_avatar,50,50,24))
for i,item in ipairs(page.actions) do
    assert(item.avatar.width==62)
    assert(avatars.draw(ctx,g,item.avatar,50,100*i,31))
end
assert(draws==7 and writes==0 and commands<400)
faces:clear()
assert(held==0 and page.account_avatar==nil)
local checker={}
for i=1,128*128 do checker[i] = (i + (i-1)//128)%2 * 255 end
local rows=require("luma").rows(checker,128,128,32,32)
for _,line in ipairs(rows) do assert(line==("\128"):rep(32)) end
print("Four-tone composition, seven avatar slots and anti-aliasing passed")
