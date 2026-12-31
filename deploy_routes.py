"""Select real checks from changed ZIP members. Unrecognised logic fails over to the release suite."""
from collections import Counter
from contextlib import ExitStack
from dataclasses import dataclass
from difflib import SequenceMatcher
import re
from zipfile import ZipFile


# Test IDs beginning with fr live in tools/faction_tests, not the main g* registry.
# Long simulations belong only to the systems whose invariants they exercise.
PALE = {
    "guardian_tactics champion_ai": "g6local fr204",
    "formation_ai": "g6local g17q fr188 fr204",
    "mounts_ai_casters": "g6local g12local fr198",
    "frontier_tactics": "g6local fr187 fr189 fr198",
    "fire_ai": "g12local fr188",
    "flight_ai_choices": "g12local fr187 fr198 g17q",
    "flight_ai": "g11 g12 g17",
    "flight flight_hooks flight_charge": "release g17 fr201",
    "mounts mounts_hooks": "release g17",
    "mounts_charge mounts_formation_charge": "g1a g1b g6 g11 g12 g17",
    "mounts_raise": "g3 g4 g11 fr184",
    "mounts_coffins mounts_pets": "g2 g3 g4 fr96 fr184 fr199",
    "mounts_visuals": "g7 g11 fr166",
    "mounts_ui flight_ui": "g7 g11 fr109",
    "flight_visuals flight_skill_fx": "g7 g11 g15",
    "mounts_enemies": "g5 g6 fr187",
    "mounts_content mounts_traits": "g2 g4 g14 fr105 fr108",
    "mounts_trait_combat": "g1a g11 g21units g17q fr106",
    "pet_inspector ui_inspectors": "g7 fr200",
    "lich": "g3 g4 g6local fr96 fr192 fr204",
    "chain_ops soulbound": "g2 g3 fr211",
    "souls": "g2 g3 g4 fr98 fr199 fr211",
    "scourge_refine undead_recruits": "g2 g3 fr211",
    "stronghold castle_forge castle_armor": "g2 g7 g21gear fr211",
    "conquest conquest_governor": "g2 g20 fr83 fr89 fr209 fr210",
    "battle_loading loading": "g7 fr38 fr39",
    "difficulty_scaling": "g5 g10 g14",
    "battle_rewards": "g2 g20 fr26 fr27",
    "tier_combat tier_ranged_combat": "g3 g21local fr200",
    "events ledger_ui": "g2 g7 g15 g18",
    "ledger_pages acquisition_camp": "g7 fr167",
    "guard_lore": "g7 fr211",
    "davkul_hub_link crusader_davkul_buff": "g18 fr61 fr64",
    "castle_siege": "g2 g20 fr83 fr89",
    "captives": "g3 g20 fr97 fr111",
    "reserve_ops embalm_craft": "g2 g3 g4",
    "faction_ui": "g7 fr66 fr180",
    "faction_ui_map": "g7 fr180sites",
    "faction_ui_jobs": "g7 fr180jobs",
    "faction_ui_services": "g7 fr180court",
    "faction_intel": "g7 g20 fr180sites",
    "faction_court": "g20 fr33 fr205",
    "faction_court_services": "g20 fr35 fr72 fr180court",
    "faction_sabotage": "g20 fr54 fr205",
    "faction_insiders": "g20 g20e fr207",
    "faction_retake": "g20 g20e fr79 fr209 fr210",
    "faction_war": "g20 g20e fr209 fr210",
    "faction_battles": "g2 g20 fr78 fr83 fr85 fr88 fr210",
    "faction_field_ai": "g20 g20e fr213",
    "faction_winter_contracts": "g20 fr213",
    "faction_economy": "g20 g20e fr89 fr209",
    "faction_logistics": "g20 g20e fr79",
    "faction_campaign_records": "g20 g20e fr79",
    "faction_orders": "g20 g20e fr29 fr208 fr209",
    "faction_formations faction_power": "g5 g20 g20e fr149",
    "faction_rosters faction_wild_rosters": "g5 g20 g19q fr150",
    "faction_recruits": "g20 g20e fr41 fr42",
    "faction_encounters": "g20 fr46 fr206",
    "faction_market faction_shop": "g2 g20 g20e fr37 fr207",
    "faction_objectives": "g20 g20e fr159 fr161",
    "faction_bids": "g20 g20e fr55",
    "faction_job_targets faction_contracts": "g20 g20e fr48 fr49",
    "faction_job_battles": "g20 fr50 fr56",
    "faction_crisis faction_undead_crisis": "g20 g20e fr51 fr209",
    "faction_border": "g20 g20e fr29 fr31",
    "faction_retinue": "g20 g20e fr92",
    "faction_rewards": "g2 g20 fr26 fr27",
    "faction_games": "g20 fr59 fr60",
    "faction_magic frontier_skills": "g21units fr153 fr187",
    "faction_souls": "g3 g20 fr100",
    "faction_bosses frontier_actors": "g5 g21units fr185 fr187 fr192",
    "frontier_rosters": "g5 g20 g21units fr150 fr185",
    "frontier_balance": "g5 g10 g20 g21units",
    "frontier_tribal_ui": "g7 fr180north fr205",
    "frontier_ui": "g7 fr180north fr203",
    "frontier_diplomacy": "g20 g20e fr203",
    "frontier_orcs": "g20 g20e fr205",
    "frontier_trade frontier_accounts": "g20 g20e fr72",
    "frontier_contracts frontier_stories frontier_pit": "g20 fr45 fr205",
    "frontier_forces": "g20 g20e fr129 fr149 fr151",
    "frontier_invasion": "g19 g20 g20e g21units",
    "frontier_smith": "g2 g20 g21gear fr180north",
    "frontier_visuals": "g7 g11 fr182",
    "faction_hub_core faction_bridge": "release g19 g20 g20e g21 fr79",
    "faction_facilities faction_barbarian_orc faction_regions faction_field_watch": "g19 g20 g20e",
    "crusader_world sites": "g19 g20",
    "hooks company castle_services": "release",
}
MODULES = {name: value for keys, value in PALE.items() for name in keys.split()}
EXACT = {
    "mod_hsc/frontier_choices": "g20 fr205",
    "mod_ac/acquisition": "g3 g4 fr98 fr193 fr199",
    "mod_ac/companion_tooltip": "g7 fr199 fr200",
    "mod_ac_ph_compat/champions": "g3 g4 fr199",
    "mod_ac_ph_compat/hooks": "g3 g4 fr184 fr193 fr199",
    "mod_ac_ph_compat/flight_pet_entities": "g3 g4 g11 g14 fr184 fr199",
    "mod_ac_ph_compat/flight_pets": "g3 g4 g11 g14 fr184 fr199",
    "mod_ac_ph_compat/pet_skills": "g3 g4 fr184 fr193 fr197",
    "mod_bg_unique_perks/necro_ac": "g3 g4 fr184 fr193 fr199",
    "mod_bg_unique_perks/necro_companions_hooks": "g3 g4 fr184 fr193 fr199",
    "scripts/contracts/contracts/fh_winter_noble_contract": "g20 fr213",
    "scripts/ai/pale_champion_rotation": "g1a g6local fr204",
    "scripts/ai/pale_formation_move": "g6local fr188 fr204",
    "scripts/ai/pale_undead_wait": "g6local g17q fr188 fr204",
    "scripts/ai/pale_pet_assault": "g12local fr195 fr196 fr197",
    "scripts/ai/pale_pet_weapon": "fr194 fr195 fr197",
    "scripts/skills/traits/ac_tarnished_champion": "g3 g4 fr199",
    "scripts/skills/effects/ac_tamed_restraint_effect": "g2 g4 fr199",
    "scripts/skills/effects/bgp_bound_restraint_effect": "g2 g4 fr199",
    "scripts/skills/effects/bgp_necro_surge_effect": "g3 fr212",
    "scripts/skills/actives/pale_soul_chain": "g2 g3 fr211",
    "scripts/items/misc/pale_chain_item": "g2 fr211",
    "scripts/skills/backgrounds/pale_sb_blood_background": "g2 fr200",
    "scripts/skills/effects/pale_tier_status": "g7 fr200",
    "scripts/events/events/fr_crusader_burn_goblin_roost": "g20 fr206 fr208",
    "mod_maxi_tooltips/z_nested_tooltips": "g7 g21gear fr200",
    "ui/mods/pale_inspectors": "g7 fr200 fr211",
    "ui/mods/pale_sovereign": "g2 g7 fr167 fr211",
}
WORLD = re.compile(r"(?:^|/)(?:world/(?:locations|settlements|attached_locations)|mapgen|worldgen|roads?|"
                   r"world_generator|world_map|map_generator|[^/]*(?:_road|_roads|_map_generation|_settlement_placement|"
                   r"_hub_layout|_map_layout|worldgen|mapgen|place_hubs|road_builder|road_network|camp_placement)|"
                   r"(?:faction|frontier)_(?:geography|placement|world|map|sites|roads|generation))(?:[./_]|$)")
