"""Capture the actual paid skill or finished walk with its pre-decision board.

All recordings use the candidate game's existing live-suite guards. A decision
is replayed offline. No solver request or gameplay service is launched.
"""
import argparse
import contextlib
import hashlib
import json
import re
import sys
import tempfile
from pathlib import Path

from live import HERE, ROOT, OUT, suite, deploy, offline_helpers

sys.path.insert(0, str(ROOT / "tools/ai_bench"))
import v61_field as field

# Keep all stock formations in their original order so existing jobs retain
# exactly the same random seeds. These jobs measure actions, not troop cost.
LEGACY = {
    "road": ["bandit_raider", "rf_bandit_pillager", "bandit_marksman", "rf_bandit_sharpshooter", "bandit_leader"],
    "company": ["rr_bandit_veteran", "rr_bandit_crossbowman", "rr_bandit_duelist", "rr_bandit_stalker"],
    "grove": ["goblin_fighter", "goblin_fighter", "goblin_shaman", "goblin_ambusher", "goblin_leader"],
    "crypt": ["skeleton_heavy", "rf_skeleton_heavy_elite", "rf_skeleton_centurion", "skeleton_priest", "skeleton_heavy_polearm"],
    "grave": ["zombie_knight", "zombie_yeoman", "vampire", "necromancer", "rf_banshee"],
    "fjord": ["rf_draugr_warrior", "rf_draugr_huskarl", "rf_draugr_hero", "rf_draugr_shaman", "rf_draugr_thrall"],
    "horde": ["orc_warrior", "orc_young", "orc_berserker", "orc_warlord"],
    "tribe": ["humans/barbarian_marauder", "humans/barbarian_chosen", "humans/barbarian_champion", "humans/barbarian_drummer"],
    "dune": ["humans/nomad_outlaw", "humans/nomad_leader", "humans/nomad_archer", "humans/nomad_slinger"],
    "smoke": ["humans/conscript", "humans/conscript_polearm", "humans/gunner", "humans/gunner"],
    "bolts": ["humans/mercenary", "humans/swordmaster", "humans/noble_arbalester", "humans/rf_arbalester_heavy"],
}
for name, foes in LEGACY.items():
    peers = ["bandit_raider", "humans/barbarian_marauder", "orc_warrior", "humans/mercenary_ranged"]
    if name == "crypt":
        # The light reference party can be wiped out before taking any action.
        peers = ["orc_warrior", "humans/barbarian_champion", "unhold_frost", "orc_berserker", "humans/noble_arbalester"]
    field.BATTLES[name] = (0, 0, peers, foes)


def replace_once(code, marker, replacement):
    if code.count(marker) != 1:
        raise ValueError(f"Expected one hook site: {marker}")
    return code.replace(marker, replacement)


