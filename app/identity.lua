-- Telegram displays this device name separately from the API registration.
return function(on_update)
    return {
        device = "Papergram Xteink", system = "XTApp",
        version = require("app_version"), on_update = on_update,
    }
end
