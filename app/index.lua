local provider = require("provider")
local vault = require("vault")
local standby = require("standby")
local xtapp = require("luagram.xtapp")
local ctx, ui, flow, testing, confirming
local home, settings

local function cancel()
    if flow then flow:cancel() end
    if testing then testing:cancel() end
    flow, testing, confirming = nil, nil, nil
end

local function info(title, body, back)
    back = back or home
    ui:show({title = title, body = body, back = back, actions = {{text = "Back", run = back}}})
end

local function sample()
    require("chats").open(ctx, ui, nil, home)
end

local function network()
    local page = ui:show({title = "Checking Telegram…", actions = {}, back = home,
        body = "Contacting Telegram over Wi-Fi. No account or messages are needed.", hint = "Back to cancel"})
    local function complete(ok, err)
        if not ui:active(page) then return end
        testing = nil
        if ok then
            info("Telegram responded", "This reader reached Telegram directly and received a matching response. No login was attempted.")
        elseif err == "invalid_clock" then
            info("Check the clock", "Set the reader’s date and time and try again.")
        else
            info("Could not connect", "Check your saved Wi-Fi network and try again.")
        end
    end
    local job = require("probe")(ctx, complete)
    if ui:active(page) then testing = job end
end

local function open(session)
    if ctx.budget then ctx.budget:extend() end
    local io = xtapp.new(ctx)
    if not io.now() then return info("Check the clock", "Set the reader’s date and time and try again.") end
    local client = require("luagram.client").new(io, session, {
        device = "LeafGram / " .. ctx.device.model, system = "XTApp", version = "0.1.0",
    })
    require("chats").open(ctx, ui, client, home)
end

local function login_error(err, dc)
    local messages = {
        invalid_clock = "Check the date and time on your reader.",
        key_unavailable = "The development reader needs a new transport key for data center " .. tostring(dc or "?") .. ".",
        missing_file = "The private development file is missing from this reader.",
        password_required = "Your account uses two-step verification. This build cannot finish that step. Keep it enabled.",
        locked = "Check the unlock code and try again. A damaged file also prevents access.",
    }
    if err == "cancelled" then return home() end
    if err == "setup_required" then
        return ui:show({title = "Link with Telegram", label = "LEAFGRAM  /  PREVIEW", back = home,
            body = "Reader login is in development. This preview can check your connection and show sample chats.\n\nWhen available, scan the code here from Telegram’s Devices menu on your phone.",
            actions = {{text = "Explore sample chats", run = sample}, {text = "Back", run = home}}})
    end
    info("Could not link", messages[err] or "Check Wi-Fi and try again. If you already scanned a code, check Devices in Telegram.")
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
                ui:show({title = "Link with Telegram", body = "Requesting a fresh code…",
                    actions = {{text = "Cancel", run = home}}, back = home})
                return
            elseif status == "qr" then
                local code = xtapp.new(ctx).qr(value.url, 312)
                if code then
                    ui:show({title = "Link with Telegram", qr = code, back = home,
                        body = "On your phone, open Telegram.\nGo to Settings, then Devices.\nChoose Link Desktop Device and scan.",
                        actions = {{text = "Cancel", run = home}}})
                    return
                end
                if flow then flow:cancel() end
                value = "qr_unavailable"
            end
            finished, flow = true, nil
            if status ~= "authorized" then return login_error(value, dc) end
            local cleaned = not access.cleanup or access.cleanup()
            if not vault.seal(ctx, value, access.key) then
                return info("Session not saved", "Revoke the new session under Telegram’s Settings and Devices. Remove any remaining development file.")
            end
            if not cleaned then
                return info("Remove development file", "Delete leafgram.dev from this reader before opening the saved session.")
            end
            open(value)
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
    info("Standby is off", "A sleeping reader needs secure access to its session. This build keeps the key off the reader and refreshes chats when you unlock.", settings)
end

local function disable()
    if standby.disable(ctx) then return settings() end
    info("Check lock screen", "Could not clear the saved count. Check storage and try again.", settings)
end

local function forget()
    local function remove()
        if not standby.disable(ctx) or not vault.erase(ctx) then
            return info("Could not remove session", "Check reader storage and try again.", settings)
        end
        info("Session removed", "Revoke this reader in Telegram under Settings and Devices.")
    end
    ui:show({title = "Forget this reader?", back = settings,
        body = "Delete the encrypted session and unread count from this reader. To revoke access on Telegram, remove this device in Telegram’s Devices menu too.",
        actions = {{text = "Cancel", run = settings}, {text = "Remove local session", run = remove}}})
end

function settings()
    local actions, active = {}, standby.enabled(ctx)
    if vault.exists(ctx) then
        actions[1] = {text = active and "Turn off standby" or "Enable standby", run = active and disable or enable}
        actions[2] = {text = "Forget this reader", run = forget}
    end
    actions[#actions + 1] = {text = "Back", run = home}
    ui:show({title = "Session and standby", actions = actions, back = home,
        body = (active and "Standby is on." or "Standby is off.") ..
            "\n\nWith permission and a secure key, LeafGram can check the unread count every ten minutes on the lock screen. No chat text appears there.\n\nWi-Fi wakes use battery. The reader may skip a check to save power."})
end

function home()
    cancel()
    ui:show({welcome = true, actions = {
        {text = vault.exists(ctx) and "Unlock chats" or "Link with Telegram", icon = "private", run = link},
        {text = "Explore sample chats", icon = "text", run = sample},
        {text = "Test connection", icon = "link", run = network},
        {text = "Session and standby", icon = "unread", run = settings},
    }})
end

function on_load(context)
    ctx = context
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