STORY = {
    "E1": "fr205", "E2": "fr46", "E6": "fr207 g20e", "E10": "fr206 fr208", "E12": "fr47",
}


@dataclass(frozen=True)
class Change:
    path: str
    state: str
    lines: str = ""
    kind: str = "code"
    functions: tuple = ()


# Treat only display literals as presentation updates. Identifiers, table keys, comparisons,
# control flow, changes to embedded markup commands and unmatched syntax stay on the logic path.
LITERAL = re.compile(r'"(?:\\.|[^"\\\n])*"|\'(?:\\.|[^\'\\\n])*\'')
CJK = re.compile(r'[\u3400-\u9fff]')
FUNCTION = re.compile(r'^\s*(?:local\s+)?(?:function\s+([\w]+)|([\w:.]+)\s*(?:<-|=)\s*(?:function\b|@))')
RETIRED = {"scripts/skills/effects/bgp_necro_surge_effect.nut": "g3 fr212"}


def presentation(before, after):
    """Conservative per-line check; do not strip comments inside string literals."""
    if len(before) != len(after):
        return False
    for a, b in zip(before, after):
        if a == b:
            continue
        if LITERAL.sub('""', a) != LITERAL.sub('""', b):
            return False
        if any(token in a or token in b for token in ("==", "!=", ".find(", ".has(", "case ", "switch ")):
            return False
        old, new = list(LITERAL.finditer(a)), list(LITERAL.finditer(b))
        if len(old) != len(new) or not old:
            return False
        for x, y in zip(old, new):
            if x[0] == y[0]:
                continue
            if not CJK.search(x[0]) or not CJK.search(y[0]) or a[:x.start()].rstrip().endswith("["):
                return False
            if re.match(r"\s*(?:<-|=(?!=)|:)", a[x.end():]):
                return False
    return True


