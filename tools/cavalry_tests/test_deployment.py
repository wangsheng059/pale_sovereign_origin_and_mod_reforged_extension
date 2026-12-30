"""Exercise deployment decisions and rollback using disposable bundles only."""
from pathlib import Path
import json
import sys
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch
from zipfile import ZIP_DEFLATED, ZIP_STORED, ZipFile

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
        expected = set(self.release) | {"g9"}
        self.assertEqual(set(self.select(unit, solver)), expected)
        self.items[unit] = self.items[solver] = "v1"
        self.current[self.name] = make_bundle(self.a, self.items)
        self.assertEqual(set(self.select(unit)), set(self.release) | {"g9"})
        del self.items[unit]
        self.assertEqual(set(self.select(solver)), set(self.release))

    def test_frontier_groups_survive_shared_changes(self):
        world = "pale_sovereign/frontier_invasion.nut"
        combat = "pale_sovereign/elemental/damage.nut"
        self.assertTrue({"g19", "g20", "g21"} <= set(self.select(world, combat)))
        self.assertFalse({"g8", "g9", "g13", "g17"} & set(self.select(world, combat)))
        self.assertIn("g20e", self.select(world, combat))
        self.assertFalse({"g17", "g20e"} & set(self.select("pale_sovereign/frontier_ui.nut", combat)))
        self.assertIn("g17", self.select("pale_sovereign/mounts_charge.nut"))
        self.assertIn("g17", self.select("mod_ac_ph_compat/pet_skills.nut"))
        self.assertFalse({"g17", "g20e"} & set(self.select("scripts/skills/actives/bgp_necro_bind_skill.nut")))
        self.assertEqual(set(self.select("mod_maxi_tooltips/resistance_rows.nut")), {"g7", "g15", "g21gear", "fr183", "fr200"})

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
                         set(self.release) | {"g18"})
        self.assertEqual(set(self.select("black_pyramid_local/compat.nut")), set(self.release))

    def test_world_clock_is_conditional(self):
        self.assertNotIn("g16", self.select("pale_sovereign/flight_skill_fx.nut"))
        daily = "pale_sovereign/mount_modules/living_mount_care.nut"
        self.items[daily] = "v1"
        self.current[self.name] = make_bundle(self.a, self.items)
        self.assertEqual(set(self.select(daily)), {"g1a", "g2", "g4", "g7", "g16"})
        self.assertEqual(set(self.select("pale_sovereign/company.nut")), set(self.release))
        for name in ("pale_sovereign/frontier_orcs.nut", "pale_sovereign/faction_stories.nut",
                     "pale_sovereign/mounts_pets.nut", "mod_ac_ph_compat/flight_pets.nut"):
            self.assertNotIn("g16", self.select(name))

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

    def test_scope_only_contains_changed_spawnable_units_still_present(self):
        unit = "scripts/entity/tactical/enemies/changed.nut"
        removed = "scripts/entity/tactical/enemies/gone.nut"
        untouched = "scripts/entity/tactical/enemies/stable.nut"
        base = "scripts/entity/tactical/enemies/rf_draugr.nut"
        desired = {self.name: (self.b, make_bundle(self.b, {unit: "2", untouched: "1", base: "2"}))}
        delta = {self.name: ({unit, removed, base}, True)}
        self.assertEqual(deploy.changed_units(delta, desired), [unit[:-4]])
        self.assertFalse(deploy.changed_units({self.name: ({removed}, True)}, desired))

    def test_changes_to_dependencies_do_not_mask_flight_pet_deaths(self):
        extra = "scripts/companions/types/companions_pale_eagle.nut"
        desired = {self.name: (self.b, make_bundle(self.b, dict(self.items, **{extra: "v2"}))),
                   "dependency.zip": (None, "new")}
        for current in [self.current, dict(self.current, **{"dependency.zip": "old"})]:
            selected, _ = auto_groups(self.data, current, desired, {self.name}, self.release)
            self.assertEqual(set(selected), set(self.release) | {"g9", "g16", "g17", "fr184", "fr197", "fr199"})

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

    def test_syntax_cache_tracks_payload_compiler_and_failed_attempts(self):
        cache = self.root / "syntax.json"
        compiler = self.root / "sq.exe"
        compiler.write_bytes(b"version one")
        checked = []

        def compile_test(path):
            checked.append(path.read_bytes())
            return path.read_bytes() != b"bad", "invalid"

        def run(source, refresh=False):
            files = {"changed.nut": source, "stable.nut": "keep"}
            desired = {self.name: (self.b, make_bundle(self.b, files))}
            return check_changed_scripts({self.name: (set(files), True)}, desired, compile_test,
                                         cache_path=cache, sq_exe=compiler, refresh=refresh)

        self.assertEqual(run("one"), 2)
        run("one")
        self.assertEqual(len(checked), 2)
        run("two")
        self.assertEqual(len(checked), 3)
        for _ in range(2):
            with self.assertRaisesRegex(ValueError, "invalid"):
                run("bad")
        self.assertEqual(len(checked), 5)
        compiler.write_bytes(b"version two")
        run("two")
        run("two", refresh=True)
        self.assertEqual(len(checked), 9)

    def test_cached_group_does_not_diff_or_launch(self):
        with patch.object(deploy, "game_running", return_value=False), \
                patch.object(deploy.run_suite, "use_game"), \
                patch.object(deploy.run_suite, "already_passed", return_value=True):
            self.assertEqual(deploy.test_candidate({}, ["g3"], {}, self.root, False,
                                                   lambda: self.fail("read cached inputs")), [])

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


