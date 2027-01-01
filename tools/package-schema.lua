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

-- Prime the existing TL descriptor cache for the first QR exchange. Keep
-- the same rows in the full schema for ordinary lookups after cache eviction.
local function login_rows(schema)
    local wanted = {
        invokeWithLayer = true, initConnection = true,
        ["auth.exportLoginToken"] = true, ["auth.loginToken"] = true,
        updateLoginToken = true, updateShort = true, updates = true, updatesCombined = true,
        ["auth.loginTokenMigrateTo"] = true, ["auth.importLoginToken"] = true,
        ["account.getPassword"] = true, ["account.password"] = true,
        passwordKdfAlgoSHA256SHA256PBKDF2HMACSHA512iter100000SHA256ModPow = true,
        passwordKdfAlgoUnknown = true, securePasswordKdfAlgoUnknown = true,
        securePasswordKdfAlgoSHA512 = true, securePasswordKdfAlgoPBKDF2HMACSHA512iter100000 = true,
        ["auth.checkPassword"] = true, inputCheckPasswordSRP = true,
        ["auth.loginTokenSuccess"] = true, ["auth.authorization"] = true, user = true,
    }
    local rows = {("return {layer = %d,\n"):format(schema.layer)}
    for i = 0, 63 do
        for line in schema[i]:gmatch("[^\n]+") do
            local name = line:match("^%x+ ([%w_.]+) ")
            if wanted[name] then
                rows[#rows + 1] = ("    %q,\n"):format(line)
                wanted[name] = nil
            end
        end
    end
    assert(not next(wanted), "missing login declaration in pinned schema")
    write(root .. "/luagram/schema_login.lua", table.concat(rows) .. "}\n")
end

local function split(name)
    local module = "luagram." .. name
    local path = root .. "/luagram/" .. name
    local schema = assert(loadfile(path .. ".lua", "t", {}))()
    if name == "schema" then login_rows(schema) end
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
