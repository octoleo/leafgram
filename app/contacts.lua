-- Telegram contacts only. Search stays on this page until the user explicitly
-- chooses a public username lookup. Neither path imports contacts or sends.
local tr = require("i18n").tr
local peers = require("luagram.peers")
local M = {}
local zero, page_size = ("\0"):rep(8), 4

local function clean(text)
    if type(text) ~= "string" or not utf8.len(text) then return "" end
    -- A name must not introduce a second line or reorder the verified handle.
    text = text:gsub("\xe2\x80[\xaa-\xae]", ""):gsub("\xe2\x81[\xa6-\xa9]", "")
    return text:gsub("[%c%s]+", " "):match("^%s*(.-)%s*$")
end

local function username(value)
    if type(value) ~= "string" or #value > 32 then return end
    if value:match("^[a-zA-Z0-9_]+$") and value:find("[a-zA-Z]") then return value end
end

-- A collectible username can be active without being the primary username.
-- Never accept an inactive or expired alias, even on an otherwise valid user.
local function handle(user, wanted)
    local primary = username(user.username)
    local chosen = primary and (not wanted or primary:lower() == wanted) and primary or nil
    for _,alias in ipairs(user.usernames or {}) do
        local name = username(alias.username)
        if name and (not wanted or name:lower() == wanted) then
            if alias.active and not alias.expired then
                chosen = chosen or name
            elseif chosen and chosen:lower() == name:lower() then
                chosen = nil
            end
        end
    end
    return chosen
end

local function available(user)
    return user._ == "user" and not (user.self or user.bot or user.deleted or user.min
        or user.deactivated or user.blocked or user.restricted or user.contact_require_premium
        or user.send_paid_messages_stars or user.support or user.scam or user.fake)
        and type(user.access_hash) == "string" and #user.access_hash == 8 and user.access_hash ~= zero
end

-- Retain only what is needed to label a row and construct inputPeerUser.
-- No phone, photo, status or original Telegram objects leave the projection.
local function person(user, wanted)
    if not available(user) then return end
    local name = handle(user, wanted)
    if wanted and not name then return end
    local _, p = next(peers.index({users={user}}))
    if not p or not p.id:match("^[1-9]%d*$") or p.id == "777000" then return end
    local title = clean(p.title)
    if title == "" or title == user.username or title:match("^%+?[%d %-%(%)]+$") then
        if not name then return end
        title = "@" .. name
    end
    return {kind="user", id=p.id, hash=p.hash, title=title, username=name}
end

