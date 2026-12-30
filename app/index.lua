local tr = require("i18n").tr
local provider = require("provider")
local vault = require("vault")
local standby = require("standby")
local xtapp = require("luagram.xtapp")
local ctx, ui, flow, testing, confirming, receiver, connection
local home, settings, resumeInbox, forget

local function cancel()
    if flow then flow:cancel() end
    if testing then testing:cancel() end
    if receiver then receiver:cancel() end
    if connection then connection.close(); connection = nil end
    flow, testing, confirming, resumeInbox, receiver = nil, nil, nil, nil, nil
end

local function info(title, body, back)
    back = back or home
    ui:show({title = title, body = body, back = back, actions = {{text = tr("Back"), run = back}}})
end

local function network(back)
    back = back or settings
    local function cancel_check()
        if testing then testing:cancel(); testing = nil end
        back()
    end
    local page = ui:show({title = tr("Checking Telegram…"), actions = {}, back = cancel_check,
        body = tr("Contacting Telegram over Wi-Fi. No account or messages are needed."), hint = tr("Back to cancel")})
    local function complete(ok, err, transport)
        if not ui:active(page) then return end
        testing = nil
        if ok then
            info(tr("Telegram responded"), tr("Telegram returned a matching response. No login was attempted.") .. "\n\n" .. transport, back)
        elseif err == "invalid_clock" then
            info(tr("Check the clock"), tr("Set the reader’s date and time and try again."), back)
        else
            local message = require("network")(err)
            if transport then
                message = message .. "\n\n" .. tr("Secure WebSocket request failed.")
            end
            info(tr("Telegram request failed"), message, back)
        end
    end
    local job = require("probe")(ctx, complete)
    if ui:active(page) then testing = job end
end

local function open(session)
    if ctx.budget then ctx.budget:extend() end
    local io = require("transport").new(ctx)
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
    local client = require("luagram.client").new(io, session, {
        device = "LeafGram / " .. ctx.device.model, system = "XTApp", version = "0.1.0",
    })
    receiver = require("receive").new(ctx, ui, function()
        cancel()
        ui:show({title = tr("Session expired"), back = home,
            body = tr("Remove the local session, then link this reader again."),
            actions = {{text = tr("Forget this reader"), run = forget}, {text = tr("Back"), run = home}}})
    end)
    require("chats").open(ctx, ui, client, home, settings, receiver)
end

local function unavailable(route)
    ui:show({title = tr("Sign-in unavailable"), back = home,
        body = route and tr("Telegram replied. This build cannot finish the key exchange.") .. "\n\n" .. route
            or tr("LeafGram could not start a secure Telegram connection."),
        actions = {
            {text = tr("Check connection"), run = function() network(unavailable) end},
            {text = tr("Back"), run = home},
        }})
end

local function login_error(err)
    if err == "cancelled" then return home() end
    if err == "key_unavailable" or err == "setup_required" or err == "password_required" then
        return unavailable()
    end
    local messages = {
        invalid_clock = tr("Check the date and time on your reader."),
        keyboard_unavailable = tr("Keyboard unavailable"),
        qr_unavailable = tr("QR unavailable"),
        locked = tr("Try again"),
    }
    info(tr("Could not link"), messages[err] or tr("Telegram could not confirm the sign-in. Try again."))
end

