-- Private developer preview only. This file replaces the public provider
-- exclusively in the opt-in Studio build. No filled values are bundled.
-- A tap pad avoids dependence on the browser's configuration dialog.
local screen = require("screen")
local M = {}
local cached
-- Optional values injected into this private copy by Studio. The tap pad
-- works when the web form is unavailable and all fields are empty.
local configured_id = "__APP_CONFIG_LEAFGRAM_API_ID__"
local configured_hash = "__APP_CONFIG_LEAFGRAM_API_HASH__"
local configured_key = "__APP_CONFIG_LEAFGRAM_VAULT_KEY__"

local function unhex(s)
    return (s:gsub("..", function(pair) return string.char(tonumber(pair, 16)) end))
end

function M.open(ctx, saved, done, page)
    if ctx.lock then return done(nil, "inactive") end
    if cached and not saved then return done(cached) end
    if saved and cached and cached.key then return done({key=cached.key}) end
    local f = require("layout").new(ctx)
    local input, controls, active, index, focus = {"","",""}, {}, true, saved and 3 or 1, 1
    local id = tonumber(configured_id)
    if math.type(id) == "integer" and id > 0 and id <= 0x7fffffff then input[1] = tostring(id) end
    if #configured_hash == 32 and configured_hash:match("^%x+$") then input[2] = configured_hash:lower() end
    if #configured_key == 64 and configured_key:match("^%x+$") and not configured_key:match("^0+$") then
        input[3] = configured_key:lower()
    end
    if saved and input[3] ~= "" then return done({key=unhex(input[3])}) end
    if not saved and input[1] ~= "" and input[2] ~= "" then
        return done({key=input[3] ~= "" and unhex(input[3]) or nil,
            login={dc=2,api_id=id,api_hash=input[2]}})
    end
    local limit = {10,32,64}
    local titles = {"Telegram app ID", "Telegram app hash", "Session key"}
    local job = {}
    local function finish(access, err)
        if not active then return end
        active, input = false, nil
        page.draw, page.input = nil, nil
        done(access, err)
    end
    function job:cancel()
        active, input = false, nil
        page.draw, page.input = nil, nil
    end
    local note
    local function move(delta)
        index, focus, note = index + delta, 1, nil
    end
    local function accept()
        local value = input[index]
        if index == 1 then
            local id = tonumber(value)
            if math.type(id) ~= "integer" or id <= 0 or id > 0x7fffffff or value:sub(1,1)=="0" then
                note = "Enter your numeric Telegram app ID."
            else move(1) end
        elseif index == 2 then
            if #value ~= 32 then note = "The app hash needs 32 characters."
            else move(1) end
        elseif value ~= "" and (#value ~= 64 or value:match("^0+$")) or saved and value == "" then
            note = "Enter all 64 characters of your key."
        else
            local key = value ~= "" and unhex(value) or nil
            if saved then return finish({key=key}) end
            local access = {key=key,login={dc=2,api_id=tonumber(input[1]),api_hash=input[2]}}
            cached = access
            finish(access)
        end
    end
    local function back()
        if index == 1 or saved then return finish(nil,"cancelled") end
        move(-1)
    end
    local function select_key(key)
        note = nil
        if key == "Back" then back()
        elseif key == "Erase" then input[index] = input[index]:sub(1,-2)
        elseif key == "Clear" then input[index] = ""
        elseif key == "Next" or key == "Sign in" or key == "Skip" or key == "Unlock" then accept()
        elseif #input[index] < limit[index] then input[index] = input[index] .. key end
        if active then ctx:invalidate() end
    end

    function page.input(ev)
        if not active then return true end
        if ev.type == "pointer" and (ev.gesture == "tap" or ev.gesture == "double_tap") then
            for _, k in ipairs(controls) do
                if screen.contains(k, ev) then select_key(k.text); return true end
            end
        elseif ev.type == "key" then
            if ev.key == "back" then select_key("Back")
            elseif ev.key == "ok" and controls[focus] then select_key(controls[focus].text)
            elseif #controls > 0 then
                local columns = index == 1 and 3 or 4
                local delta = ({left=-1, right=1, up=-columns, down=columns})[ev.key] or 0
                focus = (focus-1 + delta) % #controls + 1
                ctx:invalidate()
            end
        end
        return true
    end

    function page.draw(g)
        local fonts = ctx.fonts
        local x, y, w = f.x+22, f.y+18, f.w-44
        local function text(font, top, height, value)
            screen.line(g, font, x, top, w, height, value, {align="center"})
        end
        text(fonts.small, y, 32, "LeafGram   /   Private Studio")
        text(fonts.large, y+34, 58, titles[index])
        local value = input[index]
        local hint = {"Tap the numbers below.", "Enter the 32 hexadecimal characters.",
            saved and "Use your original session key." or "Skip to sign in without saving."}
        text(fonts.small, y+96, 40, note or hint[index])
        local masked = index == 1 and value or ("*"):rep(math.min(12,#value))
        text(fonts.medium, y+145, 52, (masked ~= "" and masked.."    " or "") .. #value.." / "..limit[index])
        local top = y+219
        local h = (f.bottom - top - 20) // 6
        controls = {}
        local function button(row,col,count,label,primary)
            local left = x + col*w//count
            local r = {x=left+4,y=top+row*h+4,w=x+(col+1)*w//count-left-8,h=h-8,text=label}
            controls[#controls+1] = r
            local chosen = ctx.input.pointer and primary or not ctx.input.pointer and #controls == focus
            g:rect(r.x,r.y,r.w,r.h,{radius=12,line_width=2,fill=chosen or false})
            screen.line(g, fonts.medium, r.x, r.y, r.w, r.h, label,
                {align="center",color=chosen and 0 or 15})
        end
        local chars = index == 1 and "123456789 0 " or "0123456789abcdef"
        local cols = index == 1 and 3 or 4
        for pos = 1, #chars do
            local key = chars:sub(pos,pos)
            if key ~= " " then button((pos-1)//cols, (pos-1)%cols, cols, key) end
        end
        button(4,0,3,"Back")
        button(4,1,3,"Clear")
        button(4,2,3,"Erase")
        button(5,0,1,index < 3 and "Next" or saved and "Unlock" or value == "" and "Skip" or "Sign in",true)
    end
    ctx:invalidate()
    return job
end

function M.unlock_key() return nil, "no_keystore" end
function M.reset() cached = nil end
return M