# A single ternary chain can mention unrelated events. Narrow only when its
# selectors, operators, default score and every other statement are unchanged.
SCORE = re.compile(r'\bk\s*==\s*"(E\d+)"\s*\?\s*(\d+)(?=\s*:)')
SCORE_LINE = re.compile(r'\s*return\s+(?:k\s*==\s*"E\d+"\s*\?\s*\d+\s*:\s*)+\d+\s*;\s*')


def changed_scores(before, after):
    if len(before) != len(after):
        return None
    changed = set()
    for a, b in zip(before, after):
        if a == b:
            continue
        if not SCORE_LINE.fullmatch(a) or not SCORE_LINE.fullmatch(b):
            return None
        if SCORE.sub(r"\1", a) != SCORE.sub(r"\1", b):
            return None
        for (key, x), (other, y) in zip(SCORE.findall(a), SCORE.findall(b)):
            if key != other:
                return None
            if x != y:
                changed.add(key)
    return changed if changed and changed.issubset(STORY) else None


def classify(path, old, new):
    """The strings are read from the actual two bundles, never the working tree."""
    path = path.replace("\\", "/").lower()
    state = "added" if old is None else "removed" if new is None else "edited"
    if not path.endswith((".nut", ".js")):
        return Change(path, state)
    try:
        before, after = [(s or b"").decode("utf-8-sig").splitlines() for s in (old, new)]
    except UnicodeError:
        return Change(path, state)
    if state != "edited":
        return Change(path, state, "\n".join(before or after))
    # Ignore standalone line comments only (never treat multiline strings as comments).
    if not any('@"' in s or "\x60" in s or "/*" in s or s.endswith("\\") for s in before + after):
        before, after = ([s for s in rows if s.strip() and not s.lstrip().startswith("//")]
                         for rows in (before, after))
    if before == after:
        return Change(path, state, kind="comments")
    snippets, owners = [], set()
    for tag, a, b, i, j in SequenceMatcher(None, before, after, autojunk=False).get_opcodes():
        if tag == "equal":
            continue
        for rows, lo, hi in ((before, a, b), (after, i, j)):
            if lo == hi:
                continue
            snippets.extend(rows[lo:hi])
            for line in reversed(rows[:lo+1]):
                m = FUNCTION.match(line)
                if m:
                    owners.add((m[1] or m[2]).split(".")[-1])
                    break
            for line in rows[lo+1:hi]:
                m = FUNCTION.match(line)
                if m:
                    owners.add((m[1] or m[2]).split(".")[-1])
    if path == "pale_sovereign/faction_targets.nut" and owners == {"storyScore"}:
        scores = changed_scores(before, after)
        if scores:
            return Change(path, state, " ".join(sorted(scores)), "weights", ("storyScore",))
    kind = "text" if presentation(before, after) else "code"
    return Change(path, state, "\n".join(snippets), kind, tuple(sorted(owners)))


