-- A private installation owns one device identity across app updates.
-- ctx.storage isolates the private key from other apps and card transfers.
local M = {}
local private_file = "studio-x25519.key"
local public_file = "papergram-public.txt"
local context = "Papergram Studio v1"
local zero = ("\0"):rep(32)

local function valid_key(key)
    return type(key) == "string" and #key == 32 and key ~= zero
end

local function keypair(ctx, create)
    local private, err = ctx.storage:read(private_file)
    if private == nil then
        -- Only an explicit absence permits creating a new identity. A read
        -- error or damaged key must never invalidate an existing envelope.
        if not create or err ~= "not_found" then return nil, err or "io_error" end
        local secret, public = ctx.crypto:x25519_keypair()
        if not valid_key(secret) or not valid_key(public) or secret == public then
            return nil, "invalid_key"
        end
        if ctx.crypto:x25519_public(secret) ~= public then return nil, "invalid_key" end
        local ok, reason = ctx.storage:write(private_file, secret)
        if not ok then return nil, reason or "io_error" end
        if ctx.storage:read(private_file) ~= secret then return nil, "io_error" end
        return secret, public
    end
    if not valid_key(private) then return nil, "invalid_key" end
    local public = ctx.crypto:x25519_public(private)
    if not valid_key(public) or public == private then return nil, "invalid_key" end
    return private, public
end

-- Always derive activation data from app-private storage. A stale or
-- replaced Card folder export must never redirect a publisher build.
function M.public(ctx)
    if ctx.lock then return nil, "inactive" end
    local private, public = keypair(ctx, true)
    if not private then return nil, public end
    local text = ctx.hex:encode(public)
    if type(text) ~= "string" or #text ~= 64 or text:find("[^0-9a-f]") then return nil, "invalid_key" end
    return text
end

function M.prepare(ctx)
    local text, reason = M.public(ctx)
    if not text then return nil, reason end
    -- Avoid rewriting the card on every load. Restore a missing export or
    -- refresh one left by an older installation with a different identity.
    local current, err = ctx.files:read(public_file, 0, 65)
    if current == text then return true end
    if not current and err ~= "not_found" then return nil, err or "io_error" end
    return ctx.files:write(public_file, text)
end

-- The caller supplies a trusted publisher envelope. Anyone who knows the
-- public key could send ciphertext, so do not take this from the card.
function M.open(ctx, envelope)
    -- 32-byte sender key, 12-byte nonce, bounded payload and 16-byte GCM tag.
    if type(envelope) ~= "string" or #envelope < 120 or #envelope > 8192
        or #envelope % 2 ~= 0 or envelope:find("[^0-9a-f]") then
        return nil, "invalid_envelope"
    end
    local bytes = ctx.hex:decode(envelope)
    if not bytes or #bytes * 2 ~= #envelope then return nil, "invalid_envelope" end
    local sender = bytes:sub(1, 32)
    if not valid_key(sender) then return nil, "invalid_envelope" end
    if ctx.budget then ctx.budget:extend() end
    local private, public = keypair(ctx, false)
    if not private then return nil, public end
    local shared = ctx.crypto:x25519(private, sender)
    if not valid_key(shared) then return nil, "invalid_key" end

    -- HKDF-SHA256 (RFC 5869), one 32-byte output block.
    local info = sender .. public
    local prk = ctx.hash:hmac_sha256(context, shared)
    if not valid_key(prk) then return nil, "invalid_key" end
    local key = ctx.hash:hmac_sha256(prk, info .. "\1")
    if not valid_key(key) then return nil, "invalid_key" end
    return ctx.crypto:aes_gcm_decrypt(key, bytes:sub(33, 44), bytes:sub(45), context .. info)
end

return M
