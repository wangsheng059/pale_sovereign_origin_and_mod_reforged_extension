"""Run selected faction probes inside the candidate guard, with independent cache keys."""
from contextlib import contextmanager
from pathlib import Path
import re
from tempfile import TemporaryDirectory

import scoped_checks

STORIES = ("fr207", "fr205", "fr208", "fr206")
# These only install the save guard and use an independent, reset arena per campaign.
TACTICAL = ("fr204", "fr188", "fr194", "fr197", "fr196", "fr193", "fr184")
CAPTURE = {"fr77", "fr87", "fr99", "fr104", "fr109", "fr156", "fr161", "fr162", "fr164", "fr166", "fr167",
           "fr169", "fr170", "fr171", "fr172", "fr173", "fr179", "fr180", "fr181", "fr182", "fr183"}
HERE = Path(__file__).resolve().parent / "tools/faction_tests"
PROBE_NAME = re.compile(r"fr([1-9]\d{1,2})")


def native_id(gid):
    """Never route a user-supplied path, generated templates or raw main IDs."""
    if gid in scoped_checks.PAGES:
        return "g180"
    match = PROBE_NAME.fullmatch(gid)
    if not match:
        raise ValueError("Bad faction probe ID: " + gid)
    return "g" + match[1]


def dependencies(gid):
    paths = [Path(__file__), HERE / "check.py"]
    if gid in CAPTURE or gid in scoped_checks.PAGES:
        paths.append(HERE / "capture_client.ps1")
    if gid == "fr180" or gid in scoped_checks.PAGES:
        paths.extend([HERE / "layout_capture.py", HERE / "layout_check.js"])
    if gid == "fr104":
        paths.append(HERE / "settings_check.js")
    if gid == "fr183":
        paths.extend([HERE / "layout_check.js", HERE / "ui_probe_183.js"])
    return paths


def validate(gid, path):
    if gid == "fr79":
        def check(row):
            if row.get("disk", {}).get("size", 0) <= 0 or not any(
                    p.get("scenario") == "save_disk" for p in row.get("pairs", [])):
                return "Missing real save/load receipt"
        return check
    if gid == "fr180" or gid in scoped_checks.PAGES:
        names = scoped_checks.pages(path.read_text(encoding="utf8"))
        def check(row):
            metrics = [r for r in row.get("pairs", []) if r.get("scenario") == "fh_metrics"]
            rendered = [r["page"] for r in row.get("pairs", []) if r.get("scenario") == "screen_capture"]
            if not names or row.get("captures") != names or rendered != names or [r["view"] for r in metrics] != names:
                return "Incomplete page list"
            if any(str(m[k]) != "0" for m in metrics for k in ("clip", "missing", "short")):
                return "Page layout issue"
        return check
    if gid in CAPTURE:
        def check(row):
            pages = [r["page"] for r in row.get("pairs", []) if r.get("scenario") == "screen_capture"]
            if not pages or row.get("captures") != pages or row.get("capture_errors"):
                return "Missing screenshot or mismatched order"
        return check
    return None


@contextmanager
def prepare(suite, tests, groups):
    ids = [g for g in dict.fromkeys(groups) if g.startswith("fr")]
    if not ids:
        yield
        return
    root = tests.parent / "faction_tests"
    if any(k in suite.GROUPS for k in ids):
        raise ValueError("Faction probe ID collision")
    with TemporaryDirectory(prefix="bb-fr-") as tmp:
        try:
            for gid in ids:
                name = native_id(gid)
                path = root / (name + ".nut")
                if not path.is_file():
                    raise ValueError(f"Missing selected probe {gid}: {path}")
                if gid in scoped_checks.PAGES:
                    text = scoped_checks.panel_source(path.read_text(encoding="utf8"), gid)
                    path = Path(tmp) / (gid + ".nut")
                    path.write_text(text, encoding="utf8")
                suite.GROUPS[gid] = dict(file=str(path.resolve()), title="Faction " + name, faction=True,
                                         dependencies=dependencies(gid), validate=validate(gid, path))
            yield
        finally:
            for gid in ids:
                suite.GROUPS.pop(gid, None)


