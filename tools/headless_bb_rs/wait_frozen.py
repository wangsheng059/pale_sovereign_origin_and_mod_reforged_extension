"""Compare fixed-search menus and realized wait coverage on the same live public inputs."""
import argparse
from collections import Counter, defaultdict
import hashlib
import json
from pathlib import Path


def check_inputs(source, identity, inputs):
    """Bind the row join to the exact public requests, including warmup and random seeds."""
    if identity["repeat"] != 1 or not identity["cap"]:
        raise ValueError("Use a single pass in fixed-search mode")
    warm = identity["warmup"]
    lines = []
    for i, line in enumerate(inputs.open("rb")):
        b = json.loads(line)
        row = source[i]
        if (b["round"], b["rootId"], b["req_id"]) != (row["round"], row["root"], row["id"]):
            raise ValueError(f"Live request does not match table at row {i}")
        b["debug_4table"] = True
        lines.append((json.dumps(b, separators=(",", ":"), sort_keys=True) + "\n").encode())
    digest = hashlib.sha256()
    for i in warm:
        digest.update(lines[i])
    for line in lines:
        digest.update(line)
    if len(source) != len(lines) or digest.hexdigest() != identity["inputs"]:
        raise ValueError("Replay input or warmup does not match the original requests")


def describe(r):
    codes = [a["kind"] for a in r["rust_post_prune"]]
    base = (r.get("base_probe") or {}).get("kind")
    binding = r.get("shared_with_base")
    shared = binding["kind"] if binding else None
    t = r["wait_trace"]
    if binding and (t["shared_checks"] != [16, 16, 16] or base != shared):
        raise ValueError(f"Unverified shared candidate at actor {r['resolved_root_id']}")
    if not (len(codes) == len(t["same"]) == len(t["same_first"]) == len(r["cand_q"]) == len(r["cand_visits"])):
        raise ValueError("Candidate order or count mismatch")
    same = [i for i, n in enumerate(t["same"]) if n == 16]
    exact = [i for i in same if t["same_first"][i] == 16]
    probe = r.get("base_probe")
    for candidate in ([binding] if binding else []) + [r["rust_post_prune"][i] for i in same]:
        keys = ("action", "kind", "skill_id", "slot", "target_id", "uid")
        if not probe or any(probe[k] != candidate[k] for k in keys):
            raise ValueError("Action identity differs despite matching successor")
        if probe["dest"] != candidate["dest"] and not (
                base == 53 and probe["target_id"] >= 0 and candidate["dest"] == r["rust_post_prune"][0]["dest"]):
            raise ValueError("Unexpected destination mismatch")
    known = any(k not in (None, 0, 1, 57) for k in [base, shared, *codes])
    waiting = 1 in codes or base == 1 or shared == 1
    raw_pair = sorted(codes) == [0, 1]
    coverage = [0] * 5
    # The old trace vector ends at the last visited index. Trailing zeros
    # still represent legal candidates, unlike a root with no search at all.
    completed = t["completed"]
    if len(completed) > len(codes) or sum(c[0] for arm in completed for c in arm) != r["total_sims"]:
        raise ValueError("Inconsistent trajectory counters")
    if r["total_sims"]:
        for i, visits in enumerate(r["cand_visits"]):
            scored = i < len(completed) and any(stage[0] for stage in completed[i])
            if bool(visits) != scored:
                raise ValueError("Visit without a matching scored trajectory")
    for i, stages in enumerate(completed):
        if codes[i] == 1 or (codes[i] == 0 and t["first_wait"][i] == 16):
            for counts in stages:
                coverage = [a+b for a,b in zip(coverage, counts, strict=True)]
    return dict(aliases=same, both=exact, shared=shared, explicit=1 in codes, wait=waiting,
                base=base, rawPair=raw_pair, two=len(codes)==2, noImmediate=not known,
                unresolved=raw_pair and not known, baseUnknown=base in (None, 0),
                chosen=r["action_kind"], override=r["override_active"], visits=r["cand_visits"],
                sum=r["total_sims"], na=len(codes), coverage=coverage)


