"""Join legal menus, search arms, private replies and execution receipts by game and request."""
import argparse
from collections import Counter, defaultdict
import json
from pathlib import Path
import re


def load_rows(path):
    return [json.loads(line) for line in path.read_bytes().splitlines() if line]


def inspect(folder, name):
    info = json.loads((folder / (name+".json")).read_bytes())
    if info["rc"] or info["failures"]:
        raise ValueError("Incomplete game " + name)
    log = (folder / (name+".log")).read_text("utf8")
    accepted = {}
    actors = {}
    trial_modes = {}
    for index, trial in enumerate(log.split("[PrivatePB] trial ")[1:]):
        trial_modes[index] = int(trial.split()[0])
        for actor in re.findall(r"\[PrivatePB\] wt \d+ (\d+) true ",trial):
            actors[int(actor)] = index
        for rid,actor,rnd,kind,mat,flag in re.findall(
                r"\[PrivatePB\] reply (\d+) (\d+) (\d+) (\S+) (\S+) (\S+)",trial):
            accepted[int(rid)] = index,int(actor),int(rnd),kind,mat=="true",flag=="true"
        for rid, rnd, actor in re.findall(r"\[PrivatePB\] shadow=(\d+) state=(\d+):(\d+):",trial):
            accepted[int(rid)] = index,int(actor),int(rnd),None,None,None
    events = load_rows(folder/(name+".audit.jsonl"))
    requests = [r for r in events if r["type"] == "decision" and r["actor_id"] > 100]
    boards = [r for r in load_rows(folder/(name+".boards.jsonl")) if r["root_id"]>100 and not r["mode_macro"]]
    assert len(requests) == len(boards), (name,len(boards),len(requests))
    assert len({r["req_id"] for r in requests}) == len(requests)
    receipts = defaultdict(list)
    for r in events:
        if r["type"] == "exec_audit":
            check = r["table4_actual_exec"]
            receipts[r["req_id"]].append(check)
    for r,b in zip(requests,boards):
        rid,actor,rnd = r["req_id"],r["actor_id"],r["round"]
        chk = (r["chosen"]["kind"],r["root_ap"],actor,rnd)
        assert chk == (b["action_kind_id"],b["root_ap"],b["root_id"],b["round"]), (name,rid)
        trial = actors.get(actor)
        if rid in accepted:
            trial,who,turn,kind,mat,flag = accepted[rid]
            if kind is not None:
                assert (kind,mat,flag) == (b["action_kind"],b["base_materialized"],b["override_active"])
            assert actor == who, (name,rid,actor,who)
            # Late replies can arrive after a new round. The audit records that rejection separately.
        mode = trial_modes.get(trial,-1)
        live = b["live"]
        unit = next(a for a in live["actors"] if a["id"] == actor)
        legal = [c["skill_id"] for c in r["table1_live_legal"]]
        raw = [c["kind"] for c in r["table2_rust_pre_prune"]]
        cands = [c["kind"] for c in r["table3_rust_search_cands"]]
        prior = (r.get("base_probe") or {}).get("kind")
        if "result" in r:
            result = r["result"]
            assert r["request"]["req_id"] == rid
            assert len(result["cand_q"]) == len(cands) == len(result["cand_visits"])
            assert b["root_id"] == result["resolved_root_id"]
        predicates = Counter(requests=1,legal="__wait__" in legal,raw=1 in raw,
                             explicit=1 in cands,activeBase=prior==1,two=len(cands)==2,
                             baseProbeAvailable="base_probe" in r,
                             onlyRawBaseWait=sorted(cands)==[0,1],
                             twoWithoutAlternative=sorted(cands)==[0,1] and prior in (None,0,1,57))
        actions = [s for s in legal if not s.startswith("__")]
        can_act = any(k not in (0,1,57) for k in cands) or prior not in (None,0,1,57)
        missing = ""
        if not can_act:
            predicates["noNamedImmediate"] += 1
            predicates["menuButNoNamedImmediate"] += bool(actions)
        if "__wait__" in legal and 1 not in cands and prior != 1:
            q = live.get("tq",[])
            if 1 in raw:
                missing = "pruned"
            elif unit.get("ws"):
                missing = "spent"
            elif not any(u != actor for u in q) and not unit.get("hasSWind"):
                missing = "last"
            elif unit["ap"] < 2 and not unit.get("hasSWind"):
                missing = "lowAP"
            elif not any(a["side"] != unit["side"] and a["hp"]>0 for a in live["actors"]):
                missing = "noEnemy"
            else:
                missing = "investigate"
            predicates["missing_"+missing] += 1
        if "__wait__" not in legal and (1 in cands or prior == 1):
            predicates["outsideMenu"] += 1
        chosen = b["action_kind"]
        if chosen == "wait":
            label = "base" if b["base_materialized"] else "explicit"
            predicates[label+"Suggested"] += 1
            predicates[label+"Returned"] += rid in accepted and mode in (1,2)
        statuses = []
        follow_wait = r.get("follow_up_kind") == "wait"
        follow_receipts = []
        if follow_wait:
            predicates["followWait"] += 1
        for audit in receipts[rid]:
            if follow_wait and audit["req_kind"]=="wait" and audit["actor_id"]==actor and chosen!="wait":
                status = audit["status"]
                reason = audit.get("reason","").split("|",1)[0]
                follow_receipts.append([status,reason])
                predicates["followWait_"+status] += 1
                if reason:
                    predicates["followReason_"+reason] += 1
            if audit["req_kind"] != chosen or audit["actor_id"] != actor:
                continue
            status = audit["status"]
            reason = audit.get("reason","").split("|",1)[0]
            statuses.append([status,reason])
            if chosen == "wait":
                predicates["wait_"+status] += 1
                if reason:
                    predicates["waitReason_"+reason] += 1
                if status == "executed":
                    predicates[label+"Executed"] += 1
        if follow_wait and not follow_receipts:
            predicates["followWait_withoutReceipt"] += 1
        yield dict(name=name,trial=trial,mode=mode,id=rid,root=actor,round=rnd,ap=r["root_ap"],
                   queue=live.get("tq",[]),eligible="__wait__" in legal,missing=missing,
                   actions=actions,base=prior,candidates=cands,chosen=chosen,override=b["override_active"],
                   materialized=b["base_materialized"],received=rid in accepted,statuses=statuses,
                   followWait=follow_wait,followReceipts=follow_receipts,
                   counts=predicates)


