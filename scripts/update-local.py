#!/usr/bin/env python3
"""Merge upstream into the current local branch, build, install and clean up."""

import argparse
import json
import os
from pathlib import Path
import plistlib
import re
import shutil
import signal
import subprocess
import sys
import tempfile
import time
import uuid


class UpdateError(Exception):
    pass


def run(args, *, cwd=None, env=None, capture=False, check=True):
    result = subprocess.run(
        [str(arg) for arg in args], cwd=cwd, env=env, text=True,
        stdout=subprocess.PIPE if capture else None,
        stderr=subprocess.PIPE if capture else None,
    )
    if check and result.returncode:
        detail = (result.stderr or "").strip()
        raise UpdateError(f"Command failed: {' '.join(map(str, args))}\n{detail}")
    return result


def git(repo, *args):
    return run(["git", "-C", repo, *args], capture=True).stdout.strip()


def check_checkout(repo):
    branch = git(repo, "symbolic-ref", "--quiet", "--short", "HEAD")
    if branch in ("main", "master"):
        raise UpdateError("Use your local customization branch, not main or master.")
    if git(repo, "status", "--porcelain", "--untracked-files=normal"):
        raise UpdateError(
            "The checkout has uncommitted changes. Review and commit your local "
            "changes first. Nothing has been stashed or committed automatically."
        )
    for name in ("MERGE_HEAD", "CHERRY_PICK_HEAD", "REVERT_HEAD", "rebase-merge", "rebase-apply"):
        if (repo / git(repo, "rev-parse", "--git-path", name)).exists():
            raise UpdateError(f"Finish the Git operation in progress ({name}) first.")
    return branch


def sync_repository(repo, remote, branch, *, check_only=False):
    if not check_only:
        check_checkout(repo)
    git(repo, "remote", "get-url", remote)
    git(repo, "check-ref-format", f"refs/heads/{branch}")
    run(["git", "-C", repo, "fetch", "--no-tags", "--", remote, f"refs/heads/{branch}"])
    upstream = git(repo, "rev-parse", "FETCH_HEAD^{commit}")
    count = int(git(repo, "rev-list", "--count", f"HEAD..{upstream}"))
    print(f"{count} upstream commit(s) not yet merged.", flush=True)
    if check_only or not count:
        return bool(count)
    backup = f"refs/stablebar-local-backups/{time.strftime('%Y%m%d-%H%M%S')}-{uuid.uuid4().hex[:8]}"
    git(repo, "update-ref", backup, "HEAD")
    print(f"Pre-merge backup: {backup}", flush=True)
    result = run(
        ["git", "-C", repo, "merge", "--no-edit", "-m", "chore: merge upstream updates", upstream],
        check=False,
    )
    if result.returncode:
        raise UpdateError(
            "Merge stopped. No build or installation was attempted. Resolve the "
            "conflicts and commit, or run git merge --abort. "
            f"The original commit is also kept at {backup}."
        )
    return True


def signing_fingerprint(identity):
    listing = run(["security", "find-identity", "-v", "-p", "codesigning"], capture=True).stdout
    identities = re.findall(r'^\s*\d+\)\s+([0-9A-Fa-f]{40})\s+"([^"]+)"', listing, re.MULTILINE)
    matches = [fingerprint for fingerprint, name in identities
               if identity == name or identity.upper() == fingerprint.upper()]
    if len(matches) != 1:
        raise UpdateError(f"Expected one valid code-signing certificate for {identity!r}, found {len(matches)}.")
    return matches[0]


def verify_app(app, fingerprint):
    with (app / "Contents/Info.plist").open("rb") as file:
        info = plistlib.load(file)
    if info.get("CFBundleIdentifier") != "org.stablebar.app":
        raise UpdateError(f"Unexpected application identity in {app}.")
    if "SUFeedURL" in info:
        raise UpdateError("Refusing to install a local build with official automatic updates enabled.")
    run(["codesign", "--verify", "--deep", "--strict",
         f'-R=certificate leaf = H"{fingerprint}"', app])


def runtime_status(executable, config):
    result = run([executable, "--config", config, "--status"], capture=True, check=False)
    if result.returncode == 3:
        return None
    if result.returncode:
        raise UpdateError(f"Could not inspect the running bar: {result.stderr}")
    return json.loads(result.stdout)


def stop_bar(executable, config, *, expected_executable=None):
    status = runtime_status(executable, config)
    if status is None:
        return False
    pid = int(status["pid"])
    command = run(["ps", "-p", str(pid), "-o", "comm="], capture=True).stdout.strip()
    if Path(command).resolve() != (expected_executable or executable).resolve():
        raise UpdateError(
            f"This configuration belongs to another app ({command}). Quit it manually and retry."
        )
    run([executable, "--config", config, "--quit"])
    for _ in range(100):
        try:
            os.kill(pid, 0)
        except ProcessLookupError:
            return True
        time.sleep(0.2)
    raise UpdateError("The app did not quit. Quit it manually and retry; it has not been replaced.")


