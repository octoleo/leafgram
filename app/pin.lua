-- Foreground PIN navigation. The keypad drops its callbacks on every exit.
-- The first entry survives only inside the confirmation callback.
local tr = require("i18n").tr
local vault = require("vault")
local keypad = require("keypad")
local M = {}

local function unavailable(ui, back, reason)
    local clock = reason == "invalid_clock"
    ui:show({title = clock and tr("Check the clock") or tr("PIN unavailable"), back = back,
        body = clock and tr("Set the reader’s date and time and try again.")
            or tr("Check reader storage and try again."),
        actions = {{text = tr("Back"), run = back}}})
end

-- All existing-PIN prompts use the same persistent throttle in the vault.
local function challenge(ctx, ui, key, back, success, editing)
    local verify = editing and vault.authorize_pin or vault.load
    local function prompt(hint)
        keypad.open(ctx, ui, {
            title = editing and tr("Current PIN") or tr("Enter PIN"),
            hint = hint or (editing and tr("Enter your current PIN.") or tr("Enter your PIN to open chats.")),
            submit = editing and tr("Continue") or tr("Unlock"),
            back = back,
            done = function(digits)
                local value, reason, wait = verify(ctx, key, digits)
                if value then return success(value) end
                if reason == "incorrect_pin" then return prompt(tr("Incorrect PIN. Try again.")) end
                if reason == "pin_wait" then return prompt(tr("Try again in {seconds} s.", {seconds=wait})) end
                unavailable(ui, back, reason)
            end,
        })
    end
    prompt()
end

function M.unlock(ctx, ui, key, back, success)
    challenge(ctx, ui, key, back, success, false)
end

function M.settings(ctx, ui, key, back, on_saved)
    local enabled = vault.has_pin(ctx)
    local function save(edit, digits)
        -- A PIN must never leave an old preview on the system dashboard.
        if digits and not enabled then
            if not require("dashboard").clear(ctx) then return unavailable(ui, back) end
            if ctx.state and ctx.state.widgetPreview then
                ctx.state.widgetPreview = nil
                if not ctx:save_state() then return unavailable(ui, back) end
            end
        end
        if not edit(digits) then return unavailable(ui, back) end
        if on_saved then return on_saved() end
        local title = digits and (enabled and tr("PIN changed") or tr("PIN enabled")) or tr("PIN removed")
        ui:show({title=title, back=back, actions={{text=tr("Back"), run=back}}})
    end
    local function setup(edit)
        local function choose(hint)
            keypad.open(ctx, ui, {
                title = enabled and tr("New PIN") or tr("Set PIN"),
                hint = hint or tr("Use 4 to 12 digits."),
                submit = tr("Continue"), back = back,
                done = function(first)
                    keypad.open(ctx, ui, {
                        title = tr("Confirm PIN"), hint = tr("Enter the same PIN again."),
                        submit = tr("Save"), back = function() choose() end,
                        done = function(second)
                            if first ~= second then return choose(tr("PINs do not match. Try again.")) end
                            save(edit, second)
                        end,
                    })
                end,
            })
        end
        choose()
    end
    if not enabled then
        local edit, reason = vault.authorize_pin(ctx, key)
        if not edit then return unavailable(ui, back, reason) end
        return setup(edit)
    end
    local function change()
        challenge(ctx, ui, key, back, setup, true)
    end
    local function remove()
        challenge(ctx, ui, key, back, function(edit)
            ui:show({title=tr("Remove PIN?"), body=tr("You will no longer need a PIN to open chats."),
                back=back, actions={{text=tr("Cancel"), run=back},
                {text=tr("Remove PIN"), run=function() save(edit, nil) end}}})
        end, true)
    end
    ui:show({title=tr("App PIN"), back=back, menu=true, settings=true, actions={
        {text=tr("Change PIN"), icon="pin", run=change},
        {text=tr("Remove PIN"), icon="delete", run=remove},
        {text=tr("Back"), icon="back", run=back},
    }})
end

-- Only the explicit Exit action may offer setup. Declining is a local
-- preference. It never disables PIN verification on a protected vault.
function M.lock(ctx, ui, key, back, close)
    if not key or ctx.state.pinOfferDeclined or vault.has_pin(ctx) then
        return close()
    end
    local function decline()
        ctx.state.pinOfferDeclined = true
        -- Close even if storage failed. Warn only after discarding the inbox.
        local saved = ctx:save_state()
        close()
        if not saved then
            ui:show({title=tr("Could not save update"), body=tr("Check reader storage and try again."),
                back=close, actions={{text=tr("Back"), run=close}}})
        end
    end
    ui:show({title=tr("Set a PIN?"), back=back,
        body=tr("A PIN protects chats on this reader only. It is separate from your Telegram password."),
        actions={
            {text=tr("Set PIN"), run=function() M.settings(ctx, ui, key, back, close) end},
            {text=tr("No, exit without a PIN"), run=decline},
            {text=tr("Cancel"), run=back},
        }})
end

return M
