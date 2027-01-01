"""Link returned waits to the next live action, receipts and second-phase windows."""
import argparse
from collections import Counter, defaultdict
import json
from pathlib import Path
import re

from wait_summary import summarize
from wait_windows import extract


def next_events(trial):
    # Follow the first observable outcome for the same actor and round.
    # A later reply replaces the previous suggestion, even when both say Wait.
    pending, results, seen = {}, {}, set()
    for line in trial.splitlines()[1:]:
        words = line.removeprefix("[PrivatePB] ").split()
        if not words:
            continue
        if words[0] == "stat":
            break
        if words[0] == "reply":
            _, rid, actor, rnd, kind, _, _ = words
            key = rnd, actor
            if key in pending:
                results[pending.pop(key)] = ("Superseded", int(rid))
            if kind == "wait":
                pending[key] = int(rid)
        elif words[0] == "wt":
            _, rnd, actor, own, event, ap, _, _, hp, spent, detail = words
            if own != "true":
                continue
            seen.add(actor)
            key = rnd, actor
            if key not in pending:
                continue
            if event == "wait" and spent == detail == "true":
                results[pending.pop(key)] = ("Observed", int(ap))
            elif event == "skill":
                results[pending.pop(key)] = ("OtherSkill", detail.split("/")[0])
            elif event == "end":
                results[pending.pop(key)] = ("OtherEnd", int(ap))
            elif event == "damage" and int(hp) <= 0:
                results[pending.pop(key)] = ("Killed", int(hp))
    for (_, actor), rid in pending.items():
        results[rid] = ("Unresolved" if actor in seen else "Unobserved", None)
    return results


def linked(folder, stem, rows):
    path = folder / (stem + ".log")
    traces = path.read_text("utf8").split("[PrivatePB] trial ")[1:]
    trials = defaultdict(list)
    for row in rows:
        trials[row["trial"]].append(row)
    for index, (trial, summary, detail) in enumerate(zip(traces, summarize(path), extract(path), strict=True)):
        actual = next_events(trial)
        windows = {(w["wait"]["round"], w["wait"]["actor"]): w for w in detail["windows"]}
        registered = {int(actor) for actor in re.findall(r"\[PrivatePB\] wt \d+ (\d+) true ", trial)}
        pets = {int(rid) for rid in re.findall(r"\[PrivatePB\] pet=\d+ request=(\d+)", trial)}
        receipted = set()
        observed = Counter()
        for r in trials[index]:
            first = r["chosen"] == "wait" and r["received"] and r["mode"] in (1, 2)
            follow = r["followWait"] and r["chosen"] != "wait" and r["mode"] in (1, 2)
            if not (first or follow):
                continue
            name = ("base" if r["materialized"] else "explicit") if first else "follow"
            receipts = r["statuses"] if first else r["followReceipts"]
            done = any(status == "executed" for status, _ in receipts)
            event, what = actual[r["id"]] if first else ("Follow", None)
            if first:
                observed[("base" if r["materialized"] else "override") + event] += 1
            # A continuation has no independent reply. Require a receipt before
            # associating it with the actor's one accepted wait in this round.
            key = r["round"], r["root"]
            # In older clients a competing behavior could spend AP before the
            # same order executed. Separate the first observed event from the
            # eventual accepted wait. Summoned pets may have no event stream.
            window = windows.get(key) if event == "Observed" or done else None
            if event == "Observed":
                assert window and window["wait"]["ap"] == what
            if done:
                assert key not in receipted, (stem, index, key, "duplicate execution")
                receipted.add(key)
            yield dict(file=stem, trial=index, seed=detail["seed"], round=r["round"],
                       actor=r["root"], mode=r["mode"], request=r["id"], type=name,
                       registered=r["root"] in registered, pet=r["id"] in pets, rootAP=r["ap"],
                       override=r["override"], receipts=receipts, executed=done,
                       observed=event, detail=what, window=window)
        for prefix in ("base", "override"):
            for status in ("Observed", "OtherSkill", "OtherEnd", "Superseded", "Killed", "Unresolved", "Unobserved"):
                key = prefix + status
                assert observed[key] == summary["wait"].get(key, 0), (stem, index, key)


def audit(folder, table, selected):
    groups, counts = defaultdict(list), defaultdict(Counter)
    for r in table["rows"]:
        if not selected or r["name"] in selected:
            groups[r["name"]].append(r)
    if selected:
        assert set(groups) == set(selected)
    linked_rows = []
    for name, rows in groups.items():
        for item in linked(folder, name, rows):
            linked_rows.append(item)
            label = f"{item['mode']}/{item['type']}/{int(item['override'])}"
            c = counts[label]
            c["total"] += 1
            c["executed"] += item["executed"]
            c["pets"] += item["pet"]
            c["unregistered"] += not item["registered"]
            c["withoutReceipt"] += not item["receipts"]
            c[item["observed"]] += 1
            for status, reason in item["receipts"]:
                c["receipt_" + status] += 1
                if reason:
                    c["reason_" + reason] += 1
            w = item["window"]
            if w:
                c["window"] += 1
                c["resumed"] += w["resumed"] is not None
                c["attacked"] += bool(w["attacks"])
                c["immediate"] += bool(w["immediate"])
                c["immediateAttack"] += bool(w["immediate"] and w["immediate"]["attacks"])
                c["loss"] += w["loss"]
                c["entryLoss"] += w["entryLoss"]
                c["entryKilled"] += w["entryKilled"]
                c["killed"] += w["killed"]
                c["strictPair"] += bool(w["gap"] == 0 and w["attacks"] and w["nextAttacks"])
                c["observedWithoutExecution"] += not item["executed"]
                if item["executed"] and item["type"] != "follow":
                    c["executedAfterOtherSkill"] += item["observed"] == "OtherSkill"
                    c["executedWithDifferentAP"] += item["rootAP"] != w["request"]["ap"]
            elif item["executed"]:
                c["executionWithoutObservation"] += 1
                c["unregisteredExecution"] += not item["registered"]
    return dict(counts=counts, rows=linked_rows)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("folder", type=Path)
    parser.add_argument("table", type=Path, help="wait_tables.py report")
    parser.add_argument("output", type=Path)
    parser.add_argument("names", nargs="*")
    args = parser.parse_args()
    report = audit(args.folder, json.loads(args.table.read_bytes()), args.names)
    args.output.write_text(json.dumps(report, ensure_ascii=False, indent=2), "utf8")
    print(len(report["rows"]), "returned waits and proposed continuations")
    for label, c in sorted(report["counts"].items()):
        print(label, c["total"], c["executed"], c["window"], c["resumed"])
