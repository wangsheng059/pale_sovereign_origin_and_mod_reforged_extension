r"""
Staged Pure-Post-Processing Repacker for Phase P3 — Wyvern Family:
  - 4 P3 Wyvern Mounts (`wyvern_young`, `wyvern_tamed`, `undead_wyvern_young`, `undead_wyvern` = 216 brushes + 20 wrecks + 16 `70x70` icons)
  - 2 P3 Solo Wild Wyverns (`wild_wyvern_young`, `wild_wyvern` = 70 left-native enemy beast brushes + 8 orientation PNGs)
  - `pale_flight_battle_swamp_wyverns.jpg` (`2560x1440` §1.7.12 calibrated 2K loading screen)
  - Merged 6-Mount `flight_wyvern_v0..v3.png` (`1548x1036`) camp preview sheets when `nether_bone_wyvern` & `bone_dragon` are also present!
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

ADULT_WYVERN_GEOM = {
    "cx_m_1024": 596.0,
    "A_m_1024": 338.0,
    "Y_bot0_m": 956.0,
    "x_orig_left_1024": 258.0,
    "x_orig_right_1024": 962.0,
    "tail_lift_y": 132.0,
    "tail_lift_x0_1024": 240.0,
    "tail_lift_x1_1024": 312.0,
    "clip_left_below_rim": True,
    "vlock_x_1024": [0.0, 260.0, 380.0, 580.0, 790.0, 1024.0],
    "vlock_y": [625.0, 633.0, 643.0, 706.0, 740.0, 750.0],
    "min_cup_coverage": 0.90,
}

# Exact 4 P3 mounts in `pale_mounts_wyvern.brush` (216 brushes) + `pale_mounts_wyvern_wrecks.brush` (20 brushes)
P3_MOUNT_SPECS = {
    "wyvern_young": {
        "folded_file": "master_wyvern_young_folded.png",
        "spread_file": "master_wyvern_young_spread_wide.png",
        "cfg": {
            "default_chroma": "magenta",
            "socket_scale": 1.20,
            "socket_oy": 4.0,
            "inset_x": 4.85,
            "h_rim": 11.9,
            "rider_kind": "orc_young",
            "rider_seat": (-6, 26),
            "min_cup_coverage": 0.88,
            "folded_geom": {
                "cx_m_1024": 452.0,
                "A_m_1024": 318.0,
                "Y_bot0_m": 834.0,
                "x_orig_left_1024": 134.0,
                "x_orig_right_1024": 770.0,
                "tail_lift_y": 54.0,
                "tail_lift_x0_1024": 348.0,
                "tail_lift_x1_1024": 392.0,
                "clip_left_below_rim": True,
                "vlock_x_1024": [0.0, 250.0, 380.0, 465.0, 650.0, 1024.0],
                "vlock_y": [542.0, 548.0, 554.0, 620.0, 652.0, 662.0],
            },
            "spread_geom": {
                "cx_m_1024": 538.0,
                "A_m_1024": 368.0,
                "Y_bot0_m": 916.0,
                "x_orig_left_1024": 170.0,
                "x_orig_right_1024": 906.0,
                "tail_lift_y": 56.0,
                "tail_lift_x0_1024": 427.0,
                "tail_lift_x1_1024": 477.0,
                "clip_left_below_rim": True,
                "vlock_x_1024": [0.0, 310.0, 460.0, 560.0, 760.0, 1024.0],
                "vlock_y": [622.0, 628.0, 635.0, 698.0, 732.0, 742.0],
            },
            "folded_canvas_wh": (192, 168),
            "spread_canvas_wh": (272, 200),
        },
        "grades": [
            {"tint_rgb": (150, 152, 98),  "luma_gamma": 1.00, "sat_mult": 1.00},
            {"tint_rgb": (156, 134, 92),  "luma_gamma": 1.02, "sat_mult": 0.96},
            {"tint_rgb": (122, 136, 118), "luma_gamma": 1.08, "sat_mult": 0.86},
            {"tint_rgb": (138, 112, 86),  "luma_gamma": 1.12, "sat_mult": 0.94},
        ],
    },
    "wyvern_tamed": {
        "folded_file": "master_wyvern_tamed_folded.png",
        "spread_file": "master_wyvern_tamed_spread.png",
        "cfg": {
            "default_chroma": "magenta",
            "socket_scale": 1.24,
            "socket_oy": 4.0,
            "inset_x": 4.85,
            "h_rim": 11.9,
            "rider_kind": "orc_warrior",
            "rider_seat": (-10, 27),
            **ADULT_WYVERN_GEOM,
            "folded_canvas_wh": (264, 188),
            "spread_canvas_wh": (296, 216),
        },
        "grades": [
            {"tint_rgb": (148, 150, 96),  "luma_gamma": 1.00, "sat_mult": 1.00},
            {"tint_rgb": (158, 128, 86),  "luma_gamma": 1.03, "sat_mult": 0.96},
            {"tint_rgb": (118, 130, 116), "luma_gamma": 1.10, "sat_mult": 0.85},
            {"tint_rgb": (140, 102, 78),  "luma_gamma": 1.14, "sat_mult": 0.95},
        ],
    },
    "undead_wyvern_young": {
        "folded_file": "master_undead_wyvern_young_folded.png",
        "spread_file": "master_undead_wyvern_young_spread.png",
        "cfg": {
            "default_chroma": "green",
            "socket_scale": 1.20,
            "socket_oy": 4.0,
            "inset_x": 4.85,
            "h_rim": 11.9,
            "rider_kind": "ascended_lich",
            "rider_seat": (-7, 25),
            "cx_m_1024": 438.0,
            "A_m_1024": 366.0,
            "Y_bot0_m": 920.0,
            "x_orig_left_1024": 72.0,
            "x_orig_right_1024": 804.0,
            "tail_lift_y": 52.0,
            "tail_lift_x0_1024": 305.0,
            "tail_lift_x1_1024": 358.0,
            "clip_left_below_rim": True,
            "vlock_x_1024": [0.0, 220.0, 360.0, 520.0, 740.0, 1024.0],
            "vlock_y": [612.0, 618.0, 626.0, 696.0, 730.0, 740.0],
            "min_cup_coverage": 0.88,
            "folded_canvas_wh": (196, 172),
            "spread_canvas_wh": (268, 200),
        },
        "grades": [
            {"tint_rgb": (146, 148, 134), "luma_gamma": 1.00, "sat_mult": 1.00, "glow_rgb": None},
            {"tint_rgb": (136, 122, 106), "luma_gamma": 1.08, "sat_mult": 0.90, "glow_rgb": (148, 228, 248)},
            {"tint_rgb": (138, 152, 150), "luma_gamma": 0.96, "sat_mult": 0.86, "glow_rgb": (162, 238, 252)},
            {"tint_rgb": (118, 108, 124), "luma_gamma": 1.14, "sat_mult": 0.88, "glow_rgb": (186, 110, 240)},
        ],
    },
    "undead_wyvern": {
        "folded_file": "master_undead_wyvern_folded.png",
        "spread_file": "master_undead_wyvern_spread.png",
        "cfg": {
            "default_chroma": "green",
            "socket_scale": 1.24,
            "socket_oy": 4.0,
            "inset_x": 4.85,
            "h_rim": 11.9,
            "rider_kind": "ascended_lich",
            "rider_seat": (-10, 27),
            **ADULT_WYVERN_GEOM,
            "folded_canvas_wh": (264, 188),
            "spread_canvas_wh": (296, 216),
        },
        "grades": [
            {"tint_rgb": (146, 148, 134), "luma_gamma": 1.00, "sat_mult": 1.00, "glow_rgb": None},
            {"tint_rgb": (134, 120, 104), "luma_gamma": 1.08, "sat_mult": 0.90, "glow_rgb": (148, 228, 248)},
            {"tint_rgb": (136, 150, 148), "luma_gamma": 0.96, "sat_mult": 0.86, "glow_rgb": (162, 238, 252)},
            {"tint_rgb": (116, 106, 122), "luma_gamma": 1.14, "sat_mult": 0.88, "glow_rgb": (186, 110, 240)},
        ],
    },
}

P3_SOLO_SPECS = {
    "wild_wyvern_young": {
        "folded_file": "master_wild_wyvern_young_folded.png",
        "spread_file": "master_wild_wyvern_young_spread.png",
        "cfg": {
            "default_chroma": "magenta",
            "socket_scale": 1.20,
            "socket_oy": 4.0,
            "inset_x": 4.85,
            "h_rim": 11.9,
            "min_cup_coverage": 0.88,
            "folded_geom": {
                "cx_m_1024": 452.0,
                "A_m_1024": 322.0,
                "Y_bot0_m": 834.0,
                "x_orig_left_1024": 130.0,
                "x_orig_right_1024": 774.0,
                "tail_lift_y": 54.0,
                "tail_lift_x0_1024": 348.0,
                "tail_lift_x1_1024": 392.0,
                "clip_left_below_rim": True,
                "vlock_x_1024": [0.0, 250.0, 380.0, 465.0, 650.0, 1024.0],
                "vlock_y": [542.0, 548.0, 554.0, 620.0, 652.0, 662.0],
            },
            "spread_geom": {
                "cx_m_1024": 538.0,
                "A_m_1024": 382.0,
                "Y_bot0_m": 916.0,
                "x_orig_left_1024": 156.0,
                "x_orig_right_1024": 920.0,
                "tail_lift_y": 56.0,
                "tail_lift_x0_1024": 427.0,
                "tail_lift_x1_1024": 477.0,
                "clip_left_below_rim": True,
                "vlock_x_1024": [0.0, 310.0, 460.0, 560.0, 760.0, 1024.0],
                "vlock_y": [622.0, 628.0, 635.0, 698.0, 732.0, 742.0],
            },
            "folded_canvas_wh": (192, 168),
            "spread_canvas_wh": (272, 200),
        },
        "grades": P3_MOUNT_SPECS["wyvern_young"]["grades"],
    },
    "wild_wyvern": {
        "folded_file": "master_wild_wyvern_folded.png",
        "spread_file": "master_wild_wyvern_spread.png",
        "cfg": {
            "default_chroma": "magenta",
            "socket_scale": 1.24,
            "socket_oy": 4.0,
            "inset_x": 4.85,
            "h_rim": 11.9,
            **ADULT_WYVERN_GEOM,
            "folded_canvas_wh": (264, 188),
            "spread_canvas_wh": (296, 216),
        },
        "grades": P3_MOUNT_SPECS["wyvern_tamed"]["grades"],
    },
}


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

    for mid, sp_def in P3_MOUNT_SPECS.items():
        fp, sp = MASTERS_DIR / sp_def["folded_file"], MASTERS_DIR / sp_def["spread_file"]
        if not fp.is_file() or not sp.is_file():
            continue
        res = NB.process_complete_mount_species(mid, fp, sp, sp_def["cfg"], sp_def["grades"])
        all_mounts.update(res["mount_sprites"])
        all_wrecks.update(res["wreck_sprites"])
        cells_by_mount[mid] = res["camp_cells"]
        for ic_nm, ic_im in res["icons_70"].items():
            ic_im.save(ic_dir / ic_nm, optimize=True)
        processed_mounts.append(mid)
        audit_mounts[mid] = {"variant_ious": res["variant_ious"], "v0_folded": res["audit"]["v0_folded"], "v0_spread": res["audit"]["v0_spread"]}

    atlases_written = {}
    if all_mounts:
        atlases_written["mounts"] = NB.write_packed_brush_and_png(all_mounts, out_root, "pale_mounts_wyvern.brush", "gfx/pale_mounts_wyvern.png")
        atlases_written["wrecks"] = NB.write_packed_brush_and_png(all_wrecks, out_root, "pale_mounts_wyvern_wrecks.brush", "gfx/pale_mounts_wyvern_wrecks.png")

    # Solo Wild Wyverns (`pale_wyvern_beasts.brush` = 70 brushes)
    solo_sprites, processed_solos, audit_solos = {}, [], {}
    or_dir = out_root / "gfx/ui/orientation"
    pet_dir = out_root / "gfx/ui/items/companions"
    or_dir.mkdir(parents=True, exist_ok=True)
    pet_dir.mkdir(parents=True, exist_ok=True)

    for bid, b_def in P3_SOLO_SPECS.items():
        fp, sp = MASTERS_DIR / b_def["folded_file"], MASTERS_DIR / b_def["spread_file"]
        if not fp.is_file() or not sp.is_file():
            continue
        sres = NB.process_complete_solo_flyer(bid, fp, sp, b_def["cfg"], b_def["grades"])
        solo_sprites.update(sres["sprites"])
        for onm, oim in sres["orientation_pngs"].items():
            oim.save(or_dir / onm, optimize=True)
        for pnm, pim in sres["pet_icons_70"].items():
            pim.save(pet_dir / pnm, optimize=True)
        processed_solos.append(bid)
        audit_solos[bid] = {"variant_ious": sres["variant_ious"], "audit": sres["audit"]}

    if solo_sprites:
        atlases_written["beasts"] = NB.write_packed_brush_and_png(solo_sprites, out_root, "pale_wyvern_beasts.brush", "gfx/pale_wyvern_beasts.png")

    # Also build 6-mount merged Wyvern Family Camp Preview Sheets (`1548x1036`) if `nether_bone_wyvern` & `bone_dragon` masters are ready!
    p434_dir = ROOT / r"mod_src\art\flight_p4_34\masters"
    nb_f = p434_dir / "master_nether_bone_wyvern_folded.png"
    nb_s = p434_dir / "master_nether_bone_wyvern_spread.png"
    if not nb_f.is_file():
        nb_f, nb_s = MASTERS_DIR / "master_nether_bone_wyvern_folded.png", MASTERS_DIR / "master_nether_bone_wyvern_spread.png"
    bd_dir = ROOT / r"mod_src\art\flight_t5_dragon\masters"
    bd_f, bd_s = bd_dir / "master_bone_dragon_v0_folded.png", bd_dir / "master_bone_dragon_v0_spread.png"
    camp_sheets = []
    if len(processed_mounts) == 4 and nb_f.is_file() and nb_s.is_file() and bd_f.is_file() and bd_s.is_file():
        sys.path.insert(0, str(ROOT / r"mod_src\art\flight_t5_dragon"))
        sys.path.insert(0, str(ROOT / r"mod_src\art\flight_p4_34"))
        import repack_nb_t5_dragon as T5R  # noqa: E402
        import repack_nb_p4_34 as P434R  # noqa: E402
        nb_spec = P434R.P434_MOUNT_SPECS["nether_bone_wyvern"]
        cells_by_mount["nether_bone_wyvern"] = NB.process_complete_mount_species("nether_bone_wyvern", nb_f, nb_s, nb_spec["cfg"], nb_spec["grades"])["camp_cells"]
        cells_by_mount["bone_dragon"] = NB.process_complete_mount_species("bone_dragon", bd_f, bd_s, T5R.BONE_DRAGON_CFG, T5R.BONE_DRAGON_VARIANT_GRADES)["camp_cells"]
        wyvern_6_sorted = ["bone_dragon", "nether_bone_wyvern", "undead_wyvern", "undead_wyvern_young", "wyvern_tamed", "wyvern_young"]
        camp_sheets = NB.assemble_family_camp_sheets("wyvern", wyvern_6_sorted, cells_by_mount, out_root)

    ld_master = MASTERS_DIR / "master_loading_swamp_wyverns.png"
    ld_metrics = NB.calibrate_2k_loading_jpg(ld_master, out_root / "gfx/ui/screens/pale_flight_battle_swamp_wyverns.jpg") if ld_master.is_file() else None

    report = {
        "shard": "flight_p3",
        "processed_mounts": processed_mounts,
        "processed_solos": processed_solos,
        "atlases_written": atlases_written,
        "camp_sheets_6_mount": camp_sheets,
        "loading_swamp_wyverns_1080p": ld_metrics,
        "audit_mounts": audit_mounts,
        "audit_solos": audit_solos,
    }
    (out_root / "nb_repack_audit.json").write_text(json.dumps(report, indent=2, ensure_ascii=False), encoding="utf-8")
    print(json.dumps({
        "processed_mounts": processed_mounts,
        "processed_solos": processed_solos,
        "atlases_written": atlases_written,
        "camp_sheets_6_mount": camp_sheets,
        "loading_swamp_wyverns_1080p": ld_metrics,
    }, indent=2))


if __name__ == "__main__":
    main()
