local fixture = dofile("tests/support/reader.lua")
local about = require("about")
local url = "https://github.com/octoleo/papergram/issues"
local version = require("app_version")

for _, profile in ipairs({
    {width=480, height=800}, {width=480, height=800, keys=true},
    {width=552, height=768}, {width=758, height=1024}, {width=1080, height=1440},
}) do
    local t = fixture(not profile.keys, nil, profile)
    local closed, released, requests = false, false, 0
    t.qr = {}
    function t.qr:encode(data, opts)
        assert(data == url and opts.size == 240)
        requests = requests + 1
        if requests == 1 then
            return {width=240, height=240, release=function() released = true end}
        end
    end
    about(t, t.ui, function() closed = true end)
    local text = t:draw()
    assert(text:find("Version " .. version, 1, true))
    assert(text:find("Papergram is a project of Vast Development Method.", 1, true) and not text:find("OctoLeo"))
    t:tap("How it works")
    assert(t:draw():find("connects directly to Telegram"))
    t:key("back")
    t:tap("Privacy & security")
    text = t:draw()
    assert(text:find("AES-256-GCM", 1, true) and text:find("optional PIN"))
    assert(text:find("encrypted between this reader and Telegram", 1, true))
    assert(text:find("does not support end-to-end encrypted Secret Chats", 1, true))
    t:tap("Back")
    assert(requests == 0)
    t:key("down")
    t:key("down")
    t:key("ok")
    text = t:draw()
    assert(text:find(url, 1, true) and text:find("Scan with your phone") and not released)
    t:key("back")
    assert(released and not closed)
    t:tap("Report an issue")
    text = t:draw()
    assert(text:find(url, 1, true) and not text:find("Scan with your phone"))
    t:tap("Back")
    t:tap("Back")
    assert(closed)
end
print("About, version, privacy, support URL, QR release and offline fallback passed")
