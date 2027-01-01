"""Score decisions on a distinct stream of common random scenarios.

Comparisons require the same action menu, successor semantics, and replay
identity. This measures simulated continuation value, not real campaign odds.
"""
import argparse
from collections import Counter
import json
from pathlib import Path
from statistics import mean


def read(path):
    return json.loads(path.read_bytes())


def compare(reference, before, after):
    truth = read(reference)
    n = truth["holdout_samples"]
    versions = [read(f) if f != reference else truth for f in (before,after)]
    assert all(d["identity"] == truth["identity"] and
               list(d["cases"]) == list(truth["cases"]) for d in versions)
    changes = []
    totals = [Counter(),Counter()]
    coverage = [Counter(),Counter()]
    for pos,(key,d) in enumerate(truth["cases"].items()):
        board = d["first"]
        rows = [ver["cases"][key]["first"] for ver in versions]
        for item in rows:
            assert all(item[k] == board[k] for k in ("rust_post_prune","resolved_root_id","base_probe",
                        "shared_with_base","regime_idx")), (key,"different root decision")
            assert item["wait_trace"]["windows"] == board["wait_trace"]["windows"], key
        samples = board["wait_trace"]["holdout"]
        assert len(samples) == n
        values = []
        for j,row in enumerate(rows):
            i = row["best_idx"]
            if i:
                assert row["rust_post_prune"][i]["kind"] == row["best_kind"]
            tuples = [t[i] for t in samples]
            r = dict(score=mean(s[1] for s in tuples),wins=sum(s[0]==0 for s in tuples),
                     losses=sum(s[0]==1 for s in tuples),open=sum(s[0]<0 for s in tuples),
                     dead=sum(s[2] for s in tuples),weightedLoss=sum(s[3] for s in tuples)/100,
                     hp=sum(s[4] for s in tuples),vital=sum(s[5] for s in tuples))
            values.append(r)
            totals[j].update(r)
            totals[j]["sims"] += row["total_sims"]
            totals[j]["waits"] += row["best_kind"] == 1
            for ci,stage in enumerate(row["wait_trace"]["completed"]):
                if ci:
                    group = "wait" if row["rust_post_prune"][ci]["kind"] == 1 else "other"
                    paired = stage[1][0]
                    category = "0" if not paired else "1-7" if paired<8 else "8-15" if paired<16 else "16+"
                    coverage[j][group+"/"+category] += 1
        if rows[0]["best_idx"] != rows[1]["best_idx"]:
            changes.append(dict(position=pos,actor=board["resolved_root_id"],actions=[r["action_kind"] for r in rows],
                                indices=[r["best_idx"] for r in rows],results=values))
    def group(selected):
        deltas = [c["results"][1]["score"]-c["results"][0]["score"] for c in selected]
        return dict(n=len(selected),scoreUp=sum(x>0 for x in deltas),scoreDown=sum(x<0 for x in deltas),
                    delta=sum(deltas),wins=sum(c["results"][1]["wins"]-c["results"][0]["wins"] for c in selected),
                    dead=sum(c["results"][1]["dead"]-c["results"][0]["dead"] for c in selected))
    count = len(truth["cases"])
    return dict(source=reference.name,binaries=[r["binary"] for r in versions],positions=count,repeats=n,
                summaries=totals,coverage=coverage,overall=group(changes),
                intoWait=group([c for c in changes if c["actions"][1]=="wait"]),
                fromWait=group([c for c in changes if c["actions"][0]=="wait"]),changes=changes)


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    for name in ("output","reference","before","after"):
        p.add_argument(name,type=Path)
    args=p.parse_args()
    report=compare(args.reference,args.before,args.after)
    args.output.write_text(json.dumps(report,indent=2),"utf8")
    print(report["positions"],report["overall"],report["intoWait"],report["fromWait"])
