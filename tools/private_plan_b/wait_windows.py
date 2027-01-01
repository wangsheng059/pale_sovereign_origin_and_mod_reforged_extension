"""Reconstruct real two-round windows from protected live logs, independent of the engine."""
import argparse
from collections import Counter, defaultdict
import json
from pathlib import Path
import re
from wait_summary import summarize


def phases(trial):
    events, reasons = [], defaultdict(list)
    for line in trial.splitlines()[1:]:
        row = line.removeprefix("[PrivatePB] ").split()
        if row[:1] == ["localWait"]:
            _, rnd, actor, ap, reason = row
            reasons[int(rnd),int(actor),int(ap)].append(reason)
        if row[:1] == ["waitTile"]:
            _, rnd, actor, event, tile = row
            prev = events[-1]
            assert (prev["round"], prev["actor"], prev["event"]) == (int(rnd), int(actor), event)
            prev["tile"] = int(tile)
        if row[:1] != ["wt"]:
            continue
        _, rnd, who, own, what, ap, fat, ini, hp, spent, detail = row
        if what == "damageCause":
            hit = events[-1]
            assert (hit["event"],hit["round"],hit["actor"],hit["hp"]) == ("damage",int(rnd),int(who),int(hp))
            assert "cause" not in hit
            hit["cause"] = detail
        events.append(dict(round=int(rnd), actor=int(who), own=own=="true", event=what,
                           ap=int(ap), fat=int(fat), ini=int(ini), hp=int(hp),
                           spent=spent=="true", detail=detail))
    return events, reasons


def skills(events, actor):
    selected, attacks = [], []
    for e in events:
        # Recover can be triggered inside onTurnEnd. Stop at the next
        # activation, before reactions in other actors' turns.
        if e["event"] in ("start","resume"):
            break
        if e["actor"] != actor:
            continue
        if e["event"] == "wait":
            break
        if e["event"] == "skill":
            name, _, attack = e["detail"].rsplit("/",2)
            selected.append(name)
            if attack == "true":
                attacks.append(name)
    return selected, attacks


def windows(trial):
    events, reasons = phases(trial)
    mounted = {(int(r),int(a),int(ap)): name for r,a,ap,name in
               re.findall(r"\[PrivatePB\] mountedWait (\d+) (\d+) (\d+) (\S+)",trial)}
    sources = {(int(r),int(a)): dict(ap=int(ap),threshold=int(t),path=path.strip())
               for r,a,ap,t,path in re.findall(r"\[PrivatePB\] waitSource (\d+) (\d+) (\d+) (\d+)([^\r\n]*)",trial)}
    slots = [i for i,e in enumerate(events) if e["event"] in ("start","resume")]
    starts = {(e["round"],e["actor"],e["event"]):i for i in slots for e in [events[i]]}
    keys = set()
    for i,e in enumerate(events):
        if not (e["own"] and e["event"] == "wait" and e["spent"] and e["detail"] == "true"):
            continue
        rnd, who = e["round"], e["actor"]
        assert (rnd,who) not in keys, ("Repeated wait",rnd,who)
        keys.add((rnd,who))
        request_at = next(j for j in range(i-1, -1, -1) if events[j]["actor"] == who
                          and events[j]["round"] == rnd and events[j]["event"] == "request")
        request = events[request_at]
        # Turn-end effects can deal damage inside entityWaitTurn, before the
        # accepted wait is logged. Keep it separate from incoming attacks.
        entry = [a for a in events[request_at+1:i] if a["actor"] == who]
        ticks = [a for a in entry if a["event"] == "damage"]
        args = request["detail"].split("/")
        queue = [int(u) for u in args[1].split(",") if u]
        assert args[0] == "true" and not request["spent"]
        resume = starts.get((rnd,who,"resume"))
        nxt = starts.get((rnd+1,who,"start"))
        # A last-slot Second Wind can continue inside the current activation.
        # It earns no synthetic resume and cannot be counted twice.
        immediate = None
        if resume is None and not any(u != who for u in queue):
            direct = []
            for a in events[i+1:]:
                if a["round"] != rnd or a["event"] in ("start","resume"):
                    break
                if a["actor"] == who:
                    direct.append(a)
                    if a["event"] == "end":
                        break
            acted, attacks = skills(direct, who)
            terminal = next((a for a in direct if a["event"] == "end"), None)
            if acted or terminal and terminal["ap"] < e["ap"]:
                immediate = dict(skills=acted,attacks=attacks,end=terminal)
        end = resume if resume is not None else next(
            (j for j in range(i+1,len(events)) if events[j]["round"]>rnd),len(events))
        assert end>i
        own = [a for a in events[i+1:end] if a["actor"]==who]
        order = next((a["detail"] for a in own if a["event"]=="order"),None)
        harm = [a for a in own if a["event"]=="damage"] if any(u != who for u in queue) else []
        between = None
        if resume is not None and nxt is not None:
            assert resume<nxt
            between = [events[j] for j in slots if resume<j<nxt]
        after, first = skills(events[resume+1:],who) if resume is not None else ([],[])
        finish = None
        if resume is not None:
            for event in events[resume+1:]:
                if event["round"] != rnd or event["event"] in ("start","resume"):
                    break
                if event["actor"] == who and event["event"] == "end":
                    finish = event
                    break
        following, second = skills(events[nxt+1:],who) if nxt is not None else ([],[])
        duration = [a for a in events[i+1:] if a["actor"]==who and a["round"]==rnd]
        bonuses = [a["detail"] for a in duration if a["event"]=="fangs"]
        used = [a["detail"] for a in duration if a["event"]=="fangsUsed"]
        assert len(used) <= 1 and all(b=="15/15/15" for b in bonuses)
        yield dict(wait=e,request=request,queue=queue,order=order,source=sources.get((rnd,who)), immediate=immediate,
                   mountedReason=mounted.get((rnd,who,request["ap"])),
                   localConsidered=reasons[rnd,who,request["ap"]],resumeEnd=finish,
                   entryLoss=sum(int(a["detail"]) for a in ticks),
                   entryKilled=any(a["hp"]<=0 for a in ticks),
                   entrySources=[a["detail"] for a in entry if a["event"]=="damageCause"],
                   damageEvents=[dict(phase=phase,loss=int(a["detail"]),hp=a["hp"],cause=a.get("cause"))
                                 for phase,rows in (("entry",ticks),("exposure",harm)) for a in rows],
                   interveningTurns=sum(i<j<end for j in slots),
                   loss=sum(int(a["detail"]) for a in harm),
                   killed=any(a["hp"]<=0 for a in harm),
                   resumed=events[resume] if resume is not None else None,
                   skills=after,attacks=first,next=events[nxt] if nxt is not None else None,
                   nextSkills=following,nextAttacks=second,
                   gap=len(between) if between is not None else None,
                   enemies=sum(not a["own"] for a in between) if between is not None else None,
                   bonus=bonuses,consumed=used)


