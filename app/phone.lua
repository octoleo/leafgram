-- The welcome page and saved-session path never contact the helper. Only
-- the explicit phone option opens a pairing, always in the foreground.
local tr = require("i18n").tr
local M = {}

-- A single long hostname can be clipped by word wrapping. Measure the full
-- instructions with the same wrapping as screen.lua, including CJK fallback.
-- Keep whole QR modules and leave the complete trusted address visible.
local function encode(ctx, url, body, wrap)
    local frame = require("layout").new(ctx)
    local size = math.min(324, frame.w - 48)
    local font = ctx.fonts.small
    if font and font.layout then
        local button = math.min(96, frame.h * 76 // 800)
        local space = frame.h - 72 - button - 90 - 18 - 12
        local _, height, used = font:layout(body, frame.w - 48, space, {wrap = wrap, line_gap = 5})
        if used ~= #body then return end
        size = math.min(size, space - height)
    end
    -- The maximum configured URL fits QR version 14 at medium correction.
    -- Reserve three pixels per module including the four-module quiet zone.
    if size < 243 then return end
    return require("luagram.xtapp").new(ctx).qr(url, size)
end

function M.choose(ui, link, back)
    ui:show({title = tr("Sign in"), back = back,
        body = tr("A trusted phone speeds up sign-in. Its browser helps create your Telegram key and handles two-step verification."),
        actions = {
            {text = tr("Sign in with phone"), run = function() link(true) end},
            {text = tr("Use reader only"), run = link},
            {text = tr("Back"), run = back},
        }})
end

function M.start(ctx, ui, registration, notify)
    local origin = require("phone_config").url
    local flow, pending, stopped, exposed = {}
    local approved = false

    function flow:cancel()
        if stopped then return end
        stopped = true
        if pending then pending:cancel() end
    end

    -- Once the Telegram QR was visible a cancelled or interrupted attempt
    -- may have left a new authorization. Never claim it was revoked.
    local function fail(reason)
        if stopped then return end
        flow:cancel()
        if exposed then reason = "uncertain"
        elseif reason == "network_error" then reason = "phone_offline" end
        notify("error", reason)
    end

    local function cancel() fail("cancelled") end
    local function show(title, body, code, wrap)
        ui:show({title = title, body = body, qr = code, body_font = code and ctx.fonts.small, body_wrap = wrap,
            actions = {{text = tr("Cancel"), run = cancel}}, back = cancel})
    end

    local function confirm(title, text, action, accept)
        -- The safe choice is focused first on key-only readers. A stale tap
        -- or delayed callback must never authorize a previous prompt.
        local page
        local function proceed()
            if stopped or not ui:active(page) then return end
            -- Keep the digits visible if the reader was confirmed first.
            show(title, text)
            accept()
        end
        page = ui:show({title = title, body = text, back = cancel, actions = {
            {text = tr("Cancel"), run = cancel}, {text = action, run = proceed},
        }})
    end

    local function events(status, value, detail)
        if stopped then return end
        if status == "pair" or status == "qr" then
            local pair = status == "pair"
            local url = pair and value or type(value) == "table" and value.url
            if type(url) ~= "string" or #url > 1024
                or (pair and url:sub(1, #origin + 2) ~= origin .. "/#")
                or (not pair and not url:match("^tg://login%?token=[%w_%-]+=*$")) then
                return fail("qr_unavailable")
            end
            local body = pair and (tr("Scan with your phone camera. Open only this site.") .. "\n" .. origin:sub(9))
                or tr("In Telegram, open Settings, Devices, then Link Desktop Device. Scan and return to the same browser tab.")
            local wrap = pair and "char" or "word"
            local ok, code = pcall(encode, ctx, url, body, wrap)
            if not ok or not code then return fail("qr_unavailable") end
            if not pair then exposed = true end
            return show(pair and tr("Sign in with phone") or tr("Link with Telegram"), body, code, wrap)
        elseif status == "confirm" then
            if type(value) ~= "string" or not value:match("^%d%d%d%d%d%d$") or type(detail) ~= "function" then
                return fail("login_failed")
            end
            return confirm(tr("Sign in with phone"), value .. "\n\n" ..
                tr("Confirm on both devices only if the codes match."), tr("Codes match"), detail)
        elseif status == "confirm_account" then
            if type(value) ~= "string" or value == "" or type(detail) ~= "function" then return fail("uncertain") end
            return confirm(tr("Sign in"), tr("Is this your Telegram account?") .. "\n\n" .. value, tr("Continue"),
                function()
                    approved = true
                    detail()
                end)
        elseif status == "password" then
            return show(tr("Telegram password"), tr("Return to the same browser tab on your phone for two-step verification."))
        elseif status == "preparing" or status == "refreshing" then
            return show(tr("Sign in with phone"), status == "refreshing" and tr("Requesting a fresh code…") or tr("Checking Telegram…"))
        elseif status == "signing_in" then
            return show(tr("Sign in with phone"), tr("Signing in…"))
        elseif status == "authorized" then
            if not approved then
                if detail and detail.io then detail.io.close() end
                return fail("uncertain")
            end
            stopped = true
            return notify(status, value, detail)
        end
        fail(status == "error" and value or "login_failed")
    end

    pending = require("phone_login").start(ctx, registration, events)
    if stopped and not approved then pending:cancel() end
    return flow
end

return M
