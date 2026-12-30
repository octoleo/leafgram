-- Direct Telegram WebSocket transport. Each new socket needs fresh state.
-- https://core.telegram.org/mtproto/mtproto-transports#transport-obfuscation
-- The transport header is public. MTProto still authenticates the messages.
local aes = require("luagram.aes")
local Wire = {}
Wire.__index = Wire

local zero_iv = string.rep("\0", 32)
local abridged = string.rep("\xef", 4)
local reserved = {
    ["HEAD"] = true, ["POST"] = true, ["GET "] = true, ["OPTI"] = true,
    ["\x16\x03\x01\x02"] = true, ["\xdd\xdd\xdd\xdd"] = true, ["\xee\xee\xee\xee"] = true,
}

local function initialization(io)
    -- Bound retries so a failed random source cannot hang the reader.
    for _ = 1, 16 do
        local seed = io.random(64)
        if type(seed) ~= "string" or #seed ~= 64 then return nil end
        if seed:byte() ~= 0xef and not reserved[seed:sub(1, 4)]
            and seed:sub(5, 8) ~= "\0\0\0\0" then return seed end
    end
end

-- Increment the entire big-endian counter on both 32- and 64-bit Lua.
local function increment(counter)
    for i = 16, 1, -1 do
        local byte = counter:byte(i)
        if byte < 255 then
            return counter:sub(1, i - 1) .. string.char(byte + 1) .. zero_iv:sub(1, 16 - i)
        end
    end
    return zero_iv:sub(1, 16)
end

local function ctr(material)
    local key, counter = material:sub(1, 32), material:sub(33)
    local block, used = "", 16
    return function(data)
        -- Keep the unused keystream across calls, even inside a length prefix.
        local chunks, bytes = {}, {}
        for i = 1, #data do
            if used == 16 then
                -- One block of IGE with both IV halves zero is AES_K(counter).
                block = aes.ige(counter, key, zero_iv, false)
                counter, used = increment(counter), 0
            end
            used = used + 1
            bytes[#bytes + 1] = string.char(data:byte(i) ~ block:byte(used))
            if #bytes == 256 then
                chunks[#chunks + 1] = table.concat(bytes)
                bytes = {}
            end
        end
        chunks[#chunks + 1] = table.concat(bytes)
        return table.concat(chunks)
    end
end

function Wire.new(io, dc)
    if type(dc) ~= "number" or dc % 1 ~= 0 or dc < 1 or dc > 5 then return nil, "invalid_dc" end
    local seed = initialization(io)
    if not seed then return nil, "random_failed" end
    local material = seed:sub(9, 56)
    local send, receive = ctr(material), ctr(material:reverse())
    -- The WSS hostname selects the DC. Keep the last four bytes random.
    -- Encrypt all 64 bytes to advance the send counter, transmit only the
    -- final eight in encrypted form. The receive counter starts untouched.
    local encrypted = send(seed:sub(1, 56) .. abridged .. seed:sub(61))
    return setmetatable({
        header = seed:sub(1, 56) .. encrypted:sub(57),
        encrypt = send, decrypt = receive,
        prefix = "", remaining = 0, parts = {}, tail = "",
    }, Wire)
end

function Wire:encode(data)
    if self.failed then return nil, self.failed end
    if type(data) ~= "string" or #data == 0 or #data % 4 ~= 0 then return nil, "invalid_body" end
    if #data > 65532 then return nil, "limit_exceeded" end -- 64 KiB including the prefix
    local words = #data // 4
    local prefix = words < 127 and string.char(words) or "\x7f" .. string.pack("<I3", words)
    return self.encrypt(prefix .. data)
end

local function fail(self, err)
    -- A corrupt stream cannot be resynchronized. Discard the partial packet.
    self.failed, self.parts, self.tail, self.prefix = err, {}, "", ""
    return nil, err
end

function Wire:feed(data)
    if self.failed then return nil, self.failed end
    if type(data) ~= "string" then return fail(self, "invalid_response") end
    if #data > 131072 then return fail(self, "limit_exceeded") end
    local buffer = self.prefix .. self.decrypt(data)
    self.prefix = ""
    local packets, pos = {}, 1
    while pos <= #buffer do
        if self.remaining == 0 then
            local words = buffer:byte(pos)
            if words == 127 then
                if #buffer - pos < 3 then
                    self.prefix = buffer:sub(pos)
                    break
                end
                words, pos = string.unpack("<I3", buffer, pos + 1)
                if words < 127 then return fail(self, "invalid_response") end
                if words > 32768 then return fail(self, "limit_exceeded") end
            else
                -- We do not request quick ACKs, so the high bit is reserved.
                if words == 0 or words > 127 then return fail(self, "invalid_response") end
                pos = pos + 1
            end
            self.remaining = words * 4
        end
        local take = math.min(self.remaining, #buffer - pos + 1)
        self.tail = self.tail .. buffer:sub(pos, pos + take - 1)
        self.remaining, pos = self.remaining - take, pos + take
        -- Coalesce small fragments without repeatedly copying a large packet.
        if #self.tail >= 512 or self.remaining == 0 then
            self.parts[#self.parts + 1], self.tail = self.tail, ""
        end
        if self.remaining == 0 then
            packets[#packets + 1], self.parts = table.concat(self.parts), {}
        end
    end
    return packets
end

return Wire
