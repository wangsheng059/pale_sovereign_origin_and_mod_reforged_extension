"""Select live tests from the actual ZIP member differences, even across branches."""
from collections import Counter
import care_scope
from functools import cache
import hashlib
import json
import os
from pathlib import Path
import re
from tempfile import TemporaryDirectory
from concurrent.futures import ThreadPoolExecutor
import shutil
import subprocess
from zipfile import BadZipFile, ZipFile


def package_changes(active: Path, candidate: Path) -> tuple[set[str], bool]:
    """Return changed members. Deletions or changed load order require broad testing."""
    try:
        with ZipFile(active) as old, ZipFile(candidate) as new:
            before = old.namelist()
            after = new.namelist()
            if len(set(after)) != len(after):
                raise ValueError(f"Duplicate ZIP member: {candidate.name}")
            old_names, new_names = set(before), set(after)
            changed = old_names ^ new_names
            for entry in new.infolist():
                if entry.filename in changed:
                    continue
                prev = old.getinfo(entry.filename)
                # A metadata mismatch is sufficient. With matching metadata,
                # compare decompressed contents instead of trusting CRC alone.
                if (prev.file_size, prev.CRC) != (entry.file_size, entry.CRC) or old.read(prev) != new.read(entry):
                    changed.add(entry.filename)
            return changed, before != after
    except (BadZipFile, KeyError, OSError) as error:
        raise ValueError(f"Cannot compare {candidate.name}: {error}") from error


def bundle_deltas(data, current, desired, bundles):
    """Inspect changed local bundles once, including a partially enabled deployment."""
    delta = {}
    for name in sorted(set(bundles) & (current.keys() | desired.keys())):
        if name in current and name in desired:
            if current[name] != desired[name][1]:
                delta[name] = package_changes(data / name, desired[name][0])
            continue
        path = desired[name][0] if name in desired else data / name
        with ZipFile(path) as archive:
            delta[name] = set(archive.namelist()), True
    return delta


def check_changed_scripts(delta, desired, compile_nut, *, cache_path=None, sq_exe=None, refresh=False):
    """Compile, never execute, the scripts as packed, including patched third-party code."""
    scripts = []
    for name, (paths, _) in delta.items():
        if name not in desired:
            continue
        with ZipFile(desired[name][0]) as archive:
            for member in sorted(paths & set(archive.namelist())):
                suffix = Path(member).suffix.lower()
                if suffix in {".nut", ".js"}:
                    scripts.append((name, member, suffix, archive.read(member)))
    if not scripts:
        return 0
    node = shutil.which("node") if any(row[2] == ".js" for row in scripts) else None

    # Only reuse positive syntax results for identical compiler, checker, suffix and payload.
    pending = scripts
    keys = set()
    if cache_path is not None:
        def tool_id(path):
            if not path or not Path(path).is_file():
                return None
            with Path(path).open("rb") as stream:
                return hashlib.file_digest(stream, "sha256").hexdigest()

        cache_path = Path(cache_path)
        tools = {".nut": tool_id(sq_exe), ".js": tool_id(node)}
        stamp = (tool_id(__file__), tool_id(compile_nut.__code__.co_filename),
                 os.getenv("NODE_OPTIONS", ""), os.getenv("NODE_PATH", ""))
        passed = set()
        if not refresh:
            try:
                old = json.loads(cache_path.read_text(encoding="utf8"))
                if isinstance(old, list) and all(isinstance(x, str) for x in old):
                    passed.update(old)
            except (OSError, ValueError):
                pass
        pending = []
        for row in scripts:
            suffix, payload = row[2:]
            if not tools[suffix]:
                pending.append(row)
                continue
            key = hashlib.sha256(repr((stamp, suffix, tools[suffix])).encode() + payload).hexdigest()
            keys.add(key)
            if key not in passed:
                pending.append(row)
        print(f"Syntax preflight: {len(scripts)-len(pending)} reused, {len(pending)} to compile")
        if not pending:
            return len(scripts)
    with TemporaryDirectory(prefix="bb_check_") as work:
        def check(pair):
            index, (name, member, suffix, payload) = pair
            # Archive paths are labels. Never extract them directly to disk.
            filename = Path(work) / f"unit_{index}{suffix}"
            filename.write_bytes(payload)
            if suffix == ".nut":
                ok, message = compile_nut(filename)
            elif node:
                result = subprocess.run([node, "--check", str(filename)], timeout=30, capture_output=True,
                                        text=True, encoding="utf-8", errors="replace")
                ok, message = result.returncode == 0, result.stderr.strip() or result.stdout.strip()
            else:
                ok, message = False, "node executable not found"
            return "" if ok else f"{name} / {member}: {message}"

        with ThreadPoolExecutor(max_workers=min(4, len(pending))) as pool:
            errors = [msg for msg in pool.map(check, enumerate(pending)) if msg]
    if errors:
        raise ValueError(f"Syntax preflight failed for {len(errors)} script(s):\n" + "\n".join(errors[:10]))
    if keys:
        cache_path.parent.mkdir(parents=True, exist_ok=True)
        tmp = cache_path.with_suffix(".tmp")
        tmp.write_text(json.dumps(sorted(keys)), encoding="utf8")
        tmp.replace(cache_path)
    return len(scripts)


