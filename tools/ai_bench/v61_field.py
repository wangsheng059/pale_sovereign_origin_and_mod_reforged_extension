"""Run additional fixed-budget, two-sided AI matches in the existing test mirror.

Reuse G17's battle clock and turn-queue cleanup without changing its release gate.
The comparison side uses Reforged actors, with an optional faction/position swap.
The recorded 'foes' always denotes the evaluated group and 'taken' damage to its opponents.
"""
import argparse
import json
import re
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))
import deploy

suite = deploy.run_suite
OUT = ROOT / "dist" / "v61_ai"
# Cost, excluding the separate Strength figure. Use stock live troop templates for the reference side.
BATTLES = {
    "north": (165, 164, ["unhold_frost", "humans/barbarian_chosen", "humans/barbarian_champion", "humans/barbarian_marauder"],
              ["barbarian_tundra_mammoth", "barbarian_firstborn", "humans/barbarian_wolf_marauder", "wildman_skald"]),
    "scar": (155, 148, ["orc_warlord", "orc_warrior", "orc_berserker", "orc_warrior"],
             ["orc_ironscar_ravager", "orc_bone_flayer", "orc_scar_snatcher", "orc_crimson_chanter"]),
    "beasts": (180, 186, ["unhold_frost"] * 3, ["wild_tundra_mammoth", "wild_rock_unhold", "orc_bog_unhold"]),
    "khan": (165, 163, ["humans/barbarian_chosen", "unhold_frost", "humans/barbarian_champion", "humans/barbarian_marauder"],
             ["barbarian_firstborn", "barbarian_khan_boss:war_mammoth", "wildman_skald"]),
    "blood": (200, 198, ["orc_warlord", "orc_warrior", "orc_warlord", "unhold_frost"],
              ["orc_rock_unhold", "orc_bloodfang_boss:ironmane_boar", "orc_berserker"]),
    "mire": (220, 215, ["unhold_frost", "orc_warlord", "unhold_frost", "orc_warlord"],
             ["orc_bog_unhold", "orc_mirefang_boss:wyvern_tamed", "orc_shaman"]),
    "skull": (200, 194, ["orc_warlord", "unhold_frost", "orc_warlord", "orc_warrior"],
              ["orc_ironscar_ravager", "orc_skullsplitter_boss", "orc_crimson_chanter"]),
    "boar": (150, 146, ["orc_warlord", "unhold_frost", "orc_warrior"],
             ["orc_feral_boar_reaver:war_boar", "orc_bone_flayer", "orc_feral_boar_reaver:war_boar"]),
}

SETUP = """
    local function fieldUnit(entry, side, x, y)
    {
        local spec=::split(entry,":"), name=spec[0], path=name.find("/")==null?"enemies/"+name:name;
        local fac=::World.FactionManager.getFactionOfType(::Const.FactionType.NobleHouse).getID();
        local a=T.spawnUnit("scripts/entity/tactical/"+path,fac,x,y);
        quiet(a);
        a.assignRandomEquipment();
        a.setFaction(enemy);
        a.onSpawned();
        if (side!=enemy) a.setFaction(side);
        if (M.isMounted(a)) M.detach(a);
        if (spec.len()>1)
        {
            local rec=M.newRecord(spec[1],{SkipTraits=true});
            if (name=="barbarian_khan_boss")
            {
                M.putArmor(rec,M.newArmorRecord("mammoth_iron_spiked_barding"));
                a.getFlags().set("FH_KinActions",true);
            }
            M.attach(a,rec);
        }
        a.getSkills().onCombatStarted();
        if (spec.len()>1 && F.isFlyingRider(a) && !F.isAirborne(a)) fly(a);
        return ready(a);
    }

"""
TEAMS = """
            local us=[], them=[], flip=job.Flip;
            foreach(i,key in job.Form.Peers)
                us.push(fieldUnit(key,flip?enemy:pet,flip?sx+5+i/3:sx-i/3,sy+1+i%3));
            foreach(i,key in job.Form.Foes)
                them.push(fieldUnit(key,flip?pet:enemy,flip?sx-i/3:sx+5+i/3,sy+1+i%3));
            foreach(u in us) bench.Units[u.getID()]=true;
            foreach(u in them) bench.Units[u.getID()]=false;
            local st=status(us), opp=status(them);
            c.eq(st.alive,job.Form.Peers.len(),"reference roster");
            c.eq(opp.alive,job.Form.Foes.len(),"new roster");
            foreach(i,u in them)
            {
                if (job.Form.Foes[i].find(":")!=null) c.ok(M.isMounted(u),"mounted "+job.Form.Foes[i]);
                c.ok(AI.isPlayerAlliedFaction(u)==flip,"controller side");
                if (u.ClassName in S.FH.Training)
                    c.ok(u.getFlags().getAsInt("FH_TrainingGrade")>=1,"trained before side swap");
            }
"""


