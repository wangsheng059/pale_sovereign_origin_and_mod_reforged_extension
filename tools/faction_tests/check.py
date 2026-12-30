"""Run the faction probes in the existing isolated candidate game; never install them."""
import argparse
import json
from pathlib import Path
import re
import sys
import subprocess
from datetime import datetime

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))
import build
import candidate
import deploy

suite = deploy.run_suite
FIELD_J_GROUPS = {"g172", "g172f", "g172n", "g173"}


def map_plans(group):
    """Share the real campaign boot path across switch masks and paired seeds."""
    if group in ("g74on", "g74off"):
        rows = [(127 if group == "g74on" else 0, "scenario.pale_sovereign", "CAVTESTG15")]
    elif group.startswith("g74m"):
        offset = int(group[4:]) * 8
        if not 0 <= offset < 128:
            raise ValueError(group)
        rows = [(n, "scenario.pale_sovereign", "CAVTESTG15") for n in range(offset, offset + 8)]
    elif group.startswith("g75"):
        configurations = {
            "a": (127, "scenario.pale_sovereign"),
            "b": (0, "scenario.pale_sovereign"),
            "c": (127, "scenario.early_access"),
            "d": (96, "scenario.cultists"),
            "e": (7, "scenario.early_access"),
        }
        mask, scenario = configurations[group[3]]
        offset = int(group[4:]) * 6
        if not 0 <= offset < 30:
            raise ValueError(group)
        rows = [(mask, scenario, f"FHSEED{n:04}") for n in range(offset, offset + 6)]
    else:
        raise ValueError(group)
    return ",\n".join(f'        {{Mask={mask},Scenario="{scenario}",Seed="{seed}"}}' for mask, scenario, seed in rows)


field_reader = None


