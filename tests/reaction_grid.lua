-- Walk the full standard picker using the real glyph lookup and page input.
-- Mock the canvas to assert bounds and verify hit targets at the glyphs.
local emoji, R = require("emoji"), require("reactions")
local tl = require("luagram.tl")
local profiles = {
    {480,800}, {480,800,keys=true}, {552,768}, {758,1024},
    {1080,1440,left=11,top=20,right=23,bottom=29},
}
local function scene(profile)
    local w,h=profile[1],profile[2]
    local left,top,right,bottom=profile.left or 0,profile.top or 0,w-(profile.right or 0),h-(profile.bottom or 0)
    local function font(n)
        return {line_height=n, measure=function(_,s) return utf8.len(s)*n//2 end}
    end
    local ctx={screen={width=w,height=h,occlusion=profile}, input={pointer=not profile.keys},
        fonts={large=font(34),small=font(22),medium=font(26)},invalidate=function() end,
        package={image=function(_,name) return name end}}
    emoji.init(ctx)
    local g, current, selection, backed = {},nil,nil,false
    local ui=require("screen").new(ctx)
    local function bounds(x,y,a,b)
        assert(x>=left and y>=top and a>0 and b>0 and x+a<=right and y+b<=bottom)
    end
    function g:clear() self.icons={} self.labels={} end
    function g:rect(x,y,a,b) bounds(x,y,a,b) end
    function g:line(x,y,xx,yy) bounds(x,y,1,1) bounds(xx,yy,1,1) end
    function g:polyline(points)
        for i=1,#points,2 do bounds(points[i],points[i+1],1,1) end
    end
    function g:image(asset,x,y,opts)
        bounds(x,y,opts.w,opts.h)
        assert(opts.w >= 24 and opts.h >= 24)
        local s=opts.src
        self.icons[#self.icons+1]={x=x+opts.w//2,y=y+opts.h//2,id=asset..":"..s.x..":"..s.y}
    end
    function g:text_box(x,y,a,b,s)
        bounds(x,y,a,b)
        self.labels[s]=true
    end
    local function back() backed=true end
    local function send(entry) selection=entry end
    local function event(t)
        t.phase="up"
        assert(ui:input(t))
    end
    local function key(k) event({type="key",key=k}) end
    local function tap(x,y) event({type="pointer",gesture="tap",x=x,y=y}) end
    local function next_page() event({type="pointer",gesture="swipe_up"}) end
    local client={}
    function client:actions() return require("luagram.actions").new(self) end
    function client:request(q,cb)
        local cmd=tl.decode(tl.encode(q))
        assert(cmd._=="messages.sendReaction")
        selection=cmd.reaction[1]
    end
    local function open()
        selection=nil
        R.open(ctx,ui,client,function(_,start,done) start(done) end,
            {id=8,peer={kind="user",id="4",hash="999"}}, back)
        ui:draw(g)
    end
    open()
    local early=#g.icons
    assert(early>=42 and early<=73,early)
    local seen={}
    local function collect()
        for _,p in ipairs(g.icons) do
            assert(not seen[p.id],"duplicate glyph "..p.id)
            seen[p.id]=true
        end
    end
    collect()
    if early<73 then
        assert(g.labels["1 / 2"])
        tap(right-34,bottom-36)
        ui:draw(g)
        assert(g.labels["2 / 2"])
        collect()
        assert(early+#g.icons==73,"missing reactions")
        tap(left+32,bottom-36)
        ui:draw(g)
        assert(g.labels["1 / 2"])
    end
    -- Every visible glyph center should target that same reaction.
    local entries={}
    for i=1,73 do entries[i]={label="👍",enabled=true,index=i} end
    local picker=require("reaction_picker").new(ctx,ui,back,send)
    picker.show(entries)
    ui:draw(g)
    local index=0
    local function all()
        for _,p in ipairs(g.icons) do
            index=index+1
            tap(p.x,p.y)
            assert(selection.index==index,"wrong target")
        end
    end
    all()
    if early<73 then next_page() ui:draw(g) all() end
    assert(index==73)
    key("right") key("ok")
    assert(selection.index==1)
    key("left") key("ok")
    assert(selection.index==73)
    key("up") key("down") key("ok")
    assert(selection.index==73)
    tap(left+26,top+34)
    assert(backed)
    open()
    key("left") key("ok")
    assert(selection.emoticon=="😡")
    print(("Compact reactions %dx%d (%s): %d visible, 73 glyphs and hit targets passed"):format(w,h,
        profile.keys and "keys" or "touch",early))
end
for _,profile in ipairs(profiles) do scene(profile) end
