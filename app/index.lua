local tr = require("i18n").tr
local provider = require("provider")
local vault = require("vault")
local standby = require("standby")
local xtapp = require("luagram.xtapp")
local ctx, ui, flow, opening, confirming, receiver, connection
local home, settings, resumeInbox, forget, link
local sessionKey, dashboard

local function cancel()
    sessionKey, dashboard = nil, nil
    if ui and ui.release_thread then ui:release_thread() end
    if flow then flow:cancel() end
    if opening then opening:cancel() end
    if receiver then receiver:cancel() end
    if connection then connection.close(); connection = nil end
    flow, opening, confirming, resumeInbox, receiver = nil, nil, nil, nil, nil
end

local function info(title, body, back)
    back = back or home
    ui:show({title = title, body = body, back = back, actions = {{text = tr("Back"), run = back}}})
end

local function open(session, linked_client)
    if ctx.budget then ctx.budget:extend() end
    local io = linked_client and linked_client.io or require("transport").new(ctx)
    connection = io
    if not io.now() then return info(tr("Check the clock"), tr("Set the reader’s date and time and try again.")) end
    local post = io.post
    function io.post(url, body, done)
        return post(url, body, function(...)
            -- A network completion gets its own budget on the reader.
            if ctx.budget then ctx.budget:extend() end
            done(...)
        end)
    end
    local client = linked_client or require("luagram.client").new(io, session, require("identity")())
    dashboard = require("dashboard").new(ctx)
    receiver = require("receive").new(ctx, ui, function()
        dashboard:clear()
        cancel()
        if not vault.exists(ctx) then return info(tr("Session expired"), tr("Sign in")) end
        ui:show({title = tr("Session expired"), back = home,
            body = tr("Remove the local session, then link this reader again."),
            actions = {{text = tr("Forget this reader"), run = function() forget(home) end},
                {text = tr("Back"), run = home}}})
    end)
    require("chats").open(ctx, ui, client, home, settings, receiver, function()
        if standby.default(ctx) then
            confirming = "default"
            ctx.lockscreen:set_default()
        end
    end, dashboard)
end

local function about(back)
    return function() require("about")(ctx, ui, back) end
end

local function unavailable(message)
    local function retry() unavailable(message) end
    ui:show({title = tr("Sign-in unavailable"), back = home,
        body = message,
        actions = {
            {text = tr("About & support"), run = about(retry)},
            {text = tr("Back"), run = home},
        }})
end

local function login_error(err)
    -- Only the publisher's private build requires enrollment. The QR
    -- represents this installation's public key, never a Telegram session.
    if err == "preview_recipient" and provider.public_key and not vault.exists(ctx) then
        local key = provider.public_key(ctx)
        if type(key) == "string" and #key == 64 and key:match("^[a-f0-9]+$") then
            local code = ctx.qr and ctx.qr:encode(key, {size = 272})
            if code then
                return ui:show({title = tr("Reader activation"), qr = code, back = home,
                    body = tr("Scan this public key with your phone camera and send it to the publisher of this private build."),
                    actions = {{text = tr("Back"), run = home}}})
            end
        end
    end
    local message = provider.guidance and provider.guidance(err)
    if message then return unavailable(message) end
    if err == "setup_required" and provider.reset then provider.reset() end
    if err == "cancelled" then return home() end
    if err == "setup_required" then return unavailable(tr("This build is missing its Telegram app credentials.")) end
    if err == "invalid_key" then return unavailable(tr("This reader cannot protect a saved session.")) end
    if err == "key_unavailable" then return unavailable(tr("Papergram could not start a secure Telegram connection.")) end
    if err == "network_error" then return unavailable(tr("Telegram request failed")) end
    if err == "locked" then
        return ui:show({title = tr("Could not link"), back = home, actions = {
            {text = tr("Try again"), run = link}, {text = tr("Forget this reader"), run = function() forget(home) end},
        }})
    end
    local messages = {
        invalid_clock = tr("Check the date and time on your reader."),
        keyboard_unavailable = tr("Keyboard unavailable"),
        qr_unavailable = tr("QR unavailable"),
    }
    info(tr("Could not link"), messages[err] or tr("Telegram could not confirm the sign-in. Try again."))
end

