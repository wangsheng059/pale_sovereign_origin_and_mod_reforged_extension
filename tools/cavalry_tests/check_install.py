"""Verify the installed modular game and, on request, launch it without a test package."""
from pathlib import Path
import argparse
from collections import Counter
from zipfile import ZipFile
import re
import sys
import time

sys.path.insert(0, str(Path(__file__).resolve().parents[2]))
import deploy

runner = deploy.run_suite
MENU = "Screen 'MainMenuScreen' successfully registered."
UI_READY = "[BBSEED] UI_READY|"
REQUIRED_MODS = {
    "mod_reforged", "mod_dynamic_spawns", "mod_local_interface", "mod_local_rules", "mod_pale_sovereign",
    "mod_ac_ph_compat", "mod_autopilot_new", "bbfusion_framework", "mod_legacy", "mod_conquest",
}


# Apply the integration checks to installations which contain these modules,
# including a previous, unpartitioned build that has no local bridge.
def expected_registrations(campaign: Path) -> set[str]:
    expected = REQUIRED_MODS.copy()
    if campaign.with_name("亡灵主宰音乐包.zip").is_file() or campaign.with_name("zz_local_soundtrack.zip").is_file():
        expected.add("mod_pale_soundtrack")
    with ZipFile(campaign) as package:
        names = set(package.namelist())
    if "scripts/!mods_preload/black_pyramid_beasts.nut" in names:
        expected.update({
            "black_pyramid_ai_behaviors", "black_pyramid_beasts", "black_pyramid_card_tooltip",
            "mod_black_pyramid", "mod_bp_augmenteds_rf", "mod_bp_boss_helmets", "mod_bp_funds",
            "BP_jewelry", "mod_bp_perk_pruner", "mod_bp_shoplist_fix", "mod_bp_smith",
            "mod_elemental_reforged", "mod_reforged_rogues", "mod_undead_curse",
        })
    if "black_pyramid_local/compat.nut" in names:
        expected.add("mod_local_black_pyramid")
    if "scripts/!mods_preload/mod_cultists.nut" in names:
        expected.update({"mod_davkul_rising", "mod_davkul_origin_pace"})
    return expected


def check_packages(data, snapshot, manifest, deep=False):
    """Compare the active ZIPs with both deployment ledgers and the unchanged dependencies."""
    installed = deploy.live_packages(data, snapshot)
    source = deploy.read_json(snapshot / "active_source.json")
    if not source.get("origin") or installed != source.get("packages"):
        raise ValueError("Installed packages and source ledger disagree")
    fixed = {s["name"]: s["sha256"] for s in manifest["sources"] if s["output"] not in manifest["outputs"] and not s.get("legacy_only")}
    expected = set(fixed) | set(manifest["outputs"])
    if expected != set(installed) or any(k.lower().startswith(("z_tmp_", "zz_tmp_")) for k in installed):
        raise ValueError(f"Unexpected package set: {sorted(expected ^ set(installed))}")
    changed = [k for k, digest in fixed.items() if installed[k] != digest]
    if changed:
        raise ValueError(f"Dependencies differ from the manifest: {changed}")
    if deep:
        for name in sorted(installed):
            deploy.verify_archive(data / name)
    print(f"Installed {source['origin']}: {len(installed)} ZIPs, {len(fixed)} unchanged dependencies, "
          f"both ledgers verified" + (", all archive CRCs verified" if deep else ""))
    return installed


def menu_errors(raw, required=REQUIRED_MODS):
    """Warnings can be the only symptom of a broken unit, block or party registration."""
    errors = []
    modules = Counter()
    for row in raw.split('<div class="row ')[1:]:
        plain = re.sub("<[^>]+>", " ", row)
        if (plain.startswith(('error"', 'critical"')) or runner.is_runtime_error(plain)
                or "fatal mod error" in plain.lower()):
            errors.append(" ".join(plain.split())[:320])
        if "Modern Hooks registered" in plain:
            match = re.search(r"\(([\w.-]+)\)\s+version\b", plain)
            if match:
                modules[match[1]] += 1
    for name in sorted(required):
        if modules[name] != 1:
            errors.append(f"Expected one registration of {name}, found {modules[name]}")
    for marker in MENU, UI_READY:
        if marker not in raw:
            errors.append(f"Missing main menu marker: {marker}")
    if "[CAV_TEST]" in raw or "[CAV_PAIR]" in raw:
        errors.append("Unexpected test instrumentation in a clean launch")
    return errors


def launch_menu(timeout=75):
    if runner.get_game_pids():
        raise ValueError("Exit Battle Brothers and its launcher before requesting a launch")
    before = runner.snapshot_protected_files()
    settings = runner.read_settings_files()
    log = runner.LOG_PATH
    old = log.read_bytes() if log.exists() else None
    job = runner.TestGameJob()
    start = time.monotonic()
    stable_at = None
    ready = False
    try:
        if old is not None:
            log.unlink()
        job.start([str(runner.LAUNCHER_EXE), "-kaesetoast", "-nosound"], runner.ROOT)
        while time.monotonic() - start < timeout:
            time.sleep(0.4)
            pids = job.pids()
            if not pids:
                break
            if not runner.has_sfml_window(pids):
                stable_at = None
                continue
            if stable_at is None:
                runner.lower_sfml_window(pids)
                raw = log.read_text(encoding="utf-8", errors="replace") if log.exists() else ""
                if MENU in raw and UI_READY in raw:
                    stable_at = time.monotonic()
            elif time.monotonic() - stable_at >= 5:
                ready = True
                break
    finally:
        raw = runner.finish_game(job, None, old)
        restored = runner.restore_settings_files(settings)
        drift = runner.verify_protected_files(before)
        if drift:
            raise ValueError(f"Unexpected changes to player files: {drift}")
    required = expected_registrations(deploy.ROOT.parent / "data/zz_local_campaign.zip")
    errors = menu_errors(raw, required)
    if not ready:
        errors.append("The game window did not remain live for five seconds at the menu")
    if errors:
        raise ValueError(f"Clean startup failed ({len(errors)}): " + " | ".join(errors[:6]))
    print(f"Clean main menu in {time.monotonic() - start:.1f}s including stability check, "
          f"{len(required)} required registrations, no startup errors, "
          f"protected files unchanged={len(before)}, settings restored={len(restored)}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--deep", action="store_true", help="Also decompress every ZIP and check its entries")
    parser.add_argument("--launch", action="store_true", help="Start the installed GOG game up to the main menu")
    args = parser.parse_args()
    manifest = deploy.read_json(deploy.MANIFEST)
    data = deploy.ROOT.parent / "data"
    snapshot = deploy.ROOT.parent / manifest["snapshot"]
    stats = deploy.stat_zip_dir(data)
    check_packages(data, snapshot, manifest, args.deep)
    if args.launch:
        launch_menu()
    if stats != deploy.stat_zip_dir(data):
        raise ValueError("The installed ZIPs changed during verification")


if __name__ == "__main__":
    try:
        main()
    except (OSError, RuntimeError, ValueError) as exc:
        sys.exit(f"ERROR: {exc}")
