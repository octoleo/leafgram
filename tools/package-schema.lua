-- Run on the build host, after verifying LuaGram's upstream SHA-256 hashes.
-- Keep each of the 64 original lookup buckets intact. The small entry module
-- preserves require("luagram.schema") and the separately loaded extra methods.
local root = assert(arg[1])
local limit = 26 * 1024
package.path = root .. "/?.lua"

local function write(path, content)
    assert(#content <= limit and select(2, content:gsub("\n", "")) < 800, "oversized schema module")
    local file = assert(io.open(path, "wb"))
    assert(file:write(content))
    assert(file:close())
end

local function split(name)
    local module = "luagram." .. name
    local path = root .. "/luagram/" .. name
    local schema = assert(loadfile(path .. ".lua", "t", {}))()
    local index = {
        "-- Generated from the pinned LuaGram schema by tools/package-schema.lua.\n",
        ("local rows = {layer = %d}\n"):format(schema.layer),
        "local function add(part)\n    for id, block in pairs(part) do rows[id] = block end\nend\n",
    }
    local part, first = "return {\n", 0
    local function flush()
        local suffix = ("_%02d"):format(first)
        write(path .. suffix .. ".lua", part .. "}\n")
        index[#index + 1] = ('add(require("%s%s"))\n'):format(module, suffix)
        part = "return {\n"
    end
    for i = 0, 63 do
        local text = assert(schema[i])
        assert(not text:find("]]", 1, true))
        -- Lua discards the first newline after the opening long bracket.
        local row = ("[%d] = [[\n%s]],\n"):format(i, text)
        if #part + #row + 2 > limit then
            flush()
            first = i
        end
        part = part .. row
    end
    flush()
    index[#index + 1] = "return rows\n"
    write(path .. ".lua", table.concat(index))

    local loaded = require(module)
    for k, value in pairs(schema) do assert(loaded[k] == value, "missing or changed schema bucket") end
    for k in pairs(loaded) do assert(schema[k] ~= nil, "extra schema bucket") end
end

split("schema")
split("schema_extra")
