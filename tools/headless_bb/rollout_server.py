"""Local Rolling-Horizon Monte Carlo Rollout Coprocessor (Plan B) for Battle Brothers Autopilot.

Listens on `http://127.0.0.1:18765` (loopback only, CORS enabled for Battle Brothers CoherentUI JS).
When running locally alongside Battle Brothers, the in-game Squirrel + JS dual-mode bridge automatically
detects `/health` and upgrades candidate tactical evaluations from the built-in 22-ply deterministic
soft-kill micro-rollout (Plan A) to true stochastic multi-round Numba Monte Carlo rollouts (`2-3` full
rounds, `24-48` parallel random timelines with real hit rolls, Berserk, Morale cascades, Corpse Explosion,
Raise Dead, and ZoC AoOs).

When NOT running (e.g. when the `.zip` modpack is shared with other players), the game automatically and
seamlessly runs Plan A inside Squirrel with zero external dependencies or frame lag.

Usage:
    python -m tools.headless_bb.rollout_server --port 18765 --rollouts 24 --horizon-rounds 3
    python -m tools.headless_bb.rollout_server --self-test
"""

from __future__ import annotations

import argparse
import atexit
import copy
import gzip
import hashlib
import json
import math
import os
import pathlib
import queue
import threading
import time
from collections import deque
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from typing import Any, Dict, List, Optional, Tuple

from .ai_policies import DEFAULT_CROWN_PARAMS, CrownJewelsAutopilotPolicy, VanillaReforgedPolicy
from .engine import HeadlessBattle

try:
    import headless_bb_rs as _RS_ENGINE
except Exception:
    _RS_ENGINE = None

try:
    from .ml.ranker_net import (
        Gen76RankerInference as _Gen76RankerInference,
        Gen79AfterstateInference as _Gen79AfterstateInference,
    )
except Exception:
    _Gen76RankerInference = None
    _Gen79AfterstateInference = None

BEST_PARAMS_FILE = pathlib.Path(__file__).resolve().parent / "data" / "best_crown_params.json"
ENEMY_BC_MODEL_BIN = pathlib.Path(__file__).resolve().parent / "data" / "enemy_bc_v1.bin"
GEN85_AFTERSTATE_ONNX = pathlib.Path(__file__).resolve().parent / "data" / "gen85_afterstate.onnx"
GEN85_AFTERSTATE_HEAD = pathlib.Path(__file__).resolve().parent / "data" / "gen85_afterstate_head.bin"
GEN84_AFTERSTATE_ONNX = pathlib.Path(__file__).resolve().parent / "data" / "gen84_afterstate_10m.onnx"
GEN84_AFTERSTATE_HEAD = pathlib.Path(__file__).resolve().parent / "data" / "gen84_afterstate_head.bin"
GEN83_AFTERSTATE_ONNX = pathlib.Path(__file__).resolve().parent / "data" / "gen83_afterstate_9m.onnx"
GEN83_AFTERSTATE_HEAD = pathlib.Path(__file__).resolve().parent / "data" / "gen83_afterstate_head.bin"
GEN82_AFTERSTATE_ONNX = pathlib.Path(__file__).resolve().parent / "data" / "gen82_afterstate_9m.onnx"
GEN82_AFTERSTATE_HEAD = pathlib.Path(__file__).resolve().parent / "data" / "gen82_afterstate_head.bin"
GEN82_EI1_AFTERSTATE_ONNX = pathlib.Path(__file__).resolve().parent / "data" / "gen82_ei1_9m.onnx"
GEN82_EI1_AFTERSTATE_HEAD = pathlib.Path(__file__).resolve().parent / "data" / "gen82_ei1_head.bin"
GEN81_AFTERSTATE_ONNX = pathlib.Path(__file__).resolve().parent / "data" / "gen81_afterstate_4m.onnx"
GEN81_AFTERSTATE_HEAD = pathlib.Path(__file__).resolve().parent / "data" / "gen81_afterstate_head.bin"
GEN80_AFTERSTATE_ONNX = pathlib.Path(__file__).resolve().parent / "data" / "gen80_afterstate_4m.onnx"
GEN80_AFTERSTATE_HEAD = pathlib.Path(__file__).resolve().parent / "data" / "gen80_afterstate_head.bin"
GEN79_AFTERSTATE_ONNX = pathlib.Path(__file__).resolve().parent / "data" / "gen79_afterstate_8m.onnx"
GEN79_AFTERSTATE_HEAD = pathlib.Path(__file__).resolve().parent / "data" / "gen79_afterstate_head.bin"
GEN78_RANKER_CKPT = pathlib.Path(__file__).resolve().parent / "data" / "gen78_ranker_4090.pt"
GEN78_POLICY_ONNX = pathlib.Path(__file__).resolve().parent / "data" / "gen78_ranker_v3.onnx"
GEN78_VALUE_ONNX = pathlib.Path(__file__).resolve().parent / "data" / "gen78_value_v3.onnx"
GEN77_RANKER_CKPT = pathlib.Path(__file__).resolve().parent / "data" / "gen77_ranker_4090.pt"
GEN76_RANKER_CKPT = pathlib.Path(__file__).resolve().parent / "data" / "gen76_ranker_4090.pt"
_RANKER_SINGLETON: Any = None
DEFAULT_LEAF_MODE = 4
DEFAULT_LEAF_BLEND_W = 0.25
DEFAULT_LEAF_HORIZON = 5
DEFAULT_PUCT_MAX_DEPTH = 6
DEFAULT_LIVE_PUCT_MAX_DEPTH = 8
DEFAULT_ENABLE_ENEMY_MIN_NODES = True
DEFAULT_USE_INTERNAL_NN_PRIORS = True
DEFAULT_NON_PALE_MACRO_MODE = "off"
DEFAULT_ATOMIC_ACCEPT_MARGIN = 7.6
DEFAULT_PALE_ACCEPT_MARGIN = 7.6
DEFAULT_PURE_PLAN_B_MODE = False
DEFAULT_PURE_PLAN_B_TIE_EPS = 0.35
DEFAULT_USE_U_PVE = False
DEFAULT_CRITICAL_BUDGET_MS = 780
DEFAULT_MENTOR_K_MULT = 1.65
DEFAULT_ENEMY_AGGRO_MODE = 0
_OVERRIDE_ATOMIC_MARGIN: Any = None
_OVERRIDE_PALE_MARGIN: Any = None
_OVERRIDE_MENTOR_K_MULT: Any = None
_OVERRIDE_LEAF_MODE: Any = None
_OVERRIDE_LEAF_BLEND_W: Any = None
_OVERRIDE_LEAF_HORIZON: Any = None
_PLAN_B_LOCK = threading.Lock()
PALE_JSON_KEYS = (
    "canCE", "canRaise", "canBgpRaise", "canSumS", "canSumZ", "canCurse",
    "canWeaken", "canInf", "canPoss", "canReforge", "canSChain", "canSBind", "canCShot", "canSStrike",
)


def _is_pale_actor_json(a: Dict[str, Any]) -> bool:
    return any(bool(a.get(k, False)) for k in PALE_JSON_KEYS)


def _is_pale_company_json(oath_v: int, actors_list: List[Dict[str, Any]]) -> bool:
    if oath_v > 0:
        return True
    return any(int(a.get("side", 1)) == 0 and _is_pale_actor_json(a) for a in actors_list)


def get_ranker_inference() -> Any:
    global _RANKER_SINGLETON
    if _RANKER_SINGLETON is None and _Gen76RankerInference is not None:
        force_g79 = os.environ.get("BB_FORCE_GEN79", "0") == "1"
        force_g80 = os.environ.get("BB_FORCE_GEN80", "0") == "1"
        force_g81 = os.environ.get("BB_FORCE_GEN81", "0") == "1"
        force_g82 = os.environ.get("BB_FORCE_GEN82", "0") == "1"
        force_g83 = os.environ.get("BB_FORCE_GEN83", "0") == "1"
        force_g84 = os.environ.get("BB_FORCE_GEN84", "0") == "1"
        if (not force_g79) and (not force_g80) and (not force_g81) and _Gen79AfterstateInference is not None:
            cand_pairs = (
                ((GEN82_AFTERSTATE_ONNX, GEN82_AFTERSTATE_HEAD), (GEN82_EI1_AFTERSTATE_ONNX, GEN82_EI1_AFTERSTATE_HEAD))
                if force_g82
                else (
                    (
                        (GEN83_AFTERSTATE_ONNX, GEN83_AFTERSTATE_HEAD),
                        (GEN82_AFTERSTATE_ONNX, GEN82_AFTERSTATE_HEAD),
                    )
                    if force_g83
                    else (
                        (
                            (GEN84_AFTERSTATE_ONNX, GEN84_AFTERSTATE_HEAD),
                            (GEN83_AFTERSTATE_ONNX, GEN83_AFTERSTATE_HEAD),
                        )
                        if force_g84
                        else (
                            (GEN85_AFTERSTATE_ONNX, GEN85_AFTERSTATE_HEAD),
                            (GEN84_AFTERSTATE_ONNX, GEN84_AFTERSTATE_HEAD),
                            (GEN83_AFTERSTATE_ONNX, GEN83_AFTERSTATE_HEAD),
                            (GEN82_AFTERSTATE_ONNX, GEN82_AFTERSTATE_HEAD),
                            (GEN82_EI1_AFTERSTATE_ONNX, GEN82_EI1_AFTERSTATE_HEAD),
                        )
                    )
                )
            )
            for ox_p, hd_p in cand_pairs:
                if ox_p.exists() and hd_p.exists():
                    try:
                        _RANKER_SINGLETON = _Gen79AfterstateInference(
                            onnx_path=ox_p,
                            head_path=hd_p,
                            prefer_trt=True,
                        )
                        break
                    except Exception:
                        _RANKER_SINGLETON = None
        if _RANKER_SINGLETON is None and (not force_g79) and (not force_g80) and _Gen79AfterstateInference is not None and GEN81_AFTERSTATE_ONNX.exists() and GEN81_AFTERSTATE_HEAD.exists():
            try:
                _RANKER_SINGLETON = _Gen79AfterstateInference(
                    onnx_path=GEN81_AFTERSTATE_ONNX,
                    head_path=GEN81_AFTERSTATE_HEAD,
                    prefer_trt=True,
                )
            except Exception:
                _RANKER_SINGLETON = None
        if _RANKER_SINGLETON is None and (not force_g79) and _Gen79AfterstateInference is not None and GEN80_AFTERSTATE_ONNX.exists() and GEN80_AFTERSTATE_HEAD.exists():
            try:
                _RANKER_SINGLETON = _Gen79AfterstateInference(
                    onnx_path=GEN80_AFTERSTATE_ONNX,
                    head_path=GEN80_AFTERSTATE_HEAD,
                    prefer_trt=True,
                )
            except Exception:
                _RANKER_SINGLETON = None
        if _RANKER_SINGLETON is None and _Gen79AfterstateInference is not None and GEN79_AFTERSTATE_ONNX.exists() and GEN79_AFTERSTATE_HEAD.exists():
            try:
                _RANKER_SINGLETON = _Gen79AfterstateInference(
                    onnx_path=GEN79_AFTERSTATE_ONNX,
                    head_path=GEN79_AFTERSTATE_HEAD,
                    prefer_trt=True,
                )
            except Exception:
                _RANKER_SINGLETON = None
        if _RANKER_SINGLETON is None and (GEN78_RANKER_CKPT.exists() or GEN78_POLICY_ONNX.exists()):
            try:
                _RANKER_SINGLETON = _Gen76RankerInference(
                    ckpt_path=GEN78_RANKER_CKPT if GEN78_RANKER_CKPT.exists() else None,
                    policy_onnx=GEN78_POLICY_ONNX if GEN78_POLICY_ONNX.exists() else None,
                    value_onnx=GEN78_VALUE_ONNX if GEN78_VALUE_ONNX.exists() else None,
                    prefer_ort=True,
                )
            except Exception:
                _RANKER_SINGLETON = None
        if _RANKER_SINGLETON is None:
            ckpt = GEN77_RANKER_CKPT if GEN77_RANKER_CKPT.exists() else GEN76_RANKER_CKPT
            if ckpt.exists():
                try:
                    _RANKER_SINGLETON = _Gen76RankerInference(ckpt)
                except Exception:
                    _RANKER_SINGLETON = False
    return None if _RANKER_SINGLETON is False else _RANKER_SINGLETON


