r"""
Staged Pure-Post-Processing Repacker for Phase P4-1 — Raptors/Eagles (6 mounts + 2 wild flyers) &
Vultures (2 mounts + 1 wild flyer):
  - `pale_mounts_raptor_vulture.brush` (8 mounts x 54 = 432 brushes) + `pale_mounts_raptor_vulture_wrecks.brush` (40 wrecks)
  - `pale_raptor_vulture_beasts.brush` (3 solo flyers x 35 = 105 left-native enemy beast brushes)
  - `32` mount `70x70` icons + `12` pet `70x70` icons + `12` `58x58` orientation PNGs
  - `flight_raptor_v0..v3.png` (6-mount `1548x1036` camp sheets) + `flight_vulture_v0..v3.png` (2-mount `1548x444` camp sheets)
Zero `PIL.ImageDraw` procedural drawing; zero writes to `mod_src/integration/**`.
"""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

ROOT = Path(r"D:\Battle Brothers V1.5.2.3")
sys.path.insert(0, str(ROOT / r"mod_src\art\flight_proof"))

import flight_nb_core as NB  # noqa: E402

HERE = Path(__file__).resolve().parent
MASTERS_DIR = HERE / "masters"

RAPTOR_SORTED_IDS = ["bone_eagle", "desert_eagle", "frost_eagle_mount", "golden_eagle", "tamed_eagle", "undead_eagle"]
VULTURE_SORTED_IDS = ["ash_vulture", "carrion_vulture"]

BIRD_GEOM = {
    "cx_m_1024": 538.0,
    "A_m_1024": 354.0,
    "Y_bot0_m": 903.0,
    "x_orig_left_1024": 184.0,
    "x_orig_right_1024": 918.0,
    "tail_lift_y": 0.0,
    "clip_left_below_rim": False,
    "vlock_x_1024": [0.0, 260.0, 520.0, 760.0, 1024.0],
    "vlock_y": [592.0, 608.0, 686.0, 720.0, 732.0],
    "min_cup_coverage": 0.85,
    "folded_canvas_wh": (204, 168),
    "spread_canvas_wh": (272, 204),
}

# #261: SizeClass 5 vultures (~131->206 px) stay smaller than SizeClass 7 eagles (~144->221 px); compact heads strictly below rider face & HP bar
VULTURE_GEOM = {**BIRD_GEOM, "A_m_1024": 368.0, "Y_bot0_m": 911.0, "x_orig_left_1024": 170.0, "min_cup_coverage": 0.84}

BIRD_MOUNT_SPECS = {
    "tamed_eagle":       {"folded": "master_tamed_eagle_folded.png",       "spread": "master_tamed_eagle_spread.png",       "chroma": "green",   "sc": 1.14, "rider": "human_knight",  "seat": (-6, 19), "undead": False},
    "desert_eagle":      {"folded": "master_desert_eagle_folded.png",      "spread": "master_desert_eagle_spread.png",      "chroma": "green",   "sc": 1.14, "rider": "human_knight",  "seat": (-6, 19), "undead": False},
    "frost_eagle_mount": {"folded": "master_frost_eagle_mount_folded.png", "spread": "master_frost_eagle_mount_spread.png", "chroma": "magenta", "sc": 1.14, "rider": "human_knight",  "seat": (-6, 19), "undead": False},
    "golden_eagle":      {"folded": "master_golden_eagle_folded.png",      "spread": "master_golden_eagle_spread.png",      "chroma": "green",   "sc": 1.14, "rider": "human_knight",  "seat": (-6, 19), "undead": False},
    "undead_eagle":      {"folded": "master_undead_eagle_folded.png",      "spread": "master_undead_eagle_spread.png",      "chroma": "green",   "sc": 1.14, "rider": "ascended_lich", "seat": (-6, 23), "undead": True},
    "bone_eagle":        {"folded": "master_bone_eagle_folded.png",        "spread": "master_bone_eagle_spread.png",        "chroma": "green",   "sc": 1.14, "rider": "ascended_lich", "seat": (-6, 23), "undead": True},
    "carrion_vulture":   {"folded": "master_carrion_vulture_folded.png",   "spread": "master_carrion_vulture_spread.png",   "chroma": "green",   "sc": 1.10, "rider": "human_knight",  "seat": (-5, 18), "undead": False, "geom": "vulture"},
    "ash_vulture":       {"folded": "master_ash_vulture_folded.png",       "spread": "master_ash_vulture_spread.png",       "chroma": "green",   "sc": 1.10, "rider": "ascended_lich", "seat": (-5, 22), "undead": False, "geom": "vulture"},
}

BIRD_SOLO_SPECS = {
    "wild_eagle":     {"folded": "master_wild_eagle_folded.png",          "spread": "master_wild_eagle_spread.png",          "chroma": "green",   "sc": 1.14, "undead": False},
    "frost_eagle":    {"folded": "master_frost_eagle_wild_folded.png",    "spread": "master_frost_eagle_wild_spread.png",    "chroma": "magenta", "sc": 1.14, "undead": False},
    "bp_ash_vulture": {"folded": "master_bp_ash_vulture_wild_folded.png", "spread": "master_bp_ash_vulture_wild_spread.png", "chroma": "green",   "sc": 1.10, "undead": False, "geom": "vulture"},
}


