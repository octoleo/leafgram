"""Prepare a fresh, signed-out transport for a single trusted development reader."""

import argparse
import asyncio
import getpass
import hashlib
import logging
import os
from pathlib import Path
import re
import secrets
import struct
import sys
import warnings

from cryptography.hazmat.primitives.ciphers.aead import AESGCM


def credentials(terminal):
    """Fail closed if the terminal cannot suppress echo."""
    with warnings.catch_warnings():
        warnings.simplefilter("error", getpass.GetPassWarning)
        app_id = getpass.getpass("Telegram API ID  ", stream=terminal)
        app_hash = getpass.getpass("Telegram API hash  ", stream=terminal)
    if not re.fullmatch(r"[0-9]{1,10}", app_id) or not 0 < int(app_id) <= 0x7FFFFFFF:
        raise ValueError("invalid API ID")
    if not re.fullmatch(r"[a-fA-F0-9]{32}", app_hash):
        raise ValueError("invalid API hash")
    return int(app_id), app_hash


async def transport(app_id, app_hash, dc=None):
    """Connect without logging in. An explicit DC change gets a separate fresh key."""
    from telethon import TelegramClient, functions
    from telethon.sessions import MemorySession

    endpoint = None
    while True:
        session = MemorySession()
        if endpoint is not None:
            session.set_dc(endpoint.id, endpoint.ip_address, endpoint.port)
        client = TelegramClient(
            session, app_id, app_hash, device_model="LeafGram development",
            receive_updates=False, request_retries=1, flood_sleep_threshold=0,
        )
        try:
            await client.connect()
            if dc is not None and dc != session.dc_id:
                if endpoint is not None:
                    raise RuntimeError("wrong data center")
                config = await client(functions.help.GetConfigRequest())
                target = next((item for item in config.dc_options
                               if item.id == dc and not item.media_only and not item.cdn
                               and not item.ipv6 and not item.tcpo_only and not item.secret), None)
                if config.test_mode or target is None:
                    raise RuntimeError("unavailable data center")
                endpoint = target
                continue
            key = session.auth_key.key
            if not 1 <= session.dc_id <= 5 or len(key) != 256:
                raise RuntimeError("invalid transport")
            return struct.pack("<4siBB", b"LG01", app_id, session.dc_id, 0) + key
        finally:
            await client.disconnect()


def seal(raw, app_hash):
    # The reader accepts only generated 130-bit codes, never a user-selected PIN.
    code = "".join(secrets.choice("abcdefghijklmnopqrstuvwxyz234567") for _ in range(26))
    key = hashlib.sha256(b"LeafGram unlock v1:" + code.encode("ascii")).digest()
    nonce = os.urandom(12)
    body = AESGCM(key).encrypt(nonce, raw + app_hash.encode("ascii"), b"LeafGram developer LGD1")
    return b"LGD1" + nonce + body, code


def provision(directory, dc, terminal):
    if not terminal.isatty() or not sys.stdin.isatty():
        raise RuntimeError("interactive terminal required")
    path = directory / "leafgram.dev"
    if not directory.is_dir():
        raise NotADirectoryError
    if path.exists() or path.is_symlink():
        raise FileExistsError
    app_id, app_hash = credentials(terminal)
    raw = asyncio.run(transport(app_id, app_hash, dc))
    bundle, code = seal(raw, app_hash)
    # Exclusive creation also protects against a symlink appearing during setup.
    fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
    try:
        with os.fdopen(fd, "wb") as output:
            output.write(bundle)
    except BaseException:
        path.unlink(missing_ok=True)
        raise
    print("Saved leafgram.dev for one trusted reader. Keep it private.", file=terminal)
    print("Store this unlock code separately. It will only appear once.", file=terminal)
    print(code, file=terminal, flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path, help="Existing private output directory")
    parser.add_argument("--dc", type=int, choices=range(1, 6), help="Telegram data center")
    args = parser.parse_args()
    logging.disable(logging.CRITICAL)
    try:
        with open("/dev/tty", "w", encoding="ascii") as terminal:
            provision(args.directory, args.dc, terminal)
    except FileExistsError:
        sys.exit("Refusing to replace leafgram.dev. Choose a different directory.")
    except (Exception, KeyboardInterrupt) as exc:
        # API exceptions may include sensitive input. Never echo their messages.
        sys.exit(f"Setup stopped ({type(exc).__name__}). Check terminal, directory and credentials.")


if __name__ == "__main__":
    main()
