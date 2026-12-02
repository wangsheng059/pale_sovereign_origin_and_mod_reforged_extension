"""Multi-Core Benchmark & Gen 64 Zero-Magic-Number 70/20/10 Mixed League Optimizer for `headless_bb`.

Usage examples:
  python -m tools.headless_bb.cli_bench --mode symmetry --rollouts 10
  python -m tools.headless_bb.cli_bench --mode eval --rollouts 12
  python -m tools.headless_bb.cli_bench --mode league --rollouts 8
  python -m tools.headless_bb.cli_bench --mode ablate --rollouts 8
  python -m tools.headless_bb.cli_bench --mode optimize --iters 20 --rollouts 8
"""

from __future__ import annotations

import argparse
import concurrent.futures
import copy
import hashlib
import json
import math
import os
import pathlib
import random
import sqlite3
import sys
import time
import zlib
from typing import Dict, List, Optional, Tuple

import numpy as np

# Support both module (`python -m ...`) and direct script invocation
THIS_DIR = pathlib.Path(__file__).resolve().parent
MOD_SRC_DIR = THIS_DIR.parent.parent
if str(MOD_SRC_DIR) not in sys.path:
    sys.path.insert(0, str(MOD_SRC_DIR))

from tools.headless_bb.ai_policies import (  # noqa: E402
    DEFAULT_CROWN_PARAMS,
    CrownJewelsAutopilotPolicy,
    VanillaReforgedPolicy,
)
from tools.headless_bb.engine import HeadlessBattle  # noqa: E402
from tools.headless_bb.policies.params import (  # noqa: E402
    NEUTRAL_CROWN_DEFAULTS,
    POLICY_SCHEMA_VERSION,
    _GEN_FORBIDDEN_PREFIXES,
    freeze_historical_params,
)

MULTI_SNAP_V3_FILE = THIS_DIR / "data" / "snapshots_multi_v3.json"
MULTI_SNAP_V2_FILE = THIS_DIR / "data" / "snapshots_multi_v2.json"
MULTI_SNAP_V1_FILE = THIS_DIR / "data" / "snapshots_multi_v1.json"
SNAP_FILE = (
    MULTI_SNAP_V3_FILE
    if MULTI_SNAP_V3_FILE.exists()
    else (
        MULTI_SNAP_V2_FILE
        if MULTI_SNAP_V2_FILE.exists()
        else (MULTI_SNAP_V1_FILE if MULTI_SNAP_V1_FILE.exists() else (THIS_DIR / "data" / "snapshots_v1.json"))
    )
)
BEST_PARAMS_FILE = THIS_DIR / "data" / "best_crown_params.json"
CANDIDATE_PARAMS_FILE = THIS_DIR / "data" / "candidate_crown_params.json"
HOF_FROZEN_FILE = THIS_DIR / "data" / "hof_frozen_anchors.json"
GEN75_ANCHOR_FILE = THIS_DIR / "data" / "gen75_anchor_params.json"
GEN74_ANCHOR_FILE = THIS_DIR / "data" / "gen74_anchor_params.json"
GEN70_ANCHOR_FILE = THIS_DIR / "data" / "gen70_anchor_params.json"
GEN65_ANCHOR_FILE = THIS_DIR / "data" / "gen65_anchor_params.json"
GEN64_ANCHOR_FILE = THIS_DIR / "data" / "gen64_anchor_params.json"
GEN63_ANCHOR_FILE = THIS_DIR / "data" / "gen63_anchor_params.json"
GEN60_ANCHOR_FILE = THIS_DIR / "data" / "gen60_anchor_params.json"
MATCH_CACHE_DB_FILE = THIS_DIR / "data" / ".match_cache_gen65.sqlite"
ENGINE_OBS_VERSION = "gen72_phys_v1"
FROZEN_POLICY_VERSIONS = ("gen60", "gen63", "gen64", "gen65", "gen70", "gen74", "gen75")


def _compute_engine_code_digest() -> str:
    """Hash engine, hex topology, and executable policy source files (excluding default-param table `params.py`, which `_canonical_policy_sig` hashes per policy)."""
    h = hashlib.sha256()
    h.update(ENGINE_OBS_VERSION.encode("utf-8"))
    pol_files = [p for p in sorted((THIS_DIR / "policies").glob("*.py")) if p.name != "params.py"]
    files = [THIS_DIR / "engine.py", THIS_DIR / "hex_numba.py"] + pol_files
    for fp in files:
        if fp.exists():
            h.update(fp.name.encode("utf-8"))
            h.update(fp.read_bytes().replace(b"\r\n", b"\n"))
    return h.hexdigest()[:20]


def _canonical_policy_sig(kind: str, params: Optional[Dict[str, float]], ver: str) -> str:
    if kind == "vanilla":
        return f"vanilla:{ver}"
    is_frz = ver.lower() in FROZEN_POLICY_VERSIONS
    full_p = dict(NEUTRAL_CROWN_DEFAULTS if is_frz else DEFAULT_CROWN_PARAMS)
    if params:
        full_p.update(params)
    canon = json.dumps([[k, round(float(full_p[k]), 6)] for k in sorted(full_p.keys())], separators=(",", ":"))
    h = hashlib.sha256(canon.encode("utf-8"))
    if float(full_p.get("g72_tiny_value_head", 0.0)) > 1e-6:
        for extra_p in (THIS_DIR / "ml" / "value_features.py", THIS_DIR / "data" / "tiny_value_head_v1.json"):
            if extra_p.exists():
                h.update(extra_p.name.encode("utf-8"))
                h.update(extra_p.read_bytes().replace(b"\r\n", b"\n"))
    ph = h.hexdigest()[:24]
    return f"crown:{ver}:{ph}"


class MatchResultCache:
    """Content-addressed per-match result cache backed by SQLite WAL + in-memory mirror."""

    def __init__(self, snapshots: Dict[str, dict], db_path: pathlib.Path = MATCH_CACHE_DB_FILE, enabled: bool = True):
        self.enabled = bool(enabled)
        self.code_digest = _compute_engine_code_digest()
        self.snap_hashes: Dict[str, str] = {}
        for k, s in snapshots.items():
            raw_s = json.dumps(s, sort_keys=True, separators=(",", ":")).encode("utf-8")
            self.snap_hashes[k] = hashlib.sha256(raw_s).hexdigest()[:20]
        self._mem: Dict[str, dict] = {}
        self._pol_sig_memo: Dict[Tuple[str, str, int], str] = {}
        self.total_hits: int = 0
        self.total_misses: int = 0
        self.last_hits: int = 0
        self.last_misses: int = 0
        self.db_path = db_path
        self._conn: Optional[sqlite3.Connection] = None
        if self.enabled:
            db_path.parent.mkdir(parents=True, exist_ok=True)
            self._conn = sqlite3.connect(str(db_path))
            self._conn.execute("PRAGMA journal_mode=WAL;")
            self._conn.execute("PRAGMA synchronous=NORMAL;")
            self._conn.execute(
                "CREATE TABLE IF NOT EXISTS match_cache (cache_key TEXT PRIMARY KEY, payload TEXT NOT NULL)"
            )
            self._conn.commit()

    def close(self):
        if self._conn is not None:
            self._conn.close()
            self._conn = None

    def job_key(self, job: tuple) -> str:
        (
            snap_key,
            rng_seed,
            p_kind,
            p_params,
            e_kind,
            e_params,
            max_rounds,
            self_play_mode,
            away_swap,
            _tag,
            p_ver,
            e_ver,
            decay_standoff_vital,
        ) = _normalize_job(job)
        p_sig = _canonical_policy_sig(p_kind, p_params, p_ver)
        e_sig = _canonical_policy_sig(e_kind, e_params, e_ver)
        sh = self.snap_hashes[snap_key]
        raw_k = (
            f"{self.code_digest}|{snap_key}:{sh}|s={int(rng_seed)}|{p_sig}|vs|{e_sig}"
            f"|mr={int(max_rounds)}|sp={1 if self_play_mode else 0}|aw={1 if away_swap else 0}|dc={1 if decay_standoff_vital else 0}"
        )
        return hashlib.sha256(raw_k.encode("utf-8")).hexdigest()

    @staticmethod
    def _deserialize(payload: str) -> dict:
        d = json.loads(payload)
        if "unit_dmg" in d and isinstance(d["unit_dmg"], dict):
            d["unit_dmg"] = {int(uk): uv for uk, uv in d["unit_dmg"].items()}
        return d

    def execute_jobs(self, pool: concurrent.futures.Executor, jobs: List[tuple], chunksize: int = 4) -> List[dict]:
        norm_jobs = [_normalize_job(j) for j in jobs]
        if not self.enabled:
            self.last_hits = 0
            self.last_misses = len(norm_jobs)
            self.total_misses += len(norm_jobs)
            return list(pool.map(_run_single_job, norm_jobs, chunksize=chunksize))

        keys = [self.job_key(j) for j in norm_jobs]
        results: List[Optional[dict]] = [None] * len(norm_jobs)
        db_lookup_indices: List[int] = []
        for idx, k in enumerate(keys):
            if k in self._mem:
                row = copy.deepcopy(self._mem[k])
                row["league_tag"] = norm_jobs[idx][9]
                results[idx] = row
            else:
                db_lookup_indices.append(idx)

        if db_lookup_indices and self._conn is not None:
            uniq_keys = list({keys[i] for i in db_lookup_indices})
            found_db: Dict[str, dict] = {}
            for st in range(0, len(uniq_keys), 400):
                batch_k = uniq_keys[st : st + 400]
                qmarks = ",".join("?" for _ in batch_k)
                for ck, pl in self._conn.execute(
                    f"SELECT cache_key, payload FROM match_cache WHERE cache_key IN ({qmarks})", batch_k
                ):
                    dec = self._deserialize(pl)
                    found_db[ck] = dec
                    self._mem[ck] = dec
            for idx in db_lookup_indices:
                ck = keys[idx]
                if ck in found_db:
                    row = copy.deepcopy(found_db[ck])
                    row["league_tag"] = norm_jobs[idx][9]
                    results[idx] = row

        miss_indices = [idx for idx, r in enumerate(results) if r is None]
        hits = len(norm_jobs) - len(miss_indices)
        self.last_hits = hits
        self.last_misses = len(miss_indices)
        self.total_hits += hits
        self.total_misses += len(miss_indices)

        if miss_indices:
            # Deduplicate identical miss jobs within the same batch too!
            uniq_miss_map: Dict[str, tuple] = {}
            for idx in miss_indices:
                ck = keys[idx]
                if ck not in uniq_miss_map:
                    uniq_miss_map[ck] = norm_jobs[idx]
            uniq_ck_list = list(uniq_miss_map.keys())
            uniq_job_list = [uniq_miss_map[ck] for ck in uniq_ck_list]
            computed = list(pool.map(_run_single_job, uniq_job_list, chunksize=chunksize))
            to_insert: List[Tuple[str, str]] = []
            for ck, comp_row in zip(uniq_ck_list, computed):
                base_row = copy.deepcopy(comp_row)
                self._mem[ck] = base_row
                to_insert.append((ck, json.dumps(base_row, separators=(",", ":"), default=int)))
            if self._conn is not None and to_insert:
                self._conn.executemany(
                    "INSERT OR REPLACE INTO match_cache (cache_key, payload) VALUES (?, ?)", to_insert
                )
                self._conn.commit()
            for idx in miss_indices:
                row = copy.deepcopy(self._mem[keys[idx]])
                row["league_tag"] = norm_jobs[idx][9]
                results[idx] = row

        return [r for r in results if r is not None]

CORE_6_CAMPS = ("Noble17", "Orc16", "Necro18", "Ancient15", "Goblin22", "Nomad20")
ALL_8_CAMPS = ("Noble17", "Orc16", "Necro18", "Ancient15", "Goblin22", "Nomad20", "Barbarian16", "Southern18")
FORMAL_MIRROR_CAMPS = ("Noble17", "Nomad20")
MIRROR_3_CAMPS = ("Noble17", "Nomad20", "Barbarian16")
GEN71_CORE_6_CAMPS = ("Noble19", "Orc17", "Necro19", "Ancient16", "Goblin22", "Nomad20")
GEN71_8_CAMPS = ("Noble19", "Orc17", "Necro19", "Ancient16", "Goblin22", "Nomad20", "Barbarian18", "Southern19")
GEN71_MIRROR_CAMPS = ("Noble19", "Nomad20")
GEN62_6_CAMPS = ("Noble18", "Orc16", "Necro20", "Ancient16", "Goblin22", "Nomad22")
EARLY_8_CAMPS = ("Necro_S", "Barbarian_S", "Goblin_S", "Nomad_S", "Ancient_S", "Orc_S", "Noble_S", "Southern_S")
LEGACY_CAMPS = ("Noble20", "Orc18", "Necro22", "Ancient18", "Goblin24")
V3_SNAP_FILE = THIS_DIR / "data" / "snapshots_multi_v3.json"
PLAYER1_SNAP_FILE = THIS_DIR / "data" / "snapshots_player1_v2.json"
EARLY_SNAP_FILE = THIS_DIR / "data" / "snapshots_early_v1.json"


def detect_schedule_camps(
    keys: List[str],
    snapshots: Optional[Dict[str, dict]] = None,
) -> Tuple[Tuple[str, ...], Tuple[str, ...], Tuple[str, ...]]:
    """Auto-detect `(pve_8_camps, core_6_camps, mirror_2_camps)` from snapshot keys/metadata."""
    camps_present = set()
    for k in keys:
        _, cp = _snap_kind_camp(k, snapshots)
        if cp:
            camps_present.add(cp)
    if any(c in camps_present for c in EARLY_8_CAMPS):
        return EARLY_8_CAMPS, EARLY_8_CAMPS, ()
    if "Noble19" in camps_present or "Barbarian18" in camps_present or "Southern19" in camps_present:
        return GEN71_8_CAMPS, GEN71_CORE_6_CAMPS, GEN71_MIRROR_CAMPS
    return ALL_8_CAMPS, CORE_6_CAMPS, FORMAL_MIRROR_CAMPS


