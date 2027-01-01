"""Run an opt-in diagnostic against the current isolated candidate, without changing suite files."""
import argparse
import contextlib
import hashlib
import json
from pathlib import Path
import re
import sys
import tempfile
from zipfile import ZipFile

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
sys.path.insert(0, str(ROOT))
import deploy
from deploy_checks import NON_UNITS, UNIT_SCRIPT

suite = deploy.run_suite
OUT = ROOT / "dist" / "ai_v63"


def index_scripts(data):
    scripts = {}
    for path in sorted([*data.glob("*.dat"), *data.glob("*.zip")]):
        with ZipFile(path) as archive:
            for member in archive.namelist():
                if member.startswith("scripts/") and member.endswith((".nut", ".cnut")):
                    scripts.setdefault(member.rsplit(".", 1)[0], []).append((path.name, member))
    return scripts


def pick(scripts, group):
    if group == "catalog":
        return sorted(x for x in scripts if x.startswith(("scripts/skills/", "scripts/items/"))
                      and x.count("/") >= 3)
    if group in ("units", "roster"):
        return sorted(x for x in scripts if (UNIT_SCRIPT.fullmatch(x + ".nut")
                      or (x.startswith("scripts/companions/types/") and not x.endswith(("_agent", "_tail")))
                      or x.rsplit("/", 1)[-1] in {"ph_dreadwolf", "warhound", "wardog", "warwolf",
                                                "armored_wardog", "armored_warhound", "rf_skeleton_commander"})
                      and x.removeprefix("scripts/entity/tactical/") not in NON_UNITS)
    return []


