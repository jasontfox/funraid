"""Exercise policy comparison with real Git tree and blob objects."""

from contextlib import ExitStack
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

import evidence


PROJECT_CONTENTS = (
    b"app Debug = {\n\tMARKETING_VERSION = 0.25.0;\n\tCURRENT_PROJECT_VERSION = 31;\n};\n"
    b"app Release = {\n\tMARKETING_VERSION = 0.25.0;\n\tCURRENT_PROJECT_VERSION = 31;\n};\n"
)


class PolicyTests(unittest.TestCase):
    def setUp(self):
        contexts = ExitStack()
        self.addCleanup(contexts.close)
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name)
        contexts.enter_context(patch.object(evidence, "ROOT", self.root))
        self.git("init", "-q")
        self.git("config", "user.name", "Offline test")
        self.git("config", "user.email", "offline@example.test")
        self.project = self.root / evidence.PROJECT.decode("ascii")
        self.project.parent.mkdir()
        self.project.write_bytes(PROJECT_CONTENTS)
        self.base = self.commit()

    def git(self, *args):
        return evidence._git(*args)

    def commit(self):
        self.git("add", "-A")
        self.git("-c", "commit.gpgsign=false", "commit", "-qm", "Policy test")
        return evidence._object_id(self.git("rev-parse", "HEAD"))

    def test_version_only_changes_preserve_equivalence_and_raw_digest(self):
        self.project.write_bytes(PROJECT_CONTENTS.replace(b"0.25.0", b"1.1.1").replace(b"31;", b"32;"))
        updated = self.commit()
        self.assertTrue(evidence.same_policy(self.base, updated))
        self.assertTrue(evidence.same_policy(updated, self.base))
        base_identity = evidence.identity(self.base)
        self.assertEqual(base_identity["policy_sha256"], evidence._tree_digest(self.base, evidence.POLICY_PATHS))
        self.assertNotEqual(base_identity["policy_sha256"], evidence.identity(updated)["policy_sha256"])

    def test_non_policy_paths_do_not_affect_raw_comparison(self):
        (self.root / "README.md").write_text("Outside policy", encoding="utf-8")
        self.assertTrue(evidence.same_policy(self.base, self.commit()))

    def test_version_and_other_policy_edits_are_rejected(self):
        self.project.write_bytes(PROJECT_CONTENTS.replace(b"31;", b"32;"))
        extra = self.root / ".github" / "additional-policy"
        extra.parent.mkdir()
        extra.write_bytes(b"Other policy")
        updated = self.commit()
        self.assertFalse(evidence.same_policy(self.base, updated))
        with self.assertRaisesRegex(ValueError, "differ from the trusted checkout"):
            evidence.identity(self.base)

    def test_rejects_project_changes_outside_canonical_numeric_values(self):
        edits = (
            PROJECT_CONTENTS.replace(b"31;", b"032;"),
            PROJECT_CONTENTS.replace(b"31;", b"0;"),
            PROJECT_CONTENTS.replace(b"31;", b"32;", 1),
            PROJECT_CONTENTS.replace(b"0.25.0", b"0.025.0"),
            PROJECT_CONTENTS.replace(b"0.25.0", b"0.26"),
            PROJECT_CONTENTS.replace(b"0.25.0", b"0.26.0", 1),
            PROJECT_CONTENTS.replace(b"MARKETING_VERSION = 0.25.0;", b""),
            PROJECT_CONTENTS + b"MARKETING_VERSION = 0.25.0;\n",
            PROJECT_CONTENTS + b'"CURRENT_PROJECT_VERSION" = 31;\n',
            PROJECT_CONTENTS.replace(b"31;", b"32;").replace(b"app Debug", b"app Custom"),
            PROJECT_CONTENTS.replace(b"31;", b"32 ;"),
            PROJECT_CONTENTS + b" " * (1024 * 1024),
        )
        for contents in edits:
            with self.subTest(size=len(contents), prefix=contents[:100]):
                self.project.write_bytes(contents)
                self.assertFalse(evidence.same_policy(self.base, self.commit()))

    def test_requires_regular_non_executable_project(self):
        self.project.chmod(0o755)
        self.assertFalse(evidence.same_policy(self.base, self.commit()))
        self.project.unlink()
        self.assertFalse(evidence.same_policy(self.base, self.commit()))
        self.project.symlink_to("project-reference")
        self.assertFalse(evidence.same_policy(self.base, self.commit()))


if __name__ == "__main__":
    unittest.main()
