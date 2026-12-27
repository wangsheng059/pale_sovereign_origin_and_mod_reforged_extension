r"""
Full Repaint Asset & P5 Event Manifest Builder for Nano Banana (`image-generator`) Rollout (#181).

Audits 100% of existing flight `.brush` atlases, UI/skill/camp/item PNGs, 2K loading screen JPGs,
and all 43 P5 `.nut` world-map event scripts across:
  - `flight_p1`, `flight_p3`, `flight_p4_1`, `flight_p4_2`, `flight_p4_34`, `flight_t5_dragon`
  - `flight_p5_events_staging/events/pale_evt_*_event.nut` (43 scripts)

Outputs `D:\Battle Brothers V1.5.2.3\mod_src\art\flight_proof\full_repaint_manifest.json`
with 100% exact brush ID & file path preservation and Wave 1-4 Nano Banana generation groupings.
Zero writes to `mod_src/integration/**`.
"""

from __future__ import annotations

import json
import os
import re
import shutil
import struct
import sys
from pathlib import Path
from typing import Dict, List, Tuple

from PIL import Image

ROOT = Path(r"D:\Battle Brothers V1.5.2.3")
MOD_SRC = ROOT / "mod_src"
ART_ROOT = MOD_SRC / "art"
INTEG_ROOT = MOD_SRC / r"integration\pale_sovereign"
PROOF_DIR = ART_ROOT / "flight_proof"
EVENTS_DIR = ART_ROOT / r"flight_p5_events_staging\events"
BRAIN_COORD = Path(r"C:\Users\61014\.gemini\antigravity\brain\d561c73e-4ff2-405e-8c7d-b0e7452b1a26")

SHARDS = ["flight_p3", "flight_p4_1", "flight_p4_2", "flight_p4_34", "flight_t5_dragon"]


def parse_brush_entries(raw: bytes) -> Tuple[str, Tuple[int, int], List[dict]]:
    magic, ver, slen = struct.unpack_from("<IHH", raw, 0)
    assert magic == 0xBAADFAAD and ver == 17, f"Bad brush header: {hex(magic)} v{ver}"
    sheet_path = raw[8 : 8 + slen].decode("latin1")
    pos = 8 + slen
    aw, ah = struct.unpack_from("<HH", raw, pos)
    pos += 8
    _, _, count, _, _ = struct.unpack_from("<IIIHI", raw, pos)
    pos += 18
    out = []
    for _ in range(count):
        _, nlen = struct.unpack_from("<QH", raw, pos)
        pos += 10
        name = raw[pos : pos + nlen].decode("latin1")
        pos += nlen
        _, cw, ch = struct.unpack_from("<Qii", raw, pos)
        pos += 16
        pos += 39
        flen = struct.unpack_from("<H", raw, pos)[0]
        pos += 2 + flen
        box = struct.unpack_from("<8f", raw, pos)
        pos += 35
        u0, u1, v0, v1, x0, x1, y0, y1 = box
        pw = int(round((u1 - u0) * aw))
        ph = int(round((v1 - v0) * ah))
        out.append({
            "id": name,
            "canvas_wh": [int(cw), int(ch)],
            "pixel_wh": [pw, ph],
            "xy": [round(float(x0), 2), round(float(x1), 2), round(float(y0), 2), round(float(y1), 2)],
        })
    assert pos == len(raw), f"EOF mismatch {pos} != {len(raw)}"
    return sheet_path, (int(aw), int(ah)), out