ALL_REGIMES = (
    "R0_gen75_default",
    "R1_cover_screen",
    "R2_aggressive_hvt",
    "R3_counter_control",
)

ATOMIC_KIND_NAMES = {
    0: "base",
    1: "wait",
    2: "recover",
    3: "indomitable",
    4: "adrenaline",
    5: "shieldwall",
    6: "throw_net",
    7: "disarm",
    8: "stun",
    9: "push",
    10: "attack_alt",
    11: "decapitate",
    12: "take_aim",
    13: "aimed_shot",
    14: "rotation",
    15: "move_cover",
    16: "move_flank",
    17: "arrow_knee",
    18: "cover_ally",
    19: "footwork",
    24: "mentor_summon",
    25: "mentor_raise",
    26: "mentor_ce",
    27: "mentor_curse",
    28: "mentor_weaken",
    29: "mentor_infuse",
    30: "mentor_possess",
    31: "mentor_reforge",
    32: "shield_bash",
    33: "split_shield",
    34: "pocket_sand",
    35: "spearwall",
    37: "hook",
    38: "aoe_swing",
    39: "aoe_split",
    40: "aoe_reap_thresh",
    41: "fire_handgonne",
    42: "puncture",
    43: "riposte",
    44: "juggernaut_charge",
    45: "qh_swap",
    46: "move_engage",
    47: "move_retreat",
    48: "move_screen",
    49: "pale_nether_step",
    50: "pale_banshee_wail",
    51: "pale_horrific_wail",
    52: "pale_ghost_touch",
    53: "attack_primary",
    54: "step_and_attack",
    55: "move_anti_charge",
    56: "move_occupy_corpse",
}


def compute_live_map_md5(live_obj: Dict[str, Any]) -> str:
    """Compute a deterministic MD5 signature for a live public JSON map `(w, h, night, sorted non-flat tiles)`."""
    w = int(live_obj.get("w", 32))
    h = int(live_obj.get("h", 32))
    night = bool(live_obj.get("night", False))
    raw_tiles = live_obj.get("tiles", [])
    norm_tiles = []
    if isinstance(raw_tiles, list):
        for t in raw_tiles:
            if isinstance(t, (list, tuple)) and len(t) >= 6:
                x, y, lvl, bad, blk, blos = int(t[0]), int(t[1]), int(t[2]), int(t[3]), int(t[4]), int(t[5])
                if lvl != 0 or bad != 0 or blk != 0 or blos != 0:
                    norm_tiles.append((x, y, lvl, bad, blk, blos))
            elif isinstance(t, dict) and "x" in t and "y" in t:
                x, y = int(t["x"]), int(t["y"])
                lvl = int(t.get("lvl", 0))
                if lvl != 0:
                    norm_tiles.append((x, y, lvl, 0, 0, 0))
    norm_tiles.sort()
    blob = json.dumps({"w": w, "h": h, "n": night, "t": norm_tiles}, separators=(",", ":")).encode("utf-8")
    return hashlib.md5(blob).hexdigest()


class AsyncTelemetryWriter:
    """Non-blocking background writer dumping deduplicated `.jsonl.gz` live Plan B states.

    - Main thread only performs `queue.put_nowait(...)` (< 0.01 ms); drops immediately if queue is full.
    - Background worker computes `map_md5`, deduplicates by `(map_md5, round, rootId, ap)`, and appends
      self-contained gzip frames so even abrupt process termination leaves prior records 100% readable.
    """

    def __init__(
        self,
        out_dir: pathlib.Path,
        *,
        max_queue: int = 256,
        max_seen: int = 50000,
        session_tag: Optional[str] = None,
    ) -> None:
        self.out_dir = pathlib.Path(out_dir)
        self.out_dir.mkdir(parents=True, exist_ok=True)
        tag = session_tag or f"{time.strftime('%Y%m%d_%H%M%S')}_{os.getpid()}"
        self.out_path = self.out_dir / f"telemetry_{tag}.jsonl.gz"
        self._q: "queue.Queue[Optional[Tuple[str, Dict[str, Any]]]]" = queue.Queue(maxsize=max(16, int(max_queue)))
        self._seen_set: set = set()
        self._seen_order: deque = deque()
        self._max_seen = max(1000, int(max_seen))
        self.enqueued_count: int = 0
        self.written_count: int = 0
        self.dedup_skipped_count: int = 0
        self.dropped_count: int = 0
        self.error_count: int = 0
        self._closed = False
        self._stop_evt = threading.Event()
        self._worker = threading.Thread(target=self._run, name="bb_telemetry_writer", daemon=True)
        self._worker.start()

    def enqueue(self, live_json_str: str, meta: Dict[str, Any]) -> bool:
        """Non-blocking submission from HTTP handler thread (strictly < 0.05 ms)."""
        if self._closed:
            return False
        try:
            self._q.put_nowait((live_json_str, meta))
            self.enqueued_count += 1
            return True
        except queue.Full:
            self.dropped_count += 1
            return False

    def _remember_key(self, key: Tuple[str, int, int, int]) -> bool:
        if key in self._seen_set:
            return False
        self._seen_set.add(key)
        self._seen_order.append(key)
        if len(self._seen_order) > self._max_seen:
            old = self._seen_order.popleft()
            self._seen_set.discard(old)
        return True

    def _format_record(self, live_json_str: str, meta: Dict[str, Any]) -> Optional[bytes]:
        live_obj = json.loads(live_json_str)
        map_md5 = compute_live_map_md5(live_obj)
        rnd = int(live_obj.get("round", meta.get("round", 0)) or 0)
        root_id = int(live_obj.get("rootId", meta.get("rootId", -1)))
        ap = int(meta.get("ap", -1))
        if ap < 0:
            actors = live_obj.get("actors", [])
            if isinstance(actors, list):
                for a in actors:
                    if int(a.get("id", -2)) == root_id:
                        ap = int(a.get("ap", -1))
                        break
        dedup_key = (map_md5, rnd, root_id, ap)
        if not self._remember_key(dedup_key):
            self.dedup_skipped_count += 1
            return None
        rec = {
            "v": 1,
            "ts": float(meta.get("ts", time.time())),
            "map_md5": map_md5,
            "round": rnd,
            "rootId": root_id,
            "ap": ap,
            "mode_macro": bool(meta.get("mode_macro", False)),
            "decision": meta.get("decision", {}),
            "live": live_obj,
        }
        return (json.dumps(rec, separators=(",", ":")) + "\n").encode("utf-8")

    def _write_chunk(self, lines: List[bytes]) -> None:
        if not lines:
            return
        gz_frame = gzip.compress(b"".join(lines), compresslevel=5)
        with open(self.out_path, "ab") as f:
            f.write(gz_frame)
        self.written_count += len(lines)

    def _run(self) -> None:
        while True:
            try:
                item = self._q.get(timeout=0.5)
            except queue.Empty:
                if self._stop_evt.is_set():
                    break
                continue
            if item is None:
                self._q.task_done()
                break
            batch = [item]
            while len(batch) < 16:
                try:
                    nxt = self._q.get_nowait()
                except queue.Empty:
                    break
                if nxt is None:
                    self._q.task_done()
                    self._stop_evt.set()
                    break
                batch.append(nxt)
            out_lines: List[bytes] = []
            for live_str, meta in batch:
                try:
                    encoded = self._format_record(live_str, meta)
                    if encoded is not None:
                        out_lines.append(encoded)
                except Exception:
                    self.error_count += 1
                finally:
                    self._q.task_done()
            if out_lines:
                try:
                    self._write_chunk(out_lines)
                except Exception:
                    self.error_count += len(out_lines)
            if self._stop_evt.is_set() and self._q.empty():
                break

    def flush(self, timeout: float = 5.0) -> bool:
        deadline = time.perf_counter() + max(0.1, float(timeout))
        while self._q.unfinished_tasks > 0 and time.perf_counter() < deadline:
            time.sleep(0.01)
        return self._q.unfinished_tasks == 0

    def close(self, timeout: float = 5.0) -> None:
        if self._closed:
            return
        self._closed = True
        self._stop_evt.set()
        try:
            self._q.put(None, timeout=1.0)
        except queue.Full:
            pass
        self._worker.join(timeout=timeout)


_TELEMETRY_WRITER: Optional[AsyncTelemetryWriter] = None


