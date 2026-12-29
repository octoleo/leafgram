-- Offline fixtures exercise the same inbox and reading views as real dialogs.
-- There is deliberately no network adapter in this module.
local M = {}
local anna = {kind = "user", id = "1", title = "Anna"}
local hikers = {kind = "chat", id = "2", title = "Weekend walks"}
local books = {kind = "channel", id = "3", title = "The reading room", broadcast = true}
local messages = {
    [anna] = {
        {id = 3, from = anna, kind = "text", text = "I kept your place in the book. Look for the pressed leaf on page 47."},
        {id = 2, outgoing = true, kind = "text", text = "I left my bookmark on the train again."},
        {id = 1, from = anna, kind = "photo", text = "The first jacaranda flowers of spring."},
    },
    [hikers] = {
        {id = 2, from = anna, kind = "text", text = "Meet at the trailhead at six? We should catch the sunrise over Windhoek."},
        {id = 1, from = {title = "Sam"}, kind = "voice", text = "Trail update"},
    },
    [books] = {
        {id = 1, kind = "text", text = "A question for this week’s reading circle\n\nWhich book have you read twice and understood differently the second time?"},
    },
}

function M.dialogs()
    return {items = {{peer = anna, unread = 1}, {peer = hikers, unread = 2}, {peer = books, unread = 1}}}
end

function M.history(peer)
    return {items = messages[peer]}
end

return M
