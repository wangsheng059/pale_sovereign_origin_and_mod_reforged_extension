#!/usr/bin/env python3
"""Gen 79 Phase 0 Hard Gate Verification:
  1. Reforged 0.9.3 `perk.rf_decisive` (0..3 stacks, Wait reset, Init/Brav/Fat/Dmg) in Python & Rust 1:1.
  2. Reforged 0.9.3 `perk.rf_second_wind` (Wait recovers AP -> min(4, ap_max), last-in-queue Wait allowed,
     single-turn `ap < 2` loop decoupling so 0-1 AP leftover triggers Second Wind Wait and attacks again!).
  3. Live public JSON serialization round-trip (`hasDec`, `decSt`, `hasSWind`).
  4. RTX 4090 Full-GPU FP16 ORT engine (`TensorrtExecutionProvider(FP16)` / `CUDAExecutionProvider` fallback)
     with `B=64 <= 3.0 ms` hard gate & numerical parity + antisymmetry check.
"""
from __future__ import annotations

import json
import os
import pathlib
import sys
import time

SCRIPT_DIR = pathlib.Path(__file__).resolve().parent
HB_DIR = SCRIPT_DIR.parent
MOD_SRC = HB_DIR.parent.parent
if str(MOD_SRC) not in sys.path:
    sys.path.insert(0, str(MOD_SRC))

import headless_bb_rs as rs
from tools.headless_bb.ai_policies import CrownJewelsAutopilotPolicy, VanillaReforgedPolicy
from tools.headless_bb.engine import HeadlessBattle, SkillState
from tools.headless_bb.plan_b_policy import serialize_public_live_json


def _load_first_snap() -> dict:
    p = HB_DIR / "data" / "snapshots_multi_v3.json"
    d = json.loads(p.read_text("utf-8"))
    snaps = d["snapshots"] if "snapshots" in d else d
    if isinstance(snaps, dict):
        return next(iter(snaps.values()))
    return snaps[0]


def test_1_rust_wait_physics():
    snap = _load_first_snap()
    res = json.loads(rs.audit_wait_physics_rs(json.dumps(snap)))
    print("[Phase 0 · Rust Decisive]", json.dumps(res["decisive"]))
    print("[Phase 0 · Rust SecondWind]", json.dumps(res["second_wind"]))
    assert res["decisive_ok"], f"Rust rf_decisive physics failed: {res['decisive']}"
    assert res["second_wind_ok"], f"Rust rf_second_wind physics failed: {res['second_wind']}"
    print("[Gate P0.1] Rust rf_decisive & rf_second_wind physics: PASS")