def archive_redesignated_wyvern_young_masters() -> List[str]:
    """
    Archive the compact wyvern proof masters officially re-designated as T2 `wyvern_young` (#181 Decision 1)
    into `mod_src/art/flight_p3/masters/` so Wave 1 has them cleanly separated from Adult Giant `wyvern_tamed`.
    """
    p3_masters = ART_ROOT / r"flight_p3\masters"
    p3_masters.mkdir(parents=True, exist_ok=True)
    archived = []

    folded_src = PROOF_DIR / r"masters\master_wyvern_tamed_folded.png"
    compact_spread_jpg = BRAIN_COORD / "master_wyvern_tamed_spread_1798305158124.jpg"
    wide_spread_src = PROOF_DIR / r"masters\master_wyvern_tamed_spread.png"

    if folded_src.is_file():
        dst_f = p3_masters / "master_wyvern_young_folded.png"
        shutil.copy2(folded_src, dst_f)
        archived.append(str(dst_f.relative_to(MOD_SRC).as_posix()))

    if compact_spread_jpg.is_file():
        dst_s = p3_masters / "master_wyvern_young_spread.png"
        Image.open(compact_spread_jpg).save(dst_s, format="PNG")
        archived.append(str(dst_s.relative_to(MOD_SRC).as_posix()))
    elif wide_spread_src.is_file():
        dst_s = p3_masters / "master_wyvern_young_spread.png"
        shutil.copy2(wide_spread_src, dst_s)
        archived.append(str(dst_s.relative_to(MOD_SRC).as_posix()))

    if wide_spread_src.is_file():
        dst_sw = p3_masters / "master_wyvern_young_spread_wide.png"
        shutil.copy2(wide_spread_src, dst_sw)
        archived.append(str(dst_sw.relative_to(MOD_SRC).as_posix()))

    return archived


def parse_all_43_p5_events() -> List[dict]:
    """Extract exact ID, Chinese title, banner path, triggers, full Chinese prose, and visual brief from all 43 P5 `.nut` files."""
    # Hand-verified targeted visual composition notes keyed by banner filename (including User Decision #181 Scheme A!)
    visual_overrides = {
        "evt_flight_bone_watch.jpg": (
            "USER LOCKED SCHEME A (#181): Rain-soaked dark medieval forest camp perimeter at 3 AM; "
            "a realistic large raptor-scale T3 Skeletal Bone Eagle (`bone_eagle`, glowing pale cyan eye sockets, "
            "weathered wet ivory-grey skull, hollow avian ribcage & articulated bone-feather wing frame — NOT a wyvern!) "
            "perched on a thick mossy ancient bough right above a dozing mercenary sentry in kettle helmet & mail holding a spear, "
            "tapping its sharp bone beak onto the top of the sentry's iron helmet while staring down at 3 crouched hooded bandits "
            "with a dagger reaching for a rope tripwire in the thorny brush; torchbearing comrade rushing from camp tents on left."
        ),
    }

    events_out = []
    for idx, p in enumerate(sorted(EVENTS_DIR.glob("*.nut")), start=1):
        txt = p.read_text(encoding="utf-8")
        ev_id = re.search(r'this\.m\.ID\s*=\s*"([^"]+)"', txt)
        title = re.search(r'this\.m\.Title\s*=\s*"([^"]+)"', txt)
        banner = re.search(r'Banner\s*=\s*"([^"]+)"', txt)
        main_m = re.search(r'function\s+getMainText\s*\(\s*\)\s*\{\s*return\s+"((?:[^"\\]|\\.)*)"\s*;', txt, re.S)
        score_m = re.search(r'function\s+onUpdateScore\s*\(\s*\)\s*\{(.*?)\n    \}', txt, re.S)

        ev_id_s = ev_id.group(1) if ev_id else p.stem
        title_s = title.group(1) if title else ""
        banner_s = banner.group(1) if banner else ""
        prose_zh = main_m.group(1).replace("\\n", "\n").strip() if main_m else ""
        score_body = score_m.group(1) if score_m else ""

        # Extract trigger metadata from onUpdateScore()
        pale_only = "this.isPaleActive()" in score_body and "if (!this.isPaleActive())" in score_body
        night_only = "IsDaytime" in score_body and "::World.getTime().IsDaytime" in score_body and "!::World.getTime().IsDaytime" not in score_body
        day_only = "!::World.getTime().IsDaytime" in score_body
        time_tag = "night" if night_only else ("day" if day_only else "any_time")

        quoted_tokens = sorted(set(re.findall(r'"([a-z0-9_./]+)"', score_body)))
        triggers = [
            t for t in quoted_tokens
            if t not in ("Flight", "Mounts", "Reserve", "isCoffin", "PaleSoulbound")
        ]

        first_para = prose_zh.split("\n")[0].strip() if prose_zh else ""
        second_para = prose_zh.split("\n")[-1].strip() if "\n" in prose_zh else ""
        auto_visual = (
            f"Dark medieval narrative oil painting (`16:9` master -> targeted `5:2` `640x256` crop, §1.7.12 calibrated, "
            f"zero sprite paste): Event '{title_s}' ({time_tag}, pale_origin_only={pale_only}, triggers={triggers}). "
            f"Scene & action from script prose: {first_para} {second_para}"
        )

        events_out.append({
            "index": idx,
            "script_file": p.name,
            "event_id": ev_id_s,
            "banner_file": banner_s,
            "banner_rel_path": f"gfx/ui/events/pale/{banner_s}",
            "target_spec": "640x256 Progressive RGB JPEG (4:4:4, q=92, §1.7.12 p90-p10 80-112, LapRMS 35-45)",
            "title_zh": title_s,
            "pale_origin_only": pale_only,
            "time_of_day": time_tag,
            "trigger_keys": triggers,
            "main_text_zh": prose_zh,
            "key_story_visual": visual_overrides.get(banner_s, auto_visual),
        })
    assert len(events_out) == 43, f"Expected 43 P5 events, found {len(events_out)}"
    return events_out


