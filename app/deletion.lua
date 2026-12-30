-- Only the user may choose a deletion scope. In Telegram, a channel or
-- supergroup deletion affects every member, including the sender's copies.
local tr = require("i18n").tr
local M = {}

local function scopes(msg)
    if not msg or math.type(msg.id) ~= "integer" or msg.id < 1 or msg.id > 0x7fffffff
        or msg.kind == "service" or msg.ttl or (msg.media and msg.media.ttl_seconds) then
        return false, false
    end
    local peer = msg.peer
    if not peer or peer.unavailable or peer.left then return false, false end
    if peer.kind == "user" then return true, not (peer.self or peer.bot) end
    if peer.kind == "chat" then return true, msg.outgoing == true or peer.can_delete == true end
    if peer.kind ~= "channel" or not peer.hash then return false, false end
    local own = msg.outgoing == true and (peer.broadcast and peer.can_post == true
        or not peer.broadcast and peer.megagroup == true)
    return false, peer.can_delete == true or own
end

function M.available(msg)
    local personal, everyone = scopes(msg)
    return personal or everyone
end

function M.open(ctx, ui, client, run, msg, back)
    local personal, everyone = scopes(msg)
    if not personal and not everyone then return back(false) end
    local function cancel() back(false) end
    local function button(text, fn) return {text = text, run = fn} end
    local first = button(tr("Cancel"), cancel)
    local me, all = tr("Delete for me"), tr("Delete for everyone")
    local function confirm(scope)
        local page, busy
        local function remove()
            if busy or not ui:active(page) then return end
            busy = true
            local pending = ui:show({title = tr("Delete"), body = tr("Loading…"), back = cancel})
            run(pending, function(done)
                local can_self, can_all = scopes(msg)
                if not ui:active(pending) or (scope == "self" and not can_self)
                    or (scope == "everyone" and not can_all) then return done(nil) end
                client:actions():delete(msg, scope, done)
            end, function(result)
                if not ui:active(pending) then return end
                if result and result._ == "messages.affectedMessages" and result.pts_count > 0 then
                    return back(true)
                end
                -- A timeout or zero updates is ambiguous. Never automatically
                -- retry a destructive action or switch to the other scope.
                ui:show({title = tr("Delete"), body = tr("Deletion unconfirmed"), back = cancel,
                    actions = {button(tr("Back"), cancel)}})
            end)
        end
        local title = scope == "self" and me or all
        page = ui:show({title = title, body = tr("This cannot be undone."), back = cancel,
            actions = {first, button(title, remove)}})
    end
    if personal and everyone then
        return ui:show({title = tr("Delete"), back = cancel, actions = {first,
            button(me, function() confirm("self") end),
            button(all, function() confirm("everyone") end)}})
    end
    confirm(personal and "self" or "everyone")
end

return M
