local fixture = dofile("tests/support/reader.lua")
local t = fixture(true)
local chat = {kind="user",id="4",hash="123",title="Peer"}
local dialog = {peer=chat,top_id=31,read_id=25}
local m1={id=28,kind="text",text="Check A",outgoing=false,peer=chat}
local m2={id=30,kind="text",text="Testing B",outgoing=true,reply_to=28,peer=chat}
local notice={id=31,kind="service",peer=chat,action={_="messageActionCustomAction",message="Status test"}}
local batch = {items={notice,m2,m1}}
t:finish("request",{items={dialog}})
t:tap("Peer")
t:finish("history",batch)
local msg=t:draw()
assert(msg:find("In reply to") and msg:find("Check A") and msg:find("Status test") and not msg:find("%[service%]"))
t:tick()
assert(t.pending.method=="read" and t.pending[2]==31)
t:finish("read",nil)
assert(t:draw():find("Read status unconfirmed"))
t:tick()
assert(t.pending.method=="read")
t:finish("read",true)
assert(not t:draw():find("Read status unconfirmed") and dialog.read_id==31)
t:touch(138,590)
assert(t:draw():find("Message options"))
t:tap("Delete")
t:tap("Delete for everyone")
assert(t:draw():find("This cannot be undone"))
t:key("ok")
assert(t:draw():find("Testing B") and not t.pending)
t:touch(80,494)
assert(t:draw():find("Message options"))
t:tap("Reply")
assert(t:draw():find("Replying to Peer"))
t:touch(132,740)
t:type("Do not lose this!")
t:touch(319,41)
assert(t.pending.method=="history")
t:finish("history",batch)
assert(t.draft=="Do not lose this!" and t:draw():find("Replying to Peer"))
t.ui:close()
assert(not t.ui.thread and not t.options)
local list, add = dofile("tests/support/dialogs.lua")
local tl=require("luagram.tl")
local raw=list()
add(raw,4,1944).message="Recently edited"
raw._="messages.peerDialogs"
raw.state={_="updates.state",pts=1,qts=1,date=1234,seq=2,unread_count=1}
local io,transport={},{}
function transport:call(data,done)
    local rpc=tl.decode(data).query.query
    assert(rpc._=="messages.getPeerDialogs" and #rpc.peers==1)
    done(tl.encode(raw,rpc))
end
local client = require("luagram.client").new(io,{api_id=123,dc=2,auth_key=("x"):rep(256)}, {transport=transport})
local refreshed
require("dialogs").refresh(client,{items={dialog}},function(page) refreshed=page end)
assert(refreshed.items[1].latest.text=="Recently edited")
print("Read receipt retries, service notices, linked replies, cancel deletion, refresh with draft, release, secondary previews passed")
