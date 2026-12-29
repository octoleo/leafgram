local tr = require("i18n").tr
local provider = require("provider")
local vault = require("vault")
local standby = require("standby")
local xtapp = require("luagram.xtapp")
local ctx, ui, flow, testing, confirming, receiver, preview
local home, settings, resumeInbox, forget

local function cancel()
    if flow then flow:cancel() end
    if testing then testing:cancel() end
    if receiver then receiver:cancel() end
    flow, testing, confirming, resumeInbox, receiver = nil, nil, nil, nil, nil
end

local function info(title, body, back)
    back = back or home
    ui:show({title = title, body = body, back = back, actions = {{text = tr("Back"), run = back}}})
end

local function sample()
    require("chats").open(ctx, ui, nil, home, settings)
end

local function network()
    local page = ui:show({title = tr("Checking Telegram…"), actions = {}, back = home,
        body = tr("Contacting Telegram over Wi-Fi. No account or messages are needed."), hint = tr("Back to cancel")})
    local function complete(ok, err)
        if not ui:active(page) then return end
        testing = nil
        if ok then
            info(tr("Telegram responded"), tr("This reader reached Telegram directly and received a matching response. No login was attempted."), settings)
        elseif err == "invalid_clock" then
            info(tr("Check the clock"), tr("Set the reader’s date and time and try again."), settings)
        else
            info(tr("Could not connect"), tr("Check your saved Wi-Fi network and try again."), settings)
        end
    end
    local job = require("probe")(ctx, complete)
    if ui:active(page) then testing = job end
end

local function open(session)
    if ctx.budget then ctx.budget:extend() end
    local io = xtapp.new(ctx)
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

local function login_error(err, dc)
    local messages = {
        invalid_clock = tr("Check the date and time on your reader."),
        key_unavailable = tr("The development reader needs a new transport key for data center {dc}.", {dc = dc or "?"}),
        keyboard_unavailable = tr("Keyboard unavailable"),
        missing_file = tr("The private development file is missing from this reader."),
        login_failed = tr("Telegram could not confirm the sign-in. Try again."),
        locked = tr("Check the unlock code and try again. A damaged file also prevents access."),
    }
    if err == "cancelled" then return home() end
    info(tr("Could not link"), messages[err] or tr("Check Wi-Fi and try again. If you already scanned a code, check Devices in Telegram."))
end

local function link()
    local saved = vault.exists(ctx)
    provider.open(ctx, saved, function(access, reason)
        if not access then return login_error(reason) end
        if saved then
            local session = vault.load(ctx, access.key)
            if not session then return login_error("locked") end
            return open(session)
        end

        local finished = false
        local function notify(status, value, dc)
            if finished then return end
            if status == "connecting" then
                ui:show({title = tr("Link with Telegram"), body = tr("Requesting a fresh code…"),
                    actions = {{text = tr("Cancel"), run = home}}, back = home})
                return
            elseif status == "password" then
                ctx.state.pending_link = {transfer = access.transfer, dc = dc}
                local function abandon()
                    ctx.state.pending_link = nil
                    home()
                end
                ui:show({title = tr("Finish on your computer"), back = abandon,
                    body = tr("Run tools/confirm on your computer for data center {dc}. Then choose Continue.", {dc = dc}),
                    actions = {{text = tr("Continue"), run = function() value:resume() end},
                        {text = tr("Cancel"), run = abandon}}})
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
            if status ~= "authorized" then return login_error(value, dc) end
            -- Only discard the transfer file after reading the new vault back.
            local saved_session = vault.seal(ctx, value, access.key) and vault.load(ctx, access.key)
            if not saved_session or saved_session.auth_key ~= value.auth_key or saved_session.dc ~= value.dc
                or saved_session.api_id ~= value.api_id then
                return info(tr("Session not saved"), tr("Revoke the new session under Telegram’s Settings and Devices. Remove any remaining development file."))
            end
            ctx.state.pending_link = nil
            if access.cleanup and not access.cleanup() then
                return info(tr("Remove development file"), tr("Delete leafgram.dev from this reader before opening the saved session."))
            end
            open(saved_session)
        end
        local pending = require("login").start(ctx, access.login, notify)
        if finished then pending:cancel() else flow = pending end
    end)
end

local function enable()
    local ok, err = standby.enable(ctx)
    if ok then return settings() end
    if err == "confirmation_required" then
        confirming = true
        return ctx.lockscreen:set_default()
    end
    info(tr("Standby is off"), tr("A sleeping reader needs secure access to its session. This build keeps the key off the reader and refreshes chats when you unlock."), settings)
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
    if vault.exists(ctx) and not preview then
        add(active and tr("Turn off standby") or tr("Enable standby"), active and disable or enable)
        add(tr("Forget this reader"), forget)
        add(tr("Lock LeafGram"), home)
    end
    if not preview then add(tr("Test connection"), network) end
    add(tr("Back to chats"), inbox)
    ui:show({title = tr("Settings"), actions = actions, back = inbox,
        body = tr("LeafGram uses the Telegram API.") .. "\n\n" ..
            (ctx.state.reverseScroll and tr("Down shows older messages.") or tr("Up shows older messages.")) ..
            " " .. (preview and tr("Preview replies stay here until you exit.") or
             tr("Standby checks the unread count every ten minutes when enabled."))})
end

function home()
    cancel()
    local saved = vault.exists(ctx)
    preview = not provider.available(ctx, saved)
    local action = {text = saved and tr("Unlock chats") or tr("Link with Telegram"), run = link}
    if preview then action = {text = tr("Open preview"), run = sample} end
    ui:show({welcome = true, actions = {action}})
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