def launch(app, config):
    run(["open", "-n", app, "--args", "--config", config])
    executable = app / "Contents/MacOS/StableBar"
    for _ in range(100):
        if runtime_status(executable, config) is not None:
            return
        time.sleep(0.2)
    raise UpdateError("The new app did not answer --status after launch.")


def install_app(built, destination, config, fingerprint, *, start=True):
    parent = destination.parent
    if not parent.is_dir() or not os.access(parent, os.W_OK):
        raise UpdateError(f"{parent} is not writable. Install manually; the script never invokes sudo.")
    if destination.is_symlink():
        raise UpdateError("The installation path must not be a symbolic link.")
    if destination.exists():
        with (destination / "Contents/Info.plist").open("rb") as file:
            if plistlib.load(file).get("CFBundleIdentifier") != "org.stablebar.app":
                raise UpdateError("Refusing to replace an app with a different bundle identifier.")
    staging = Path(tempfile.mkdtemp(prefix=".stablebar-local-", dir=parent))
    incoming, previous = staging / "incoming.app", staging / "previous.app"
    swapped = False
    stopped = False
    preserve = False
    executable = destination / "Contents/MacOS/StableBar"
    try:
        shutil.copytree(built, incoming, symlinks=True)
        verify_app(incoming, fingerprint)
        stopped = stop_bar(incoming / "Contents/MacOS/StableBar", config, expected_executable=executable)
        if destination.exists():
            destination.rename(previous)
        incoming.rename(destination)
        swapped = True
        if start:
            launch(destination, config)
    except BaseException:
        try:
            if swapped:
                stop_bar(executable, config)
                destination.rename(incoming)
            if previous.exists():
                previous.rename(destination)
            if stopped:
                launch(destination, config)
        except BaseException as error:
            preserve = True
            print(f"Automatic rollback failed: {error}\nBackup kept in {staging}", file=sys.stderr)
        raise
    finally:
        if not preserve:
            shutil.rmtree(staging)


def build_and_install(repo, destination, config, fingerprint, *, start=True):
    # This directory is owned by this invocation; never delete the checkout's .build or dist.
    with tempfile.TemporaryDirectory(prefix="stablebar-update-") as directory:
        temporary = Path(directory)
        scratch = temporary / "build"
        args = ["swift", "build", "--scratch-path", scratch, "-c", "release", "--disable-keychain"]
        run(args, cwd=repo)
        products = run([*args, "--show-bin-path"], cwd=repo, capture=True).stdout.strip()
        app = temporary / "StableBar.app"
        environment = dict(os.environ, SIGNING_IDENTITY=fingerprint, STABLEBAR_PREBUILT_DIR=products)
        run(["/bin/zsh", repo / "scripts/build-local.sh", app], cwd=repo, env=environment)
        verify_app(app, fingerprint)
        # Validation reads the configuration, but does not run its scripts or persist any edits.
        run([app / "Contents/MacOS/StableBar", "--validate", config], cwd=repo)
        install_app(app, destination, config, fingerprint, start=start)
    print("Installed successfully. Temporary build files have been removed.")


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--remote", default="origin")
    parser.add_argument("--branch", default="main", help="upstream branch (not your local branch)")
    parser.add_argument("--app", type=Path, default=Path("/Applications/StableBar.app"))
    parser.add_argument("--config", type=Path, default=Path.home() / ".config/stablebar/config.json")
    parser.add_argument("--identity", default=os.environ.get("SIGNING_IDENTITY", "StableBar Local Development"))
    parser.add_argument("--check", action="store_true", help="fetch and report only; no merge or build")
    parser.add_argument("--rebuild", action="store_true", help="build even if upstream was already merged")
    parser.add_argument("--no-launch", action="store_true", help="install without launching the new app")
    options = parser.parse_args(argv)
    repo = Path(__file__).resolve().parent.parent
    os.chdir(repo)
    lock = Path(git(repo, "rev-parse", "--git-path", "stablebar-local-update.lock")).resolve()
    try:
        lock.mkdir()
    except FileExistsError:
        raise UpdateError(f"Another update is running, or a stale lock remains: {lock}")
    try:
        fingerprint = None if options.check else signing_fingerprint(options.identity)
        changed = sync_repository(repo, options.remote, options.branch, check_only=options.check)
        if not options.check and (changed or options.rebuild):
            try:
                build_and_install(repo, options.app.expanduser().absolute(), options.config.expanduser().resolve(),
                                  fingerprint, start=not options.no_launch)
            except BaseException:
                print("After fixing the problem, retry with --rebuild. No Git changes were discarded.", file=sys.stderr)
                raise
    finally:
        lock.rmdir()


if __name__ == "__main__":
    def interrupted(signum, frame):
        raise KeyboardInterrupt

    for stop_signal in (signal.SIGTERM, signal.SIGHUP):
        signal.signal(stop_signal, interrupted)
    try:
        main()
    except (UpdateError, OSError, ValueError) as error:
        sys.exit(f"Error: {error}")
    except KeyboardInterrupt:
        sys.exit("Interrupted.")
