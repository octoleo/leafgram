-- XTApp offscreen layers store black, white and transparency. Tinting a
-- layer does not recolor its black pixels. Put midtones on the screen,
-- then lay the opaque highlights and shadows over them at full resolution.
local M = {}
local min, max = math.min, math.max

-- Merge adjacent cells of the same shade. Even the most detailed page
-- stays well below the frame command limit. Keep the outer edge of a
-- round avatar in its base shade so the corners are always transparent.
local function base(item, divisions)
    local w, h = item.w, item.h
    local size = math.max(1, (max(w,h) + divisions - 1) // divisions)
    local ranges, tiles = {}, {}
    for y = 1, h, size do
        local y2 = min(h, y+size-1)
        local levels, start = {}
        for x = 1, w, size do
            local x2, sum = min(w, x+size-1), 0
            for v = y, y2 do
                local row = item.lines[v]
                for u = x, x2 do sum = sum + row:byte(u) end
            end
            local dark = sum < 128*(x2-x+1)*(y2-y+1)
            if item.square then
                local dx = max(w - 2*(x-1), 2*x2 - w)
                local dy = max(h - 2*(y-1), 2*y2 - h)
                dark = dark and dx*dx+dy*dy <= w*w
            end
            if dark and not start then start = x end
            if start and (not dark or x2 == w) then
                tiles[#tiles+1] = {start-1, y-1, dark and x2 or x-1, y2}
                start = nil
            end
            for u = x, x2 do levels[u] = dark and 85 or 170 end
        end
        local values = string.char(table.unpack(levels,1,w))
        for v = y, y2 do ranges[v] = values end
    end
    item.tiles = tiles
    return ranges
end

local function write(layer, rows, width, offset)
    local white, black = {fill=true,color=0}, {fill=true,color=15}
    local x, y = 1, 1
    while y <= #rows do
        -- Each layer callback has a bounded recording budget in Studio.
        local _, err = layer:draw(function(g)
            local left = 480
            while y <= #rows do
                local row = rows[y]
                while x <= width do
                    local start, value = x, row:byte(x)
                    repeat x = x + 1 until row:byte(x) ~= value
                    if value ~= 1 then
                        local _, why = g:rect(start-1, offset+y-1, x-start, 1, value == 15 and black or white)
                        if why then error(why) end
                        left = left-1
                        if left == 0 then return end
                    end
                end
                y, x = y+1, 1
            end
        end)
        if err then error(err) end
    end
end

-- Build scanlines outside the draw callback. Diffuse the error between
-- neighboring samples so subtle gradients survive the e-paper palette.
local function quantize(layer, item, levels, offset)
    local below, down, output, row = {}, {}, {}, {}
    for y = 1, item.h do
        local pixels, shades = item.lines[y], levels[y]
        local carry = 0
        for x = 0, item.w + 1 do down[x] = 0 end
        local first, last, step = 1, item.w, 1
        if y % 2 == 0 then first, last, step = item.w, 1, -1 end
        for x = first, last, step do
            local mid = shades:byte(x)
            local v = pixels:byte(x) + (carry + (below[x] or 0) + 8) // 16
            local result = 2*v < mid and 0 or (2*v > 255+mid and 255 or mid)
            row[x] = result == mid and 1 or (result == 0 and 15 or 0)
            local err = v - result
            carry = 7*err
            down[x-step] = (down[x-step] or 0) + 3*err
            down[x] = (down[x] or 0) + 5*err
            down[x+step] = err
        end
        output[#output+1], below, down = string.char(table.unpack(row,1,item.w)), down, below
        -- Keep at most sixteen processed rows. Carry the diffusion error
        -- across strip boundaries, even for a full-screen enlargement.
        if #output == 16 or y == item.h then
            write(layer, output, item.w, offset+y-#output)
            output = {}
        end
    end
end

function M.build(layer, items)
    local offset = 0
    local divisions = math.floor(math.sqrt(680/#items))
    for _, item in ipairs(items) do
        local levels = base(item, divisions)
        quantize(layer, item, levels, offset)
        item.sources = {{x=0,y=offset}}
        offset = offset + item.h
    end
end

function M.paint(g, tiles, x, y, w, h, opts)
    local dw, dh = opts.w or w, opts.h or h
    g:rect(x,y,dw,dh,{fill=true, radius=opts.radius, color=opts.invert and 10 or 5})
    local shadow = {fill=true, color=opts.invert and 5 or 10}
    for _, t in ipairs(tiles) do
        local x1,y1 = (t[1]*dw+w//2)//w,(t[2]*dh+h//2)//h
        local x2,y2 = (t[3]*dw+w//2)//w,(t[4]*dh+h//2)//h
        if x2>x1 and y2>y1 then g:rect(x+x1,y+y1,x2-x1,y2-y1,shadow) end
    end
end

return M