def common_opponent(cost):
    # The same equipment rolls and positions are used on both legs, checked via teamKey.
    units = ["orc_warrior", "humans/barbarian_champion", "orc_berserker", "humans/barbarian_marauder"]
    return units + (["orc_young"] if cost <= 165 else ["unhold_frost"])


def source(cases, seeds, side="original", control=None):
    src = (ROOT / "tools/cavalry_tests/g17_plan_a_undead.nut").read_text(encoding="utf8")
    def splice(left, right, body):
        nonlocal src
        start = src.index(left)
        src = src[:start] + body + src[src.index(right, start):]
    forms = []
    arms = ["reference", "new"] if control == "paired" else [control]
    for index, (key, (cost, _, peers, foes)) in enumerate(BATTLES.items()):
        if key not in cases:
            continue
        for arm in arms:
            label = (arm + "_" if arm else "") + key
            group = peers if arm == "reference" else foes
            hosts = common_opponent(cost) if arm else peers
            forms.append("{ID=" + json.dumps(label) + ",Peers=" + json.dumps(hosts)
                         + ",Foes=" + json.dumps(group) + ",Offset=" + str(100 * index) + "}")
    splice("    local formations =", "    mod.hook(", "    local formations=[" + ",".join(forms) + "];"
           + " foreach(form in formations) for(local sd=1;sd<=" + str(seeds) + ";++sd) "
           + "foreach (flip in " + json.dumps({"original": [False], "swapped": [True], "both": [False, True]}[side])
           + ") jobs.push({Form=form,Seed=48000+form.Offset+sd,Flip=flip});\n")
    splice("    local function brother(", '    F.on("crash"', SETUP)
    splice("            local us = [", "            // A shaman may take", TEAMS)
    old = "else if (bolted && airborne)"
    src = src.replace(old, """else
                {
                    ++s.enemyUses;
                    local name="cast_"+(id.find("actives.")==0?id.slice(8):id);
                    if (!(name in s)) s[name] <- 0;
                    ++s[name];
                    if (id==M.ChargeID) ++s.enemyCharges;
                }
                if (!own && bolted && airborne)""")
    # Freeze the six-round snapshot before the next actor starts. Very short AI turns
    # may otherwise finish between two real-time watchdog polls.
    src = src.replace("if (current <= 6) bench.Played[current] <- true;",
                      """if (current <= 6) bench.Played[current] <- true;
                else if (bench.Active)
                {
                    bench.Cut <- bench.Snapshot();
                    bench.Active=false;
                    ::Tactical.TurnSequenceBar.m.IsOnAI=false;
                }""")
    src = src.replace("bench.Score = stats;", """bench.Score = stats;
            bench.Cut <- null;
            bench.Snapshot <- function() { return {Us=status(us),Them=status(them)}; };""")
    src = src.replace("local actor = tsb.getActiveEntity();", """if (bench.Cut!=null)
                {
                    p=bench.Cut.Us; e=bench.Cut.Them;
                }
                local actor = tsb.getActiveEntity();""")
    src = src.replace("bench.Active = false;\n                tsb.m.IsOnAI", "bench.Active = false;\n                bench.Snapshot=null;\n                tsb.m.IsOnAI")
    src = src.replace("seed = job.Seed, lateActions",
                      "flipped=job.Flip?1:0,enemyUses=0,enemyCharges=0,seed = job.Seed, lateActions")
    src = src.replace("hp = 0, alive = 0", "armor = 0, hp = 0, alive = 0")
    src = src.replace("st.hp += u.getHitpoints();", "st.hp += u.getHitpoints(); st.armor+=u.getArmor(0)+u.getArmor(1);")
    src = src.replace("stats.foes <- e.alive;", """stats.foes <- e.alive;
                stats.armor <- p.armor; stats.armorMax <- st.armor;
                stats.foeArmor <- e.armor; stats.foeArmorMax <- opp.armor;""")
    src = src.replace("Controlled Plan A mixed formations", "Fixed-budget AI battles")
    src = src.replace("Plan A: mounted undead, walking guards and coffin riders versus air and ground formations", "Experimental peer battles")
    src = src.replace("plan_a_", "field_").replace("g17", "g186").replace("G17", "G186")
    src = src.replace("stats.decisions > 0 && stats.actions > 0", "stats.enemyUses > 0 && stats.actions > 0")
    return src


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--cases", nargs="+", default=list(BATTLES), choices=list(BATTLES))
    p.add_argument("--seeds", type=int, choices=range(1, 11), default=2)
    p.add_argument("--side", choices=["original", "swapped", "both"], default="original")
    p.add_argument("--control", choices=["reference", "new", "paired"], help="Compare either team against a common opponent")
    p.add_argument("--label", required=True)
    args = p.parse_args()
    if not re.fullmatch("[A-Za-z0-9_-]+", args.label):
        p.error("Invalid label")
    OUT.mkdir(parents=True, exist_ok=True)
    with deploy.candidate_guard(), tempfile.TemporaryDirectory(dir=OUT) as temp:
        suite.use_game(deploy.candidate.GAME, ROOT / "tools/cavalry_tests")
        manifest = deploy.read_json(deploy.MANIFEST)
        desired = deploy.desired_files(manifest, ROOT.parent / manifest["snapshot"], "modular", None)
        packages = {name: digest for name, (_, digest) in desired.items()}
        if suite.package_hashes() != packages:
            raise ValueError("Not the current candidate")
        path = Path(temp) / "g186.nut"
        path.write_text(source(args.cases, args.seeds, args.side, args.control), encoding="utf8")
        total = len(args.cases) * args.seeds * (2 if args.side == "both" else 1)
        suite.GROUPS["g186"] = {"file": str(path), "title": "Fixed-cost reference battles"}
        if args.control == "paired":
            total *= 2
        result = suite.run_live_once("g186", 180 + 125 * total, 180)
        if suite.package_hashes() != packages:
            raise RuntimeError("Candidate package drift")
        rows = result.get("pairs", [])
        result.update(packages=packages, side=args.side, control=args.control, formations={k: BATTLES[k] for k in args.cases})
        if args.control:
            result["opponents"] = {k: common_opponent(BATTLES[k][0]) for k in args.cases}
        if args.control == "paired":
            roles = {}
            for r in rows:
                _, side, kind = r["scenario"].split("_", 2)
                roles.setdefault((kind, r["seed"], r["flipped"]), {})[side] = r["teamKey"]
            result["unmatched"] = [key for key, row in roles.items()
                                   if not row.get("reference") or row["reference"] != row.get("new")]
            if result["unmatched"]:
                print("Different opponent roll", result["unmatched"])
                result["rc"] = 1
        (OUT / (args.label + ".json")).write_text(json.dumps(result, ensure_ascii=False, indent=2), encoding="utf8")
        return result["rc"] or int(len(rows) != total)


if __name__ == "__main__":
    sys.exit(main())
