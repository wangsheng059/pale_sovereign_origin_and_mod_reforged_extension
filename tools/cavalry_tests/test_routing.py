"""Exercise routing on real ZIP deltas and cache behavior with no changes to installed data."""
from pathlib import Path
import copy
import json
import sys
import tempfile
import unittest
from unittest.mock import patch
from zipfile import ZipFile

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parents[1]))
import deploy
import deploy_checks
import deploy_probes
import deploy_routes
import quick_checks
import run_suite as runner
import scoped_checks
from tools.faction_tests import check as probes


class VerdictTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.db = Path(temp.name) / "cache.json"
        self.enterContext(patch.object(runner, "RESULTS_PATH", self.db))
        self.a = {"a.zip": "A", "lib.zip": "static"}
        self.b = dict(self.a, **{"a.zip": "B"})

    @staticmethod
    def store(pack, ok=True, group="g3", **values):
        runner.store_verdict(group, pack, "temporary", dict(
            rc=0 if ok else 1, failures=[] if ok else ["failed"], seconds=5, checks=20, **values), [])

    def test_old_success_cannot_reappear_after_two_failures(self):
        self.store(self.a)
        self.store(self.a, False)
        self.store(self.b, False)
        self.assertFalse(runner.already_passed("g3", self.a))
        self.assertFalse(runner.already_passed("g3", self.b))
        self.store(self.a)
        self.assertTrue(runner.already_passed("g3", self.a))
        self.assertFalse(runner.already_passed("g3", self.b))

    def test_successes_survive_candidate_switches_but_not_test_or_scope_changes(self):
        for pkg in (self.a, self.b):
            self.store(pkg)
        self.assertTrue(runner.already_passed("g3", dict(reversed(list(self.a.items())))))
        self.assertTrue(runner.already_passed("g3", self.b))
        self.assertFalse(runner.already_passed("g3", dict(self.a, **{"lib.zip": "changed"})))
        with patch.object(runner, "tests_digest", return_value="new"):
            self.assertFalse(runner.already_passed("g3", self.a))
            self.store(self.a, False)
        self.assertTrue(runner.already_passed("g3", self.a))
        with patch.object(runner, "DEATH_UNITS", ["first"]):
            self.store(self.a, group="g9")
            runner.DEATH_UNITS.append("second")
            self.assertFalse(runner.already_passed("g9", self.a))

    def test_interrupted_retest_invalidates_only_exact_key(self):
        self.store(self.a)
        self.store(self.b)
        with patch.dict(runner.GROUPS["g3"], {}):
            runner.begin_attempt(["g3"], self.a)
            self.assertFalse(runner.already_passed("g3", self.a))
            self.assertTrue(runner.already_passed("g3", self.b))
            with patch.object(runner, "tests_digest", return_value="edited-during-run"):
                with self.assertRaisesRegex(ValueError, "inputs changed"):
                    self.store(self.a)
                self.assertFalse(runner.already_passed("g3", self.a))

    def test_ambiguous_legacy_entries_and_corrupt_files_are_never_promoted(self):
        self.store(self.a)
        data = runner.load_results()
        del data["g3"]["by_candidate"]
        runner.save_results(data)
        self.assertFalse(runner.already_passed("g3", self.a))
        for text in ("{", "[]", '{"g3":null}', '{"g3":{"by_candidate":1}}'):
            self.db.write_text(text, encoding="utf8")
            self.assertFalse(runner.already_passed("g3", self.a))
        self.store(self.b)
        self.assertTrue(runner.already_passed("g3", self.b))

    def test_retention_is_bounded_and_eviction_means_retest(self):
        for i in range(runner.CACHE_LIMIT + 1):
            self.store({"a.zip": str(i)})
        entry = runner.load_results()["g3"]
        self.assertEqual(len(entry["by_candidate"]), runner.CACHE_LIMIT)
        self.assertFalse(runner.already_passed("g3", {"a.zip": "0"}))
        self.assertTrue(runner.already_passed("g3", {"a.zip": str(runner.CACHE_LIMIT)}))

    @staticmethod
    def maps():
        return [dict(scenario="frontier_map", index=str(i), seed="CAVTESTG15" if not i else f"VFRONT{1000+i}",
                     roads=0 if i in (27, 29) else 3, count=0 if i == 29 else 5) for i in range(30)]

    def test_aggregate_success_is_insufficient_for_full_maps_and_cached_reads(self):
        rows = self.maps()
        cases = [dict(num=n, status="PASS") for n in runner.expected_case_ids("g19")]
        self.assertEqual(len(cases), 41)
        def evidence(which, detail):
            n = len(which)
            return runner.evidence_errors("g19", which, detail,
                                          f"[CAV_TEST][GROUP_DONE] group=g19 pass={n} fail=0 total={n}")
        self.assertFalse(evidence(cases, rows))
        self.assertTrue(evidence([r for r in cases if r["num"] != 1942], rows))
        self.store(self.a, group="g19", pairs=rows)
        self.assertTrue(runner.already_passed("g19", self.a))
        for bad in [rows[1:], rows + rows[-1:], [rows[1]] + rows[1:], rows[::-1],
                    *[[dict(rows[0], **v)] + rows[1:] for v in
                      ({"count": 4}, {"seed": "wrong"}, {"index": 4}, {"roads": 0})],
                    rows[:-1] + [dict(rows[-1], count=5)]]:
            self.assertTrue(evidence(cases, bad))
            self.store(self.b, group="g19", pairs=bad)
            self.assertFalse(runner.already_passed("g19", self.b))
            self.assertTrue(runner.already_passed("g19", self.a))

    def test_quick_map_does_not_satisfy_full_map_or_mixed_receipt(self):
        maps = [dict(scenario="frontier_map", index=i, seed=s, count=5) for i, s in enumerate(quick_checks.MAP_SEEDS)]
        with deploy.selected_tests(HERE, ["g19q", "g1719q"]):
            self.store(self.a, group="g19q", pairs=maps)
            self.store(self.a, group="g1719q", pairs=maps)
            self.assertTrue(runner.already_passed("g19q", self.a))
            self.assertFalse(runner.already_passed("g1719q", self.a))
            self.assertFalse(runner.already_passed("g19", self.a))


