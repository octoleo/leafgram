-- Build only. Keep LuaGram's fixed-size scratch array in Lua registers
-- during the inner loop. The reader loads ordinary Lua, with no codegen.
local path = assert(arg[1]) .. "/luagram/big.lua"
local file = assert(io.open(path, "r"))
local source = file:read("a")
file:close()
assert(source:find("local bytes, width, mask, n = 256, 15, 0x7fff, 137", 1, true))

local names, zeros, body = {}, {}, {}
for j = 1, 137 do
    names[j], zeros[j] = "t" .. j, "0"
    if j > 1 then
        body[#body + 1] = ([[        v = t%d + a[%d]*bi + p[%d]*u + carry
        t%d = v & mask
        carry = v >> 15]]):format(j, j, j, j - 1)
    end
end

local loop = ([[
    local p, inverse, mask = ctx.p, ctx.inverse, mask
    local %s = %s
    for i = 1, n do
        local bi = b[i]
        local first = t1 + a[1]*bi
        local u = ((first & mask) * inverse) & mask
        local carry = (first + p[1]*u) >> width
        local v
%s
        t137 = carry
    end
    return reduce({%s}, p)]]):format(
    table.concat(names, ","), table.concat(zeros, ","), table.concat(body, "\n"), table.concat(names, ","))
local original = "    local p, inverse, t = ctx.p, ctx.inverse, {}.-    return reduce%(t, p%)"
local staged, changes = source:gsub(original, loop)
assert(changes == 1, "unexpected LuaGram product loop")
assert(load(staged, path, "t", {}))
local output = assert(io.open(path, "w"))
assert(output:write(staged))
assert(output:close())
