"""Export a committed version for building, and lay out a game folder to test it in."""
import json
import os
from pathlib import Path
import shutil
import subprocess

from build import ROOT, MANIFEST, save_json

EXPORT = ROOT / "dist" / "committed"          # files of the exported commit
EXPORT_STATE = ROOT / "dist" / "committed.json"
GAME = ROOT / "dist" / "candidate_game"       # hard links to the game, plus the packages under test
TESTS = "tools/cavalry_tests"
PROBES = "tools/faction_tests"
GAME_DIRS = ("data", "win32", "cursors", "Video")


def git(*args, data=None, env=None):
    proc = subprocess.run(["git", "-c", "core.quotepath=off", *args], cwd=ROOT, input=data,
                          capture_output=True, env={**os.environ, **(env or {})})
    if proc.returncode:
        raise ValueError(f"git {args[0]} failed: {proc.stderr.decode('utf-8', 'replace').strip()}")
    return proc.stdout


def deployable_paths(manifest):
    return [MANIFEST.name, *([manifest["local_release"]] if "local_release" in manifest else []), TESTS, PROBES,
            *manifest["patches"], *(m["directory"] for m in manifest["modules"])]


def uncommitted(paths):
    """Deployable files on disk that differ from HEAD, new files included."""
    fields = git("status", "--porcelain", "-z", "--untracked-files=all", "--", *paths).decode("utf-8").split("\0")
    names = []
    while fields:
        entry = fields.pop(0)
        if entry:
            names.append(entry[3:])
            if "R" in entry[:2] or "C" in entry[:2]:
                fields.pop(0)
    return sorted(names)


def export_commit(ref="HEAD"):
    """Write the deployable files of `ref` to dist/committed; only files that changed are rewritten."""
    try:
        commit = git("rev-parse", "--verify", f"{ref}^{{commit}}").decode().strip()
    except ValueError:
        raise ValueError(f"No such commit: {ref}") from None
    manifest = json.loads(git("show", f"{commit}:{MANIFEST.name}").decode("utf-8"))
    listing = git("ls-tree", "-r", "-z", commit, "--", ".gitattributes", *deployable_paths(manifest))
    wanted = {}
    for line in filter(None, listing.decode("utf-8").split("\0")):
        head, name = line.split("\t", 1)
        wanted[name] = head.split()[2]
    try:
        state = json.loads(EXPORT_STATE.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        state = {}
    if state.get(".gitattributes", [None])[0] != wanted.get(".gitattributes"):
        state = {}                            # line-ending rules changed: write everything again

    def stamp(name):
        try:
            st = (EXPORT / name).stat()
        except OSError:
            return None
        return [wanted[name], st.st_size, st.st_mtime_ns]

    EXPORT.mkdir(parents=True, exist_ok=True)
    for folder, _, files in os.walk(EXPORT, topdown=False):
        for file in files:
            path = Path(folder, file)
            if path.relative_to(EXPORT).as_posix() not in wanted:
                path.unlink()
        if Path(folder) != EXPORT and not os.listdir(folder):
            os.rmdir(folder)
    stale = [name for name in wanted if state.get(name) is None or state[name] != stamp(name)]
    if stale:
        index = EXPORT.with_suffix(".index")  # a private index: the real one may hold staged work
        env = {"GIT_INDEX_FILE": str(index)}
        try:
            git("read-tree", commit, env=env)
            git("checkout-index", "-f", "-z", "--stdin", f"--prefix={EXPORT.relative_to(ROOT).as_posix()}/",
                data="\0".join(stale).encode("utf-8"), env=env)
        finally:
            index.unlink(missing_ok=True)
    save_json(EXPORT_STATE, {name: stamp(name) for name in wanted})
    subject = git("show", "-s", "--format=%s", commit).decode("utf-8", "replace").strip()
    return EXPORT, {"commit": commit, "subject": subject}


def make_game(desired, recycle):
    """Mirror the game with hard links, with the packages of `desired` in place of the live ones."""
    game_root = ROOT.parent
    wanted = {}
    for name in GAME_DIRS:
        for file in (game_root / name).rglob("*"):
            if file.is_file() and not (name == "data" and file.suffix.casefold() == ".zip"):
                wanted[file.relative_to(game_root)] = file
    for name, (source, _) in desired.items():
        wanted[Path("data", name)] = source
    # The launcher keeps a copy of itself next to these folders; that one may stay.
    for file in [f for name in GAME_DIRS for f in (GAME / name).rglob("*") if f.is_file()]:
        source = wanted.get(file.relative_to(GAME))
        if source is None and file.stat().st_nlink == 1:
            recycle(file)                     # something left behind by a run, such as a test package
        elif source is None or not file.samefile(source):
            file.unlink()                     # only a link or an old build output
    for relative, source in wanted.items():
        target = GAME / relative
        if not target.exists():
            target.parent.mkdir(parents=True, exist_ok=True)
            try:
                os.link(source, target)
            except OSError:
                shutil.copy2(source, target)  # another drive or a file system without hard links
    return GAME
