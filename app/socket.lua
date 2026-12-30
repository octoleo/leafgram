-- One public connectivity check, never a general RPC or a retry transport.
-- https://core.telegram.org/mtproto/transports treats WSS as a byte stream.
local wire = require("wire")
local M = {}
local hosts = {"pluto", "venus", "aurora", "vesta", "flora"}
local zero = ("\0"):rep(8)
local request_tag = string.pack("<I4I4", 20, 0xbe7e8ef1) -- req_pq_multi
local limit = 1024 -- a bounded resPQ and its framing fit comfortably

function M.request(ctx, io, dc, data, done)
    local job, ws, timer, finished, deferred = {}
    local function finish(reply, err, cancelled)
        if finished then return end
        finished = true
        if timer then timer:cancel() end
        -- The host owns a single socket. Report success after on_close so
        -- the caller may immediately open the authenticated connection.
        if reply and ws then
            deferred = reply
            ws:close()
            return
        end
        if ws then ws:close() end
        if not cancelled then done(reply, err) end
    end
    function job:cancel()
        deferred = nil
        finish(nil, nil, true)
    end
    local function fail(err)
        finish(nil, err or "io_error")
        return job
    end

    if math.type(dc) ~= "integer" or not hosts[dc] then return fail("invalid_endpoint") end
    if type(data) ~= "string" or #data ~= 40 or data:sub(1, 8) ~= zero
        or data:byte(9) % 4 ~= 0 or data:sub(17, 24) ~= request_tag then
        return fail("invalid_body")
    end
    if ctx.lock or not ctx.net or not ctx.net.websocket then return fail("network_unavailable") end
    if not io.now() then return fail("invalid_clock") end

    local ok, stream, err = pcall(wire.new, io, dc)
    if not ok or not stream then return fail(ok and err or "wire_error") end
    if type(stream.header) ~= "string" or #stream.header ~= 64 then return fail("wire_error") end
    local encoded, packet, reason = pcall(stream.encode, stream, data)
    if not encoded or type(packet) ~= "string" or #packet == 0 then
        return fail(encoded and reason or "wire_error")
    end

    -- XTApp allows 30 seconds for the handshake. Bound the total wait too,
    -- even if partial data keeps the host's idle timeout from firing.
    timer = io.after(45000, function() fail("timeout") end)
    if not timer then return fail("timer_unavailable") end
    local opened, received = false, 0
    ws, err = ctx.net:websocket({
        url = "wss://" .. hosts[dc] .. ".web.telegram.org/apiws",
        protocol = "binary",
    }, {
        on_open = function(_, socket)
            if finished or opened then return end
            opened = true
            local sent, why = socket:send(stream.header, true)
            if not sent then return fail(why) end
            sent, why = socket:send(packet, true)
            if not sent then return fail(why) end
        end,
        on_message = function(_, _, chunk, binary)
            if finished then return end
            if not opened or binary ~= true or type(chunk) ~= "string" or #chunk > limit - received then
                return fail("unexpected_response")
            end
            received = received + #chunk
            local parsed, replies, why = pcall(stream.feed, stream, chunk)
            if not parsed or type(replies) ~= "table" then
                return fail(parsed and why or "unexpected_response")
            end
            if #replies == 0 then return end
            if #replies ~= 1 or type(replies[1]) ~= "string" then return fail("unexpected_response") end
            finish(replies[1])
        end,
        on_close = function(_, _, _, _, why)
            ws = nil
            if deferred then
                local reply = deferred
                deferred = nil
                return done(reply)
            end
            if not finished then fail(why) end
        end,
    })
    if not ws then return fail(err) end
    return job
end

return M