def capture_group(group, timeout):
    """Capture only the isolated launcher client on explicit test markers."""
    import re
    import threading
    import time
    stop = threading.Event()
    frames = []
    errors = []
    original = suite.LOG_PATH.stat().st_mtime_ns if suite.LOG_PATH.exists() else None

    def watch():
        while not stop.wait(.12):
            try:
                if suite.LOG_PATH.stat().st_mtime_ns == original:
                    continue
                log = suite.LOG_PATH.read_text(encoding="utf8", errors="replace")
            except OSError:
                continue
            for page in re.findall(r"\[CAV_PAIR\] scenario=screen_capture page=([a-zA-Z0-9_-]+)", log):
                if page in frames:
                    continue
                frames.append(page)
                if field_reader is not None:
                    try:
                        field_reader.capture(group + "_" + page)
                    except (ValueError, OSError, RuntimeError) as exc:
                        errors.append(str(exc))
                        print("Frame error:", exc, flush=True)
                    continue
                cmd = ["pwsh", "-NoProfile", "-File", str(Path(__file__).with_name("capture_client.ps1")), "-Name", group + "_" + page]
                try:
                    subprocess.run(cmd, check=True, creationflags=subprocess.CREATE_NO_WINDOW, timeout=8)
                except (OSError, subprocess.SubprocessError) as exc:
                    errors.append(str(exc))

    watcher = threading.Thread(target=watch, daemon=True)
    synchronous = group == "g180" and field_reader is None
    if not synchronous:
        watcher.start()
    original_ui = suite.build_fast_ui_js
    if group == "g104":
        suite.build_fast_ui_js = lambda: Path(__file__).with_name("settings_check.js").read_text(encoding="utf8")
    if group in FIELD_J_GROUPS or group in {"g87","g99","g109","g166","g167","g169","g170","g171","g179","g180","g181","g182","g183"}:
        # Only the screenshot group loads this script. No preference is written to the game.
        suite.build_fast_ui_js = lambda: """
(function () {
    var ticks = 0;
    var timer = setInterval(function () {
        if (typeof MSU !== "undefined" && MSU.Popup && MSU.Popup.mState && MSU.Popup.mCurrentState === MSU.Popup.mState.Full)
            MSU.Popup.setState(MSU.Popup.mState.Small);
        if (++ticks > 400) clearInterval(timer);
    }, 250);
}());
"""
    if group == "g180":
        ui = suite.build_fast_ui_js()
        suite.build_fast_ui_js = lambda: ui + Path(__file__).with_name("layout_check.js").read_text(encoding="utf8")
    if group == "g183":
        ui = suite.build_fast_ui_js()
        suite.build_fast_ui_js = lambda: (
            ui
            + Path(__file__).with_name("layout_check.js").read_text(encoding="utf8")
            + "\n"
            + Path(__file__).with_name("ui_probe_183.js").read_text(encoding="utf8")
        )
    if group=="g171" or group in FIELD_J_GROUPS:
        gallery_ui = suite.build_fast_ui_js()
        suite.build_fast_ui_js = lambda: gallery_ui + """
(function () {
    var style = document.createElement("style");
    style.textContent = ".tooltip-screen { visibility: hidden !important; opacity: 0 !important; }";
    document.head.appendChild(style);
}());
"""
    if group=="g109":
        quiet = suite.build_fast_ui_js()
        suite.build_fast_ui_js = lambda: quiet + """
(function(){
    var tick=0, scan=setInterval(function(){
        if(++tick>900) clearInterval(scan);
        var tab=$('.pale-mounts-mode .pm-tabs [data-t=mount]');
        if (!tab.length) return;
        if(!tab.hasClass("is-on")) tab.trigger("click");
        var train=$('.pm-train[data-train=horse_spear_shy]');
        if (!train.length) return;
        clearInterval(scan);
        $('.pm-career-button').trigger("click");
        $('.pm-naming input').val("追风");
        setTimeout(function(){ $('.pm-naming span').trigger("click"); },3000);
        setTimeout(function(){
            $('.pm-train[data-train=horse_spear_shy]').trigger("click");
            setTimeout(function(){ $('.pm-train[data-train=horse_spear_shy]').trigger("click"); },650);
        },4800);
    },100);
}());
"""
    if group=="g167":
        tour = suite.build_fast_ui_js()
        suite.build_fast_ui_js = lambda: tour + """
(function(){
    var wait=0, tick=0, scan=setInterval(function(){
        if(++tick>1500) clearInterval(scan);
        var row=$('.pc-row').filter(function(){ return $(this).text().indexOf('冥渊骨龙')>=0; });
        if(!row.length || ++wait<34) return;
        clearInterval(scan);
        row.first().trigger('click');
    },100);
    var turns=0, pager=setInterval(function(){
        var next=$('.pl-pager i').last();
        if(!next.length) return;
        if(++turns===34 || turns===69) next.trigger('click');
        if(turns>70) clearInterval(pager);
    },100);
}());
"""
    try:
        if synchronous:
            if __package__:
                from .layout_capture import run_layout
            else:
                from layout_capture import run_layout
            return run_layout(suite, ui, timeout)
        verdict = suite.run_live_once(group, timeout, min(timeout, 115))
    finally:
        suite.build_fast_ui_js = original_ui
        stop.set()
        if not synchronous:
            watcher.join()
    expected = [p["page"] for p in verdict.get("pairs", []) if p["scenario"] == "screen_capture"]
    verdict["capture_errors"] = errors
    verdict["captures"] = frames
    if errors or not frames or frames != expected:
        verdict["rc"] = verdict["rc"] or 1
    return verdict


def disk_group(group, boot_path, output, timeout):
    """Recycle only this campaign before the shared harness checks all existing files."""
    from uuid import uuid4
    key = "FHQA" + uuid4().hex[:20]
    target = suite.SAVE_DIR / (key + ".sav")
    if target.parent.resolve() != suite.SAVE_DIR.resolve() or target.exists():
        raise RuntimeError("Isolated save path not free")
    route = {"g79": "pact", "g79h": "hostile", "g79n": "necropolis", "g79b": "base", "g79o": "off"}[group]
    data = boot_path.read_text(encoding="utf8").replace("g79", group)
    data = data.replace('fname="FHQA_UNSET", route="pact"', f'fname="{key}", route="{route}"')
    entry = output / "generated" / (group + ".nut")
    entry.parent.mkdir(exist_ok=True)
    entry.write_text(data, encoding="utf8")
    suite.GROUPS[group] = {"file": str(entry), "title": "New game disk load " + route}
    verify = suite.verify_protected_files
    evidence = {}

    def recycle():
        if target.is_file() and target.resolve() == suite.SAVE_DIR.resolve() / target.name:
            evidence["size"] = target.stat().st_size
            evidence["sha256"] = build.file_sha(target)
            suite.move_to_recycle_bin(target)
            if target.exists():
                raise RuntimeError("Isolated save remained in profile")

    def check(before):
        recycle()
        return verify(before)

    suite.verify_protected_files = check
    try:
        verdict = suite.run_live_once(group, timeout, min(timeout, 32))
    finally:
        suite.verify_protected_files = verify
        recycle()
    verdict["disk"] = evidence
    if not evidence or not any(p.get("scenario") == "save_disk" for p in verdict.get("pairs", [])):
        verdict["rc"] = verdict["rc"] or 1
    return verdict


