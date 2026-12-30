local jpeg = require("jpeg")
local fixture = dofile("tests/support/image.lua")

local function read(name, ext)
    return fixture("jpeg/" .. name .. "." .. ext)
end

local peak, slowest, count = 0, 0, 0
local function test(name)
    local data, expected = read(name, "jpg"), read(name, "raw")
    local width, height = name:match("^(%d+)x(%d+)")
    collectgarbage()
    local before, start = collectgarbage("count"), os.clock()
    local pixels, w, h = jpeg.luma(data)
    slowest = math.max(slowest, os.clock() - start)
    peak = math.max(peak, collectgarbage("count") - before)
    assert(pixels and w == tonumber(width) and h == tonumber(height), name)
    assert(w * h == #pixels and #pixels == #expected, name)
    -- Independent JPEG decoders can round an inverse DCT one level apart.
    local deviation = 0
    for i = 1, #pixels do
        deviation = math.max(deviation, math.abs(pixels[i] - expected:byte(i)))
    end
    assert(deviation <= 1, name .. " error " .. deviation)
    assert(pixels[0] == nil and pixels[#pixels + 1] == nil)
    assert(not jpeg.luma(data:sub(1, #data // 2) .. "\255\217"), name)
    count = count + 1
end

for _, size in ipairs({"320x320", "320x191", "110x149", "48x48", "15x17", "1x1"}) do
    for _, sampling in ipairs({"2x2", "2x1", "1x1"}) do test(size .. "-" .. sampling) end
end
test("320x320-mono")
test("47x53-mono")
assert(not jpeg.luma(read("oversized", "jpg")))
assert(not jpeg.luma(read("progressive", "jpg")))
assert(not jpeg.luma(""))
assert(not jpeg.luma(nil))
assert(not jpeg.luma(("\0"):rep(96 * 1024 + 1)))

-- Unexpected markers must fail cleanly or leave a complete frame.
local raw = read("48x48-2x2", "jpg")
for i = 3, #raw - 1 do
    local pixels, w, h = jpeg.luma(raw:sub(1, i - 1) .. "\255" .. raw:sub(i + 1))
    assert(not pixels or #pixels == w * h)
end
print(("JPEG %d baseline fixtures and malformed inputs passed. Peak %.1f KiB, %.1f ms")
    :format(count, peak, slowest * 1000))