def read_changes(data, desired, delta):
    """Distinguish new members from reordering of existing members."""
    for archive, (paths, layout) in sorted(delta.items()):
        with ExitStack() as stack:
            initial = data / archive
            old = stack.enter_context(ZipFile(initial)) if initial.is_file() else None
            new = stack.enter_context(ZipFile(desired[archive][0])) if archive in desired else None
            if old and new and layout:
                a = [p for p in old.namelist() if p in new.NameToInfo]
                b = [p for p in new.namelist() if p in old.NameToInfo]
                if a != b:
                    yield Change(archive, "reordered")
            for path in sorted(paths):
                def payload(z):
                    if not z or path not in z.NameToInfo:
                        return None
                    return z.read(path) if path.lower().endswith((".nut", ".js")) else b""
                yield classify(path, payload(old), payload(new))


def story_groups(c):
    text = c.lines + " " + " ".join(c.functions)
    groups = {"g20"}
    for key, route in STORY.items():
        if re.search(r'\b' + key + r'\b', text):
            groups.update(route.split())
    if re.search(r"signet|insider|findCargo|weakHouse|Armory|ShipmentID", text, re.I):
        groups.update(("fr207", "g20e"))
    if re.search(r"purge|relief|burn_goblin_roost", text, re.I):
        groups.update(("fr206", "fr208"))
    if re.search(r"invite|audience|Scout|guideIntel|blood_envoy", text, re.I):
        groups.add("fr205")
    if re.search(r"reserve\(|commit\(|debit\(|credit\(|cancel\(|launchOperation", text):
        groups.add("g20e")
    if not any(g.startswith("fr") for g in groups):
        groups.update(("fr45", "fr205", "fr206", "fr207", "fr208"))
    return " ".join(sorted(groups))