def tally(s, row, r, q):
    s["n"] += 1
    s["arms"] += q["na"]
    s["withShared"] += q["shared"] is not None
    s["sharedWait"] += q["shared"] == 1
    s["same16"] += bool(q["aliases"])
    s["same16wait"] += bool(q["aliases"]) and q["base"] == 1
    s["both16"] += bool(q["both"])
    s["both16wait"] += bool(q["both"]) and q["base"] == 1
    s["sims"] += q["sum"]
    if q["sum"]:
        s["searchArms"] += q["na"]
        s["zeroVisit"] += q["visits"].count(0)
        s["partialMenus"] += 0 in q["visits"]
        s["waitZeroVisit"] += sum(a["kind"] == 1 and n == 0 for a,n in
                                   zip(r["rust_post_prune"], q["visits"], strict=True))
    else:
        s["noSearch"] += 1
    s["outerWait"] += q["wait"] and not row["eligible"]
    s["missingWait"] += row["eligible"] and not q["wait"]
    s["legal"] += row["eligible"]
    s["pruned"] += row["eligible"] and not q["wait"] and any(c["kind"]==1 for c in r["rust_pre_prune"])
    s["baseWait"] += q["base"] == 1
    s["noImmediateWithOtherMenu"] += q["noImmediate"] and bool(row["actions"])
    s["noImmediateUnknown"] += q["noImmediate"] and q["baseUnknown"]
    s["waitChosen"] += q["chosen"] == "wait"
    for k in ("two", "rawPair", "unresolved", "noImmediate", "explicit", "wait"):
        s[k] += q[k]
    for k,n in zip(("traces", "resumed", "spent", "nextRound", "nextActor"), q["coverage"], strict=True):
        s[k] += n


def compare(source, inputs, before, after):
    if before["identity"] != after["identity"] or len(source) != len(before["cases"]) or len(source) != len(after["cases"]):
        raise ValueError("Different boards, models, search caps or record counts")
    check_inputs(source, before["identity"], inputs)
    totals = [Counter(), Counter()]
    modes = defaultdict(lambda: [Counter(), Counter()])
    changes, missing = Counter(), Counter()
    exceptions, excluded = [], []
    for i, row in enumerate(source):
        pair = [a["cases"][f"extra/{i}"]["first"] for a in (before,after)]
        if any(r["resolved_root_id"] != row["root"] for r in pair):
            raise ValueError(f"Actor mismatch at row {i}")
        if row.get("afterWindow"):
            excluded.append(i)
            continue
        desc = list(map(describe,pair))
        for j, (r,q) in enumerate(zip(pair,desc)):
            tally(totals[j], row, r, q)
            tally(modes[row["mode"]][j], row, r, q)
        x,y = desc
        if row["eligible"] and not y["wait"]:
            missing[row["missing"] or "new"] += 1
        if row["candidates"] != [c["kind"] for c in pair[0]["rust_post_prune"]]:
            changes["differentLegacyMenu"] += 1
        if x["wait"] != y["wait"]:
            changes["added" if y["wait"] else "omitted"] += 1
        if x["noImmediate"] != y["noImmediate"]:
            changes["gainedImmediate" if not y["noImmediate"] else "lostImmediate"] += 1
        if (row["missing"] == "pruned" or x["wait"] != y["wait"] or x["noImmediate"] != y["noImmediate"]
                or y["wait"] and not row["eligible"] or y["unresolved"]):
            exceptions.append(dict(row=i, name=row["name"], request=row["id"], root=row["root"],
                                   eligible=row["eligible"], why=row["missing"], before=x, after=y))
    return dict(rows=len(source), excluded=excluded, totals=totals, changed=changes, missing=missing,
                modes=modes, exceptions=exceptions, identity=before["identity"],
                binaries=[before["binary"], after["binary"]])


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ("tables", "inputs", "before", "after", "output"):
        parser.add_argument(name, type=Path)
    args = parser.parse_args()
    report = compare(json.loads(args.tables.read_bytes())["rows"], args.inputs,
                     json.loads(args.before.read_bytes()), json.loads(args.after.read_bytes()))
    args.output.write_text(json.dumps(report, indent=1), "utf8")
    print(report["totals"], report["changed"], report["missing"])
