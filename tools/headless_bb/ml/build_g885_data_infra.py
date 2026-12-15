#!/usr/bin/env python3
"""Gen 88.5 Block 3 Data Infrastructure Builder (`build_g885_data_infra.py`).

1. Builds `live_telemetry_clean_g885.json` combining existing `live_telemetry_clean.json`
   with clean `R3-R12` snapshots from `data/live_telemetry/telemetry_rs_*.jsonl` and
   `claude_project/g88_r{8,9,9b}_live_verify/*/diff.jsonl`, enforcing strict zero MD5
   overlap against ALL protected dev/blind/hard/mirror pools.
2. Reconstructs real Reforged 0.9.3 live enemy turn records from consecutive live
   snapshots across those logs and extracts `EBCD v3` (64-dim, 11 families) via Rust
   `rs.ebc_extract_live_jsonl`.
"""
from __future__ import annotations

import glob
import hashlib
import json
import pathlib
import sys
from collections import Counter

MOD_SRC = pathlib.Path(__file__).resolve().parents[3]
GAME_ROOT = MOD_SRC.parent
DATA_DIR = MOD_SRC / "tools" / "headless_bb" / "data"
if str(MOD_SRC) not in sys.path:
    sys.path.insert(0, str(MOD_SRC))
if str(MOD_SRC / "tools" / "headless_bb") not in sys.path:
    sys.path.insert(0, str(MOD_SRC / "tools" / "headless_bb"))

from tools.headless_bb.ml.gen88_sampler import _load_protected_md5s_g88
from tools.headless_bb.ml.train_gen87 import _map_md5_from_snap_or_live


def load_all_protected_md5s_g885() -> set[str]:
    md5s = set(_load_protected_md5s_g88())
    for fn in (
        "snapshots_hard60_gen885.json",
        "snapshots_hard_serial24_gen885.json",
        "snapshots_hard_blind36_gen885.json",
        "snapshots_mirror_arena36_gen885.json",
    ):
        p = DATA_DIR / fn
        if p.exists():
            raw = json.loads(p.read_text("utf-8"))
            snaps = raw.get("snapshots", raw)
            if isinstance(snaps, dict):
                for s in snaps.values():
                    if isinstance(s, dict):
                        md5s.add(_map_md5_from_snap_or_live(s))
    return md5s


def hex_dist_odd_q(x1: int, y1: int, x2: int, y2: int) -> int:
    # Battle Brothers uses odd-q / even-q axial hex grid; approximate Chebyshev/axial
    q1, r1 = x1, y1 - (x1 >> 1)
    q2, r2 = x2, y2 - (x2 >> 1)
    dq, dr = q1 - q2, r1 - r2
    return (abs(dq) + abs(dr) + abs(dq + dr)) // 2


def infer_camp_from_path(path_str: str) -> str:
    up = path_str.upper()
    if "CRUS" in up:
        return "PaleCrusaders"
    if "BARB" in up:
        return "Barbarians"
    if "NOB" in up:
        return "Nobles"
    if "ORC" in up:
        return "Orcs"
    if "GOB" in up:
        return "Goblins"
    if "NOM" in up or "SOUTH" in up:
        return "Southern"
    if "BEAST" in up:
        return "Beasts"
    if "BRIG" in up:
        return "Brigands"
    if "ANC" in up:
        return "Ancient"
    if "NECRO" in up or "UNDEAD" in up or "DRAUGR" in up:
        return "Necro"
    return ""


