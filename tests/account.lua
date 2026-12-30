-- A user's Saved Messages title differs from their name in the account bar.
local account = require("account")
local peers = require("luagram.peers")
local tl = require("luagram.tl")
local other = {_="user", id=tl.long("2"), first_name="Contact"}
local me = {_="user", id=tl.long("3"), self=true, first_name="Reader", last_name="Account",
    photo={_="userProfilePhoto", photo_id=tl.long("55"), dc_id=2}}
assert(not account.find(peers.index({users={other}})))
local peer = account.find(peers.index({users={other,me}}))
assert(account.title(peer) == "Reader Account" and peer.avatar.id == me.photo.photo_id)
assert(account.title() == "Papergram" and account.title({title="\n"}) == "Papergram")
assert(utf8.len(account.title({title=("名"):rep(300)})) == 128)
local fixture = dofile("tests/support/reader.lua")
for _, pointer in ipairs({true, false}) do
    local t = fixture(pointer)
    local items = {}
    for n = 1, 7 do
        items[n] = {peer={kind="user", id=tostring(n), title="Chat " .. n}}
    end
    t:finish("request",{account=peer, items=items})
    local out = t:draw()
    assert(out:find("Reader Account") and out:find("Chat 6") and #t.page.targets == 10)
    assert(t.page.targets[7].y + t.page.targets[7].h < t.page.targets[1].y)
    assert(t.page.targets[6].y + t.page.targets[6].h <= t.page.targets[8].y)
    assert(t.page.targets[7].h >= 48 and t.page.targets[9].x + t.page.targets[9].w <= 480)
    assert(t.page.actions[7].icon == "new_chat" and out:find("New chat"))
    assert(t.page.actions[8].icon == "more" and t.page.actions[10].icon == "settings")
    t:key("up")
    t:key("ok")
    assert(t.resume)
end
print("Signed-in identity, six inbox rows, paging controls and keyboard focus passed")
