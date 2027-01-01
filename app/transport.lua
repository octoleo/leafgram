-- Select the connection with a public handshake before sending a private RPC.
-- Repeating an encrypted request after a timeout could duplicate a message.
local xtapp = require("luagram.xtapp")
local probe = require("probe")
local M = {}

local function data_center(url)
    local mt = require("luagram.mtproto")
    for dc = 1, 5 do
        if url == mt.endpoint(dc) then return dc end
    end
end

function M.new(ctx)
    local io = xtapp.new(ctx)
    local http, dc, protocol, channel, pending, closed = io.post
    function io.protocol() return protocol or "HTTPS" end
    function io.streaming() return protocol == "WSS" end
    function io.queued() return channel and channel:queued() end
    function io.receive(done)
        if closed or not channel then return done(nil, "inactive") end
        if pending then return done(nil, "transport_busy") end
        return channel:receive(done)
    end
    local function reset()
        if channel then channel:close() end
        channel, protocol, dc = nil, nil, nil
    end

    function io.close()
        closed = true
        if pending then pending:cancel() end
        reset()
    end

    -- A phone-assisted exchange temporarily uses XTApp's single socket.
    -- Release only an idle connection. Retain the Telegram client and salt.
    function io.suspend(done)
        assert(not pending and not closed)
        local previous = channel
        channel, protocol, dc = nil, nil, nil
        if previous then return previous:close(done) end
        done()
    end

    function io.post(url, data, done)
        if closed then return done(nil, "inactive") end
        if pending then return done(nil, "transport_busy") end
        -- LuaGram performs its own endpoint and size checks on HTTPS.
        if ctx.lock or not ctx.net or not ctx.net.websocket then return http(url, data, done) end
        local target = data_center(url)
        if not target then return done(nil, "invalid_endpoint") end
        if dc ~= target then reset(); dc = target end

        local job, active = {}, nil
        pending = job
        function job:cancel()
            if pending ~= job then return end
            pending = nil
            if active then active:cancel() end
        end
        local function complete(reply, err)
            if pending ~= job then return end
            pending = nil
            if not reply then reset() end
            done(reply, err)
        end
        local function send()
            if pending ~= job then return end
            if protocol == "HTTPS" then
                active = http(url, data, complete)
            else
                if not channel then channel = require("stream").new(ctx, io, dc) end
                active = channel:exchange(data, complete)
            end
        end
        if protocol then
            send()
        else
            local retried = false
            local function choose()
                if pending ~= job then return end
                local answered = false
                local hello = probe(ctx, function(ok, err, route, reply)
                    answered = true
                    if pending ~= job then return end
                    if ok then
                        protocol = route
                        if reply then return complete(reply) end
                        return send()
                    end
                    -- HTTPS can return 404 while a previous WebSocket is
                    -- closing. Only repeat the public handshake.
                    -- No account command has been transmitted at this point.
                    if route and not retried and ctx.after and route ~= "unexpected_response" then
                        retried = true
                        active = io.after(1200, choose)
                        if active then return end
                    end
                    return complete(nil, route or err)
                end, dc, data, io.assisted)
                if not answered then active = hello end
            end
            choose()
        end
        return job
    end

    return io
end

return M
