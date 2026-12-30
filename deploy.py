"""Build, test and install the local bundles, or roll back to retained ZIP files.

A modular deployment is built from a commit, never from half-finished files on disk, and has to pass the
live test groups in a separate game folder before anything in data\\ is replaced.
"""
import argparse
from contextlib import ExitStack, contextmanager
from concurrent.futures import ThreadPoolExecutor
import json
from pathlib import Path
import shutil
import subprocess
import sys
from zipfile import BadZipFile, ZipFile
from tempfile import TemporaryDirectory
from datetime import datetime

from build import ROOT, MANIFEST, candidate_guard, file_sha, run_build, save_json
import candidate
from deploy_checks import auto_groups, bundle_deltas, changed_units, check_changed_scripts

sys.path.insert(0, str(ROOT / candidate.TESTS))
import run_suite
import quick_checks
import care_scope
import scoped_checks
import deploy_probes
import deploy_routes

SOUNDTRACK_ZIP = "亡灵主宰音乐包.zip"
LEGACY_SOUNDTRACK_ZIPS = ("zz_local_soundtrack.zip",)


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
        return {s["name"]: (snapshot / "packages" / s.get("archive", s["name"]), s["sha256"])
                for s in manifest["sources"] if not s.get("modular_only")}
    build = ROOT / "dist" / profile
    report = json.loads((build / "deployment.json").read_text(encoding="utf-8"))
    if set(report["generated"]) != set(manifest["outputs"]):
        raise ValueError("Deployment requires a complete build")
    enabled = set(enable_groups or manifest["outputs"])
    if enabled - set(manifest["outputs"]):
        raise ValueError(f"Invalid output name: {enabled - set(manifest['outputs'])}")
    desired = {s["name"]: (snapshot / "packages" / s.get("archive", s["name"]), s["sha256"])
               for s in manifest["sources"]
               if s["output"] not in enabled and not (profile == "modular" and s.get("legacy_only"))
               and (profile == "modular" or not s.get("modular_only"))}
    desired.update({name: (build / name, report["generated"][name]) for name in enabled})
    return desired


def read_json(path):
    return json.loads(path.read_text(encoding="utf-8"))


def live_packages(data, snapshot):
    """Hashes of the ZIPs in data\\, which must be exactly what the last deployment left there."""
    ledger = snapshot / "active.json"
    previous = read_json(ledger if ledger.exists() else snapshot / "original.json")
    current = hash_paths(data.glob("*.zip"))
    if current != previous:
        raise ValueError(f"Active files differ from ledger: "
                         f"{sorted(n for n in current.keys() | previous.keys() if current.get(n) != previous.get(n))}")
    return current


def describe(origin):
    if origin.get("label"):
        return origin["label"]
    if origin.get("commit"):
        return f"{origin['commit'][:8]} {origin['subject']}"
    return "working tree (uncommitted files included)"


def resolve_tests(raw):
    groups = []
    for name in raw.lower().split(","):
        name = name.strip()
        if not name:
            continue
        if name.startswith("fr"):
            deploy_probes.native_id(name)
            groups.append(name)
        elif name in scoped_checks.SLICES:
            groups.append(name)
        else:
            groups.extend(run_suite.resolve_groups(name))
    if not groups:
        raise ValueError("No test groups specified")
    return list(dict.fromkeys(groups))


@contextmanager
def selected_tests(tests, groups, care=None):
    """Register only the chosen inputs, with the same identities in plan and execution."""
    with ExitStack() as stack:
        if care:
            stack.enter_context(care_scope.bind(run_suite, tests, care))
        if any(g in quick_checks.SHORT.values() for g in groups):
            stack.enter_context(quick_checks.prepare(run_suite, tests, groups))
        stack.enter_context(scoped_checks.prepare(run_suite, tests, groups))
        stack.enter_context(deploy_probes.prepare(run_suite, tests, groups))
        yield


