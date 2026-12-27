"""Select live tests from the actual ZIP member differences, even across branches."""
from collections import Counter
from pathlib import Path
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


def impact(path: str) -> tuple[str, set[str]] | None:
    """Only narrow a run for well-understood, isolated changes."""
    p = path.replace("\\", "/").lower()
    if p.startswith("scripts/entity/tactical/") and p.endswith((".nut", ".cnut")):
        return "unit scripts", {"g9"}
    if p.startswith(("pale_sovereign/mounts_ai", "pale_sovereign/flight_ai", "mod_bg_unique_perks/autopilot/",
                     "autopilot/", "scripts/ai/tactical/")):
        if "planb" in p or "plan_b" in p:
            return "Plan B", {"g1a", "g1b", "g3", "g4", "g6", "g11", "g12", "g13"}
        return "AI", {"g1a", "g1b", "g3", "g4", "g6", "g11", "g12"}
    if p.startswith(("pale_sovereign/classes/pale_flight_event.", "scripts/events/events/pale_evt_", "gfx/ui/events/evt_flight_")):
        return "events", {"g2", "g4", "g15"}
    if p in {"pale_sovereign/flight_visuals.nut", "pale_sovereign/flight_skill_fx.nut"}:
        return "flight effects", {"g7", "g11", "g15"}
    if p.startswith(("pale_sovereign/mounts_visuals", "pale_sovereign/mounts_ui", "pale_sovereign/flight_ui",
                     "ui/mods/pale_mount", "ui/mods/pale_flight")):
        return "mount UI", {"g1a", "g1b", "g2", "g4", "g7", "g11", "g15"}
    if p.startswith(("gfx/ui/", "gfx/skills/", "ui/mods/")) and p.endswith((".png", ".jpg", ".css")):
        return "interface art", {"g7", "g11", "g15"}
    if p.startswith(("brushes/pale_flight", "gfx/pale_flight", "sounds/pale_flight", "sounds/pale/flight/")):
        return "flight art", {"g7", "g11", "g14", "g15"}
    if p in {"pale_sovereign/company.nut", "pale_sovereign/hooks.nut", "pale_sovereign/castle_services.nut",
             "scripts/states/world/asset_manager.nut", "scripts/scenarios/world/pale_sovereign_scenario.nut"}:
        return "campaign", {"g16"}
    if p.startswith(("pale_sovereign/mount_modules/living_mount_care", "pale_sovereign/mount_modules/living_mount_food",
                     "pale_sovereign/mount_modules/undead_mount_corpse")):
        return "upkeep", {"g1a", "g2", "g4", "g7", "g16"}
    if p.startswith(("mod_ac_ph_compat/flight_pet", "scripts/companions/types/companions_pale_",
                     "scripts/companions/types/companions_bgp_pale_")):
        return "flight pets", {"g3", "g4", "g11", "g12", "g14", "g15", "g16"}
    if p.startswith(("pale_sovereign/mounts_pets", "pale_sovereign/mounts_coffins")):
        return "pets", {"g1a", "g2", "g3", "g4", "g6", "g7", "g11", "g12", "g15", "g16"}
    if p == "pale_sovereign/difficulty_scaling.nut":
        return "scaling", {"g5", "g10", "g14"}
    return None


def auto_groups(data: Path, current: dict, desired: dict, bundles: set[str], release: list[str],
                *, full: bool = False) -> tuple[list[str], str]:
    """Combine known scopes. Any unclassified member restores the full release gate."""
    if set(current) != set(desired):
        return release.copy(), "package list changed"
    changed = {name for name in desired if current[name] != desired[name][1]}
    if not changed:
        return release.copy(), "no package changes"
    if changed - bundles:
        return release.copy(), "dependency changed"
    selected: set[str] = set()
    counts = Counter()
    broad = full
    for name in sorted(changed):
        paths, structure_changed = package_changes(data / name, desired[name][0])
        if structure_changed:
            broad = True
            counts["member list or order"] += 1
        for path in sorted(paths):
            rule = impact(path)
            if rule is None:
                broad = True
                counts["shared or unknown"] += 1
            else:
                label, groups = rule
                if label in {"unit scripts", "campaign"}:
                    broad = True
                counts[label] += 1
                selected.update(groups)
    if broad or not selected:
        selected.update(release)
    groups = [gid for gid in release if gid in selected] + sorted(selected - set(release))
    reason = ", ".join(f"{name}={n}" for name, n in counts.items()) or "ZIP metadata only"
    return groups, ("full rebuild, " if full else "") + reason