def join(folder, names):
    rows = [d for name in names for d in inspect(folder,name)]
    stats = defaultdict(Counter)
    for row in rows:
        counts = row.pop("counts")
        stats[str(row["mode"])].update(counts)
        stats["all"].update(counts)
    return dict(stats=stats,rows=rows)


def export(folder, names, destination):
    """Rebuild normal-budget input, retaining the complete request where recorded."""
    with destination.open("xb") as fp:
        for name in names:
            audit = load_rows(folder/(name+".audit.jsonl"))
            requests = [r for r in audit if r["type"]=="decision" and r["actor_id"]>100]
            boards = [r for r in load_rows(folder/(name+".boards.jsonl"))
                      if r["root_id"]>100 and not r["mode_macro"]]
            for raw,b in zip(requests,boards,strict=True):
                request = raw.get("request")
                if request is None:
                    request = dict(b["live"],req_id=raw["req_id"],crn_seed=b["crn_seed"])
                request.update(budget_ms=500,criticalBudgetMs=1000,puct_max_depth=8,n_beliefs=16)
                assert request["rootId"] == raw["actor_id"] and request["round"] == raw["round"]
                assert not request.get("mode_macro")
                fp.write((json.dumps(request,separators=(",",":"),sort_keys=True)+"\n").encode())


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("folder",type=Path)
    parser.add_argument("output",type=Path)
    parser.add_argument("names",nargs="+")
    parser.add_argument("--export",type=Path,help="Optional atomic decision JSONL in the report's row order")
    args = parser.parse_args()
    report = join(args.folder,args.names)
    args.output.write_text(json.dumps(report,ensure_ascii=False,indent=2),"utf8")
    if args.export:
        export(args.folder,args.names,args.export)
    print(report["stats"]["all"])
