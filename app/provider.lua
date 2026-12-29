-- Production boundary. The public preview contains no application credentials,
-- user secrets or import path. Neither private app files nor Studio configuration
-- fields can stand in for protected key storage.
local M = {preview = true}

function M.open(_, _, done)
    done(nil, "setup_required")
end

function M.unlock_key()
    return nil, "no_keystore"
end

return M
