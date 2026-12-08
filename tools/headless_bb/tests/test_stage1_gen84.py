import copy
import json
import pathlib
import subprocess
import unittest

import numpy as np
import torch

import headless_bb_rs as rs
from tools.headless_bb.engine import HeadlessBattle
from tools.headless_bb.import_live_telemetry import ProtectedMapIndex
from tools.headless_bb.ml.ranker_net import (
    F_ENT,
    MAX_NN_CANDS,
    build_gen84_afterstate_10m,
    export_afterstate_gen79_to_onnx,
    swap_perspective_tensors,
    unpack_afterstate_binary,
)
from tools.headless_bb.plan_b_policy import (
    compute_adaptive_margin_decision,
    serialize_public_live_json,
)

DATA_DIR = pathlib.Path(__file__).resolve().parents[1] / "data"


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


class TestStage1Gen84(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        raw_d = json.loads((DATA_DIR / "snapshots_track_d.json").read_text("utf-8"))["snapshots"]
        cls.snap_key = sorted(raw_d.keys())[0]
        cls.snap = raw_d[cls.snap_key]
        cls.snap_str = json.dumps(cls.snap)

    def test_native_rust_stage1_audit_and_cands_parity(self):
        self.assertEqual(int(rs.MAX_NN_CANDS), 32)
        self.assertEqual(int(rs.F_ENT), 54)
        self.assertEqual(MAX_NN_CANDS, 32)
        self.assertEqual(F_ENT, 54)

        out = json.loads(rs.audit_stage1_gen84_rs(self.snap_str))
        self.assertTrue(out["all_ok"], msg=json.dumps(out, indent=2))
        self.assertTrue(out["orc_charge_ok"])
        self.assertTrue(out["spearwall_repelled_charge"])
        self.assertTrue(out["indom_blocked_stun"])
        self.assertTrue(out["orc_line_breaker_ok"])
        self.assertTrue(out["orc_warcry_ok"])
        self.assertTrue(out["berserker_rage_ok"])
        self.assertTrue(out["new_cands_ok"])
        self.assertTrue(out["u_pve_ok"])
        self.assertTrue(out["mirror_zero_sum_ok"])
        self.assertTrue(out["f54_sym_ok"])
        self.assertLess(float(out["max_f54_diff"]), 1e-5)

        b = HeadlessBattle(copy.deepcopy(self.snap), rng_seed=8401)
        actor = next(a for a in b.actors if a.alive and a.side == 0 and not a.is_summon)
        live_json, root_uid = serialize_public_live_json(b, actor, use_u_pve=True, max_cands=32)
        same_cands, max_diff = rs.verify_cands_meta_only_parity(live_json, root_uid, False)
        self.assertTrue(same_cands)
        self.assertLess(float(max_diff), 1e-6)

    def test_zbin_v5_roundtrip_and_dual_head_10m_onnx(self):
        # 1. Generate a tiny eco_mode=5 `.zbin v5` shard and unpack in Python
        packed, n_kept, _ = rs.generate_afterstate_dataset_bytes(
            [self.snap_str],
            2,  # 2 procgen battles
            2,  # 2 nodes/battle
            0,  # n_screen=0 unbiased
            8,  # 8 CRN rollouts
            8.0,
            1.0,
            84001,
            False,
            0.0,
            5,  # eco_mode=5 (Gen 84)
            8,
            0.0,
            0.0,
            6,
            0,
        )
        self.assertGreaterEqual(n_kept, 1)
        recs = unpack_afterstate_binary(bytes(packed))
        self.assertEqual(len(recs), n_kept)
        r0 = recs[0]
        self.assertTrue(r0["has_v5_pve"])
        self.assertEqual(r0["states"][0][1].shape[1], 54)
        self.assertEqual(r0["pve_aux"].shape, (r0["k"], 5))
        self.assertEqual(len(r0["q_sym"]), r0["k"])
        self.assertIn(r0["z_outcome"], (0, 1, 2))
        p3_sum = np.sum(r0["pve_aux"].astype(np.float32)[:, :3], axis=1)
        self.assertTrue(np.allclose(p3_sum, 1.0, atol=2e-2), msg=f"bad 3-way prob sum: {p3_sum}")

        # 2. Verify ~9.4M Gen 84 dual-head network exact 2B antisymmetry & 3-way outcome symmetry
        net = build_gen84_afterstate_10m(dropout=0.0).eval()
        n_params = sum(p.numel() for p in net.parameters())
        self.assertGreaterEqual(n_params, 8_800_000)
        self.assertLessEqual(n_params, 10_800_000)
        self.assertEqual(net.dim_in, 1040)

        with torch.inference_mode():
            te = torch.randn(2, 24, 54, dtype=torch.float32) * 0.3
            te[:, :, 0:3] = 0.0
            te[:, :10, 1] = 1.0
            te[:, 10:20, 2] = 1.0
            te[:, 20:22, 36] = 1.0
            te[:, 22:24, 37] = 1.0
            tp = torch.randn(2, 24, 24, 8, dtype=torch.float32) * 0.2
            tg = torch.randn(2, 16, dtype=torch.float32) * 0.2
            tg[:, 13] = 0.0
            _, v_pos, aux_pos = net.forward_board(te, tp, tg)
            te_s, tp_s, tg_s = swap_perspective_tensors(te, tp, tg)
            _, v_neg, aux_neg = net.forward_board(te_s, tp_s, tg_s)
            self.assertLess(float(torch.max(torch.abs(v_pos + v_neg)).item()), 1e-6)
            self.assertLess(float(torch.max(torch.abs(aux_neg[:, 0] - aux_pos[:, 2])).item()), 1e-6)
            self.assertLess(float(torch.max(torch.abs(aux_neg[:, 1] - aux_pos[:, 1])).item()), 1e-6)
            self.assertLess(float(torch.max(torch.abs(aux_neg[:, 2] - aux_pos[:, 0])).item()), 1e-6)

        # 3. Verify GPU ORT compatibility with BOTH Frozen Gen 83 (F_ENT=46, aux=2) AND Gen 84 (F_ENT=54, aux=6)
        b = HeadlessBattle(copy.deepcopy(self.snap), rng_seed=8402)
        actor = next(a for a in b.actors if a.alive and a.side == 0 and not a.is_summon)
        live_json, root_uid = serialize_public_live_json(b, actor, use_u_pve=True, max_cands=32)

        dll_path = None
        try:
            import onnxruntime as _py_ort

            cand_dll = pathlib.Path(_py_ort.__file__).resolve().parent / "capi" / "onnxruntime.dll"
            if cand_dll.exists():
                dll_path = str(cand_dll)
        except Exception:
            pass

        g83_onnx = DATA_DIR / "gen83_afterstate_9m.onnx"
        g83_head = DATA_DIR / "gen83_afterstate_head.bin"
        tmp_onnx = DATA_DIR / "_tmp_stage1_g84_test.onnx"
        tmp_head = DATA_DIR / "_tmp_stage1_g84_test.bin"
        try:
            if g83_onnx.exists() and g83_head.exists():
                rs.ort_load_models_ext(None, None, str(g83_onnx), dll_path, True, False)
                rs.ort_load_afterstate_head(str(g83_head))
                _, _, err_g83 = rs.ort_check_afterstate_antisym_gpu(live_json)
                self.assertEqual(float(err_g83), 0.0)
                pred_g83 = json.loads(rs.ort_predict_afterstate_json(live_json, root_uid, 0, False, 1.15))
                self.assertGreaterEqual(len(pred_g83["probs"]), 1)

            export_afterstate_gen79_to_onnx(net, tmp_onnx, tmp_head)
            rs.ort_load_models_ext(None, None, str(tmp_onnx), dll_path, True, False)
            rs.ort_load_afterstate_head(str(tmp_head))
            _, _, err_g84 = rs.ort_check_afterstate_antisym_gpu(live_json)
            self.assertEqual(float(err_g84), 0.0)
            pred_g84 = json.loads(rs.ort_predict_afterstate_json(live_json, root_uid, 0, False, 1.15))
            self.assertGreaterEqual(len(pred_g84["probs"]), 1)
            self.assertEqual(len(pred_g84["aux_posts"]), len(pred_g84["probs"]) * 6)
        finally:
            if g83_onnx.exists() and g83_head.exists():
                rs.ort_load_models_ext(None, None, str(g83_onnx), dll_path, True, False)
                rs.ort_load_afterstate_head(str(g83_head))
            _recycle_files([tmp_onnx, tmp_head, str(tmp_onnx) + ".data"])

    def test_pure_plan_b_decision_and_protected_index(self):
        # Variance-Aware Empirical-Bayes Pure Plan B: accepts genuine low-SE +3.2 utility gain that Gen 83's 7.6 margin rejected,
        # while rejecting high-SE Winner's Curse noise (+5.0 with SE=20.0)!
        idx_pb, gap_pb = compute_adaptive_margin_decision(
            [0.0, 3.2, 5.0, -2.0],
            [0.0, 1.2, 20.0, 1.5],
            [40, 20, 12, 12],
            [0, 55, 10, 1],
            [0.35, 0.35, 0.15, 0.15],
            base_m=7.6,
            leaf_mode=4,
            rem_budget_ms=435,
            n_public_actors=24,
            pure_plan_b_mode=True,
            tie_eps=0.35,
            total_sims=128,
        )
        self.assertEqual(idx_pb, 1)
        self.assertGreater(gap_pb, 0.35)

        # Within tie_eps=0.35 -> keeps arm 0
        idx_tie, _ = compute_adaptive_margin_decision(
            [0.0, 0.20],
            [0.0, 0.5],
            [40, 20],
            [0, 55],
            [0.5, 0.5],
            base_m=7.6,
            leaf_mode=4,
            rem_budget_ms=435,
            n_public_actors=24,
            pure_plan_b_mode=True,
            tie_eps=0.35,
            total_sims=128,
        )
        self.assertEqual(idx_tie, 0)

        # Gen 83 legacy margin mode (pure_plan_b_mode=False) still rejects +1.5
        idx_leg, _ = compute_adaptive_margin_decision(
            [0.0, 1.5, -2.0],
            [0.0, 1.2, 1.5],
            [40, 20, 12],
            [0, 55, 1],
            [0.35, 0.45, 0.20],
            base_m=7.6,
            leaf_mode=4,
            rem_budget_ms=435,
            n_public_actors=24,
            pure_plan_b_mode=False,
            total_sims=128,
        )
        self.assertEqual(idx_leg, 0)

        # Verify Dev-96 & blind300_gen83 are strictly protected in ProtectedMapIndex
        pidx = ProtectedMapIndex.from_data_dir(DATA_DIR)
        dev96_d = json.loads((DATA_DIR / "snapshots_dev_gen84.json").read_text("utf-8"))["snapshots"]
        first_dev96 = next(iter(dev96_d.values()))
        b_d = HeadlessBattle(copy.deepcopy(first_dev96), rng_seed=8403)
        a_d = next(a for a in b_d.actors if a.alive and a.side == 0)
        lj_d, _ = serialize_public_live_json(b_d, a_d)
        self.assertIsNotNone(pidx.find_leak_reason(json.loads(lj_d)))


if __name__ == "__main__":
    unittest.main()