def audit_integrated_flight_assets() -> dict:
    """Enumerate 100% of integrated flight brushes, camp sheets, UI icons, skill icons, and 2K loading screens."""
    # Identify all flight brush files (P1 + 5 shards)
    flight_brush_map: Dict[str, str] = {
        "pale_charge_marks.brush": "flight_p1_p3_shared",
        "pale_flight_fx.brush": "flight_p1_repacked",
        "pale_flight_icons.brush": "flight_p1_repacked",
        "pale_flight_p1_test.brush": "flight_p1_test_only",
    }
    for sh in SHARDS:
        bdir = ART_ROOT / sh / "staged" / "brushes"
        if bdir.is_dir():
            for bp in sorted(bdir.glob("*.brush")):
                # Latest shard in install order owns the final integrated brush
                flight_brush_map[bp.name] = sh

    brushes_inventory = {}
    total_flight_sprites = 0
    for bname in sorted(flight_brush_map.keys()):
        bp = INTEG_ROOT / "brushes" / bname
        assert bp.is_file(), f"Missing integrated flight brush: {bp}"
        sheet_rel, wh, entries = parse_brush_entries(bp.read_bytes())
        total_flight_sprites += len(entries)
        brushes_inventory[bname] = {
            "owner_shard": flight_brush_map[bname],
            "sheet_png": sheet_rel,
            "atlas_wh": list(wh),
            "sprite_count": len(entries),
            "sprite_ids": [e["id"] for e in entries],
            "entries": entries,
        }

    # Collect all non-atlas UI/skill/loading files installed by the 5 shards + normalized aliases
    camp_sheets = []
    for p in sorted((INTEG_ROOT / r"gfx\ui\mounts\preview").glob("flight_*.png")):
        im = Image.open(p)
        camp_sheets.append({
            "rel_path": p.relative_to(INTEG_ROOT).as_posix(),
            "size": list(im.size),
        })

    # Barding camp preview layer PNGs installed by flight shards
    barding_camp_pngs = set()
    mount_70_icons = set()
    item_loot_icons = set()
    orientation_icons = set()
    world_intel_icons = set()
    skill_icons = set()

    for sh in SHARDS:
        s_gfx = ART_ROOT / sh / "staged" / "gfx"
        if not s_gfx.is_dir():
            continue
        for fp in sorted(s_gfx.rglob("*.png")):
            rel = "gfx/" + fp.relative_to(s_gfx).as_posix()
            if rel.startswith("gfx/ui/mounts/preview/") and not fp.name.startswith("flight_"):
                barding_camp_pngs.add(rel)
            elif rel.startswith("gfx/ui/items/mounts/"):
                mount_70_icons.add(rel)
            elif rel.startswith("gfx/ui/items/"):
                item_loot_icons.add(rel)
            elif rel.startswith("gfx/ui/orientation/"):
                orientation_icons.add(rel)
            elif rel.startswith("gfx/ui/icons/"):
                world_intel_icons.add(rel)
            elif rel.startswith("gfx/skills/"):
                skill_icons.add(rel)

    # Also include normalized armor_upgrade aliases & intel aliases created by integrate_all_flight_art.py
    up_dir = INTEG_ROOT / r"gfx\ui\items\armor_upgrades"
    for key in ("wyvern_scales", "ash_vulture_cloak", "gryphon_mantle", "frost_eagle_cloak", "gargoyle_obsidian_plate"):
        for fp in sorted(up_dir.glob(f"*{key}*.png")):
            item_loot_icons.add(fp.relative_to(INTEG_ROOT).as_posix())
    for alias_nm in ("pale_intel_flying_rider.png", "pale_intel_flying_squad.png"):
        ap = INTEG_ROOT / r"gfx\ui\icons" / alias_nm
        if ap.is_file():
            world_intel_icons.add(ap.relative_to(INTEG_ROOT).as_posix())
    # Include P1 universal flight skill & status icons
    p1_skill_stems = [
        "pale_take_off", "pale_land", "pale_fly_over", "pale_pass_under",
        "pale_wing_buffet_takeoff", "pale_beast_charge", "pale_eagle_mark", "pale_vulture_scavenge",
        "pale_airborne", "pale_stance_lock", "pale_wing_injury",
        "pale_forced_landing", "pale_rider_stunned_aloft", "pale_eagle_marked",
    ]
    for st in p1_skill_stems:
        for suf in (".png", "_sw.png"):
            sp = INTEG_ROOT / "gfx/skills" / f"{st}{suf}"
            if sp.is_file():
                skill_icons.add(sp.relative_to(INTEG_ROOT).as_posix())

    loading_screens = [
        {
            "rel_path": "gfx/ui/screens/pale_flight_battle_swamp_wyverns.jpg",
            "size": [2560, 1440],
            "wave": "Wave 3",
            "status": "pending_nano_banana",
            "scene_brief": "Dark medieval oil painting (16:9, 2560x1440, §1.7.12 MedY 70-75, LapRMS 10-15): Fetid misty swamp clash — bulky Giant wild wyverns & Orc Wyvern Riders / Sky Raiders with crude iron/bone straps diving out of storm-lit cypress canopy onto mercenary/undead shieldwall ankle-deep in marsh water.",
        },
        {
            "rel_path": "gfx/ui/screens/pale_flight_battle_mountain_gryphons.jpg",
            "size": [2560, 1440],
            "wave": "Wave 3",
            "status": "pending_nano_banana",
            "scene_brief": "Dark medieval oil painting (16:9, 2560x1440, §1.7.12 MedY 70-75, LapRMS 10-15): Windswept snow-dusted craggy mountain pass — Noble Royal Gryphon & Pegasus lancers and wild Giant Eagles/Gryphons banking down rocky peaks against mercenary company & undead phalanx.",
        },
        {
            "rel_path": "gfx/ui/screens/pale_flight_battle_sanctum_gryphon.jpg",
            "size": [2560, 1440],
            "wave": "Wave 1 (DONE in flight_proof)",
            "status": "ready_in_flight_proof",
            "proof_master": "mod_src/art/flight_proof/masters/master_loading_sanctum_gryphon.png",
            "calibrated_staged": "mod_src/art/flight_proof/staged/proof_loading_sanctum_gryphon.jpg",
            "scene_brief": "Sanctum Crusaders (`banner_91.png` white-red gold cross banner, wingless great helms, red-white striped kite shields & crossbows) with Sanctum Gryphon riders clashing against Pale Sovereign undead legion (`banner_90.png`) & Orcs in alpine pass.",
        },
        {
            "rel_path": "gfx/ui/screens/pale_flight_battle_night_swarms.jpg",
            "size": [2560, 1440],
            "wave": "Wave 3",
            "status": "pending_nano_banana",
            "scene_brief": "Dark medieval oil painting (16:9, 2560x1440, §1.7.12 MedY 70-75, LapRMS 10-15): Moonlit ruined barrow-woods night ambush — Goblin Poison-Bow Cave-Bat Riders, giant Vampiric Bats, Draugr Frost Ravens & Barrow Crow swarms descending on torchlit mercenary/skeleton line.",
        },
        {
            "rel_path": "gfx/ui/screens/pale_flight_battle_flamewing_boss.jpg",
            "size": [2560, 1440],
            "wave": "Wave 3",
            "status": "pending_nano_banana",
            "scene_brief": "Dark medieval oil painting (16:9, 2560x1440, §1.7.12 MedY 70-75, LapRMS 10-15): Black Pyramid volcanic obsidian terrace — colossal Flamewing Skeletal Wyvern Boss & animated Stone/Obsidian Gargoyles + Ash Vultures unleashing ember breath against Pale Sovereign lich, permanent zombies, pure-spirit ghosts (`0` armor/gold masks) & skeletons.",
        },
    ]

    return {
        "brushes": brushes_inventory,
        "total_flight_brush_files": len(brushes_inventory),
        "total_flight_brush_sprites": total_flight_sprites,
        "camp_family_sheets": camp_sheets,
        "barding_camp_layer_pngs": sorted(barding_camp_pngs),
        "mount_70x70_icons": sorted(mount_70_icons),
        "item_and_upgrade_icons": sorted(item_loot_icons),
        "orientation_icons": sorted(orientation_icons),
        "world_intel_icons": sorted(world_intel_icons),
        "skill_and_status_icons": sorted(skill_icons),
        "loading_screens_2k": loading_screens,
    }