def run_story_batch(names, timeout, root=None):
    """Use one game process with separate worlds. The last probe opens a live event."""
    order = [name for name in ("g207", "g205", "g208", "g206") if name in names]
    plans = []
    for name in order:
        path = (root or Path(__file__).parent) / (name + ".nut")
        text = path.read_text(encoding="utf8")
        if not all(token in text for token in ('Kind="world"', 'Seed="CAVTESTG15"', 'Affixes=false',
                                               'Scenario="scenario.pale_sovereign"')):
            raise ValueError(f"{name} no longer uses the shared story probe defaults. Use --isolated.")
        suite.GROUPS[name] = {"file": str(path), "title": "Faction " + name}
        plans.append(dict(kind="world", groups=[name], seed="CAVTESTG15"))
    return run_batch(order, plans, timeout)


def run_batch(order, plans, timeout):
    report = suite.run_suite_once(plans, timeout * len(plans), min(115, timeout))
    verdicts = report["groups"]
    if set(verdicts) != set(order) or report["rc"] > 1:
        raise ValueError(f"Incomplete protected probe batch: {report.get('watch_fail', '')}")
    unassigned_failure = report["rc"] and not any(v["rc"] for v in verdicts.values())
    for item in verdicts.values():
        item.update(batch=order, batch_seconds=report["seconds"], log=report.get("log"))
        if report["global_errors"] or unassigned_failure:
            item["rc"] = 1
            item["failures"].append("Unverified probe batch")
    return verdicts


def run_one(name, path, output, timeout, files):
    """Retain screenshot, protected disk and special receipt handling for automatic routes."""
    if name in {"g79", "g79h", "g79n", "g79b", "g79o"}:
        verdict = disk_group(name, path, output, timeout)
    elif name in FIELD_J_GROUPS or name in {"g77", "g87", "g99", "g104","g109","g156","g161","g162","g164","g166","g167","g169","g170","g171","g179","g180","g181","g182","g183"}:
        verdict = capture_group(name, timeout)
    else:
        verdict = suite.run_live_once(name, timeout, min(timeout, 115))
    if name == "g131":
        found = {row["file"] for row in verdict["pairs"] if row["scenario"] == "track"}
        expected = {"music/" + p.name for p in (ROOT / "integration/optional_soundtrack/music").glob("*.ogg")}
        enabled = "亡灵主宰音乐包.zip" in files or "zz_local_soundtrack.zip" in files
        coverage = found & expected
        print(f"Registered soundtrack files: {len(coverage)} of {len(expected)}, enabled={enabled}")
        if (enabled and not expected) or coverage != (expected if enabled else set()):
            print("Unexpected or missing music", sorted(coverage ^ (expected if enabled else set())))
            verdict["rc"] = 1
    if name == "g103":
        import re
        rows = verdict.get("pairs", [])
        unexpected = []
        for row in rows:
            label = " ".join(row.get(key, "") for key in ("n", "d", "a", "mod", "page"))
            label = re.sub(r"\[[^]]*\]|(?i:ctrl|shift|tab|alt|esc)", "", label)
            if re.search("[a-zA-Z]{2}|[А-Яа-я]", label) or row.get("n") == "-":
                unexpected.append(row.get("i", row.get("g")))
        verdict["untranslated"] = unexpected
        if unexpected or len(rows) < 500:
            print("Unexpected settings labels:", unexpected, flush=True)
            verdict["rc"] = verdict["rc"] or 1
    return verdict


