"""Offline developer provisioning checks. Never resolve or connect to a real server."""

import asyncio
import hashlib
import importlib.util
import io
import os
from pathlib import Path
import stat
import struct
import subprocess
import sys
import tempfile
from types import SimpleNamespace
import unittest
from unittest.mock import patch

from cryptography.exceptions import InvalidTag
from cryptography.hazmat.primitives.ciphers.aead import AESGCM

path = Path(__file__).resolve().parents[1] / "tools" / "provision.py"
spec = importlib.util.spec_from_file_location("provision", path)
tool = importlib.util.module_from_spec(spec)
spec.loader.exec_module(tool)


class Session:
    dc_id = 2

    def set_dc(self, dc, host, port):
        if (host, port) != ("main.invalid", 443):
            raise AssertionError("unexpected endpoint")
        self.dc_id = dc


class ProvisionTests(unittest.TestCase):
    def setUp(self):
        self.events = []
        events = self.events
        request = object()
        common = dict(port=443, ipv6=False, tcpo_only=False, secret=None, cdn=False)
        options = [SimpleNamespace(id=4, **common, media_only=True, ip_address="media.invalid")]
        options.extend(SimpleNamespace(id=n, **common, media_only=False, ip_address="main.invalid")
                       for n in (1, 3, 4, 5))
        config = self.config = SimpleNamespace(test_mode=False, dc_options=options)
        keys = self.keys = {n: bytes([n]) * 256 for n in range(1, 6)}

        class Client:
            def __init__(self, session, app_id, app_hash, **kwargs):
                self.session = session

            async def connect(self):
                events.append(("connect", self.session.dc_id))
                self.session.auth_key = SimpleNamespace(key=keys[self.session.dc_id])

            async def __call__(self, method):
                if method is not request:
                    raise AssertionError("unexpected RPC")
                events.append(("config", self.session.dc_id))
                return config

            async def disconnect(self):
                events.append(("disconnect", self.session.dc_id))

        functions = SimpleNamespace(help=SimpleNamespace(GetConfigRequest=lambda: request))
        modules = patch.dict(sys.modules, {
            "telethon": SimpleNamespace(TelegramClient=Client, functions=functions),
            "telethon.sessions": SimpleNamespace(MemorySession=Session),
        })
        modules.start()
        self.addCleanup(modules.stop)
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.directory = Path(directory.name)
        self.file = self.directory / "leafgram.dev"
        self.terminal = io.StringIO()
        self.terminal.isatty = lambda: True

    def test_reader_bundle(self):
        with patch.object(sys.stdin, "isatty", return_value=True), \
             patch.object(tool.getpass, "getpass", side_effect=["1234", "ab" * 16]), \
             patch.object(sys, "stdout", io.StringIO()) as out:
            tool.provision(self.directory, 4, self.terminal)
            self.assertEqual(out.getvalue(), "")
        self.assertEqual(self.events, [
            ("connect", 2), ("config", 2), ("disconnect", 2),
            ("connect", 4), ("disconnect", 4),
        ])
        self.assertEqual(list(self.directory.iterdir()), [self.file])
        self.assertEqual(stat.S_IMODE(self.file.stat().st_mode), 0o600)
        data = self.file.read_bytes()
        self.assertEqual(len(data), 330)
        self.assertEqual(data[:4], b"LGD1")
        code = self.terminal.getvalue().splitlines()[-1]
        self.assertRegex(code, r"^[a-z2-7]{26}$")
        self.assertEqual(self.terminal.getvalue().count(code), 1)
        key = hashlib.sha256(b"LeafGram unlock v1:" + code.encode("ascii")).digest()
        aad = b"LeafGram developer LGD1"
        raw = AESGCM(key).decrypt(data[4:16], data[16:], aad)
        header = struct.pack("<4siBB", b"LG01", 1234, 4, 0)
        self.assertEqual(raw, header + b"\x04" * 256 + b"ab" * 16)
        self.assertEqual(tool.unseal(data, code), (1234, "ab" * 16, {4: self.keys[4]}))
        with self.assertRaises(InvalidTag):
            AESGCM(key).decrypt(data[4:16], data[16:], b"different format")

    def test_bootstrap_only(self):
        raw = asyncio.run(tool.transport(1, "ab" * 16, 2))
        self.assertEqual(raw[8], 2)
        self.assertEqual(self.events, [("connect", 2), ("disconnect", 2)])

    def test_multi_dc_reader_handoff(self):
        with patch.object(sys.stdin, "isatty", return_value=True), \
             patch.object(tool.getpass, "getpass", side_effect=["1234", "ab" * 16]):
            tool.provision(self.directory, None, self.terminal)
        self.assertEqual(self.events, [
            ("connect", 2), ("config", 2), ("disconnect", 2),
            ("connect", 1), ("disconnect", 1), ("connect", 3), ("disconnect", 3),
            ("connect", 4), ("disconnect", 4), ("connect", 5), ("disconnect", 5),
        ])
        data = self.file.read_bytes()
        self.assertEqual(len(data), 1394)
        self.assertEqual(data[:4], b"LGD2")
        code = self.terminal.getvalue().splitlines()[-1]
        self.assertEqual(tool.unseal(data, code.upper()), (1234, "ab" * 16, self.keys))
        key = hashlib.sha256(b"LeafGram unlock v1:" + code.encode("ascii")).digest()
        plain = AESGCM(key).decrypt(data[4:16], data[16:], b"LeafGram developer LGD2")
        subprocess.run(
            [os.environ.get("LUA", "lua"), "tests/provider.lua", "--handoff"],
            check=True, timeout=15, input=code.encode("ascii") + key + plain + data,
        )
        with self.assertRaises(InvalidTag):
            tool.unseal(data[:-1] + bytes([data[-1] ^ 1]), code)
        with self.assertRaises(ValueError):
            tool.unseal(data + b"x", code)

    def test_reject_malformed_records(self):
        valid = asyncio.run(tool.transport(1, "ab" * 16))
        for raw in (valid[:266] + valid[:-266],
                    valid[:-266] + struct.pack("<4siBB", b"LG01", 2, 5, 0) + self.keys[5],
                    valid[:-266] + struct.pack("<4siBB", b"LG01", 1, 5, 1) + self.keys[5],
                    valid[:-256] + self.keys[2], valid[:-256] + bytes(256)):
            data, code = tool.seal(raw, "ab" * 16)
            with self.assertRaises(ValueError):
                tool.unseal(data, code)
        with self.assertRaises(ValueError):
            tool.seal(valid[266:], "ab" * 16)

    def test_invalid_key_aborts_before_writing(self):
        for bad_key in (bytes(256), bytes(255), self.keys[2]):
            self.keys[3] = bad_key
            with patch.object(sys.stdin, "isatty", return_value=True), \
                 patch.object(tool.getpass, "getpass", side_effect=["1234", "ab" * 16]), \
                 self.assertRaises(RuntimeError):
                tool.provision(self.directory, None, self.terminal)
            self.assertEqual(self.events[-1], ("disconnect", 3))
            self.assertFalse(self.file.exists())
            self.assertFalse(self.terminal.getvalue())

    def test_unknown_data_center(self):
        self.config.dc_options.pop()
        with self.assertRaises(RuntimeError):
            asyncio.run(tool.transport(1, "ab" * 16, 5))
        self.assertEqual(self.events[-1], ("disconnect", 2))
        self.config.test_mode = True
        with self.assertRaises(RuntimeError):
            asyncio.run(tool.transport(1, "ab" * 16))
        self.assertEqual(self.events[-1], ("disconnect", 2))

    def test_no_overwrite_or_redirect(self):
        with self.assertRaises(RuntimeError):
            tool.provision(self.directory, None, io.StringIO())
        self.file.write_bytes(b"keep")
        with patch.object(sys.stdin, "isatty", return_value=True), self.assertRaises(FileExistsError):
            tool.provision(self.directory, None, self.terminal)
        self.assertEqual(self.file.read_bytes(), b"keep")
        self.assertEqual(self.events, [])

    def test_reject_invalid_credentials(self):
        for app_id, app_hash in [("0", "ff" * 16), ("2147483648", "ff" * 16), ("5", "z" * 32)]:
            with patch.object(tool.getpass, "getpass", side_effect=[app_id, app_hash]), \
                 self.assertRaises(ValueError):
                tool.credentials(self.terminal)


if __name__ == "__main__":
    unittest.main()
