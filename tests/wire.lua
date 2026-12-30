local wire = require("wire")

local function hex(text)
    return (text:gsub("%x%x", function(pair) return string.char(tonumber(pair, 16)) end))
end

local function sequence(n)
    local bytes = {}
    for i = 1, n do bytes[i] = string.char(i - 1) end
    return table.concat(bytes)
end

local seed = sequence(64)
local function open(bytes, dc)
    return wire.new({random = function(n)
        assert(n == 64)
        return bytes or seed
    end}, dc or 2)
end

-- NIST SP 800-38A F.5.5, AES-256-CTR. The header consumes four counters
-- before the first application packet. 0x6b is also the length in words.
local key = hex("603deb1015ca71be2b73aef0857d77811f352c073b6108d72d9810a30914dff4")
local iv = hex("f0f1f2f3f4f5f6f7f8f9fafbfcfdfefb")
local nist = assert(open("12345678" .. key .. iv .. "abcdefgh"))
local plain = hex("6bc1bee22e409f96e93d7e117393172aae2d8a571e03ac9c9eb76fac45af8e51"
    .. "30c81c46a35ce411e5fbc1191a0a52eff69f2445df4f9b17ad2b417be66c3710")
local expected = hex("601ec313775789a5b7a7f504bbf3d228f443e3ca4d62b59aca84e990cacaf5c5"
    .. "2b0930daa23de94ce87017ba2d84988ddfc9c58db67aada613c2dd08457941a6")
local packet = plain:sub(2) .. string.rep("\0", 0x6b * 4 - 63)
assert(nist:encode(packet):sub(1, 64) == expected)

-- Independent Python cryptography AES-CTR fixtures. The seed is bytes
-- 0..63. Receive key/IV are formed by splitting reversed bytes 8..55.
local stream = assert(open())
assert(stream.header == seed:sub(1, 56) .. hex("4719245f223dfd5d"))
assert(assert(open(seed, 5)).header == stream.header) -- no MTProxy DC tag
assert(stream:encode(sequence(40)) == hex(
    "38a9c02a3bf5604725b999b716aebf05adb6d5bfcae31bed3a8e0f06185545cd9c5bf3aea9b6d58b16"))
assert(stream:encode(string.rep("\0", 12)) == hex("8b79f616e328935a68bd76938c"))
local short = assert(stream:encode(string.rep("A", 126 * 4)))
local long = assert(stream:encode(string.rep("A", 127 * 4)))
assert(#short == 505 and short:sub(1, 16) == hex("84ed34fa66411e1481fde0e4e0952fe0"))
assert(#long == 512 and long:sub(1, 16) == hex("ed8cd647c44dfe2fba40662bf80f7a94"))

local incoming = hex("259de272ddc8034692d138e9012a7667de2da7aff6249560fa5deeab021d6f70"
    .. "7b69fdca1a1cb43ca01a81f2d08e584a375945")
local replies = assert(stream:feed(incoming))
assert(#replies == 3 and replies[1] == sequence(40) and replies[3] == "next")
assert(string.unpack("<i4", replies[2]) == -404)
for cut = 0, #incoming do
    local reader = assert(open())
    local got = assert(reader:feed(incoming:sub(1, cut)))
    for _, body in ipairs(assert(reader:feed(incoming:sub(cut + 1)))) do got[#got + 1] = body end
    assert(#got == 3 and table.concat(got) == table.concat(replies))
end

-- Align an independent reader with a writer using the opposite direction's
-- key. The fixed 64-byte prelude advances only the reader's counter.
local reader, writer = assert(open()), assert(open(seed:reverse()))
local prelude = hex("2ee98603aacd7225e6ad30976f550f65907cf7fca471c137ac04b6f05840332f"
    .. "25089da97879d05bc65aac4d6e3018651360702ecccfc21415b0e00ac60d45a1")
assert(table.concat(assert(reader:feed(prelude))) == ("test"):rep(3) .. ("A"):rep(48))
local message = string.rep("\0\xfeXY", 400)
local encoded = assert(writer:encode(message))
for i = 1, #encoded - 1 do assert(#assert(reader:feed(encoded:sub(i, i))) == 0) end
replies = assert(reader:feed(encoded:sub(-1) .. writer:encode("next")))
assert(#replies == 2 and replies[1] == message and replies[2] == "next")

-- Errors before encoding leave the send counter intact. A bad receive
-- prefix requires a new connection, never a guess at a new frame boundary.
assert(not writer:encode("") and not writer:encode("odd") and not writer:encode(false))
local oversized, err = writer:encode(("a"):rep(65536))
assert(not oversized and err == "limit_exceeded")
assert(reader:feed(writer:encode("good"))[1] == "good")
for invalid, reason in pairs({
    ["2f"] = "invalid_response", ["af"] = "invalid_response", -- zero or high bit
    ["50e3e370"] = "invalid_response", -- long form for 126 words
    ["509c6370"] = "limit_exceeded", -- 32,769 words
}) do
    local broken = assert(open())
    local result, failure = broken:feed(hex(invalid))
    assert(not result and failure == reason)
    assert(not broken:feed(incoming) and not broken:encode("more"))
end

for _, prefix in ipairs({
    "HEAD", "POST", "GET ", "OPTI", "\x16\x03\x01\x02", "\xef",
    ("\xdd"):rep(4), ("\xee"):rep(4), "abcd\0\0\0\0",
}) do
    local attempts = 0
    local candidate = assert(wire.new({random = function()
        attempts = attempts + 1
        return attempts == 1 and prefix .. seed:sub(#prefix + 1) or seed
    end}, 2))
    assert(attempts == 2 and candidate.header == stream.header)
end
assert(not open("short") and not open(("\0"):rep(64)))
assert(not open(seed, 0) and not open(seed, 6))
print("Telegram Web abridged transport, AES-256-CTR and streaming checks passed")
