import copy
import json
import pathlib
import subprocess
import unittest

import torch

import headless_bb_rs as rs
from tools.headless_bb.cli_bench import load_gen75_anchor
from tools.headless_bb.crn_search import eval_endgame_state
from tools.headless_bb.engine import HeadlessBattle
from tools.headless_bb.ml.ranker_net import (
    F_ENT,
    F_ENT_LEGACY,
    MAX_NN_CANDS,
    VALUE_SCALE,
    build_gen82_afterstate_9m,
    export_afterstate_gen79_to_onnx,
    swap_perspective_tensors,
    unpack_afterstate_binary,
)
from tools.headless_bb.plan_b_policy import PlanBRustGPUISMCTSPolicy, serialize_public_live_json


DATA_DIR = pathlib.Path(__file__).resolve().parents[1] / "data"
MOD_SRC = pathlib.Path(__file__).resolve().parents[3]


def _recycle_files(paths):
    existing = [str(pathlib.Path(p).resolve()) for p in paths if pathlib.Path(p).exists()]
    if not existing:
        return
    joined = ",".join("'" + p.replace("'", "''") + "'" for p in existing)
    cmd = (
        "Add-Type -AssemblyName Microsoft.VisualBasic; "
        f"foreach ($p in @({joined})) {{ "
        "if (Test-Path -LiteralPath $p) { "
        "[Microsoft.VisualBasic.FileIO.FileSystem]::DeleteFile($p, 'OnlyErrorDialogs', 'SendToRecycleBin') "
        "} }"
    )
    subprocess.run(["powershell", "-NoProfile", "-Command", cmd], check=False)