def run_selected(groups, packages, origin):
    """Fail early on specific probes. Do not split the ordinary single-launch suite."""
    probes = [g for g in groups if g.startswith("fr")]
    daily = [g for g in groups if g in quick_checks.SHORT.values()]
    main = [g for g in groups if g not in probes and g not in daily]
    if probes:
        rc, failed = deploy_probes.execute(run_suite, probes, packages, origin, ROOT / "dist/faction_runs")
        if rc or failed:
            return rc, failed
    if daily:
        rc, failed = quick_checks.run(run_suite, daily, packages, origin)
        if rc or failed:
            return rc, failed
    return run_suite.run_live_groups(main, packages=packages, origin=origin) if main else (0, [])


def syntax_preflight(delta, desired, refresh=False):
    count = check_changed_scripts(delta or {}, desired, run_suite.compile_nut,
                                  cache_path=ROOT / "dist" / "syntax_passes.json",
                                  sq_exe=run_suite.SQ_EXE, refresh=refresh)
    if count:
        print(f"Syntax preflight: {count} changed scripts from final ZIPs passed")


def test_candidate(desired, groups, origin, tests_dir, retest, delta=None, *, full=False):
    """Run the live test groups on the new packages in a mirror of the game; data\\ is not touched."""
    if game_running():
        raise ValueError("Exit Battle Brothers and its launcher first")
    packages = {name: checksum for name, (_, checksum) in desired.items()}
    # Use the tested commit's scripts for cache identity, but avoid rebuilding
    # or re-hashing a full game mirror when every requested group already passed.
    run_suite.use_game(candidate.GAME, tests_dir)
    to_run = []
    for group in groups:
        if not retest and run_suite.already_passed(group, packages):
            print(f"  [SKIP] {group}: these exact packages already passed")
            continue
        to_run.append(group)
    if not to_run:
        return []
    # Explicit groups do not need a ZIP diff until at least one cache miss.
    if callable(delta):
        delta = delta()
    syntax_preflight(delta, desired, refresh=full or retest)
    game = candidate.make_game(desired, run_suite.move_to_recycle_bin)
    run_suite.use_game(game, tests_dir)
    if run_suite.package_hashes() != packages:
        raise ValueError("The candidate folder does not hold the packages that were built")
    code, failed = run_selected(to_run, packages, describe(origin))
    if code not in (0, 1):
        raise ValueError(f"Live test suite could not complete (code {code}); nothing was deployed")
    if code and not failed:
        raise ValueError("Suite failed without a group verdict. Nothing was deployed.")
    if not failed and run_suite.package_hashes() != packages:
        run_suite.begin_attempt(to_run, packages)
        raise ValueError("The candidate packages changed during testing")
    return failed


def verify_archive(path):
    """Check staged contents before touching the installed bundles."""
    try:
        with ZipFile(path) as archive:
            names = archive.namelist()
            if not names or len(names) != len(set(names)):
                raise ValueError(f"Empty or duplicate ZIP entries in {path.name}")
            bad = archive.testzip()
            if bad is not None:
                raise ValueError(f"Corrupt ZIP entry: {path.name} / {bad}")
    except (BadZipFile, OSError) as exc:
        raise ValueError(f"Unreadable ZIP {path.name}: {exc}") from exc


def verify_install(deep):
    """A separate Python process starts with the real game paths, never the test mirror."""
    command = [sys.executable, "-X", "utf8", str(ROOT / candidate.TESTS / "check_install.py"), "--launch"]
    if deep:
        command.append("--deep")
    if subprocess.run(command, cwd=ROOT).returncode:
        raise ValueError("Installed game failed its clean startup or package verification")


