local avatars = require("avatars")
local peers, tl = require("luagram.peers"), require("luagram.tl")
local receive = require("receive")
local held, draws, jobs, sent, callbacks = 0, 0, 0, 0, {}
local ctx = {image = {}, screen = {width=480,height=800,gray_still=4},
    fonts={small={},medium={},large={}}, input={}, state={}}
function ctx.image:decode(bytes, opts)
    assert(opts.max_w == 62 and opts.max_h == 62 and opts.gray)
    if bytes == "invalid" then return nil, "invalid_argument" end
    local n = bytes == "file" and 80 or 16
    if n == 16 then
        assert(#bytes == 629 and bytes:byte(165) == 16 and bytes:byte(167) == 16)
    end
    held = held + 1
    return {width=n,height=n,release=function(self)
        assert(not self.closed)
        self.closed, held = true, held - 1
    end}
end
local timer
function ctx:after(ms, f)
    assert(not timer and ms > 0)
    timer = f
    return {cancel = function() timer = nil end}
end
local function tick()
    local fn = assert(timer)
    timer = nil
    fn()
end
function ctx:invalidate() self.count = (self.count or 0) + 1 end
local g = {}
function g:image(i, x, y, opts)
    assert(not i.closed and opts.gray and opts.w == opts.h and opts.w == 2*opts.radius)
    assert(opts.src.w == opts.src.h and opts.src.w == i.width)
    assert(x>0 and y>0)
    draws = draws + 1
end
function g:text_box(_,_,_,_,text) if text == "A" then self.initial = true end end
function g:circle() end
function g:line() end
function g:rect() end
function g:clear() end
local strip = "\1\16\16\40\162\138\0"
local function peer(kind, n, dc, stripped)
    local record = { _=kind, id=tl.long(tostring(n)), access_hash=tl.long("32"), title="Alice",
        photo={_ = kind == "user" and "userProfilePhoto" or "chatPhoto",
          photo_id=tl.long(tostring(n+100)),dc_id=dc,stripped_thumb=stripped} }
    local key = kind .. ":" .. n
    return assert(peers.index({users={record}})[key])
end
local user, chat, channel = peer("user", 1, 1, strip), peer("chat", 2, 2, strip), peer("channel", 3, 2)
local other = peer("user", 4, 4)
assert(chat.avatar.stripped == strip and channel.avatar.id == tl.long("103"))
assert(receive.changed({items={{peer=user}}},{items={{peer=peer("user",1,1,nil)}}}))
assert(not receive.changed({items={{peer=user}}},{items={{peer=peer("user",1,1,strip)}}}))
local client = {dc=2}
function client:request(query,done,project)
    assert(query.location._ == "inputPeerPhotoFileLocation" and not query.location.big)
    assert(query.location.photo_id == channel.avatar.id and query.limit == 32768)
    local decoded = tl.decode(tl.encode(query))
    assert(decoded.location.peer._=="inputPeerChannel" and decoded.location.photo_id==tl.long("103"))
    sent=sent+1
    done(project({ _ = "upload.file", bytes = "file"}))
end
local ui = require("screen").new(ctx)
local function page()
    local actions={}
    for i,p in ipairs({user,chat,channel,other,{kind="user", id="6"}}) do
        actions[i]={peer=p,icon="group",text="Alice",subtitle="Test",key=tostring(i)}
    end
    return {list="chats",label="Papergram",title="Chats",actions=actions,rows=5,dc=2,
        avatar=function(target,p,done)
            assert(ui:active(target) and p==channel)
            jobs=jobs+1
            if jobs==1 then return false end
            avatars.fetch(client,p,function(bytes) callbacks[#callbacks+1]=function() done(bytes) end end)
            return true
        end}
end
local visible=ui:show(page())
assert(held==2 and timer)
ui:draw(g)
assert(draws==2 and not g.initial)
tick()
tick()
assert(sent==1)
callbacks[1]()
tick()
assert(not timer and held==3)
ui:draw(g)
assert(draws==5)
ui:show({title="another"})
assert(held==0)
ui:show(page())
assert(held==3 and not timer and sent==1)
ui:show({welcome=true})
assert(held==0)
ui:show(page())
assert(held==2 and timer)
tick()
assert(sent==2)
ui:close()
callbacks[2]()
assert(held==0 and not timer)
avatars.fetch(client,other,function(v,e) assert(not v and e=="preview_unavailable") end)
assert(sent==2)
print("Telegram group, channel and user avatars, grayscale drawing, refresh, fallback and release passed")
