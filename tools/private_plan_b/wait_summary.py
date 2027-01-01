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
        last = None
        for line in lines:
            words = line.removeprefix("[PrivatePB] ").split()
            if not words:
                continue
            if words[0] == "stat":
                k, v = words[1].split("=")
                stats[k] = int(v) if v.lstrip("-").isdigit() else v
            elif words[0] == "reply" and words[4] == "wait":
                _, req, actor, rnd, _, mat, override = words
                group = "base" if mat == "true" else "override"
                counts[group+"Wait"] += 1
                suggestions[rnd,actor] = group
            elif words[0] == "wt":
                _, rnd, actor, own, event, ap, fat, ini, hp, spent, detail = words
                key = rnd,actor
                if event in ("start","resume"):
                    if last and last[1] == actor and last[0]+1 == int(rnd) and last[2] and own == "true":
                        counts["backToBack"] += 1
                    last = int(rnd),actor,event == "resume"
                if own != "true":
                    continue
                if event == "wait" and spent == detail == "true":
                    counts["accepted"] += 1
                    counts["lowAP"] += int(ap) < 4
                    if key in suggestions:
                        counts[suggestions.pop(key)+"Observed"] += 1
                    pending[key] = int(ap), int(fat)
                elif event == "resume" and key in pending:
                    before, fatigue = pending.pop(key)
                    counts["resumed"] += 1
                    counts["apChange"] += before != int(ap)
                    counts["fatChange"] += fatigue != int(fat)
                    resumed.add(key)
                elif event == "damage" and key in pending:
                    counts["exposedLoss"] += int(detail)
                    counts["deadWaiting"] += int(hp) <= 0
                elif event == "skill":
                    skill, _, attack = detail.rsplit("/",2)
                    skills[skill] += 1
                    counts["attacks"] += attack == "true"
                    counts["afterSkills"] += key in resumed
                    counts["afterAttacks"] += key in resumed and attack == "true"
                if event in ("end","skill"):
                    suggestions.pop(key, None)
        assert str(stats["mode"]) == mode and str(stats["seed"]) == seed and not stats["stall"]
        assert stats["actions"] == sum(skills.values())
        yield dict(file=log.stem, formation=form, stats=stats, wait=counts, skills=skills)


if __name__ == "__main__":
    for arg in sys.argv[1:]:
        for row in summarize(Path(arg)):
            print(json.dumps(row, sort_keys=True))
