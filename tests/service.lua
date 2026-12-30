local service = require("service")
local tl = require("luagram.tl")
local from = {kind = "user", id = "9223372036854775801", title = "Alice"}
local channel = {kind = "channel", broadcast = true}
local group = {kind = "channel"}
local function notice(action, fields, peer, sender, outgoing)
    local a = fields or {}
    a._ = "messageAction" .. action
    return service.text({action = a, peer = peer or group, from = sender, outgoing = outgoing})
end
assert(notice("CustomAction", {message = "A 50% {name} ☕\nTwo"}) == "A 50% {name} ☕\nTwo")
assert(notice("CustomAction", {message = "\xff"}) == nil)
assert(notice("CustomAction", {message = "   "}) == nil)
assert(notice("Empty") == nil and notice("Unsupported") == nil and service.text({}) == nil)
assert(notice("ChannelCreate", {title = "Headlines"}, channel) == "Channel created · Headlines")
assert(notice("ChannelCreate", {title = "Games"}, group) == "Group created · Games")
assert(notice("ChatCreate", {title = "Games"}, {kind="chat"}, from) == "Alice · Group created · Games")
assert(notice("ChatEditTitle", {title = "50% {name}"}, channel) == "Channel renamed · 50% {name}")
assert(notice("ChatEditTitle", {title = "Games"}) == "Group renamed · Games")
assert(notice("ChatAddUser", {users = {tl.long(from.id)}}, group, from) == "Alice · Joined the group")
assert(notice("ChatAddUser", {users = {tl.long("9223372036854775802")}}, group, from) == "Alice · Member added")
assert(notice("ChatAddUser", {users = {tl.long("2"),tl.long("3")}}) == "Members added · 2")
assert(notice("ChatDeleteUser", {user_id = tl.long(from.id)}, group, from) == "Alice · Left the group")
assert(notice("ChatDeleteUser", {user_id = tl.long("7")}, group, from) == "Alice · Member removed")
assert(notice("PinMessage", nil, group, from, true) == "You · Message pinned")
assert(notice("GroupCallScheduled", {}, channel) == "Live stream scheduled")
assert(notice("GroupCallScheduled") == "Group call scheduled")
assert(notice("GroupCall", {duration = 0}, channel) == "Live stream ended")
assert(notice("ChatEditPhoto", nil, channel) == "Channel photo changed")
assert(notice("ChatDeletePhoto") == "Group photo removed")
assert(notice("TopicEdit", {closed = false}) == "Topic reopened")
assert(notice("TopicEdit", {closed = true}) == "Topic closed")
assert(notice("TopicEdit", {hidden = false}) == nil)
assert(notice("SetMessagesTTL", {period = 0}) == "Auto-delete disabled")
assert(notice("ChatJoinedByLink", {}, channel) == "Joined the channel")
local keys = {}
local src = assert(io.open("dist/papergram/service.lua")):read("a")
for k in src:gmatch('tr%("([^"]+)"%)') do keys[k] = true end
for lang in ("en zh zh-TW ja ko ru de es fr it nl pl cs sv pt th id vi"):gmatch("%S+") do
    local seen = {}
    for row in io.lines("dist/papergram/lang/" .. lang .. ".tsv") do
        local key, value = row:match("^([^\t]+)\t([^\t]+)$")
        if keys[key] then
            assert(utf8.len(value) and not seen[key] and (lang ~= "en" or key == value))
            seen[key] = value
        end
    end
    for key in pairs(keys) do assert(seen[key], lang .. " missing " .. key) end
end
print("Standalone service notices, exact peer IDs, custom text, omitted actions and all 18 languages passed")
