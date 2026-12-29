-- One installable reader package. Studio and unprovisioned readers stay
-- offline until an encrypted file is placed on that specific reader.
local M = {}

function M.available(ctx, saved)
    if saved then return true end
    if not ctx.files or not ctx.files.size then return false end
    local size = ctx.files:size("leafgram.dev")
    return type(size) == "number" and size > 0
end

function M.open(ctx, saved, done)
    if not M.available(ctx, saved) then return done(nil, "setup_required") end
    return require("pair").open(ctx, saved, function(access, reason)
        if access and access.login then
            access.login.computer = true
            local pending = ctx.state.pending_link
            if type(pending) == "table" and pending.transfer == access.transfer then
                access.login.pending = pending.dc
            end
        end
        done(access, reason)
    end)
end

-- Never persist the unlock code or unlock a session while unattended.
function M.unlock_key()
    return nil, "no_keystore"
end

return M
