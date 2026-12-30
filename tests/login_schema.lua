-- The first QR request and response should use only the four pinned rows.
local tl = require("luagram.tl")
local query = {
    _ = "invokeWithLayer", layer = tl.layer,
    query = {
        _ = "initConnection", api_id = 123, device_model = "Papergram",
        system_version = "XTApp", app_version = "1", system_lang_code = "en",
        lang_pack = "", lang_code = "en",
        query = { _ = "auth.exportLoginToken", api_id = 123, api_hash = ("a"):rep(32), except_ids = {} },
    },
}
local token = { _ = "auth.loginToken", expires = 125, token = "abc" }
local request, reply = tl.encode(query), tl.encode(token, query)
assert(tl.decode(request).query.query._ == "auth.exportLoginToken")
assert(tl.decode(reply, query).token == token.token)
for name in pairs(package.loaded) do
    if name:match("^luagram%.schema") then assert(name == "luagram.schema_login", name) end
end

-- Load a second copy of the same codec with an empty descriptor cache.
-- This forces ordinary lookup of the original rows for a byte comparison.
local login = assert(package.loaded["luagram.schema_login"])
assert(#login == 4)
package.loaded["luagram.tl"] = nil
package.loaded["luagram.schema_login"] = {layer = tl.layer}
local full = require("luagram.tl")
package.loaded["luagram.tl"], package.loaded["luagram.schema_login"] = tl, login
assert(full.encode(query) == request and full.encode(token, query) == reply)
assert(package.loaded["luagram.schema"] and not package.loaded["luagram.schema_extra"])

-- The first unrelated constructor and an extra method use normal lookup.
local redirect = { _ = "auth.loginTokenMigrateTo", dc_id = 4, token = "redirect" }
assert(tl.decode(full.encode(redirect, query), query).dc_id == 4)
local method = { _ = "account.getAuthorizations" }
assert(tl.encode(method) == full.encode(method) and package.loaded["luagram.schema_extra"])
print("Lazy QR schema, canonical TL bytes and full schema fallback passed")