def source(args):
    if args.player or args.live_enemies:
        code = field.player_source(args.cases, args.seeds, False, args.mentor)
        if args.infantry:
            code = field.infantry_source(code)
        if args.guardian:
            code = field.guardian_source(code, args.guardian, args.lich_lance)
        if args.pet:
            code = field.pet_source(code, args.pet, args.mounted)
        group = "g190"
    else:
        code = field.source(args.cases, args.seeds)
        if "smoke" in args.cases:
            code = replace_once(code, 'local a=T.spawnUnit("scripts/entity/tactical/"+path,fac,x,y);', """
        if (name=="humans/gunner" || name.find("humans/conscript")!=null)
            fac=::World.FactionManager.getFactionOfType(::Const.FactionType.OrientalCityState).getID();
        local a=T.spawnUnit("scripts/entity/tactical/"+path,fac,x,y);""")
        group = "g186"
    if args.fresh:
        # The native manager normally spans a single fight. Each bench job
        # has a new opposing roster in the same arena. Do this before any AI
        # turn so native and offline retreat logic read the same initial size.
        marker = "bench.Score = stats;"
        code = replace_once(code, marker, """
            local highWater=::Tactical.Entities.getAllInstancesMax();
            highWater[enemy]=them.len().tofloat();
            c.eq(::Tactical.Entities.getInstancesMax(enemy).tointeger(),them.len(),"fresh enemy count");
            """ + marker)
    if args.first != 1:
        seed = "37000 + 100 * i + sd" if group == "g190" else "48000+form.Offset+sd"
        code = replace_once(code, seed, seed + "+" + str(args.first - 1))
    capture = offline_helpers((HERE / "decisions.nut").read_text(encoding="utf8"))
    # Install the serializers on a private table. Do not register the old
    # command gate on the live Frontline instance or patch global properties.
    start = capture.index("F.installSafeCharacterPropertiesClone <-")
    end = capture.index("F.clonePropsForAttackProbe <-", start)
    capture = "    local sheetReader=clone PF;\n" + capture[:start] + capture[end:]
    capture = capture.replace("local F = A.Frontline;", "local F = sheetReader;")
    capture = capture.replace("local F=::BGP.Autopilot.Frontline;", "local F=sheetReader;")
    capture = capture.replace("PF.serializePublicLiveJsonStr(", "sheetReader.serializePublicLiveJsonStr(")
    capture = capture.replace("/*PER_ACTOR*/5", str(args.limit)).replace(
        "/*PLAYER_SIDE*/false", "true" if args.player else "false")
    capture = capture.replace("/*TRAVEL*/false", "true" if args.travel else "false")
    code = code.replace(group, "g63frames")
    marker = '    mod.hook("scripts/states/tactical_state", function(q)'
    code = replace_once(code, marker, capture + "\n" + marker)
    marker = "local before = actor.getActionPoints(), result = __original(_targetTile, _forFree);"
    code = replace_once(code, marker, """
            local frame=takeFrame(actor), targetID=-1, tx=-1, ty=-1;
            if (frame!=null && _targetTile!=null)
            {
                tx=_targetTile.SquareCoords.X;ty=_targetTile.SquareCoords.Y;
                if (_targetTile.IsOccupiedByActor) targetID=_targetTile.getEntity().getID();
            }
            """ + marker)
    marker = "local s = bench.Score;"
    code = replace_once(code, marker, "recordFrame(actor,frame,id,targetID,tx,ty);\n                " + marker)
    return code


def settle_charges(labels, receipts):
    """Keep both readings. Only a matching completion can change the recorded balance."""
    completed = {}
    for receipt in receipts:
        idx = int(receipt["n"])
        meta = labels.get(idx)
        if (idx in completed or meta is None or meta["skill"] != "actives.pale_mounted_charge"
                or any(meta[k] != receipt[k] for k in ("actor", "target", "turn"))):
            raise ValueError(f"Duplicate or mismatched charge receipt at frame {idx}")
        completed[idx] = receipt
    missing = []
    for idx, meta in labels.items():
        if meta["skill"] != "actives.pale_mounted_charge":
            continue
        meta["paidAP"], meta["paidFat"] = meta["after"], meta["afterFat"]
        receipt = completed.get(idx)
        meta["chargeSettled"] = receipt is not None
        if receipt is None:
            missing.append(idx)
            continue
        meta["after"], meta["afterFat"] = receipt["settledAP"], receipt["settledFat"]
    return missing


