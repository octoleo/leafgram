-- A single portrait layout for the X4s. Touch targets and keyboard focus
-- share the same ordered actions. Rendering never calls Telegram.
local icons = require("luagram.icons")
local M = {}
local left, width, step, bottom = 24, 432, 76, 728

local function box(g, font, x, y, w, h, text, opts)
    opts = opts or {}
    opts.font, opts.overflow = font, "ellipsis"
    g:text_box(x, y, w, h, text, opts)
end

function M.new(ctx)
    local current, focus
    local ui = {}

    function ui:show(page)
        assert(#page.actions <= 8, "too many actions")
        if current and current.qr then current.qr:release() end
        current, focus = page, 1
        page.top = bottom - step * #page.actions
        ctx:invalidate()
        return page
    end

    function ui:active(page)
        return page == current
    end

    function ui:close()
        if current and current.qr then current.qr:release() end
        current = nil
    end

    function ui:input(ev)
        local page = current
        if not page then return false end
        if ev.phase ~= "up" then return ev.type == "key" end
        local n = #page.actions
        local action
        if ev.type == "pointer" and ev.gesture == "tap" then
            local offset = ev.y - page.top
            if ev.x >= left and ev.x < left + width and offset >= 0 and offset % step < 66 then
                action = page.actions[offset // step + 1]
            end
        elseif ev.type == "key" then
            local key = ev.key
            if key == "back" then
                if page.back then page.back() else ctx:quit() end
                return true
            elseif key == "ok" then action = page.actions[focus]
            elseif n > 1 then
                local delta = ({up = -1, left = -1, down = 1, right = 1})[key]
                if not delta then return false end
                focus = (focus - 1 + delta) % n + 1
                ctx:invalidate()
                return true
            end
        end
        if action then action.run() end
        return action ~= nil
    end

    function ui:draw(g)
        local page, fonts = current, ctx.fonts
        g:clear()
        if not page then return end
        if page.welcome then
            local icon = ctx.package:image("leaf")
            if icon then g:image(icon, 240 - icon.width // 2, 35) end
            g:text(240, 187, "LeafGram", {font = fonts.large, bold = true, align = "center"})
            g:text(240, 233, "Your chats, on paper.", {font = fonts.medium, align = "center"})
            g:line(192, 286, 288, 286, {line_width = 2})
            box(g, fonts.small, 46, 310, 388, 74,
                "An unofficial client for Xteink.\nUses the Telegram API.", {align = "center", line_gap = 5})
        else
            box(g, fonts.small, left, 24, width, 25, page.label or "LEAFGRAM", {wrap = "none"})
            box(g, fonts.large, left, 56, width, 36, page.title, {wrap = "none", bold = true})
            g:line(left, 105, 456, 105, {line_width = 2})
            local y = 131
            if page.qr then
                local code = page.qr
                g:image(code, (480 - code.width) // 2, y, {invert = ctx.device:display().dark})
                y = y + code.height + 25
            end
            if page.body then
                box(g, fonts.medium, left, y, width, page.top - y - 12, page.body,
                    {line_gap = 6, wrap = page.wrap or "word", align = page.qr and "center" or "left"})
            end
        end

        for i, item in ipairs(page.actions) do
            local y = page.top + (i - 1) * step
            local selected = focus == i
            g:rect(left, y, width, 66, {radius = 12, line_width = selected and 3 or 1})
            if selected then g:rect(left + 10, y + 19, 5, 28, {fill = true, radius = 2}) end
            local x = left + 25
            if item.icon then
                icons.draw(g, item.icon, x, y + 18, 30)
                x = x + 45
            end
            local end_x = item.detail and 358 or 439
            box(g, fonts.medium, x, y + 2, end_x - x, 62, item.text,
                {valign = "middle", wrap = "none", bold = selected})
            if item.detail then
                box(g, fonts.small, 365, y + 2, 72, 62, item.detail,
                    {align = "right", valign = "middle", wrap = "none"})
            end
        end
        local hint = ctx.input.pointer and "Tap to select" or "Up / Down     OK to select"
        box(g, fonts.small, left, 754, width, 28, page.hint or hint, {align = "center", wrap = "none"})
        if page.after_draw then
            local callback = page.after_draw
            page.after_draw = nil
            local timer = ctx:after(1, function()
                if ui:active(page) then callback() end
            end)
            if not timer then
                page.hint = "Read status unavailable"
                ctx:invalidate()
            end
        end
    end

    return ui
end

return M
