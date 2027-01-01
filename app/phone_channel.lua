-- One attempt, one physical QR. Only the random room name goes into a
-- WebSocket URL. The QR secret and the reader's public key stay in the fragment.
local M = {}
local function hex(bytes)
    return (bytes:gsub(".", function(c) return ("%02x"):format(c:byte()) end))
end

local function raw(s)
    assert(#s % 2 == 0 and not s:find("[^0-9a-f]"))
    return (s:gsub("..", function(pair) return string.char(tonumber(pair, 16)) end))
end

local function equal(x, y)
    if #x ~= #y then return false end
    local d = 0
    for i = 1, #x do d = d | (x:byte(i) ~ y:byte(i)) end
    return d == 0
end

function M.new(ctx, config)
    local function hmac(key, bytes)
        local tag = ctx.hash:hmac_sha256(key, bytes)
        assert(#tag == 32)
        return tag
    end

    local room, secret = ctx.random:bytes(16), ctx.random:bytes(32)
    assert(#room == 16 and #secret == 32 and room ~= ("\0"):rep(16) and secret ~= ("\0"):rep(32))
    local priv, pub = ctx.crypto:p256_keypair()
    assert(#priv == 32 and #pub == 65 and pub:byte() == 4)
    local prefix = "1." .. hex(room) .. "." .. hex(pub)
    local channel = {endpoint = "wss://" .. config.relay:sub(9) .. "/v1/" .. hex(room) .. "/reader"}
    local qr = config.url .. "/#" .. prefix .. "." .. hex(secret)
    local hello, transcript, send, receive
    local tx, rx = 0, 0
    function channel:pair(message)
        if hello then assert(equal(hello, message)); return end
        assert(#message == 195 and message:sub(1,3) == "H04")
        local peer = message:sub(2,131)
        transcript = "Papergram/" .. prefix .. "." .. peer
        assert(equal(raw(message:sub(132)), hmac(secret, transcript)))
        if ctx.budget then ctx.budget:extend() end
        local shared = assert(ctx.crypto:p256_ecdh(priv, raw(peer)))
        assert(#shared == 32)
        -- RFC 5869 HKDF-SHA256, one block per distinct context.
        local prk = hmac(secret, shared)
        local function expand(label) return hmac(prk, transcript .. "/" .. label .. "\1") end
        send, receive = expand("reader"), expand("phone")
        local digits = string.unpack(">I3", expand("compare")) % 1000000
        hello, priv, secret = message, nil, nil
        return ("%06d"):format(digits)
    end

    function channel:seal(text)
        assert(send and tx < 64 and #text > 0 and #text <= 2000)
        tx = tx + 1
        local seq = ("%08x"):format(tx)
        local nonce = ("\0"):rep(8) .. string.pack(">I4", tx)
        local ct = assert(ctx.crypto:aes_gcm_encrypt(send, nonce, text, transcript .. "/reader/" .. seq))
        assert(#ct == #text + 16)
        return "D" .. seq .. hex(ct)
    end

    function channel:open(message)
        assert(receive and #message <= 4096 and #message >= 43 and message:sub(1,1) == "D")
        local seq = message:sub(2,9)
        local n = tonumber(seq, 16)
        assert(n and n >= 1 and n <= 64 and seq == ("%08x"):format(n))
        if n <= rx then return end -- An identical frame may be retried after reconnect.
        assert(n == rx + 1)
        local nonce = ("\0"):rep(8) .. string.pack(">I4", n)
        local text = assert(ctx.crypto:aes_gcm_decrypt(receive, nonce, raw(message:sub(10)),
            transcript .. "/phone/" .. seq))
        assert(#text > 0 and #text <= 2000)
        rx = n
        return text
    end
    function channel:clear()
        priv, secret, receive, send, hello = nil, nil, nil, nil, nil
    end
    return channel, qr
end

M.hex, M.raw = hex, raw
return M
