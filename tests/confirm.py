"""Run the local continuation without a network, session file or real password."""
import io
from importlib.machinery import SourceFileLoader
from importlib.util import module_from_spec, spec_from_loader
from pathlib import Path
from types import SimpleNamespace
import unittest
from unittest.mock import patch

from telethon import functions, types

loader = SourceFileLoader("confirm", str(Path(__file__).resolve().parents[1] / "tools/confirm"))
helper = module_from_spec(spec_from_loader(loader.name, loader))
loader.exec_module(helper)


class Confirm(unittest.IsolatedAsyncioTestCase):
    def setUp(self):
        self.credentials = (123, "ab" * 16, {4: b"k" * 256})
        self.log = []
        self.identity = types.User(id=1, is_self=True)
        self.authenticated = False
        self.challenge = True
        self.change_key = False
        self.terminal = io.StringIO()
        factory = patch.object(helper, "TelegramClient", self.client)
        password = patch.object(helper.getpass, "getpass", return_value="test only")
        self.prompt = password.start()
        self.addCleanup(password.stop)
        factory.start()
        self.addCleanup(factory.stop)

    def client(self, session, app_id, app_hash, **options):
        self.assertIsInstance(session, helper.MemorySession)
        self.assertEqual((app_id, app_hash), self.credentials[:2])
        self.assertFalse(options["receive_updates"])
        dc = session.dc_id
        case = self

        class Client:
            async def connect(self):
                case.log.append(("connect", dc))
                if dc:
                    case.assertEqual(session.auth_key.key, b"k" * 256)
                    if case.change_key:
                        session.auth_key = None

            async def disconnect(self):
                case.log.append(("disconnect", dc))

            async def __call__(self, request):
                if isinstance(request, functions.help.GetConfigRequest):
                    option = types.DcOption(id=4, ip_address="192.0.2.1", port=443)
                    return SimpleNamespace(test_mode=False, dc_options=[option])
                case.assertIsInstance(request, functions.account.GetPasswordRequest)
                return SimpleNamespace(has_password=case.challenge, srp_id=4)

            async def get_me(self):
                return case.identity if case.authenticated else None

            async def sign_in(self, *, password):
                case.assertEqual(password, "test only")
                case.log.append(("verified", dc))
                return case.identity

        return Client()

    async def test_completed(self):
        await helper.complete(self.credentials, 4, self.terminal)
        self.assertEqual(self.log, [("connect", 0), ("disconnect", 0), ("connect", 4),
                                    ("verified", 4), ("disconnect", 4)])
        self.prompt.assert_called_once()
        self.assertFalse(self.terminal.getvalue())

    async def test_previous_success(self):
        self.authenticated = True
        await helper.complete(self.credentials, 4, self.terminal)
        self.prompt.assert_not_called()

    async def test_refuse_changed_key(self):
        self.change_key = True
        with self.assertRaises(RuntimeError):
            await helper.complete(self.credentials, 4, self.terminal)
        self.prompt.assert_not_called()
        self.assertEqual(self.log[-1], ("disconnect", 4))

    async def test_no_challenge(self):
        self.challenge = False
        with self.assertRaises(RuntimeError):
            await helper.complete(self.credentials, 4, self.terminal)
        self.prompt.assert_not_called()

    async def test_interrupted_prompt(self):
        self.prompt.side_effect = KeyboardInterrupt()
        with self.assertRaises(KeyboardInterrupt):
            await helper.complete(self.credentials, 4, self.terminal)
        self.assertEqual(self.log[-1], ("disconnect", 4))

    async def test_reject_non_self(self):
        self.identity.is_self = False
        with self.assertRaises(RuntimeError):
            await helper.complete(self.credentials, 4, self.terminal)
        self.assertEqual(self.log[-1], ("disconnect", 4))


if __name__ == "__main__":
    unittest.main()