def collect_live_sequences() -> list[tuple[str, str, list[dict]]]:
    """Return list of (battle_id, camp_hint, [live_dicts_in_order])."""
    seqs: list[tuple[str, str, list[dict]]] = []

    # 1. R8 / R9 / R9b real-engine live verification diff.jsonl files
    for pat in (
        str(GAME_ROOT / "claude_project" / "g88_r8_live_verify" / "*" / "diff.jsonl"),
        str(GAME_ROOT / "claude_project" / "g88_r9_live_verify" / "*" / "diff.jsonl"),
        str(GAME_ROOT / "claude_project" / "g88_r9b_live_verify" / "*" / "diff.jsonl"),
    ):
        for fp in sorted(glob.glob(pat)):
            p = pathlib.Path(fp)
            bid = f"{p.parent.parent.name}_{p.parent.name}"
            camp = infer_camp_from_path(bid)
            recs = []
            for line in p.read_text("utf-8", errors="replace").splitlines():
                line = line.strip()
                if not line:
                    continue
                try:
                    d = json.loads(line)
                except Exception:
                    continue
                lv = d.get("live")
                if isinstance(lv, dict) and isinstance(lv.get("actors"), list):
                    recs.append(lv)
            if recs:
                seqs.append((bid, camp, recs))

    # 2. Existing data/live_telemetry/telemetry_rs_*.jsonl (split by map MD5)
    for fp in sorted(glob.glob(str(DATA_DIR / "live_telemetry" / "telemetry_rs_*.jsonl"))):
        p = pathlib.Path(fp)
        cur_md5 = None
        cur_list: list[dict] = []
        sub_i = 0
        for line in p.read_text("utf-8", errors="replace").splitlines():
            line = line.strip()
            if not line:
                continue
            try:
                d = json.loads(line)
            except Exception:
                continue
            lv = d.get("live")
            if not isinstance(lv, dict) or not isinstance(lv.get("actors"), list):
                continue
            m = _map_md5_from_snap_or_live(lv)
            if cur_md5 is not None and m != cur_md5:
                if cur_list:
                    seqs.append((f"{p.stem}_b{sub_i}", "", cur_list))
                    sub_i += 1
                cur_list = []
            cur_md5 = m
            cur_list.append(lv)
        if cur_list:
            seqs.append((f"{p.stem}_b{sub_i}", "", cur_list))

    # 3. Existing live_telemetry_clean.json grouped by map_md5
    clean_p = DATA_DIR / "live_telemetry_clean.json"
    if clean_p.exists():
        raw = json.loads(clean_p.read_text("utf-8"))
        by_m: dict[str, list[dict]] = {}
        for rec in raw.get("records", []):
            lv = rec.get("live")
            if isinstance(lv, dict) and isinstance(lv.get("actors"), list):
                m = str(rec.get("map_md5") or _map_md5_from_snap_or_live(lv))
                by_m.setdefault(m, []).append(lv)
        for m, lst in sorted(by_m.items()):
            lst.sort(key=lambda x: (int(x.get("round", 0) or 0),))
            seqs.append((f"clean_{m[:10]}", "", lst))

    return seqs


def build_clean_telemetry_g885(protected: set[str], seqs: list[tuple[str, str, list[dict]]]) -> pathlib.Path:
    out_p = DATA_DIR / "live_telemetry_clean_g885.json"
    records = []
    seen = set()
    by_src = Counter()
    skipped_prot = 0

    for bid, _camp, lst in seqs:
        for lv in lst:
            rnd = int(lv.get("round", 0) or 0)
            if rnd < 3 or rnd > 12:
                continue
            m = _map_md5_from_snap_or_live(lv)
            if m in protected:
                skipped_prot += 1
                continue
            rid = int(lv.get("rootId", -1) or -1)
            key = (m, rnd, rid, len(lv.get("actors", [])))
            if key in seen:
                continue
            seen.add(key)
            records.append(
                {
                    "map_md5": m,
                    "round": rnd,
                    "rootId": rid,
                    "source": bid,
                    "protocol_version": "gen88.round6.v1",
                    "live": lv,
                }
            )
            by_src[bid.split("_")[0]] += 1

    payload = {
        "version": "g885_v1",
        "protected_md5s_checked": len(protected),
        "skipped_protected": skipped_prot,
        "n_records": len(records),
        "by_source": dict(by_src),
        "records": records,
    }
    out_p.write_text(json.dumps(payload, separators=(",", ":")), encoding="utf-8")
    print(
        f"[Telemetry G885] Wrote {len(records)} clean R3-R12 records (skipped_protected={skipped_prot}, "
        f"sources={dict(by_src)}) -> {out_p} ({out_p.stat().st_size/1e6:.2f} MB)",
        flush=True,
    )
    return out_p


