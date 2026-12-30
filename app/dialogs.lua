-- Project the top messages already included in messages.getDialogs. Never
-- request chat history to populate a row or retain an attachment in a cursor.
local messages = require("luagram.messages")
local peers = require("luagram.peers")
local tl = require("luagram.tl")
local M = {}
local limit, max_pending = 6, 64
M.limit = limit
-- Fetch a few spare rows so removed basic groups and pins don't leave
-- gaps. Only six are rendered. Telegram's own offset still drives paging.
local fetch_limit = 8

-- The inbox drops media and entity objects. Preserve their privacy flags
-- so a caption or part of a spoiler cannot reappear on the Dynamic Desk.
local function spoiler(raw)
    if raw.media and raw.media.spoiler then return true end
    for _,entity in ipairs(raw.entities or {}) do
        if entity._ == "messageEntitySpoiler" then return true end
    end
end

-- A restriction may belong to the conversation or its sender even when
-- Telegram leaves the message's own restriction list empty. The generic
-- peer projection does not carry those flags, so mark the local index.
local function mark_restricted(index, entities)
    for _,entity in ipairs(entities or {}) do
        if entity.restricted or entity.restriction_reason or entity.left or entity.migrated_to
            or entity._ == "userEmpty" or entity._ == "chatEmpty" then
            local kind = entity._:match("^([a-z]+)")
            local peer = index[kind .. ":" .. tl.decimal(entity.id)]
            if peer then peer.restricted = true end
        end
    end
end

local function restricted(raw, msg)
    if raw.restriction_reason or msg.peer.restricted or (msg.from and msg.from.restricted) then return true end
    local forward = raw.fwd_from
    if forward then
        for _,key in ipairs({"from_id","saved_from_id","saved_from_peer"}) do
            local p = peers.reference(forward[key])
            if p and p.kind == "user" and p.id == "777000" then return true end
        end
    end
end

local function summary(raw, index)
    local msg = messages.project(raw, index)
    if not msg or msg.protected then return end
    if msg.kind == "service" then
        msg.text = require("service").text(msg)
        if not msg.text then return end
    end
    local text = msg.text
    if msg.kind == "sticker" and msg.alt then text = msg.alt .. " " .. text end
    if not utf8.len(text) then return end
    if #text > 160 then text = text:sub(1, utf8.offset(text, 0, 158) - 1) .. "…" end
    return {id = msg.id, date = msg.date, peer = msg.peer, from = msg.from,
        kind = msg.kind, outgoing = msg.outgoing, text = text,
        spoiler = spoiler(raw), restricted = restricted(raw, msg)}
end

local function project(result)
    local page, index = messages.dialogs(result), peers.index(result)
    mark_restricted(index, result.users)
    mark_restricted(index, result.chats)
    page.account = require("account").find(index)
    local visible = {}
    for _, item in ipairs(page.items) do
        local p = item.peer
        local key = peers.key(p)
        if index[key] and not (p.protected or p.unavailable or p.minimal) then
            visible[key] = item
        end
    end
    for _, dialog in ipairs(result.dialogs) do
        if dialog.ttl_period and dialog._ == "dialog" then
            visible[peers.key(peers.reference(dialog.peer))] = nil
        end
    end
    for _, raw in ipairs(result.messages) do
        local ref = peers.reference(raw.peer_id)
        local item = ref and visible[peers.key(ref)]
        if item and item.top_id == raw.id then item.latest = summary(raw, index) end
    end
    return page
end

-- The Telegram offset belongs to its last unpinned row, never the last
-- *displayed* row. A cursor carries both positions so retries are stateless.
local function page_of(items, offset, pins, done)
    local shown, pending = {}, {}
    for _, row in ipairs(items) do
        if #shown < limit and (not offset or (row.date or 0) >= offset.date) then
            shown[#shown + 1] = row
        else
            pending[#pending + 1] = row
        end
    end
    local cursor
    if offset or #pending > 0 then
        local last = shown[#shown]
        if not last or #pending > max_pending then return done(nil, "invalid_dialog_page") end
        cursor = {date = last.date, id = last.top_id, peer = last.peer,
            offset = offset, pending = pending, pins = pins}
    end
    return done({items = shown, next_page = cursor})
end

function M.new(client)
    return function(cursor, done)
        local queue, position, account = {}, {}
        local function finish(page, err)
            if page then page.account = account end
            return done(page, err)
        end
        local pins = cursor and cursor.pins or {}
        local function append(item)
            queue[#queue + 1] = item
            position[item] = #queue
        end
        for _, item in ipairs(cursor and cursor.pending or {}) do append(item) end
        if cursor and not cursor.offset then return page_of(queue, nil, pins, done) end

        local function load(offset)
            local function receive(page, err, code)
                if not page then return done(nil, err, code) end
                if #page.items > max_pending then return done(nil, "invalid_dialog_page") end
                account = page.account or account
                local next_offset = page.next_page
                for _, item in ipairs(page.items) do
                    local key = peers.key(item.peer)
                    -- A basic group upgraded to a supergroup can leave a
                    -- non-addressable legacy row alongside its replacement.
                    if not item.peer.migrated and not (item.peer.kind == "chat" and item.peer.unavailable)
                        and not pins[key] and not (offset and item.pinned) then
                        append(item)
                        if item.pinned then pins[key] = true end
                    end
                end
                -- Pinned-only first slice. We need the first ordinary date
                -- before any pin can be placed in chronological order.
                if next_offset and not next_offset.peer then
                    if not offset then return load(next_offset) end
                    next_offset = nil
                end
                if offset and offset.peer and next_offset and next_offset.id == offset.id
                    and peers.key(next_offset.peer) == peers.key(offset.peer) then
                    return done(nil, "repeated_dialog_cursor")
                end
                table.sort(queue, function(a, b)
                    local x, y = a.date or 0, b.date or 0
                    if x == y then return position[a] < position[b] end
                    return x > y
                end)
                return page_of(queue, next_offset, pins, finish)
            end
            return client:request({
                _ = "messages.getDialogs", limit = fetch_limit, exclude_pinned = offset ~= nil,
                offset_date = offset and offset.date or 0, offset_id = offset and offset.id or 0,
                offset_peer = offset and offset.peer and peers.input(offset.peer) or { _ = "inputPeerEmpty" },
                hash = ("\0"):rep(8),
            }, receive, project)
        end
        return load(cursor and cursor.offset)
    end
end

-- A secondary page can contain entries carried forward from an earlier
-- slice. Refresh the listed peers directly without moving the user's cursor.
function M.refresh(client, page, done)
    local targets = {}
    for _, item in ipairs(page.items) do
        local ok, input = pcall(peers.input, item.peer)
        if ok then targets[#targets+1] = {_="inputDialogPeer", peer=input} end
    end
    if #targets == 0 then return done(page) end
    client:request({_="messages.getPeerDialogs", peers=targets}, done, function(result)
        local refreshed = project(result)
        local found = {}
        for _, row in ipairs(refreshed.items) do found[peers.key(row.peer)] = row end
        local rows = {}
        for _, old in ipairs(page.items) do
            local new = found[peers.key(old.peer)]
            if new then rows[#rows+1] = new end
        end
        return {items=rows, account=refreshed.account, next_page=page.next_page}
    end)
end

return M
