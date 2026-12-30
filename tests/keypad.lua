-- Use real page routing and hit the controls at their painted positions.
local screen, keypad = require("screen"), require("keypad")
local profiles = {
    {480, 800}, {480, 800, keys=true}, {552, 768}, {758, 1024},
    {1080, 1440, edge={left=11, right=23, top=20, bottom=29}},
}

local function check(profile)
    local w, h, edge = profile[1], profile[2], profile.edge or {}
    local small, large = {line_height=24}, {line_height=40}
    function small:measure(text) return utf8.len(text)*12 end
    function large:measure(text) return utf8.len(text)*24 end
    local ctx = {
        screen={width=w,height=h,occlusion=edge},
        input={pointer=not profile.keys}, fonts={medium=small,large=large},
        invalidate=function() end,
    }
    local ui, g = screen.new(ctx), {}
    local positions, shown, dots, filled, rectangles
    local function bounds(x, y, width, height)
        assert(width>0 and height>0)
        assert(x >= (edge.left or 0) and x+width <= w-(edge.right or 0))
        assert(y >= (edge.top or 0) and y+height <= h-(edge.bottom or 0))
    end
    function g:clear()
        positions, shown, dots, filled, rectangles = {}, nil, 0, 0, {}
    end
    function g:line(x, y, xx, yy)
        bounds(x,y,1,1)
        bounds(xx,yy,1,1)
    end
    function g:polyline(points)
        for i=1,#points,2 do bounds(points[i],points[i+1],1,1) end
    end
    function g:rect(x, y, width, height)
        bounds(x,y,width,height)
        rectangles[#rectangles+1] = {x+width//2,y+height//2}
    end
    function g:circle(x, y, radius, style)
        bounds(x-radius,y-radius,radius*2+1,radius*2+1)
        if radius == 5 and style.fill then
            positions.eye = {x,y}
        elseif radius <= 7 then
            dots = dots+1
            if style.fill then filled = filled+1 end
        end
    end
    function g:text_box(x, y, width, height, text)
        bounds(x,y,width,height)
        if text:match("^%d%d+") then shown = text
        else positions[text] = {x+width//2,y+height//2} end
    end
    local submitted, cancelled = {}, 0
    local function open()
        local page = keypad.open(ctx,ui,{
            title="Title", hint="Hint", submit="Submit",
            back=function() cancelled = cancelled+1 end,
            done=function(value) submitted[#submitted+1] = value end,
        })
        ui:draw(g)
        assert(positions.Title and positions.Hint and positions.Submit)
        assert(dots==4 and filled==0 and not shown)
        return page
    end
    local function key(name, count)
        for _=1,count or 1 do
            assert(ui:input({type="key",key=name,phase="up"}))
            ui:draw(g)
        end
    end
    local function tap(name)
        local point = assert(positions[name])
        assert(ui:input({type="pointer",gesture="tap",phase="up",x=point[1],y=point[2]}))
        ui:draw(g)
    end

    if not profile.keys then
        local page = open()
        local erase = rectangles[#rectangles-1]
        assert(erase[1] == positions["9"][1] and erase[2] == positions["0"][2])
        for _, n in ipairs({"0","0","4"}) do tap(n) end
        tap("Submit")
        assert(not shown and filled==3 and #submitted==0)
        tap("5")
        assert(filled==4 and not shown)
        tap("eye")
        assert(shown=="0045" and dots==0)
        tap("eye")
        assert(not shown and filled==4)
        tap("eye")
        page.mask()
        ui:draw(g)
        assert(not shown and filled==4)
        positions.erase = erase
        tap("erase")
        for n=1,9 do tap(tostring(n)) end
        tap("0")
        assert(not shown and filled==12)
        tap("eye")
        assert(shown=="004123456789")
        tap("Submit")
        assert(#submitted==1 and submitted[1]=="004123456789" and not shown)
        page.back()
        assert(not page.input({type="key",key="ok"}) and cancelled==0)
        open()
        positions.back = {(edge.left or 0)+32,(edge.top or 0)+34}
        tap("back")
        assert(cancelled==1)
    end

    submitted, cancelled = {}, 0
    local page = open()
    for _=1,4 do key("ok"); key("down") end
    assert(not shown and filled==4)
    key("down",6)
    key("ok") -- erase
    assert(filled==3)
    key("up")
    key("ok") -- zero
    key("down",4)
    key("ok") -- reveal
    assert(shown=="1230")
    key("up",2)
    key("ok") -- submit
    assert(#submitted==1 and submitted[1]=="1230" and not shown)
    page.back()
    assert(cancelled==0)
    open()
    key("up",2)
    key("ok") -- back without a dedicated back key
    assert(cancelled==1)
    page = open()
    key("right")
    key("ok",4)
    key("left",2)
    key("ok")
    assert(shown=="2222")
    key("back")
    assert(cancelled==2 and not shown)
    local stale = open()
    page = open()
    stale.back()
    assert(not stale.input({type="key",key="ok"}))
    page.clear()
    page.back()
    assert(not page.input({type="key",key="ok"}) and cancelled==2)
end

for _, profile in ipairs(profiles) do check(profile) end
print("PIN keypad masking, reveal, leading zeros, length, navigation and dismissal passed")
