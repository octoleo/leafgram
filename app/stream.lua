-- One foreground connection per Telegram DC. LuaGram authenticates packets,
-- matches RPC results and decides when to poll for the next packet. The
-- channel never resends a request, even if a connection fails during send.
local wire = require("wire")
local hosts = {"pluto", "venus", "aurora", "vesta", "flora"}
local zero = ("\0"):rep(8)
local max_packets, max_bytes = 4, 131072
local M = {}

-- Plain frames are only valid during key creation. LuaGram verifies the
-- complete transcript. Never accept a plain RPC or a return to plain mode.
local outgoing = {[0xbe7e8ef1]=true, [0xd712e4be]=true, [0xf5045f1f]=true}
local incoming = {[0x05162463]=true, [0xd0e8075c]=true, [0x79cb045d]=true,
                  [0x3bcbf734]=true, [0x46dc1fb9]=true, [0xa69dae02]=true}
local function envelope(data, reply)
    if type(data) ~= "string" or #data < 24 then return false end
    if data:sub(1, 8) ~= zero then return #data >= 72 and #data % 16 == 8 end
    local size, tag = string.unpack("<i4I4", data, 17)
    return #data <= 1024 and #data % 4 == 0 and size == #data - 20
        and data:byte(9) % 4 == (reply and 1 or 0)
        and (reply and incoming or outgoing)[tag] == true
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
            if not envelope(data, true) or data:sub(1, 8) ~= conn.id
                or (conn.id == zero and (not pending or #conn.queue > 0)) then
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
                if conn.released then return conn.released() end
                if not conn.closing and pending then complete(pending, nil, why or "io_error") end
            end,
        })
        if not conn.ws then
            link = nil
            disconnect(err or "io_error")
        end
    end

    function channel:queued()
        return link and not link.closing and #link.queue > 0
    end

    local function schedule(data, done, reading)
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
        if reading then
            if not link or not link.open or link.id == zero then return reject("inactive") end
        elseif not envelope(data) or #data > 65532 then
            return reject("invalid_body")
        end
        local id = reading and link.id or data:sub(1, 8)
        if link and link.id ~= id then
            if link.id ~= zero or #link.queue ~= 0 then return reject("invalid_body") end
            link.id = id
        end
        if not io.now() then return reject("invalid_clock") end
        job.timer = io.after(45000, function()
            if pending == job then disconnect("timeout") end
        end)
        if not job.timer then return reject("timer_unavailable") end
        job.data, pending = data, job
        if reading then
            job.sent = true
            deliver(link)
        elseif link then send(link) else connect(id) end
        return job
    end

    function channel:exchange(data, done)
        return schedule(data, done, false)
    end

    function channel:receive(done)
        return schedule(nil, done, true)
    end

    function channel:close(released)
        closed = true
        if released then
            if not link then return released() end
            link.released = released
        end
        if pending then pending:cancel() else disconnect() end
    end
    return channel
end

return M