def deploy(data, snapshot, desired, profile, origin, expected_active=None, *, verify=None):
    ledger = snapshot / "active.json"
    pre_stats = stat_zip_dir(data)
    current = live_packages(data, snapshot)
    if expected_active is not None and expected_active != current:
        raise ValueError("Active deployment changed during testing. Build again against the new baseline.")
    target = {name: checksum for name, (_, checksum) in desired.items()}
    changed = {name for name in current.keys() | target.keys() if current.get(name) != target.get(name)}
    provenance = {"origin": describe(origin) if origin else profile, "packages": target}
    if not changed:
        if verify:
            verify()
            if stat_zip_dir(data) != pre_stats or read_json(ledger) != current:
                raise ValueError("Active packages changed during clean startup")
        with TemporaryDirectory(prefix="provenance-", dir=snapshot) as temp:
            source = Path(temp) / "active_source.json"
            save_json(source, provenance)
            source.replace(snapshot / source.name)
        print(f"Already active: {profile} ({len(target)} ZIPs, 0 changed)")
        return
    if game_running():
        raise ValueError("Exit Battle Brothers and its launcher first")
    retained = snapshot / "deployments" / datetime.now().strftime("%Y%m%d-%H%M%S-%f")
    retained.mkdir(parents=True)
    save_json(retained / "previous.json", current)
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
            if profile in ("modular", "soundtrack") and (name.startswith("zz_local_") or name == SOUNDTRACK_ZIP):
                verify_archive(staged)
        if game_running():
            raise ValueError("The game started during staging")
        if stat_zip_dir(data) != pre_stats:
            raise ValueError("Active files changed while staging. Nothing was replaced.")
        source_ledger = snapshot / "active_source.json"
        if source_ledger.is_file():
            shutil.copy2(source_ledger, retained / "previous_source.json")
        save_json(staging / "active.json", target)
        save_json(staging / "active_source.json", provenance)
        ledger_backup = staging / "previous_active.json"
        if ledger.is_file():
            shutil.copy2(ledger, ledger_backup)
        source_updated = ledger_updated = False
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
            (staging / "active_source.json").replace(source_ledger)
            source_updated = True
            (staging / "active.json").replace(ledger)
            ledger_updated = True
            if verify:
                verify()
                if (stat_zip_dir(data) != post_stats or read_json(ledger) != target
                        or read_json(source_ledger) != provenance):
                    raise ValueError("Installation changed during clean startup")
        except (Exception, KeyboardInterrupt) as exc:
            if ledger_updated:
                # A menu launch takes time. Refuse to undo another user's concurrent change.
                if (game_running() or stat_zip_dir(data) != post_stats
                        or read_json(ledger) != target or read_json(source_ledger) != provenance
                        or hash_paths(data.glob("*.zip")) != target):
                    raise ValueError("Post-install check failed; the game is running or installation changed. "
                                     f"Automatic rollback stopped. Previous packages: {retained}") from exc
            for name in reversed(added):
                (data / name).rename(staging / name)
            for name in reversed(removed):
                (retained / name).rename(data / name)
            if source_updated:
                backup = retained / "previous_source.json"
                if backup.is_file():
                    backup.replace(source_ledger)
                else:
                    source_ledger.replace(staging / "active_source.json")
            if ledger_updated:
                if ledger_backup.is_file():
                    ledger_backup.replace(ledger)
                else:
                    ledger.replace(staging / "active.json")
                if live_packages(data, snapshot) != current:
                    raise ValueError("Restored files differ from previous deployment") from exc
                print("Post-install check failed. Restored the previous ZIPs and ledgers.", file=sys.stderr)
            raise
    replaced_summary = ", ".join(sorted(added)) if added else "none"
    print(f"Deployed {profile}: {len(current)} -> {len(target)} ZIPs "
          f"(replaced {len(added)}: {replaced_summary})")
    print(f"Retained replaced files in {retained}")


def _resolve_soundtrack_artifact(profile_dir):
    isolated = ROOT / "dist" / "modular" / "isolated" / SOUNDTRACK_ZIP
    for folder in (isolated, profile_dir):
        report_path = folder / "deployment.json"
        archive_path = folder / SOUNDTRACK_ZIP
        if report_path.is_file() and archive_path.is_file():
            report = read_json(report_path)
            checksum = report.get("generated", {}).get(SOUNDTRACK_ZIP)
            if checksum:
                return archive_path, checksum, report.get("origin", {})
    raise ValueError(f"Built {SOUNDTRACK_ZIP} not found. Run 'deploy.py soundtrack --build' first.")


