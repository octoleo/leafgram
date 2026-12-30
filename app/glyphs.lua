-- Consistent line icons in a 24-unit square. Each stroke is an open path
-- or a circle, with the same visual weight in menus and navigation bars.
local paths = {
    more = {{5,8,12,15,19,8}},
    first = {{5,16,12,9,19,16},{5,4,19,4}},
    back = {{15,4,7,12,15,20}},
    next = {{9,5,16,12,9,19}},
    up = {{5,15,12,8,19,15}},
    down = {{5,9,12,16,19,9}},
    refresh = {{21,4,21,10,15,10},{21,10,19,6,15,3,10,3,6,5,3,9,3,14,5,18,9,21,14,21,18,19,20,16}},
    settings = {{3,6,6,6},{12,6,21,6},{9,6,3},{3,17,12,17},{18,17,21,17},{15,17,3}},
    scroll = {{3,7,7,3,11,7},{7,3,7,20},{13,17,17,21,21,17},{17,4,17,21}},
    standby = {{10,2,7,4,4,7,3,11,4,16,8,20,13,21,17,20,20,17,21,14,17,15,13,14,10,11,9,7,10,2}},
    lock = {{5,10,19,10,19,21,5,21,5,10},{8,10,8,6,9,4,11,3,13,3,15,4,16,6,16,10},{12,14,12,17}},
    forget = {{11,4,4,4,4,20,11,20},{10,12,22,12},{17,7,22,12,17,17}},
    network = {{2,8,6,5,10,4,14,4,18,5,22,8},{5,12,9,9,15,9,19,12},{8,16,11,14,13,14,16,16},{12,20,1}},
    plane = {{2,11,22,3,17,21,10,15,2,11},{10,15,22,3},{10,15,10,20,13,18}},
    send = {{5,11,12,4,19,11},{12,4,12,20}},
    reply = {{9,4,2,11,9,18},{2,11,14,11,19,14,21,19}},
    delete = {{3,6,21,6},{9,6,9,3,15,3,15,6},{6,6,7,21,17,21,18,6},{10,10,10,17},{14,10,14,17}},
    reaction = {{12,12,10},{8,10,1},{16,10,1},{7,14,9,16,12,17,15,16,17,14}},
    photo = {{2,4,22,4,22,20,2,20,2,4},{2,16,8,10,16,18},{14,16,18,12,22,16},{15,9,1}},
    link = {{10,5,4,5,4,20,19,20,19,14},{10,14,21,3},{14,3,21,3,21,10}},
}

return function(g, name, cx, cy, size, color)
    if not paths[name] or not g.polyline then return end
    local style = {line_width = math.max(2, size // 12), color = color or 15}
    local function scale(v) return ((v - 12) * size + 12) // 24 end
    for _, p in ipairs(paths[name]) do
        if #p == 3 then
            if g.circle then g:circle(cx + scale(p[1]), cy + scale(p[2]), math.max(1, size * p[3] // 24), style) end
        else
            local points = {}
            for i = 1, #p, 2 do
                points[i], points[i+1] = cx + scale(p[i]), cy + scale(p[i+1])
            end
            g:polyline(points, style)
        end
    end
end
