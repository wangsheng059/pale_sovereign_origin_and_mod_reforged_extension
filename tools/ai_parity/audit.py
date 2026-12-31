"""Join installed script paths, controlled runtime IDs, native agent traces and Rust dispatch keys.

Run with an isolated catalog/roster from live.py. All direct references are evidence
locations, not assertions that an action is simulated exactly. No file in data/ is written.
"""
from __future__ import annotations

import argparse
import collections
import csv
import hashlib
import json
from pathlib import Path
import re
import subprocess
from zipfile import ZipFile

from live import ROOT, HERE, OUT, index_scripts

RS = ROOT / "tools/headless_bb_rs/src"
MH = ROOT.parent / "claude_project"
SEP = " | "
CATEGORIES = {
    "actives": "主动技能", "effects": "战斗效果", "perks": "特技", "traits": "特质",
    "racial": "种族能力", "ph_champs": "冠军效果", "backgrounds": "背景",
    "terrain": "地形", "injury_permanent": "永久伤势", "injury": "伤势",
    "effects_world": "世界效果", "special": "特殊效果", "bgp_quirks": "怪癖",
}
FOCUS = re.compile(
    r"mammoth|rock_unhold|bog_unhold|orc_(?:scar|flayer|shaman|bone|reaver|ironscar|crimson|bloodfang|skullsplitter|mirefang)"
    r"|conqueror|barbarian_(?:khan|tundra|firstborn|wolf)|wildman_skald|(?:^|[./_])fh_|pale_soul_chain"
    r"|pale_soul_bind|pale_enchain|elemental|fh_frontier|blackstone|soul_bond")
LAYER = re.compile(r"mount|horse|rider|gryphon|wyvern|eagle|pegasus|vulture|beast_charge|flight|fly_over|airborne|wing_buffet")
TOKENS = re.compile(r"[A-Za-z_][A-Za-z0-9_]*(?:\.[A-Za-z0-9_]+)*")
VISIBLE = re.compile(r"scripts/(?:skills/|items/|entity/tactical/|companions/|ai/(?:tactical/|pale_|ai_))")
PLAN_A = re.compile(r"^mod_bg_unique_perks/autopilot|^autopilot/|^pale_sovereign/(?:mounts_ai|flight_ai|guardian_tactics|autopilot)|^scripts/ai/pale_pet")
NPC = re.compile(r"(?:/ai/|^pale_sovereign/(?:frontier_skills|frontier_tactics|champion_ai|mounts_ai|flight_ai))")


def dump(path, rows):
    rows = list(rows)
    if not rows:
        raise ValueError("Empty audit set: " + str(path))
    with path.open("w", encoding="utf-8-sig", newline="") as f:
        writer = csv.DictWriter(f, fieldnames=list(rows[0]))
        writer.writeheader()
        writer.writerows(rows)


def read(p):
    return json.loads(p.read_text(encoding="utf-8-sig"))


def sha(p):
    with p.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def lookup_names():
    names = {}
    for line in (MH / "术语表.md").read_text(encoding="utf-8-sig").splitlines():
        if not line.startswith("|"):
            continue
        cells = [v.strip() for v in line.strip("|").split("|")]
        for i in range(0, len(cells)-1, 2):
            a, b = cells[i:i+2]
            if "‘" in a or "/" in a or "/" in b:
                continue
            key, label = (a,b) if a.startswith(chr(96)) else (b,a)
            if re.fullmatch(chr(96)+r"[\w.]+("+chr(96)+r")", key) and re.fullmatch(r"[\u3400-\u9fff ·（）0-9一二三四五六七八九]{1,24}", label):
                names.setdefault(key.strip(chr(96)), label)
    return names


def classify(path):
    seg = path.split("/")
    if seg[0] == "mount":
        return "坐骑"
    if seg[0] == "mount_trait":
        return "坐骑个体特性"
    if seg[0] == "saddle":
        return "鞍甲"
    if seg[1] == "items":
        return "物品与装备"
    if seg[1] == "skills":
        return CATEGORIES.get(seg[2], "其他技能")
    if seg[1] == "ai" or seg[1:3] == ["companions","behaviors"]:
        return "行为与代理"
    if seg[1] == "companions":
        if path.endswith("_agent"):
            return "行为与代理"
        return "宠物单位" if seg[2] == "types" else "宠物机制"
    if seg[3] in ("objects","objective"):
        return "战术物件"
    return "战术实体"


def locations(txt, name, lookup, keep):
    # One location per token and file. Ignore comments for operational evidence.
    found = set()
    for i, raw in enumerate(txt.splitlines(), 1):
        s = raw.split("//")[0]
        for word in TOKENS.findall(s):
            if word in found or word not in keep:
                continue
            found.add(word)
            lookup[word].append(f"{name}:{i}")


