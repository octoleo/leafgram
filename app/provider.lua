-- XTApp exposes encrypted storage primitives but no unattended keystore.
-- Keep existing local vaults readable. Do not accept imported session keys.
local tr = require("i18n").tr
local M = {}

function M.open(ctx, saved, done)
    if not saved then
        -- LuaGram 0.1.0 requires an existing 256-byte per-DC key before
        -- auth.exportLoginToken. A fresh reader cannot create it yet.
        return require("probe")(ctx, function(ok, err, route)
            if not ok then return done(nil, "transport_failed", err) end
            done(nil, "key_unavailable", route)
        end)
    end
    local _, err = ctx.input:text({title = tr("Unlock chats"), secret = true, max_bytes = 48},
        function(_, text)
            if not text then return done(nil, "cancelled") end
            local code = text:lower():gsub("[%s%-]", "")
            if #code ~= 26 or code:find("[^a-z2-7]") then return done(nil, "locked") end
            local key = ctx.hash:sha256("LeafGram unlock v1:" .. code)
            if not key or #key ~= 32 then return done(nil, "locked") end
            done({key = key})
        end)
    if err then done(nil, "keyboard_unavailable") end
end

function M.unlock_key()
    return nil, "no_keystore"
end

return M
