"""Refresh a private game directory from the active installation, never from dist/modular."""
import argparse
import os
import shutil
import tempfile
from zipfile import ZipFile, ZIP_DEFLATED
from audit import AI, GAME, HERE, ROOT, RULES, digest, installed

LIVE = AI / "private_game"
TEST = ROOT / "dist" / "private_plan_b_test"
ADDON = "zzz_private_plan_b.zip"


def publish(temp, dst):
    if dst.is_symlink():
        raise ValueError(f"Refusing link: {dst}")
    if dst.exists() and digest(temp) == digest(dst):
        return
    os.replace(temp, dst)


def package(src, temp, changes, extra):
    with ZipFile(src) as original, ZipFile(temp / RULES, "w", ZIP_DEFLATED, compresslevel=2) as out:
        if not changes.keys() <= set(original.namelist()) or extra.keys() & set(original.namelist()):
            raise ValueError("Incompatible rules package")
        for name in original.namelist():
            out.writestr(name, changes[name] if name in changes else original.read(name))
    with ZipFile(temp / ADDON, "w", ZIP_DEFLATED) as out:
        for name, data in extra.items():
            out.writestr(name, data)
    for f in (RULES, ADDON):
        with ZipFile(temp / f) as z:
            if z.testzip() or len(set(z.namelist())) != len(z.namelist()):
                raise ValueError(f"Bad private ZIP: {f}")


def refresh(test=False, *, candidate=False):
    from client import assemble, BRIDGE, once
    from backend import PORT, CANDIDATE_PORT
    if candidate and not test:
        raise ValueError("Candidate bridge is restricted to the test mirror")
    paths, source = installed()
    target = TEST if test else LIVE
    if target.resolve() != target or (target / "data").resolve() != target / "data":
        raise ValueError("Unexpected mirror location")
    data = target / "data"
    data.mkdir(parents=True, exist_ok=True)
    changes, extra = assemble(paths[RULES])
    if candidate:
        extra[BRIDGE] = once(extra[BRIDGE], f"http://127.0.0.1:{PORT}", f"http://127.0.0.1:{CANDIDATE_PORT}")
    with tempfile.TemporaryDirectory(dir=target) as scratch:
        stage = type(target)(scratch)
        package(paths[RULES], stage, changes, extra)
        for folder in ("data", "win32", "cursors", "Video"):
            for f in (GAME / folder).rglob("*"):
                if not f.is_file() or (folder == "data" and f.suffix.lower() == ".zip"):
                    continue
                dst = target / f.relative_to(GAME)
                if dst.resolve() != dst:
                    raise ValueError(f"Unexpected link: {dst}")
                if dst.exists() and f.samefile(dst):
                    continue
                dst.parent.mkdir(parents=True, exist_ok=True)
                link = stage / "asset"
                os.link(f, link)
                os.replace(link, dst)
        for name, path in paths.items():
            if name == RULES:
                continue
            dst = data / name
            if dst.exists() and digest(dst) == source["packages"][name]:
                continue
            shutil.copyfile(path, stage / name)
            if digest(stage / name) != source["packages"][name]:
                raise ValueError(f"Concurrent update: {name}")
            publish(stage / name, dst)
        if installed()[1] != source:
            raise ValueError("Game changed during refresh")
        for name in (RULES, ADDON):
            publish(stage / name, data / name)
        for stale in data.glob("*.zip"):
            if stale.name not in paths and stale.name != ADDON:
                raise ValueError(f"Unexpected package in private mirror: {stale}")
    print("Private build", target, source["origin"], len(extra), "private files")
    return target


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--test", action="store_true")
    refresh(p.parse_args().test)