def signals(data, keys, scripts):
    a, npc, wire, rust, tests = (collections.defaultdict(list) for _ in range(5))
    hooks, parents, labels = collections.defaultdict(set), {}, lookup_names()
    for pack in sorted(data.glob("*.zip")):
        with ZipFile(pack) as z:
            for file in sorted(z.namelist()):
                if not file.endswith(".nut"):
                    continue
                text = z.read(file).decode("utf-8-sig", "replace")
                name = file[:-4]
                if PLAN_A.match(file):
                    locations(text, file, a, keys)
                if NPC.search(file):
                    locations(text, file, npc, keys)
                if name in scripts:
                    m = re.search(r'inherit\(\s*"([^"]+)"', text)
                    if m:
                        parents[name] = m[1]
                if "/hooks/" in name:
                    hooks["scripts/" + name.split("/hooks/",1)[1]].add(file)
                for m in re.finditer(r'\b(?:hook|hookTree|hookTreeAfter|hookBaseClass|mods_hookExactClass)\(\s*"(scripts/[^"]+)"', text):
                    hooks[m[1]].add(file)
                if file.endswith("frontier_skills.nut"):
                    for m in re.finditer(r'^\s*(\w+)\s*=\s*\["([^"]+)"',text,re.M):
                        labels.setdefault("actives."+m[1],m[2])
    for f in sorted((ROOT / "rules/perks/mod_bg_unique_perks/autopilot").glob("*planb*.nut")):
        locations(f.read_text(encoding="utf-8-sig"), f.name, wire, keys)
    for f in sorted(RS.rglob("*.rs")):
        code = f.read_text(encoding="utf-8")
        name = f.relative_to(RS).as_posix()
        bucket = tests if name.startswith("tests") else rust
        if bucket is rust:
            code = re.split(r"#\[cfg\(test\)\]\s*mod\s+",code,1)[0]
        locations(code, name, bucket, keys)
    return a, npc, wire, rust, tests, hooks, parents, labels


def rust_keys(binary, skills):
    rows = {}
    for item in skills.values():
        if item.get("id","").startswith("actives."):
            rows.setdefault(item["id"],item)
    raw = subprocess.check_output([binary],input=("\n".join(json.dumps(v) for v in rows.values())+"\n").encode())
    compiled = {x["id"]: x for x in map(json.loads,raw.splitlines())}
    if set(compiled) != set(rows):
        raise RuntimeError("Incomplete dispatch key report")
    names = {int(n): k for k,n in re.findall(r"pub const (SSID_\w+): u8 = (\d+);",
                                            (RS/"state/skills.rs").read_text())}
    for x in compiled.values():
        for probe in x.get("probes",[]):
            probe["slot_name"]=names.get(probe["slot"],"")
        x["slot_name"] = names.get(x["slot"],"")
    return compiled


def split_field(x, field):
    return tuple(v for v in x.get(field,"").split(",") if v and v != "-")


def priority(path, category, live, has_a, has_b):
    if path.endswith(("/skill", "/skill_container", "/item", "/item_container", "/stash_container")):
        return ("P4","基类","低")
    if FOCUS.search(path):
        return ("P0","高","高" if re.search("mammoth|bog_unhold|conqueror|elemental",path) else "中")
    if path.startswith("mount_trait/"):
        return ("P1","高","中") if "mammoth" in path else ("P2","中","中")
    if category in ("主动技能","种族能力","战斗效果","特技","坐骑","鞍甲") or LAYER.search(path):
        if not has_b and (live or category in ("坐骑","鞍甲")):
            return ("P1","高","中至高")
        return ("P2","中","中")
    if category in ("战术实体","宠物单位"):
        return ("P1","高","中至高") if live and not has_b else ("P2","中","中")
    if category in ("物品与装备","伤势","永久伤势","特质","行为与代理","战术物件"):
        if re.search(r"/(?:loot|trade|supplies)/",path):
            return ("P4","低","低")
        return ("P2","中","中") if live or "/weapons/" in path else ("P3","待定","中")
    return ("P3","待定","中")


