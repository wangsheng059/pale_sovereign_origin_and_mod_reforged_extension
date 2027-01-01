"""Reconstruct execution from turn-bar events, not suggested commands."""
import collections
import json
from pathlib import Path
import sys


def summarize(log):
    for trial in log.read_text("utf8").split("[PrivatePB] trial ")[1:]:
        header, *lines = trial.splitlines()
        mode, seed, form = header.split()
        stats, pending, resumed, suggestions = {}, {}, set(), {}
        counts, skills = collections.Counter(), collections.Counter()
        last, gap = None, {}
        identified = set()
        after_wait = set()
        paid, hits = set(), set()
        active, active_hits, active_paid = None, set(), set()
        zero_hp, opening_ap, before_wait = {True:set(),False:set()}, {}, {}
        last_slot = set()
        applying = {}
        closed = False
        def drop(key, reason):
            if key in suggestions:
                counts[suggestions.pop(key)+reason] += 1
        for line in lines:
            words = line.removeprefix("[PrivatePB] ").split()
            if not words:
                continue
            if words[0] == "stat":
                closed = True
                k, v = words[1].split("=")
                stats[k] = int(v) if v.lstrip("-").isdigit() else v
            elif closed:
                continue
            elif words[0] == "reply":
                _, req, actor, rnd, kind, mat, override = words
                drop((rnd,actor), "Superseded")
                if kind != "wait":
                    continue
                group = "base" if mat == "true" else "override"
                counts[group+"Wait"] += 1
                if override == "true":
                    counts[group+"Flagged"] += 1
                suggestions[rnd,actor] = group
            elif words[0] == "wt":
                _, rnd, actor, own, event, ap, fat, ini, hp, spent, detail = words
                key = rnd,actor
                if event == "damage" and int(hp) <= 0:
                    zero_hp[own=="true"].add(actor)
                if event == "start":
                    opening_ap[key] = int(ap)
                if event in ("start","resume"):
                    active = key
                    if own != "true":
                        gap.clear()
                    elif event == "resume":
                        gap[actor] = int(rnd)
                    elif actor in gap:
                        if gap.pop(actor)+1 == int(rnd):
                            counts["noFoeBetween"] += 1
                    if last and last[1] == actor and last[0]+1 == int(rnd) and last[2] and own == "true":
                        counts["backToBack"] += 1
                    last = int(rnd),actor,event == "resume"
                if own != "true":
                    if event == "damage" and int(detail) > 0:
                        counts["enemyLossEvents"] += 1
                    continue
                identified.add(actor)
                if event == "hit":
                    counts["directHits"] += 1
                    if detail != "0":
                        hits.add((rnd,actor,detail))
                        if active == key:
                            active_hits.add((rnd,actor,detail))
                if event == "paid":
                    paid.add((rnd,actor,detail))
                    if active == key:
                        active_paid.add((rnd,actor,detail))
                if event == "request":
                    before_wait[key] = int(ap)
                    applying[key] = (0, False)
                    if not any(who and who != actor for who in detail.split("/")[1].split(",")):
                        last_slot.add(key)
                if active == key and (event == "end" or
                                      event == "wait" and spent == detail == "true" and key not in last_slot):
                    active = None
                if event == "damage" and key in applying:
                    loss, died = applying[key]
                    applying[key] = loss + int(detail), died or int(hp) <= 0
                if event == "wait":
                    entry, died = applying.pop(key, (0, False))
                if event == "wait" and spent == detail == "true":
                    counts["entryLoss"] += entry
                    counts["entryKilled"] += died
                    counts["entryDamaged"] += entry > 0
                    counts["accepted"] += 1
                    counts["lowAP"] += before_wait[key] < 4
                    counts["partialAP"] += key in opening_ap and before_wait[key] < opening_ap[key]
                    if key in suggestions:
                        counts[suggestions.pop(key)+"Observed"] += 1
                    pending[key] = int(ap), int(fat)
                elif event == "resume" and key in pending:
                    before, fatigue = pending.pop(key)
                    counts["resumed"] += 1
                    counts["apChange"] += before != int(ap)
                    counts["fatChange"] += fatigue != int(fat)
                    resumed.add(key)
                elif event == "damage" and key in pending and key not in last_slot:
                    counts["exposedLoss"] += int(detail)
                    counts["deadWaiting"] += int(hp) <= 0
                elif event == "skill":
                    skill, _, attack = detail.rsplit("/",2)
                    skills[skill] += 1
                    counts["attacks"] += attack == "true"
                    counts["afterSkills"] += key in resumed
                    counts["afterAttacks"] += key in resumed and attack == "true"
                    if key in resumed:
                        after_wait.add(key)
                if event == "skill":
                    drop(key,"OtherSkill")
                elif event == "end":
                    drop(key,"OtherEnd")
                elif event == "damage" and int(hp) <= 0:
                    drop(key,"Killed")
        for key in list(suggestions):
            drop(key, "Unobserved" if key[1] not in identified else "Unresolved")
        for group in ("base","override"):
            assert counts[group+"Wait"] == sum(counts[group+k] for k in
                ("Observed","OtherSkill","OtherEnd","Superseded","Killed","Unobserved","Unresolved"))
        if paid:
            counts["trackedAttacks"] = len(paid)
            counts["damagingAttacks"] = len(hits & paid)
            # Reaction hits can reuse a previous skill identifier. Keep late
            # matches for audit but do not count them as confirmed active hits.
            confirmed = active_hits & active_paid
            counts["activeDamagingAttacks"] = len(confirmed)
            counts["outsideOnly"] = len((hits & paid) - confirmed)
            counts["offTurnPaid"] = len(paid - active_paid)
        assert str(stats["mode"]) == mode and str(stats["seed"]) == seed and not stats["stall"]
        assert stats["actions"] == sum(skills.values())
        counts["skillResumes"] = len(after_wait)
        counts["participantsSeen"] = len(identified)
        counts["zeroHpOurs"] = len(zero_hp[True])
        counts["zeroHpTheirs"] = len(zero_hp[False])
        yield dict(file=log.stem, formation=form, stats=stats, wait=counts, skills=skills)


if __name__ == "__main__":
    for arg in sys.argv[1:]:
        for row in summarize(Path(arg)):
            print(json.dumps(row, sort_keys=True))