def _compact_to_rust_live_json(payload: Dict[str, Any]) -> Tuple[str, int, List[Dict[str, Any]], int, int]:
    """Convert either new compact live public JSON (`actors`) or legacy `units` payload into Rust live public JSON."""
    if "actors" in payload and isinstance(payload["actors"], list):
        actors_list = payload["actors"]
        root_id = int(payload.get("rootId", payload.get("actor_id", -1)))
        root_uid = int(payload.get("rootUid", -1))
        if root_uid < 0 or root_uid >= len(actors_list):
            root_uid = 0
            for idx, a in enumerate(actors_list):
                if int(a.get("id", -2)) == root_id:
                    root_uid = idx
                    break
        w = int(payload.get("w", 32))
        h = int(payload.get("h", 32))
        live_obj = {
            "w": w,
            "h": h,
            "round": int(payload.get("round", 1)),
            "night": bool(payload.get("night", False)),
            "oath": int(payload.get("oath", 0)),
            "freeSkel": int(payload.get("freeSkel", 0)),
            "freeZomb": int(payload.get("freeZomb", 0)),
            "lichDep": bool(payload.get("lichDep", False)),
            "g82Living": bool(payload.get("g82Living", False)),
            "rootId": root_id,
            "tiles": payload.get("tiles", []),
            "actors": actors_list,
        }
        if "cPool" in payload and payload["cPool"] is not None:
            live_obj["cPool"] = int(payload["cPool"])
        elif "corpsePool" in payload and payload["corpsePool"] is not None:
            live_obj["cPool"] = int(payload["corpsePool"])
        if "csRem" in payload and payload["csRem"] is not None:
            live_obj["csRem"] = int(payload["csRem"])
        if "g83Tac" in payload and payload["g83Tac"] is not None:
            live_obj["g83Tac"] = int(payload["g83Tac"])
        if "tq" in payload and isinstance(payload["tq"], list):
            live_obj["tq"] = payload["tq"]
        if "tqPart" in payload:
            live_obj["tqPart"] = bool(payload["tqPart"])
        if "is_mirror" in payload:
            live_obj["is_mirror"] = bool(payload["is_mirror"])
        if "corpses" in payload:
            live_obj["corpses"] = payload["corpses"]
        if "useUPve" in payload or "use_u_pve" in payload:
            live_obj["useUPve"] = bool(payload.get("useUPve", payload.get("use_u_pve", DEFAULT_USE_U_PVE)))
        else:
            live_obj["useUPve"] = bool(DEFAULT_USE_U_PVE) and (not bool(payload.get("is_mirror", False)))
        if "maxCands" in payload or "max_cands" in payload:
            live_obj["maxCands"] = int(payload.get("maxCands", payload.get("max_cands", 32)))
        else:
            live_obj["maxCands"] = 32
        if "squadFocusId" in payload:
            live_obj["squadFocusId"] = int(payload["squadFocusId"])
        if "squadLine" in payload:
            live_obj["squadLine"] = int(payload["squadLine"])
        if "criticalBudgetMs" in payload or "critical_budget_ms" in payload:
            live_obj["criticalBudgetMs"] = int(payload.get("criticalBudgetMs", payload.get("critical_budget_ms", 0)))
        elif int(payload.get("budget_ms", 0) or 0) >= 480:
            live_obj["criticalBudgetMs"] = DEFAULT_CRITICAL_BUDGET_MS
        return json.dumps(live_obj, separators=(",", ":")), root_uid, actors_list, w, h
    cs = payload.get("compact_state", payload)
    units = cs.get("units", payload.get("units", []))
    actor_ext_id = int(payload.get("actor_id", cs.get("rootId", -1)))
    actors = []
    root_uid = 0
    for idx, u in enumerate(units):
        uid_val = int(u.get("id", u.get("uid", idx)))
        if uid_val == actor_ext_id:
            root_uid = idx
        perks = set(u.get("perks", []))
        effects = set(u.get("effects", []))
        flags = set(u.get("flags", []))
        actors.append({
            "id": uid_val,
            "side": int(u.get("side", 0)),
            "x": int(u.get("x", 10)),
            "y": int(u.get("y", 10)),
            "hp": int(u.get("hp", 80)),
            "hpMax": int(u.get("hp_max", u.get("hpMax", 80))),
            "bArm": int(u.get("body_arm", u.get("bArm", 120))),
            "bArmMax": int(u.get("bArmMax", u.get("body_arm", 120))),
            "hArm": int(u.get("head_arm", u.get("hArm", 100))),
            "hArmMax": int(u.get("hArmMax", u.get("head_arm", 100))),
            "fat": int(u.get("fat", 0)),
            "fatMax": int(u.get("fat_max", u.get("fatMax", 100))),
            "ap": int(u.get("ap", 9)),
            "apMax": int(u.get("ap_max", u.get("apMax", 9))),
            "msk": int(u.get("msk", 70)),
            "rsk": int(u.get("rsk", 45)),
            "mdef": int(u.get("mdef", 15)),
            "rdef": int(u.get("rdef", 10)),
            "init": int(u.get("init", 100)),
            "dMin": int(u.get("dmg_min", u.get("dMin", 40))),
            "dMax": int(u.get("dmg_max", u.get("dMax", 65))),
            "mor": int(u.get("morale", u.get("mor", 3))),
            "pAp": int(u.get("pri_ap", u.get("pAp", 6 if u.get("is_2h", False) else 4))),
            "pMaxR": int(u.get("reach", u.get("pMaxR", 6 if u.get("is_ranged", False) else 1))),
            "tm": int(u.get("tm", 0)),
            "us": int(u.get("us", 0)),
            "ws": int(u.get("ws", 0)),
            "bs": int(u.get("bs", 0)),
            "qhs": int(u.get("qhs", 0)),
            "is2H": bool(u.get("is_2h", u.get("is2H", False))),
            "isRng": bool(u.get("is_ranged", u.get("isRng", False))),
            "hasSh": bool(u.get("has_shield", u.get("hasSh", False))),
            "isUd": bool(u.get("isUd", "undead" in flags)),
            "isChief": bool(u.get("isChief", "isChief" in flags)),
            "isHvt": bool(u.get("isHvt", False)),
            "canRec": bool(u.get("canRec", "perk.recover" in perks)),
            "canInd": bool(u.get("canInd", "perk.indomitable" in perks)),
            "canAdr": bool(u.get("canAdr", "perk.adrenaline" in perks)),
            "canNet": bool(u.get("canNet", False)),
            "canStun": bool(u.get("canStun", False)),
            "canDis": bool(u.get("canDis", False)),
            "hasBF": bool(u.get("hasBF", "perk.battle_forged" in perks)),
            "hasNim": bool(u.get("hasNim", "perk.nimble" in perks)),
            "hasQH": bool(u.get("hasQH", "perk.quick_hands" in perks)),
            "isRoot": bool(u.get("isRoot", "effects.net" in effects)),
            "isStun": bool(u.get("isStun", "effects.stunned" in effects)),
            "isSW": bool(u.get("isSW", "effects.shieldwall" in effects)),
        })
    w = int(cs.get("w", 28))
    h = int(cs.get("h", 24))
    live_obj = {
        "w": w,
        "h": h,
        "round": int(payload.get("round", cs.get("round", 1))),
        "night": bool(payload.get("night", cs.get("night", False))),
        "oath": int(cs.get("oath", 0)),
        "rootId": actor_ext_id,
        "tiles": cs.get("tiles_sparse", cs.get("tiles", [])),
        "actors": actors,
    }
    cp_v = payload.get("cPool", cs.get("cPool", payload.get("corpsePool", cs.get("corpsePool"))))
    if cp_v is not None:
        live_obj["cPool"] = int(cp_v)
    csr_v = payload.get("csRem", cs.get("csRem"))
    if csr_v is not None:
        live_obj["csRem"] = int(csr_v)
    tq_v = payload.get("tq", cs.get("tq"))
    if isinstance(tq_v, list):
        live_obj["tq"] = tq_v
    if "tqPart" in payload or "tqPart" in cs:
        live_obj["tqPart"] = bool(payload.get("tqPart", cs.get("tqPart", False)))
    if "is_mirror" in payload or "is_mirror" in cs:
        live_obj["is_mirror"] = bool(payload.get("is_mirror", cs.get("is_mirror", False)))
    return json.dumps(live_obj, separators=(",", ":")), root_uid, actors, w, h


