local photos = require("photos")
local tl = require("luagram.tl")
local ctx = {
    screen = {gray_still = 4, width = 480, height = 800},
    device = {display = function() return {dark = true} end},
    fonts = {medium = {line_height = 28}},
    invalidate = function(self) self.invalidated = (self.invalidated or 0) + 1 end,
    image = {},
}
local held, peak, seen = 0, 0, 0
function ctx.image:decode(bytes, options)
    seen = seen + 1
    assert(options.gray == (ctx.screen.gray_still == 4))
    if bytes == "truncated" then return nil, "invalid_argument" end
    if bytes == "bad" then error("invalid_argument") end
    local width, height = 320, 256
    if bytes:sub(1,2) == "\255\216" then
        assert(bytes:sub(-2) == "\255\217")
        assert(bytes:byte(165) == 16 and bytes:byte(167) == 16)
        assert(#bytes == 629)
        width, height = 16, 16
    else
        assert(bytes == "inline" or bytes == "remote")
    end
    held, peak = held + 1, math.max(peak, held + 1)
    return {width = width, height = height, release = function(self)
        assert(not self.freed)
        self.freed, held = true, held - 1
    end}
end
local thread, ui, g = {}, {}, {}
function ui:show(page) self.current = page end
function ui:active(page) return self.current == page end
function g:image(image,x,y,opts)
    assert(not image.freed and opts.invert)
    assert(opts.gray == (ctx.screen.gray_still == 4))
    assert(x >= 0 and y >= 0 and x+opts.w <= 480 and y+opts.h <= 800)
    self.imageDrawn = {width = image.width, x = x, y = y, w = opts.w, h = opts.h}
end
function g:polyline() end
function g:text_box(_,_,_,_,value) self.label = value end

local inline = { _ = "photoStrippedSize", bytes = "\1\16\16\40\162\138\0" }
local medium = { _ = "photoSize", w = 320, h = 256, type = "m", size = 6 }
local large = { _ = "photoSizeProgressive", w = 800, h = 600, type="x", sizes = {1000, 200000} }
local huge = { _ = "photoSize", w = 2400, h = 3200, type = "y", size = 12000 }
local function photo(sizes)
    return {media = {_ = "messageMediaPhoto", photo = {id = tl.long("1"), access_hash = tl.long("2"),
        file_reference = "ref", dc_id = 2, sizes = sizes}}}
end
local function fake_fetch(viewer, msg, thumb, done)
    assert(ui:active(viewer) and thumb == "m")
    ui.finish = done
end
local peer = {}
local album = photos.new(ctx,ui,thread,peer,fake_fetch,2)
local function prepare(messages) album:prepare(messages,360,140) end
local msg = photo({inline, medium, large, huge})
prepare({msg})
assert(album:has(msg) and held == 1 and not ui.finish)
album:draw(g,msg,10,20,360,140)
assert(g.imageDrawn.x == 120 and g.imageDrawn.y == 20 and g.imageDrawn.w == 140)
assert(album:open(msg))
ui.current.draw(g)
assert(g.label == "Loading…" and g.imageDrawn.width == 16)
ui.finish("remote")
ui.current.draw(g)
assert(held == 2 and g.imageDrawn.width == 320)
assert(ui.current.input({type = "pointer", gesture = "tap"}))
assert(held == 1 and ui:active(thread))
assert(album:open(msg))
ui.current.back()
local count = seen
ui.finish("remote")
assert(count == seen and held == 1 and ui:active(thread))
assert(album:open(msg))
ui.finish("truncated")
ui.current.draw(g)
assert(g.imageDrawn.width == 16 and held == 1)
assert(ui.current.input({type = "key", key = "back"}))

local other = photo({inline, medium})
other.media.photo.dc_id = 4
local missing = photo({medium})
missing.media.photo.dc_id = 5
local web = {media = {_ = "messageMediaWebPage", webpage = {photo = other.media.photo}}}
local document = {media = {_ = "messageMediaDocument", document = {mime_type="image/png",
    thumbs = {{_="photoCachedSize",bytes="inline"}}}}}
prepare({other,missing,web,document})
assert(album:has(other) and album:has(web) and album:has(document))
assert(not album:has(missing) and held == 3)
ui.finish = nil
assert(album:open(other))
assert(not ui.finish)
ui.current.back()

local protected = photo({inline, medium})
local expiring = photo({inline, medium})
local spoiler = photo({inline, medium})
local disappearing = photo({inline, medium})
protected.protected, expiring.ttl, spoiler.media.spoiler, disappearing.media.ttl_seconds = true,1,true,5
count = seen
prepare({protected, expiring, spoiler, disappearing, {text="ordinary"}})
assert(count == seen and held == 0)
assert(not album:open(spoiler))
peer.protected = true
prepare({msg})
assert(held == 0 and not album:has(msg))
peer.protected = false

local malformed = photo({{_ = "photoCachedSize",bytes = "bad"}})
local noImage = photo({medium})
prepare({malformed, noImage})
assert(held == 0 and not album:has(malformed))
assert(album:open(noImage))
ui.finish(nil, "invalid_response")
ui.current.draw(g)
assert(g.label == "Could not load")
ui.current.back()
local client = {dc = 2, media = function(self) return require("luagram.media").new(self) end}
function client:request(q, cb)
    self.requests = (self.requests or 0) + 1
    assert(q._ == "upload.getFile" and q.location.thumb_size == "m")
    cb({_ = "upload.file",bytes = "remote"})
end
photos.fetch(client,msg,"m",function(bytes) assert(bytes == "remote") end)
for _,blocked in ipairs({spoiler,expiring,protected,other,disappearing}) do
    photos.fetch(client,blocked,"m",function(v,e) assert(not v and e == "preview_unavailable") end)
end
photos.fetch(client,msg,"x",function(v,e) assert(not v and e == "preview_unavailable") end)
assert(client.requests == 1)
-- Exercise the real LuaGram chunk reader across the 32 KiB boundary.
local payload = ("p"):rep(43901)
local split = photo({inline, {_="photoSize", type="m", w=320, h=320, size=#payload}})
local received
function client:request(q, cb)
    local offset = self.requests == 1 and 0 or 32768
    self.requests = self.requests + 1
    assert(q.location.thumb_size == "m" and q.offset == tl.long(tostring(offset)))
    cb({_="upload.file", bytes=payload:sub(offset+1,offset+q.limit)})
end
photos.fetch(client,split,"m",function(bytes) received=bytes end)
assert(client.requests == 3 and received == payload)
ctx.screen.gray_still = 2
local many = {}
for i=1,12 do many[i] = photo({inline,medium}) end
for i=1,10 do
    prepare(many)
    assert(held == 5)
    album:draw(g,many[1],10,20,360,140)
    album:open(many[1])
    ui.finish("remote")
    ui.current.draw(g)
    ui.current.back()
end
album:close()
assert(held == 0 and peak == 6)

-- Only the visible message is eligible for a background request; a busy
-- reader may defer, but an RPC failure and a stale result are not retried.
local scheduled, busy, requests, deliver = nil, true, 0, nil
function ctx:after(delay, fn)
    assert(not scheduled and delay >= 350)
    scheduled = fn
    return {cancel = function() scheduled = nil end}
end
local function tick()
    local fn = assert(scheduled)
    scheduled = nil
    fn()
end
local function background(view, _, thumb, done)
    assert(view == thread and thumb == "m")
    if busy then return false end
    requests, deliver = requests + 1, done
    return true
end
local high = {_ = "photoSize", w = 800, h = 640, type = "x", size = 32769}
local function withId(id)
    local result = photo({inline, medium, high})
    result.id = id
    return result
end
album = photos.new(ctx,ui,thread,peer,fake_fetch,2,background)
local current = withId(20)
local function visible(item) return item == current end
prepare({current,other})
album:enhance(other,visible)
assert(not scheduled)
album:enhance(current,visible)
tick()
assert(scheduled and requests == 0)
busy = false
tick()
assert(requests == 1 and not scheduled)
deliver("remote")
assert(held == 2)
album:draw(g,current,10,20,360,140)
assert(g.imageDrawn.width == 320)
current = withId(20)
prepare({current})
album:enhance(current,visible)
assert(held == 1 and requests == 1)
album:draw(g,current,10,20,360,140)
assert(g.imageDrawn.width == 320)
current = withId(21)
prepare({current})
album:enhance(current,visible)
deliver(nil, "io_error")
album:enhance(current,visible)
assert(requests == 2 and not scheduled)
current = withId(22)
prepare({current})
album:enhance(current,visible)
count = seen
album:close()
deliver("remote")
assert(seen == count and held == 0)
busy = true
current = withId(23)
prepare({current})
album:enhance(current,visible)
current = nil
tick()
assert(not scheduled)
current = withId(24)
prepare({current})
album:enhance(current,visible)
tick(); tick(); tick()
assert(not scheduled and requests == 3)
current = withId(25)
prepare({current})
album:enhance(current,visible)
assert(scheduled)
album:close()
assert(not scheduled and held == 0)
-- A busy 320px image may exceed one MTProto chunk. It should sharpen
-- automatically in the conversation, even without opening the viewer.
busy = false
current = photo({inline, {_="photoSize", w=320, h=320, type="m", size=32769}})
prepare({current})
album:enhance(current,visible)
assert(requests == 4)
deliver("remote")
album:draw(g,current,10,20,360,140)
assert(g.imageDrawn.width == 320)
current = photo({inline, {_="photoSize", w=320, h=320, type="m", size=65537}})
prepare({current})
album:enhance(current,visible)
assert(requests == 4)
album:close()
assert(held == 0)
ctx.image = nil
prepare({msg})
assert(not album:has(msg))
print("Telegram photo previews, protected content, download bounds, viewer lifecycle and grayscale checks passed")