def activity_check(frames, plans):
    """Use adjacent records only, never copy a later state into an input."""
    out = dict(uses=0, steps=0, missingUse=[], missingSteps=[], paths=0, differentPath=[])
    for old, new in zip(frames, frames[1:]):
        x, y = old["observed"], new["observed"]
        if (any(x[k] != y[k] for k in ("actor", "cls", "r", "turn"))
                or int(x["n"]) + 1 != int(y["n"]) or int(x["after"]) <= 0
                or x["after"] != y["before"] or x["afterFat"] != y["beforeFat"]):
            continue
        idx = int(x["n"])
        a, b = (next(t for t in f["state"]["actors"] if t["id"] == int(x["actor"]))
                for f in (old, new))
        if x["skill"] != "move":
            out["uses"] += 1
            if not (b.get("priorUse") or b.get("us")):
                out["missingUse"].append(idx)
            continue
        count = b.get("tm", 0) - a.get("tm", 0)
        out["steps"] += 1
        if count <= 0:
            out["missingSteps"].append(idx)
        if idx in plans and "steps" in plans[idx]:
            out["paths"] += 1
            if count != sum(step[7] for step in plans[idx]["steps"]):
                out["differentPath"].append(idx)
    return out


def decode(result):
    labels, chunks, battles, receipts, walks = {}, {}, [], [], {}
    for row in result["pairs"]:
        key = row["scenario"]
        if key == "observed":
            idx = int(row["n"])
            if idx in labels:
                raise ValueError(f"Duplicate native observation at frame {idx}")
            labels[idx] = row
        elif key == "walk_plan":
            idx = int(row["n"])
            if idx in walks:
                raise ValueError(f"Duplicate walk plan at frame {idx}")
            walks[idx] = row
        elif key == "charge_receipt":
            receipts.append(row)
        elif key.startswith("sample_"):
            parts = chunks.setdefault(int(key[7:]), [])
            if len(parts) != int(row["seq"]):
                raise ValueError(f"Incomplete wire record {key}")
            parts.append(row["wire"])
        else:
            battles.append(row)
    for idx, plan in walks.items():
        observed = labels.get(idx)
        if (not observed or observed["skill"] != "move"
                or any(plan[k] != observed[k] for k in ("actor", "turn"))):
            raise ValueError(f"Walk without its recorded actor at frame {idx}")
        if plan["route"] != "-":
            steps = [[int(x) for x in step.split(",")] for step in plan["route"].split("|")]
            if any(len(step) != 8 for step in steps):
                raise ValueError(f"Malformed movement step at frame {idx}")
            plan["steps"] = steps
    if walks:
        result["walkPlans"] = list(walks.values())
    result["chargeReceipts"] = receipts
    result["unsettledCharges"] = settle_charges(labels, receipts)
    frames = []
    for idx, meta in sorted(labels.items()):
        wire = "".join(chunks[idx]).replace("%20", " ").replace("%25", "%")
        board = json.loads(wire)
        if sum(a["id"] == int(meta["actor"]) for a in board["actors"]) != 1:
            raise ValueError(f"Invalid observed actor at frame {idx}")
        requested = int(meta["target"])
        if requested >= 0:
            t = next((a for a in board["actors"] if a["id"] == requested), None)
            if not t or (t["x"], t["y"]) != (int(meta["toX"]), int(meta["toY"])):
                raise ValueError(f"Stale or invisible target at frame {idx}")
        frames.append(dict(observed=meta, state=board))
    if not frames or len(chunks) != len(frames):
        raise ValueError("No complete observation")
    result["pairs"] = battles
    result["activity"] = activity_check(frames, walks)
    return frames


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--label", required=True)
    p.add_argument("--cases", required=True, nargs="+")
    p.add_argument("--directory", default=str(OUT), help="local directory for boards and capture receipts")
    p.add_argument("--travel", action="store_true", help="record native movement plans and costs outside of solver inputs")
    side = p.add_mutually_exclusive_group()
    side.add_argument("--player", action="store_true")
    side.add_argument("--live-enemies", action="store_true")
    p.add_argument("--mentor", choices=["champion", "scourge"])
    lineup = p.add_mutually_exclusive_group()
    lineup.add_argument("--guardian", choices=["rider", "foot", "guard"])
    lineup.add_argument("--pet", choices=["rf_vampire_lord", "vampire", "orc_shaman", "goblin_shaman",
                                          "skeleton_priest", "zombie_knight", "rf_zombie_orc_warlord", "skeleton_heavy"])
    lineup.add_argument("--infantry", action="store_true")
    p.add_argument("--mounted", action="store_true")
    p.add_argument("--lich-lance", action="store_true")
    p.add_argument("--seeds", default=1, type=int)
    p.add_argument("--first", default=1, type=int)
    p.add_argument("--limit", default=5, type=int)
    p.add_argument("--fresh", action="store_true", help="Isolate the initial enemy count between battles")
    p.add_argument("--run", action="store_true")
    args = p.parse_args()
    if not re.fullmatch("[a-zA-Z0-9_-]+", args.label) or args.first < 1 or args.seeds < 1 or args.first + args.seeds > 100:
        p.error("Invalid label or seed range")
    allowed = (*field.PLAYER, "giants", *field.CASTER_CASES) if (args.player or args.live_enemies) else field.BATTLES
    if any(v not in allowed for v in args.cases) or not (1 <= args.limit <= 30):
        p.error("Invalid case or sample limit")
    if (args.mentor or args.guardian or args.infantry or args.pet) and not args.player:
        p.error("Use a player sample for these lineups")
    if args.infantry and args.mentor or args.mounted and not args.pet:
        p.error("Invalid infantry or mounted companion")
    if args.lich_lance and args.guardian != "rider":
        p.error("--lich-lance requires the mounted guardian")
    if args.guardian:
        args.mentor = args.mentor or "champion"
    output = Path(args.directory).resolve()
    output.mkdir(exist_ok=True, parents=True)
    with deploy.candidate_guard(), tempfile.TemporaryDirectory(dir=output) as tmp:
        suite.use_game(deploy.candidate.GAME, ROOT / "tools/cavalry_tests")
        manifest = deploy.read_json(deploy.MANIFEST)
        desired = deploy.desired_files(manifest, ROOT.parent / manifest["snapshot"], "modular", None)
        hashes = {k: v[1] for k, v in desired.items()}
        if suite.DATA_DIR.samefile(ROOT.parent / "data") or suite.package_hashes() != hashes:
            raise ValueError("Expected the current isolated candidate")
        code = source(args)
        file = Path(tmp) / "g63frames.nut"
        file.write_text(code, encoding="utf8")
        suite.GROUPS["g63frames"] = {"file": str(file), "title": "Decision capture"}
        ok, detail = suite.compile_nut(file)
        if not ok:
            raise RuntimeError(detail)
        print(args.cases, len(code))
        if not args.run:
            return
        total = len(args.cases) * args.seeds
        with (output / (args.label + ".log")).open("w", encoding="utf8") as log, contextlib.redirect_stdout(log):
            result = suite.run_live_once("g63frames", 210 + 140 * total, 180)
        if suite.package_hashes() != hashes:
            raise ValueError("Candidate changed during recording")
        result.update(packages=hashes, options=vars(args), source=hashlib.sha256(code.encode()).hexdigest())
        if not result["rc"]:
            frames = decode(result)
            print("Charge completions", len(result["chargeReceipts"]), "unconfirmed", result["unsettledCharges"])
            data = output / (args.label + ".board")
            data.write_text(json.dumps({"frames": frames}, ensure_ascii=False, separators=(",", ":")), encoding="utf8")
            result["frames"] = len(frames)
            result["digest"] = hashlib.sha256(data.read_bytes()).hexdigest()
            if len(result["pairs"]) != total:
                raise ValueError("Unexpected match count")
        else:
            result["pairs"] = [r for r in result["pairs"] if "wire" not in r]
        path = output / (args.label + ".json")
        path.write_text(json.dumps(result, indent=2, ensure_ascii=False), encoding="utf8")
        print(path.name, result["rc"], result.get("frames"), len(result["pairs"]), result["failures"][:5])
        if result["rc"]:
            print(result.get("log"))
            sys.exit(1)


if __name__ == "__main__":
    main()
