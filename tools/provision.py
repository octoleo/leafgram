"""Prepare fresh, signed-out Telegram connections for one trusted reader."""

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

DATA_CENTERS = range(1, 6)
RECORD = struct.Struct("<4siBB256s")  # LG01 without an optional server salt.
SIZES = {b"LGD1": RECORD.size, b"LGD2": RECORD.size * len(DATA_CENTERS)}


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


def endpoint_for(config, dc):
    """Select an ordinary IPv4 endpoint for Telethon's default transport."""
    if config.test_mode or dc not in DATA_CENTERS:
        raise RuntimeError("test network")
    for option in config.dc_options:
        if (option.id == dc and not option.media_only and not option.cdn
                and not option.ipv6 and not option.tcpo_only and not option.secret):
            return option
    raise RuntimeError("unavailable data center")


async def transport(app_id, app_hash, dc=None):
    """Create one new key per DC. The first record is the reader's starting DC.

    The bootstrap connection supplies Telegram's endpoint list. Each additional
    connection uses a separate in-memory session, without exporting an account.
    A single requested DC still produces a legacy one-record bundle.
    """
    from telethon import TelegramClient, functions
    from telethon.sessions import MemorySession

    if dc is not None and dc not in DATA_CENTERS:
        raise ValueError("invalid data center")
    pending, records, keys = [None], [], set()
    while pending:
        endpoint = pending.pop(0)
        session = MemorySession()
        if endpoint is not None:
            session.set_dc(endpoint.id, endpoint.ip_address, endpoint.port)
        client = TelegramClient(
            session, app_id, app_hash, device_model="LeafGram",
            receive_updates=False, request_retries=1, flood_sleep_threshold=0,
        )
        try:
            await client.connect()
            if session.dc_id not in DATA_CENTERS or (endpoint and session.dc_id != endpoint.id):
                raise RuntimeError("wrong data center")
            if endpoint is None and dc != session.dc_id:
                config = await client(functions.help.GetConfigRequest())
                targets = [dc] if dc else [n for n in DATA_CENTERS if n != session.dc_id]
                pending.extend(endpoint_for(config, target) for target in targets)
                if dc is not None:
                    continue  # The bootstrap DC was only needed for discovery.
            key = session.auth_key.key
            if len(key) != 256 or not any(key) or key in keys:
                raise RuntimeError("invalid transport")
            keys.add(key)
            records.append(RECORD.pack(b"LG01", app_id, session.dc_id, 0, key))
        finally:
            await client.disconnect()
    return b"".join(records)


def unlock_key(code):
    """Match the reader's input normalization for the generated 130-bit code."""
    code = re.sub(r"[\s-]", "", code.lower(), flags=re.ASCII)
    if not re.fullmatch(r"[a-z2-7]{26}", code):
        raise ValueError("invalid unlock code")
    return hashlib.sha256(b"LeafGram unlock v1:" + code.encode("ascii")).digest()


def seal(raw, app_hash):
    # Authenticate the bundle version too. LGD2 contains exactly five LG01
    # records and one API hash. LGD1 contains one LG01 and the same hash field.
    magic = next((tag for tag, size in SIZES.items() if len(raw) == size), None)
    if magic is None:
        raise ValueError("incomplete transport bundle")
    # The reader accepts only generated 130-bit codes, never a user-selected PIN.
    code = "".join(secrets.choice("abcdefghijklmnopqrstuvwxyz234567") for _ in range(26))
    key = unlock_key(code)
    nonce = os.urandom(12)
    body = AESGCM(key).encrypt(nonce, raw + app_hash.encode("ascii"), b"LeafGram developer " + magic)
    return magic + nonce + body, code


def unseal(data, code):
    """Return (API ID, API hash, {DC: raw key}) for a private verification step."""
    magic = data[:4]
    # Four version bytes, 12 nonce bytes, 32 API hash bytes, 16 tag bytes.
    if magic not in SIZES or len(data) != SIZES[magic] + 64:
        raise ValueError("invalid bundle")
    payload = AESGCM(unlock_key(code)).decrypt(
        data[4:16], data[16:], b"LeafGram developer " + magic
    )
    app_hash = payload[-32:].decode("ascii")
    if not re.fullmatch(r"[a-fA-F0-9]{32}", app_hash):
        raise ValueError("invalid API hash")
    keys, app_id = {}, None
    for tag, current_id, dc, test, key in RECORD.iter_unpack(payload[:-32]):
        if (tag != b"LG01" or current_id <= 0 or test or dc not in DATA_CENTERS
                or (app_id is not None and app_id != current_id)
                or dc in keys or key in keys.values() or not any(key)):
            raise ValueError("invalid transport")
        keys[dc], app_id = key, current_id
    return app_id, app_hash, keys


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
    print("Saved leafgram.dev for one trusted reader. Keep it private and delete all copies after linking.",
          file=terminal)
    print("Store this unlock code separately. It will only appear once.", file=terminal)
    print(code, file=terminal, flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path, help="Existing private output directory")
    parser.add_argument("--dc", type=int, choices=DATA_CENTERS,
                        help="Only prepare this data center. Default prepares all five for QR migration.")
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
