import importlib.util
import os
from pathlib import Path
import plistlib
import subprocess
import tempfile
import unittest
from unittest.mock import patch


SCRIPT = Path(__file__).resolve().parents[1] / "update-local.py"
SPEC = importlib.util.spec_from_file_location("update_local", SCRIPT)
update = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(update)


class RepositoryTests(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory()
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name)
        self.upstream = self.root / "upstream"
        self.local = self.root / "local"
        self.upstream.mkdir()
        self.git(self.upstream, "init", "-b", "main")
        (self.upstream / "base.txt").write_text("base\n")
        self.commit(self.upstream, "initial")
        self.git(self.root, "clone", self.upstream, self.local)
        self.git(self.local, "checkout", "-b", "custom")
        (self.local / "custom.txt").write_text("my customizations\n")
        self.commit(self.local, "local changes")

    def git(self, directory, *arguments, check=True):
        environment = dict(os.environ, GIT_AUTHOR_NAME="Test", GIT_AUTHOR_EMAIL="test@example.invalid",
                           GIT_COMMITTER_NAME="Test", GIT_COMMITTER_EMAIL="test@example.invalid")
        return subprocess.run(
            ["git", "-C", str(directory), "-c", "commit.gpgSign=false", "-c", "core.hooksPath=/dev/null",
             *map(str, arguments)], env=environment, check=check, capture_output=True, text=True,
        ).stdout.strip()

    def commit(self, repo, message):
        self.git(repo, "add", ".")
        self.git(repo, "commit", "-m", message)

    def add_upstream(self):
        (self.upstream / "new.txt").write_text("upstream update\n")
        self.commit(self.upstream, "upstream update")

    def test_check_only_fetches_without_merging_even_with_local_edits(self):
        self.add_upstream()
        before = self.git(self.local, "rev-parse", "HEAD")
        (self.local / "uncommitted.txt").write_text("keep me\n")
        self.assertTrue(update.sync_repository(self.local, "origin", "main", check_only=True))
        self.assertEqual(self.git(self.local, "rev-parse", "HEAD"), before)
        self.assertFalse((self.local / "new.txt").exists())
        self.assertTrue((self.local / "uncommitted.txt").exists())

    def test_dirty_checkout_is_not_modified(self):
        (self.local / "custom.txt").write_text("unsaved work\n")
        with self.assertRaisesRegex(update.UpdateError, "uncommitted"):
            update.sync_repository(self.local, "origin", "main")
        self.assertEqual((self.local / "custom.txt").read_text(), "unsaved work\n")

    def test_merge_keeps_local_commits_and_a_backup_ref(self):
        self.add_upstream()
        before = self.git(self.local, "rev-parse", "HEAD")
        # Identity belongs to the isolated fixture, never the developer's checkout.
        self.git(self.local, "config", "user.name", "Test")
        self.git(self.local, "config", "user.email", "test@example.invalid")
        self.git(self.local, "config", "commit.gpgSign", "false")
        self.assertTrue(update.sync_repository(self.local, "origin", "main"))
        self.assertEqual((self.local / "custom.txt").read_text(), "my customizations\n")
        self.assertTrue((self.local / "new.txt").exists())
        backups = self.git(self.local, "for-each-ref", "--format=%(objectname)", "refs/stablebar-local-backups")
        self.assertEqual(backups, before)
        self.assertFalse(update.sync_repository(self.local, "origin", "main"))

    def test_conflict_stops_and_keeps_both_histories(self):
        (self.local / "base.txt").write_text("local\n")
        self.commit(self.local, "local edit")
        (self.upstream / "base.txt").write_text("upstream\n")
        self.commit(self.upstream, "upstream edit")
        before = self.git(self.local, "rev-parse", "HEAD")
        self.git(self.local, "config", "user.name", "Test")
        self.git(self.local, "config", "user.email", "test@example.invalid")
        with self.assertRaisesRegex(update.UpdateError, "Merge stopped"):
            update.sync_repository(self.local, "origin", "main")
        self.assertEqual(self.git(self.local, "rev-parse", "HEAD"), before)
        self.assertTrue(self.git(self.local, "diff", "--name-only", "--diff-filter=U"))

    def test_main_branch_is_never_merged_into(self):
        self.git(self.local, "checkout", "main")
        with self.assertRaisesRegex(update.UpdateError, "customization branch"):
            update.check_checkout(self.local)


