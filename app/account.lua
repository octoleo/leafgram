-- The signed-in peer may appear in the first dialog response even without
-- a Saved Messages dialog. Never use a guessed ID or the first contact.
local peers = require("luagram.peers")
local M = {}

function M.find(index)
    for _, peer in pairs(index) do
        if peer.kind == "user" and peer.self and not (peer.unavailable or peer.minimal) then
            return peer
        end
    end
end

function M.fetch(client, done)
    client:request({_ = "users.getUsers", id = {{_ = "inputUserSelf"}}}, done, function(users)
        return M.find(peers.index({users = users}))
    end)
end

function M.title(peer)
    local name = peer and (peer.title or peer.username)
    if not name or not utf8.len(name) then return "Papergram" end
    name = name:gsub("%c", " "):match("^%s*(.-)%s*$")
    if name == "" then return "Papergram" end
    return name:sub(1, (utf8.offset(name, 129) or #name + 1) - 1)
end

return M
