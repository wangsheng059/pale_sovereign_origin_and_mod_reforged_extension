"""Compare fixed and timed local wait_replay reports without comparing unrelated rows."""
import argparse
from collections import Counter
import hashlib
import json
from pathlib import Path
from statistics import mean, median


def read(path):
    return json.loads(path.read_bytes())


def order(row):
    return [row.get(k) for k in ("action_kind","skill_id","target_ext_id","dest_x","dest_y")]


def metric(rows):
    sims = sum(x["total_sims"] for x in rows)
    times = sorted(x["elapsed_ms"] for x in rows)
    return dict(n=len(rows), depth=mean(x["max_depth"] for x in rows), depths=Counter(x["max_depth"] for x in rows),
                sims=sims, simsSec=1000*sims/sum(times), ms=sum(times), median=median(times), p95=times[int(.95*len(times))],
                maxMs=times[-1], extended=sum(x["critical_ext"] for x in rows), waits=sum(x["best_kind"]==1 for x in rows),
                baseWait=sum(x["best_kind"]==1 and x["base_materialized"] for x in rows),
                overClient=sum(x>1500 for x in times), zeroSims=sum(x["total_sims"]==0 for x in rows))


def target_layer(board, row):
    """Use the reference target when stratifying; never split a pair across groups."""
    target = next((a for a in board["actors"] if a["id"]==row["target_ext_id"]),None)
    if target is None:
        return "none"
    return "air" if target.get("fl",{}).get("air") else "ground"


def compare(paths, inputs, strict=False):
    records = [read(p) for p in paths]
    assert len(records) > 1 and all(d["identity"] == records[0]["identity"] for d in records)
    keys = list(records[0]["cases"])
    assert all(list(d["cases"]) == keys for d in records)
    boards = [json.loads(l) for f in inputs for l in f.read_bytes().splitlines()]
    assert len(boards) == len(keys)
    identity = records[0]["identity"]
    if "wait_trace" in records[0]["cases"][keys[0]]["first"]:
        for board in boards:
            board["debug_4table"] = True
    replay = [boards[i] for i in identity["warmup"]] + boards * identity["repeat"]
    data = ("\n".join(json.dumps(b, separators=(",", ":"), sort_keys=True) for b in replay)+"\n").encode()
    if hashlib.sha256(data).hexdigest() != identity["inputs"]:
        raise ValueError("Input boards do not match replay, including action order and seed")
    rows = [[d["cases"][key]["first"] for key in keys] for d in records]
    changed, fields, transitions = [], Counter(), Counter()
    groups = {"all":[]}
    for i, board in enumerate(boards):
        draws = [r[i] for r in rows]
        assert all(x["resolved_root_id"] == board["rootId"] for x in draws)
        old, new = draws[0], draws[-1]
        if old.get("follow_up") != new.get("follow_up"):
            transitions["follow"] += 1
        if order(old) != order(new):
            transitions["order"] += 1
        if old["override_active"] != new["override_active"]:
            transitions["override"] += 1
        fields.update(k for k in old.keys() | new.keys() if k not in ("elapsed_ms","nn_ms")
                      and (k not in old or k not in new or old[k] != new[k]))
        if order(old) != order(new) or old["override_active"] != new["override_active"]:
            boundaries = [index for index,(a,b) in enumerate(zip(draws,draws[1:]),1)
                          if order(a) != order(b) or a["override_active"] != b["override_active"]]
            transitions["last/"+str(boundaries[-1])] += 1
            changed.append(dict(row=i, root=board["rootId"], round=board["round"], actions=list(map(order,draws)),
                                changes=boundaries,
                                overrides=[r["override_active"] for r in draws], arms=[len(r["cand_q"]) for r in draws],
                                waited=sum(a.get("ws",0) for a in board["actors"])))
        groups["all"].append(i)
        air = sum(bool(a.get("fl",{}).get("air")) for a in board["actors"] if a["side"]==1)
        groups.setdefault("air/"+str(air),[]).append(i)
        groups.setdefault("arms/"+str(len(old["cand_q"])),[]).append(i)
        groups.setdefault("refTarget/"+target_layer(board,old),[]).append(i)
        groups.setdefault("sameOrder/"+str(order(old)==order(new)),[]).append(i)
        actor = next(a for a in board["actors"] if a["id"] == board["rootId"])
        groups.setdefault("resume/"+str(actor.get("ws",0)),[]).append(i)
        charge = any("charge" in str(a[0]) for a in actor.get("skSlots",[]) if a)
        groups.setdefault("chargeSlot/"+str(charge),[]).append(i)
    if strict and fields:
        raise ValueError(dict(fields))
    return dict(sources=[p.name for p in paths], binaries=[r["binary"] for r in records],
                fields=fields, transitions=transitions, changed=changed, groups={k:[metric([rs[i] for i in ids]) for rs in rows]
                                                      for k,ids in groups.items()})


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output",type=Path)
    parser.add_argument("reports",nargs="+",type=Path)
    parser.add_argument("--boards",nargs="+",type=Path,required=True)
    parser.add_argument("--strict",action="store_true")
    args=parser.parse_args()
    result=compare(args.reports,args.boards,args.strict)
    args.output.write_text(json.dumps(result,indent=2,ensure_ascii=False),"utf8")
    print(len(result["changed"]),"changed actions or override flags",result["fields"])
