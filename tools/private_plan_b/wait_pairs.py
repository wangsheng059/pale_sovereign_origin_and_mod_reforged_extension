"""Pair protected-game reports by seed and rolled lineup. Count only resolved fights as wins."""
import argparse
from collections import Counter
import json
from pathlib import Path
from wait_summary import summarize


def read(folder, name):
    result = json.loads((folder / (name + ".json")).read_bytes())
    if result["rc"] or result["failures"]:
        raise ValueError("Incomplete test: " + name)
    rows = list(summarize(folder / (name + ".log")))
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


def totals(rows):
    c = Counter()
    skills = Counter()
    for r in rows:
        c["games"] += 1
        for k in ("win","loss","incomplete","hpLost","mountLost"):
            c[k] += r[k]
        for k in ("rounds","allies","foes","rides","actions","dealt","taken","charge","net","breath","ourFalls",
                  "ourDives","pbCalls","hits","exec","pets","petExec","stale","rejected","timeouts","sent","shadow"):
            c[k] += r["stats"].get(k,0)
        c.update(r["wait"])
        skills.update(r["skills"])
    return dict(c, skills=skills)


def compare(folder, names):
    matches, excluded = [], []
    for pair in names:
        left, right = pair.split("/")
        a, b = read(folder,left), read(folder,right)
        assert len(a) == len(b)
        for x,y in zip(a,b):
            if x["party"] and y["party"] and x["party"] != y["party"]:
                raise ValueError("Different party scenarios: " + pair)
            if not (x["wait"].get("trackedAttacks") and y["wait"].get("trackedAttacks")):
                # Avoid mixing a newly instrumented numerator with older fights.
                for slot in (x,y):
                    for k in ("trackedAttacks","damagingAttacks","directHits"):
                        slot["wait"].pop(k,None)
            (matches if key(x)==key(y) else excluded).append([x,y])
    results = {}
    for mode in [0,1,2,3,None]:
        pairs = [(x,y) for x,y in matches if mode is None or x["stats"]["mode"] == mode]
        results[str(mode) if mode is not None else "all"] = [
            totals([p[i] for p in pairs]) for i in (0,1)]
    return dict(totals=results, matches=matches, excluded=excluded)


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("folder",type=Path)
    p.add_argument("output",type=Path)
    p.add_argument("pairs",nargs="+",help="before/after stems")
    args = p.parse_args()
    report = compare(args.folder,args.pairs)
    args.output.write_text(json.dumps(report,ensure_ascii=False,indent=2),"utf8")
    print(len(report["matches"]), "matched,", len(report["excluded"]), "excluded")