def offline_helpers(body):
    if "/*OFFLINE_SERIALIZERS*/" in body:
        folder = ROOT / "rules/perks/mod_bg_unique_perks/autopilot"
        sources = ["templates_and_probe", "gate_and_legal", "actor_serializer", "board_serializer",
                   "perks_serializer", "mount_serializer", "flight_serializer", "frontier_serializer"]
        # Load pure snapshot helpers only in this disposable diagnostic.
        # Never request a decision from the retired backend or inject its UI.
        code = "\n".join("{\n" + (folder / f"planb_{key}.nut").read_text(encoding="utf-8-sig") + "\n}"
                         for key in sources)
        body = body.replace("/*OFFLINE_SERIALIZERS*/", code)
    return body


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("group", choices=["catalog", "units", "sight", "tactics", "capture", "vials", "pricing", "front", "roles", "roster", "tack", "air", "paths", "nets", "souls", "spares", "rings", "tame", "metal", "hands"])
    parser.add_argument("--label", required=True)
    parser.add_argument("--directory", type=Path, default=OUT)
    parser.add_argument("--match", default=".")
    parser.add_argument("--run", action="store_true")
    parser.add_argument("--affixes", action="store_true")
    parser.add_argument("--combat-start", action="store_true",
                        help="Run the equipment and skill start hooks on the selected roster entries")
    parser.add_argument("--timeout", type=int, default=400)
    args = parser.parse_args()
    if not re.fullmatch("[a-zA-Z0-9_-]+", args.label):
        parser.error("Invalid label")
    out = args.directory.resolve()
    out.mkdir(exist_ok=True, parents=True)
    with deploy.candidate_guard(), tempfile.TemporaryDirectory(dir=out) as d:
        suite.use_game(deploy.candidate.GAME, ROOT / "tools/cavalry_tests")
        if suite.DATA_DIR.samefile(ROOT.parent / "data"):
            raise RuntimeError("Expected an isolated game folder")
        manifest = deploy.read_json(deploy.MANIFEST)
        desired = deploy.desired_files(manifest, ROOT.parent / manifest["snapshot"], "modular", None)
        packages = {name: digest for name, (_, digest) in desired.items()}
        if suite.package_hashes() != packages:
            raise RuntimeError("Candidate package hashes do not match the built version")
        if list((ROOT.parent / "data").glob("z*tmp*.zip")):
            raise RuntimeError("Existing diagnostic package in live game")
        selected = [x for x in pick(index_scripts(suite.DATA_DIR), args.group) if re.search(args.match, x)]
        gid = "g63" + args.group
        template = "units" if args.group == "roster" else args.group
        body = (HERE / (template + ".nut")).read_text(encoding="utf-8-sig")
        if args.group in ("roster", "tack"):
            body = (body.replace("g63units", gid)
                    .replace("/*ROSTER_HELPERS*/", (HERE / "roster.nut").read_text(encoding="utf8"))
                    .replace("/*ROSTER_INIT*/", """
            local hero=T.spawnUnit("scripts/entity/tactical/player",::Const.Faction.Player,_arena.X+9,_arena.Y+7);
            hero.setStartValuesEx(["sellsword_background"],false);
            T.equipLoadout(hero,"scripts/items/weapons/arming_sword");
            hero.m.IsControlledByPlayer=true; hero.enableAIControl();
            """)
                    .replace("/*ROSTER_RECORD*/", """
                        if (path.find("/mounted/")!=null)
                        {
                            fields.stage="activate";
                            local admission=M.Enemies.activateActor(unit);
                            fields.admitted <- admission.OK?1:0;
                            fields.foot <- admission.FellBackToFoot?1:0;
                            unit.getSkills().update();
                            if (M.isMounted(unit)) fields.mount=M.getState(unit).Record.Mount;
                        }
                        /*COMBAT_START*/
                        fields.stage = "snapshot";fields.record <- at;
                        exportSheet(hero,unit,at);""")
                    .replace("/*ROSTER_DONE*/", "hero.cancelAIControl();T.despawnUnit(hero);"))
        if args.combat_start:
            if args.group != "roster":
                raise ValueError("--combat-start requires roster")
            body = body.replace("/*COMBAT_START*/", """
                        fields.stage="combat_start";
                        unit.getSkills().onCombatStarted();unit.getSkills().update();
                        fields.brv <- unit.getBravery();
                        fields.maxFat <- unit.getFatigueMax();
                        fields.ap <- unit.getActionPointsMax();
                        """)
        body = body.replace("/*SCRIPTS*/[]", json.dumps(selected, ensure_ascii=False))
        body = body.replace("/*AFFIXES*/false", str(args.affixes).lower())
        body = offline_helpers(body)
        name = Path(d) / (gid + ".nut")
        name.write_text(body, encoding="utf-8")
        suite.GROUPS[gid] = {"file": str(name), "title": args.group}
        ok, detail = suite.compile_nut(name)
        if not ok:
            raise RuntimeError(detail)
        print(f"{gid}: compile OK, {len(selected)} scripts", flush=True)
        if not args.run:
            return
        receipt = out / (args.label + ".json")
        log = out / (args.label + ".log")
        with log.open("w", encoding="utf-8") as f, contextlib.redirect_stdout(f):
            result = suite.run_live_once(gid, args.timeout, 150)
        result.update(packages=packages, scope=selected, source=hashlib.sha256(body.encode()).hexdigest(),
                      affixes=args.affixes, group=gid)
        if not result["rc"]:
            chunks = {}
            for pair in result["pairs"]:
                if "wire" in pair:
                    fragments = chunks.setdefault(pair["scenario"], [])
                    if int(pair["seq"]) != len(fragments):
                        raise RuntimeError("A chunk of the offline board was lost")
                    fragments.append(pair.pop("wire"))
            roster = []
            for key, parts in chunks.items():
                if not re.fullmatch(r"[A-Za-z0-9_-]+", key):
                    raise ValueError("Invalid scenario")
                board = json.loads("".join(parts).replace("%20", " ").replace("%25", "%"))
                if args.group in ("roster", "tack"):
                    roster.append((int(key.removeprefix("row_")), board))
                    continue
                dest = out / f"{args.label}_{key}.board"
                dest.write_text(json.dumps(board, ensure_ascii=False, separators=(",", ":")), encoding="utf-8")
                result.setdefault("boards", {})[key] = hashlib.sha256(dest.read_bytes()).hexdigest()
            if args.group in ("roster", "tack"):
                records = {int(r["record"]): r for r in result["pairs"] if "record" in r}
                if len(records) != len(roster) or not records:
                    raise ValueError("Missing actor capture")
                rows = [dict(path=records[i]["scenario"], variant=int(records[i]["variant"]), actor=x)
                        for i, x in sorted(roster)]
                data = out / f"{args.label}_roster.board"
                data.write_text(json.dumps({"roster": rows}, separators=(",", ":")), encoding="utf8")
                result["boards"] = {"roster": hashlib.sha256(data.read_bytes()).hexdigest()}
                result["pairs"] = [r for r in result["pairs"] if "seq" not in r]
        receipt.write_text(json.dumps(result, indent=2, ensure_ascii=False), encoding="utf-8")
        if suite.package_hashes() != packages:
            raise RuntimeError("Candidate package drift")
        print(receipt, result["rc"], result["checks"], len(result["pairs"]), result["failures"][:8])
        if result["rc"]:
            print(result["log"])
            sys.exit(1)


if __name__ == "__main__":
    main()
