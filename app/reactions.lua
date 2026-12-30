-- Standard reactions use the account's current Telegram send-as identity.
-- Star counts are display-only. This client never initiates a paid reaction.
local peers = require("luagram.peers")
local tr = require("i18n").tr
local M = {}
-- Standard Telegram reaction spellings, ordered with the familiar ones
-- first. Restricted groups use Telegram's explicit allowlist instead.
local common = {
    "👍", "❤", "🔥", "🥰", "👏", "😁", "🤔", "🤯", "😢", "🎉",
    "🤩", "👎", "🙏", "🤣", "😍", "💯", "🤝", "👌", "🕊", "❤‍🔥",
    "🥱", "🤗", "😱", "🤷‍♂", "🤬", "🤮", "💩", "🤡", "🥴", "🐳",
    "🌚", "🌭", "⚡", "🍌", "🏆", "💔", "🤨", "😐", "🍓", "🍾",
    "💋", "🖕", "😈", "😴", "😭", "🤓", "👻", "👨‍💻", "👀", "🎃",
    "🙈", "😇", "😨", "✍", "🫡", "🎅", "🎄", "☃", "💅", "🤪",
    "🗿", "🆒", "💘", "🙉", "🦄", "😘", "💊", "🙊", "😎", "👾",
    "🤷", "🤷‍♀", "😡"
}
local empty = {}
local function counts(msg)
    return msg.reactions and msg.reactions.results or empty
end

local function key(r)
    if r._ == "reactionEmoji" then return "e" .. r.emoticon end
    if r._ == "reactionCustomEmoji" then return "c" .. r.document_id end
    return r._
end

local function label(r)
    if r._ == "reactionEmoji" then return r.emoticon end
    if r._ == "reactionPaid" then return "⭐" end
    return "✨"
end

function M.available(msg)
    if not msg or not msg.id or msg.id <= 0 or not msg.peer or msg.peer.unavailable then return false end
    if msg.ttl or (msg.media and msg.media.ttl_seconds) then return false end
    return msg.kind ~= "service" or msg.reactions_are_possible == true
end

function M.changed(a, b)
    local before, after = counts(a), counts(b)
    if #before ~= #after then return true end
    for i, x in ipairs(before) do
        local y = after[i]
        if x.count ~= y.count or x.chosen_order ~= y.chosen_order
            or key(x.reaction) ~= key(y.reaction) then return true end
    end
    return false
end

