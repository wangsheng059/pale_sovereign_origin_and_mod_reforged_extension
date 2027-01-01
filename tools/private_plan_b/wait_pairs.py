"""Pair protected-game reports by seed and rolled lineup. Count only resolved fights as wins."""
import argparse
from collections import Counter, defaultdict
import json
from pathlib import Path
import random
from wait_summary import summarize
from wait_windows import extract


def read(folder, name):
    result = json.loads((folder / (name + ".json")).read_bytes())
    if result["rc"] or result["failures"]:
        raise ValueError("Incomplete test: " + name)
    log = folder / (name + ".log")
    rows = list(summarize(log))
    for row,detail in zip(rows,extract(log),strict=True):
        for k in ("attackResumes","reachedBoth","backToBackAttacks","noFoeAttacks","last",
                  "restoredByWait","immediateContinuation","immediateAttack","resumeEndMeasured",
                  "resumeSpent","spentWithoutSkill","resumePositions","changedTile","changedWithoutSkill","idleResume",
                  "bonusSeen","bonusConsumed","bonusUnused"):
            row["wait"][k] = detail["counts"][k]
    assert len(rows) == len(result["pairs"])
    for row, record in zip(rows, result["pairs"]):
        d = row["stats"]
        for k in ("seed", "teamKey", "foeKey", "mode", "rounds", "actions", "dealt", "taken",
                  "allies", "foes", "mount", "hp", "pbCalls", "exec", "lateActions", "stall"):
            assert d[k] == int(record[k]), (name, k)
        assert not d["lateActions"] and not d["stall"]
        if d["mode"] in (0, 3):
            assert not d["exec"] and not d["pbCalls"]
        if d["mode"] == 0:
            assert not d["sent"]
        row["win"] = int(d["allies"] > 0 and d["foes"] == 0)
        row["loss"] = int(d["allies"] == 0 and d["foes"] > 0)
        row["incomplete"] = 1-row["win"]-row["loss"]
        row["hpLost"] = d["hpMax"]-d["hp"]
        row["mountLost"] = d["mountMax"]-d["mount"]
        row["checks"] = result["checks"]
        row["seconds"] = result["seconds"]
        row["binary"] = result["candidate"]["sha256"]
        row["limit"] = result.get("fixture", {}).get("rounds", 6)
        row["party"] = result.get("fixture", {}).get("party")
        row["affixes"] = result.get("fixture", {}).get("affixes",False)
        if row["wait"].get("trackedAttacks"):
            assert row["wait"]["trackedAttacks"] == row["wait"]["attacks"]
    return rows


def key(row):
    d = row["stats"]
    return (row["formation"], row["affixes"], row["limit"], *(d[k] for k in ("mode","seed","teamKey","foeKey","hpMax","foeMax","mountMax","foeMountMax")))


def starting_counts(row):
    # Counts asserted before the first turn in the corresponding live fixture.
    # Old six-round reports omitted party, so use the matched trial's label.
    if row["party"] in ("infantry","arsenal"):
        return 7,7,0
    if row["party"] in ("mixed","guardian","necro"):
        return 5,5,3
    if row["party"] in ("tempo","coop","perks"):
        return (2 if row["formation"] in ("pair","shred","surround","no_fangs","fangs") else 1),1,0
    if row["party"] in ("windows","wind","wind_mail"):
        n = 4 if row["formation"].startswith("reach_") else 1
        return n,n,0
    return None


def totals(rows):
    c = Counter()
    skills = Counter()
    for r in rows:
        c["games"] += 1
        for k in ("win","loss","incomplete","hpLost","mountLost"):
            c[k] += r[k]
        initial = starting_counts(r)
        if initial is not None:
            for k,n,remaining in zip(("oursOffField","foesOffField","ridesLost"),initial,("allies","foes","rides")):
                assert 0 <= r["stats"][remaining] <= n, (r["file"],remaining,n)
                c[k] += n - r["stats"][remaining]
            c["rosterGames"] += 1
        if r["wait"].get("trackedAttacks"):
            c["trackedGames"] += 1
        for k in ("rounds","allies","foes","rides","actions","dealt","taken","charge","net","breath","ourFalls",
                  "ourDives","pbCalls","hits","exec","pets","petExec","stale","rejected","timeouts","sent","shadow"):
            c[k] += r["stats"].get(k,0)
        c.update(r["wait"])
        skills.update(r["skills"])
    return dict(c, skills=skills)


