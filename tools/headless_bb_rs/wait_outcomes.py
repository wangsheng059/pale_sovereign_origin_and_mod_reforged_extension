"""Audit Wait rankings on separate continuation draws for one version of the rules."""
import argparse
from collections import Counter
import json
from pathlib import Path
from statistics import mean


def arms(row):
    trace = row["wait_trace"]
    kinds = [a["kind"] for a in row["rust_post_prune"]]
    if row.get("shared_with_base"):
        kinds[0] = row["shared_with_base"]["kind"]
    waits = [i for i,k in enumerate(kinds) if k==1 or k==0 and trace["first_wait"][i]==16]
    now = [i for i,k in enumerate(kinds) if k not in (0,1,57)]
    return waits, now


def score(report):
    n = report["holdout_samples"]
    assert n in (32,64,128)
    counts = Counter()
    decisions = []
    for key,c in report["cases"].items():
        r = c["first"]
        t = r["wait_trace"]
        draws = t["holdout"]
        assert len(draws)==n and all(len(x)==len(r["cand_q"]) for x in draws)
        waits, immediate = arms(r)
        counts["boards"] += 1
        if not waits or not immediate:
            continue
        counts["comparable"] += 1
        # Preserve both enemy regimes in each half. Select one representative
        # per class on the other half, never on the scored continuations.
        split = (draws[0::4] + draws[1::4], draws[2::4] + draws[3::4])
        folds = []
        for choose, test in (split,split[::-1]):
            best = lambda options: max(options,key=lambda i: sum(d[i][1] for d in choose))
            a,b = best(waits), best(immediate)
            folds.append(dict(wait=a,immediate=b,
                              delta=mean(d[a][1]-d[b][1] for d in test),
                              wins=sum(int(d[a][0]==0)-int(d[b][0]==0) for d in test),
                              dead=sum(d[a][2]-d[b][2] for d in test)))
        deltas = [v["delta"] for v in folds]
        verdict = "wait" if min(deltas)>0 else "now" if max(deltas)<0 else "mixed"
        counts[verdict] += 1
        chosen = "wait" if r["best_idx"] in waits else "now" if r["best_idx"] in immediate else "other"
        counts[verdict+"_"+chosen] += 1
        gaps = {}
        for label,values in (("neural",r["nn_probs"]),("calibrated",t["calibrated"]),("finalQ",r["cand_q"])):
            if not values:
                continue
            gap = max(values[i] for i in waits)-max(values[i] for i in immediate)
            gaps[label] = gap
            counts[label+"_under"] += verdict=="wait" and gap<0
            counts[label+"_over"] += verdict=="now" and gap>0
            counts[label+"_tie"] += verdict!="mixed" and gap==0
        decisions.append(dict(case=key,root=r["resolved_root_id"],picked=chosen,order=r["action_kind"],
                              override=r["override_active"],verdict=verdict,folds=folds,gaps=gaps))
    return dict(binary=report["binary"],identity=report["identity"],draws=n,summary=counts,rows=decisions)


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("source",type=Path)
    p.add_argument("output",type=Path)
    args = p.parse_args()
    v = score(json.loads(args.source.read_bytes()))
    args.output.write_text(json.dumps(v,indent=2),"utf8")
    print(args.source.name,v["summary"])