def build_live_ebc_jsonl(protected: set[str], seqs: list[tuple[str, str, list[dict]]], out_jsonl: pathlib.Path) -> int:
    """Infer real Reforged 0.9.3 enemy turn actions from consecutive live snapshots."""
    n_emitted = 0
    by_camp = Counter()
    with out_jsonl.open("w", encoding="utf-8") as f:
        for bid, camp, lst in seqs:
            if not lst:
                continue
            m0 = _map_md5_from_snap_or_live(lst[0])
            if m0 in protected:
                continue
            for sa, sb in zip(lst, lst[1:]):
                ra = int(sa.get("round", 0) or 0)
                rb = int(sb.get("round", 0) or 0)
                if rb < ra or rb - ra > 1:
                    continue
                ma_e = {int(a["id"]): a for a in sa["actors"] if int(a.get("side", 0)) == 1 and int(a.get("hp", 0)) > 0}
                mb_e = {int(a["id"]): a for a in sb["actors"] if int(a.get("side", 0)) == 1}
                ma_p = {int(a["id"]): a for a in sa["actors"] if int(a.get("side", 0)) == 0 and int(a.get("hp", 0)) > 0}
                mb_p = {int(a["id"]): a for a in sb["actors"] if int(a.get("side", 0)) == 0}

                # Identify Side-0 targets damaged between sa and sb
                dmg_p = {}
                for pid, pa in ma_p.items():
                    pb = mb_p.get(pid)
                    if pb is None:
                        dmg_p[pid] = (int(pa["x"]), int(pa["y"]), int(pa.get("hp", 0)) + int(pa.get("bArm", 0)))
                    else:
                        dhp = int(pa.get("hp", 0)) - int(pb.get("hp", 0))
                        dba = int(pa.get("bArm", 0)) - int(pb.get("bArm", 0))
                        dha = int(pa.get("hArm", 0)) - int(pb.get("hArm", 0))
                        if dhp + dba + dha > 0:
                            dmg_p[pid] = (int(pa["x"]), int(pa["y"]), dhp + dba + dha)

                for eid, ea in ma_e.items():
                    eb = mb_e.get(eid)
                    if eb is None or int(eb.get("hp", 0)) <= 0:
                        continue
                    fx, fy = int(ea["x"]), int(ea["y"])
                    ex, ey = int(eb["x"]), int(eb["y"])
                    moved = (fx != ex) or (fy != ey)
                    did_sw = (not bool(ea.get("isSW", False))) and bool(eb.get("isSW", False))
                    dfat = int(eb.get("fat", 0)) - int(ea.get("fat", 0))
                    waited = (int(ea.get("ws", 0)) == 0) and (int(eb.get("ws", 0)) > 0) and (not moved) and (not did_sw)
                    acted = moved or did_sw or waited or (rb == ra and dfat >= 4)
                    if not acted:
                        continue

                    acts = []
                    is_rng = bool(ea.get("isRng", False))
                    max_r = int(ea.get("pMaxR", 6 if is_rng else 1) or (6 if is_rng else 1))
                    # Check if a damaged Side-0 actor was in attack range from (ex, ey)
                    best_tid = None
                    best_d = 99
                    for pid, (px, py, _dmg) in dmg_p.items():
                        d = hex_dist_odd_q(ex, ey, px, py)
                        if (not is_rng and d <= max(1, max_r)) or (is_rng and 2 <= d <= max(5, max_r)):
                            if d < best_d:
                                best_d = d
                                best_tid = pid

                    if best_tid is not None and (dfat >= 4 or not did_sw):
                        sid = "actives.quick_shot" if is_rng else "actives.slash"
                        acts.append({"sid": sid, "tid": best_tid})
                    if did_sw:
                        acts.append({"sid": "actives.shieldwall"})

                    if not moved and not acts and not waited:
                        continue

                    rec = {
                        "protocol_version": "gen88.round6.v1",
                        "bid": bid,
                        "camp": camp,
                        "eid": eid,
                        "ap0": int(ea.get("apMax", 9) or 9),
                        "fat0": int(ea.get("fat", 0) or 0),
                        "mor0": int(ea.get("mor", 3) or 3),
                        "fw": int(ea.get("ws", 0) or 0),
                        "fx": fx,
                        "fy": fy,
                        "ex": ex,
                        "ey": ey,
                        "w": 1 if waited else 0,
                        "acts": acts,
                        "snap": sa,
                    }
                    f.write(json.dumps(rec, separators=(",", ":")) + "\n")
                    n_emitted += 1
                    by_camp[camp or "Infer"] += 1
    print(f"[Live EBC JSONL] Emitted {n_emitted} live enemy turn records ({dict(by_camp)}) -> {out_jsonl}", flush=True)
    return n_emitted


def main() -> None:
    import headless_bb_rs as rs

    protected = load_all_protected_md5s_g885()
    seqs = collect_live_sequences()
    print(f"Loaded {len(protected)} protected MD5s and {len(seqs)} live battle sequences.", flush=True)
    build_clean_telemetry_g885(protected, seqs)

    tmp_dir = GAME_ROOT / "claude_project" / "g885" / "_tmp_ebc"
    tmp_dir.mkdir(parents=True, exist_ok=True)
    live_jsonl = tmp_dir / "live_inferred_g885.jsonl"
    live_ebcd = tmp_dir / "live_inferred_g885.ebcd"
    n_em = build_live_ebc_jsonl(protected, seqs, live_jsonl)
    if n_em > 0:
        res_str = rs.ebc_extract_live_jsonl(str(live_jsonl), str(live_ebcd))
        print(f"[Rust ebc_extract_live_jsonl] {res_str}", flush=True)


if __name__ == "__main__":
    main()
