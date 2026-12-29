# LeafGram on Xteink

## One login for the reader

The same package runs offline when empty and switches to Telegram when paired. The maintainer registers one application and uses [the private setup tool](development.md) to prepare fresh, signed-out keys for a trusted reader. These keys are independent of the account. A QR on the reader authorizes the account. Reader users do not register their own Telegram applications.

1. **Application credentials** are required for [auth.exportLoginToken](https://core.telegram.org/method/auth.exportLoginToken). The local tool encrypts them in the transfer. Embedding secrets in a package, including through a Studio secret input, would expose them to someone who could inspect the package.
2. **Transport setup** uses an in-memory Telethon session per data center on the computer. The reader can handle a [QR migration](https://core.telegram.org/api/qr-login) without transferring a second file. A standard LGD2 transfer holds five unique connection keys. Legacy LGD1 files carry one key and cannot follow a redirection to another data center.
3. **Account authorization** is [associated with the transport key](https://core.telegram.org/api/auth). A successful scan can grant it immediately. On `SESSION_PASSWORD_NEEDED`, the reader pauses all requests and records the pending data center with the transfer's public nonce. The local helper uses Telethon's [SRP implementation](https://core.telegram.org/api/srp) on the selected key and disconnects. The reader then requires Telegram to return exactly one valid self user before sealing and reading back the vault. The app removes the unchanged transfer from the card only after this succeeds. Delete the computer copy too. A QR or local button press alone never establishes authorization.

This pairing method still requires a computer. Consumer distribution needs a trusted way to create transport keys, protect the application credentials and perform two-step verification without directing a reader owner to a terminal. Both Telegram verification branches require a live test. The checked-in tests use simulated Telegram replies.

## On the device

After login or unlock, the reader opens **Chats**. It sorts dialogs by the last message date, merging pinned chats by date too. It takes the last message preview from the existing dialogs response. It skips previews for protected chats, expiring content and live broadcasts. Each request uses the LuaGram XTApp adapter with a 64 KiB request limit and a 128 KiB response limit. The adapter checks the clock, HTTP status and incomplete replies.

The inbox shows five chats at a time. **More** or a swipe up loads the next page. **First** returns to the newest page. Conversations open on the newest message and fetch history five messages at a time. The reader keeps up to 256 page offsets in memory so it can return to newer messages without caching whole conversations. Beyond that window, the final step forward jumps to the latest page. The device font determines line breaks and how much fits. Drawing the last part of an incoming message schedules a read receipt. Telegram may mark earlier messages in that chat as read too.

Private chats and groups have a message field fixed below the conversation. On the Pro, the keyboard docks below it. The Classic uses a full-screen system picker with a short excerpt of the selected message in its title. The limit is 256 UTF-8 bytes. Confirming text saves a draft on the current screen. Only the send arrow or a separate OK sends it. Leaving the chat discards the draft. An unconfirmed send is never retried automatically. Check the conversation before sending again.

For supported media, select the message to show a QR link to Telegram. Protected and disappearing media have no links. Grayscale photo previews, live broadcast channel reading, typing updates and durable update reconciliation are future work. [Telegram's terms](https://core.telegram.org/api/terms) require sponsored messages before enabling live channel content.

The reader stores only an AES-256-GCM encrypted LuaGram session in private storage. Each write uses a new random 12-byte nonce. The unlock key stays outside the file. Saved sessions reopen without a new Telegram scan if still valid. **Forget this reader** erases local state only. Revoke the authorization separately from **Devices** on Telegram, especially after losing a reader.

## Receiving messages

The active inbox and the newest conversation page request a fresh Telegram slice every 12 seconds when idle. Requests share one queue. An unchanged response does not repaint the screen. A draft, keyboard, quote or older page suspends automatic scrolling. Errors increase the delay up to a minute, with longer Telegram flood waits honored. Revocation stops polling and offers local session removal. This is foreground refresh, without a durable update history.

## Standby

The app cannot run a permanent background process. A network-enabled lock screen starts with fresh memory on each eligible wake. After user consent, the design requests one unread count every ten minutes. The host reconnects saved Wi-Fi and powers down after drawing. Only the count, time and retry state are persisted in app state. A count can reveal activity. No message text appears on the lock screen.

The documented platform lacks a protected unattended key store. LeafGram therefore keeps standby off. The scheduler and consent paths run against simulated wakes in tests. Saving the key alongside the encrypted session would expose the account if the storage card were copied.

The host may suppress wakes below 20% battery off charge, after three consecutive connection failures or under a reading cover. The scheduler backs off after errors and respects Telegram flood waits. On unlock, opening the inbox fetches fresh dialogs. A count check cannot substitute for reconciling missed edits, reads and deletes.

## Qualification before release

- On Pro, Classic, Neo, X6 and Ultra with compatible Gancao firmware, verify the launcher, focus, touch, keyboard, clock and Wi-Fi recovery. Measure peak memory and elapsed time for a real dialogs page and a compressed response.
- On a dedicated account, verify a scan, expired code, DC migration, two-step verification, restart, revocation and removal. Exercise text replies, read status and an interrupted send. Check that errors and logs disclose no private data.
- After a secure wake provider exists, select the lock screen explicitly and observe two timed wakes, an unavailable network, backoff, low battery, opening the cover and opt-out. Measure battery drain on hardware.

See the [XTApp API contract](https://github.com/linchuanXu/xtapp-studio-mcp-intl/blob/main/knowledge/index.json), sections 1–4, 9, 14–15, 26–29 and appendix D, and [LuaGram's XTApp adapter](https://github.com/octoleo/luagram/blob/v0.1.0/docs/xtapp.md). The [private developer procedure](development.md) is for controlled testing only.
