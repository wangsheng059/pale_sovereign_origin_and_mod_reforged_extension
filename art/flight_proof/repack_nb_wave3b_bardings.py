r"""
Wave-3B 3D Bardings, Camp Preview Layers & Barding Icons Repacker
(`mod_src/art/flight_proof/repack_nb_wave3b_bardings.py`).

Pure post-processing of authentic Nano Banana Wave-3A + Wave-3B barding masters
(ZERO `PIL.ImageDraw`, ZERO writes to `mod_src/integration/**`, ZERO legacy carry-overs):
  1. Packs all 4 `pale_marmor_*.brush` atlases (`1,080` total brushes, 100% schema parity):
       - `flight_p3/staged_nb/brushes/pale_marmor_wyvern.brush` (192)
       - `flight_p4_34/staged_nb/brushes/pale_marmor_bats_endgame.brush` (224)
       - `flight_p4_1/staged_nb/brushes/pale_marmor_raptor_vulture.brush` (320)
       - `flight_p4_2/staged_nb/brushes/pale_marmor_pegasus_gryphon.brush` (344: 320 Gryphon + 24 Bespoke Bretonnian Pegasus 3D bardings)
  2. Exports all `96` left-facing `70x70` barding inventory icons (`gfx/ui/items/mounts/armor/pale_marmor_*.png`).
  3. Exports all `864` `172x148` (`0` border clip) camp barding layer PNGs (`gfx/ui/mounts/preview/*.png`)
     aligned 1:1 with each host mount's staged camp preview scale.
"""

from __future__ import annotations

import argparse
import json
import os
import sys
from pathlib import Path
from typing import Dict, List, Sequence, Tuple

import numpy as np
from PIL import Image
from scipy import ndimage

ROOT = Path(r"D:\Battle Brothers V1.5.2.3")
sys.path.insert(0, str(ROOT / r"mod_src\art\flight_proof"))
sys.path.insert(0, str(ROOT / r"mod_src\art\cavalry_p3"))
sys.path.insert(0, str(ROOT / r"mod_src\art\flight_p4_2"))

import flight_nb_core as NB  # noqa: E402
import p3_core as C  # noqa: E402
import repack_nb_bretonnia_pegasus as BP  # noqa: E402

ART = ROOT / r"mod_src\art"
INTEG = ROOT / r"mod_src\integration\pale_sovereign"
HERE = Path(__file__).resolve().parent


# ---------------------------------------------------------------------------
# Tuned Host-Mount Geometries (Locked 1:1 with `repack_nb_p3 / p4_1 / p4_2 / p4_34`)
# ---------------------------------------------------------------------------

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
    "folded_canvas_wh": (264, 188),
    "spread_canvas_wh": (296, 216),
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

VULTURE_GEOM = {
    **BIRD_GEOM,
    "A_m_1024": 368.0,
    "Y_bot0_m": 911.0,
    "x_orig_left_1024": 170.0,
    "min_cup_coverage": 0.84,
}

GRYPHON_GEOM = {
    "cx_m_1024": 510.0,
    "A_m_1024": 348.0,
    "Y_bot0_m": 882.0,
    "x_orig_left_1024": 162.0,
    "x_orig_right_1024": 858.0,
    "tail_lift_y": 55.0,
    "tail_lift_x0_1024": 85.0,
    "tail_lift_x1_1024": 148.0,
    "clip_left_below_rim": False,
    "vlock_x_1024": [0.0, 240.0, 480.0, 720.0, 1024.0],
    "vlock_y": [575.0, 590.0, 670.0, 706.0, 718.0],
    "min_cup_coverage": 0.86,
    "folded_canvas_wh": (264, 208),
    "spread_canvas_wh": (348, 252),
}

DREAD_GRYPHON_FOLDED_GEOM = {
    **GRYPHON_GEOM,
    "cx_m_1024": 528.0,
    "A_m_1024": 334.0,
    "x_orig_left_1024": 194.0,
    "x_orig_right_1024": 862.0,
}

DREAD_GRYPHON_SPREAD_GEOM = {
    **GRYPHON_GEOM,
    "cx_m_1024": 550.0,
    "A_m_1024": 318.0,
    "x_orig_left_1024": 232.0,
    "x_orig_right_1024": 868.0,
}


# ---------------------------------------------------------------------------
# Color Grades for `v0..v3` Barding Variants
# ---------------------------------------------------------------------------

LEATHER_GRADES = [
    {"tint_rgb": (150, 132, 104), "luma_gamma": 1.00, "sat_mult": 1.00},
    {"tint_rgb": (124, 112, 98),  "luma_gamma": 1.06, "sat_mult": 0.86},
    {"tint_rgb": (156, 118, 84),  "luma_gamma": 0.98, "sat_mult": 1.04},
    {"tint_rgb": (110, 104, 112), "luma_gamma": 1.10, "sat_mult": 0.80},
]