def _snap_kind_camp(snap_key: str, snapshots: Optional[Dict[str, dict]] = None) -> Tuple[str, str]:
    if snapshots is not None and snap_key in snapshots:
        s = snapshots[snap_key]
        return str(s.get("kind", "")), str(s.get("camp", ""))
    parts = snap_key.split("_")
    if len(parts) >= 3 and parts[2] == "S":
        return parts[0], parts[1] + "_S"
    if len(parts) >= 2:
        return parts[0], parts[1]
    return "", ""


def filter_formal_schedule_keys(
    keys: List[str],
    snapshots: Optional[Dict[str, dict]] = None,
    mirror_camps: Optional[Tuple[str, ...]] = None,
    pve_camps: Optional[Tuple[str, ...]] = None,
    assert_complete: bool = False,
) -> List[str]:
    """Select formal schedule keys strictly by kind+camp whitelist (2 Mirrors + 8 Champ + 8 Scourge)."""
    det_pve, _, det_mir = detect_schedule_camps(keys, snapshots)
    if mirror_camps is None:
        mirror_camps = det_mir
    if pve_camps is None:
        pve_camps = det_pve
    m_set = set(mirror_camps)
    p_set = set(pve_camps)
    out: List[str] = []
    seen_m = set()
    seen_c = set()
    seen_s = set()
    for k in keys:
        kd, cp = _snap_kind_camp(k, snapshots)
        if kd == "mirror":
            if cp in m_set:
                out.append(k)
                seen_m.add(cp)
        elif kd == "champ":
            if cp in p_set:
                out.append(k)
                seen_c.add(cp)
        elif kd == "scourge":
            if cp in p_set:
                out.append(k)
                seen_s.add(cp)
    if assert_complete:
        if seen_m != m_set:
            raise RuntimeError(f"Formal schedule mirror camps mismatch: got {sorted(seen_m)}, expected {sorted(m_set)}")
        if seen_c != p_set:
            raise RuntimeError(f"Formal schedule champ camps mismatch: got {sorted(seen_c)}, expected {sorted(p_set)}")
        if seen_s != p_set:
            raise RuntimeError(f"Formal schedule scourge camps mismatch: got {sorted(seen_s)}, expected {sorted(p_set)}")
    return out

# Global per-worker cache so large snapshot dicts are loaded once per worker process
_WORKER_SNAPS: Dict[str, dict] = {}


def _init_worker(snap_path_arg):
    global _WORKER_SNAPS
    _WORKER_SNAPS = {}
    paths = [snap_path_arg] if isinstance(snap_path_arg, str) else list(snap_path_arg)
    for sp in paths:
        data = json.loads(pathlib.Path(sp).read_text("utf-8"))
        _WORKER_SNAPS.update(data["snapshots"])
    first_snap = next(iter(_WORKER_SNAPS.values()))
    hb = HeadlessBattle(first_snap, rng_seed=12345)
    vp = VanillaReforgedPolicy()
    hb.run_battle(vp, vp, max_rounds=2)


def _make_policy(
    kind: str,
    params: Optional[Dict[str, float]],
    strict_frozen: bool = False,
    policy_version: str = POLICY_SCHEMA_VERSION,
):
    if kind == "vanilla":
        return VanillaReforgedPolicy()
    return CrownJewelsAutopilotPolicy(params, strict_frozen=strict_frozen, policy_version=policy_version)


def _invert_away_result(raw: dict) -> dict:
    """Invert a Home battle result (`Opp` on Left vs `Cand` on Right) into `Cand`'s perspective (`Away`)."""
    won_away = 1.0 - float(raw["won"])
    leg_won_away = 1.0 - float(raw.get("legacy_won", raw["won"]))
    nat_w_away = int(raw.get("nat_loss", 1 if (raw.get("timed_out", 0) == 0 and raw["won"] <= 0.01) else 0))
    nat_l_away = int(raw.get("nat_win", 1 if (raw.get("timed_out", 0) == 0 and raw["won"] >= 0.99) else 0))
    out = dict(raw)
    out["won"] = won_away
    out["legacy_won"] = leg_won_away
    out["nat_win"] = nat_w_away
    out["nat_loss"] = nat_l_away
    out["draw"] = int(raw.get("draw", 0))
    out["timed_out"] = int(raw.get("timed_out", 0))
    out["win_rounds"] = raw["rounds"] if nat_w_away == 1 else None
    for pk, ek in (
        ("p_init_start", "e_init_start"),
        ("p_alive", "e_alive"),
        ("p_dead", "e_killed"),
        ("core_dead", "e_core_dead"),
        ("p_hp_frac", "e_hp_frac"),
        ("p_vital_frac", "e_vital_frac"),
        ("p_extra_spawned", "e_extra_spawned"),
        ("p_extra_killed", "e_extra_killed"),
        ("p_dmg", "e_dmg"),
        ("p_hp_dmg", "e_hp_dmg"),
        ("p_arm_dmg", "e_arm_dmg"),
        ("p_actual", "e_actual"),
        ("p_pole", "e_pole"),
        ("p_bolt", "e_bolt"),
        ("p_bow", "e_bow"),
        ("p_sw", "e_sw"),
        ("p_split_sh", "e_split_sh"),
        ("p_ff", "e_ff"),
        ("p_aoe_ff", "e_aoe_ff"),
        ("p_div_ff", "e_div_ff"),
        ("p_waits", "e_waits"),
    ):
        if pk in raw and ek in raw:
            out[pk] = raw[ek]
            out[ek] = raw[pk]
    return out


JobSpec = Tuple[
    str,  # snap_key
    int,  # rng_seed
    str,  # p_kind
    Optional[Dict[str, float]],  # p_params
    str,  # e_kind
    Optional[Dict[str, float]],  # e_params
    int,  # max_rounds
    bool,  # self_play_mode
    bool,  # away_swap
    str,  # tag ("pve" | "sp" | "hof")
    str,  # p_ver
    str,  # e_ver
    bool,  # decay_standoff_vital
]


def _normalize_job(job: tuple) -> JobSpec:
    if len(job) == 10:
        sk, rs, pk, pp, ek, ep, mr, spm, aw, tg = job
        return (sk, rs, pk, pp, ek, ep, mr, spm, aw, tg, POLICY_SCHEMA_VERSION, POLICY_SCHEMA_VERSION, False)
    return job  # type: ignore[return-value]


def _run_single_job(job: tuple) -> dict:
    (
        snap_key,
        rng_seed,
        p_kind,
        p_params,
        e_kind,
        e_params,
        max_rounds,
        self_play_mode,
        away_swap,
        tag,
        p_ver,
        e_ver,
        decay_standoff_vital,
    ) = _normalize_job(job)
    snap = _WORKER_SNAPS[snap_key]
    hb = HeadlessBattle(snap, rng_seed=rng_seed)
    p_frozen = p_ver.lower() in FROZEN_POLICY_VERSIONS
    e_frozen = e_ver.lower() in FROZEN_POLICY_VERSIONS
    p_pol = _make_policy(p_kind, p_params, strict_frozen=p_frozen, policy_version=p_ver)
    e_pol = _make_policy(e_kind, e_params, strict_frozen=e_frozen, policy_version=e_ver)
    if away_swap:
        raw = hb.run_battle(
            e_pol, p_pol, max_rounds=max_rounds, self_play_mode=self_play_mode, decay_standoff_vital=decay_standoff_vital
        )
        res = _invert_away_result(raw)
    else:
        res = hb.run_battle(
            p_pol, e_pol, max_rounds=max_rounds, self_play_mode=self_play_mode, decay_standoff_vital=decay_standoff_vital
        )
    res["league_tag"] = tag
    res["away"] = away_swap
    return res


def _primary_noble_camp(rows: List[dict]) -> str:
    for nc in ("Noble19", "Noble17", "Noble18", "Noble20"):
        for r in rows:
            if r.get("camp") == nc:
                return nc
    return "Noble19"


def summarize_results(
    rows: List[dict],
    kind_filter: Optional[str] = None,
    camp_filter: Optional[str] = None,
    camps_subset: Optional[Tuple[str, ...]] = None,
    tag_filter: Optional[str] = None,
) -> dict:
    sub = [
        r for r in rows
        if (kind_filter is None or r["kind"] == kind_filter)
        and (camp_filter is None or r.get("camp", "Noble17") == camp_filter)
        and (camps_subset is None or r.get("camp", "Noble17") in camps_subset)
        and (tag_filter is None or r.get("league_tag", "pve") == tag_filter)
    ]
    n = max(1, len(sub))
    hills = [r for r in sub if r["terrain"] in ("hills", "mountain_camp", "hills_desert", "hills_snow")]
    plains = [r for r in sub if r["terrain"] in ("plains", "desert", "snow")]
    wins = [r for r in sub if r["won"] >= 0.99 and r.get("win_rounds") is not None]
    nh = max(1, len(hills))
    np_ = max(1, len(plains))
    win_rate = sum(float(r["won"]) for r in sub) / n
    legacy_win_rate = sum(float(r.get("legacy_won", r["won"])) for r in sub) / n
    nat_win_rate = sum(int(r.get("nat_win", 1 if (r["timed_out"] == 0 and r["won"] >= 0.99) else 0)) for r in sub) / n
    nat_loss_rate = sum(int(r.get("nat_loss", 1 if (r["timed_out"] == 0 and r["won"] <= 0.01) else 0)) for r in sub) / n
    draw_rate = sum(int(r.get("draw", 0)) for r in sub) / n
    avg_rounds = sum(r["rounds"] for r in sub) / n
    win_rounds = (sum(r["win_rounds"] for r in wins) / len(wins)) if wins else avg_rounds
    eff_rounds = win_rate * win_rounds + (1.0 - win_rate) * avg_rounds
    return {
        "n": len(sub),
        "win_rate": win_rate,
        "legacy_win_rate": legacy_win_rate,
        "nat_win_rate": nat_win_rate,
        "nat_loss_rate": nat_loss_rate,
        "draw_rate": draw_rate,
        "hills_win_rate": sum(float(r["won"]) for r in hills) / nh if hills else 0.0,
        "plains_win_rate": sum(float(r["won"]) for r in plains) / np_ if plains else 0.0,
        "legacy_hills_win_rate": sum(float(r.get("legacy_won", r["won"])) for r in hills) / nh if hills else 0.0,
        "legacy_plains_win_rate": sum(float(r.get("legacy_won", r["won"])) for r in plains) / np_ if plains else 0.0,
        "timeout_rate": sum(r["timed_out"] for r in sub) / n,
        "standoff_timeout_rate": sum(1 for r in sub if r["timed_out"] and float(r.get("standoff_k", 0.0)) > 0.0) / n,
        "active_timeout_rate": sum(1 for r in sub if r["timed_out"] and float(r.get("standoff_k", 0.0)) <= 0.0) / n,
        "rounds": avg_rounds,
        "win_rounds": win_rounds,
        "eff_rounds": eff_rounds,
        "over_r": sum(max(0.0, float(r.get("over_r", r["rounds"] - r.get("r_nat", r["rounds"])))) for r in sub) / n,
        "p_time": sum(r.get("p_time", 0.0) for r in sub) / n,
        "p_standoff": sum(r.get("p_standoff", 0.0) for r in sub) / n,
        "standoff_k": sum(r.get("standoff_k", 0.0) for r in sub) / n,
        "p_init_start": sum(r.get("p_init_start", r["p_alive"] + r["p_dead"]) for r in sub) / n,
        "e_init_start": sum(r.get("e_init_start", r["e_alive"] + r["e_killed"]) for r in sub) / n,
        "p_alive": sum(r["p_alive"] for r in sub) / n,
        "e_alive": sum(r["e_alive"] for r in sub) / n,
        "p_dead": sum(r["p_dead"] for r in sub) / n,
        "core_dead": sum(r.get("core_dead", r["p_dead"]) for r in sub) / n,
        "p_hp_frac": sum(r.get("p_hp_frac", 0.0) for r in sub) / n,
        "e_hp_frac": sum(r.get("e_hp_frac", 0.0) for r in sub) / n,
        "e_hp_frac_all": sum(r.get("e_hp_frac_all", r.get("e_hp_frac", 0.0)) for r in sub) / n,
        "p_vital_frac": sum(r.get("p_vital_frac", r.get("p_hp_frac", 0.0)) for r in sub) / n,
        "e_vital_frac": sum(r.get("e_vital_frac", r.get("e_hp_frac", 0.0)) for r in sub) / n,
        "e_killed": sum(r["e_killed"] for r in sub) / n,
        "e_killed_all": sum(r.get("e_killed_all", r["e_killed"]) for r in sub) / n,
        "e_extra_spawned": sum(r.get("e_extra_spawned", 0) for r in sub) / n,
        "e_extra_killed": sum(r.get("e_extra_killed", 0) for r in sub) / n,
        "p_extra_spawned": sum(r.get("p_extra_spawned", 0) for r in sub) / n,
        "p_extra_killed": sum(r.get("p_extra_killed", 0) for r in sub) / n,
        "chief_rate": sum(r["chief_alive"] for r in sub) / n,
        "chief_hits": sum(r["chief_hits"] for r in sub) / n,
        "p_dmg": sum(r["p_dmg"] for r in sub) / n,
        "e_dmg": sum(r["e_dmg"] for r in sub) / n,
        "p_actual": sum(r["p_actual"] for r in sub) / n,
        "e_actual": sum(r["e_actual"] for r in sub) / n,
        "p_pole": sum(r["p_pole"] for r in sub) / n,
        "e_pole": sum(r["e_pole"] for r in sub) / n,
        "p_bolt": sum(r["p_bolt"] for r in sub) / n,
        "e_bolt": sum(r["e_bolt"] for r in sub) / n,
        "p_sw": sum(r["p_sw"] for r in sub) / n,
        "e_sw": sum(r["e_sw"] for r in sub) / n,
        "p_split_sh": sum(r.get("p_split_sh", 0) for r in sub) / n,
        "p_ff": sum(r["p_ff"] for r in sub) / n,
        "p_aoe_ff": sum(r.get("p_aoe_ff", 0) for r in sub) / n,
        "p_div_ff": sum(r.get("p_div_ff", r["p_ff"]) for r in sub) / n,
        "e_ff": sum(r["e_ff"] for r in sub) / n,
        "p_ce": sum(r.get("p_ce", 0) for r in sub) / n,
        "p_curse": sum(r.get("p_curse", 0) for r in sub) / n,
        "p_cshot": sum(r.get("p_cshot", 0) for r in sub) / n,
        "p_raise": sum(r.get("p_raise", 0) for r in sub) / n,
        "p_pet_rel": sum(r.get("p_pet_rel", 0) for r in sub) / n,
        "p_reforge": sum(r.get("p_reforge", 0) for r in sub) / n,
        "p_waits": sum(r.get("p_waits", 0) for r in sub) / n,
    }


