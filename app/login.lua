-- Foreground login. Telegram gives each data center a separate authorization
-- key. Only the final, signed-in session is eligible for local persistence.
local M = {}

local function valid_dc(dc)
    return math.type(dc) == "integer" and dc >= 1 and dc <= 5
end

function M.configured(p)
    return type(p) == "table" and valid_dc(p.dc)
        and math.type(p.api_id) == "integer" and p.api_id > 0 and p.api_id <= 0x7fffffff
        and type(p.api_hash) == "string" and #p.api_hash == 32 and p.api_hash:match("^%x+$")
end

local function scanned(event)
    if not event then return false end
    if event._ == "updateLoginToken" then return true end
    if event.update and event.update._ == "updateLoginToken" then return true end
    for _, update in ipairs(event.updates or {}) do
        if update._ == "updateLoginToken" then return true end
    end
    return false
end

-- On the welcome screen, request one token but wait for Sign in before
-- displaying it or polling. Nothing is saved until Telegram authorizes us.
function M.start(ctx, registration, notify, assistant)
    local flow, stopped, timer, job, task, adapter, prepared = {}, false
    local awake_since
    local function awake(now)
        ctx.device:keep_awake(300000)
        awake_since = now
    end

    function flow:cancel()
        if stopped then return end
        stopped, prepared = true, nil
        if awake_since then ctx.device:keep_awake(0) end
        if timer then timer:cancel(); timer = nil end
        if task then task:cancel(); task = nil end
        if job then job:cancel(); job = nil end
        if adapter then adapter.close() end
    end

    local function fail(reason, dc)
        if stopped then return end
        flow:cancel()
        if notify then notify("error", reason, dc) end
    end

    if not M.configured(registration) or ctx.lock then
        fail("setup_required")
        return flow
    end

    local authorize = assistant or require("luagram.authorize")
    adapter = require("transport").new(ctx)
    if assistant then adapter.assisted = true end
    local post, after = adapter.post, adapter.after
    -- Renew the idle hold only while foreground work is making progress.
    -- Use LuaGram's existing continuations, never an idle polling timer.
    function adapter.after(ms, resume)
        if task and awake_since then
            local now = adapter.now()
            if now and now - awake_since >= 240 then awake(now) end
        end
        return after(ms, resume)
    end

    function adapter.post(url, data, done)
        local replied = false
        local request = post(url, data, function(...)
            if replied or stopped then return end
            replied, job = true, nil
            if ctx.budget then ctx.budget:extend() end
            done(...)
        end)
        if not replied and not stopped then job = request end
        return request
    end

    -- Both operations are cancellable. A synchronous failure or callback
    -- must never overwrite the job created by the next state.
    local function compute(operation, a, b, error_code, complete)
        local answered = false
        local ok, pending = pcall(operation, adapter, a, b, function(value, err)
            if stopped or answered then return end
            answered, task = true, nil
            if not value then
                if err == "invalid_clock" then return fail(err) end
                if err == "timeout" or err == "no_network" or err == "transport_failed"
                    or err == "io_error" or err == "network_unavailable" then return fail("network_error") end
                return fail(error_code, error_code == "key_unavailable" and a or nil)
            end
            complete(value)
        end)
        if not ok then return fail(error_code) end
        if stopped or answered then return end
        if not pending or type(pending.cancel) ~= "function" then return fail(error_code) end
        task = pending
    end

    local session, client, auth, accepted, stale, waiting, expired
    local visited, keys = {}, {}
    local connect, result
    local function authorized(value, err)
        if stopped then return end
        if err == "PASSWORD_HASH_INVALID" or err == "SRP_ID_INVALID" then
            waiting = true
            return notify("password", flow, err == "PASSWORD_HASH_INVALID" and "incorrect" or "expired")
        end
        local user = value and value.user
        if not user or value._ ~= "auth.authorization" or user._ ~= "user"
            or not user.self or user.bot or user.deleted then return fail("login_failed") end

        -- The inbox refreshes its visible page. Stop decoding unsolicited
        -- updates for QR scans once the login is complete.
        adapter.assisted = nil
        adapter.post, adapter.after, adapter.update = post, after, nil
        adapter, auth, registration = nil, nil, nil
        flow:cancel()
        notify("authorized", session, client, user)
    end

    -- Only Telegram can request two-step verification. Each retry obtains
    -- new parameters. Only the SRP proof is serialized into a request.
    function flow:password(password)
        if stopped or not waiting then return end
        if not assistant and (type(password) ~= "string" or password == "") then return fail("cancelled") end
        waiting = false
        awake(adapter.now())
        if not assistant then notify("verifying") end
        if stopped then return end
        client:request({ _ = "account.getPassword" }, function(params)
            if stopped then return end
            if not params or params._ ~= "account.password" or not params.has_password then
                return fail("login_failed")
            end
            compute(authorize.proof, params, password, "login_failed", function(proof)
                if type(proof) ~= "table" or proof._ ~= "inputCheckPasswordSRP"
                    or proof.srp_id ~= params.srp_id or type(proof.srp_id) ~= "string" or #proof.srp_id ~= 8
                    or type(proof.A) ~= "string" or #proof.A ~= 256
                    or type(proof.M1) ~= "string" or #proof.M1 ~= 32 then return fail("login_failed") end
                client:request({ _ = "auth.checkPassword", password = proof }, authorized)
            end)
            password = nil
        end)
    end

    -- Updates arrive while LuaGram is still processing a response. Poll only
    -- one request at a time and clear an expired QR even during a slow poll.
    local function display(token)
        local polling, hidden = false, false
        local function network_time()
            local now = adapter.now()
            return now and now + (client.transport and client.transport.offset or session.time_offset or 0)
        end
        local function tick()
            if stopped then return end
            local now = network_time()
            if not now then return fail("invalid_clock") end
            if accepted or now >= token.expires or hidden then
                -- A scan can arrive in a poll that outlived the displayed code.
                if accepted then notify("signing_in")
                elseif not hidden then notify("refreshing") end
                hidden = true
                if not stopped and not polling then
                    accepted = false
                    auth:qr(result)
                end
                return
            end
            timer = adapter.after(1000, tick)
            if not timer then return fail("timer_unavailable") end
            if polling then return end
            polling = true
            client:poll(function(ok)
                if stopped then return end
                polling = false
                if not ok then return fail("network_error") end
                if accepted or hidden then
                    timer:cancel()
                    tick()
                end
            end)
        end
        local now = network_time()
        if not now then return fail("invalid_clock") end
        if math.type(token.expires) ~= "integer"
            or type(token.url) ~= "string" or not token.url:match("^tg://login%?token=[%w_%-]+$") then
            return fail("login_failed")
        end
        -- A delayed response can already be stale. Retry once without ever
        -- displaying it, then stop if the clock also rejects the new token.
        if token.expires <= now or (assistant and token.expires - now < 12) then
            if stale then return fail("invalid_clock") end
            stale = true
            notify("refreshing")
            return auth:qr(result)
        end
        stale, expired = false, false
        timer = adapter.after(1000, tick)
        if not timer then return fail("timer_unavailable") end
        notify("qr", token)
    end

    function result(token, err)
        if stopped then return end
        if not notify then
            if token and token.url then prepared = token else flow:cancel() end
            return
        end
        if err == "SESSION_PASSWORD_NEEDED" then
            waiting = true
            return notify("password", flow)
        end
        -- A migration may finish after the one-use token has expired.
        -- Request a new code on the current DC without replaying the import.
        if err == "AUTH_TOKEN_EXPIRED" and not expired then
            expired, accepted = true, false
            notify("refreshing")
            return auth:qr(result)
        end
        if err == "API_ID_INVALID" or err == "API_ID_PUBLISHED_FLOOD" then return fail("setup_required") end
        if type(token) ~= "table" then return fail("login_failed") end
        if token.authorization then return authorized(token.authorization) end
        if token.dc and type(token.token) == "string" and token.token ~= "" then
            return connect(token.dc, token)
        end
        if token.url and token.expires then return display(token) end
        fail("login_failed")
    end

    local function bind(key)
        keys[key.auth_key] = true
        session, accepted = key, false
        adapter.salt = function(salt) key.salt = salt end
        local tl = require("luagram.tl")
        function adapter.update(bytes)
            local ok, event = pcall(tl.decode, bytes)
            if ok and scanned(event) then accepted = true end
        end
        client = require("luagram.client").new(adapter, key, require("identity")())
        return client:auth(registration.api_hash)
    end

    function connect(dc, migration)
        if not valid_dc(dc) or visited[dc] then return fail("login_failed") end
        visited[dc] = true
        compute(authorize.create, dc, registration.api_id, "key_unavailable", function(key)
            if not pcall(require("luagram.session").validate, key) or key.test
                or key.dc ~= dc or key.api_id ~= registration.api_id or keys[key.auth_key]
                or key.auth_key == ("\0"):rep(256) then return fail("key_unavailable", dc) end
            local bound, api = pcall(bind, key)
            if not bound then return fail("key_unavailable", dc) end
            auth = api
            if migration then
                auth:import_qr(migration, result)
            else
                auth:qr(result)
            end
        end)
    end

    function flow:sign_in(listener)
        if stopped then return false end
        notify = listener
        awake(adapter.now())
        if prepared then
            local token = prepared
            prepared = nil
            display(token) -- Recheck expiry at the moment of the tap.
        end
        return true
    end

    if not adapter.now() then fail("invalid_clock")
    else
        if notify then flow:sign_in(notify) end
        if not stopped then connect(registration.dc) end
    end
    return flow
end

return M
