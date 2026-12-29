-- The host loads only the current language, with zh and en fallbacks.
-- Pass UI literals to tr, never user-supplied text, names or QR payloads.
local M = {}
local catalog

function M.init(ctx)
    catalog = ctx.i18n
end

function M.tr(phrase, params)
    if catalog then
        -- A TSV key cannot contain a literal line break. The value can use
        -- XTApp's escaped newline, which is decoded by the reader.
        local key = phrase:gsub("\n", "\\n")
        local value = catalog:t(key, params)
        if value and value ~= key then return value end
    end
    -- Offline test hosts have no resources. Keep the same named parameters
    -- as ctx.i18n:t and leave a missing placeholder intact.
    if not params then return phrase end
    return (phrase:gsub("{([%w_]+)}", function(name)
        if params[name] ~= nil then return tostring(params[name]) end
    end))
end

return M
