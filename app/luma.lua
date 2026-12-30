-- Resample luminance before the e-paper palette is chosen. The XTApp
-- canvas only offers nearest-neighbor scaling, which aliases fine detail.
local M = {}
local min, max, floor = math.min, math.max, math.floor

local function axis(input, output)
    local taps = {}
    local ratio = input / output
    for i = 1, output do
        local weights = {}
        if output < input then
            -- Exact pixel-area coverage for reduction, including fractional
            -- source pixels at the left and right ends of the filter.
            local a, b = (i-1)*ratio, i*ratio
            for x = floor(a), min(input-1,math.ceil(b)-1) do
                weights[#weights+1] = x+1
                weights[#weights+1] = (min(x+1,b)-max(x,a)) / ratio
            end
        elseif output > input then
            -- Pixel-center aligned cubic interpolation. Replicate edge
            -- samples so a portrait never acquires a dark perimeter.
            local pos = (i-0.5)*ratio - 0.5
            local x = floor(pos)
            local t = pos-x
            local t2, t3 = t*t, t*t*t
            weights = {
                max(1,x),             -0.5*t+t2-0.5*t3,
                max(1,x+1),          1-2.5*t2+1.5*t3,
                min(input,x+2),       0.5*t+2*t2-1.5*t3,
                min(input,x+3),       -0.5*t2+0.5*t3,
            }
        else
            weights = {i,1}
        end
        taps[i] = weights
    end
    return taps
end

local function horizontal(pixels, stride, ox, oy, w, h, dw)
    local lines, hist, taps = {}, {}, axis(w,dw)
    local src, row = {}, {}
    for y=1,h do
        local base = (y+oy-1)*stride+ox
        for x=1,w do
            local value = pixels[base+x]
            hist[value] = (hist[value] or 0)+1
            src[x] = value
        end
        for x=1,dw do
            local sum, weights = 0.0, taps[x]
            for i=1,#weights,2 do sum = sum + src[weights[i]]*weights[i+1] end
            row[x] = min(255,max(0,floor(sum+0.5)))
        end
        lines[y] = string.char(table.unpack(row,1,dw))
    end
    return lines,hist
end

-- Reserve black and white for the tails of the distribution. Limit the
-- stretch so dark scenes stay dark and JPEG noise is not amplified.
local function range(hist, total)
    local cutoff, low, high = max(1,total // 64), 0, 255
    local sum = 0
    for v=0,255 do
        sum = sum+(hist[v] or 0)
        if sum >= cutoff then low = v; break end
    end
    sum = 0
    for v=255,0,-1 do
        sum = sum+(hist[v] or 0)
        if sum >= cutoff then high = v; break end
    end
    if high-low < 40 then return 0,1 end
    low,high = min(26,low), max(229,high)
    return low,255/(high-low)
end

function M.fit(w,h,max_w,max_h)
    local factor = min(max_w/w,max_h/h)
    return max(1,floor(w*factor+0.5)), max(1,floor(h*factor+0.5))
end

function M.rows(pixels, width, height, dw, dh, square)
    local w,h = width,height
    if square then w,h = min(w,h),min(w,h) end
    local rows, hist = horizontal(pixels, width,(width-w)//2,(height-h)//2,w,h,dw)
    local low,gain = range(hist,w*h)
    local ymap, output, first = axis(h,dh), {}, 1
    -- Sharpening reads three rows at a time. Reuse their numeric buffers.
    local window = {{}, {}, {}}
    local function sample(y)
        local values, weights = window[1 + (y-1)%3], ymap[y]
        -- Source ranges advance monotonically. Release rows behind the
        -- filter as we go, so zoom never holds two full resized pictures.
        while first < weights[1] do
            rows[first], first = nil, first+1
        end
        ymap[y] = nil
        for x=1,dw do
            local sum = 0.0
            for i=1,#weights,2 do sum = sum + rows[weights[i]]:byte(x)*weights[i+1] end
            values[x] = sum
        end
        return values
    end
    local current = sample(1)
    local above, row = current, {}
    for y=1,dh do
        local below = y < dh and sample(y+1) or current
        for x=1,dw do
            local v = current[x]
            -- A restrained unsharp mask keeps outlines clear on small
            -- faces. Avoid sharpening flat surfaces or creating halos.
            local blur = 0.25*((current[x-1] or v)+(current[x+1] or v)+above[x]+below[x])
            local detail = v-blur
            if math.abs(detail)>2 then v = v + min(10,max(-10,0.42*detail)) end
            row[x] = min(255,max(0,floor((v-low)*gain+0.5)))
        end
        output[y] = string.char(table.unpack(row,1,dw))
        above,current = current,below
    end
    return output
end

return M
