-- Work in native pixels. Never infer touch support, image scale or keyboard
-- height from the model name. Different portrait readers share one layout.
local M = {}

function M.new(ctx)
    local screen = ctx.screen or {}
    local edge = screen.occlusion or {}
    local x, y = edge.left or 0, edge.top or 0
    local right = (screen.width or 480) - (edge.right or 0)
    local bottom = (screen.height or 800) - (edge.bottom or 0)
    return {x = x, y = y, w = right - x, h = bottom - y, right = right, bottom = bottom}
end

-- The frame is shared by message pagination, touch hit tests, drawing, and
-- the native editor. Size fragments so even a long quoted message can show
-- its final lines above the keyboard without relaying out the whole chat.
function M.conversation(ctx, editing)
    local f = M.new(ctx)
    local line = ctx.fonts.medium.line_height or 24
    f.metadata = math.max(line, ctx.fonts.small.line_height or 20)
    f.header = math.max(66, ctx.input.pointer and line + 20 or 2 * f.metadata + 12)
    f.first = f.y + f.header + 12
    f.hint = f.metadata + 8
    f.indent = f.w // 8
    f.bubble = f.w - 32 - f.indent
    f.body = f.bubble - 32
    f.radius = math.max(29, math.min(44, f.h * 29 // 800), (line + 21) // 2)
    f.send_x = f.right - f.radius - 19
    f.field_w = f.w - f.radius * 2 - 62

    local controls = f.radius * 2 + 22
    local top = f.bottom - controls
    local keyboard = ctx.input.keyboard_h
    local screen_h = ctx.screen and ctx.screen.height or f.bottom
    local dock = keyboard and math.min(f.bottom, screen_h - keyboard) - controls
    local function room(y)
        return y - 8 - f.hint - f.first - f.metadata - 30
    end
    local limit = room(top)
    if ctx.input.pointer and ctx.input.edit and dock and room(dock) >= line then
        limit = room(dock)
        f.editor = {x = f.x + 38, y = dock + 15, w = f.field_w - 44, h = f.radius * 2 - 20}
        if editing then top = dock end
    end
    f.top = top
    f.fragment = math.min(math.max(142, line * 5), limit)
    f.photo = math.min(math.max(f.fragment, f.w * 46 // 100), limit)
    return f
end

return M