def specific(c):
    """Return a human-readable reason and a set expression for the checks."""
    p = c.path
    stem = p.rsplit(".", 1)[0]
    name = stem.removeprefix("pale_sovereign/") if stem.startswith("pale_sovereign/") else ""
    edited = c.lines
    scope = " ".join(c.functions) + "\n" + edited
    if c.state == "reordered":
        return "load order", "release"
    if c.state == "removed":
        return ("retired effect", RETIRED[p]) if p in RETIRED else ("removed member", "release")
    if c.kind == "comments":
        return "comments/format", ""
    if p.endswith(("/zz_resistance.css", "/zz_resistance.js")):
        return "tactical resistance layout", "g7 fr183"
    if stem == "scripts/!mods_preload/mod_elemental_reforged" and edited.strip() and all(
            "ElementalPhys_ShowBreakdown" in line and line.strip().startswith(("function breakdown()", "page.addBooleanSetting("))
            for line in edited.splitlines() if line.strip()):
        return "resistance display setting", "g7 fr183"
    if stem in ("mod_maxi_tooltips/resistance_rows", "mod_maxi_tooltips/tooltip_functions"):
        return "live actor and effect tooltips", "g7 g15 g21gear fr183 fr200"
    if stem == "mod_maxi_tooltips/zzz_tooltip_hooks":
        return "tooltip lifecycle", "g7 g21gear fr183 fr200"
    if c.kind == "text":
        if name.startswith(("faction_ui", "frontier_ui", "frontier_tribal_ui")):
            return "panel labels", "g7 " + next((g for g in MODULES.get(name, "").split() if g.startswith("fr180")), "fr180")
        if p.startswith("scripts/items/"):
            return "item tooltip", "g7 fr211" if "pale_chain_item" in p else "g7 g21gear"
        if "soulbound" in p or "锁魂者" in edited:
            return "soulbound labels", "g7 fr211"
        if "tooltip" in p or "inspectors" in p:
            return "tooltip text", "g7 fr200"
        if p.startswith(("pale_sovereign/", "mod_bg_unique_perks/", "mod_ac_ph_compat/", "scripts/", "ui/")):
            return "display text", "g7"
    functions = set(c.functions)
    if (name == "castle_forge" and functions and functions <= {"forgeDays", "forgeMenuPanel"}
            or name == "frontier_smith" and functions == {"showForgeLine"} and "forgeDays" in edited):
        return "forge display", "g2 g7 fr211"
    if name in ("mounts_hooks", "flight_hooks", "mount_modules/undead_mount_fire") and edited and all(
            line.strip().startswith(("local fireLine =", "def.TraitText.push(", "local firePct =", "ret.push("))
            for line in edited.splitlines() if line.strip()):
        return "fire tooltip", "g7 fr211"
    if name == "followers" and functions == {"dirText"}:
        return "scout report", "g7 g20 fr209"
    if p.endswith("/pale_soul_elite_effect.nut") and functions == {"getDescription"}:
        return "soul tooltip", "g7 fr211"
    if stem == "mod_bg_unique_perks/perk_defs_4" and edited and all("亡灵法术" in s for s in edited.splitlines()):
        return "necromancy tooltip", "g7 fr212"
    if re.search(r"\b(?:finishMap|placeHubs|buildRoads|placeSites|placeCamps|generateWorld|placeSettlements|generateMap)\b", scope):
        return "map generation", "g19 g20"
    if WORLD.search(p):
        return "roads and locations", "g19 g20"
    if p.startswith("pale_sovereign/north_expansion/") or stem == "scripts/!mods_preload/mod_north_expansion":
        return "north generation", "g19 g20 g21units"
    if name == "faction_targets" and c.kind == "weights":
        return "story weights", " ".join(g for g in story_groups(c).split() if g != "g20e")
    if name in ("faction_targets", "faction_stories", "faction_story_data") or p.startswith("scripts/events/events/fr_"):
        return "story and eligibility", story_groups(c) if stem not in EXACT else EXACT[stem]
    if name == "faction_court" and re.search(r"inviteReady|Audience|Invitation|inviteDay", scope):
        return "audience", "g20 fr205"
    if name == "frontier_orcs" and re.search(r"guideIntel|dispatchTribalGuide|guideBlock|ScoutedGroup", scope):
        extra = " g20e" if re.search(r"\b(?:debit|reserve|cancel|commit|credit|launchOperation)\(", edited) else ""
        return "tribal guide", "g20 fr205" + extra
    if name in ("faction_contracts", "faction_market", "faction_orders", "faction_logistics", "faction_war", "faction_encounters"):
        extra = set(MODULES[name].split())
        if re.search(r"Retake|reconquest|[Oo]ccupied|[Oo]ccupiers", scope):
            extra.update(("fr209", "fr210"))
        if re.search(r"[Ss]ignet|[Ii]nsider", scope):
            extra.update(("fr207", "g20e"))
        if re.search(r"[Pp]urge|samePurge", scope):
            extra.update(("fr206", "fr208"))
        return "orders and settlements", " ".join(sorted(extra))
    if p == "brushes/ui.brush":
        return "overhead bars and effects", "g7 g11 fr166 fr182"
    if p == "brushes/nex_entity.brush":
        return "northern portraits and icons", "g7 fr182"
    if p in ("brushes/pale_fh_people.brush", "gfx/pale_fh_people.png"):
        return "faction portraits and armour", "g7 fr166"
    if name == "faction_heraldry" and functions and functions <= {"companyFigure", "markCompany"}:
        return "world party figures", "g20 fr79 fr214"
    if name == "faction_bosses" and functions == {"face"}:
        return "leader appearance", "g7 g21units fr166"
    if stem in {"scripts/items/helmets/noble_gryphon_helm", "scripts/items/helmets/noble_pegasus_winged_helm",
                "scripts/items/armor/fh_marshal_mail", "scripts/items/armor/fh_winged_plate"}:
        return "royal flight equipment", "g2 g21gear fr166"
    if name == "faction_rosters" and set(c.functions) == {"guardCount"}:
        return "garrison size", "g20 fr83 fr209 fr210"
    if name == "frontier_diplomacy":
        return "diplomacy", "g20 fr203" if "northCaptive" in scope and not re.search(r"reserve|debit|credit", scope) else "g20 g20e fr203"
    if name in ("faction_ui_map", "faction_ui_services", "faction_ui_jobs", "frontier_ui", "frontier_tribal_ui"):
        more = set(MODULES[name].split())
        if re.search(r"NorthCaptive|northCaptive|northReturn", scope):
            more.add("fr203")
        if re.search(r"Retake|Reconquest|[Oo]ccupied|[Oo]ccupiers", scope):
            more.add("fr209")
        if re.search(r"Signet|Purge|inviteReady|Audience|[Gg]uide", scope):
            more.update(story_groups(c).split())
            # A button alone never dispatches a full ledger simulation.
            if not re.search(r"\b(?:debit|reserve|cancel|commit|credit|launchOperation)\(", edited):
                more.discard("g20e")
        return "targeted panel", " ".join(sorted(more))
    if name == "autopilot":
        if edited and all(not s.strip() or "pale_soul_chain" in s or "soulboundFull" in s for s in edited.splitlines()):
            return "auto-chain eligibility", "g2 g3 fr211"
        return "shared Plan A", "g6 g12 g17 fr188"
    if name.startswith("mounts_ai") and name != "mounts_ai_casters":
        return "shared mounted decisions", "g1a g1b g3 g4 g6 g11 g12 g17"
    if name.startswith("elemental/"):
        if name.endswith(("/resistance", "/lookup")):
            return "resistance cap", "g3 g21damage fr183"
        if name.endswith(("/tooltip", "/tooltips", "/gear", "/armor")):
            return "item and resistance display", "g7 g21gear fr183"
        return "damage pipeline", "g1a g3 g11 g14 g21 fr192"
    if name.startswith("bbfusion/") or p.startswith(("scripts/!mods_preload/bbfusion_", "mod_maxi_tooltips/")):
        return "affixes and item tooltips", "g7 g21gear fr183"
    if stem == "mod_bg_unique_perks/necro":
        if "necro_surge" in edited or "Grandmaster" in scope or "死灵余波" in edited:
            return "necromancy pulse", "g3 fr212"
        return "necromancy and pet life cycle", "g3 g4 fr184 fr193"
    if stem == "mod_ac_ph_compat/pet_skills" and (c.state == "added" or re.search(
            r"\b(?:addBehavior|setAIAgent|onTurnStart|onTurnEnd|onUpdate|registerBehavior)\b", edited)):
        return "shared pet actions", EXACT[stem] + " g17"
    if stem == "scripts/!mods_preload/mod_pale_sovereign":
        # A single known include changes no other registration. Keep other preload edits broad.
        rows = [s.strip() for s in edited.splitlines() if s.strip()]
        if len(rows) == 2 and rows[0] == re.sub(r'"faction_retake",\s*', "", rows[1]):
            return "counterattack registration", "g20 fr209 fr210"
        return "shared preload", "release"
    if stem in EXACT:
        return "specific feature", EXACT[stem]
    if name in MODULES:
        return name, MODULES[name]
    if p.startswith(("scripts/items/armor", "scripts/items/helmets", "scripts/items/weapons", "scripts/items/shields",
                     "scripts/items/armor_upgrades", "scripts/items/accessory")):
        return "equipment", "g2 g21gear" + (" g1b fr195" if "weapons/" in p else "")
    if p.startswith(("scripts/entity/tactical/enemies/fh_", "scripts/entity/tactical/humans/fh_",
                     "scripts/entity/tactical/bgp_undead/", "scripts/entity/tactical/bgp_pet/")):
        return "unit life cycle", "g5 g9 g21units fr185 fr192" + (" g3 fr184" if "bgp_" in p else "")
    if p.startswith("scripts/companions/types/"):
        return "companion definition", "g3 g4 g14 g17q fr184 fr197 fr199"
    if p.startswith(("scripts/ai/autopilot_", "mod_bg_unique_perks/autopilot/", "autopilot/")) and "planb_" not in p:
        return "shared player AI", "g6 g12 g17 fr188"
    if p.startswith("ui/mods/fh_"):
        return "shared map UI", "g7 fr66 fr180"
    if p.startswith(("scripts/events/events/hsc_front_", "mod_hsc/frontier_")):
        return "captive stories", "g20 fr205"
    if p.startswith("scripts/skills/backgrounds/pale_sb_") or "pale_soulbound_background" in stem:
        return "soulbound class", "g2 fr200 fr211"
    if p.startswith(("scripts/skills/actives/bgp_necro_", "scripts/skills/perks/perk_bgp_necro_")):
        return "necromancy", "g3 fr212"
    if name.startswith("mount_modules/mammoth"):
        return "mammoth", "g2 g5 g21units fr187"
    if p.startswith(("pale_sovereign/faction_", "pale_sovereign/frontier_")):
        return "unclassified frontier", "release g19 g20 g20e g21"
    return None

