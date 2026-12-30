-- No account or network. Drive real screen events and serialize each command
-- with the Studio LuaGram TL codec to independently inspect its scope.
local tl, deletion = require("luagram.tl"), require("deletion")
local me, all = "Delete for me", "Delete for everyone"
local function msg(kind, fields, out)
    fields.kind, fields.id = kind, "98765"
    if kind == "channel" then fields.hash = "-4781624937921435549" end
    return {id = 236, kind = "text", outgoing = out, peer = fields}
end
local function test(item, defer)
    local ctx = {invalidate = function() end, screen = {width=480,height=800}}
    local t, ui, client = {sends = 0}, require("screen").new(ctx), {}
    local show = ui.show
    function ui:show(page)
        t.page = page
        return show(self,page)
    end
    function t:key(key) assert(ui:input({type="key",key=key,phase="up"})) end
    function t:tap(label)
        for i, action in ipairs(self.page.actions) do
            if action.text == label then
                local r = self.page.targets[i]
                assert(ui:input({type="pointer",phase="up",gesture="tap",x=r.x+20,y=r.y+20}))
                return
            end
        end
        error("Missing " .. label)
    end
    function client:actions() return require("luagram.actions").new(self) end
    function client:request(req, cb)
        t.sends = t.sends + 1
        t.query, t.done = tl.decode(tl.encode(req)), cb
        assert(#t.query.id == 1 and t.query.id[1] == item.id)
    end
    local function run(page,start,done)
        assert(ui:active(page))
        if defer then t.resume = function() start(done) end else start(done) end
    end
    function t:finish(count)
        local result = {_ = "messages.affectedMessages", pts = 77, pts_count = count}
        self.done(tl.decode(tl.encode(result,self.query), self.query))
    end
    deletion.open(ctx,ui,client,run,item,function(success)
        assert(t.deleted == nil)
        t.deleted = success
        ui:close()
    end)
    return t
end

for _, message in ipairs({
    msg("channel", {broadcast = true}),
    msg("channel", {broadcast = true}, true),
    msg("channel", {broadcast = true, can_post = true}, false),
    msg("channel", {megagroup = true}, false),
    msg("channel", {left = true, can_delete = true}),
    msg("user", {unavailable = true}),
    {kind = "service", id = 2, peer = {kind = "chat", can_delete = true}},
    {kind = "text", id = 0, peer = {kind = "user"}},
    {kind = "text", id = 9, ttl = 2, peer = {kind = "user"}},
    {kind = "text", id = 9, peer = {kind = "channel", can_delete = true}},
}) do
    assert(not deletion.available(message))
    local unavailable = test(message)
    assert(unavailable.deleted == false and unavailable.sends == 0)
end
local private = msg("user", {})
local t = test(private)
assert(#t.page.actions == 3 and t.page.actions[1].text == "Cancel")
t:key("ok")
assert(t.deleted == false and t.sends == 0)
for _, item in ipairs({private, msg("chat", {}, true), msg("chat", {can_delete = true})}) do
    for _, scope in ipairs({me,all}) do
        t = test(item)
        t:tap(scope)
        assert(t.page.title == scope and t.sends == 0)
        t:key("ok")
        assert(t.deleted == false and t.sends == 0)
        t = test(item)
        t:tap(scope)
        local confirm = t.page.actions[2].run
        t:tap(scope)
        confirm() -- duplicate/stale event
        assert(t.sends == 1 and t.deleted == nil and t.query._ == "messages.deleteMessages")
        assert((t.query.revoke or false) == (scope == all))
        t:finish(1)
        assert(t.deleted == true)
    end
end
for _, item in ipairs({msg("user",{self=true}),msg("user",{bot=true}),msg("chat",{})}) do
    t = test(item)
    assert(#t.page.actions == 2 and t.page.title == me)
    t:tap(me)
    assert(not t.query.revoke)
end
for _, item in ipairs({msg("channel",{broadcast=true,can_delete=true}),
    msg("channel",{broadcast=true,can_post=true},true),
    msg("channel",{megagroup=true},true),msg("channel",{megagroup=true,can_delete=true})}) do
    t = test(item)
    assert(t.page.title == all and #t.page.actions == 2 and t.page.actions[1].text == "Cancel")
    t:key("ok")
    assert(t.deleted == false and t.sends == 0)
    t = test(item)
    t:key("down")
    t:key("ok")
    assert(t.query._ == "channels.deleteMessages" and t.query.channel._ == "inputChannel")
    assert(tl.decimal(t.query.channel.access_hash) == item.peer.hash)
    t:finish(1)
    assert(t.deleted)
end
t = test(private,true)
t:tap(all)
t:tap(all)
t:key("back")
t.resume()
assert(t.sends == 0 and t.deleted == false)
for _, count in ipairs({0,-1}) do
    t = test(private)
    t:tap(all)
    t:tap(all)
    if count == 0 then t:finish(0) else t.done(nil,"MESSAGE_DELETE_FORBIDDEN") end
    assert(t.sends == 1 and t.page.body == "Deletion unconfirmed")
    t:key("back")
    assert(t.deleted == false)
end
print("Deletion rights, default cancellation, explicit scopes, wire encoding and uncertain replies passed")
