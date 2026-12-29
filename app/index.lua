local provider = require("provider")
local vault = require("vault")
local standby = require("standby")
local xtapp = require("luagram.xtapp")
local ctx, ui, flow, testing, confirming
local home, settings, resumeInbox

local function cancel()
    if flow then flow:cancel() end
    if testing then testing:cancel() end
    flow, testing, confirming, resumeInbox = nil, nil, nil, nil
end

local function info(title, body, back)
    back = back or home
    ui:show({title = title, body = body, back = back, actions = {{text = "Back", run = back}}})
end

local function sample()
    require("chats").open(ctx, ui, nil, home, settings)
end

local function network()
    local page = ui:show({title = "Checking Telegram…", actions = {}, back = home,
        body = "Contacting Telegram over Wi-Fi. No account or messages are needed.", hint = "Back to cancel"})
    local function complete(ok, err)
        if not ui:active(page) then return end
        testing = nil
        if ok then
            info("Telegram responded", "This reader reached Telegram directly and received a matching response. No login was attempted.", settings)
        elseif err == "invalid_clock" then
            info("Check the clock", "Set the reader’s date and time and try again.", settings)
        else
            info("Could not connect", "Check your saved Wi-Fi network and try again.", settings)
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
    require("chats").open(ctx, ui, client, home, settings)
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
    add(ctx.state.reverseScroll and "Scrolling · Reversed" or "Scrolling · Normal", reverse)
    if vault.exists(ctx) and not provider.preview then
        add(active and "Turn off standby" or "Enable standby", active and disable or enable)
        add("Forget this reader", forget)
        add("Lock LeafGram", home)
    end
    if provider.development then add("Test connection", network) end
    add("Back to chats", inbox)
    ui:show({title = "Settings", actions = actions, back = inbox,
        body = "LeafGram uses the Telegram API.\n\n" ..
            (ctx.state.reverseScroll and "Down shows older messages." or "Up shows older messages.") ..
            (provider.preview and " Preview replies stay here until you exit." or
             " Standby checks the unread count every ten minutes when enabled.")})
end

function home()
    cancel()
    local action = {text = vault.exists(ctx) and "Unlock chats" or "Link with Telegram", run = link}
    if provider.preview then action = {text = "Open preview", run = sample} end
    ui:show({welcome = true, actions = {action}})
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