def evaluate_plan_b_rust_gpu(payload: Dict[str, Any], default_budget_ms: int = 385) -> Dict[str, Any]:
    """Gen 79 Phase 1 Plan B: RTX 4090 FP16 K=12/K=5 Multi-Unit PUCT + 12-16 Beliefs (<= 400ms hard cap)."""
    t0 = time.perf_counter()
    if _RS_ENGINE is None:
        return {"ok": False, "error": "headless_bb_rs_unavailable"}
    budget_ms = max(15, min(780, int(payload.get("budget_ms", default_budget_ms))))
    n_beliefs = max(2, min(16, int(payload.get("n_beliefs", 16))))
    mode_macro = bool(payload.get("mode_macro", False))
    fallback_regime = max(0, min(3, int(payload.get("fallback_regime", 0))))
    rng_seed = int(payload.get("crn_seed", payload.get("rng_seed", 79001))) & 0x7FFFFFFF
    pure_plan_b_mode = bool(payload.get("pure_plan_b_mode", DEFAULT_PURE_PLAN_B_MODE))
    tie_eps = float(payload.get("tie_eps", DEFAULT_PURE_PLAN_B_TIE_EPS))
    if (not mode_macro) and (_OVERRIDE_ATOMIC_MARGIN is not None):
        accept_margin = float(_OVERRIDE_ATOMIC_MARGIN)
    else:
        raw_margin = float(payload.get("accept_margin", 8.0 if mode_macro else DEFAULT_ATOMIC_ACCEPT_MARGIN))
        # Clamp legacy 9.0 / 14.0 payload margins down to calibrated Gen 82 DEFAULT_ATOMIC_ACCEPT_MARGIN when un-overridden
        accept_margin = (
            min(raw_margin, DEFAULT_ATOMIC_ACCEPT_MARGIN)
            if (not mode_macro and (abs(raw_margin - 14.0) < 1e-3 or abs(raw_margin - 9.0) < 1e-3))
            else raw_margin
        )
    cur_round = int(payload.get("round", payload.get("compact_state", {}).get("round", 1)))
    default_macro = "off" if os.environ.get("BB_FORCE_GEN82", "").strip() == "1" else "strict_lcb"
    non_pale_macro_mode = str(payload.get("non_pale_macro_mode", default_macro))
    ranker = get_ranker_inference()
    onnx_s = str(getattr(ranker, "onnx_path", "")) if ranker is not None else ""
    is_as_v4 = ranker is not None and getattr(ranker, "supports_afterstate_v4", False)
    engine_tag = (
        "gen84_rust_4090_afterstate_10m"
        if (is_as_v4 and "gen84_afterstate" in onnx_s)
        else (
            "gen83_rust_4090_afterstate_9m"
            if (is_as_v4 and "gen83_afterstate" in onnx_s)
            else (
                "gen82_rust_4090_afterstate_9m"
                if (is_as_v4 and ("gen82_afterstate" in onnx_s or "gen82_ei1" in onnx_s))
                else (
                    "gen81_rust_4090_afterstate_4m"
                    if (is_as_v4 and "gen81_afterstate_4m" in onnx_s)
                    else (
                        "gen80_rust_4090_afterstate_4m"
                        if (is_as_v4 and "gen80_afterstate_4m" in onnx_s)
                        else (
                            "gen79_rust_4090_afterstate_8m"
                            if is_as_v4
                            else "gen79_rust_4090_puct_k12"
                        )
                    )
                )
            )
        )
    )

    # Restrict macro switching to R1 & R2 opening/fog reveal only.
    if mode_macro and cur_round > 2:
        elapsed_ms = round((time.perf_counter() - t0) * 1000.0, 2)
        return {
            "ok": True,
            "engine": engine_tag,
            "mode_macro": True,
            "active_regime": ALL_REGIMES[fallback_regime],
            "regime_idx": fallback_regime,
            "switched": False,
            "override_active": False,
            "action_kind": "base",
            "best_idx": fallback_regime,
            "best_kind": 0,
            "best_target_uid": -1,
            "target_ext_id": -1,
            "best_dest_tile": -1,
            "dest_x": -1,
            "dest_y": -1,
            "max_depth": 0,
            "gap": 0.0,
            "scores": [0.0, 0.0, 0.0, 0.0],
            "cand_q": [0.0, 0.0, 0.0, 0.0],
            "cand_visits": [0, 0, 0, 0],
            "nn_probs": None,
            "nn_value": 0.0,
            "nn_ms": 0.0,
            "total_sims": 0,
            "payload_bytes": 0,
            "elapsed_ms": elapsed_ms,
        }

    live_json, root_uid, actors_list, map_w, map_h = _compact_to_rust_live_json(payload)
    oath_v = int(payload.get("oath", payload.get("compact_state", {}).get("oath", 0)))
    is_pale_co = _is_pale_company_json(oath_v, actors_list)
    is_mir_req = bool(payload.get("is_mirror", payload.get("compact_state", {}).get("is_mirror", False)))
    if mode_macro and (is_mir_req or ((not is_pale_co) and non_pale_macro_mode == "off")):
        elapsed_ms = round((time.perf_counter() - t0) * 1000.0, 2)
        return {
            "ok": True,
            "engine": engine_tag,
            "mode_macro": True,
            "active_regime": ALL_REGIMES[fallback_regime],
            "regime_idx": fallback_regime,
            "switched": False,
            "override_active": False,
            "action_kind": "base",
            "best_idx": fallback_regime,
            "best_kind": 0,
            "best_target_uid": -1,
            "target_ext_id": -1,
            "best_dest_tile": -1,
            "dest_x": -1,
            "dest_y": -1,
            "max_depth": 0,
            "gap": 0.0,
            "scores": [0.0, 0.0, 0.0, 0.0],
            "cand_q": [0.0, 0.0, 0.0, 0.0],
            "cand_visits": [0, 0, 0, 0],
            "nn_probs": None,
            "nn_value": 0.0,
            "nn_ms": 0.0,
            "total_sims": 0,
            "payload_bytes": len(live_json.encode("utf-8")),
            "elapsed_ms": elapsed_ms,
        }

    # Dynamic budget scaling (Rust also performs 60-100ms statistical early stop on obvious turns!)
    if (not mode_macro) and budget_ms >= 220:
        n_vis_foes = sum(1 for a in actors_list if int(a.get("side", 0)) == 1)
        root_a = actors_list[root_uid] if (0 <= root_uid < len(actors_list)) else {}
        r_hp_pct = float(root_a.get("hp", 100)) / max(1.0, float(root_a.get("hpMax", 100)))
        is_chief_or_crisis = _is_pale_actor_json(root_a) or (r_hp_pct <= 0.55)
        if not is_chief_or_crisis:
            if n_vis_foes <= 4:
                budget_ms = min(budget_ms, 180)
            elif n_vis_foes <= 7:
                budget_ms = min(budget_ms, 280)

    leaf_m = int(_OVERRIDE_LEAF_MODE) if _OVERRIDE_LEAF_MODE is not None else int(payload.get("leaf_mode", DEFAULT_LEAF_MODE))
    leaf_w = float(_OVERRIDE_LEAF_BLEND_W) if _OVERRIDE_LEAF_BLEND_W is not None else float(payload.get("leaf_blend_w", DEFAULT_LEAF_BLEND_W))
    leaf_h = int(_OVERRIDE_LEAF_HORIZON) if _OVERRIDE_LEAF_HORIZON is not None else int(payload.get("leaf_horizon", DEFAULT_LEAF_HORIZON))
    default_d = DEFAULT_LIVE_PUCT_MAX_DEPTH if budget_ms >= 220 else DEFAULT_PUCT_MAX_DEPTH
    puct_d = int(payload.get("puct_max_depth", default_d))
    use_int_nn = bool(payload.get("use_internal_nn_priors", DEFAULT_USE_INTERNAL_NN_PRIORS))
    en_min = bool(payload.get("enable_enemy_min_nodes", DEFAULT_ENABLE_ENEMY_MIN_NODES))
    en_aggro = int(payload.get("enemy_aggro_mode", DEFAULT_ENEMY_AGGRO_MODE))

    nn_probs = None
    nn_logits = None
    nn_val = 0.0
    nn_ms = 0.0
    shared_root_nn = use_int_nn and is_as_v4
    if (not shared_root_nn) and ranker is not None and (mode_macro or getattr(ranker, "supports_atomic_v2", False)):
        try:
            nn_out = ranker.predict_from_json(live_json, root_uid=root_uid, mode_macro=mode_macro, compute_value=False)
            nn_probs = nn_out["probs"]
            nn_logits = nn_out["logits"]
            nn_val = float(nn_out["value"])
            nn_ms = float(nn_out["infer_ms"])
        except Exception:
            nn_probs = None
            nn_logits = None

    rem_budget = max(15, min(740, int(budget_ms - nn_ms)))
    rs_res = json.loads(
        _RS_ENGINE.ismcts_select_action(
            live_json, root_uid, rem_budget, n_beliefs, nn_probs, fallback_regime, rng_seed, mode_macro,
            leaf_w, leaf_h, puct_d, leaf_m, use_int_nn, en_min, 0, en_aggro,
        )
    )
    if nn_probs is None and rs_res.get("root_priors") is not None:
        nn_probs = [float(x) for x in rs_res["root_priors"]]
        nn_val = float(rs_res.get("root_value", 0.0))
        nn_ms = float(rs_res.get("root_nn_ms", 0.0))
    cand_q = [float(x) for x in rs_res["cand_q"]]
    cand_diff = [float(x) for x in rs_res.get("cand_diff", [0.0] * len(cand_q))]
    cand_se = [float(x) for x in rs_res.get("cand_se", [0.0] * len(cand_q))]
    cand_lcb = [float(x) for x in rs_res.get("cand_lcb", cand_q)]
    best_idx = int(rs_res["best_idx"])
    best_kind = int(rs_res["best_kind"])
    best_target_uid = int(rs_res["best_target_uid"])
    best_dest_tile = int(rs_res["best_dest_tile"])
    max_depth = int(rs_res.get("max_depth", 1))
    cand_meta = rs_res.get("cand_meta", [])

    n_vis_ranged = sum(1 for a in actors_list if int(a.get("side", 0)) == 1 and bool(a.get("isRng", False)))
    n_vis_beasts = sum(1 for a in actors_list if int(a.get("side", 0)) == 1 and (bool(a.get("isBeast", False)) or bool(a.get("isUnhold", False))))
    n_my_shields = sum(
        1 for a in actors_list
        if int(a.get("side", 1)) == 0 and bool(a.get("hasSh", False)) and not bool(a.get("isSum", False))
    )
    heavy_beast_rush = (n_vis_beasts >= 4 and n_vis_ranged == 0 and n_my_shields >= 2)

    active_regime = ALL_REGIMES[fallback_regime]
    regime_idx = fallback_regime
    switched = False
    override_active = False
    gap = 0.0
    combined = list(cand_diff)

    if mode_macro and len(cand_diff) == 4 and cur_round <= 2:
        best_blend = fallback_regime
        best_eff = -1e9
        for i in range(4):
            if i == fallback_regime:
                continue
            if is_pale_co:
                if i in (2, 3):
                    continue
                if i == 0 and fallback_regime != 0:
                    lcb_0 = cand_diff[0] - 0.90 * cand_se[0]
                    if lcb_0 >= 2.0 and lcb_0 > best_eff:
                        best_eff = lcb_0
                        best_blend = 0
                    continue
                if i == 1:
                    if n_vis_ranged >= 2:
                        lcb_1 = cand_diff[1] - 0.90 * cand_se[1]
                        if lcb_1 <= 0.0:
                            continue
                        combined[1] = lcb_1
                        if lcb_1 >= 10.0 and lcb_1 > best_eff:
                            best_eff = lcb_1
                            best_blend = 1
                    elif heavy_beast_rush:
                        lcb_1 = cand_diff[1] - 0.85 * cand_se[1]
                        combined[1] = lcb_1
                        if lcb_1 >= 4.0 and lcb_1 > best_eff:
                            best_eff = lcb_1
                            best_blend = 1
            elif non_pale_macro_mode == "strict_lcb":
                if i == 2:
                    continue
                n_my_ranged = sum(
                    1 for a in actors_list
                    if int(a.get("side", 1)) == 0 and bool(a.get("isRng", False)) and not bool(a.get("isSum", False))
                )
                if i == 1:
                    if n_vis_ranged < 3 or n_vis_ranged <= n_my_ranged:
                        continue
                    lcb_1 = cand_diff[1] - 0.85 * cand_se[1]
                    combined[1] = lcb_1
                    if lcb_1 >= 4.0 and lcb_1 > best_eff:
                        best_eff = lcb_1
                        best_blend = 1
                elif i == 3:
                    lcb_3 = cand_diff[3] - 0.95 * cand_se[3]
                    combined[3] = lcb_3
                    if lcb_3 >= 6.0 and lcb_3 > best_eff:
                        best_eff = lcb_3
                        best_blend = 3
                elif i == 0 and fallback_regime != 0:
                    lcb_0 = cand_diff[0] - 1.10 * cand_se[0]
                    combined[0] = lcb_0
                    if lcb_0 >= 14.0 and lcb_0 > best_eff:
                        best_eff = lcb_0
                        best_blend = 0
        best_idx = best_blend
        if best_blend != fallback_regime:
            gap = best_eff
            regime_idx = best_blend
            active_regime = ALL_REGIMES[regime_idx]
            switched = True
    elif not mode_macro and len(cand_diff) >= 2:
        from .plan_b_policy import compute_adaptive_margin_decision
        cand_visits = [int(x) for x in rs_res.get("cand_visits", [0] * len(cand_diff))]
        cand_kinds = [int(cand_meta[i][0]) if i < len(cand_meta) else 0 for i in range(len(cand_diff))]
        is_root_chief = (0 <= root_uid < len(actors_list) and _is_pale_actor_json(actors_list[root_uid]))
        ra = actors_list[root_uid] if (0 <= root_uid < len(actors_list)) else {}
        rx, ry = int(ra.get("x", 0)), int(ra.get("y", 0))
        rq, rr = rx, ry - (rx >> 1)
        adj_foes = 0
        adj_unhold = False
        for a_e in actors_list:
            if int(a_e.get("side", 0)) != 1:
                continue
            ex, ey = int(a_e.get("x", -99)), int(a_e.get("y", -99))
            eq, er = ex, ey - (ex >> 1)
            dist = (abs(rq - eq) + abs(rr - er) + abs((rq + rr) - (eq + er))) >> 1
            if dist == 1:
                adj_foes += 1
                if bool(a_e.get("isUnhold", False)) or (bool(a_e.get("isBeast", False)) and int(a_e.get("hpMax", 0)) >= 350):
                    adj_unhold = True
        r_hp_pct = float(ra.get("hp", 100)) / max(1.0, float(ra.get("hpMax", 100)))
        healthy_solo_sw = (adj_foes <= 1 and r_hp_pct >= 0.65)
        pale_m = float(_OVERRIDE_PALE_MARGIN) if _OVERRIDE_PALE_MARGIN is not None else accept_margin
        base_m = pale_m if (is_pale_co and _OVERRIDE_PALE_MARGIN is not None) else accept_margin
        m_k = float(_OVERRIDE_MENTOR_K_MULT) if _OVERRIDE_MENTOR_K_MULT is not None else DEFAULT_MENTOR_K_MULT
        chosen_alt, gap = compute_adaptive_margin_decision(
            cand_diff,
            cand_se,
            cand_visits,
            cand_kinds,
            nn_probs,
            base_m=base_m,
            leaf_mode=leaf_m,
            rem_budget_ms=rem_budget,
            n_public_actors=len(actors_list),
            is_root_chief=is_root_chief,
            mentor_k_mult=m_k,
            adj_unhold=adj_unhold,
            healthy_solo_sw=healthy_solo_sw,
            pure_plan_b_mode=pure_plan_b_mode,
            tie_eps=tie_eps,
            total_sims=int(rs_res.get("total_sims", 0)),
        )
        best_idx = chosen_alt
        if chosen_alt > 0:
            if best_idx < len(cand_meta):
                best_kind = int(cand_meta[best_idx][0])
                best_target_uid = int(cand_meta[best_idx][1])
                best_dest_tile = int(cand_meta[best_idx][2])
            if best_kind != 0:
                override_active = True
        else:
            best_kind = 0
            best_target_uid = -1
            best_dest_tile = -1

    target_ext_id = -1
    if 0 <= best_target_uid < len(actors_list):
        target_ext_id = int(actors_list[best_target_uid].get("id", -1))
    if best_kind == 45 and best_dest_tile < -1:
        dest_x, dest_y = best_dest_tile, -1
    else:
        dest_x = int(rs_res.get("best_dest_x", -1)) if best_idx == int(rs_res["best_idx"]) else -1
        dest_y = int(rs_res.get("best_dest_y", -1)) if best_idx == int(rs_res["best_idx"]) else -1
        if dest_x < 0 and best_dest_tile >= 0 and map_h > 0:
            dest_x = best_dest_tile // map_h
            dest_y = best_dest_tile % map_h
            if not (0 <= dest_x < map_w and 0 <= dest_y < map_h):
                dest_x, dest_y = -1, -1

    elapsed_ms = round((time.perf_counter() - t0) * 1000.0, 2)
    focus_target_id = target_ext_id if target_ext_id >= 0 else int(payload.get("squadFocusId", -1))
    line_anchor = dest_x if (dest_x >= 0 and best_kind in (15, 16, 46, 47, 48, 55, 56)) else int(payload.get("squadLine", 0))
    out = {
        "ok": True,
        "engine": engine_tag,
        "mode_macro": mode_macro,
        "active_regime": active_regime,
        "regime_idx": regime_idx,
        "switched": switched,
        "override_active": override_active,
        "action_kind": ATOMIC_KIND_NAMES.get(best_kind, "base"),
        "best_idx": best_idx,
        "best_kind": best_kind,
        "best_target_uid": best_target_uid,
        "target_ext_id": target_ext_id,
        "best_dest_tile": best_dest_tile,
        "dest_x": dest_x,
        "dest_y": dest_y,
        "focus_target_id": focus_target_id,
        "line_anchor": line_anchor,
        "critical_ext": bool(rs_res.get("critical_ext", False)),
        "max_depth": max_depth,
        "min_nodes_expanded": int(rs_res.get("min_nodes_expanded", 0)),
        "gap": round(float(gap), 3),
        "scores": [round(float(x), 3) for x in combined],
        "cand_q": [round(float(x), 3) for x in cand_q],
        "cand_visits": rs_res["cand_visits"],
        "nn_probs": nn_probs,
        "nn_value": round(nn_val, 4),
        "nn_ms": round(nn_ms, 2),
        "total_sims": int(rs_res["total_sims"]),
        "payload_bytes": len(live_json.encode("utf-8")),
        "elapsed_ms": elapsed_ms,
    }
    tw = _TELEMETRY_WRITER
    if tw is not None:
        root_a = actors_list[root_uid] if (0 <= root_uid < len(actors_list)) else {}
        tw.enqueue(
            live_json,
            {
                "ts": time.time(),
                "round": cur_round,
                "rootId": int(root_a.get("id", payload.get("rootId", -1))),
                "ap": int(root_a.get("ap", -1)),
                "mode_macro": mode_macro,
                "decision": {
                    "engine": engine_tag,
                    "active_regime": active_regime,
                    "switched": switched,
                    "override_active": override_active,
                    "action_kind": out["action_kind"],
                    "gap": out["gap"],
                    "total_sims": out["total_sims"],
                    "elapsed_ms": elapsed_ms,
                },
            },
        )
    return out


