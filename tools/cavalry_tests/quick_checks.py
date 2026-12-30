"""Daily, candidate-only checks. Full g17 and g19 receipts remain independent."""
from contextlib import contextmanager
from pathlib import Path
from tempfile import TemporaryDirectory
import json
import re

# Baseline, a world with four fallback placements, and a long-campaign stress seed.
MAP_SEEDS = ("CAVTESTG15", "VFRONT1013", "VFRONT1025")
BATTLES = {"plan_a_hunter": 37005, "plan_a_lances": 37101, "plan_a_flame": 37201}
SHORT = {"g17": "g17q", "g19": "g19q", "both": "g1719q"}
MAP_FILES = re.compile(
    r"(?:^|/)(?:mapgen|worldgen|world_generator|map_generator|world_map|roads?|sites|crusader_world|"
    r"north_expansion|mod_north_expansion|faction_regions|faction_job_targets|"
    r"[^/]*(?:_road|_roads|_map_generation|_settlement_placement|_hub_layout|_map_layout)[^/]*|"
    r"world/(?:locations|settlements|attached_locations)|"
    r"faction_(?:barbarian_orc|hub_core|field_watch|geography|placement|world|map|sites|roads|facilities)|"
    r"frontier_(?:placement|map|sites|world|invasion|roads|generation)|"
    r"[^/]*(?:mapgen|worldgen|place_hubs|road_builder|road_network|camp_placement)[^/]*)(?:[./_]|$)", re.I
)


def choose(groups, delta):
    """Map placement changes need all seed and feature-switch configurations."""
    heavy = "g19" in groups and any(MAP_FILES.search(p.replace("\\", "/")) for paths, _ in delta.values() for p in paths)
    if set(groups) == {"g17", "g19"} and not heavy:
        return ["g1719q"]
    return ["g19" if g == "g19" and heavy else SHORT[g] for g in groups]


def replace_once(src, old, new):
    if src.count(old) != 1:
        raise ValueError(f"Daily check cannot adapt the source at {old!r}. Run the full test.")
    return src.replace(old, new, 1)


def source(tests, group, configs):
    def get(g):
        return (tests / configs[g]["file"]).read_text(encoding="utf8")

    if group not in SHORT.values():
        raise ValueError("Invalid daily group")
    if group != "g19q":
        battle = replace_once(get("g17"), "sd <= 3;", "sd <= 1;")
        # Seed 37005 previously stalled a mounted polearm user on turn five.
        battle = replace_once(battle, "Seed = 37000 + 100 * i + sd", "Seed = " +
                              json.dumps({k[7:]: v for k, v in BATTLES.items()}) + "[form.ID]")
        battle = replace_once(battle, '"z_tmp_cavalry_test_g17"', f'"z_tmp_cavalry_test_{group}"')
        if group == "g17q":
            return replace_once(battle, '"g17"', '"g17q"')
    world = get("g19").replace('"g19"', f'"{group}"')
    world = replace_once(world, '"z_tmp_cavalry_test_g19"', f'"z_tmp_cavalry_test_{group}"')
    # Keep count=30. The stock last-three switch profiles must not suppress hubs on seed zero.
    world = replace_once(world, "if (idx==count-1)", "if (idx==2)")
    world = replace_once(world, 'c.eq(maps,count,"all maps complete");c.eq(sites,5*(count-1),"all active sites complete");',
                         'c.eq(maps,3,"three fresh maps");c.eq(sites,15,"five active sites in each");')
    world = replace_once(world, 'for(local i=0;i<count;++i)\n        T.Plans.push',
                         f'foreach (seed in {json.dumps(MAP_SEEDS)})\n        T.Plans.push')
    world = replace_once(world, 'Seed=i==0?"CAVTESTG15":"VFRONT"+(1000+i)', "Seed=seed")
    world = replace_once(world, "Faction roundtrip before thirty fresh worlds", "Three active frontier worlds")
    if group == "g19q":
        return world
    # Install one runner. Register the unchanged battle in its own fresh campaign.
    # Keep both sets of lexical locals and all non-battle switch overrides isolated.
    world = replace_once(world, "finish.call(this,id);", f'finish.call(this,"{group}");')
    world = replace_once(world, "local settings=clone raw;",
                         "if (T.PlanIndex>=3) return normalize.call(this,raw,pale);\n        local settings=clone raw;")
    start = battle.index('    local T = ::CavTest,')
    body = battle[start:battle.index('}, ::Hooks.QueueBucket.VeryLate);', start)].rstrip()
    body = replace_once(body, 'T.registerGroup(mod, "g17", {', 'T.Registry["dailyBattle"] <- {')
    if not body.endswith("});"):
        raise ValueError("Unexpected g17 registration")
    body = body[:-3] + "};"
    tail = '},::Hooks.QueueBucket.VeryLate);'
    return replace_once(world, tail, '\n    {\n' + body + '\n    }\n'
                        '    T.Plans.push({Kind="world",Groups=["dailyBattle"],Scenario="scenario.pale_sovereign",'
                        'Seed="CAVTESTG17",Affixes=false});\n' + tail)


