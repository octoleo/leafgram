# Private QR test on a trusted reader

This procedure is for the maintainer with a dedicated test account. The public Studio preview is credential-free. Never distribute a prepared development file, run real login in a shared simulator or use LuaGram's CI account. Use a physical reader and a private terminal.

After the [standard build](../README.md#build-the-studio-project), prepare a separate development source directory and provision a fresh, signed-out Telegram connection.

```bash
source .venv/bin/activate
tools/bundle --development
umask 077
private_dir="$(mktemp -d "$HOME/leafgram-private.XXXXXXXX")"
python3 -I tools/provision.py "$private_dir"
printf '%s\n' "$private_dir/leafgram.dev"
```

1. Enter the maintainer's application ID and hash in the local masked prompts. The helper uses Telethon in memory and connects to Telegram without logging into any account. It prints a random unlock code once. Save it separately in a password manager. The encrypted file contains a fresh transport key and the app credentials. Treat it as sensitive even before authorization.
2. Use **dist/leafgram-dev/** as the source for a private test build. It replaces just the provider. Do not put the development file or code in that directory. Install the private build on your own trusted reader.
3. Move the encrypted file into `/AppFiles/octoleo.leafgram/leafgram.dev` on that reader. If Studio has assigned a different app ID, use that installed app's directory. Remove leftover copies. Never reuse this key on another reader.
4. Choose **Link with Telegram**, enter the development unlock code and scan the displayed QR with Telegram on your phone. The device requests the QR directly. Telegram may require a different data center. If so, discard the previous file and run the helper again with `--dc` followed by the requested number. This helper provisions one data center at a time. Two-step password proof is unavailable in this build.
5. After successful authentication the app removes the development file and saves an encrypted session. Confirm the transfer file is gone. Restart and choose **Unlock chats** with the same development code. Test on a dedicated chat. On completion revoke the session from Telegram's Devices screen and remove the local session and any leftover files.

The development code has 130 random bits. A domain-separated SHA-256 digest supplies the AES-GCM key. Never replace the random value with a user-selected password or PIN. Unlocking every launch is a development constraint. The intended product asks for no developer inputs.

These steps describe a test path. End-to-end authentication and secure unattended session access have yet to be qualified on physical devices.
