-- Keep only the current slice of Telegram previews in the reader's runtime
-- image pool. No photo bytes, identifiers or filenames go to card storage.
local layout = require("layout")
local tr = require("i18n").tr
local M = {}
local download_limit = 96 * 1024
-- A detailed 320px Telegram thumbnail can span two upload.getFile chunks.
local inline_limit = 64 * 1024
local image_types = {["image/jpeg"] = true, ["image/png"] = true, ["image/bmp"] = true}

-- Telegram includes tiny previews in getHistory, even for pictures stored
-- at a different DC. A web page's photo is a Telegram photo, never a URL
-- that we should ask the reader to load from a third party.
local function source(msg)
    local media = msg.media
    if not media or media.spoiler or media.ttl_seconds or msg.ttl or msg.protected
        or (msg.peer and msg.peer.protected) then return end
    if media._ == "messageMediaPhoto" and media.photo then return msg end
    if media._ == "messageMediaWebPage" and media.webpage and media.webpage.photo then
        return {media = {photo = media.webpage.photo}}
    end
    if media._ == "messageMediaDocument" and media.document
        and image_types[media.document.mime_type] then return msg end
end

-- Select a complete, bounded rendition. Never fetch a raw document, an
-- arbitrary prefix of a progressive JPEG, or a file from an unauthorised DC.
local function rendition(item, dc, inline, portable)
    local file = item.media.photo or item.media.document
    if not file.file_reference or not file.access_hash or not file.id
        or not file.dc_id or (dc and file.dc_id ~= dc) then return end
    local limit, edge = inline and inline_limit or download_limit, inline and 512 or 1024
    if portable then edge = 320 end
    local thumb, area = nil, 0
    for _, size in ipairs(file.sizes or file.thumbs or {}) do
        local bytes = size.size or (size.sizes and size.sizes[#size.sizes])
        local w, h = size.w or 0, size.h or 0
        if bytes and bytes > 0 and bytes <= limit and size.type and size.type:match("^[a-z]$")
            and w > 0 and h > 0 and w <= edge and h <= edge and w * h > area then
            thumb, area = size.type, w * h
        end
    end
    return thumb, area
end

-- Called by the same serialized request queue as chat history and sends.
function M.fetch(client, msg, thumb, done)
    local item = source(msg)
    if not item or not thumb then return done(nil, "preview_unavailable") end
    local inline = thumb == rendition(item, client.dc, true) or thumb == rendition(item, client.dc, true, true)
    if not inline and thumb ~= rendition(item, client.dc) and thumb ~= rendition(item, client.dc, false, true) then
        return done(nil, "preview_unavailable")
    end
    local parts = {}
    local options = {thumb = thumb, max_bytes = inline and inline_limit or download_limit}
    return client:media():download(item, options,
        function(bytes)
            parts[#parts + 1] = bytes
            return true
        end, function(size, reason, code)
            if not size then return done(nil, reason, code) end
            done(table.concat(parts))
        end)
end

local function paint(ctx, g, image, x, y, w, h)
    if not image or w <= 0 or h <= 0 then return false end
    local iw, ih = image.width, image.height
    local dw, dh = w, h
    if iw * h > ih * w then dh = math.max(1, ih * w // iw)
    else dw = math.max(1, iw * h // ih) end
    local display = ctx.device and ctx.device.display and ctx.device:display()
    if type(image) == "table" and image.paint then
        return image:paint(g, x + (w - dw) // 2, y + (h - dh) // 2,
            {w=dw, h=dh, gray=ctx.screen.gray_still == 4, invert=display and display.dark or false})
    end
    local _, err = g:image(image, x + (w - dw) // 2, y + (h - dh) // 2, {
        w = dw, h = dh, gray = ctx.screen.gray_still == 4, invert = display and display.dark or false,
    })
    return err == nil
end

local function label(ctx, g, x, y, w, h, value)
    g:text_box(x, y, w, h, value, {font = ctx.fonts.medium, align = "center",
        valign = "middle", wrap = "none", overflow = "ellipsis"})
end

function M.new(ctx, ui, thread, peer, fetch, dc, background)
    local photos, entries, enlarged, zoom_timer = {}, {}
    local io = require("luagram.xtapp").new(ctx)
    local native, inline_w, inline_h
    local function decode(bytes, width, height)
        if native then return io.image(bytes, width, height) end
        return require("raster").decode(ctx,bytes,width,height)
    end

    -- MTProto still owns the encrypted packet and decoded reply until its
    -- callback returns. Give software JPEG decoding a fresh stack and budget.
    local function after_transfer(render)
        if not native and ctx.after then
            local timer = ctx:after(60, render)
            if timer then return timer end
        end
        render()
    end

    -- One atlas is sufficient even for a page full of pictures. Keep only
    -- compressed bytes for this slice so zoom never scales a dither pattern.
    local function render_sheet()
        local requests = {}
        for _,entry in pairs(entries) do
            if entry.stripped or entry.jpeg then
                requests[#requests+1] = {stripped=entry.stripped, jpeg=entry.jpeg, owner=entry,
                    max_w=inline_w, max_h=inline_h}
            end
        end
        if #requests == 0 then return end
        require("raster").batch(ctx,requests)
        for _,request in ipairs(requests) do
            local entry = request.owner
            if request.image then
                if entry.preview then entry.preview:release() end
                entry.preview = request.image
                if request.decoded then entry.loaded = entry.small end
            elseif not entry.preview and not entry.thumb and not entry.small then
                entries[entry.msg] = nil
            end
        end
    end

    local function release_enlarged()
        if zoom_timer then zoom_timer:cancel(); zoom_timer = nil end
        if enlarged then enlarged:release(); enlarged = nil end
    end

    function photos:close()
        release_enlarged()
        for _, entry in pairs(entries) do
            if entry.retry then entry.retry:cancel() end
            if entry.decode_timer then entry.decode_timer:cancel() end
            if entry.preview then entry.preview:release() end
        end
        entries = {}
    end

    function photos:prepare(messages, width, height)
        native = (not ctx.capabilities or ctx.capabilities.image_decode) and ctx.image and ctx.image.decode
        if peer.protected or (not native and not ctx.layers) then return self:close() end
        -- Reuse previews for unchanged photos across message edits, reactions
        -- and new arrivals. Retain neither old pages nor deleted images.
        local keep, held, changed = {}, 0, false
        inline_w,inline_h = width,height
        for _, msg in ipairs(messages) do
            local item = source(msg)
            if msg.id and item then
                local file = item.media.photo or item.media.document
                for old, entry in pairs(entries) do
                    if old.id == msg.id and old.media._ == msg.media._ and file.id
                        and file.id == entry.file_id and file.dc_id == entry.file_dc then
                        entries[old], keep[msg], entry.msg = nil, entry, msg
                        held = held + 1
                        break
                    end
                end
            end
        end
        self:close()
        entries = keep
        -- XTApp has eight runtime image slots. Reserve space for a larger
        -- rendition and for controls such as the QR code or an emoji sheet.
        for _, msg in ipairs(messages) do
            local item = source(msg)
            if item and not entries[msg] then
                local file = item.media.photo or item.media.document
                local preview
                if native and held < 5 then
                    local ok, image = pcall(require("luagram.preview").decode, io, item,
                        math.min(384, width), math.min(220, height))
                    if ok and image then preview = image end
                end
                local stripped
                if not preview and ctx.layers and held < 5 then
                    for _,size in ipairs(file.sizes or file.thumbs or {}) do
                        if size._ == "photoStrippedSize" then
                            stripped,changed = size.bytes,true
                            break
                        end
                    end
                end
                local thumb = fetch and rendition(item, dc, false, not native) or nil
                local small, area = rendition(item, dc, true, not native)
                if not small or not background or not dc or held >= 5
                    or (preview and preview.width * preview.height >= area) then small = nil end
                if preview or thumb or small or stripped then
                    entries[msg] = {msg = msg, file_id = file.id, file_dc = file.dc_id,
                        preview = preview, thumb = thumb, small = small, stripped = stripped}
                    held = held + 1
                end
            end
        end
        if changed then render_sheet() end
    end

    -- Runs after drawing. Yield to user actions and read acknowledgements.
    -- Only a busy queue may retry, never a failed Telegram request.
    function photos:enhance(msg, visible)
        local entry = entries[msg]
        if not entry or not entry.small or entry.attempted or entry.retry then return end
        if not ui:active(thread) or (visible and not visible(msg)) then return end
        entry.attempted = true
        local function update(bytes, retried)
            entry.decode_timer = nil
            if entries[entry.msg] ~= entry then return end
            if ctx.budget then ctx.budget:extend() end
            if native then
                local ok, image = pcall(decode,bytes,inline_w,inline_h)
                if not ok or not image then return end
                if entry.preview then entry.preview:release() end
                entry.preview,entry.loaded,entry.stripped = image,entry.small,nil
            else
                entry.jpeg = bytes
                render_sheet()
                if not entry.loaded then
                    entry.jpeg = nil
                    -- A timed-out frame or a busy layer pool may refuse the
                    -- replacement. Try the same bytes once on a fresh frame.
                    if not retried and ctx.after and ui:active(thread) then
                        entry.decode_timer = ctx:after(400, function()
                            if visible and not visible(entry.msg) then
                                entry.decode_timer, entry.attempted = nil, false
                                return
                            end
                            update(bytes, true)
                        end)
                    end
                    return
                end
            end
            if ui:active(thread) and (not visible or visible(entry.msg)) then ctx:invalidate() end
        end
        local accepted = background(thread, msg, entry.small, function(bytes)
            if entries[entry.msg] ~= entry or type(bytes) ~= "string" or #bytes > inline_limit then return end
            entry.decode_timer = after_transfer(function() update(bytes) end)
        end)
        if not accepted and entries[entry.msg] == entry then
            entry.attempted = false
            entry.waits = (entry.waits or 0) + 1
            if entry.waits <= 3 then
                entry.retry = ctx:after(350 * entry.waits, function()
                    entry.retry = nil
                    self:enhance(entry.msg, visible)
                end)
            end
        end
    end

    function photos:has(msg)
        return entries[msg] ~= nil
    end

    function photos:draw(g, msg, x, y, w, h)
        local entry = entries[msg]
        if not entry or not paint(ctx, g, entry.preview, x, y, w, h) then
            label(ctx, g, x, y, w, h, tr("photo"))
        end
    end

    function photos:open(msg)
        local entry = entries[msg]
        if not entry then return false end
        local frame = layout.new(ctx)
        local viewer = {}
        local loading = entry.thumb ~= nil and entry.thumb ~= entry.loaded
        local header = math.max(64, (ctx.fonts.medium.line_height or 24) + 24)
        local width, height = frame.w - 16, frame.h - header - 16
        -- While downloading, reuse the inline layer. Upsampling the tiny
        -- stripped preview first can leave two large layers alive at once.
        if not native and not loading and (entry.stripped or entry.jpeg) then
            local request = {stripped=entry.stripped,jpeg=entry.jpeg,max_w=width,max_h=height}
            require("raster").batch(ctx,{request})
            enlarged = request.image
        end
        function viewer.back()
            if not ui:active(viewer) then return end
            release_enlarged()
            ui:show(thread)
        end
        function viewer.input(ev)
            if (ev.type == "pointer" and ev.gesture == "tap") or (ev.type == "key"
                and (ev.key == "back" or ev.key == "ok" or ev.key == "left")) then
                viewer.back()
                return true
            end
            return false
        end
        function viewer.draw(g)
            local x, y = frame.x + 8, frame.y + header + 8
            local mid = frame.y + header // 2
            g:polyline({x+34,mid-14,x+20,mid,x+34,mid+14}, {line_width = 4})
            label(ctx, g, x + 44, frame.y, width - 88, header, loading and tr("Loading…") or tr("Back"))
            if not paint(ctx, g, enlarged or entry.preview, x, y, width, height) and not loading then
                label(ctx, g, x, y, width, height, tr("Could not load"))
            end
        end
        ui:show(viewer)
        if loading then
            local function finish(bytes)
                zoom_timer = nil
                if not ui:active(viewer) or entries[msg] ~= entry then return end
                loading = false
                if bytes then
                    if ctx.budget then ctx.budget:extend() end
                    local ok, image = pcall(decode, bytes, math.min(width, 720), math.min(height, 960))
                    if ok and image then release_enlarged() enlarged = image end
                end
                -- A failed download or decode leaves the embedded image intact.
                ctx:invalidate()
            end
            fetch(viewer, msg, entry.thumb, function(bytes)
                if not ui:active(viewer) or entries[msg] ~= entry then return end
                if not bytes then return finish() end
                zoom_timer = after_transfer(function() finish(bytes) end)
            end)
        end
        return true
    end

    return photos
end

return M