# ----------------------------------------------------------------------
# Legacy Gen 64 Objective Functions (preserved for side-by-side audit)
# ----------------------------------------------------------------------
def legacy_mir_gate_score(mir: dict) -> float:
    return (
        mir.get("legacy_win_rate", mir["win_rate"]) * 100.0
        + (mir["p_alive"] - mir["e_alive"]) * 2.4
        + (mir["p_vital_frac"] - mir["e_vital_frac"]) * 14.0
        - mir["p_time"]
        - mir["p_standoff"]
        - 12.0 * mir["timeout_rate"]
        - 8.0 * mir["p_aoe_ff"]
        - 2.5 * mir["p_div_ff"]
    )


def legacy_selfplay_gate_score(sp: dict) -> float:
    return (
        sp.get("legacy_win_rate", sp["win_rate"]) * 100.0
        + (sp["p_alive"] - sp["e_alive"]) * 2.4
        + (sp["p_vital_frac"] - sp["e_vital_frac"]) * 18.0
        - 0.25 * sp["p_time"]
        - sp["p_standoff"]
        - 8.0 * sp["timeout_rate"]
        - 8.0 * sp["p_aoe_ff"]
        - 2.5 * sp["p_div_ff"]
    )


def legacy_undead_gate_score(g: dict) -> float:
    ek = g.get("e_killed_all", g["e_killed"])
    ehp = g.get("e_hp_frac_all", g["e_hp_frac"])
    pl_w = g.get("legacy_plains_win_rate", g["plains_win_rate"])
    hi_w = g.get("legacy_hills_win_rate", g["hills_win_rate"])
    return (
        g.get("legacy_win_rate", g["win_rate"]) * 100.0
        + 10.0 * min(pl_w, hi_w)
        + (ek * 1.9 - g["core_dead"] * 3.8)
        + (g["p_hp_frac"] - ehp) * 14.0
        + g["chief_rate"] * 14.0
        - g["chief_hits"] * 0.45
        - g["p_time"]
        - g["p_standoff"]
        - 12.0 * g["timeout_rate"]
        - 8.0 * g["p_aoe_ff"]
        - 2.5 * g["p_div_ff"]
    )


# ----------------------------------------------------------------------
# Gen 65 Objective Functions:
#   1) Primary: Fixed-schedule match outcome on comparable [0, 100] scale
#      (SP/HoF timeout = 0.5 each; PvE timeout = 0.0 unfinished).
#   2) Secondary: Persistent casualties & initial-roster endgame state
#      (zero bonus for farming summoned/raised enemies!).
#   3) Tertiary: Normal completion round tempo (only breaks close ties).
#   4) Hard Gates: Timeout-rate non-regression + FoW + Squirrel P99.
# ----------------------------------------------------------------------
def mir_gate_score(mir: dict) -> float:
    """Gen 65 Mirror sub-score (comparable [0, 100] match primary + net persistent survival secondary + tempo tertiary)."""
    team_sz = max(1.0, float(mir.get("p_init_start", 17.0)))
    match_pts = mir["win_rate"] * 100.0
    cas_pts = (
        ((mir["p_alive"] - mir["e_alive"]) / team_sz) * 18.0
        + (mir["p_vital_frac"] - mir["e_vital_frac"]) * 4.0
        - 2.5 * mir["p_aoe_ff"]
        - 0.8 * mir["p_div_ff"]
    )
    tempo_pts = -0.06 * mir.get("over_r", 0.0)
    return match_pts + cas_pts + tempo_pts


def selfplay_gate_score(sp: dict) -> float:
    """Gen 65 Home+Away Symmetric Self-Play / HoF sub-score (same [0, 100] match scale; timeout = 0.5)."""
    return mir_gate_score(sp)


def undead_gate_score(g: dict) -> float:
    """Gen 65 Champion / Scourge PvE sub-score (initial-roster anchored, Mentor & persistent casualty priority)."""
    match_pts = g["win_rate"] * 100.0
    cas_pts = (
        (g["chief_rate"] - 1.0) * 14.0
        - g["core_dead"] * 2.2
        + (g["p_vital_frac"] - g["e_vital_frac"]) * 5.0
        + 3.0 * min(g["plains_win_rate"], g["hills_win_rate"])
        - 2.5 * g["p_aoe_ff"]
        - 0.8 * g["p_div_ff"]
    )
    tempo_pts = -0.06 * g.get("over_r", 0.0)
    return match_pts + cas_pts + tempo_pts


def build_pve_jobs(
    snap_keys: List[str],
    rollouts: int,
    policy_kind: str,
    params: Optional[Dict[str, float]],
    base_seed_offset: int = 0,
    policy_version: str = POLICY_SCHEMA_VERSION,
    decay_standoff_vital: bool = False,
    mirror_camps: Optional[Tuple[str, ...]] = None,
    pve_camps: Optional[Tuple[str, ...]] = None,
    bypass_formal_filter: bool = False,
) -> List[JobSpec]:
    jobs: List[JobSpec] = []
    filtered_keys = (
        list(snap_keys)
        if bypass_formal_filter
        else filter_formal_schedule_keys(snap_keys, mirror_camps=mirror_camps, pve_camps=pve_camps, assert_complete=False)
    )
    for k in filtered_keys:
        kd, _ = _snap_kind_camp(k)
        max_r = 40 if kd == "mirror" else 32
        for r in range(rollouts):
            rng_s = zlib.crc32(f"{k}:{r}:{base_seed_offset}".encode("utf-8")) & 0x7FFFFFFF
            jobs.append(
                (
                    k, rng_s, policy_kind, params, "vanilla", None, max_r,
                    False, False, "pve", policy_version, "vanilla_rf_0.9.3", decay_standoff_vital,
                )
            )
    return jobs


