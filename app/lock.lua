-- A lock-screen wake may draw both before and after the one unread-count RPC.
local tr = require("i18n").tr
local standby = require("standby")
local view
local labels = {
    off = "Standby is off",
    checking = "Checking for updates",
    cached = "Saved count",
    fresh = "Up to date",
    stale = "Could not refresh",
    unsaved = "Could not save update",
}

function on_load(ctx)
    require("i18n").init(ctx)
    view = standby.start(ctx)
end

function on_draw(ctx, g)
    local x, y = ctx.screen.width // 2, ctx.screen.height // 2 + 66
    local function line(offset, text, font)
        g:text(x, y + offset, text, { font = font, align = "center", valign = "middle" })
    end
    g:clear()
    local icon = ctx.package:image("plane")
    if icon then g:image(icon, x - icon.width // 2, y - 132 - icon.height) end
    line(-100, "Papergram", ctx.fonts.large)
    g:line(x - 56, y - 58, x + 56, y - 58)
    if view.count then
        line(0, tr("{count} unread", {count = view.count}), ctx.fonts.large)
    end
    line(view.count and 56 or 0, tr(labels[view.status]), ctx.fonts.medium)
    local now = ctx.clock:now()
    if view.at and now.valid then
        local minute = (view.at // 60 + now.offset_minutes) % 1440
        line(96, tr("Last update {time}", {time = string.format("%02d:%02d", minute // 60, minute % 60)}), ctx.fonts.medium)
    end
end
