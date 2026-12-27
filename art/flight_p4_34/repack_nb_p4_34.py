r"""
Staged Pure-Post-Processing Repacker for Phase P4-34 — `nether_bone_wyvern` (T4 mount) + Giant Bats (3 mounts),
`bp_flamewing_wyvern_boss` (72 P1+P2 boss brushes) + Frost Ravens + Barrow Crows + Black Pyramid Gargoyles,
and `pale_flight_battle_flamewing_boss.jpg` + `pale_flight_battle_night_swarms.jpg`.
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
import p3_core as C  # noqa: E402

HERE = Path(__file__).resolve().parent
MASTERS_DIR = HERE / "masters"

BAT_SORTED_IDS = ["cave_bat", "sky_hunter_bat", "vampiric_bat_mount"]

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

BAT_GEOM = {
    "cx_m_1024": 550.0,
    "A_m_1024": 320.0,
    "Y_bot0_m": 924.0,
    "x_orig_left_1024": 230.0,
    "x_orig_right_1024": 870.0,
    "tail_lift_y": 0.0,
    "clip_left_below_rim": False,
    "vlock_x_1024": [0.0, 300.0, 550.0, 800.0, 1024.0],
    "vlock_y": [625.0, 645.0, 722.0, 752.0, 762.0],
    "min_cup_coverage": 0.85,
    "folded_canvas_wh": (232, 184),
    "spread_canvas_wh": (284, 212),
}

# #261 solo `bust_vampiric_bat` = SizeClass 3 (< S5 gargoyle & ash vulture)
BAT_SOLO_GEOM = {**BAT_GEOM, "A_m_1024": 374.0, "x_orig_left_1024": 176.0, "x_orig_right_1024": 924.0, "min_cup_coverage": 0.84}

BAT_GRADES = [
    {"tint_rgb": (108, 96, 94),   "luma_gamma": 1.00, "sat_mult": 1.00},
    {"tint_rgb": (124, 126, 132), "luma_gamma": 0.96, "sat_mult": 0.84},
    {"tint_rgb": (118, 86, 78),   "luma_gamma": 1.06, "sat_mult": 1.04},
    {"tint_rgb": (86, 82, 96),    "luma_gamma": 1.14, "sat_mult": 0.90},
]

P434_MOUNT_SPECS = {
    "nether_bone_wyvern": {
        "folded": "master_nether_bone_wyvern_folded.png",
        "spread": "master_nether_bone_wyvern_spread.png",
        "cfg": {
            "default_chroma": "green",
            "socket_scale": 1.26,
            "socket_oy": 4.0,
            "inset_x": 4.88,
            "h_rim": 12.0,
            "rider_kind": "ascended_lich",
            "rider_seat": (-10, 27),
            **ADULT_WYVERN_GEOM,
            "folded_canvas_wh": (264, 188),
            "spread_canvas_wh": (296, 216),
        },
        "grades": [
            {"tint_rgb": (188, 180, 160), "luma_gamma": 1.00, "sat_mult": 1.00, "glow_rgb": None},
            {"tint_rgb": (186, 200, 212), "luma_gamma": 0.95, "sat_mult": 0.84, "glow_rgb": (152, 230, 250)},
            {"tint_rgb": (138, 124, 114), "luma_gamma": 1.22, "sat_mult": 0.88, "glow_rgb": (232, 96, 50)},
            {"tint_rgb": (168, 156, 178), "luma_gamma": 1.08, "sat_mult": 0.90, "glow_rgb": (188, 108, 242)},
        ],
    },
    "cave_bat": {
        "folded": "master_cave_bat_folded.png",
        "spread": "master_cave_bat_spread.png",
        "cfg": {"default_chroma": "green", "socket_scale": 1.14, "socket_oy": 4.0, "inset_x": 4.85, "h_rim": 11.9, "rider_kind": "goblin_rider", "rider_seat": (-8, 20), **BAT_GEOM},
        "grades": BAT_GRADES,
    },
    "sky_hunter_bat": {
        "folded": "master_sky_hunter_bat_folded.png",
        "spread": "master_sky_hunter_bat_spread.png",
        "cfg": {"default_chroma": "green", "socket_scale": 1.15, "socket_oy": 4.0, "inset_x": 4.85, "h_rim": 11.9, "rider_kind": "human_knight", "rider_seat": (-8, 21), **BAT_GEOM},
        "grades": BAT_GRADES,
    },
    "vampiric_bat_mount": {
        "folded": "master_vampiric_bat_folded.png",
        "spread": "master_vampiric_bat_spread.png",
        "cfg": {"default_chroma": "green", "socket_scale": 1.16, "socket_oy": 4.0, "inset_x": 4.85, "h_rim": 11.9, "rider_kind": "ascended_lich", "rider_seat": (-8, 24), **BAT_GEOM},
        "grades": BAT_GRADES,
    },
}

SOLO_SPECS = {
    "rf_draugr_frost_raven": {
        "folded": "master_rf_draugr_frost_raven_folded.png",
        "spread": "master_rf_draugr_frost_raven_spread.png",
        "cfg": {
            "default_chroma": "magenta", "socket_scale": 0.96, "socket_oy": 4.0, "inset_x": 4.85, "h_rim": 11.9,
            "cx_m_1024": 556.0, "A_m_1024": 372.0, "Y_bot0_m": 959.0, "x_orig_left_1024": 184.0, "x_orig_right_1024": 928.0,
            "tail_lift_y": 0.0, "clip_left_below_rim": False,
            "vlock_x_1024": [0.0, 280.0, 560.0, 820.0, 1024.0], "vlock_y": [640.0, 660.0, 750.0, 790.0, 800.0],
            "min_cup_coverage": 0.84,
            "folded_canvas_wh": (200, 168), "spread_canvas_wh": (264, 204),
        },
        "grades": [
            {"tint_rgb": (120, 130, 146), "luma_gamma": 1.00, "sat_mult": 1.00},
            {"tint_rgb": (136, 150, 168), "luma_gamma": 0.94, "sat_mult": 0.86},
            {"tint_rgb": (110, 112, 124), "luma_gamma": 1.08, "sat_mult": 0.90},
            {"tint_rgb": (126, 120, 140), "luma_gamma": 1.04, "sat_mult": 0.92},
        ],
    },
    "pale_barrow_crows": {
        "folded": "master_pale_barrow_crows_folded.png",
        "spread": "master_pale_barrow_crows_spread.png",
        "cfg": {
            "default_chroma": "green", "socket_scale": 1.12, "socket_oy": 4.0, "inset_x": 4.85, "h_rim": 11.9,
            "free_float": True, "float_w_folded": 138.0, "float_bottom_folded": -34.0, "float_w_spread": 181.0, "float_bottom_spread": -20.0,
            "folded_canvas_wh": (208, 172), "spread_canvas_wh": (244, 198),
        },
        "grades": [
            {"tint_rgb": (112, 110, 116), "luma_gamma": 1.00, "sat_mult": 1.00, "glow_rgb": None},
            {"tint_rgb": (120, 128, 136), "luma_gamma": 0.96, "sat_mult": 0.86, "glow_rgb": (152, 230, 250)},
            {"tint_rgb": (124, 108, 100), "luma_gamma": 1.06, "sat_mult": 0.94, "glow_rgb": (232, 96, 50)},
            {"tint_rgb": (114, 106, 128), "luma_gamma": 1.04, "sat_mult": 0.92, "glow_rgb": (188, 108, 242)},
        ],
    },
    "bp_gargoyle": {
        "folded": "master_bp_gargoyle_folded.png",
        "spread": "master_bp_gargoyle_spread.png",
        "cfg": {
            "default_chroma": "green", "socket_scale": 1.08, "socket_oy": 4.0, "inset_x": 4.85, "h_rim": 11.9,
            "cx_m_1024": 560.0, "A_m_1024": 372.0, "Y_bot0_m": 944.0, "x_orig_left_1024": 188.0, "x_orig_right_1024": 932.0,
            "tail_lift_y": 0.0, "clip_left_below_rim": False,
            "vlock_x_1024": [0.0, 300.0, 560.0, 820.0, 1024.0], "vlock_y": [625.0, 645.0, 732.0, 772.0, 782.0],
            "min_cup_coverage": 0.84,
            "folded_canvas_wh": (204, 172), "spread_canvas_wh": (272, 208),
        },
        "grades": [
            {"tint_rgb": (96, 94, 98),   "luma_gamma": 1.00, "sat_mult": 1.00},
            {"tint_rgb": (110, 112, 120), "luma_gamma": 0.96, "sat_mult": 0.86},
            {"tint_rgb": (112, 98, 88),  "luma_gamma": 1.06, "sat_mult": 0.96},
            {"tint_rgb": (92, 88, 108),  "luma_gamma": 1.08, "sat_mult": 0.92},
        ],
    },
    "vampiric_bat": {
        "folded": "master_vampiric_bat_wild_folded.png",
        "spread": "master_vampiric_bat_wild_spread.png",
        "cfg": {"default_chroma": "green", "socket_scale": 1.02, "socket_oy": 4.0, "inset_x": 4.85, "h_rim": 11.9, **BAT_SOLO_GEOM, "Y_bot0_m": 924.0},
        "grades": BAT_GRADES,
    },
}

FLAMEWING_BOSS_GRADES = [
    {"tint_rgb": (160, 122, 98),  "luma_gamma": 1.00, "sat_mult": 1.00},
    {"tint_rgb": (176, 118, 84),  "luma_gamma": 0.97, "sat_mult": 1.05},
    {"tint_rgb": (136, 108, 104), "luma_gamma": 1.08, "sat_mult": 0.92},
    {"tint_rgb": (152, 96, 78),   "luma_gamma": 1.04, "sat_mult": 1.02},
]


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out-dir", type=str, default=str(HERE / "staged_nb"))
    parser.add_argument("--beasts-only", action="store_true", help="Rebuild only solo beasts brush + icons.")
    args = parser.parse_args()

    out_root = Path(args.out_dir).resolve()
    assert "integration" not in out_root.as_posix().lower()
    MASTERS_DIR.mkdir(parents=True, exist_ok=True)
    out_root.mkdir(parents=True, exist_ok=True)

    all_mounts, all_wrecks, cells_by_mount, processed_mounts = {}, {}, {}, []
    ic_dir = out_root / "gfx/ui/items/mounts"
    ic_dir.mkdir(parents=True, exist_ok=True)

    for mid, bd in ([] if args.beasts_only else P434_MOUNT_SPECS.items()):
        fp, sp = MASTERS_DIR / bd["folded"], MASTERS_DIR / bd["spread"]
        if not fp.is_file() or not sp.is_file():
            continue
        res = NB.process_complete_mount_species(mid, fp, sp, bd["cfg"], bd["grades"])
        all_mounts.update(res["mount_sprites"])
        all_wrecks.update(res["wreck_sprites"])
        cells_by_mount[mid] = res["camp_cells"]
        for ic_nm, ic_im in res["icons_70"].items():
            ic_im.save(ic_dir / ic_nm, optimize=True)
        processed_mounts.append(mid)

    atlases = {}
    if all_mounts:
        atlases["mounts"] = NB.write_packed_brush_and_png(all_mounts, out_root, "pale_mounts_bats_endgame.brush", "gfx/pale_mounts_bats_endgame.png")
        atlases["wrecks"] = NB.write_packed_brush_and_png(all_wrecks, out_root, "pale_mounts_bats_endgame_wrecks.brush", "gfx/pale_mounts_bats_endgame_wrecks.png")

    # Flamewing Boss (`bp_flamewing_wyvern_boss` P1 + P2 = 72 brushes)
    beast_sprites = {}
    processed_beasts = []
    fw_f = MASTERS_DIR / "master_flamewing_boss_p1_folded.png"
    fw_s1 = MASTERS_DIR / "master_flamewing_boss_p1_spread.png"
    fw_s2 = MASTERS_DIR / "master_flamewing_boss_p2_spread.png"
    if fw_f.is_file() and fw_s1.is_file() and fw_s2.is_file():
        fw_cfg = {
            "default_chroma": "green",
            "socket_scale": 1.29,
            "socket_oy": 4.0,
            "inset_x": 4.90,
            "h_rim": 12.0,
            **ADULT_WYVERN_GEOM,
            # #261: SizeClass 11 boss (~271 / `_air` ~297 px) towers cleanly above S9 `wild_wyvern` (~260 px)
            "A_m_1024": 304.0,
            "x_orig_left_1024": 292.0,
            "folded_canvas_wh": (304, 206),
            "spread_canvas_wh": (332, 236),
        }
        fw_res = NB.process_flamewing_boss_solo_flyer(fw_f, fw_s1, fw_s2, fw_cfg, FLAMEWING_BOSS_GRADES)
        beast_sprites.update(fw_res["sprites"])
        or_dir = out_root / "gfx/ui/orientation"
        or_dir.mkdir(parents=True, exist_ok=True)
        for onm, oim in fw_res["orientation_pngs"].items():
            oim.save(or_dir / onm, optimize=True)
        processed_beasts.append("bp_flamewing_wyvern_boss (P1+P2 72 brushes)")

    solo_audit = {}
    or_dir = out_root / "gfx/ui/orientation"
    pet_dir = out_root / "gfx/ui/items/companions"
    or_dir.mkdir(parents=True, exist_ok=True)
    pet_dir.mkdir(parents=True, exist_ok=True)
    for bid, sd in SOLO_SPECS.items():
        fp, sp = MASTERS_DIR / sd["folded"], MASTERS_DIR / sd["spread"]
        if not fp.is_file() or not sp.is_file():
            continue
        sres = NB.process_complete_solo_flyer(bid, fp, sp, sd["cfg"], sd["grades"])
        beast_sprites.update(sres["sprites"])
        for onm, oim in sres["orientation_pngs"].items():
            oim.save(or_dir / onm, optimize=True)
        for pnm, pim in sres["pet_icons_70"].items():
            pim.save(pet_dir / pnm, optimize=True)
        processed_beasts.append(bid)
        solo_audit[bid] = sres["audit"]

    if beast_sprites:
        atlases["beasts"] = NB.write_packed_brush_and_png(beast_sprites, out_root, "pale_dark_endgame_beasts.brush", "gfx/pale_dark_endgame_beasts.png")

    # Schema parity vs integrated atlases (read-only)
    schema = {}
    for bn, sprites_d in (("pale_mounts_bats_endgame.brush", all_mounts), ("pale_dark_endgame_beasts.brush", beast_sprites)):
        ip = ROOT / r"mod_src\integration\pale_sovereign\brushes" / bn
        if ip.is_file() and sprites_d:
            _, _, itbl = C.parse_brush_verify(ip.read_bytes(), check_uv_overlap=False)
            schema[bn] = {"staged": len(sprites_d), "integrated": len(itbl), "missing": sorted(set(itbl) - set(sprites_d))[:12], "extra": sorted(set(sprites_d) - set(itbl))[:12]}

    camp_written = NB.assemble_family_camp_sheets("giant_bat", BAT_SORTED_IDS, cells_by_mount, out_root)

    loading_metrics = {}
    if not args.beasts_only:
        for m_fn, out_fn in [
            ("master_loading_night_swarms.png", "pale_flight_battle_night_swarms.jpg"),
            ("master_loading_flamewing_boss.png", "pale_flight_battle_flamewing_boss.jpg"),
        ]:
            lp = MASTERS_DIR / m_fn
            if lp.is_file():
                loading_metrics[out_fn] = NB.calibrate_2k_loading_jpg(lp, out_root / "gfx/ui/screens" / out_fn)

    aud_p = out_root / "nb_repack_audit.json"
    if args.beasts_only and aud_p.is_file():
        prev = json.loads(aud_p.read_text(encoding="utf-8"))
        prev["processed_beasts"] = processed_beasts
        prev["solo_audit"] = solo_audit
        prev.setdefault("atlases", {})["beasts"] = atlases.get("beasts")
        aud_p.write_text(json.dumps(prev, indent=2), encoding="utf-8")
        print(json.dumps({"beasts_only": True, "processed_beasts": processed_beasts, "beasts_atlas": atlases.get("beasts")}, indent=2))
        return

    report = {
        "shard": "flight_p4_34",
        "processed_mounts": processed_mounts,
        "processed_beasts": processed_beasts,
        "pending_mounts": [k for k in P434_MOUNT_SPECS if k not in processed_mounts],
        "atlases": atlases,
        "camp_sheets": camp_written,
        "loading_1080p_metrics": loading_metrics,
        "solo_audit": solo_audit,
        "schema_parity": schema,
    }
    (out_root / "nb_repack_audit.json").write_text(json.dumps(report, indent=2), encoding="utf-8")
    print(json.dumps({"processed_mounts": processed_mounts, "processed_beasts": processed_beasts, "atlases": atlases, "camp_sheets": camp_written, "loading_1080p_metrics": loading_metrics, "schema_parity": schema}, indent=2))


if __name__ == "__main__":
    main()
