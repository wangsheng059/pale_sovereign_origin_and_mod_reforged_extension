"""Join native roster, mounted-host, saddle and trait samples to offline replays."""
import argparse
from collections import Counter
import csv
import json
from pathlib import Path


def reconcile(kind, receipt, replay):
    native = json.loads(receipt.read_text(encoding="utf8"))
    if native["rc"] or native["failures"]:
        raise ValueError(f"Failed capture {receipt}")
    index = {int(x["record"]): x for x in native["pairs"] if "record" in x}
    records = [json.loads(x) for x in replay.read_text(encoding="utf-8-sig").splitlines()]
    if len(records) != len(index):
        raise ValueError(f"Mismatch in record count {receipt}")
    for i, row in enumerate(records):
        ref = index[i]
        if ref["scenario"] != row["path"] or int(ref["variant"]) != row["variant"]:
            raise ValueError(f"Out-of-order sample {i}")
        drift = row["sheet_drift"].copy()
        notes = []
        if kind == "tack":
            mount = row["mount_quote"]
            for k in ("mass", "dur", "sad", "size", "maxFat", "rec", "range", "air"):
                if mount[k] != int(ref[k]):
                    drift[k] = [int(ref[k]), mount[k]]
            cost = mount["cost"]
            if (cost is None) != (ref["canCharge"] == "0"):
                drift["charge"] = [ref["canCharge"], cost]
            if cost:
                for k, v in (("chargeAP", 0), ("chargeFat", 2)):
                    if int(ref[k]) != cost[v]:
                        drift[k] = [int(ref[k]), cost[v]]
        if row["key"] == "mod_cultist_priest" and row["max_ap"] == 0:
            fat = drift.get("fatMax")
            if fat and fat[0] < 0 and fat[1] == 0:
                notes.append("无行动点物件，负疲劳上限按 0 处理")
        if row["key"] == "pale_crusader_boss_cardinal" and kind == "roster" and "brav" in drift:
            notes.append("装备阶段未执行权杖光环，另核对战斗开始后属性")
        if ref.get("foot") == "1":
            notes.append("实机未批准上马，按步战读入")
        if not row["base"]:
            notes.append("未提取到可命名的基础动作，不能据此判断空转")
        if row["invalid"] or row["inactive"]:
            raise ValueError(f"Invalid or failed targeted action in {row['path']}")
        yield {
            "组别": kind, "脚本或样本": row["path"], "变体": row["variant"],
            "单位键": row["key"], "坐骑": row["mount"] or "", "腾空": int(row["air"]),
            "生命上限": row["max_hp"], "行动点上限": row["max_ap"], "身甲上限": row["body"],
            "头甲上限": row["head"], "决心": int(row["brav"]),
            "快照技能数": len(row["skills"]), "命名槽数": len(row["known"]),
            "执行分支数": row["attempts"], "出现活动的命名技能": ",".join(row["activity"]),
            "快照技能": ",".join(row["skills"]), "字段差异_实机与Rust": json.dumps(drift, ensure_ascii=False),
            "说明": "。".join(notes),
        }


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--source", nargs=3, action="append", required=True, metavar=("KIND", "LIVE_JSON", "REPLAY_JSONL"))
    p.add_argument("--output", required=True, type=Path)
    args = p.parse_args()
    rows = []
    for key, src, result in args.source:
        rows.extend(reconcile(key, Path(src), Path(result)))
    if not rows:
        raise ValueError("No audit rows")
    with args.output.open("w", newline="", encoding="utf-8-sig") as f:
        writer = csv.DictWriter(f, fieldnames=list(rows[0].keys()))
        writer.writeheader()
        writer.writerows(rows)
    print(Counter(x["组别"] for x in rows), sum(x["执行分支数"] for x in rows))
    for row in rows:
        if row["字段差异_实机与Rust"] != "{}":
            print(row["组别"], row["脚本或样本"], row["字段差异_实机与Rust"])


if __name__ == "__main__":
    main()