function link()
    local saved = vault.exists(ctx)
    local page = ui:show({title = saved and tr("Refreshing chats…") or tr("Link with Telegram"),
        body = not saved and tr("Checking Telegram…") or nil,
        actions = {{text = tr("Cancel"), run = home}}, back = home})
    local job = provider.open(ctx, saved, function(access, reason)
        if not ui:active(page) then return end
        opening = nil
        if not access then return login_error(reason) end
        if saved then
            local session, err = vault.load(ctx, access.key)
            if err == "pin_required" then
                return require("pin").unlock(ctx, ui, access.key, home, function(unlocked)
                    sessionKey = access.key
                    open(unlocked)
                end)
            end
            if not session then return login_error("locked") end
            sessionKey = access.key
            return open(session)
        end

        local finished = false
        local function notify(status, value, detail)
            if finished then return end
            if status == "connecting" or status == "verifying" then
                ui:show({title = tr("Link with Telegram"),
                    body = status == "verifying" and tr("Checking password…") or tr("Requesting a fresh code…"),
                    actions = {{text = tr("Cancel"), run = home}}, back = home})
                return
            elseif status == "password" then
                local prompt = detail == "incorrect" and tr("Incorrect password. Try again.")
                    or tr("Enter your two-step verification password.")
                local page = ui:show({title = tr("Telegram password"), body = prompt, back = home,
                    actions = {{text = tr("Cancel"), run = home}}})
                local title = detail == "incorrect" and tr("Try again") or tr("Telegram password")
                local _, err = ctx.input:text({title = title, secret = true, max_bytes = 256},
                    function(_, text)
                        if ui:active(page) then value:password(text) end
                    end)
                if err then
                    value:cancel()
                    finished, flow = true, nil
                    login_error("keyboard_unavailable")
                end
                return
            elseif status == "qr" then
                local ok, code = pcall(xtapp.new(ctx).qr, value.url, 312)
                if ok and code then
                    ui:show({title = tr("Link with Telegram"), qr = code, back = home,
                        hint = not access.key and tr("Session only · sign in again after closing") or nil,
                        body = tr("On your phone, open Telegram.\nGo to Settings, then Devices.\nChoose Link Desktop Device and scan."),
                        actions = {{text = tr("Cancel"), run = home}}})
                    return
                end
                if flow then flow:cancel() end
                value = "qr_unavailable"
            end
            finished, flow = true, nil
            if status ~= "authorized" then return login_error(value) end
            if provider.reset then provider.reset() end
            if not access.key then return open(value, detail) end
            -- Verify the saved bytes before fetching personal data.
            local saved_session = vault.seal(ctx, value, access.key) and vault.load(ctx, access.key)
            if not saved_session or saved_session.auth_key ~= value.auth_key or saved_session.dc ~= value.dc
                or saved_session.api_id ~= value.api_id then
                detail.io.close()
                return info(tr("Session not saved"), tr("Check Telegram Devices and remove this sign-in."))
            end
            sessionKey = access.key
            open(saved_session, detail)
        end
        local pending = require("login").start(ctx, access.login, notify)
        if finished then pending:cancel() else flow = pending end
    end, page)
    if ui:active(page) then opening = job end
end

local function enable()
    local ok, err = standby.enable(ctx)
    if ok then return settings() end
    if err == "confirmation_required" then
        confirming = "settings"
        return ctx.lockscreen:set_default()
    end
    info(tr("Standby is off"), tr("Standby needs secure access to the saved session."), settings)
end

local function disable()
    if standby.disable(ctx) then return settings() end
    info(tr("Check lock screen"), tr("Could not clear the saved count. Check storage and try again."), settings)
end

function forget(back)
    back = back or settings
    local function remove()
        if not require("dashboard").clear(ctx) then
            return info(tr("Could not remove session"), tr("Check reader storage and try again."), back)
        end
        ctx.state.widgetPreview = nil
        if not standby.disable(ctx) or not vault.erase(ctx) then
            return info(tr("Could not remove session"), tr("Check reader storage and try again."), back)
        end
        cancel()
        if provider.reset then provider.reset() end
        info(tr("Session removed"), tr("Revoke this reader in Telegram under Settings and Devices."))
    end
    ui:show({title = tr("Forget this reader?"), back = back,
        body = tr("Delete the encrypted session and unread count from this reader. To revoke access on Telegram, remove this device in Telegram’s Devices menu too."),
        actions = {{text = tr("Cancel"), run = back}, {text = tr("Remove local session"), run = remove}}})
