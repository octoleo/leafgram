-- Exercise the real TL codec, contact projection, menu drawing and hit tests.
-- No contact data is imported, persisted or sent to another user.
local tl = require("luagram.tl")
local Client = require("luagram.client")
local screen = require("screen")
local contacts = require("contacts")
local phone = "264000001234"
local hash = "-8123456789012345678"
local function user(id, name, username)
    return {_="user", id=tl.long(tostring(id)), first_name=name, username=username,
        access_hash=tl.long(hash), phone=phone}
end
local function book(...)
    local raw = {_="contacts.contacts", contacts={}, users={...}, saved_count=0}
    for i,u in ipairs(raw.users) do raw.contacts[i] = {_="contact", user_id=u.id, mutual=false} end
    return raw
end
local function resolved(u)
    return {_="contacts.resolvedPeer", peer={_="peerUser", user_id=u.id}, users={u}, chats={}}
end

local function fixture(pointer)
    local font = {line_height=24}
    function font:measure(text) return utf8.len(text) * 12 end
    local t = {input={pointer=pointer}, fonts={small=font,medium=font}, requests=0,
        screen={width=480,height=800}, invalidate=function() end}
    local ui = screen.new(t)
    local show = ui.show
    function ui:show(page)
        t.page = page
        return show(self, page)
    end
    local function noop() end
    local g = {clear=noop, line=noop, polyline=noop, circle=noop, rect=noop}
    function g:text_box(x,y,w,h,text)
        assert(x>=0 and y>=0 and w>0 and h>0 and x+w<=480 and y+h<=800)
        assert(not text:find(phone,1,true) and not text:find(hash,1,true))
        assert(utf8.len(text) and not text:find("PRIVATE_ERROR"))
    end
    function t:draw()
        assert(self.page.menu and #self.page.actions<=8)
        ui:draw(g)
        for _,r in ipairs(self.page.targets) do
            assert(r.y>=68 and r.h>=44 and r.y+r.h<=800)
        end
    end
    function t:key(name)
        assert(ui:input({type="key",phase="up",key=name}))
    end
    function t:tap(label)
        self:draw()
        local x,y = 32,34
        if label then
            local row
            for i,a in ipairs(self.page.actions) do
                if a.text==label then row = self.page.targets[i] end
            end
            assert(row, "Missing menu item "..label)
            x,y = row.x+row.w//2, row.y+row.h//2
        end
        assert(ui:input({type="pointer",phase="up",gesture="tap",x=x,y=y}))
    end
    function t.input:text(opts, done)
        assert(#opts.title<=64 and not opts.text and opts.max_bytes<=256)
        t.submit = function(value) done(t,value) end
        if t.denied then return nil, "PRIVATE_ERROR" end
    end
    local transport = {}
    function transport:call(data, done)
        local q = tl.decode(data)
        if q._ == "invokeWithLayer" then q = q.query.query end
        assert(not t.pending)
        if q._ == "contacts.getContacts" then
            assert(q.hash==tl.long("0"))
        else
            assert(q._=="contacts.resolveUsername" and not q.referer)
            assert(not q.username:find("@",1,true))
        end
        t.requests, t.query, t.pending = t.requests+1, q, done
    end
    function t:finish(reply)
        local done = assert(t.pending)
        t.pending = nil
        if type(reply)=="string" then done(nil, reply, 400) else done(tl.encode(reply,t.query)) end
        if not t.closed then t:draw() end
    end
    local client = Client.new({}, {dc=2,api_id=1,auth_key=("k"):rep(256)}, {transport=transport})
    local function run(page,start,complete)
        assert(ui:active(page))
        start(complete)
    end
    contacts.open(t,ui,client,run,function() t.closed=true; ui:close() end,function(peer)
        assert(not t.selected and not peer.phone and not peer.avatar)
        t.selected=peer
        ui:close()
    end)
    t:draw()
    return t
end

-- Only contact IDs in the result are candidates. A user can have an access
-- hash beyond the reader's integer range and need no public username.
local alice = user("5212345678","Alice")
local raw = book(user(1,"Zoe"),alice,user(3,"bob","bob_name"))
raw.contacts[4] = raw.contacts[2]
raw.users[4] = user(7,"Stranger")
local t = fixture(false)
t:finish(raw)
assert(#t.page.actions==5 and t.page.actions[1].text=="Alice")
t:key("ok")
assert(t.selected.id=="5212345678" and t.selected.hash==hash and t.requests==1)

raw = book()
for i=1,10 do
    local u = user(i,"Friend "..string.char(64+i),"handle_"..i)
    raw.users[i], raw.contacts[i] = u,{_="contact",user_id=u.id,mutual=false}
end
t = fixture(true)
t:finish(raw)
t:tap("Next")
assert(#t.page.actions==8 and t.page.title:find("2/3"))
t:tap("Next")
assert(t.page.title:find("3/3"))
t:tap("Previous")
t:tap("Search contacts")
t.submit("@HANDLE_9")
assert(t.page.actions[1].text=="Friend I  @handle_9")
t:tap("All contacts")
t:tap("Search contacts")
t.submit("iEnD B")
assert(t.page.actions[1].text=="Friend B  @handle_2")
t:tap("All contacts")
t:tap("Search contacts")
t.submit("[.*")
assert(t.page.body=="No matching contacts." and t.requests==1)
t:tap("All contacts")
t:tap("Friend B  @handle_2")
assert(t.selected.id=="2" and t.requests==1)

-- Unsendable users are absent, even if Telegram included a Contact record.
local hidden = book()
for i,flag in ipairs({"self","bot","deleted","min","contact_require_premium","fake","scam",
    "restricted","missing","paid","zero"}) do
    local u = user(i,flag)
    if flag=="missing" then u.access_hash=nil
    elseif flag=="zero" then u.access_hash=tl.long("0")
    elseif flag=="paid" then u.send_paid_messages_stars=tl.long("3")
    else u[flag]=true end
    if u.bot then u.bot_info_version=1 end
    if u.restricted then u.restriction_reason={} end
    hidden.users[i],hidden.contacts[i]=u,{_="contact",user_id=u.id,mutual=true}
end
t=fixture(false)
t:finish(hidden)
assert(t.page.body=="No Telegram contacts yet.")
t:key("back")
assert(t.closed)

-- The username path remains usable even if the complete response exceeds
-- the reader's memory limit. A public lookup always needs confirmation.
for _,response in ipairs({book(), "response_too_large", "PRIVATE_ERROR", {_="contacts.contactsNotModified"}}) do
    t=fixture(true)
    t:finish(response)
    t:tap("Lookup @username")
    t.submit("  @AlIAS_42 ")
    assert(t.query.username=="AlIAS_42")
    local u = user(8,"Pat\nSmith","primary")
    u.usernames={{_="username",active=true,username="alias_42"}}
    local result = resolved(u)
    table.insert(result.users,1,user(11,"Wrong user"))
    t:finish(result)
    assert(not t.selected and t.page.body=="@alias_42\n\nPat Smith")
    t:tap("Open chat")
    assert(t.selected.id=="8" and t.selected.username=="alias_42" and t.requests==2)
end

for _,name in ipairs({"@", "@@user", "alice smith", "+26412345", phone, "x/y", "https://t.me/name", ("a"):rep(33)}) do
    t=fixture(true)
    t:finish(book())
    t:tap("Lookup @username")
    t.submit(name)
    assert(t.page.body=="Enter a Telegram username." and t.requests==1)
end
for _,change in ipairs({
    function(r) r.peer={_="peerChannel",channel_id=r.users[1].id} end,
    function(r) r.peer.user_id=tl.long("9") end,
    function(r,u) r.users[2]=u end,
    function(_,u) u.bot=true; u.bot_info_version=1 end,
    function(_,u) u.self=true end,
    function(_,u) u.send_paid_messages_stars=tl.long("1") end,
    function(_,u) u.username="almost_exact" end,
    function(_,u) u.username=nil; u.usernames={{_="username",username="exact"}} end,
    function(_,u) u.usernames={{_="username",username="exact",active=true,expired=true}} end,
}) do
    t=fixture(true)
    t:finish(book())
    t:tap("Lookup @username")
    t.submit("exact")
    local u=user(8,"Pat","exact")
    local result=resolved(u)
    change(result,u)
    t:finish(result)
    assert(not t.selected and t.page.body=="No available user found.")
end

-- Back while loading, cancelled/denied input and stale callbacks cannot
-- reopen private content or submit a second username request.
t=fixture(true)
t:tap()
t:finish(raw)
assert(t.closed and #t.page.actions==0)
t=fixture(true)
t:finish("PRIVATE_ERROR")
t:tap("Refresh")
t:finish(book(alice))
t:tap("Search contacts")
t.submit(nil)
assert(t.page.actions[1].text=="Alice")
t.denied=true
t:tap("Lookup @username")
assert(t.page.body=="Keyboard unavailable")
t.submit("user")
t:tap("Back")
t.denied=false
t:tap("Lookup @username")
t.submit("exact")
t.submit("duplicate")
t:key("back")
t:finish(resolved(user(8,"Pat","exact")))
assert(t.requests==3 and t.page.actions[1].text=="Alice" and not t.selected)
t:tap()
assert(t.closed)
print("Telegram contact picker, local search, exact username confirmation and cancellation passed")
