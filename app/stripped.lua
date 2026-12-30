-- Inflate Telegram's fixed 4:2:0 stripped JPEG prefix with LuaGram, then
-- use the same bounded grayscale decoder as ordinary thumbnail downloads.
local M = {}

function M.luma(bytes)
    if type(bytes) ~= "string" or #bytes < 4 or #bytes > 4096 then return end
    local version, height, width = bytes:byte(1, 3)
    if version ~= 1 or width < 1 or height < 1 or width > 64 or height > 64 then return end
    local size = {_ = "photoStrippedSize", bytes = bytes}
    local item = {media = {photo = {sizes = {size}}}}
    local ok, pixels, w, h = pcall(require("luagram.preview").decode, {image = require("jpeg").luma}, item)
    if ok then return pixels, w, h end
end

return M
