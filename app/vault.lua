-- LGS1 = magic || 12-byte nonce || AES-256-GCM(LG01) || 16-byte tag.
-- The caller supplies an independent key. The file never contains the key.
local codec = require("luagram.session")
local M = {}
local private = "session.lgs"
local magic, aad = "LGS1", "LeafGram session LGS1"
local min_size, max_size = 266 + 32, 274 + 32 -- LG01 with or without salt

local function valid_key(key)
    return type(key) == "string" and #key == 32
end

function M.exists(ctx)
    return ctx.storage:exists(private)
end

function M.load(ctx, key)
    if not valid_key(key) then return nil, "invalid_key" end
    local bytes, err = ctx.storage:read(private)
    if not bytes then return nil, err end
    if (#bytes ~= min_size and #bytes ~= max_size) or bytes:sub(1, 4) ~= magic then
        return nil, "invalid_envelope"
    end
    local plain, reason = ctx.crypto:aes_gcm_decrypt(key, bytes:sub(5, 16), bytes:sub(17), aad)
    if not plain then return nil, reason or "auth_failed" end
    return codec.decode(plain)
end

function M.seal(ctx, session, key)
    if not valid_key(key) then return nil, "invalid_key" end
    local ok, plain = pcall(codec.encode, session)
    if not ok then return nil, "invalid_session" end
    local nonce, err = ctx.random:bytes(12)
    if not nonce or #nonce ~= 12 then return nil, err or "random_failed" end
    local ciphertext, reason = ctx.crypto:aes_gcm_encrypt(key, nonce, plain, aad)
    if not ciphertext or #ciphertext ~= #plain + 16 then return nil, reason or "encryption_failed" end
    return ctx.storage:write(private, magic .. nonce .. ciphertext)
end

-- A local deletion does not revoke a Telegram authorization.
function M.erase(ctx)
    return ctx.storage:remove(private)
end

return M