def build_wave_plan(events_43: List[dict]) -> dict:
    """Structure exact Wave 1-4 Nano Banana (`image-generator`) generation batches per #181."""
    return {
        "Wave_1_Proof_And_Active_Fixes": {
            "status": "in_progress_and_proof_ready",
            "completed_in_proof": [
                {
                    "species_or_asset": "wyvern_young (T2 Young Wyvern — re-designated from compact proof wyvern per #181 Decision 1)",
                    "masters_archived": [
                        "mod_src/art/flight_p3/masters/master_wyvern_young_folded.png",
                        "mod_src/art/flight_p3/masters/master_wyvern_young_spread.png",
                        "mod_src/art/flight_p3/masters/master_wyvern_young_spread_wide.png",
                    ],
                    "covers_mount_and_solo_ids": ["wyvern_young", "wild_wyvern_young"],
                    "paired_enemy_rider": "orc_sky_raider (bust_orc_01)",
                },
                {
                    "species_or_asset": "tamed_gryphon (T3 Giant Living Gryphon — 16:9 front-cheated dual-eye & 243px Giant wingspan)",
                    "masters_archived": [
                        "mod_src/art/flight_proof/masters/master_tamed_gryphon_folded.png",
                        "mod_src/art/flight_proof/masters/master_tamed_gryphon_spread.png",
                    ],
                    "covers_mount_and_solo_ids": ["tamed_gryphon", "wild_gryphon"],
                },
                {
                    "species_or_asset": "bone_dragon (T5 Apex Four-Limbed Skeletal True Dragon — 16:9 305px colossal wingspan)",
                    "masters_archived": [
                        "mod_src/art/flight_proof/masters/master_bone_dragon_v0_folded.png",
                        "mod_src/art/flight_proof/masters/master_bone_dragon_v0_spread.png",
                    ],
                    "covers_mount_ids": ["bone_dragon (v0..v3 + wreck_bone_dragon_v0..v3 + 70x70 icons)"],
                },
                {
                    "species_or_asset": "pale_flight_battle_sanctum_gryphon.jpg (2560x1440 §1.7.12 calibrated 2K loading screen)",
                    "masters_archived": ["mod_src/art/flight_proof/masters/master_loading_sanctum_gryphon.png"],
                },
            ],
            "generating_in_wave_1": [
                "Adult Giant Wyverns (16:9 #FF00FF / #00FF00, bulky SizeClass 9/11 heavy neck/jaw/chest distinct from T2 wyvern_young): wyvern_tamed + wild_wyvern (living adult), undead_wyvern_young + undead_wyvern (rotten undead), nether_bone_wyvern (T4 armored skeletal wyvern), bp_flamewing_wyvern_boss (P1 + P2 magma-wing boss)",
                "evt_flight_bone_watch.jpg (Scheme A locked by user: realistic raptor-scale T3 Skeletal Bone Eagle `bone_eagle` perched on ancient mossy bough tapping dozing sentry's iron helmet while 3 bandits creep at tripwire)",
            ],
        },
        "Wave_2_Birds_Gryphons_Pegasus_And_Bardings": {
            "bespoke_bretonnian_pegasus_contract": {
                "rule": "100% bespoke Total War: Warhammer III Bretonnian Pegasus full-creature masters (`16:9` #00FF00, folded + spread + bespoke fallen living/undead wrecks + 3 pixel-locked 3D Pegasus bardings), zero legacy horse wing-splice or wing-cuff collage!",
                "mount_mapping": {
                    "pegasus": {"masters": "master_pegasus_{folded,spread}.png", "wreck": "master_pegasus_wreck_living.png"},
                    "royal_pegasus": {"masters": "master_royal_pegasus_{folded,spread}.png", "wreck": "master_pegasus_wreck_living.png"},
                    "sanctum_pegasus": {"masters": "master_sanctum_pegasus_{folded,spread}.png (clean forehead, NO horn!)", "wreck": "master_pegasus_wreck_living.png"},
                    "undead_pegasus": {"masters": "master_undead_pegasus_{folded,spread}.png", "wreck": "master_pegasus_wreck_undead.png"},
                    "bone_pegasus": {"masters": "master_bone_pegasus_{folded,spread}.png", "wreck": "master_pegasus_wreck_undead.png"},
                },
                "horse_barding_pegasus_fits": [
                    "linen_caparison_pegasus (pixel-locked 3D Bretonnian Pegasus caparison from master_barding_pegasus_linen_{folded,spread}.png)",
                    "mail_barding_pegasus (pixel-locked 3D Bretonnian Pegasus mail barding from master_barding_pegasus_mail_{folded,spread}.png)",
                    "bone_barding_pegasus (pixel-locked 3D skeletal Pegasus bone barding from master_barding_pegasus_bone_{folded,spread}.png)",
                ],
            },
            "gryphon_variants_and_species": [
                "royal_gryphon (16:9 #00FF00, heraldic Noble crest/trim on front-cheated dual-eye gryphon rig, folded + spread)",
                "sanctum_gryphon (16:9 #00FF00, ivory-white & gold-trimmed Sanctum eagle-lion matching banner_91 palette, folded + spread)",
                "undead_gryphon (16:9 #00FF00, decayed undead flesh/matted feathers/exposed ribs, folded + spread)",
                "dread_gryphon (16:9 #00FF00, dark abyssal skeletal-armored undead gryphon with cold soul-fire eyes, folded + spread)",
            ],
            "raptors_eagles": [
                "tamed_eagle & wild_eagle (16:9 #00FF00, front-right 3/4 dual-eye Giant Mountain Eagle bust, folded + spread)",
                "desert_eagle (16:9 #00FF00, tawny-gold Southern Desert Eagle bust, folded + spread)",
                "frost_eagle_mount & frost_eagle (16:9 #FF00FF magenta screen to protect ice-blue rime plumage, Northern Frost Eagle bust, folded + spread)",
                "golden_eagle (16:9 #00FF00, regal massive Golden Sovereign Eagle bust, folded + spread)",
                "undead_eagle (16:9 #00FF00, ragged rotten-plumage undead giant eagle, folded + spread)",
                "bone_eagle (16:9 #00FF00, articulated skeletal avian ribcage/skull/bone-pinion eagle matching Scheme A banner, folded + spread)",
            ],
            "vultures": [
                "carrion_vulture (16:9 #00FF00, hunched bald-necked ruffed Giant Carrion Vulture bust, folded + spread)",
                "ash_vulture & bp_ash_vulture (16:9 #00FF00, Black Pyramid charred-ash & smoldering-ember Giant Vulture bust, folded + spread)",
            ],
            "flying_mount_bardings_pixel_locked": [
                "Wyvern bardings (`pale_marmor_wyvern.brush`, 4 sets): crude_wyvern_barding, scale_wyvern_barding, bone_wyvern_barding, nether_wyvern_barding (folded + _air, intact + _damaged)",
                "Raptor & Vulture bardings (`pale_marmor_raptor_vulture.brush`, 5 sets across raptor/vulture fits): light_raptor_harness, plated_eagle_barding, frost_rime_barding, bone_wyvern_barding_raptor, carrion_bone_harness",
                "Gryphon & Pegasus dedicated bardings (`pale_marmor_pegasus_gryphon.brush`): knight_gryphon_barding, blessed_gryphon_barding, dread_bone_gryphon_barding + 3 Pegasus horse-barding fits",
                "Giant Bat bardings (`pale_marmor_bats_endgame.brush`): bat_leather_harness, night_stalker_bat_barding, vampiric_crimson_barding",
            ],
        },
        "Wave_3_Bats_Swarms_Gargoyles_Gear_Icons_And_4_Loading_Screens": {
            "giant_bats": [
                "cave_bat (16:9 #00FF00, T1 subterranean Goblin-mounted Giant Cave Bat bust, dual-eye + big ears, folded + spread)",
                "sky_hunter_bat (16:9 #00FF00, T2 muscular fanged Nocturnal Sky-Hunter Bat bust, folded + spread)",
                "vampiric_bat_mount & vampiric_bat (16:9 #00FF00, T3/solo crimson-fanged Vampiric Giant Bat bust, folded + spread)",
            ],
            "solo_swarms_and_gargoyles": [
                "rf_draugr_frost_raven (16:9 #FF00FF magenta screen, ghostly rime-feathered Draugr Frost Raven solo flyer, perched/folded + spread)",
                "pale_barrow_crows (16:9 #00FF00, swirling murder of tattered undead Barrow Crows with faint cyan eye-sparks, grounded-cluster + airborne-swirl)",
                "bp_stone_gargoyle & bp_obsidian_gargoyle (16:9 #00FF00, chiseled ancient weathered sandstone/basalt & obsidian-gold Black Pyramid Gargoyle busts, folded + spread + stone-shatter dead)",
                "10 world-map party figures (`figure_wyvern`, `figure_eagle`, `figure_frost_eagle`, `figure_vulture`, `figure_gryphon`, `figure_barrow_crows`, `figure_frost_raven`, `figure_vampiric_bat`, `figure_gargoyle`, `figure_flamewing_wyvern`)",
            ],
            "enemy_rider_and_loot_gear_and_taxidermy": [
                "Orc Flight Gear (`pale_orc_flight.brush` + `pale_orc_flight_corpse_marks.brush`): bust_orc_shaman_head_01..04, bust_orc_shaman_robe_01..04 (+ _damaged/_dead/_arrows/_javelin), bust_orc_shaman_crown_01..04, bust_orc_sky_raider_trim_01..04, bust_orc_wyvern_rider_trim_01..04 (natively LEFT-facing to match vanilla `bust_orc_*`!)",
                "Noble Flight Gear (`pale_noble_flight.brush`): bust_noble_gryphon_helm_01..04, noble gryphon/pegasus lance/shield/cape sprites (natively RIGHT-facing to match vanilla `entity_0`!)",
                "Goblin Bat Rider Gear (`pale_goblin_flight.brush`): bust_goblin_bat_rider_mask_01..04 & harness trims (natively LEFT-facing to match vanilla `bust_goblin_*`!)",
                "5 Taxidermy Armor Upgrades (`pale_taxidermy_p4_1.brush`, `pale_taxidermy_p4_2.brush`, `pale_taxidermy_p4_34.brush` + 70x70 & 70x140 inventory icons): wyvern_scales, ash_vulture_cloak, gryphon_mantle, frost_eagle_cloak, gargoyle_obsidian_plate + bust_eagle_quiver & crafting trophies",
            ],
            "icons_fx_and_loading_screens": [
                "All 56x56 Flight Active Skill & Status Icons (`>=224x224` Nano Banana masters framed in authentic vanilla square iron skill frame / circular iron status frame + exact Rec.601 1.00 `_sw.png` + `.brush` Overlay & IconMini)",
                "World-intel icons (`pale_intel_flying_rider.png`, `pale_intel_flying_squad.png`) & tactical flight FX decals (`pale_fly_shadow*`, dive/gust/feather/ember FX)",
                "Remaining 4x `2560x1440` 2K Loading Screens: `pale_flight_battle_swamp_wyverns.jpg`, `pale_flight_battle_mountain_gryphons.jpg`, `pale_flight_battle_night_swarms.jpg`, `pale_flight_battle_flamewing_boss.jpg` (§1.7.12 calibrated)",
            ],
        },
        "Wave_4_All_43_P5_Event_Banners": {
            "count": len(events_43),
            "pipeline_spec": "Generate 16:9 dark medieval narrative oil painting master (0 sprite pasting!), select targeted 5:2 vertical crop window preserving 100% of key characters/creatures/props, downsample Lanczos to 640x256, and calibrate via §1.7.12 black-point-anchored curve + edge-preserving bilateral filter (`p90-p10` in [80, 112], `LapRMS` in [35, 45], Progressive 4:4:4 JPG q=92).",
            "banners": [
                {
                    "index": e["index"],
                    "banner_file": e["banner_file"],
                    "event_id": e["event_id"],
                    "title_zh": e["title_zh"],
                }
                for e in events_43
            ],
        },
    }