def count(items):
    c = Counter()
    for row in items:
        c["accepted"] += 1
        c["exposedLoss"] += row["loss"]
        c["entryLoss"] += row["entryLoss"]
        c["entryKilled"] += row["entryKilled"]
        c["entryDamaged"] += row["entryLoss"] > 0
        c["deadWaiting"] += row["killed"]
        c["resumed"] += row["resumed"] is not None
        c["last"] += not any(t != row["wait"]["actor"] for t in row["queue"])
        c["restoredByWait"] += row["wait"]["ap"] > row["request"]["ap"]
        c["immediateContinuation"] += bool(row["immediate"])
        c["immediateAttack"] += bool(row["immediate"] and row["immediate"]["attacks"])
        start, finish = row["resumed"], row["resumeEnd"]
        if start and finish:
            c["resumeEndMeasured"] += 1
            c["resumeSpent"] += finish["ap"] < start["ap"]
            c["spentWithoutSkill"] += finish["ap"] < start["ap"] and not row["skills"]
            if "tile" in start and "tile" in finish:
                c["resumePositions"] += 1
                c["changedTile"] += start["tile"] != finish["tile"]
                c["changedWithoutSkill"] += start["tile"] != finish["tile"] and not row["skills"]
                c["idleResume"] += start["tile"] == finish["tile"] and not row["skills"] and finish["ap"] == start["ap"]
        c["skillResumes"] += bool(row["skills"])
        c["attackResumes"] += bool(row["attacks"])
        c["reachedBoth"] += row["gap"] is not None
        both = bool(row["attacks"] and row["nextAttacks"])
        c["backToBack"] += row["gap"]==0
        c["backToBackAttacks"] += row["gap"]==0 and both
        c["noFoeBetween"] += row["enemies"]==0
        c["noFoeAttacks"] += row["enemies"]==0 and both
        c["bonusSeen"] += bool(row["bonus"])
        c["bonusConsumed"] += bool(row["consumed"])
        c["bonusUnused"] += bool(row["bonus"] and not row["consumed"])
    return c


def extract(path):
    reports = list(summarize(path))
    raw = path.read_text("utf8").split("[PrivatePB] trial ")[1:]
    for idx,(trial,report) in enumerate(zip(raw,reports,strict=True)):
        rows = list(windows(trial))
        counts = count(rows)
        for k in ("accepted","resumed","exposedLoss","entryLoss","entryKilled","entryDamaged",
                  "deadWaiting","backToBack","noFoeBetween"):
            assert counts[k] == report["wait"][k], (path,idx,k,counts[k],report["wait"][k])
        assert counts["skillResumes"] <= report["wait"]["skillResumes"]
        yield dict(file=path.stem,trial=idx,mode=report["stats"]["mode"],seed=report["stats"]["seed"],
                   formation=report["formation"],counts=counts,windows=rows)


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("folder",type=Path)
    p.add_argument("output",type=Path)
    p.add_argument("names",nargs="+")
    args = p.parse_args()
    trials = [row for s in args.names for row in extract(args.folder/(s+".log"))]
    totals = defaultdict(Counter)
    for row in trials:
        totals["all"].update(row["counts"])
        totals[str(row["mode"])].update(row["counts"])
    args.output.write_text(json.dumps(dict(totals=totals,trials=trials),indent=2),"utf8")
    print(len(trials),"trials",totals["all"])
