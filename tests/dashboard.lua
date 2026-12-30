-- Exercise the real dialog projection and vault policy. Only the platform
-- boundary and the RPC response are substitutes.
local dashboard = require("dashboard")
local vault = require("vault")
local tr = require("i18n")
local tl = require("luagram.tl")
local list, add = dofile("tests/support/dialogs.lua")
local ctx = {widget={}, storage={}, crypto={}, random={}, hash={}, state={}}
local snapshot, saved, counter, persisted, published = nil, nil, 0, false, 0
local records, key = {}, ("K"):rep(32)
local session = {dc=2, api_id=42, auth_key=("A"):rep(256)}

function ctx:save_state()
    if self.fail_save then return nil, "io_error" end
    persisted = self.state.widgetPreview
    return true
end
function ctx.storage:read(name)
    assert(name == "session.lgs")
    if self.broken then error("unavailable") end
    return saved
end
function ctx.storage:write(name, value)
    assert(name == "session.lgs")
    saved = value
    return true
end
function ctx.storage:remove(name)
    assert(name == "session.lgs")
    saved = nil
    return true
end
function ctx.random:bytes(n)
    counter = counter+1
    return string.char(counter):rep(n)
end
function ctx.hash:hmac_sha256() return ("H"):rep(32) end
function ctx.crypto:aes_gcm_encrypt(k, nonce, data, aad)
    local blob = ("B"):rep(#data+16)
    records[nonce] = {k=k, plain=data, blob=blob, aad=aad}
    return blob
end
function ctx.crypto:aes_gcm_decrypt(k, nonce, blob, aad)
    local r = records[nonce]
    if r and k==r.k and blob==r.blob and aad==r.aad then return r.plain end
end
function ctx.widget:publish(id, data, opts)
    assert(id == "latest" and not opts)
    if self.broken then error("private error") end
    if self.fail then return nil, "io_error" end
    snapshot, published = data, published+1
    return true
end
function ctx.widget:clear(id, opts)
    assert(id == "latest" and not opts)
    if self.fail_clear then return nil, "io_error" end
    snapshot = nil
    return true
end
local function expect(title, time, body, badge)
    local values = {title=title, time=time or "", body=body or "", badge=badge or ""}
    for k,v in pairs(snapshot) do
        assert(type(v)=="string" and utf8.len(v) and v==values[k], k)
        values[k] = nil
    end
    assert(not next(values))
end

local desk = dashboard.new(ctx)
local function update(raw, more, total)
    raw = raw or list()
    if #raw.dialogs == 0 then add(raw, 42, 100) end
    local client, called = {}, false
    function client:request(q, done, project)
        assert(q._ == "messages.getDialogs")
        done(project(raw))
    end
    require("dialogs").new(client)(nil, function(page)
        local actions = {}
        for i,row in ipairs(page.items) do
            actions[i] = {text=row.peer.title, peer=row.peer, stamp="09:18",
                subtitle=row.latest and row.latest.text or "hidden", run=function() end}
        end
        called = true
        assert(desk:update(page.items, actions, more, total))
    end)
    assert(called)
end

local unsupported = dashboard.new({})
assert(not unsupported:available() and unsupported:clear() and unsupported:update({},{}))
assert(not unsupported:toggle(true))
assert(desk:available() and desk:clear())
ctx.lock = true
assert(not desk:available() and desk:update({}, {}) and published==0)
ctx.lock = nil
assert(not desk:toggle(true))
assert(vault.seal(ctx,session,key))
assert(not vault.can_preview(ctx)) -- a file header alone is not authorization
assert(vault.load(ctx,key) and vault.can_preview(ctx))
local raw = list()
add(raw,42,100)
add(raw,43,90)
raw.dialogs[2].unread_count = 8
update(raw,true)
expect("9+ unread")
update(raw,true,27)
expect("27 unread")
update(raw,true,0)
expect("0 unread")
update(raw,true,-1)
expect("9+ unread")
assert(desk:toggle(true) and persisted)
expect("Person 42","09:18","Message 42","9+")
update(raw,true,27)
expect("Person 42","09:18","Message 42","27")
raw.dialogs[2].unread_count = 100
update(raw)
expect("Person 42","09:18","Message 42","99+")
raw.dialogs[1].unread_count, raw.dialogs[2].unread_count = 0, 0
update(raw)
expect("Person 42","09:18","Message 42")
assert(desk:toggle(false) and not persisted)
expect("0 unread")
tr.init({i18n={t=function(_, phrase, params)
    assert(phrase=="{count} unread")
    return "Unread "..params.count
end}})
update(nil,true)
expect("Unread 1+")
tr.init({})
assert(desk:update({},{}))
expect("0 unread")
assert(desk:update({{unread=math.maxinteger},{unread=5}},{}))
expect(tostring(math.maxinteger).."+ unread")
ctx.state.widgetPreview = "true"
update()
expect("1 unread")
assert(desk:toggle(true))

-- Never display a protected title or fall through to an older conversation.
for _, change in ipairs({
    function(_,m) m.ttl_period = 10 end,
    function(r) r.dialogs[1].ttl_period = 10 end,
    function(_,m) m.noforwards = true end,
    function(r) r.users[1].deleted = true end,
    function(r) r.users[1].min = true end,
    function(r) r.users[1].restricted = true end,
    function(r,m)
        r.users[2].restriction_reason = {{reason="secret"}}
        m.from_id = r.messages[2].peer_id
    end,
    function(_,m) m.restriction_reason = {{reason="secret"}} end,
    function(_,m) m.entities = {{_="messageEntitySpoiler",offset=1,length=3}} end,
    function(_,m) m.media = {_="messageMediaWebPage",spoiler=true} end,
    function(_,m) m.media = {_="messageMediaPhoto",ttl_seconds=2} end,
    function(_,m) m.media = {_="messageMediaDocument"} end,
    function(_,m) m.message = "\255" end,
    function(_,m) m.from_id = {_="peerUser",user_id=tl.long("777000")} end,
    function(_,m) m.fwd_from = {from_id={_="peerUser",user_id=tl.long("777000")}} end,
}) do
    raw = list()
    local top = add(raw,42,100)
    add(raw,43,90)
    change(raw,top)
    update(raw)
    expect("2 unread")
end
raw = list()
add(raw,777000,100).message = "Private code"
update(raw)
expect("1 unread")
raw = list()
add(raw,777000,100,nil,true)
update(raw)
expect("News","09:18","Channel text","1")
raw.chats[1].restricted = true
update(raw)
expect("1 unread")
raw = list()
add(raw,42,100).message = "  hi\n\tthere  "
update(raw)
expect("Person 42","09:18","hi there","1")
local original = saved
saved = original:sub(1,-2).."!"
update()
expect("1 unread")
saved = original
ctx.storage.broken = true
update()
expect("1 unread")
ctx.storage.broken = false
assert(vault.authorize_pin(ctx,key)("0123"))
assert(not vault.can_preview(ctx))
update()
expect("1 unread")
assert(not desk:toggle(true) and not snapshot)
assert(vault.erase(ctx) and not vault.can_preview(ctx))

-- Never expose a previous preview when storage refuses an update.
assert(vault.seal(ctx,session,key) and vault.load(ctx,key))
ctx.state.widgetPreview = false
update()
ctx.fail_save = true
assert(not desk:toggle(true) and not ctx.state.widgetPreview and not snapshot)
ctx.fail_save = false
update()
ctx.widget.fail = true
assert(not desk:toggle(true) and not persisted and not snapshot)
ctx.widget.fail = false
update()
assert(desk:toggle(true) and snapshot.body=="Message 42")
ctx.widget.broken = true
assert(not desk:update({}, {}) and not snapshot)
ctx.widget.broken = false
update()
ctx.fail_save = true
assert(not desk:toggle(false) and not snapshot and not ctx.state.widgetPreview)
ctx.fail_save = false
update()
ctx.widget.fail_clear = true
assert(not dashboard.clear(ctx))
ctx.widget.fail_clear = false
assert(dashboard.clear(ctx) and not snapshot)
assert(desk:toggle(true) and not snapshot)
print("Dynamic Desk privacy, opt-in, unread counts, session binding and failure recovery passed")
