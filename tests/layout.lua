-- Pro, Classic and Neo geometry comes from the XTApp API contract. The X6
-- keyboard is reported at runtime. Test multiple possible heights plus an
-- unknown high-resolution portrait screen with asymmetric bezel occlusion.
local fixture = dofile("tests/support/reader.lua")
local profiles = {
    {width = 480, height = 800, keyboard = 340},
    {width = 480, height = 800, keyboard = 0, keys = true},
    {width = 552, height = 768, keyboard = 394},
    {width = 758, height = 1024, keyboard = 400},
    {width = 758, height = 1024, keyboard = 630},
    {width = 688, height = 1144, keyboard = 480},
    {width = 688, height = 1144, keyboard = 0, keys = true},
    {width = 1080, height = 1440, keyboard = 645, occlusion = {left = 11, top = 20, right = 23, bottom = 29}},
}

local function check_menu(profile)
    local t = fixture(not profile.keys, nil, profile)
    local items = {}
    for i = 1, 5 do
        items[i] = {peer = {kind = "user", title = "Person " .. i, id = tostring(i)}}
    end
    t:finish("request", {items = items})
    local edge = profile.occlusion or {}
    local left, right = edge.left or 0, profile.width - (edge.right or 0)
    local bottom = profile.height - (edge.bottom or 0)
    local chats = t.page
    local function restored() t.ui:show(chats) end
    t.ui:show({welcome = true, actions = {{text = "Sign in", run = restored}}})
    local welcome = t:draw()
    assert(welcome:find("Papergram") and t.image_x == (left + right - 184) // 2)
    assert(welcome:find("Sign in") and #t.page.targets == 1)
    if profile.keys then
        t:key("ok")
    else
        t:touch(profile.width // 2, bottom * 3 // 4)
    end
    assert(t.page == chats and t:draw():find("Person 1"))
    assert(t.page.targets[1].w >= right - left - 30)
    local compose = t.page.targets[6]
    assert(compose.y + compose.h < chats.targets[1].y and compose.x + compose.w <= right)
    assert(chats.actions[6].text == "New chat")
    local settings = t.page.targets[#t.page.targets]
    assert(settings.y + settings.h <= bottom and settings.y > t.page.targets[5].y + t.page.targets[5].h)

    -- A full menu and a square login image must both fit the same reader.
    local actions = {}
    for i = 1, 8 do actions[i] = {text = "Action " .. i} end
    t.ui:show({title = "Settings", actions = actions})
    assert(t:draw():find("Action 8"))
    local qr = {width = 312, height = 312, release = function() end}
    t.ui:show({title = "Papergram", body = "Scan", qr = qr, actions = {{text = "Cancel", run = restored}}})
    assert(t:draw():find("Scan") and t.image_x == (left + right - qr.width) // 2)
end

local function check_conversation(profile)
    local t = fixture(not profile.keys, nil, profile)
    local peer = {kind = "user", title = "Anna", id = "1"}
    t:finish("request", {items = {{peer = peer, read_id = 9}}})
    t:draw()
    if profile.keys then t:key("ok") else t:touch(profile.width - 68, 153) end
    t:finish("history", {items = {
        {id = 9, kind = "text", text = ("z"):rep(700) .. "!"},
        {id = 8, kind = "text", text = "Older"},
    }})
    assert(t:draw():find("!"))
    if profile.keys then
        t:key("up")
        assert(not t:draw():find("!"))
        t:key("down")
        t:key("left")
        t:key("ok")
        assert(t.title:find("z"))
        t.submit("Understood")
        t:key("ok")
    else
        local edge = profile.occlusion or {}
        local right = profile.width - (edge.right or 0)
        local bottom = profile.height - (edge.bottom or 0)
        t:touch(right - 126, 52)
        assert(not t:draw():find("!"))
        t:touch(right - 50, 52)
        assert(t:draw():find("!"))
        t:touch(84, bottom - 142)
        t:tap("Reply")
        assert(t:draw():find("Replying to Anna"))
        t:touch(right // 2, bottom - 55)
        t:type("Understood")
        assert(t:draw():find("!"), "keyboard concealed the last fragment")
        t:touch(right - 55, profile.height - profile.keyboard - 55)
    end
    assert(t.pending.method == "send" and t.pending[2] == "Understood" and t.pending[3].reply_to == 9)
end

for _, profile in ipairs(profiles) do
    check_menu(profile)
    check_conversation(profile)
end

-- An absent keyboard height must never place the system cursor off-screen.
local unknown = fixture(true, nil, {width = 758, height = 1024})
unknown:finish("request", {items = {{peer = {kind = "user", id = "1", title = "Anna"}}}})
unknown:tap("Anna")
unknown:finish("history", {items = {}})
unknown:touch(270, 968)
assert(unknown.submit and not unknown.options)
print("Adaptive portrait layout, key controls, touch targets, QR and keyboard bounds passed")
