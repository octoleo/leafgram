-- Studio synthesizes a monogram when either device icon is missing.
local function read(path, size)
    local file = assert(io.open("dist/papergram/" .. path, "rb"))
    local contents = file:read(size)
    file:close()
    return contents
end

local manifest = read("manifest.json", "a")
local function icon(key, width, height)
    assert(manifest:match('"' .. key .. '"%s*:%s*"' .. key .. '"'))
    local header = read("assets/" .. key .. ".png", 26)
    assert(header:sub(1, 8) == "\137PNG\r\n\26\n" and header:sub(13, 16) == "IHDR")
    local w, h, depth, color = string.unpack(">I4I4BB", header, 17)
    assert(w == width and h == height and depth == 1 and color == 0, key)
end
icon("app_icon_s", 88, 88)
icon("app_icon_l", 200, 150)
print("Both monochrome launcher icons are declared and correctly sized")
