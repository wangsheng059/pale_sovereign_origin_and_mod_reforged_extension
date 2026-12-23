"""
Pale Sovereign Cavalry System v4 (3/4 Dual-Eye Overhaul) - 281 base brushes and 46 tack brushes across 4 atlases (327 total):
  1) brushes/pale_mounts.brush + gfx/pale_mounts_atlas.png (166 brushes):
       - All 37 mounts (8 families incl. upright coiled Serpents) x 4 layers (back, saddle, front, inj) = 148
       - Bespoke Hexwraith 3/4 spectral_warhorse x 3 layers = 3
       - All 15 legless ground wreck decals (7 living + 8 undead; unicorn excluded) = 15
  2) brushes/pale_mounts_armors.brush + gfx/pale_mounts_armors_atlas.png (100 brushes):
       - All 16 mount armors extracted from pixel-locked hand-painted 3/4 v4 masters x intact/damaged x back/front
         + 3 cross-family beast armors individually conformed to wolf, hyena, and hellhound!
  3) brushes/pale_mounts_spectral.brush + gfx/pale_mounts_spectral_atlas.png (15 brushes):
       - Warhammer 3 Hexwraiths Spectral Knight 5 bodies (01..05) x 10 heads (01..10)
  4) brushes/pale_mounts_tack.brush + gfx/pale_mounts_tack_atlas.png (46 brushes):
       - 38 calibrated v4 saddles/reins + 8 conditional rein hands
  5) Camp UI upright transparent previews: gfx/ui/mounts/preview/*.png + riding_layers.png + riding_tack.png + manifest.json
  6) Full visual review contact sheets:
       - phase2_sheet_all_mounts.png
       - phase2_sheet_all_armors.png
       - phase2_sheet_spectral_knights_5x10.png
       - riding_equipment.png
       - sample_sheet_mounts_layers.png
       - sample_sheet_riders_alignment.png
"""

import argparse
import json
import os
import zipfile
import numpy as np
from PIL import Image, ImageDraw

import p3_core as C
import p3_variants as V
import p3_spectral as SK
import p3_seating as Seating

H, W = 1024, 1024

# Per-mount single-pass tier scale matching mounts_visuals.nut MountTierScale (§3.1)
TIER_SCALES = {
    "nag": 0.952, "bone_nag": 0.952,
    "warhorse": 1.000, "bone_warhorse": 1.000, "spectral_warhorse": 1.000,
    "rotten_warhorse": 1.010, "unicorn": 1.016,
    "knight_warhorse": 1.032, "sanctum_warhorse": 1.032,
    "hellfire_destrier": 1.048, "nightmare": 1.048,
    "camel": 1.000, "bone_camel": 1.000, "war_camel": 1.032, "bone_war_camel": 1.032,
    "dire_mount_wolf": 0.983, "rotten_wolf": 0.983,
    "tamed_direwolf": 1.000, "undead_direwolf": 1.000,
    "frenzied_direwolf": 1.012, "frenzied_hellwolf": 1.012, "hellwolf_king": 1.017,
    "tamed_hyena": 0.983, "rotten_hyena": 0.983,
    "frenzied_hyena": 1.000, "frenzied_rotten_hyena": 1.008,
    "war_boar": 1.000, "rotten_boar": 1.000,
    "ironmane_boar": 1.032, "ironmane_rotten_boar": 1.032,
    "spider": 1.000, "rotten_spider": 1.000,
    "venomfang_spider": 1.033, "undead_spider": 1.033,
    "hellhound": 1.000,
    "serpent_mount": 0.976, "necroserpent": 1.000, "gilded_necroserpent": 1.024,
}


