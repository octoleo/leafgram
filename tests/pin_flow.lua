-- Exercise the real navigation with a keypad that accepts one entry and
-- a vault that only grants an edit after verifying the current PIN.
local ctx, ui, vault, session = {}, {}, {}, {}
local key = ("K"):rep(32)
local page, saved, opened
function ui:show(next_page) page = next_page end
package.loaded.keypad = {open=function(host, screen, prompt)
    assert(host == ctx and screen == ui)
    screen:show(prompt)
end}
function vault.has_pin(host)
    assert(host == ctx)
    return saved ~= nil
end
function vault.load(host, secret, digits)
    assert(host == ctx and secret == key)
    if digits ~= saved then return nil, "incorrect_pin" end
    return session
end
function vault.authorize_pin(host, secret, digits)
    local ok, reason = vault.load(host, secret, digits)
    if not ok then return nil, reason end
    return function(value) saved = value; return true end
end
package.loaded.vault = vault
local pin = require("pin")
local function back() page = nil end
local function enter(title, digits)
    assert(page.title == title)
    local done = page.done
    page = nil
    done(digits)
end
local function select_action(text)
    for _,action in ipairs(page.actions) do
        if action.text == text then return action.run() end
    end
    error("Missing action "..text)
end

pin.settings(ctx, ui, key, back)
enter("Set PIN", "0042")
enter("Confirm PIN", "0043")
assert(not saved and page.hint == "PINs do not match. Try again.")
enter("Set PIN", "0042")
enter("Confirm PIN", "0042")
assert(saved == "0042" and page.title == "PIN enabled")
select_action("Back")
assert(not page)

pin.unlock(ctx, ui, key, back, function(value) opened = value end)
enter("Enter PIN", "0043")
assert(not opened and page.hint == "Incorrect PIN. Try again.")
enter("Enter PIN", "0042")
assert(opened == session and not page)

pin.settings(ctx, ui, key, back)
select_action("Change PIN")
enter("Current PIN", "0042")
enter("New PIN", "123456")
enter("Confirm PIN", "123456")
assert(saved == "123456" and page.title == "PIN changed")

for _,choice in ipairs({"Cancel", "Remove PIN"}) do
    pin.settings(ctx, ui, key, back)
    select_action("Remove PIN")
    enter("Current PIN", "0042")
    assert(page.hint == "Incorrect PIN. Try again.")
    enter("Current PIN", "123456")
    assert(page.title == "Remove PIN?" and saved == "123456")
    select_action(choice)
    if choice == "Cancel" then assert(not page and saved == "123456") end
end
assert(not saved and page.title == "PIN removed")
print("PIN setup, confirmation mismatch, unlock, change and removal prompts passed")
