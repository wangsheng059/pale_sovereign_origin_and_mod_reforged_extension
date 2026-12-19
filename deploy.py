"""Apply or roll back a local bundle deployment using retained ZIP files."""
import argparse
from concurrent.futures import ThreadPoolExecutor
import json
from pathlib import Path
import shutil
import subprocess
import sys
from tempfile import TemporaryDirectory
from datetime import datetime

from build import ROOT, MANIFEST, file_sha, run_build, save_json


def game_running():
    proc = subprocess.run(["tasklist.exe", "/FO", "CSV", "/NH"], check=True,
                          capture_output=True, text=True, errors="replace")
    return any(line.casefold().startswith(('"bb-launcher-gog.exe",', '"battlebrothers.exe",'))
               for line in proc.stdout.splitlines())


def hash_paths(paths):
    paths = list(paths)
    if not paths:
        return {}
    workers = min(4, len(paths))
    if workers > 1:
        with ThreadPoolExecutor(max_workers=workers) as pool:
            digests = list(pool.map(file_sha, paths))
    else:
        digests = [file_sha(p) for p in paths]
    return {p.name: digest for p, digest in zip(paths, digests)}


def stat_zip_dir(data):
    stats = {}
    for p in data.glob("*.zip"):
        st = p.stat()
        stats[p.name] = (st.st_size, st.st_mtime_ns)
    return stats


def desired_files(manifest, snapshot, profile, enable_groups):
    if profile == "original":
        return {s["name"]: (snapshot / "packages" / s["name"], s["sha256"])
                for s in manifest["sources"] if not s.get("modular_only")}
    build = ROOT / "dist" / profile
    report = json.loads((build / "deployment.json").read_text(encoding="utf-8"))
    if set(report["generated"]) != set(manifest["outputs"]):
        raise ValueError("Deployment requires a complete build")
    enabled = set(enable_groups or manifest["outputs"])
    if enabled - set(manifest["outputs"]):
        raise ValueError(f"Invalid output name: {enabled - set(manifest['outputs'])}")
    desired = {s["name"]: (snapshot / "packages" / s["name"], s["sha256"])
               for s in manifest["sources"]
               if s["output"] not in enabled and (profile == "modular" or not s.get("modular_only"))}
    desired.update({name: (build / name, report["generated"][name]) for name in enabled})
    return desired


def deploy(data, snapshot, desired, profile):
    ledger = snapshot / "active.json"
    reference = ledger if ledger.exists() else snapshot / "original.json"
    previous = json.loads(reference.read_text(encoding="utf-8"))
    pre_paths = list(data.glob("*.zip"))
    pre_stats = {p.name: (p.stat().st_size, p.stat().st_mtime_ns) for p in pre_paths}
    current = hash_paths(pre_paths)
    if current != previous:
        raise ValueError(f"Active files differ from ledger: "
                         f"{sorted(n for n in current.keys() | previous.keys() if current.get(n) != previous.get(n))}")
    target = {name: checksum for name, (_, checksum) in desired.items()}
    changed = {name for name in current.keys() | target.keys() if current.get(name) != target.get(name)}
    if not changed:
        print(f"Already active: {profile} ({len(target)} ZIPs, 0 changed)")
        return
    if game_running():
        raise ValueError("Exit Battle Brothers and its launcher first")
    retained = snapshot / "deployments" / datetime.now().strftime("%Y%m%d-%H%M%S-%f")
    retained.mkdir(parents=True)
    save_json(retained / "previous.json", previous)
    save_json(retained / "next.json", target)
    removed, added = [], []
    with TemporaryDirectory(prefix="deploy-", dir=snapshot) as temp:
        staging = Path(temp)
        for name in sorted(changed & desired.keys()):
            source, checksum = desired[name]
            staged = staging / name
            shutil.copy2(source, staged)
            if file_sha(staged) != checksum:
                raise ValueError(f"Deploy source changed: {source}")
        if game_running():
            raise ValueError("The game started during staging")
        try:
            for name in sorted(changed & current.keys()):
                (data / name).rename(retained / name)
                removed.append(name)
            for name in sorted(changed & target.keys()):
                (staging / name).rename(data / name)
                added.append(name)
            post_stats = stat_zip_dir(data)
            if set(post_stats) != set(target):
                raise ValueError("Final deployment file list did not match target")
            # Re-hash all newly placed files plus any untouched file whose stat shifted during swap.
            verify_names = set(added)
            for name in target.keys() - verify_names:
                if post_stats.get(name) != pre_stats.get(name):
                    verify_names.add(name)
            post_hashes = dict(current)
            for name in removed:
                post_hashes.pop(name, None)
            post_hashes.update(hash_paths(data / name for name in sorted(verify_names)))
            if post_hashes != target:
                raise ValueError("Final deployment did not match target")
            save_json(staging / "active.json", target)
            (staging / "active.json").replace(ledger)
        except Exception:
            for name in reversed(added):
                (data / name).rename(staging / name)
            for name in reversed(removed):
                (retained / name).rename(data / name)
            raise
    replaced_summary = ", ".join(sorted(added)) if added else "none"
    print(f"Deployed {profile}: {len(current)} -> {len(target)} ZIPs "
          f"(replaced {len(added)}: {replaced_summary})")
    print(f"Retained replaced files in {retained}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    profiles = ("original", "repack", "modular")
    choice = parser.add_mutually_exclusive_group(required=True)
    choice.add_argument("profile", nargs="?", choices=profiles)
    choice.add_argument("--profile", dest="named_profile", choices=profiles)
    parser.add_argument("--group", action="append", help="Deploy only these bundle groups")
    parser.add_argument("--build", action="store_true",
                        help="Run incremental build for the profile in-process before deploying")
    parser.add_argument("--full", action="store_true",
                        help="With --build, force uncached source hashing and full rebuild")
    args = parser.parse_args()
    profile = args.named_profile or args.profile
    if args.full and not args.build:
        parser.error("--full requires --build")
    if args.build:
        if profile == "original":
            parser.error("--build cannot be used with profile 'original'")
        run_build(command="build", profile=profile, full=args.full)
    manifest = json.loads(MANIFEST.read_text(encoding="utf-8"))
    snapshot = ROOT.parent / manifest["snapshot"]
    deploy(ROOT.parent / "data", snapshot,
           desired_files(manifest, snapshot, profile, args.group), profile)


if __name__ == "__main__":
    sys.stdout.reconfigure(errors="backslashreplace")
    main()