def load_tuned_params() -> Dict[str, float]:
    p = dict(DEFAULT_CROWN_PARAMS)
    if BEST_PARAMS_FILE.exists():
        try:
            p.update(json.loads(BEST_PARAMS_FILE.read_text("utf-8")))
        except Exception:
            pass
    # Avoid nested micro-rollouts inside fast stochastic Monte Carlo playouts
    p["g61_micro_rollout_22ply"] = 0.0
    return p


def build_snapshot_from_compact_state(cs: Dict[str, Any]) -> Dict[str, Any]:
    """Convert compact live tactical JSON sent by Squirrel/CoherentUI into `HeadlessBattle` snapshot format."""
    w = int(cs.get("w", 28))
    h = int(cs.get("h", 28))
    elev_map = {(int(t["x"]), int(t["y"])): int(t.get("lvl", 0)) for t in cs.get("tiles", []) if "x" in t and "y" in t}
    blk_set = set((int(t["x"]), int(t["y"])) for t in cs.get("blocked", []) if isinstance(t, dict) and "x" in t)

    raw_tiles = []
    for x in range(w):
        for y in range(h):
            if (x & 1) == 0:
                deltas = [(0, 1), (1, 0), (1, -1), (0, -1), (-1, -1), (-1, 0)]
            else:
                deltas = [(0, 1), (1, 1), (1, 0), (0, -1), (-1, 0), (-1, 1)]
            nbs = []
            for dx, dy in deltas:
                nx, ny = x + dx, y + dy
                nbs.append([nx, ny] if (0 <= nx < w and 0 <= ny < h) else [-1, -1])
            is_blk = 1 if (x, y) in blk_set else 0
            raw_tiles.append([x, y, elev_map.get((x, y), 0), 1, 0, is_blk, is_blk, nbs])

    actors = []
    for u in cs.get("units", []):
        uid_val = int(u.get("id", u.get("uid", 0)))
        tx = max(0, min(w - 1, int(u.get("x", 10))))
        ty = max(0, min(h - 1, int(u.get("y", 10))))
        is_rng = bool(u.get("is_ranged", False))
        is_2h = bool(u.get("is_2h", False))
        has_sh = bool(u.get("has_shield", False))
        reach = int(u.get("reach", 6 if is_rng else 1))
        dmin = int(u.get("dmg_min", 40))
        dmax = int(u.get("dmg_max", 65))
        arm_m = float(u.get("arm_mult", 1.1))
        dir_m = float(u.get("dir_mult", 0.35))
        sk_id = str(u.get("pri_skill", "actives.quick_shot" if is_rng else ("actives.strike" if reach == 2 else "actives.slash")))
        sk_ap = int(u.get("pri_ap", 4 if not is_2h else (5 if reach == 2 else 6)))

        skills = [{
            "id": sk_id,
            "cls": sk_id.split(".")[-1],
            "ap": sk_ap,
            "fat": int(u.get("pri_fat", 12)),
            "minR": 2 if (is_rng and "bolt" not in sk_id) else 1,
            "maxR": reach,
            "maxLvl": 4 if is_rng else 1,
            "isAtk": True,
            "isRanged": is_rng,
            "isAOE": False,
            "isWep": True,
            "isTargeted": True,
            "dirMult": dir_m,
        }]
        if has_sh:
            skills.append({
                "id": "actives.shieldwall",
                "cls": "shieldwall",
                "ap": 4,
                "fat": 20,
                "minR": 0,
                "maxR": 0,
                "maxLvl": 0,
                "isAtk": False,
                "isRanged": False,
                "isAOE": False,
                "isWep": False,
                "isTargeted": False,
                "dirMult": 0.0,
            })

        main_item = {
            "id": "weapon.live_main",
            "script": "weapon",
            "name": "weapon",
            "slot": 0,
            "isMelee": not is_rng,
            "isRanged": is_rng,
            "is2H": is_2h,
            "isBow": is_rng,
            "cond": 60,
            "condMax": 60,
            "dmgMin": dmin,
            "dmgMax": dmax,
            "armMult": arm_m,
            "dirMult": dir_m,
            "rMin": 2 if is_rng else 1,
            "rMax": reach,
            "ammo": 10 if is_rng else 0,
            "ammoMax": 10 if is_rng else 0,
            "isLoaded": True,
        }
        off_item = {
            "id": "shield.live_off",
            "script": "shield",
            "name": "shield",
            "slot": 1,
            "isShield": True,
            "cond": 48,
            "condMax": 48,
            "mdef": 20,
            "rdef": 20,
        } if has_sh else None
        body_arm = int(u.get("body_arm", u.get("body_armor", 150)))
        head_arm = int(u.get("head_arm", u.get("head_armor", 140)))
        base_arm = u.get("base_arm", [0, 0])
        if not isinstance(base_arm, (list, tuple)) or len(base_arm) < 2:
            base_arm = [0, 0]
        msk = int(u.get("msk", 75))
        rsk = int(u.get("rsk", 75 if is_rng else 40))
        mdef = int(u.get("mdef", 22))
        rdef = int(u.get("rdef", 12))
        brav = int(u.get("brav", 65))
        init_v = int(u.get("init", 90))
        side_i = int(u.get("side", 0))

        actors.append({
            "id": uid_val,
            "slot": int(u.get("slot", -1)),
            "faction": int(u.get("faction", 1 if side_i == 0 else 3)),
            "side": "P" if side_i == 0 else "E",
            "name": str(u.get("name", f"u{uid_val}")),
            "cls": str(u.get("cls", "human")),
            "x": tx,
            "y": ty,
            "morale": int(u.get("morale", 3)),
            "maxMorale": 4,
            "hp": int(u.get("hp", 80)),
            "hpMax": int(u.get("hp_max", 80)),
            "ap": int(u.get("ap", 9)),
            "apMax": int(u.get("ap_max", 9)),
            "fat": int(u.get("fat", 10)),
            "fatMax": int(u.get("fat_max", 100)),
            "fatRec": 15,
            "vision": 7,
            "idealRange": reach,
            "nimbleMult": float(u.get("nimble", 1.0)),
            "flags": list(u.get("flags", [])),
            "perks": list(u.get("perks", [])),
            "effects": list(u.get("effects", [])),
            "skills": skills,
            "baseProps": {"msk": msk, "rsk": rsk, "mdef": mdef, "rdef": rdef, "brav": brav, "init": init_v, "baseArm": [int(base_arm[0]), int(base_arm[1])]},
            "props": {
                "msk": msk,
                "rsk": rsk,
                "mdef": mdef,
                "rdef": rdef,
                "brav": brav,
                "dmgMin": dmin,
                "dmgMax": dmax,
                "dmgRegMult": 1.0,
                "dmgArmMult": arm_m,
                "dmgTotMult": 1.0,
                "meleeMult": 1.0,
                "rangedMult": 1.0,
                "dirMult": dir_m,
                "dirAdd": 0.0,
                "dirMeleeAdd": 0.0,
                "dirRangedAdd": 0.0,
                "headChance": 25,
                "headMult": 1.5,
                "fatDealtMult": 1.0,
                "reach": 4,
                "offRI": 0,
                "defRI": 0,
                "bonusRA": 0,
                "affReach": True,
                "surrBonus": 5.0,
                "surrDef": 0.0,
                "recvTot": 1.0,
                "recvReg": 1.0,
                "recvArm": 1.0,
                "recvMelee": 1.0,
                "recvRanged": 1.0,
                "rerollDef": 0,
                "immStun": False,
                "immRoot": False,
                "immKB": False,
                "immDisarm": False,
                "immBleed": False,
                "immDaze": False,
                "affDying": True,
                "affFleeing": True,
                "tgtAttr": 1.0,
                "specShield": has_sh,
            },
            "items": {
                "main": main_item,
                "off": off_item,
                "body": {"id": "armor.b", "slot": 2, "cond": body_arm, "condMax": max(1, body_arm)},
                "head": {"id": "helm.h", "slot": 3, "cond": head_arm, "condMax": max(1, head_arm)},
                "ammo": {"id": "ammo.a", "slot": 5, "ammo": 10, "ammoMax": 10} if is_rng else None,
                "acc": None,
                "bag": [],
            },
            "agent": {"cls": "military_melee_agent"},
        })

    return {
        "key": "live_rollout",
        "kind": str(cs.get("kind", "champ")),
        "camp": str(cs.get("camp", "Live")),
        "seed": int(cs.get("seed", 101)),
        "oath": int(cs.get("oath", 1)),
        "map": {"width": w, "height": h, "tiles": raw_tiles},
        "actors": actors,
        "_corpses": list(cs.get("corpses", [])),
        "_live_round": int(cs.get("round", 2)),
        "_turn_queue_ids": [int(x) for x in cs.get("turn_queue", [])],
    }


