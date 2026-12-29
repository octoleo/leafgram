-- Public req_pq_multi round trip, adapted from LuaGram's tools/https.lua.
-- No Telegram account, application registration or authorization is involved.
local xtapp = require("luagram.xtapp")
local zero = string.rep("\0", 8)

return function(ctx, done)
    local io = xtapp.new(ctx)
    local now = io.now()
    if not now then return done(nil, "invalid_clock") end
    local bytes = io.random(20)
    if not bytes or #bytes ~= 20 then return done(nil, "random_failed") end
    local nonce = bytes:sub(1, 16)
    local fraction = (string.unpack("<I4", bytes, 17) & 0x7ffffffc) | 4
    local body = zero .. string.pack("<I4I4I4I4", fraction, now, 20, 0xbe7e8ef1) .. nonce
    local endpoint = require("luagram.mtproto").endpoint(2)
    return io.post(endpoint, body, function(reply, err)
        if not reply then return done(nil, err) end
        if #reply >= 56 and reply:sub(1, 8) == zero then
            local length, tag = string.unpack("<I4I4", reply, 17)
            if length >= 36 and length <= #reply - 20 and tag == 0x05162463
                and reply:sub(25, 40) == nonce then return done(true) end
        end
        done(nil, "unexpected_response")
    end)
end
