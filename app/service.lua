-- Project service actions into standalone notices for both the thread and
-- its dialog preview. Telegram-supplied strings never become catalog keys.
local tr = require("i18n").tr
local M = {}

local function present(value)
    if type(value) == "string" and value:find("%S") and utf8.len(value) then return value end
end

local function label(value)
    if present(value) then return (value:gsub("%c", " ")) end
end

local function author(msg)
    if msg.outgoing or (msg.from and msg.from.self) then return tr("You") end
    if msg.from and msg.from.kind == "user" then
        return label(msg.from.title) or label(msg.from.username)
    end
end

-- Projected peer IDs are decimal strings. TL action payloads still carry
-- the exact eight bytes and must not be compared through a Lua number.
local function same_user(from, raw)
    return from and from.kind == "user" and type(raw) == "string"
        and #raw == 8 and require("luagram.tl").decimal(raw) == from.id
end

local function event(a, msg, broadcast)
    local kind = a._
    if kind == "messageActionChannelCreate" or kind == "messageActionChatCreate" then
        return broadcast and tr("Channel created") or tr("Group created"), label(a.title)
    elseif kind == "messageActionChatEditTitle" then
        return broadcast and tr("Channel renamed") or tr("Group renamed"), label(a.title)
    elseif kind == "messageActionChatEditPhoto" then
        return broadcast and tr("Channel photo changed") or tr("Group photo changed")
    elseif kind == "messageActionChatDeletePhoto" then
        return broadcast and tr("Channel photo removed") or tr("Group photo removed")
    elseif kind == "messageActionPinMessage" then
        return tr("Message pinned")
    elseif kind == "messageActionChatJoinedByLink" or kind == "messageActionChatJoinedByRequest"
        or kind == "messageActionChatJoinedViaCommunity" then
        return broadcast and tr("Joined the channel") or tr("Joined the group")
    elseif kind == "messageActionChatAddUser" then
        if type(a.users) ~= "table" or #a.users == 0 then return end
        if #a.users > 1 then return tr("Members added"), tostring(#a.users) end
        if same_user(msg.from, a.users[1]) then
            return broadcast and tr("Joined the channel") or tr("Joined the group")
        end
        return tr("Member added")
    elseif kind == "messageActionChatDeleteUser" then
        if same_user(msg.from, a.user_id) then
            return broadcast and tr("Left the channel") or tr("Left the group")
        end
        return tr("Member removed")
    elseif kind == "messageActionChatMigrateTo" or kind == "messageActionChannelMigrateFrom" then
        return tr("Group upgraded")
    elseif kind == "messageActionTopicCreate" then
        return tr("Topic created"), label(a.title)
    elseif kind == "messageActionTopicEdit" then
        if a.closed ~= nil then return a.closed and tr("Topic closed") or tr("Topic reopened") end
        if label(a.title) then return tr("Topic renamed"), label(a.title) end
    elseif kind == "messageActionGroupCallScheduled" then
        return broadcast and tr("Live stream scheduled") or tr("Group call scheduled")
    elseif kind == "messageActionGroupCall" then
        if a.duration ~= nil then
            return broadcast and tr("Live stream ended") or tr("Group call ended")
        end
        return broadcast and tr("Live stream started") or tr("Group call started")
    elseif kind == "messageActionContactSignUp" then
        return tr("Joined Telegram")
    elseif kind == "messageActionSetChatTheme" then
        return tr("Chat theme changed")
    elseif kind == "messageActionSetChatWallPaper" then
        return tr("Chat background changed")
    elseif kind == "messageActionSetMessagesTTL" and type(a.period) == "number" then
        return a.period > 0 and tr("Auto-delete enabled") or tr("Auto-delete disabled")
    elseif kind == "messageActionScreenshotTaken" then
        return tr("Screenshot taken")
    end
end

function M.text(msg)
    local a = msg and msg.action
    if type(a) ~= "table" then return nil end
    if a._ == "messageActionCustomAction" then return present(a.message) end
    local peer = msg.peer or {}
    -- Both channels and supergroups are TL channels. Only the broadcast
    -- flag identifies public or private broadcast-channel notices.
    local text, detail = event(a, msg, peer.broadcast)
    if not text then return nil end
    local by = author(msg)
    if not by and a._ == "messageActionContactSignUp" then by = label(peer.title) end
    if detail then text = text .. " · " .. detail end
    if by then text = by .. " · " .. text end
    return text
end

return M