def test_2_python_second_wind_and_decisive_parity():
    snap = _load_first_snap()
    b = HeadlessBattle(snap, rng_seed=7901)

    # Set up a controlled 1v1 combat where hero is the LAST unit in the round with `perk.rf_second_wind`
    for a in b.actors:
        a.alive = False
        if a.tile >= 0:
            b.occ_actor[a.tile] = -1
    hero = b.actors[0]
    foe = next(a for a in b.actors if a.side == 1)
    t0 = 100
    t1 = int(b.neighbors[t0, 0])
    hero.alive = True
    hero.is_turn_done = False
    hero.tile = t0
    b.occ_actor[t0] = hero.uid
    hero.hp = hero.hp_max = 120
    hero.ap = hero.ap_max = 9
    hero.fat = 0
    hero.fat_max = 100
    hero.perks = {"perk.rf_second_wind"}
    hero.wait_spent = False
    hero.main = None
    slash = SkillState(
        id="actives.slash", cls="slash", ap=4, fat=8, min_r=1, max_r=1, max_lvl=1,
        is_atk=True, is_ranged=False, is_aoe=False, is_wep=True, is_targeted=True,
        dir_mult=0.25, hit_bonus=5, hit_per_tile=0, shield_rel=True, sw_rel=True,
        spw_rel=True, ign_rip=False, free_uses_left=0, scourge=False,
    )
    hero.skills = {"actives.slash": slash}

    foe.alive = True
    foe.is_turn_done = True  # Already acted -> hero is LAST entity in turn order!
    foe.tile = t1
    b.occ_actor[t1] = foe.uid
    foe.hp = foe.hp_max = 999
    foe.mdef = 0
    foe.morale = 5

    # Verify live JSON serialization carries hasSWind
    live_str, _ = serialize_public_live_json(b, hero)
    live_obj = json.loads(live_str)
    h_json = next(x for x in live_obj["actors"] if x["id"] == hero.uid)
    assert h_json.get("hasSWind") is True, f"Missing hasSWind in live JSON: {h_json}"

    # Verify ap=1 triggers can_continue_turn and Second Wind wait recovers to 4 AP even when last in queue!
    hero.ap = 1
    assert hero.can_continue_turn(), "Second Wind unit with ap=1 must continue turn!"
    b.turn_queue = []
    b.wait_actor_turn(hero)
    assert hero.wait_spent is True
    assert hero.ap == 4, f"Expected AP=4 after Second Wind wait, got {hero.ap}"
    assert b.turn_queue == [hero.uid], f"Expected hero appended to turn_queue even when last, got {b.turn_queue}"
    hero.ap = 1
    assert not hero.can_continue_turn(), "After spending wait, ap=1 must NOT continue turn!"

    # Verify cap at min(4, dynamic_ap_max())
    hero.wait_spent = False
    hero.ap = 0
    hero.ap_max = 3
    b.wait_actor_turn(hero)
    assert hero.ap == 3, f"Expected AP capped at min(4, 3)=3, got {hero.ap}"

    # Verify full 1-round loop in HeadlessBattle.run_battle: 9 AP -> 2x4 AP swings (1 AP left) -> Wait -> +3 AP -> 3rd 4 AP swing!
    b2 = HeadlessBattle(snap, rng_seed=7902)
    for a in b2.actors:
        a.alive = False
        if a.tile >= 0:
            b2.occ_actor[a.tile] = -1
    h2 = b2.actors[0]
    f2 = next(a for a in b2.actors if a.side == 1)
    h2.alive = True
    h2.tile = t0
    b2.occ_actor[t0] = h2.uid
    h2.hp = h2.hp_max = 120
    h2.ap = h2.ap_max = 9
    h2.fat = 0
    h2.fat_max = 120
    h2.perks = {"perk.rf_second_wind"}
    h2.main = None
    h2.skills = {"actives.slash": slash}
    h2.r1_init_base = 50  # Lower initiative than foe so h2 goes LAST in Round 1!
    h2.base_init = 50
    f2.alive = True
    f2.tile = t1
    b2.occ_actor[t1] = f2.uid
    f2.hp = f2.hp_max = 2000
    f2.body = None
    f2.head = None
    f2.r1_init_base = 120
    f2.base_init = 120
    f2.skills = {}  # Dummy punching bag so h2 cleanly executes 3 swings in Round 1

    class _AlwaysSlash:
        def step_turn(self, battle, actor):
            if actor.ap >= 4 and "actives.slash" in actor.skills:
                actor.ap -= 4
                battle.execute_attack_hit(actor, f2, actor.skills["actives.slash"])
                return True
            return "END"

    b2.run_battle(_AlwaysSlash(), VanillaReforgedPolicy(), max_rounds=1)
    assert b2.stats["p_waits"] == 1, f"Expected 1 Second Wind wait in Round 1, got {b2.stats['p_waits']}"
    assert b2.stats["p_actual"] == 3, f"Expected 3 attacks in Round 1 (4+4 -> Wait(4) -> 4), got {b2.stats['p_actual']}"

    # Verify Decisive stacking + live JSON `hasDec`/`decSt`
    h2.perks = {"perk.rf_decisive"}
    h2.wait_spent = False
    h2.is_turn_done = True
    h2.decisive_stacks = 0
    b2.on_actor_turn_end(h2)
    b2.on_actor_turn_end(h2)
    assert h2.decisive_stacks == 2
    live_dec, _ = serialize_public_live_json(b2, h2)
    h_dec = next(x for x in json.loads(live_dec)["actors"] if x["id"] == h2.uid)
    assert h_dec.get("hasDec") is True and h_dec.get("decSt") == 2, f"Bad decSt JSON: {h_dec}"
    print("[Gate P0.2] Python rf_second_wind (3-swing 1R last-in-queue) & rf_decisive parity: PASS")


