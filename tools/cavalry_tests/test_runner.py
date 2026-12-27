"""Offline checks for the release gate. No launcher, player files, or active deployments."""
from pathlib import Path
import sys
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parent))
import run_suite as runner


class RunnerTests(unittest.TestCase):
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
        raw = "[CAV_TEST][GROUP_DONE] group=g3 pass=3 fail=0 total=3"
        cases = [{"num": n, "status": "PASS"} for n in (22, 35, 43)]
        self.assertEqual(runner.evidence_errors("g3", cases, [], raw), [])
        for bad in ([], cases[:2], [cases[0]] * 3):
            self.assertTrue(runner.evidence_errors("g3", bad, [], raw))
        self.assertTrue(runner.evidence_errors("g3", cases, [], raw.replace("total=3", "total=2")))
        self.assertTrue(runner.evidence_errors("g3", cases, [], raw * 2))

    def test_paired_run_needs_individual_results(self):
        raw = "[CAV_TEST][GROUP_DONE] group=g8 pass=1 fail=0 total=1"
        cases = [{"num": 0, "status": "PASS", "detail": "completed=2"}]
        legs = [dict(scenario="demo", seed="42", leg=x, aliveA="1") for x in ("AB", "BA")]
        self.assertFalse(runner.evidence_errors("g8", cases, legs, raw))
        self.assertTrue(runner.evidence_errors("g8", cases, legs[:1], raw))
        self.assertTrue(runner.evidence_errors("g8", cases, legs[:1] * 2, raw))

    def test_all_current_groups_have_evidence(self):
        for group_id in runner.GROUPS:
            self.assertTrue(runner.expected_case_ids(group_id), group_id)
        self.assertTrue({167, 171, 173, 174} <= runner.expected_case_ids("g11"))
        self.assertTrue({168, 169} <= runner.expected_case_ids("g2"))
        self.assertEqual(runner.resolve_groups("g11,g1,g1b,g11"), ["g11", "g1a", "g1b"])

    def test_script_errors_and_failed_assertions_do_not_retry(self):
        for msg in ("Script Error", "Repeated Script Error burst in log.html", "#173 failed"):
            self.assertFalse(runner.transient_watchdog(msg))
        self.assertTrue(runner.is_runtime_error("[亡灵主宰·骑兵] 事件 charge.hit 的监听者出错"))
        with patch.object(runner, "run_live_once") as run, patch.object(runner, "store_verdict") as store:
            result = {"rc": 1, "retryable": False, "failures": ["1 script error(s)"]}
            self.assertEqual(runner.finish_group("g3", result, 1, 1, 1, {}, "test"), 1)
            run.assert_not_called()
            store.assert_called_once()

    def test_watchdog_can_retry_once(self):
        with patch.object(runner, "run_live_once", return_value={"rc": 0}) as run, patch.object(runner, "store_verdict") as store:
            first = {"rc": 1, "retryable": True, "failures": ["Timed out after 1s"]}
            self.assertEqual(runner.finish_group("g3", first, 1, 1, 1, {}, "test"), 0)
            run.assert_called_once()
            self.assertEqual(store.call_args.args[-1], [first])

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
