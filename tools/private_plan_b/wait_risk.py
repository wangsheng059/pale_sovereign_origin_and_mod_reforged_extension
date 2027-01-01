"""Export damaged wait windows with exact public requests for separate offline replay."""
import argparse
from collections import Counter, defaultdict
import json
from pathlib import Path

from wait_delivery import linked
from wait_windows import extract


def risk_records(folder, name, rows):
    by_state = defaultdict(list)
    for r in rows:
        if not r["afterWindow"]:
            by_state[r["trial"], r["round"], r["root"], r["ap"]].append(r)
    executions = {}
    for item in linked(folder, name, rows):
        if not item["executed"] or not item["window"]:
            continue
        key = item["trial"], item["round"], item["actor"]
        assert key not in executions
        executions[key] = item
    for trial in extract(folder / (name + ".log")):
        for w in trial["windows"]:
            if not (w["loss"] or w["entryLoss"] or w["killed"] or w["entryKilled"]):
                continue
            u = w["request"]
            key = trial["trial"], u["round"], u["actor"]
            execution = executions.get(key)
            possible = by_state[(*key, u["ap"])]
            result = dict(f=name, seed=trial["seed"], mode=trial["mode"], trial=trial["trial"],
                          round=u["round"], actor=u["actor"], hp=u["hp"], ap=u["ap"],
                          source=(w["source"] or {}).get("path", "unknown").split()[0],
                          reason=w["localConsidered"], mounted=w.get("mountedReason"),
                          events=w["damageEvents"], entry=w["entryLoss"], loss=w["loss"],
                          dead=w["killed"], entryDeath=w["entryKilled"], after=w["skills"],
                          matches=len(possible), engineWaitExecution=bool(execution))
            if execution:
                result["execution"] = execution["request"]
                result["kind"] = execution["type"]
                possible = [r for r in possible if r["id"] == execution["request"]]
            # A related decision is not necessarily the cause of a wait. Do
            # not infer a matching state for a follow-up or a stale order.
            if len(possible) == 1 and result.get("kind") != "follow":
                r = possible[0]
                result.update(req=r["id"], chosen=r["chosen"], override=r["override"],
                              status=r["statuses"], received=r["received"])
            yield result


def public_boards(folder, name):
    # The installed generation logged the public board and its seed separately.
    # Reconstruct only the verified standard launch settings for those fixtures.
    with (folder / (name + ".audit.jsonl")).open("rb") as audits, \
            (folder / (name + ".boards.jsonl")).open("rb") as observations:
        requests = (r for r in map(json.loads, audits) if r["type"] == "decision" and r["actor_id"] > 100)
        boards = (r for r in map(json.loads, observations) if r["root_id"] > 100 and not r["mode_macro"])
        for x, snap in zip(requests, boards, strict=True):
            assert (x["actor_id"], x["round"], x["root_ap"], x["chosen"]["kind"]) == (
                snap["root_id"], snap["round"], snap["root_ap"], snap["action_kind_id"])
            if "request" in x:
                board = x["request"]
                assert board["req_id"] == x["req_id"] and board["crn_seed"] == snap["crn_seed"]
                yield x["req_id"], board, "request"
            else:
                board = dict(snap["live"], req_id=x["req_id"], crn_seed=snap["crn_seed"])
                for key, value in (("budget_ms", 500), ("n_beliefs", 16), ("puct_max_depth", 8)):
                    board.setdefault(key, value)
                yield x["req_id"], board, "legacy-board"


def select(folder, report):
    rows = defaultdict(list)
    for item in report["rows"]:
        rows[item["name"]].append(item)
    detail, inputs = [], []
    for name, group in sorted(rows.items()):
        if Path(name).name != name:
            raise ValueError("Expected a local trial stem")
        results = list(risk_records(folder, name, group))
        wanted = {r["req"]: r for r in results if "req" in r}
        assert len(wanted) == sum("req" in r for r in results)
        for idx, b, origin in public_boards(folder, name):
            if idx not in wanted:
                continue
            # Never add observations made during or after the wait to this board.
            v = wanted.pop(idx)
            v["inputOrigin"] = origin
            a = next(u for u in b["actors"] if u["id"] == b["rootId"])
            assert (v["actor"], v["round"], v["ap"]) == (a["id"], b["round"], a["ap"])
            active = [u for u in b["actors"] if u["side"] and u["id"] in b["tq"]]
            casters = [u["id"] for u in active
                       if any(k[0] == "actives.orc_shaman_totem_gaze" for k in u.get("skSlots", []))]
            v.update(case="extra/" + str(len(inputs)), visibleGaze=casters, opponents=len(active),
                     initialArm=a.get("bArm", 0), publicQueue=len(b["tq"]))
            inputs.append(b)
        assert not wanted
        detail.extend(results)
    return detail, inputs


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("folder", type=Path)
    parser.add_argument("tables", type=Path, help="wait_tables.py output")
    parser.add_argument("stem", type=Path, help="New output stem for .json and .jsonl")
    args = parser.parse_args()
    meta, inputs = select(args.folder, json.loads(args.tables.read_bytes()))
    out = Path(str(args.stem) + ".json")
    boards = Path(str(args.stem) + ".jsonl")
    if out.exists() or boards.exists():
        parser.error("Choose a new output stem")
    out.write_text(json.dumps(meta, indent=1, ensure_ascii=False), "utf8")
    with boards.open("x", encoding="utf8", newline="\n") as handle:
        for board in inputs:
            handle.write(json.dumps(board, sort_keys=True, separators=(",", ":")) + "\n")
    print(len(meta), "damaged waits,", len(inputs), "public positions,", Counter(r.get("kind", "local") for r in meta))