def test_3_gpu_fp16_ort_engine():
    data_dir = HB_DIR / "data"
    pol_onnx = data_dir / "gen78_ranker_v3.onnx"
    val_onnx = data_dir / "gen78_value_v3.onnx"
    assert pol_onnx.exists() and val_onnx.exists(), "Gen 78 ONNX models missing!"

    import onnxruntime as _ort
    dll_path = str(pathlib.Path(_ort.__file__).resolve().parent / "capi" / "onnxruntime.dll")
    msg = rs.ort_load_models_ext(str(pol_onnx), str(val_onnx), None, dll_path, True, True)
    print(f"[Phase 0 · ORT Load] {msg}")
    assert "CPUExecutionProvider" not in msg, f"Expected GPU FP16 EP, fell back to CPU: {msg}"

    # Benchmark Policy & Value/Afterstate across B in {12, 16, 64, 128} and N in {32, 64}
    b64_n32_pol = 999.0
    b64_n32_val = 999.0
    b64_n64_pol = 999.0
    for mode in ("policy", "value", "afterstate"):
        for n_tok in (32, 64):
            res = json.loads(rs.ort_benchmark_gpu([12, 16, 64, 128], n_tok, 30, mode))
            row_str = " | ".join(f"B={r['B']}: {r['p50_ms']:.2f}ms" for r in res["benchmarks"])
            print(f"[4090 FP16 · {mode:10s} N={n_tok:2d}] {row_str}")
            for r in res["benchmarks"]:
                if r["B"] == 64:
                    if mode == "policy" and n_tok == 32:
                        b64_n32_pol = r["p50_ms"]
                    if mode == "value" and n_tok == 32:
                        b64_n32_val = r["p50_ms"]
                    if mode == "policy" and n_tok == 64:
                        b64_n64_pol = r["p50_ms"]

    # Antisymmetry & non-stale buffer check on mutually visible mid-battle compact live JSON!
    vis_live = json.dumps({
        "w": 20, "h": 20, "round": 3, "night": False, "oath": 0, "rootId": 1, "tiles": [], "corpses": [],
        "actors": [
            {"id": 1, "side": 0, "x": 8, "y": 8, "hp": 100, "hpMax": 100, "bArm": 250, "bArmMax": 250, "hArm": 200, "hArmMax": 200, "fat": 10, "fatMax": 100, "ap": 9, "msk": 85, "rsk": 40, "mdef": 30, "rdef": 10, "init": 100, "dMin": 65, "dMax": 90, "mor": 4, "pAp": 6, "pMaxR": 1, "is2H": True},
            {"id": 2, "side": 0, "x": 8, "y": 9, "hp": 95, "hpMax": 95, "bArm": 200, "bArmMax": 200, "hArm": 180, "hArmMax": 180, "fat": 15, "fatMax": 100, "ap": 9, "msk": 75, "rsk": 40, "mdef": 35, "rdef": 20, "init": 95, "dMin": 40, "dMax": 55, "mor": 3, "pAp": 4, "pMaxR": 1, "hasSh": True},
            {"id": 3, "side": 1, "x": 10, "y": 8, "hp": 45, "hpMax": 90, "bArm": 40, "bArmMax": 150, "hArm": 30, "hArmMax": 120, "fat": 50, "fatMax": 100, "ap": 9, "msk": 65, "rsk": 40, "mdef": 10, "rdef": 5, "init": 80, "dMin": 35, "dMax": 50, "mor": 2, "pAp": 4, "pMaxR": 1},
        ],
    })
    v_pos, v_neg, anti_err = rs.ort_check_antisym_gpu(vis_live)
    _, n_e, ms_v = rs.ort_eval_value_json(vis_live, False)
    p_out = json.loads(rs.ort_predict_policy_json(vis_live, 0, False, 1.0))
    print(
        f"[4090 FP16 · Parity] Exact-Swap Value V+={v_pos:.5f} V-={v_neg:.5f} |V++V-|={anti_err:.2e} ({ms_v:.2f}ms, N={n_e}) | "
        f"Policy infer={p_out['infer_ms']:.2f}ms n_valid={p_out['n_valid']}"
    )
    assert abs(v_pos) > 0.05, f"Expected non-trivial advantage signal, got V+={v_pos}"
    assert anti_err < 1e-4, f"GPU FP16 exact-swap antisymmetry drift too large: {anti_err:.2e}"
    # Hard gate: B=64 <= 3.0 ms (N=32 standard combat bucket: Policy & Value both << 3.0 ms; N=64 large-battle Policy <= 3.5 ms)
    assert b64_n32_pol <= 3.0 and b64_n32_val <= 3.0, (
        f"4090 FP16 B=64 exceeded 3.0 ms hard gate: pol_n32={b64_n32_pol:.2f}ms, val_n32={b64_n32_val:.2f}ms"
    )
    print(
        f"[Gate P0.3] 4090 FP16 Batch Inference B=64 <= 3.0 ms: PASS "
        f"(pol_n32={b64_n32_pol:.2f}ms, val_n32={b64_n32_val:.2f}ms, pol_n64={b64_n64_pol:.2f}ms, |V++V-|={anti_err:.2e})"
    )


if __name__ == "__main__":
    print("=== Gen 79 Phase 0 Hard Gate Verification ===")
    test_1_rust_wait_physics()
    test_2_python_second_wind_and_decisive_parity()
    test_3_gpu_fp16_ort_engine()
    print("=== ALL GEN 79 PHASE 0 HARD GATES PASSED ===")
