-- Foreground only. The host supplies fresh, unauthorised MTProto keys per DC.
-- Never send the login URL to a QR service or persist it with the session.
local M = {}

local function valid_dc(dc)
    return math.type(dc) == "integer" and dc >= 1 and dc <= 5
end

local function configured(p)
    if type(p) ~= "table" or type(p.key) ~= "function" or not valid_dc(p.dc)
        or math.type(p.api_id) ~= "integer" or p.api_id <= 0 or p.api_id > 0x7fffffff then
        return false
    end
    if p.auth ~= nil then return type(p.auth) == "function" end
    return type(p.api_hash) == "string" and #p.api_hash == 32 and p.api_hash:match("^%x+$")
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

-- notify(status, value, requested_dc) may run synchronously. The UI owns
-- the QR image. requested_dc is set only when its new key was unavailable.
function M.start(ctx, provider, notify)
    local flow, stopped, timer, job, adapter = {}, false
    function flow:cancel()
        if stopped then return end
        stopped = true
        if ctx.device and ctx.device.keep_awake then ctx.device:keep_awake(0) end
        if timer then timer:cancel(); timer = nil end
        if job then job:cancel(); job = nil end
        if adapter then adapter.close() end
    end

    local function fail(reason, dc)
        if stopped then return end
        flow:cancel()
        notify("error", reason, dc)
    end

    if not configured(provider) or ctx.lock then
        fail("setup_required")
        return flow
    end

    adapter = require("transport").new(ctx)
    local post = adapter.post
    function adapter.post(url, data, done)
        job = post(url, data, function(...)
            job = nil
            if not stopped then
                if ctx.budget then ctx.budget:extend() end
                done(...)
            end
        end)
        return job
    end

    local session, client, auth, accepted, stale, waiting
    local visited, keys = {}, {}
    local connect, result
    local function authorized(value, err)
        if stopped then return end
        if err == "PASSWORD_HASH_INVALID" then
            waiting = true
            return notify("password", flow, "incorrect")
        end
        local user = value and value.user
        if not user or value._ ~= "auth.authorization" or user._ ~= "user"
            or not user.self or user.bot or user.deleted then return fail("login_failed") end
        flow:cancel()
        notify("authorized", session)
    end

    -- Only Telegram can request two-step verification. A retry always
    -- fetches fresh account.getPassword parameters on the same DC.
    function flow:password(password)
        if stopped or not waiting then return end
        if type(password) ~= "string" or password == "" then return fail("cancelled") end
        waiting = false
        notify("connecting")
        if stopped then return end
        auth:password(function(params)
            if stopped then return end
            local proof = provider.proof(params, password)
            password = nil
            if proof and proof.srp_id == params.srp_id and type(proof.srp_id) == "string"
                and type(proof.A) == "string" and #proof.A == 256
                and type(proof.M1) == "string" and #proof.M1 == 32 then return proof end
        end, authorized)
    end

    -- Updates arrive while LuaGram is still processing a response. Poll only
    -- one request at a time and clear an expired QR even during a slow poll.
    local function display(token)
        local polling, hidden = false, false
        local function tick()
            if stopped then return end
            local now = adapter.now()
            if not now then return fail("invalid_clock") end
            if accepted or now >= token.expires or hidden then
                if not hidden then notify("connecting") end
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
        local now = adapter.now()
        if not now then return fail("invalid_clock") end
        if math.type(token.expires) ~= "integer"
            or type(token.url) ~= "string" or not token.url:match("^tg://login%?token=[%w_%-]+$") then
            return fail("login_failed")
        end
        -- A delayed response can already be stale. Retry once without ever
        -- displaying it, then stop if the clock also rejects the new token.
        if token.expires <= now then
            if stale then return fail("invalid_clock") end
            stale = true
            return auth:qr(result)
        end
        stale = false
        timer = adapter.after(1000, tick)
        if not timer then return fail("timer_unavailable") end
        notify("qr", token)
    end

    function result(token, err)
        if stopped then return end
        if err == "SESSION_PASSWORD_NEEDED" then
            if type(provider.proof) ~= "function" then return fail("password_required") end
            waiting = true
            return notify("password", flow)
        end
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
        client = require("luagram.client").new(adapter, key, {
            device = "LeafGram",
            on_update = function(update) accepted = accepted or scanned(update) end,
        })
        if provider.auth then return provider.auth(client) end
        return client:auth(provider.api_hash)
    end

    function connect(dc, migration)
        if not valid_dc(dc) or visited[dc] then return fail("login_failed") end
        visited[dc] = true
        local answered = false
        local ok = pcall(provider.key, dc, function(key)
            if stopped or answered then return end
            answered = true
            if not pcall(require("luagram.session").validate, key) or key.test
                or key.dc ~= dc or key.api_id ~= provider.api_id or keys[key.auth_key]
                or key.auth_key == ("\0"):rep(256) then return fail("key_unavailable", dc) end
            local bound, api = pcall(bind, key)
            if not bound then return fail("key_unavailable", dc) end
            if (type(api) ~= "table" and type(api) ~= "userdata")
                or type(api.qr) ~= "function" or type(api.import_qr) ~= "function"
                or type(api.password) ~= "function" then return fail("setup_required") end
            auth = api
            if migration then
                auth:import_qr(migration, result)
            else
                auth:qr(result)
            end
        end)
        if not ok then fail("key_unavailable", dc) end
    end

    if not adapter.now() then fail("invalid_clock")
    else
        if ctx.device and ctx.device.keep_awake then ctx.device:keep_awake(300000) end
        notify("connecting")
        connect(provider.dc)
    end
    return flow
end

return M
