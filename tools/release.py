#!/usr/bin/env python3
"""Release GUI: a window for release.py (AAB, APK and iOS builds).

Lives in <project>/tools/ next to release.py. Run it from anywhere:

    python tools/release_gui.py

It shows the current version and branch, previews the new version, runs
release.py with the options you pick, and streams its output (and Flutter's)
into the window. Nothing to install: it only uses Python's standard library.

All the release logic stays in release.py; this window only starts it.
"""
from __future__ import annotations

import importlib.util
import json
import os
import platform
import queue
import re
import signal
import subprocess
import sys
import threading
import time
import tkinter as tk
from pathlib import Path
from tkinter import messagebox, ttk
from tkinter.scrolledtext import ScrolledText

HERE = Path(__file__).resolve().parent
SCRIPT = HERE / "release.py"
# kept outside the project, so release.py's "git add ." never commits it
SETTINGS = Path.home() / ".release_gui.json"
IS_WINDOWS = os.name == "nt"
IS_MAC = platform.system() == "Darwin"
TARGET_LABELS = {"aab": "App Bundle (.aab)", "apk": "APK", "ios": "iOS (.ipa)"}

VERSION_LINE = re.compile(r"^(version:[ \t]*[\"']?)(\d+)\.(\d+)\.(\d+)\+(\d+)", re.MULTILINE)


# ------------------------------------------------------------------ helpers

def load_release_module():
    """release.py as a module, for its CONFIG and parse_bump. Its main() only
    runs under __main__, so importing it does nothing else."""
    # no __pycache__ in tools/: release.py's "git add ." would commit it
    sys.dont_write_bytecode = True
    spec = importlib.util.spec_from_file_location("release_cfg", SCRIPT)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def find_project_root() -> Path | None:
    for folder in [HERE, *HERE.parents]:
        if (folder / "pubspec.yaml").is_file():
            return folder
    return None


def read_version(root: Path) -> tuple[int, int, int, int] | None:
    try:
        m = VERSION_LINE.search((root / "pubspec.yaml").read_bytes().decode("utf-8"))
    except OSError:
        return None
    return tuple(int(g) for g in m.groups()[1:]) if m else None


def parse_bump(spec: str) -> tuple[int, int, int, int]:
    """Same rules as release.py: '+N', 'X.Y.Z' / 'X.Y.+Z', or 'X.Y.Z+N'."""
    spec = spec.strip()
    m = re.fullmatch(r"\+(\d+)", spec)
    if m:
        return (0, 0, 0, int(m[1]))
    m = re.fullmatch(r"\+?(\d+)\.\+?(\d+)\.\+?(\d+)(?:\+(\d+))?", spec)
    if m:
        return (int(m[1]), int(m[2]), int(m[3]), int(m[4] or 0))
    raise ValueError("use '+N', 'X.Y.Z' (or 'X.Y.+Z'), or 'X.Y.Z+N'")


def fmt(v) -> str:
    return f"{v[0]}.{v[1]}.{v[2]}+{v[3]}"


def git(*args, cwd: Path) -> str:
    try:
        r = subprocess.run(["git", *args], cwd=cwd, capture_output=True, text=True,
                           timeout=10, **_no_window())
        return r.stdout.strip() if r.returncode == 0 else ""
    except (OSError, subprocess.TimeoutExpired):
        return ""


def _no_window() -> dict:
    # Keeps Windows from flashing a console for each git call.
    return {"creationflags": 0x08000000} if IS_WINDOWS else {}


def open_path(path: Path) -> None:
    system = platform.system()
    try:
        if system == "Windows":
            os.startfile(path)  # type: ignore[attr-defined]
        elif system == "Darwin":
            subprocess.Popen(["open", str(path)])
        else:
            subprocess.Popen(["xdg-open", str(path)])
    except OSError as exc:
        messagebox.showerror("Can't open", f"{path}\n\n{exc}")


# ------------------------------------------------------------------ the app

