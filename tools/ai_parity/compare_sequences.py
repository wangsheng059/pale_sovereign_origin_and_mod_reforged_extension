"""Pair two-step execution against every eligible pair, including failures."""
import argparse
from collections import Counter, defaultdict
import csv
import hashlib
import json
from pathlib import Path

from compare import ROOT, read_replay

KEYS = "source seed id round class actor first second liveFirst liveSecond".split()
RESULT = "begin finish afterFirst afterSecond firstPaid bothAP bothPaid consistent freeSwitch legacySidearm".split()


def eligible(a, b):
    return (all(a[k] == b[k] for k in ("actor", "turn", "r", "cls"))
            and int(a["n"]) + 1 == int(b["n"]) and int(a["after"]) > 0
            and a["after"] == b["before"] and a["afterFat"] == b["beforeFat"])


def payments(o):
    return [int(o["after"]), int(o["afterFat"])]


def expected(name, raw):
    frames = raw["frames"]
    for f, g in zip(frames, frames[1:]):
        a, b = f["observed"], g["observed"]
        if eligible(a, b):
            idx = next(i for i, u in enumerate(f["state"]["actors"]) if int(u["id"]) == int(a["actor"]))
            yield dict(source=name, seed=int(a["turn"]), id=int(a["n"]), round=int(a["r"]),
                       actor=idx, first=a["skill"], second=b["skill"], liveFirst=payments(a),
                       liveSecond=payments(b), **{"class": a["cls"]})


def stats(rows):
    return dict(n=len(rows), both=sum(r["finish"] == "ok" for r in rows),
                **{key: sum(r[key] for r in rows) for key in RESULT[4:]},
                firstResult=Counter(r["begin"] for r in rows),
                secondResult=Counter(r["finish"] for r in rows))


def pair(args):
    folder = args.directory
    before, after = [read_replay(folder / (name + ".jsonl")) for name in (args.before, args.after)]
    if not before or len(before) != len(after):
        raise ValueError("No comparable sequence data")
    if len(set(args.files)) != len(args.files) or set(args.holdout) - set(args.files):
        raise ValueError("Unexpected file lists")
    groups = defaultdict(list)
    totals = dict(before=args.before, after=args.after, files={}, groups={})
    rows = []
    for stem in args.files:
        log = json.loads((folder / (stem + ".json")).read_text(encoding="utf-8-sig"))
        content = (folder / (stem + ".board")).read_bytes()
        raw = json.loads(content)
        if (log["rc"] or log["failures"] or len(raw["frames"]) != log["frames"]
                or hashlib.sha256(content).hexdigest() != log["digest"]):
            raise ValueError("Native samples not verified: " + stem)
        label = "holdout" if stem in args.holdout else "development"
        start = len(rows)
        for actual in expected(stem, raw):
            i = len(rows)
            if i >= len(before) or any(before[i][k] != actual[k] or after[i][k] != actual[k] for k in KEYS):
                raise ValueError(("Sequence mismatch", actual))
            for group in ("all", label, stem):
                groups[group].append(i)
            record = dict(split=label, **actual)
            for name, entry in (("before", before[i]), ("after", after[i])):
                record.update({name + "_" + k: entry[k] for k in RESULT})
            rows.append(record)
        totals["files"][stem] = dict(digest=log["digest"], set=label, n=len(rows)-start)
    if len(rows) != len(before):
        raise ValueError("Extra sequence rows in replay")
    for name, indices in groups.items():
        entry = totals["groups"][name] = dict(before=stats([before[i] for i in indices]),
                                              after=stats([after[i] for i in indices]))
        for key in ("bothAP", "bothPaid"):
            entry[key] = dict(gain=sum(not before[i][key] and after[i][key] for i in indices),
                              loss=sum(before[i][key] and not after[i][key] for i in indices))
        if name in ("all", "development", "holdout"):
            print(name, len(indices), *(f"{k}={entry['before'][k]}->{entry['after'][k]}"
                  for k in ("both", "bothAP", "bothPaid", "consistent", "freeSwitch", "legacySidearm")))
    with (folder / (args.label + ".csv")).open("w", encoding="utf-8-sig", newline="") as f:
        writer = csv.DictWriter(f, fieldnames=list(rows[0]))
        writer.writeheader()
        writer.writerows(rows)
    (folder / (args.label + ".json")).write_text(json.dumps(totals, ensure_ascii=False, indent=2) + "\n",
                                                encoding="utf-8")
    if any(not r["consistent"] for r in after):
        raise ValueError("Negative resources or invalid tile occupancy during replay")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("before")
    parser.add_argument("after")
    parser.add_argument("label")
    parser.add_argument("files", nargs="+")
    parser.add_argument("--holdout", nargs="*", default=[])
    parser.add_argument("--directory", type=Path, default=ROOT)
    pair(parser.parse_args())
