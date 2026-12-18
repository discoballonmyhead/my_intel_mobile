#!/usr/bin/env python3
"""Release the mobile app: bump the version, build the Android App Bundle,
the APK and the iOS IPA, commit, optionally merge into main, and open the
folders that hold the builds.

Lives in <project>/tools/. Run it from anywhere:

    python tools/release.py                 1.0.0+34 -> 1.0.0+35
    python tools/release.py --ver +2        1.0.0+34 -> 1.0.0+36
    python tools/release.py --ver 0.0.1+1   1.0.0+34 -> 1.0.1+35
    python tools/release.py --only aab,apk  skip iOS this time
    python tools/release.py --merge-to-main
    python tools/release.py --env env/prod.json

Or use the window: python tools/release_gui.py

iOS builds need a Mac with Xcode and signing set up. On Windows and Linux the
iOS build is skipped (with a note) and Android still builds.
"""
from __future__ import annotations

import argparse
import os
import platform
import re
import shlex
import shutil
import subprocess
import sys
import time
import webbrowser
from pathlib import Path
from typing import NamedTuple

# ============================== CONFIG =====================================
MAIN_BRANCH = "main"

# Passed to every build (--dart-define-from-file). Keys come from this file,
# never from the source. Override per run with --env env/<name>.json.
DART_DEFINES_FILE = "env/dev.json"

# What gets built, in order: key -> (flutter build target, extra arguments).
TARGETS = {
    "aab": ("appbundle", []),
    "apk": ("apk", []),
    # For App Store / TestFlight signing options add e.g.
    # ["--export-options-plist=ios/ExportOptions.plist"]
    "ios": ("ipa", []),
}
DEFAULT_TARGETS = ("aab", "apk", "ios")

# Where Flutter puts each build (relative to the project). Change these if you
# use flavors (e.g. app-prod-release.aab).
OUTPUTS = {
    "aab": "build/app/outputs/bundle/release/app-release.aab",
    "apk": "build/app/outputs/flutter-apk/app-release.apk",
    "ios": "build/ios/ipa",  # a folder: the .ipa is named after the app
}

# Opened in the browser when the builds are done (leave "" to skip).
PLAY_CONSOLE_URL = ""
APP_STORE_CONNECT_URL = ""
DRIVE_URL = ""

# Lowest Gradle the installed Flutter accepts (Flutter 3.50: 9.3.1).
MIN_GRADLE = (9, 3, 1)

# Open the folders with the builds when done.
OPEN_FOLDERS = True
# ===========================================================================

FLUTTER = shutil.which("flutter")
GIT = shutil.which("git")
IS_MAC = platform.system() == "Darwin"
VERSION_LINE = re.compile(r"^(version:[ \t]*[\"']?)(\d+)\.(\d+)\.(\d+)\+(\d+)", re.MULTILINE)

USE_COLOR = sys.stdout.isatty() and "NO_COLOR" not in os.environ
if USE_COLOR and os.name == "nt":
    os.system("")  # switches on ANSI colours in the Windows console


class Fail(Exception):
    """A step failed; the message says what happened."""


class Version(NamedTuple):
    major: int
    minor: int
    patch: int
    build: int

    def __str__(self) -> str:
        return f"{self.major}.{self.minor}.{self.patch}+{self.build}"


# ------------------------------------------------------------------ output

def _paint(code: str, text: str) -> str:
    return f"\033[{code}m{text}\033[0m" if USE_COLOR else text


def step(msg: str) -> None:
    print("\n" + _paint("1;36", f"==> {msg}"), flush=True)


def info(msg: str) -> None:
    print(f"    {msg}", flush=True)


def ok(msg: str) -> None:
    print(_paint("32", f"✓ {msg}"), flush=True)


def warn(msg: str) -> None:
    print(_paint("33", f"WARNING: {msg}"), flush=True)


def error(msg: str) -> None:
    print(_paint("31", f"ERROR: {msg}"), file=sys.stderr, flush=True)


# ---------------------------------------------------------------- commands

def run(cmd: list, cwd: Path | None = None, capture: bool = False, check: bool = True):
    """Run a command. Its output streams to the terminal unless capture=True."""
    shown = shlex.join([Path(cmd[0]).stem, *map(str, cmd[1:])])
    if not capture:
        print(_paint("2", f"$ {shown}"), flush=True)
    try:
        result = subprocess.run(cmd, cwd=cwd, capture_output=capture,
                                text=True, encoding="utf-8", errors="replace")
    except FileNotFoundError:
        raise Fail(f"couldn't run {cmd[0]}") from None
    if check and result.returncode != 0:
        detail = (result.stderr or "").strip() if capture else ""
        raise Fail(f"`{shown}` exited with code {result.returncode}" + (f": {detail}" if detail else ""))
    return result