def _clone_actor_fast(a):
    c = copy.copy(a)
    c.flags = set(a.flags)
    c.perks = set(a.perks)
    c.effects = set(a.effects)
    c.bleed_stacks = list(a.bleed_stacks)
    c.vanquisher_tiles = set(a.vanquisher_tiles)
    c.hit_enemies_reach = set(a.hit_enemies_reach)
    c.form_visited_tiles = set(a.form_visited_tiles)
    if a.main is not None:
        c.main = copy.copy(a.main)
    if a.off is not None:
        c.off = copy.copy(a.off)
    if a.body is not None:
        c.body = copy.copy(a.body)
    if a.head is not None:
        c.head = copy.copy(a.head)
    if a.ammo is not None:
        c.ammo = copy.copy(a.ammo)
    c.bag = [copy.copy(bi) for bi in a.bag]
    return c


def step_battle_horizon(
    b: HeadlessBattle,
    player_policy: CrownJewelsAutopilotPolicy,
    enemy_policy: VanillaReforgedPolicy,
    horizon_rounds: int,
    max_plies: int = 40,
) -> float:
    """Advance `b` stochastically for up to `horizon_rounds` (capped at `max_plies` unit turns) and score terminal state."""
    b.player_policy = player_policy
    target_round = b.round + max(1, horizon_rounds)
    plies = 0

    while b.round <= target_round and plies < max_plies:
        ended, _ = b.is_battle_over()
        if ended:
            break
        if not b.turn_queue:
            if b.round >= target_round:
                break
            b.start_new_round()
            continue

        while b.turn_queue and plies < max_plies:
            ended, _ = b.is_battle_over()
            if ended:
                break
            uid = b.turn_queue.pop(0)
            actor = b.actors[uid]
            if not actor.alive or actor.is_turn_done:
                continue
            plies += 1
            if not actor.wait_spent:
                if not b.on_actor_turn_start(actor):
                    continue
            is_auto = actor.side == 0 and (actor.faction == 1 or actor.is_lich or actor.faction == 2)
            pol = player_policy if is_auto else enemy_policy
            safety = 0
            did_wait_h = False
            while actor.alive and not actor.is_turn_done and actor.can_continue_turn() and safety < 10:
                safety += 1
                ended, _ = b.is_battle_over()
                if ended:
                    break
                if actor.ap < 2 and actor.can_second_wind_wait():
                    b.wait_actor_turn(actor)
                    did_wait_h = True
                    break
                res = pol.step_turn(b, actor)
                if res == "WAIT":
                    b.wait_actor_turn(actor)
                    did_wait_h = True
                    break
                elif res == "END" or not res:
                    if actor.can_second_wind_wait():
                        b.wait_actor_turn(actor)
                        did_wait_h = True
                    else:
                        actor.is_turn_done = True
                    break
            if not did_wait_h and actor.alive and not actor.is_turn_done:
                actor.is_turn_done = True
            if actor.alive and actor.is_turn_done:
                b.on_actor_turn_end(actor)

    ended, winner = b.is_battle_over()
    p_hp_rem = sum(a.hp for a in b.actors if a.alive and a.side == 0 and not a.is_summon)
    if ended:
        if winner == 0:
            return 180.0 + p_hp_rem * 0.35 - plies * 1.2
        return -180.0 - plies * 0.5

    score = 0.0
    for a in b.actors:
        if not a.alive:
            if a.side == 0 and not a.is_summon:
                is_avatar = "isChief" in a.flags or "IsPlayerCharacter" in a.flags
                is_banner = a.cls in ("standard_bearer", "rf_sergeant", "rf_marshal") or "actives.rally_the_troops" in a.skills
                score -= 60.0 if is_avatar else (42.0 if is_banner else (12.0 if (a.is_lich and b.oath == 1) else 30.0))
            elif a.side != 0:
                score += 24.0 + (9.0 if b.oath == 2 else (5.5 if b.oath == 1 else 0.0))
            continue
        ehp_val = a.hp * 0.45 + (a.body_armor + a.head_armor * 0.5) * 0.12
        if a.side == 0:
            if "isChief" in a.flags or "IsPlayerCharacter" in a.flags:
                w = 1.85
            elif a.cls in ("standard_bearer", "rf_sergeant", "rf_marshal") or "actives.rally_the_troops" in a.skills:
                w = 1.52
            elif a.is_armed_ranged:
                w = 1.34
            elif a.is_lich:
                w = 0.85 if b.oath == 1 else 1.12
            elif a.is_summon:
                w = 0.38
            elif not a.has_shield and "undead" not in a.flags and ("perk.duelist" in a.perks or a.hp_max <= 85 or a.body_armor_max <= 115):
                w = 1.44
            elif not a.has_shield and "undead" not in a.flags:
                w = 1.20
            else:
                w = 1.05
            score += ehp_val * w * 0.25
        else:
            m_mult = 0.35 if a.morale == 0 else (0.68 if a.morale == 1 else 1.0)
            score -= ehp_val * m_mult * 0.25
    return score


