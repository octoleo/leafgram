-- Telegram displays this device name separately from the API registration.
return function()
    return {
        device = "Papergram Xteink", system = "XTApp",
        version = require("app_version"),
    }
end