def git_ok(*args: str, cwd: Path) -> bool:
    return run([GIT, *args], cwd=cwd, capture=True, check=False).returncode == 0


def current_branch(cwd: Path) -> str | None:
    res = run([GIT, "symbolic-ref", "--short", "-q", "HEAD"], cwd=cwd, capture=True, check=False)
    return res.stdout.strip() if res.returncode == 0 else None


def has_staged_changes(cwd: Path) -> bool:
    return not git_ok("diff", "--cached", "--quiet", cwd=cwd)


# ----------------------------------------------------------------- version

def parse_bump(spec: str) -> Version:
    """How much to ADD: '+N' -> build number; 'X.Y.Z' or 'X.Y.+Z' ->
    major.minor.patch; 'X.Y.Z+N' -> both."""
    spec = spec.strip()
    m = re.fullmatch(r"\+(\d+)", spec)
    if m:
        return Version(0, 0, 0, int(m[1]))
    m = re.fullmatch(r"\+?(\d+)\.\+?(\d+)\.\+?(\d+)(?:\+(\d+))?", spec)
    if m:
        return Version(int(m[1]), int(m[2]), int(m[3]), int(m[4] or 0))
    raise ValueError(f"can't read --ver {spec!r}: use '+N', 'X.Y.Z' (or 'X.Y.+Z'), or 'X.Y.Z+N'")


def parse_targets(spec: str) -> list[str]:
    wanted = [t.strip().lower() for t in spec.split(",") if t.strip()]
    unknown = [t for t in wanted if t not in TARGETS]
    if unknown or not wanted:
        raise ValueError(f"--only takes a comma list of {', '.join(TARGETS)}")
    return [t for t in TARGETS if t in wanted]  # keep the build order


# ------------------------------------------------------------------- steps

def find_project_root() -> Path:
    for folder in Path(__file__).resolve().parents:
        if (folder / "pubspec.yaml").is_file():
            return folder
    raise Fail("no pubspec.yaml above this script -- keep release.py in <project>/tools/")


def preflight(root: Path, targets: list[str], merge_to_main: bool, env_file: str) -> str:
    """Check everything up front, so nothing is touched if the setup is wrong."""
    problems = []
    if not GIT:
        problems.append("git isn't on your PATH")
    if not FLUTTER:
        problems.append("flutter isn't on your PATH")
    if env_file and not (root / env_file).is_file():
        problems.append(f"{env_file} is missing (the app's Supabase settings)")
    if {"aab", "apk"} & set(targets):
        wrapper = root / "android" / "gradle" / "wrapper" / "gradle-wrapper.properties"
        try:
            m = re.search(r"gradle-(\d+)\.(\d+)(?:\.(\d+))?-", wrapper.read_text(encoding="utf-8"))
        except OSError:
            m = None
        if m:
            found = (int(m[1]), int(m[2]), int(m[3] or 0))
            if found < MIN_GRADLE:
                need = ".".join(map(str, MIN_GRADLE))
                problems.append(f"Gradle {'.'.join(map(str, found))} is too old for this Flutter "
                                f"(needs {need}+): set distributionUrl in "
                                f"android/gradle/wrapper/gradle-wrapper.properties to gradle-9.5.0-all.zip")
    if "ios" in targets:
        if not IS_MAC:
            problems.append("iOS can only be built on a Mac -- untick iOS (or use --only aab,apk)")
        elif not shutil.which("xcodebuild"):
            problems.append("xcodebuild isn't available -- install Xcode and run "
                            "`sudo xcode-select -s /Applications/Xcode.app`")

    branch = ""
    if GIT:
        inside = run([GIT, "rev-parse", "--is-inside-work-tree"], cwd=root, capture=True, check=False)
        if inside.returncode != 0 or inside.stdout.strip() != "true":
            problems.append(f"{root} isn't a git repository")
        else:
            branch = current_branch(root) or ""
            if not branch:
                problems.append("this project is on a detached HEAD -- check out a branch first")
            if merge_to_main and not git_ok("rev-parse", "--verify", "--quiet",
                                            f"refs/heads/{MAIN_BRANCH}", cwd=root):
                problems.append(f"--merge-to-main: there's no local branch called '{MAIN_BRANCH}'")
            if git_ok("rev-parse", "-q", "--verify", "MERGE_HEAD", cwd=root):
                problems.append("a merge is in progress -- finish or abort it first")

    if problems:
        raise Fail("can't start:\n  - " + "\n  - ".join(problems))
    return branch