def evidence(group, pairs):
    """A short result can never satisfy the nine-battle or thirty-world contract."""
    if group in ("g19q", "g1719q"):
        maps = [r for r in pairs if r.get("scenario") == "frontier_map"]
        if tuple(r.get("seed") for r in maps) != MAP_SEEDS or any(
                str(r.get("count")) != "5" or str(r.get("index")) != str(i) for i, r in enumerate(maps)):
            return "missing world, wrong seed or incomplete frontier"
    if group in ("g17q", "g1719q"):
        battles = [r for r in pairs if r.get("scenario", "").startswith("plan_a_")]
        if len(battles) != 3 or {b["scenario"] for b in battles} != set(BATTLES):
            return "missing or duplicate combat formation"
        for row in battles:
            try:
                d = {k: int(v) for k, v in row.items() if k != "scenario"}
                if (d["seed"] != BATTLES[row["scenario"]] or min(d.values()) < 0 or
                        d["pbCalls"] or d["stall"] or d["lateActions"] or not 1 <= d["rounds"] <= 6 or
                        d["rounds"] < 6 and d["allies"] and d["foes"] or
                        not (d["decisions"] and d["dealt"] + d["taken"] and 0 < d["petActions"] <= d["actions"]) or
                        d["net"] + d["charge"] + d["breath"] > d["actions"] or
                        max(d["antiAir"], d["petNets"]) > d["net"] or d["freeNetMiss"] > d["antiAir"] or
                        d["petNets"] > d["petActions"] or d["foeNetted"] > d["foeFalls"] or
                        d["ourNetted"] > d["ourFalls"] or d["rides"] > min(3, d["allies"]) or
                        max(d["allies"], d["foes"]) > 5 or max(d["teamKey"], d["foeKey"]) >= 16777213 or
                        any(not d[cap] or d[k] > d[cap] for k, cap in
                            (("hp", "hpMax"), ("mount", "mountMax"), ("foeHP", "foeMax"), ("foeMount", "foeMountMax"))) or
                        any(bool(d[k]) != bool(d[n]) for k, n in
                            (("hp", "allies"), ("foeHP", "foes"), ("mount", "rides")))):
                    return "invalid combat receipt: " + row["scenario"]
            except (TypeError, ValueError, KeyError):
                return "malformed combat receipt"
    return ""


@contextmanager
def prepare(suite, tests, groups):
    with TemporaryDirectory(prefix="bb-daily-") as tmp:
        extra = []
        try:
            for key in groups:
                if key not in SHORT.values():
                    continue
                if key in suite.GROUPS:
                    raise ValueError("Daily check ID collides with an existing test")
                path = Path(tmp) / (key + ".nut")
                # Include the daily validator in its own cache identity only.
                stamp = suite.sha256_file(Path(__file__))
                content = source(tests, key, suite.GROUPS)
                path.write_text(f"// Daily validator {stamp}\n" + content, encoding="utf8")
                suite.GROUPS[key] = dict(file=str(path), title="Daily Plan A and frontier checks",
                                         validate=lambda row, gid=key: evidence(gid, row.get("pairs", [])))
                extra.append(key)
            yield
        finally:
            for key in extra:
                del suite.GROUPS[key]


def run(suite, groups, packages, origin):
    for key in groups:
        if key not in SHORT.values():
            code, failed = suite.run_live_groups([key], packages=packages, origin=origin)
            if code or failed:
                return code or 1, failed or [key]
            continue
        suite.begin_attempt([key], packages)
        result = suite.run_live_once(key, 540, 120)
        if result["rc"] == 0:
            error = evidence(key, result["pairs"])
            if error:
                result["rc"] = 1
                result["failures"].append(error)
                print(f"  [EVIDENCE] {key}: {error}")
        if result["rc"] in (0, 1):
            suite.store_verdict(key, packages, origin, result, [])
            path = suite.RESULTS_PATH.parent / (key + "_daily.json")
            path.write_text(json.dumps(dict(origin=origin, packages=packages, verdict=result),
                                       indent=2, ensure_ascii=False), encoding="utf8")
        if result["rc"]:
            return result["rc"], [key]
    return 0, []