class SelectionTests(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.root = Path(folder.name)
        self.release = runner.resolve_groups("release")

    def choose(self, changes, *, new=(), drop=(), reorder=False, full=False):
        a, b = self.root / "bundle.zip", self.root / "new.zip"
        with ZipFile(a, "w") as old, ZipFile(b, "w") as next_zip:
            for path, contents in changes.items():
                if path not in new:
                    old.writestr(path, contents[0])
            names = list(changes)
            for path in (names[::-1] if reorder else names):
                if path not in drop:
                    next_zip.writestr(path, changes[path][1])
        before = {a.name: deploy.file_sha(a)}
        target = {a.name: (b, deploy.file_sha(b))}
        result, _ = deploy_checks.auto_groups(self.root, before, target, {a.name}, self.release, full=full)
        self.assertEqual(len(set(result)), len(result))
        return set(result)

    def one(self, path, a="x=1", b="x=2"):
        return self.choose({path: (a, b)})

    def test_comments_text_and_executable_hooks_are_distinct(self):
        p = "pale_sovereign/mounts_hooks.nut"
        self.assertEqual(self.one(p, "// old\nx=1", "// new\nx=1"), set())
        self.assertEqual(self.one(p, 'label="旧名字";', 'label="新名字";'), {"g7"})
        self.assertIn("g17", self.one(p, 'return "值"==v;', 'return "新值"==v;'))
        self.assertIn("g17", self.one(p, 'x="https://a";', 'x="https://b";'))
        self.assertEqual(self.one("pale_sovereign/north_expansion/const.nut",
                                  'name="最大疲劳"', 'name="疲劳值上限"'), {"g7"})
        self.assertTrue(set(self.release) <= self.one("pale_sovereign/unknown.nut"))

    def test_story_weight_and_ui_do_not_generate_the_world_or_start_generic_battles(self):
        g = self.one("pale_sovereign/faction_targets.nut", 'return k=="E1"?34:0;', 'return k=="E1"?95:0;')
        self.assertEqual(g, {"g20", "fr205"})
        p = "pale_sovereign/faction_targets.nut"
        chain = 'F.storyScore <- function( k )\n{\n    return k=="E4"?100:k=="E1"?95:k=="E6"?70:k=="E3"?8:20;\n}'
        self.assertEqual(self.one(p, chain, chain.replace("?95", "?99")), {"g20", "fr205"})
        changed = chain.replace("?70", "?80")
        self.assertEqual(self.one(p, chain, changed), {"g20", "fr207"})
        self.assertEqual(self.one(p, chain, changed.replace("?95", "?96")), {"g20", "fr205", "fr207"})
        self.assertIn("g20e", self.one(p, chain, changed.replace(":20;", ":30;")))
        self.assertIn("g20e", self.one(p, chain, changed + "\ncommit(budget);"))
        self.assertEqual(self.one("pale_sovereign/frontier_ui.nut"), {"g7", "fr180north", "fr203"})
        self.assertIn("fr180sites", self.one("pale_sovereign/faction_ui_map.nut"))
        self.assertIn("g20e", self.one("pale_sovereign/faction_insiders.nut"))
        self.assertIn("fr207", self.one("pale_sovereign/faction_insiders.nut"))
        self.assertEqual(self.one("pale_sovereign/faction_retake.nut"),
                         {"g20", "g20e", "fr209", "fr210", "fr79"})

    def test_targeted_actions_avoid_unrelated_coverage_and_global_changes_expand_again(self):
        self.assertEqual(self.one("pale_sovereign/guardian_tactics.nut"), {"g6local", "fr204"})
        self.assertEqual(self.one("scripts/ai/pale_pet_weapon.nut"), {"fr194", "fr195", "fr197"})
        self.assertTrue({"fr198", "g6local", "g12local"} <= self.one("pale_sovereign/mounts_ai_casters.nut"))
        self.assertIn("g17", self.one("pale_sovereign/autopilot.nut"))
        self.assertIn("g19", self.one("pale_sovereign/faction_hub_core.nut"))
        self.assertIn("g19", self.one("scripts/mapgen/templates/roads.nut"))
        self.assertIn("g21gear", self.one("scripts/items/armor_upgrades/new.nut"))
        self.assertIn("g21damage", self.one("pale_sovereign/elemental/resistance.nut"))

    def test_load_order_unknown_deletions_and_shared_changes_keep_the_fallback(self):
        change = {"pale_sovereign/frontier_ui.nut": ("x", "x"), "pale_sovereign/faction_court.nut": ("y", "y")}
        self.assertEqual(self.choose(change, reorder=True), set(self.release))
        self.assertTrue(set(self.release) <= self.choose(change, drop=list(change)[:1]))
        change["pale_sovereign/guardian_tactics.nut"] = ("", "x=5")
        change["pale_sovereign/unknown.nut"] = ("a", "b")
        groups = self.choose(change, new=["pale_sovereign/guardian_tactics.nut"])
        self.assertTrue(set(self.release) | {"fr204"} <= groups)
        self.assertNotIn("g6local", groups)

    def test_subsets_never_replace_a_stronger_contract(self):
        self.assertEqual(deploy_routes.normalize(["g21gear", "g21damage"]), {"g21local"})
        self.assertEqual(deploy_routes.normalize(["g21", "g21gear", "g21damage"]), {"g21"})
        self.assertEqual(deploy_routes.normalize(["fr180sites", "fr180north"]), {"fr180"})
        self.assertEqual(deploy_routes.normalize(["g17q", "g19q"]), {"g1719q"})
        self.assertEqual(deploy_routes.normalize(["g6local", "g17q", "g19q"], True), {"g6", "g17", "g19"})


class ProbeTests(unittest.TestCase):
    def test_real_partial_scripts_compile_with_separate_case_sets_and_cleanup(self):
        ids = list(scoped_checks.SLICES)
        original = copy.deepcopy(runner.GROUPS)
        with deploy.selected_tests(HERE, ids):
            for key in ids:
                path = Path(runner.GROUPS[key]["file"])
                self.assertTrue(runner.compile_nut(path)[0], key)
                self.assertTrue(runner.check_save_guard_in_source(path)[0])
                parent = scoped_checks.SLICES[key][0]
                self.assertNotEqual(runner.tests_digest(key), runner.tests_digest(parent))
                self.assertTrue(runner.expected_case_ids(key) <= runner.expected_case_ids(parent))
            self.assertEqual(runner.expected_case_ids("g12local"), runner.expected_case_ids("g12") - {117})
            self.assertEqual(runner.expected_case_ids("g21local"), runner.expected_case_ids("g21") - {2121})
            self.assertTrue({2101, 2120, 2122} <= runner.expected_case_ids("g21gear"))
            plans, independent = runner.plan_campaigns(ids)
            self.assertEqual([r["kind"] for r in plans], ["tactical", "world"])
            self.assertCountEqual(independent, ids[2:])
        self.assertFalse(path.exists())
        self.assertEqual(original, runner.GROUPS)

    def test_same_number_does_not_share_registration_or_map_contract(self):
        with deploy.selected_tests(HERE, ["fr19", "fr20", "fr21"]):
            old = runner.tests_digest("g19")
            self.assertNotEqual(runner.tests_digest("fr19"), old)
            with deploy_probes._native(runner, ["fr19"]):
                self.assertNotIn(1930, runner.expected_case_ids("g19"))
                self.assertTrue(runner.GROUPS["g19"]["faction"])
            self.assertEqual(runner.tests_digest("g19"), old)
            self.assertIn(1930, runner.expected_case_ids("g19"))
        self.assertNotIn("fr19", runner.GROUPS)

    def test_only_compatible_probes_share_fresh_campaigns(self):
        ids = ["fr205", "fr206", "fr208", "fr207", "fr194", "fr195", "fr197", "fr180sites", "fr79"]
        with deploy.selected_tests(HERE, ids):
            batches = list(deploy_probes.batches(runner, ids))
            self.assertIn(list(deploy_probes.STORIES), batches)
            self.assertIn(["fr194", "fr197"], batches)
            self.assertIn(["fr195"], batches)
            self.assertIn(["fr79"], batches)
            self.assertIn(["fr180sites"], batches)
            self.assertCountEqual([g for batch in batches for g in batch], ids)

    def test_scoped_layout_must_return_every_requested_frame(self):
        with deploy.selected_tests(HERE, list(scoped_checks.PAGES)):
            for gid, pages in scoped_checks.PAGES.items():
                cfg = runner.GROUPS[gid]
                self.assertTrue(runner.compile_nut(Path(cfg["file"]))[0])
                rows = [dict(scenario="screen_capture", page=n) for n in pages.split()]
                rows.extend(dict(scenario="fh_metrics", view=n, clip="0", missing="0", short="0") for n in pages.split())
                self.assertFalse(cfg["validate"](dict(pairs=rows, captures=pages.split())))
                self.assertTrue(cfg["validate"](dict(pairs=rows, captures=pages.split()[:-1])))
                self.assertTrue(cfg["validate"](dict(pairs=rows[1:], captures=pages.split())))

    def test_specific_probe_failure_stops_broad_runs(self):
        with patch.object(deploy_probes, "execute", return_value=(1, ["fr209"])), \
                patch.object(runner, "run_live_groups") as main:
            self.assertEqual(deploy.run_selected(["g19", "fr209"], {}, "test"), (1, ["fr209"]))
            main.assert_not_called()

    def test_manual_and_automatic_run_share_the_protected_faction_implementation(self):
        self.assertIs(probes.suite, runner)
        pkgs = {"test": "candidate"}
        with tempfile.TemporaryDirectory() as directory, \
                patch.object(runner, "RESULTS_PATH", Path(directory) / "cache.json"), \
                patch.object(runner, "package_hashes", return_value=pkgs), \
                patch.object(probes, "run_one") as one, deploy.selected_tests(HERE, ["fr209"]):
            one.return_value = dict(rc=0, failures=[], pairs=[], checks=11, seconds=2)
            self.assertEqual(deploy_probes.execute(runner, ["fr209"], pkgs, "test", Path(directory)), (0, []))
            self.assertTrue(runner.already_passed("fr209", pkgs))
            one.return_value = dict(rc=1, failures=["failed"], pairs=[], checks=3, seconds=2)
            self.assertEqual(deploy_probes.execute(runner, ["fr209"], pkgs, "test", Path(directory)), (1, ["fr209"]))
            self.assertFalse(runner.already_passed("fr209", pkgs))

    def test_explicit_ids_cannot_escape_the_probe_directory(self):
        for key in ("fr../g209", "frg19", "fr1/../../unsafe", "fr180other"):
            with self.assertRaises(ValueError):
                deploy.resolve_tests(key)
        self.assertEqual(deploy.resolve_tests("fr19,g19,fr19,g6local"), ["fr19", "g19", "g6local"])


if __name__ == "__main__":
    unittest.main()
