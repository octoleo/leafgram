-- Baseline JPEG luminance for small Telegram thumbnails on hosts without
-- image_decode. Accept a single interleaved scan, 8-bit grayscale or YCbCr,
-- including optimized Huffman tables. Unsupported input keeps the preview.
local M = {}
local edge, byte_limit = 320, 96 * 1024
local zigzag = {
    1,2,9,17,10,3,4,11,18,25,33,26,19,12,5,6,
    13,20,27,34,41,49,42,35,28,21,14,7,8,15,22,29,
    36,43,50,57,58,51,44,37,30,23,16,24,31,38,45,52,
    59,60,53,46,39,32,40,47,54,61,62,55,48,56,63,64,
}
local basis = {}
for x = 0, 7 do
    local c = {math.sqrt(0.125)}
    for k = 1, 7 do c[k+1] = 0.5 * math.cos((2*x + 1)*k*math.pi / 16) end
    basis[x] = c
end

-- Build canonical prefix codes, keeping a leading one to distinguish
-- different code lengths. Never allocate by an untrusted code length.
local function huffman(data, p, stop, maps)
    while p < stop do
        local id = data:byte(p)
        assert((id & 0xec) == 0 and p+17 <= stop)
        local map, code, first = {}, 1, p+17
        local at = first
        for n = 1, 16 do
            code = code * 2
            local count = data:byte(p+n)
            assert(at+count <= stop and at+count-first <= 256)
            assert(code + count < 2 << n)
            for i = at, at+count-1 do
                local pair = data:byte(i)
                if id < 16 then assert(pair <= 11)
                else assert(pair == 0 or pair == 240 or ((pair & 15) >= 1 and (pair & 15) <= 10)) end
                map[code], code = pair, code+1
            end
            at = at+count
        end
        assert(at > first)
        maps[id], p = map, at
    end
end

local function frame(data, p, stop)
    local depth, h, w, n = string.unpack(">BI2I2B", data, p)
    assert(depth == 8 and (n == 1 or n == 3) and stop == p+6+n*3)
    assert(w > 0 and h > 0 and w <= edge and h <= edge)
    local result, blocks = {w=w, h=h, components={}}, 0
    p = p+6
    for i = 1, n do
        local id, sampling, q = data:byte(p,p+2)
        local x,y = sampling >> 4, sampling & 15
        assert(x >= 1 and x <= 4 and y >= 1 and y <= 4 and q <= 3)
        assert(not result.components[id])
        if n == 1 then x,y = 1,1 end
        local component = {id=id, x=x, y=y, q=q, dc=0}
        if i == 1 then
            assert(n == 1 or id == 1 or id == 0)
            result.luma = component
        end
        assert(x <= result.luma.x and y <= result.luma.y)
        result.components[id], blocks, p = component, blocks+x*y, p+3
    end
    assert(blocks <= 10)
    result.count = n
    return result
end

