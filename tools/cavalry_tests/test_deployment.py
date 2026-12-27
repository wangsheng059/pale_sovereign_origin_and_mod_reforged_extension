"""Exercise deployment decisions and rollback using disposable bundles only."""
from pathlib import Path
import json
import sys
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch
from zipfile import ZIP_STORED, ZipFile

sys.path.insert(0, str(Path(__file__).resolve().parents[2]))
import deploy
from deploy_checks import auto_groups, package_changes


def make_bundle(path, contents):
    with ZipFile(path, "w", ZIP_STORED) as zf:
        for name, value in contents.items():
            zf.writestr(name, value)
    return deploy.file_sha(path)


class DeploymentTests(unittest.TestCase):
    def setUp(self):
        temp = TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.data = self.root / "data"
        self.snapshot = self.root / "snapshot"
        self.build = self.root / "build"
        for d in (self.data, self.snapshot, self.build):
            d.mkdir()
        self.name = "zz_local_integration.zip"
        self.a = self.data / self.name
        self.b = self.build / self.name
        self.release = deploy.run_suite.resolve_groups("release")
        self.items = {
            "pale_sovereign/flight_skill_fx.nut": "v1",
            "pale_sovereign/mounts_ai_autopilot.nut": "v1",
            "scripts/skills/racial/test.nut": "v1",
        }
        self.current = {self.name: make_bundle(self.a, self.items)}
        self.old_provenance = {"origin": "demo", "packages": self.current}
        (self.snapshot / "active.json").write_text(json.dumps(self.current), encoding="utf-8")
        (self.snapshot / "active_source.json").write_text(json.dumps(self.old_provenance), encoding="utf-8")

    def select(self, *members, full=False):
        content = dict(self.items)
        for member in members:
            content[member] = "v2"
        desired = {self.name: (self.b, make_bundle(self.b, content))}
        return auto_groups(self.data, self.current, desired, {self.name}, self.release, full=full)[0]

    def test_narrow_changes_combine_and_shared_code_falls_back(self):
        fx, ai, common = self.items
        self.assertEqual(set(self.select(fx)), {"g7", "g11", "g15"})
        self.assertEqual(package_changes(self.a, self.b), ({fx}, False))
        groups = self.select(fx, ai)
        self.assertTrue({"g11", "g12", "g6", "g4", "g15"} <= set(groups))
        self.assertEqual(len(groups), len(set(groups)))
        self.assertEqual(self.select(common), self.release)
        self.assertEqual(self.select("scripts/new.nut"), self.release)
        self.assertEqual(self.select(fx, full=True), self.release)

    def test_changed_layout_keeps_unit_and_plan_b_checks(self):
        unit = "scripts/entity/tactical/enemies/new_rider.nut"
        solver = "mod_bg_unique_perks/autopilot/planb_flight_serializer.nut"
        expected = set(self.release) | {"g9", "g13"}
        self.assertEqual(set(self.select(unit, solver)), expected)
        self.items[unit] = self.items[solver] = "v1"
        self.current[self.name] = make_bundle(self.a, self.items)
        self.assertEqual(set(self.select(unit)), set(self.release) | {"g9"})
        del self.items[unit]
        self.assertEqual(set(self.select(solver)), expected)

    def test_world_clock_is_conditional(self):
        self.assertNotIn("g16", self.select("pale_sovereign/flight_skill_fx.nut"))
        daily = "pale_sovereign/mount_modules/living_mount_care.nut"
        self.items[daily] = "v1"
        self.current[self.name] = make_bundle(self.a, self.items)
        self.assertEqual(set(self.select(daily)), {"g1a", "g2", "g4", "g7", "g16"})
        self.assertEqual(set(self.select("pale_sovereign/company.nut")), set(self.release) | {"g16"})

    def test_inconsistent_suite_result_is_not_a_pass(self):
        with patch.object(deploy, "game_running", return_value=False), \
                patch.object(deploy.candidate, "make_game", return_value=self.root), \
                patch.object(deploy.run_suite, "use_game"), \
                patch.object(deploy.run_suite, "run_live_groups", return_value=(1, [])), \
                patch.object(deploy.run_suite, "package_hashes", return_value=self.current):
            with self.assertRaisesRegex(ValueError, "without a group verdict"):
                deploy.test_candidate({self.name: (self.a, self.current[self.name])}, ["g3"], {}, self.root, True)

    @patch.object(deploy, "game_running", return_value=False)
    def test_stale_active_snapshot_and_bad_archives_never_replace_data(self, _):
        self.b.write_bytes(b"not a zip")
        desired = {self.name: (self.b, deploy.file_sha(self.b))}
        with self.assertRaisesRegex(ValueError, "Active deployment changed"):
            deploy.deploy(self.data, self.snapshot, desired, "modular", {}, {"stale": "value"})
        with self.assertRaisesRegex(ValueError, "Unreadable ZIP"):
            deploy.deploy(self.data, self.snapshot, desired, "modular", {}, self.current)
        self.assertEqual(deploy.live_packages(self.data, self.snapshot), self.current)

    @patch.object(deploy, "game_running", return_value=False)
    def test_both_ledgers_and_package_rollback_on_commit_failure(self, _):
        desired = {self.name: (self.b, make_bundle(self.b, {"foo": "new"}))}
        original = Path.replace

        def interrupt(path, target):
            if target == self.snapshot / "active.json":
                raise OSError("simulated ledger interruption")
            return original(path, target)

        with patch.object(Path, "replace", interrupt):
            with self.assertRaisesRegex(OSError, "simulated ledger interruption"):
                deploy.deploy(self.data, self.snapshot, desired, "modular", {}, self.current)
        self.assertEqual(deploy.live_packages(self.data, self.snapshot), self.current)
        self.assertEqual(deploy.read_json(self.snapshot / "active_source.json"), self.old_provenance)


if __name__ == "__main__":
    unittest.main()