def write_record(name, path, output, before, verdict, baseline=False, label=None):
    record = {"packages": before, "test": build.file_sha(path), "common": build.file_sha(suite.TESTS_DIR / "common.nut"),
              "baseline": baseline, "verdict": verdict}
    stamp = datetime.now().strftime("%Y%m%d_%H%M%S")
    (output / f"{stamp}_{label or name}.json").write_text(json.dumps(record, indent=2, default=str), encoding="utf8")


def run():
    parser = argparse.ArgumentParser()
    parser.add_argument("groups", nargs="+")
    parser.add_argument("--build", action="store_true")
    parser.add_argument("--installed-baseline", action="store_true")
    parser.add_argument("--share", choices=("main","music"), help="Mirror the distributed package with or without the optional soundtrack")
    parser.add_argument("--timeout", type=int, default=210)
    parser.add_argument("--isolated", action="store_true",
                        help="Launch each story probe separately, even for compatible g205-g208 cases")
    args = parser.parse_args()
    if deploy.game_running():
        sys.exit("Game already running")
    with build.candidate_guard():
        manifest = deploy.read_json(build.MANIFEST)
        snapshot = ROOT.parent / manifest["snapshot"]
        if args.installed_baseline:
            paths = sorted((ROOT.parent / "data").glob("*.zip"))
            assert len(paths) == suite.expected_package_count(ROOT.parent / "data") and all("_tmp_" not in p.name for p in paths)
            files = {p.name: (p, build.file_sha(p)) for p in paths}
        else:
            if args.build:
                build.run_build(profile="modular")
            files = deploy.desired_files(manifest, snapshot, "modular", None)
        if args.share:
            files = {name: item for name, item in files.items() if not name.startswith("Historical_Music_and_Audio_")}
            if args.share == "main":
                files.pop("亡灵主宰音乐包.zip", None)
                files.pop("zz_local_soundtrack.zip", None)
            elif "亡灵主宰音乐包.zip" not in files:
                separate = ROOT / "dist/modular/isolated/亡灵主宰音乐包.zip/亡灵主宰音乐包.zip"
                if not separate.is_file():
                    separate = ROOT / "dist/modular/亡灵主宰音乐包.zip"
                if not separate.is_file():
                    raise ValueError("Optional soundtrack package is missing")
                files[separate.name] = (separate, build.file_sha(separate))
            assert len(files) == (18 if args.share == "main" else 19)
        game = candidate.make_game(files, suite.move_to_recycle_bin)
        suite.use_game(game)
        before = suite.package_hashes()
        assert before == {name: digest for name, (_, digest) in files.items()}
        output = ROOT / "dist" / "faction_runs"
        output.mkdir(exist_ok=True)
        # Explicit probes always run. Their newest result also supersedes any deployed
        # cache entry with the exact same test, common harness and candidate.
        if (field_reader is None and len(set(args.groups)) == len(args.groups) and
                all(re.fullmatch(r"g[1-9]\d{1,2}", name) and name != "g76" and
                    Path(__file__).with_name(name + ".nut").is_file() for name in args.groups)):
            ids = ["fr" + name[1:] for name in args.groups]
            origin = suite.live_origin(before) if args.installed_baseline else "manual faction check"
            if args.share:
                origin += " / " + args.share
            print("Candidate", suite.digest(before), flush=True)
            with deploy.deploy_probes.prepare(suite, ROOT / candidate.TESTS, ids):
                rc, failed = deploy.deploy_probes.execute(
                    suite, ids, before, origin, output, timeout=args.timeout,
                    isolated=args.isolated, baseline=args.installed_baseline)
            if failed:
                print("Failed:", ", ".join(failed))
            return rc or int(bool(failed))
        errors = []
        together = not args.isolated and len(args.groups) > 1 and len(set(args.groups)) == len(args.groups)
        batch = {}
        if together and set(args.groups) <= {"g205", "g206", "g207", "g208"}:
            print("Story checks in one launch, one fresh campaign per group", flush=True)
            batch = run_story_batch(args.groups, args.timeout)
            if before != suite.package_hashes():
                raise ValueError("Story batch changed the candidate files")
        for group in args.groups:
            name = group
            path = Path(__file__).with_name(name + ".nut")
            if group in {"g178c","g178l","g178s"}:
                source = path.with_name("g178.nut").read_text(encoding="utf8")
                changes = {
                    'local seeds=["CAVTESTG15","VFRONT1008","VFRONT1025"];': 'local seeds=["CAVTESTG15"];',
                    "local horizon=21;": "local horizon=202;",
                    "day%4==1 || first || day==horizon": "first || day!=lastDay && (day%5==1 || day==horizon)",
                    'measure("s"+targetSpeed,': 'measure((day<=100?"d01_s":"d101_s")+targetSpeed,',
                    "if (day==12)": "if (day==12 || day==125 || day==175)",
                    'c.eq(perf.len(),2,"both speeds");': 'c.eq(perf.len(),4,"both speeds before and after day 100");',
                }
                if group == "g178s":
                    changes = {}
                elif group == "g178c":
                    changes = {key: value for key, value in changes.items() if key.startswith("local seeds=")}
                part = path.with_name("world_census.nut").read_text(encoding="utf8")
                marker = "            local function survey(day)"
                assert source.count(marker) == 1
                source = source.replace(marker, "\n".join("            "+s if s else "" for s in part.splitlines()) + "\n" + marker)
                marker = '                if (first) {c.eq(bosses'
                assert source.count(marker) == 1
                source = source.replace(marker, "                if (day!=lastDay && (day==21 || day==101 || day==151 || day==202)) census(day,all);\n"+marker)
                for old, new in changes.items():
                    assert source.count(old) == 1, old
                    source = source.replace(old, new)
                path = output / "generated" / path.name
                path.parent.mkdir(exist_ok=True)
                path.write_text(source.replace("g178", name), encoding="utf8")
            if group in {"g172f", "g172n"}:
                source = path.with_name("g172.nut").read_text(encoding="utf8")
                scene = "forest" if group == "g172f" else "night"
                assert source.count('local scene = "plains";') == 1
                text = source.replace("g172", name).replace('local scene = "plains";', f'local scene = "{scene}";')
                path = output / "generated" / path.name
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_text(text, encoding="utf8")
            if group in ("g79h", "g79n", "g79b", "g79o"):
                path = path.with_name("g79.nut")
            if group.startswith("g100") and len(group) == 5:
                profiles = [
                    ("goblin_king_boss",31), ("goblin_arch_shaman_boss",32), ("goblin_marshal_boss",31),
                    ("noble_citadel_marshal_boss",33), ("noble_aerie_commander_boss",34),
                    ("southern_vizier_general_boss",35), ("southern_golden_eagle_captain_boss",35),
                    ("eagle",30), ("scout",34), ("skeleton_priest",0),
                ]
                role, soul = profiles["abcdefghij".index(group[-1])]
                template = path.with_name("g100.nut").read_text(encoding="utf8")
                marker = 'role="goblin_king_boss", expected=31'
                assert template.count(marker) == 1
                template = template.replace(marker, f'role="{role}", expected={soul}')
                path = output / "generated" / path.name
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_text(template.replace("g100", group), encoding="utf8")
            if group in ("g113", "g114", "g115"):
                # Replay the whole raise -> bind -> next fight sequence for each roster.
                profiles = {
                    "g113": [
                        ["south", "eagle", "golden_eagle", True], ["north", "scout", "royal_pegasus", True],
                        ["north", "pegasus", "royal_pegasus", True], ["north", "gryphon", "royal_gryphon", True],
                    ],
                    "g114": [
                        ["court", "sapper", "", False], ["court", "bat_rider", "cave_bat", False],
                        ["court", "hunter", "sky_hunter_bat", True], ["raw", "orc_shaman", "", False],
                        ["raw", "orc_sky_raider", "", False], ["raw", "orc_wyvern_rider", "", False],
                        ["court", "spider", "", False],
                    ],
                    "g115": [["raw", key, "", False] for key in (
                        "wild_wyvern_young", "wild_wyvern", "wild_gryphon", "wild_eagle",
                        "frost_eagle", "bp_ash_vulture", "bp_flamewing_wyvern_boss",
                    )],
                }
                template = path.with_name("g112.nut").read_text(encoding="utf8")
                start = template.index("local specs=") + len("local specs=")
                end = template.index(", owners=[]", start)
                specs = json.dumps(profiles[group], separators=(",", ":"))
                template = template[:start] + specs + ", together=" + json.dumps(group == "g113") + template[end:]
                path = output / "generated" / path.name
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_text(template.replace("112", group[1:]), encoding="utf8")
            if group == "g76":
                revision = "b265ea74:integration/pale_sovereign/pale_sovereign/faction_orders.nut"
                old = subprocess.check_output(["git", "show", revision], cwd=ROOT).decode("utf8")
                method = old.split("F.template <- ", 1)[1].split("F.jointShare <-", 1)[0].strip()
                # Feed both implementations the same contemporary flight limits. Only
                # roster pricing and its delta calculation are under comparison here.
                method = method.replace("this.limits(n,d)", "this.limits(n,d,h.Kind,kind)")
                method = method.replace('if (kind=="scout" || kind=="wing_raid") limits=[0,::Math.min(n,4),::Math.min(n,4)];', "")
                method = method.replace("grounded>=limits[0] || riders%2==0",
                                        'grounded>=limits[0] || ((h.Kind=="court" && d>=45 || h.Kind=="holy" && d>=65)?riders%3<2:riders%2==0)')
                marker = '    if ((kind=="scout" || kind=="wing_raid") && air==0'
                # Recreate the added scout slot with the original full-roster quote.
                wing = """    if (h.Kind=="north" && air>0)
    {
        local extra=0;
        foreach (u in members) if (u.Role=="scout" && u.Mount=="pegasus") ++extra;
        for (local i=n-1;i>=first && extra>0 && riders<n*3/4;--i)
        {
            if (members[i].Mount!="" || members[i].Champion || members[i].Boss) continue;
            local old=members[i], u=this.unit(h,"scout","pegasus");
            if (!this.readyRole(h,u)) continue;
            members[i]=u;
            if (!this.roleCap(h,k,tier,share,this.listCost(members,h))) {members[i]=old;continue;}
            ++air; ++riders; --extra;
        }
    }
"""
                assert method.count(marker) == 1
                method = method.replace(marker, wing + marker)
                text = path.read_text(encoding="utf8").replace("local baseline=null;", "local baseline=" + method)
                path = output / "generated" / path.name
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_text(text, encoding="utf8")
            if group in ("g74on", "g74off") or group.startswith(("g74m", "g75")):
                template = path.with_name("g74.nut").read_text(encoding="utf8")
                begin = template.index("    local configs=[") + len("    local configs=[")
                end = template.index("    ];", begin)
                text = template[:begin] + "\n" + map_plans(group) + "\n" + template[end:]
                path = output / "generated" / path.name
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_text(text.replace("g74", group), encoding="utf8")
            if group in ("g69", "g70", "g71"):
                template = path.with_name("g68.nut").read_text(encoding="utf8")
                text = template.replace("g68", group).replace("test_680", "test_" + group[1:] + "0").replace("finishCase(680,", "finishCase(" + group[1:] + "0,")
                if group in ("g69", "g71"):
                    text = text.replace("features=true", "features=false")
                if group in ("g70", "g71"):
                    text = text.replace("scenario.pale_sovereign", "scenario.early_access")
                path = output / "generated" / path.name
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_text(text, encoding="utf8")
            if path.exists():
                suite.GROUPS[name] = {"file": str(path), "title": "Faction " + name, "faction": True}
            elif name in suite.GROUPS:
                path = suite.TESTS_DIR / suite.GROUPS[name]["file"]
            else:
                raise ValueError("Unknown test group " + name)
            print("Candidate", suite.digest(before), flush=True)
            verdict = batch[name] if name in batch else run_one(name, path, output, args.timeout, files)
            if before != suite.package_hashes():
                raise ValueError("Candidate changed during probe " + name)
            write_record(name, path, output, before, verdict, args.installed_baseline)
            if verdict["rc"]:
                errors.append(name)
                if verdict["rc"] > 1 or not verdict["checks"]:
                    break
        return int(bool(errors))


if __name__ == "__main__":
    sys.exit(run())