end

local function inbox()
    local return_to = resumeInbox or home
    resumeInbox = nil
    return_to()
end

local function previews()
    local function apply(enabled)
        if dashboard:toggle(enabled) then return settings() end
        info(tr("Could not save update"), tr("Check reader storage and try again."), settings)
    end
    if ctx.state.widgetPreview then return apply(false) end
    ui:show({title = tr("Widget previews"), back = settings,
        body = tr("Show the latest message on the dashboard? Xteink saves this text outside Papergram."),
        actions = {{text = tr("Cancel"), run = settings},
            {text = tr("Enable previews"), run = function() apply(true) end}}})
end

function settings(resume)
    if resume then resumeInbox = resume end
    local actions, active = {}, standby.enabled(ctx)
    local function add(text, icon, fn, toggle)
        actions[#actions + 1] = {text = text, icon = icon, run = fn, toggle = toggle}
    end
    local function reverse()
        ctx.state.reverseScroll = not ctx.state.reverseScroll
        if ctx.save_state then ctx:save_state() end
        settings()
    end
    add(ctx.state.reverseScroll and tr("Scrolling · Reversed") or tr("Scrolling · Normal"), "scroll", reverse, not not ctx.state.reverseScroll)
    if vault.exists(ctx) then
        add(tr("Standby"), "standby", active and disable or enable, not not active)
        if dashboard and dashboard:available() and vault.can_preview(ctx) then
            add(tr("Widget previews"), "widget", previews, ctx.state.widgetPreview == true)
        end
        if sessionKey then
            add(tr("App PIN"), "pin", function()
                require("pin").settings(ctx, ui, sessionKey, settings)
            end)
        end
        add(tr("Forget this reader"), "forget", forget)
        local protected = vault.has_pin(ctx)
        add(protected and tr("Lock Papergram") or tr("Exit"), protected and "lock" or "exit", function()
            require("pin").lock(ctx, ui, sessionKey, settings, home)
        end)
    end
    add(tr("About & support"), "info", about(settings))
    add(tr("Back to chats"), "back", inbox)
    ui:show({title = tr("Settings"), actions = actions, back = inbox, menu = true, settings = true,
        body = (ctx.state.reverseScroll and tr("Down shows older messages.") or tr("Up shows older messages.")) ..
            (#actions < 8 and " " .. tr("Standby checks the unread count every ten minutes when enabled.") or "")})
end

function home()
    cancel()
    local label = tr("Sign in")
    if vault.exists(ctx) then
        -- Only startup resumes automatically. Back and Exit must never
        -- start another request or leave the old inbox on screen.
        if not vault.has_pin(ctx) then return ctx:quit() end
        label = tr("Unlock")
    end
    ui:show({welcome = true, actions = {{text = label, run = link}}})
end

function on_load(context)
    ctx = context
    if provider.prepare then provider.prepare(ctx) end
    require("i18n").init(ctx)
    require("emoji").init(ctx)
    ui = require("screen").new(ctx)
    -- Both the launcher and a dashboard tap enter here. Only a successful
    -- authenticated vault load in link() can start the Telegram transport.
    local saved = vault.exists(ctx)
    local protected = saved and vault.has_pin(ctx)
    -- Never carry a snapshot into a new account. An opt-in belongs to
    -- the same unprotected installation and survives routine restarts.
    if not saved or protected then
        require("dashboard").clear(ctx)
        if ctx.state.widgetPreview ~= nil then
            ctx.state.widgetPreview = nil
            if ctx.save_state then ctx:save_state() end
        end
    elseif ctx.state.widgetPreview then
        -- Republish only after authenticating the saved record.
        require("dashboard").clear(ctx)
    end
    if saved and not protected then return link() end
    home()
end

function on_draw(_, g)
    ui:draw(g)
end

function on_input(_, ev)
    return ui:input(ev)
end

function on_pause()
    ui:mask()
end

function on_resume()
    if confirming then
        local manual = confirming == "settings"
        confirming = nil
        if ctx.lockscreen:is_default() then
            if manual then enable() else standby.enable(ctx) end
        else
            standby.decline(ctx)
            if manual then settings() end
        end
    end
end

function on_leave()
    if provider.reset then provider.reset() end
    cancel()
    ui:close()
end