class ClientReleaseTests(unittest.TestCase):
    def setUp(self):
        import build
        self.build = build
        temp = TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.game_root = self.root / "game"
        self.tree = self.game_root / "mod_src"
        self.dist = self.tree / "dist" / "modular"
        self.out_dir = self.game_root / "out_modpack"
        self.live_data = self.game_root / "data"
        self.real_policy = json.loads((build.ROOT / "client_release.json").read_text(encoding="utf-8"))
        self.snapshot_rel = "data_removed_mods/snapshot_test"
        self.packages_dir = self.game_root / self.snapshot_rel / "packages"
        for d in (
            self.tree,
            self.dist,
            self.live_data,
            self.packages_dir / "nested_reforged",
            self.game_root / "awesome-battle-brothers",
            self.game_root / "modpack",
        ):
            d.mkdir(parents=True, exist_ok=True)

        excluded_rel = "rules/perks/planb_dev_only.nut"
        excluded_file = self.tree / excluded_rel
        excluded_file.parent.mkdir(parents=True, exist_ok=True)
        excluded_file.write_text("// excluded dev script\n", encoding="utf-8")

        self.readme_bytes = "V6.1 说明：已移除历史 Plan B 后端，仅保留纯本地 Plan A 自动战斗。\n".encode("utf-8")
        (self.tree / "Readme.txt").write_bytes(self.readme_bytes)
        (self.game_root / "modpack" / "亡灵主宰mod反馈地址.txt").write_bytes(b"https://example.invalid/feedback\n")
        (self.game_root / "bb-launcher-gog.exe").write_bytes(b"MZ-fake-launcher-root")
        (self.game_root / "awesome-battle-brothers" / "bb-launcher-gog.exe").write_bytes(b"MZ-fake-launcher-sub")

        sources = []
        self.local_outputs = []
        self.local_shas = {}
        self.release_files = list(self.real_policy["files"])
        for arcname in self.release_files:
            if not arcname.startswith("data/"):
                continue
            filename = arcname.removeprefix("data/")
            if filename.startswith("zz_local_"):
                self.local_outputs.append(filename)
                digest = make_bundle(self.dist / filename, {
                    f"scripts/{filename.removesuffix('.zip')}.nut": f"// clean {filename}\n",
                })
                self.local_shas[filename] = digest
                (self.live_data / filename).write_bytes((self.dist / filename).read_bytes())
            else:
                if filename == "mod_msu_改版总前置.zip":
                    # Mirror upstream MSU's legitimate debug system path inside a locked dependency.
                    contents = {"msu/systems/debug/debug_system.nut": "// upstream msu debug\n"}
                else:
                    contents = {"scripts/upstream.nut": f"// locked {filename}\n"}
                if filename.startswith("mod_reforged_"):
                    rel_archive = f"nested_reforged/{filename}"
                    digest = make_bundle(self.packages_dir / rel_archive, contents)
                    sources.append({"name": filename, "output": None, "sha256": digest, "archive": rel_archive})
                else:
                    digest = make_bundle(self.packages_dir / filename, contents)
                    sources.append({"name": filename, "output": None, "sha256": digest})

        (self.dist / "deployment.json").write_text(json.dumps({
            "profile": "modular",
            "omitted_modules": [],
            "generated": dict(self.local_shas),
        }, ensure_ascii=False, indent=2), encoding="utf-8")

        manifest = {
            "snapshot": self.snapshot_rel,
            "outputs": list(self.local_outputs) + ["亡灵主宰音乐包.zip"],
            "sources": sources,
            "local_release": "client_release.json",
        }
        (self.tree / "manifest.json").write_text(json.dumps(manifest, ensure_ascii=False, indent=2), encoding="utf-8")
        policy = {
            "files": self.release_files,
            "excluded_module_files": [excluded_rel],
            "archive_name": self.real_policy["archive_name"],
        }
        (self.tree / "client_release.json").write_text(json.dumps(policy, ensure_ascii=False, indent=2), encoding="utf-8")

    def _build_synthetic_release_zip(self, target, overrides=None, rename_readme=False, extra=None):
        overrides = overrides or {}
        extra = extra or {}
        plan = self.build.resolve_client_release_inputs(
            dist_dir=self.dist, out_dir=self.out_dir, tree=self.tree, game_root=self.game_root
        )
        with ZipFile(target, "w", ZIP_STORED) as zf:
            for arcname, src in plan["resolved"]:
                out_name = "Readme.txt" if (rename_readme and arcname == "必读说明.txt") else arcname
                payload = overrides[arcname] if arcname in overrides else src.read_bytes()
                zf.writestr(out_name, payload)
            for arcname, payload in extra.items():
                zf.writestr(arcname, payload)
        return target

    def test_real_client_release_policy_targets_v61_pure_client(self):
        manifest = json.loads((self.build.ROOT / "manifest.json").read_text(encoding="utf-8"))
        policy = self.build.client_policy(manifest, self.build.ROOT)
        self.assertEqual(policy["archive_name"], "V6.1_重铸扩展_亡灵主宰_需启动器.zip")
        self.assertEqual(len(policy["files"]), 22)
        self.assertIn("必读说明.txt", policy["files"])
        self.assertNotIn("Readme.txt", policy["files"])
        self.assertTrue({
            "data/zz_local_interface.zip",
            "data/zz_local_campaign.zip",
            "data/zz_local_rules.zip",
            "data/zz_local_integration.zip",
        } <= set(policy["files"]))
        self.assertNotIn("data/亡灵主宰音乐包.zip", policy["files"])
        self.assertNotIn("data/zz_local_soundtrack.zip", policy["files"])

    def test_check_client_member_blocks_planb_and_bin_payloads(self):
        for bad_name in (
            "plan_b_ai/enemy_bc_v6.1.bin",
            "weights/gen88_afterstate_head.bin",
            "model.ONNX",
            "启动战场兄弟_含AI后端.bat",
            "mod_bg_unique_perks/autopilot/planb_actor_serializer.nut",
            "mod_bg_unique_perks/autopilot/frontline_planb_atomic_eval.nut",
            "ui/mods/bgp_rollout/rollout_bridge.js",
            "debug/probe.nut",
        ):
            with self.assertRaisesRegex(ValueError, "Backend or development component"):
                self.build.check_client_member(bad_name, b"payload")

        for script_name, snippet in (
            ("scripts/clean.nut", b"local x = this.plan_b_decide();"),
            ("ui/mods/hud.js", b"window.bgpShowPlanBHud(data);"),
        ):
            with self.assertRaisesRegex(ValueError, "Remote combat reference"):
                self.build.check_client_member(script_name, snippet)

        nested_bad = self.root / "nested_bad.zip"
        make_bundle(nested_bad, {"weights/enemy_bc_v6.1.bin": b"\x00\x01\x02"})
        with self.assertRaisesRegex(ValueError, "Backend or development component"):
            self.build.check_client_member("data/zz_local_rules.zip", nested_bad.read_bytes())

        nested_ok = self.root / "nested_ok.zip"
        make_bundle(nested_ok, {"scripts/ok.nut": "// local plan a only\n"})
        self.build.check_client_member("data/zz_local_rules.zip", nested_ok.read_bytes())
        self.build.check_client_member("bb-launcher-gog.exe", b"MZ-ok")
        self.build.check_client_member("必读说明.txt", self.readme_bytes)

    def test_check_client_release_rejects_readme_planb_tampering_and_accepts_valid_bundle(self):
        valid_zip = self._build_synthetic_release_zip(self.root / "valid.zip")
        self.build.check_client_release(valid_zip, tree=self.tree, expected_local_shas=self.local_shas)

        old_readme_zip = self._build_synthetic_release_zip(self.root / "old_readme.zip", rename_readme=True)
        with self.assertRaisesRegex(ValueError, "Release inventory mismatch"):
            self.build.check_client_release(old_readme_zip, tree=self.tree)

        extra_bin_zip = self._build_synthetic_release_zip(
            self.root / "extra_bin.zip", extra={"plan_b_ai/enemy_bc_v6.1.bin": b"weights"}
        )
        with self.assertRaisesRegex(ValueError, "Release inventory mismatch"):
            self.build.check_client_release(extra_bin_zip, tree=self.tree)

        bad_local = self.root / "bad_rules.zip"
        make_bundle(bad_local, {"weights/enemy_bc_v6.1.bin": b"weights"})
        dirty_inner_zip = self._build_synthetic_release_zip(
            self.root / "dirty_inner.zip", overrides={"data/zz_local_rules.zip": bad_local.read_bytes()}
        )
        with self.assertRaisesRegex(ValueError, "Backend or development component"):
            self.build.check_client_release(dirty_inner_zip, tree=self.tree)

        tampered_msu = self.root / "tampered_msu.zip"
        make_bundle(tampered_msu, {"scripts/tampered.nut": "// tampered\n"})
        tampered_dep_zip = self._build_synthetic_release_zip(
            self.root / "tampered_dep.zip",
            overrides={"data/mod_msu_改版总前置.zip": tampered_msu.read_bytes()},
        )
        with self.assertRaisesRegex(ValueError, "Locked dependency checksum mismatch"):
            self.build.check_client_release(tampered_dep_zip, tree=self.tree)

        with self.assertRaisesRegex(ValueError, "Local archive SHA-256 mismatch"):
            wrong_shas = dict(self.local_shas, **{"zz_local_rules.zip": "0" * 64})
            self.build.check_client_release(valid_zip, tree=self.tree, expected_local_shas=wrong_shas)

    def test_package_client_release_dry_run_full_cli_and_fail_closed(self):
        dry = self.build.package_client_release(
            dist_dir=self.dist,
            out_dir=self.out_dir,
            verify_data_dir=self.live_data,
            dry_run=True,
            tree=self.tree,
            game_root=self.game_root,
        )
        self.assertTrue(dry["dry_run"])
        self.assertEqual(len(dry["files"]), 22)
        self.assertEqual(dry["local_sha256"], self.local_shas)
        self.assertFalse(self.out_dir.exists())

        with patch.object(self.build, "ROOT", self.tree), \
                patch.object(sys, "argv", [
                    "build.py", "package-client",
                    "--dist", str(self.dist),
                    "--out-dir", str(self.out_dir),
                    "--verify-data-dir", str(self.live_data),
                ]):
            self.build.main()

        archive_path = self.out_dir / "V6.1_重铸扩展_亡灵主宰_需启动器.zip"
        readme_out = self.out_dir / "必读说明.txt"
        self.assertTrue(archive_path.is_file())
        self.assertTrue(readme_out.is_file())
        self.assertEqual(readme_out.read_bytes(), self.readme_bytes)
        self.build.check_client_release(archive_path, tree=self.tree, expected_local_shas=self.local_shas)

        with ZipFile(archive_path) as zf:
            infos = {info.filename: info for info in zf.infolist()}
            self.assertEqual(set(infos), set(self.release_files))
            self.assertEqual(zf.read("必读说明.txt"), self.readme_bytes)
            self.assertEqual(infos["必读说明.txt"].compress_type, ZIP_DEFLATED)
            self.assertEqual(infos["bb-launcher-gog.exe"].compress_type, ZIP_DEFLATED)
            for name, expected_sha in self.local_shas.items():
                arcname = f"data/{name}"
                self.assertEqual(infos[arcname].compress_type, ZIP_STORED)
                self.assertEqual(self.build.sha(zf.read(arcname)), expected_sha)

        # When both 必读说明.txt and legacy Readme.txt exist, prefer 必读说明.txt.
        preferred_bytes = "Preferred V6.1 readme content\n".encode("utf-8")
        (self.tree / "必读说明.txt").write_bytes(preferred_bytes)
        out_preferred = self.game_root / "out_preferred"
        self.build.package_client_release(
            dist_dir=self.dist, out_dir=out_preferred, tree=self.tree, game_root=self.game_root
        )
        self.assertEqual((out_preferred / "必读说明.txt").read_bytes(), preferred_bytes)
        with ZipFile(out_preferred / "V6.1_重铸扩展_亡灵主宰_需启动器.zip") as zf:
            self.assertEqual(zf.read("必读说明.txt"), preferred_bytes)

        # Removing legacy Readme.txt continues to read 必读说明.txt cleanly.
        (self.tree / "Readme.txt").unlink()
        out_fallback = self.game_root / "out_fallback"
        self.build.package_client_release(
            dist_dir=self.dist, out_dir=out_fallback, tree=self.tree, game_root=self.game_root
        )
        self.assertEqual((out_fallback / "必读说明.txt").read_bytes(), preferred_bytes)

        # Live data parity mismatch fails closed without touching a fresh out_dir.
        (self.live_data / "zz_local_rules.zip").write_bytes(b"stale")
        fail_out = self.game_root / "out_fail"
        with self.assertRaisesRegex(ValueError, "Live data package SHA-256 differs"):
            self.build.package_client_release(
                dist_dir=self.dist, out_dir=fail_out, verify_data_dir=self.live_data,
                tree=self.tree, game_root=self.game_root,
            )
        self.assertFalse(fail_out.exists())

        # Missing or corrupted deployment.json fails closed without writing outputs.
        (self.dist / "deployment.json").unlink()
        with self.assertRaisesRegex(ValueError, "Missing modular build report"):
            self.build.package_client_release(
                dist_dir=self.dist, out_dir=fail_out, tree=self.tree, game_root=self.game_root
            )
        self.assertFalse(fail_out.exists())

        (self.dist / "deployment.json").write_text("{not-json", encoding="utf-8")
        with self.assertRaisesRegex(ValueError, "Invalid modular build report"):
            self.build.package_client_release(
                dist_dir=self.dist, out_dir=fail_out, tree=self.tree, game_root=self.game_root
            )
        self.assertFalse(fail_out.exists())

        # Non-modular deployment.json and stale generated checksums are rejected.
        (self.dist / "deployment.json").write_text(json.dumps({"profile": "repack", "generated": {}}), encoding="utf-8")
        with self.assertRaisesRegex(ValueError, "modular dist build"):
            self.build.package_client_release(
                dist_dir=self.dist, out_dir=fail_out, tree=self.tree, game_root=self.game_root
            )
        self.assertFalse(fail_out.exists())

        (self.dist / "deployment.json").write_text(json.dumps({
            "profile": "modular",
            "omitted_modules": [],
            "generated": dict(self.local_shas, **{"zz_local_rules.zip": "0" * 64}),
        }), encoding="utf-8")
        with self.assertRaisesRegex(ValueError, "differs from deployment.json"):
            self.build.package_client_release(
                dist_dir=self.dist, out_dir=fail_out, tree=self.tree, game_root=self.game_root
            )
        self.assertFalse(fail_out.exists())

        # Invalid CLI flag mixes fail cleanly via argparse.
        for bad_argv in (
            ["build.py", "package-client", "--full"],
            ["build.py", "audit", "--dry-run"],
        ):
            with patch.object(sys, "argv", bad_argv), patch.object(sys, "stderr"):
                with self.assertRaises(SystemExit) as cm:
                    self.build.main()
                self.assertEqual(cm.exception.code, 2)

        # Contaminated local ZIP fails closed before writing anything.
        bad_sha = make_bundle(self.dist / "zz_local_rules.zip", {"weights/enemy_bc_v6.1.bin": b"bad"})
        (self.dist / "deployment.json").write_text(json.dumps({
            "profile": "modular",
            "omitted_modules": [],
            "generated": dict(self.local_shas, **{"zz_local_rules.zip": bad_sha}),
        }), encoding="utf-8")
        with self.assertRaisesRegex(ValueError, "Backend or development component"):
            self.build.package_client_release(
                dist_dir=self.dist, out_dir=fail_out, tree=self.tree, game_root=self.game_root
            )
        self.assertFalse(fail_out.exists())


if __name__ == "__main__":
    unittest.main()
