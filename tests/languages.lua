-- Check what Studio will package, not just the source catalogs.
local i18n = require("i18n")
local sample = require("sample")
local root = "dist/leafgram/"
local locales = {
    "en", "zh", "zh-TW", "ja", "ko", "ru", "de", "es", "fr",
    "it", "nl", "pl", "cs", "sv", "pt", "th", "id", "vi",
}

local function read(path)
    local file = assert(io.open(root .. path, "rb"))
    local bytes = assert(file:read("a"))
    file:close()
    return bytes
end

local function parameters(text)
    local names = {}
    for name in text:gmatch("{([%w_]+)}") do names[#names + 1] = name end
    table.sort(names)
    return table.concat(names, ",")
end

local function catalog(locale)
    local bytes = read("lang/" .. locale .. ".tsv")
    assert(utf8.len(bytes) and #bytes <= 32 * 1024, locale)
    local entries = {}
    for line in bytes:gmatch("[^\r\n]+") do
        if line:sub(1, 1) ~= "#" then
            local key, value = line:match("^([^\t]+)\t([^\t]+)$")
            assert(key and value:find("%S") and not entries[key], locale .. " invalid row " .. line)
            assert(parameters(key) == parameters(value), locale .. " parameter mismatch for " .. key)
            entries[key] = value:gsub("\\n", "\n")
        end
    end
    return entries
end

local english = catalog("en")
local count = 0
for key, value in pairs(english) do
    assert(value == key:gsub("\\n", "\n"), "English fallback mismatch for " .. key)
    count = count + 1
end

-- Literal tr("...") calls use English text as the lookup key. Lock status,
-- chat categories and media labels can also select an entry at runtime.
for _, module in ipairs({"index", "pair", "lock", "screen", "sample", "compose", "chats", "thread", "receive"}) do
    local source = read(module .. ".lua")
    for key in source:gmatch('%f[%a]tr%s*%(%s*"([^"]+)"') do
        assert(english[key], module .. " missing key " .. key)
    end
end
for _, key in ipairs({
    "Standby is off", "Checking for updates", "Saved count", "Up to date", "Could not refresh",
    "Could not save update", "Private chat", "Group", "Channel", "photo", "video", "voice",
    "audio", "sticker", "file", "poll", "link", "service", "text", "message",
}) do
    assert(english[key], "Missing dynamic key " .. key)
end

for _, locale in ipairs(locales) do
    local entries = catalog(locale)
    for key in pairs(english) do assert(entries[key], locale .. " missing " .. key) end
    for key in pairs(entries) do assert(english[key], locale .. " extra " .. key) end

    -- Emulate the host's escaped newlines and named parameters. A contact
    -- name may contain punctuation or braces and must stay verbatim.
    local host = {locale = locale}
    function host:t(key, params)
        local value = assert(entries[key], locale .. " unknown " .. key)
        return (value:gsub("{([%w_]+)}", params or {}))
    end
    i18n.init({i18n = host})
    local name = "A%1 {dc}"
    assert(i18n.tr("Replying to {name}", {name = name}):find(name, 1, true))
    assert(i18n.tr("{count} unread", {count = 17}):find("17"))
    assert(i18n.tr("Link with Telegram") == entries["Link with Telegram"])
    local rows = sample.new(1700000000).dialogs().items
    assert(rows[2].peer.title == entries["Weekend walks"])
    assert(rows[3].messages[1].text:find("\n\n", 1, true))
    if locale ~= "en" then
        assert(entries["Your chats, on paper."] ~= english["Your chats, on paper."], locale)
        assert(rows[1].messages[1].text ~= english["I saved your place in the book. Look for the pressed leaf on page 47."], locale)
    end
end

i18n.init({})
assert(i18n.tr("Chats") == "Chats")
assert(i18n.tr("Last update {time}", {time = "11:22"}) == "Last update 11:22")
print(("Checked %d languages, %d entries per catalog and localized sample chats"):format(#locales, count))