def main():
    ap=argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--catalog", type=Path, default=OUT/"catalog_flags.json")
    ap.add_argument("--units", type=Path, default=OUT/"units1.json")
    ap.add_argument("--additional-units", type=Path, action="append", default=[])
    ap.add_argument("--data", type=Path, default=ROOT.parent/"data")
    ap.add_argument("--binary", type=Path, required=True)
    ap.add_argument("--out", type=Path, required=True)
    ap.add_argument("--candidate", action="store_true", help="allow checking a newer build with the original catalog")
    args=ap.parse_args()
    data=args.data
    out=args.out
    out.mkdir(parents=True,exist_ok=True)
    catalog=read(args.catalog)
    units=read(args.units)
    if not args.additional_units and args.units == OUT/"units1.json":
        args.additional_units.append(OUT/"companions.json")
    for other in args.additional_units:
        extra = read(other)
        if extra["rc"] or extra["packages"] != units["packages"]:
            raise RuntimeError("Invalid additional roster")
        units["scope"] += extra["scope"]
        units["pairs"] += extra["pairs"]
    if catalog["rc"] or units["rc"] or catalog["packages"] != units["packages"]:
        raise RuntimeError("Expected two successful runs on identical packages")
    installed={p.name:sha(p) for p in sorted(data.glob("*.zip"))}
    if installed != catalog["packages"] and not args.candidate:
        raise RuntimeError("Different package hashes, refresh both captures")
    scripts=index_scripts(data)
    objects={p["scenario"]:p for p in catalog["pairs"]}
    objects.update({p["scenario"]:p for p in units["pairs"] if p["scenario"].startswith("mount_trait/")})
    if not set(catalog["scope"]).issubset(objects):
        raise RuntimeError("Incomplete catalog")
    all_paths=sorted({x for x in scripts if VISIBLE.match(x)} | set(objects))
    by_unit=collections.defaultdict(list)
    used=collections.defaultdict(set)
    for x in units["pairs"]:
        if x.get("stage")!="ok":
            continue
        u=x["scenario"]
        by_unit[u].append(x)
        for key in ("skills","passive","equipment","behavior","mount"):
            for item in split_field(x,key):
                used[item].add(u)
    if set(units["scope"])-by_unit.keys():
        raise RuntimeError("Missing units")
    observed = {k:{"id":k} for k in used if k.startswith("actives.")}
    keys=rust_keys(args.binary,objects | observed)
    (out/"skill_probes.json").write_text(json.dumps(keys,ensure_ascii=False),encoding="utf-8")
    tokens={x.split("/")[-1] for x in all_paths}|set(used)|set(keys)
    tokens.update(p.get("id","") for p in objects.values())
    tokens.update(v["slot_name"] for v in keys.values())
    a,npc,wire,rs,tests,hooks,parents,names=signals(data,tokens,scripts)
    report=[]
    statuses={}
    for path in all_paths:
        rec=objects.get(path,{})
        kind=classify(path)
        stem=path.rsplit("/",1)[-1]
        sid=rec.get("id",stem)
        if sid=="-":
            sid=stem
        is_mount=path.startswith(("mount/","saddle/","mount_trait/"))
        is_unit=kind in ("战术实体","宠物单位")
        carrier=used.get(sid,set())
        tag=keys.get(sid,{})
        probes=tag.get("probes",[])
        matched=[z for probe in probes for z in probe["matches"]]
        slot=tag.get("slot_name","")
        exact=bool(tag.get("slot",0) and slot not in ("SSID_PRIMARY_MELEE","SSID_PRIMARY_RANGED","SSID_SECONDARY_ATTACK","SSID_PALE_SPECIAL"))
        token_set=[sid] if sid==stem else [sid,stem]
        def refs(lookup):
            return list(dict.fromkeys(y for key in token_set for y in lookup.get(key,())))
        ar,nr,br,tr,wr=map(refs,(a,npc,rs,tests,wire))
        sr=[v for v in rs.get(slot,()) if not v.startswith("state/skills.rs")] if exact else []
        if kind=="主动技能":
            if ar:
                ast="有专名引用"
            elif rec.get("attack")=="1":
                ast="通用攻击待核"
            else:
                ast="未见专名，查原生行为"
            if exact:
                bst="有分派键，查结算"
            elif tag.get("tactical") or tag.get("bomb"):
                bst="战术或道具标志"
            elif tag.get("slot"):
                bst="共享槽位，查专属效果"
            elif br:
                bst="仅有引用，查候选"
            else:
                bst="未检出分派或专名"
        elif is_unit:
            ast="原生代理已采样" if path in by_unit else "未采样或基础类"
            bst="有角色名引用" if br else "按属性或行为模板，待核"
        elif is_mount:
            ast="实机登记，查家族策略"
            bst="有名称引用" if br else "查家族模板与独有效果"
        elif kind=="物品与装备":
            ast="有专名引用" if ar else "由原生装备属性或附带技能决定"
            bst="有名称引用" if br else "查属性快照、换装和触发效果"
        else:
            ast="有名称引用" if ar else "查原生效果与决策权重"
            bst="有名称引用" if br else "查属性折入和动态生效"
        if rec.get("state") in ("abstract","created"):
            ast=bst="无独立编号，查派生或运行时赋值"
        live_count=len(carrier) if not is_unit else len(by_unit.get(path,()))
        rank,impact,cost=priority(path,kind,live_count,bool(ar),bool(br or sr))
        statuses[sid]=bst
        report.append({
            "优先级":rank,"影响":impact,"难度":cost,"类别":kind,"编号或脚本名":sid,
            "术语表或注册名":names.get(sid,names.get(stem,"")),
            "路径":path,"来源包":SEP.join(x[0] for x in scripts.get(path,())) or "实机注册表",
            "母类":parents.get(path,""),"直接钩子":SEP.join(sorted(hooks.get(path,()))),
            "实机采集":rec.get("state","登记" if is_mount else ("已生成" if path in by_unit else "")),
            "样本使用单位数或单位变体数":live_count,"Plan A":ast,"Plan B":bst,
            "A 代码线索":SEP.join(ar[:6]),"原生行为线索":SEP.join(nr[:6]),
            "旧客户端线索":SEP.join(wr[:5]),"Rust 代码线索":SEP.join((sr+br)[:8]),
            "Rust 测试线索":SEP.join(tr[:4]),"槽位":slot,
            "受控解析槽":probes[0]["slot_name"] if probes else "",
            "受控候选动作码":",".join(str(x) for x in sorted({a[0] for a in matched})),
            "受控发生行动点扣除":("是" if any(a[5]>0 for a in matched) else "未观察到") if matched else "",
            "命中候选距离":",".join(str(p["distance"]) for p in probes if p["matches"]),"战术标志":tag.get("tactical",""),
            "次要标志":tag.get("secondary",""),"初始行动点":rec.get('ap',''),
            "初始疲劳":rec.get('fat',''),"初始最短距离":rec.get('lo',''),"初始最远距离":rec.get('hi',''),
            "家族":rec.get("family",rec.get("pool","")),"阶":rec.get("tier",""),"耐久":rec.get("dur",""),
        })
    report.sort(key=lambda r:(r["优先级"],r["类别"],r["路径"]))
    dump(out/"全对象清单.csv",report)
    dump(out/"主动技能逐项.csv",(r for r in report if r["类别"]=="主动技能"))
    actors=[]
    for u,variants in sorted(by_unit.items()):
        for x in variants:
            ids=split_field(x,"skills")
            actors.append({"单位":u,"冠军":x["variant"],"原生代理":x["agent"],"行动点":x["ap"],
                "生命":x["hp"],"坐骑":x["mount"],"主动技能":x["skills"],"其他效果":x["passive"],
                "装备":x["equipment"],"实测行为表":x["behavior"],
                "A 有专名线索":",".join(k for k in ids if a.get(k)),
                "B 有专用槽":",".join(k for k in ids if statuses.get(k)=="有分派键，查结算"),
                "B 待核共享槽":",".join(k for k in ids if statuses.get(k)=="共享槽位，查专属效果"),
                "B 其余待核":",".join(k for k in ids if statuses.get(k) not in ("有分派键，查结算","共享槽位，查专属效果"))})
    dump(out/"单位装备与技能.csv",actors)
    extra=sorted(set(used)-{r["编号或脚本名"] for r in report})
    if extra:
        dump(out/"动态标识补表.csv",({"标识":k,"样本单位数":len(used[k]),"单位":SEP.join(sorted(used[k])),
              "A 线索":SEP.join(a.get(k,[])[:5]),"B 线索":SEP.join(rs.get(k,[])[:5]),
              "分派键":keys.get(k,{}).get("slot_name","")} for k in extra))
    summary={"probed":sum("probes" in x for x in keys.values()),
             "candidate_matches":sum(any(z["matches"] for z in x.get("probes",[])) for x in keys.values()),
             "paid_actions":sum(any(row[5]>0 for z in x.get("probes",[]) for row in z["matches"]) for x in keys.values()),
             "git":subprocess.check_output(["git","rev-parse","HEAD"],cwd=ROOT,text=True).strip(),
             "packages":installed,"runtime_packages":catalog["packages"],"coverage_binary":sha(args.binary),
             "inventory":len(report),"categories":collections.Counter(x["类别"] for x in report),
             "units":len(by_unit),"variants":len(actors),"dynamic":len(extra),
             "priorities":collections.Counter(x["优先级"] for x in report)}
    for side in ["Plan A","Plan B"]:
        summary[side]=collections.Counter(x[side] for x in report if x["类别"]=="主动技能")
    (out/"index.json").write_text(json.dumps(summary,ensure_ascii=False,indent=2),encoding="utf-8")
    print(json.dumps({k:v for k,v in summary.items() if "packages" not in k},ensure_ascii=False))


if __name__=="__main__":
    main()
