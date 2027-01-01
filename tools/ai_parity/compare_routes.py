"""Compare ai_routes traces per observation, keeping policy choice and executability separate."""
import argparse
from collections import Counter, defaultdict
import csv
import hashlib
import json
from pathlib import Path

from compare import read_replay

KEYS = "source row id actor class round side native live behavior target from to ap apCost fatCost".split()
FIELDS = ("walks", "choseWalk", "exact", "withinOne", "higherZoc", "reachable", "quotedAP",
          "followCases", "fromLiveTile", "canFollow", "choseFollow", "differentTileFollow",
          "sameTileFollow", "noHigherZocFollow", "validSecond")


def identity(r):
    return tuple(r[k] for k in KEYS) + (r.get("walk", {}).get("next"), len(r["mix"]))


def score(r, mixed):
    # Each live movement has weight one even if four enemy seeds were tried.
    w = r["walk"]
    trials = r["mix"] if mixed and r["native"] else [r["base"]]
    if not trials:
        raise ValueError(f"No decisions for {identity(r)}")
    result = Counter(walks=1, reachable=int(w["reached"]),
                     quotedAP=int(w["reached"] and w["ap"] == r["apCost"]),
                     followCases=int(w["next"] is not None), fromLiveTile=int(bool(w["follow"])))
    for a in trials:
        second = a["second"]
        if not a["valid"] or (second and not second["valid"]):
            raise ValueError(f"Invalid post-state for {identity(r)}")
        if (a["follow"] is None) != (w["next"] is None):
            raise ValueError(f"Missing follow-up receipt for {identity(r)}")
        moved = a["kind"] == "move"
        chosen = bool(second and second["match"])
        if chosen and (not moved or w["next"] is None):
            raise ValueError(f"Unexpected follow-up for {identity(r)}")
        result.update(choseWalk=int(moved), exact=int(a["match"]),
                      withinOne=int(moved and 0 <= a["dist"] <= 1),
                      higherZoc=int(moved and a["zoc"] > w["zone"]),
                      canFollow=int(bool(a["follow"])), choseFollow=int(chosen),
                      differentTileFollow=int(chosen and not a["match"]),
                      sameTileFollow=int(chosen and a["match"]),
                      noHigherZocFollow=int(chosen and 0 <= a["zoc"] <= w["zone"]),
                      validSecond=int(second is not None))
    return {k: result[k] if k in ("walks", "reachable", "quotedAP", "followCases", "fromLiveTile")
            else result[k] / len(trials) for k in FIELDS}


def compare(before, after, groups):
    if not before or len(before) != len(after):
        raise ValueError("Trace lengths differ or traces are empty")
    seen = set()
    totals = defaultdict(lambda: {"before": Counter(), "after": Counter()})
    changes = []
    for old, new in zip(before, after):
        key = (old["source"], old["row"])
        if key in seen or identity(old) != identity(new):
            raise ValueError(f"Mismatched or duplicate observation at {key}")
        seen.add(key)
        if old["live"] != "move":
            continue
        side = "enemy" if old["side"] else "ally" if old["native"] else "player"
        follow = old["walk"]["next"]
        group = groups.get(key[0], "ungrouped")
        buckets = ["all", side, f"set/{group}", f"set/{group}/{side}",
                   f"behavior/{side}/{old['behavior']}"]
        if follow is not None:
            buckets += [f"next/{follow}", f"next/{side}/{follow}",
                        f"next/{group}/{follow}", f"next/{group}/{side}/{follow}"]
        for mode in ("base", "mixed"):
            pre, post = [score(v, mode == "mixed") for v in (old, new)]
            for name in buckets:
                stat = totals[f"{mode}/{name}"]
                stat["before"].update(pre)
                stat["after"].update(post)
            changes.append(dict(mode=mode, group=group, source=key[0], row=key[1], side=side,
                                actor=old["id"], unit=old["class"], behavior=old["behavior"],
                                follow=follow, **{f"{k}_{suffix}": values[k]
                                                  for k in FIELDS for suffix, values
                                                  in (("before", pre), ("after", post))}))
    missing = groups.keys() - {k[0] for k in seen}
    if missing:
        raise ValueError(f"Missing sources: {sorted(missing)}")
    if not changes:
        raise ValueError("No movement examples")
    return dict(totals), changes


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for key in ("before", "after", "out"):
        parser.add_argument(key, type=Path)
    parser.add_argument("--groups", type=Path, help="Optional JSON map of board stem to sample group")
    args = parser.parse_args()
    names = json.loads(args.groups.read_bytes()) if args.groups else {}
    data = [args.before, args.after]
    totals, changes = compare(*(read_replay(f) for f in data), names)
    output = dict(traces=[hashlib.sha256(p.read_bytes()).hexdigest() for p in data],
                  groups=names, results=totals)
    args.out.with_suffix(".json").write_text(json.dumps(output, ensure_ascii=False, indent=2) + "\n",
                                             encoding="utf8")
    with args.out.with_suffix(".csv").open("w", encoding="utf-8-sig", newline="") as stream:
        writer = csv.DictWriter(stream, fieldnames=list(changes[0]))
        writer.writeheader()
        writer.writerows(changes)
    print(json.dumps(totals["mixed/all"]))


if __name__ == "__main__":
    main()