CLOTH_GRADES = [
    {"tint_rgb": (162, 146, 122), "luma_gamma": 1.00, "sat_mult": 1.00},
    {"tint_rgb": (132, 148, 168), "luma_gamma": 0.98, "sat_mult": 0.92},
    {"tint_rgb": (168, 114, 96),  "luma_gamma": 1.02, "sat_mult": 1.04},
    {"tint_rgb": (122, 136, 114), "luma_gamma": 1.05, "sat_mult": 0.88},
]

SCALE_GRADES = [
    {"tint_rgb": (146, 142, 132), "luma_gamma": 1.00, "sat_mult": 1.00},
    {"tint_rgb": (158, 164, 170), "luma_gamma": 0.96, "sat_mult": 0.86},
    {"tint_rgb": (152, 130, 104), "luma_gamma": 1.04, "sat_mult": 0.98},
    {"tint_rgb": (118, 122, 128), "luma_gamma": 1.10, "sat_mult": 0.82},
]

MAIL_GRADES = [
    {"tint_rgb": (148, 150, 154), "luma_gamma": 1.00, "sat_mult": 1.00},
    {"tint_rgb": (164, 168, 174), "luma_gamma": 0.95, "sat_mult": 0.88},
    {"tint_rgb": (146, 136, 122), "luma_gamma": 1.04, "sat_mult": 0.94},
    {"tint_rgb": (118, 122, 130), "luma_gamma": 1.10, "sat_mult": 0.84},
]

PLATE_GRADES = [
    {"tint_rgb": (160, 156, 148), "luma_gamma": 1.00, "sat_mult": 1.00},
    {"tint_rgb": (172, 176, 182), "luma_gamma": 0.94, "sat_mult": 0.86},
    {"tint_rgb": (168, 148, 118), "luma_gamma": 1.02, "sat_mult": 1.02},
    {"tint_rgb": (126, 128, 136), "luma_gamma": 1.10, "sat_mult": 0.84},
]

BLESSED_GRADES = [
    {"tint_rgb": (184, 172, 146), "luma_gamma": 1.00, "sat_mult": 1.00},
    {"tint_rgb": (192, 194, 198), "luma_gamma": 0.95, "sat_mult": 0.84},
    {"tint_rgb": (196, 168, 122), "luma_gamma": 0.98, "sat_mult": 1.05},
    {"tint_rgb": (162, 170, 184), "luma_gamma": 1.02, "sat_mult": 0.90},
]

BONE_GRADES = [
    {"tint_rgb": (186, 176, 152), "luma_gamma": 1.00, "sat_mult": 1.00, "glow_rgb": None},
    {"tint_rgb": (176, 188, 196), "luma_gamma": 0.96, "sat_mult": 0.84, "glow_rgb": (152, 230, 250)},
    {"tint_rgb": (150, 128, 112), "luma_gamma": 1.10, "sat_mult": 0.92, "glow_rgb": (232, 96, 50)},
    {"tint_rgb": (164, 152, 176), "luma_gamma": 1.06, "sat_mult": 0.88, "glow_rgb": (188, 108, 242)},
]

NETHER_GRADES = [
    {"tint_rgb": (120, 132, 150), "luma_gamma": 1.00, "sat_mult": 1.00, "glow_rgb": None},
    {"tint_rgb": (112, 124, 146), "luma_gamma": 0.96, "sat_mult": 0.90, "glow_rgb": (152, 230, 250)},
    {"tint_rgb": (134, 110, 104), "luma_gamma": 1.08, "sat_mult": 0.94, "glow_rgb": (232, 96, 50)},
    {"tint_rgb": (122, 110, 144), "luma_gamma": 1.04, "sat_mult": 0.92, "glow_rgb": (188, 108, 242)},
]


# ---------------------------------------------------------------------------
# All 19 Pixel-Locked 3D Barding Extraction Jobs
# ---------------------------------------------------------------------------