@cache
def managed_campaign_members() -> dict[str, str]:
    """Map pre-existing game paths to the module which now owns them."""
    path = Path(__file__).with_name("manifest.json")
    manifest = json.loads(path.read_text(encoding="utf-8"))
    return {name.lower(): row["directory"] for row in manifest["modules"]
            if row["directory"].startswith(("campaign/davkul/", "campaign/black_pyramid/"))
            for name in row["members"]}


UNIT_SCRIPT = re.compile(
    r"scripts/(?:entity/tactical/(?:(?:enemies|humans|cultist|mounted|bgp_undead|bgp_pet)/[\w/]+|direwolf_pet)"
    r"|companions/types/companions_(?:bgp_)?pale_\w+)\.(?:c?nut)$"
)
NON_UNITS = {
    "enemies/rf_draugr", "enemies/rf_zombie_orc", "enemies/rr_skeleton_base", "enemies/rr_charred_skeleton",
    "enemies/lindwurm_tail", "enemies/legend_stollwurm_tail", "humans/councilman", "humans/vizier", "humans/noble",
}


def changed_units(delta, desired):
    """Keep spawnable candidate scripts, excluding deleted members and base classes."""
    units = set()
    for archive, (paths, _) in delta.items():
        if archive not in desired:
            continue
        candidates = {p for p in paths if UNIT_SCRIPT.fullmatch(p)}
        if not candidates:
            continue
        with ZipFile(desired[archive][0]) as z:
            for path in candidates.intersection(z.namelist()):
                unit = path.rsplit(".", 1)[0]
                if unit.removeprefix("scripts/entity/tactical/") not in NON_UNITS:
                    units.add(unit)
    return sorted(units)


LEDGER_FILES = {
    "faction_" + item for item in (
        "hub_core", "campaign_records", "economy", "facilities", "logistics", "orders", "war", "crisis",
        "undead_crisis", "regions", "border", "retinue", "job_targets", "objectives", "bids", "barbarian_orc",
    )
} | {"frontier_" + item for item in ("accounts", "forces", "invasion", "trade", "orcs", "diplomacy")}


def specialist_groups(path):
    """Only state-changing systems opt into long-running checks."""
    p = path.replace("\\", "/").lower()
    if not p.endswith((".nut", ".cnut")):
        return set()
    stem = p.rsplit(".", 1)[0]
    if stem.removeprefix("pale_sovereign/") in LEDGER_FILES and stem.startswith("pale_sovereign/"):
        return {"g20e"}
    if stem.rsplit("/", 1)[-1].startswith(("planb_", "frontline_planb_")):
        return set()
    if (stem in {"pale_sovereign/autopilot", "pale_sovereign/flight", "pale_sovereign/mounts",
                 "mod_bg_unique_perks/autopilot", "pale_sovereign/flight_charge", "pale_sovereign/flight_hooks"}
            or stem.startswith(("pale_sovereign/mounts_ai", "pale_sovereign/flight_ai", "pale_sovereign/mounts_charge",
                                "pale_sovereign/mounts_formation_charge", "pale_sovereign/mounts_hooks",
                                "pale_sovereign/mounts_pets", "pale_sovereign/mounts_coffins",
                                "pale_sovereign/mounts_trait_combat", "mod_bg_unique_perks/autopilot/",
                                "autopilot/", "scripts/ai/autopilot_", "scripts/ai/tactical/",
                                "mod_ac_ph_compat/flight_pet", "mod_ac_ph_compat/pet_skills",
                                "scripts/companions/types/", "scripts/entity/tactical/bgp_pet/"))):
        return {"g17"}
    return set()