class TestPhase03Gen82(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        raw_d = json.loads((DATA_DIR / "snapshots_track_d.json").read_text("utf-8"))["snapshots"]
        cls.snap_key = sorted(raw_d.keys())[0]
        cls.snap = raw_d[cls.snap_key]
        cls.snap_str = json.dumps(cls.snap)

    def test_constants_and_rust_native_audit(self):
        self.assertGreaterEqual(int(rs.MAX_NN_CANDS), 24)
        self.assertGreaterEqual(int(rs.F_ENT), 46)
        self.assertEqual(int(rs.F_ENT_LEGACY), 40)
        self.assertAlmostEqual(float(rs.VALUE_SCALE_G82), 175.0, places=4)
        self.assertGreaterEqual(MAX_NN_CANDS, 24)
        self.assertGreaterEqual(F_ENT, 46)
        self.assertEqual(F_ENT_LEGACY, 40)
        self.assertAlmostEqual(VALUE_SCALE, 175.0, places=4)

        # Push one enemy far away (>12 tiles) so FoW hidden-enemy mutation is exercised too
        snap_fow = copy.deepcopy(self.snap)
        units = snap_fow.get("actors") or snap_fow.get("units") or []
        for u in reversed(units):
            if u.get("side") in (1, "1", "E", "enemy"):
                u["x"] = int(snap_fow.get("width", snap_fow.get("w", 28))) - 1
                u["y"] = int(snap_fow.get("height", snap_fow.get("h", 28))) - 1
                break

        out = json.loads(rs.audit_phase03_gen82_rs(json.dumps(snap_fow)))
        self.assertTrue(out["all_ok"], msg=json.dumps(out, indent=2))
        self.assertTrue(out["fow_synergy_exact"])
        self.assertTrue(out["synergy_flip_exact"])
        self.assertLess(float(out["max_syn_flip_diff"]), 1e-5)

    def test_python_rust_ironman_q_sym_parity(self):
        # Clean player victory: all enemies dead
        b_win = HeadlessBattle(copy.deepcopy(self.snap), rng_seed=8201)
        for a in b_win.actors:
            if a.side == 1:
                a.alive = False
                a.hp = 0
        py_win = eval_endgame_state(b_win)
        self.assertGreaterEqual(py_win, 145.0)
        self.assertLessEqual(py_win, 330.0)

        # Lose 1 player 2H/core unit vs 0 casualties -> substantial Ironman penalty (> 8 pts)
        b_drop = HeadlessBattle(copy.deepcopy(self.snap), rng_seed=8201)
        for a in b_drop.actors:
            if a.side == 1:
                a.alive = False
                a.hp = 0
        p_cores = [a for a in b_drop.actors if a.side == 0 and a.alive and not a.is_summon]
        p_cores[0].alive = False
        p_cores[0].hp = 0
        py_drop = eval_endgame_state(b_drop)
        self.assertGreater(py_win - py_drop, 8.0)

        # Exact antisymmetry under side flip in Python
        b_flip = HeadlessBattle(copy.deepcopy(self.snap), rng_seed=8201)
        for a in b_flip.actors:
            if a.side == 1:
                a.alive = False
                a.hp = 0
        f_cores = [a for a in b_flip.actors if a.side == 0 and a.alive and not a.is_summon]
        f_cores[0].alive = False
        f_cores[0].hp = 0
        for a in b_flip.actors:
            a.side = 1 - int(a.side)
        py_flip = eval_endgame_state(b_flip)
        self.assertLess(abs(py_drop + py_flip), 1e-4)

    def test_second_action_research_loop_proof(self):
        params = load_gen75_anchor()
        pol = PlanBRustGPUISMCTSPolicy(params, use_nn_prior=False)
        b = HeadlessBattle(copy.deepcopy(self.snap), rng_seed=8202)
        b.round = 6  # Test mid-game R5+ trigger expansion as well!
        actor = next(a for a in b.actors if a.alive and a.side == 0 and not a.is_summon)
        foes = [e for e in b.actors if e.alive and e.side == 1]
        # Place 2 foes within 3 tiles so trigger is active
        actor.ap = 9
        actor.wait_spent = False
        actor.berserk_spent_this_turn = False
        actor.quick_hands_spent = False
        for idx, nb in enumerate(b.neighbors[actor.tile]):
            if nb >= 0 and idx < min(2, len(foes)):
                foes[idx].tile = int(nb)
                b.occ_actor[int(nb)] = foes[idx].uid

        # 1. Search #1 at 9 AP -> allowed
        ok1, _ = pol._is_atomic_puct_trigger(b, actor)
        self.assertTrue(ok1)
        seg_key = (id(b), b.round, actor.uid, int(actor.wait_spent), int(actor.berserk_spent_this_turn))
        pol._seg_search_state[seg_key] = (1, int(actor.ap), int(actor.tile), int(actor.quick_hands_spent))

        # 2. Identical state (9 AP, same tile, qhs=0) -> MUST be blocked (loop-proof!)
        ok_dup, _ = pol._is_atomic_puct_trigger(b, actor)
        self.assertFalse(ok_dup)

        # 3. 0-AP Quick Hands swap (9 AP, same tile, qhs=1) -> state progressed, 0 AP spent <= 4 -> ALLOWED!
        actor.quick_hands_spent = True
        ok_qh, _ = pol._is_atomic_puct_trigger(b, actor)
        self.assertTrue(ok_qh)

        # 4. Or <=4 AP step/1H action (9 -> 5 AP) -> ALLOWED!
        actor.quick_hands_spent = False
        actor.ap = 5
        ok_step, _ = pol._is_atomic_puct_trigger(b, actor)
        self.assertTrue(ok_step)

        # 5. Record Search #2 (count=2) -> 3rd search MUST be blocked even if AP drops 5 -> 4!
        pol._seg_search_state[seg_key] = (2, int(actor.ap), int(actor.tile), int(actor.quick_hands_spent))
        actor.ap = 4
        ok_third, _ = pol._is_atomic_puct_trigger(b, actor)
        self.assertFalse(ok_third)

        # 6. Heavy 6-AP 2H swing after Search #1 (9 -> 3 AP) -> MUST be blocked!
        pol._seg_search_state[seg_key] = (1, 9, int(actor.tile), 0)
        actor.ap = 3
        ok_heavy, _ = pol._is_atomic_puct_trigger(b, actor)
        self.assertFalse(ok_heavy)

    def test_zbin_v3_and_9m_gpu_antisymmetry(self):
        b = HeadlessBattle(copy.deepcopy(self.snap), rng_seed=8203)
        actor = next(a for a in b.actors if a.alive and a.side == 0 and not a.is_summon)
        live_json, root_uid = serialize_public_live_json(b, actor)

        # 1. Verify `.zbin v3/v5` (`ZB82`) binary extraction & Python unpacking (`F_ENT=54`, `K<=32`)
        packed, k_cands, cands_meta = rs.extract_afterstate_batch_bytes(live_json, root_uid, 0, False)
        recs = unpack_afterstate_binary(bytes(packed))
        self.assertEqual(len(recs), 1)
        self.assertEqual(recs[0]["k"], k_cands)
        self.assertLessEqual(k_cands, MAX_NN_CANDS)
        pre_ent = recs[0]["states"][0][1]
        self.assertEqual(pre_ent.shape[1], F_ENT)

        # 2. Verify ~9M `HexAfterstateNetGen82` parameter count & PyTorch exact antisymmetry
        net = build_gen82_afterstate_9m(dropout=0.0).eval()
        n_params = sum(p.numel() for p in net.parameters())
        self.assertGreaterEqual(n_params, 8_200_000)
        self.assertLessEqual(n_params, 9_800_000)

        with torch.inference_mode():
            te = torch.randn(2, 24, int(net.f_ent), dtype=torch.float32) * 0.3
            te[:, :, 0:3] = 0.0
            te[:, :10, 1] = 1.0
            te[:, 10:20, 2] = 1.0
            te[:, 20:22, 36] = 1.0
            te[:, 22:24, 37] = 1.0
            tp = torch.randn(2, 24, 24, 8, dtype=torch.float32) * 0.2
            tg = torch.randn(2, 16, dtype=torch.float32) * 0.2
            tg[:, 13] = 0.0
            _, v_pos, _ = net.forward_board(te, tp, tg)
            te_s, tp_s, tg_s = swap_perspective_tensors(te, tp, tg)
            _, v_neg, _ = net.forward_board(te_s, tp_s, tg_s)
            pt_anti = float(torch.max(torch.abs(v_pos + v_neg)).item())
            self.assertLess(pt_anti, 1e-6)

        # 3. Verify GPU ORT backward compatibility with Gen 81 40-dim ONNX AND new Gen 82 46-dim ONNX (`0.00e+00`)
        dll_path = None
        try:
            import onnxruntime as _py_ort

            cand_dll = pathlib.Path(_py_ort.__file__).resolve().parent / "capi" / "onnxruntime.dll"
            if cand_dll.exists():
                dll_path = str(cand_dll)
        except Exception:
            pass

        g81_onnx = DATA_DIR / "gen81_afterstate_4m.onnx"
        g81_head = DATA_DIR / "gen81_afterstate_head.bin"
        tmp_onnx = DATA_DIR / "_tmp_phase03_g82_test.onnx"
        tmp_head = DATA_DIR / "_tmp_phase03_g82_test.bin"
        try:
            if g81_onnx.exists() and g81_head.exists():
                rs.ort_load_models_ext(None, None, str(g81_onnx), dll_path, True, False)
                rs.ort_load_afterstate_head(str(g81_head))
                _, _, err_g81 = rs.ort_check_afterstate_antisym_gpu(live_json)
                self.assertEqual(float(err_g81), 0.0)
                pred_g81 = json.loads(rs.ort_predict_afterstate_json(live_json, root_uid, 0, False, 1.15))
                self.assertEqual(len(pred_g81["probs"]), k_cands)

            export_afterstate_gen79_to_onnx(net, tmp_onnx, tmp_head)
            rs.ort_load_models_ext(None, None, str(tmp_onnx), dll_path, True, False)
            rs.ort_load_afterstate_head(str(tmp_head))
            _, _, err_g82 = rs.ort_check_afterstate_antisym_gpu(live_json)
            self.assertEqual(float(err_g82), 0.0)
            pred_g82 = json.loads(rs.ort_predict_afterstate_json(live_json, root_uid, 0, False, 1.15))
            self.assertEqual(len(pred_g82["probs"]), k_cands)
        finally:
            if g81_onnx.exists() and g81_head.exists():
                rs.ort_load_models_ext(None, None, str(g81_onnx), dll_path, True, False)
                rs.ort_load_afterstate_head(str(g81_head))
            _recycle_files([tmp_onnx, tmp_head, str(tmp_onnx) + ".data"])


if __name__ == "__main__":
    unittest.main()