BARDING_JOBS = [
    # ---- 1. pale_marmor_wyvern.brush (flight_p3: 192 brushes) ----
    {
        "barding_id": "wyvern_hide_saddle",
        "arm_stem": "flight_p3/masters/master_barding_wyvern_hide",
        "bare_stem": "flight_p3/masters/master_wyvern_tamed",
        "bare_chroma": "magenta",
        "sc": 1.24, "rider": "orc_warrior", "seat": (-10, 27),
        "geom": ADULT_WYVERN_GEOM,
        "grades": LEATHER_GRADES,
        "fams": ("", "_wyvern"),
        "camp_stem": "wyvern_hide_saddle_wyvern",
        "host_mount": ("flight_p3", "pale_mounts_wyvern.brush", "wyvern_tamed"),
        "export_icon": True,
        "shard": "flight_p3",
        "brush": "pale_marmor_wyvern.brush",
    },
    {
        "barding_id": "crude_wyvern_barding",
        "arm_stem": "flight_p3/masters/master_barding_crude_wyvern",
        "bare_stem": "flight_p3/masters/master_wyvern_tamed",
        "bare_chroma": "magenta",
        "sc": 1.24, "rider": "orc_warrior", "seat": (-10, 27),
        "geom": ADULT_WYVERN_GEOM,
        "grades": LEATHER_GRADES,
        "fams": ("", "_wyvern"),
        "camp_stem": "crude_wyvern_barding_wyvern",
        "host_mount": ("flight_p3", "pale_mounts_wyvern.brush", "wyvern_tamed"),
        "export_icon": True,
        "shard": "flight_p3",
        "brush": "pale_marmor_wyvern.brush",
    },
    {
        "barding_id": "bone_wyvern_barding",
        "arm_stem": "flight_p3/masters/master_barding_bone_wyvern",
        "bare_stem": "flight_p3/masters/master_undead_wyvern",
        "bare_chroma": "green",
        "sc": 1.24, "rider": "ascended_lich", "seat": (-10, 27),
        "geom": ADULT_WYVERN_GEOM,
        "grades": BONE_GRADES,
        "fams": ("", "_wyvern"),
        "camp_stem": "bone_wyvern_barding_wyvern",
        "host_mount": ("flight_p3", "pale_mounts_wyvern.brush", "undead_wyvern"),
        "export_icon": True,
        "shard": "flight_p3",
        "brush": "pale_marmor_wyvern.brush",
    },

    # ---- 2. pale_marmor_bats_endgame.brush (flight_p4_34: 224 brushes) ----
    {
        "barding_id": "nether_wyvern_barding",
        "arm_stem": "flight_p3/masters/master_barding_nether_wyvern",
        "bare_stem": "flight_p4_34/masters/master_nether_bone_wyvern",
        "bare_chroma": "green",
        "sc": 1.26, "inset_x": 4.88, "h_rim": 12.0,
        "rider": "ascended_lich", "seat": (-10, 27),
        "geom": ADULT_WYVERN_GEOM,
        "grades": NETHER_GRADES,
        "fams": ("", "_wyvern"),
        "camp_stem": "nether_wyvern_barding_wyvern",
        "host_mount": ("flight_p4_34", "pale_mounts_bats_endgame.brush", "nether_bone_wyvern"),
        "export_icon": True,
        "shard": "flight_p4_34",
        "brush": "pale_marmor_bats_endgame.brush",
    },
    {
        "barding_id": "bat_leather_harness",
        "arm_stem": "flight_p4_34/masters/master_barding_bat_leather",
        "bare_stem": "flight_p4_34/masters/master_cave_bat",
        "bare_chroma": "green",
        "sc": 1.14, "rider": "goblin_rider", "seat": (-8, 20),
        "geom": BAT_GEOM,
        "grades": LEATHER_GRADES,
        "fams": ("", "_giant_bat"),
        "camp_stem": "bat_leather_harness_giant_bat",
        "host_mount": ("flight_p4_34", "pale_mounts_bats_endgame.brush", "cave_bat"),
        "export_icon": True,
        "shard": "flight_p4_34",
        "brush": "pale_marmor_bats_endgame.brush",
    },
    {
        "barding_id": "wyvern_hide_saddle",
        "arm_stem": "flight_p4_34/masters/master_barding_bat_wyvern_hide",
        "bare_stem": "flight_p4_34/masters/master_cave_bat",
        "bare_chroma": "green",
        "sc": 1.15, "rider": "human_knight", "seat": (-8, 21),
        "geom": BAT_GEOM,
        "grades": LEATHER_GRADES,
        "fams": ("_giant_bat",),
        "camp_stem": "wyvern_hide_saddle_giant_bat",
        "host_mount": ("flight_p4_34", "pale_mounts_bats_endgame.brush", "sky_hunter_bat"),
        "export_icon": False,
        "shard": "flight_p4_34",
        "brush": "pale_marmor_bats_endgame.brush",
    },
    {
        "barding_id": "bone_bat_harness",
        "arm_stem": "flight_p4_34/masters/master_barding_bone_bat",
        "bare_stem": "flight_p4_34/masters/master_vampiric_bat",
        "bare_chroma": "green",
        "sc": 1.16, "rider": "ascended_lich", "seat": (-8, 24),
        "geom": BAT_GEOM,
        "grades": BONE_GRADES,
        "fams": ("", "_giant_bat"),
        "camp_stem": "bone_bat_harness_giant_bat",
        "host_mount": ("flight_p4_34", "pale_mounts_bats_endgame.brush", "vampiric_bat_mount"),
        "export_icon": True,
        "shard": "flight_p4_34",
        "brush": "pale_marmor_bats_endgame.brush",
    },

    # ---- 3. pale_marmor_raptor_vulture.brush (flight_p4_1: 320 brushes) ----
    {
        "barding_id": "feathered_caparison",
        "arm_stem": "flight_p4_1/masters/master_barding_feathered_caparison_raptor",
        "bare_stem": "flight_p4_1/masters/master_tamed_eagle",
        "bare_chroma": "green",
        "sc": 1.14, "rider": "human_knight", "seat": (-6, 19),
        "geom": BIRD_GEOM,
        "grades": CLOTH_GRADES,
        "fams": ("", "_raptor"),
        "camp_stem": "feathered_caparison_raptor",
        "host_mount": ("flight_p4_1", "pale_mounts_raptor_vulture.brush", "tamed_eagle"),
        "export_icon": True,
        "shard": "flight_p4_1",
        "brush": "pale_marmor_raptor_vulture.brush",
    },
    {
        "barding_id": "raptor_scale_barding",
        "arm_stem": "flight_p4_1/masters/master_barding_raptor_scale",
        "bare_stem": "flight_p4_1/masters/master_tamed_eagle",
        "bare_chroma": "green",
        "sc": 1.14, "rider": "human_knight", "seat": (-6, 19),
        "geom": BIRD_GEOM,
        "grades": SCALE_GRADES,
        "fams": ("", "_raptor"),
        "camp_stem": "raptor_scale_barding_raptor",
        "host_mount": ("flight_p4_1", "pale_mounts_raptor_vulture.brush", "tamed_eagle"),
        "export_icon": True,
        "shard": "flight_p4_1",
        "brush": "pale_marmor_raptor_vulture.brush",
    },
    {
        "barding_id": "wyvern_hide_saddle",
        "arm_stem": "flight_p4_1/masters/master_barding_wyvern_hide_raptor",
        "bare_stem": "flight_p4_1/masters/master_tamed_eagle",
        "bare_chroma": "green",
        "sc": 1.14, "rider": "human_knight", "seat": (-6, 19),
        "geom": BIRD_GEOM,
        "grades": LEATHER_GRADES,
        "fams": ("_raptor",),
        "camp_stem": "wyvern_hide_saddle_raptor",
        "host_mount": ("flight_p4_1", "pale_mounts_raptor_vulture.brush", "tamed_eagle"),
        "export_icon": False,
        "shard": "flight_p4_1",
        "brush": "pale_marmor_raptor_vulture.brush",
    },
    {
        "barding_id": "bone_wyvern_barding",
        "arm_stem": "flight_p4_1/masters/master_barding_bone_raptor",
        "bare_stem": "flight_p4_1/masters/master_tamed_eagle",
        "bare_chroma": "green",
        "sc": 1.14, "rider": "ascended_lich", "seat": (-6, 23),
        "geom": BIRD_GEOM,
        "grades": BONE_GRADES,
        "fams": ("_raptor",),
        "camp_stem": "bone_wyvern_barding_raptor",
        "host_mount": ("flight_p4_1", "pale_mounts_raptor_vulture.brush", "undead_eagle"),
        "export_icon": False,
        "shard": "flight_p4_1",
        "brush": "pale_marmor_raptor_vulture.brush",
    },
    {
        "barding_id": "raptor_scale_barding",
        "arm_stem": "flight_p4_1/masters/master_barding_raptor_scale_vulture",
        "bare_stem": "flight_p4_1/masters/master_carrion_vulture",
        "bare_chroma": "green",
        "sc": 1.10, "rider": "human_knight", "seat": (-5, 18),
        "geom": VULTURE_GEOM,
        "grades": SCALE_GRADES,
        "fams": ("_vulture",),
        "camp_stem": "raptor_scale_barding_vulture",
        "host_mount": ("flight_p4_1", "pale_mounts_raptor_vulture.brush", "carrion_vulture"),
        "export_icon": False,
        "shard": "flight_p4_1",
        "brush": "pale_marmor_raptor_vulture.brush",
    },
    {
        "barding_id": "bone_wyvern_barding",
        "arm_stem": "flight_p4_1/masters/master_barding_bone_vulture",
        "bare_stem": "flight_p4_1/masters/master_carrion_vulture",
        "bare_chroma": "green",
        "sc": 1.10, "rider": "ascended_lich", "seat": (-5, 22),
        "geom": VULTURE_GEOM,
        "grades": BONE_GRADES,
        "fams": ("_vulture",),
        "camp_stem": "bone_wyvern_barding_vulture",
        "host_mount": ("flight_p4_1", "pale_mounts_raptor_vulture.brush", "ash_vulture"),
        "export_icon": False,
        "shard": "flight_p4_1",
        "brush": "pale_marmor_raptor_vulture.brush",
    },
    {
        "barding_id": "feathered_caparison",
        "arm_stem": "flight_p4_1/masters/master_barding_feathered_caparison_raptor",
        "bare_stem": "flight_p4_1/masters/master_tamed_eagle",
        "bare_chroma": "green",
        "sc": 1.10, "rider": "human_knight", "seat": (-5, 18),
        "geom": VULTURE_GEOM,
        "grades": CLOTH_GRADES,
        "fams": ("_vulture",),
        "camp_stem": "feathered_caparison_vulture",
        "host_mount": ("flight_p4_1", "pale_mounts_raptor_vulture.brush", "carrion_vulture"),
        "export_icon": False,
        "shard": "flight_p4_1",
        "brush": "pale_marmor_raptor_vulture.brush",
    },
    {
        "barding_id": "wyvern_hide_saddle",
        "arm_stem": "flight_p4_1/masters/master_barding_wyvern_hide_raptor",
        "bare_stem": "flight_p4_1/masters/master_tamed_eagle",
        "bare_chroma": "green",
        "sc": 1.10, "rider": "human_knight", "seat": (-5, 18),
        "geom": VULTURE_GEOM,
        "grades": LEATHER_GRADES,
        "fams": ("_vulture",),
        "camp_stem": "wyvern_hide_saddle_vulture",
        "host_mount": ("flight_p4_1", "pale_mounts_raptor_vulture.brush", "carrion_vulture"),
        "export_icon": False,
        "shard": "flight_p4_1",
        "brush": "pale_marmor_raptor_vulture.brush",
    },

    # ---- 4. pale_marmor_pegasus_gryphon.brush (flight_p4_2: 320 Gryphon + 24 Pegasus = 344 brushes) ----
    {
        "barding_id": "feathered_caparison_gryphon",
        "arm_stem": "flight_p4_2/masters/master_barding_feathered_caparison_gryphon",
        "bare_stem": "flight_p4_2/masters/master_tamed_gryphon",
        "bare_chroma": "green",
        "sc": 1.20, "rider": "human_knight", "seat": (-7, 23),
        "geom": GRYPHON_GEOM,
        "grades": CLOTH_GRADES,
        "fams": ("",),
        "camp_stem": "feathered_caparison_gryphon",
        "host_mount": ("flight_p4_2", "pale_mounts_pegasus_gryphon.brush", "tamed_gryphon"),
        "export_icon": False,
        "shard": "flight_p4_2",
        "brush": "pale_marmor_pegasus_gryphon.brush",
    },
    {
        "barding_id": "gryphon_mail_barding",
        "arm_stem": "flight_p4_2/masters/master_barding_gryphon_mail",
        "bare_stem": "flight_p4_2/masters/master_tamed_gryphon",
        "bare_chroma": "green",
        "sc": 1.20, "rider": "human_knight", "seat": (-7, 23),
        "geom": GRYPHON_GEOM,
        "grades": MAIL_GRADES,
        "fams": ("", "_gryphon"),
        "camp_stem": "gryphon_mail_barding_gryphon",
        "host_mount": ("flight_p4_2", "pale_mounts_pegasus_gryphon.brush", "tamed_gryphon"),
        "export_icon": True,
        "shard": "flight_p4_2",
        "brush": "pale_marmor_pegasus_gryphon.brush",
    },
    {
        "barding_id": "gryphon_plate_barding",
        "arm_stem": "flight_p4_2/masters/master_barding_gryphon_plate",
        "bare_stem": "flight_p4_2/masters/master_royal_gryphon",
        "bare_chroma": "green",
        "sc": 1.20, "rider": "human_knight", "seat": (-7, 23),
        "geom": GRYPHON_GEOM,
        "grades": PLATE_GRADES,
        "fams": ("", "_gryphon"),
        "camp_stem": "gryphon_plate_barding_gryphon",
        "host_mount": ("flight_p4_2", "pale_mounts_pegasus_gryphon.brush", "royal_gryphon"),
        "export_icon": True,
        "shard": "flight_p4_2",
        "brush": "pale_marmor_pegasus_gryphon.brush",
    },
    {
        "barding_id": "blessed_gryphon_barding",
        "arm_stem": "flight_p4_2/masters/master_barding_blessed_gryphon",
        "bare_stem": "flight_p4_2/masters/master_sanctum_gryphon",
        "bare_chroma": "green",
        "sc": 1.20, "rider": "human_knight", "seat": (-7, 23),
        "geom": GRYPHON_GEOM,
        "grades": BLESSED_GRADES,
        "fams": ("", "_gryphon"),
        "camp_stem": "blessed_gryphon_barding_gryphon",
        "host_mount": ("flight_p4_2", "pale_mounts_pegasus_gryphon.brush", "sanctum_gryphon"),
        "export_icon": True,
        "shard": "flight_p4_2",
        "brush": "pale_marmor_pegasus_gryphon.brush",
    },
    {
        "barding_id": "bone_wyvern_barding",
        "arm_stem": "flight_p4_2/masters/master_barding_bone_gryphon",
        "bare_stem": "flight_p4_2/masters/master_undead_gryphon",
        "bare_chroma": "green",
        "sc": 1.20, "rider": "ascended_lich", "seat": (-7, 26),
        "geom": GRYPHON_GEOM,
        "grades": BONE_GRADES,
        "fams": ("_gryphon",),
        "camp_stem": "bone_wyvern_barding_gryphon",
        "host_mount": ("flight_p4_2", "pale_mounts_pegasus_gryphon.brush", "undead_gryphon"),
        "export_icon": False,
        "shard": "flight_p4_2",
        "brush": "pale_marmor_pegasus_gryphon.brush",
    },
    {
        "barding_id": "nether_gryphon_barding",
        "arm_stem": "flight_p4_2/masters/master_barding_nether_gryphon",
        "bare_stem": "flight_p4_2/masters/master_dread_gryphon",
        "bare_chroma": "green",
        "sc": 1.21, "inset_x": 4.88, "h_rim": 12.0,
        "rider": "ascended_lich", "seat": (-7, 26),
        "folded_geom": DREAD_GRYPHON_FOLDED_GEOM,
        "spread_geom": DREAD_GRYPHON_SPREAD_GEOM,
        "grades": NETHER_GRADES,
        "fams": ("", "_gryphon"),
        "camp_stem": "nether_gryphon_barding_gryphon",
        "host_mount": ("flight_p4_2", "pale_mounts_pegasus_gryphon.brush", "dread_gryphon"),
        "export_icon": True,
        "shard": "flight_p4_2",
        "brush": "pale_marmor_pegasus_gryphon.brush",
    },
]