def build_mixed_league_jobs(
    split_keys: List[str],
    rollouts: int,
    cand_params: Dict[str, float],
    best_params: Dict[str, float],
    hof_anchors: List[Tuple[str, str, Optional[Dict[str, float]], str]],
    base_seed_offset: int = 0,
    cand_version: str = POLICY_SCHEMA_VERSION,
    best_version: str = POLICY_SCHEMA_VERSION,
    decay_standoff_vital: bool = False,
    mirror_camps: Optional[Tuple[str, ...]] = None,
    pve_camps: Optional[Tuple[str, ...]] = None,
) -> List[JobSpec]:
    """Build exact 70% PvE + 20% Home/Away Self-Play vs Best + 10% Home/Away HoF League jobs (whitelist-filtered mirrors)."""
    det_pve, _, det_mir = detect_schedule_camps(split_keys)
    eff_mir = det_mir if mirror_camps is None else mirror_camps
    eff_pve = det_pve if pve_camps is None else pve_camps
    formal_keys = filter_formal_schedule_keys(split_keys, mirror_camps=eff_mir, pve_camps=eff_pve, assert_complete=False)
    jobs = build_pve_jobs(
        formal_keys, rollouts, "crown", cand_params,
        base_seed_offset=base_seed_offset, policy_version=cand_version,
        decay_standoff_vital=decay_standoff_vital, mirror_camps=eff_mir, pve_camps=eff_pve,
    )
    m_set = set(eff_mir)
    mirror_keys = [k for k in formal_keys if _snap_kind_camp(k)[0] == "mirror" and _snap_kind_camp(k)[1] in m_set]
    sp_rollouts = max(1, rollouts // 2)
    hof_rollouts = max(1, rollouts // 4)

    # 20% Self-Play Layer: exact Home + Away pairs on identical `(Camp, Seed, rng_seed)` vs Reference!
    for k in mirror_keys:
        for r in range(sp_rollouts):
            rng_s = zlib.crc32(f"sp:{k}:{r}:{base_seed_offset}".encode("utf-8")) & 0x7FFFFFFF
            jobs.append((k, rng_s, "crown", cand_params, "crown", best_params, 40, True, False, "sp", cand_version, best_version, decay_standoff_vital))
            jobs.append((k, rng_s, "crown", cand_params, "crown", best_params, 40, True, True, "sp", cand_version, best_version, decay_standoff_vital))

    # 10% Hall-of-Fame Layer: Home + Away pairs vs frozen `{VanillaReforged, Gen60_Anchor, Gen63_Anchor}`!
    for entry in hof_anchors:
        hof_name, hof_kind, hof_p = entry[0], entry[1], entry[2]
        hof_ver = entry[3] if len(entry) >= 4 else hof_name.lower()
        for k in mirror_keys:
            for r in range(hof_rollouts):
                rng_s = zlib.crc32(f"hof:{hof_name}:{k}:{r}:{base_seed_offset}".encode("utf-8")) & 0x7FFFFFFF
                jobs.append((k, rng_s, "crown", cand_params, hof_kind, hof_p, 40, True, False, "hof", cand_version, hof_ver, decay_standoff_vital))
                jobs.append((k, rng_s, "crown", cand_params, hof_kind, hof_p, 40, True, True, "hof", cand_version, hof_ver, decay_standoff_vital))
    return jobs


def _assert_frozen_anchor_clean(name: str, policy_version: str, params: Optional[Dict[str, float]]):
    if params is None:
        return
    for pfx in _GEN_FORBIDDEN_PREFIXES.get(policy_version.lower(), ()):
        for k, v in params.items():
            if k.startswith(pfx):
                neutral_v = 1.0 if k.endswith("_mult") else (16.0 if k == "g65_asym_tau" else 0.0)
                if abs(float(v) - neutral_v) > 1e-6:
                    raise RuntimeError(f"Frozen HoF anchor {name} ({policy_version}) polluted by {k}={v}!")


def load_hof_anchors() -> List[Tuple[str, str, Optional[Dict[str, float]], str]]:
    """Load strictly frozen Hall-of-Fame anchors with complete parameter tables and verified isolation."""
    if HOF_FROZEN_FILE.exists():
        manifest = json.loads(HOF_FROZEN_FILE.read_text("utf-8"))
        out: List[Tuple[str, str, Optional[Dict[str, float]], str]] = []
        for item in manifest["hof_opponents"]:
            nm = str(item["name"])
            kd = str(item["policy_kind"])
            ver = str(item["policy_version"])
            raw_p = item.get("params")
            fp = freeze_historical_params(raw_p, ver) if raw_p is not None else None
            _assert_frozen_anchor_clean(nm, ver, fp)
            out.append((nm, kd, fp, ver))
        return out

    g60_raw = json.loads(GEN60_ANCHOR_FILE.read_text("utf-8")) if GEN60_ANCHOR_FILE.exists() else {}
    g63_raw = json.loads(GEN63_ANCHOR_FILE.read_text("utf-8")) if GEN63_ANCHOR_FILE.exists() else {}
    g60 = freeze_historical_params(g60_raw, "gen60")
    g63 = freeze_historical_params(g63_raw, "gen63")
    _assert_frozen_anchor_clean("Gen60", "gen60", g60)
    _assert_frozen_anchor_clean("Gen63", "gen63", g63)
    return [
        ("Vanilla", "vanilla", None, "vanilla_rf_0.9.3"),
        ("Gen60", "crown", g60, "gen60"),
        ("Gen63", "crown", g63, "gen63"),
    ]


def load_gen64_anchor() -> Dict[str, float]:
    if GEN64_ANCHOR_FILE.exists():
        p = freeze_historical_params(json.loads(GEN64_ANCHOR_FILE.read_text("utf-8")), "gen64")
    elif BEST_PARAMS_FILE.exists():
        p = freeze_historical_params(json.loads(BEST_PARAMS_FILE.read_text("utf-8")), "gen64")
    else:
        p = freeze_historical_params(DEFAULT_CROWN_PARAMS, "gen64")
    _assert_frozen_anchor_clean("Gen64", "gen64", p)
    return p


def load_gen65_anchor() -> Dict[str, float]:
    """Load strictly frozen Gen 65 (6ccbaba) anchor with all Gen 66+ switches neutral/disabled."""
    if GEN65_ANCHOR_FILE.exists():
        p = freeze_historical_params(json.loads(GEN65_ANCHOR_FILE.read_text("utf-8")), "gen65")
    elif BEST_PARAMS_FILE.exists():
        p = freeze_historical_params(json.loads(BEST_PARAMS_FILE.read_text("utf-8")), "gen65")
    else:
        p = freeze_historical_params(DEFAULT_CROWN_PARAMS, "gen65")
    _assert_frozen_anchor_clean("Gen65", "gen65", p)
    return p


def load_gen70_anchor() -> Dict[str, float]:
    """Load strictly frozen Gen 70 (d600614) anchor with all Gen 71+ switches neutral/disabled."""
    if GEN70_ANCHOR_FILE.exists():
        p = freeze_historical_params(json.loads(GEN70_ANCHOR_FILE.read_text("utf-8")), "gen70")
    elif BEST_PARAMS_FILE.exists():
        p = freeze_historical_params(json.loads(BEST_PARAMS_FILE.read_text("utf-8")), "gen70")
    else:
        p = freeze_historical_params(DEFAULT_CROWN_PARAMS, "gen70")
    _assert_frozen_anchor_clean("Gen70", "gen70", p)
    return p


def load_gen74_anchor() -> Dict[str, float]:
    """Load strictly frozen Gen 74 (`g73_smart_break_free = 3.0`) anchor with all Gen 75+ switches disabled."""
    if GEN74_ANCHOR_FILE.exists():
        p = freeze_historical_params(json.loads(GEN74_ANCHOR_FILE.read_text("utf-8")), "gen74")
    else:
        p = freeze_historical_params(DEFAULT_CROWN_PARAMS, "gen74")
    _assert_frozen_anchor_clean("Gen74", "gen74", p)
    return p


def load_gen75_anchor() -> Dict[str, float]:
    """Load strictly frozen Gen 75 (`g73_smart_break_free = 3.0`, `g75_zero_action_recover = 4.0`) anchor."""
    if GEN75_ANCHOR_FILE.exists():
        p = freeze_historical_params(json.loads(GEN75_ANCHOR_FILE.read_text("utf-8")), "gen75")
    else:
        p = freeze_historical_params(DEFAULT_CROWN_PARAMS, "gen75")
    _assert_frozen_anchor_clean("Gen75", "gen75", p)
    return p


def _rows_schedule_camps(rows: List[dict]) -> Tuple[Tuple[str, ...], Tuple[str, ...], Tuple[str, ...]]:
    camps_present = {str(r.get("camp", "")) for r in rows}
    if "Noble19" in camps_present or "Barbarian18" in camps_present or "Southern19" in camps_present:
        return GEN71_8_CAMPS, GEN71_CORE_6_CAMPS, GEN71_MIRROR_CAMPS
    return ALL_8_CAMPS, CORE_6_CAMPS, FORMAL_MIRROR_CAMPS


def evaluate_league_metrics(rows: List[dict]) -> dict:
    """Compute Gen 65/71 League Score + Primary Match Score + Secondary Casualty Score + Legacy Gen 64 Score side-by-side."""
    _, core6_camps, mir2_camps = _rows_schedule_camps(rows)
    mir_pve = summarize_results(rows, kind_filter="mirror", tag_filter="pve")
    chp_8c = summarize_results(rows, kind_filter="champ", tag_filter="pve")
    scg_8c = summarize_results(rows, kind_filter="scourge", tag_filter="pve")
    chp_6c = summarize_results(rows, kind_filter="champ", camps_subset=core6_camps, tag_filter="pve")
    scg_6c = summarize_results(rows, kind_filter="scourge", camps_subset=core6_camps, tag_filter="pve")
    mir_2c = summarize_results(rows, kind_filter="mirror", camps_subset=mir2_camps, tag_filter="pve")

    gm_pve = mir_gate_score(mir_pve)
    gc_8c = undead_gate_score(chp_8c)
    gs_8c = undead_gate_score(scg_8c)
    gc_6c = undead_gate_score(chp_6c)
    gs_6c = undead_gate_score(scg_6c)

    pve_score = 0.24 * gm_pve + 0.38 * gc_8c + 0.38 * gs_8c
    core6_obj = (mir_gate_score(mir_2c) + gc_6c + gs_6c) / 3.0

    sp_sum = summarize_results(rows, kind_filter="mirror", tag_filter="sp")
    hof_sum = summarize_results(rows, kind_filter="mirror", tag_filter="hof")
    sp_score = selfplay_gate_score(sp_sum) if sp_sum["n"] > 0 else pve_score
    hof_score = selfplay_gate_score(hof_sum) if hof_sum["n"] > 0 else pve_score

    league_score = 0.70 * pve_score + 0.20 * sp_score + 0.10 * hof_score

    # Pure [0, 100] match-outcome primary score across 70/20/10
    pve_match = (0.24 * mir_pve["win_rate"] + 0.38 * chp_8c["win_rate"] + 0.38 * scg_8c["win_rate"]) * 100.0
    sp_match = (sp_sum["win_rate"] * 100.0) if sp_sum["n"] > 0 else pve_match
    hof_match = (hof_sum["win_rate"] * 100.0) if hof_sum["n"] > 0 else pve_match
    match_primary = 0.70 * pve_match + 0.20 * sp_match + 0.10 * hof_match
    casualty_secondary = league_score - match_primary

    pve_to = 0.24 * mir_pve["timeout_rate"] + 0.38 * chp_8c["timeout_rate"] + 0.38 * scg_8c["timeout_rate"]
    pve_st_to = 0.24 * mir_pve["standoff_timeout_rate"] + 0.38 * chp_8c["standoff_timeout_rate"] + 0.38 * scg_8c["standoff_timeout_rate"]
    pve_act_to = 0.24 * mir_pve["active_timeout_rate"] + 0.38 * chp_8c["active_timeout_rate"] + 0.38 * scg_8c["active_timeout_rate"]

    # Side-by-side Legacy Gen 64 Score
    leg_pve = 0.24 * legacy_mir_gate_score(mir_pve) + 0.38 * legacy_undead_gate_score(chp_8c) + 0.38 * legacy_undead_gate_score(scg_8c)
    leg_sp = legacy_selfplay_gate_score(sp_sum) if sp_sum["n"] > 0 else leg_pve
    leg_hof = legacy_selfplay_gate_score(hof_sum) if hof_sum["n"] > 0 else leg_pve
    legacy_league_score = 0.70 * leg_pve + 0.20 * leg_sp + 0.10 * leg_hof

    return {
        "league_score": league_score,
        "match_primary": match_primary,
        "casualty_secondary": casualty_secondary,
        "pve_match": pve_match,
        "sp_match": sp_match,
        "hof_match": hof_match,
        "pve_timeout_rate": pve_to,
        "pve_standoff_timeout_rate": pve_st_to,
        "pve_active_timeout_rate": pve_act_to,
        "legacy_league_score": legacy_league_score,
        "legacy_pve_score": leg_pve,
        "legacy_sp_score": leg_sp,
        "legacy_hof_score": leg_hof,
        "pve_score": pve_score,
        "core6_obj": core6_obj,
        "sp_score": sp_score,
        "hof_score": hof_score,
        "gm_pve": gm_pve,
        "gc_8c": gc_8c,
        "gs_8c": gs_8c,
        "gc_6c": gc_6c,
        "gs_6c": gs_6c,
        "mir_pve": mir_pve,
        "chp_8c": chp_8c,
        "scg_8c": scg_8c,
        "chp_6c": chp_6c,
        "scg_6c": scg_6c,
        "sp": sp_sum,
        "hof": hof_sum,
    }


def league_pareto_check(cand_m: dict, ref_m: dict) -> Tuple[float, bool]:
    """Gen 65 Hierarchical Pareto & Hard Timeout Gate check across 70% PvE / 20% SP / 10% HoF."""
    d_league = cand_m["league_score"] - ref_m["league_score"]
    d_match = cand_m["match_primary"] - ref_m["match_primary"]
    d_cas = cand_m["casualty_secondary"] - ref_m["casualty_secondary"]
    d_pve = cand_m["pve_score"] - ref_m["pve_score"]
    dm_pve = cand_m["gm_pve"] - ref_m["gm_pve"]
    dc_8c = cand_m["gc_8c"] - ref_m["gc_8c"]
    ds_8c = cand_m["gs_8c"] - ref_m["gs_8c"]
    dc_6c = cand_m["gc_6c"] - ref_m["gc_6c"]
    ds_6c = cand_m["gs_6c"] - ref_m["gs_6c"]
    d_sp = cand_m["sp_score"] - ref_m["sp_score"]
    d_hof = cand_m["hof_score"] - ref_m["hof_score"]
    sp_wr_ok = (cand_m["sp"]["n"] == 0) or (cand_m["sp"]["win_rate"] >= 0.500 - 1e-6)

    # Hard timeout-rate non-regression gates (strictly anchored to reference baseline; >2 pairs on SP / >3 pairs on HoF rejected)
    to_pve_ok = cand_m["pve_timeout_rate"] <= ref_m["pve_timeout_rate"] + 0.020 + 1e-6
    to_sp_ok = (cand_m["sp"]["n"] == 0) or (
        cand_m["sp"]["timeout_rate"] <= ref_m["sp"]["timeout_rate"] + 0.035 + 1e-6
    )
    to_hof_ok = (cand_m["hof"]["n"] == 0) or (
        cand_m["hof"]["timeout_rate"] <= ref_m["hof"]["timeout_rate"] + 0.035 + 1e-6
    )

    # Hierarchical tie-break: if match results are nearly tied (|d_match| <= 0.20), persistent casualty quality must improve
    hierarchy_ok = (d_match > 0.20) or (d_match >= -0.25 and d_cas > 0.0)

    ok = (
        d_league > 0.0
        and hierarchy_ok
        and to_pve_ok
        and to_sp_ok
        and to_hof_ok
        and d_pve >= -0.35
        and dm_pve >= -1.00
        and dc_8c >= -0.80
        and ds_8c >= -0.80
        and dc_6c >= -0.90
        and ds_6c >= -0.90
        and d_sp >= -0.50
        and d_hof >= -0.75
        and sp_wr_ok
    )
    return d_league, ok


def league_strict_release_check(cand_m: dict, ref_m: dict) -> Tuple[float, bool, List[str]]:
    """Gen 66 strict release gate: Pareto OK + total & match_primary strictly improved + all 3 timeout rates non-increasing + no core sub-metric regression."""
    d_league, pareto_ok = league_pareto_check(cand_m, ref_m)
    d_match = cand_m["match_primary"] - ref_m["match_primary"]
    d_pve_to = cand_m["pve_timeout_rate"] - ref_m["pve_timeout_rate"]
    d_sp_to = (cand_m["sp"]["timeout_rate"] - ref_m["sp"]["timeout_rate"]) if cand_m["sp"]["n"] > 0 else 0.0
    d_hof_to = (cand_m["hof"]["timeout_rate"] - ref_m["hof"]["timeout_rate"]) if cand_m["hof"]["n"] > 0 else 0.0
    fails: List[str] = []
    if not pareto_ok:
        fails.append("PARETO_FAIL")
    if d_league <= 0.0:
        fails.append(f"dG65={d_league:+.4f}<=0")
    if d_match <= 0.0:
        fails.append(f"dM={d_match:+.4f}<=0")
    if d_pve_to > 1e-6:
        fails.append(f"dPvETO={d_pve_to*100:+.2f}pp")
    if d_sp_to > 1e-6:
        fails.append(f"dSPTO={d_sp_to*100:+.2f}pp")
    if d_hof_to > 1e-6:
        fails.append(f"dHoFTO={d_hof_to*100:+.2f}pp")
    if cand_m["pve_score"] < ref_m["pve_score"] - 1e-6:
        fails.append(f"dPvE={cand_m['pve_score']-ref_m['pve_score']:+.2f}<0")
    if cand_m["sp"]["n"] > 0 and cand_m["sp"]["win_rate"] < 0.500 - 1e-6:
        fails.append(f"spW={cand_m['sp']['win_rate']*100:.2f}%<50%")
    return d_league, (len(fails) == 0), fails


def league_gen71_release_check(cand_m: dict, ref_m: dict) -> Tuple[float, bool, List[str]]:
    """Gen 71 standoff-aware release gate:
    - Real stalling timeouts (`standoff_k > 0.0`) remain STRICT non-increasing across PvE/SP/HoF.
    - Active zero-standoff combat timeouts (`standoff_k == 0.0`) allow modest tolerance (+1.5pp PvE, +2.5pp SP/HoF).
    - Requires positive dG65, positive dM, non-negative dPvE, spW >= 50.0%, and sub-track Pareto floors.
    """
    d_league = cand_m["league_score"] - ref_m["league_score"]
    d_match = cand_m["match_primary"] - ref_m["match_primary"]
    d_pve_st_to = cand_m["pve_standoff_timeout_rate"] - ref_m["pve_standoff_timeout_rate"]
    d_pve_act_to = cand_m["pve_active_timeout_rate"] - ref_m["pve_active_timeout_rate"]
    d_sp_st_to = (cand_m["sp"]["standoff_timeout_rate"] - ref_m["sp"]["standoff_timeout_rate"]) if cand_m["sp"]["n"] > 0 else 0.0
    d_sp_act_to = (cand_m["sp"]["active_timeout_rate"] - ref_m["sp"]["active_timeout_rate"]) if cand_m["sp"]["n"] > 0 else 0.0
    d_hof_st_to = (cand_m["hof"]["standoff_timeout_rate"] - ref_m["hof"]["standoff_timeout_rate"]) if cand_m["hof"]["n"] > 0 else 0.0
    d_hof_act_to = (cand_m["hof"]["active_timeout_rate"] - ref_m["hof"]["active_timeout_rate"]) if cand_m["hof"]["n"] > 0 else 0.0
    fails: List[str] = []
    if d_league <= 0.0:
        fails.append(f"dG65={d_league:+.4f}<=0")
    if d_match <= 0.0:
        fails.append(f"dM={d_match:+.4f}<=0")
    if d_pve_st_to > 1e-6:
        fails.append(f"dPvEStTO={d_pve_st_to*100:+.2f}pp")
    if d_sp_st_to > 1e-6:
        fails.append(f"dSPStTO={d_sp_st_to*100:+.2f}pp")
    if d_hof_st_to > 1e-6:
        fails.append(f"dHoFStTO={d_hof_st_to*100:+.2f}pp")
    if d_pve_act_to > 0.015 + 1e-6:
        fails.append(f"dPvEActTO={d_pve_act_to*100:+.2f}pp")
    if d_sp_act_to > 0.025 + 1e-6:
        fails.append(f"dSPActTO={d_sp_act_to*100:+.2f}pp")
    if d_hof_act_to > 0.025 + 1e-6:
        fails.append(f"dHoFActTO={d_hof_act_to*100:+.2f}pp")
    if cand_m["pve_score"] < ref_m["pve_score"] - 1e-6:
        fails.append(f"dPvE={cand_m['pve_score']-ref_m['pve_score']:+.2f}<0")
    if cand_m["gm_pve"] < ref_m["gm_pve"] - 1.00 - 1e-6:
        fails.append(f"dMir={cand_m['gm_pve']-ref_m['gm_pve']:+.2f}")
    if cand_m["gc_8c"] < ref_m["gc_8c"] - 0.80 - 1e-6:
        fails.append(f"dChp={cand_m['gc_8c']-ref_m['gc_8c']:+.2f}")
    if cand_m["gs_8c"] < ref_m["gs_8c"] - 0.80 - 1e-6:
        fails.append(f"dScg={cand_m['gs_8c']-ref_m['gs_8c']:+.2f}")
    if cand_m["sp"]["n"] > 0 and cand_m["sp"]["win_rate"] < 0.500 - 1e-6:
        fails.append(f"spW={cand_m['sp']['win_rate']*100:.2f}%<50%")
    if cand_m["sp_score"] < ref_m["sp_score"] - 0.50 - 1e-6:
        fails.append(f"dSP={cand_m['sp_score']-ref_m['sp_score']:+.2f}")
    if cand_m["hof_score"] < ref_m["hof_score"] - 0.75 - 1e-6:
        fails.append(f"dHoF={cand_m['hof_score']-ref_m['hof_score']:+.2f}")
    return d_league, (len(fails) == 0), fails


def multi_camp_breakdown_str(rows: List[dict]) -> str:
    pve_rows = [r for r in rows if r.get("league_tag", "pve") == "pve"]
    all8_camps, core6_camps, mir2_camps = _rows_schedule_camps(pve_rows)
    lines = []
    m_parts = []
    seen_m = [mc for mc in mir2_camps]
    for extra_mc in MIRROR_3_CAMPS:
        if extra_mc not in seen_m and any(r["kind"] == "mirror" and r.get("camp") == extra_mc for r in pve_rows):
            seen_m.append(extra_mc)
    for mc in seen_m:
        mg = summarize_results(pve_rows, kind_filter="mirror", camp_filter=mc)
        if mg["n"] > 0:
            m_parts.append(f"{mc[:3]}={mg['win_rate']*100:5.1f}%(Alv={mg['p_alive']:.1f}v{mg['e_alive']:.1f},R={mg['rounds']:.1f})")
    if m_parts:
        lines.append(f"  Mir{len(m_parts)}C(PvE): " + " | ".join(m_parts))

    for k_lbl, k_id in (("Chp8C", "champ"), ("Scg8C", "scourge")):
        all_g = summarize_results(pve_rows, kind_filter=k_id)
        if all_g["n"] == 0:
            continue
        c6_g = summarize_results(pve_rows, kind_filter=k_id, camps_subset=core6_camps)
        parts = []
        for c in all8_camps:
            cg = summarize_results(pve_rows, kind_filter=k_id, camp_filter=c)
            if cg["n"] > 0:
                parts.append(f"{c[:3]}={cg['win_rate']*100:4.0f}%(K{cg['e_killed']:.1f})")
        lines.append(
            f"  {k_lbl}[{all_g['n']}]: W={all_g['win_rate']*100:5.1f}%(6C={c6_g['win_rate']*100:4.1f}%) "
            f"K={all_g['e_killed']:.1f} CD={all_g['core_dead']:.2f} Chf={all_g['chief_rate']*100:3.0f}% "
            f"R={all_g['rounds']:.1f} Pt={all_g['p_time']:.2f} | " + " ".join(parts)
        )
    return "\n".join(lines)


def print_league_summary(label: str, m: dict, elapsed: float = 0.0, ref_m: Optional[dict] = None, rows: Optional[List[dict]] = None):
    hdr = (
        f"{label:<24} | G65={m['league_score']:7.4f}(M={m['match_primary']:6.4f},C={m['casualty_secondary']:+6.4f}) "
        f"Leg64={m['legacy_league_score']:6.2f} "
        f"[PvE70={m['pve_score']:5.2f}(TO={m['pve_timeout_rate']*100:4.2f}%) "
        f"SP20={m['sp_score']:5.2f}(W={m['sp']['win_rate']*100:5.2f}%,TO={m['sp']['timeout_rate']*100:4.2f}%) "
        f"HoF10={m['hof_score']:5.2f}(W={m['hof']['win_rate']*100:5.2f}%,TO={m['hof']['timeout_rate']*100:4.2f}%)]"
    )
    if ref_m is not None:
        dl, ok = league_pareto_check(m, ref_m)
        _, strict_ok, s_fails = league_strict_release_check(m, ref_m)
        ptag = "STRICT_OK" if strict_ok else ("PARETO_OK" if ok else "PARETO_FAIL")
        d_leg = m["legacy_league_score"] - ref_m["legacy_league_score"]
        hdr += (
            f" | dG65={dl:+6.4f}(dM={m['match_primary']-ref_m['match_primary']:+6.4f},dC={m['casualty_secondary']-ref_m['casualty_secondary']:+6.4f},dLeg={d_leg:+5.2f} | "
            f"dPvE={m['pve_score']-ref_m['pve_score']:+5.2f} dChp={m['gc_8c']-ref_m['gc_8c']:+5.2f} "
            f"dScg={m['gs_8c']-ref_m['gs_8c']:+5.2f} dSP={m['sp_score']-ref_m['sp_score']:+5.2f} "
            f"dHoF={m['hof_score']-ref_m['hof_score']:+5.2f}) {ptag}"
        )
        if ok and not strict_ok:
            hdr += f"[{','.join(s_fails)}]"
    out = f"{hdr} ({elapsed:.2f}s)"
    if rows is not None:
        extra = multi_camp_breakdown_str(rows)
        if extra:
            out += f"\n{extra}"
    print(out, flush=True)


def _build_three_track_job_slices(
    ka: List[str],
    kb: List[str],
    kc: List[str],
    rollouts: int,
    cand_params: Dict[str, float],
    anchor_params: Dict[str, float],
    hof_anchors: List[Tuple[str, str, Optional[Dict[str, float]], str]],
    s_off: int = 0,
    cand_ver: str = POLICY_SCHEMA_VERSION,
    anc_ver: str = "gen75",
    decay_flag: bool = False,
) -> Tuple[List[JobSpec], int, int, int]:
    jobs_a = build_mixed_league_jobs(
        ka, rollouts, cand_params, anchor_params, hof_anchors,
        base_seed_offset=s_off, cand_version=cand_ver, best_version=anc_ver, decay_standoff_vital=decay_flag,
    )
    jobs_b = build_pve_jobs(
        kb, rollouts, "crown", cand_params,
        base_seed_offset=s_off, policy_version=cand_ver, decay_standoff_vital=decay_flag, bypass_formal_filter=True,
    )
    jobs_c = build_pve_jobs(
        kc, rollouts, "crown", cand_params,
        base_seed_offset=s_off, policy_version=cand_ver, decay_standoff_vital=decay_flag, bypass_formal_filter=True,
    )
    return jobs_a + jobs_b + jobs_c, len(jobs_a), len(jobs_b), len(jobs_c)


def _summarize_three_track_rows(all_rows: List[dict], na: int, nb: int, nc: int, cache_hits: int = 0, cache_misses: int = 0) -> dict:
    ra = all_rows[:na]
    rb = all_rows[na : na + nb]
    rc = all_rows[na + nb :]
    ma = evaluate_league_metrics(ra)
    gb = summarize_results(rb)
    sb = undead_gate_score(gb)
    gc = summarize_results(rc)
    sc = undead_gate_score(gc)
    t3 = 0.55 * ma["league_score"] + 0.20 * sb + 0.25 * sc
    return {
        "t3": t3,
        "ma": ma,
        "gb": gb,
        "sb": sb,
        "gc": gc,
        "sc": sc,
        "ra": ra,
        "rb": rb,
        "rc": rc,
        "n_jobs": na + nb + nc,
        "cache_hits": cache_hits,
        "cache_misses": cache_misses,
    }


def eval_three_track_once(
    pool: concurrent.futures.Executor,
    mcache: MatchResultCache,
    ka: List[str],
    kb: List[str],
    kc: List[str],
    rollouts: int,
    cand_params: Dict[str, float],
    anchor_params: Dict[str, float],
    hof_anchors: List[Tuple[str, str, Optional[Dict[str, float]], str]],
    s_off: int = 0,
    cand_ver: str = POLICY_SCHEMA_VERSION,
    anc_ver: str = "gen75",
    decay_flag: bool = False,
) -> dict:
    """Evaluate one parameter dict on Three-Track (55% Track A + 20% Track B + 25% Track C) in one batched pool dispatch."""
    jobs_all, na, nb, nc = _build_three_track_job_slices(
        ka, kb, kc, rollouts, cand_params, anchor_params, hof_anchors,
        s_off=s_off, cand_ver=cand_ver, anc_ver=anc_ver, decay_flag=decay_flag,
    )
    all_rows = mcache.execute_jobs(pool, jobs_all, chunksize=1)
    return _summarize_three_track_rows(all_rows, na, nb, nc, cache_hits=mcache.last_hits, cache_misses=mcache.last_misses)


def screen_candidates_two_stage(
    pool: concurrent.futures.Executor,
    mcache: MatchResultCache,
    candidates: List[Tuple[str, Dict[str, float]]],
    ka: List[str],
    kb: List[str],
    kc: List[str],
    anchor_params: Dict[str, float],
    hof_anchors: List[Tuple[str, str, Optional[Dict[str, float]], str]],
    stage1_rollouts: int = 2,
    stage2_rollouts: int = 8,
    top_k: int = 3,
    s_off: int = 0,
    anc_ver: str = "gen75",
    decay_flag: bool = False,
) -> dict:
    """Two-stage cache-reusing early-stopping three-track screening (`r=2 -> r=8`).

    Batches all Stage-1 jobs into a single dynamic pool dispatch (`chunksize=1`) to eliminate
    inter-candidate straggler tails, then promotes Top-K candidates to Stage-2 (`r=8`) with
    100% cache hit reuse on all Stage-1 seeds.
    """
    t0 = time.perf_counter()
    r1 = max(1, min(stage1_rollouts, stage2_rollouts))
    r2 = max(r1, stage2_rollouts)
    k_keep = max(1, min(top_k, len(candidates)))

    # Stage 1: single batched dispatch for anchor + all candidates
    s1_jobs: List[JobSpec] = []
    s1_meta: List[Tuple[str, Optional[Dict[str, float]], int, int, int, int]] = []
    a1_jobs, na1, nb1, nc1 = _build_three_track_job_slices(
        ka, kb, kc, r1, anchor_params, anchor_params, hof_anchors,
        s_off=s_off, cand_ver=anc_ver, anc_ver=anc_ver, decay_flag=decay_flag,
    )
    s1_meta.append(("__anchor__", None, len(s1_jobs), na1, nb1, nc1))
    s1_jobs.extend(a1_jobs)
    for name, c_params in candidates:
        cj, cna, cnb, cnc = _build_three_track_job_slices(
            ka, kb, kc, r1, c_params, anchor_params, hof_anchors,
            s_off=s_off, cand_ver=POLICY_SCHEMA_VERSION, anc_ver=anc_ver, decay_flag=decay_flag,
        )
        s1_meta.append((name, c_params, len(s1_jobs), cna, cnb, cnc))
        s1_jobs.extend(cj)

    s1_all_rows = mcache.execute_jobs(pool, s1_jobs, chunksize=1)
    _, _, off0, na0, nb0, nc0 = s1_meta[0]
    anc_s1 = _summarize_three_track_rows(s1_all_rows[off0 : off0 + na0 + nb0 + nc0], na0, nb0, nc0)
    s1_results = []
    for name, c_params, off, cna, cnb, cnc in s1_meta[1:]:
        res1 = _summarize_three_track_rows(s1_all_rows[off : off + cna + cnb + cnc], cna, cnb, cnc)
        res1["name"] = name
        res1["params"] = c_params
        res1["d3t_s1"] = res1["t3"] - anc_s1["t3"]
        s1_results.append(res1)

    s1_results.sort(key=lambda x: x["d3t_s1"], reverse=True)
    promoted = s1_results[:k_keep]

    # Stage 2: single batched dispatch for anchor + Top-K promoted candidates (100% cache reuse of Stage-1 prefix)
    s2_jobs: List[JobSpec] = []
    s2_meta: List[Tuple[str, Optional[dict], int, int, int, int]] = []
    a2_jobs, na2, nb2, nc2 = _build_three_track_job_slices(
        ka, kb, kc, r2, anchor_params, anchor_params, hof_anchors,
        s_off=s_off, cand_ver=anc_ver, anc_ver=anc_ver, decay_flag=decay_flag,
    )
    s2_meta.append(("__anchor__", None, len(s2_jobs), na2, nb2, nc2))
    s2_jobs.extend(a2_jobs)
    for item in promoted:
        cj2, cna2, cnb2, cnc2 = _build_three_track_job_slices(
            ka, kb, kc, r2, item["params"], anchor_params, hof_anchors,
            s_off=s_off, cand_ver=POLICY_SCHEMA_VERSION, anc_ver=anc_ver, decay_flag=decay_flag,
        )
        s2_meta.append((item["name"], item, len(s2_jobs), cna2, cnb2, cnc2))
        s2_jobs.extend(cj2)

    s2_all_rows = mcache.execute_jobs(pool, s2_jobs, chunksize=1)
    s2_reused_hits = mcache.last_hits
    s2_new_misses = mcache.last_misses
    _, _, off2_0, na2_0, nb2_0, nc2_0 = s2_meta[0]
    anc_s2 = _summarize_three_track_rows(s2_all_rows[off2_0 : off2_0 + na2_0 + nb2_0 + nc2_0], na2_0, nb2_0, nc2_0)
    s2_results = []
    for name, item, off2, cna2, cnb2, cnc2 in s2_meta[1:]:
        res2 = _summarize_three_track_rows(s2_all_rows[off2 : off2 + cna2 + cnb2 + cnc2], cna2, cnb2, cnc2)
        res2["name"] = name
        res2["params"] = item["params"]
        res2["d3t_s1"] = item["d3t_s1"]
        res2["d3t_s2"] = res2["t3"] - anc_s2["t3"]
        s2_results.append(res2)

    s2_results.sort(key=lambda x: x["d3t_s2"], reverse=True)
    elapsed = time.perf_counter() - t0
    full_jobs_per_cand = s2_results[0]["n_jobs"] if s2_results else 0
    s1_jobs_per_cand = s1_results[0]["n_jobs"] if s1_results else 0
    brute_force_jobs = len(candidates) * full_jobs_per_cand
    actual_unique_jobs = len(candidates) * s1_jobs_per_cand + k_keep * max(0, full_jobs_per_cand - s1_jobs_per_cand)
    return {
        "anchor_s1": anc_s1,
        "anchor_s2": anc_s2,
        "stage1": s1_results,
        "stage2": s2_results,
        "stage1_rollouts": r1,
        "stage2_rollouts": r2,
        "top_k": k_keep,
        "s2_reused_hits": s2_reused_hits,
        "s2_new_misses": s2_new_misses,
        "brute_force_jobs": brute_force_jobs,
        "actual_unique_jobs": actual_unique_jobs,
        "elapsed_s": elapsed,
    }


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--mode", choices=["symmetry", "eval", "league", "player", "three_track", "ablate", "optimize"], default="three_track")
    ap.add_argument("--anchor", choices=["gen75", "gen74", "gen70", "gen65"], default="gen75", help="Frozen reference anchor (default: gen75)")
    ap.add_argument("--rollouts", type=int, default=8)
    ap.add_argument("--stage1-rollouts", type=int, default=2, help="Stage-1 early-stopping rollouts for two-stage 2->8 screening")
    ap.add_argument("--top-k", type=int, default=3, help="Top-K candidates promoted from Stage-1 to Stage-2")
    ap.add_argument("--iters", type=int, default=10)
    ap.add_argument("--workers", type=int, default=max(2, min(24, (os.cpu_count() or 8) - 2)))
    ap.add_argument("--snap", default=str(SNAP_FILE))
    ap.add_argument("--snap-a", default=str(V3_SNAP_FILE), help="Track A (55%) snapshot file for --mode three_track")
    ap.add_argument("--snap-b", default=str(PLAYER1_SNAP_FILE), help="Track B (20%) snapshot file for --mode three_track")
    ap.add_argument("--snap-c", default=str(EARLY_SNAP_FILE), help="Track C (25%) snapshot file for --mode three_track")
    ap.add_argument("--split", choices=["both", "train", "holdout"], default="train", help="Split filter for --mode three_track / optimize (default: train)")
    ap.add_argument("--cand-file", default="", help="Optional JSON param file for candidate evaluation (defaults to candidate_crown_params.json if present, else best_crown_params.json)")
    ap.add_argument("--cand-files", nargs="*", default=None, help="Multiple candidate JSON param files for two-stage 2->8 early-stopping screening in --mode three_track")
    ap.add_argument("--no-cache", action="store_true", help="Disable per-match SQLite result cache")
    ap.add_argument("--stress-stall-decay", action="store_true", help="Enable artificial standoff HP/armor decay stress test (off in formal evaluation)")
    args = ap.parse_args()

    if args.mode == "three_track":
        p_a, p_b, p_c = pathlib.Path(args.snap_a), pathlib.Path(args.snap_b), pathlib.Path(args.snap_c)
        for pp in (p_a, p_b, p_c):
            if not pp.exists():
                raise FileNotFoundError(f"Three-track snapshot file not found: {pp}")
        sn_a = json.loads(p_a.read_text("utf-8"))["snapshots"]
        sn_b = json.loads(p_b.read_text("utf-8"))["snapshots"]
        sn_c = json.loads(p_c.read_text("utf-8"))["snapshots"]
        all_snaps = {}
        all_snaps.update(sn_a)
        all_snaps.update(sn_b)
        all_snaps.update(sn_c)
        test_seeds = {"101", "202", "303", "404", "505"}
        train_seeds = {"606", "707", "808", "909", "1010"}

        def _split_keys(sn_dict, is_formal):
            rk = sorted(sn_dict.keys())
            if is_formal:
                rk = filter_formal_schedule_keys(rk, snapshots=sn_dict, assert_complete=False)
            tk = [k for k in rk if any(f"_s{s}_" in k for s in test_seeds)]
            trk = [k for k in rk if any(f"_s{s}_" in k for s in train_seeds)]
            if trk and tk:
                return trk, tk
            return rk, rk

        a_tr, a_ho = _split_keys(sn_a, True)
        b_tr, b_ho = _split_keys(sn_b, False)
        c_tr, c_ho = _split_keys(sn_c, False)
        is_blind_3t = (a_tr == a_ho) and (b_tr == b_ho) and (c_tr == c_ho)

        hof_anchors = load_hof_anchors()
        decay_flag = bool(args.stress_stall_decay)
        mcache = MatchResultCache(all_snaps, enabled=(not args.no_cache))
        params = dict(DEFAULT_CROWN_PARAMS)
        if args.cand_file:
            cf = pathlib.Path(args.cand_file)
            params.update(json.loads(cf.read_text("utf-8")))
            src_lbl = cf.name
        elif CANDIDATE_PARAMS_FILE.exists():
            params.update(json.loads(CANDIDATE_PARAMS_FILE.read_text("utf-8")))
            src_lbl = CANDIDATE_PARAMS_FILE.name
        elif BEST_PARAMS_FILE.exists():
            params.update(json.loads(BEST_PARAMS_FILE.read_text("utf-8")))
            src_lbl = BEST_PARAMS_FILE.name
        else:
            src_lbl = "DEFAULT_CROWN_PARAMS"
        if args.anchor == "gen65":
            anchor_p, anc_ver, anc_lbl = load_gen65_anchor(), "gen65", "Gen65"
        elif args.anchor == "gen74":
            anchor_p, anc_ver, anc_lbl = load_gen74_anchor(), "gen74", "Gen74"
        elif args.anchor == "gen75":
            anchor_p, anc_ver, anc_lbl = load_gen75_anchor(), "gen75", "Gen75"
        else:
            anchor_p, anc_ver, anc_lbl = load_gen70_anchor(), "gen70", "Gen70"

        print(
            f"Three-Track Evaluation (A=55% [{len(a_tr)}/{len(a_ho)}], B=20% [{len(b_tr)}/{len(b_ho)}], C=25% [{len(c_tr)}/{len(c_ho)}]) "
            f"| workers={args.workers} cache={'ON' if mcache.enabled else 'OFF'} code={mcache.code_digest[:8]}",
            flush=True,
        )
        t_pool = time.perf_counter()
        try:
            with concurrent.futures.ProcessPoolExecutor(
                max_workers=args.workers,
                initializer=_init_worker,
                initargs=([str(p_a), str(p_b), str(p_c)],),
            ) as pool:
                first_k = a_tr[0]
                list(pool.map(_run_single_job, [(first_k, i + 1, "vanilla", None, "vanilla", None, 2, False, False, "pve") for i in range(args.workers)]))
                print(f"Workers & Numba LLVM JIT warmed up in {time.perf_counter() - t_pool:.2f}s.", flush=True)

                if is_blind_3t:
                    split_specs = [("SEALED 3-TRACK BLIND", a_tr, b_tr, c_tr, 0)]
                else:
                    split_specs = []
                    if args.split in ("both", "train"):
                        split_specs.append(("TRAIN (606..1010)", a_tr, b_tr, c_tr, 0))
                    if args.split in ("both", "holdout"):
                        split_specs.append(("HOLDOUT (101..505)", a_ho, b_ho, c_ho, 777))

                det_c_camps, _, _ = detect_schedule_camps(sorted(sn_c.keys()), sn_c)
                if args.cand_files:
                    cand_list: List[Tuple[str, Dict[str, float]]] = []
                    for cf_s in args.cand_files:
                        cf = pathlib.Path(cf_s)
                        cp = dict(DEFAULT_CROWN_PARAMS)
                        cp.update(json.loads(cf.read_text("utf-8")))
                        cand_list.append((cf.name, cp))
                    for s_lbl, ka, kb, kc, s_off in split_specs:
                        print(
                            f"\n==================== {s_lbl} [2-STAGE {args.stage1_rollouts}->{args.rollouts} TOP-{args.top_k} vs {anc_lbl}] ====================",
                            flush=True,
                        )
                        scr = screen_candidates_two_stage(
                            pool, mcache, cand_list, ka, kb, kc, anchor_p, hof_anchors,
                            stage1_rollouts=args.stage1_rollouts,
                            stage2_rollouts=args.rollouts,
                            top_k=args.top_k,
                            s_off=s_off,
                            anc_ver=anc_ver,
                            decay_flag=decay_flag,
                        )
                        print(
                            f"  Stage-1 (r={scr['stage1_rollouts']}) anchor={scr['anchor_s1']['t3']:.3f} | "
                            + ", ".join(f"{r['name']}:{r['d3t_s1']:+.3f}" for r in scr["stage1"]),
                            flush=True,
                        )
                        print(
                            f"  Stage-2 (r={scr['stage2_rollouts']}, reused_hits={scr['s2_reused_hits']}, new_misses={scr['s2_new_misses']}, "
                            f"jobs={scr['actual_unique_jobs']}/{scr['brute_force_jobs']}) anchor={scr['anchor_s2']['t3']:.3f} ({scr['elapsed_s']:.1f}s):",
                            flush=True,
                        )
                        for rank_i, r2 in enumerate(scr["stage2"], 1):
                            da = r2["ma"]["league_score"] - scr["anchor_s2"]["ma"]["league_score"]
                            db = r2["sb"] - scr["anchor_s2"]["sb"]
                            dc = r2["sc"] - scr["anchor_s2"]["sc"]
                            print(
                                f"    #{rank_i} {r2['name']:<28} 3T={r2['t3']:7.3f} (d3T={r2['d3t_s2']:+7.3f}) "
                                f"| dA={da:+6.3f} dB={db:+6.3f} dC={dc:+6.3f}",
                                flush=True,
                            )
                else:
                    for s_lbl, ka, kb, kc, s_off in split_specs:
                        print(f"\n==================== {s_lbl} ====================", flush=True)
                        t0 = time.perf_counter()
                        # Track A (55%): 8-camp mixed league
                        ra_anc = mcache.execute_jobs(pool, build_mixed_league_jobs(ka, args.rollouts, anchor_p, anchor_p, hof_anchors, base_seed_offset=s_off, cand_version=anc_ver, best_version=anc_ver, decay_standoff_vital=decay_flag), chunksize=4)
                        ma_anc = evaluate_league_metrics(ra_anc)
                        ra_cnd = mcache.execute_jobs(pool, build_mixed_league_jobs(ka, args.rollouts, params, anchor_p, hof_anchors, base_seed_offset=s_off, cand_version=POLICY_SCHEMA_VERSION, best_version=anc_ver, decay_standoff_vital=decay_flag), chunksize=4)
                        ma_cnd = evaluate_league_metrics(ra_cnd)
                        # Track B (20%): Player 1 mid/late
                        rb_anc = mcache.execute_jobs(pool, build_pve_jobs(kb, args.rollouts, "crown", anchor_p, base_seed_offset=s_off, policy_version=anc_ver, decay_standoff_vital=decay_flag, bypass_formal_filter=True), chunksize=4)
                        gb_anc = summarize_results(rb_anc)
                        sb_anc = undead_gate_score(gb_anc)
                        rb_cnd = mcache.execute_jobs(pool, build_pve_jobs(kb, args.rollouts, "crown", params, base_seed_offset=s_off, policy_version=POLICY_SCHEMA_VERSION, decay_standoff_vital=decay_flag, bypass_formal_filter=True), chunksize=4)
                        gb_cnd = summarize_results(rb_cnd)
                        sb_cnd = undead_gate_score(gb_cnd)
                        # Track C (25%): Early 8 small camps
                        rc_anc = mcache.execute_jobs(pool, build_pve_jobs(kc, args.rollouts, "crown", anchor_p, base_seed_offset=s_off, policy_version=anc_ver, decay_standoff_vital=decay_flag, bypass_formal_filter=True), chunksize=4)
                        gc_anc = summarize_results(rc_anc)
                        sc_anc = undead_gate_score(gc_anc)
                        rc_cnd = mcache.execute_jobs(pool, build_pve_jobs(kc, args.rollouts, "crown", params, base_seed_offset=s_off, policy_version=POLICY_SCHEMA_VERSION, decay_standoff_vital=decay_flag, bypass_formal_filter=True), chunksize=4)
                        gc_cnd = summarize_results(rc_cnd)
                        sc_cnd = undead_gate_score(gc_cnd)

                        t3_anc = 0.55 * ma_anc["league_score"] + 0.20 * sb_anc + 0.25 * sc_anc
                        t3_cnd = 0.55 * ma_cnd["league_score"] + 0.20 * sb_cnd + 0.25 * sc_cnd
                        da = ma_cnd["league_score"] - ma_anc["league_score"]
                        db = sb_cnd - sb_anc
                        dc = sc_cnd - sc_anc
                        dt3 = t3_cnd - t3_anc
                        non_reg = (dt3 > 0.0) and (dc >= -0.01) and (da >= -0.35) and (db >= -0.60)
                        dt_s = time.perf_counter() - t0
                        print(
                            f"  3-TRACK COMPOSITE ({anc_lbl} -> {src_lbl}): {t3_anc:7.3f} -> {t3_cnd:7.3f} (d3T={dt3:+7.3f}) "
                            f"| dA(55%)={da:+6.3f} dB(20%)={db:+6.3f} dC(25%)={dc:+6.3f} "
                            f"| Gate={'PASS' if non_reg else 'CHECK'} ({dt_s:.1f}s)",
                            flush=True,
                        )
                        print(
                            f"  [Track A v3 ] G65={ma_anc['league_score']:.3f}->{ma_cnd['league_score']:.3f} (dChp={ma_cnd['gc_8c']-ma_anc['gc_8c']:+.2f}, dScg={ma_cnd['gs_8c']-ma_anc['gs_8c']:+.2f}, dSP={ma_cnd['sp_score']-ma_anc['sp_score']:+.2f}, dHoF={ma_cnd['hof_score']-ma_anc['hof_score']:+.2f})",
                            flush=True,
                        )
                        print(
                            f"  [Track B P1 ] Score={sb_anc:.2f}->{sb_cnd:.2f} W={gb_anc['win_rate']*100:.1f}%->{gb_cnd['win_rate']*100:.1f}% CD={gb_anc['core_dead']:.2f}->{gb_cnd['core_dead']:.2f} Chf={gb_anc['chief_rate']*100:.1f}%->{gb_cnd['chief_rate']*100:.1f}% TO={gb_cnd['timeout_rate']*100:.1f}%",
                            flush=True,
                        )
                        print(
                            f"  [Track C Ear] Score={sc_anc:.2f}->{sc_cnd:.2f} W={gc_anc['win_rate']*100:.1f}%->{gc_cnd['win_rate']*100:.1f}% CD={gc_anc['core_dead']:.2f}->{gc_cnd['core_dead']:.2f} Chf={gc_anc['chief_rate']*100:.1f}%->{gc_cnd['chief_rate']*100:.1f}% TO={gc_cnd['timeout_rate']*100:.1f}%",
                            flush=True,
                        )
                        c_parts = []
                        for cc in det_c_camps:
                            g0 = summarize_results(rc_anc, camp_filter=cc)
                            g1 = summarize_results(rc_cnd, camp_filter=cc)
                            if g1["n"] > 0:
                                c_parts.append(f"{cc}={g0['win_rate']*100:3.0f}->{g1['win_rate']*100:3.0f}%(CD {g0['core_dead']:.1f}->{g1['core_dead']:.1f})")
                        print("  [Track C 8C ] " + " | ".join(c_parts), flush=True)
        finally:
            mcache.close()
        return

    snap_path = pathlib.Path(args.snap)
    if not snap_path.exists():
        raise FileNotFoundError(f"Snapshot file not found: {snap_path}")

    meta = json.loads(snap_path.read_text("utf-8"))
    snaps = meta["snapshots"]
    raw_all_keys = sorted(snaps.keys())
    det_pve, det_core6, det_mir = detect_schedule_camps(raw_all_keys, snaps)
    test_seeds = {"101", "202", "303", "404", "505"}
    train_seeds = {"606", "707", "808", "909", "1010"}

    if args.mode == "player":
        all_keys = raw_all_keys
        mirror_all = []
        raw_test_keys = [k for k in all_keys if any(f"_s{s}_" in k for s in test_seeds)]
        raw_train_keys = [k for k in all_keys if any(f"_s{s}_" in k for s in train_seeds)]
        train_keys = raw_train_keys if (raw_train_keys and raw_test_keys) else all_keys
        test_keys = raw_test_keys if (raw_train_keys and raw_test_keys) else all_keys
    else:
        all_keys = filter_formal_schedule_keys(raw_all_keys, snapshots=snaps, assert_complete=True)
        mirror_all = [k for k in all_keys if _snap_kind_camp(k, snaps)[0] == "mirror"]
        raw_test_keys = [k for k in all_keys if any(f"_s{s}_" in k for s in test_seeds)]
        raw_train_keys = [k for k in all_keys if any(f"_s{s}_" in k for s in train_seeds)]
        if raw_train_keys and raw_test_keys:
            train_keys = filter_formal_schedule_keys(raw_train_keys, snapshots=snaps, assert_complete=True)
            test_keys = filter_formal_schedule_keys(raw_test_keys, snapshots=snaps, assert_complete=True)
        else:
            train_keys = all_keys
            test_keys = all_keys

    hof_anchors = load_hof_anchors()
    decay_flag = bool(args.stress_stall_decay)
    mcache = MatchResultCache(snaps, enabled=(not args.no_cache))
    print(
        f"Loaded {len(raw_all_keys)} raw -> {len(all_keys)} formal snapshots "
        f"(mirrors={list(det_mir)}, pve8={list(det_pve)}, test={len(test_keys)}, train={len(train_keys)}) "
        f"| Launching pool with {args.workers} workers (cache={'ON' if mcache.enabled else 'OFF'}, code={mcache.code_digest[:8]})...",
        flush=True,
    )

    def _load_cand_params() -> Tuple[Dict[str, float], str]:
        params = dict(DEFAULT_CROWN_PARAMS)
        if args.cand_file:
            cf = pathlib.Path(args.cand_file)
            params.update(json.loads(cf.read_text("utf-8")))
            return params, cf.name
        if CANDIDATE_PARAMS_FILE.exists():
            params.update(json.loads(CANDIDATE_PARAMS_FILE.read_text("utf-8")))
            return params, CANDIDATE_PARAMS_FILE.name
        if BEST_PARAMS_FILE.exists():
            params.update(json.loads(BEST_PARAMS_FILE.read_text("utf-8")))
            return params, BEST_PARAMS_FILE.name
        return params, "DEFAULT_CROWN_PARAMS"

    def _load_anchor() -> Tuple[Dict[str, float], str, str]:
        if args.anchor == "gen65":
            return load_gen65_anchor(), "gen65", "Gen65"
        if args.anchor == "gen74":
            return load_gen74_anchor(), "gen74", "Gen74"
        if args.anchor == "gen75":
            return load_gen75_anchor(), "gen75", "Gen75"
        return load_gen70_anchor(), "gen70", "Gen70"

    t_pool = time.perf_counter()
    try:
        with concurrent.futures.ProcessPoolExecutor(
            max_workers=args.workers,
            initializer=_init_worker,
            initargs=(str(snap_path),),
        ) as pool:
            list(pool.map(_run_single_job, [(all_keys[0], i + 1, "vanilla", None, "vanilla", None, 2, False, False, "pve") for i in range(args.workers)]))
            print(f"Workers & Numba LLVM JIT warmed up in {time.perf_counter() - t_pool:.2f}s.", flush=True)

            if args.mode == "symmetry":
                params, src_lbl = _load_cand_params()
                t0 = time.perf_counter()
                sp_jobs: List[JobSpec] = []
                for k in mirror_all:
                    for r in range(args.rollouts):
                        rng_s = zlib.crc32(f"sym:{k}:{r}".encode("utf-8")) & 0x7FFFFFFF
                        sp_jobs.append((k, rng_s, "crown", params, "crown", params, 40, True, False, "sp", POLICY_SCHEMA_VERSION, POLICY_SCHEMA_VERSION, decay_flag))
                        sp_jobs.append((k, rng_s, "crown", params, "crown", params, 40, True, True, "sp", POLICY_SCHEMA_VERSION, POLICY_SCHEMA_VERSION, decay_flag))
                rows = mcache.execute_jobs(pool, sp_jobs, chunksize=4)
                dt = time.perf_counter() - t0
                sp = summarize_results(rows, kind_filter="mirror", tag_filter="sp")
                pair_ok = 0
                pair_tot = len(rows) // 2
                for pi in range(pair_tot):
                    r_h, r_a = rows[2 * pi], rows[2 * pi + 1]
                    if abs(float(r_h["won"]) + float(r_a["won"]) - 1.0) < 1e-6 and r_h["p_dmg"] == r_a["e_dmg"] and r_h["e_dmg"] == r_a["p_dmg"]:
                        pair_ok += 1
                print(
                    f"Crown ({src_lbl}) Home+Away Self-Play (n={sp['n']}, pairs_antisym={pair_ok}/{pair_tot}, cache={mcache.last_hits}H/{mcache.last_misses}M) | "
                    f"W={sp['win_rate']*100:6.2f}% (NatW={sp['nat_win_rate']*100:5.2f}%) Alv={sp['p_alive']:.3f}v{sp['e_alive']:.3f} "
                    f"Dmg={sp['p_dmg']:.1f}v{sp['e_dmg']:.1f} Vital={sp['p_vital_frac']*100:5.2f}%v{sp['e_vital_frac']*100:5.2f}% "
                    f"R={sp['rounds']:.2f} k_standoff={sp['standoff_k']:.2f} TO={sp['timeout_rate']*100:.2f}% ({dt:.2f}s)"
                )
                for mc in det_mir:
                    smc = summarize_results(rows, kind_filter="mirror", camp_filter=mc, tag_filter="sp")
                    print(
                        f"  [{mc:<11} n={smc['n']:3d}] W={smc['win_rate']*100:6.2f}% "
                        f"Alv={smc['p_alive']:.2f}v{smc['e_alive']:.2f} Dmg={smc['p_dmg']:.1f}v{smc['e_dmg']:.1f} "
                        f"R={smc['rounds']:.2f} k_st={smc['standoff_k']:.2f} TO={smc['timeout_rate']*100:.2f}%"
                    )

            elif args.mode == "player":
                anchor_p, anc_ver, anc_lbl = _load_anchor()
                params, src_lbl = _load_cand_params()
                splits = [("PLAYER1 TRAIN (606..1010)", train_keys, 0), ("PLAYER1 HOLDOUT (101..505)", test_keys, 777)] if train_keys != test_keys else [("PLAYER1 BLIND", all_keys, 0)]
                for split_lbl, keys, seed_off in splits:
                    print(f"\n--- {split_lbl} (n_snaps={len(keys)}) ---", flush=True)
                    t0 = time.perf_counter()
                    r_anc = mcache.execute_jobs(pool, build_pve_jobs(keys, args.rollouts, "crown", anchor_p, base_seed_offset=seed_off, policy_version=anc_ver, decay_standoff_vital=decay_flag, bypass_formal_filter=True), chunksize=4)
                    g_anc = summarize_results(r_anc)
                    s_anc = undead_gate_score(g_anc)
                    print(
                        f"  {anc_lbl} Anchor[{mcache.last_hits}H/{mcache.last_misses}M]: Score={s_anc:7.3f} "
                        f"W={g_anc['win_rate']*100:5.2f}% CD={g_anc['core_dead']:.2f} Chf={g_anc['chief_rate']*100:5.1f}% "
                        f"Vit={g_anc['p_vital_frac']*100:5.1f}% TO={g_anc['timeout_rate']*100:4.2f}% k_st={g_anc['standoff_k']:.2f} R={g_anc['rounds']:.1f} ({time.perf_counter()-t0:.2f}s)",
                        flush=True,
                    )
                    t0 = time.perf_counter()
                    r_cand = mcache.execute_jobs(pool, build_pve_jobs(keys, args.rollouts, "crown", params, base_seed_offset=seed_off, policy_version=POLICY_SCHEMA_VERSION, decay_standoff_vital=decay_flag, bypass_formal_filter=True), chunksize=4)
                    g_cand = summarize_results(r_cand)
                    s_cand = undead_gate_score(g_cand)
                    print(
                        f"  Cand({src_lbl})[{mcache.last_hits}H/{mcache.last_misses}M]: Score={s_cand:7.3f} (d={s_cand-s_anc:+6.3f}) "
                        f"W={g_cand['win_rate']*100:5.2f}% CD={g_cand['core_dead']:.2f} Chf={g_cand['chief_rate']*100:5.1f}% "
                        f"Vit={g_cand['p_vital_frac']*100:5.1f}% TO={g_cand['timeout_rate']*100:4.2f}% k_st={g_cand['standoff_k']:.2f} R={g_cand['rounds']:.1f} ({time.perf_counter()-t0:.2f}s)",
                        flush=True,
                    )
                    parts = []
                    for c in det_pve:
                        cg0 = summarize_results(r_anc, camp_filter=c)
                        cg1 = summarize_results(r_cand, camp_filter=c)
                        if cg1["n"] > 0:
                            parts.append(f"{c[:3]}={cg0['win_rate']*100:3.0f}->{cg1['win_rate']*100:3.0f}%(CD {cg0['core_dead']:.1f}->{cg1['core_dead']:.1f})")
                    print("  Per-camp: " + " | ".join(parts), flush=True)

            elif args.mode in ("eval", "league"):
                anchor_p, anc_ver, anc_lbl = _load_anchor()
                params, src_lbl = _load_cand_params()
                splits = [("TRAIN (606..1010)", train_keys, 0), ("HOLDOUT (101..505)", test_keys, 777)] if train_keys != test_keys else [("BLIND / CUSTOM", all_keys, 0)]
                for split_lbl, keys, seed_off in splits:
                    print(f"\n--- {split_lbl} (n_snaps={len(keys)}) ---", flush=True)
                    t0 = time.perf_counter()
                    r_anc = mcache.execute_jobs(pool, build_mixed_league_jobs(keys, args.rollouts, anchor_p, anchor_p, hof_anchors, base_seed_offset=seed_off, cand_version=anc_ver, best_version=anc_ver, decay_standoff_vital=decay_flag), chunksize=4)
                    m_anc = evaluate_league_metrics(r_anc)
                    print_league_summary(f"{anc_lbl} Anchor[{mcache.last_hits}H/{mcache.last_misses}M]", m_anc, time.perf_counter() - t0, rows=r_anc)

                    t0 = time.perf_counter()
                    r_cand = mcache.execute_jobs(pool, build_mixed_league_jobs(keys, args.rollouts, params, anchor_p, hof_anchors, base_seed_offset=seed_off, cand_version=POLICY_SCHEMA_VERSION, best_version=anc_ver, decay_standoff_vital=decay_flag), chunksize=4)
                    m_cand = evaluate_league_metrics(r_cand)
                    print_league_summary(f"Cand({src_lbl[:8]})[{mcache.last_hits}H/{mcache.last_misses}M]", m_cand, time.perf_counter() - t0, ref_m=m_anc, rows=r_cand)

            elif args.mode == "ablate":
                base_p, anc_ver, anc_lbl = _load_anchor()
                ab_splits = []
                if args.split in ("both", "train"):
                    ab_splits.append(("TRAIN (606..1010)", train_keys, 0))
                if args.split in ("both", "holdout"):
                    ab_splits.append(("HOLDOUT (101..505)", test_keys, 777))
                for split_lbl, split_keys, seed_off in ab_splits:
                    print(f"\n=== SINGLE-FACTOR ABLATION vs {anc_lbl}: {split_lbl} ===", flush=True)
                    t0 = time.perf_counter()
                    ref_jobs = build_mixed_league_jobs(split_keys, args.rollouts, base_p, base_p, hof_anchors, base_seed_offset=seed_off, cand_version=anc_ver, best_version=anc_ver, decay_standoff_vital=decay_flag)
                    ref_rows = mcache.execute_jobs(pool, ref_jobs, chunksize=4)
                    ref_m = evaluate_league_metrics(ref_rows)
                    print_league_summary(f"0.Frozen_{anc_lbl}[{mcache.last_hits}H]", ref_m, time.perf_counter() - t0, rows=ref_rows)

                    ablations = [
                        ("D1.+FoW_Particles", {**base_p, "g65_fow_particles": 1.0}),
                        ("D2.+FoW_Part+Rollout", {**base_p, "g65_fow_particles": 1.0, "g65_fow_local_rollout": 1.0}),
                        ("D3.+Asym_Risk_Score", {**base_p, "g65_asym_risk_score": 1.0}),
                    ]
                    for name, p_mod in ablations:
                        t0 = time.perf_counter()
                        jobs = build_mixed_league_jobs(split_keys, args.rollouts, p_mod, base_p, hof_anchors, base_seed_offset=seed_off, cand_version=POLICY_SCHEMA_VERSION, best_version=anc_ver, decay_standoff_vital=decay_flag)
                        rows = mcache.execute_jobs(pool, jobs, chunksize=4)
                        m = evaluate_league_metrics(rows)
                        print_league_summary(f"{name}[{mcache.last_hits}H]", m, time.perf_counter() - t0, ref_m=ref_m, rows=rows)
                        ro_tot = sum(int(r.get("rollout_calls", 0)) for r in rows)
                        db_tot = sum(int(r.get("dual_branch_triggers", 0)) for r in rows)
                        div_cnt = sum(
                            1 for r_c, r_0 in zip(rows, ref_rows)
                            if int(r_c.get("action_sig", 0)) != int(r_0.get("action_sig", 0))
                        )
                        db_pct = (100.0 * db_tot / ro_tot) if ro_tot > 0 else 0.0
                        print(
                            f"  Diag: ActDiv={div_cnt}/{len(rows)}({100.0*div_cnt/max(1,len(rows)):.1f}%) "
                            f"RO={ro_tot} Dual={db_tot}({db_pct:.2f}%)",
                            flush=True,
                        )

            elif args.mode == "optimize":
                rng = random.Random(20261202)
                anchor_p, anc_ver, anc_lbl = _load_anchor()
                best_p, _ = _load_cand_params()
                r1_cnt = max(1, min(args.stage1_rollouts, args.rollouts))

                print(f"\n=== Two-Stage ({r1_cnt}->{args.rollouts}, Top-{args.top_k}) Train-Only Evolution vs Frozen {anc_lbl} ===", flush=True)
                t0 = time.perf_counter()
                anc_tr_rows = mcache.execute_jobs(pool, build_mixed_league_jobs(train_keys, args.rollouts, anchor_p, anchor_p, hof_anchors, cand_version=anc_ver, best_version=anc_ver, decay_standoff_vital=decay_flag), chunksize=4)
                anc_tr_m = evaluate_league_metrics(anc_tr_rows)
                print_league_summary(f"{anc_lbl} Anchor [Train]", anc_tr_m, time.perf_counter() - t0, rows=anc_tr_rows)

                t0 = time.perf_counter()
                best_tr_rows = mcache.execute_jobs(pool, build_mixed_league_jobs(train_keys, args.rollouts, best_p, best_p, hof_anchors, decay_standoff_vital=decay_flag), chunksize=4)
                best_tr_m = evaluate_league_metrics(best_tr_rows)
                best_tr_r1_rows = mcache.execute_jobs(pool, build_mixed_league_jobs(train_keys, r1_cnt, best_p, best_p, hof_anchors, decay_standoff_vital=decay_flag), chunksize=4)
                best_tr_r1_m = evaluate_league_metrics(best_tr_r1_rows)

                t1 = time.perf_counter()
                vs_anc_rows = mcache.execute_jobs(pool, build_mixed_league_jobs(train_keys, args.rollouts, best_p, anchor_p, hof_anchors, best_version=anc_ver, decay_standoff_vital=decay_flag), chunksize=4)
                vs_anc_m = evaluate_league_metrics(vs_anc_rows)
                print_league_summary(f"Init vs {anc_lbl}[{mcache.last_hits}H]", vs_anc_m, time.perf_counter() - t1, ref_m=anc_tr_m, rows=vs_anc_rows)

                def _pfsp_weak_camp_score(rows_eval: List[dict], base_rows_eval: List[dict]) -> float:
                    pve_r = [r for r in rows_eval if r.get("league_tag", "pve") == "pve" and r["kind"] in ("champ", "scourge")]
                    pve_b = [r for r in base_rows_eval if r.get("league_tag", "pve") == "pve" and r["kind"] in ("champ", "scourge")]
                    if not pve_r or not pve_b:
                        return 0.0
                    w_sum = 0.0
                    delta_w_sum = 0.0
                    for cmp_name in det_pve:
                        gb = summarize_results(pve_b, camp_filter=cmp_name)
                        gc = summarize_results(pve_r, camp_filter=cmp_name)
                        if gb["n"] > 0 and gc["n"] > 0:
                            w_c = ((1.0 - gb["win_rate"]) ** 1.5) + 0.15
                            w_sum += w_c
                            delta_w_sum += w_c * (gc["win_rate"] - gb["win_rate"]) * 100.0
                    return (delta_w_sum / w_sum) if w_sum > 0.0 else 0.0

                # Only search active continuous parameters that actually affect actions!
                tunable_bounds = {
                    "tank_shieldwall_deprio": (0.45, 0.72),
                    "sw_ev_threshold": (0.95, 1.35),
                    "polearm_step_hit_bonus": (1.10, 1.38),
                    "flank_dps_mult": (1.50, 2.15),
                    "cap_focus_weight": (0.25, 0.55),
                    "cascade_kill_bonus": (1.30, 1.65),
                    "rollout_gamma": (0.46, 0.58),
                    "squire_mult": (0.30, 0.48),
                    "g64_ancient_unshield_mult": (1.12, 1.34),
                }

                batch_sz = min(10, max(4, args.iters))
                n_waves = max(1, (args.iters + batch_sz - 1) // batch_sz)
                tot_cands = 0
                stage2_promoted = 0
                sched_games_saved = 0

                for wave in range(1, n_waves + 1):
                    wave_cands = []
                    cur_bsz = min(batch_sz, args.iters - tot_cands)
                    for _ in range(cur_bsz):
                        tot_cands += 1
                        cand_p = dict(best_p)
                        sigma = 0.16 * (0.94 ** tot_cands)
                        keys_to_mutate = rng.sample(list(tunable_bounds.keys()), k=rng.randint(2, 3))
                        for mk in keys_to_mutate:
                            lo, hi = tunable_bounds[mk]
                            span = hi - lo
                            base_val = cand_p.get(mk, (lo + hi) * 0.5)
                            cand_p[mk] = round(min(hi, max(lo, base_val + rng.gauss(0.0, span * sigma))), 4)
                        wave_cands.append((tot_cands, cand_p))

                    s1_scored = []
                    for cid, cand_p in wave_cands:
                        t0 = time.perf_counter()
                        r1_jobs = build_mixed_league_jobs(train_keys, r1_cnt, cand_p, best_p, hof_anchors, decay_standoff_vital=decay_flag)
                        r1_rows = mcache.execute_jobs(pool, r1_jobs, chunksize=4)
                        r1_m = evaluate_league_metrics(r1_rows)
                        dt1 = time.perf_counter() - t0
                        dl1 = r1_m["league_score"] - best_tr_r1_m["league_score"]
                        pfsp_b = _pfsp_weak_camp_score(r1_rows, best_tr_r1_rows)
                        div_r = sum(
                            1 for rc, rb in zip(r1_rows, best_tr_r1_rows)
                            if int(rc.get("action_sig", 0)) != int(rb.get("action_sig", 0))
                        ) / float(max(1, len(r1_rows)))
                        div_adj = -99.0 if div_r == 0.0 else (-0.15 * max(0.0, div_r - 0.65))
                        rank_sc = dl1 + 0.12 * pfsp_b + div_adj
                        s1_scored.append((rank_sc, dl1, pfsp_b, div_r, cid, cand_p, r1_m, dt1, len(r1_jobs)))

                    s1_scored.sort(key=lambda x: x[0], reverse=True)
                    keep_k = max(1, min(args.top_k, len(s1_scored)))
                    full_job_cnt = len(build_mixed_league_jobs(train_keys, args.rollouts, best_p, best_p, hof_anchors, decay_standoff_vital=decay_flag))
                    for idx_s1, (rank_sc, dl1, pfsp_b, div_r, cid, cand_p, r1_m, dt1, n_j1) in enumerate(s1_scored):
                        if idx_s1 >= keep_k or dl1 < -0.60 or div_r == 0.0:
                            sched_games_saved += (full_job_cnt - n_j1)
                            continue
                        stage2_promoted += 1
                        t0 = time.perf_counter()
                        cand_vs_best_rows = mcache.execute_jobs(pool, build_mixed_league_jobs(train_keys, args.rollouts, cand_p, best_p, hof_anchors, decay_standoff_vital=decay_flag), chunksize=4)
                        cand_m = evaluate_league_metrics(cand_vs_best_rows)
                        dt2 = time.perf_counter() - t0

                        dl_step, ok_vs_best = league_pareto_check(cand_m, best_tr_m)
                        cand_vs_anc_rows = mcache.execute_jobs(pool, build_mixed_league_jobs(train_keys, args.rollouts, cand_p, anchor_p, hof_anchors, best_version=anc_ver, decay_standoff_vital=decay_flag), chunksize=4)
                        cand_vs_anc_m = evaluate_league_metrics(cand_vs_anc_rows)
                        _, ok_vs_anc = league_pareto_check(cand_vs_anc_m, anc_tr_m)

                        if ok_vs_best and ok_vs_anc and dl_step > 0.06:
                            best_p = cand_p
                            best_tr_rows = mcache.execute_jobs(pool, build_mixed_league_jobs(train_keys, args.rollouts, best_p, best_p, hof_anchors, decay_standoff_vital=decay_flag), chunksize=4)
                            best_tr_m = evaluate_league_metrics(best_tr_rows)
                            best_tr_r1_rows = mcache.execute_jobs(pool, build_mixed_league_jobs(train_keys, r1_cnt, best_p, best_p, hof_anchors, decay_standoff_vital=decay_flag), chunksize=4)
                            best_tr_r1_m = evaluate_league_metrics(best_tr_r1_rows)
                            CANDIDATE_PARAMS_FILE.write_text(json.dumps(best_p, indent=2) + "\n", encoding="utf-8")
                            print_league_summary(f"Cand {cid:02d} *STAGED*", cand_vs_anc_m, dt1 + dt2, ref_m=anc_tr_m, rows=cand_vs_anc_rows)
                        else:
                            print_league_summary(f"Cand {cid:02d} (S2div={div_r*100:.0f}%)", cand_m, dt1 + dt2, ref_m=best_tr_m)

                print(
                    f"\nTwo-Stage Screening Summary: Cands={tot_cands}, PromotedToStage2={stage2_promoted}/{tot_cands}, "
                    f"ScheduledGamesSaved={sched_games_saved} ({100.0*sched_games_saved/max(1, tot_cands*full_job_cnt):.1f}%)",
                    flush=True,
                )

                CANDIDATE_PARAMS_FILE.write_text(json.dumps(best_p, indent=2) + "\n", encoding="utf-8")
                eval_splits = [("TRAIN (606..1010)", train_keys, 0)]
                if args.split in ("both", "holdout"):
                    eval_splits.append(("HOLDOUT (101..505)", test_keys, 777))
                print(f"\n=== Final Gate (Staged Candidate vs Frozen {anc_lbl} Anchor) ===", flush=True)
                dual_pareto = True
                dual_strict = True
                for split_lbl, split_keys, seed_off in eval_splits:
                    print(f"\n--- {split_lbl} ---", flush=True)
                    t0 = time.perf_counter()
                    r_anc = mcache.execute_jobs(pool, build_mixed_league_jobs(split_keys, args.rollouts, anchor_p, anchor_p, hof_anchors, base_seed_offset=seed_off, cand_version=anc_ver, best_version=anc_ver, decay_standoff_vital=decay_flag), chunksize=4)
                    m_anc = evaluate_league_metrics(r_anc)
                    print_league_summary(f"{anc_lbl} Anchor", m_anc, time.perf_counter() - t0, rows=r_anc)

                    t0 = time.perf_counter()
                    r_cand = mcache.execute_jobs(pool, build_mixed_league_jobs(split_keys, args.rollouts, best_p, anchor_p, hof_anchors, base_seed_offset=seed_off, best_version=anc_ver, decay_standoff_vital=decay_flag), chunksize=4)
                    m_cand = evaluate_league_metrics(r_cand)
                    _, ok_split = league_pareto_check(m_cand, m_anc)
                    _, strict_split, _ = league_strict_release_check(m_cand, m_anc)
                    dual_pareto = dual_pareto and ok_split
                    dual_strict = dual_strict and strict_split
                    print_league_summary("Candidate", m_cand, time.perf_counter() - t0, ref_m=m_anc, rows=r_cand)

                print(
                    f"\n[STAGED CANDIDATE SAVED -> candidate_crown_params.json] "
                    f"pareto={dual_pareto}, strict={dual_strict} "
                    f"(best_crown_params.json kept untouched until blind + real-game verification!)",
                    flush=True,
                )
                print(f"Total Cache Stats: hits={mcache.total_hits}, misses={mcache.total_misses}", flush=True)
    finally:
        mcache.close()


if __name__ == "__main__":
    main()