def run_soundtrack_deployment(args):
    tree, origin = ROOT, None
    if args.build and args.working_tree:
        origin = {"working_tree": True}
    elif args.build:
        tree, origin = candidate.export_commit(args.commit or "HEAD")
        left_out = candidate.uncommitted(["integration/optional_soundtrack"])
        print(f"Building {SOUNDTRACK_ZIP} from {describe(origin)}")
        if left_out:
            print(f"Not included, {len(left_out)} uncommitted soundtrack file(s): {', '.join(left_out[:6])}"
                  + (" ..." if len(left_out) > 6 else ""))
    if args.build:
        run_build(command="build", profile="modular", group=SOUNDTRACK_ZIP,
                  full=args.full, tree=tree, origin=origin)

    archive_path, checksum, built_origin = _resolve_soundtrack_artifact(ROOT / "dist" / "modular")
    if not args.build:
        origin = built_origin
        if not origin.get("commit") and not args.working_tree:
            raise ValueError(f"{SOUNDTRACK_ZIP} was built from uncommitted files. "
                             "Run 'deploy.py soundtrack --build' to build HEAD, or add --working-tree to use it anyway")
    if file_sha(archive_path) != checksum:
        raise ValueError(f"Candidate file differs from its build manifest: {archive_path}")
    if args.test_only:
        print(f"Built standalone soundtrack: {archive_path} ({archive_path.stat().st_size:,} bytes, sha256={checksum[:16]})")
        return

    manifest = read_json(tree / MANIFEST.name)
    snapshot = ROOT.parent / manifest["snapshot"]
    data = ROOT.parent / "data"
    current = live_packages(data, snapshot)
    desired = {
        name: (data / name, digest)
        for name, digest in current.items()
        if name != SOUNDTRACK_ZIP and name not in LEGACY_SOUNDTRACK_ZIPS
    }
    desired[SOUNDTRACK_ZIP] = (archive_path, checksum)

    base_origin = ""
    source_ledger = snapshot / "active_source.json"
    if source_ledger.is_file():
        base_origin = read_json(source_ledger).get("origin", "")
    marker = " + soundtrack "
    if marker in base_origin:
        base_origin = base_origin.split(marker, 1)[0]
    st_desc = describe(origin) if origin else "soundtrack"
    combined_label = f"{base_origin}{marker}{st_desc}" if base_origin else st_desc
    deploy(data, snapshot, desired, "soundtrack", {"label": combined_label}, current,
           verify=(lambda: verify_install(args.full)) if args.verify_install else None)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    profiles = ("original", "repack", "modular", "soundtrack")
    choice = parser.add_mutually_exclusive_group(required=True)
    choice.add_argument("profile", nargs="?", choices=profiles)
    choice.add_argument("--profile", dest="named_profile", choices=profiles)
    parser.add_argument("--group", action="append", help="Deploy only these bundle groups")
    parser.add_argument("--build", action="store_true",
                        help="Build first: modular/soundtrack from a commit (see --commit), repack from the files on disk")
    parser.add_argument("--full", action="store_true",
                        help="With --build, force uncached source hashing and full rebuild")
    version = parser.add_mutually_exclusive_group()
    version.add_argument("--commit", metavar="REF", help="With --build, the commit to build (default: HEAD)")
    version.add_argument("--working-tree", action="store_true",
                         help="Use the files on disk instead, uncommitted changes of every session included")
    parser.add_argument("--tests", metavar="IDS", default="auto",
                        help="auto (default) selects by changed ZIP members, standard includes flight and events, "
                             "release adds flight AI and content battles. Use g3,g7,fr209 for individual groups or none.")
    parser.add_argument("--quick", action="store_true",
                        help="Daily isolated check (implies --test-only): three worlds and three Plan A battles in one launch. "
                             "Map generation changes retain all worlds.")
    parser.add_argument("--full-tests", action="store_true",
                        help="With --test-only and explicit g17 or g19, request the original 9 battles or 30 worlds.")
    parser.add_argument("--test-plan", action="store_true",
                        help="Show selected tests without launching the game or deploying the candidate")
    parser.add_argument("--retest", action="store_true", help="Also run groups these exact packages already passed")
    parser.add_argument("--test-only", action="store_true", help="Build and test, but leave data\\ as it is")
    parser.add_argument("--verify-install", action="store_true",
                        help="Verify the installed game and clean GOG menu. Roll back a failed installation. "
                             "With --full, also check the CRCs of every archive.")
    args = parser.parse_args()
    profile = args.named_profile or args.profile
    if args.quick:
        if profile != "modular" or args.full or args.full_tests or args.group or args.verify_install:
            parser.error("--quick is a candidate-only check. Use modular without --full, --full-tests, --group or --verify-install")
        args.test_only = True
        if args.tests == "auto":
            args.tests = "g17,g19"
    if args.full_tests and not args.test_only:
        parser.error("--full-tests is only for --test-only. A deployment already uses complete groups.")
    if (args.full or args.commit) and not args.build:
        parser.error("--full and --commit require --build")
    if args.build and profile == "original":
        parser.error("--build cannot be used with profile 'original'")
    if profile == "soundtrack":
        if args.group or args.test_plan or args.retest:
            parser.error("--group, --test-plan and --retest cannot be used with profile 'soundtrack'")
        if args.verify_install and args.test_only:
            parser.error("--verify-install cannot be combined with --test-only")
        with candidate_guard():
            run_soundtrack_deployment(args)
        return
    modular = profile == "modular"
    if not modular and (args.commit or args.working_tree or args.test_only or args.test_plan):
        parser.error("--commit, --working-tree, --test-only and --test-plan are for the modular profile")
    if args.verify_install and (not modular or args.group or args.test_only):
        parser.error("--verify-install requires a complete modular install, without --group or --test-only")
    groups = []
    automatic = modular and args.tests == "auto"
    if modular and args.tests not in ("none", "auto"):
        try:
            groups = resolve_tests(args.tests)
        except ValueError as exc:
            parser.error(str(exc))
    if args.quick and (not groups or not set(groups) <= {"g17", "g19"}):
        parser.error("--quick supports only g17 and g19")
    if (args.test_only or args.test_plan) and not (groups or automatic):
        parser.error("--test-only needs test groups")

    # A second export can change the test scripts even if the game is already running.
    with candidate_guard():
        run_deployment(args, profile, modular, groups, automatic)


