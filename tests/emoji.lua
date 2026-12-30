-- Run from the Studio staging root. No messages or network are required.
local emoji = require("emoji")
local font = {line_height = 24}
function font:measure(text) return assert(utf8.len(text)) * 10 end
function font:layout(text,w,h,opts) return 1, self.line_height, #text end
local canvas = {plain = {}, icons = {}}
function canvas:text_box(x,y,w,h,text,opts)
    assert(w > 0 and h > 0 and opts.font == font)
    assert(x >= 0 and x + w <= self.w and y >= 0 and y + h <= self.h)
    self.plain[#self.plain + 1] = {text, x, y}
end
function canvas:image(asset,x,y,opts)
    local rect = opts.src
    assert(asset:match("^emoji_[0-3]$"))
    assert(rect.x >= 0 and rect.y >= 0 and rect.x + rect.w <= 576 and rect.y + rect.h <= 480)
    assert(opts.w <= 24 and opts.h <= 24)
    assert(x >= 0 and x + opts.w <= self.w and y >= 0 and y + opts.h <= self.h)
    assert(opts.color == self.color)
    self.icons[#self.icons + 1] = {asset, x, y, rect.x, rect.y}
end
emoji.init({package = {image = function(_,name) return name end}})
local function render(text,w,h,opts)
    canvas.icons, canvas.plain = {}, {}
    canvas.w, canvas.h, canvas.color = w,h,opts.color
    opts.font = font
    return emoji.text_box(canvas, 0, 0, w, h, text, opts)
end
assert(emoji.measure(font,"Plain text 12") == 130)
assert(emoji.measure(font,"👍🏿") == 26)
assert(emoji.measure(font,"🙌 Hi!") == 66)
assert(emoji.measure(font,"🇳🇦 👨‍👩‍👧‍👦 👩🏽‍💻 👍 ❤️ 1️⃣") == 26 * 6 + 50)
assert(emoji.measure(font,"100% #31") == 80)
local mix = "Hi 😀 there"
local rows, height, used = emoji.layout(font,mix,66,52,{wrap="word",line_gap=4})
assert(rows == 2 and height == 52 and used == #mix)
local a,b,c = render(mix,66,52,{wrap="word",line_gap=4})
assert(a == rows and b == height and c == used)
assert(#canvas.icons == 1 and canvas.icons[1][2] == 31)
assert(canvas.plain[2][1] == "there" and canvas.plain[2][3] == 28)
render("🔥", 88, 64, {align="center",valign="middle"})
assert(canvas.icons[1][2] == 32 and canvas.icons[1][3] == 20)
render("🔥Emoji", 66, 24, {wrap="none",overflow="ellipsis"})
assert(canvas.plain[1][1] == "Emo…")
render("Hello 🇳🇦",55,24,{wrap="none",overflow="ellipsis"})
assert(canvas.plain[1][1] == "Hell…" and #canvas.icons == 0)
render("🙏 23   ❤ 46   🥳 3   🇳🇦 1",149,30,
    {wrap="none",overflow="ellipsis",color=0,bold=true,valign="middle"})
assert(#canvas.icons == 2 and canvas.plain[#canvas.plain][1]:sub(-3) == "…")
local measure = font.measure
function font:measure() return nil,"limit_exceeded" end
assert(emoji.measure(font,"A🔥") == 50)
render("A🔥 皆\n👨‍👩‍👧‍👦 Reply",104,168,{wrap="word",line_gap=2,color=15})
assert(#canvas.icons == 2 and canvas.icons[1][2] == 25)
font.measure = measure
local msg = ("🇳🇦👨‍👩‍👧‍👦👍🏻🔥😃👍🏿"):rep(120)
local seen = 0
while msg ~= "" do
    local _, _, n = emoji.layout(font,msg,77,50,{wrap="word"})
    assert(n > 0)
    local fragment = msg:sub(1,n)
    assert(utf8.len(fragment))
    render(fragment,77,50,{wrap="word"})
    assert(#canvas.icons == 4 and #canvas.plain == 0)
    msg, seen = msg:sub(n+1),seen+#canvas.icons
end
assert(seen == 720)
local all = require("emoji_map")
local count = 0
local function check(key)
    render(key, 40, 40, {wrap="none"})
    assert(#canvas.icons == 1 and #canvas.plain == 0,key)
    count = count + 1
end
for i=1,#all.ranges,3 do
    for cp=all.ranges[i],all.ranges[i+1] do check(utf8.char(cp)) end
end
for key in pairs(all.groups) do check(key) end
print("Emoji rendering, wrapping and pagination passed on " .. count .. " symbols and sequences")
