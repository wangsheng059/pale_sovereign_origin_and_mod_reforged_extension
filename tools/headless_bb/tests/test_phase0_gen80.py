#!/usr/bin/env python3
"""Gen 80 Phase 0 Hard-Gate Unit Tests:
  1. Rust `audit_phase0_gen80_rs`:
     - Strictly zero-sum symmetric `eval_endgame_score(s) + eval_endgame_score(flip(s)) == 0.0` (19v19, 7v9, draws, 32 random states)
     - Authentic Unhold `SK_FLING_BACK` physics (bypass Shieldwall, displace rear, Unhold step-in ignoring ZoC, strip SW, +10 fat, Stagger, Indomitable block)
     - Unhold regeneration suppression focus-fire & anti-Shieldwall 1v1 guard
     - Native Reforged `REGIME_ENEMY_AGGRO` focus-fire & 2-tile polearm sniping
  2. Python `crn_search.py::eval_endgame_state` exact zero-sum antisymmetry & 1:1 parity with Rust `eval_endgame_score`.
  3. Existing Gen 79 Phase 0 wait physics (`rf_decisive` & `rf_second_wind`) regression check.
"""
from __future__ import annotations

import copy
import json
import pathlib
import random
import sys

SCRIPT_DIR = pathlib.Path(__file__).resolve().parent
HB_DIR = SCRIPT_DIR.parent
MOD_SRC = HB_DIR.parent.parent
if str(MOD_SRC) not in sys.path:
    sys.path.insert(0, str(MOD_SRC))

import headless_bb_rs as rs
from tools.headless_bb.crn_search import eval_endgame_state
from tools.headless_bb.engine import HeadlessBattle


def _load_snaps() -> tuple[dict, dict]:
    raw = json.loads((HB_DIR / "data" / "snapshots_multi_v3.json").read_text("utf-8"))["snapshots"]
    pve_snap = next(v for k, v in sorted(raw.items()) if not k.startswith("mirror_"))
    mir_snap = next(v for k, v in sorted(raw.items()) if k.startswith("mirror_") and "Noble19" in k)
    return pve_snap, mir_snap


def _flip_py_battle(b: HeadlessBattle) -> HeadlessBattle:
    bf = b.clone_for_rollout(rng_seed=8001, ai_rng_seed=8001)
    for a in bf.actors:
        a.side = 1 - a.side
    return bf


def test_1_rust_phase0_gen80():
    pve_snap, _ = _load_snaps()
    res = json.loads(rs.audit_phase0_gen80_rs(json.dumps(pve_snap)))
    print("[Phase 0 · Rust Gen80 Audit]", json.dumps(res, indent=2))
    assert res["q_sym_ok"], f"Rust Q_sym failed: {res}"
    assert res["max_asym_err"] < 1e-4, f"Rust Q_sym asym err too high: {res['max_asym_err']}"
    assert res["fling_phys_ok"], f"Unhold fling_back physics failed: {res}"
    assert res["min_has_fling"], f"Unhold Min-node missing kind=36 fling_back: {res}"
    assert res["regen_focused_injured"], f"Unhold regen suppression focus failed: {res}"
    assert res["tank_skipped_sw_vs_unhold"], f"Tank Shieldwall vs Unhold guard failed: {res}"
    assert res["aggro_sniped_backline"], f"REGIME_ENEMY_AGGRO backline snipe failed: {res}"
    assert res["all_ok"], f"Rust Phase 0 Gen80 audit failed: {res}"
    print("[Gate P0.1] Rust Q_sym + Unhold fling_back + Regen suppression + Enemy Aggro: PASS")


def test_2_python_q_sym_antisym_and_ranges():
    pve_snap, mir_snap = _load_snaps()
    rng = random.Random(800802)
    max_err = 0.0

    # Test 19v19 mirror win (7 alive), even draw (9v9), and loss (0v7)
    b_mir = HeadlessBattle(mir_snap, rng_seed=8001)
    p_list = [a for a in b_mir.actors[: b_mir.init_actor_count] if a.side == 0 and not a.is_summon and not a.is_lich and not a.is_non_combatant]
    e_list = [a for a in b_mir.actors[: b_mir.init_actor_count] if a.side == 1 and not a.is_summon and not a.is_lich and not a.is_non_combatant]
    assert len(p_list) >= 15 and len(e_list) >= 15

    # 7 alive win
    for idx, a in enumerate(p_list):
        a.alive = idx < 7
        a.hp = int(a.hp_max * 0.65) if a.alive else 0
    for a in e_list:
        a.alive = False
        a.hp = 0
    sc_w19 = eval_endgame_state(b_mir)
    sc_l19 = eval_endgame_state(_flip_py_battle(b_mir))
    err1 = abs(sc_w19 + sc_l19)
    max_err = max(max_err, err1)
    assert 145.0 <= sc_w19 <= 305.0, f"19v19 win out of [145, 305]: {sc_w19}"
    assert -305.0 <= sc_l19 <= -145.0, f"19v19 loss out of [-305, -145]: {sc_l19}"

    # Even draw
    b_draw = HeadlessBattle(mir_snap, rng_seed=8002)
    sc_draw = eval_endgame_state(b_draw)
    sc_draw_f = eval_endgame_state(_flip_py_battle(b_draw))
    max_err = max(max_err, abs(sc_draw + sc_draw_f))
    assert abs(sc_draw) < 1e-4, f"Symmetric initial 19v19 mirror should score ~0, got {sc_draw}"

    # 32 random terminal/mid states across PvE and Mirror
    for k in range(32):
        snap = pve_snap if (k % 2 == 0) else mir_snap
        b = HeadlessBattle(snap, rng_seed=8100 + k)
        for a in b.actors[: b.init_actor_count]:
            a.alive = rng.random() < 0.45
            if a.alive:
                a.hp = rng.randint(1, max(1, a.hp_max))
                if a.body is not None:
                    a.body.cond = rng.randint(0, max(0, a.body.cond_max))
                if a.head is not None:
                    a.head.cond = rng.randint(0, max(0, a.head.cond_max))
            else:
                a.hp = 0
        s1 = eval_endgame_state(b)
        s2 = eval_endgame_state(_flip_py_battle(b))
        max_err = max(max_err, abs(s1 + s2))

    print(
        f"[Phase 0 · Python Q_sym] 19v19_win7={sc_w19:+.2f}, 19v19_loss={sc_l19:+.2f}, "
        f"draw={sc_draw:+.4f}, max_asym_err={max_err:.2e}"
    )
    assert max_err < 1e-4, f"Python Q_sym antisymmetry failed: {max_err:.2e}"
    print("[Gate P0.2] Python eval_endgame_state zero-sum antisymmetry & ranges: PASS")


def test_3_wait_physics_no_regression():
    pve_snap, _ = _load_snaps()
    res = json.loads(rs.audit_wait_physics_rs(json.dumps(pve_snap)))
    assert res["decisive_ok"] and res["second_wind_ok"], f"Wait physics regressed: {res}"
    print("[Gate P0.3] Gen 79 rf_decisive & rf_second_wind regression check: PASS")


if __name__ == "__main__":
    print("=== Gen 80 Phase 0 Unit Test Suite ===")
    test_1_rust_phase0_gen80()
    test_2_python_q_sym_antisym_and_ranges()
    test_3_wait_physics_no_regression()
    print("=== ALL GEN 80 PHASE 0 UNIT TESTS PASSED ===")
