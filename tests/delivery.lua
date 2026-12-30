-- The build helper runs in the publisher workspace only.
local deliver = dofile("tools/delivery.lua")
local name = "papergram-build-1234abcd.lua"
local source, written
package.loaded.studio_key = {open = function(_, envelope)
    if envelope == "valid" then return source end
end}
local ctx = {files = {}}
function ctx.files:size(path)
    assert(path == name)
    if written then return #written end
    return nil, "not_found"
end
function ctx.files:write(path, bytes)
    assert(path == name and not written and bytes == source)
    written = bytes
    return true
end
local valid = 'return {api_id = 123, api_hash = "'..("b"):rep(32)..'", dc = 2}\n'
for _, invalid in ipairs({"", "PAPERGRAM_VAULT_KEY=", valid .. "return {}",
        valid:gsub("123", "2147483648"), valid:gsub("123", "00"), (valid:gsub("bbb", "g"))}) do
    source = invalid
    assert(not deliver(ctx, "valid", name) and not written)
end
source = valid
assert(not deliver(ctx, "invalid", name) and not written)
assert(not deliver(ctx, "valid", "session.key") and not written)
ctx.lock = {}
assert(not deliver(ctx, "valid", name) and not written)
ctx.lock = nil
assert(deliver(ctx, "valid", name) and written == valid)
assert(not deliver(ctx, "valid", name))
print("Publisher delivery accepts only a build module and refuses unrelated files")
