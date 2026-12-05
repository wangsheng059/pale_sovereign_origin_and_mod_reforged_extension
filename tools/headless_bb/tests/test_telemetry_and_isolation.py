#!/usr/bin/env python3
"""Unit tests for Gen 81 Phase 0 async live telemetry dump & Holdout/TrackD/Blind MD5 isolation."""
from __future__ import annotations

import copy
import gzip
import json
import pathlib
import sys
import tempfile
import time

MOD_SRC = pathlib.Path(__file__).resolve().parents[3]
if str(MOD_SRC) not in sys.path:
    sys.path.insert(0, str(MOD_SRC))

from tools.headless_bb.engine import HeadlessBattle
from tools.headless_bb.import_live_telemetry import ProtectedMapIndex, filter_live_telemetry
from tools.headless_bb.plan_b_policy import serialize_public_live_json
from tools.headless_bb.rollout_server import AsyncTelemetryWriter, compute_live_map_md5

DATA_DIR = MOD_SRC / "tools" / "headless_bb" / "data"


def test_async_nonblocking_and_dedup() -> None:
    with tempfile.TemporaryDirectory() as td:
        tw = AsyncTelemetryWriter(pathlib.Path(td), max_queue=512, session_tag="unit")
        # Construct representative live payload
        live_obj = {
            "w": 28,
            "h": 22,
            "round": 3,
            "night": False,
            "oath": 0,
            "rootId": 101,
            "tiles": [[10, 10, 1, 0, 0, 0, 0], [11, 10, 2, 0, 1, 1, 0], [12, 11, 1, 1, 0, 0, 1], [13, 12, 0, 0, 1, 1, 0]],
            "actors": [
                {"id": 101, "side": 0, "x": 10, "y": 10, "ap": 9, "hp": 80},
                {"id": 201, "side": 1, "x": 12, "y": 10, "ap": 9, "hp": 70},
                {"id": 202, "side": 1, "x": 13, "y": 10, "ap": 9, "hp": 70},
            ],
        }
        s = json.dumps(live_obj, separators=(",", ":"))

        # Measure main-thread enqueue latency across 100 calls (must stay well below 0.05 ms!)
        t0 = time.perf_counter()
        for i in range(100):
            # 50 distinct AP/round combos, each duplicated twice
            rnd = 3 + (i % 50) // 10
            ap = 9 - (i % 10)
            obj_i = copy.deepcopy(live_obj)
            obj_i["round"] = rnd
            obj_i["actors"][0]["ap"] = ap
            tw.enqueue(json.dumps(obj_i, separators=(",", ":")), {"round": rnd, "rootId": 101, "ap": ap})
        dt_ms = (time.perf_counter() - t0) * 1000.0

        # Measure pure enqueue latency without deepcopy/json.dumps overhead
        pure_t0 = time.perf_counter()
        for _ in range(200):
            tw.enqueue(s, {"round": 3, "rootId": 101, "ap": 9})
        pure_avg_ms = ((time.perf_counter() - pure_t0) * 1000.0) / 200.0
        assert pure_avg_ms < 0.05, f"Main-thread enqueue overhead too high: {pure_avg_ms:.4f} ms >= 0.05 ms"

        ok_flush = tw.flush(timeout=5.0)
        tw.close(timeout=5.0)
        assert ok_flush, "Telemetry writer did not drain within 5s"
        assert tw.out_path.exists(), "Telemetry .jsonl.gz file missing"
        assert tw.error_count == 0, f"Unexpected writer errors: {tw.error_count}"

        with gzip.open(tw.out_path, "rt", encoding="utf-8") as f:
            rows = [json.loads(line) for line in f if line.strip()]
        assert len(rows) == tw.written_count, f"Disk rows {len(rows)} != written {tw.written_count}"
        assert tw.written_count <= 50, f"Deduplication failed: wrote {tw.written_count} > 50 unique keys"
        assert tw.dedup_skipped_count >= 1, "Expected duplicate records to be skipped"
        print(
            f"[PASS] AsyncTelemetryWriter: pure_enqueue={pure_avg_ms:.4f}ms (<0.05ms), "
            f"written={tw.written_count}, dedup={tw.dedup_skipped_count}, dropped={tw.dropped_count}, total_loop={dt_ms:.2f}ms"
        )


def test_full_queue_never_blocks() -> None:
    with tempfile.TemporaryDirectory() as td:
        tw = AsyncTelemetryWriter(pathlib.Path(td), max_queue=16, session_tag="drop")
        # Pause background writer by hijacking _write_chunk briefly
        orig_write = tw._write_chunk

        def slow_write(lines):
            time.sleep(0.15)
            orig_write(lines)

        tw._write_chunk = slow_write  # type: ignore
        payload = json.dumps({"w": 20, "h": 20, "round": 1, "night": False, "rootId": 1, "tiles": [], "actors": [{"id": 1, "side": 0, "ap": 9}]})
        t0 = time.perf_counter()
        for i in range(64):
            tw.enqueue(payload, {"round": 1, "rootId": 1, "ap": i})
        elapsed_ms = (time.perf_counter() - t0) * 1000.0
        assert elapsed_ms < 20.0, f"Full queue blocked main thread for {elapsed_ms:.2f} ms!"
        assert tw.dropped_count > 0, "Expected overflow items to be dropped cleanly when queue is saturated"
        tw.close(timeout=5.0)
        print(f"[PASS] Full-Queue Drop Guard: 64 enqueues took {elapsed_ms:.3f}ms, dropped={tw.dropped_count}")