def run_deployment(args, profile, modular, groups, automatic):
    tree, origin = ROOT, None
    if modular and args.build and args.working_tree:
        origin = {"working_tree": True}
    elif modular and args.build:
        tree, origin = candidate.export_commit(args.commit or "HEAD")
        left_out = candidate.uncommitted(candidate.deployable_paths(read_json(tree / MANIFEST.name)))
        print(f"Building {describe(origin)}")
        if left_out:
            print(f"Not included, {len(left_out)} uncommitted file(s): {', '.join(left_out[:6])}"
                  + (" ..." if len(left_out) > 6 else ""))
    elif modular:
        origin = read_json(ROOT / "dist" / profile / "deployment.json").get("origin", {})
        if origin.get("commit"):
            tree, origin = candidate.export_commit(origin["commit"])
        elif not args.working_tree:
            raise ValueError("dist/modular was built from uncommitted files. Run 'deploy.py modular --build' to build "
                             "the last commit, or add --working-tree to use it anyway")
    if args.build:
        run_build(command="build", profile=profile, full=args.full, tree=tree, origin=origin)

    manifest = read_json(tree / MANIFEST.name)
    snapshot = ROOT.parent / manifest["snapshot"]
    data = ROOT.parent / "data"
    desired = desired_files(manifest, snapshot, profile, args.group)
    current = live_packages(data, snapshot)
    target = {name: checksum for name, (_, checksum) in desired.items()}
    changed = current != target
    if modular:
        changed_sources = [path for name, (path, checksum) in desired.items() if current.get(name) != checksum]
        if any(target[name] != value for name, value in hash_paths(changed_sources).items()):
            raise ValueError("Candidate files differ from their build manifest")
    delta = {}
    if changed and (automatic or groups):
        def compare():
            return bundle_deltas(data, current, desired, set(manifest["outputs"]))
        delta = compare() if automatic else compare
    if args.test_plan and args.verify_install:
        print("Post-install check: verify packages, dependencies, both ledgers and clean GOG startup"
              + (" with full CRCs" if args.full else ""))
    if args.test_plan and not changed and not (args.test_only or args.retest):
        print("All packages already active. A normal deployment would run no tests. "
              "Use --test-only --test-plan to inspect checks on identical packages.")
        return
    if automatic and (changed or args.test_only or args.test_plan or args.retest):
        groups, reason = auto_groups(data, current, desired, set(manifest["outputs"]),
                                     run_suite.resolve_groups("release"), full=args.full, delta=delta)
        print(f"Selected tests ({reason}): {', '.join(groups) or 'static only'}")
    if "g9" in groups:
        if callable(delta):
            delta = delta()
        run_suite.DEATH_UNITS = changed_units(delta, desired)
        if not run_suite.DEATH_UNITS:
            groups.remove("g9")
            print("  [SKIP] g9: no changed unit scripts in the candidate")
        else:
            print(f"  g9: {len(run_suite.DEATH_UNITS)} changed units and their available champion variants")
    # Only an explicit daily request may use shorter checks. Automatic preflight
    # keeps its exact release receipts so the following install can reuse them.
    daily = (args.test_only and not automatic and not args.full and not args.full_tests
             and groups and set(groups) <= {"g17", "g19"})
    if daily:
        if callable(delta):
            delta = delta()
        groups = quick_checks.choose(groups, delta)
        print("Daily candidate only: " + ", ".join(groups) +
              (" (map generation changed: 30 fresh worlds)" if "g19" in groups else ""))
    care = care_scope.selection(data, desired, delta) if automatic and "g16" in groups else None
    if care:
        print("  g16: selected upkeep samples", care)
    if automatic and args.full_tests:
        groups = sorted(deploy_routes.normalize(
            [x for g in groups for x in (("g17", "g19") if g == "g1719q" else (g,))], full=True))
    with selected_tests(tree / candidate.TESTS, groups, care):
        if args.test_plan:
            run_suite.use_game(candidate.GAME, tree / candidate.TESTS)
            pending = []
            for gid in groups:
                cached = not args.retest and run_suite.already_passed(gid, target)
                print(f"  {gid}: {'already passed' if cached else 'run'}")
                if not cached:
                    pending.append(gid)
            probes = [g for g in pending if g.startswith("fr")]
            for batch in deploy_probes.batches(run_suite, probes):
                if len(batch) > 1:
                    print("  shared launch: " + ", ".join(batch))
            if not groups and automatic:
                print("  Static checks only (no runtime changes).")
            if groups:
                print(f"  {len(groups)} selected, {len(groups)-len(pending)} cached, {len(pending)} pending")
            return
        if automatic and changed and not groups:
            syntax_preflight(delta, desired, refresh=args.full or args.retest)
        if groups and (changed or args.test_only or args.retest):
            print(f"Testing {describe(origin)}: {', '.join(groups)}")
            failed = test_candidate(desired, groups, origin, tree / candidate.TESTS, args.retest, delta, full=args.full)
            if failed:
                raise ValueError(f"Not deployed: {', '.join(failed)} failed. data\\ is unchanged.")
            print("All test groups passed")
    if not args.test_only:
        deploy(data, snapshot, desired, profile, origin, current,
               verify=(lambda: verify_install(args.full)) if args.verify_install else None)


if __name__ == "__main__":
    sys.stdout.reconfigure(errors="backslashreplace")
    try:
        main()
    except ValueError as exc:
        sys.exit(f"ERROR: {exc}")