def split_mount_4layers(rgba_1024, family, blood_style, spill_mode):
    """Split a 1024x1024 warped v4 3/4 mount into back, saddle, front, and injury layers."""
    if family == "serpent":
        seam_pts = [
            (268, 520), (296, 480), (324, 444), (355, 452),
            (392, 475), (432, 488), (470, 486), (502, 466), (532, 434),
        ]
        front_poly = [
            (532, 434), (545, 360), (508, 280), (525, 165), (660, 85), (1008, 85),
            (1008, 880), (465, 880), (405, 755), (335, 665), (268, 585),
        ] + seam_pts
        saddle_poly = [
            (252, 515), (295, 378), (390, 368), (468, 388), (528, 362),
            (552, 435), (522, 600), (425, 685), (242, 650),
        ]
        back_poly = [(55, 380), (340, 380), (395, 485), (535, 485), (535, 880), (55, 880)]
        wounds = [
            {"kind": "slash", "pts": [(612, 290), (674, 336), (728, 372)], "w": 13},
            {"kind": "slash", "pts": [(556, 610), (620, 655), (682, 688)], "w": 13},
            {"kind": "slash", "pts": [(635, 475), (696, 518)], "w": 10},
            {"kind": "drip", "x": 674, "y": 342, "len": 56, "w": 7},
            {"kind": "drip", "x": 625, "y": 660, "len": 48, "w": 6},
            {"kind": "splatter", "x": 635, "y": 510, "rx": 22, "ry": 14},
        ]
    elif family == "spider":
        seam_pts = [(392, 502), (432, 486), (476, 480), (512, 466), (542, 444)]
        front_poly = [
            (542, 444), (558, 365), (618, 300), (745, 300), (1012, 300),
            (1012, 875), (455, 875), (412, 725), (382, 610), (390, 502),
        ] + seam_pts
        saddle_poly = [
            (265, 460), (312, 348), (412, 345), (485, 392), (552, 345),
            (576, 455), (538, 655), (412, 700), (265, 650),
        ]
        back_poly = [(25, 310), (345, 310), (395, 470), (545, 470), (545, 875), (25, 875)]
        wounds = [
            {"kind": "slash", "pts": [(568, 612), (628, 658), (684, 688)], "w": 13},
            {"kind": "slash", "pts": [(595, 668), (648, 704), (690, 722)], "w": 10},
            {"kind": "slash", "pts": [(645, 425), (695, 462)], "w": 10},
            {"kind": "drip", "x": 630, "y": 665, "len": 56, "w": 7},
            {"kind": "splatter", "x": 612, "y": 640, "rx": 20, "ry": 13},
        ]
    elif family in ("horse", "camel"):
        # Shared golden v4 saddle silhouette for horse (incl. spectral) & camel
        seam_pts = [
            (248, 520), (275, 488), (300, 456), (324, 444), (355, 452),
            (392, 475), (432, 488), (470, 486), (500, 466), (524, 434),
        ]
        front_poly = [
            (524, 434), (546, 355), (605, 225), (735, 20), (1012, 20),
            (1012, 885), (450, 885), (390, 745), (325, 660), (268, 585),
        ] + seam_pts
        saddle_poly = [
            (268, 515), (305, 385), (385, 365), (465, 385), (525, 352),
            (548, 430), (520, 560), (430, 655), (275, 645),
        ]
        back_poly = [(30, 340), (335, 340), (385, 480), (525, 480), (525, 885), (30, 885)]
        wounds = [
            {"kind": "slash", "pts": [(548, 638), (608, 682), (664, 712)], "w": 13},
            {"kind": "slash", "pts": [(574, 692), (624, 728), (668, 746)], "w": 10},
            {"kind": "slash", "pts": [(645, 445), (695, 488), (728, 518)], "w": 10},
            {"kind": "drip", "x": 612, "y": 688, "len": 60, "w": 7},
            {"kind": "drip", "x": 654, "y": 712, "len": 46, "w": 6},
            {"kind": "splatter", "x": 595, "y": 668, "rx": 21, "ry": 13},
        ]
    else:
        # Low-slung v4 beast families: wolf, hyena, boar, hellhound (all share exact saddle x=295..535, y=355..665!)
        seam_pts = [(378, 512), (418, 496), (462, 488), (496, 474), (522, 444)]
        front_poly = [
            (522, 444), (540, 365), (608, 250), (745, 225), (1012, 225),
            (1012, 860), (448, 860), (402, 735), (376, 615), (378, 512),
        ] + seam_pts
        saddle_poly = [
            (265, 515), (302, 385), (385, 365), (465, 388), (522, 355),
            (545, 435), (518, 560), (425, 650), (270, 642),
        ]
        back_poly = [(30, 340), (335, 340), (385, 480), (525, 480), (525, 860), (30, 860)]
        wounds = [
            {"kind": "slash", "pts": [(548, 622), (608, 668), (664, 698)], "w": 13},
            {"kind": "slash", "pts": [(574, 678), (624, 712), (668, 730)], "w": 10},
            {"kind": "slash", "pts": [(642, 468), (692, 508)], "w": 10},
            {"kind": "drip", "x": 612, "y": 675, "len": 58, "w": 7},
            {"kind": "drip", "x": 654, "y": 698, "len": 44, "w": 6},
            {"kind": "splatter", "x": 595, "y": 652, "rx": 20, "ry": 13},
        ]

    front_m = C.soft_mask(C.poly_mask((H, W), front_poly), blur_r=1.8)
    front = C.apply_mask(rgba_1024, front_m)
    front = C.add_ink_seam(front, seam_pts, width=5)
    if family in ("horse", "camel", "serpent"):
        edge = seam_pts[1:]
        for dy, width, rgb in [(10, 24, (32, 21, 16)), (9, 14, (88, 54, 33)), (5, 5, (164, 111, 69))]:
            front = C.add_ink_seam(front, [(x, y + dy) for x, y in edge], width, (*rgb, 245))
        if family == "serpent":
            tacks = [(316, 456), (486, 488)]
        else:
            tacks = [(302, 464), (478, 488)]
        for x, y in tacks:
            front = C.add_ink_seam(front, [(x - 4, y), (x + 4, y)], 9, (209, 165, 91, 245))

    saddle_m = C.soft_mask(C.poly_mask((H, W), saddle_poly), blur_r=1.6)
    saddle_only_m = np.clip(saddle_m * (1.0 - front_m), 0.0, 1.0)
    saddle_only_m[saddle_only_m < 0.08] = 0.0
    saddle = C.apply_mask(rgba_1024, saddle_only_m)

    back_m = C.soft_mask(C.poly_mask((H, W), back_poly), blur_r=2.0)
    back = C.apply_mask(rgba_1024, back_m)

    inj = C.paint_mount_injury_layer(front, wounds, blood_style=blood_style)
    return back, saddle, front, inj


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--refit-heads", action="store_true",
                        help="No-op compatibility flag retained for CLI stability (v4 uses native 3/4 masters).")
    parser.add_argument("--finish-post", action="store_true",
                        help="Reuse already-verified .brush atlases on disk and run icons (10b), Seating/horn tack, and review sheets (11).")
    args = parser.parse_args()
    sock = C.measure_socket_pedestal()
    print(f"0) Measured real vanilla bust_base_player: cx={sock['cx']:.2f} A={sock['A']:.2f} Y_ends={sock['Y_ends']:.2f} dY={sock['dY']:.2f}")

    # New v4 target pedestal cups for all 8 families (single-pass calibrated to §3.1 & mounts_visuals.nut v5!)
    cups = {
        "horse":     C.compute_cup_params(sock, socket_scale=1.26, socket_oy=4.0, inset_x=4.80, h_rim=11.8),
        "camel":     C.compute_cup_params(sock, socket_scale=1.25, socket_oy=4.0, inset_x=4.80, h_rim=11.7),
        "serpent":   C.compute_cup_params(sock, socket_scale=1.28, socket_oy=4.0, inset_x=4.85, h_rim=11.9),
        "boar":      C.compute_cup_params(sock, socket_scale=1.24, socket_oy=4.0, inset_x=4.75, h_rim=11.6),
        "hellhound": C.compute_cup_params(sock, socket_scale=1.24, socket_oy=4.0, inset_x=4.75, h_rim=11.6),
        "wolf":      C.compute_cup_params(sock, socket_scale=1.20, socket_oy=4.0, inset_x=4.68, h_rim=11.4),
        "spider":    C.compute_cup_params(sock, socket_scale=1.20, socket_oy=4.0, inset_x=4.68, h_rim=11.4),
        "hyena":     C.compute_cup_params(sock, socket_scale=1.18, socket_oy=4.0, inset_x=4.65, h_rim=11.3),
    }

    V4 = C.MASTERS_V4_DIR
    if args.finish_post:
        print("1-10) [--finish-post] Loading 7 verified .brush atlases from disk (skipping master re-key)...")
        parsed_all = {}
        atlas_map = {}
        for apath, bpath in [
            (C.ATLAS_MOUNTS,    C.BRUSH_MOUNTS),
            (C.ATLAS_MOUNTS_V1, C.BRUSH_MOUNTS_V1),
            (C.ATLAS_MOUNTS_V2, C.BRUSH_MOUNTS_V2),
            (C.ATLAS_MOUNTS_V3, C.BRUSH_MOUNTS_V3),
            (C.ATLAS_WRECKS,    C.BRUSH_WRECKS),
            (C.ATLAS_ARMORS,    C.BRUSH_ARMORS),
            (C.ATLAS_SPECTRAL,  C.BRUSH_SPECTRAL),
        ]:
            with open(bpath, "rb") as f:
                _, _, parsed = C.parse_brush_verify(f.read())
            atl_im = Image.open(apath).convert("RGBA")
            for bn, ent in parsed.items():
                parsed_all[bn] = ent
                atlas_map[bn] = atl_im
        assert len(parsed_all) == 875, f"Expected 875 brushes on disk, got {len(parsed_all)}"
        print("10b) Exporting 112 crisp left-facing 70x70 variant icons (37 x v1..v3 + refreshed unicorn v0)...")
        export_variant_icons_from_atlases(atlas_map, parsed_all)
        # Compute protruding golden unicorn horn aligned identically to pale_mount_front_unicorn!
        WH_CX, WH_A, WH_Y0 = 420.0, 316.0, 845.0
        WH_SC = cups["horse"]["A_cup"] / WH_A
        WH_DY = cups["horse"]["dY_c"] / WH_SC
        wh_raw = C.remove_small_components(C.chroma_key_master(os.path.join(V4, "master_warhorse_bare_v4.png"), mode="green"), min_area=400, alpha_thresh=14)
        uni_raw = C.remove_small_components(C.chroma_key_master(os.path.join(V4, "master_unicorn_v4.png"), mode="green"), min_area=400, alpha_thresh=14)
        wf_horse = C.compute_mount_warp_field(wh_raw, {
            "cx_m": WH_CX, "A_m": WH_A, "Y_bot0_m": WH_Y0, "dY_m": WH_DY,
            "x_lock_left": 510.0, "x_orig_right": 792.0, "x_new_right": WH_CX + WH_A - 4.0,
            "chest_lock_x": [0, 510, 640, 740, 1024], "chest_lock_y": [540, 540, 585, 615, 630], "chest_ramp_y": 72.0,
            "x_lock_right_leftside": 250.0, "x_orig_left": 74.0, "x_new_left": WH_CX - WH_A + 3.0,
            "y_left_lock": 610.0, "left_ramp_y": 75.0,
            "vlock_x": [0, 260, 470, 650, 1024], "vlock_y": [555, 570, 630, 665, 675],
            "bot_sigma": 22.0,
            "side_clip_y": WH_Y0 - WH_DY - 2.0, "side_trim_max_x": WH_CX + WH_A + 75.0,
        })
        uni_warped = C.apply_mount_warp(uni_raw, wf_horse, "green")
        uni_horn_1024 = V.extract_unicorn_horn_v4(uni_warped)
        uni_horn_sprite = C.master_to_bb_sprite(uni_horn_1024, (WH_CX, WH_Y0), (cups["horse"]["cx_s"], cups["horse"]["y_bot0"]), WH_SC, canvas_wh=(160, 152), spill_mode="green")
        Seating.build(unicorn_horn_sprite=uni_horn_sprite)
        _, _, tack = C.parse_brush_verify(Seating.BRUSH.read_bytes())
        tack_image = Image.open(Seating.ATLAS).convert("RGBA")
        parsed_all.update(tack)
        atlas_map.update({k: tack_image for k in tack})
        print("11) Rendering HD visual review contact sheets (legacy + all 151 variants + unicorn/icons/wrecks)...")
        render_phase2_sheet_all_mounts(atlas_map, parsed_all, sock, cups)
        render_phase2_sheet_all_armors(atlas_map, parsed_all, sock, cups)
        render_phase2_sheet_spectral_knights(atlas_map, parsed_all, sock, cups)
        render_legacy_sample_sheets(atlas_map, parsed_all, sock, cups)
        render_all_151_variants_review_sheets(atlas_map, parsed_all, sock, cups)
        print("COMPLETE [--finish-post]: 921 v4 3/4 brushes verified across 8 atlases, 151 variants + 144 wrecks + 112 icons + 10 review sheets saved!")
        return

    print("1) Chroma-keying all 32 HD v4 3/4 masters (global pixelwise HSV + color-excess, green & magenta)...")
    raw = {
        # Mount masters (16)
        "wh_bare":              C.chroma_key_master(os.path.join(V4, "master_warhorse_bare_v4.png"), mode="green"),
        "bone_wh":              C.chroma_key_master(os.path.join(V4, "master_bone_warhorse_v4.png"), mode="green"),
        "hellfire":             C.chroma_key_master(os.path.join(V4, "master_hellfire_destrier_v4.png"), mode="green"),
        "unicorn":              C.chroma_key_master(os.path.join(V4, "master_unicorn_v4.png"), mode="green"),
        "nightmare":            C.chroma_key_master(os.path.join(V4, "master_nightmare_v4.png"), mode="green"),
        "spec_wh":              C.chroma_key_master(os.path.join(V4, "master_spectral_warhorse_v4.png"), mode="magenta"),
        "wolf":                 C.chroma_key_master(os.path.join(V4, "master_wolf_bare_v4.png"), mode="green"),
        "hyena":                C.chroma_key_master(os.path.join(V4, "master_hyena_bare_v4.png"), mode="green"),
        "boar":                 C.chroma_key_master(os.path.join(V4, "master_boar_bare_v4.png"), mode="green"),
        "camel":                C.chroma_key_master(os.path.join(V4, "master_camel_bare_v4.png"), mode="green"),
        "bone_camel":           C.chroma_key_master(os.path.join(V4, "master_bone_camel_v4.png"), mode="green"),
        "spider":               C.chroma_key_master(os.path.join(V4, "master_spider_bare_v4.png"), mode="green"),
        "hellhound":            C.chroma_key_master(os.path.join(V4, "master_hellhound_bare_v4.png"), mode="green"),
        "serpent_mount":        C.chroma_key_master(os.path.join(V4, "master_serpent_mount_v4.png"), mode="green"),
        "necroserpent":         C.chroma_key_master(os.path.join(V4, "master_necroserpent_v4.png"), mode="green"),
        "gilded_necroserpent":  C.chroma_key_master(os.path.join(V4, "master_gilded_necroserpent_v4.png"), mode="green"),
        # Armor masters (16)
        "arm_linen":            C.chroma_key_master(os.path.join(V4, "master_horse_armor_linen_v4.png"), mode="green"),
        "arm_mail":             C.chroma_key_master(os.path.join(V4, "master_horse_armor_mail_v4.png"), mode="green"),
        "arm_knight":           C.chroma_key_master(os.path.join(V4, "master_horse_armor_knight_v4.png"), mode="green"),
        "arm_blessed":          C.chroma_key_master(os.path.join(V4, "master_horse_armor_blessed_v4.png"), mode="green"),
        "arm_bone":             C.chroma_key_master(os.path.join(V4, "master_horse_armor_bone_v4.png"), mode="green"),
        "arm_nether_iron":      C.chroma_key_master(os.path.join(V4, "master_horse_armor_nether_iron_v4.png"), mode="green"),
        "arm_leather_beast":    C.chroma_key_master(os.path.join(V4, "master_beast_armor_leather_v4.png"), mode="green"),
        "arm_spiked_beast":     C.chroma_key_master(os.path.join(V4, "master_beast_armor_spiked_v4.png"), mode="green"),
        "arm_bone_beast":       C.chroma_key_master(os.path.join(V4, "master_beast_armor_bone_v4.png"), mode="green"),
        "arm_crude_boar":       C.chroma_key_master(os.path.join(V4, "master_boar_armor_crude_v4.png"), mode="green"),
        "arm_ironmane_boar":    C.chroma_key_master(os.path.join(V4, "master_boar_armor_ironmane_v4.png"), mode="green"),
        "arm_carpet_camel":     C.chroma_key_master(os.path.join(V4, "master_camel_armor_carpet_v4.png"), mode="green"),
        "arm_scale_camel":      C.chroma_key_master(os.path.join(V4, "master_camel_armor_scale_v4.png"), mode="green"),
        "arm_spider_carapace":  C.chroma_key_master(os.path.join(V4, "master_spider_armor_carapace_v4.png"), mode="green"),
        "arm_bone_serpent":     C.chroma_key_master(os.path.join(V4, "master_serpent_armor_bone_scale_v4.png"), mode="green"),
        "arm_nether_serpent":   C.chroma_key_master(os.path.join(V4, "master_serpent_armor_nether_gold_v4.png"), mode="green"),
    }
    # Strip any 1-3 px isolated dust specks outside main silhouettes on all 32 keyed masters!
    for rk in list(raw.keys()):
        raw[rk] = C.remove_small_components(raw[rk], min_area=400, alpha_thresh=14)

    print("1b) Chroma-keying all 24 pixel-locked family variant masters (8 families x 3 variants)...")
    var_files = {
        "warhorse_1": "master_warhorse_v4_var1.png",
        "warhorse_2": "master_warhorse_v4_var2.png",
        "warhorse_3": "master_warhorse_v4_var3.png",
        "camel_1":    "master_camel_v4_var1.png",
        "camel_2":    "master_camel_v4_var2.png",
        "camel_3":    "master_camel_v4_var3.png",
        "wolf_1":     "master_wolf_v4_var1.png",
        "wolf_2":     "master_wolf_v4_var2.png",
        "wolf_3":     "master_wolf_v4_var3.png",
        "hyena_1":    "master_hyena_v4_var1.png",
        "hyena_2":    "master_hyena_v4_var2.png",
        "hyena_3":    "master_hyena_v4_var3.png",
        "boar_1":     "master_boar_v4_var1.png",
        "boar_2":     "master_boar_v4_var2.png",
        "boar_3":     "master_boar_v4_var3.png",
        "spider_1":   "master_spider_v4_var1.png",
        "spider_2":   "master_spider_v4_var2.png",
        "spider_3":   "master_spider_v4_var3.png",
        "hellhound_1": "master_hellhound_v4_var1.png",
        "hellhound_2": "master_hellhound_v4_var2.png",
        "hellhound_3": "master_hellhound_v4_var3.png",
        "serpent_1":  "master_serpent_mount_v4_var1.png",
        "serpent_2":  "master_serpent_mount_v4_var2.png",
        "serpent_3":  "master_serpent_mount_v4_var3.png",
    }
    var_raw = {}
    for vk, vfn in var_files.items():
        var_raw[vk] = C.remove_small_components(C.chroma_key_master(os.path.join(V4, vfn), mode="green"), min_area=400, alpha_thresh=14)

    print("2) Computing upper-body-locked monotonic 2D warps onto exact v4 pedestal cups for all 8 families...")
    fam_geom = {}
    wfs = {}

    # A) Horse family (living & heavy horses + pixel-locked spectral_warhorse!)
    WH_CX, WH_A, WH_Y0 = 420.0, 316.0, 845.0
    WH_SC = cups["horse"]["A_cup"] / WH_A
    WH_DY = cups["horse"]["dY_c"] / WH_SC
    wfs["horse"] = C.compute_mount_warp_field(raw["wh_bare"], {
        "cx_m": WH_CX, "A_m": WH_A, "Y_bot0_m": WH_Y0, "dY_m": WH_DY,
        "x_lock_left": 510.0, "x_orig_right": 792.0, "x_new_right": WH_CX + WH_A - 4.0,
        "chest_lock_x": [0, 510, 640, 740, 1024], "chest_lock_y": [540, 540, 585, 615, 630], "chest_ramp_y": 72.0,
        "x_lock_right_leftside": 250.0, "x_orig_left": 74.0, "x_new_left": WH_CX - WH_A + 3.0,
        "y_left_lock": 610.0, "left_ramp_y": 75.0,
        "vlock_x": [0, 260, 470, 650, 1024], "vlock_y": [555, 570, 630, 665, 675],
        "bot_sigma": 22.0,
        "side_clip_y": WH_Y0 - WH_DY - 2.0, "side_trim_max_x": WH_CX + WH_A + 75.0,
    })
    # Dedicated skeletal-horse lower envelope sharing EXACT same anchor/scale/upper body (0 px shift on skull/saddle!)
    wfs["horse_skel"] = C.compute_mount_warp_field(raw["bone_wh"], {
        "cx_m": WH_CX, "A_m": WH_A, "Y_bot0_m": WH_Y0, "dY_m": WH_DY,
        "x_lock_left": 510.0, "x_orig_right": 792.0, "x_new_right": WH_CX + WH_A - 4.0,
        "chest_lock_x": [0, 510, 640, 740, 1024], "chest_lock_y": [540, 540, 585, 615, 630], "chest_ramp_y": 72.0,
        "x_lock_right_leftside": 250.0, "x_orig_left": 86.0, "x_new_left": WH_CX - WH_A + 3.0,
        "y_left_lock": 560.0, "left_ramp_y": 75.0,
        "vlock_x": [0, 220, 450, 650, 1024], "vlock_y": [500, 545, 625, 665, 675],
        "bot_sigma": 26.0,
        "side_clip_y": WH_Y0 - WH_DY - 2.0, "side_trim_max_x": WH_CX + WH_A + 75.0,
    })
    fam_geom["horse"] = {"anchor_m": (WH_CX, WH_Y0), "anchor_bb": (cups["horse"]["cx_s"], cups["horse"]["y_bot0"]), "scale": WH_SC, "canvas": (160, 152)}

    # B) Wolf family warp (1.20 cup)
    WF_CX, WF_A, WF_Y0 = 428.0, 342.0, 824.0
    WF_SC = cups["wolf"]["A_cup"] / WF_A
    WF_DY = cups["wolf"]["dY_c"] / WF_SC
    wfs["wolf"] = C.compute_mount_warp_field(raw["wolf"], {
        "cx_m": WF_CX, "A_m": WF_A, "Y_bot0_m": WF_Y0, "dY_m": WF_DY,
        "x_lock_left": 525.0, "x_orig_right": 792.0, "x_new_right": WF_CX + WF_A - 5.0,
        "chest_lock_x": [0, 525, 660, 760, 1024], "chest_lock_y": [565, 565, 605, 635, 650], "chest_ramp_y": 65.0,
        "x_lock_right_leftside": 240.0, "x_orig_left": 64.0, "x_new_left": WF_CX - WF_A + 4.0,
        "y_left_lock": 575.0, "left_ramp_y": 72.0,
        "vlock_x": [0, 250, 460, 650, 1024], "vlock_y": [555, 570, 625, 665, 675],
        "bot_sigma": 20.0,
        "side_clip_y": WF_Y0 - WF_DY - 2.0, "side_trim_max_x": WF_CX + WF_A + 65.0,
    })
    fam_geom["wolf"] = {"anchor_m": (WF_CX, WF_Y0), "anchor_bb": (cups["wolf"]["cx_s"], cups["wolf"]["y_bot0"]), "scale": WF_SC, "canvas": (152, 148)}

    # C) Hyena family warp (1.18 cup — clearly smaller than horse)
    HY_CX, HY_A, HY_Y0 = 428.0, 342.0, 824.0
    HY_SC = cups["hyena"]["A_cup"] / HY_A
    HY_DY = cups["hyena"]["dY_c"] / HY_SC
    wfs["hyena"] = C.compute_mount_warp_field(raw["hyena"], {
        "cx_m": HY_CX, "A_m": HY_A, "Y_bot0_m": HY_Y0, "dY_m": HY_DY,
        "x_lock_left": 525.0, "x_orig_right": 792.0, "x_new_right": HY_CX + HY_A - 5.0,
        "chest_lock_x": [0, 525, 660, 760, 1024], "chest_lock_y": [565, 565, 605, 635, 650], "chest_ramp_y": 65.0,
        "x_lock_right_leftside": 240.0, "x_orig_left": 70.0, "x_new_left": HY_CX - HY_A + 4.0,
        "y_left_lock": 575.0, "left_ramp_y": 72.0,
        "vlock_x": [0, 250, 460, 650, 1024], "vlock_y": [555, 570, 625, 665, 675],
        "bot_sigma": 20.0,
        "side_clip_y": HY_Y0 - HY_DY - 2.0, "side_trim_max_x": HY_CX + HY_A + 65.0,
    })
    fam_geom["hyena"] = {"anchor_m": (HY_CX, HY_Y0), "anchor_bb": (cups["hyena"]["cx_s"], cups["hyena"]["y_bot0"]), "scale": HY_SC, "canvas": (150, 148)}

    # D) Boar family warp (1.24 cup — stocky and stout, not tall)
    BR_CX, BR_A, BR_Y0 = 432.0, 346.0, 824.0
    BR_SC = cups["boar"]["A_cup"] / BR_A
    BR_DY = cups["boar"]["dY_c"] / BR_SC
    wfs["boar"] = C.compute_mount_warp_field(raw["boar"], {
        "cx_m": BR_CX, "A_m": BR_A, "Y_bot0_m": BR_Y0, "dY_m": BR_DY,
        "x_lock_left": 525.0, "x_orig_right": 798.0, "x_new_right": BR_CX + BR_A - 5.0,
        "chest_lock_x": [0, 525, 660, 770, 1024], "chest_lock_y": [575, 575, 615, 645, 660], "chest_ramp_y": 65.0,
        "x_lock_right_leftside": 240.0, "x_orig_left": 66.0, "x_new_left": BR_CX - BR_A + 4.0,
        "y_left_lock": 575.0, "left_ramp_y": 72.0,
        "vlock_x": [0, 250, 460, 650, 1024], "vlock_y": [555, 570, 625, 665, 675],
        "bot_sigma": 20.0,
        "side_clip_y": BR_Y0 - BR_DY - 2.0, "side_trim_max_x": BR_CX + BR_A + 26.0,
    })
    fam_geom["boar"] = {"anchor_m": (BR_CX, BR_Y0), "anchor_bb": (cups["boar"]["cx_s"], cups["boar"]["y_bot0"]), "scale": BR_SC, "canvas": (156, 148)}

    # E) Camel family warp (1.25 cup — living + skeletal sharing exact upper rig!)
    CM_CX, CM_A, CM_Y0 = 422.0, 320.0, 845.0
    CM_SC = cups["camel"]["A_cup"] / CM_A
    CM_DY = cups["camel"]["dY_c"] / CM_SC
    wfs["camel"] = C.compute_mount_warp_field(raw["camel"], {
        "cx_m": CM_CX, "A_m": CM_A, "Y_bot0_m": CM_Y0, "dY_m": CM_DY,
        "x_lock_left": 515.0, "x_orig_right": 792.0, "x_new_right": CM_CX + CM_A - 4.0,
        "chest_lock_x": [0, 515, 645, 745, 1024], "chest_lock_y": [545, 545, 590, 620, 635], "chest_ramp_y": 72.0,
        "x_lock_right_leftside": 250.0, "x_orig_left": 92.0, "x_new_left": CM_CX - CM_A + 3.0,
        "y_left_lock": 615.0, "left_ramp_y": 75.0,
        "vlock_x": [0, 260, 470, 650, 1024], "vlock_y": [555, 570, 630, 665, 675],
        "bot_sigma": 22.0,
        "side_clip_y": CM_Y0 - CM_DY - 2.0, "side_trim_max_x": CM_CX + CM_A + 75.0,
    })
    wfs["camel_skel"] = C.compute_mount_warp_field(raw["bone_camel"], {
        "cx_m": CM_CX, "A_m": CM_A, "Y_bot0_m": CM_Y0, "dY_m": CM_DY,
        "x_lock_left": 515.0, "x_orig_right": 786.0, "x_new_right": CM_CX + CM_A - 4.0,
        "chest_lock_x": [0, 515, 645, 745, 1024], "chest_lock_y": [545, 545, 590, 620, 635], "chest_ramp_y": 72.0,
        "x_lock_right_leftside": 250.0, "x_orig_left": 95.0, "x_new_left": CM_CX - CM_A + 3.0,
        "y_left_lock": 565.0, "left_ramp_y": 75.0,
        "vlock_x": [0, 220, 450, 650, 1024], "vlock_y": [505, 548, 625, 665, 675],
        "bot_sigma": 26.0,
        "side_clip_y": CM_Y0 - CM_DY - 2.0, "side_trim_max_x": CM_CX + CM_A + 75.0,
    })
    fam_geom["camel"] = {"anchor_m": (CM_CX, CM_Y0), "anchor_bb": (cups["camel"]["cx_s"], cups["camel"]["y_bot0"]), "scale": CM_SC, "canvas": (160, 152)}

    # F) Spider family warp (1.20 cup — thickened bulbous legless arachnid restoring ~71-73 px height & fuller chest/abdomen)
    SP_CX, SP_A, SP_Y0 = 450.0, 354.0, 842.0
    SP_SC = cups["spider"]["A_cup"] / SP_A
    SP_DY = cups["spider"]["dY_c"] / SP_SC
    wfs["spider"] = C.compute_mount_warp_field(raw["spider"], {
        "cx_m": SP_CX, "A_m": SP_A, "Y_bot0_m": SP_Y0, "dY_m": SP_DY,
        "x_lock_left": 560.0, "x_orig_right": 790.0, "x_new_right": SP_CX + SP_A - 4.0,
        "chest_lock_x": [0, 560, 680, 780, 1024], "chest_lock_y": [560, 560, 600, 635, 660], "chest_ramp_y": 65.0,
        "x_lock_right_leftside": 240.0, "x_orig_left": 68.0, "x_new_left": SP_CX - SP_A + 4.0,
        "y_left_lock": 565.0, "left_ramp_y": 72.0,
        "vlock_x": [0, 250, 460, 660, 1024], "vlock_y": [535, 555, 620, 660, 680],
        "bot_sigma": 20.0,
        "side_clip_y": SP_Y0 - SP_DY - 2.0, "side_trim_max_x": SP_CX + SP_A + 22.0,
    })
    fam_geom["spider"] = {"anchor_m": (SP_CX, SP_Y0), "anchor_bb": (cups["spider"]["cx_s"], cups["spider"]["y_bot0"]), "scale": SP_SC, "canvas": (152, 148)}

    # G) Hellhound family warp (1.24 cup — muscular demonic hound)
    HH_CX, HH_A, HH_Y0 = 428.0, 342.0, 824.0
    HH_SC = cups["hellhound"]["A_cup"] / HH_A
    HH_DY = cups["hellhound"]["dY_c"] / HH_SC
    wfs["hellhound"] = C.compute_mount_warp_field(raw["hellhound"], {
        "cx_m": HH_CX, "A_m": HH_A, "Y_bot0_m": HH_Y0, "dY_m": HH_DY,
        "x_lock_left": 525.0, "x_orig_right": 792.0, "x_new_right": HH_CX + HH_A - 5.0,
        "chest_lock_x": [0, 525, 660, 760, 1024], "chest_lock_y": [565, 565, 605, 635, 650], "chest_ramp_y": 65.0,
        "x_lock_right_leftside": 240.0, "x_orig_left": 65.0, "x_new_left": HH_CX - HH_A + 4.0,
        "y_left_lock": 575.0, "left_ramp_y": 72.0,
        "vlock_x": [0, 250, 460, 650, 1024], "vlock_y": [555, 570, 625, 665, 675],
        "bot_sigma": 20.0,
        "side_clip_y": HH_Y0 - HH_DY - 2.0, "side_trim_max_x": HH_CX + HH_A + 65.0,
    })
    fam_geom["hellhound"] = {"anchor_m": (HH_CX, HH_Y0), "anchor_bb": (cups["hellhound"]["cx_s"], cups["hellhound"]["y_bot0"]), "scale": HH_SC, "canvas": (156, 148)}

    # H) Serpent family warp (1.28 cup — single forward-gliding muscular trunk cleanly cropped onto circular bust base!)
    SR_CX, SR_A, SR_Y0 = 455.0, 356.0, 846.0
    SR_SC = cups["serpent"]["A_cup"] / SR_A
    SR_DY = cups["serpent"]["dY_c"] / SR_SC
    def _serp_wf(ref_u8, x_r=824.0, x_l=86.0):
        return C.compute_mount_warp_field(ref_u8, {
            "cx_m": SR_CX, "A_m": SR_A, "Y_bot0_m": SR_Y0, "dY_m": SR_DY,
            "x_lock_left": 555.0, "x_orig_right": x_r, "x_new_right": SR_CX + SR_A - 4.0,
            "chest_lock_x": [0, 555, 680, 780, 1024], "chest_lock_y": [545, 545, 590, 625, 645], "chest_ramp_y": 68.0,
            "x_lock_right_leftside": 260.0, "x_orig_left": x_l, "x_new_left": SR_CX - SR_A + 4.0,
            "y_left_lock": 575.0, "left_ramp_y": 72.0,
            "vlock_x": [0, 260, 460, 670, 1024], "vlock_y": [545, 560, 615, 650, 665],
            "bot_sigma": 20.0,
            "side_clip_y": SR_Y0 - SR_DY - 3.0, "side_trim_max_x": SR_CX + SR_A + 70.0,
        })
    wfs["serpent"] = _serp_wf(raw["necroserpent"], x_r=824.0, x_l=85.0)
    wfs["serpent_living"] = _serp_wf(raw["serpent_mount"], x_r=824.0, x_l=87.0)
    wfs["serpent_gilded"] = _serp_wf(raw["gilded_necroserpent"], x_r=824.0, x_l=86.0)
    fam_geom["serpent"] = {"anchor_m": (SR_CX, SR_Y0), "anchor_bb": (cups["serpent"]["cx_s"], cups["serpent"]["y_bot0"]), "scale": SR_SC, "canvas": (168, 152)}

    # Apply warps to all 16 base mount masters!
    bases = {
        "warhorse":             C.apply_mount_warp(raw["wh_bare"], wfs["horse"], "green"),
        "bone_warhorse":        C.apply_mount_warp(raw["bone_wh"], wfs["horse_skel"], "green"),
        "hellfire_destrier":    C.apply_mount_warp(raw["hellfire"], wfs["horse_skel"], "green"),
        "unicorn":              C.apply_mount_warp(raw["unicorn"], wfs["horse"], "green"),
        "nightmare":            C.apply_mount_warp(raw["nightmare"], wfs["horse"], "green"),
        "wolf":                 C.apply_mount_warp(raw["wolf"], wfs["wolf"], "green"),
        "hyena":                C.apply_mount_warp(raw["hyena"], wfs["hyena"], "green"),
        "boar":                 C.apply_mount_warp(raw["boar"], wfs["boar"], "green"),
        "camel":                C.apply_mount_warp(raw["camel"], wfs["camel"], "green"),
        "bone_camel":           C.apply_mount_warp(raw["bone_camel"], wfs["camel_skel"], "green"),
        "spider":               C.apply_mount_warp(raw["spider"], wfs["spider"], "green"),
        "hellhound":            C.apply_mount_warp(raw["hellhound"], wfs["hellhound"], "green"),
        "serpent_mount":        C.apply_mount_warp(raw["serpent_mount"], wfs["serpent_living"], "green"),
        "necroserpent":         C.apply_mount_warp(raw["necroserpent"], wfs["serpent"], "green"),
        "gilded_necroserpent":  C.apply_mount_warp(raw["gilded_necroserpent"], wfs["serpent_gilded"], "green"),
    }
    spec_wh_warped = C.paint_cup_rim(
        C.apply_mount_warp(raw["spec_wh"], wfs["horse"], "magenta"),
        wfs["horse"], outline_rgb=(6, 24, 30), ink_px=14.0, ao_px=34.0, spill_mode="magenta",
    )

    var_wf_map = {
        "warhorse": "horse", "camel": "camel", "wolf": "wolf", "hyena": "hyena",
        "boar": "boar", "spider": "spider", "hellhound": "hellhound", "serpent": "serpent_living",
    }
    var_bases = {}
    for vk, v_u8 in var_raw.items():
        fam_k = vk.rsplit("_", 1)[0]
        var_bases[vk] = C.apply_mount_warp(v_u8, wfs[var_wf_map[fam_k]], "green")

    # Apply corresponding warps to all 16 pixel-locked v4 armor masters!
    armor_masters = {
        "linen_caparison":          C.apply_mount_warp(raw["arm_linen"], wfs["horse"], "green"),
        "mail_barding":             C.apply_mount_warp(raw["arm_mail"], wfs["horse"], "green"),
        "knight_barding":           C.apply_mount_warp(raw["arm_knight"], wfs["horse"], "green"),
        "blessed_barding":          C.apply_mount_warp(raw["arm_blessed"], wfs["horse"], "green"),
        "bone_barding":             C.apply_mount_warp(raw["arm_bone"], wfs["horse"], "green"),
        "nether_iron_barding":      C.apply_mount_warp(raw["arm_nether_iron"], wfs["horse"], "green"),
        # Cross-family beast armor masters kept raw so build_all_14_armors warps them individually to wolf/hyena/hellhound!
        "leather_beast_armor":      raw["arm_leather_beast"],
        "spiked_beast_armor":       raw["arm_spiked_beast"],
        "bone_plate_beast_armor":   raw["arm_bone_beast"],
        "_wolf_raw":                raw["wolf"],
        "crude_boar_armor":         C.apply_mount_warp(raw["arm_crude_boar"], wfs["boar"], "green"),
        "ironmane_boar_armor":      C.apply_mount_warp(raw["arm_ironmane_boar"], wfs["boar"], "green"),
        "carpet_saddle":            C.apply_mount_warp(raw["arm_carpet_camel"], wfs["camel"], "green"),
        "scale_camel_barding":      C.apply_mount_warp(raw["arm_scale_camel"], wfs["camel"], "green"),
        "spider_carapace":          C.apply_mount_warp(raw["arm_spider_carapace"], wfs["spider"], "green"),
        "bone_scale_serpent_armor": C.apply_mount_warp(raw["arm_bone_serpent"], wfs["serpent"], "green"),
        "nether_gold_serpent_armor": C.apply_mount_warp(raw["arm_nether_serpent"], wfs["serpent"], "green"),
    }

    print("3) Generating all 151 distinct v4 3/4 mount appearances (37 mounts x 4 variants + spectral_warhorse x 3)...")
    variants_all = V.generate_all_mount_variants(bases, wfs, var_bases)
    mounts_34 = variants_all[0]
    assert len(mounts_34) == 37, f"Expected 37 mounts, got {len(mounts_34)}"
    g_h = fam_geom["horse"]

    spec_variants = V.generate_spectral_warhorse_variants(spec_wh_warped, wfs["horse"])
    print("4) Splitting all 151 mount appearances into 4-layer occlusion sprites + 15 legacy & 144 per-variant wrecks...")
    mount_sprites = {}
    mount_var_sprites = {1: {}, 2: {}, 3: {}}

    for vi in (0, 1, 2, 3):
        suf = "" if vi == 0 else f"_v{vi}"
        target_dict = mount_sprites if vi == 0 else mount_var_sprites[vi]
        for mid, rec in variants_all[vi].items():
            fam = rec["family"]
            g = fam_geom[fam]
            back_u8, saddle_u8, front_u8, inj_u8 = split_mount_4layers(rec["rgba"], fam, rec["blood"], rec["spill"])
            sp_mode = rec["spill"]
            target_dict[f"pale_mount_back_{mid}{suf}"] = C.master_to_bb_sprite(back_u8, g["anchor_m"], g["anchor_bb"], g["scale"], canvas_wh=g["canvas"], spill_mode=sp_mode)
            target_dict[f"pale_mount_saddle_{mid}{suf}"] = C.master_to_bb_sprite(saddle_u8, g["anchor_m"], g["anchor_bb"], g["scale"], canvas_wh=g["canvas"], spill_mode=sp_mode)
            target_dict[f"pale_mount_front_{mid}{suf}"] = C.master_to_bb_sprite(front_u8, g["anchor_m"], g["anchor_bb"], g["scale"], canvas_wh=g["canvas"], spill_mode=sp_mode)
            target_dict[f"pale_mount_inj_{mid}{suf}"] = C.master_to_bb_sprite(inj_u8, g["anchor_m"], g["anchor_bb"], g["scale"], canvas_wh=g["canvas"], spill_mode="none" if rec["blood"] == "ichor" else "green")
        if vi in spec_variants:
            sp_mode_s = "none" if vi == 2 else "magenta"
            skh_back, skh_saddle, skh_front, _ = split_mount_4layers(spec_variants[vi], "horse", "spectral", sp_mode_s)
            target_dict[f"pale_mount_back_spectral_warhorse{suf}"] = C.master_to_bb_sprite(skh_back, g_h["anchor_m"], g_h["anchor_bb"], g_h["scale"], canvas_wh=g_h["canvas"], spill_mode=sp_mode_s, core_alpha_boost=True)
            target_dict[f"pale_mount_saddle_spectral_warhorse{suf}"] = C.master_to_bb_sprite(skh_saddle, g_h["anchor_m"], g_h["anchor_bb"], g_h["scale"], canvas_wh=g_h["canvas"], spill_mode=sp_mode_s, core_alpha_boost=True)
            target_dict[f"pale_mount_front_spectral_warhorse{suf}"] = C.master_to_bb_sprite(skh_front, g_h["anchor_m"], g_h["anchor_bb"], g_h["scale"], canvas_wh=g_h["canvas"], spill_mode=sp_mode_s, core_alpha_boost=True)

    # All 15 Legacy Ground Wrecks retained in pale_mounts.brush for full backward compatibility
    wreck_sources = {
        "pale_mount_wreck_horse_living":      (V.make_fallen_wreck_from_mount(mounts_34["warhorse"]["rgba"], False), 144.0, (160, 118)),
        "pale_mount_wreck_horse_undead":      (V.make_fallen_wreck_from_mount(mounts_34["bone_warhorse"]["rgba"], True), 140.0, (160, 118)),
        "pale_mount_wreck_wolf_living":       (V.make_fallen_wreck_from_mount(mounts_34["dire_mount_wolf"]["rgba"], False), 122.0, (140, 114)),
        "pale_mount_wreck_wolf_undead":       (V.make_fallen_wreck_from_mount(mounts_34["rotten_wolf"]["rgba"], True), 122.0, (140, 114)),
        "pale_mount_wreck_hyena_living":      (V.make_fallen_wreck_from_mount(mounts_34["tamed_hyena"]["rgba"], False), 120.0, (140, 114)),
        "pale_mount_wreck_hyena_undead":      (V.make_fallen_wreck_from_mount(mounts_34["rotten_hyena"]["rgba"], True), 120.0, (140, 114)),
        "pale_mount_wreck_boar_living":       (V.make_fallen_wreck_from_mount(mounts_34["war_boar"]["rgba"], False), 128.0, (148, 114)),
        "pale_mount_wreck_boar_undead":       (V.make_fallen_wreck_from_mount(mounts_34["rotten_boar"]["rgba"], True), 128.0, (148, 114)),
        "pale_mount_wreck_camel_living":      (V.make_fallen_wreck_from_mount(mounts_34["camel"]["rgba"], False), 140.0, (160, 118)),
        "pale_mount_wreck_camel_undead":      (V.make_fallen_wreck_from_mount(mounts_34["bone_camel"]["rgba"], True), 140.0, (160, 118)),
        "pale_mount_wreck_spider_living":     (V.make_fallen_wreck_from_mount(mounts_34["spider"]["rgba"], False, flip_angle=-12.0), 124.0, (144, 114)),
        "pale_mount_wreck_spider_undead":     (V.make_fallen_wreck_from_mount(mounts_34["undead_spider"]["rgba"], True, flip_angle=-12.0), 124.0, (144, 114)),
        "pale_mount_wreck_hellhound_undead":  (V.make_fallen_wreck_from_mount(mounts_34["hellhound"]["rgba"], True), 126.0, (144, 114)),
        "pale_mount_wreck_serpent_living":    (V.make_fallen_wreck_from_mount(mounts_34["serpent_mount"]["rgba"], False, flip_angle=-36.0, squash_y=0.64), 144.0, (160, 118)),
        "pale_mount_wreck_serpent_undead":    (V.make_fallen_wreck_from_mount(mounts_34["necroserpent"]["rgba"], True, flip_angle=-36.0, squash_y=0.64), 144.0, (160, 118)),
    }
    for wname, (w_u8, target_w, canv) in wreck_sources.items():
        wy, wx = np.where(w_u8[:, :, 3] > 20)
        wc = ((wx.min() + wx.max()) * 0.5, (wy.min() + wy.max()) * 0.5)
        wsc = target_w / max(1.0, float(wx.max() - wx.min() + 1))
        mount_sprites[wname] = C.master_to_bb_sprite(w_u8, wc, (0.0, 0.0), wsc, canvas_wh=canv, is_decal=True, spill_mode="green")

    assert len(mount_sprites) == 166, f"Expected 166 mount+wreck brushes, got {len(mount_sprites)}"
    assert len(mount_var_sprites[1]) == 151 and len(mount_var_sprites[2]) == 151 and len(mount_var_sprites[3]) == 148

    # All 144 Per-Mount Per-Variant Ground Wrecks (36 wreck-leaving mounts x 4 variants; unicorn excluded per spec)
    undead_ids = {
        "bone_nag", "bone_warhorse", "rotten_warhorse", "hellfire_destrier", "nightmare",
        "rotten_wolf", "undead_direwolf", "frenzied_hellwolf", "hellwolf_king",
        "rotten_hyena", "frenzied_rotten_hyena",
        "rotten_boar", "ironmane_rotten_boar",
        "bone_camel", "bone_war_camel",
        "rotten_spider", "undead_spider",
        "hellhound", "necroserpent", "gilded_necroserpent",
    }
    fam_wreck_cfg = {
        "horse":     (142.0, (160, 118), -13.0, 0.78),
        "camel":     (140.0, (160, 118), -13.0, 0.78),
        "wolf":      (122.0, (140, 114), -13.0, 0.78),
        "hyena":     (120.0, (140, 114), -13.0, 0.78),
        "boar":      (128.0, (148, 114), -13.0, 0.78),
        "spider":    (124.0, (144, 114), -12.0, 0.78),
        "hellhound": (126.0, (144, 114), -13.0, 0.78),
        "serpent":   (144.0, (160, 118), -36.0, 0.64),
    }
    wreck_var_sprites = {}
    for mid in sorted(mounts_34.keys()):
        if mid == "unicorn":
            continue
        fam = mounts_34[mid]["family"]
        is_ud = mid in undead_ids
        target_w, canv, fl_ang, sq_y = fam_wreck_cfg[fam]
        for vi in (0, 1, 2, 3):
            rec = variants_all[vi][mid]
            sp_m = rec["spill"]
            w_u8 = V.make_fallen_wreck_from_mount(rec["rgba"], is_undead=is_ud, spill_mode=sp_m, flip_angle=fl_ang, squash_y=sq_y)
            wy, wx = np.where(w_u8[:, :, 3] > 20)
            wc = ((wx.min() + wx.max()) * 0.5, (wy.min() + wy.max()) * 0.5)
            wsc = target_w / max(1.0, float(wx.max() - wx.min() + 1))
            wreck_var_sprites[f"pale_mount_wreck_{mid}_v{vi}"] = C.master_to_bb_sprite(w_u8, wc, (0.0, 0.0), wsc, canvas_wh=canv, is_decal=True, spill_mode=sp_m)
    assert len(wreck_var_sprites) == 144, f"Expected 144 per-variant wrecks, got {len(wreck_var_sprites)}"

    print("5) Extracting all 16 hand-painted 3/4 mount armors (+ cross-family wolf/hyena/hellhound fits & asymmetric damaged states)...")
    armors_raw = V.build_all_14_armors(bases, wfs, armor_masters)
    armor_sprites = {}
    for akey, arec in armors_raw.items():
        fam = arec["family"]
        g = fam_geom[fam]
        sp_bi = C.master_to_bb_sprite(arec["back"], g["anchor_m"], g["anchor_bb"], g["scale"], canvas_wh=g["canvas"], spill_mode="green")
        sp_fi = C.master_to_bb_sprite(arec["front"], g["anchor_m"], g["anchor_bb"], g["scale"], canvas_wh=g["canvas"], spill_mode="green")
        sp_bd = C.master_to_bb_sprite(arec["back_dmg"], g["anchor_m"], g["anchor_bb"], g["scale"], canvas_wh=g["canvas"], spill_mode="green")
        sp_fd = C.master_to_bb_sprite(arec["front_dmg"], g["anchor_m"], g["anchor_bb"], g["scale"], canvas_wh=g["canvas"], spill_mode="green")
        bi_px = int((sp_bi["rgba"][:, :, 3] > 80).sum())
        bd_px = int((sp_bd["rgba"][:, :, 3] > 80).sum())
        fi_px = int((sp_fi["rgba"][:, :, 3] > 80).sum())
        fd_px = int((sp_fd["rgba"][:, :, 3] > 80).sum())
        assert bd_px < bi_px * 0.96 and fd_px < fi_px * 0.96, f"Armor {akey} damaged state lacks genuine Alpha holes! back:{bd_px}/{bi_px} front:{fd_px}/{fi_px}"
        armor_sprites[f"pale_marmor_back_{akey}"] = sp_bi
        armor_sprites[f"pale_marmor_front_{akey}"] = sp_fi
        armor_sprites[f"pale_marmor_back_{akey}_damaged"] = sp_bd
        armor_sprites[f"pale_marmor_front_{akey}_damaged"] = sp_fd

    assert len(armor_sprites) == 100, f"Expected 100 armor brushes, got {len(armor_sprites)}"

    print("6) Extracting Warhammer 3 Hexwraith Spectral Knight 5 bodies x 10 heads (15 brushes)...")
    spectral_sprites = SK.build_spectral_knight_5x10()
    assert len(spectral_sprites) == 15, f"Expected 15 spectral knight brushes, got {len(spectral_sprites)}"

    print("7) Strict pixel/spill/edge audit across ALL 875 mount/armor/wreck/spectral sprites...")
    all_groups = [
        ("mounts_v0", mount_sprites),
        ("mounts_v1", mount_var_sprites[1]),
        ("mounts_v2", mount_var_sprites[2]),
        ("mounts_v3", mount_var_sprites[3]),
        ("wrecks_v",  wreck_var_sprites),
        ("armors",    armor_sprites),
        ("spectral",  spectral_sprites),
    ]
    total_sprites = 0
    for gname, gdict in all_groups:
        max_sp, max_we = 0.0, 0
        for name in sorted(gdict.keys()):
            sp = gdict[name]
            m = C.check_edge_metrics(name, sp["rgba"], sp["spill_mode"])
            max_sp = max(max_sp, m["allSpill"], m["edgeSpill"])
            max_we = max(max_we, m["whiteEdgePx"])
            assert m["allSpill"] == 0.0 and m["edgeSpill"] == 0.0, f"Spill in {name}: {m}"
            assert m["whiteEdgePx"] == 0, f"White edge in {name}: {m}"
            if gname == "spectral" or "spectral_warhorse" in name:
                assert m["coreAlpha"] >= 245.0, f"Low coreAlpha in {name}: {m['coreAlpha']}"
            if gname in ("mounts_v0", "armors", "spectral"):
                Image.fromarray(sp["rgba"], "RGBA").save(os.path.join(C.EXPORT_UPRIGHT_DIR, f"{name}.png"))
            total_sprites += 1
        print(f"  Group [{gname:9s}]: {len(gdict):3d} sprites audited -> maxSpill={max_sp:.1f}, maxWhiteEdge={max_we} [ALL PASS]")
    assert total_sprites == 875, f"Expected 875 total sprites, got {total_sprites}"

    print("8) Packing 7 OpenGL-flipped <=2048x2048 atlases & verifying binary .brush v17 (SDBM64 + strict EOF + 0 UV overlap)...")
    parsed_all = {}
    atlas_map = {}
    pack_jobs = [
        ("pale_mounts.brush",          mount_sprites,        C.ATLAS_MOUNTS,    C.BRUSH_MOUNTS,    "gfx/pale_mounts_atlas.png"),
        ("pale_mounts_var1.brush",     mount_var_sprites[1], C.ATLAS_MOUNTS_V1, C.BRUSH_MOUNTS_V1, "gfx/pale_mounts_var1_atlas.png"),
        ("pale_mounts_var2.brush",     mount_var_sprites[2], C.ATLAS_MOUNTS_V2, C.BRUSH_MOUNTS_V2, "gfx/pale_mounts_var2_atlas.png"),
        ("pale_mounts_var3.brush",     mount_var_sprites[3], C.ATLAS_MOUNTS_V3, C.BRUSH_MOUNTS_V3, "gfx/pale_mounts_var3_atlas.png"),
        ("pale_mounts_wrecks.brush",   wreck_var_sprites,    C.ATLAS_WRECKS,    C.BRUSH_WRECKS,    "gfx/pale_mounts_wrecks_atlas.png"),
        ("pale_mounts_armors.brush",   armor_sprites,        C.ATLAS_ARMORS,    C.BRUSH_ARMORS,    "gfx/pale_mounts_armors_atlas.png"),
        ("pale_mounts_spectral.brush", spectral_sprites,     C.ATLAS_SPECTRAL,  C.BRUSH_SPECTRAL,  "gfx/pale_mounts_spectral_atlas.png"),
    ]
    for label, sdict, apath, bpath, img_ref in pack_jobs:
        asz, _, bsize = C.pack_atlas_and_write_brush(sdict, apath, bpath, img_ref)
        with open(bpath, "rb") as f:
            braw = f.read()
        img_v, sz_v, parsed = C.parse_brush_verify(braw)
        assert len(parsed) == len(sdict) and sz_v == asz
        assert sz_v[0] <= 2048 and sz_v[1] <= 2048, f"Atlas {label} exceeds 2048x2048: {sz_v}"
        atl_im = Image.open(apath).convert("RGBA")
        for bn, ent in parsed.items():
            parsed_all[bn] = ent
            atlas_map[bn] = atl_im
        print(f"  VERIFIED {label:28s}: {bsize:6d} B, {len(parsed):3d} brushes, atlas={img_v} {sz_v}, SDBM64+EOF+UV OK!")
    assert len(parsed_all) == 875

    print("9) Quantitative pedestal-parallelism & compact-chest audit across ALL 8 mount families (real bust_base_player):")
    audit_cases = [
        ("warhorse (horse 1.26)",       ["pale_mount_back_warhorse", "pale_mount_saddle_warhorse", "pale_mount_front_warhorse"], cups["horse"]),
        ("warhorse+mail_intact",        ["pale_mount_back_warhorse", "pale_mount_saddle_warhorse", "pale_marmor_back_mail_barding", "pale_mount_front_warhorse", "pale_marmor_front_mail_barding"], cups["horse"]),
        ("warhorse+knight_barding",     ["pale_mount_back_knight_warhorse", "pale_mount_saddle_knight_warhorse", "pale_marmor_back_knight_barding", "pale_mount_front_knight_warhorse", "pale_marmor_front_knight_barding"], cups["horse"]),
        ("bone_warhorse (horse 1.26)",  ["pale_mount_back_bone_warhorse", "pale_mount_saddle_bone_warhorse", "pale_mount_front_bone_warhorse"], cups["horse"]),
        ("hellfire+nether_iron",        ["pale_mount_back_hellfire_destrier", "pale_mount_saddle_hellfire_destrier", "pale_marmor_back_nether_iron_barding", "pale_mount_front_hellfire_destrier", "pale_marmor_front_nether_iron_barding"], cups["horse"]),
        ("unicorn (horse 1.26)",        ["pale_mount_back_unicorn", "pale_mount_saddle_unicorn", "pale_mount_front_unicorn"], cups["horse"]),
        ("nightmare (horse 1.26)",      ["pale_mount_back_nightmare", "pale_mount_saddle_nightmare", "pale_mount_front_nightmare"], cups["horse"]),
        ("spectral_warhorse (1.26)",    ["pale_mount_back_spectral_warhorse", "pale_mount_saddle_spectral_warhorse", "pale_mount_front_spectral_warhorse"], cups["horse"]),
        ("dire_mount_wolf (wolf 1.20)", ["pale_mount_back_dire_mount_wolf", "pale_mount_saddle_dire_mount_wolf", "pale_mount_front_dire_mount_wolf"], cups["wolf"]),
        ("tamed_hyena (hyena 1.18)",    ["pale_mount_back_tamed_hyena", "pale_mount_saddle_tamed_hyena", "pale_mount_front_tamed_hyena"], cups["hyena"]),
        ("war_boar (boar 1.24)",        ["pale_mount_back_war_boar", "pale_mount_saddle_war_boar", "pale_mount_front_war_boar"], cups["boar"]),
        ("camel (camel 1.25)",          ["pale_mount_back_camel", "pale_mount_saddle_camel", "pale_mount_front_camel"], cups["camel"]),
        ("bone_camel (camel 1.25)",     ["pale_mount_back_bone_camel", "pale_mount_saddle_bone_camel", "pale_mount_front_bone_camel"], cups["camel"]),
        ("spider (spider 1.20)",        ["pale_mount_back_spider", "pale_mount_saddle_spider", "pale_mount_front_spider"], cups["spider"]),
        ("hellhound (hellhound 1.24)",  ["pale_mount_back_hellhound", "pale_mount_saddle_hellhound", "pale_mount_front_hellhound"], cups["hellhound"]),
        ("serpent_mount (1.28)",        ["pale_mount_back_serpent_mount", "pale_mount_saddle_serpent_mount", "pale_mount_front_serpent_mount"], cups["serpent"]),
        ("necroserpent (1.28)",         ["pale_mount_back_necroserpent", "pale_mount_saddle_necroserpent", "pale_mount_front_necroserpent"], cups["serpent"]),
        ("gilded_necroserpent (1.28)",  ["pale_mount_back_gilded_necroserpent", "pale_mount_saddle_gilded_necroserpent", "pale_mount_front_gilded_necroserpent"], cups["serpent"]),
        ("necroserpent+bone_scale",     ["pale_mount_back_necroserpent", "pale_mount_saddle_necroserpent", "pale_marmor_back_bone_scale_serpent_armor", "pale_mount_front_necroserpent", "pale_marmor_front_bone_scale_serpent_armor"], cups["serpent"]),
        ("gilded+nether_gold",          ["pale_mount_back_gilded_necroserpent", "pale_mount_saddle_gilded_necroserpent", "pale_marmor_back_nether_gold_serpent_armor", "pale_mount_front_gilded_necroserpent", "pale_marmor_front_nether_gold_serpent_armor"], cups["serpent"]),
        ("warhorse_v1 (horse 1.26)",    ["pale_mount_back_warhorse_v1", "pale_mount_saddle_warhorse_v1", "pale_mount_front_warhorse_v1"], cups["horse"]),
        ("camel_v2 (camel 1.25)",       ["pale_mount_back_camel_v2", "pale_mount_saddle_camel_v2", "pale_mount_front_camel_v2"], cups["camel"]),
        ("wolf_v1 (wolf 1.20)",         ["pale_mount_back_dire_mount_wolf_v1", "pale_mount_saddle_dire_mount_wolf_v1", "pale_mount_front_dire_mount_wolf_v1"], cups["wolf"]),
        ("hyena_v2 (hyena 1.18)",       ["pale_mount_back_tamed_hyena_v2", "pale_mount_saddle_tamed_hyena_v2", "pale_mount_front_tamed_hyena_v2"], cups["hyena"]),
        ("boar_v3 (boar 1.24)",         ["pale_mount_back_war_boar_v3", "pale_mount_saddle_war_boar_v3", "pale_mount_front_war_boar_v3"], cups["boar"]),
        ("spider_v3 (spider 1.20)",     ["pale_mount_back_spider_v3", "pale_mount_saddle_spider_v3", "pale_mount_front_spider_v3"], cups["spider"]),
        ("hellhound_v3 (1.24)",         ["pale_mount_back_hellhound_v3", "pale_mount_saddle_hellhound_v3", "pale_mount_front_hellhound_v3"], cups["hellhound"]),
        ("serpent_v2 (1.28)",           ["pale_mount_back_serpent_mount_v2", "pale_mount_saddle_serpent_mount_v2", "pale_mount_front_serpent_mount_v2"], cups["serpent"]),
        ("spectral_v2 (horse 1.26)",    ["pale_mount_back_spectral_warhorse_v2", "pale_mount_saddle_spectral_warhorse_v2", "pale_mount_front_spectral_warhorse_v2"], cups["horse"]),
    ]
    for lbl, bns, cup in audit_cases:
        overhang = ("boar" in lbl) or ("spider" in lbl)
        C.audit_pedestal_fit(lbl, atlas_map, parsed_all, bns, sock, cup, verbose=True, allow_overhang=overhang)

    print("10) Exporting Camp UI upright previews (gfx/ui/mounts/preview/) & full_composites/...")
    PREV_W, PREV_H, PREV_CX, PREV_CY = 172, 148, 80, 74

    def render_stack(bns, out_path, w=PREV_W, h=PREV_H, cx=PREV_CX, cy=PREV_CY, scale=1.0):
        right = max(parsed_all[bn]["xy"][1] for bn in bns)
        if w == PREV_W:
            assert cx + right * scale < w, f"Camp preview overflow: {bns} right={right} cx={cx}"
        else:
            cx = min(cx, w - 1 - right * scale)
        c = Image.new("RGBA", (w, h), (0, 0, 0, 0))
        for bn in bns:
            C.paste_bb_sprite(c, cx, cy, atlas_map[bn], parsed_all[bn], scale=scale)
        c.save(out_path, "PNG", optimize=True)

    preview_files = []
    roster = sorted(mounts_34) + ["spectral_warhorse"]
    for vi in (0, 1, 2, 3):
        suf = "" if vi == 0 else f"_v{vi}"
        sheet_fn = "riding_layers.png" if vi == 0 else f"riding_layers_v{vi}.png"
        layers = Image.new("RGBA", (9 * PREV_W, 13 * PREV_H))
        for i, mid in enumerate(roster):
            if mid == "spectral_warhorse" and vi >= 3:
                continue
            for j, parts in enumerate([("back", "saddle"), ("front",), ("inj",)]):
                if mid == "spectral_warhorse" and j == 2:
                    continue
                cell = Image.new("RGBA", (PREV_W, PREV_H))
                for part in parts:
                    key = f"pale_mount_{part}_{mid}{suf}"
                    C.paste_bb_sprite(cell, PREV_CX, PREV_CY, atlas_map[key], parsed_all[key])
                l, t, r, b = cell.getbbox()
                assert l > 0 and t > 0 and r < PREV_W and b < PREV_H, (mid, vi, parts, cell.getbbox())
                layers.paste(cell, ((3 * (i % 3) + j) * PREV_W, (i // 3) * PREV_H))
        layers.save(os.path.join(C.PREVIEW_DIR, sheet_fn), optimize=True)
        preview_files.append(sheet_fn)

    def coupled_mount_scale(mid, fam):
        ts = TIER_SCALES.get(mid, 1.0)
        base_s = cups[fam]["socket_scale"]
        eff_s = min(1.32, base_s * ts)
        return ts * (eff_s / (base_s * ts))

    for mid in sorted(mounts_34.keys()):
        bns = [f"pale_mount_back_{mid}", f"pale_mount_saddle_{mid}", f"pale_mount_front_{mid}"]
        m_sc = coupled_mount_scale(mid, mounts_34[mid]["family"])
        fn_comp = f"{mid}_composite.png"
        render_stack(bns, os.path.join(C.PREVIEW_DIR, fn_comp), scale=m_sc)
        preview_files.append(fn_comp)
        render_stack(bns, os.path.join(C.FULL_COMP_DIR, f"mount_{mid}.png"), w=172, h=148, cx=78, cy=74, scale=m_sc)

    phase1_layers = {
        "warhorse_back.png": ["pale_mount_back_warhorse"],
        "warhorse_saddle.png": ["pale_mount_saddle_warhorse"],
        "warhorse_front.png": ["pale_mount_front_warhorse"],
        "warhorse_injury.png": ["pale_mount_inj_warhorse"],
        "warhorse_mail_barding_composite.png": [
            "pale_mount_back_warhorse", "pale_mount_saddle_warhorse", "pale_marmor_back_mail_barding",
            "pale_mount_front_warhorse", "pale_marmor_front_mail_barding"
        ],
        "warhorse_mail_barding_damaged_composite.png": [
            "pale_mount_back_warhorse", "pale_mount_saddle_warhorse", "pale_marmor_back_mail_barding_damaged",
            "pale_mount_front_warhorse", "pale_marmor_front_mail_barding_damaged"
        ],
        "dire_mount_wolf_back.png": ["pale_mount_back_dire_mount_wolf"],
        "dire_mount_wolf_saddle.png": ["pale_mount_saddle_dire_mount_wolf"],
        "dire_mount_wolf_front.png": ["pale_mount_front_dire_mount_wolf"],
        "dire_mount_wolf_injury.png": ["pale_mount_inj_dire_mount_wolf"],
        "spectral_warhorse_back.png": ["pale_mount_back_spectral_warhorse"],
        "spectral_warhorse_saddle.png": ["pale_mount_saddle_spectral_warhorse"],
        "spectral_warhorse_front.png": ["pale_mount_front_spectral_warhorse"],
        "spectral_warhorse_composite.png": ["pale_mount_back_spectral_warhorse", "pale_mount_saddle_spectral_warhorse", "pale_mount_front_spectral_warhorse"],
        "spectral_knight_rider_composite.png": ["pale_ghost_spectral_knight_body_01", "pale_ghost_spectral_knight_head_01"],
    }
    for fn, bns in phase1_layers.items():
        render_stack(bns, os.path.join(C.PREVIEW_DIR, fn))
        preview_files.append(fn)

    canonical_16_armors = [
        "linen_caparison", "mail_barding", "knight_barding", "blessed_barding", "bone_barding", "nether_iron_barding",
        "leather_beast_armor", "spiked_beast_armor", "bone_plate_beast_armor",
        "crude_boar_armor", "ironmane_boar_armor",
        "carpet_saddle", "scale_camel_barding", "spider_carapace",
        "bone_scale_serpent_armor", "nether_gold_serpent_armor",
    ]
    for akey in sorted(armors_raw.keys()):
        for suffix, bn_list in [
            (f"{akey}_back.png", [f"pale_marmor_back_{akey}"]),
            (f"{akey}_front.png", [f"pale_marmor_front_{akey}"]),
            (f"{akey}_back_damaged.png", [f"pale_marmor_back_{akey}_damaged"]),
            (f"{akey}_front_damaged.png", [f"pale_marmor_front_{akey}_damaged"]),
        ]:
            render_stack(bn_list, os.path.join(C.PREVIEW_DIR, suffix))
            preview_files.append(suffix)
    for aid in canonical_16_armors:
        render_stack(
            [f"pale_marmor_back_{aid}", f"pale_marmor_front_{aid}"],
            os.path.join(C.FULL_COMP_DIR, f"armor_{aid}.png"),
            w=172, h=148, cx=78, cy=74,
        )

    preview_files = sorted(set(preview_files))
    with open(os.path.join(C.PREVIEW_DIR, "manifest.json"), "w", encoding="utf-8") as f:
        json.dump({
            "version": 8,
            "ridingLayers": {"columns": 9, "rows": 13, "ids": roster, "parts": ["rear", "front", "injury"]},
            "ridingLayerVariants": ["riding_layers.png", "riding_layers_v1.png", "riding_layers_v2.png", "riding_layers_v3.png"],
            "variantCounts": {"default": 4, "spectral_warhorse": 3},
            "canvas": [PREV_W, PREV_H],
            "origin": [PREV_CX, PREV_CY],
            "tierScaling": "runtime_coupled",
            "socketCap": 1.32,
            "baseSockets": {k: cups[k]["socket_scale"] for k in sorted(cups)},
            "tierScales": TIER_SCALES,
            "stackOrder": ["back", "saddle", "armor_back", "rider", "front", "armor_front", "injury"],
            "crossFamilyBeastArmors": ["leather_beast_armor", "spiked_beast_armor", "bone_plate_beast_armor"],
            "crossFamilyTargets": ["wolf", "hyena", "hellhound"],
            "files": preview_files,
        }, f, indent=2)
    print(f"  Exported {len(preview_files)} Camp UI preview PNGs + manifest.json v8, plus 37 mount + 16 armor composites!")

    print("10b) Exporting 112 crisp left-facing 70x70 variant icons (37 x v1..v3 + refreshed unicorn v0)...")
    export_variant_icons_70x70(variants_all)

    # Extract protruding golden unicorn horn aligned identically to pale_mount_front_unicorn and bake into pale_tack_unicorn!
    uni_horn_1024 = V.extract_unicorn_horn_v4(bases["unicorn"])
    uni_horn_sprite = C.master_to_bb_sprite(uni_horn_1024, g_h["anchor_m"], g_h["anchor_bb"], g_h["scale"], canvas_wh=g_h["canvas"], spill_mode="green")
    Seating.build(unicorn_horn_sprite=uni_horn_sprite)
    _, _, tack = C.parse_brush_verify(Seating.BRUSH.read_bytes())
    tack_image = Image.open(Seating.ATLAS).convert("RGBA")
    parsed_all.update(tack)
    atlas_map.update({k: tack_image for k in tack})
    print("11) Rendering HD visual review contact sheets (legacy + all 151 variants + unicorn/icons/wrecks)...")
    render_phase2_sheet_all_mounts(atlas_map, parsed_all, sock, cups)
    render_phase2_sheet_all_armors(atlas_map, parsed_all, sock, cups)
    render_phase2_sheet_spectral_knights(atlas_map, parsed_all, sock, cups)
    render_legacy_sample_sheets(atlas_map, parsed_all, sock, cups)
    render_all_151_variants_review_sheets(atlas_map, parsed_all, sock, cups)
    print("COMPLETE: 921 v4 3/4 brushes verified across 8 atlases, 151 variants + 144 wrecks + 112 icons + 10 review sheets saved!")


# ───────────────────────── HD Review Contact Sheets ─────────────────────────

def _draw_box(draw, x, y, w, h, title, dark=True):
    bg = (58, 79, 40, 255) if dark else (218, 209, 189, 255)
    bd = (92, 115, 72, 255) if dark else (155, 144, 122, 255)
    tc = (242, 236, 214, 255) if dark else (44, 36, 28, 255)
    draw.rectangle([x, y, x + w, y + h], fill=bg, outline=bd, width=1)
    draw.text((x + 6, y + 4), title, fill=tc)


def render_phase2_sheet_all_mounts(atlas_map, parsed_all, sock, cups):
    """phase2_sheet_all_mounts.png: All 37 v4 3/4 mounts + spectral_warhorse on tiered bust_base_player + all 15 wrecks!"""
    ordered_mounts = [
        ("nag", "horse"), ("warhorse", "horse"), ("knight_warhorse", "horse"), ("sanctum_warhorse", "horse"), ("unicorn", "horse"),
        ("bone_nag", "horse"), ("bone_warhorse", "horse"), ("rotten_warhorse", "horse"), ("hellfire_destrier", "horse"), ("nightmare", "horse"),
        ("spectral_warhorse", "horse"),
        ("dire_mount_wolf", "wolf"), ("tamed_direwolf", "wolf"), ("frenzied_direwolf", "wolf"), ("rotten_wolf", "wolf"),
        ("undead_direwolf", "wolf"), ("frenzied_hellwolf", "wolf"), ("hellwolf_king", "wolf"),
        ("tamed_hyena", "hyena"), ("frenzied_hyena", "hyena"), ("rotten_hyena", "hyena"), ("frenzied_rotten_hyena", "hyena"),
        ("war_boar", "boar"), ("ironmane_boar", "boar"), ("rotten_boar", "boar"), ("ironmane_rotten_boar", "boar"),
        ("camel", "camel"), ("war_camel", "camel"), ("bone_camel", "camel"), ("bone_war_camel", "camel"),
        ("spider", "spider"), ("venomfang_spider", "spider"), ("rotten_spider", "spider"), ("undead_spider", "spider"),
        ("hellhound", "hellhound"),
        ("serpent_mount", "serpent"), ("necroserpent", "serpent"), ("gilded_necroserpent", "serpent"),
    ]
    wrecks = [
        "pale_mount_wreck_horse_living", "pale_mount_wreck_horse_undead",
        "pale_mount_wreck_wolf_living", "pale_mount_wreck_wolf_undead",
        "pale_mount_wreck_hyena_living", "pale_mount_wreck_hyena_undead",
        "pale_mount_wreck_boar_living", "pale_mount_wreck_boar_undead",
        "pale_mount_wreck_camel_living", "pale_mount_wreck_camel_undead",
        "pale_mount_wreck_spider_living", "pale_mount_wreck_spider_undead",
        "pale_mount_wreck_hellhound_undead",
        "pale_mount_wreck_serpent_living", "pale_mount_wreck_serpent_undead",
    ]
    cols = 7
    pw, ph = 248, 192
    W_s = 20 * 2 + cols * pw + (cols - 1) * 8
    rows_m = (len(ordered_mounts) + cols - 1) // cols
    rows_w = (len(wrecks) + cols - 1) // cols
    H_s = 60 + rows_m * (ph + 8) + 34 + rows_w * (146 + 8) + 28
    sheet = Image.new("RGBA", (W_s, H_s), (22, 27, 19, 255))
    draw = ImageDraw.Draw(sheet)
    draw.text((20, 12), "V4 3/4 DUAL-EYE OVERHAUL — ALL 37 MOUNTS (8 FAMILIES INCL. UPRIGHT SERPENTS) + SPECTRAL WARHORSE + ALL 15 LEGLESS WRECKS", fill=(244, 236, 210, 255))
    draw.text((20, 30), "Genuinely repainted 3/4 dual-eye heads | Single-pass tiered volume & pedestal (1.16..1.32) | 100% legless | 0.0 spill | 0 white edge", fill=(185, 202, 174, 255))

    for i, (mid, fam) in enumerate(ordered_mounts):
        r, c = i // cols, i % cols
        px = 20 + c * (pw + 8)
        py = 56 + r * (ph + 8)
        ts = TIER_SCALES.get(mid, 1.0)
        cup = cups[fam]
        eff_sock = min(1.32, cup["socket_scale"] * ts)
        eff_m = ts * (eff_sock / (cup["socket_scale"] * ts))
        _draw_box(draw, px, py, pw, ph, f"{i+1}. {mid} [{fam} s{eff_sock:.2f}]", dark=True)
        cx, cy = px + pw // 2 - 6, py + 98
        sc = 1.22
        C.paste_bb_sprite(sheet, cx, cy, sock["atlas"], sock["sp"], ox=0, oy=cup["socket_oy"] * sc, scale=eff_sock * sc)
        for layer in ["back", "saddle", "front"]:
            bn = f"pale_mount_{layer}_{mid}"
            C.paste_bb_sprite(sheet, cx, cy, atlas_map[bn], parsed_all[bn], scale=sc * eff_m)
        bn = "pale_tack_" + mid
        C.paste_bb_sprite(sheet, cx, cy, atlas_map[bn], parsed_all[bn], scale=sc * eff_m)

    wy0 = 56 + rows_m * (ph + 8) + 12
    draw.text((20, wy0), "ALL 15 LEGLESS GROUND WRECK DECALS (7 LIVING + 8 UNDEAD; UNICORN EXCLUDED PER SPEC)", fill=(240, 224, 172, 255))
    wy1 = wy0 + 22
    wh_box = 146
    for i, wb in enumerate(wrecks):
        r, c = i // cols, i % cols
        px = 20 + c * (pw + 8)
        py = wy1 + r * (wh_box + 8)
        short = wb.replace("pale_mount_wreck_", "")
        _draw_box(draw, px, py, pw, wh_box, f"Wreck: {short}", dark=(i % 2 == 0))
        C.paste_bb_sprite(sheet, px + pw // 2, py + 80, atlas_map[wb], parsed_all[wb], scale=1.18)

    out_p = os.path.join(C.ART_DIR, "phase2_sheet_all_mounts.png")
    sheet.save(out_p, "PNG", optimize=True)
    print(f"  Saved {out_p} ({W_s}x{H_s})")


def render_phase2_sheet_all_armors(atlas_map, parsed_all, sock, cups):
    """phase2_sheet_all_armors.png: All 16 v4 3D armors intact vs damaged + cross-family wolf/hyena/hellhound fits!"""
    rows_spec = [
        ("linen_caparison", "warhorse", "horse", "linen_caparison"),
        ("mail_barding", "warhorse", "horse", "mail_barding"),
        ("knight_barding", "knight_warhorse", "horse", "knight_barding"),
        ("blessed_barding", "sanctum_warhorse", "horse", "blessed_barding"),
        ("bone_barding", "bone_warhorse", "horse", "bone_barding"),
        ("nether_iron_barding", "hellfire_destrier", "horse", "nether_iron_barding"),
        ("leather_beast [wolf]", "dire_mount_wolf", "wolf", "leather_beast_armor_wolf"),
        ("leather_beast [hyena]", "tamed_hyena", "hyena", "leather_beast_armor_hyena"),
        ("leather_beast [hellhound]", "hellhound", "hellhound", "leather_beast_armor_hellhound"),
        ("spiked_beast [wolf]", "tamed_direwolf", "wolf", "spiked_beast_armor_wolf"),
        ("spiked_beast [hyena]", "frenzied_hyena", "hyena", "spiked_beast_armor_hyena"),
        ("spiked_beast [hellhound]", "hellhound", "hellhound", "spiked_beast_armor_hellhound"),
        ("bone_plate [wolf]", "undead_direwolf", "wolf", "bone_plate_beast_armor_wolf"),
        ("bone_plate [hyena]", "rotten_hyena", "hyena", "bone_plate_beast_armor_hyena"),
        ("bone_plate [hellhound]", "hellhound", "hellhound", "bone_plate_beast_armor_hellhound"),
        ("crude_boar_armor", "war_boar", "boar", "crude_boar_armor"),
        ("ironmane_boar_armor", "ironmane_boar", "boar", "ironmane_boar_armor"),
        ("carpet_saddle", "camel", "camel", "carpet_saddle"),
        ("scale_camel_barding", "war_camel", "camel", "scale_camel_barding"),
        ("spider_carapace", "spider", "spider", "spider_carapace"),
        ("bone_scale_serpent", "necroserpent", "serpent", "bone_scale_serpent_armor"),
        ("nether_gold_serpent", "gilded_necroserpent", "serpent", "nether_gold_serpent_armor"),
    ]
    pw, ph = 250, 184
    W_s = 20 * 2 + 6 * pw + 5 * 8
    n_rows = (len(rows_spec) + 1) // 2
    H_s = 60 + n_rows * (ph + 8) + 20
    sheet = Image.new("RGBA", (W_s, H_s), (22, 27, 19, 255))
    draw = ImageDraw.Draw(sheet)
    draw.text((20, 12), "V4 3D CONFORMED MOUNT ARMORS — ALL 16 ARMORS (INTACT vs ASYMMETRIC ALPHA-BREACHED DAMAGED + CROSS-FAMILY FITS)", fill=(244, 236, 210, 255))
    draw.text((20, 30), "Each entry: (1) Intact on Host Mount  |  (2) Damaged (<=50% HP, asymmetric fracture / soulfire cracks)  |  (3) Standalone Damaged [Light BG]", fill=(185, 202, 174, 255))

    for idx, (label, mid, fam, akey) in enumerate(rows_spec):
        row = idx // 2
        half = idx % 2
        bx = 20 + half * (3 * pw + 3 * 8)
        by = 56 + row * (ph + 8)
        cup = cups[fam]
        sc = 1.18

        _draw_box(draw, bx, by, pw, ph, f"{label} [Intact]", dark=True)
        cx, cy = bx + pw // 2 - 6, by + 96
        C.paste_bb_sprite(sheet, cx, cy, sock["atlas"], sock["sp"], ox=0, oy=cup["socket_oy"] * sc, scale=cup["socket_scale"] * sc)
        for bn in [f"pale_mount_back_{mid}", f"pale_mount_saddle_{mid}", f"pale_marmor_back_{akey}", f"pale_mount_front_{mid}", f"pale_marmor_front_{akey}", f"pale_tack_{mid}"]:
            C.paste_bb_sprite(sheet, cx, cy, atlas_map[bn], parsed_all[bn], scale=sc)

        x2 = bx + pw + 8
        _draw_box(draw, x2, by, pw, ph, f"{label} [Damaged]", dark=True)
        cx2 = x2 + pw // 2 - 6
        C.paste_bb_sprite(sheet, cx2, cy, sock["atlas"], sock["sp"], ox=0, oy=cup["socket_oy"] * sc, scale=cup["socket_scale"] * sc)
        for bn in [f"pale_mount_back_{mid}", f"pale_mount_saddle_{mid}", f"pale_marmor_back_{akey}_damaged", f"pale_mount_front_{mid}", f"pale_marmor_front_{akey}_damaged", f"pale_tack_{mid}"]:
            C.paste_bb_sprite(sheet, cx2, cy, atlas_map[bn], parsed_all[bn], scale=sc)

        x3 = bx + 2 * (pw + 8)
        _draw_box(draw, x3, by, pw, ph, "Dmg Holes [Light]", dark=False)
        cx3 = x3 + pw // 2 - 6
        for bn in [f"pale_marmor_back_{akey}_damaged", f"pale_marmor_front_{akey}_damaged"]:
            C.paste_bb_sprite(sheet, cx3, cy, atlas_map[bn], parsed_all[bn], scale=sc)

    out_p = os.path.join(C.ART_DIR, "phase2_sheet_all_armors.png")
    sheet.save(out_p, "PNG", optimize=True)
    print(f"  Saved {out_p} ({W_s}x{H_s})")


def render_phase2_sheet_spectral_knights(atlas_map, parsed_all, sock, cups):
    """phase2_sheet_spectral_knights_5x10.png: 5 bodies + 10 heads + 8 foot combos + 5 mounted Hexwraiths on v4 3/4 horse!"""
    W_s, H_s = 1660, 1260
    sheet = Image.new("RGBA", (W_s, H_s), (20, 26, 20, 255))
    draw = ImageDraw.Draw(sheet)
    draw.text((20, 12), "V4 WARHAMMER 3 HEXWRAITH SPECTRAL KNIGHT: 5 BODIES x 10 HEADS + NEW 3/4 DUAL-EYE SPECTRAL WARHORSE (A=250/246)", fill=(244, 236, 210, 255))
    draw.text((20, 30), "Row 1: 5 Armored Bodies  |  Row 2-3: 10 Distinct Heads  |  Row 4: Mixed Foot Combos  |  Row 5: Mounted on v4 3/4 Spectral Warhorse (Socket 1.26x)", fill=(182, 206, 198, 255))

    pw5 = 318
    for bi in range(1, 6):
        px = 20 + (bi - 1) * (pw5 + 8)
        _draw_box(draw, px, 54, pw5, 196, f"body_{bi:02d} (A=250)", dark=True)
        C.paste_bb_sprite(sheet, px + pw5 // 2, 178, sock["atlas"], sock["sp"], scale=1.35)
        bn = f"pale_ghost_spectral_knight_body_{bi:02d}"
        C.paste_bb_sprite(sheet, px + pw5 // 2, 178, atlas_map[bn], parsed_all[bn], scale=1.35, alpha_mult=250.0 / 255.0)

    for hi in range(1, 11):
        r = (hi - 1) // 5
        c = (hi - 1) % 5
        px = 20 + c * (pw5 + 8)
        py = 260 + r * 170
        _draw_box(draw, px, py, pw5, 162, f"head_{hi:02d} (Grass + Light)", dark=True)
        draw.rectangle([px + pw5 // 2 + 4, py + 22, px + pw5 - 6, py + 154], fill=(218, 209, 189, 255))
        bn = f"pale_ghost_spectral_knight_head_{hi:02d}"
        C.paste_bb_sprite(sheet, px + pw5 // 4, py + 122, atlas_map[bn], parsed_all[bn], scale=1.55)
        C.paste_bb_sprite(sheet, px + 3 * pw5 // 4, py + 122, atlas_map[bn], parsed_all[bn], scale=1.55)

    combos_foot = [(1, 6), (2, 7), (3, 8), (4, 9), (5, 10), (1, 2), (3, 4), (5, 1)]
    pw8 = 196
    for i, (bi, hi) in enumerate(combos_foot):
        px = 20 + i * (pw8 + 7)
        py = 610
        _draw_box(draw, px, py, pw8, 240, f"Mix B{bi:02d}+H{hi:02d}", dark=True)
        cx, cy = px + pw8 // 2, py + 152
        C.paste_bb_sprite(sheet, cx, cy, sock["atlas"], sock["sp"], scale=1.32)
        C.paste_bb_sprite(sheet, cx, cy, atlas_map[f"pale_ghost_spectral_knight_body_{bi:02d}"], parsed_all[f"pale_ghost_spectral_knight_body_{bi:02d}"], scale=1.32, alpha_mult=250.0 / 255.0)
        C.paste_bb_sprite(sheet, cx, cy, atlas_map[f"pale_ghost_spectral_knight_head_{hi:02d}"], parsed_all[f"pale_ghost_spectral_knight_head_{hi:02d}"], scale=1.32, alpha_mult=250.0 / 255.0)

    mounted_combos = [(1, 1), (2, 2), (3, 7), (4, 9), (5, 8)]
    cup = cups["horse"]
    for i, (bi, hi) in enumerate(mounted_combos):
        px = 20 + i * (pw5 + 8)
        py = 862
        _draw_box(draw, px, py, pw5, 378, f"Mounted Hexwraith B{bi:02d}+H{hi:02d} (Socket 1.26x)", dark=True)
        cx, cy = px + pw5 // 2 - 10, py + 230
        sc = 1.62
        C.paste_bb_sprite(sheet, cx, cy, sock["atlas"], sock["sp"], ox=0, oy=cup["socket_oy"] * sc, scale=cup["socket_scale"] * sc)
        for bn in ["pale_mount_back_spectral_warhorse", "pale_mount_saddle_spectral_warhorse"]:
            C.paste_bb_sprite(sheet, cx, cy, atlas_map[bn], parsed_all[bn], scale=sc, alpha_mult=246.0 / 255.0)
        C.paste_bb_sprite(sheet, cx, cy, atlas_map[f"pale_ghost_spectral_knight_body_{bi:02d}"], parsed_all[f"pale_ghost_spectral_knight_body_{bi:02d}"], ox=-3 * sc, oy=26 * sc, scale=sc, alpha_mult=250.0 / 255.0)
        C.paste_bb_sprite(sheet, cx, cy, atlas_map[f"pale_ghost_spectral_knight_head_{hi:02d}"], parsed_all[f"pale_ghost_spectral_knight_head_{hi:02d}"], ox=-3 * sc, oy=26 * sc, scale=sc, alpha_mult=250.0 / 255.0)
        C.paste_bb_sprite(sheet, cx, cy, atlas_map["pale_mount_front_spectral_warhorse"], parsed_all["pale_mount_front_spectral_warhorse"], scale=sc, alpha_mult=246.0 / 255.0)
        C.paste_bb_sprite(sheet, cx, cy, atlas_map["pale_tack_spectral_warhorse"], parsed_all["pale_tack_spectral_warhorse"], scale=sc, alpha_mult=246.0 / 255.0)

    out_p = os.path.join(C.ART_DIR, "phase2_sheet_spectral_knights_5x10.png")
    sheet.save(out_p, "PNG", optimize=True)
    print(f"  Saved {out_p} ({W_s}x{H_s})")


def render_legacy_sample_sheets(atlas_map, parsed_all, sock, cups):
    """Refresh sample_sheet_mounts_layers.png & sample_sheet_riders_alignment.png using v4 3/4 brushes!"""
    with zipfile.ZipFile(C.DATA_001, "r") as z:
        _, _, b0 = C.parse_brush_verify(z.read("brushes/entity_0.brush"), check_uv_overlap=False)
        _, _, b2 = C.parse_brush_verify(z.read("brushes/entity_2.brush"), check_uv_overlap=False)
        _, _, bi = C.parse_brush_verify(z.read("brushes/entity_icons.brush"), check_uv_overlap=False)
        with z.open("gfx/entity_0.png") as f: img0 = Image.open(f).convert("RGBA")
        with z.open("gfx/entity_2.png") as f: img2 = Image.open(f).convert("RGBA")
        with z.open("gfx/entity_icons.png") as f: imgi = Image.open(f).convert("RGBA")
    with open(C.LICH_BRUSH, "rb") as f:
        _, _, b_lich = C.parse_brush_verify(f.read(), check_uv_overlap=False)
    img_lich = Image.open(C.LICH_ATLAS).convert("RGBA")
    kn_brush_p = os.path.join(C.MOD_ROOT, r"brushes\pale_knights_ext.brush")
    kn_atlas_p = os.path.join(C.MOD_ROOT, r"gfx\pale_knights_ext_atlas.png")
    with open(kn_brush_p, "rb") as f:
        _, _, b_kn = C.parse_brush_verify(f.read(), check_uv_overlap=False)
    img_kn = Image.open(kn_atlas_p).convert("RGBA")

    W1, H1 = 1660, 1420
    s1 = Image.new("RGBA", (W1, H1), (24, 28, 21, 255))
    d1 = ImageDraw.Draw(s1)
    d1.text((20, 12), "V4 SAMPLE SHEET #1: 3/4 DUAL-EYE WARHORSE, DIRE WOLF & HEXWRAITH LAYERS (DUAL BG)", fill=(244, 236, 210, 255))
    d1.text((20, 30), "Read directly from 4 binary .brush v17 atlases (327 total brushes) | Dark BG = Tactical Grass #3a4f28 | 0.0 Spill", fill=(182, 194, 168, 255))

    def stamp(canvas, cx, cy, bns, sc=1.42):
        for bn in bns:
            C.paste_bb_sprite(canvas, cx, cy, atlas_map[bn], parsed_all[bn], scale=sc)

    pw, ph = 264, 205
    y1 = 56
    for i, (title, bns) in enumerate([
        ("1. Warhorse v4 Back", ["pale_mount_back_warhorse"]),
        ("2. Warhorse v4 Saddle", ["pale_mount_saddle_warhorse"]),
        ("3. Warhorse v4 Front", ["pale_mount_front_warhorse"]),
        ("4. Warhorse v4 Injury", ["pale_mount_inj_warhorse"]),
        ("5. Mail Back (Intact)", ["pale_marmor_back_mail_barding"]),
        ("6. Mail Front (Intact)", ["pale_marmor_front_mail_barding"]),
    ]):
        px = 20 + i * (pw + 8)
        _draw_box(d1, px, y1, pw, ph, title, dark=True)
        stamp(s1, px + pw // 2, y1 + 104, bns, 1.42)

    y2 = y1 + ph + 10
    wh_states = [
        ("Warhorse v4: Bare", ["pale_mount_back_warhorse", "pale_mount_saddle_warhorse", "pale_mount_front_warhorse"]),
        ("Warhorse v4: Intact Mail", ["pale_mount_back_warhorse", "pale_mount_saddle_warhorse", "pale_marmor_back_mail_barding", "pale_mount_front_warhorse", "pale_marmor_front_mail_barding"]),
        ("Warhorse v4: Damaged Mail", ["pale_mount_back_warhorse", "pale_mount_saddle_warhorse", "pale_marmor_back_mail_barding_damaged", "pale_mount_front_warhorse", "pale_marmor_front_mail_barding_damaged"]),
        ("Warhorse v4: Injured", ["pale_mount_back_warhorse", "pale_mount_saddle_warhorse", "pale_mount_front_warhorse", "pale_mount_inj_warhorse"]),
        ("Warhorse v4: Legless Wreck", ["pale_mount_wreck_horse_living"]),
    ]
    pw2, ph2 = 318, 250
    for i, (title, bns) in enumerate(wh_states):
        px = 20 + i * (pw2 + 8)
        _draw_box(d1, px, y2, pw2, ph2, title + " (1.28x + 1x)", dark=True)
        stamp(s1, px + pw2 // 2 - 4, y2 + (92 if "Wreck" in title else 80), bns, 1.25)
        d1.rectangle([px + 8, y2 + ph2 - 86, px + pw2 - 8, y2 + ph2 - 8], fill=(44, 60, 31, 255), outline=(78, 98, 62, 255))
        d1.text((px + 14, y2 + ph2 - 82), "1x Native", fill=(192, 204, 178, 255))
        stamp(s1, px + pw2 // 2 + 12, y2 + ph2 - (44 if "Wreck" in title else 58), bns, 0.80)

    y3 = y2 + ph2 + 10
    for i, (title, bns) in enumerate(wh_states):
        px = 20 + i * (pw2 + 8)
        _draw_box(d1, px, y3, pw2, 200, title + " [Light BG]", dark=False)
        stamp(s1, px + pw2 // 2 - 4, y3 + (110 if "Wreck" in title else 98), bns, 1.38)

    y4 = y3 + 212
    for i, (title, bns) in enumerate([
        ("Wolf v4: Back", ["pale_mount_back_dire_mount_wolf"]),
        ("Wolf v4: Saddle", ["pale_mount_saddle_dire_mount_wolf"]),
        ("Wolf v4: Front", ["pale_mount_front_dire_mount_wolf"]),
        ("Wolf v4: Bare", ["pale_mount_back_dire_mount_wolf", "pale_mount_saddle_dire_mount_wolf", "pale_mount_front_dire_mount_wolf"]),
        ("Wolf v4: Injured", ["pale_mount_back_dire_mount_wolf", "pale_mount_saddle_dire_mount_wolf", "pale_mount_front_dire_mount_wolf", "pale_mount_inj_dire_mount_wolf"]),
        ("Wolf v4: Legless Wreck", ["pale_mount_wreck_wolf_living"]),
    ]):
        px = 20 + i * (pw + 8)
        _draw_box(d1, px, y4, pw, 195, title, dark=True)
        stamp(s1, px + pw // 2 - 4, y4 + (108 if "Wreck" in title else 92), bns, 1.48)

    y5 = y4 + 207
    for i, (title, bns) in enumerate([
        ("Hexwraith: Body 01", ["pale_ghost_spectral_knight_body_01"]),
        ("Hexwraith: Head 01", ["pale_ghost_spectral_knight_head_01"]),
        ("Hexwraith: Full 01", ["pale_ghost_spectral_knight_body_01", "pale_ghost_spectral_knight_head_01"]),
        ("Hexwraith v4: Horse Back+Sad", ["pale_mount_back_spectral_warhorse", "pale_mount_saddle_spectral_warhorse"]),
        ("Hexwraith v4: Horse Front", ["pale_mount_front_spectral_warhorse"]),
        ("Hexwraith v4: Horse Full", ["pale_mount_back_spectral_warhorse", "pale_mount_saddle_spectral_warhorse", "pale_mount_front_spectral_warhorse"]),
    ]):
        px = 20 + i * (pw + 8)
        _draw_box(d1, px, y5, pw, 235, title, dark=True)
        is_r = "Body" in title or "Head" in title or "Full 01" in title
        stamp(s1, px + pw // 2 - (0 if is_r else 6), y5 + (132 if is_r else 108), bns, 1.45 if is_r else 1.38)

    y6 = y5 + 245
    for i, (title, bns) in enumerate([
        ("Serpent v4+Gold [Light]", ["pale_mount_back_gilded_necroserpent", "pale_mount_saddle_gilded_necroserpent", "pale_marmor_back_nether_gold_serpent_armor", "pale_mount_front_gilded_necroserpent", "pale_marmor_front_nether_gold_serpent_armor"]),
        ("Boar v4+Ironmane [Light]", ["pale_mount_back_ironmane_boar", "pale_mount_saddle_ironmane_boar", "pale_marmor_back_ironmane_boar_armor", "pale_mount_front_ironmane_boar", "pale_marmor_front_ironmane_boar_armor"]),
        ("Camel v4+Scale [Light]", ["pale_mount_back_war_camel", "pale_mount_saddle_war_camel", "pale_marmor_back_scale_camel_barding", "pale_mount_front_war_camel", "pale_marmor_front_scale_camel_barding"]),
        ("Spider v4+Carapace [Light]", ["pale_mount_back_venomfang_spider", "pale_mount_saddle_venomfang_spider", "pale_marmor_back_spider_carapace", "pale_mount_front_venomfang_spider", "pale_marmor_front_spider_carapace"]),
        ("Hellhound v4+Spiked [Light]", ["pale_mount_back_hellhound", "pale_mount_saddle_hellhound", "pale_marmor_back_spiked_beast_armor_hellhound", "pale_mount_front_hellhound", "pale_marmor_front_spiked_beast_armor_hellhound"]),
        ("Hexwraith v4 Horse [Light]", ["pale_mount_back_spectral_warhorse", "pale_mount_saddle_spectral_warhorse", "pale_mount_front_spectral_warhorse"]),
    ]):
        px = 20 + i * (pw + 8)
        _draw_box(d1, px, y6, pw, 205, title, dark=False)
        stamp(s1, px + pw // 2 - 4, y6 + 100, bns, 1.32)

    s1.save(os.path.join(C.ART_DIR, "sample_sheet_mounts_layers.png"), "PNG", optimize=True)

    # Sheet #2: sample_sheet_riders_alignment.png
    W2, H2 = 1660, 1312
    s2 = Image.new("RGBA", (W2, H2), (22, 27, 19, 255))
    d2 = ImageDraw.Draw(s2)
    d2.text((20, 12), "V4 SAMPLE SHEET #2: ALL 8 MOUNT FAMILIES RIDER ALIGNMENT ON REAL bust_base_player (TIERED SOCKETS 1.16..1.32)", fill=(244, 236, 210, 255))
    d2.text((20, 30), "Guides: Orange = Socket Rim | Gold = Mount Cup | Cyan = Rider Eye Line | Right Inset = 1x Native", fill=(188, 202, 176, 255))

    def render_scene(canvas, cx, cy, zoom, layers):
        for item in layers:
            atl, sp, ox, oy, fl, sc = item[:6]
            am = item[6] if len(item) > 6 else 1.0
            C.paste_bb_sprite(canvas, cx, cy, atl, sp, ox=ox * zoom, oy=oy * zoom, flip=fl, scale=sc * zoom, alpha_mult=am)

    def m_layer(bn, flip=False, sc=1.0, am=1.0):
        return (atlas_map[bn], parsed_all[bn], 0, 0, flip, sc, am)

    cases = [
        ("1. Human (Kite+Spear) + Knight Warhorse + Knight Plate", [
            (img0, b0["bust_base_player"], 0, 4, False, 1.30),
            m_layer("pale_mount_back_knight_warhorse", sc=1.032), m_layer("pale_mount_saddle_knight_warhorse", sc=1.032), m_layer("pale_marmor_back_knight_barding", sc=1.032),
            (img0, b0["bust_naked_body_01"], -2, 27, False, 0.94), (img0, b0["bust_body_22"], -2, 27, False, 0.94),
            (img0, b0["bust_head_01"], -2, 27, False, 1.0), (img0, b0["bust_helmet_40"], -2, 27, False, 1.0),
            m_layer("pale_mount_front_knight_warhorse", sc=1.032), m_layer("pale_marmor_front_knight_barding", sc=1.032),
            m_layer("pale_tack_knight_warhorse", sc=1.032),
            (imgi, bi["shield_kite_01"], 1, 14, False, 1.0), (imgi, bi["icon_spear_03"], -14, 16, False, 1.0),
        ], 43, "Heavy Knight Socket=1.30 | 3/4 Dual-Eye Plate Chanfron"),
        ("2. Human (2H Polearm) + War Camel + Bronze Scale", [
            (img0, b0["bust_base_player"], 0, 4, False, 1.29),
            m_layer("pale_mount_back_war_camel", sc=1.032), m_layer("pale_mount_saddle_war_camel", sc=1.032), m_layer("pale_marmor_back_scale_camel_barding", sc=1.032),
            (img0, b0["bust_naked_body_01"], -2, 28, False, 0.94), (img0, b0["bust_body_22"], -2, 28, False, 0.94),
            (img0, b0["bust_head_01"], -2, 28, False, 1.0), (img0, b0["bust_helmet_01"], -2, 28, False, 1.0),
            m_layer("pale_mount_front_war_camel", sc=1.032), m_layer("pale_marmor_front_scale_camel_barding", sc=1.032),
            m_layer("pale_tack_war_camel", sc=1.032),
            (imgi, bi["icon_longaxe_01"], -10, 14, False, 1.0),
        ], 44, "War Camel Socket=1.29 | 3/4 Broad Muzzle & Scale Barding"),
        ("3. Barrow King (pale_lich) + Hellfire + Nether Iron", [
            (img0, b0["bust_base_player"], 0, 4, False, 1.32),
            m_layer("pale_mount_back_hellfire_destrier", sc=1.048), m_layer("pale_mount_saddle_hellfire_destrier", sc=1.048), m_layer("pale_marmor_back_nether_iron_barding", sc=1.048),
            (img_lich, b_lich["pale_lich_body"], -2, 32, False, 1.0), (img_lich, b_lich["pale_lich_armor"], -2, 32, False, 1.0),
            (img_lich, b_lich["pale_lich_head"], -2, 32, False, 1.0), (img_lich, b_lich["pale_lich_helmet"], -2, 32, False, 1.0),
            m_layer("pale_mount_front_hellfire_destrier", sc=1.048), m_layer("pale_marmor_front_nether_iron_barding", sc=1.048),
            m_layer("pale_tack_hellfire_destrier", sc=1.048),
            (imgi, bi["icon_named_longaxe_01"], -10, 18, False, 1.0),
        ], 47, "Hellfire + Nether Iron | Socket=1.32 Cap | Dual Flame Eyes"),
        ("4. Hexwraith Spectral Knight + v4 Spectral Horse", [
            (img0, b0["bust_base_player"], 0, 4, False, 1.26),
            m_layer("pale_mount_back_spectral_warhorse", am=246.0 / 255.0), m_layer("pale_mount_saddle_spectral_warhorse", am=246.0 / 255.0),
            (atlas_map["pale_ghost_spectral_knight_body_02"], parsed_all["pale_ghost_spectral_knight_body_02"], -3, 26, False, 1.0, 250.0 / 255.0),
            (atlas_map["pale_ghost_spectral_knight_head_02"], parsed_all["pale_ghost_spectral_knight_head_02"], -3, 26, False, 1.0, 250.0 / 255.0),
            m_layer("pale_mount_front_spectral_warhorse", am=246.0 / 255.0),
            m_layer("pale_tack_spectral_warhorse", am=246.0 / 255.0),
            (imgi, bi["icon_named_longaxe_01"], -10, 12, False, 1.0),
        ], 50, "5x10 Hexwraith + 3/4 Spectral Horse | Socket=1.26"),
        ("5. Necropolis Knight + Gilded Necroserpent + Nether Gold", [
            (img0, b0["bust_base_player"], 0, 4, False, 1.31),
            m_layer("pale_mount_back_gilded_necroserpent", sc=1.024), m_layer("pale_mount_saddle_gilded_necroserpent", sc=1.024), m_layer("pale_marmor_back_nether_gold_serpent_armor", sc=1.024),
            (img_kn, b_kn["pale_necropolis_knight_body"], -8, 28, False, 0.94), (img_kn, b_kn["pale_necropolis_knight_head"], -8, 28, False, 1.0),
            m_layer("pale_mount_front_gilded_necroserpent", sc=1.024), m_layer("pale_marmor_front_nether_gold_serpent_armor", sc=1.024),
            m_layer("pale_tack_gilded_necroserpent", sc=1.024),
            (imgi, bi["icon_named_longaxe_01"], -15, 14, False, 1.0),
        ], 44, "Gilded Serpent Socket=1.31 | Gliding Bust Base + Clear Rider Face"),
        ("6. Enemy Flipped Left + Ironmane Boar + Ironmane Armor", [
            (img0, b0["bust_base_player"], 0, 4, False, 1.28),
            m_layer("pale_mount_back_ironmane_boar", flip=True, sc=1.032), m_layer("pale_mount_saddle_ironmane_boar", flip=True, sc=1.032), m_layer("pale_marmor_back_ironmane_boar_armor", flip=True, sc=1.032),
            (img0, b0["bust_naked_body_01"], 2, 21, True, 0.94), (img0, b0["bust_body_22"], 2, 21, True, 0.94),
            (img0, b0["bust_head_01"], 2, 21, True, 1.0), (img0, b0["bust_helmet_40"], 2, 21, True, 1.0),
            m_layer("pale_mount_front_ironmane_boar", flip=True, sc=1.032), m_layer("pale_marmor_front_ironmane_boar_armor", flip=True, sc=1.032),
            m_layer("pale_tack_ironmane_boar", flip=True, sc=1.032),
            (imgi, bi["shield_kite_01"], -1, 12, True, 1.0), (imgi, bi["icon_spear_03"], 14, 10, True, 1.0),
        ], 37, "Ironmane Boar Socket=1.28 | Dual Tusks & Dual Eyes Clear"),
    ]

    pw_r, ph_r = 532, 476
    for idx, (title, layers, eye_y, note) in enumerate(cases):
        col, row = idx % 3, idx // 3
        px, py = 20 + col * (pw_r + 12), 56 + row * (ph_r + 12)
        d2.rectangle([px, py, px + pw_r, py + ph_r], fill=(58, 79, 40, 255), outline=(96, 120, 74, 255), width=1)
        d2.text((px + 10, py + 8), title, fill=(246, 240, 218, 255))
        d2.text((px + 10, py + 24), note, fill=(198, 212, 182, 255))
        zoom, cx, cy = 1.98, px + 175, py + 282
        for gy, gcol, glbl in [(-77, (215, 138, 60, 200), "Rim"), (-64, (235, 208, 92, 170), "Cup"), (eye_y, (90, 228, 245, 190), f"Eye y=+{eye_y}")]:
            sy = int(round(cy - gy * zoom))
            d2.line([(px + 14, sy), (px + pw_r - 14, sy)], fill=gcol, width=1)
            d2.text((px + 12, sy - 13), glbl, fill=gcol[:3] + (255,))
        d2.line([(cx, py + 46), (cx, py + ph_r - 26)], fill=(86, 110, 66, 160), width=1)
        render_scene(s2, cx, cy, zoom, layers)
        ix, iy, iw, ih = px + pw_r - 160, py + ph_r - 182, 150, 172
        d2.rectangle([ix, iy, ix + iw, iy + ih], fill=(48, 66, 33, 255), outline=(88, 110, 68, 255), width=1)
        d2.text((ix + 6, iy + 4), "1x Native Grass", fill=(204, 216, 188, 255))
        render_scene(s2, ix + (85 if "Flipped" in title else 62), iy + 96, 1.0, layers)

    by = 56 + 2 * (ph_r + 12) + 4
    bh = 228
    bx0 = 20
    _draw_box(d2, bx0, by, pw_r, bh, "Strip A: Hyena+Spiked (1.18) | Hellhound+Bone (1.24) | Wolf+Leather (1.18)", dark=True)
    for ox_c, mid, akey, fam_oy, s_sc in [
        (88, "frenzied_hyena", "spiked_beast_armor_hyena", 20, 1.18),
        (264, "hellhound", "bone_plate_beast_armor_hellhound", 20, 1.24),
        (440, "dire_mount_wolf", "leather_beast_armor_wolf", 17, 1.18),
    ]:
        render_scene(s2, bx0 + ox_c, by + 132, 1.0, [
            (img0, b0["bust_base_player"], 0, 4, False, s_sc),
            m_layer(f"pale_mount_back_{mid}"), m_layer(f"pale_mount_saddle_{mid}"), m_layer(f"pale_marmor_back_{akey}"),
            (img0, b0["bust_naked_body_01"], -2, fam_oy, False, 0.94), (img0, b0["bust_body_22"], -2, fam_oy, False, 0.94),
            (img0, b0["bust_head_01"], -2, fam_oy, False, 1.0), (img0, b0["bust_helmet_01"], -2, fam_oy, False, 1.0),
            m_layer(f"pale_mount_front_{mid}"), m_layer(f"pale_marmor_front_{akey}"),
            m_layer(f"pale_tack_{mid}"),
            (atlas_map["pale_rein_mail"], parsed_all["pale_rein_mail"], 0, -7 if fam_oy == 17 else -6, False, 1.0),
        ])
    bx1 = 20 + (pw_r + 12)
    _draw_box(d2, bx1, by, pw_r, bh, "Strip B: Unicorn+Blessed (1.28) | Spider+Carapace (1.24)", dark=True)
    for ox_c, mid, akey, s_sc, m_sc, ry in [
        (138, "unicorn", "blessed_barding", 1.28, 1.016, 27),
        (392, "venomfang_spider", "spider_carapace", 1.24, 1.033, 20),
    ]:
        render_scene(s2, bx1 + ox_c, by + 132, 1.10, [
            (img0, b0["bust_base_player"], 0, 4, False, s_sc),
            m_layer(f"pale_mount_back_{mid}", sc=m_sc), m_layer(f"pale_mount_saddle_{mid}", sc=m_sc), m_layer(f"pale_marmor_back_{akey}", sc=m_sc),
            (img0, b0["bust_naked_body_01"], -2, ry, False, 0.94), (img0, b0["bust_body_22"], -2, ry, False, 0.94),
            (img0, b0["bust_head_01"], -2, ry, False, 1.0), (img0, b0["bust_helmet_40"], -2, ry, False, 1.0),
            m_layer(f"pale_mount_front_{mid}", sc=m_sc), m_layer(f"pale_marmor_front_{akey}", sc=m_sc),
            m_layer(f"pale_tack_{mid}", sc=m_sc),
            (atlas_map["pale_rein_mail"], parsed_all["pale_rein_mail"], 0, 0 if ry == 27 else -6, False, m_sc),
        ])
    bx2 = 20 + 2 * (pw_r + 12)
    _draw_box(d2, bx2, by, pw_r, bh, "Strip C: Dismount Restored (1.00x, 0 Drift) | Undead Wrecks", dark=True)
    render_scene(s2, bx2 + 95, by + 132, 1.05, [
        (img0, b0["bust_base_player"], 0, 0, False, 1.0),
        (img0, b0["bust_naked_body_01"], 0, 0, False, 1.0), (img0, b0["bust_body_22"], 0, 0, False, 1.0),
        (img0, b0["bust_head_01"], 0, 0, False, 1.0), (img0, b0["bust_helmet_40"], 0, 0, False, 1.0),
        (imgi, bi["shield_kite_01"], 0, 0, False, 1.0), (imgi, bi["icon_spear_03"], 0, 0, False, 1.0),
    ])
    render_scene(s2, bx2 + 275, by + 138, 1.0, [m_layer("pale_mount_wreck_horse_undead")])
    render_scene(s2, bx2 + 442, by + 138, 1.0, [m_layer("pale_mount_wreck_serpent_undead")])

    d2.text((20, H2 - 22), "v4 Overhaul Complete: 151 Mount Variants + 16 3D Armors + 159 Wrecks + 5x10 Hexwraith + 46 Tack = 921 Brushes across 8 .brush Atlases.", fill=(185, 240, 170, 255))
    s2.save(os.path.join(C.ART_DIR, "sample_sheet_riders_alignment.png"), "PNG", optimize=True)


def export_variant_icons_70x70(variants_all):
    """Export crisp left-facing 70x70 head/shoulder icons matching existing stash icon framing & transparency."""
    from PIL import ImageFilter
    os.makedirs(C.ITEMS_MOUNTS_ICON_DIR, exist_ok=True)
    # Tight head + neck + chest crop box in 1024x1024 right-facing master space (then flipped left to match vanilla!)
    fam_crops = {
        "horse":     (475, 118, 972, 615),
        "camel":     (465, 100, 975, 610),
        "wolf":      (485, 220, 970, 705),
        "hyena":     (485, 215, 970, 700),
        "boar":      (475, 245, 985, 755),
        "spider":    (460, 265, 975, 780),
        "hellhound": (485, 215, 970, 700),
        "serpent":   (455, 85,  990, 620),
    }
    unicorn_crop = (480, 52, 995, 567)

    count = 0
    for vi in (0, 1, 2, 3):
        for mid, rec in sorted(variants_all[vi].items()):
            # Keep existing hand-curated v0 icons untouched except refreshing unicorn v0 to show the bold new long horn!
            if vi == 0 and mid != "unicorn":
                continue
            fam = rec["family"]
            x0, y0, x1, y1 = unicorn_crop if mid == "unicorn" else fam_crops[fam]
            im = Image.fromarray(rec["rgba"], "RGBA").crop((x0, y0, x1, y1))
            im = im.transpose(Image.Transpose.FLIP_LEFT_RIGHT)
            # Soft diagonal torso vignette along the bottom-right shoulder edge (matches existing 70x70 icon look!)
            arr = np.array(im, dtype=np.float32)
            ch, cw = arr.shape[:2]
            yy, xx = np.mgrid[0:ch, 0:cw].astype(np.float32)
            u, v = xx / max(1.0, cw - 1.0), yy / max(1.0, ch - 1.0)
            # Gently taper lower-right corner & bottom edge so bust floats cleanly inside 70x70 without square cut lines
            fade_r = 1.0 - C.quintic_smoothstep(0.84, 1.0, u) * C.quintic_smoothstep(0.42, 0.92, v)
            fade_b = 1.0 - C.quintic_smoothstep(0.86, 1.0, v)
            arr[:, :, 3] *= np.clip(fade_r * fade_b, 0.0, 1.0)
            arr[arr[:, :, 3] < 8.0, 3] = 0.0
            # Fit cleanly inside 68x68 centered on 70x70 transparent canvas
            trimmed = Image.fromarray(np.clip(np.round(arr), 0, 255).astype(np.uint8), "RGBA")
            bb = trimmed.getbbox()
            if bb is not None:
                trimmed = trimmed.crop(bb)
            tw, th = trimmed.size
            sc = min(66.0 / max(1, tw), 66.0 / max(1, th))
            nw, nh = max(1, int(round(tw * sc))), max(1, int(round(th * sc)))
            small = trimmed.resize((nw, nh), Image.Resampling.LANCZOS)
            # Subtle crispness boost for 70x70 inventory readability
            r_ch, g_ch, b_ch, a_ch = small.split()
            rgb_sharp = Image.merge("RGB", (r_ch, g_ch, b_ch)).filter(ImageFilter.UnsharpMask(radius=0.8, percent=55, threshold=2))
            small = Image.merge("RGBA", (*rgb_sharp.split(), a_ch))
            out_im = Image.new("RGBA", (70, 70), (0, 0, 0, 0))
            out_im.paste(small, ((70 - nw) // 2, (70 - nh) // 2))
            out_arr = np.array(out_im, dtype=np.float32)
            out_arr[out_arr[:, :, 3] < 8.0, 3] = 0.0
            out_arr = C.rgb_pre_diffuse(out_arr, alpha_thresh=140, iterations=6)
            semi = (out_arr[:, :, 3] > 0.0) & (out_arr[:, :, 3] < 224.0)
            luma_e = 0.299 * out_arr[:, :, 0] + 0.587 * out_arr[:, :, 1] + 0.114 * out_arr[:, :, 2]
            hi_semi = semi & (luma_e > 168.0)
            if np.any(hi_semi):
                scale_d = (164.0 / np.maximum(luma_e[hi_semi], 1.0))[:, None]
                out_arr[hi_semi, :3] *= scale_d
            if rec["spill"] != "none":
                out_arr = C.enforce_zero_spill(out_arr, rec["spill"])
            out_u8 = np.clip(np.round(out_arr), 0, 255).astype(np.uint8)
            if rec["spill"] == "green":
                out_u8[:, :, 1] = np.minimum(out_u8[:, :, 1], np.maximum(out_u8[:, :, 0], out_u8[:, :, 2]))
            m = C.check_edge_metrics(f"icon_{mid}_v{vi}", out_u8, rec["spill"])
            assert m["allSpill"] == 0.0 and m["edgeSpill"] == 0.0 and m["whiteEdgePx"] == 0, f"Icon QA fail: {m}"
            fn = f"pale_mount_{mid}_70x70.png" if vi == 0 else f"pale_mount_{mid}_v{vi}_70x70.png"
            Image.fromarray(out_u8, "RGBA").save(os.path.join(C.ITEMS_MOUNTS_ICON_DIR, fn), "PNG", optimize=True)
            count += 1
    print(f"  Exported & audited {count} crisp 70x70 mount icons (0 spill, 0 white edge)!")


def export_variant_icons_from_atlases(atlas_map, parsed_all):
    """Fast path (--finish-post): export crisp left-facing 70x70 head/shoulder icons directly from the 7 verified atlases."""
    from PIL import ImageFilter
    os.makedirs(C.ITEMS_MOUNTS_ICON_DIR, exist_ok=True)
    mids = [
        ("nag", "horse"), ("warhorse", "horse"), ("knight_warhorse", "horse"), ("sanctum_warhorse", "horse"), ("unicorn", "horse"),
        ("bone_nag", "horse"), ("bone_warhorse", "horse"), ("rotten_warhorse", "horse"), ("hellfire_destrier", "horse"), ("nightmare", "horse"),
        ("dire_mount_wolf", "wolf"), ("tamed_direwolf", "wolf"), ("frenzied_direwolf", "wolf"), ("rotten_wolf", "wolf"),
        ("undead_direwolf", "wolf"), ("frenzied_hellwolf", "wolf"), ("hellwolf_king", "wolf"),
        ("tamed_hyena", "hyena"), ("frenzied_hyena", "hyena"), ("rotten_hyena", "hyena"), ("frenzied_rotten_hyena", "hyena"),
        ("war_boar", "boar"), ("ironmane_boar", "boar"), ("rotten_boar", "boar"), ("ironmane_rotten_boar", "boar"),
        ("camel", "camel"), ("war_camel", "camel"), ("bone_camel", "camel"), ("bone_war_camel", "camel"),
        ("spider", "spider"), ("venomfang_spider", "spider"), ("rotten_spider", "spider"), ("undead_spider", "spider"),
        ("hellhound", "hellhound"),
        ("serpent_mount", "serpent"), ("necroserpent", "serpent"), ("gilded_necroserpent", "serpent"),
    ]
    # Tight head + neck + chest crop inside 180x160 upright canvas centered at (80, 74)
    fam_crops = {
        "horse":     (76, 26, 166, 116),
        "camel":     (74, 22, 166, 114),
        "wolf":      (78, 42, 164, 128),
        "hyena":     (78, 40, 164, 126),
        "boar":      (76, 46, 166, 136),
        "spider":    (74, 48, 164, 138),
        "hellhound": (78, 40, 166, 128),
        "serpent":   (72, 20, 170, 118),
    }
    unicorn_crop = (76, 14, 172, 110)
    green_exempt = {"venomfang_spider", "frenzied_rotten_hyena", "ironmane_rotten_boar", "bone_warhorse", "undead_direwolf", "hellwolf_king", "bone_war_camel", "undead_spider", "necroserpent", "gilded_necroserpent"}

    count = 0
    for vi in (0, 1, 2, 3):
        suf = "" if vi == 0 else f"_v{vi}"
        for mid, fam in mids:
            if vi == 0 and mid != "unicorn":
                continue
            canv = Image.new("RGBA", (180, 160), (0, 0, 0, 0))
            for part in ("back", "saddle", "front"):
                bn = f"pale_mount_{part}_{mid}{suf}"
                C.paste_bb_sprite(canv, 80, 74, atlas_map[bn], parsed_all[bn])
            x0, y0, x1, y1 = unicorn_crop if mid == "unicorn" else fam_crops[fam]
            im = canv.crop((x0, y0, x1, y1)).transpose(Image.Transpose.FLIP_LEFT_RIGHT)
            arr = np.array(im, dtype=np.float32)
            ch, cw = arr.shape[:2]
            yy, xx = np.mgrid[0:ch, 0:cw].astype(np.float32)
            u, v = xx / max(1.0, cw - 1.0), yy / max(1.0, ch - 1.0)
            fade_r = 1.0 - C.quintic_smoothstep(0.84, 1.0, u) * C.quintic_smoothstep(0.42, 0.92, v)
            fade_b = 1.0 - C.quintic_smoothstep(0.86, 1.0, v)
            arr[:, :, 3] *= np.clip(fade_r * fade_b, 0.0, 1.0)
            arr[arr[:, :, 3] < 8.0, 3] = 0.0
            trimmed = Image.fromarray(np.clip(np.round(arr), 0, 255).astype(np.uint8), "RGBA")
            bb = trimmed.getbbox()
            if bb is not None:
                trimmed = trimmed.crop(bb)
            tw, th = trimmed.size
            sc = min(66.0 / max(1, tw), 66.0 / max(1, th))
            nw, nh = max(1, int(round(tw * sc))), max(1, int(round(th * sc)))
            small = trimmed.resize((nw, nh), Image.Resampling.LANCZOS)
            r_ch, g_ch, b_ch, a_ch = small.split()
            rgb_sharp = Image.merge("RGB", (r_ch, g_ch, b_ch)).filter(ImageFilter.UnsharpMask(radius=0.8, percent=45, threshold=2))
            small = Image.merge("RGBA", (*rgb_sharp.split(), a_ch))
            out_im = Image.new("RGBA", (70, 70), (0, 0, 0, 0))
            out_im.paste(small, ((70 - nw) // 2, (70 - nh) // 2))
            out_arr = np.array(out_im, dtype=np.float32)
            out_arr[out_arr[:, :, 3] < 8.0, 3] = 0.0
            sp_mode = "none" if mid in green_exempt else "green"
            out_arr = C.rgb_pre_diffuse(out_arr, alpha_thresh=140, iterations=6)
            semi = (out_arr[:, :, 3] > 0.0) & (out_arr[:, :, 3] < 224.0)
            luma_e = 0.299 * out_arr[:, :, 0] + 0.587 * out_arr[:, :, 1] + 0.114 * out_arr[:, :, 2]
            hi_semi = semi & (luma_e > 168.0)
            if np.any(hi_semi):
                scale_d = (164.0 / np.maximum(luma_e[hi_semi], 1.0))[:, None]
                out_arr[hi_semi, :3] *= scale_d
            if sp_mode != "none":
                out_arr = C.enforce_zero_spill(out_arr, sp_mode)
            out_u8 = np.clip(np.round(out_arr), 0, 255).astype(np.uint8)
            if sp_mode == "green":
                out_u8[:, :, 1] = np.minimum(out_u8[:, :, 1], np.maximum(out_u8[:, :, 0], out_u8[:, :, 2]))
            m = C.check_edge_metrics(f"icon_{mid}_v{vi}", out_u8, sp_mode)
            assert m["allSpill"] == 0.0 and m["edgeSpill"] == 0.0 and m["whiteEdgePx"] == 0, f"Icon QA fail: {m}"
            fn = f"pale_mount_{mid}_70x70.png" if vi == 0 else f"pale_mount_{mid}_v{vi}_70x70.png"
            Image.fromarray(out_u8, "RGBA").save(os.path.join(C.ITEMS_MOUNTS_ICON_DIR, fn), "PNG", optimize=True)
            count += 1
    print(f"  Exported & audited {count} crisp 70x70 mount icons from atlases (0 spill, 0 white edge)!")


def render_all_151_variants_review_sheets(atlas_map, parsed_all, sock, cups):
    """Render comprehensive review contact sheets inspecting ALL 151 mount variants + unicorn armor clearance + icons + wrecks."""
    groups = [
        ("review_variants_part1_horses_camels.png", "ALL 151 VARIANTS PART 1: HORSES (10x4 + SPECTRALx3) & CAMELS (4x4)", [
            ("nag", "horse"), ("warhorse", "horse"), ("knight_warhorse", "horse"), ("sanctum_warhorse", "horse"), ("unicorn", "horse"),
            ("bone_nag", "horse"), ("bone_warhorse", "horse"), ("rotten_warhorse", "horse"), ("hellfire_destrier", "horse"), ("nightmare", "horse"),
            ("spectral_warhorse", "horse"),
            ("camel", "camel"), ("war_camel", "camel"), ("bone_camel", "camel"), ("bone_war_camel", "camel"),
        ]),
        ("review_variants_part2_wolves_hyenas_boars.png", "ALL 151 VARIANTS PART 2: WOLVES (7x4), HYENAS (4x4) & BOARS (4x4)", [
            ("dire_mount_wolf", "wolf"), ("tamed_direwolf", "wolf"), ("frenzied_direwolf", "wolf"), ("rotten_wolf", "wolf"),
            ("undead_direwolf", "wolf"), ("frenzied_hellwolf", "wolf"), ("hellwolf_king", "wolf"),
            ("tamed_hyena", "hyena"), ("frenzied_hyena", "hyena"), ("rotten_hyena", "hyena"), ("frenzied_rotten_hyena", "hyena"),
            ("war_boar", "boar"), ("ironmane_boar", "boar"), ("rotten_boar", "boar"), ("ironmane_rotten_boar", "boar"),
        ]),
        ("review_variants_part3_spiders_hellhound_serpents.png", "ALL 151 VARIANTS PART 3: SPIDERS (4x4), HELLHOUND (1x4) & SERPENTS (3x4)", [
            ("spider", "spider"), ("venomfang_spider", "spider"), ("rotten_spider", "spider"), ("undead_spider", "spider"),
            ("hellhound", "hellhound"),
            ("serpent_mount", "serpent"), ("necroserpent", "serpent"), ("gilded_necroserpent", "serpent"),
        ]),
    ]

    pw, ph = 336, 178
    for fn, title, rows in groups:
        W_s = 20 * 2 + 4 * pw + 3 * 8
        H_s = 56 + len(rows) * (ph + 6) + 20
        sheet = Image.new("RGBA", (W_s, H_s), (22, 27, 19, 255))
        draw = ImageDraw.Draw(sheet)
        draw.text((20, 12), title, fill=(244, 236, 210, 255))
        draw.text((20, 30), "Left = 1.24x Detail on Tiered Pedestal | Right Inset = 1x Native Tactical Grass | Species identity strictly dominates intra-species variants", fill=(185, 202, 174, 255))
        for r_idx, (mid, fam) in enumerate(rows):
            cup = cups[fam]
            ts = TIER_SCALES.get(mid, 1.0)
            eff_sock = min(1.32, cup["socket_scale"] * ts)
            eff_m = ts * (eff_sock / (cup["socket_scale"] * ts))
            n_vars = 3 if mid == "spectral_warhorse" else 4
            for vi in range(n_vars):
                suf = "" if vi == 0 else f"_v{vi}"
                px = 20 + vi * (pw + 8)
                py = 52 + r_idx * (ph + 6)
                _draw_box(draw, px, py, pw, ph, f"{mid}  v{vi}", dark=True)
                # Left 1.22x detail
                cx1, cy1 = px + 92, py + 94
                sc1 = 1.18
                C.paste_bb_sprite(sheet, cx1, cy1, sock["atlas"], sock["sp"], ox=0, oy=cup["socket_oy"] * sc1, scale=eff_sock * sc1)
                for layer in ["back", "saddle", "front"]:
                    bn = f"pale_mount_{layer}_{mid}{suf}"
                    C.paste_bb_sprite(sheet, cx1, cy1, atlas_map[bn], parsed_all[bn], scale=sc1 * eff_m)
                C.paste_bb_sprite(sheet, cx1, cy1, atlas_map[f"pale_tack_{mid}"], parsed_all[f"pale_tack_{mid}"], scale=sc1 * eff_m)
                # Right 1x native inset
                draw.rectangle([px + 196, py + 22, px + pw - 6, py + ph - 6], fill=(46, 63, 32, 255), outline=(78, 98, 62, 255))
                cx2, cy2 = px + 260, py + 98
                C.paste_bb_sprite(sheet, cx2, cy2, sock["atlas"], sock["sp"], ox=0, oy=cup["socket_oy"], scale=eff_sock)
                for layer in ["back", "saddle", "front"]:
                    bn = f"pale_mount_{layer}_{mid}{suf}"
                    C.paste_bb_sprite(sheet, cx2, cy2, atlas_map[bn], parsed_all[bn], scale=eff_m)
                C.paste_bb_sprite(sheet, cx2, cy2, atlas_map[f"pale_tack_{mid}"], parsed_all[f"pale_tack_{mid}"], scale=eff_m)
        out_p = os.path.join(C.ART_DIR, fn)
        sheet.save(out_p, "PNG", optimize=True)
        print(f"  Saved {out_p} ({W_s}x{H_s})")

    # Sheet 4: Unicorn Horn + Blessed/Knight Barding + Sanctum + Variant Icons + Variant Wrecks
    W4, H4 = 1660, 1180
    s4 = Image.new("RGBA", (W4, H4), (22, 27, 19, 255))
    d4 = ImageDraw.Draw(s4)
    d4.text((20, 12), "REVIEW SHEET #4: UNICORN HORN CLEARANCE (BARE / BLESSED / KNIGHT) + SANCTUM + VARIANT 70x70 ICONS + PER-VARIANT WRECKS", fill=(244, 236, 210, 255))
    cup_h = cups["horse"]
    uni_cases = [
        ("Unicorn v0 Bare", "unicorn", "", ""),
        ("Unicorn v0 + Blessed Barding", "unicorn", "", "blessed_barding"),
        ("Unicorn v1 + Blessed Barding", "unicorn", "_v1", "blessed_barding"),
        ("Unicorn v2 + Knight Barding", "unicorn", "_v2", "knight_barding"),
        ("Unicorn v0 + Blessed [Damaged]", "unicorn", "", "blessed_barding_damaged"),
        ("Sanctum v0 + Blessed (No Horn!)", "sanctum_warhorse", "", "blessed_barding"),
    ]
    pw_u, ph_u = 264, 270
    for i, (lbl, mid, suf, arm) in enumerate(uni_cases):
        px = 20 + i * (pw_u + 8)
        py = 44
        _draw_box(d4, px, py, pw_u, ph_u, lbl, dark=True)
        ts = TIER_SCALES.get(mid, 1.0)
        eff_sock = min(1.32, cup_h["socket_scale"] * ts)
        eff_m = ts * (eff_sock / (cup_h["socket_scale"] * ts))
        # Top 1.45x closeup
        cx, cy, sc = px + 118, py + 115, 1.42
        C.paste_bb_sprite(s4, cx, cy, sock["atlas"], sock["sp"], ox=0, oy=cup_h["socket_oy"] * sc, scale=eff_sock * sc)
        bns = [f"pale_mount_back_{mid}{suf}", f"pale_mount_saddle_{mid}{suf}"]
        if arm:
            bns.append("pale_marmor_back_" + arm)
        bns.append(f"pale_mount_front_{mid}{suf}")
        if arm:
            bns.append("pale_marmor_front_" + arm)
        bns.append(f"pale_tack_{mid}")
        for bn in bns:
            C.paste_bb_sprite(s4, cx, cy, atlas_map[bn], parsed_all[bn], scale=sc * eff_m)
        # Bottom-right 1x native inset
        d4.rectangle([px + 132, py + 162, px + pw_u - 6, py + ph_u - 6], fill=(46, 63, 32, 255), outline=(78, 98, 62, 255))
        cx2, cy2 = px + 190, py + 220
        C.paste_bb_sprite(s4, cx2, cy2, sock["atlas"], sock["sp"], ox=0, oy=cup_h["socket_oy"], scale=eff_sock)
        for bn in bns:
            C.paste_bb_sprite(s4, cx2, cy2, atlas_map[bn], parsed_all[bn], scale=eff_m)

    # Row 2: Sample of 40 Variant 70x70 Icons across all 8 families (v0..v3)
    d4.text((20, 328), "SAMPLE 70x70 VARIANT ICONS (v0..v3 LEFT-FACING BUSTS ACROSS ALL 8 FAMILIES + UNICORN LONG HORN)", fill=(240, 224, 172, 255))
    icon_mids = ["unicorn", "warhorse", "bone_warhorse", "camel", "dire_mount_wolf", "tamed_hyena", "war_boar", "spider", "hellhound", "serpent_mount"]
    for ci, mid in enumerate(icon_mids):
        for vi in range(4):
            fn = f"pale_mount_{mid}_70x70.png" if vi == 0 else f"pale_mount_{mid}_v{vi}_70x70.png"
            ip = os.path.join(C.ITEMS_MOUNTS_ICON_DIR, fn)
            if not os.path.exists(ip):
                continue
            ic = Image.open(ip).convert("RGBA")
            ix = 20 + ci * 162 + (vi % 2) * 76
            iy = 352 + (vi // 2) * 92
            d4.rectangle([ix, iy, ix + 72, iy + 86], fill=(44, 52, 36, 255), outline=(88, 102, 74, 255))
            s4.alpha_composite(ic, (ix + 1, iy + 1))
            d4.text((ix + 4, iy + 72), f"{mid[:7]} v{vi}", fill=(224, 218, 196, 255))

    # Row 3: Sample of Per-Mount Per-Variant Wrecks (matching coat/scales/cracks!)
    d4.text((20, 554), "SAMPLE PER-MOUNT PER-VARIANT LEGLESS GROUND WRECKS (144 TOTAL IN pale_mounts_wrecks.brush)", fill=(240, 224, 172, 255))
    wreck_sample_mids = ["warhorse", "bone_warhorse", "camel", "dire_mount_wolf", "tamed_hyena", "war_boar", "spider", "hellhound", "serpent_mount", "gilded_necroserpent"]
    for ri, mid in enumerate(wreck_sample_mids):
        row_g = ri // 2
        col_g = ri % 2
        for vi in range(4):
            wb = f"pale_mount_wreck_{mid}_v{vi}"
            wx = 20 + col_g * 816 + vi * 202
            wy = 578 + row_g * 116
            _draw_box(d4, wx, wy, 196, 110, f"{mid[:11]} v{vi}", dark=(vi % 2 == 0))
            C.paste_bb_sprite(s4, wx + 98, wy + 64, atlas_map[wb], parsed_all[wb], scale=0.96)

    out_p4 = os.path.join(C.ART_DIR, "review_unicorn_and_icons_wrecks.png")
    s4.save(out_p4, "PNG", optimize=True)
    print(f"  Saved {out_p4} ({W4}x{H4})")


if __name__ == "__main__":
    main()