def fake_app(path, marker):
    (path / "Contents/MacOS").mkdir(parents=True)
    with (path / "Contents/Info.plist").open("wb") as file:
        plistlib.dump({"CFBundleIdentifier": "org.stablebar.app"}, file)
    (path / "Contents/MacOS/StableBar").write_text(marker)


class InstallationTests(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory()
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name)
        self.built, self.installed = self.root / "build.app", self.root / "StableBar.app"
        fake_app(self.built, "new")
        fake_app(self.installed, "old")
        self.config = self.root / "config.json"
        self.config.write_text("unchanged")

    def install(self):
        update.install_app(self.built, self.installed, self.config, "fingerprint")

    @patch.object(update, "verify_app")
    @patch.object(update, "stop_bar", return_value=True)
    @patch.object(update, "launch")
    def test_success_installs_and_removes_only_its_staging(self, launch, stop, verify):
        unrelated = self.root / ".build"
        unrelated.mkdir()
        (unrelated / "keep").touch()
        self.install()
        self.assertEqual((self.installed / "Contents/MacOS/StableBar").read_text(), "new")
        self.assertTrue((unrelated / "keep").exists())
        self.assertEqual(self.config.read_text(), "unchanged")
        self.assertEqual(list(self.root.glob(".stablebar-local-*")), [])
        launch.assert_called_once_with(self.installed, self.config)

    @patch.object(update, "verify_app")
    @patch.object(update, "stop_bar", return_value=True)
    @patch.object(update, "launch", side_effect=[update.UpdateError("launch failed"), None])
    def test_launch_failure_restores_and_relaunches_previous_app(self, launch, stop, verify):
        with self.assertRaisesRegex(update.UpdateError, "launch failed"):
            self.install()
        self.assertEqual((self.installed / "Contents/MacOS/StableBar").read_text(), "old")
        self.assertEqual(launch.call_count, 2)
        self.assertEqual(list(self.root.glob(".stablebar-local-*")), [])

    @patch.object(update, "verify_app")
    @patch.object(update, "stop_bar", return_value=True)
    @patch.object(update, "launch", side_effect=update.UpdateError("launch failed"))
    def test_failed_rollback_keeps_the_backup_directory(self, launch, stop, verify):
        with self.assertRaises(update.UpdateError):
            self.install()
        self.assertTrue(list(self.root.glob(".stablebar-local-*")))
        self.assertEqual((self.installed / "Contents/MacOS/StableBar").read_text(), "old")

    @patch.object(update, "verify_app", side_effect=update.UpdateError("bad signature"))
    @patch.object(update, "stop_bar")
    def test_bad_signature_never_stops_or_replaces_the_app(self, stop, verify):
        with self.assertRaisesRegex(update.UpdateError, "bad signature"):
            self.install()
        stop.assert_not_called()
        self.assertEqual((self.installed / "Contents/MacOS/StableBar").read_text(), "old")


class BuildCleanupTests(unittest.TestCase):
    @patch.object(update, "run", side_effect=update.UpdateError("build failed"))
    def test_failed_build_cleans_its_scratch_directory(self, run):
        with self.assertRaisesRegex(update.UpdateError, "build failed"):
            update.build_and_install(Path("/source"), Path("/Applications/StableBar.app"),
                                     Path("/configuration.json"), "fingerprint")
        command = run.call_args.args[0]
        scratch = command[command.index("--scratch-path") + 1]
        self.assertFalse(scratch.parent.exists())


if __name__ == "__main__":
    unittest.main()