def evaluate_candidates_mc(
    payload: Dict[str, Any],
    player_policy: CrownJewelsAutopilotPolicy,
    enemy_policy: VanillaReforgedPolicy,
    default_rollouts: int = 24,
    default_horizon: int = 3,
) -> Dict[str, Any]:
    t0 = time.perf_counter()
    snap = payload.get("snapshot")
    if snap is None and "compact_state" in payload:
        snap = build_snapshot_from_compact_state(payload["compact_state"])
    elif snap is None and "units" in payload:
        snap = build_snapshot_from_compact_state(payload)
    if snap is None:
        raise ValueError("Missing 'snapshot', 'compact_state', or 'units' in payload")

    actor_ext_id = int(payload["actor_id"])
    candidates: List[Dict[str, Any]] = list(payload.get("candidates", []))
    n_rollouts = max(4, min(64, int(payload.get("rollouts", default_rollouts))))
    horizon_rounds = max(1, min(5, int(payload.get("horizon_rounds", default_horizon))))
    max_plies = max(12, min(60, int(payload.get("max_plies", 36))))

    if not candidates:
        return {"ok": True, "best_idx": 0, "scores": [], "elapsed_ms": 0.0}

    base_b = HeadlessBattle(snap, rng_seed=1001)
    for c_dict in snap.get("_corpses", []):
        cx, cy = int(c_dict.get("x", -1)), int(c_dict.get("y", -1))
        if 0 <= cx < base_b.width and 0 <= cy < base_b.height:
            ct = int(base_b.grid_lookup[cx, cy])
            if ct >= 0:
                base_b.corpse_actor[ct] = -2 if bool(c_dict.get("pale_shot", False)) else -1
                base_b.corpse_used[ct] = 0
                base_b.corpse_max_hp[ct] = int(c_dict.get("hp", 95))
                base_b.corpse_armor[ct] = int(c_dict.get("arm", 120))
    base_b.rebuild_corpse_index()

    id_to_uid = {a.orig_id: a.uid for a in base_b.actors}
    if actor_ext_id not in id_to_uid:
        return {"ok": False, "error": f"actor_id {actor_ext_id} not found"}
    root_uid = id_to_uid[actor_ext_id]

    live_round = int(snap.get("_live_round", max(1, base_b.round)))
    base_b.round = live_round
    if live_round >= 2:
        base_b.company_contact = True
    tq_ext = snap.get("_turn_queue_ids", [])
    if tq_ext:
        base_b.turn_queue = [id_to_uid[eid] for eid in tq_ext if eid in id_to_uid and eid != actor_ext_id]
    else:
        order_init = sorted(
            [a for a in base_b.actors if a.alive and a.uid != root_uid and not a.is_turn_done],
            key=lambda x: x.effective_initiative(),
            reverse=True,
        )
        base_b.turn_queue = [a.uid for a in order_init]

    base_seed = int(payload.get("crn_seed", 1337))
    scores: List[float] = []
    for c_idx, cand in enumerate(candidates):
        tot = 0.0
        kind = str(cand.get("kind", "attack"))
        dest_tile = int(cand.get("dest_tile", -1))
        if dest_tile < 0 and "dest_x" in cand and "dest_y" in cand:
            dx, dy = int(cand["dest_x"]), int(cand["dest_y"])
            if 0 <= dx < base_b.width and 0 <= dy < base_b.height:
                dest_tile = int(base_b.grid_lookup[dx, dy])
        if dest_tile < 0:
            dest_tile = base_b.actors[root_uid].tile
        tgt_ext_id = int(cand.get("target_id", cand.get("target_uid", -1)))
        sk_id = str(cand.get("skill_id", ""))

        for r_i in range(n_rollouts):
            # Strict Common Random Numbers (CRN): never mix candidate index `c_idx` into RNG seeds so
            # permuting `candidates` leaves every candidate score and ranking 100% invariant.
            roll_seed = base_seed + r_i * 7919
            b = base_b.clone_for_rollout(
                rng_seed=roll_seed,
                ai_rng_seed=roll_seed * 2654435761 + 12345,
            )

            root = b.actors[root_uid]
            if 0 <= dest_tile < b.n_tiles and dest_tile != root.tile and b.occ_actor[dest_tile] < 0:
                mv_ap = min(root.ap, max(2, b.tile_dist(root.tile, dest_tile) * 2))
                b.move_actor_along_path(root, dest_tile, mv_ap, mv_ap * 2, b.tile_dist(root.tile, dest_tile))

            if kind == "wait" and not root.wait_spent:
                b.wait_actor_turn(root)
            elif kind == "shieldwall":
                sw = root.skills.get("actives.shieldwall")
                if sw is not None and root.ap >= sw.ap:
                    root.ap -= sw.ap
                    root.effects.add("effects.shieldwall")
                if root.ap >= 4:
                    b.turn_queue.insert(0, root.uid)
                else:
                    root.is_turn_done = True
            else:
                tgt_uid = id_to_uid.get(tgt_ext_id, -1)
                sk = root.skills.get(sk_id) or player_policy._best_primary_attack_skill(root)
                if tgt_uid >= 0 and sk is not None and b.actors[tgt_uid].alive and root.ap >= sk.ap:
                    root.ap -= sk.ap
                    b.execute_attack_hit(root, b.actors[tgt_uid], sk, allow_diversion=sk.is_ranged)
                if root.alive and root.ap >= 4:
                    b.turn_queue.insert(0, root.uid)
                else:
                    root.is_turn_done = True

            tot += step_battle_horizon(b, player_policy, enemy_policy, horizon_rounds=horizon_rounds, max_plies=max_plies)

        scores.append(round(tot / float(n_rollouts), 3))

    best_idx = max(range(len(scores)), key=lambda i: scores[i])
    elapsed_ms = round((time.perf_counter() - t0) * 1000.0, 2)
    return {
        "ok": True,
        "best_idx": best_idx,
        "scores": scores,
        "rollouts": n_rollouts,
        "horizon_rounds": horizon_rounds,
        "elapsed_ms": elapsed_ms,
    }


class RolloutRequestHandler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    disable_nagle_algorithm = True
    player_policy: CrownJewelsAutopilotPolicy = None  # type: ignore
    enemy_policy: VanillaReforgedPolicy = None  # type: ignore
    default_rollouts: int = 24
    default_horizon: int = 3

    def log_message(self, format: str, *args: Any) -> None:
        return

    def handle_expect_100(self) -> bool:
        self.send_response_only(100, "Continue")
        self.end_headers()
        self.wfile.flush()
        return True

    def _send_json(self, code: int, obj: Dict[str, Any]) -> None:
        raw = json.dumps(obj).encode("utf-8")
        self.send_response(code)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(raw)))
        self.send_header("Connection", "keep-alive")
        self.send_header("Access-Control-Allow-Origin", "*")
        self.send_header("Access-Control-Allow-Methods", "GET, POST, OPTIONS")
        self.send_header("Access-Control-Allow-Headers", "Content-Type")
        self.send_header("Access-Control-Max-Age", "86400")
        self.end_headers()
        self.wfile.write(raw)
        self.wfile.flush()

    def do_OPTIONS(self) -> None:
        self._send_json(200, {"ok": True})

    def do_GET(self) -> None:
        if self.path.startswith("/health"):
            rk = get_ranker_inference()
            onnx_s = str(getattr(rk, "onnx_path", "")) if rk is not None else ""
            onnx_name = os.path.basename(onnx_s) if onnx_s else "none"
            is_as_v4 = _RS_ENGINE is not None and rk is not None and getattr(rk, "supports_afterstate_v4", False)
            eng = (
                "gen85_rust_4090_afterstate_10m"
                if (is_as_v4 and "gen85_afterstate" in onnx_s)
                else (
                    "gen84_rust_4090_afterstate_10m"
                    if (is_as_v4 and "gen84_afterstate" in onnx_s)
                    else (
                    "gen83_rust_4090_afterstate_9m"
                    if (is_as_v4 and "gen83_afterstate" in onnx_s)
                    else (
                        "gen82_rust_4090_afterstate_9m"
                        if (is_as_v4 and ("gen82_afterstate" in onnx_s or "gen82_ei1" in onnx_s))
                        else (
                            "gen81_rust_4090_afterstate_4m"
                            if (is_as_v4 and "gen81_afterstate_4m" in onnx_s)
                            else (
                                "gen80_rust_4090_afterstate_4m"
                                if (is_as_v4 and "gen80_afterstate_4m" in onnx_s)
                                else (
                                    "gen79_rust_4090_afterstate_8m"
                                    if is_as_v4
                                    else ("gen79_rust_4090_puct_k12" if _RS_ENGINE is not None else "headless_bb_numba_mc")
                                )
                            )
                        )
                    )
                )
            )
            )
            samples = list(RolloutRequestHandler.plan_b_lat_samples)
            sims_samples = list(RolloutRequestHandler.plan_b_sims_samples)
            samples.sort()
            def _pct(arr: list[float], q: float) -> float:
                if not arr:
                    return 0.0
                idx = min(len(arr) - 1, max(0, int((len(arr) - 1) * q)))
                return round(float(arr[idx]), 2)
            self._send_json(200, {
                "ok": True,
                "engine": eng,
                "model": onnx_name,
                "protocol_version": "gen85.skillslot8_ebc.v1",
                "rules_version": "gen85.1_9_0.v1",
                "rust_ready": _RS_ENGINE is not None,
                "ranker_ready": rk is not None,
                "enemy_bc_loaded": bool(_RS_ENGINE.ebc_is_loaded()) if (_RS_ENGINE is not None and hasattr(_RS_ENGINE, "ebc_is_loaded")) else False,
                "telemetry_enabled": _TELEMETRY_WRITER is not None,
                "pid": os.getpid(),
                "hard_cap_ms": 780,
                "default_rollouts": self.default_rollouts,
                "default_horizon_rounds": self.default_horizon,
                "requests_served": RolloutRequestHandler.plan_b_req_count,
                "busy_count": RolloutRequestHandler.plan_b_busy_count,
                "p50_ms": _pct(samples, 0.50),
                "p95_ms": _pct(samples, 0.95),
                "p99_ms": _pct(samples, 0.99),
                "max_ms": _pct(samples, 1.00),
                "avg_sims": round(sum(sims_samples) / len(sims_samples), 1) if sims_samples else 0.0,
            })
        else:
            self._send_json(404, {"ok": False, "error": "not_found"})

    plan_b_req_count: int = 0
    plan_b_busy_count: int = 0
    plan_b_lat_samples: list[float] = []
    plan_b_sims_samples: list[int] = []
    trace_jsonl_path: Any = None

    def do_POST(self) -> None:
        if self.path.startswith("/shutdown"):
            client_ip = str(self.client_address[0]) if self.client_address else ""
            if client_ip not in ("127.0.0.1", "::1", "localhost"):
                self._send_json(403, {"ok": False, "error": "loopback_only"})
                return
            self._send_json(200, {"ok": True, "shutting_down": True})
            threading.Thread(target=self.server.shutdown, daemon=True).start()
            return
        if self.path.startswith("/plan_b_decide"):
            try:
                n_bytes = int(self.headers.get("Content-Length", "0"))
                body = json.loads(self.rfile.read(n_bytes).decode("utf-8"))
                t_start_wall = time.time()
                t_start_perf = time.perf_counter()
                if not _PLAN_B_LOCK.acquire(timeout=0.06):
                    RolloutRequestHandler.plan_b_busy_count += 1
                    self._send_json(200, {"ok": False, "busy": True, "elapsed_ms": 60.0})
                    return
                try:
                    res = evaluate_plan_b_rust_gpu(body, default_budget_ms=300)
                finally:
                    _PLAN_B_LOCK.release()
                t_end_wall = time.time()
                t_end_perf = time.perf_counter()
                RolloutRequestHandler.plan_b_req_count += 1
                RolloutRequestHandler.plan_b_lat_samples.append(float(res.get("elapsed_ms", 0.0)))
                if not bool(res.get("mode_macro", False)):
                    RolloutRequestHandler.plan_b_sims_samples.append(int(res.get("total_sims", 0)))
                cnt = RolloutRequestHandler.plan_b_req_count
                if RolloutRequestHandler.trace_jsonl_path:
                    try:
                        rec = {
                            "seq": cnt,
                            "ts_start": t_start_wall,
                            "ts_end": t_end_wall,
                            "perf_start": t_start_perf,
                            "perf_end": t_end_perf,
                            "round": int(body.get("round", 0) or 0),
                            "mode_macro": bool(res.get("mode_macro", False)),
                            "elapsed_ms": float(res.get("elapsed_ms", 0.0)),
                            "nn_ms": float(res.get("nn_ms", 0.0)),
                            "total_sims": int(res.get("total_sims", 0)),
                            "switched": bool(res.get("switched", False)),
                            "override_active": bool(res.get("override_active", False)),
                            "action_kind": str(res.get("action_kind", "base")),
                            "engine": str(res.get("engine", "")),
                        }
                        with open(RolloutRequestHandler.trace_jsonl_path, "a", encoding="utf-8") as tf:
                            tf.write(json.dumps(rec, separators=(",", ":")) + "\n")
                    except Exception:
                        pass
                if cnt <= 10 or cnt % 10 == 0:
                    print(
                        f"[PlanB #{cnt}] R{body.get('round')} macro={res.get('mode_macro')} reg={res.get('active_regime')} "
                        f"sw={res.get('switched')} ov={res.get('override_active')} act={res.get('action_kind')} "
                        f"gap={res.get('gap')} sims={res.get('total_sims')} {res.get('elapsed_ms')}ms ({res.get('payload_bytes')}B)",
                        flush=True,
                    )
                self._send_json(200, res)
            except Exception as exc:
                print(f"[PlanB ERR] {exc}", flush=True)
                self._send_json(400, {"ok": False, "error": str(exc)})
            return
        if not self.path.startswith("/rollout_eval"):
            self._send_json(404, {"ok": False, "error": "not_found"})
            return
        try:
            n_bytes = int(self.headers.get("Content-Length", "0"))
            body = json.loads(self.rfile.read(n_bytes).decode("utf-8"))
            if body.get("use_rust_ismcts", False) and _RS_ENGINE is not None:
                res = evaluate_plan_b_rust_gpu(body, default_budget_ms=360)
            else:
                res = evaluate_candidates_mc(
                    body,
                    self.player_policy,
                    self.enemy_policy,
                    default_rollouts=self.default_rollouts,
                    default_horizon=self.default_horizon,
                )
            self._send_json(200, res)
        except Exception as exc:
            self._send_json(400, {"ok": False, "error": str(exc)})