def impact(path: str) -> tuple[str, set[str]] | None:
    """Only narrow a run for well-understood, isolated changes."""
    p = path.replace("\\", "/").lower()
    owner = managed_campaign_members().get(p, "")
    if owner.startswith("campaign/davkul/") or p.startswith("davkul_local/"):
        if p.startswith("scripts/entity/tactical/"):
            return "unit scripts", {"g9", "g18"}
        if owner.endswith(("/world", "/contracts", "/events")) or p in {
            "davkul_local/aftermath.nut", "davkul_local/barbarian.nut", "davkul_local/faction.nut",
            "davkul_local/music.nut", "davkul_local/legendary.nut",
        }:
            return "Davkul world", {"g7", "g15", "g18"}
        return "Davkul shared", {"g18"}
    if owner.startswith("campaign/black_pyramid/") or p.startswith("black_pyramid_local/"):
        if p.startswith("scripts/entity/tactical/") or p == "black_pyramid_local/deaths.nut":
            return "unit scripts", {"g3", "g10", "g9"}
        if owner.endswith("/beasts") or p in {"black_pyramid_local/beasts.nut", "black_pyramid_local/champions.nut"}:
            return "Black Pyramid champions", {"g3", "g4", "g5", "g10", "g14"}
        if p.startswith("ui/mods/"):
            return "Black Pyramid interface", {"g2", "g7", "g15"}
        return "Black Pyramid shared", {"g3", "g10"}
    if p in {"pale_sovereign/events.nut", "pale_sovereign/ledger_ui.nut"}:
        return "camp events", {"g2", "g7", "g15", "g18"}
    if p.startswith(("pale_sovereign/elemental/", "pale_sovereign/bbfusion/", "mod_maxi_tooltips/",
                     "scripts/!mods_preload/bbfusion_", "scripts/!mods_preload/mod_elemental_")):
        return "resistance and gear", {"g3", "g11", "g14", "g15", "g21"}
    if p.startswith(("pale_sovereign/frontier_", "pale_sovereign/faction_", "pale_sovereign/north_expansion/",
                     "scripts/!mods_preload/mod_north_expansion", "pale_sovereign/mount_modules/mammoth",
                     "mod_hsc/frontier_", "scripts/events/events/hsc_front_")):
        return "frontier", {"g12", "g15", "g19", "g20", "g21"}
    if p.startswith(("gfx/fh_", "brushes/fh_", "gfx/skills/fh_", "gfx/ui/perks/fh_")) and p.endswith((".png", ".jpg", ".brush")):
        return "frontier art", {"g7"}
    if p.startswith("ui/mods/fh_"):
        return "frontier UI", {"g7", "g15", "g19", "g20", "g21"}
    if p.startswith("scripts/entity/tactical/") and p.endswith((".nut", ".cnut")):
        return "unit scripts", {"g9"}
    if p.startswith(("pale_sovereign/mounts_ai", "pale_sovereign/flight_ai", "mod_bg_unique_perks/autopilot/",
                     "autopilot/", "scripts/ai/autopilot_", "scripts/ai/tactical/")):
        return "AI", {"g1a", "g1b", "g3", "g4", "g6", "g11", "g12"}
    if p.startswith(("pale_sovereign/classes/pale_flight_event.", "scripts/events/events/pale_evt_", "gfx/ui/events/evt_flight_")):
        return "events", {"g2", "g4", "g15"}
    if p in {"pale_sovereign/flight_visuals.nut", "pale_sovereign/flight_skill_fx.nut"}:
        return "flight effects", {"g7", "g11", "g15"}
    if p.startswith(("pale_sovereign/mounts_visuals", "pale_sovereign/mounts_ui", "pale_sovereign/flight_ui",
                     "ui/mods/pale_mount", "ui/mods/pale_flight")):
        return "mount UI", {"g1a", "g1b", "g2", "g4", "g7", "g11", "g15"}
    if p.startswith(("gfx/ui/", "gfx/skills/")) and p.endswith((".png", ".jpg")):
        return "interface art", {"g7"}
    if p.startswith("ui/mods/") and p.endswith((".png", ".jpg", ".css")):
        return "interface style", {"g7", "g15"}
    if p.startswith(("brushes/pale_", "gfx/pale_", "sounds/pale_", "sounds/pale/", "sounds/combat/")) and p.endswith((".brush", ".png", ".jpg", ".wav", ".ogg")):
        return "tactical art/audio", {"g7"}
    if p in {"pale_sovereign/company.nut", "pale_sovereign/hooks.nut", "pale_sovereign/castle_services.nut",
             "scripts/states/world/asset_manager.nut", "scripts/scenarios/world/pale_sovereign_scenario.nut"}:
        return "campaign", set()
    if p.startswith(("pale_sovereign/mount_modules/living_mount_care", "pale_sovereign/mount_modules/living_mount_food",
                     "pale_sovereign/mount_modules/undead_mount_corpse")):
        return "upkeep", {"g1a", "g2", "g4", "g7"}
    if p.startswith(("mod_ac_ph_compat/flight_pet", "scripts/companions/types/companions_pale_",
                     "scripts/companions/types/companions_bgp_pale_")):
        return "flight pets", {"g3", "g4", "g9", "g11", "g12", "g14", "g15"}
    if p.startswith(("pale_sovereign/mounts_pets", "pale_sovereign/mounts_coffins")):
        return "pets", {"g1a", "g2", "g3", "g4", "g6", "g7", "g11", "g12", "g15"}
    if p == "pale_sovereign/difficulty_scaling.nut":
        return "scaling", {"g5", "g10", "g14"}
    return None


