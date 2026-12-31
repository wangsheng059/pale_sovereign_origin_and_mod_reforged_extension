"""Pair two offline replays of the very same native frames, retaining misses."""
import argparse
import collections
import csv
import hashlib
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2] / "dist" / "ai_v63"
KEYS = "id seed round actor class side live behavior target from to ap paid".split()
COMMON = "selected selectedTarget aim dest via selectedAp sameKind exact legal".split()
CAST = "any bound executable paidTarget normal enemy".split()
WALK = "reachable arrived walkGross walkAp distance".split()


def read_replay(file):
    with file.open(encoding="utf-8-sig") as stream:
        return [json.loads(row) for row in stream if row.strip()]


def scores(rows):
    result = {}
    for kind in ("skill", "move"):
        items = [r for r in rows if (r["live"] == "move") == (kind == "move")]
        total = len(items)
        data = {"n": total}
        keys = (CAST if kind == "skill" else ["reachable", "arrived"]) + ["sameKind", "exact"]
        for key in keys:
            data[key] = sum(r[key] for r in items)
        data["sameCostAndChoice"] = sum(r["exact"] and r["paid"] == r["selectedAp"] for r in items)
        data["unknown"] = sum(not r["selected"] for r in items)
        data["outsideListedSkills"] = sum(not r["legal"] for r in items)
        if kind == "move":
            data["samePathAP"] = sum(r["arrived"] and r["walkAp"] == r["paid"] for r in items)
            data["withinOne"] = sum(r["selected"] == "move" and 0 <= r["distance"] <= 1 for r in items)
        result[kind] = data
    return result


def pair(args):
    root = args.directory
    old, new = [read_replay(root / (f + ".jsonl")) for f in (args.before, args.after)]
    if len(old) != len(new) or not old:
        raise ValueError(("Unequal or empty frame lists", len(old), len(new)))
    if len(set(args.files)) != len(args.files) or set(args.holdout) - set(args.files):
        raise ValueError("Invalid source list")
    groups = collections.defaultdict(list)
    offset = 0
    report = {"before": args.before, "after": args.after, "files": {}, "groups": {}}
    table = []
    for stem in args.files:
        meta = json.loads((root / (stem + ".json")).read_text(encoding="utf-8-sig"))
        board = (root / (stem + ".board")).read_bytes()
        if meta["rc"] or meta["failures"] or hashlib.sha256(board).hexdigest() != meta["digest"]:
            raise ValueError(("Failed native suite or board digest changed", stem))
        frames = json.loads(board)["frames"]
        if len(frames) != meta["frames"]:
            raise ValueError(("Invalid native frame count", stem))
        label = "holdout" if stem in args.holdout else "development"
        report["files"][stem] = dict(set=label, frames=len(frames), battles=len(meta["pairs"]), digest=meta["digest"])
        for j, frame in enumerate(frames):
            native = frame["observed"]
            i = offset + j
            a, b = old[i], new[i]
            observed = (int(native["n"]), int(native["turn"]), int(native["r"]), native["cls"], native["skill"], int(native["before"]))
            if any(a[k] != b[k] for k in KEYS) or tuple(b[k] for k in ("id", "seed", "round", "class", "live", "ap")) != observed:
                raise ValueError(("Unpaired observations", stem, j))
            if int(frame["state"]["actors"][b["actor"]]["id"]) != int(native["actor"]):
                raise ValueError(("Actor index mismatch", stem, j))
            for group in ("all", label, stem):
                groups[group].append(i)
            rec = dict(source=stem, split=label, row=j, **{k: b[k] for k in KEYS})
            for name, row in (("before", a), ("after", b)):
                for k in COMMON + CAST + WALK:
                    rec[f"{name}_{k}"] = row[k] if k in COMMON or (k in WALK) == (b["live"] == "move") else ""
            table.append(rec)
        offset += len(frames)
    if offset != len(new):
        raise ValueError(("Unclaimed replay rows", len(new) - offset))
    for name, idx in groups.items():
        pct = report["groups"][name] = dict(before=scores([old[i] for i in idx]), after=scores([new[i] for i in idx]))
        for kind in ("skill", "move"):
            pairs = [i for i in idx if (new[i]["live"] == "move") == (kind == "move")]
            pct[kind + "Transitions"] = {
                k: dict(gain=sum(new[i][k] and not old[i][k] for i in pairs),
                        loss=sum(old[i][k] and not new[i][k] for i in pairs))
                for k in (["exact", "sameKind", "paidTarget"] if kind == "skill" else ["exact", "sameKind", "reachable"])
            }
    with (root / (args.label + ".csv")).open("w", encoding="utf-8-sig", newline="") as out:
        data = csv.DictWriter(out, fieldnames=list(table[0]))
        data.writeheader()
        data.writerows(table)
    (root / (args.label + ".json")).write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    for key in ("all", "development", "holdout"):
        if key in groups:
            print(key, len(groups[key]))
            for t in ("skill", "move"):
                a, b = (report["groups"][key][k][t] for k in ("before", "after"))
                print(t, b["n"], " ".join(f"{k}={a[k]}->{v}" for k, v in b.items() if k != "n"))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("before")
    parser.add_argument("after")
    parser.add_argument("label")
    parser.add_argument("files", nargs="+")
    parser.add_argument("--holdout", nargs="*", default=[])
    parser.add_argument("--directory", type=Path, default=ROOT)
    pair(parser.parse_args())