@contextmanager
def _native(suite, groups):
    # In-game registrations and reports still use gNN. Restore the main entries even on failure.
    saved = {}
    try:
        for gid in groups:
            name = native_id(gid)
            if name in saved:
                raise ValueError("Multiple scopes in one game: " + name)
            saved[name] = suite.GROUPS.get(name)
            suite.GROUPS[name] = dict(suite.GROUPS[gid])
        yield
    finally:
        for name, spec in saved.items():
            if spec is None:
                suite.GROUPS.pop(name, None)
            else:
                suite.GROUPS[name] = spec


def _batch_safe(suite, gid, kind, seed):
    source = Path(suite.GROUPS[gid]["file"]).read_text(encoding="utf8")
    compact = re.sub(r"\s+", "", source)
    allowed = ["scripts/states/world_state"]
    if gid == "fr205":
        allowed.insert(0, "scripts/states/world/asset_manager")
    return (all(t in compact for t in (f'Kind="{kind}"', f'Seed="{seed}"', "Affixes=false",
                                      'Scenario="scenario.pale_sovereign"', 'T.registerGroup(mod,"' + native_id(gid) + '"'))
            and re.findall(r'\.hook\("([^"]+)"', compact) == allowed
            and "T.Plans" not in compact and "T.installBootstrap" not in compact)


def batches(suite, ids):
    """Allow only tested, compatible families. Keep UI, disk, and skill hooks isolated."""
    seen = set()
    for order, kind, seed in ((STORIES, "world", "CAVTESTG15"), (TACTICAL, "tactical", "CAVTESTG3")):
        compatible = [g for g in order if g in ids and _batch_safe(suite, g, kind, seed)]
        if len(compatible) > 1:
            yield compatible
            seen.update(compatible)
    for gid in sorted(ids, key=lambda g: (g in CAPTURE or g in scoped_checks.PAGES or g == "fr79", ids.index(g))):
        if gid not in seen:
            yield [gid]


def execute(suite, ids, packages, origin, output, *, timeout=240, isolated=False, baseline=False):
    """Use the same native scripts as the manual probe CLI. The caller owns the mirror lock."""
    from tools.faction_tests import check
    if check.suite is not suite:
        raise ValueError("Probe harness and deployment refer to different runners")
    output.mkdir(parents=True, exist_ok=True)
    jobs = ([g] for g in ids) if isolated else batches(suite, ids)
    for batch in jobs:
        names = [native_id(g) for g in batch]
        print("  [PROBE] " + ", ".join(batch) + (" (one launch, fresh campaigns)" if len(batch) > 1 else ""))
        suite.begin_attempt(batch, packages)
        with _native(suite, batch):
            if len(batch) == 1:
                path = Path(suite.GROUPS[batch[0]]["file"])
                results = {names[0]: check.run_one(names[0], path, output, timeout, packages)}
            else:
                story = batch[0] in STORIES
                plans = [dict(kind="world" if story else "tactical", groups=[name],
                              seed="CAVTESTG15" if story else "CAVTESTG3") for name in names]
                results = check.run_batch(names, plans, timeout)
        if set(results) != set(names) or suite.package_hashes() != packages:
            raise ValueError("Incomplete probe results or candidate changed during game")
        failed = []
        for gid, name in zip(batch, names):
            verdict, cfg = results[name], suite.GROUPS[gid]
            if not verdict["rc"]:
                validator = cfg.get("validate")
                error = validator(verdict) if validator else ""
                if error or not verdict.get("checks") or verdict["failures"]:
                    verdict["failures"].append(error or "Missing checks or failed assertions")
                    verdict["rc"] = 1
            if verdict["rc"]:
                failed.append(gid)
            check.write_record(name, Path(cfg["file"]), output, packages, verdict, baseline,
                               gid if gid in scoped_checks.PAGES else None)
            suite.store_verdict(gid, packages, origin, verdict, [])
        if failed:
            return max(results[n]["rc"] for n in names), failed
    return 0, []
