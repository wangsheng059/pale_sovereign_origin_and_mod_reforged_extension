"""Offline checks for the release gate. No launcher, player files, or active deployments."""
from pathlib import Path
import sys
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parent))
import run_suite as runner


class RunnerTests(unittest.TestCase):
    def test_native_error_is_terminal_even_when_split(self):
        with TemporaryDirectory() as name:
            path = Path(name) / "log.html"
            tail = runner.LiveLogTail()
            path.write_bytes(b"Core A critical exc")
            tail.poll(path)
            self.assertFalse(tail.crashed)
            with path.open("ab") as stream:
                stream.write(b"eption occured.")
            tail.poll(path)
            self.assertTrue(tail.crashed)


    def test_log_tail_handles_split_markers_without_counting_old_errors(self):
        with TemporaryDirectory() as name:
            path = Path(name) / "log.html"
            tail = runner.LiveLogTail()
            self.assertEqual(tail.poll(path), "")
            path.write_bytes(b"Script Error [CAV_T")
            self.assertEqual(tail.poll(path), "Script Error [CAV_T")
            with path.open("ab") as stream:
                stream.write(b"EST][GROUP_DONE] Script Er")
            self.assertIn("[CAV_TEST][GROUP_DONE]", tail.poll(path))
            with path.open("ab") as stream:
                stream.write(b"ror")
            self.assertTrue(tail.poll(path))
            self.assertEqual(tail.errors, 2)
            self.assertEqual(tail.poll(path), "")
            path.write_bytes(b"new")
            self.assertEqual(tail.poll(path), "new")

    def test_evidence_requires_unique_real_cases_and_correct_totals(self):
        cases = [{"num": n, "status": "PASS"} for n in sorted(runner.expected_case_ids("g3"))]
        raw = f"[CAV_TEST][GROUP_DONE] group=g3 pass={len(cases)} fail=0 total={len(cases)}"
        self.assertEqual(runner.evidence_errors("g3", cases, [], raw), [])
        for bad in ([], cases[:2], [cases[0]] * len(cases)):
            self.assertTrue(runner.evidence_errors("g3", bad, [], raw))
        self.assertTrue(runner.evidence_errors("g3", cases, [], raw.replace(f"total={len(cases)}", "total=0")))
        self.assertTrue(runner.evidence_errors("g3", cases, [], raw * 2))

    def test_paired_run_needs_individual_results(self):
        raw = "[CAV_TEST][GROUP_DONE] group=g8 pass=1 fail=0 total=1"
        cases = [{"num": 0, "status": "PASS", "detail": "completed=12"}]
        legs = [dict(scenario=runner.PAIR_SCENARIOS[i][0], seed=str(i + 42), leg=x, aliveA="1")
                for i in (0, 1, 2, 3, 4, 7) for x in ("AB", "BA")]
        self.assertFalse(runner.evidence_errors("g8", cases, legs, raw))
        for bad in [legs[:-1], legs[:-1] + [legs[-2]], legs[:-1] + [dict(legs[-1], seed="111")]]:
            self.assertTrue(runner.evidence_errors("g8", cases, bad, raw))
        cases[0]["detail"] = "completed=10"
        self.assertTrue(runner.evidence_errors("g8", cases, legs[:-2], raw))

    def test_mixed_undead_plan_a_requires_all_seeds_and_independent_pet_decisions(self):
        rows = [dict(scenario="plan_a_" + name, seed=37000 + i * 100 + seed, actions=12, decisions=14, petActions=5,
                     breath=1, charge=1, net=2, antiAir=1, petNets=0, freeNetMiss=1, dealt=500, taken=60, pbCalls=0, stall=0, lateActions=0, rounds=6,
                     teamKey=14, foeKey=19, ourFalls=1, ourNetted=0, foeNetted=1, foeFalls=2,
                     allies=5, foes=2, rides=2, hp=410, hpMax=470, foeHP=175, foeMax=440,
                     mount=120, mountMax=320, foeMount=0, foeMountMax=175)
                for i, name in enumerate(("hunter", "lances", "flame")) for seed in (1, 2, 3)]
        verify = runner.plan_a_receipt_errors
        self.assertEqual(verify(rows), [])
        for change in ({"seed": 37002}, {"pbCalls": 1}, {"stall": 1}, {"rides": 4}, {"actions": 0},
                       {"rounds": 5}, {"lateActions": 1},
                       {"petNets": 3}, {"freeNetMiss": 2}, {"antiAir": 3}, {"hp": 0}, {"foeMount": 180}, {"mount": -30}, {"dealt": "invalid"}, {"foeNetted": 3}):
            self.assertTrue(verify([dict(rows[0], **change)] + rows[1:]))
        self.assertTrue(verify(rows[:-1]))
        self.assertEqual(verify([dict(rows[0], rounds=4, foes=0, foeHP=0)] + rows[1:]), [])
        self.assertTrue(verify([dict(r, petActions=0) if i < 3 else r for i, r in enumerate(rows)]))

    def test_live_plan_b_receipts_require_usable_calls_and_matching_baseline(self):
        baseline = dict(scenario="flyers", mode="PlanA", seed="42", won="1", aliveP="3", rounds="2",
                        pbCalls="0", pbHits="0", pbTimeouts="0")
        solver = dict(baseline, mode="PlanB", pbCalls="8", pbHits="7")
        summary = dict(scenario="p34_planb_pair_summary", pairs="1", legs="2", planAWins="1", planBWins="1",
                       planASurvivors="3", planBSurvivors="3", pbCalls="8", pbHits="7", pbTimeouts="0")
        check = runner.plan_b_receipt_errors
        self.assertEqual(check([baseline, solver, summary]), [])
        for bad in (dict(solver, seed="43"), dict(solver, pbHits="0"), dict(solver, pbTimeouts="1"),
                    dict(solver, won="0"), dict(solver, aliveP="invalid"), baseline):
            self.assertTrue(check([baseline, bad, summary]))
        self.assertTrue(check([dict(baseline, pbCalls="1"), solver, summary]))
        self.assertTrue(check([baseline, solver]))
        self.assertTrue(check([baseline, solver, solver, summary]))

    def test_unit_deaths_and_flight_mirrors_cannot_silently_stop_early(self):
        cases = [dict(num=n, status="PASS", detail="checks=24 units=4 deaths=6") for n in (65, 66)]
        raw = "[CAV_TEST][GROUP_DONE] group=g9 pass=2 fail=0 total=2"
        self.assertEqual(runner.evidence_errors("g9", cases, [], raw), [])
        cases[-1]["detail"] = "checks=23 units=4 deaths=6"
        self.assertTrue(runner.evidence_errors("g9", cases, [], raw))
        group = "g12"
        cases = [dict(num=n, status="PASS") for n in runner.expected_case_ids(group)]
        raw = f"[CAV_TEST][GROUP_DONE] group={group} pass={len(cases)} fail=0 total={len(cases)}"
        legs = [dict(scenario="sample", seed=str(i), leg=side) for i in range(3) for side in ("AB", "BA")]
        self.assertEqual(runner.evidence_errors(group, cases, legs, raw), [])
        self.assertTrue(runner.evidence_errors(group, cases, legs[:-1], raw))
        legs[-1]["seed"] = "63"
        self.assertTrue(runner.evidence_errors(group, cases, legs, raw))

    def test_flight_balance_rebuilt_from_sixteen_ranged_and_six_melee_pairs(self):
        rows = []
        for role in ["fly_melee", "grd_melee", "fly_grounded", "ranged_fly_vs_ground"]:
            seeds = range(34201, 34217) if role.startswith("ranged") else [34101, 34102]
            for seed in seeds:
                for side in ["AB", "BA"]:
                    rows.append(dict(scenario=f"p34_bal_{role}", seed=seed, leg=side, rounds=4,
                                     aliveL=2, aliveR=1, hpL=100, maxL=200, hpR=50, maxR=200))
        for role in ("melee", "ranged", "grounded"):
            rows.append(dict(scenario=f"p34_bal_{role}_fly_vs_ground_ratio", ratio="1.000"))
        verify = runner.flight_balance_errors
        self.assertFalse(verify(rows))
        for bad in [rows[1:], rows + [rows[0]], rows[:-1], [dict(rows[0], hpL=70)] + rows[1:],
                    [dict(rows[0], rounds=0)] + rows[1:], [dict(rows[0], maxL=0)] + rows[1:]]:
            self.assertTrue(verify(bad))

    def test_all_current_groups_have_evidence(self):
        for group_id in runner.GROUPS:
            self.assertTrue(runner.expected_case_ids(group_id), group_id)
        self.assertTrue({201, 206, 207} <= runner.expected_case_ids("g3"))
        self.assertTrue({203, 204, 205, 208} <= runner.expected_case_ids("g18"))
        self.assertTrue({167, 171, 173, 174} <= runner.expected_case_ids("g11"))
        self.assertTrue({168, 169} <= runner.expected_case_ids("g2"))
        self.assertEqual(runner.resolve_groups("g11,g1,g1b,g11"), ["g11", "g1a", "g1b"])

    def test_script_errors_and_failed_assertions_do_not_retry(self):
        for msg in ("Script Error", "Repeated Script Error burst in log.html", "#173 failed"):
            self.assertFalse(runner.transient_watchdog(msg))
        self.assertTrue(runner.is_runtime_error("[亡灵主宰·骑兵] 事件 charge.hit 的监听者出错"))
        for key in ("figure_barbarian_01", "perk_573_active", "pale_new_rider"):
            self.assertTrue(runner.is_runtime_error("SceneManager Unknown Brush requested: " + key))
        self.assertFalse(runner.is_runtime_error("Unknown Brush requested: 未定义的海岸笔刷"))
        with patch.object(runner, "run_live_once") as run, patch.object(runner, "store_verdict") as store:
            result = {"rc": 1, "retryable": False, "failures": ["1 script error(s)"]}
            self.assertEqual(runner.finish_group("g3", result, 1, 1, 1, {}, "test"), 1)
            run.assert_not_called()
            store.assert_called_once()

    def test_long_runs_do_not_precede_faster_feedback_or_share_the_last_result_screen(self):
        groups = runner.resolve_groups("g13,g8,g14,release,g16,g18,g9,g9,g17")
        plans, standalone = runner.plan_campaigns(groups)
        self.assertEqual(plans[-1]["groups"], ["g14"])
        self.assertEqual(standalone, ["g9", "g8", "g17", "g13"])
        self.assertCountEqual([g for plan in plans for g in plan["groups"]] + standalone, groups)
        with patch.object(runner, "run_live_group", return_value=1) as run:
            result = runner.run_live_groups(["g8", "g13", "g9"], packages={"fake": "hash"}, origin="test")
            self.assertEqual(result, (1, ["g9"]))
            run.assert_called_once()
            self.assertEqual(run.call_args.args, ("g9",))

    def test_watchdog_can_retry_once(self):
        with patch.object(runner, "run_live_once", return_value={"rc": 0}) as run, patch.object(runner, "store_verdict") as store:
            first = {"rc": 1, "retryable": True, "failures": ["Timed out after 1s"]}
            self.assertEqual(runner.finish_group("g3", first, 1, 1, 1, {}, "test"), 0)
            run.assert_called_once()
            self.assertEqual(store.call_args.args[-1], [first])

    @unittest.skipUnless(sys.platform == "win32", "Windows process ownership")
    def test_launcher_job_leaves_unrelated_process_running(self):
        import subprocess
        import time
        wait = "import time; time.sleep(20)"
        parent = ("import subprocess, sys, time; "
                  "subprocess.Popen([sys.executable, '-c', 'import time; time.sleep(20)']); time.sleep(20)")
        with TemporaryDirectory() as folder:
            other = subprocess.Popen([sys.executable, "-c", wait], creationflags=subprocess.CREATE_NO_WINDOW)
            job = runner.TestGameJob()
            try:
                job.start([sys.executable, "-c", parent], folder)
                deadline = time.monotonic() + 6
                while len(job.pids()) < 2 and time.monotonic() < deadline:
                    time.sleep(0.05)
                self.assertIn(job.proc.pid, job.pids())
                self.assertGreaterEqual(len(job.pids()), 2)
                self.assertNotIn(other.pid, job.pids())
                job.close()
                self.assertIsNotNone(job.proc.poll())
                self.assertIsNone(other.poll())
            finally:
                job.close()
                other.terminate()
                other.wait(timeout=5)

    def test_sidecar_refuses_busy_port_and_cleans_failed_start(self):
        import socket
        with TemporaryDirectory() as folder:
            server = runner.PlanBSidecar(True)
            server.server_exe = Path(folder) / "fake.exe"
            server.server_exe.touch()
            with patch.object(socket, "socket") as factory, patch.object(runner.subprocess, "Popen") as launch:
                factory.return_value.__enter__.return_value.bind.side_effect = OSError("already running")
                with self.assertRaisesRegex(RuntimeError, "already in use"):
                    server.__enter__()
                launch.assert_not_called()
                self.assertEqual(server.temp_files, [])
                factory.return_value.__enter__.return_value.bind.side_effect = None
                launch.side_effect = OSError("launch interrupted")
                with patch.object(runner, "move_to_recycle_bin", side_effect=lambda p: p.unlink()):
                    with self.assertRaisesRegex(OSError, "launch interrupted"):
                        server.__enter__()
                self.assertEqual(server.temp_files, [])
                self.assertTrue(server._out_fh.closed and server._err_fh.closed)

    def test_plan_b_models_invalidate_only_their_own_results(self):
        with TemporaryDirectory() as folder, patch.object(runner, "ROOT", Path(folder)):
            backend = Path(folder) / "plan_b_ai"
            backend.mkdir()
            model = backend / "weights.onnx"
            model.write_bytes(b"version one")
            first, standalone = runner.tests_digest("g13"), runner.tests_digest("g8")
            model.write_bytes(b"version two")
            self.assertNotEqual(first, runner.tests_digest("g13"))
            self.assertEqual(standalone, runner.tests_digest("g8"))

    def test_failure_after_last_group_never_becomes_cacheable_success(self):
        for errors in ([], ["post-combat cleanup failure"]):
            batch = {"rc": 1, "log": None, "global_errors": errors, "groups": {"g3": {"rc": 0, "checks": 10, "seconds": 1}}}
            with patch.object(runner, "run_suite_once", return_value=batch), patch.object(runner, "run_live_once") as live, \
                    patch.object(runner, "store_verdict") as store:
                rc, failed = runner.run_live_groups(["g3", "g8"], packages={"fake": "hash"}, origin="test")
                self.assertEqual((rc, failed), (1, ["g3"]))
                self.assertEqual(store.call_args.args[3]["rc"], 1)
                live.assert_not_called()


if __name__ == "__main__":
    unittest.main()
