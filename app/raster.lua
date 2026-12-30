-- All visible thumbnails share one layer. A two-tone fallback is packed
-- directly at the intended display size when gray composition is unavailable.
local luma = require("luma")
local M = {}
local min, max, floor = math.min, math.max, math.floor

-- Fit the atlas to the panel's layer limit. All sources keep their aspect
-- ratio. The dimensions of the decoded photo do not determine allocation.
local function plan(ctx, items)
    local side = max(ctx.screen.width or 480, ctx.screen.height or 800)
    local w, h, total, area = 0, 0, 0, 0
    for _, item in ipairs(items) do
        w,h = max(w,item.w), max(h,item.h)
        total,area = total+item.h,area+item.w*item.h
    end
    -- Software decoding accepts at most 320px on either axis. Reserve
    -- headroom for Telegram's download buffers and the open conversation.
    local scale = min(1, side/w, side/total, math.sqrt(128000/area))
    total,w,h = 0,0,0
    for _, item in ipairs(items) do
        item.w, item.h = max(1,floor(item.w*scale)), max(1,floor(item.h*scale))
        w,h,total = max(w,item.w), max(h,item.h), total+item.h
        item.lines = luma.rows(item.pixels,item.sw,item.sh,item.w,item.h,item.square)
        item.pixels = nil
    end
    return w, total
end

-- Floyd-Steinberg diffusion, reversing direction on alternating rows.
-- Quantize at display size to avoid scaling an existing dither pattern.
local function mono(layer, item, stride, offset)
    local below, bytes, rows = {}, {}, {}
    for y=1,item.h do
        local down, carry, line = {},0,item.lines[y]
        local first,last,step = 1,item.w,1
        if y%2 == 0 then first,last,step = item.w,1,-1 end
        for i=1,stride do bytes[i] = 0 end
        for x=first,last,step do
            local value = line:byte(x) + (carry+(below[x] or 0)+8)//16
            local black = value < 128
            local error = value - (black and 0 or 255)
            carry = 7*error
            down[x-step] = (down[x-step] or 0)+3*error
            down[x] = (down[x] or 0)+5*error
            down[x+step] = error
            if black then
                local byte = 1+(x-1)//8
                bytes[byte] = bytes[byte] | (128 >> ((x-1)%8))
            end
        end
        rows[y],below = string.char(table.unpack(bytes,1,stride)),down
    end
    assert(layer:set_bits(table.concat(rows),offset))
    item.sources = {{x=0,y=offset}}
end

local function build(ctx,items)
    local w,total = plan(ctx,items)
    if ctx.screen.gray_still == 4 then
        local layer = ctx.layers:create(w,total)
        if layer then
            if layer.draw and pcall(require("tones").build,layer,items) then return layer end
            layer:release()
        end
    end
    local layer = ctx.layers:create(w,total)
    if not layer then return end
    local offset = 0
    for _,item in ipairs(items) do
        item.tiles = nil
        if not pcall(mono,layer,item,(w+7)//8,offset) then layer:release(); return end
        offset = offset+item.h
    end
    return layer
end

local function prepare(request)
    local pixels,w,h = request.pixels,request.w,request.h
    if request.jpeg then
        pixels,w,h = require("jpeg").luma(request.jpeg)
        request.decoded = pixels ~= nil
    end
    if not pixels and request.stripped then pixels,w,h = require("stripped").luma(request.stripped) end
    if not pixels or w<1 or h<1 or w>320 or h>320 then return end
    local mw,mh = min(640,request.max_w or w), min(720,request.max_h or h)
    local dw,dh = luma.fit(w,h,mw,mh)
    if request.square then dw,dh = min(mw,mh),min(mw,mh) end
    return {pixels=pixels,sw=w,sh=h,w=dw,h=dh,square=request.square,request=request}
end

function M.batch(ctx,requests)
    if not ctx.layers or #requests == 0 or #requests > 7 then return end
    if ctx.budget then ctx.budget:extend() end
    local items = {}
    for _, request in ipairs(requests) do
        local item = prepare(request)
        if item then items[#items+1] = item end
    end
    if #items == 0 then return end
    local ok, layer = pcall(build,ctx,items)
    if not ok or not layer then return end
    local count = #items
    for _,item in ipairs(items) do
        local pos, tiles = item.sources[1], item.tiles
        local image = {width=item.w,height=item.h,source_area=item.sw*item.sh}
        function image:paint(g,x,y,opts)
            if self.closed then return false end
            local src = opts.src or {x=0,y=0,w=self.width,h=self.height}
            if tiles then require("tones").paint(g, tiles, x, y, self.width, self.height, opts) end
            local _, err = g:image(layer,x,y,{
                src = {x=pos.x+src.x,y=pos.y+src.y,w=src.w,h=src.h},
                w=opts.w,h=opts.h,radius=opts.radius,invert=opts.invert,gray=opts.gray,
            })
            return err == nil
        end
        function image:release()
            if self.closed then return end
            self.closed,count = true,count-1
            if count == 0 then layer:release() end
        end
        item.request.image = image
    end
end

function M.new(ctx,pixels,w,h)
    local request = {pixels=pixels,w=w,h=h}
    M.batch(ctx,{request})
    return request.image
end

function M.decode(ctx,bytes,w,h)
    local request = {jpeg=bytes,max_w=w,max_h=h}
    M.batch(ctx,{request})
    return request.image
end

function M.preview(ctx,bytes,w,h)
    local request = {stripped=bytes,max_w=w,max_h=h or w}
    M.batch(ctx,{request})
    return request.image
end
return M
