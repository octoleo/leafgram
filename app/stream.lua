-- One foreground connection per Telegram DC. LuaGram authenticates packets,
-- matches RPC results and decides when to poll for the next packet. The
-- channel never resends a request, even if a connection fails during send.
local wire = require("wire")
local hosts = {"pluto", "venus", "aurora", "vesta", "flora"}
local zero = ("\0"):rep(8)
local max_packets, max_bytes = 4, 131072
local M = {}

local function envelope(data)
    -- Key ID, message key and at least three encrypted blocks.
    return type(data) == "string" and #data >= 72 and #data % 16 == 8 and data:sub(1, 8) ~= zero
end

function M.new(ctx, io, dc)
    local channel, callbacks = {}, {}
    local link, pending, closed, running

    -- A result may synchronously start the next exchange. Deliver already
    -- queued replies only after the current consumer has returned.
    local function complete(job, data, err)
        if job == pending then pending = nil end
        if job.timer then job.timer:cancel(); job.timer = nil end
        job.data, job.err = data, err
        callbacks[#callbacks + 1] = job
        if running then return end
        running = true
        while #callbacks > 0 do
            local item = table.remove(callbacks, 1)
            local done = item.done
            item.done = nil
            if done then done(item.data, item.err) end
            item.data = nil
        end
        running = false
    end

    local function disconnect(err)
        local job, conn = pending, link
        pending = nil
        if conn and not conn.closing then
            conn.closing, conn.queue, conn.codec = true, {}, nil
            -- XTApp permits another socket only after on_close.
            conn.ws:close()
        end
        if job then complete(job, nil, err) end
    end

    local function deliver(conn)
        if pending and pending.sent and #conn.queue > 0 then
            local data = table.remove(conn.queue, 1)
            conn.bytes = conn.bytes - #data
            complete(pending, data)
        end
    end

    local function send(conn)
        local job = pending
        if not job or job.sent then return end
        local ok, data, err = pcall(conn.codec.encode, conn.codec, job.data)
        if not ok or type(data) ~= "string" then return disconnect(ok and err or "wire_error") end
        -- The stream cipher has advanced. A failed write invalidates it.
        local sent, why = conn.ws:send(data, true)
        if not sent then return disconnect(why or "io_error") end
        job.sent, job.data = true, nil
        deliver(conn)
    end

    local function receive(conn, chunk, binary)
        if not conn.open or binary ~= true or type(chunk) ~= "string" or #chunk > max_bytes then
            return disconnect("invalid_response")
        end
        local ok, packets, err = pcall(conn.codec.feed, conn.codec, chunk)
        if not ok or type(packets) ~= "table" then
            return disconnect(ok and err or "invalid_response")
        end
        -- Queue the complete batch before invoking LuaGram. It can consume
        -- more than one packet via successive poll frames in this callback.
        for _, data in ipairs(packets) do
            if not envelope(data) or data:sub(1, 8) ~= conn.id then
                return disconnect("invalid_response")
            end
            if #conn.queue >= max_packets or #data > max_bytes - conn.bytes then
                return disconnect("limit_exceeded")
            end
            conn.queue[#conn.queue + 1] = data
            conn.bytes = conn.bytes + #data
        end
        deliver(conn)
    end

    local function connect(id)
        local ok, codec, err = pcall(wire.new, io, dc)
        if not ok or not codec then return disconnect(ok and err or "wire_error") end
        local conn = {id = id, codec = codec, queue = {}, bytes = 0}
        link = conn
        conn.ws, err = ctx.net:websocket({
            url = "wss://" .. hosts[dc] .. ".web.telegram.org/apiws", protocol = "binary",
        }, {
            on_open = function(_, ws)
                if link ~= conn or conn.closing or conn.open then return end
                conn.open = true
                local sent, why = ws:send(codec.header, true)
                if not sent then return disconnect(why or "io_error") end
                send(conn)
            end,
            on_message = function(_, _, chunk, binary)
                if link == conn and not conn.closing then receive(conn, chunk, binary) end
            end,
            on_close = function(_, _, _, _, why)
                if link ~= conn then return end
                link = nil
                if not conn.closing and pending then complete(pending, nil, why or "io_error") end
            end,
        })
        if not conn.ws then
            link = nil
            disconnect(err or "io_error")
        end
    end

    function channel:exchange(data, done)
        local job = {done = done}
        function job:cancel()
            self.done = nil
            if pending == self then disconnect() end
        end
        local function reject(err)
            complete(job, nil, err)
            return job
        end
        if closed then return reject("inactive") end
        if pending or (link and link.closing) then return reject("transport_busy") end
        if math.type(dc) ~= "integer" or not hosts[dc] then return reject("invalid_endpoint") end
        if ctx.lock or not ctx.net or not ctx.net.websocket then return reject("network_unavailable") end
        if not envelope(data) or #data > 65532 then return reject("invalid_body") end
        local id = data:sub(1, 8)
        if link and link.id ~= id then return reject("invalid_body") end
        if not io.now() then return reject("invalid_clock") end
        job.timer = io.after(45000, function()
            if pending == job then disconnect("timeout") end
        end)
        if not job.timer then return reject("timer_unavailable") end
        job.data, pending = data, job
        if link then send(link) else connect(id) end
        return job
    end

    function channel:close()
        closed = true
        if pending then pending:cancel() else disconnect() end
    end
    return channel
end

return M