def build(root: Path, targets: list[str], env_file: str) -> None:
    defines = [f"--dart-define-from-file={env_file}"] if env_file else []
    for i, key in enumerate(targets, 1):
        flutter_target, extra = TARGETS[key]
        step(f"Building {key.upper()} ({i}/{len(targets)})")
        run([FLUTTER, "build", flutter_target, "--release", *defines, *extra], cwd=root)
        out = output_path(root, key)
        if out is None:
            raise Fail(f"the {key} build finished but {OUTPUTS[key]} isn't there "
                       f"(using flavors? update OUTPUTS in release.py)")
        size = out.stat().st_size / 1_048_576
        ok(f"{key.upper()}: {out.relative_to(root)}  ({size:.1f} MB)")


def output_path(root: Path, key: str) -> Path | None:
    """The built file for a target, or None if it isn't there."""
    path = root / OUTPUTS[key]
    if path.is_dir():
        ipas = sorted(path.glob("*.ipa"), key=lambda p: p.stat().st_mtime, reverse=True)
        return ipas[0] if ipas else None
    return path if path.is_file() else None


def commit_project(root: Path, branch: str, version: Version, message: str | None) -> None:
    step(f"Committing on '{branch}'")
    run([GIT, "add", "."], cwd=root)
    if has_staged_changes(root):
        run([GIT, "commit", "-m", message or f"Release {version}"], cwd=root)
    else:
        info("nothing to commit")


def merge_into_main(root: Path, branch: str) -> None:
    if branch == MAIN_BRANCH:
        info(f"already on '{MAIN_BRANCH}', nothing to merge")
        return
    step(f"Merging '{branch}' into '{MAIN_BRANCH}'")
    run([GIT, "checkout", MAIN_BRANCH], cwd=root)
    try:
        run([GIT, "merge", "--no-edit", branch], cwd=root)
    except Fail:
        run([GIT, "merge", "--abort"], cwd=root, check=False)
        raise Fail(f"'{branch}' doesn't merge cleanly into '{MAIN_BRANCH}'; the merge was "
                   f"aborted and '{MAIN_BRANCH}' is unchanged") from None
    finally:
        if run([GIT, "checkout", branch], cwd=root, check=False).returncode != 0:
            warn(f"couldn't switch back to '{branch}', you're still on '{MAIN_BRANCH}'")


def open_results(root: Path, targets: list[str]) -> None:
    step("Opening the release folders")
    for key in targets:
        path = output_path(root, key)
        if path is None:
            warn(f"no {key.upper()} found at {OUTPUTS[key]}")
            continue
        info(f"{key.upper()}: {path}")
        reveal(path)
    urls = [PLAY_CONSOLE_URL if {"aab", "apk"} & set(targets) else "",
            APP_STORE_CONNECT_URL if "ios" in targets else "",
            DRIVE_URL]
    for url in filter(None, urls):
        info(url)
        webbrowser.open_new_tab(url)


