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
import check_install
from deploy_checks import auto_groups, bundle_deltas, check_changed_scripts, package_changes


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

    def test_candidate_writer_cannot_overwrite_a_live_test_and_recovers_on_exit(self):
        import build
        import subprocess
        command = [sys.executable, "-c",
                   "from build import CandidateBusy, candidate_guard\n"
                   "import sys\n"
                   "try:\n"
                   "    with candidate_guard(sys.argv[1]): pass\n"
                   "except CandidateBusy:\n"
                   "    sys.exit(73)\n", str(self.build)]
        with build.candidate_guard(self.build):
            child = subprocess.run(command, cwd=build.ROOT, timeout=10)
            self.assertEqual(child.returncode, 73)
            with build.candidate_guard(self.root / "other"):
                pass
        child = subprocess.run(command, cwd=build.ROOT, timeout=10)
        self.assertEqual(child.returncode, 0)
        # An interrupted writer cannot leave a permanent stale lock.
        crash = [sys.executable, "-c", "from build import candidate_guard\nimport os,sys\n"
                 "with candidate_guard(sys.argv[1]): os._exit(9)", str(self.build)]
        self.assertEqual(subprocess.run(crash, cwd=build.ROOT, timeout=10).returncode, 9)
        with build.candidate_guard(self.build):
            pass

    def test_managed_campaign_rejects_missing_duplicate_or_unclaimed_script(self):
        import build
        make_bundle(self.a, {"scripts/a.nut": "source", "gfx/icon.png": "opaque"})
        module = {"directory": "campaign/part", "source": "frozen.zip", "members": ["scripts/a.nut"]}
        manifest = {"modules": [module], "patches": [], "outputs": [self.name]}
        script = self.root / module["directory"] / "scripts/a.nut"
        source = {"managed_extensions": [".nut"], "migrated_patches": ["old.json"], "output": self.name}
        with ZipFile(self.a) as zf:
            sources = {"frozen.zip": (source, zf)}
            with self.assertRaisesRegex(ValueError, "Missing managed file"):
                build.module_collisions(manifest, sources, self.root)
            script.parent.mkdir(parents=True)
            script.write_bytes(b"local")
            self.assertEqual(build.module_collisions(manifest, sources, self.root), 1)
            out, _ = build.collect(manifest, sources, set(), "modular", None, set(), self.root)
            self.assertEqual(out[self.name]["scripts/a.nut"][2], b"local")
            self.assertEqual(out[self.name]["gfx/icon.png"][2], b"opaque")
            manifest["patches"].append("old.json")
            with self.assertRaisesRegex(ValueError, "Migrated patches"):
                build.module_collisions(manifest, sources, self.root)
            manifest["patches"].clear()
            module["members"].append("scripts/a.nut")
            with self.assertRaisesRegex(ValueError, "duplicate owner"):
                build.module_collisions(manifest, sources, self.root)
            module["members"].clear()
            with self.assertRaisesRegex(ValueError, "Unmanaged scripts"):
                build.module_collisions(manifest, sources, self.root)

    def test_narrow_changes_combine_and_shared_code_falls_back(self):
        fx, ai, common = self.items
        self.assertEqual(set(self.select(fx)), {"g7", "g11", "g15"})
        self.assertEqual(package_changes(self.a, self.b), ({fx}, False))
        groups = self.select(fx, ai)
        self.assertTrue({"g11", "g12", "g6", "g4", "g15", "g17"} <= set(groups))
        self.assertFalse({"g8", "g9", "g13", "g16"} & set(groups))
        self.assertEqual(len(groups), len(set(groups)))
        self.assertEqual(self.select(common), self.release)
        self.assertEqual(self.select("scripts/new.nut"), self.release)
        self.assertEqual(self.select(fx, full=True), self.release)

    def test_pure_tactical_and_ui_art_stays_on_fast_g7_gate(self):
        art_files = (
            "brushes/pale_mounts_wyvern.brush",
            "gfx/pale_mounts_pegasus_gryphon.png",
            "gfx/ui/mounts/preview/flight_wyvern_v0.png",
            "gfx/fh_siege_props.png",
        )
        for member in art_files:
            self.items[member] = "v1"
        self.current = {self.name: make_bundle(self.a, self.items)}
        self.assertEqual(set(self.select(*art_files)), {"g7"})
        # Pure new media PNG addition must not force the 13-group release combat suite.
        self.assertEqual(set(self.select("gfx/ui/mounts/preview/new_preview.png")), {"g7"})

    def test_changed_layout_keeps_unit_checks_without_requiring_the_old_server(self):
        unit = "scripts/entity/tactical/enemies/new_rider.nut"
        solver = "mod_bg_unique_perks/autopilot/planb_flight_serializer.nut"
        expected = set(self.release) | {"g9", "g17"}
        self.assertEqual(set(self.select(unit, solver)), expected)
        self.items[unit] = self.items[solver] = "v1"
        self.current[self.name] = make_bundle(self.a, self.items)
        self.assertEqual(set(self.select(unit)), set(self.release) | {"g9"})
        del self.items[unit]
        self.assertEqual(set(self.select(solver)), expected)

    def test_frontier_groups_survive_shared_changes(self):
        world = "pale_sovereign/frontier_invasion.nut"
        combat = "pale_sovereign/elemental/damage.nut"
        self.assertTrue({"g19", "g20", "g21"} <= set(self.select(world, combat)))
        self.assertFalse({"g8", "g13"} & set(self.select(world, combat)))
        self.assertIn("g21", self.select("mod_maxi_tooltips/resistance_rows.nut"))

    def test_campaign_modules_select_real_post_battle_scenarios(self):
        for member in ("scripts/contracts/contracts/drive_away_cultists_contract.nut",
                       "davkul_local/aftermath.nut", "scripts/entity/tactical/cultist/mod_cultist_sacrifice.nut",
                       "scripts/!mods_preload/black_pyramid_beasts.nut", "black_pyramid_local/deaths.nut",
                       "davkul_local/core.nut", "black_pyramid_local/compat.nut"):
            self.items[member] = "v1"
        self.current = {self.name: make_bundle(self.a, self.items)}
        self.assertEqual(set(self.select("scripts/contracts/contracts/drive_away_cultists_contract.nut")),
                         {"g7", "g15", "g18"})
        self.assertEqual(set(self.select("davkul_local/aftermath.nut")), {"g7", "g15", "g18"})
        self.assertEqual(set(self.select("scripts/entity/tactical/cultist/mod_cultist_sacrifice.nut")),
                         set(self.release) | {"g9", "g18"})
        self.assertEqual(set(self.select("scripts/!mods_preload/black_pyramid_beasts.nut")),
                         {"g3", "g4", "g5", "g10", "g14"})
        self.assertEqual(set(self.select("black_pyramid_local/deaths.nut", "davkul_local/core.nut")),
                         set(self.release) | {"g9", "g18"})
        self.assertEqual(set(self.select("black_pyramid_local/compat.nut")), set(self.release))

    def test_world_clock_is_conditional(self):
        self.assertNotIn("g16", self.select("pale_sovereign/flight_skill_fx.nut"))
        daily = "pale_sovereign/mount_modules/living_mount_care.nut"
        self.items[daily] = "v1"
        self.current[self.name] = make_bundle(self.a, self.items)
        self.assertEqual(set(self.select(daily)), {"g1a", "g2", "g4", "g7", "g16"})
        self.assertEqual(set(self.select("pale_sovereign/company.nut")), set(self.release) | {"g16"})

    def test_post_install_requires_both_ledgers_and_manifest_dependencies(self):
        manifest = {"sources": [], "outputs": [self.name]}
        verify = check_install.check_packages
        self.assertEqual(verify(self.data, self.snapshot, manifest, deep=True), self.current)
        dependency = {"sources": [{"name": self.name, "output": None, "sha256": "bad"}], "outputs": []}
        with self.assertRaisesRegex(ValueError, "Dependencies differ"):
            verify(self.data, self.snapshot, dependency)
        ledger = self.snapshot / "active_source.json"
        ledger.write_text(json.dumps({"origin": "demo", "packages": {}}), encoding="utf-8")
        with self.assertRaisesRegex(ValueError, "source ledger"):
            verify(self.data, self.snapshot, manifest)

    def test_campaign_registrations_include_legacy_and_local_entry_points(self):
        members = {"scripts/!mods_preload/black_pyramid_beasts.nut": "",
                   "scripts/!mods_preload/mod_cultists.nut": ""}
        make_bundle(self.b, members)
        old = check_install.expected_registrations(self.b)
        self.assertTrue({"mod_undead_curse", "mod_elemental_reforged", "mod_davkul_rising"} <= old)
        self.assertNotIn("mod_local_black_pyramid", old)
        members["black_pyramid_local/compat.nut"] = ""
        make_bundle(self.b, members)
        installed = check_install.expected_registrations(self.b)
        self.assertEqual(installed, old | {"mod_local_black_pyramid"})
        row = '<div class="row info"><div>'
        raw = row + check_install.MENU + row + check_install.UI_READY
        for name in old:
            raw += row + f"Modern Hooks registered <b>mod</b> ({name}) version 1.0"
        self.assertEqual(check_install.menu_errors(raw, old), [])
        self.assertEqual(len(check_install.menu_errors(raw, installed)), 1)
        bridge = row + "Modern Hooks registered <b>mod</b> (mod_local_black_pyramid) version 1.0"
        self.assertEqual(check_install.menu_errors(raw + bridge, installed), [])
        self.assertEqual(len(check_install.menu_errors(raw + bridge * 2, installed)), 1)

    def test_clean_menu_detects_partial_and_contaminated_startup(self):
        row = '<div class="row info"><div>'
        raw = row + check_install.MENU + row + check_install.UI_READY
        for name in check_install.REQUIRED_MODS:
            raw += row + f"Modern Hooks registered <b>mod</b> ({name}) version 1.0"
        self.assertEqual(check_install.menu_errors(raw), [])
        for invalid in [raw.replace(check_install.UI_READY, ""), raw.replace("mod_pale_sovereign", "other"),
                        raw + row + "[CAV_TEST]", raw + row + "Script Error",
                        raw + row + "[PaleSovereign.Flight] registerUnit failed (missing): example",
                        raw + row.replace("info", "error") + "unclassified failure"]:
            self.assertTrue(check_install.menu_errors(invalid))

    def test_changes_to_dependencies_do_not_mask_flight_pet_deaths(self):
        extra = "scripts/companions/types/companions_pale_eagle.nut"
        desired = {self.name: (self.b, make_bundle(self.b, dict(self.items, **{extra: "v2"}))),
                   "dependency.zip": (None, "new")}
        for current in [self.current, dict(self.current, **{"dependency.zip": "old"})]:
            selected, _ = auto_groups(self.data, current, desired, {self.name}, self.release)
            self.assertEqual(set(selected), set(self.release) | {"g9", "g16"})

    def test_syntax_preflight_uses_only_new_or_changed_zip_members(self):
        fx, _, unchanged = self.items
        content = {fx: "patched", unchanged: "v1", "scripts/added.nut": "new", "gfx/image.png": "art"}
        desired = {self.name: (self.b, make_bundle(self.b, content))}
        delta = bundle_deltas(self.data, self.current, desired, {self.name})
        self.assertTrue(delta[self.name][1])
        scripts = []

        def check(path):
            scripts.append(path.read_text())
            return True, ""

        self.assertEqual(check_changed_scripts(delta, desired, check), 2)
        self.assertCountEqual(scripts, ["new", "patched"])
        with self.assertRaisesRegex(ValueError, "scripts/added.nut"):
            check_changed_scripts(delta, desired, lambda path: (path.read_text() != "new", "broken"))
        identical = bundle_deltas(self.data, self.current, {self.name: (self.a, self.current[self.name])}, {self.name})
        self.assertEqual(check_changed_scripts(identical, desired, check), 0)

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
    def test_failed_clean_start_restores_previous_installation_and_both_ledgers(self, _):
        desired = {self.name: (self.b, make_bundle(self.b, {"foo": "new"}))}
        before = {p: p.read_bytes() for p in (self.a, self.snapshot / "active.json", self.snapshot / "active_source.json")}

        def stop():
            target = deploy.live_packages(self.data, self.snapshot)
            self.assertEqual(target, {self.name: desired[self.name][1]})
            self.assertEqual(deploy.read_json(self.snapshot / "active_source.json")["packages"], target)
            raise ValueError("failed menu")

        with patch.object(sys, "stderr"), self.assertRaisesRegex(ValueError, "failed menu"):
            deploy.deploy(self.data, self.snapshot, desired, "modular", {}, self.current, verify=stop)
        for path, old in before.items():
            self.assertEqual(path.read_bytes(), old)
        self.assertEqual(deploy.live_packages(self.data, self.snapshot), self.current)

    @patch.object(deploy, "game_running", return_value=False)
    def test_failed_launch_never_replaces_an_external_change(self, _):
        desired = {self.name: (self.b, make_bundle(self.b, {"foo": "new"}))}

        def altered():
            make_bundle(self.a, {"concurrent": "change"})
            raise ValueError("another change")

        with self.assertRaisesRegex(ValueError, "Automatic rollback stopped"):
            deploy.deploy(self.data, self.snapshot, desired, "modular", {}, self.current, verify=altered)
        with ZipFile(self.a) as z:
            self.assertEqual(z.read("concurrent"), b"change")
        backup, = (self.snapshot / "deployments").glob("*/" + self.name)
        self.assertEqual(deploy.file_sha(backup), self.current[self.name])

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
