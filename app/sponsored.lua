-- Channel sponsors live after the newest post. Cache per account for five
-- minutes. Never send a view on fetch or count a click on a mere scroll.
local tr = require("i18n").tr
local emoji = require("emoji")
local layout = require("layout")
local M = {}

function M.new(ctx, ui, client)
    local manager, cache, run = {}, {}
    local function now() return ctx.clock:now().epoch_sec or 0 end

    function manager:load(thread, peer, request)
        run = request
        if not client.sponsors then return end
        local n = 0
        for key, entry in pairs(cache) do
            if entry.expires <= now() then cache[key] = nil else n = n + 1 end
        end
        if cache[peer.id] then return end
        if n >= 12 then cache[next(cache)] = nil end
        run(thread, function(done) client:sponsors():list(peer, done) end, function(result)
            if result then
                cache[peer.id] = {expires = now() + 300, list = result.messages or {}, viewed = {}}
                if ui:active(thread) and #cache[peer.id].list > 0 then ctx:invalidate() end
            end
        end)
    end

    function manager:label(peer)
        local entry = cache[peer.id]
        local item = entry and entry.list[1]
        if item and entry.expires > now() then
            return item.recommended and tr("Recommended") or tr("Sponsored")
        end
    end

    function manager:open(thread, peer)
        local entry = cache[peer.id]
        if not self:label(peer) then return false end
        local function leave() ui:show(thread) end
        local function notice(title, text, back)
            ui:show({title = title, body = text, back = back, actions = {{text = tr("Back"), run = back}}})
        end

        local function show(index, at)
            local item = entry.list[index]
            local function back() show(index, at) end
            if not item or entry.expires <= now() then return leave() end
            local function report(option)
                local waiting = ui:show({title = tr("Loading…"), back = back})
                run(waiting, function(done) client:sponsors():report(item, option, done) end, function(result)
                    if not ui:active(waiting) then return end
                    if not result then return notice(tr("Report"), tr("Could not load"), back) end
                    if not result.options then
                        if result._ == "channels.sponsoredMessageReportResultAdsHidden" then entry.list = {}
                        else table.remove(entry.list, index) end
                        return leave()
                    end
                    local function choose(start)
                        local choices = {}
                        for i = start, math.min(start + 5, #result.options) do
                            local choice = result.options[i]
                            choices[#choices+1] = {text = choice.text, run = function() report(choice.option) end}
                        end
                        if #result.options >= start+6 then
                            choices[#choices+1] = {text = tr("More"), run = function() choose(start+6) end}
                        end
                        choices[#choices+1] = {text = tr("Back"), run = back}
                        ui:show({title = result.title, back = back, actions = choices})
                    end
                    choose(1)
                end)
            end
            local function scan()
                if not item.url:match("^https://") and not item.url:match("^tg://") then
                    return notice(tr("Link address"), item.url, back)
                end
                local qr = ctx.qr:encode(item.url, {size = 288})
                if not qr then return notice(tr("Link address"), item.url, back) end
                local link = ui:show({title = tr("Link address"), body = item.url, qr = qr, back = back,
                    actions = {{text = tr("Back"), run = back}}})
                run(link, function(done) client:sponsors():click(item, done) end, function() end)
            end

            local buttons = {}
            local function add(text, fn) buttons[#buttons+1] = {text = text, run = fn} end
            add(item.button_text ~= "" and item.button_text or tr("Open link"), scan)
            if item.sponsor_info or item.additional_info then
                add(tr("Sponsor info"), function()
                    notice(tr("Sponsor info"), (item.sponsor_info or "") .. "\n" .. (item.additional_info or ""), back)
                end)
            end
            if item.can_report then add(tr("Report"), function() report("") end) end
            local f = layout.new(ctx)
            local content = item.title .. "\n\n" .. item.message
            local h = f.h - 204 - (#buttons + 2) * math.min(100, f.h * 76 // 800)
            local _, _, used = emoji.layout(ctx.fonts.medium, content:sub(at), f.w-48, h, {line_gap=5, wrap="word"})
            if not used or used < 1 then return leave() end
            local final = at + used > #content
            if not final then add(tr("More"), function() show(index, at + used) end)
            elseif index < #entry.list then add(tr("More"), function() show(index+1, 1) end) end
            add(tr("Back"), leave)
            local ad = ui:show({title = item.recommended and tr("Recommended") or tr("Sponsored"),
                body = content:sub(at, at + used - 1), actions = buttons, back = leave})
            if final and not entry.viewed[item.random_id] then
                ad.on_drawn = function()
                    ctx:after(1, function()
                        if not ui:active(ad) or entry.viewed[item.random_id] then return end
                        entry.viewed[item.random_id] = true
                        run(ad, function(done) client:sponsors():view(item, done) end, function(ok)
                            if not ok then entry.viewed[item.random_id] = nil end
                        end)
                    end)
                end
            end
        end
        show(1, 1)
        return true
    end
    return manager
end
return M
