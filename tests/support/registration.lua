-- Match Studio's preview-only substitutions. The fixture never writes an
-- injected source file or uses the publisher's real registration.
local file = assert(io.open(assert(package.searchpath("provider", package.path)), "rb"))
local source = file:read("a")
file:close()

return function(id, hash, key)
    local copy = source
    local function inject(name, value)
        local marker = "__APP_CONFIG_PAPERGRAM_" .. name .. "__"
        local count
        copy, count = copy:gsub(marker, function() return value or "" end)
        assert(count == 1, "expected one " .. marker)
    end
    inject("API_ID", id)
    inject("API_HASH", hash)
    inject("VAULT_KEY", key)
    return assert(load(copy, "@provider.lua", "t"))()
end