class ReleaseApp(tk.Tk):
    def __init__(self) -> None:
        super().__init__()
        self.title("Release")
        self.minsize(760, 560)
        self.geometry("980x760")

        self.root_dir = find_project_root()
        self.cfg = None
        self.cfg_error = ""
        if SCRIPT.is_file():
            try:
                self.cfg = load_release_module()
            except Exception as exc:  # a typo in release.py shouldn't stop the window
                self.cfg_error = f"{type(exc).__name__}: {exc}"

        self.proc: subprocess.Popen | None = None
        self.lines: queue.Queue = queue.Queue()
        self.started = 0.0
        self.pubspec_before: bytes | None = None
        self.passed_build = False  # release.py got past the builds
        self.stopping = False
        self.last_transient = False

        self.bump = tk.StringVar(value="+1")
        self.merge = tk.BooleanVar(value=False)
        self.commit = tk.BooleanVar(value=True)
        self.env_file = tk.StringVar(value=getattr(self.cfg, "DART_DEFINES_FILE", "env/dev.json"))
        default_targets = getattr(self.cfg, "DEFAULT_TARGETS", ("aab", "apk", "ios"))
        self.targets = {k: tk.BooleanVar(value=k in default_targets and (k != "ios" or IS_MAC))
                        for k in TARGET_LABELS}
        self.message = tk.StringVar(value="")
        self.status = tk.StringVar(value="Ready")
        self.preview = tk.StringVar()
        self.autoscroll = tk.BooleanVar(value=True)

        self._load_settings()
        self._build_ui()
        self._sync_commit()
        self.bump.trace_add("write", lambda *_: self._update_preview())
        self.refresh()
        self.protocol("WM_DELETE_WINDOW", self._on_close)
        self.after(100, self._drain)

    # ------------------------------------------------------------- layout

    def _build_ui(self) -> None:
        style = ttk.Style(self)
        if "clam" in style.theme_names() and not IS_WINDOWS:
            style.theme_use("clam")
        style.configure("Big.TLabel", font=("TkDefaultFont", 15, "bold"))
        style.configure("Muted.TLabel", foreground="#666")
        style.configure("Go.TButton", font=("TkDefaultFont", 11, "bold"), padding=(14, 6))

        outer = ttk.Frame(self, padding=12)
        outer.pack(fill="both", expand=True)

        # project summary
        top = ttk.Frame(outer)
        top.pack(fill="x")
        self.project_lbl = ttk.Label(top, style="Big.TLabel")
        self.project_lbl.pack(side="left")
        ttk.Button(top, text="Refresh", command=self.refresh).pack(side="right")
        self.details_lbl = ttk.Label(outer, style="Muted.TLabel", justify="left")
        self.details_lbl.pack(fill="x", pady=(2, 10))

        # options
        opts = ttk.LabelFrame(outer, text="Release", padding=10)
        opts.pack(fill="x")
        opts.columnconfigure(1, weight=1)

        ttk.Label(opts, text="Version change").grid(row=0, column=0, sticky="w")
        row = ttk.Frame(opts)
        row.grid(row=0, column=1, sticky="ew", padx=(8, 0))
        self.bump_entry = ttk.Entry(row, textvariable=self.bump, width=14)
        self.bump_entry.pack(side="left")
        for label, spec in (("Build +1", "+1"), ("Patch", "0.0.1+1"),
                            ("Minor", "0.1.0+1"), ("Major", "1.0.0+1")):
            ttk.Button(row, text=label, command=lambda s=spec: self.bump.set(s)).pack(side="left", padx=(6, 0))
        ttk.Label(opts, textvariable=self.preview, style="Big.TLabel").grid(
            row=1, column=1, sticky="w", padx=(8, 0), pady=(6, 0))

        ttk.Label(opts, text="Commit message").grid(row=2, column=0, sticky="w", pady=(8, 0))
        ttk.Entry(opts, textvariable=self.message).grid(row=2, column=1, sticky="ew", padx=(8, 0), pady=(8, 0))
        self.msg_hint = ttk.Label(opts, style="Muted.TLabel")
        self.msg_hint.grid(row=3, column=1, sticky="w", padx=(8, 0))

        ttk.Label(opts, text="Build").grid(row=4, column=0, sticky="w", pady=(8, 0))
        trow = ttk.Frame(opts)
        trow.grid(row=4, column=1, sticky="w", padx=(4, 0), pady=(8, 0))
        for key, label in TARGET_LABELS.items():
            cb = ttk.Checkbutton(trow, text=label, variable=self.targets[key],
                                 command=self._update_preview)
            cb.pack(side="left", padx=(0, 14))
            if key == "ios" and not IS_MAC:
                cb.configure(state="disabled", text="iOS (.ipa): needs a Mac")

        ttk.Label(opts, text="Settings file").grid(row=5, column=0, sticky="w", pady=(8, 0))
        erow = ttk.Frame(opts)
        erow.grid(row=5, column=1, sticky="w", padx=(8, 0), pady=(8, 0))
        self.env_box = ttk.Combobox(erow, textvariable=self.env_file, width=28, state="readonly")
        self.env_box.pack(side="left")
        ttk.Label(erow, text="passed as --dart-define-from-file", style="Muted.TLabel").pack(side="left", padx=(10, 0))

        crow = ttk.Frame(opts)
        crow.grid(row=6, column=1, sticky="w", padx=(4, 0), pady=(8, 0))
        ttk.Checkbutton(crow, text="Commit the release", variable=self.commit,
                        command=self._sync_commit).pack(side="left")
        self.merge_chk = ttk.Checkbutton(crow, variable=self.merge)
        self.merge_chk.pack(side="left", padx=(16, 0))

        steps = ttk.Label(opts, style="Muted.TLabel", justify="left", text=(
            "Steps: bump pubspec.yaml → build → commit → (merge) → open the release folders.\n"
            "If a build fails, pubspec.yaml goes back to the old version."))
        steps.grid(row=7, column=0, columnspan=2, sticky="w", pady=(8, 0))

        # actions
        bar = ttk.Frame(outer)
        bar.pack(fill="x", pady=10)
        self.run_btn = ttk.Button(bar, text="Release", style="Go.TButton", command=self.start)
        self.run_btn.pack(side="left")
        self.stop_btn = ttk.Button(bar, text="Stop", command=self.stop, state="disabled")
        self.stop_btn.pack(side="left", padx=(8, 0))
        self.progress = ttk.Progressbar(bar, mode="indeterminate", length=160)
        self.progress.pack(side="left", padx=(14, 0))
        ttk.Label(bar, textvariable=self.status).pack(side="left", padx=(10, 0))

        ttk.Button(bar, text="Open release folders", command=self.open_release_folders).pack(side="right")

        # log
        logf = ttk.Frame(outer)
        logf.pack(fill="both", expand=True)
        self.log = ScrolledText(logf, wrap="word", height=20, font=("Consolas" if IS_WINDOWS else "Menlo"
                                if platform.system() == "Darwin" else "DejaVu Sans Mono", 10),
                                background="#111317", foreground="#d6d6d6", insertbackground="#d6d6d6",
                                relief="flat", padx=10, pady=8)
        self.log.pack(fill="both", expand=True)
        self.log.configure(state="disabled")
        for tag, colour, bold in (("step", "#5fd7ff", True), ("cmd", "#8a8f98", False),
                                  ("warn", "#ffd75f", False), ("error", "#ff6b6b", True),
                                  ("ok", "#7ee787", True), ("note", "#c9a7ff", False)):
            self.log.tag_configure(tag, foreground=colour,
                                   font=(self.log.cget("font"), 10, "bold") if bold else None)

        foot = ttk.Frame(outer)
        foot.pack(fill="x", pady=(6, 0))
        ttk.Checkbutton(foot, text="Follow output", variable=self.autoscroll).pack(side="left")
        ttk.Button(foot, text="Copy log", command=self.copy_log).pack(side="right")
        ttk.Button(foot, text="Clear", command=self.clear_log).pack(side="right", padx=(0, 6))

    # ------------------------------------------------------------- state

    def refresh(self) -> None:
        main = getattr(self.cfg, "MAIN_BRANCH", "main")
        self.merge_chk.configure(text=f"Merge into '{main}' after committing (and switch back)")

        if not SCRIPT.is_file():
            self.project_lbl.configure(text="release.py not found")
            self.details_lbl.configure(text=f"Put release_gui.py next to release.py.\nLooked in: {HERE}")
            self.run_btn.configure(state="disabled")
            return
        if self.root_dir is None:
            self.project_lbl.configure(text="No Flutter project")
            self.details_lbl.configure(text="There's no pubspec.yaml in this folder or above it.")
            self.run_btn.configure(state="disabled")
            return

        version = read_version(self.root_dir)
        branch = git("symbolic-ref", "--short", "-q", "HEAD", cwd=self.root_dir) or "detached HEAD?"
        dirty = git("status", "--porcelain", cwd=self.root_dir)
        name = self.root_dir.name
        self.project_lbl.configure(text=f"{name}   {fmt(version) if version else '(no version line)'}")

        envs = sorted(p.relative_to(self.root_dir).as_posix()
                      for p in (self.root_dir / "env").glob("*.json")
                      if not p.name.startswith("env.example"))
        self.env_box.configure(values=envs)
        if envs and self.env_file.get() not in envs:
            self.env_file.set(envs[0])

        lines = [f"Folder: {self.root_dir}",
                 f"Branch: {branch}" + (f"   ({len(dirty.splitlines())} uncommitted change(s), they'll be in the release commit)" if dirty else "   (clean)")]
        if self.cfg is not None:
            lines.append("Last builds: " + "   ".join(
                f"{k.upper()} {self._age(k)}" for k in TARGET_LABELS if k in getattr(self.cfg, "OUTPUTS", {})))
        elif self.cfg_error:
            lines.append(f"Couldn't read release.py's settings: {self.cfg_error}")
        self.details_lbl.configure(text="\n".join(lines))
        self.current_version = version
        self._update_preview()
        if self.proc is None:
            self.run_btn.configure(state="normal" if version else "disabled")

    def _update_preview(self) -> None:
        version = getattr(self, "current_version", None)
        try:
            add = parse_bump(self.bump.get())
        except ValueError as exc:
            self.preview.set(f"⚠ {exc}")
            self.msg_hint.configure(text="")
            if self.proc is None:
                self.run_btn.configure(state="disabled")
            return
        if not version:
            self.preview.set("")
            return
        if not self._chosen_targets():
            self.preview.set("Tick at least one build")
            if self.proc is None:
                self.run_btn.configure(state="disabled")
            return
        new = tuple(a + b for a, b in zip(version, add))
        warn = "   ⚠ same build number: Play Console will reject it" if new[3] <= version[3] else ""
        self.preview.set(f"{fmt(version)}  →  {fmt(new)}{warn}")
        self.msg_hint.configure(text=f"Empty: \"Release {fmt(new)}\"")
        if self.proc is None:
            self.run_btn.configure(state="normal")

    # ------------------------------------------------------------- running

    def start(self) -> None:
        if self.proc is not None or self.root_dir is None:
            return
        try:
            add = parse_bump(self.bump.get())
        except ValueError as exc:
            messagebox.showerror("Version change", str(exc))
            return
        new = fmt(tuple(a + b for a, b in zip(self.current_version, add)))
        main = getattr(self.cfg, "MAIN_BRANCH", "main")
        targets = self._chosen_targets()
        what = [f"Release {fmt(self.current_version)} → {new}",
                "Builds: " + ", ".join(TARGET_LABELS[t] for t in targets),
                f"Settings: {self.env_file.get()}"]
        if not self.commit.get():
            what.append("Not committing: pubspec.yaml keeps the new version.")
        elif self.merge.get():
            what.append(f"Commits, then merges into '{main}'.")
        else:
            what.append("Commits on the current branch.")
        if not messagebox.askokcancel("Start the release?", "\n\n".join(what)):
            return

        cmd = [sys.executable, "-u", str(SCRIPT), "--ver", self.bump.get().strip(),
               "--only", ",".join(targets), "--env", self.env_file.get()]
        if not self.commit.get():
            cmd.append("--no-commit")
        elif self.merge.get():
            cmd.append("--merge-to-main")
        if self.message.get().strip():
            cmd += ["-m", self.message.get().strip()]

        env = dict(os.environ, NO_COLOR="1", PYTHONUNBUFFERED="1", PYTHONIOENCODING="utf-8")
        kwargs = {}
        if IS_WINDOWS:
            # no extra console window
            kwargs["creationflags"] = 0x08000000
        else:
            kwargs["start_new_session"] = True

        self.pubspec_before = (self.root_dir / "pubspec.yaml").read_bytes()
        self.passed_build = False
        self.stopping = False
        self.last_transient = False
        self._save_settings()
        self.clear_log()
        self._write(f"$ release.py {' '.join(cmd[3:])}\n", "cmd")
        try:
            self.proc = subprocess.Popen(cmd, cwd=self.root_dir, env=env, stdout=subprocess.PIPE,
                                         stderr=subprocess.STDOUT, stdin=subprocess.DEVNULL, **kwargs)
        except OSError as exc:
            self.proc = None
            messagebox.showerror("Couldn't start", str(exc))
            return

        self.started = time.monotonic()
        self.run_btn.configure(state="disabled")
        self.stop_btn.configure(state="normal")
        self.bump_entry.configure(state="disabled")
        self.progress.start(12)
        self.status.set("Starting…")
        threading.Thread(target=self._reader, args=(self.proc,), daemon=True).start()
        self.after(1000, self._tick)

    def _reader(self, proc: subprocess.Popen) -> None:
        """Reads the child's output in chunks. Flutter redraws progress lines
        with \\r, so a \\r starts a fresh line here instead of piling up."""
        buf = b""
        assert proc.stdout is not None
        while True:
            chunk = proc.stdout.read1(4096) if hasattr(proc.stdout, "read1") else proc.stdout.read(1)
            if not chunk:
                break
            buf += chunk
            while True:
                cut = min([i for i in (buf.find(b"\n"), buf.find(b"\r")) if i >= 0], default=-1)
                if cut < 0:
                    break
                ended_by_cr = buf[cut:cut + 1] == b"\r" and buf[cut + 1:cut + 2] != b"\n"
                line, buf = buf[:cut], buf[cut + 1:]
                if line.strip():
                    self.lines.put((line.decode("utf-8", "replace") + "\n", ended_by_cr))
        if buf.strip():
            self.lines.put((buf.decode("utf-8", "replace") + "\n", False))
        self.lines.put(("__exit__", proc.wait()))

    def _drain(self) -> None:
        try:
            for _ in range(500):
                item = self.lines.get_nowait()
                if item[0] == "__exit__":
                    self._finished(item[1])
                else:
                    self._log_line(*item)
        except queue.Empty:
            pass
        self.after(60, self._drain)

    def _log_line(self, line: str, transient: bool = False) -> None:
        # A progress line (redrawn with \r) replaces the previous progress line.
        if self.last_transient:
            self.log.configure(state="normal")
            self.log.delete("end-2l linestart", "end-1l linestart")
            self.log.configure(state="disabled")
        self.last_transient = transient
        text = line.rstrip("\n")
        tag = None
        if text.startswith("==> "):
            tag = "step"
            self.status.set(text[4:])
            if text.startswith(("==> Committing", "==> Merging", "==> Opening", "==> Done",
                                "==> Finished")):
                self.passed_build = True
        elif text.startswith("$ "):
            tag = "cmd"
        elif text.startswith("ERROR"):
            tag = "error"
        elif text.startswith("WARNING"):
            tag = "warn"
        elif text.startswith("✓") or "Built build/" in text:
            tag = "ok"
        elif "not committing (--no-commit)" in text:
            self.passed_build = True
        self._write(line, tag)

    def _write(self, text: str, tag: str | None = None) -> None:
        self.log.configure(state="normal")
        self.log.insert("end", text, tag or ())
        # keep the widget fast on very long builds
        if int(self.log.index("end-1c").split(".")[0]) > 6000:
            self.log.delete("1.0", "1000.0")
        self.log.configure(state="disabled")
        if self.autoscroll.get():
            self.log.see("end")

    def _tick(self) -> None:
        if self.proc is None:
            return
        m, s = divmod(int(time.monotonic() - self.started), 60)
        self.title(f"Release · {m}:{s:02d}")
        self.after(1000, self._tick)

    def _finished(self, code: int) -> None:
        self.proc = None
        self.progress.stop()
        self.stop_btn.configure(state="disabled")
        self.bump_entry.configure(state="normal")
        self.title("Release")
        m, s = divmod(int(time.monotonic() - self.started), 60)

        restored = self._restore_pubspec_if_needed(code)
        if code == 0:
            self.status.set(f"Done in {m}m {s:02d}s")
            self._write(f"\n✓ Finished in {m}m {s:02d}s\n", "ok")
            self.bell()
        else:
            reason = "Stopped" if self.stopping else f"Failed (exit code {code})"
            self.status.set(f"{reason} after {m}m {s:02d}s")
            self._write(f"\n✗ {reason}\n", "error")
            if restored:
                self._write("pubspec.yaml was put back to the version from before the run.\n", "note")
        self.refresh()

    def _restore_pubspec_if_needed(self, code: int) -> bool:
        """release.py puts pubspec.yaml back itself when a build fails or it's
        interrupted. If it was killed before it could (Stop on Windows), do it
        here, but only while it was still building: after that the new version
        is committed and must stay."""
        if code == 0 or self.passed_build or self.pubspec_before is None or self.root_dir is None:
            return False
        pubspec = self.root_dir / "pubspec.yaml"
        try:
            if pubspec.read_bytes() != self.pubspec_before:
                pubspec.write_bytes(self.pubspec_before)
                return True
        except OSError:
            pass
        return False

    def stop(self) -> None:
        proc = self.proc
        if proc is None:
            return
        if not messagebox.askyesno("Stop the release?",
                                   "Stops the build. If it's still building, pubspec.yaml goes back "
                                   "to the old version.\n\nSteps that already ran (a commit, a push) "
                                   "are not undone."):
            return
        self.stopping = True
        self.status.set("Stopping…")
        if IS_WINDOWS:
            # No console to send Ctrl+C to: end flutter and gradle with it;
            # pubspec.yaml is then put back by this window (see _finished).
            self._force_kill(proc)
            return
        try:
            os.killpg(proc.pid, signal.SIGINT)  # release.py treats it like Ctrl+C
        except OSError:
            pass
        self.after(8000, lambda: self._force_kill(proc))

    def _force_kill(self, proc: subprocess.Popen) -> None:
        if proc.poll() is None:
            try:
                if IS_WINDOWS:
                    subprocess.run(["taskkill", "/F", "/T", "/PID", str(proc.pid)],
                                   capture_output=True, **_no_window())
                else:
                    os.killpg(proc.pid, signal.SIGKILL)
            except OSError:
                pass

    # ------------------------------------------------------------- buttons

    def open_release_folders(self) -> None:
        if self.root_dir is None or self.cfg is None:
            return
        found = False
        for key in self._chosen_targets() or list(TARGET_LABELS):
            path = self.cfg.output_path(self.root_dir, key)
            if path is not None:
                self.cfg.reveal(path)
                found = True
        if not found:
            messagebox.showinfo("No builds yet", "There are no release builds in build/ yet.")

    def _chosen_targets(self) -> list[str]:
        return [k for k, v in self.targets.items() if v.get() and (k != "ios" or IS_MAC)]

    def _sync_commit(self) -> None:
        self.merge_chk.configure(state="normal" if self.commit.get() else "disabled")

    def _age(self, key: str) -> str:
        path = self.cfg.output_path(self.root_dir, key) if self.cfg and self.root_dir else None
        if path is None:
            return "—"
        mins = int((time.time() - path.stat().st_mtime) // 60)
        return "just now" if mins < 1 else f"{mins} min ago" if mins < 60 else \
            f"{mins // 60} h ago" if mins < 1440 else f"{mins // 1440} d ago"

    def clear_log(self) -> None:
        self.log.configure(state="normal")
        self.log.delete("1.0", "end")
        self.log.configure(state="disabled")

    def copy_log(self) -> None:
        self.clipboard_clear()
        self.clipboard_append(self.log.get("1.0", "end-1c"))
        self.status.set("Log copied")

    # ------------------------------------------------------------- settings

    def _load_settings(self) -> None:
        try:
            data = json.loads(SETTINGS.read_text(encoding="utf-8"))
            self.bump.set(data.get("bump", "+1"))
            self.merge.set(bool(data.get("merge", False)))
            self.commit.set(bool(data.get("commit", True)))
            if data.get("env"):
                self.env_file.set(data["env"])
            for k, v in data.get("targets", {}).items():
                if k in self.targets:
                    self.targets[k].set(bool(v) and (k != "ios" or IS_MAC))
        except (OSError, ValueError):
            pass

    def _save_settings(self) -> None:
        try:
            SETTINGS.write_text(json.dumps({
                "bump": self.bump.get(), "merge": self.merge.get(), "commit": self.commit.get(),
                "env": self.env_file.get(), "targets": {k: v.get() for k, v in self.targets.items()}}),
                                encoding="utf-8")
        except OSError:
            pass

    def _on_close(self) -> None:
        if self.proc is not None:
            if not messagebox.askyesno("A release is running",
                                       "Close the window? The release keeps running without it, "
                                       "and its output won't be shown."):
                return
        self.destroy()


if __name__ == "__main__":
    if IS_WINDOWS:
        try:  # sharp text on high-DPI screens
            import ctypes
            ctypes.windll.shcore.SetProcessDpiAwareness(1)
        except Exception:
            pass
    ReleaseApp().mainloop()