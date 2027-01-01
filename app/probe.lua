-- Route the public MTProto hello. A matching resPQ proves connectivity only.
-- Wire layout: https://core.telegram.org/mtproto/samples-auth_key
local xtapp = require("luagram.xtapp")
local zero = string.rep("\0", 8)
local req_pq_multi, res_pq, vector = 0xbe7e8ef1, 0x05162463, 0x1cb5c415
local max_fingerprints = 64
-- Telegram's production RSA key identifier (d09d1d85de64fd85, TL long).
-- Match an advertised key to the pinned one. This is only key selection,
-- not server authentication. Never accept the separate test deployment.
local production = "\x85\xfd\x64\xde\x85\x1d\x9d\xd0"

local function matches(reply, nonce)
    -- 20-byte plain header, constructor and two nonces, padded TL string,
    -- vector header and at least one 8-byte fingerprint.
    local size = #reply
    if size < 76 or size > 76 + 8 * max_fingerprints or size % 4 ~= 0 then return false end
    if reply:sub(1, 8) ~= zero or reply:byte(9) % 4 ~= 1 then return false end
    local length, tag = string.unpack("<I4I4", reply, 17)
    if length ~= size - 20 or tag ~= res_pq or reply:sub(25, 40) ~= nonce then return false end

    -- Keep the server nonce, pq and fingerprints opaque. Accept Telegram's
    -- short (up to eight byte) pq representation and check TL zero padding.
    local n = reply:byte(57)
    if n < 1 or n > 8 then return false end
    local padding = (-(n + 1)) % 4
    local offset = 58 + n + padding
    if reply:sub(58 + n, offset - 1) ~= zero:sub(1, padding) then return false end

    -- The largest vector header ends at byte 76. Bound the signed count
    -- before multiplication, including on XTApp's 32-bit Lua runtime.
    local kind, count, first = string.unpack("<I4i4", reply, offset)
    if kind ~= vector or count <= 0 or count > max_fingerprints
        or size - first + 1 ~= 8 * count then return false end
    for pos = first, size, 8 do
        if reply:sub(pos, pos + 7) == production then return true end
    end
    return false
end

local function hello(io)
    local now = io.now()
    if not now then return nil, "invalid_clock" end
    local bytes = io.random(20)
    if not bytes or #bytes ~= 20 then return nil, "random_failed" end
    local nonce = bytes:sub(1, 16)
    local fraction = (string.unpack("<I4", bytes, 17) & 0x7ffffffc) | 4
    return zero .. string.pack("<I4I4I4I4", fraction, now, 20, req_pq_multi) .. nonce, nonce
end

-- Only this unauthenticated first request can start a second transport.
-- Never repeat an RPC or forward account/session data to another server.
return function(ctx, done, dc, data, assisted)
    dc = dc or 2
    local io = xtapp.new(ctx)
    local job, current, closed = {}, nil, false
    function job:cancel()
        closed = true
        if current then current:cancel() end
    end
    local function finish(...)
        if closed then return end
        closed, current = true, nil
        done(...)
    end
    local function websocket(first)
        local packet, nonce = hello(io)
        if not packet then return finish(nil, nonce) end
        current = require("socket").request(ctx, io, dc, packet, function(reply, err)
            if reply and matches(reply, nonce) then return finish(true, nil, "WSS") end
            finish(nil, first, err or "unexpected_response")
        end)
    end
    -- Fresh login already starts with a public hello. Only a restored
    -- session needs a separate one before sending its encrypted request.
    local login = type(data) == "string" and #data == 40 and data:sub(1,8) == zero
        and data:byte(9) % 4 == 0 and data:sub(17,24) == string.pack("<I4I4", 20, req_pq_multi)
    -- An assisted attempt already has a key. Only the synthetic public
    -- hello is eligible for the short timeout, never the encrypted RPC.
    local foreground = login or assisted
    local packet, nonce
    if login then
        packet, nonce = data, data:sub(25)
    else
        packet, nonce = hello(io)
    end
    if not packet then return finish(nil, nonce) end
    local endpoint = require("luagram.mtproto").endpoint(dc)
    local http = io.post(endpoint, packet, function(reply, err)
        if closed then return end
        if reply and matches(reply, nonce) then
            return finish(true, nil, "HTTPS", login and reply or nil)
        end
        err = err or "unexpected_response"
        if not ctx.lock and ctx.net and ctx.net.websocket
            and (err == "invalid_response" or err == "unexpected_response"
                or err == "http_404" or err == "http_403" or err == "io_error" or err == "timeout"
                -- XTApp counts joining saved Wi-Fi against the first deadline.
                or (foreground and err == "no_network")
                or (type(err) == "string" and err:match("^http_5%d%d$"))) then
            -- The login stream carries the hello and stays open for the QR.
            if foreground then return finish(true, nil, "WSS") end
            return websocket(err)
        end
        finish(nil, err)
    end, foreground and 2000 or nil)
    if not current and not closed then current = http end
    return job
end
