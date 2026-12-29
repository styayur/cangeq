"""The rename must neither add a repository nor accept a different owner."""
from pathlib import Path
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / ".github/scripts"))
from verify_release import renamed_scope


class ReleaseIdentity(unittest.TestCase):
    def setUp(self):
        self.scope = {"whinset": 1378504882}
        self.live = dict(id=1378504882, full_name="styayur/cangeq",
                         owner={"id": 324560549}, private=False)

    def test_rename_only(self):
        self.assertEqual(renamed_scope(self.scope, self.live), {"cangeq": 1378504882})
        self.assertEqual(self.scope, {"whinset": 1378504882})

    def test_ambiguous_or_missing_admission(self):
        for scope in ({}, {"whinset": 1}, dict(self.scope, cangeq=1378504882)):
            with self.subTest(scope=scope), self.assertRaises(ValueError):
                renamed_scope(scope, self.live)

    def test_refuse_different_identity(self):
        for change in (dict(id=1), dict(owner={"id": 1}), dict(private=True),
                       dict(full_name="styayur/whinset"), dict(full_name="other/cangeq")):
            with self.subTest(change=change), self.assertRaises(ValueError):
                renamed_scope(self.scope, dict(self.live, **change))


if __name__ == "__main__":
    unittest.main()
