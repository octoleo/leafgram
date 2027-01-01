-- Telegram account authorization always belongs to this reader. The paired
-- browser supplies only fresh, still-unlinked transport material and SRP proofs.
local wire = require("phone_channel")
local xtapp = require("luagram.xtapp")
local login = require("login")
local M = {}

local function password_request(params, attempt)
    local algo, b = params.current_algo, params.srp_B
    assert(algo._ == "passwordKdfAlgoSHA256SHA256PBKDF2HMACSHA512iter100000SHA256ModPow")
    assert(#params.srp_id == 8 and #b > 0 and #b <= 256)
    assert(#algo.salt1 > 0 and #algo.salt1 <= 256 and #algo.salt2 > 0 and #algo.salt2 <= 256)
    local group = require("luagram.big").public_group(algo.p, algo.g)
    b = ("\0"):rep(256 - #b) .. b
    assert(group:valid(b))
    return table.concat({"P", attempt, algo.g, wire.hex(algo.salt1), wire.hex(algo.salt2),
        wire.hex(b), wire.hex(params.srp_id)}, ":"), group
end

function M.start(ctx, registration, events)
    local config = require("phone_config")
    local io, flow, helper = xtapp.new(ctx), {}, {}
    local finished, timer, retry, ws, channel, inner, client
    local local_ok, remote_ok, ready, attempts, proofs = false, false, false, 0, 0
    local pending, releasing, deadline, started
    local open, begin, consume

    local function release()
        if timer then timer:cancel(); timer = nil end
        if retry then retry:cancel(); retry = nil end
        if channel then channel:clear(); channel = nil end
        local socket = ws
        ws, pending, releasing = nil, nil, nil
        if socket then socket:close() end
    end

    function flow:cancel()
        if finished then return end
        finished = true
        release()
        if inner then inner:cancel(); inner = nil end
        if client then client.io.close(); client = nil end
        ctx.device:keep_awake(0)
    end

    local function fail(reason)
        if finished then return end
        flow:cancel()
        events("error", reason)
    end

    local function active()
        if finished then return false end
        local now = io.now()
        if not now or now < started or now >= deadline then fail("expired"); return false end
        return true
    end

    local function flush()
        if ready and pending and not pending.sent then
            pending.sent = true
            if not ws:send(pending.frame, false) then return fail("network_error") end
        end
    end

    local function retry_open()
        if finished or retry then return end
        attempts = attempts + 1
        if attempts > 5 then return fail("network_error") end
        retry = io.after(math.min(2000, 250 * attempts), function()
            retry = nil
            if active() then open() end
        end)
        if not retry then fail("network_error") end
    end

    function open()
        if finished or ws then return end
        ready = false
        if pending then pending.sent = false end
        local socket, err = ctx.net:websocket({
            url = channel.endpoint,
            headers = {["user-agent"] = "Papergram/" .. require("app_version") .. " (+https://github.com/octoleo/papergram)"},
        }, {
            on_open = function() end,
            on_message = function(_, peer, data, binary)
                if peer ~= ws or not active() or releasing then return end
                if binary or type(data) ~= "string" or #data > 4096 then return fail("login_failed") end
                if ctx.budget then ctx.budget:extend() end
                if not pcall(consume, data) then fail("login_failed") end
            end,
            on_close = function(_, peer, code)
                if peer ~= ws or finished then return end
                ws, ready = nil, false
                if not active() then return end
                if releasing then
                    local resume = releasing
                    releasing = nil
                    if not pcall(resume) then fail("login_failed") end
                elseif code == 4001 then fail("expired")
                else retry_open() end
            end,
        })
        ws = socket
        if not ws then
            if err == "invalid_argument" then return fail("network_error") end
            retry_open()
        end
    end

    -- Only one request is outstanding. On disconnect, retry its exact sealed
    -- bytes. Wait for the host's close callback before resuming Telegram.
    local function request(adapter, data, decode, done)
        assert(not pending and not releasing)
        local job = {frame = channel:seal(data), decode = decode, done = done}
        pending = job
        function job:cancel()
            if pending == self then pending = nil end
            self.done = nil
        end
        adapter.suspend(function()
            if finished or pending ~= job then return end
            if ws then flush() else open() end
        end)
        return job
    end

    function helper.create(adapter, dc, id, done)
        return request(adapter, "K:" .. dc .. ":" .. id, function(response)
            local target, data = response:match("^K:([1-5]):([0-9a-f]+)$")
            assert(tonumber(target) == dc and #data == 512)
            return {dc = dc, api_id = id, auth_key = wire.raw(data)}
        end, done)
    end

    function helper.proof(adapter, params, _, done)
        proofs = proofs + 1
        assert(proofs <= 4)
        local data, group = password_request(params, proofs)
        return request(adapter, data, function(response)
            local a, m = response:match("^P:([0-9a-f]+):([0-9a-f]+)$")
            assert(a and #a == 512 and #m == 64 and group:valid(wire.raw(a)))
            return {_ = "inputCheckPasswordSRP", srp_id = params.srp_id,
                A = wire.raw(a), M1 = wire.raw(m)}
        end, done)
    end

    local function authorized(session, connected, user)
        client = connected
        release()
        local id = require("luagram.tl").decimal(user.id)
        if not id:match("^[1-9]%d*$") then return fail("uncertain") end
        local name = require("account").title({title = user.first_name, username = user.username})
        ctx.device:keep_awake(60000)
        timer = io.after(60000, function() fail("uncertain") end)
        if not timer then return fail("uncertain") end
        events("confirm_account", name .. "\nID " .. id, function()
            if finished then return end
            finished = true
            timer:cancel()
            client, inner = nil, nil
            ctx.device:keep_awake(0)
            events("authorized", session, connected)
        end)
    end

    local function progress(status, value, detail, user)
        if finished then
            if status == "authorized" then detail.io.close() end
            return
        end
        if status == "authorized" then
            if not pcall(authorized, value, detail, user) then fail("uncertain") end
        elseif status == "password" then
            events("password")
            if not finished then value:password() end
        elseif status == "error" then fail(value)
        else events(status, value, detail) end
    end

    function begin()
        if not local_ok or not remote_ok or inner or not active() then return end
        events("preparing")
        if finished then return end
        inner = login.start(ctx, registration, progress, helper)
        if finished then inner:cancel() end
    end

    function consume(frame)
        if frame == "!ready" then
            ready = true
            return flush()
        end
        if frame == "!away" then
            ready = false
            if pending then pending.sent = false end
            return
        end
        assert(ready)
        if frame:sub(1,1) == "H" then
            local code = channel:pair(frame)
            if code then
                events("confirm", code, function()
                    if finished or local_ok then return end
                    local_ok = true
                    if not pcall(begin) then fail("login_failed") end
                end)
            end
            return
        end
        local data = channel:open(frame)
        if not data then return end
        if data == "C" then return fail("cancelled") end
        if data == "E" then return fail("network_error") end
        if not remote_ok then
            assert(data == "OK")
            remote_ok = true
            return begin()
        end
        local job = assert(pending)
        assert(job.sent)
        local result = job.decode(data)
        pending, attempts = nil, 0
        releasing = function()
            if job.done then job.done(result) end
        end
        ws:close()
    end

    local function start()
        if ctx.lock or not config.url or not config.relay or not login.configured(registration)
            or not ctx.net or not ctx.net.websocket then return fail("setup_required") end
        started = io.now()
        if not started then return fail("invalid_clock") end
        deadline = started + 180
        if ctx.budget then ctx.budget:extend() end
        local qr
        channel, qr = wire.new(ctx, config)
        ctx.device:keep_awake(180000)
        timer = io.after(180000, function() fail("expired") end)
        if not timer then return fail("timer_unavailable") end
        events("pair", qr)
        if not finished then open() end
    end
    if not pcall(start) then fail("login_failed") end
    return flow
end

return M
