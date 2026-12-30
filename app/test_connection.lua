-- Create a fresh, anonymous authorization key and prove that Telegram
-- accepts a message encrypted with it. Never export or save this key.
return function(ctx, complete)
    local adapter = require("transport").new(ctx)
    local job, active = {}, true
    local function close()
        active = false
        adapter.close()
        if ctx.device and ctx.device.keep_awake then ctx.device:keep_awake(0) end
    end
    if ctx.device and ctx.device.keep_awake then ctx.device:keep_awake(300000) end
    local task = require("luagram.authorize").check(adapter, 2, function(ok, err)
        if not active then return end
        local protocol = adapter.protocol()
        close()
        if err == "key_exchange_failed" then err = "key_unavailable" end
        if err == "ping_failed" then err = "invalid_response" end
        complete(ok, err, protocol)
    end)
    function job:cancel()
        if not active then return end
        task:cancel()
        close()
    end
    return job
end