def test_isolation_rejects_holdout_trackd_blind80() -> None:
    pidx = ProtectedMapIndex.from_data_dir(DATA_DIR)
    assert pidx.n_protected_snapshots >= 500, f"Too few protected snapshots loaded: {pidx.n_protected_snapshots}"

    # Sample 1 real Holdout map, 1 Track D map, and 1 Blind80 map, convert to FoW bbox live JSON (exact real-game format!)
    multi_snaps = json.loads((DATA_DIR / "snapshots_multi_v3.json").read_text("utf-8"))["snapshots"]
    ho_key = next(k for k in sorted(multi_snaps.keys()) if "_s101_" in k and not k.startswith("mirror_"))
    td_snaps = json.loads((DATA_DIR / "snapshots_track_d.json").read_text("utf-8"))["snapshots"]
    td_key = next(iter(sorted(td_snaps.keys())))
    b80_snaps = json.loads((DATA_DIR / "snapshots_blind_gen80.json").read_text("utf-8"))["snapshots"]
    b80_key = next(iter(sorted(b80_snaps.keys())))

    with tempfile.TemporaryDirectory() as td:
        tw = AsyncTelemetryWriter(pathlib.Path(td), session_tag="iso")
        for tag, sn in (("HO", multi_snaps[ho_key]), ("TD", td_snaps[td_key]), ("B80", b80_snaps[b80_key])):
            b = HeadlessBattle(sn, rng_seed=81001)
            root_a = next(a for a in b.actors if a.alive and a.side == 0 and not a.is_non_combatant)
            live_str, _ = serialize_public_live_json(b, root_a)
            live_obj = json.loads(live_str)
            # Ensure >= 2 visible enemies so rejection is strictly due to map leakage (not low-contact filter)
            if sum(1 for a in live_obj["actors"] if a["side"] == 1) < 2:
                live_obj["actors"].append({"id": 9991, "side": 1, "x": 15, "y": 10, "ap": 9, "hp": 80})
                live_obj["actors"].append({"id": 9992, "side": 1, "x": 16, "y": 10, "ap": 9, "hp": 80})
                live_str = json.dumps(live_obj, separators=(",", ":"))
            tw.enqueue(live_str, {"round": 2, "rootId": root_a.uid, "ap": 9, "mode_macro": False})

        # Add 1 genuinely unseen live battle (unique random obstacle pattern)
        unseen_live = {
            "w": 32,
            "h": 32,
            "round": 4,
            "night": False,
            "oath": 0,
            "rootId": 501,
            "tiles": [
                [3, 5, 2, 0, 0, 0, 0],
                [4, 6, 1, 1, 0, 0, 0],
                [7, 9, 0, 0, 1, 1, 0],
                [14, 17, 2, 0, 1, 1, 0],
                [19, 21, 1, 1, 0, 0, 1],
                [22, 13, 2, 0, 0, 0, 0],
            ],
            "actors": [
                {"id": 501, "side": 0, "x": 10, "y": 10, "ap": 9, "hp": 90},
                {"id": 601, "side": 1, "x": 12, "y": 10, "ap": 9, "hp": 80},
                {"id": 602, "side": 1, "x": 13, "y": 11, "ap": 9, "hp": 80},
            ],
        }
        tw.enqueue(json.dumps(unseen_live, separators=(",", ":")), {"round": 4, "rootId": 501, "ap": 9, "mode_macro": False})
        tw.flush(timeout=5.0)
        tw.close(timeout=5.0)

        kept, stats = filter_live_telemetry(pathlib.Path(td), pidx, min_visible_enemies=2, skip_macro=True)
        assert stats["leak_rejected"] == 3, f"Expected all 3 protected maps (HO/TD/B80) rejected, got: {stats}"
        assert stats["kept"] == 1, f"Expected 1 clean unseen map kept, got: {stats}"
        assert kept[0]["map_md5"] == compute_live_map_md5(unseen_live)
        print(f"[PASS] Leakage Isolation: rejected={stats['leak_rejected']}/3 (HO/TD/B80), kept={stats['kept']}/1 unseen | samples={stats['leak_samples']}")


if __name__ == "__main__":
    test_async_nonblocking_and_dedup()
    test_full_queue_never_blocks()
    test_isolation_rejects_holdout_trackd_blind80()
    print("=== ALL TELEMETRY & ISOLATION UNIT TESTS PASSED ===")
