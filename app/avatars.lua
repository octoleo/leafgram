-- Render embedded faces immediately, then improve them from Telegram
-- when the foreground RPC queue is idle. No page depends on a photo.
local peers = require("luagram.peers")
local M = {}
local limit = 32768

local function eligible(peer, dc)
    local photo = peer.avatar
    return photo and dc and photo.dc == dc and type(photo.id) == "string"
        and #photo.id == 8 and not peer.unavailable and not peer.minimal
        and (peer.hash or peer.self or peer.kind == "chat")
end

function M.fetch(client, peer, done)
    if not eligible(peer, client.dc) then return done(nil, "preview_unavailable") end
    return client:request({
        _ = "upload.getFile", location = {
            _ = "inputPeerPhotoFileLocation", peer = peers.input(peer), photo_id = peer.avatar.id,
        }, offset = ("\0"):rep(8), limit = limit,
    }, done, function(result)
        if result._ ~= "upload.file" or type(result.bytes) ~= "string" or #result.bytes < 4
            or #result.bytes > limit then return nil, "preview_unavailable" end
        return result.bytes
    end)
end

local function thumbnail(io, data, side)
    if type(data) ~= "string" or #data < 4 or #data > 16384 then return end
    local stripped = {_ = "photoStrippedSize", bytes = data}
    local msg = {media = {photo = {sizes = {stripped}}}}
    local ok, image = pcall(require("luagram.preview").decode, io, msg, side, side)
    if ok then return image end
end

local function decode(io, data, side)
    local ok, image = pcall(io.image, data, side, side)
    if ok then return image end
end

function M.draw(ctx, g, image, cx, cy, radius)
    if not image then return false end
    local side = math.min(image.width, image.height)
    local display = ctx.device and ctx.device.display and ctx.device:display()
    if type(image) == "table" and image.paint then
        return image:paint(g, cx-radius, cy-radius, {
            src = {x=(image.width-side)//2, y=(image.height-side)//2, w=side, h=side},
            radius=radius, w=2*radius, h=2*radius, gray=ctx.screen.gray_still == 4,
            invert=display and display.dark or false,
        })
    end
    local top = (image.height - side) // 2
    local _, err = g:image(image, cx - radius, cy - radius, {
        src = {x = (image.width - side) // 2, y = top, w = side, h = side},
        radius = radius, w = 2 * radius, h = 2 * radius, gray = ctx.screen.gray_still == 4,
        invert = display and display.dark or false,
    })
    return err == nil
end

function M.new(ctx)
    local io = require("luagram.xtapp").new(ctx)
    local avatars, active, timer = {}
    -- A small in-memory FIFO avoids re-fetching the first page on every
    -- return from a conversation. Only cache successfully decoded data.
    local cache, order, total = {}, {}, 0
    local function remember(key, bytes)
        if cache[key] then return end
        cache[key], order[#order + 1], total = bytes, key, total + #bytes
        while total > 49152 or #order > 8 do
            local old = table.remove(order, 1)
            total, cache[old] = total - #cache[old], nil
        end
    end

    function avatars:clear()
        if timer then timer:cancel(); timer = nil end
        if active then
            if active.account_avatar then active.account_avatar:release(); active.account_avatar = nil end
            for _, item in ipairs(active.actions) do
                if item.avatar then item.avatar:release(); item.avatar = nil end
            end
            active = nil
        end
    end

    function avatars:bind(page)
        self:clear()
        if page.list ~= "chats" then return end
        local native = (not ctx.capabilities or ctx.capabilities.image_decode) and ctx.image and ctx.image.decode
        if not native and not ctx.layers then return end
        active = page
        local faces, pending, upgrades, seen = {}, {}, {}, {}
        local function add(target, field, peer, side)
            if not peer or not peer.avatar then return end
            local photo = peer.avatar
            local key = photo.id and peer.id and peers.key(peer) .. ":" .. photo.id
            local face = {target=target,field=field,peer=peer,key=key,side=side,bytes=cache[key]}
            faces[#faces+1] = face
            if key and not seen[key] and not face.bytes and page.avatar and eligible(peer,page.dc) then
                local queue = photo.stripped and upgrades or pending
                -- Readers with the native decoder alone already have a
                -- thumbnail. Studio's software path also benefits from the
                -- higher resolution image when the network is idle.
                if not photo.stripped or ctx.layers then queue[#queue+1] = face end
                seen[key] = true
            end
        end
        add(page,"account_avatar",page.account,page.account_size or 48)
        for i=1,math.min(page.rows,6) do
            local item = page.actions[i]
            add(item,"avatar",item.peer,page.avatar_size or 62)
        end
        for _,face in ipairs(upgrades) do pending[#pending+1] = face end

        -- Keep six recent chats and the account header in a single atlas.
        -- Replace a page's sheet only when its new render has succeeded.
        local function render()
            local requests = {}
            for _,face in ipairs(faces) do
                local bytes = face.bytes or cache[face.key]
                local stripped = face.peer.avatar.stripped
                local image
                if native then
                    if bytes then image = decode(io,bytes,face.side) end
                    if not image then image = thumbnail(io,stripped,face.side) end
                end
                local request = {image=image, jpeg=bytes, stripped=stripped, square=true,
                    max_w=face.side,max_h=face.side}
                face.request = request
                if not image and ctx.layers and (bytes or stripped) then requests[#requests+1] = request end
            end
            if #requests>0 then require("raster").batch(ctx,requests) end
            for _,face in ipairs(faces) do
                local image = face.request.image
                if image then
                    local old = face.target[face.field]
                    if old then old:release() end
                    face.target[face.field] = image
                    if face.bytes then remember(face.key,face.bytes) end
                end
                face.request = nil
            end
        end
        render()
        -- Acknowledgements, opening a chat and new messages take priority.
        -- Combine repainting multiple new faces into one e-paper refresh.
        local pos, waits, changed = 1, 0, false
        local function step()
            timer = nil
            if active ~= page then return end
            local next_item = pending[pos]
            if not next_item or waits > 3 then
                if changed then render(); ctx:invalidate() end
                return
            end
            local accepted = page.avatar(page, next_item.peer, function(bytes)
                if active ~= page then return end
                if type(bytes) == "string" and #bytes <= limit then
                    next_item.bytes, changed = bytes, true
                end
                pos, waits = pos + 1, 0
                timer = ctx:after(100, step)
            end)
            if not accepted and active == page then
                waits = waits + 1
                timer = ctx:after(400, step)
            end
        end
        if #pending > 0 and ctx.after then timer = ctx:after(450, step) end
    end

    return avatars
end

return M
