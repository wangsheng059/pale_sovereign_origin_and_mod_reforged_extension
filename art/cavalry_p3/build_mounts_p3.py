"""
Pale Sovereign Cavalry System P3 - 259 base brushes and 43 tack brushes across 4 atlases
  1) brushes/pale_mounts.brush + gfx/pale_mounts_atlas.png (152 brushes):
       - All 34 mounts x 4 layers (back, saddle, front, inj) = 136
       - Bespoke Hexwraith spectral_warhorse x 3 layers = 3
       - All 13 legless ground wreck decals (6 living + 7 undead; unicorn excluded) = 13
  2) brushes/pale_mounts_armors.brush + gfx/pale_mounts_armors_atlas.png (92 brushes):
       - All 14 mount armors x intact/damaged x back/front + 3 cross-family beast armors
         individually conformed to wolf, hyena, and hellhound!
  3) brushes/pale_mounts_spectral.brush + gfx/pale_mounts_spectral_atlas.png (15 brushes):
       - Warhammer 3 Hexwraiths Spectral Knight 5 bodies (01..05) x 10 heads (01..10)
  4) Camp UI upright transparent previews: gfx/ui/mounts/preview/*.png + manifest.json
  5) Icon-handoff composites for @art-icons-worker: sprites_upright/full_composites/{mount_*,armor_*}.png
  6) Full visual review contact sheets:
       - phase2_sheet_all_mounts.png
       - phase2_sheet_all_armors.png
       - phase2_sheet_spectral_knights_5x10.png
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


def split_mount_4layers(rgba_1024, family, blood_style, spill_mode):
    """Split a 1024x1024 warped mount into back, saddle, front, and injury layers."""
    if family == "wolf":
        front_poly = [
            (482, 405), (492, 336), (545, 220), (640, 190), (998, 190),
            (998, 755), (435, 755), (382, 615), (362, 495), (376, 442), (438, 434),
        ]
        seam_pts = [(366, 488), (380, 444), (438, 435), (482, 406)]
        saddle_poly = [
            (262, 385), (328, 285), (402, 285), (465, 336), (528, 320),
            (535, 430), (475, 515), (368, 520), (262, 468),
        ]
        back_poly = [(35, 250), (318, 250), (355, 368), (505, 368), (510, 755), (35, 755)]
        wounds = [
            {"kind": "slash", "pts": [(512, 535), (566, 586), (620, 622)], "w": 13},
            {"kind": "slash", "pts": [(542, 592), (594, 632), (636, 654)], "w": 9},
            {"kind": "slash", "pts": [(612, 424), (660, 462)], "w": 9},
            {"kind": "drip", "x": 572, "y": 590, "len": 58, "w": 7},
            {"kind": "drip", "x": 614, "y": 622, "len": 44, "w": 6},
            {"kind": "splatter", "x": 558, "y": 572, "rx": 20, "ry": 13},
        ]
    elif family == "serpent":
        # Upright coiled rearing king-cobra silhouette: tall vertical hood (y=40..540) + coiled chest in front of rider!
        seam_pts = [(215, 448), (235, 424), (252, 401), (268, 390),
                    (285, 392), (311, 409), (341, 425), (376, 437),
                    (413, 442), (444, 439), (470, 424), (488, 397)]
        front_poly = [
            (488, 390), (522, 330), (535, 195), (568, 45), (1012, 45),
            (1012, 815), (430, 815), (398, 675), (364, 595), (263, 538), (238, 473),
        ] + seam_pts
        saddle_poly = [
            (244, 460), (294, 392), (326, 342), (398, 342), (442, 394),
            (488, 404), (520, 400), (525, 500), (465, 580), (366, 632),
            (244, 616), (236, 548),
        ]
        back_poly = [(25, 290), (322, 290), (355, 435), (505, 435), (510, 815), (25, 815)]
        wounds = [
            {"kind": "slash", "pts": [(592, 278), (656, 326), (712, 360)], "w": 13},
            {"kind": "slash", "pts": [(572, 578), (636, 622), (694, 652)], "w": 13},
            {"kind": "slash", "pts": [(620, 428), (682, 472)], "w": 10},
            {"kind": "drip", "x": 656, "y": 332, "len": 58, "w": 7},
            {"kind": "drip", "x": 642, "y": 626, "len": 48, "w": 6},
            {"kind": "splatter", "x": 635, "y": 465, "rx": 22, "ry": 14},
        ]
    else:
        # All other 6 families (horse, hyena, boar, camel, spider, hellhound) share the exact v3 saddle template!
        front_poly = [
            (478, 462), (488, 390), (522, 330), (576, 320), (618, 220),
            (740, 150), (1012, 150), (1012, 795), (430, 795),
            (398, 675), (364, 595), (366, 502), (402, 486), (446, 480), (470, 470),
        ]
        seam_pts = [(368, 504), (402, 488), (446, 482), (470, 470), (480, 456)]
        saddle_poly = [
            (244, 460), (294, 392), (326, 342), (398, 342), (442, 394),
            (488, 404), (520, 400), (525, 500), (465, 580), (366, 632),
            (244, 616), (236, 548),
        ]
        back_poly = [(25, 290), (322, 290), (355, 435), (505, 435), (510, 795), (25, 795)]
        wounds = [
            {"kind": "slash", "pts": [(538, 608), (595, 650), (650, 678)], "w": 13},
            {"kind": "slash", "pts": [(564, 658), (612, 692), (656, 708)], "w": 10},
            {"kind": "slash", "pts": [(645, 435), (690, 476), (722, 505)], "w": 10},
            {"kind": "drip", "x": 600, "y": 656, "len": 60, "w": 7},
            {"kind": "drip", "x": 642, "y": 678, "len": 46, "w": 6},
            {"kind": "splatter", "x": 584, "y": 636, "rx": 21, "ry": 13},
        ]

    if family in ("horse", "camel"):
        # The near saddle flap passes in front of the rider's rounded bust.
        # Leave the far cantle behind the rider; follow the leather seat edge.
        seam_pts = [(215, 448), (235, 424), (252, 401), (268, 390),
                    (285, 392), (311, 409), (341, 425), (376, 437),
                    (413, 442), (444, 439), (470, 424), (488, 397)]
        front_poly = front_poly[1:10] + [(364, 595), (263, 538), (238, 473)] + seam_pts
    front_m = C.soft_mask(C.poly_mask((H, W), front_poly), blur_r=1.8)
    front = C.apply_mask(rgba_1024, front_m)
    front = C.add_ink_seam(front, seam_pts, width=5)
    if family in ("horse", "camel", "serpent"):
        # A narrow leather roll and two brass tacks separate the near saddle
        # from both mail and cloth without baking a rider into the mount.
        edge = seam_pts[1:]
        for dy, width, rgb in [(10, 26, (32, 21, 16)), (9, 15, (88, 54, 33)), (5, 5, (164, 111, 69))]:
            front = C.add_ink_seam(front, [(x, y + dy) for x, y in edge], width, (*rgb, 245))
        for x, y in [(270, 402), (454, 444)]:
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
                        help="Preserve approved rear and unrelated armor plates, including their existing damage patterns.")
    args = parser.parse_args()
    sock = C.measure_socket_pedestal()
    print(f"0) Measured real vanilla bust_base_player: cx={sock['cx']:.2f} A={sock['A']:.2f} Y_ends={sock['Y_ends']:.2f} dY={sock['dY']:.2f}")

    # Exact target pedestal cups for all 8 families (matching mounts_visuals.nut v4 SocketScale!)
    cups = {
        "horse":     C.compute_cup_params(sock, socket_scale=1.16, socket_oy=4.0, inset_x=4.54, h_rim=11.5),
        "wolf":      C.compute_cup_params(sock, socket_scale=1.14, socket_oy=4.0, inset_x=4.66, h_rim=11.2),
        "hyena":     C.compute_cup_params(sock, socket_scale=1.14, socket_oy=4.0, inset_x=4.66, h_rim=11.2),
        "boar":      C.compute_cup_params(sock, socket_scale=1.16, socket_oy=4.0, inset_x=4.54, h_rim=11.5),
        "camel":     C.compute_cup_params(sock, socket_scale=1.16, socket_oy=4.0, inset_x=4.54, h_rim=11.5),
        "spider":    C.compute_cup_params(sock, socket_scale=1.15, socket_oy=4.0, inset_x=4.60, h_rim=11.3),
        "hellhound": C.compute_cup_params(sock, socket_scale=1.14, socket_oy=4.0, inset_x=4.66, h_rim=11.2),
        "serpent":   C.compute_cup_params(sock, socket_scale=1.16, socket_oy=4.0, inset_x=4.54, h_rim=11.5),
    }

    print("1) Chroma-keying all HD masters (global pixelwise HSV + color-excess, green & magenta)...")
    raw = {
        "wh_bare":   C.chroma_key_master(os.path.join(C.MASTERS_DIR, "master_warhorse_bare_v3.png"), mode="green"),
        "wh_intact": C.chroma_key_master(os.path.join(C.MASTERS_DIR, "master_warhorse_mail_intact_v3.png"), mode="green"),
        "wh_dmg":    C.chroma_key_master(os.path.join(C.MASTERS_DIR, "master_warhorse_mail_damaged_v3.png"), mode="green"),
        "bone_wh":   C.chroma_key_master(os.path.join(C.MASTERS_DIR, "master_bone_warhorse.png"), mode="green"),
        "unicorn":   C.chroma_key_master(os.path.join(C.MASTERS_DIR, "master_unicorn_bare.png"), mode="green"),
        "nightmare": C.chroma_key_master(os.path.join(C.MASTERS_DIR, "master_nightmare_bare.png"), mode="green"),
        "wolf":      C.chroma_key_master(os.path.join(C.MASTERS_DIR, "master_wolf_bare_v2.png"), mode="green"),
        "hyena":     C.chroma_key_master(os.path.join(C.MASTERS_DIR, "master_hyena_bare.png"), mode="green"),
        "boar":      C.chroma_key_master(os.path.join(C.MASTERS_DIR, "master_boar_bare.png"), mode="green"),
        "camel":     C.chroma_key_master(os.path.join(C.MASTERS_DIR, "master_camel_bare.png"), mode="green"),
        "spider":    C.chroma_key_master(os.path.join(C.MASTERS_DIR, "master_spider_bare.png"), mode="green"),
        "hellhound": C.chroma_key_master(os.path.join(C.MASTERS_DIR, "master_hellhound_bare.png"), mode="green"),
        "serpent_mount":        C.chroma_key_master(os.path.join(C.MASTERS_DIR, "master_serpent_bare.png"), mode="green"),
        "necroserpent":         C.chroma_key_master(os.path.join(C.MASTERS_DIR, "master_necroserpent_bare.png"), mode="green"),
        "gilded_necroserpent":  C.chroma_key_master(os.path.join(C.MASTERS_DIR, "master_gilded_necroserpent_bare.png"), mode="green"),
        "spec_wh":   C.chroma_key_master(os.path.join(C.MASTERS_DIR, "master_spectral_warhorse_v3.png"), mode="magenta"),
        "wh_wreck_v2": C.remove_small_components(
            C.chroma_key_master(os.path.join(C.MASTERS_DIR, "master_warhorse_wreck_v2.png"), mode="green", mirror_x=True),
            min_area=4000, alpha_thresh=16,
        ),
        "wf_wreck_v2": C.remove_small_components(
            C.chroma_key_master(os.path.join(C.MASTERS_DIR, "master_wolf_wreck_v2.png"), mode="green", mirror_x=True),
            min_area=4000, alpha_thresh=16,
        ),
    }

    print("2) Computing upper-body-locked monotonic 2D warps onto exact bust_base_player cup for all 7 families...")
    fam_geom = {}
    wfs = {}

    # A) Horse family shared warp (warhorse, mail_intact, mail_damaged, bone_warhorse, unicorn, nightmare!)
    WH_CX, WH_A, WH_Y0 = 408.0, 310.0, 758.0
    WH_SC = cups["horse"]["A_cup"] / WH_A
    WH_DY = cups["horse"]["dY_c"] / WH_SC
    wfs["horse"] = C.compute_mount_warp_field(raw["wh_bare"], {
        "cx_m": WH_CX, "A_m": WH_A, "Y_bot0_m": WH_Y0, "dY_m": WH_DY,
        "x_lock_left": 485.0, "x_orig_right": 786.0, "x_new_right": WH_CX + WH_A - 4.0,
        "chest_lock_x": [0, 485, 620, 725, 1024], "chest_lock_y": [485, 485, 508, 522, 530], "chest_ramp_y": 72.0,
        "x_lock_right_leftside": 230.0, "x_orig_left": 68.0, "x_new_left": WH_CX - WH_A + 3.0,
        "y_left_lock": 555.0, "left_ramp_y": 75.0,
        "vlock_x": [0, 260, 460, 620, 1024], "vlock_y": [495, 505, 550, 586, 588],
        "side_clip_y": WH_Y0 - WH_DY - 2.0, "side_trim_max_x": WH_CX + WH_A + 65.0,
    })
    fam_geom["horse"] = {"anchor_m": (WH_CX, WH_Y0), "anchor_bb": (cups["horse"]["cx_s"], cups["horse"]["y_bot0"]), "scale": WH_SC, "canvas": (144, 142)}

    # B) Wolf family warp
    WF_CX, WF_A, WF_Y0 = 408.0, 316.0, 738.0
    WF_SC = cups["wolf"]["A_cup"] / WF_A
    WF_DY = cups["wolf"]["dY_c"] / WF_SC
    wfs["wolf"] = C.compute_mount_warp_field(raw["wolf"], {
        "cx_m": WF_CX, "A_m": WF_A, "Y_bot0_m": WF_Y0, "dY_m": WF_DY,
        "head_rot_deg": -14.5, "head_lift_y": 78.0, "head_pivot": (635.0, 500.0),
        "head_blend_x0": 565.0, "head_blend_x1": 685.0,
        "x_lock_left": 485.0, "x_orig_right": 784.0, "x_new_right": WF_CX + WF_A - 10.0,
        "chest_lock_x": [0, 485, 640, 760, 1024], "chest_lock_y": [485, 485, 515, 560, 585], "chest_ramp_y": 65.0,
        "x_lock_right_leftside": 230.0, "x_orig_left": 64.0, "x_new_left": WF_CX - WF_A + 3.0,
        "y_left_lock": 480.0, "left_ramp_y": 80.0,
        "vlock_x": [0, 220, 440, 620, 1024], "vlock_y": [405, 435, 510, 550, 570],
        "side_clip_y": WF_Y0 - WF_DY - 2.0, "side_trim_max_x": WF_CX + WF_A + 55.0,
    })
    fam_geom["wolf"] = {"anchor_m": (WF_CX, WF_Y0), "anchor_bb": (cups["wolf"]["cx_s"], cups["wolf"]["y_bot0"]), "scale": WF_SC, "canvas": (136, 142)}

    # C) Hyena family warp (v3 template + -11 deg + 62px proud head-up lift clearing jaws above cup!)
    HY_CX, HY_A, HY_Y0 = 408.0, 310.0, 758.0
    HY_SC = cups["hyena"]["A_cup"] / HY_A
    HY_DY = cups["hyena"]["dY_c"] / HY_SC
    wfs["hyena"] = C.compute_mount_warp_field(raw["hyena"], {
        "cx_m": HY_CX, "A_m": HY_A, "Y_bot0_m": HY_Y0, "dY_m": HY_DY,
        "head_rot_deg": -11.5, "head_lift_y": 62.0, "head_pivot": (645.0, 505.0),
        "head_blend_x0": 580.0, "head_blend_x1": 695.0,
        "x_lock_left": 485.0, "x_orig_right": 786.0, "x_new_right": HY_CX + HY_A - 8.0,
        "chest_lock_x": [0, 485, 625, 740, 1024], "chest_lock_y": [495, 495, 520, 555, 575], "chest_ramp_y": 72.0,
        "x_lock_right_leftside": 230.0, "x_orig_left": 65.0, "x_new_left": HY_CX - HY_A + 3.0,
        "y_left_lock": 545.0, "left_ramp_y": 80.0,
        "vlock_x": [0, 260, 460, 620, 1024], "vlock_y": [490, 500, 545, 580, 588],
        "side_clip_y": HY_Y0 - HY_DY - 2.0, "side_trim_max_x": HY_CX + HY_A + 65.0,
    })
    fam_geom["hyena"] = {"anchor_m": (HY_CX, HY_Y0), "anchor_bb": (cups["hyena"]["cx_s"], cups["hyena"]["y_bot0"]), "scale": HY_SC, "canvas": (140, 142)}

    # D) Boar family warp (v3 template + -11 deg + 62px proud head-up lift clearing tusks & chin above cup!)
    BR_CX, BR_A, BR_Y0 = 408.0, 310.0, 758.0
    BR_SC = cups["boar"]["A_cup"] / BR_A
    BR_DY = cups["boar"]["dY_c"] / BR_SC
    wfs["boar"] = C.compute_mount_warp_field(raw["boar"], {
        "cx_m": BR_CX, "A_m": BR_A, "Y_bot0_m": BR_Y0, "dY_m": BR_DY,
        "head_rot_deg": -11.5, "head_lift_y": 62.0, "head_pivot": (645.0, 505.0),
        "head_blend_x0": 580.0, "head_blend_x1": 695.0,
        "x_lock_left": 485.0, "x_orig_right": 788.0, "x_new_right": BR_CX + BR_A - 8.0,
        "chest_lock_x": [0, 485, 625, 740, 1024], "chest_lock_y": [495, 495, 520, 555, 575], "chest_ramp_y": 72.0,
        "x_lock_right_leftside": 230.0, "x_orig_left": 65.0, "x_new_left": BR_CX - BR_A + 3.0,
        "y_left_lock": 545.0, "left_ramp_y": 80.0,
        "vlock_x": [0, 260, 460, 620, 1024], "vlock_y": [490, 500, 545, 580, 588],
        "side_clip_y": BR_Y0 - BR_DY - 2.0, "side_trim_max_x": BR_CX + BR_A + 65.0,
    })
    fam_geom["boar"] = {"anchor_m": (BR_CX, BR_Y0), "anchor_bb": (cups["boar"]["cx_s"], cups["boar"]["y_bot0"]), "scale": BR_SC, "canvas": (144, 142)}

    # E) Camel family warp (v3 template; smooth inward chest tuck while preserving iconic curved neck & hump!)
    CM_CX, CM_A, CM_Y0 = 408.0, 310.0, 758.0
    CM_SC = cups["camel"]["A_cup"] / CM_A
    CM_DY = cups["camel"]["dY_c"] / CM_SC
    wfs["camel"] = C.compute_mount_warp_field(raw["camel"], {
        "cx_m": CM_CX, "A_m": CM_A, "Y_bot0_m": CM_Y0, "dY_m": CM_DY,
        "head_rot_deg": -7.5, "head_lift_y": 40.0, "head_pivot": (660.0, 520.0),
        "head_blend_x0": 620.0, "head_blend_x1": 735.0,
        "x_lock_left": 485.0, "x_orig_right": 808.0, "x_new_right": CM_CX + CM_A - 8.0,
        "chest_lock_x": [0, 485, 625, 750, 1024], "chest_lock_y": [495, 495, 525, 550, 560], "chest_ramp_y": 72.0,
        "x_lock_right_leftside": 230.0, "x_orig_left": 65.0, "x_new_left": CM_CX - CM_A + 3.0,
        "y_left_lock": 545.0, "left_ramp_y": 80.0,
        "vlock_x": [0, 260, 460, 620, 1024], "vlock_y": [495, 505, 550, 580, 588],
        "side_clip_y": CM_Y0 - CM_DY - 4.0, "side_trim_max_x": CM_CX + CM_A + 95.0,
    })
    fam_geom["camel"] = {"anchor_m": (CM_CX, CM_Y0), "anchor_bb": (cups["camel"]["cx_s"], cups["camel"]["y_bot0"]), "scale": CM_SC, "canvas": (144, 142)}

    # F) Spider family warp (100% legless + subtle -9 deg + 48px chelicerae lift clearing fangs above cup!)
    SP_CX, SP_A, SP_Y0 = 408.0, 310.0, 758.0
    SP_SC = cups["spider"]["A_cup"] / SP_A
    SP_DY = cups["spider"]["dY_c"] / SP_SC
    wfs["spider"] = C.compute_mount_warp_field(raw["spider"], {
        "cx_m": SP_CX, "A_m": SP_A, "Y_bot0_m": SP_Y0, "dY_m": SP_DY,
        "head_rot_deg": -9.5, "head_lift_y": 48.0, "head_pivot": (645.0, 500.0),
        "head_blend_x0": 585.0, "head_blend_x1": 700.0,
        "x_lock_left": 485.0, "x_orig_right": 788.0, "x_new_right": SP_CX + SP_A - 8.0,
        "chest_lock_x": [0, 485, 625, 740, 1024], "chest_lock_y": [495, 495, 520, 555, 575], "chest_ramp_y": 72.0,
        "x_lock_right_leftside": 230.0, "x_orig_left": 56.0, "x_new_left": SP_CX - SP_A + 3.0,
        "y_left_lock": 540.0, "left_ramp_y": 80.0,
        "vlock_x": [0, 260, 460, 620, 1024], "vlock_y": [490, 500, 545, 580, 588],
        "side_clip_y": SP_Y0 - SP_DY - 2.0, "side_trim_max_x": SP_CX + SP_A + 65.0,
    })
    fam_geom["spider"] = {"anchor_m": (SP_CX, SP_Y0), "anchor_bb": (cups["spider"]["cx_s"], cups["spider"]["y_bot0"]), "scale": SP_SC, "canvas": (142, 142)}

    # G) Hellhound family warp (bot_sigma=24 erases bottom-left step notch + -12.5 deg + 70px jaw lift!)
    HH_CX, HH_A, HH_Y0 = 408.0, 310.0, 758.0
    HH_SC = cups["hellhound"]["A_cup"] / HH_A
    HH_DY = cups["hellhound"]["dY_c"] / HH_SC
    wfs["hellhound"] = C.compute_mount_warp_field(raw["hellhound"], {
        "cx_m": HH_CX, "A_m": HH_A, "Y_bot0_m": HH_Y0, "dY_m": HH_DY,
        "head_rot_deg": -12.5, "head_lift_y": 70.0, "head_pivot": (645.0, 505.0),
        "head_blend_x0": 580.0, "head_blend_x1": 695.0,
        "x_lock_left": 485.0, "x_orig_right": 786.0, "x_new_right": HH_CX + HH_A - 8.0,
        "chest_lock_x": [0, 485, 625, 740, 1024], "chest_lock_y": [495, 495, 520, 560, 580], "chest_ramp_y": 72.0,
        "x_lock_right_leftside": 230.0, "x_orig_left": 65.0, "x_new_left": HH_CX - HH_A + 3.0,
        "y_left_lock": 545.0, "left_ramp_y": 80.0,
        "vlock_x": [0, 240, 440, 620, 1024], "vlock_y": [465, 480, 540, 580, 588],
        "bot_sigma": 26.0,
        "side_clip_y": HH_Y0 - HH_DY - 2.0, "side_trim_max_x": HH_CX + HH_A + 65.0,
    })
    fam_geom["hellhound"] = {"anchor_m": (HH_CX, HH_Y0), "anchor_bb": (cups["hellhound"]["cx_s"], cups["hellhound"]["y_bot0"]), "scale": HH_SC, "canvas": (140, 142)}

    # H) Serpent family warps (upright coiled rearing cobras: lower outer coils tucked cleanly into pedestal cup while keeping tall upright hood & saddle 100% locked!)
    SR_CX, SR_A, SR_Y0 = 408.0, 310.0, 758.0
    SR_SC = cups["serpent"]["A_cup"] / SR_A
    SR_DY = cups["serpent"]["dY_c"] / SR_SC
    wfs["serpent"] = C.compute_mount_warp_field(raw["necroserpent"], {
        "cx_m": SR_CX, "A_m": SR_A, "Y_bot0_m": SR_Y0, "dY_m": SR_DY,
        "x_lock_left": 485.0, "x_orig_right": 882.0, "x_new_right": SR_CX + SR_A - 6.0,
        "chest_lock_x": [0, 485, 620, 750, 1024], "chest_lock_y": [565, 565, 588, 608, 616], "chest_ramp_y": 64.0,
        "x_lock_right_leftside": 230.0, "x_orig_left": 60.0, "x_new_left": SR_CX - SR_A + 3.0,
        "y_left_lock": 565.0, "left_ramp_y": 78.0,
        "vlock_x": [0, 260, 460, 620, 1024], "vlock_y": [505, 515, 555, 588, 595],
        "side_clip_y": SR_Y0 - SR_DY - 4.0, "side_trim_max_x": SR_CX + SR_A + 185.0,
    })
    wfs["serpent_living"] = C.compute_mount_warp_field(raw["serpent_mount"], {
        "cx_m": SR_CX, "A_m": SR_A, "Y_bot0_m": SR_Y0, "dY_m": SR_DY,
        "x_lock_left": 485.0, "x_orig_right": 918.0, "x_new_right": SR_CX + SR_A - 6.0,
        "chest_lock_x": [0, 485, 620, 750, 1024], "chest_lock_y": [575, 575, 598, 618, 628], "chest_ramp_y": 64.0,
        "x_lock_right_leftside": 230.0, "x_orig_left": 56.0, "x_new_left": SR_CX - SR_A + 3.0,
        "y_left_lock": 575.0, "left_ramp_y": 78.0,
        "vlock_x": [0, 260, 460, 620, 1024], "vlock_y": [495, 505, 545, 578, 588],
        "bot_sigma": 22.0,
        "side_clip_y": SR_Y0 - SR_DY - 4.0, "side_trim_max_x": SR_CX + SR_A + 215.0,
    })
    wfs["serpent_gilded"] = C.compute_mount_warp_field(raw["gilded_necroserpent"], {
        "cx_m": SR_CX, "A_m": SR_A, "Y_bot0_m": SR_Y0, "dY_m": SR_DY,
        "x_lock_left": 485.0, "x_orig_right": 845.0, "x_new_right": SR_CX + SR_A - 6.0,
        "chest_lock_x": [0, 485, 620, 750, 1024], "chest_lock_y": [555, 555, 580, 600, 610], "chest_ramp_y": 64.0,
        "x_lock_right_leftside": 240.0, "x_orig_left": 78.0, "x_new_left": SR_CX - SR_A + 3.0,
        "y_left_lock": 545.0, "left_ramp_y": 78.0,
        "vlock_x": [0, 220, 440, 620, 1024], "vlock_y": [470, 485, 540, 580, 590],
        "bot_sigma": 18.0,
        "side_clip_y": SR_Y0 - SR_DY - 4.0, "side_trim_max_x": SR_CX + SR_A + 185.0,
    })
    fam_geom["serpent"] = {"anchor_m": (SR_CX, SR_Y0), "anchor_bb": (cups["serpent"]["cx_s"], cups["serpent"]["y_bot0"]), "scale": SR_SC, "canvas": (144, 142)}

    # I) Spectral Warhorse v3 warp
    SKH_CX, SKH_A, SKH_Y0 = 386.0, 318.0, 824.0
    SKH_SC = cups["horse"]["A_cup"] / SKH_A
    SKH_DY = cups["horse"]["dY_c"] / SKH_SC
    wfs["spectral_warhorse"] = C.compute_mount_warp_field(raw["spec_wh"], {
        "cx_m": SKH_CX, "A_m": SKH_A, "Y_bot0_m": SKH_Y0, "dY_m": SKH_DY,
        "x_lock_left": 470.0, "x_orig_right": 822.0, "x_new_right": SKH_CX + SKH_A - 5.0,
        "chest_lock_x": [0, 470, 620, 740, 1024], "chest_lock_y": [515, 515, 542, 560, 570], "chest_ramp_y": 80.0,
        "x_lock_right_leftside": 250.0, "x_orig_left": 42.0, "x_new_left": SKH_CX - SKH_A + 3.0,
        "y_left_lock": 595.0, "left_ramp_y": 85.0,
        "vlock_x": [0, 250, 450, 620, 1024], "vlock_y": [565, 565, 588, 594, 596],
        "side_clip_y": SKH_Y0 - SKH_DY - 2.0, "side_trim_max_x": SKH_CX + SKH_A + 75.0,
    })

    # Apply warps to all base masters!
    wh_bare_unrimmed = C.apply_mount_warp(raw["wh_bare"], wfs["horse"], "green")
    wh_intact_unrimmed = C.apply_mount_warp(raw["wh_intact"], wfs["horse"], "green")
    wh_dmg_unrimmed = C.apply_mount_warp(raw["wh_dmg"], wfs["horse"], "green")

    bases = {
        "warhorse":       wh_bare_unrimmed,
        "bone_warhorse":  C.apply_mount_warp(raw["bone_wh"], wfs["horse"], "green"),
        "unicorn":        C.apply_mount_warp(raw["unicorn"], wfs["horse"], "green"),
        "nightmare":      C.apply_mount_warp(raw["nightmare"], wfs["horse"], "green"),
        "wolf":           C.apply_mount_warp(raw["wolf"], wfs["wolf"], "green"),
        "hyena":          C.apply_mount_warp(raw["hyena"], wfs["hyena"], "green"),
        "boar":           C.apply_mount_warp(raw["boar"], wfs["boar"], "green"),
        "camel":          C.apply_mount_warp(raw["camel"], wfs["camel"], "green"),
        "spider":         C.apply_mount_warp(raw["spider"], wfs["spider"], "green"),
        "hellhound":      C.apply_mount_warp(raw["hellhound"], wfs["hellhound"], "green"),
        "serpent_mount":        C.apply_mount_warp(raw["serpent_mount"], wfs["serpent_living"], "green"),
        "necroserpent":         C.apply_mount_warp(raw["necroserpent"], wfs["serpent"], "green"),
        "gilded_necroserpent":  C.apply_mount_warp(raw["gilded_necroserpent"], wfs["serpent_gilded"], "green"),
    }
    spec_wh_warped = C.paint_cup_rim(
        C.apply_mount_warp(raw["spec_wh"], wfs["spectral_warhorse"], "magenta"),
        wfs["spectral_warhorse"], outline_rgb=(6, 24, 30), ink_px=14.0, ao_px=34.0, spill_mode="magenta",
    )

    # Extract v3 mail_barding on unrimmed warped twins (100% pixel locked!), then paint shared rim
    wh_marmor_back_region = C.soft_mask(C.poly_mask((H, W), [
        (88, 412), (205, 388), (312, 395), (266, 478), (242, 608),
        (285, 628), (282, 745), (88, 700),
    ]), blur_r=1.5)
    wh_marmor_front_neck_chest = C.poly_mask((H, W), [
        (492, 472), (595, 420), (675, 345), (710, 260), (776, 228), (784, 340),
        (782, 465), (755, 575), (735, 755), (675, 775), (492, 775), (488, 615),
    ])
    wh_marmor_front_chanfron = C.poly_mask((H, W), [
        (778, 275), (848, 260), (918, 315), (962, 455), (956, 495),
        (890, 478), (856, 405), (878, 380), (871, 345), (842, 325), (804, 328), (783, 350),
    ])
    wh_marmor_front_region = C.soft_mask(np.maximum(wh_marmor_front_neck_chest, wh_marmor_front_chanfron), blur_r=1.4)
    mail_barding_v3 = {
        "back_intact": C.paint_cup_rim(C.extract_mail_barding(wh_bare_unrimmed, wh_intact_unrimmed, wh_marmor_back_region, False), wfs["horse"], (28, 21, 16), 13.5, 30.0, "green"),
        "front_intact": C.paint_cup_rim(C.extract_mail_barding(wh_bare_unrimmed, wh_intact_unrimmed, wh_marmor_front_region, False), wfs["horse"], (28, 21, 16), 13.5, 30.0, "green"),
        "back_dmg": C.paint_cup_rim(C.extract_mail_barding(wh_bare_unrimmed, wh_dmg_unrimmed, wh_marmor_back_region, True), wfs["horse"], (28, 21, 16), 13.5, 30.0, "green"),
        "front_dmg": C.paint_cup_rim(C.extract_mail_barding(wh_bare_unrimmed, wh_dmg_unrimmed, wh_marmor_front_region, True), wfs["horse"], (28, 21, 16), 13.5, 30.0, "green"),
    }

    print("3) Generating all 37 distinct mount variants across 8 families (1024x1024 gouache sculpting)...")
    mounts_34 = V.generate_all_34_mounts(bases, wfs)
    assert len(mounts_34) == 37, f"Expected 37 mounts, got {len(mounts_34)}"

    print("4) Splitting all 37 mounts + spectral_warhorse into 4-layer occlusion sprites + 15 legless wrecks...")
    mount_sprites = {}
    for mid, rec in mounts_34.items():
        fam = rec["family"]
        g = fam_geom[fam]
        back_u8, saddle_u8, front_u8, inj_u8 = split_mount_4layers(rec["rgba"], fam, rec["blood"], rec["spill"])
        sp_mode = rec["spill"]
        mount_sprites[f"pale_mount_back_{mid}"] = C.master_to_bb_sprite(back_u8, g["anchor_m"], g["anchor_bb"], g["scale"], canvas_wh=g["canvas"], spill_mode=sp_mode)
        mount_sprites[f"pale_mount_saddle_{mid}"] = C.master_to_bb_sprite(saddle_u8, g["anchor_m"], g["anchor_bb"], g["scale"], canvas_wh=g["canvas"], spill_mode=sp_mode)
        front_fit = "unicorn" if mid == "unicorn" else fam
        mount_sprites[f"pale_mount_front_{mid}"] = C.master_to_bb_sprite(front_u8, g["anchor_m"], g["anchor_bb"], g["scale"], canvas_wh=g["canvas"], spill_mode=sp_mode, head_family=front_fit)
        mount_sprites[f"pale_mount_inj_{mid}"] = C.master_to_bb_sprite(inj_u8, g["anchor_m"], g["anchor_bb"], g["scale"], canvas_wh=g["canvas"], spill_mode="none" if rec["blood"] == "ichor" else "green", head_family=fam)

    # Spectral Warhorse 3 layers
    skh_front_m = C.soft_mask(C.poly_mask((H, W), [
        (438, 495), (456, 422), (484, 376), (528, 376), (562, 315),
        (725, 160), (975, 160), (975, 845), (415, 845),
        (392, 740), (368, 608), (382, 558), (416, 536), (434, 514),
    ]), blur_r=1.8)
    skh_front = C.add_ink_seam(C.apply_mask(spec_wh_warped, skh_front_m), [(374, 566), (388, 554), (418, 535), (436, 512), (442, 492)], width=5, color=(12, 26, 30, 240))
    skh_saddle_m = C.soft_mask(C.poly_mask((H, W), [
        (268, 495), (288, 408), (370, 408), (412, 456), (465, 452),
        (495, 460), (495, 565), (428, 622), (326, 616), (262, 565),
    ]), blur_r=1.6)
    skh_saddle_only = np.clip(skh_saddle_m * (1.0 - skh_front_m), 0.0, 1.0)
    skh_saddle_only[skh_saddle_only < 0.08] = 0.0
    skh_saddle = C.apply_mask(spec_wh_warped, skh_saddle_only)
    skh_back = C.apply_mask(spec_wh_warped, C.soft_mask(C.poly_mask((H, W), [
        (30, 390), (312, 390), (350, 470), (485, 470), (490, 845), (30, 845),
    ]), blur_r=2.0))
    skh_anc_bb = (cups["horse"]["cx_s"], cups["horse"]["y_bot0"])
    mount_sprites["pale_mount_back_spectral_warhorse"] = C.master_to_bb_sprite(skh_back, (SKH_CX, SKH_Y0), skh_anc_bb, SKH_SC, canvas_wh=(144, 142), spill_mode="magenta", core_alpha_boost=True)
    mount_sprites["pale_mount_saddle_spectral_warhorse"] = C.master_to_bb_sprite(skh_saddle, (SKH_CX, SKH_Y0), skh_anc_bb, SKH_SC, canvas_wh=(144, 142), spill_mode="magenta", core_alpha_boost=True)
    mount_sprites["pale_mount_front_spectral_warhorse"] = C.master_to_bb_sprite(skh_front, (SKH_CX, SKH_Y0), skh_anc_bb, SKH_SC, canvas_wh=(144, 142), spill_mode="magenta", core_alpha_boost=True, head_family="spectral_warhorse")

    # All 13 Legless Ground Wrecks (6 living + 7 undead; unicorn has no wreck!)
    wreck_sources = {
        "pale_mount_wreck_horse_living":      (raw["wh_wreck_v2"], 138.0, (156, 114)),
        "pale_mount_wreck_horse_undead":      (V.make_fallen_wreck_from_mount(mounts_34["bone_warhorse"]["rgba"], True), 134.0, (156, 114)),
        "pale_mount_wreck_wolf_living":       (raw["wf_wreck_v2"], 118.0, (136, 114)),
        "pale_mount_wreck_wolf_undead":       (V.make_fallen_wreck_from_mount(mounts_34["rotten_wolf"]["rgba"], True), 118.0, (136, 114)),
        "pale_mount_wreck_hyena_living":      (V.make_fallen_wreck_from_mount(mounts_34["tamed_hyena"]["rgba"], False), 118.0, (136, 114)),
        "pale_mount_wreck_hyena_undead":      (V.make_fallen_wreck_from_mount(mounts_34["rotten_hyena"]["rgba"], True), 118.0, (136, 114)),
        "pale_mount_wreck_boar_living":       (V.make_fallen_wreck_from_mount(mounts_34["war_boar"]["rgba"], False), 124.0, (144, 114)),
        "pale_mount_wreck_boar_undead":       (V.make_fallen_wreck_from_mount(mounts_34["rotten_boar"]["rgba"], True), 124.0, (144, 114)),
        "pale_mount_wreck_camel_living":      (V.make_fallen_wreck_from_mount(mounts_34["camel"]["rgba"], False), 134.0, (156, 114)),
        "pale_mount_wreck_camel_undead":      (V.make_fallen_wreck_from_mount(mounts_34["bone_camel"]["rgba"], True), 134.0, (156, 114)),
        "pale_mount_wreck_spider_living":     (V.make_fallen_wreck_from_mount(mounts_34["spider"]["rgba"], False, flip_angle=-12.0), 122.0, (144, 114)),
        "pale_mount_wreck_spider_undead":     (V.make_fallen_wreck_from_mount(mounts_34["undead_spider"]["rgba"], True, flip_angle=-12.0), 122.0, (144, 114)),
        "pale_mount_wreck_hellhound_undead":  (V.make_fallen_wreck_from_mount(mounts_34["hellhound"]["rgba"], True), 122.0, (140, 114)),
        "pale_mount_wreck_serpent_living":    (V.make_fallen_wreck_from_mount(mounts_34["serpent_mount"]["rgba"], False, flip_angle=-14.0), 132.0, (156, 114)),
        "pale_mount_wreck_serpent_undead":    (V.make_fallen_wreck_from_mount(mounts_34["necroserpent"]["rgba"], True, flip_angle=-14.0), 132.0, (156, 114)),
    }
    for wname, (w_u8, target_w, canv) in wreck_sources.items():
        wy, wx = np.where(w_u8[:, :, 3] > 20)
        wc = ((wx.min() + wx.max()) * 0.5, (wy.min() + wy.max()) * 0.5)
        wsc = target_w / max(1.0, float(wx.max() - wx.min() + 1))
        mount_sprites[wname] = C.master_to_bb_sprite(w_u8, wc, (0.0, 0.0), wsc, canvas_wh=canv, is_decal=True, spill_mode="green")

    assert len(mount_sprites) == 166, f"Expected 166 mount+wreck brushes, got {len(mount_sprites)}"

    print("5) Building all 16 mount armors (including cross-family wolf/hyena/hellhound fits & 2 serpent armors, intact + Alpha-breached damaged)...")
    armors_raw = V.build_all_14_armors(bases, wfs, mail_barding_v3)
    if args.refit_heads:
        with open(C.BRUSH_ARMORS, "rb") as f:
            approved = C.parse_brush_verify(f.read())[2]
        atlas = Image.open(C.ATLAS_ARMORS).convert("RGBA")

        def retained(name, sprite):
            entry = approved[name]
            return dict(sprite, xy=entry["xy"], rgba=np.array(C.crop_from_gl_atlas(atlas, entry)))

    armor_sprites = {}
    for akey, arec in armors_raw.items():
        fam = arec["family"]
        g = fam_geom[fam]
        sp_bi = C.master_to_bb_sprite(arec["back"], g["anchor_m"], g["anchor_bb"], g["scale"], canvas_wh=g["canvas"], spill_mode="green")
        sp_fi = C.master_to_bb_sprite(arec["front"], g["anchor_m"], g["anchor_bb"], g["scale"], canvas_wh=g["canvas"], spill_mode="green", head_family=fam)
        sp_bd = C.master_to_bb_sprite(arec["back_dmg"], g["anchor_m"], g["anchor_bb"], g["scale"], canvas_wh=g["canvas"], spill_mode="green")
        sp_fd = C.master_to_bb_sprite(arec["front_dmg"], g["anchor_m"], g["anchor_bb"], g["scale"], canvas_wh=g["canvas"], spill_mode="green", head_family=fam)
        if args.refit_heads:
            sp_bi = retained(f"pale_marmor_back_{akey}", sp_bi)
            sp_bd = retained(f"pale_marmor_back_{akey}_damaged", sp_bd)
            if fam not in C.HEAD_FITS:
                sp_fi = retained(f"pale_marmor_front_{akey}", sp_fi)
                sp_fd = retained(f"pale_marmor_front_{akey}_damaged", sp_fd)
        # Verify genuine Alpha-punched damage holes on every armor!
        bi_px = int((sp_bi["rgba"][:, :, 3] > 80).sum())
        bd_px = int((sp_bd["rgba"][:, :, 3] > 80).sum())
        fi_px = int((sp_fi["rgba"][:, :, 3] > 80).sum())
        fd_px = int((sp_fd["rgba"][:, :, 3] > 80).sum())
        if akey != "mail_barding":
            assert bd_px < bi_px * 0.96 and fd_px < fi_px * 0.96, f"Armor {akey} damaged state lacks genuine Alpha holes! back:{bd_px}/{bi_px} front:{fd_px}/{fi_px}"
        armor_sprites[f"pale_marmor_back_{akey}"] = sp_bi
        armor_sprites[f"pale_marmor_front_{akey}"] = sp_fi
        armor_sprites[f"pale_marmor_back_{akey}_damaged"] = sp_bd
        armor_sprites[f"pale_marmor_front_{akey}_damaged"] = sp_fd

    assert len(armor_sprites) == 100, f"Expected 100 armor brushes, got {len(armor_sprites)}"

    print("6) Extracting Warhammer 3 Hexwraith Spectral Knight 5 bodies x 10 heads (15 brushes)...")
    spectral_sprites = SK.build_spectral_knight_5x10()
    assert len(spectral_sprites) == 15, f"Expected 15 spectral knight brushes, got {len(spectral_sprites)}"

    print("7) Strict pixel/spill/edge audit across ALL 281 sprites & exporting sprites_upright/*.png...")
    all_groups = [("mounts", mount_sprites), ("armors", armor_sprites), ("spectral", spectral_sprites)]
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
            if gname == "spectral":
                assert m["coreAlpha"] >= 245.0, f"Low coreAlpha in {name}: {m['coreAlpha']}"
            Image.fromarray(sp["rgba"], "RGBA").save(os.path.join(C.EXPORT_UPRIGHT_DIR, f"{name}.png"))
            total_sprites += 1
        print(f"  Group [{gname:8s}]: {len(gdict):3d} sprites audited -> maxSpill={max_sp:.1f}, maxWhiteEdge={max_we} [ALL PASS]")
    assert total_sprites == 281, f"Expected 281 total sprites, got {total_sprites}"

    print("8) Packing 3 OpenGL-flipped <=2048x2048 atlases & verifying binary .brush v17 (SDBM64 + strict EOF + 0 UV overlap)...")
    parsed_all = {}
    atlas_map = {}
    pack_jobs = [
        ("pale_mounts.brush", mount_sprites, C.ATLAS_MOUNTS, C.BRUSH_MOUNTS, "gfx/pale_mounts_atlas.png"),
        ("pale_mounts_armors.brush", armor_sprites, C.ATLAS_ARMORS, C.BRUSH_ARMORS, "gfx/pale_mounts_armors_atlas.png"),
        ("pale_mounts_spectral.brush", spectral_sprites, C.ATLAS_SPECTRAL, C.BRUSH_SPECTRAL, "gfx/pale_mounts_spectral_atlas.png"),
    ]
    for label, sdict, apath, bpath, img_ref in pack_jobs:
        asz, _, bsize = C.pack_atlas_and_write_brush(sdict, apath, bpath, img_ref)
        with open(bpath, "rb") as f:
            braw = f.read()
        img_v, sz_v, parsed = C.parse_brush_verify(braw)
        assert len(parsed) == len(sdict) and sz_v == asz
        atl_im = Image.open(apath).convert("RGBA")
        for bn, ent in parsed.items():
            parsed_all[bn] = ent
            atlas_map[bn] = atl_im
        print(f"  VERIFIED {label:28s}: {bsize:6d} B, {len(parsed):3d} brushes, atlas={img_v} {sz_v}, SDBM64+EOF+UV OK!")
    assert len(parsed_all) == 281

    print("9) Quantitative pedestal-parallelism & compact-chest audit across ALL 8 mount families (real bust_base_player):")
    audit_cases = [
        ("warhorse (horse)",         ["pale_mount_back_warhorse", "pale_mount_saddle_warhorse", "pale_mount_front_warhorse"], cups["horse"]),
        ("warhorse+mail_intact",     ["pale_mount_back_warhorse", "pale_mount_saddle_warhorse", "pale_marmor_back_mail_barding", "pale_mount_front_warhorse", "pale_marmor_front_mail_barding"], cups["horse"]),
        ("warhorse+knight_barding",  ["pale_mount_back_knight_warhorse", "pale_mount_saddle_knight_warhorse", "pale_marmor_back_knight_barding", "pale_mount_front_knight_warhorse", "pale_marmor_front_knight_barding"], cups["horse"]),
        ("bone_warhorse (horse)",    ["pale_mount_back_bone_warhorse", "pale_mount_saddle_bone_warhorse", "pale_mount_front_bone_warhorse"], cups["horse"]),
        ("unicorn (horse)",          ["pale_mount_back_unicorn", "pale_mount_saddle_unicorn", "pale_mount_front_unicorn"], cups["horse"]),
        ("nightmare (horse)",        ["pale_mount_back_nightmare", "pale_mount_saddle_nightmare", "pale_mount_front_nightmare"], cups["horse"]),
        ("spectral_warhorse",        ["pale_mount_back_spectral_warhorse", "pale_mount_saddle_spectral_warhorse", "pale_mount_front_spectral_warhorse"], cups["horse"]),
        ("dire_mount_wolf (wolf)",   ["pale_mount_back_dire_mount_wolf", "pale_mount_saddle_dire_mount_wolf", "pale_mount_front_dire_mount_wolf"], cups["wolf"]),
        ("tamed_hyena (hyena)",      ["pale_mount_back_tamed_hyena", "pale_mount_saddle_tamed_hyena", "pale_mount_front_tamed_hyena"], cups["hyena"]),
        ("war_boar (boar)",          ["pale_mount_back_war_boar", "pale_mount_saddle_war_boar", "pale_mount_front_war_boar"], cups["boar"]),
        ("camel (camel)",            ["pale_mount_back_camel", "pale_mount_saddle_camel", "pale_mount_front_camel"], cups["camel"]),
        ("spider (spider)",          ["pale_mount_back_spider", "pale_mount_saddle_spider", "pale_mount_front_spider"], cups["spider"]),
        ("hellhound (hellhound)",    ["pale_mount_back_hellhound", "pale_mount_saddle_hellhound", "pale_mount_front_hellhound"], cups["hellhound"]),
        ("serpent_mount (serpent)",  ["pale_mount_back_serpent_mount", "pale_mount_saddle_serpent_mount", "pale_mount_front_serpent_mount"], cups["serpent"]),
        ("necroserpent (serpent)",   ["pale_mount_back_necroserpent", "pale_mount_saddle_necroserpent", "pale_mount_front_necroserpent"], cups["serpent"]),
        ("gilded_necroserpent",      ["pale_mount_back_gilded_necroserpent", "pale_mount_saddle_gilded_necroserpent", "pale_mount_front_gilded_necroserpent"], cups["serpent"]),
        ("necroserpent+bone_scale",  ["pale_mount_back_necroserpent", "pale_mount_saddle_necroserpent", "pale_marmor_back_bone_scale_serpent_armor", "pale_mount_front_necroserpent", "pale_marmor_front_bone_scale_serpent_armor"], cups["serpent"]),
        ("gilded+nether_gold",       ["pale_mount_back_gilded_necroserpent", "pale_mount_saddle_gilded_necroserpent", "pale_marmor_back_nether_gold_serpent_armor", "pale_mount_front_gilded_necroserpent", "pale_marmor_front_nether_gold_serpent_armor"], cups["serpent"]),
    ]
    for lbl, bns, cup in audit_cases:
        C.audit_pedestal_fit(lbl, atlas_map, parsed_all, bns, sock, cup, verbose=True)

    print("10) Exporting Camp UI upright previews (gfx/ui/mounts/preview/) & @art-icons-worker full_composites/...")
    PREV_W, PREV_H, PREV_CX, PREV_CY = 172, 148, 80, 74

    def render_stack(bns, out_path, w=PREV_W, h=PREV_H, cx=PREV_CX, cy=PREV_CY, scale=1.0):
        right = max(parsed_all[bn]["xy"][1] for bn in bns)
        if w == PREV_W:
            assert cx + right * scale < w, f"Camp preview overflow: {bns}"
        else:
            # Standalone icon handoffs have no common stacking origin.
            cx = min(cx, w - 1 - right * scale)
        c = Image.new("RGBA", (w, h), (0, 0, 0, 0))
        for bn in bns:
            C.paste_bb_sprite(c, cx, cy, atlas_map[bn], parsed_all[bn], scale=scale)
        c.save(out_path, "PNG", optimize=True)

    preview_files = []
    # Three upright cells per mount: rear with saddle, forequarters, wounds.
    # The actor portrait fits between the first two. Keep the sorted ID order
    # in sync with the camp's mountCatalog, with the spectral horse last.
    roster = sorted(mounts_34) + ["spectral_warhorse"]
    layers = Image.new("RGBA", (9 * PREV_W, 13 * PREV_H))
    for i, mid in enumerate(roster):
        for j, parts in enumerate([("back", "saddle"), ("front",), ("inj",)]):
            if mid == "spectral_warhorse" and j == 2:
                continue
            cell = Image.new("RGBA", (PREV_W, PREV_H))
            for part in parts:
                key = f"pale_mount_{part}_{mid}"
                C.paste_bb_sprite(cell, PREV_CX, PREV_CY, atlas_map[key], parsed_all[key])
            l, t, r, b = cell.getbbox()
            assert l > 0 and t > 0 and r < PREV_W and b < PREV_H, (mid, parts, cell.getbbox())
            layers.paste(cell, ((3 * (i % 3) + j) * PREV_W, (i // 3) * PREV_H))
    layers.save(os.path.join(C.PREVIEW_DIR, "riding_layers.png"), optimize=True)
    preview_files.append("riding_layers.png")
    # Export all 34 mount composites + layer previews for key mounts & all armors
    for mid in sorted(mounts_34.keys()):
        bns = [f"pale_mount_back_{mid}", f"pale_mount_saddle_{mid}", f"pale_mount_front_{mid}"]
        fn_comp = f"{mid}_composite.png"
        render_stack(bns, os.path.join(C.PREVIEW_DIR, fn_comp))
        preview_files.append(fn_comp)
        # Icon-handoff full composite (tightly centered upright transparent PNG for @art-icons-worker!)
        render_stack(bns, os.path.join(C.FULL_COMP_DIR, f"mount_{mid}.png"), w=164, h=144, cx=76, cy=72)

    # Keep Phase-1 individual layer preview filenames intact for UI compatibility!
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

    # All 16 armors (+ cross-family beast fits!) upright previews + @art-icons-worker armor_<id>.png!
    canonical_14_armors = [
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
    for aid in canonical_14_armors:
        # Standalone intact armor composite (back + front) for @art-icons-worker 70x70 icons!
        render_stack(
            [f"pale_marmor_back_{aid}", f"pale_marmor_front_{aid}"],
            os.path.join(C.FULL_COMP_DIR, f"armor_{aid}.png"),
            w=164, h=144, cx=76, cy=72,
        )

    preview_files = sorted(set(preview_files))
    with open(os.path.join(C.PREVIEW_DIR, "manifest.json"), "w", encoding="utf-8") as f:
        json.dump({
            "version": 4,
            "ridingLayers": {"columns": 9, "rows": 13, "ids": roster, "parts": ["rear", "front", "injury"]},
            "canvas": [PREV_W, PREV_H],
            "origin": [PREV_CX, PREV_CY],
            "stackOrder": ["back", "saddle", "armor_back", "rider", "front", "armor_front", "injury"],
            "crossFamilyBeastArmors": ["leather_beast_armor", "spiked_beast_armor", "bone_plate_beast_armor"],
            "crossFamilyTargets": ["wolf", "hyena", "hellhound"],
            "files": preview_files,
        }, f, indent=2)
    print(f"  Exported {len(preview_files)} Camp UI preview PNGs + manifest.json, plus 34 mount + 14 armor composites in full_composites/!")

    Seating.build()
    _, _, tack = C.parse_brush_verify(Seating.BRUSH.read_bytes())
    tack_image = Image.open(Seating.ATLAS).convert("RGBA")
    parsed_all.update(tack)
    atlas_map.update({k: tack_image for k in tack})
    print("11) Rendering HD visual review contact sheets...")
    render_phase2_sheet_all_mounts(atlas_map, parsed_all, sock, cups)
    render_phase2_sheet_all_armors(atlas_map, parsed_all, sock, cups)
    render_phase2_sheet_spectral_knights(atlas_map, parsed_all, sock, cups)
    render_legacy_sample_sheets(atlas_map, parsed_all, sock)
    print("COMPLETE: 327 brushes verified, 4 atlases packed, 6 review sheets saved!")


# ───────────────────────── HD Review Contact Sheets ─────────────────────────

def _draw_box(draw, x, y, w, h, title, dark=True):
    bg = (58, 79, 40, 255) if dark else (218, 209, 189, 255)
    bd = (92, 115, 72, 255) if dark else (155, 144, 122, 255)
    tc = (242, 236, 214, 255) if dark else (44, 36, 28, 255)
    draw.rectangle([x, y, x + w, y + h], fill=bg, outline=bd, width=1)
    draw.text((x + 6, y + 4), title, fill=tc)


def render_phase2_sheet_all_mounts(atlas_map, parsed_all, sock, cups):
    """phase2_sheet_all_mounts.png: All 34 mounts + spectral_warhorse on real bust_base_player + all 13 legless wrecks!"""
    ordered_mounts = [
        # Horse (10 + spectral)
        ("nag", "horse"), ("warhorse", "horse"), ("knight_warhorse", "horse"), ("sanctum_warhorse", "horse"), ("unicorn", "horse"),
        ("bone_nag", "horse"), ("bone_warhorse", "horse"), ("rotten_warhorse", "horse"), ("hellfire_destrier", "horse"), ("nightmare", "horse"),
        ("spectral_warhorse", "horse"),
        # Wolf (7)
        ("dire_mount_wolf", "wolf"), ("tamed_direwolf", "wolf"), ("frenzied_direwolf", "wolf"), ("rotten_wolf", "wolf"),
        ("undead_direwolf", "wolf"), ("frenzied_hellwolf", "wolf"), ("hellwolf_king", "wolf"),
        # Hyena (4)
        ("tamed_hyena", "hyena"), ("frenzied_hyena", "hyena"), ("rotten_hyena", "hyena"), ("frenzied_rotten_hyena", "hyena"),
        # Boar (4)
        ("war_boar", "boar"), ("ironmane_boar", "boar"), ("rotten_boar", "boar"), ("ironmane_rotten_boar", "boar"),
        # Camel (4)
        ("camel", "camel"), ("war_camel", "camel"), ("bone_camel", "camel"), ("bone_war_camel", "camel"),
        # Spider (4)
        ("spider", "spider"), ("venomfang_spider", "spider"), ("rotten_spider", "spider"), ("undead_spider", "spider"),
        # Hellhound (1)
        ("hellhound", "hellhound"),
        # Serpent (3)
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
    pw, ph = 248, 184
    W_s = 20 * 2 + cols * pw + (cols - 1) * 8
    rows_m = (len(ordered_mounts) + cols - 1) // cols  # 5 rows x 7 = 35!
    rows_w = (len(wrecks) + cols - 1) // cols          # 2 rows
    H_s = 60 + rows_m * (ph + 8) + 34 + rows_w * (146 + 8) + 28
    sheet = Image.new("RGBA", (W_s, H_s), (22, 27, 19, 255))
    draw = ImageDraw.Draw(sheet)
    draw.text((20, 12), "PHASE-2 ALL 34 MOUNTS + SPECTRAL WARHORSE (ON REAL bust_base_player PEDESTAL, #3a4f28 GRASS) + ALL 13 LEGLESS WRECKS", fill=(244, 236, 210, 255))
    draw.text((20, 30), "Every standing mount: v3 upper-body-locked monotonic 2D warp | 0.0 deg horizontal parallel silver rim | 100% legless | 0.0 spill | 0 white edge", fill=(185, 202, 174, 255))

    for i, (mid, fam) in enumerate(ordered_mounts):
        r, c = i // cols, i % cols
        px = 20 + c * (pw + 8)
        py = 56 + r * (ph + 8)
        _draw_box(draw, px, py, pw, ph, f"{i+1}. {mid} [{fam}]", dark=True)
        cx, cy = px + pw // 2 - 8, py + 92
        cup = cups[fam]
        sc = 1.28
        C.paste_bb_sprite(sheet, cx, cy, sock["atlas"], sock["sp"], ox=0, oy=cup["socket_oy"] * sc, scale=cup["socket_scale"] * sc)
        for layer in ["back", "saddle", "front"]:
            bn = f"pale_mount_{layer}_{mid}"
            C.paste_bb_sprite(sheet, cx, cy, atlas_map[bn], parsed_all[bn], scale=sc)
        bn = "pale_tack_" + mid
        C.paste_bb_sprite(sheet, cx, cy, atlas_map[bn], parsed_all[bn], scale=sc)

    wy0 = 56 + rows_m * (ph + 8) + 12
    draw.text((20, wy0), "ALL 13 LEGLESS GROUND WRECK DECALS (6 LIVING + 7 UNDEAD; UNICORN EXCLUDED PER SPEC)", fill=(240, 224, 172, 255))
    wy1 = wy0 + 22
    wh_box = 146
    for i, wb in enumerate(wrecks):
        r, c = i // cols, i % cols
        px = 20 + c * (pw + 8)
        py = wy1 + r * (wh_box + 8)
        short = wb.replace("pale_mount_wreck_", "")
        _draw_box(draw, px, py, pw, wh_box, f"Wreck: {short}", dark=(i % 2 == 0))
        C.paste_bb_sprite(sheet, px + pw // 2, py + 80, atlas_map[wb], parsed_all[wb], scale=1.22)

    out_p = os.path.join(C.ART_DIR, "phase2_sheet_all_mounts.png")
    sheet.save(out_p, "PNG", optimize=True)
    print(f"  Saved {out_p} ({W_s}x{H_s})")


def render_phase2_sheet_all_armors(atlas_map, parsed_all, sock, cups):
    """phase2_sheet_all_armors.png: All 14 armors intact vs damaged + cross-family wolf/hyena/hellhound fit comparison!"""
    rows_spec = [
        ("linen_caparison", "warhorse", "horse", "linen_caparison"),
        ("mail_barding", "warhorse", "horse", "mail_barding"),
        ("knight_barding", "knight_warhorse", "horse", "knight_barding"),
        ("blessed_barding", "sanctum_warhorse", "horse", "blessed_barding"),
        ("bone_barding", "bone_warhorse", "horse", "bone_barding"),
        ("nether_iron_barding", "nightmare", "horse", "nether_iron_barding"),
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
    # 2 columns of (Intact on Mount | Damaged on Mount | Standalone Damaged [Light BG]) -> 6 cells/row x 10 rows!
    pw, ph = 250, 178
    W_s = 20 * 2 + 6 * pw + 5 * 8
    n_rows = (len(rows_spec) + 1) // 2
    H_s = 60 + n_rows * (ph + 8) + 20
    sheet = Image.new("RGBA", (W_s, H_s), (22, 27, 19, 255))
    draw = ImageDraw.Draw(sheet)
    draw.text((20, 12), "PHASE-2 ALL 14 MOUNT ARMORS (INTACT vs GENUINE ALPHA-BREACHED DAMAGED + CROSS-FAMILY WOLF/HYENA/HELLHOUND FITS)", fill=(244, 236, 210, 255))
    draw.text((20, 30), "Each entry shows: (1) Intact on Host Mount  |  (2) Damaged on Host Mount (<=50% HP)  |  (3) Standalone Damaged Armor [Light BG proving real Alpha tear holes!]", fill=(185, 202, 174, 255))

    for idx, (label, mid, fam, akey) in enumerate(rows_spec):
        row = idx // 2
        half = idx % 2
        bx = 20 + half * (3 * pw + 3 * 8)
        by = 56 + row * (ph + 8)
        cup = cups[fam]
        sc = 1.24

        # Cell 1: Intact on host
        _draw_box(draw, bx, by, pw, ph, f"{label} [Intact]", dark=True)
        cx, cy = bx + pw // 2 - 8, by + 90
        C.paste_bb_sprite(sheet, cx, cy, sock["atlas"], sock["sp"], ox=0, oy=cup["socket_oy"] * sc, scale=cup["socket_scale"] * sc)
        for bn in [f"pale_mount_back_{mid}", f"pale_mount_saddle_{mid}", f"pale_marmor_back_{akey}", f"pale_mount_front_{mid}", f"pale_marmor_front_{akey}", f"pale_tack_{mid}"]:
            C.paste_bb_sprite(sheet, cx, cy, atlas_map[bn], parsed_all[bn], scale=sc)

        # Cell 2: Damaged on host
        x2 = bx + pw + 8
        _draw_box(draw, x2, by, pw, ph, f"{label} [Damaged]", dark=True)
        cx2 = x2 + pw // 2 - 8
        C.paste_bb_sprite(sheet, cx2, cy, sock["atlas"], sock["sp"], ox=0, oy=cup["socket_oy"] * sc, scale=cup["socket_scale"] * sc)
        for bn in [f"pale_mount_back_{mid}", f"pale_mount_saddle_{mid}", f"pale_marmor_back_{akey}_damaged", f"pale_mount_front_{mid}", f"pale_marmor_front_{akey}_damaged", f"pale_tack_{mid}"]:
            C.paste_bb_sprite(sheet, cx2, cy, atlas_map[bn], parsed_all[bn], scale=sc)

        # Cell 3: Standalone Damaged on Light Parchment (proving real Alpha tear holes!)
        x3 = bx + 2 * (pw + 8)
        _draw_box(draw, x3, by, pw, ph, f"Dmg Holes [Light]", dark=False)
        cx3 = x3 + pw // 2 - 8
        for bn in [f"pale_marmor_back_{akey}_damaged", f"pale_marmor_front_{akey}_damaged"]:
            C.paste_bb_sprite(sheet, cx3, cy, atlas_map[bn], parsed_all[bn], scale=sc)

    out_p = os.path.join(C.ART_DIR, "phase2_sheet_all_armors.png")
    sheet.save(out_p, "PNG", optimize=True)
    print(f"  Saved {out_p} ({W_s}x{H_s})")


def render_phase2_sheet_spectral_knights(atlas_map, parsed_all, sock, cups):
    """phase2_sheet_spectral_knights_5x10.png: 5 bodies + 10 heads + 15 mixed combos + mounted Hexwraith gallery!"""
    W_s, H_s = 1660, 1260
    sheet = Image.new("RGBA", (W_s, H_s), (20, 26, 20, 255))
    draw = ImageDraw.Draw(sheet)
    draw.text((20, 12), "PHASE-2 WARHAMMER 3 HEXWRAITH SPECTRAL KNIGHT: 5 BODIES x 10 HEADS (50 RANDOM COMBOS, HIGH-OPACITY A=250, 0.0 MAGENTA SPILL)", fill=(244, 236, 210, 255))
    draw.text((20, 30), "Row 1: 5 Armored Bodies (body_01..05)  |  Row 2-3: 10 Distinct Helmed/Hooded Heads (head_01..10)  |  Row 4: Mixed Foot Combos  |  Row 5: Mounted on Spectral Warhorse", fill=(182, 206, 198, 255))

    # Row 1: 5 bodies (on grass & light preview)
    pw5 = 318
    for bi in range(1, 6):
        px = 20 + (bi - 1) * (pw5 + 8)
        _draw_box(draw, px, 54, pw5, 196, f"body_{bi:02d} (A=250)", dark=True)
        C.paste_bb_sprite(sheet, px + pw5 // 2, 178, sock["atlas"], sock["sp"], scale=1.35)
        bn = f"pale_ghost_spectral_knight_body_{bi:02d}"
        C.paste_bb_sprite(sheet, px + pw5 // 2, 178, atlas_map[bn], parsed_all[bn], scale=1.35, alpha_mult=250.0 / 255.0)

    # Row 2 & 3: 10 standalone heads (5 per row)
    for hi in range(1, 11):
        r = (hi - 1) // 5
        c = (hi - 1) % 5
        px = 20 + c * (pw5 + 8)
        py = 260 + r * 170
        _draw_box(draw, px, py, pw5, 162, f"head_{hi:02d} (Grass + Light)", dark=True)
        # Right half light parchment mini-patch to prove 0 magenta halo!
        draw.rectangle([px + pw5 // 2 + 4, py + 22, px + pw5 - 6, py + 154], fill=(218, 209, 189, 255))
        bn = f"pale_ghost_spectral_knight_head_{hi:02d}"
        C.paste_bb_sprite(sheet, px + pw5 // 4, py + 122, atlas_map[bn], parsed_all[bn], scale=1.55)
        C.paste_bb_sprite(sheet, px + 3 * pw5 // 4, py + 122, atlas_map[bn], parsed_all[bn], scale=1.55)

    # Row 4: 8 cross-mixed foot combinations (testing collar seamlessness across ALL 5 bodies & ALL 10 heads!)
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

    # Row 5: 5 Mounted Hexwraiths on Spectral Warhorse (all 5 bodies + diverse heads on real 1.16x bust_base_player!)
    mounted_combos = [(1, 1), (2, 2), (3, 7), (4, 9), (5, 8)]
    cup = cups["horse"]
    for i, (bi, hi) in enumerate(mounted_combos):
        px = 20 + i * (pw5 + 8)
        py = 862
        _draw_box(draw, px, py, pw5, 378, f"Mounted Hexwraith B{bi:02d}+H{hi:02d} (Socket 1.16x)", dark=True)
        cx, cy = px + pw5 // 2 - 10, py + 225
        sc = 1.65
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


def render_legacy_sample_sheets(atlas_map, parsed_all, sock):
    """Refresh sample_sheet_mounts_layers.png & sample_sheet_riders_alignment.png using Phase-2 3-atlas brushes!"""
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

    # Sheet #1: sample_sheet_mounts_layers.png
    W1, H1 = 1660, 1420
    s1 = Image.new("RGBA", (W1, H1), (24, 28, 21, 255))
    d1 = ImageDraw.Draw(s1)
    d1.text((20, 12), "P3 SAMPLE SHEET #1 (PHASE-2 REFRESH): WARHORSE, DIRE WOLF & HEXWRAITH LAYERS (DUAL BG)", fill=(244, 236, 210, 255))
    d1.text((20, 30), "Read directly from 3 binary .brush v17 atlases (259 total brushes) | Dark BG = Tactical Grass #3a4f28 | 0.0 Spill", fill=(182, 194, 168, 255))

    def stamp(canvas, cx, cy, bns, sc=1.5):
        for bn in bns:
            C.paste_bb_sprite(canvas, cx, cy, atlas_map[bn], parsed_all[bn], scale=sc)

    pw, ph = 264, 205
    y1 = 56
    for i, (title, bns) in enumerate([
        ("1. Warhorse Back", ["pale_mount_back_warhorse"]),
        ("2. Warhorse Saddle", ["pale_mount_saddle_warhorse"]),
        ("3. Warhorse Front", ["pale_mount_front_warhorse"]),
        ("4. Warhorse Injury", ["pale_mount_inj_warhorse"]),
        ("5. Mail Back (Intact)", ["pale_marmor_back_mail_barding"]),
        ("6. Mail Front (Intact)", ["pale_marmor_front_mail_barding"]),
    ]):
        px = 20 + i * (pw + 8)
        _draw_box(d1, px, y1, pw, ph, title, dark=True)
        stamp(s1, px + pw // 2, y1 + 104, bns, 1.5)

    y2 = y1 + ph + 10
    wh_states = [
        ("Warhorse v3: Bare", ["pale_mount_back_warhorse", "pale_mount_saddle_warhorse", "pale_mount_front_warhorse"]),
        ("Warhorse v3: Intact Mail", ["pale_mount_back_warhorse", "pale_mount_saddle_warhorse", "pale_marmor_back_mail_barding", "pale_mount_front_warhorse", "pale_marmor_front_mail_barding"]),
        ("Warhorse v3: Damaged Mail", ["pale_mount_back_warhorse", "pale_mount_saddle_warhorse", "pale_marmor_back_mail_barding_damaged", "pale_mount_front_warhorse", "pale_marmor_front_mail_barding_damaged"]),
        ("Warhorse v3: Injured", ["pale_mount_back_warhorse", "pale_mount_saddle_warhorse", "pale_mount_front_warhorse", "pale_mount_inj_warhorse"]),
        ("Warhorse: Legless Wreck", ["pale_mount_wreck_horse_living"]),
    ]
    pw2, ph2 = 318, 250
    for i, (title, bns) in enumerate(wh_states):
        px = 20 + i * (pw2 + 8)
        _draw_box(d1, px, y2, pw2, ph2, title + " (1.35x + 1x)", dark=True)
        stamp(s1, px + pw2 // 2 - 4, y2 + (92 if "Wreck" in title else 76), bns, 1.32)
        d1.rectangle([px + 8, y2 + ph2 - 86, px + pw2 - 8, y2 + ph2 - 8], fill=(44, 60, 31, 255), outline=(78, 98, 62, 255))
        d1.text((px + 14, y2 + ph2 - 82), "1x Native", fill=(192, 204, 178, 255))
        stamp(s1, px + pw2 // 2 + 12, y2 + ph2 - (44 if "Wreck" in title else 58), bns, 0.82)

    y3 = y2 + ph2 + 10
    for i, (title, bns) in enumerate(wh_states):
        px = 20 + i * (pw2 + 8)
        _draw_box(d1, px, y3, pw2, 200, title + " [Light BG]", dark=False)
        stamp(s1, px + pw2 // 2 - 4, y3 + (110 if "Wreck" in title else 94), bns, 1.45)

    y4 = y3 + 212
    for i, (title, bns) in enumerate([
        ("Wolf v3: Back", ["pale_mount_back_dire_mount_wolf"]),
        ("Wolf v3: Saddle", ["pale_mount_saddle_dire_mount_wolf"]),
        ("Wolf v3: Front", ["pale_mount_front_dire_mount_wolf"]),
        ("Wolf v3: Bare", ["pale_mount_back_dire_mount_wolf", "pale_mount_saddle_dire_mount_wolf", "pale_mount_front_dire_mount_wolf"]),
        ("Wolf v3: Injured", ["pale_mount_back_dire_mount_wolf", "pale_mount_saddle_dire_mount_wolf", "pale_mount_front_dire_mount_wolf", "pale_mount_inj_dire_mount_wolf"]),
        ("Wolf: Legless Wreck", ["pale_mount_wreck_wolf_living"]),
    ]):
        px = 20 + i * (pw + 8)
        _draw_box(d1, px, y4, pw, 195, title, dark=True)
        stamp(s1, px + pw // 2 - 4, y4 + (108 if "Wreck" in title else 88), bns, 1.55)

    y5 = y4 + 207
    for i, (title, bns) in enumerate([
        ("Hexwraith: Body 01", ["pale_ghost_spectral_knight_body_01"]),
        ("Hexwraith: Head 01", ["pale_ghost_spectral_knight_head_01"]),
        ("Hexwraith: Full 01", ["pale_ghost_spectral_knight_body_01", "pale_ghost_spectral_knight_head_01"]),
        ("Hexwraith: Horse Back+Saddle", ["pale_mount_back_spectral_warhorse", "pale_mount_saddle_spectral_warhorse"]),
        ("Hexwraith: Horse Front", ["pale_mount_front_spectral_warhorse"]),
        ("Hexwraith: Horse Full", ["pale_mount_back_spectral_warhorse", "pale_mount_saddle_spectral_warhorse", "pale_mount_front_spectral_warhorse"]),
    ]):
        px = 20 + i * (pw + 8)
        _draw_box(d1, px, y5, pw, 235, title, dark=True)
        is_r = "Body" in title or "Head" in title or "Full 01" in title
        stamp(s1, px + pw // 2 - (0 if is_r else 6), y5 + (132 if is_r else 102), bns, 1.48 if is_r else 1.45)

    y6 = y5 + 245
    for i, (title, bns) in enumerate([
        ("Wolf v3 [Light]", ["pale_mount_back_dire_mount_wolf", "pale_mount_saddle_dire_mount_wolf", "pale_mount_front_dire_mount_wolf"]),
        ("Boar+Ironmane [Light]", ["pale_mount_back_ironmane_boar", "pale_mount_saddle_ironmane_boar", "pale_marmor_back_ironmane_boar_armor", "pale_mount_front_ironmane_boar", "pale_marmor_front_ironmane_boar_armor"]),
        ("Camel+Scale [Light]", ["pale_mount_back_war_camel", "pale_mount_saddle_war_camel", "pale_marmor_back_scale_camel_barding", "pale_mount_front_war_camel", "pale_marmor_front_scale_camel_barding"]),
        ("Spider+Carapace [Light]", ["pale_mount_back_venomfang_spider", "pale_mount_saddle_venomfang_spider", "pale_marmor_back_spider_carapace", "pale_mount_front_venomfang_spider", "pale_marmor_front_spider_carapace"]),
        ("Hellhound+Spiked [Light]", ["pale_mount_back_hellhound", "pale_mount_saddle_hellhound", "pale_marmor_back_spiked_beast_armor_hellhound", "pale_mount_front_hellhound", "pale_marmor_front_spiked_beast_armor_hellhound"]),
        ("Hexwraith Horse [Light]", ["pale_mount_back_spectral_warhorse", "pale_mount_saddle_spectral_warhorse", "pale_mount_front_spectral_warhorse"]),
    ]):
        px = 20 + i * (pw + 8)
        _draw_box(d1, px, y6, pw, 205, title, dark=False)
        stamp(s1, px + pw // 2 - 4, y6 + 94, bns, 1.42)

    s1.save(os.path.join(C.ART_DIR, "sample_sheet_mounts_layers.png"), "PNG", optimize=True)

    # Sheet #2: sample_sheet_riders_alignment.png (All 7 Families Rider Alignment Showcase!)
    W2, H2 = 1660, 1312
    s2 = Image.new("RGBA", (W2, H2), (22, 27, 19, 255))
    d2 = ImageDraw.Draw(s2)
    d2.text((20, 12), "P3 SAMPLE SHEET #2 (PHASE-2 REFRESH): ALL 7 MOUNT FAMILIES RIDER ALIGNMENT ON REAL bust_base_player (GRASS #3a4f28)", fill=(244, 236, 210, 255))
    d2.text((20, 30), "Guides: Orange = Socket Rim (y=-74) | Gold = Mount Cup (y=-62) | Cyan = Rider Eye Line | Right Inset = 1x Native", fill=(188, 202, 176, 255))

    def render_scene(canvas, cx, cy, zoom, layers):
        for item in layers:
            atl, sp, ox, oy, fl, sc = item[:6]
            am = item[6] if len(item) > 6 else 1.0
            C.paste_bb_sprite(canvas, cx, cy, atl, sp, ox=ox * zoom, oy=oy * zoom, flip=fl, scale=sc * zoom, alpha_mult=am)

    def m_layer(bn, flip=False, sc=1.0, am=1.0):
        return (atlas_map[bn], parsed_all[bn], 0, 0, flip, sc, am)

    cases = [
        ("1. Human (Kite+Spear) + Knight Warhorse + Knight Plate", [
            (img0, b0["bust_base_player"], 0, 4, False, 1.16),
            m_layer("pale_mount_back_knight_warhorse"), m_layer("pale_mount_saddle_knight_warhorse"), m_layer("pale_marmor_back_knight_barding"),
            (img0, b0["bust_naked_body_01"], -2, 27, False, 0.94), (img0, b0["bust_body_22"], -2, 27, False, 0.94),
            (img0, b0["bust_head_01"], -2, 27, False, 1.0), (img0, b0["bust_helmet_40"], -2, 27, False, 1.0),
            m_layer("pale_mount_front_knight_warhorse"), m_layer("pale_marmor_front_knight_barding"),
            m_layer("pale_tack_knight_warhorse"),
            (imgi, bi["shield_kite_01"], -1, 23, False, 1.0), (imgi, bi["icon_spear_03"], -1, 25, False, 1.0),
        ], 43, "Horse SocketScale=1.16 | Knight Plate + Full Chanfron"),
        ("2. Human (2H Polearm) + War Camel + Bronze Scale", [
            (img0, b0["bust_base_player"], 0, 4, False, 1.16),
            m_layer("pale_mount_back_war_camel"), m_layer("pale_mount_saddle_war_camel"), m_layer("pale_marmor_back_scale_camel_barding"),
            (img0, b0["bust_naked_body_01"], -2, 28, False, 0.94), (img0, b0["bust_body_22"], -2, 28, False, 0.94),
            (img0, b0["bust_head_01"], -2, 28, False, 1.0), (img0, b0["bust_helmet_01"], -2, 28, False, 1.0),
            m_layer("pale_mount_front_war_camel"), m_layer("pale_marmor_front_scale_camel_barding"),
            m_layer("pale_tack_war_camel"),
            (imgi, bi["icon_longaxe_01"], -1, 26, False, 1.0),
        ], 44, "Camel SocketScale=1.16 | rider=(-2,+28) | 0.0 deg base"),
        ("3. Barrow King (pale_lich) + Nightmare + Nether Iron", [
            (img0, b0["bust_base_player"], 0, 4, False, 1.18),
            m_layer("pale_mount_back_nightmare", sc=1.03), m_layer("pale_mount_saddle_nightmare", sc=1.03), m_layer("pale_marmor_back_nether_iron_barding", sc=1.03),
            (img_lich, b_lich["pale_lich_body"], -2, 32, False, 1.0), (img_lich, b_lich["pale_lich_armor"], -2, 32, False, 1.0),
            (img_lich, b_lich["pale_lich_head"], -2, 32, False, 1.0), (img_lich, b_lich["pale_lich_helmet"], -2, 32, False, 1.0),
            m_layer("pale_mount_front_nightmare", sc=1.03), m_layer("pale_marmor_front_nether_iron_barding", sc=1.03),
            m_layer("pale_tack_nightmare", sc=1.03),
            (imgi, bi["icon_named_longaxe_01"], -1, 29, False, 1.0),
        ], 47, "Nightmare + Nether Iron | SocketScale=1.18 | 0 skirt leak"),
        ("4. Hexwraith Spectral Knight (B02+H02) + Spectral Horse", [
            (img0, b0["bust_base_player"], 0, 4, False, 1.16),
            m_layer("pale_mount_back_spectral_warhorse", am=246.0 / 255.0), m_layer("pale_mount_saddle_spectral_warhorse", am=246.0 / 255.0),
            (atlas_map["pale_ghost_spectral_knight_body_02"], parsed_all["pale_ghost_spectral_knight_body_02"], -3, 26, False, 1.0, 250.0 / 255.0),
            (atlas_map["pale_ghost_spectral_knight_head_02"], parsed_all["pale_ghost_spectral_knight_head_02"], -3, 26, False, 1.0, 250.0 / 255.0),
            m_layer("pale_mount_front_spectral_warhorse", am=246.0 / 255.0),
            m_layer("pale_tack_spectral_warhorse", am=246.0 / 255.0),
            (imgi, bi["icon_named_longaxe_01"], -2, 25, False, 1.0),
        ], 50, "5x10 Hexwraith Random Variant | A=250/246 | 0.0 deg base"),
        ("5. Goblin + Venomfang Spider + Spider Carapace", [
            (img0, b0["bust_base_player"], 0, 4, False, 1.13),
            m_layer("pale_mount_back_venomfang_spider", sc=0.98), m_layer("pale_mount_saddle_venomfang_spider", sc=0.98), m_layer("pale_marmor_back_spider_carapace", sc=0.98),
            (img2, b2["bust_goblin_01_body"], -2, 19, True, 1.0), (img2, b2["bust_goblin_01_head_01"], -2, 19, True, 1.0),
            m_layer("pale_mount_front_venomfang_spider", sc=0.98), m_layer("pale_marmor_front_spider_carapace", sc=0.98),
            m_layer("pale_tack_venomfang_spider", sc=0.98),
            (imgi, bi["icon_spear_01"], -1, 17, False, 1.0),
        ], 30, "100% Legless Spider SocketScale=1.13 | rider=(-2,+19)"),
        ("6. Enemy Flipped Left + Ironmane Boar + Ironmane Armor", [
            (img0, b0["bust_base_player"], 0, 4, False, 1.16),
            m_layer("pale_mount_back_ironmane_boar", flip=True), m_layer("pale_mount_saddle_ironmane_boar", flip=True), m_layer("pale_marmor_back_ironmane_boar_armor", flip=True),
            (img0, b0["bust_naked_body_01"], 2, 21, True, .94), (img0, b0["bust_body_22"], 2, 21, True, .94),
            (img0, b0["bust_head_01"], 2, 21, True, 1.0), (img0, b0["bust_helmet_40"], 2, 21, True, 1.0),
            m_layer("pale_mount_front_ironmane_boar", flip=True), m_layer("pale_marmor_front_ironmane_boar_armor", flip=True),
            m_layer("pale_tack_ironmane_boar", flip=True),
            (imgi, bi["shield_kite_01"], 1, 17, True, 1.0), (imgi, bi["icon_spear_03"], 1, 19, True, 1.0),
        ], 37, "Boar SocketScale=1.16 | flip=true -> rider=(+2,+21)"),
    ]

    pw_r, ph_r = 532, 476
    for idx, (title, layers, eye_y, note) in enumerate(cases):
        col, row = idx % 3, idx // 3
        px, py = 20 + col * (pw_r + 12), 56 + row * (ph_r + 12)
        d2.rectangle([px, py, px + pw_r, py + ph_r], fill=(58, 79, 40, 255), outline=(96, 120, 74, 255), width=1)
        d2.text((px + 10, py + 8), title, fill=(246, 240, 218, 255))
        d2.text((px + 10, py + 24), note, fill=(198, 212, 182, 255))
        zoom, cx, cy = 2.05, px + 175, py + 278
        for gy, gcol, glbl in [(-74, (215, 138, 60, 200), "Rim y=-74"), (-62, (235, 208, 92, 170), "Cup y=-62"), (eye_y, (90, 228, 245, 190), f"Eye y=+{eye_y}")]:
            sy = int(round(cy - gy * zoom))
            d2.line([(px + 14, sy), (px + pw_r - 14, sy)], fill=gcol, width=1)
            d2.text((px + 12, sy - 13), glbl, fill=gcol[:3] + (255,))
        d2.line([(cx, py + 46), (cx, py + ph_r - 26)], fill=(86, 110, 66, 160), width=1)
        render_scene(s2, cx, cy, zoom, layers)
        ix, iy, iw, ih = px + pw_r - 160, py + ph_r - 182, 150, 172
        d2.rectangle([ix, iy, ix + iw, iy + ih], fill=(48, 66, 33, 255), outline=(88, 110, 68, 255), width=1)
        d2.text((ix + 6, iy + 4), "1x Native Grass", fill=(204, 216, 188, 255))
        render_scene(s2, ix + (85 if "Flipped" in title else 62), iy + 96, 1.0, layers)

    # Bottom verification strip: Hyena+Spiked | Hellhound+BonePlate | Dismount Restored + Wreck
    by = 56 + 2 * (ph_r + 12) + 4
    bh = 228
    # Strip A: Hyena + Spiked Beast Armor & Hellhound + Bone Plate Beast Armor
    bx0 = 20
    _draw_box(d2, bx0, by, pw_r, bh, "Strip A: Hyena+Spiked (1.14x)  |  Hellhound+BonePlate (1.14x)  |  Wolf+Leather (1.14x)", dark=True)
    for ox_c, mid, akey, fam_oy in [
        (88, "frenzied_hyena", "spiked_beast_armor_hyena", 20),
        (264, "hellhound", "bone_plate_beast_armor_hellhound", 20),
        (440, "dire_mount_wolf", "leather_beast_armor_wolf", 17),
    ]:
        render_scene(s2, bx0 + ox_c, by + 132, 1.0, [
            (img0, b0["bust_base_player"], 0, 4, False, 1.14),
            m_layer(f"pale_mount_back_{mid}"), m_layer(f"pale_mount_saddle_{mid}"), m_layer(f"pale_marmor_back_{akey}"),
            (img0, b0["bust_naked_body_01"], -2, fam_oy, False, .94), (img0, b0["bust_body_22"], -2, fam_oy, False, .94),
            (img0, b0["bust_head_01"], -2, fam_oy, False, 1.0), (img0, b0["bust_helmet_01"], -2, fam_oy, False, 1.0),
            m_layer(f"pale_mount_front_{mid}"), m_layer(f"pale_marmor_front_{akey}"),
            m_layer(f"pale_tack_{mid}"),
            (atlas_map["pale_rein_mail"], parsed_all["pale_rein_mail"], 0, -7 if fam_oy == 17 else -6, False, 1.0),
        ])
    # Strip B: Unicorn + Blessed Barding | Hellfire Destrier + Bone Barding
    bx1 = 20 + (pw_r + 12)
    _draw_box(d2, bx1, by, pw_r, bh, "Strip B: Unicorn + Blessed Barding  |  Hellfire Destrier + Bone Barding", dark=True)
    for ox_c, mid, akey in [(138, "unicorn", "blessed_barding"), (392, "hellfire_destrier", "bone_barding")]:
        render_scene(s2, bx1 + ox_c, by + 132, 1.12, [
            (img0, b0["bust_base_player"], 0, 4, False, 1.16),
            m_layer(f"pale_mount_back_{mid}"), m_layer(f"pale_mount_saddle_{mid}"), m_layer(f"pale_marmor_back_{akey}"),
            (img0, b0["bust_naked_body_01"], -2, 27, False, 0.94), (img0, b0["bust_body_22"], -2, 27, False, 0.94),
            (img0, b0["bust_head_01"], -2, 27, False, 1.0), (img0, b0["bust_helmet_40"], -2, 27, False, 1.0),
            m_layer(f"pale_mount_front_{mid}"), m_layer(f"pale_marmor_front_{akey}"),
            m_layer(f"pale_tack_{mid}"), m_layer("pale_rein_mail"),
        ])
    # Strip C: Dismount Restored (1.00x, 0 Drift) | Undead Horse Wreck | Hellhound Wreck
    bx2 = 20 + 2 * (pw_r + 12)
    _draw_box(d2, bx2, by, pw_r, bh, "Strip C: Dismount Restored (1.00x, 0 Drift)  |  Undead Wrecks", dark=True)
    render_scene(s2, bx2 + 95, by + 132, 1.05, [
        (img0, b0["bust_base_player"], 0, 0, False, 1.0),
        (img0, b0["bust_naked_body_01"], 0, 0, False, 1.0), (img0, b0["bust_body_22"], 0, 0, False, 1.0),
        (img0, b0["bust_head_01"], 0, 0, False, 1.0), (img0, b0["bust_helmet_40"], 0, 0, False, 1.0),
        (imgi, bi["shield_kite_01"], 0, 0, False, 1.0), (imgi, bi["icon_spear_03"], 0, 0, False, 1.0),
    ])
    render_scene(s2, bx2 + 275, by + 138, 1.0, [m_layer("pale_mount_wreck_horse_undead")])
    render_scene(s2, bx2 + 442, by + 138, 1.0, [m_layer("pale_mount_wreck_hellhound_undead")])

    d2.text((20, H2 - 22), "Phase-2 Complete: 34 Mounts + 14 Cross-Family Armors (Intact/Damaged) + 13 Wrecks + 5x10 Hexwraith = 259 Brushes across 3 .brush Atlases.", fill=(185, 240, 170, 255))
    s2.save(os.path.join(C.ART_DIR, "sample_sheet_riders_alignment.png"), "PNG", optimize=True)


if __name__ == "__main__":
    main()
