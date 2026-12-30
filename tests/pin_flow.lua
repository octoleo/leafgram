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
-- The offer belongs to an explicit Lock action, never Telegram sign-in.
local locks, persisted = 0, false
ctx.state = {}
function ctx:save_state()
    if self.full then return nil end
    persisted = self.state.pinOfferDeclined
    return true
end
local function close() locks = locks+1; page = nil end
local function lock() pin.lock(ctx, ui, key, back, close) end
lock()
assert(page.title == "Set a PIN?")
select_action("Cancel")
assert(not page and locks == 0 and not persisted)
lock()
select_action("Set PIN")
enter("Set PIN", "0042")
enter("Confirm PIN", "0042")
assert(locks == 1 and not page and saved == "0042")
lock()
assert(locks == 2 and not page)
pin.settings(ctx, ui, key, back)
select_action("Remove PIN")
enter("Current PIN", "0042")
select_action("Remove PIN")
lock()
select_action("No, exit without a PIN")
assert(locks == 3 and not page and persisted)
ctx.state = {pinOfferDeclined = persisted}
lock()
assert(locks == 4 and not page and not saved)
pin.settings(ctx, ui, key, back)
enter("Set PIN", "0987")
enter("Confirm PIN", "0987")
assert(saved == "0987")
lock()
assert(locks == 5 and not page)
assert(not vault.load(ctx, key))
ctx.full, ctx.state, saved = true, {}, nil
lock()
select_action("No, exit without a PIN")
assert(locks == 6 and page.title == "Could not save update")
print("PIN setup, confirmation mismatch, unlock, change and removal prompts passed")

-- Do not enable the PIN while a previous preview could still be visible.
ctx.full = false
ctx.state.widgetPreview = true
ctx.widget = {publish=function() error("published during PIN setup") end}
local safe = false
function ctx.widget:clear(id)
    assert(id == "latest" and not saved)
    return safe
end
local function setup()
    pin.settings(ctx, ui, key, back)
    enter("Set PIN", "0032")
    enter("Confirm PIN", "0032")
end
setup()
assert(not saved and page.title=="PIN unavailable")
safe = true
setup()
assert(saved=="0032" and not ctx.state.widgetPreview)