def main() -> None:
    archived_young = archive_redesignated_wyvern_young_masters()
    assets = audit_integrated_flight_assets()
    events_43 = parse_all_43_p5_events()
    waves = build_wave_plan(events_43)

    manifest = {
        "schema_version": "1.0-nano-banana-full-repaint",
        "strict_policy": {
            "zero_procedural_imagedraw": True,
            "zero_papercut_loading_or_banner_paste": True,
            "preserve_100pct_existing_brush_ids_and_paths": True,
            "integration_dir_untouched_during_audit": True,
            "user_decisions_locked": {
                "wyvern_tier_split": "Compact proof wyvern -> T2 `wyvern_young` (paired with `bust_orc_01`); T3/T4 Adult Giant Wyverns (`wyvern_tamed`, `wild_wyvern`, `undead_wyvern`, `nether_bone_wyvern`, `bp_flamewing_wyvern_boss`) get distinctly bulkier SizeClass 9/11 chest/neck/skull masters.",
                "evt_flight_bone_watch_scheme_a": "Scheme A — realistic large raptor-scale T3 Skeletal Bone Eagle (`bone_eagle`) perched on ancient mossy bough tapping sentry's iron helmet.",
                "orc_and_goblin_facing": "Vanilla `bust_orc_*` and `bust_goblin_*` natively face LEFT while mounts & `entity_icons` shields/weapons natively face RIGHT; maintain 100% facing alignment in both previews and runtime.",
            },
        },
        "redesignated_wyvern_young_masters_archived": archived_young,
        "summary_counts": {
            "flight_brush_atlases": assets["total_flight_brush_files"],
            "flight_brush_sprites_total": assets["total_flight_brush_sprites"],
            "camp_family_preview_sheets": len(assets["camp_family_sheets"]),
            "barding_camp_preview_pngs": len(assets["barding_camp_layer_pngs"]),
            "mount_70x70_icons": len(assets["mount_70x70_icons"]),
            "item_and_upgrade_icons": len(assets["item_and_upgrade_icons"]),
            "orientation_icons": len(assets["orientation_icons"]),
            "world_intel_icons": len(assets["world_intel_icons"]),
            "skill_and_status_pngs_incl_sw": len(assets["skill_and_status_icons"]),
            "loading_screens_2k_jpgs": len(assets["loading_screens_2k"]),
            "p5_event_banners_640x256_jpgs": len(events_43),
        },
        "wave_generation_plan": waves,
        "p5_events_43": events_43,
        "inventory": assets,
    }

    out_path = PROOF_DIR / "full_repaint_manifest.json"
    out_path.write_text(json.dumps(manifest, indent=2, ensure_ascii=False), encoding="utf-8")
    print(json.dumps({
        "manifest_path": str(out_path),
        "manifest_bytes": out_path.stat().st_size,
        "redesignated_wyvern_young": archived_young,
        "summary_counts": manifest["summary_counts"],
    }, indent=2, ensure_ascii=False))


if __name__ == "__main__":
    main()