# ---------------------------------------------------------------------------
# Helpers: Staged Host-Mount Camp Scale & Pegasus Wing-Cuff Fusion
# ---------------------------------------------------------------------------

_HOST_BRUSH_CACHE: Dict[Tuple[str, str], Dict[str, dict]] = {}


def get_staged_host_camp_scales(shard: str, brush_name: str, mount_id: str) -> Dict[Tuple[str, str], float]:
    """
    Read the staged host mount's `.brush` entry `xy` boxes so camp preview barding layers
    use the exact same `172x148` camp fit scale as `flight_<family>_v0..v3.png`!
    """
    key = (shard, brush_name)
    if key not in _HOST_BRUSH_CACHE:
        bp = ART / shard / "staged_nb/brushes" / brush_name
        _, _, tbl = C.parse_brush_verify(bp.read_bytes(), check_uv_overlap=False)
        _HOST_BRUSH_CACHE[key] = tbl
    tbl = _HOST_BRUSH_CACHE[key]
    bf = {"xy": tbl[f"pale_mount_back_{mount_id}"]["xy"]}
    sf = {"xy": tbl[f"pale_mount_saddle_{mount_id}"]["xy"]}
    ff = {"xy": tbl[f"pale_mount_front_{mount_id}"]["xy"]}
    bs = {"xy": tbl[f"pale_mount_back_{mount_id}_air"]["xy"]}
    fs = {"xy": tbl[f"pale_mount_front_{mount_id}_air"]["xy"]}
    return {
        ("", "back"): NB.compute_camp_cell_scale([bf, sf]),
        ("", "front"): NB.compute_camp_cell_scale([ff]),
        ("_air", "back"): NB.compute_camp_cell_scale([bs]),
        ("_air", "front"): NB.compute_camp_cell_scale([fs]),
    }