function M.summary(msg, limit)
    limit = limit or 3
    local rows, parts = counts(msg), {}
    for i = 1, math.min(#rows, limit) do
        local row = rows[i]
        local mine = row.chosen_order ~= nil and "✓" or ""
        local symbol = msg.reaction_labels and msg.reaction_labels[key(row.reaction)] or label(row.reaction)
        parts[i] = symbol .. " " .. tostring(row.count) .. mine
    end
    if #rows > limit then parts[#parts + 1] = "+" .. tostring(#rows - limit) end
    return table.concat(parts, "   ")
end

-- Keep existing counts visible even if a moderator subsequently disallowed
-- a reaction. Chosen entries may still be removed individually.
local function choices(msg, policy)
    local entries, seen, allowed = {}, {}, {}
    local rules = policy.available_reactions
    local all = not rules or rules._ == "chatReactionsAll"
    local custom = all and (not rules or rules.allow_custom)
    local unique = 0
    for _, reaction in ipairs(rules and rules.reactions or empty) do
        allowed[key(reaction)] = true
    end
    local function add(r, row)
        local id = key(r)
        if seen[id] then return end
        local mine = row and row.chosen_order ~= nil
        local normal, special = r._ == "reactionEmoji", r._ == "reactionCustomEmoji"
        local enabled = (normal or special) and
            (mine or allowed[id] or (normal and all) or (special and custom))
        if not row and not enabled then return end
        seen[id] = true
        local alt = msg.reaction_labels and msg.reaction_labels[id]
        entries[#entries + 1] = {reaction = r, count = row and row.count, mine = mine,
            enabled = enabled, resolved = alt ~= nil, label = alt or label(r)}
    end
    for _, row in ipairs(counts(msg)) do
        add(row.reaction, row)
        if row.reaction._ ~= "reactionPaid" then unique = unique + 1 end
    end
    if not policy.reactions_limit or unique < policy.reactions_limit then
        if all then
            for _, symbol in ipairs(common) do add({_= "reactionEmoji", emoticon = symbol}) end
        else
            for _, r in ipairs(rules.reactions or empty) do add(r) end
        end
    end
    return entries
end

-- sendReaction replaces the full vector. Preserve order and any other
-- choices a Premium user made elsewhere. Never include a paid reaction.
local function selection(msg, entry)
    local chosen, result = {}, {}
    for _, row in ipairs(counts(msg)) do
        local r = row.reaction
        if row.chosen_order ~= nil and (r._ == "reactionEmoji" or r._ == "reactionCustomEmoji")
            and key(r) ~= key(entry.reaction) then chosen[#chosen + 1] = row end
    end
    table.sort(chosen, function(a, b) return a.chosen_order < b.chosen_order end)
    -- A normal account has one slot. For multiple selections reuse the
    -- oldest occupied slot, without guessing the account's Premium limit.
    local first = entry.mine and 1 or 2
    for i = first, #chosen do result[#result + 1] = chosen[i].reaction end
    if not entry.mine then result[#result + 1] = entry.reaction end
    return #result > 0 and result or nil
end

local function full_update(msg, result)
    if not result then return end
    for _, update in ipairs(result.updates or {result.update or result}) do
        if update._ == "updateMessageReactions" and update.msg_id == msg.id
            and update.reactions and not update.reactions.min then
            local peer = peers.reference(update.peer)
            if peer and peers.key(peer) == peers.key(msg.peer) then return update.reactions end
        end
    end
end

function M.open(ctx, ui, client, run, msg, back)
    if not M.available(msg) then return back(false) end
    local changed, picker, metadata_page = false
    local function close() back(changed) end
    local function call(query, done)
        run(picker, function(cb) client:request(query, cb) end, function(result, reason)
            if ui:active(picker) then done(result, reason) end
        end)
    end
    local function receive(result)
        local reactions = full_update(msg, result)
        if not reactions then return false end
        changed = changed or M.changed(msg, {reactions = reactions})
        msg.reactions = reactions
        return true
    end
    local function reload(done)
        call({_ = "messages.getMessagesReactions", peer = peers.input(msg.peer), id = {msg.id}},
            function(result) done(receive(result)) end)
    end
    local function send(entry)
        if not ui:active(picker) or not entry.enabled then return end
        if entry.reaction._ == "reactionCustomEmoji" and not entry.resolved and not entry.mine then
            return picker.notice(tr("Reaction unavailable"))
        end
        metadata_page = nil
        picker.wait(tr("Sending…"))
        run(picker, function(cb) client:actions():react(msg, selection(msg, entry), cb) end,
            function(result, reason)
                if not ui:active(picker) then return end
                if not result and reason ~= "MESSAGE_NOT_MODIFIED" then
                    local denied = reason and (reason:find("REACTION", 1, true)
                        or reason == "CHAT_WRITE_FORBIDDEN" or reason == "PREMIUM_ACCOUNT_REQUIRED")
                    return picker.notice(denied and tr("Reaction unavailable")
                        or tr("Unconfirmed · check before resending"))
                end
                if receive(result) then return close() end
                -- Some responses contain only a partial counter update. Read
                -- back from Telegram once. Never replay an uncertain send.
                reload(function(ok)
                    if ok then close() else picker.notice(tr("Could not refresh this chat")) end
                end)
            end)
    end
    picker = require("reaction_picker").new(ctx, ui, close, send)

    -- A page can contain many custom reactions. Read their metadata in
    -- small batches and abandon remaining batches if the user turns a page.
    local function resolve(entries, first, last, token)
        local ids, wanted = {}, {}
        local i = first
        while i <= last and #ids < 12 do
            local r = entries[i].reaction
            if r._ == "reactionCustomEmoji" and not entries[i].resolved then
                ids[#ids + 1] = r.document_id
                wanted[r.document_id] = entries[i]
            end
            i = i + 1
        end
        if #ids == 0 then return end
        call({_ = "messages.getCustomEmojiDocuments", document_id = ids}, function(docs)
            if metadata_page ~= token or not docs then return end
            for _, doc in ipairs(docs) do
                local item = wanted[doc.id]
                for _, attr in ipairs(doc.attributes or empty) do
                    local alt = attr.alt
                    if item and attr._ == "documentAttributeCustomEmoji" and alt and #alt > 0
                        and #alt <= 64 and utf8.len(alt) and not alt:find("%c") then
                        item.label, item.resolved = alt, true
                        msg.reaction_labels = msg.reaction_labels or {}
                        msg.reaction_labels[key(item.reaction)] = alt
                        changed = true
                    end
                end
            end
            ctx:invalidate()
            if i <= last then resolve(entries, i, last, token) end
        end)
    end

    function picker.custom(entries, first, last)
        metadata_page = {}
        resolve(entries, first, last, metadata_page)
    end

    local function load_policy()
        local peer = msg.peer
        if peer.kind == "user" then return picker.show(choices(msg, {})) end
        local query = peer.kind == "channel" and {_ = "channels.getFullChannel", channel = peers.channel(peer)}
            or {_ = "messages.getFullChat", chat_id = peers.input(peer).chat_id}
        call(query, function(result)
            -- Large chatFull objects can exceed the reader's transport
            -- limit. In that case Telegram still validates every selection.
            picker.show(choices(msg, result and result.full_chat or {}))
        end)
    end

    if msg.reactions and msg.reactions.min then
        return reload(function(ok)
            if ok then load_policy() else picker.notice(tr("Could not refresh this chat")) end
        end)
    end
    load_policy()
end

return M