def paired_result(pairs):
    # Compare wins on jointly resolved fights. Keep different modes of
    # the same lineup and seed together when resampling.
    matrix = Counter()
    groups = defaultdict(lambda:[0,0,0,0,0,0])
    label = lambda r: "win" if r["win"] else "loss" if r["loss"] else "open"
    for x,y in pairs:
        matrix[label(x)+"/"+label(y)] += 1
        key = (x["party"], x["formation"], x["stats"]["seed"])
        block = groups[key]
        block[0] += 1
        block[1] += y["stats"]["taken"]-x["stats"]["taken"]
        block[2] += y["stats"]["dealt"]-x["stats"]["dealt"]
        block[3] += y["mountLost"]-x["mountLost"]
        if not x["incomplete"] and not y["incomplete"]:
            block[4] += 1
            block[5] += y["win"]-x["win"]
    n = sum(g[4] for g in groups.values())
    wins = sum(g[5] for g in groups.values())
    result = dict(matrix=matrix,groups=len(groups),resolvedBoth=n,netWins=wins,
                  deltaPct=100*wins/n if n else None)
    if len(groups)<5:
        return result
    rng = random.Random(64017)
    basis = list(groups.values())
    draws = defaultdict(list)
    for _ in range(10000):
        cases = rng.choices(basis,k=len(basis))
        count,lost,dealt,mount,resolved,net = map(sum, zip(*cases))
        if resolved:
            draws["deltaPct"].append(100*net/resolved)
        draws["taken"].append(lost/count)
        draws["dealt"].append(dealt/count)
        draws["mountLost"].append(mount/count)
    result["resampled"] = {}
    for k,v in draws.items():
        v.sort()
        result["resampled"][k] = dict(n=len(v),lo=v[int(.025*len(v))],hi=v[int(.975*len(v))],
                                      positive=sum(z>0 for z in v),negative=sum(z<0 for z in v))
    return result


def same_lineup(a, b):
    if key(a) != key(b):
        return False
    return all(k not in a["stats"] or k not in b["stats"] or a["stats"][k] == b["stats"][k]
               for k in ("armorMax", "foeArmorMax"))


def compare(folder, names, repeat_before=()):
    matches, excluded, replaced = [], [], []
    repeats = [row for stem in repeat_before for row in read(folder, stem)]
    for pair in names:
        left, right = pair.split("/")
        a, b = read(folder,left), read(folder,right)
        assert len(a) == len(b)
        for x,y in zip(a,b):
            if x["party"] and y["party"] and x["party"] != y["party"]:
                raise ValueError("Different party scenarios: " + pair)
            x["party"] = y["party"] = x["party"] or y["party"]
            if not same_lineup(x, y):
                # Accept only a unique replay of an excluded initial lineup.
                # The engine, scenario, seed, mode and rolled stats must agree.
                options = [r for r in repeats if r["binary"] == x["binary"] and
                           r["party"] == y["party"] and same_lineup(r, y)]
                if len(options) != 1:
                    excluded.append([x,y])
                    continue
                replaced.append(dict(excluded=x, repeat=options[0]["file"], pairedWith=y["file"]))
                x = options[0]
                repeats.remove(x)
            if not (x["wait"].get("trackedAttacks") and y["wait"].get("trackedAttacks")):
                # Avoid mixing a newly instrumented numerator with older fights.
                for slot in (x,y):
                    for k in ("trackedAttacks","damagingAttacks","directHits",
                              "activeDamagingAttacks","outsideOnly","offTurnPaid"):
                        slot["wait"].pop(k,None)
            matches.append([x,y])
    if repeats:
        raise ValueError("Unused or ambiguous repeat: " + str([r["file"] for r in repeats]))
    results,paired = {},{}
    for mode in [0,1,2,3,None]:
        pairs = [(x,y) for x,y in matches if mode is None or x["stats"]["mode"] == mode]
        name = str(mode) if mode is not None else "all"
        results[name] = [
            totals([p[i] for p in pairs]) for i in (0,1)]
        paired[name] = paired_result(pairs)
    report = dict(totals=results,paired=paired, matches=matches, excluded=excluded)
    if replaced:
        report["replaced"] = replaced
    return report


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("folder",type=Path)
    p.add_argument("output",type=Path)
    p.add_argument("pairs",nargs="+",help="before/after stems")
    p.add_argument("--repeat-before", action="append", default=[],
                   help="One additional before-version stem for a mismatched lineup")
    args = p.parse_args()
    report = compare(args.folder,args.pairs,args.repeat_before)
    args.output.write_text(json.dumps(report,ensure_ascii=False,indent=2),"utf8")
    print(len(report["matches"]), "matched,", len(report["excluded"]), "excluded")
