-- Local help only. No account details, chat content or diagnostics leave
-- the reader when someone opens a page or displays the support QR code.
local tr = require("i18n").tr
local version = require("app_version")
local issues = "https://github.com/octoleo/papergram/issues"

return function(ctx, ui, back)
    local function show(title, body, actions, previous, code)
        local font = ctx.fonts.size and ctx.fonts:size(actions and 23 or 20, body)
        ui:show({title = title, body = body, menu = true, back = previous, qr = code,
            body_font = font or ctx.fonts.medium,
            actions = actions or {{text = tr("Back"), icon = "back", run = previous}}})
    end

    local overview
    local function usage()
        show(tr("How it works"), table.concat({
            tr("Link your reader by scanning the QR code with Telegram on your phone."),
            tr("Papergram connects directly to Telegram. Opening a chat fetches the latest messages and marks the messages you view as read."),
        }, "\n\n"), nil, overview)
    end

    local function privacy()
        show(tr("Privacy & security"), table.concat({
            tr("Chats and photos stay in memory. This reader encrypts saved sessions with AES-256-GCM."),
            tr("An optional PIN locks the inbox. Standby can still check unread counts."),
            tr("Private chats, groups and channels are encrypted between this reader and Telegram. Papergram does not support end-to-end encrypted Secret Chats."),
        }, "\n\n"), nil, overview)
    end

    local function report()
        local code = ctx.qr and ctx.qr:encode(issues, {size = 240})
        local address = code and tr("Scan with your phone to open GitHub Issues.") .. "\n\n" or ""
        show(tr("Report an issue"), address .. issues .. "\n\n" ..
            tr("Include the app version and reader model. Keep passwords, login codes and private chats out of reports."),
            nil, overview, code)
    end

    function overview()
        local version_line = tr("Version {version}", {version = version})
        show(tr("About & support"), "Papergram · " .. version_line .. "\n\n" ..
            tr("Papergram is a project of Vast Development Method."), {
                {text = tr("How it works"), icon = "plane", run = usage},
                {text = tr("Privacy & security"), icon = "lock", run = privacy},
                {text = tr("Report an issue"), icon = "link", run = report},
                {text = tr("Back"), icon = "back", run = back},
            }, back)
    end
    overview()
end