local function link()
    local saved = vault.exists(ctx)
    local page = ui:show({title = tr("Link with Telegram"), body = tr("Checking Telegram…"),
        actions = {{text = tr("Cancel"), run = home}}, back = home})
    local job = provider.open(ctx, saved, function(access, reason, route)
        if not ui:active(page) then return end
        testing = nil
        if not access and reason == "key_unavailable" then return unavailable(route) end
        if not access and reason == "transport_failed" then
            return info(tr("Telegram request failed"), require("network")(route), home)
        end
        if not access then return login_error(reason) end
        if saved then
            local session = vault.load(ctx, access.key)
            if not session then return login_error("locked") end
            return open(session)
        end

        local finished = false
        local function notify(status, value, detail)
            if finished then return end
            if status == "connecting" then
                ui:show({title = tr("Link with Telegram"), body = tr("Requesting a fresh code…"),
                    actions = {{text = tr("Cancel"), run = home}}, back = home})
                return
            elseif status == "password" then
                local prompt = detail == "incorrect" and tr("Incorrect password. Try again.")
                    or tr("Enter your two-step verification password.")
                local page = ui:show({title = tr("Telegram password"), body = prompt, back = home,
                    actions = {{text = tr("Cancel"), run = home}}})
                local _, err = ctx.input:text({title = tr("Telegram password"), secret = true, max_bytes = 256},
                    function(_, text)
                        if ui:active(page) then value:password(text) end
                    end)
                if err then value:cancel(); login_error("keyboard_unavailable") end
                return
            elseif status == "qr" then
                local code = xtapp.new(ctx).qr(value.url, 312)
                if code then
                    ui:show({title = tr("Link with Telegram"), qr = code, back = home,
                        body = tr("On your phone, open Telegram.\nGo to Settings, then Devices.\nChoose Link Desktop Device and scan."),
                        actions = {{text = tr("Cancel"), run = home}}})
                    return
                end
                if flow then flow:cancel() end
                value = "qr_unavailable"
            end
            finished, flow = true, nil
            if status ~= "authorized" then return login_error(value) end
            -- Verify the saved bytes before fetching personal data.
            local saved_session = vault.seal(ctx, value, access.key) and vault.load(ctx, access.key)
            if not saved_session or saved_session.auth_key ~= value.auth_key or saved_session.dc ~= value.dc
                or saved_session.api_id ~= value.api_id then
                return info(tr("Session not saved"), tr("Check Telegram Devices and remove this sign-in."))
            end
            open(saved_session)
        end
        local pending = require("login").start(ctx, access.login, notify)
        if finished then pending:cancel() else flow = pending end
    end)
    if ui:active(page) then testing = job end
end

local function enable()
    local ok, err = standby.enable(ctx)
    if ok then return settings() end
    if err == "confirmation_required" then
        confirming = true
        return ctx.lockscreen:set_default()
    end
    info(tr("Standby is off"), tr("Standby needs secure access to the saved session."), settings)
end

local function disable()
    if standby.disable(ctx) then return settings() end
    info(tr("Check lock screen"), tr("Could not clear the saved count. Check storage and try again."), settings)
end

function forget()
    local function remove()
        if not standby.disable(ctx) or not vault.erase(ctx) then
            return info(tr("Could not remove session"), tr("Check reader storage and try again."), settings)
        end
        info(tr("Session removed"), tr("Revoke this reader in Telegram under Settings and Devices."))
    end
    ui:show({title = tr("Forget this reader?"), back = settings,
        body = tr("Delete the encrypted session and unread count from this reader. To revoke access on Telegram, remove this device in Telegram’s Devices menu too."),
        actions = {{text = tr("Cancel"), run = settings}, {text = tr("Remove local session"), run = remove}}})
end

local function inbox()
    local return_to = resumeInbox or home
    resumeInbox = nil
    return_to()
end

function settings(resume)
    if resume then resumeInbox = resume end
    local actions, active = {}, standby.enabled(ctx)
    local function add(text, fn)
        actions[#actions + 1] = {text = text, run = fn}
    end
    local function reverse()
        ctx.state.reverseScroll = not ctx.state.reverseScroll
        settings()
    end
    add(ctx.state.reverseScroll and tr("Scrolling · Reversed") or tr("Scrolling · Normal"), reverse)
    if vault.exists(ctx) then
        add(active and tr("Turn off standby") or tr("Enable standby"), active and disable or enable)
        add(tr("Forget this reader"), forget)
        add(tr("Lock LeafGram"), home)
    end
    add(tr("Test connection"), network)
    add(tr("Back to chats"), inbox)
    ui:show({title = tr("Settings"), actions = actions, back = inbox,
        body = tr("LeafGram uses the Telegram API.") .. "\n\n" ..
            (ctx.state.reverseScroll and tr("Down shows older messages.") or tr("Up shows older messages.")) ..
            " " .. tr("Standby checks the unread count every ten minutes when enabled.")})
end

function home()
    cancel()
    local label = vault.exists(ctx) and tr("Unlock chats") or tr("Sign in")
    ui:show({welcome = true, actions = {{text = label, run = link}}})
end

function on_load(context)
    ctx = context
    require("i18n").init(ctx)
    ui = require("screen").new(ctx)
    home()
end

function on_draw(_, g)
    ui:draw(g)
end

function on_input(_, ev)
    return ui:input(ev)
end

function on_resume()
    if confirming then
        confirming = nil
        if ctx.lockscreen:is_default() then enable() else settings() end
    end
end

function on_leave()
    cancel()
    ui:close()
end