def run_self_test() -> None:
    p_pol = CrownJewelsAutopilotPolicy(load_tuned_params())
    e_pol = VanillaReforgedPolicy()
    sample = {
        "compact_state": {
            "round": 2,
            "oath": 1,
            "w": 18,
            "h": 18,
            "units": [
                {"id": 10, "side": 0, "x": 7, "y": 8, "hp": 95, "hp_max": 95, "msk": 85, "mdef": 28, "ap": 9, "is_2h": True, "dmg_min": 65, "dmg_max": 95},
                {"id": 11, "side": 0, "x": 7, "y": 9, "hp": 110, "hp_max": 110, "msk": 72, "mdef": 42, "ap": 9, "has_shield": True},
                {"id": 20, "side": 1, "x": 9, "y": 8, "hp": 32, "hp_max": 85, "msk": 78, "mdef": 10, "ap": 9, "is_2h": True, "dmg_min": 70, "dmg_max": 100, "body_arm": 25},
                {"id": 21, "side": 1, "x": 9, "y": 10, "hp": 90, "hp_max": 90, "msk": 68, "mdef": 38, "ap": 9, "has_shield": True, "body_arm": 210},
            ],
            "turn_queue": [20, 11, 21],
        },
        "actor_id": 10,
        "rollouts": 24,
        "horizon_rounds": 3,
        "candidates": [
            {"kind": "move_atk", "dest_x": 8, "dest_y": 8, "target_id": 20, "skill_id": "actives.slash"},
            {"kind": "move_atk", "dest_x": 8, "dest_y": 9, "target_id": 21, "skill_id": "actives.slash"},
        ],
    }
    evaluate_candidates_mc(sample, p_pol, e_pol, default_rollouts=4, default_horizon=2)
    res = evaluate_candidates_mc(sample, p_pol, e_pol, default_rollouts=24, default_horizon=3)
    print(f"[Self-Test] MC Rollout Result: {json.dumps(res)}", flush=True)
    assert res["ok"] and res["best_idx"] == 0, f"Expected lethal wounded 2H kill (idx 0) to beat full-armor shield tank (idx 1), got {res}"
    # Verify strict CRN candidate-order permutation invariance
    sample_swapped = copy.deepcopy(sample)
    sample_swapped["candidates"] = list(reversed(sample["candidates"]))
    res_sw = evaluate_candidates_mc(sample_swapped, p_pol, e_pol, default_rollouts=24, default_horizon=3)
    assert res_sw["ok"] and res_sw["scores"] == list(reversed(res["scores"])) and res_sw["best_idx"] == 1, (
        f"CRN permutation invariance failed: orig={res['scores']} swapped={res_sw['scores']}"
    )
    print(f"[Self-Test] CRN Permutation Invariance PASS: {res['scores']} == reversed({res_sw['scores']})", flush=True)

    # Verify Gen 76 Plan B Rust 24-core IS-MCTS + RTX 4090 Ranker latency <= 300ms hard cap
    if _RS_ENGINE is not None:
        _ = evaluate_plan_b_rust_gpu(sample, default_budget_ms=120)  # warm-up
        latencies = []
        last_pb = None
        for i in range(10):
            s2 = copy.deepcopy(sample)
            s2["crn_seed"] = 7600 + i
            s2["mode_macro"] = (i % 2 == 0)
            last_pb = evaluate_plan_b_rust_gpu(s2, default_budget_ms=160)
            assert last_pb["ok"] and last_pb["elapsed_ms"] <= 300.0, f"Plan B latency breach: {last_pb}"
            latencies.append(last_pb["elapsed_ms"])
        latencies.sort()
        print(
            f"[Self-Test] Gen76 Plan B Rust+4090 PASS: P50={latencies[5]:.1f}ms Max={latencies[-1]:.1f}ms (<=300ms) | "
            f"sims={last_pb['total_sims']} payload={last_pb['payload_bytes']}B nn_ms={last_pb['nn_ms']}ms",
            flush=True,
        )


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--host", default="127.0.0.1")
    ap.add_argument("--port", type=int, default=18765)
    ap.add_argument("--rollouts", type=int, default=24)
    ap.add_argument("--horizon-rounds", type=int, default=3)
    ap.add_argument("--trace-jsonl", default="", help="Optional JSONL path to log every /plan_b_decide timestamp & latency")
    ap.add_argument("--dump-telemetry-dir", default="", help="Optional directory for async non-blocking deduplicated live telemetry (.jsonl.gz)")
    ap.add_argument("--atomic-margin", type=float, default=None, help="Optional override for atomic accept_margin")
    ap.add_argument("--pale-margin", type=float, default=None, help="Optional override for pale atomic accept_margin")
    ap.add_argument("--mentor-k-mult", type=float, default=None, help="Optional override for Pale mentor k_mult")
    ap.add_argument("--leaf-mode", type=int, default=None, help="Optional override for MCTS leaf_mode (0/3/4/5)")
    ap.add_argument("--leaf-blend-w", type=float, default=None, help="Optional override for MCTS leaf_blend_w")
    ap.add_argument("--leaf-horizon", type=int, default=None, help="Optional override for MCTS leaf_horizon (H_cut)")
    ap.add_argument("--enemy-bc", default="", help="Optional path to Enemy BC binary model (default: data/enemy_bc_v1.bin)")
    ap.add_argument("--no-enemy-bc", action="store_true", help="Disable auto-loading Enemy BC model")
    ap.add_argument("--self-test", action="store_true")
    args = ap.parse_args()

    if _RS_ENGINE is not None and hasattr(_RS_ENGINE, "ebc_load_model") and not args.no_enemy_bc and os.environ.get("BB_DISABLE_EBC", "0") != "1":
        ebc_p = pathlib.Path(args.enemy_bc) if args.enemy_bc else ENEMY_BC_MODEL_BIN
        if ebc_p.exists():
            try:
                print(f"[headless_bb] Enemy BC loaded: {_RS_ENGINE.ebc_load_model(str(ebc_p))}", flush=True)
            except Exception as _ebc_exc:
                print(f"[headless_bb] WARNING: Failed to load Enemy BC ({ebc_p}): {_ebc_exc}", flush=True)

    global _OVERRIDE_ATOMIC_MARGIN, _OVERRIDE_PALE_MARGIN, _OVERRIDE_MENTOR_K_MULT, _OVERRIDE_LEAF_MODE, _OVERRIDE_LEAF_BLEND_W, _OVERRIDE_LEAF_HORIZON, _TELEMETRY_WRITER
    if args.atomic_margin is not None:
        _OVERRIDE_ATOMIC_MARGIN = float(args.atomic_margin)
    if args.pale_margin is not None:
        _OVERRIDE_PALE_MARGIN = float(args.pale_margin)
    if args.mentor_k_mult is not None:
        _OVERRIDE_MENTOR_K_MULT = float(args.mentor_k_mult)
    if args.leaf_mode is not None:
        _OVERRIDE_LEAF_MODE = int(args.leaf_mode)
    if args.leaf_blend_w is not None:
        _OVERRIDE_LEAF_BLEND_W = float(args.leaf_blend_w)
    if args.leaf_horizon is not None:
        _OVERRIDE_LEAF_HORIZON = int(args.leaf_horizon)

    if args.self_test:
        run_self_test()
        return

    p_pol = CrownJewelsAutopilotPolicy(load_tuned_params())
    e_pol = VanillaReforgedPolicy()
    run_self_test()

    if args.dump_telemetry_dir:
        _TELEMETRY_WRITER = AsyncTelemetryWriter(pathlib.Path(args.dump_telemetry_dir))
        atexit.register(_TELEMETRY_WRITER.close)
        print(f"[headless_bb] Async live telemetry enabled -> {_TELEMETRY_WRITER.out_path}", flush=True)

    RolloutRequestHandler.player_policy = p_pol
    RolloutRequestHandler.enemy_policy = e_pol
    RolloutRequestHandler.default_rollouts = args.rollouts
    RolloutRequestHandler.default_horizon = args.horizon_rounds
    RolloutRequestHandler.trace_jsonl_path = args.trace_jsonl or None

    srv = ThreadingHTTPServer((args.host, args.port), RolloutRequestHandler)
    print(f"[headless_bb] Rolling-Horizon MC Coprocessor listening on http://{args.host}:{args.port} (rollouts={args.rollouts}, horizon={args.horizon_rounds}R)", flush=True)
    try:
        srv.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        srv.server_close()
        if _TELEMETRY_WRITER is not None:
            _TELEMETRY_WRITER.close()
            print(
                f"[headless_bb] Telemetry closed: written={_TELEMETRY_WRITER.written_count} "
                f"dedup={_TELEMETRY_WRITER.dedup_skipped_count} dropped={_TELEMETRY_WRITER.dropped_count}",
                flush=True,
            )


if __name__ == "__main__":
    main()
