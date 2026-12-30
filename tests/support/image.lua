-- Synthetic gradients only. tools/check unpacks the independent reference
-- samples produced by tests/fixtures/make-images outside the reader app.
return function(path)
    local file = assert(io.open("dist/image-fixtures/" .. path, "rb"))
    local bytes = assert(file:read("a"))
    file:close()
    return bytes
end
