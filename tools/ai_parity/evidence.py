"""Reconcile the catalog, controlled roster and paired live traces by explicit identifiers.

An ID may name several scripts. Count decisions once per ID and never assign them
to a particular derived class. The unit inventory joins on the full script path.
"""
import argparse
import collections
import csv
import json
from pathlib import Path

DEFAULT = Path(__file__).resolve().parents[2] / "dist" / "ai_v63"


def load(path):
    with path.open(encoding="utf-8-sig", newline="") as f:
        return list(csv.DictReader(f))


def save(path, rows):
    with path.open("w", encoding="utf-8-sig", newline="") as f:
        table = csv.DictWriter(f, fieldnames=list(rows[0]))
        table.writeheader()
        table.writerows(rows)


def unique(rows, key):
    result = {x[key]: x for x in rows}
    if not all(result) or len(result) != len(rows):
        raise ValueError("Missing or duplicate " + key)
    return result


def collect(args):
    source = args.current
    out = args.out
    out.mkdir(parents=True, exist_ok=True)
    before = unique(load(args.before / "全对象清单.csv"), "路径")
    now = unique(load(source / "全对象清单.csv"), "路径")
    if set(now) != set(before):
        raise ValueError("Catalog changed, reconcile script paths before comparing")
    by_id = collections.defaultdict(list)
    for row in now.values():
        if row["类别"] == "主动技能":
            by_id[row["编号或脚本名"]].append(row["路径"])
    evidence = collections.defaultdict(collections.Counter)
    samples = collections.Counter()
    unique_actions = set()
    unavailable = {}
    for path in args.traces:
        data = load(path)
        meta = json.loads(path.with_suffix(".json").read_text(encoding="utf-8"))
        groups = meta["groups"]["all"]["after"]
        if len(data) != groups["skill"]["n"] + groups["move"]["n"]:
            raise ValueError("Truncated records in " + str(path))
        for t in data:
            key = (t["source"], t["row"])
            if key in unique_actions:
                raise ValueError("Repeated frame " + str(key))
            unique_actions.add(key)
            side = {"0": "我方", "1": "敌方"}[t["side"]]
            if t["live"] == "move":
                samples[side + "移动"] += 1
                continue
            samples[side + "技能"] += 1
            if t["after_paidTarget"] == "False":
                unavailable[key] = t["live"]
            hits = evidence[t["live"]]
            hits[side + "实机使用"] += 1
            for phase, label in [("before", "原"), ("after", "现")]:
                for k, term in [("paidTarget", "可执行"), ("exact", "自主一致")]:
                    value = t[f"{phase}_{k}"]
                    if value not in ("True", "False"):
                        raise ValueError("Missing boolean in trace")
                    hits[side + label + term] += int(value == "True")
    # A legal command may be deliberately withheld by the tactical policy.
    # Count a forced execution separately from candidate and autonomous matches.
    checked = set()
    for line in args.legal.read_text(encoding="utf-8-sig").splitlines():
        result = json.loads(line)
        key = (Path(result["source"]).stem, str(result["row"]))
        if key not in unavailable:
            continue
        if key in checked or result["skill"] != unavailable[key]:
            raise ValueError("Unpaired direct order " + str(key))
        checked.add(key)
        counts = evidence[result["skill"]]
        counts["补充指令数"] += 1
        if result["executed"]:
            counts["补充指令可执行"] += 1
            if result["riposteVeto"]:
                counts["规避还击"] += 1
            if result["stancePotential"] is False:
                counts["姿态收益不足"] += 1
        elif result["nativeCorpse"] and not result["nativeCorpse"]["known"]:
            counts["缺原生尸体标志"] += 1
    roster = collections.defaultdict(set)
    branches = collections.Counter()
    named = collections.Counter()
    active = collections.Counter()
    for r in load(args.roster):
        script = r["脚本或样本"]
        if r["组别"] == "tack":
            script = "/".join(script.split("/")[:2])
        if script not in now:
            raise ValueError("Unknown roster key " + script)
        identity = (r["组别"], r["脚本或样本"], r["变体"])
        if identity in roster[script]:
            raise ValueError("Duplicate roster row " + str(identity))
        roster[script].add(identity)
        branches[script] += int(r["执行分支数"])
        if r["组别"] == "roster":
            for key in set(r["快照技能"].split(",")) - {"", "-"}:
                named[key] += 1
            for key in set(r["出现活动的命名技能"].split(",")) - {"", "-"}:
                active[key] += 1

    def counters(key):
        values = {"同编号脚本数": len(by_id.get(key, [])), "实机阵容携带变体": named[key],
                  "固定距离有命名分支的变体": active[key]}
        for side in ("我方", "敌方"):
            for field in ("实机使用", "原可执行", "现可执行", "原自主一致", "现自主一致"):
                values[side + field] = evidence.get(key, {}).get(side + field, 0)
        for field in ("补充指令数", "补充指令可执行", "规避还击", "姿态收益不足", "缺原生尸体标志"):
            values[field] = evidence.get(key, {}).get(field, 0)
        return values

    details = []
    for script, current in now.items():
        old = before[script]
        if (old["类别"], old["编号或脚本名"]) != (current["类别"], current["编号或脚本名"]):
            raise ValueError("Changed identity " + script)
        entry = dict(current)
        entry["原Plan B线索"] = old["Plan B"]
        entry["原受控候选动作码"] = old["受控候选动作码"]
        entry["原受控发生行动点扣除"] = old["受控发生行动点扣除"]
        entry["该脚本受控样本数"] = len(roster[script])
        entry["该脚本受控执行分支"] = branches[script]
        if current["类别"] == "主动技能":
            entry.update(counters(current["编号或脚本名"]))
        else:
            entry.update({k: "" for k in counters("")})
        details.append(entry)
    save(out / "全对象同步复核.csv", details)
    skill_rows = []
    for key in sorted(set(by_id) | set(evidence) | set(named)):
        stats = counters(key)
        used = stats["我方实机使用"] + stats["敌方实机使用"]
        paid = stats["我方现可执行"] + stats["敌方现可执行"]
        exact = stats["我方现自主一致"] + stats["敌方现自主一致"]
        if not 0 <= paid <= used or not 0 <= exact <= used:
            raise ValueError("Inconsistent observation count")
        direct = stats["补充指令可执行"]
        if paid + direct > used:
            raise ValueError("Direct order counted twice")
        tier = ("策略过滤，指令可执行" if paid < used and paid + direct == used
                else "原目标未全部执行" if paid < used else "自主选招有差异" if exact != used
                else "本样本一致" if used else "仅有受控分支" if active[key]
                else "只有携带证据" if named[key] else "未在阵容或行动样本中观察到")
        skill_rows.append({"编号":key, "核对结果":tier, "候选缺失或未执行次数":used-paid,
                           "补充后仍未执行":used-paid-direct,
                           "自主差异次数":used-exact, **stats, "脚本":" | ".join(by_id.get(key, []))})
    skill_rows.sort(key=lambda x: (-x["补充后仍未执行"], -x["候选缺失或未执行次数"], -x["自主差异次数"],
                                  -x["实机阵容携带变体"], x["编号"]))
    save(out / "主动技能实机与推演.csv", skill_rows)
    with Path(__file__).with_name("verification.tsv").open(encoding="utf-8-sig", newline="") as f:
        status = unique(list(csv.DictReader(f, delimiter="\t")), "战斗问题")
    with Path(__file__).with_name("mechanisms.tsv").open(encoding="utf-8-sig", newline="") as f:
        issues = list(csv.DictReader(f, delimiter="\t"))
    if set(unique(issues, "战斗问题")) != set(status):
        raise ValueError("Unreconciled mechanism priorities")
    closed = [{**x, **status[x["战斗问题"]]} for x in issues]
    for row in closed:
        for side in ("Plan A", "Plan B"):
            row["原" + side + "现况与风险"] = row.pop(side + " 现况与风险")
    closed.sort(key=lambda row: (row["剩余优先级"], {"低":0, "中":1, "高":2}[row["剩余难度"]],
                                 row["优先级"], row["批次"]))
    save(out / "机制核对与后续建议.csv", closed)
    totals = {"对象":len(details), "机制":len(issues), "观察到的主动技能编号":len(evidence),
              "按编号汇总":dict(collections.Counter(t["核对结果"] for t in skill_rows)),
              "实机行动":dict(samples), "单位与配装分支":sum(branches.values()),
              "原目标未入选或未执行":len(unavailable), "单独核对":len(checked),
              "补充后仍未执行":sum(t["补充后仍未执行"] for t in skill_rows)}
    (out / "复核索引.json").write_text(json.dumps(totals,indent=2,ensure_ascii=False)+"\n",encoding="utf-8")
    print(json.dumps(totals,ensure_ascii=False))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--before", type=Path, default=DEFAULT / "baseline")
    parser.add_argument("--current", type=Path, required=True)
    parser.add_argument("--roster", type=Path, required=True)
    parser.add_argument("--traces", type=Path, nargs="+", required=True)
    parser.add_argument("--legal", type=Path, required=True)
    parser.add_argument("--out", type=Path, required=True)
    collect(parser.parse_args())
