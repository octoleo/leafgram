-- Only tools/bundle --development installs this provider on a trusted reader.
-- The development file contains an application registration and a fresh,
-- unapproved transport key. Neither is a signed-in Telegram account.
local session = require("luagram.session")
local M = {development = true}
local file = "leafgram.dev"

local function credentials(ctx, key)
    local data = ctx.files:read(file, 0, 331)
    if not data or #data ~= 330 or data:sub(1, 4) ~= "LGD1" then return end
    local plain = ctx.crypto:aes_gcm_decrypt(key, data:sub(5, 16), data:sub(17),
        "LeafGram developer LGD1")
    if not plain or #plain ~= 298 then return end
    local initial = session.decode(plain:sub(1, 266))
    local hash = plain:sub(267)
    if not initial or initial.test or not hash:match("^%x+$") then return end
    return {
        api_id = initial.api_id, api_hash = hash, dc = initial.dc,
        key = function(dc, done)
            if dc == initial.dc then return done(initial) end
            done(nil, "key_unavailable")
        end,
    }
end

function M.open(ctx, saved, done)
    if not saved and not ctx.files:size(file) then return done(nil, "missing_file") end
    ctx.input:text({title = "Development unlock code", secret = true, max_bytes = 48},
        function(_, text)
            if not text then return done(nil, "cancelled") end
            local code = text:lower():gsub("[%s%-]", "")
            if #code ~= 26 or code:find("[^a-z2-7]") then return done(nil, "locked") end
            local key = ctx.hash:sha256("LeafGram unlock v1:" .. code)
            if saved then return done({key = key}) end
            local auth = credentials(ctx, key)
            if not auth then return done(nil, "locked") end
            done({key = key, login = auth, cleanup = function() return ctx.files:remove(file) end})
        end)
end

-- Development keys are entered in the foreground only.
function M.unlock_key()
    return nil, "no_keystore"
end

return M