SUBSETS = {
    "g6": {"g6local"}, "g12": {"g12local"},
    "g21": {"g21gear", "g21units", "g21damage", "g21local"},
    "g17": {"g17q"}, "g19": {"g19q"},
    "fr180": {"fr180sites", "fr180north", "fr180court", "fr180jobs"},
}


def normalize(groups, full=False):
    """Expand requested full coverage before folding redundant narrow jobs."""
    selected = set(groups)
    for parent, children in SUBSETS.items():
        overlap = selected & children
        if parent in selected or (full and overlap):
            selected.add(parent)
            selected.difference_update(children)
        elif len(overlap) > 1:
            selected.difference_update(children)
            selected.add("g21local" if parent == "g21" else parent)
    if {"g17q", "g19q"} <= selected:
        selected.difference_update({"g17q", "g19q"})
        selected.add("g1719q")
    return selected


def choose(data, current, desired, bundles, release, *, full, delta, legacy, specials, units, care):
    counts = Counter()
    selected = set()
    if current.keys() != desired.keys():
        counts["package list changed"] += 1
    if any(n not in bundles and current.get(n) != row[1] for n, row in desired.items()):
        counts["dependency changed"] += 1
    if full or counts:
        selected.add("release")
    for c in read_changes(data, desired, delta):
        info = specific(c)
        if info is None:
            fallback = legacy(c.path)
            if fallback is None:
                label, add = "shared or unknown", {"release"}
            else:
                label, add = fallback
                add = set(add)
                if label in ("unit scripts", "campaign", "Davkul shared", "Black Pyramid shared"):
                    add.add("release")
                if c.state == "added" and not c.path.endswith((".png", ".jpg", ".jpeg", ".wav", ".ogg")):
                    add.add("release")
            add.update(specials(c.path))
        else:
            label, spec = info
            add = set(spec.split())
            if c.state == "removed" and c.path not in RETIRED:
                # Removed systems must not hide checks for surviving users of their hooks.
                add.update(specials(c.path))
                original = specific(Change(c.path, "edited"))
                if original:
                    add.update(original[1].split())
        selected.update(add)
        counts[label] += 1
    if care:
        selected.add("g16")
        counts["new companions or care logic"] += 1
    if units:
        selected.add("g9")
    else:
        selected.discard("g9")
    if not selected and not counts:
        counts["packaging metadata only"] += 1
    broad = "release" in selected
    if broad:
        selected.remove("release")
        selected.update(release)
    selected = normalize(selected, full or broad)
    order = ["g9", "g20", "g20e", "g21", "g17", "g19"]
    def sort_key(g):
        if g.startswith("fr"):
            return (0, int(re.match(r"fr(\d+)", g)[1]), g)
        if g in order:
            return (2, order.index(g), g)
        return (1, release.index(g) if g in release else len(release), g)
    reason = ", ".join(f"{name}={n}" for name, n in counts.items())
    return sorted(selected, key=sort_key), ("full rebuild, " if full else "") + reason
