-- Render only recognized codes. Never display remote response bodies,
-- exceptions or request parameters as diagnostics.
local tr = require("i18n").tr
local messages = {
    no_network = "The reader reported no network.",
    timeout = "The request timed out.",
    busy = "The reader is busy. Try again.",
    transport_busy = "The reader is busy. Try again.",
    key_unavailable = "Papergram could not start a secure Telegram connection.",
    invalid_response = "The Telegram response was incomplete or invalid.",
    unexpected_response = "The Telegram response was incomplete or invalid.",
    invalid_clock = "Check the date and time on your reader.",
}

return function(reason)
    local status = type(reason) == "string" and reason:match("^http_([1-5]%d%d)$")
    if status then return tr("HTTP status {status}", {status = status}) end
    return tr(messages[reason] or "The reader could not complete the HTTPS request.")
end