def reveal(path: Path) -> None:
    """Open the file's folder in the file manager, with the file selected where the OS allows it."""
    system = platform.system()
    if system == "Darwin":
        cmd = ["open", "-R", str(path)]
    elif system == "Windows":
        cmd = ["explorer", "/select,", str(path)]
    else:
        cmd = ["xdg-open", str(path.parent)]
    try:
        subprocess.Popen(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    except OSError:
        warn(f"couldn't open a file manager, the file is in {path.parent}")


# -------------------------------------------------------------------- main

def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Bump the version, build the AAB, APK and iOS IPA, commit, and open the "
                    "release folders.",
        formatter_class=argparse.RawDescriptionHelpFormatter,
        epilog="examples, starting from 1.0.0+34:\n"
               "  %(prog)s                   -> 1.0.0+35\n"
               "  %(prog)s --ver +2          -> 1.0.0+36\n"
               "  %(prog)s --ver 0.0.+1      -> 1.0.1+34\n"
               "  %(prog)s --ver 0.0.1+1     -> 1.0.1+35\n"
               "  %(prog)s --only aab,apk    -> Android only\n"
               "  %(prog)s --merge-to-main   -> 1.0.0+35, and the commit is merged into main",
    )
    parser.add_argument("--ver", default="+1", metavar="SPEC",
                        help="how much to ADD to the version: '+N' adds to the build number, "
                             "'X.Y.Z' (or 'X.Y.+Z') to major.minor.patch, 'X.Y.Z+N' to both "
                             "(default: +1)")
    default_only = ",".join(t for t in DEFAULT_TARGETS if t != "ios" or IS_MAC)
    parser.add_argument("--only", default=default_only, metavar="LIST",
                        help=f"what to build: a comma list of {', '.join(TARGETS)} "
                             f"(default here: {default_only})")
    parser.add_argument("--env", default=DART_DEFINES_FILE, metavar="FILE",
                        help=f"settings file passed to the builds (default: {DART_DEFINES_FILE})")
    parser.add_argument("--merge-to-main", action="store_true",
                        help=f"after committing, merge the current branch into '{MAIN_BRANCH}' "
                             "and switch back (default: off)")
    parser.add_argument("--no-commit", action="store_true",
                        help="build only: keep the new version in pubspec.yaml but don't commit")
    parser.add_argument("--no-open", action="store_true", help="don't open the release folders")
    parser.add_argument("-m", "--message", metavar="TEXT",
                        help="commit message (default: 'Release <new version>')")
    args = parser.parse_args()
    try:
        args.bump = parse_bump(args.ver)
        args.targets = parse_targets(args.only)
    except ValueError as exc:
        parser.error(str(exc))
    if args.merge_to_main and args.no_commit:
        parser.error("--merge-to-main needs a commit, so it can't be used with --no-commit")
    return args


def main() -> int:
    args = parse_args()
    started = time.monotonic()
    root = find_project_root()
    os.chdir(root)

    pubspec = root / "pubspec.yaml"
    original = pubspec.read_bytes().decode("utf-8")  # bytes in/out keeps LF or CRLF untouched
    match = VERSION_LINE.search(original)
    if not match:
        raise Fail("pubspec.yaml needs a line like 'version: 1.0.0+34'")
    old = Version(*(int(g) for g in match.groups()[1:]))
    new = Version(*(a + b for a, b in zip(old, args.bump)))

    env_file = args.env.replace("\\", "/")
    branch = preflight(root, args.targets, args.merge_to_main, env_file)

    step(f"Releasing {old} -> {new}")
    info(f"project: {root} (branch '{branch}')")
    info(f"builds:  {', '.join(t.upper() for t in args.targets)}")
    info(f"env:     {env_file}")
    if not IS_MAC and "ios" in DEFAULT_TARGETS:
        info("iOS:     skipped (iOS builds need a Mac)")
    if new.build <= old.build:
        warn(f"the build number is still {new.build}; Play Console and App Store Connect reject "
             f"an upload that reuses it (use e.g. --ver 0.0.1+1 to bump both)")
    pubspec.write_bytes((original[:match.start()] + match[1] + str(new) + original[match.end():]).encode("utf-8"))

    try:
        build(root, args.targets, env_file)
    except BaseException:
        pubspec.write_bytes(original.encode("utf-8"))
        warn(f"the build didn't finish, so pubspec.yaml is back to {old}")
        raise

    # From here the builds exist, so a failing step is reported but doesn't stop the rest.
    problems = []

    def attempt(name: str, action) -> bool:
        try:
            action()
            return True
        except (Fail, OSError) as exc:
            problems.append(f"{name}: {exc}")
            error(f"{name} failed: {exc}")
            return False

    if args.no_commit:
        info("not committing (--no-commit); pubspec.yaml now says " + str(new))
    else:
        committed = attempt("commit", lambda: commit_project(root, branch, new, args.message))
        if args.merge_to_main:
            if committed:
                attempt("merge into main", lambda: merge_into_main(root, branch))
            else:
                problems.append("merge into main: skipped because the commit failed")
    if OPEN_FOLDERS and not args.no_open:
        attempt("opening the release folders", lambda: open_results(root, args.targets))

    minutes, seconds = divmod(round(time.monotonic() - started), 60)
    step(f"{'Finished with problems' if problems else 'Done'}: {new} in {minutes}m {seconds:02d}s")
    for key in args.targets:
        path = output_path(root, key)
        info(f"{key.upper():4} {path if path else '(missing)'}")
    for problem in problems:
        warn(problem)
    return 1 if problems else 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Fail as exc:
        error(str(exc))
        sys.exit(1)
    except KeyboardInterrupt:
        error("stopped")
        sys.exit(130)