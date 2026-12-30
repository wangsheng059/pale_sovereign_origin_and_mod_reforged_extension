"""Validate daily scope escalation, source isolation and actual result accounting."""
import sys
from pathlib import Path
from unittest.mock import patch
import unittest

import quick_checks as quick
import run_suite as runner

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parents[1]))
import deploy


class DailyChecks(unittest.TestCase):
    def test_map_risk_keeps_real_full_group(self):
        for path in ("scripts/mapgen/templates/road.nut", "pale_sovereign/faction_hub_core.nut",
                     "pale_sovereign/faction_barbarian_orc.nut", "pale_sovereign/crusader_world.nut",
                     "pale_sovereign/faction_facilities.nut", "pale_sovereign/faction_field_watch.nut",
                     r"scripts\entity\world\locations\barbarian_camp.nut", "pale_sovereign/north_expansion/config.nut"):
            with self.subTest(path=path):
                delta = {"integration": ({path, "pale_sovereign/faction_ui.nut"}, False)}
                self.assertEqual(quick.choose(["g19", "g17"], delta), ["g19", "g17q"])
        for path in ("pale_sovereign/faction_ui_map.nut", "pale_sovereign/faction_stories.nut",
                     "pale_sovereign/guardian_tactics.nut"):
            self.assertEqual(quick.choose(["g17", "g19"], {"i": ({path}, False)}), ["g1719q"])

    def test_daily_template_does_not_mutate_release_groups(self):
        initial = runner.GROUPS.copy()
        pairs = {g: runner.tests_digest(g) for g in ("g17", "g19")}
        keys = list(quick.SHORT.values())
        with quick.prepare(runner, HERE, keys):
            for name in keys:
                script = Path(runner.GROUPS[name]["file"])
                ok, reason = runner.compile_nut(script)
                self.assertTrue(ok, reason)
                self.assertTrue(runner.check_save_guard_in_source(script)[0])
                self.assertGreater(len(runner.build_group_zip_bytes(name)), 1000)
            self.assertNotEqual(runner.tests_digest("g19q"), pairs["g19"])
            self.assertNotEqual(runner.tests_digest("g17q"), pairs["g17"])
            self.assertEqual(runner.tests_digest("g17"), pairs["g17"])
            self.assertEqual(runner.tests_digest("g19"), pairs["g19"])
        self.assertEqual(initial, runner.GROUPS)
        self.assertFalse(script.exists())
        self.assertFalse(set(keys).intersection(runner.resolve_groups("release")))

    def test_partial_duplicate_and_stalled_receipts_fail(self):
        maps = [dict(scenario="frontier_map", count=5, index=i, seed=s) for i,s in enumerate(quick.MAP_SEEDS)]
        self.assertFalse(quick.evidence("g19q", maps))
        self.assertTrue(quick.evidence("g19q", maps[:-1] + maps[:1]))
        self.assertTrue(quick.evidence("g1719q", maps))
        good = [dict(scenario=k, seed=v, pbCalls=0, stall=0, lateActions=0, rounds=6,
                     allies=3, foes=3, decisions=13, dealt=4, taken=5, petActions=2, actions=7,
                     net=1, charge=2, breath=1, antiAir=1, petNets=1, freeNetMiss=0, foeNetted=0,
                     foeFalls=1, ourNetted=0, ourFalls=0, rides=1, teamKey=2, foeKey=3, hp=5, hpMax=8,
                     mount=2, mountMax=2, foeHP=8, foeMax=9, foeMount=1, foeMountMax=2)
                for k, v in quick.BATTLES.items()]
        self.assertFalse(quick.evidence("g1719q", maps + good))
        self.assertTrue(runner.plan_a_receipt_errors(good))
        for change in ({"stall": 1}, {"lateActions": 1}, {"petActions": 0}, {"seed": 123}, {"rounds": 5}):
            self.assertTrue(quick.evidence("g17q", good[1:] + [dict(good[0], **change)]))

    def test_upkeep_scope_is_identity_based(self):
        import care_scope
        from tempfile import TemporaryDirectory
        from zipfile import ZipFile
        with TemporaryDirectory() as raw:
            root = Path(raw)
            mount = "pale_sovereign/mounts_content.nut"
            pet = "scripts/companions/types/companions_winged.nut"
            old = {mount: 'M.registerMount("horse", {Value=25});', pet: "cost=1"}
            new = {mount: 'M.registerMount("horse", {Value=40});', pet: "cost=2"}
            def scan():
                for name, data in (("old.zip", old), ("new.zip", new)):
                    with ZipFile(root / name, "w") as archive:
                        for path, source in data.items():
                            archive.writestr(path, source)
                return care_scope.selection(root, {"old.zip": (root/"new.zip", "-")},
                                            {"old.zip": (set(old) | set(new), False)})
            self.assertIsNone(scan())
            new[mount] += 'FC.registerFlyingMount("bone_new", {});'
            new["scripts/entity/tactical/bgp_pet/bgp_pet_hound.nut"] = "test"
            new["pale_sovereign/mount_modules/mammoths.nut"] = 'foreach(row in [["war_mammoth","test",4,false,100]]) M.registerMount(row[0],{});'
            plan = scan()
            self.assertEqual(plan["Mounts"], ["bone_new", "war_mammoth"])
            self.assertEqual(plan["Scripts"], ["scripts/entity/tactical/bgp_pet/bgp_pet_hound"])
            self.assertFalse(plan["Kinds"])
            ref = runner.tests_digest("g16")
            with care_scope.bind(runner, HERE, plan):
                self.assertNotEqual(runner.tests_digest("g16"), ref)
                self.assertTrue(runner.compile_nut(Path(runner.GROUPS["g16"]["file"]))[0])
            self.assertEqual(runner.tests_digest("g16"), ref)
            self.assertEqual(care_scope.care_changes("mounts_pets.nut",
                             "P.dailyLivingMaintenance <- function() { x=1; }",
                             "P.dailyLivingMaintenance <- function() { x=2; }"), {"living"})

    def test_fast_command_cannot_install(self):
        from contextlib import nullcontext
        with patch.object(deploy, "candidate_guard", return_value=nullcontext()), \
                patch.object(deploy, "run_deployment") as run, \
                patch.object(sys, "argv", ["deploy.py", "modular", "--build", "--quick"]):
            deploy.main()
            args, _, _, groups, auto = run.call_args.args
            self.assertEqual(groups, ["g17", "g19"])
            self.assertTrue(args.test_only)
            self.assertFalse(auto)
        with patch.object(deploy, "deploy") as install, patch("sys.stderr"), \
                patch.object(sys, "argv", ["deploy.py", "modular", "--quick", "--verify-install"]):
            with self.assertRaises(SystemExit):
                deploy.main()
            install.assert_not_called()


if __name__ == "__main__":
    unittest.main()
