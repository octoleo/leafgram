-- XTApp's chosen text font may omit emoji. Draw those runs from the
-- packaged black-and-white sheets, retaining the original Telegram bytes.
local M = {}
local package_images, glyphs
local tile, columns, per_sheet = 24, 24, 480

function M.init(ctx)
    package_images = ctx.package
end

local function single(cp)
    local ranges = glyphs.ranges
    local lo, hi = 0, #ranges // 3 - 1
    while lo <= hi do
        local mid = (lo + hi) // 2
        local i = mid * 3 + 1
        if cp < ranges[i] then hi = mid - 1
        elseif cp > ranges[i + 1] then lo = mid + 1
        else return ranges[i + 2] + cp - ranges[i] end
    end
end

local function regional(cp)
    return cp >= 0x1f1e6 and cp <= 0x1f1ff
end

local function modifier(cp)
    return cp == 0xfe0f or (cp >= 0x1f3fb and cp <= 0x1f3ff)
end

-- Scan just one cluster. Limit lookahead to keep malformed ZWJ chains
-- linear in the length of an incoming message. An unknown combination
-- falls back to its components instead of hiding subsequent symbols.
local function symbol(text, pos)
    local cp = utf8.codepoint(text, pos)
    local next_pos = utf8.offset(text, 2, pos)
    local next_cp = next_pos <= #text and utf8.codepoint(text, next_pos) or 0
    if next_cp == 0xfe0e then return end -- explicit text presentation
    if cp < 128 and next_cp ~= 0x20e3 and next_cp ~= 0xfe0f then return end
    glyphs = glyphs or require("emoji_map")
    local idx = single(cp)
    if regional(cp) and regional(next_cp) then
        local stop = next_pos + 4
        return glyphs.groups[text:sub(pos, stop - 1)], stop
    end
    local cluster = text:sub(pos, next_pos - 1)
    local best, stop = idx, next_pos
    local join = false
    for _ = 1, 14 do
        if next_pos > #text then break end
        local part = utf8.codepoint(text, next_pos)
        local after = utf8.offset(text, 2, next_pos)
        if modifier(part) then
            if stop == next_pos then stop = after end
        elseif join or part == 0x200d or part == 0x20e3 or (part >= 0xe0020 and part <= 0xe007f) then
            join = part == 0x200d
            cluster = cluster .. text:sub(next_pos, after - 1)
            local group = glyphs.groups[cluster]
            if group then best, stop = group, after end
        else break end
        next_pos = after
    end
    return best, stop
end

-- Only these lead bytes can start a mapped symbol. Skip the rest,
-- including CJK prose, using the native string search.
local function find(text, pos)
    while pos <= #text do
        pos = text:find("[#*0-9\xc2\xe2\xe3\xf0]", pos)
        if not pos then break end
        local id, after = symbol(text, pos)
        if id then return pos, id, after end
        pos = pos + 1
    end
    return #text + 1
end

local function advance(font)
    return (font.line_height or 24) + 2
end

local function width(font, text, opts)
    local pixels = font:measure(text, {bold = opts.bold, tabular = opts.tabular})
    if pixels then return pixels end
    -- A failed native measurement must never collapse a run to zero
    -- width and paint the next glyph over it. Reserve one em per scalar.
    return (font.line_height or 24) * utf8.len(text)
end

function M.measure(font, text, opts)
    if not utf8.len(text) then return nil end
    local pos, n = 1, 0
    while pos <= #text do
        local at, id, after = find(text, pos)
        if at > pos then n = n + width(font, text:sub(pos, at - 1), opts or {}) end
        if not id then break end
        n, pos = n + advance(font), after
    end
    return n
end