local function contacts(raw)
    if raw._ ~= "contacts.contacts" then return nil, "unexpected_reply" end
    local ids, list = {}, {}
    for _,contact in ipairs(raw.contacts) do
        if contact._ == "contact" then ids[contact.user_id] = true end
    end
    for _,user in ipairs(raw.users) do
        if ids[user.id] then
            local p = person(user)
            if p then
                ids[user.id] = nil
                list[#list+1] = p
            end
        end
    end
    table.sort(list, function(a, b)
        local x, y = a.title:lower(), b.title:lower()
        if x == y then return a.id < b.id end
        return x < y
    end)
    return list
end

local function resolved(raw, wanted)
    if raw._ ~= "contacts.resolvedPeer" or not raw.peer or raw.peer._ ~= "peerUser" then return end
    local owner
    for _,user in ipairs(raw.users) do
        if user.id == raw.peer.user_id then
            if owner then return end
            owner = user
        end
    end
    if owner then return person(owner, wanted) end
end

local function filter(rows, query)
    if query == "" then return rows end
    local result, key = {}, query:lower()
    local handle_only = key:sub(1,1) == "@"
    if handle_only then key = key:sub(2) end
    for _,p in ipairs(rows) do
        if (not handle_only and p.title:lower():find(key, 1, true))
            or (p.username and p.username:lower():find(key, 1, true)) then
            result[#result+1] = p
        end
    end
    return result
end

local function action(page, text, icon, run)
    page.actions[#page.actions+1] = {text=text, icon=icon, run=run}
end

function M.open(ctx, ui, client, run, back, select)
    local rows, matches, first
    local listing, load

    local function menu(title, body, previous)
        local page = {title=title, body=body, menu=true, actions={}, back=previous}
        function page.clear()
            page.body, page.back, page.more, page.actions = nil, nil, nil, {}
        end
        return page
    end

    local function error_page(message)
        local page = menu(tr("New chat"), message, listing)
        action(page, tr("Back"), "back", listing)
        ui:show(page)
    end

    local function input(page, title, submit)
        local keyboard = ctx.input and ctx.input.text
        if not keyboard then return error_page(tr("Keyboard unavailable")) end
        local pending = true
        local ok, _, reason = pcall(keyboard, ctx.input, {title=title, max_bytes=128}, function(_, value)
            if not pending or not ui:active(page) then return end
            pending = false
            if value == nil then return end
            if #value > 128 or not utf8.len(value) then return error_page(tr("Invalid text.")) end
            submit(value)
        end)
        if pending and (not ok or reason) then
            pending = false
            error_page(tr("Keyboard unavailable"))
        end
    end

    local function lookup(value)
        local name = username(value:match("^%s*@?(.-)%s*$"))
        if not name then return error_page(tr("Enter a Telegram username.")) end
        local page = ui:show(menu(tr("Lookup @username"), tr("Back to cancel"), listing))
        run(page, function(done)
            client:request({_="contacts.resolveUsername", username=name}, done, function(raw)
                return resolved(raw, name:lower())
            end)
        end, function(p)
            if not ui:active(page) then return end
            if not p then return error_page(tr("No available user found.")) end
            local tag = "@" .. p.username
            local body = p.title == tag and tag or (tag .. "\n\n" .. p.title)
            local confirm = menu(tr("New chat"), body, listing)
            action(confirm, tr("Open chat"), "new_chat", function()
                if ui:active(confirm) then select(p) end
            end)
            action(confirm, tr("Back"), "back", listing)
            ui:show(confirm)
        end)
    end

    local function search(value)
        matches, first = filter(rows, clean(value)), 1
        listing()
    end

    function listing()
        local count, body = matches and #matches or 0
        if not rows then body = tr("Could not load contacts.")
        elseif #rows == 0 then body = tr("No Telegram contacts yet.")
        elseif count == 0 then body = tr("No matching contacts.") end
        local title = tr("New chat")
        if count > page_size then
            title = title .. "   " .. ((first-1)//page_size + 1) .. "/" .. ((count-1)//page_size + 1)
        end
        local page = menu(title, body, back)
        page.settings = count > 0 -- align the first contact just below the header
        for i = first, math.min(count, first + page_size - 1) do
            local p = matches[i]
            local label = p.title
            if p.username and label ~= "@" .. p.username then
                label = label .. "  @" .. p.username
            elseif not p.username and ((matches[i-1] and matches[i-1].title == label)
                or (matches[i+1] and matches[i+1].title == label)) then
                label = label .. "  #" .. p.id
            end
            action(page, label, "private", function()
                if ui:active(page) then select(p) end
            end)
        end
        if rows and #rows > 0 then
            if matches ~= rows then
                action(page, tr("All contacts"), "first", function() search("") end)
            else
                action(page, tr("Search contacts"), "search", function()
                    input(page, tr("Name or @username"), search)
                end)
            end
        end
        action(page, tr("Lookup @username"), "link", function()
            input(page, tr("Lookup @username"), lookup)
        end)
        if first > 1 then
            action(page, tr("Previous"), "up", function() first = first - page_size; listing() end)
        end
        if first + page_size <= count then
            page.more = function() first = first + page_size; listing() end
            action(page, tr("Next"), "down", page.more)
        end
        if not rows or #rows == 0 then action(page, tr("Refresh"), "refresh", load) end
        if count == 0 then action(page, tr("Back"), "back", back) end
        ui:show(page)
    end

    function load()
        local page = ui:show(menu(tr("Loading contacts…"), tr("Back to cancel"), back))
        run(page, function(done)
            client:request({_="contacts.getContacts", hash=zero}, done, contacts)
        end, function(result)
            if not ui:active(page) then return end
            rows, matches, first = result, result, 1
            listing()
        end)
    end
    load()
end

return M
