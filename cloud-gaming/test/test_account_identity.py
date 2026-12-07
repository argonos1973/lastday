"""The same account reclaims one persistent survivor from any browser."""
import os
import tempfile
import unittest
from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "orchestrator"))
from account_identity import AccountStore, AccountError


class AccountIdentityTests(unittest.TestCase):
    def test_one_survivor_per_identity(self):
        with tempfile.TemporaryDirectory() as d:
            store = AccountStore(Path(d) / "accounts.sqlite3")
            pid = "1234567890abcdefabcdefab"
            self.assertEqual(store.register("  Sam  ", "long-enough-password-123", pid)["username"], "sam")
            self.assertEqual(store.account_for_player(pid)["username"], "sam")
            with self.assertRaises(AccountError):
                store.register("another", "long-enough-password-456", pid)
            with self.assertRaises(AccountError):
                store.register("sam", "long-enough-password-456", "abcdefabcdefabcdefabcdef")
            self.assertEqual(store.login("SAM", "long-enough-password-123")["player_id"], pid)
            self.assertIsNone(store.login("sam", "incorrect"))
            first = store.issue_login(pid)
            second = store.issue_login(pid)
            self.assertEqual(store.authenticated(first)["player_id"], pid)
            self.assertEqual(store.authenticated(second)["player_id"], pid)
            store.revoke_login(first)
            self.assertIsNone(store.authenticated(first))
            self.assertIsNotNone(store.authenticated(second))
            self.assertEqual(os.stat(store.path).st_mode & 0o777, 0o600)

    def test_validation(self):
        with tempfile.TemporaryDirectory() as d:
            store = AccountStore(Path(d) / "accounts.sqlite3")
            for username in ("<script>", "x", "bad user"):
                with self.assertRaises(AccountError):
                    store.register(username, "long-enough-password", "0123456789abcdef01234567")
            with self.assertRaises(AccountError):
                store.register("sami", "short", "0123456789abcdef01234567")


if __name__ == "__main__":
    unittest.main()
