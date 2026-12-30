local read = dofile("tests/support/image.lua")
local jpeg = read("jpeg/320x191-2x1.jpg")
for _, gray in ipairs({2,4}) do
    local ctx = {layers = {},screen = {gray_still=gray, height=800,width=480},capabilities={image_decode=false}}
    local held, lines, draws = 0, 0, 0
    function ctx.layers:create(w,h)
        held = held+1
        assert(held <= 4 and w<=800 and h<=800)
        return {draw=function() return nil,"limit_exceeded" end, set_bits=function(_,buf)
            assert(#buf == (w+7)//8*h)
            lines = lines + 1
            return true
        end,release=function() held=held-1 end}
    end
    local img = assert(require("raster").decode(ctx,jpeg))
    assert(img.width==320 and img.height==191 and lines>0)
    assert(img:paint({image=function(_,_,x,y,style)
        assert(style.src.w==320 and style.src.h==191)
        draws=draws+1
    end},2,19,{w=465,h=257}))
    assert(draws==1)
    img:release()
    local square = read("jpeg/320x320-2x2.jpg")
    local zoom = assert(require("raster").decode(ctx,square,720,960))
    assert(zoom.height == zoom.width and zoom.width >= 320)
    assert(zoom.width * zoom.height <= 128000)
    zoom:release()
    assert(held==0)
end
print("Single-draw fallback when vector masks are unavailable passed")

-- Seven avatars share one layer. Only the resized rows may survive until
-- the next decode, even when the originals are all 320px across.
local decoder, last = require("jpeg"), setmetatable({}, {__mode = "v"})
local decode, count = decoder.luma, 0
function decoder.luma(data)
    collectgarbage("collect")
    assert(not last[1], "Full-size image retained across decodes")
    local pixels, w, h = decode(data)
    last[1], count = assert(pixels), count + 1
    return pixels, w, h
end
local batch, square = {}, read("jpeg/320x320-2x2.jpg")
for i = 1, 7 do batch[i] = {jpeg = square, max_w = 62, max_h = 62, square = true} end
local layer = {set_bits = function() return true end, release = function() end}
require("raster").batch({screen = {height = 800}, layers = {create = function() return layer end}}, batch)
decoder.luma = decode
assert(count == 7)
for _, request in ipairs(batch) do
    assert(request.image and request.image.width == 62)
    request.image:release()
end
print("Seven avatars decoded one at a time passed")
