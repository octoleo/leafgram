# Link a trusted reader

Use a dedicated Telegram test account and a physical reader that you control. The Studio simulator is for sample chats only. Never upload a transfer file, unlock code, account session, password, API hash, or photograph of a live login QR to Studio, GitHub, chat or a support ticket. The transfer file can become a working Telegram session after the phone approves it.

## Prepare the reader

Install the tested LeafGram build on compatible Gancao firmware with XTApp API 2.40 or later. Set the time and save a working Wi-Fi network. Open LeafGram once, then exit it. This creates the reader's `/AppFiles/octoleo.leafgram/` folder. Without an encrypted transfer or saved session, the app offers **Open preview** and cannot contact a live account.

Use the maintainer's own Telegram application registration from [my.telegram.org](https://my.telegram.org/apps). A single registration identifies this app. Each reader needs its own fresh transport keys. Never reuse a transfer file, a LuaGram CI session or a desktop session.

## Run on Ubuntu

From a checkout of this branch, run the following in a private terminal. The helper installs its Python dependencies in a local virtual environment. No Lua compiler is required for pairing.

```bash
sudo apt-get update
sudo apt-get install -y python3-venv
tools/pair
```

Enter the app ID and API hash at the masked prompts. The helper connects to Telegram with Telethon and generates an independent signed-out connection key for each production data center. It writes one encrypted `leafgram.dev` in a private directory under your home folder and prints a random unlock code once. Save the code in your password manager, separate from the file. Keep this terminal open.

1. Mount the reader over USB. Copy just `leafgram.dev` into `/AppFiles/octoleo.leafgram/` on the reader. If the firmware assigned a different app ID, use that app’s folder. Keep the original private copy on your computer until Chats opens. Eject and unplug the reader.
2. Open LeafGram, choose **Link with Telegram** and enter the generated code. In Telegram on your phone, open **Settings → Devices → Link Desktop Device**. Check the device and scan the reader’s QR. The code refreshes on expiry.
3. If Chats opens directly, skip to step 4. If the reader says **Finish on your computer**, leave it on that screen. Type the displayed data center number into the waiting terminal. Re-enter the unlock code, then the Telegram two-step verification password at the masked prompt. The helper uses Telethon's SRP implementation. Wait for **Helper disconnected** before pressing **Continue** on the reader. It verifies your identity with Telegram. Keep two-step verification enabled.
4. Confirm your real chats appear. Type `done` in the terminal to delete the local transfer. Check that the copy on the reader disappeared as well. Remove any additional copies. On the next launch, choose **Unlock chats** and enter the same unlock code. A valid saved session needs no new QR.

With an already mounted reader you can pass the mount root to `tools/pair`. It copies and verifies the transfer without replacing an existing file. If you need to pause, enter `quit` and use the printed private folder to resume. Run `tools/confirm --help` with the virtual environment activated for the syntax. Never use the helper and the reader on the same key simultaneously.

## Verify messaging

Open a private chat with a second test account. Have that account send a distinctive message, then watch the newest screen for a refresh. Reply to it from the reader and confirm both the message and the reply target on the other account. Check Saved Messages, a writable group and an older page of history. Restart the reader and verify that the session restores. Check Telegram **Devices** for the new authorization. A live broadcast channel is not a writable group.

## Recovery

- **Open preview** after copying the file usually means the file is in the wrong app folder, has an added filename extension or the reader needs to reopen the app.
- A wrong unlock code never replaces the saved session. A lost code cannot be recovered. Revoke the reader in Telegram **Devices** before removing its local data.
- A rejected password can be retried from the terminal. Respect any Telegram wait. If the reader slept during the handoff, reopen it with the same transfer and code. Select **Continue** only after the helper has disconnected.
- For an expired or duplicate key, an interrupted setup, a failed vault write or an unexpected device listed in Telegram, revoke the authorization first. Remove the old private transfer copies, then prepare fresh keys. Check free storage and Wi-Fi before retrying.
- **Forget this reader** removes the local session only. Revoke it on Telegram separately. A transfer in AppFiles can survive uninstall.

## Current limits

This is private test provisioning. A regular end user should not need an API registration. This build still needs a computer to prepare each reader, and to finish a password challenge when required. Chat traffic after setup goes directly from LeafGram to Telegram over HTTPS. No desktop process, proxy or account service stays running. The supplied provider cannot unlock the vault during sleep. Verify both authentication paths on real readers before distribution.