def _default_grades(is_undead: bool):
    if is_undead:
        return [
            {"tint_rgb": (182, 174, 154), "luma_gamma": 1.00, "sat_mult": 1.00, "glow_rgb": None},
            {"tint_rgb": (184, 198, 210), "luma_gamma": 0.95, "sat_mult": 0.84, "glow_rgb": (152, 230, 250)},
            {"tint_rgb": (136, 122, 112), "luma_gamma": 1.18, "sat_mult": 0.88, "glow_rgb": (228, 94, 48)},
            {"tint_rgb": (164, 152, 174), "luma_gamma": 1.08, "sat_mult": 0.88, "glow_rgb": (186, 106, 240)},
        ]
    return [
        {"tint_rgb": (168, 142, 112), "luma_gamma": 1.00, "sat_mult": 1.00},
        {"tint_rgb": (182, 166, 144), "luma_gamma": 0.94, "sat_mult": 0.88},
        {"tint_rgb": (138, 112, 88),  "luma_gamma": 1.10, "sat_mult": 0.96},
        {"tint_rgb": (146, 148, 152), "luma_gamma": 1.04, "sat_mult": 0.78},
    ]


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out-dir", type=str, default=str(HERE / "staged_nb"))
    args = parser.parse_args()

    out_root = Path(args.out_dir).resolve()
    assert "integration" not in out_root.as_posix().lower()
    MASTERS_DIR.mkdir(parents=True, exist_ok=True)
    out_root.mkdir(parents=True, exist_ok=True)

    all_mounts, all_wrecks, cells_by_mount, processed_mounts, audit_mounts = {}, {}, {}, [], {}
    ic_dir = out_root / "gfx/ui/items/mounts"
    ic_dir.mkdir(parents=True, exist_ok=True)

    for mid, sd in BIRD_MOUNT_SPECS.items():
        fp, sp = MASTERS_DIR / sd["folded"], MASTERS_DIR / sd["spread"]
        if not fp.is_file() or not sp.is_file():
            continue
        cfg = {
            "default_chroma": sd["chroma"],
            "socket_scale": sd["sc"],
            "socket_oy": 4.0,
            "inset_x": 4.85,
            "h_rim": 11.9,
            "rider_kind": sd["rider"],
            "rider_seat": sd["seat"],
            **(VULTURE_GEOM if sd.get("geom") == "vulture" else BIRD_GEOM),
        }
        res = NB.process_complete_mount_species(mid, fp, sp, cfg, _default_grades(sd["undead"]))
        all_mounts.update(res["mount_sprites"])
        all_wrecks.update(res["wreck_sprites"])
        cells_by_mount[mid] = res["camp_cells"]
        for ic_nm, ic_im in res["icons_70"].items():
            ic_im.save(ic_dir / ic_nm, optimize=True)
        processed_mounts.append(mid)
        audit_mounts[mid] = {"variant_ious": res["variant_ious"], "v0_folded": res["audit"]["v0_folded"], "v0_spread": res["audit"]["v0_spread"]}

    atlases = {}
    if all_mounts:
        atlases["mounts"] = NB.write_packed_brush_and_png(all_mounts, out_root, "pale_mounts_raptor_vulture.brush", "gfx/pale_mounts_raptor_vulture.png")
        atlases["wrecks"] = NB.write_packed_brush_and_png(all_wrecks, out_root, "pale_mounts_raptor_vulture_wrecks.brush", "gfx/pale_mounts_raptor_vulture_wrecks.png")

    solo_sprites, processed_solos, audit_solos = {}, [], {}
    or_dir = out_root / "gfx/ui/orientation"
    pet_dir = out_root / "gfx/ui/items/companions"
    or_dir.mkdir(parents=True, exist_ok=True)
    pet_dir.mkdir(parents=True, exist_ok=True)

    for bid, sd in BIRD_SOLO_SPECS.items():
        fp, sp = MASTERS_DIR / sd["folded"], MASTERS_DIR / sd["spread"]
        if not fp.is_file() or not sp.is_file():
            continue
        scfg = {
            "default_chroma": sd["chroma"],
            "socket_scale": sd["sc"],
            "socket_oy": 4.0,
            "inset_x": 4.85,
            "h_rim": 11.9,
            **(VULTURE_GEOM if sd.get("geom") == "vulture" else BIRD_GEOM),
        }
        sres = NB.process_complete_solo_flyer(bid, fp, sp, scfg, _default_grades(sd["undead"]))
        solo_sprites.update(sres["sprites"])
        for onm, oim in sres["orientation_pngs"].items():
            oim.save(or_dir / onm, optimize=True)
        for pnm, pim in sres["pet_icons_70"].items():
            pim.save(pet_dir / pnm, optimize=True)
        processed_solos.append(bid)
        audit_solos[bid] = {"variant_ious": sres["variant_ious"], "audit": sres["audit"]}

    if solo_sprites:
        atlases["beasts"] = NB.write_packed_brush_and_png(solo_sprites, out_root, "pale_raptor_vulture_beasts.brush", "gfx/pale_raptor_vulture_beasts.png")

    camp_written = []
    camp_written.extend(NB.assemble_family_camp_sheets("raptor", RAPTOR_SORTED_IDS, cells_by_mount, out_root))
    camp_written.extend(NB.assemble_family_camp_sheets("vulture", VULTURE_SORTED_IDS, cells_by_mount, out_root))

    report = {
        "shard": "flight_p4_1",
        "processed_mounts": processed_mounts,
        "processed_solos": processed_solos,
        "pending_mounts": [k for k in BIRD_MOUNT_SPECS if k not in processed_mounts],
        "atlases": atlases,
        "camp_sheets": camp_written,
        "audit_mounts": audit_mounts,
        "audit_solos": audit_solos,
    }
    (out_root / "nb_repack_audit.json").write_text(json.dumps(report, indent=2), encoding="utf-8")
    print(json.dumps({"processed_mounts": processed_mounts, "processed_solos": processed_solos, "atlases": atlases, "camp_sheets": camp_written}, indent=2))


if __name__ == "__main__":
    main()
