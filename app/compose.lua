-- The host counts code points in a docked editor and bytes in a modal one.
-- Keep the same byte limit on both readers, including on the final callback.
local tr = require("i18n").tr
local M = {}
local limit = 256

local function validate(text)
    if type(text) ~= "string" or not utf8.len(text) then return nil, "invalid_argument" end
    if #text > limit then return nil, "limit_exceeded" end
    return text
end

local function caption(title)
    if type(title) ~= "string" or not utf8.len(title) then return tr("Write a message") end
    title = title:gsub("%c", " ")
    if #title <= 64 then return title end
    return title:sub(1, utf8.offset(title, 0, 62) - 1) .. "…"
end

-- Done confirms a draft. A separate Send action may call editor:close()
-- and must check its result. Like XTApp, close never calls finished.
function M.start(ctx, initial, changed, finished, title, rect)
    local draft, err = validate(initial == nil and "" or initial)
    if not draft then return nil, err end
    local editor, native, closed = {}, nil, false

    local function checked(text)
        local value, reason = validate(text)
        if not value and ctx.dialog and ctx.dialog.toast then
            ctx.dialog:toast(reason == "limit_exceeded" and tr("Message limit is 256 bytes.") or tr("Invalid text."))
        end
        return value, reason
    end

    function editor:close()
        if closed then return nil, "inactive" end
        closed = true
        -- The Classic modal owns all input until its completion callback.
        local text = native and native:close()
        if not text then return nil, "inactive" end
        return checked(text)
    end

    local function complete(_, text, how)
        if closed then return end
        closed = true
        if how ~= "enter" then return finished(nil) end
        -- Pending changes can be coalesced into the final event.
        return finished(checked(text))
    end

    -- A caller passes false on a reader whose keyboard would obscure the
    -- conversation. A full-screen picker can still carry the reply excerpt.
    if ctx.input.pointer and ctx.input.edit and rect ~= false then
        -- Let XTApp handle the cursor, touch positioning and scrolling within
        -- the field. The conversation and Send button remain app-owned.
        native, err = ctx.input:edit({
            rect = rect, placeholder = tr("Message…"),
            text = draft, max_chars = limit, multiline = true, enter = "done",
            on_change = function(_, text)
                if closed then return end
                local value, reason = checked(text)
                if value then
                    draft = value
                else
                    -- Reject the entire edit, never send a sliced UTF-8 prefix.
                    native:set_text(draft)
                end
                changed(draft, reason)
            end,
            on_end = complete,
        })
        if not native then return nil, err end
    elseif ctx.input.text then
        -- Only the full-screen picker supports a title with chat context.
        local _, reason = ctx.input:text({
            title = caption(title), text = draft, max_bytes = limit,
        }, function(_, text)
            if not closed and text ~= draft and validate(text) then changed(text) end
            complete(ctx, text, text and "enter" or "back")
        end)
        if reason then return nil, reason end
    else
        return nil, "unsupported"
    end
    return editor
end

return M