local function headers(data)
    assert(data:sub(1,2) == "\255\216" and data:sub(-2) == "\255\217")
    local pos, maps, tables, picture, interval = 3, {}, {}, nil, 0
    for _ = 1, 64 do
        assert(data:byte(pos) == 255)
        repeat pos = pos+1 until data:byte(pos) ~= 255
        local marker, size = string.unpack(">BI2", data, pos)
        local p, stop = pos+3, pos+1+size
        assert(size >= 2 and stop <= #data-1)
        if marker == 0xdb then
            while p < stop do
                local id = data:byte(p)
                assert(id <= 3 and p+65 <= stop)
                local q = {data:byte(p+1,p+64)}
                for i=1,64 do assert(q[i] > 0) end
                tables[id], p = q, p+65
            end
        elseif marker == 0xc4 then
            huffman(data, p, stop, maps)
        elseif marker == 0xc0 then
            assert(not picture)
            picture = frame(data, p, stop)
        elseif marker == 0xdd then
            assert(size == 4)
            interval = string.unpack(">I2", data, p)
        elseif marker == 0xda then
            local n = data:byte(p)
            assert(picture and n == picture.count and stop == p+4+2*n)
            assert(data:sub(stop-3,stop-1) == "\0\63\0")
            for i=1,n do
                local id, coding = data:byte(p+1,p+2)
                local c = picture.components[id]
                assert(c and not c.dc_codes and (coding & 0xcc) == 0)
                c.dc_codes = assert(maps[coding >> 4])
                c.ac_codes = assert(maps[16 + (coding & 15)])
                c.quant = assert(tables[c.q])
                picture[i], p = c, p+2
            end
            return picture, stop, interval
        else
            -- APPn and COM are metadata. In particular, reject progressive
            -- SOF2 and any additional scans instead of misreading them.
            assert(marker == 0xfe or (marker >= 0xe0 and marker <= 0xef))
        end
        pos = stop
    end
    error("excess JPEG headers")
end

-- Separable inverse cosine transform. A flat block needs only a single
-- value. Reuse both work arrays for all blocks and clip padded borders.
local function draw(buf, temp, rows, left, top, w, h, flat)
    local xmax, ymax = math.min(7, w-left-1), math.min(7, h-top-1)
    if flat then
        local value = math.max(0, math.min(255, (buf[1]+1028) // 8))
        for y = 0, ymax do
            local row = rows[top+y]
            for x = left+1, left+xmax+1 do row[x] = value end
        end
        return
    end
    for v = 0, 56, 8 do
        local a,b,c,d = buf[v+1],buf[v+2],buf[v+3],buf[v+4]
        local e,f,g,hv = buf[v+5],buf[v+6],buf[v+7],buf[v+8]
        if b==0 and c==0 and d==0 and e==0 and f==0 and g==0 and hv==0 then
            local value = a * basis[0][1]
            for x=0,xmax do temp[v+x] = value end
        else
            for x = 0, xmax do
                local t = basis[x]
                temp[v+x] = t[1]*a+t[2]*b+t[3]*c+t[4]*d+t[5]*e+t[6]*f+t[7]*g+t[8]*hv
            end
        end
    end
    for y = 0, ymax do
        local t, row = basis[y], rows[top+y]
        for x = 0, xmax do
            local value = 128.5 + t[1]*temp[x] + t[2]*temp[x+8] + t[3]*temp[x+16] + t[4]*temp[x+24]
                + t[5]*temp[x+32] + t[6]*temp[x+40] + t[7]*temp[x+48] + t[8]*temp[x+56]
            row[left+1+x] = math.max(0, math.min(255, math.floor(value)))
        end
    end
end

-- A 320x320 Lua number array alone can exceed the entire reader heap.
-- Keep one group of unpacked rows and store finished rows as byte strings.
local function plane(lines, width, height)
    local length = width*height
    return setmetatable({}, {
        __len = function() return length end,
        __index = function(_, i)
            if type(i) == "number" and i >= 1 and i <= length then
                local at = i-1
                return lines[at // width + 1]:byte(at % width + 1)
            end
        end,
    })
end

local function decode(data)
    local picture, pos, interval = headers(data)
    local bits, remaining = 0, 0
    local function take(n)
        while remaining < n do
            assert(pos <= #data-2)
            local byte = data:byte(pos)
            pos = pos+1
            if byte == 255 then
                assert(data:byte(pos) == 0)
                pos = pos+1
            end
            bits, remaining = (bits << 8) | byte, remaining+8
        end
        remaining = remaining-n
        return (bits >> remaining) & ((1 << n)-1)
    end
    local function symbol(map)
        local code = 1
        for _=1,16 do
            code = code*2 + take(1)
            if map[code] then return map[code] end
        end
        error("invalid JPEG code")
    end
    local function signed(n)
        if n == 0 then return 0 end
        local v = take(n)
        if v < 1 << (n-1) then return v - (1 << n) + 1 end
        return v
    end

    local luma, width, height = picture.luma, picture.w, picture.h
    local cell_w, cell_h = luma.x*8, luma.y*8
    local buf, temp, rows, lines = {}, {}, {}, {}
    for y=0,cell_h-1 do rows[y] = {} end
    local function block(c, left, top, bottom)
        c.dc = c.dc + signed(symbol(c.dc_codes))
        assert(c.dc >= -2048 and c.dc <= 2047)
        local keep = c == luma and left < width and top < bottom
        if keep then
            buf[1] = c.dc * c.quant[1]
            for i=2,64 do buf[i] = 0 end
        end
        local at = 2
        while at <= 64 do
            local pair = symbol(c.ac_codes)
            if pair == 0 then break end
            if pair == 240 then
                at = at+16
                assert(at <= 65)
            else
                at = at + (pair >> 4)
                assert(at <= 64)
                local value = signed(pair & 15)
                if keep then buf[zigzag[at]] = value * c.quant[at] end
                at = at+1
            end
        end
        if keep then draw(buf, temp, rows, left, top, width, bottom, at == 2) end
    end

    local cells, restart = 0, 0
    for y = 0, height-1, cell_h do
        local high = math.min(cell_h, height-y)
        for x = 0, width-1, cell_w do
            if interval > 0 and cells == interval then
                assert(data:byte(pos) == 255 and data:byte(pos+1) == 0xd0+restart)
                for i=1,picture.count do picture[i].dc = 0 end
                pos, cells, restart, bits, remaining = pos+2, 0, (restart+1)%8, 0, 0
            end
            for i=1,picture.count do
                local c = picture[i]
                for j=0,c.y-1 do
                    for k=0,c.x-1 do block(c, x+k*8, j*8, high) end
                end
            end
            cells = cells+1
        end
        for j=0,high-1 do lines[y+j+1] = string.char(table.unpack(rows[j], 1, width)) end
    end
    assert(pos == #data-1)
    return plane(lines, width, height), width, height
end

function M.luma(bytes)
    if type(bytes) ~= "string" or #bytes < 64 or #bytes > byte_limit then return end
    local ok, pixels, width, height = pcall(decode, bytes)
    if ok then return pixels, width, height end
end

return M