def auto_groups(data: Path, current: dict, desired: dict, bundles: set[str], release: list[str],
                *, full: bool = False, delta=None) -> tuple[list[str], str]:
    """Combine known scopes. Unclassified changes must not cancel a specialist check."""
    layout = current.keys() != desired.keys()
    changed = {name for name, (_, checksum) in desired.items() if current.get(name) != checksum}
    if not changed and not layout:
        return release.copy(), "no package changes"
    selected: set[str] = set()
    counts = Counter()
    if layout:
        counts["package list changed"] += 1
    if changed - bundles:
        counts["dependency changed"] += 1
    broad = bool(counts) or full
    if delta is None:
        delta = bundle_deltas(data, current, desired, bundles)
    for paths, structure_changed in delta.values():
        non_media_struct = any(not path.lower().endswith((".png", ".jpg", ".jpeg", ".wav", ".ogg")) for path in paths)
        if structure_changed and non_media_struct:
            broad = True
            counts["member list or order"] += 1
        elif structure_changed:
            counts["media member list"] += 1
        for path in sorted(paths):
            selected.update(specialist_groups(path))
            rule = impact(path)
            if rule is None:
                broad = True
                counts["shared or unknown"] += 1
            else:
                label, groups = rule
                if label in {"unit scripts", "campaign", "Davkul shared", "Black Pyramid shared", "frontier", "resistance and gear"}:
                    broad = True
                counts[label] += 1
                selected.update(groups)
    if care_scope.selection(data, desired, delta):
        selected.add("g16")
        counts["new companions or care logic"] += 1
    if changed_units(delta, desired):
        selected.add("g9")
    else:
        selected.discard("g9")
    if broad or not selected:
        selected.update(release)
    groups = [gid for gid in release if gid in selected] + sorted(selected - set(release))
    reason = ", ".join(f"{name}={n}" for name, n in counts.items()) or "ZIP metadata only"
    return groups, ("full rebuild, " if full else "") + reason