-- Use precisely the same line breaks for pagination and painting. Only a
-- single visible fragment is retained, and adjacent text uses one draw call.
local function arrange(font, text, w, h, opts, at, id, after)
    local gap, line = opts.line_gap or 0, font.line_height or 24
    local limit = opts.wrap == "none" and 1 or (h + gap) // (line + gap)
    if limit < 1 then return {}, 0, 0 end
    local row = {w = 0}
    local rows, pos = {row}, 1
    local function newline()
        if #rows >= limit then return false end
        row = {w = 0}
        rows[#rows + 1] = row
        return true
    end
    local function append(s, size, glyph)
        local prev = row[#row]
        if not glyph and prev and not prev.id then
            prev.text, prev.w = prev.text .. s, prev.w + size
        else
            row[#row + 1] = {text = s, w = size, id = glyph}
        end
        row.w = row.w + size
    end
    while pos <= #text do
        if pos == at then
            local size = advance(font)
            if row.w + size > w and (row.w == 0 or not newline()) then break end
            append(text:sub(pos, after - 1), size, id)
            pos = after
            at, id, after = find(text, pos)
        elseif text:byte(pos) == 10 then
            pos = pos + 1
            if not newline() then break end
        else
            local space = text:find("^%s", pos)
            local boundary = text:find(space and "[^ \t\r]" or "%s", pos) or at
            local last = math.min(boundary, at)
            if last == pos then last = pos + 1 end
            local part = text:sub(pos, last - 1)
            local size = width(font, part, opts)
            if row.w + size > w then
                if space then
                    pos = last
                    if not newline() then break end
                    goto continue
                end
                if opts.wrap == "word" and size <= w then
                    if not newline() then break end
                else
                    -- Fit a prefix by code point, never by byte offset.
                    local lo, hi = 0, utf8.len(part)
                    while lo < hi do
                        local mid = (lo + hi + 1) // 2
                        local prefix = part:sub(1, utf8.offset(part, mid + 1) - 1)
                        if row.w + width(font, prefix, opts) <= w then lo = mid else hi = mid - 1 end
                    end
                    if lo > 0 then
                        part = part:sub(1, utf8.offset(part, lo + 1) - 1)
                        append(part, width(font, part, opts))
                        pos = pos + #part
                    end
                    if row.w == 0 or not newline() then break end
                    goto continue
                end
            end
            append(part, size)
            pos = last
        end
        ::continue::
    end
    if pos <= #text and opts.overflow == "ellipsis" then
        local size = width(font, "…", opts)
        while #row > 0 and row.w + size > w do
            local tail = row[#row]
            row.w = row.w - tail.w
            if tail.id or utf8.len(tail.text) <= 1 then row[#row] = nil
            else
                tail.text = tail.text:sub(1, utf8.offset(tail.text, -1) - 1)
                tail.w = width(font, tail.text, opts)
                row.w = row.w + tail.w
            end
        end
        if size <= w then append("…", size) end
    end
    return rows, #rows * (line + gap) - gap, pos - 1
end

function M.layout(font, text, w, h, opts)
    if not utf8.len(text) then return nil end
    local at, id, after = find(text, 1)
    if not id then return font:layout(text, w, h, opts) end
    local rows, height, bytes = arrange(font, text, w, h, opts or {}, at, id, after)
    return #rows, height, bytes
end

local function draw(g, id, x, y, size, color)
    if not package_images or not package_images.image or not g.image then return false end
    local image = package_images:image("emoji_" .. (id // per_sheet))
    if not image then return false end
    local offset = id % per_sheet
    local sx, sy = offset % columns * tile, offset // columns * tile
    local _, err = g:image(image, x, y, {src = {x = sx, y = sy, w = tile, h = tile},
        w = size, h = size, color = color})
    return not err
end

function M.text_box(g, x, y, w, h, text, opts)
    if not utf8.len(text) then return nil end
    local at, id, after = find(text, 1)
    if not id then return g:text_box(x, y, w, h, text, opts) end
    local font = opts.font
    local rows, height, used = arrange(font, text, w, h, opts, at, id, after)
    local line = font.line_height or 24
    local size = math.min(line, h)
    if opts.valign == "middle" then y = y + (h - height) // 2
    elseif opts.valign == "bottom" then y = y + h - height end
    local style = {font = font, bold = opts.bold, color = opts.color, wrap = "none",
        italic = opts.italic, tabular = opts.tabular, valign = "middle"}
    for _, row in ipairs(rows) do
        local left = x
        if opts.align == "center" then left = x + (w - row.w) // 2
        elseif opts.align == "right" then left = x + w - row.w end
        for _, run in ipairs(row) do
            if not run.id or not draw(g, run.id, left + 1, y, size, opts.color) then
                if run.w > 0 and run.text:find("%S") then
                    g:text_box(left, y, run.w, math.min(line, h), run.text, style)
                end
            end
            left = left + run.w
        end
        y = y + line + (opts.line_gap or 0)
    end
    return #rows, height, used
end

return M