def build_bespoke_bretonnia_pegasus_bardings() -> Tuple[Dict[str, dict], Dict[str, Tuple[str, str, str]]]:
    """
    Extract all 3 bespoke pixel-locked 3D Bretonnian Pegasus bardings (`linen_caparison_pegasus`,
    `mail_barding_pegasus`, `bone_barding_pegasus` = 24 brushes) via `repack_nb_bretonnia_pegasus`
    (ZERO `PIL.ImageDraw`, ZERO legacy wing-cuff collage!).
    """
    BP.ensure_skeletal_pegasus_femur_trimmed()
    sprites: Dict[str, dict] = {}
    camp_meta: Dict[str, Tuple[str, str, str]] = {}
    for bjob in BP.BRETONNIA_PEGASUS_BARDINGS:
        bitem = BP._process_one_pegasus_barding_worker(bjob)
        bid = bitem["bid"]
        host_mid = bitem["host_mid"]
        sprites.update(bitem["bres"]["sprites"])
        camp_meta[bid] = ("flight_p4_2", "pale_mounts_pegasus_gryphon.brush", host_mid)
    assert len(sprites) == 24, f"Expected 24 bespoke Bretonnian Pegasus barding brushes, got {len(sprites)}"
    return sprites, camp_meta


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--shard", type=str, default="", help="Optional single shard filter (flight_p3, flight_p4_1, flight_p4_2, flight_p4_34).")
    args = ap.parse_args()
    only_shard = args.shard.strip()

    manifest = json.loads((HERE / "full_repaint_manifest.json").read_text(encoding="utf-8"))["inventory"]
    expected_armor_icons = sorted(p for p in manifest["mount_70x70_icons"] if "/armor/" in p)
    expected_camp_pngs = sorted(manifest["barding_camp_layer_pngs"])

    per_brush_sprites: Dict[Tuple[str, str], Dict[str, dict]] = {}
    written_armor_icons: Dict[str, str] = {}
    written_camp_pngs: Dict[str, str] = {}
    report = {"bardings": {}, "brushes": {}, "armor_icons_count": 0, "camp_layer_pngs_count": 0}

    # ---- 1. Process All 21 Pixel-Locked 3D Creature Bardings ----
    for job in BARDING_JOBS:
        if only_shard and job["shard"] != only_shard:
            continue
        bid = job["barding_id"]
        shard = job["shard"]
        brush = job["brush"]
        out_root = ART / shard / "staged_nb"

        cfg = {
            "socket_scale": job["sc"],
            "socket_oy": 4.0,
            "inset_x": job.get("inset_x", 4.85),
            "h_rim": job.get("h_rim", 11.9),
            "rider_kind": job["rider"],
            "rider_seat": job["seat"],
            "bare_chroma": job["bare_chroma"],
            "armored_chroma": "green",
        }
        if "folded_geom" in job and "spread_geom" in job:
            cfg["folded_geom"] = job["folded_geom"]
            cfg["spread_geom"] = job["spread_geom"]
            cfg["folded_canvas_wh"] = job["folded_geom"]["folded_canvas_wh"]
            cfg["spread_canvas_wh"] = job["spread_geom"]["spread_canvas_wh"]
        else:
            cfg.update(job["geom"])

        res = NB.process_barding_set(
            bid,
            {"folded": ART / f"{job['bare_stem']}_folded.png", "spread": ART / f"{job['bare_stem']}_spread.png"},
            {"folded": ART / f"{job['arm_stem']}_folded.png", "spread": ART / f"{job['arm_stem']}_spread.png"},
            cfg,
            job["grades"],
            family_suffixes=job["fams"],
        )
        exp_cnt = 32 * len(job["fams"])
        assert len(res["sprites"]) == exp_cnt, f"{bid} ({job['camp_stem']}): {len(res['sprites'])} != {exp_cnt}"
        per_brush_sprites.setdefault((shard, brush), {}).update(res["sprites"])
        report["bardings"][job["camp_stem"]] = res["stats"]
        print(f"[BARDING] {job['camp_stem']}: {len(res['sprites'])} brushes | {res['stats']}", flush=True)

        # Export 8 variant-graded 70x70 icons (`plain` + `_70x70` across `v0..v3`) for canonical barding items
        if job["export_icon"]:
            ic_dir = out_root / "gfx/ui/items/mounts/armor"
            ic_dir.mkdir(parents=True, exist_ok=True)
            for vi, ic_im in enumerate(res["icons_70"]):
                vtag = "" if vi == 0 else f"_v{vi}"
                for fn in (f"pale_marmor_{bid}{vtag}.png", f"pale_marmor_{bid}{vtag}_70x70.png"):
                    rel = f"gfx/ui/items/mounts/armor/{fn}"
                    ic_im.save(ic_dir / fn, optimize=True)
                    written_armor_icons[rel] = shard

        # Export 40 `172x148` (`0` border clip) camp preview layer PNGs for `camp_stem`
        camp_stem = job["camp_stem"]
        h_shard, h_brush, h_mid = job["host_mount"]
        host_scales = get_staged_host_camp_scales(h_shard, h_brush, h_mid)
        pdir = out_root / "gfx/ui/mounts/preview"
        pdir.mkdir(parents=True, exist_ok=True)

        # Which family suffix in `res["sprites"]` corresponds to `camp_stem`?
        fam_for_camp = job["fams"][-1]
        assert f"{bid}{fam_for_camp}" == camp_stem, f"Camp stem mismatch: {bid}{fam_for_camp} != {camp_stem}"
        for vi in range(4):
            v_brush_tag = "" if vi == 0 else f"_v{vi}"
            v_file_tags = ("", "_v0") if vi == 0 else (f"_v{vi}",)
            for side in ("back", "front"):
                for dtag in ("", "_damaged"):
                    for air in ("", "_air"):
                        sp_key = f"pale_marmor_{side}_{camp_stem}{v_brush_tag}{dtag}{air}"
                        spx = res["sprites"][sp_key]
                        cell_im = NB.render_camp_layer_with_scale(spx, host_scales[(air, side)])
                        for vft in v_file_tags:
                            fn = f"{camp_stem}_{side}{dtag}{air}{vft}.png"
                            rel = f"gfx/ui/mounts/preview/{fn}"
                            cell_im.save(pdir / fn, optimize=True)
                            written_camp_pngs[rel] = shard

    # ---- 2. Process 3 Bespoke Bretonnian Pegasus 3D Bardings (24 brushes + 24 camp layer PNGs) ----
    if not only_shard or only_shard == "flight_p4_2":
        peg_sprites, peg_camp_meta = build_bespoke_bretonnia_pegasus_bardings()
        per_brush_sprites.setdefault(("flight_p4_2", "pale_marmor_pegasus_gryphon.brush"), {}).update(peg_sprites)
        pdir_p42 = ART / "flight_p4_2/staged_nb/gfx/ui/mounts/preview"
        pdir_p42.mkdir(parents=True, exist_ok=True)
        for peg_id, (h_shard, h_brush, h_mid) in peg_camp_meta.items():
            host_scales = get_staged_host_camp_scales(h_shard, h_brush, h_mid)
            for side in ("back", "front"):
                for dtag in ("", "_damaged"):
                    for air in ("", "_air"):
                        spx = peg_sprites[f"pale_marmor_{side}_{peg_id}{dtag}{air}"]
                        cell_im = NB.render_camp_layer_with_scale(spx, host_scales[(air, side)])
                        fn = f"{peg_id}_{side}{dtag}{air}.png"
                        rel = f"gfx/ui/mounts/preview/{fn}"
                        cell_im.save(pdir_p42 / fn, optimize=True)
                        written_camp_pngs[rel] = "flight_p4_2"
        print("[PEGASUS 3D BARDINGS] 24 brushes + 24 camp preview PNGs built!", flush=True)

    # ---- 3. Pack `pale_marmor_*.brush` Atlases with ZERO Legacy Carry-Overs ----
    total_brushes = 0
    for (shard, brush), sprites in sorted(per_brush_sprites.items()):
        exp_ids = set(manifest["brushes"][brush]["sprite_ids"])
        missing = sorted(exp_ids - set(sprites))
        extra = sorted(set(sprites) - exp_ids)
        assert not missing and not extra, f"{brush} schema mismatch! missing={missing[:8]} extra={extra[:8]}"
        out_root = ART / shard / "staged_nb"
        stem = brush[: -len(".brush")]
        info = NB.write_packed_brush_and_png(sprites, out_root, brush, f"gfx/{stem}.png")
        info["legacy_carried"] = 0
        report["brushes"][brush] = info
        total_brushes += info["sprite_count"]
        print(f"[PACKED] {brush}: {info['sprite_count']} sprites (0 legacy!) -> {shard}/staged_nb ({info['atlas_wh']})", flush=True)

    if only_shard:
        report["shard"] = only_shard
        report["total_marmor_brushes"] = total_brushes
        report["armor_icons_count"] = len(written_armor_icons)
        report["camp_layer_pngs_count"] = len(written_camp_pngs)
        (HERE / f"wave3b_bardings_{only_shard}_audit.json").write_text(json.dumps(report, indent=2), encoding="utf-8")
        print(f"SHARD {only_shard} DONE: {total_brushes} brushes, {len(written_armor_icons)} icons, {len(written_camp_pngs)} camp PNGs!", flush=True)
        return

    assert total_brushes == 1080, f"Expected 1080 total marmor brushes, got {total_brushes}"
    assert sorted(written_armor_icons.keys()) == expected_armor_icons, (
        f"Armor 70x70 parity mismatch: got {len(written_armor_icons)} vs {len(expected_armor_icons)}, "
        f"diff={sorted(set(expected_armor_icons) ^ set(written_armor_icons.keys()))[:10]}"
    )
    assert sorted(written_camp_pngs.keys()) == expected_camp_pngs, (
        f"Camp barding PNG parity mismatch: got {len(written_camp_pngs)} vs {len(expected_camp_pngs)}, "
        f"diff={sorted(set(expected_camp_pngs) ^ set(written_camp_pngs.keys()))[:10]}"
    )

    report["total_marmor_brushes"] = total_brushes
    report["armor_icons_count"] = len(written_armor_icons)
    report["camp_layer_pngs_count"] = len(written_camp_pngs)
    (HERE / "wave3b_bardings_audit.json").write_text(json.dumps(report, indent=2), encoding="utf-8")
    print(f"ALL WAVE-3B BARDINGS DONE: {total_brushes} brushes, {len(written_armor_icons)} 70x70 icons, {len(written_camp_pngs)} camp PNGs!", flush=True)


if __name__ == "__main__":
    main()
