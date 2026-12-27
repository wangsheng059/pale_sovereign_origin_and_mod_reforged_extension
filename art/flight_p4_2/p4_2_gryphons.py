"""
Phase P4-2 Gryphon Formal Art Generator:
  1. Solo Flyer (x4 v0..v3): wild_gryphon -> pale_gryphon_beasts.brush
     + 4 turn-bar orientation icons + 4 tamed pet 70x70 icons
     (Grounded head top <= +24 px so +18 lift + 3 bob <= +45 < +46 px HP bar!)
  2. 5 Gryphon Flying Mounts (x4 v0..v3 = 20 appearances):
     dread_gryphon, royal_gryphon, sanctum_gryphon, tamed_gryphon, undead_gryphon
     + 20 left-facing 70x70 mount icons + 4 camp preview sheets flight_gryphon_v0..v3.png (1548x888)
  3. 4 New Gryphon Wing Bardings (x4 v0..v3 + 16 70x70 icons) + 2 Cross-Family Gryphon Fits (x4 v0..v3):
     gryphon_mail_barding, gryphon_plate_barding, blessed_gryphon_barding (banner_91.png palette),
     nether_gryphon_barding (shattered cross, charred nether-iron & faint blue fissure),
     feathered_caparison (_gryphon fit), bone_wyvern_barding (_gryphon fit)
"""

from __future__ import annotations

import math
from pathlib import Path
from typing import Dict, List, Optional, Sequence, Tuple

import numpy as np
from PIL import Image, ImageDraw

import p4_2_painter as P
from p4_2_pegasus import CAMP_CELL_H, CAMP_CELL_W, CAMP_COLS, MNT_H, MNT_OX, MNT_OY, MNT_W, crop_camp_cell

SS = 3

SOLO_W, SOLO_H = 184, 152
SOLO_OX, SOLO_OY = 88, 76

# Exact alphabetical order matching flight_ui.nut:2249 `arr.sort()`
GRYPHON_SORTED_IDS = [
    "dread_gryphon",
    "royal_gryphon",
    "sanctum_gryphon",
    "tamed_gryphon",
    "undead_gryphon",
]


def _w2p(wx: float, wy: float, ox: int, oy: int) -> Tuple[float, float]:
    return ((ox + wx) * SS, (oy - wy) * SS)


def _poly(pts: Sequence[Tuple[float, float]], ox: int, oy: int) -> List[Tuple[float, float]]:
    return [_w2p(x, y, ox, oy) for x, y in pts]


# ---------------------------------------------------------------------------
# 1. Variant Palettes (Strictly Locked to §8.1.4 C, D, E; Tamed = Wild v0..v3!)
# ---------------------------------------------------------------------------

WILD_AND_TAMED_VARIANTS = [
    {   # v0: 金褐羽棕鬃 (Golden-brown plumage, rich dark-brown lion mane, tawny lion rear)
        "tag": "",    "head": (156, 112, 62), "mane": (96, 62, 36),   "lion": (148, 108, 62),
        "covert": (146, 104, 56), "prim": (98, 68, 38),   "tip": (58, 40, 26),
        "beak": (196, 156, 68),   "eye": (224, 174, 44),  "pattern": "gold_brown",
    },
    {   # v1: 深棕身黑羽 (Deep dark-umber lion body, raven-black wings & head plumage)
        "tag": "_v1", "head": (58, 54, 52),   "mane": (68, 48, 36),   "lion": (88, 62, 44),
        "covert": (54, 50, 50),   "prim": (38, 36, 38),   "tip": (28, 26, 28),
        "beak": (182, 146, 66),   "eye": (228, 148, 38),  "pattern": "dark_black",
    },
    {   # v2: 雪灰羽白鬃 (Snow-grey mottled plumage, thick frost-white mane, cool ash lion rear)
        "tag": "_v2", "head": (186, 190, 196),"mane": (214, 214, 212),"lion": (146, 150, 154),
        "covert": (176, 182, 188),"prim": (132, 138, 146),"tip": (88, 94, 102),
        "beak": (176, 158, 102),  "eye": (212, 188, 72),  "pattern": "snow_mottle",
    },
    {   # v3: 赤褐斑纹翼 (Russet-chestnut barred/mottled wings, reddish-ochre mane)
        "tag": "_v3", "head": (148, 76, 46),  "mane": (118, 56, 34),  "lion": (154, 96, 56),
        "covert": (144, 74, 44),  "prim": (112, 56, 36),  "tip": (64, 34, 24),
        "beak": (198, 158, 66),   "eye": (226, 178, 48),  "pattern": "russet_barred",
    },
]

ROYAL_GRYPHON_VARIANTS = [
    {   # v0: 金冠棕鬃 (Golden crest head, braided brown mane, tawny imperial lion body)
        "tag": "",    "head": (192, 152, 78), "mane": (104, 68, 38),  "lion": (162, 120, 68),
        "covert": (168, 124, 66), "prim": (114, 78, 42),  "tip": (68, 46, 28),
        "beak": (208, 168, 74),   "eye": (230, 182, 48),  "pattern": "gold_brown",
    },
    {   # v1: 白首金身 (Bald-eagle pure ivory-white head, golden lion body, bronze-brown wings)
        "tag": "_v1", "head": (218, 214, 204),"mane": (178, 142, 78), "lion": (174, 134, 72),
        "covert": (152, 112, 60), "prim": (106, 74, 42),  "tip": (64, 44, 28),
        "beak": (212, 172, 72),   "eye": (224, 170, 44),  "pattern": "gold_brown",
    },
    {   # v2: 黑羽金喙 (Imperial charcoal-black plumage, gilded beak, dark bronze mane)
        "tag": "_v2", "head": (52, 50, 52),   "mane": (86, 66, 44),   "lion": (74, 64, 56),
        "covert": (50, 48, 52),   "prim": (36, 35, 38),   "tip": (136, 108, 58),
        "beak": (216, 176, 74),   "eye": (232, 164, 42),  "pattern": "dark_black",
    },
    {   # v3: 银灰重鬃 (Silver-slate head & wings, heavy silver-ash braided mane)
        "tag": "_v3", "head": (168, 174, 182),"mane": (196, 198, 202),"lion": (136, 140, 146),
        "covert": (158, 164, 174),"prim": (116, 122, 132),"tip": (76, 82, 92),
        "beak": (192, 164, 88),   "eye": (216, 188, 68),  "pattern": "snow_mottle",
    },
]

SANCTUM_GRYPHON_VARIANTS = [
    {   # v0: 雪白身金鬃 (Solemn snow-white eagle head & body, pale-gold lion mane)
        "tag": "",    "head": (222, 220, 214),"mane": (208, 182, 118),"lion": (216, 212, 202),
        "covert": (224, 220, 212),"prim": (198, 194, 186),"tip": (168, 162, 152),
        "beak": (204, 166, 78),   "eye": (224, 182, 64),  "pattern": "sanctum_pure",
    },
    {   # v1: 银灰身白鬃 (Silver-grey head & body, pure white lion mane)
        "tag": "_v1", "head": (188, 194, 202),"mane": (222, 220, 216),"lion": (176, 182, 190),
        "covert": (194, 200, 208),"prim": (160, 168, 178),"tip": (128, 136, 148),
        "beak": (196, 162, 82),   "eye": (214, 188, 76),  "pattern": "snow_mottle",
    },
    {   # v2: 象牙身淡金鬃 (Warm ivory body, soft pale-gold mane)
        "tag": "_v2", "head": (218, 208, 186),"mane": (198, 168, 102),"lion": (210, 198, 174),
        "covert": (218, 208, 186),"prim": (192, 180, 156),"tip": (162, 146, 118),
        "beak": (198, 158, 72),   "eye": (222, 176, 58),  "pattern": "sanctum_pure",
    },
    {   # v3: 霜白身灰翼 (Frost-white head & lion chest, slate-grey wings)
        "tag": "_v3", "head": (216, 220, 224),"mane": (196, 186, 156),"lion": (204, 208, 212),
        "covert": (156, 164, 174),"prim": (120, 128, 138),"tip": (86, 94, 104),
        "beak": (188, 160, 88),   "eye": (206, 188, 82),  "pattern": "snow_mottle",
    },
]

UNDEAD_GRYPHON_VARIANTS = [
    {   # v0: 灰鬃露骨 (Clumped ash-grey mane, half-exposed skull & ribs)
        "tag": "",    "head": (118, 114, 106),"mane": (96, 92, 86),   "lion": (106, 102, 94),
        "covert": (102, 98, 92),  "prim": (78, 76, 72),   "bone": (178, 168, 142),
        "glow": (96, 198, 210),   "pattern": "undead_rot",
    },
    {   # v1: 黑羽烂皮 (Ragged black feathers, dark rotting hide)
        "tag": "_v1", "head": (72, 62, 56),   "mane": (58, 50, 46),   "lion": (82, 68, 58),
        "covert": (52, 48, 48),   "prim": (38, 36, 38),   "bone": (164, 150, 124),
        "glow": (92, 192, 206),   "pattern": "undead_rot",
    },
    {   # v2: 泥褐干皮 (Bog-brown desiccated hide &peat-stained bone)
        "tag": "_v2", "head": (106, 88, 66),  "mane": (84, 68, 50),   "lion": (98, 82, 62),
        "covert": (92, 78, 60),   "prim": (70, 58, 46),   "bone": (152, 142, 112),
        "glow": (104, 208, 186),  "pattern": "undead_rot",
    },
    {   # v3: 霜灰残羽 (Frost-ash sparse feathers & pale chilled bone)
        "tag": "_v3", "head": (134, 142, 148),"mane": (118, 126, 132),"lion": (124, 132, 138),
        "covert": (128, 136, 144),"prim": (98, 106, 114), "bone": (184, 192, 198),
        "glow": (122, 216, 234),  "pattern": "snow_mottle",
    },
]

DREAD_GRYPHON_VARIANTS = [
    {   # v0: 白颅冷青火 (Stark bleached white eagle skull, nether-iron rivets/chains, cold-cyan eye spark)
        "tag": "",    "bone": (198, 190, 168),"mane": (74, 72, 74),   "prim": (64, 64, 68),
        "iron": (56, 60, 68),     "glow": (92, 204, 224), "pattern": "dread_bone",
    },
    {   # v1: 焦骨暗红烬 (Charred dark bone skull, blackened iron chains, restrained dim-ember eye spark)
        "tag": "_v1", "bone": (114, 96, 82),  "mane": (52, 46, 44),   "prim": (46, 42, 42),
        "iron": (46, 46, 50),     "glow": (214, 96, 54),  "pattern": "dread_bone",
    },
    {   # v2: 铁灰骨冰白火 (Iron-grey bone skull, steel chains, ice-white eye spark)
        "tag": "_v2", "bone": (162, 168, 176),"mane": (86, 90, 96),   "prim": (76, 82, 90),
        "iron": (72, 78, 86),     "glow": (206, 236, 248),"pattern": "dread_bone",
    },
    {   # v3: 古黄骨幽紫火 (Ancient yellow tomb bone, dark bronze-iron chains, faint violet eye spark)
        "tag": "_v3", "bone": (176, 156, 114),"mane": (68, 60, 54),   "prim": (58, 52, 56),
        "iron": (68, 62, 58),     "glow": (168, 118, 224),"pattern": "dread_bone",
    },
]

GRYPHON_BARDING_SPECS = [
    {   # 1) gryphon_mail_barding (狮鹫链鳞中铠, x4 + 4 icons)
        "id": "gryphon_mail_barding", "emit_icons": True, "kind": "mail",
        "variants": [
            {"tag": "",    "main": (144, 148, 154), "trim": (106, 78, 52),  "accent": (168, 172, 178), "style": "silver_mail"},
            {"tag": "_v1", "main": (78, 92, 112),   "trim": (64, 54, 46),   "accent": (116, 130, 148), "style": "blued_mail"},
            {"tag": "_v2", "main": (132, 134, 136), "trim": (188, 150, 72), "accent": (198, 160, 78),  "style": "brass_trim"},
            {"tag": "_v3", "main": (108, 106, 104), "trim": (132, 34, 30),  "accent": (148, 42, 36),   "style": "red_padded"},
        ],
    },
    {   # 2) gryphon_plate_barding (纹章板甲狮鹫铠, x4 + 4 icons)
        "id": "gryphon_plate_barding", "emit_icons": True, "kind": "plate",
        "variants": [
            {"tag": "",    "main": (172, 176, 182), "trim": (134, 138, 144),"accent": (196, 200, 206), "style": "bright_steel"},
            {"tag": "_v1", "main": (74, 88, 108),   "trim": (184, 146, 68), "accent": (196, 158, 76),  "style": "blued_brass"},
            {"tag": "_v2", "main": (52, 52, 56),    "trim": (192, 152, 68), "accent": (204, 164, 76),  "style": "black_gold"},
            {"tag": "_v3", "main": (136, 138, 140), "trim": (136, 44, 38),  "accent": (196, 186, 162), "style": "checkered_cloth"},
        ],
    },
    {   # 3) blessed_gryphon_barding (祝圣狮鹫铠, banner_91.png palette, x4 + 4 icons)
        "id": "blessed_gryphon_barding", "emit_icons": True, "kind": "blessed",
        "variants": [
            {"tag": "",    "main": P.SANCTUM_IVORY,  "trim": P.SANCTUM_MAROON,   "accent": P.SANCTUM_OLD_GOLD, "plate": P.SANCTUM_SILVER, "style": "ivory_red_cross"},
            {"tag": "_v1", "main": P.SANCTUM_IVORY,  "trim": P.SANCTUM_MAROON,   "accent": P.SANCTUM_OLD_GOLD, "plate": P.SANCTUM_SILVER, "style": "red_white_stripes"},
            {"tag": "_v2", "main": P.SANCTUM_MAROON, "trim": P.SANCTUM_OLD_GOLD, "accent": P.SANCTUM_OLD_GOLD, "plate": P.SANCTUM_SILVER, "style": "red_cloth_gold_cross"},
            {"tag": "_v3", "main": P.SANCTUM_SILVER, "trim": P.SANCTUM_OLD_GOLD, "accent": P.SANCTUM_OLD_GOLD, "plate": (196, 200, 206),  "style": "pure_silver_plate"},
        ],
    },
    {   # 4) nether_gryphon_barding (冥铁狮鹫铠, shattered cross + charred nether-iron + blue fissure, x4 + 4 icons)
        "id": "nether_gryphon_barding", "emit_icons": True, "kind": "nether",
        "variants": [
            {"tag": "",    "main": (52, 50, 52),    "trim": (118, 96, 54),  "accent": (84, 178, 204),  "style": "charred_shattered_cross"},
            {"tag": "_v1", "main": (46, 52, 60),    "trim": (86, 94, 104),  "accent": (98, 212, 236),  "style": "nether_blue_fissure"},
            {"tag": "_v2", "main": (74, 48, 44),    "trim": (112, 62, 48),  "accent": (146, 52, 44),   "style": "rusted_blood_broken"},
            {"tag": "_v3", "main": (64, 66, 68),    "trim": (184, 174, 148),"accent": (194, 184, 158), "style": "slate_bone_inlay"},
        ],
    },
    {   # 5) feathered_caparison (_gryphon fit x4; 70x70 icons owned by P4-1, we stage _gryphon brushes & camp PNGs!)
        "id": "feathered_caparison", "emit_icons": False, "kind": "cloth",
        "variants": [
            {"tag": "",    "main": (188, 172, 140), "trim": (148, 56, 42),  "accent": (146, 104, 58),  "style": "linen_russet"},
            {"tag": "_v1", "main": (58, 86, 128),   "trim": (208, 202, 186),"accent": (186, 182, 172), "style": "blue_white_brocade"},
            {"tag": "_v2", "main": (186, 156, 98),  "trim": (168, 118, 62), "accent": (196, 148, 74),  "style": "sand_copper"},
            {"tag": "_v3", "main": (54, 82, 58),    "trim": (118, 92, 56),  "accent": (152, 116, 68),  "style": "green_plume"},
        ],
    },
    {   # 6) bone_wyvern_barding (_gryphon fit x4; matching p3_wyverns.py palettes 100%!)
        "id": "bone_wyvern_barding", "emit_icons": False, "kind": "bone",
        "variants": [
            {"tag": "",    "main": (184, 174, 146), "trim": (88, 78, 66),   "accent": (112, 108, 104), "style": "pale_bone_scale"},
            {"tag": "_v1", "main": (74, 66, 60),    "trim": (118, 96, 76),  "accent": (124, 116, 110), "style": "charred_bone_scale"},
            {"tag": "_v2", "main": (142, 148, 114), "trim": (74, 96, 56),   "accent": (104, 108, 96),  "style": "moss_bone_scale"},
            {"tag": "_v3", "main": (168, 160, 138), "trim": (96, 98, 102),  "accent": (146, 150, 156), "style": "wire_long_bone"},
        ],
    },
]


def _make_gryphon_pattern_fn(mode: str):
    def fn(rgb: np.ndarray, ux: np.ndarray, uy: np.ndarray, mask: np.ndarray, seed: int) -> np.ndarray:
        out = rgb.copy()
        h, w, _ = out.shape
        n = P.fbm_noise(h, w, 11, seed + 409)
        if mode == "russet_barred":
            bars = np.sin(ux * 24.0 + uy * 9.0 + n * 1.6)
            sel = mask & (bars > 0.30)
            out[sel] *= np.array([0.68, 0.62, 0.58], dtype=np.float32)
        elif mode == "snow_mottle":
            spots = P.smooth_noise(h, w, 6, seed + 521)
            sel = mask & (spots > 0.32)
            out[sel] *= 0.80
        elif mode == "undead_rot":
            rot = mask & (n > 0.22)
            out[rot] *= 0.68
        elif mode == "dread_bone":
            cracks = np.abs(P.smooth_noise(h, w, 6, seed + 613)) < 0.065
            out[mask & cracks] *= 0.52
        return out
    return fn


# ---------------------------------------------------------------------------
# 2. Gryphon 3/4 Dual-Eye Eagle Head, Leonine Chest/Mane & Wing Geometry
# ---------------------------------------------------------------------------

def _gryphon_wing_coords(airborne: bool, side: str, solo_low: bool = False, scale: float = 1.0) -> dict:
    """
    Right-facing 3/4 Gryphon wing coordinates:
      - If solo_low=True (`wild_gryphon`), wing peaks stay <= +22 px so grounded +22 + 18 lift + 3 bob <= +43 < +46 HP bar!
      - If mount (`solo_low=False`), near wing sweeps behind rider hip (`X <= -26` before rising) -> 0.0% rider face overlap!
    """
    s = scale
    if solo_low:
        if not airborne:
            if side == "back":
                return {
                    "root": (14.0, -4.0), "wrist": (-10.0, 12.0), "tip": (-54.0, -6.0),
                    "primaries": [(-58, -4), (-56, -11), (-52, -18), (-46, -24), (-38, -29)],
                    "secondaries": [(-30, -32), (-20, -33), (-10, -31)],
                }
            else:
                return {
                    "root": (6.0, -10.0), "wrist": (-16.0, 8.0), "tip": (-60.0, -10.0),
                    "primaries": [(-64, -8), (-62, -16), (-58, -24), (-51, -31), (-43, -36), (-34, -40)],
                    "secondaries": [(-25, -42), (-15, -42), (-5, -39)],
                }
        else:
            # Spread wings wide horizontally (Y capped <= +22 px!) so airborne Y+18 + 3 bob = +43 px < +46 px HP bar!
            if side == "back":
                return {
                    "root": (18.0, -2.0), "wrist": (46.0, 14.0), "tip": (80.0, 19.5),
                    "primaries": [(83, 19.5), (82, 13), (79, 6), (74, 0), (67, -6), (59, -11)],
                    "secondaries": [(50, -15), (41, -18), (31, -19)],
                }
            else:
                return {
                    "root": (4.0, -8.0), "wrist": (-34.0, 13.5), "tip": (-74.0, 19.5),
                    "primaries": [(-77, 19.5), (-76, 12), (-73, 4), (-68, -3), (-61, -10), (-53, -16), (-44, -21)],
                    "secondaries": [(-35, -24), (-25, -26), (-15, -26), (-6, -24)],
                }

    # Mount wings (broad T3/T4 gryphon wingspan fitting 172x148 (80,74) camp cell cleanly!)
    if not airborne:
        if side == "back":
            return {
                "root": (18.0 * s, -8.0), "wrist": (-10.0 * s, 3.0), "tip": (-54.0 * s, -8.0),
                "primaries": [(-60 * s, -6), (-58 * s, -13), (-54 * s, -20), (-48 * s, -26), (-40 * s, -31)],
                "secondaries": [(-32 * s, -34), (-22 * s, -35), (-12 * s, -33)],
            }
        else:
            return {
                "root": (8.0 * s, -16.0), "wrist": (-18.0 * s, -6.0), "tip": (-60.0 * s, -13.0),
                "primaries": [(-65 * s, -10), (-63 * s, -18), (-59 * s, -26), (-52 * s, -33), (-44 * s, -39), (-35 * s, -43)],
                "secondaries": [(-26 * s, -45), (-16 * s, -45), (-6 * s, -42), (3 * s, -37)],
            }
    else:
        if side == "back":
            return {
                "root": (20.0 * s, -6.0), "wrist": (48.0 * s, 24.0), "tip": (81.0 * s, 49.0),
                "primaries": [(84 * s, 49), (83 * s, 40), (80 * s, 31), (75 * s, 22), (69 * s, 14), (61 * s, 7)],
                "secondaries": [(53 * s, 1), (44 * s, -4), (35 * s, -8), (27 * s, -11)],
            }
        else:
            return {
                "root": (6.0 * s, -16.0), "wrist": (-33.0 * s, 13.0), "tip": (-72.0 * s, 45.0),
                "primaries": [(-74 * s, 46), (-74 * s, 37), (-72 * s, 27), (-68 * s, 18), (-62 * s, 9), (-55 * s, 1), (-47 * s, -6)],
                "secondaries": [(-38 * s, -12), (-29 * s, -17), (-19 * s, -21), (-9 * s, -23)],
            }


def _paint_gryphon_torso_ss(
    w_1x: int,
    h_1x: int,
    ox: int,
    oy: int,
    pal: dict,
    mode: str,         # "living" | "rotten" | "dread"
    for_mount: bool,
    scale: float,
    seed: int,
) -> Tuple[np.ndarray, np.ndarray]:
    """
    Paint Gryphon leonine hindquarters + tufted lion tail (`back_torso`) and saddle/dorsal crest (`mid_saddle`) at SSx.
    """
    W, H = w_1x * SS, h_1x * SS
    s = scale
    pat = _make_gryphon_pattern_fn(pal["pattern"])

    # 1) Broad muscular lion hindquarters & rib-chest with smooth organic Catmull-Rom haunch curvature
    tmask = Image.new("L", (W, H), 0)
    td = ImageDraw.Draw(tmask)
    bot_pad = -73 if for_mount else -56
    top_curve = P.catmull_rom_chain([
        (-45 * s, -36),
        (-42 * s, -18),
        (-28 * s, -3),
        (-8 * s, 2 if not for_mount else -3),
        (16 * s, 1 if not for_mount else -3),
        (35 * s, -8),
        (45 * s, -24),
        (47 * s, -42),
    ], samples_per_seg=8)
    torso_poly = [(-47 * s, bot_pad)] + top_curve + [(47 * s, bot_pad)]
    td.polygon(_poly(torso_poly, ox, oy), fill=255)
    t_np = np.asarray(tmask, dtype=np.uint8)

    lion_rgb = pal["bone"] if mode == "dread" else pal["lion"]
    lion_mat = "bone" if mode == "dread" else "fur"
    torso_rgba = P.shade_gouache_layer(t_np, lion_rgb, material=lion_mat, seed=seed + 11, outline_px=2, pattern_fn=pat)

    # Organic leonine haunch muscle fold line on living gryphons
    if mode == "living":
        hcrease = Image.new("RGBA", (W, H), (0, 0, 0, 0))
        hcd = ImageDraw.Draw(hcrease)
        c_pts = _poly(P.catmull_rom_chain([(-24 * s, -12), (-18 * s, -26), (-22 * s, -42)], 6), ox, oy)
        hcd.line(c_pts, fill=(*P.INK_DARK, 130), width=max(2, SS - 1))
        hc_np = np.asarray(hcrease, dtype=np.uint8).copy()
        hc_np[:, :, 3] = np.minimum(hc_np[:, :, 3], t_np)
        torso_rgba = P.alpha_over(torso_rgba, hc_np)

    # Exposed ribcage hollows for undead_gryphon ("rotten") & dread_gryphon ("dread")
    if mode in ("rotten", "dread"):
        rmask = Image.new("L", (W, H), 0)
        rd = ImageDraw.Draw(rmask)
        for ri in range(5):
            ry = -12 - ri * 6.8
            rx0 = -16 * s + ri * 0.8
            rx1 = 22 * s - ri * 0.9
            P.draw_tapered_limb(rd, _poly([(rx0, ry + 1.0), ((rx0 + rx1) * 0.5, ry - 2.2), (rx1, ry + 1.2)], ox, oy), [1.8 * SS, 2.2 * SS, 1.6 * SS])
        rib_dark = P.shade_gouache_layer(np.asarray(rmask, dtype=np.uint8), (32, 26, 22), material="bone", seed=seed + 17, ink_outline=False)
        rib_dark[:, :, 3] = np.minimum(rib_dark[:, :, 3], t_np)
        torso_rgba = P.alpha_over(torso_rgba, rib_dark)

        if mode == "rotten":
            # Pale ribs framing the dark hollows
            bmask = Image.new("L", (W, H), 0)
            bd = ImageDraw.Draw(bmask)
            for ri in range(4):
                ry = -9 - ri * 6.8
                P.draw_tapered_limb(bd, _poly([(-12 * s, ry), (6 * s, ry - 1.8), (20 * s, ry)], ox, oy), [1.4 * SS, 1.7 * SS, 1.3 * SS])
            rib_bone = P.shade_gouache_layer(np.asarray(bmask, dtype=np.uint8), pal["bone"], material="bone", seed=seed + 19, outline_px=1)
            rib_bone[:, :, 3] = np.minimum(rib_bone[:, :, 3], t_np)
            torso_rgba = P.alpha_over(torso_rgba, rib_bone)

    # 2) Saddle cushion & leonine tufted tail sweeping behind left flank
    mid_canvas = np.zeros((H, W, 4), dtype=np.uint8)
    tail_mask = Image.new("L", (W, H), 0)
    tld = ImageDraw.Draw(tail_mask)
    tail_pts = [(-30 * s, -22), (-46 * s, -16), (-53 * s, -3), (-47 * s, 9)]
    P.draw_tapered_limb(tld, _poly(tail_pts, ox, oy), [3.8 * SS, 3.0 * SS, 2.4 * SS, 2.0 * SS])
    tail_rgba = P.shade_gouache_layer(np.asarray(tail_mask, dtype=np.uint8), lion_rgb, material=lion_mat, seed=seed + 23, outline_px=2)
    mid_canvas = P.alpha_over(mid_canvas, tail_rgba)

    # Lion tail tuft
    tuft_mask = Image.new("L", (W, H), 0)
    ImageDraw.Draw(tuft_mask).polygon(_poly([(-49 * s, 6), (-53 * s, 14), (-44 * s, 15), (-43 * s, 7)], ox, oy), fill=255)
    mid_canvas = P.alpha_over(
        mid_canvas,
        P.shade_gouache_layer(np.asarray(tuft_mask, dtype=np.uint8), pal["mane"], material="mane", seed=seed + 29, outline_px=2),
    )

    if for_mount:
        pad_mask = Image.new("L", (W, H), 0)
        ImageDraw.Draw(pad_mask).polygon(_poly([(-18, -3), (-2, 3), (14, -2), (12, -15), (-16, -15)], ox, oy), fill=255)
        pad_c = (78, 56, 38) if mode == "living" else (58, 54, 52)
        mid_canvas = P.alpha_over(
            mid_canvas,
            P.shade_gouache_layer(np.asarray(pad_mask, dtype=np.uint8), pad_c, material="leather", seed=seed + 31, outline_px=2),
        )

    return torso_rgba, mid_canvas


def _paint_gryphon_head_and_mane_ss(
    w_1x: int,
    h_1x: int,
    ox: int,
    oy: int,
    pal: dict,
    mode: str,           # "living" | "rotten" | "dread"
    gear_style: str,     # "wild" | "tamed" | "royal" | "sanctum" | "undead" | "dread"
    solo_low: bool,
    scale: float,
    seed: int,
) -> Tuple[np.ndarray, np.ndarray]:
    """
    Paint Gryphon lush lion-mane chest ruff + front-cheated 3/4 dual-eye aquiline eagle head (`front_head`)
    plus mount bridle/reins (`tack`) at SSx!
    Guarantees:
      - Both near & far eagle eyes / sockets sit clearly inside the 3/4 facial contour (`模组美术规范.md` §二)!
      - If solo_low=True (`wild_gryphon`), head crown & ear tufts stay strictly <= +22.5 px (< +24 px gate!).
      - If mount (`solo_low=False`), head & neck stay at X >= +29 above Y=+2 -> 0.0% rider face overlap!
    """
    W, H = w_1x * SS, h_1x * SS
    canvas = np.zeros((H, W, 4), dtype=np.uint8)
    tack_canvas = np.zeros((H, W, 4), dtype=np.uint8)
    s = scale
    pat = _make_gryphon_pattern_fn(pal["pattern"])

    # Anchor head center (hx, hy):
    # - Solo wild_gryphon: forward-prowling predator at (hx=+42, hy=+10.5) -> top of brow/ear-tufts = +22.0 px <= +24 px!
    # - Mount gryphon: proud carriage at (hx=+47*s, hy=+18.0) -> X=[+30..+73], completely right of rider face X=[-23..+27]!
    hx = 41.0 if solo_low else 47.5 * s
    hy = 10.0 if solo_low else 18.0

    # 1) Thick leonine chest mane & layered neck-plumage ruff transitioning eagle -> lion (§8.1.4 A & C)
    mane_mask = Image.new("L", (W, H), 0)
    md = ImageDraw.Draw(mane_mask)
    mane_bot = -48 if solo_low else -64
    mane_curve = P.catmull_rom_chain([
        (11 * s, mane_bot),
        (9 * s, -24),
        (15 * s, -4),
        (24 * s, 4 if solo_low else 8),
        (hx - 5, hy + 7),
        (hx + 5, hy - 6),
        (45 * s, -18),
        (47 * s, -36),
        (44 * s, mane_bot - 2),
        (26 * s, mane_bot - 4),
    ], samples_per_seg=6)
    mane_poly = mane_curve
    # Add layered jagged lion-mane locks along lower chest & back ruff
    md.polygon(_poly(mane_poly, ox, oy), fill=255)
    for lx, ly in [(16 * s, -8), (13 * s, -20), (15 * s, -32), (38 * s, -38), (44 * s, -28)]:
        md.polygon(_poly([(lx + 4, ly + 4), (lx - 6, ly - 1), (lx + 3, ly - 5)], ox, oy), fill=255)

    mane_rgba = P.shade_gouache_layer(
        np.asarray(mane_mask, dtype=np.uint8),
        pal["mane"],
        material="mane",
        seed=seed + 41,
        outline_px=2,
    )
    canvas = P.alpha_over(canvas, mane_rgba)

    # Royal braided neck-mane plaits & bronze chest strap, or Tamed wide leather strap, or Sanctum red/white/old-gold strap, or Dread chains!
    if gear_style == "tamed":
        smask = Image.new("L", (W, H), 0)
        sd = ImageDraw.Draw(smask)
        P.draw_tapered_limb(sd, _poly([(13 * s, -22), (31 * s, -27), (44 * s, -21)], ox, oy), [2.5 * SS, 2.8 * SS, 2.4 * SS])
        canvas = P.alpha_over(canvas, P.shade_gouache_layer(np.asarray(smask, dtype=np.uint8), (98, 66, 40), material="leather", seed=seed + 45, outline_px=2))
        bmask = Image.new("L", (W, H), 0)
        bx_p, by_p = _w2p(32 * s, -27, ox, oy)
        ImageDraw.Draw(bmask).rectangle([bx_p - 2.6 * SS, by_p - 2.6 * SS, bx_p + 2.6 * SS, by_p + 2.6 * SS], fill=255)
        canvas = P.alpha_over(canvas, P.shade_gouache_layer(np.asarray(bmask, dtype=np.uint8), (164, 146, 108), material="steel", seed=seed + 46, outline_px=1))

    elif gear_style == "royal":
        # Braided neck-mane plaits + embossed bronze heraldic chest strap (§8.1.4 D)
        pl_mask = Image.new("L", (W, H), 0)
        pld = ImageDraw.Draw(pl_mask)
        for px_b, py_b in [(25 * s, 3), (30 * s, 8), (35 * s, 13)]:
            cx_p, cy_p = _w2p(px_b, py_b, ox, oy)
            pld.ellipse([cx_p - 2.6 * SS, cy_p - 2.2 * SS, cx_p + 2.6 * SS, cy_p + 2.2 * SS], fill=255)
        canvas = P.alpha_over(canvas, P.shade_gouache_layer(np.asarray(pl_mask, dtype=np.uint8), pal["mane"], material="mane", seed=seed + 47, outline_px=2))

        smask = Image.new("L", (W, H), 0)
        sd = ImageDraw.Draw(smask)
        P.draw_tapered_limb(sd, _poly([(13 * s, -22), (32 * s, -28), (45 * s, -21)], ox, oy), [2.7 * SS, 3.1 * SS, 2.5 * SS])
        canvas = P.alpha_over(canvas, P.shade_gouache_layer(np.asarray(smask, dtype=np.uint8), (122, 48, 38), material="leather", seed=seed + 48, outline_px=2))
        med = Image.new("L", (W, H), 0)
        mx_p, my_p = _w2p(33 * s, -28, ox, oy)
        ImageDraw.Draw(med).ellipse([mx_p - 4.4 * SS, my_p - 4.4 * SS, mx_p + 4.4 * SS, my_p + 4.4 * SS], fill=255)
        canvas = P.alpha_over(canvas, P.shade_gouache_layer(np.asarray(med, dtype=np.uint8), (196, 154, 68), material="steel", seed=seed + 49, outline_px=2))

    elif gear_style == "sanctum":
        # Sanctum Gryphon (§8.1.2 & §8.1.4 D): banner_91.png maroon-crimson & warm-ivory chest band + antique old-gold Latin cross pendant!
        imask = Image.new("L", (W, H), 0)
        ImageDraw.Draw(imask).polygon(_poly([(13 * s, -20), (33 * s, -25), (45 * s, -19), (44 * s, -30), (32 * s, -36), (13 * s, -29)], ox, oy), fill=255)
        canvas = P.alpha_over(canvas, P.shade_gouache_layer(np.asarray(imask, dtype=np.uint8), P.SANCTUM_IVORY, material="cloth", seed=seed + 50, outline_px=2))

        rmask = Image.new("L", (W, H), 0)
        rd = ImageDraw.Draw(rmask)
        P.draw_tapered_limb(rd, _poly([(13 * s, -21), (33 * s, -26), (45 * s, -20)], ox, oy), [1.5 * SS, 1.6 * SS, 1.5 * SS])
        P.draw_tapered_limb(rd, _poly([(13 * s, -29), (32 * s, -35), (44 * s, -29)], ox, oy), [1.5 * SS, 1.6 * SS, 1.5 * SS])
        canvas = P.alpha_over(canvas, P.shade_gouache_layer(np.asarray(rmask, dtype=np.uint8), P.SANCTUM_MAROON, material="cloth", seed=seed + 51, outline_px=1))

        xmask = Image.new("L", (W, H), 0)
        xd = ImageDraw.Draw(xmask)
        cx_x = 33.0 * s
        xd.rectangle([_w2p(cx_x - 1.4, -24.5, ox, oy)[0], _w2p(cx_x - 1.4, -24.5, ox, oy)[1], _w2p(cx_x + 1.4, -36.5, ox, oy)[0], _w2p(cx_x + 1.4, -36.5, ox, oy)[1]], fill=255)
        xd.rectangle([_w2p(cx_x - 4.2, -28.2, ox, oy)[0], _w2p(cx_x - 4.2, -28.2, ox, oy)[1], _w2p(cx_x + 4.2, -30.8, ox, oy)[0], _w2p(cx_x + 4.2, -30.8, ox, oy)[1]], fill=255)
        canvas = P.alpha_over(canvas, P.shade_gouache_layer(np.asarray(xmask, dtype=np.uint8), P.SANCTUM_OLD_GOLD, material="steel", seed=seed + 52, outline_px=1))

    elif gear_style == "dread":
        # Heavy nether-iron chest rivets & crossed soul-binding chains (§8.1.4 D)
        cmask = Image.new("L", (W, H), 0)
        cd = ImageDraw.Draw(cmask)
        P.draw_tapered_limb(cd, _poly([(14 * s, -16), (31 * s, -28), (44 * s, -20)], ox, oy), [2.1 * SS, 2.3 * SS, 2.0 * SS])
        P.draw_tapered_limb(cd, _poly([(16 * s, -32), (32 * s, -22), (42 * s, -34)], ox, oy), [2.0 * SS, 2.2 * SS, 1.9 * SS])
        canvas = P.alpha_over(canvas, P.shade_gouache_layer(np.asarray(cmask, dtype=np.uint8), pal["iron"], material="steel", seed=seed + 53, ink_rgb=P.INK_IRON, outline_px=2))

    # 2) Front-Cheated 3/4 Dual-Eye Aquiline Eagle Head & Hooked Beak!
    # Head cranium + cheek feathers + swept ear tufts (strictly <= +22.5 px when solo_low!)
    hmask = Image.new("L", (W, H), 0)
    hd = ImageDraw.Draw(hmask)
    tuft_top = 11.5 if solo_low else 13.5
    cranium_poly = [
        (hx - 12, hy - 5),
        (hx - 11, hy + 6),
        (hx - 15, hy + tuft_top),       # swept ear-tuft plume
        (hx - 4, hy + 9.5),
        (hx + 7, hy + 8.8),             # heavy 3/4 raptor brow dome
        (hx + 14, hy + 4.2),            # far brow & cheek margin outside far eye!
        (hx + 13, hy - 5.5),
        (hx + 2, hy - 9.0),
    ]
    hd.polygon(_poly(cranium_poly, ox, oy), fill=255)
    head_rgb = pal["bone"] if mode == "dread" else pal["head"]
    head_mat = "bone" if mode == "dread" else "fine_feathers"
    canvas = P.alpha_over(
        canvas,
        P.shade_gouache_layer(np.asarray(hmask, dtype=np.uint8), head_rgb, material=head_mat, seed=seed + 61, outline_px=2, pattern_fn=pat),
    )

    if mode == "rotten":
        # Half-exposed pale eagle skull bone across upper cranium & brow (`undead_gryphon` §8.1.4 D)
        sk_mask = Image.new("L", (W, H), 0)
        ImageDraw.Draw(sk_mask).polygon(_poly([(hx - 3, hy + 8.5), (hx + 8, hy + 8.0), (hx + 12, hy + 1.5), (hx + 2, hy - 1.0)], ox, oy), fill=255)
        canvas = P.alpha_over(canvas, P.shade_gouache_layer(np.asarray(sk_mask, dtype=np.uint8), pal["bone"], material="bone", seed=seed + 63, outline_px=1))

    if gear_style == "dread":
        # Forged nether-iron skull brow plate & rivets on dread_gryphon
        np_mask = Image.new("L", (W, H), 0)
        ImageDraw.Draw(np_mask).polygon(_poly([(hx - 6, hy + 9.2), (hx + 7, hy + 8.8), (hx + 5, hy + 4.5), (hx - 5, hy + 5.0)], ox, oy), fill=255)
        canvas = P.alpha_over(canvas, P.shade_gouache_layer(np.asarray(np_mask, dtype=np.uint8), pal["iron"], material="steel", seed=seed + 64, ink_rgb=P.INK_IRON, outline_px=1))

    # Hooked Aquiline Raptor Beak (3/4 perspective jutting forward-right with sharp downward hook!)
    bkmask = Image.new("L", (W, H), 0)
    bkd = ImageDraw.Draw(bkmask)
    # Lower mandible
    bkd.polygon(_poly([(hx + 6, hy - 3.5), (hx + 18, hy - 4.5), (hx + 16, hy - 7.8), (hx + 5, hy - 7.2)], ox, oy), fill=255)
    # Upper hooked maxilla
    bkd.polygon(_poly([(hx + 8, hy + 4.0), (hx + 19, hy + 2.2), (hx + 23.5, hy - 2.2), (hx + 21.5, hy - 7.5), (hx + 18.0, hy - 3.5), (hx + 7, hy - 2.8)], ox, oy), fill=255)
    beak_rgb = pal["bone"] if mode in ("rotten", "dread") else pal["beak"]
    beak_rgba = P.shade_gouache_layer(np.asarray(bkmask, dtype=np.uint8), beak_rgb, material="bone", seed=seed + 67, outline_px=2)

    # Dark slate-horn hooked beak tip on living gryphons
    if mode == "living":
        tip_m = Image.new("L", (W, H), 0)
        ImageDraw.Draw(tip_m).polygon(_poly([(hx + 17.5, hy + 2.0), (hx + 23.5, hy - 2.2), (hx + 21.5, hy - 7.5), (hx + 17.5, hy - 3.5)], ox, oy), fill=255)
        tip_rgba = P.shade_gouache_layer(np.asarray(tip_m, dtype=np.uint8), (52, 48, 46), material="steel", seed=seed + 69, outline_px=1)
        tip_rgba[:, :, 3] = np.minimum(tip_rgba[:, :, 3], beak_rgba[:, :, 3])
        beak_rgba = P.alpha_over(beak_rgba, tip_rgba)
    canvas = P.alpha_over(canvas, beak_rgba)

    # Dual 3/4 Eyes! Near eye at (hx + 1.5, hy + 2.2) AND Far eye at (hx + 10.2, hy + 2.8)
    # Notice far eye is ~0.6 px higher than near eye per `模组美术规范.md` §二 ("角色左眼〔画面右侧远眼〕微高于右眼约 0.5–1.5 px")!
    eye_im = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    ed = ImageDraw.Draw(eye_im)
    near_e = _w2p(hx + 1.2, hy + 2.0, ox, oy)
    far_e = _w2p(hx + 10.2, hy + 2.7, ox, oy)

    for is_far, (ex, ey) in [(False, near_e), (True, far_e)]:
        rx_e = (1.8 if is_far else 2.5) * SS
        ry_e = (1.5 if is_far else 1.8) * SS
        ed.ellipse([ex - rx_e - 2, ey - ry_e - 2, ex + rx_e + 2, ey + ry_e + 2], fill=(22, 18, 15, 255))
        if mode in ("rotten", "dread"):
            gr, gg, gb = pal["glow"]
            ed.ellipse([ex - rx_e * 0.75, ey - ry_e * 0.75, ex + rx_e * 0.75, ey + ry_e * 0.75], fill=(gr, gg, gb, 225))
            ed.ellipse([ex - rx_e * 0.35, ey - ry_e * 0.35, ex + rx_e * 0.35, ey + ry_e * 0.35], fill=(230, 250, 252, 245))
        else:
            er, eg, eb = pal["eye"]
            ed.ellipse([ex - rx_e, ey - ry_e, ex + rx_e, ey + ry_e], fill=(er, eg, eb, 255))
            ed.ellipse([ex - rx_e * 0.38, ey - ry_e * 0.55, ex + rx_e * 0.42, ey + ry_e * 0.55], fill=(18, 14, 12, 255))
            ed.ellipse([ex - rx_e * 0.55, ey - ry_e * 0.65, ex - rx_e * 0.05, ey - ry_e * 0.15], fill=(246, 242, 226, 235))
        # Fierce raptor brow shadow line above eye
        ed.line([(ex - rx_e - 2, ey - ry_e - 1), (ex + rx_e + 2, ey - ry_e + (1 if is_far else 2))], fill=(24, 18, 14, 245), width=max(2, SS - 1))

    canvas = P.alpha_over(canvas, np.asarray(eye_im, dtype=np.uint8))

    # Halter & Reins on mount gryphons (`tack_canvas`)
    if not solo_low:
        tmask = Image.new("L", (W, H), 0)
        tkd = ImageDraw.Draw(tmask)
        # Head halter behind beak & cheek strap + reins back to rider saddle (+2, +6)
        P.draw_tapered_limb(tkd, _poly([(hx + 7, hy + 5.5), (hx + 5, hy - 6.5), (2, 6)], ox, oy), [1.5 * SS, 1.6 * SS, 1.4 * SS])
        if gear_style == "sanctum":
            t_rgb, t_mat = P.SANCTUM_MAROON, "cloth"
        elif gear_style == "dread":
            t_rgb, t_mat = pal["iron"], "steel"
        elif gear_style == "royal":
            t_rgb, t_mat = (138, 102, 52), "leather"
        else:
            t_rgb, t_mat = (102, 68, 42), "leather"
        tack_canvas = P.alpha_over(tack_canvas, P.shade_gouache_layer(np.asarray(tmask, dtype=np.uint8), t_rgb, material=t_mat, seed=seed + 77, outline_px=1))

    return canvas, tack_canvas


def _paint_gryphon_corpse(
    pal: dict,
    mode: str,
    is_wreck: bool,
    seed: int,
) -> Tuple[np.ndarray, Optional[np.ndarray]]:
    """Paint horizontal legless fallen Gryphon corpse (`_dead` or mount `wreck`) + severed eagle head (`_dead_head`)."""
    cw, ch = 180, 128
    ox, oy = 90, 64
    W, H = cw * SS, ch * SS
    canvas = np.zeros((H, W, 4), dtype=np.uint8)
    lion_rgb = pal["bone"] if mode == "dread" else pal["lion"]
    w_mode = "skeletal" if mode == "dread" else ("rotten" if mode == "rotten" else "living")

    if not is_wreck and mode == "living":
        bmask = Image.new("L", (W, H), 0)
        p0, p1 = _w2p(-48, 14, ox, oy), _w2p(48, -24, ox, oy)
        ImageDraw.Draw(bmask).ellipse([p0[0], p0[1], p1[0], p1[1]], fill=190)
        canvas = P.alpha_over(canvas, P.shade_gouache_layer(np.asarray(bmask, dtype=np.uint8), (80, 18, 16), material="hide", seed=seed + 101, ink_outline=False))

    # Sprawled back wing
    bw_hi = P.paint_feathered_wing_ss(
        cw, ch, ox, oy, SS,
        root_xy=(10.0, 2.0), wrist_xy=(38.0, 24.0), tip_xy=(68.0, 14.0),
        primary_tips=[(70, 15), (68, 8), (64, 1), (57, -5)],
        secondary_tips=[(48, -8), (36, -10), (24, -10)],
        covert_rgb=pal.get("covert", pal["mane"]),
        primary_rgb=pal["prim"],
        tip_accent_rgb=pal.get("tip"),
        state_mode=w_mode,
        bone_rgb=pal.get("bone", (188, 178, 152)),
        nether_iron=(mode == "dread"),
        seed=seed + 107,
    )
    canvas = P.alpha_over(canvas, bw_hi)

    # Fallen leonine torso & mane
    tmask = Image.new("L", (W, H), 0)
    td = ImageDraw.Draw(tmask)
    P.draw_tapered_limb(td, _poly([(-48, -14), (-18, -4), (14, 0), (34, -6)], ox, oy), [4.0 * SS, 13.5 * SS, 15.0 * SS, 10.5 * SS])
    if is_wreck:
        # Attached limp eagle head on mount wreck
        P.draw_tapered_limb(td, _poly([(32, -6), (54, -14)], ox, oy), [9.5 * SS, 6.0 * SS])
        td.polygon(_poly([(54, -11), (64, -15), (61, -20), (52, -17)], ox, oy), fill=255)
    canvas = P.alpha_over(
        canvas,
        P.shade_gouache_layer(np.asarray(tmask, dtype=np.uint8), lion_rgb, material="bone" if mode == "dread" else "fur", seed=seed + 113, outline_px=2),
    )

    # Sprawled near wing over flank
    fw_hi = P.paint_feathered_wing_ss(
        cw, ch, ox, oy, SS,
        root_xy=(6.0, -4.0), wrist_xy=(-24.0, 18.0), tip_xy=(-62.0, 8.0),
        primary_tips=[(-64, 9), (-62, 2), (-57, -5), (-50, -11), (-41, -16)],
        secondary_tips=[(-31, -18), (-19, -19), (-8, -17)],
        covert_rgb=pal.get("covert", pal["mane"]),
        primary_rgb=pal["prim"],
        tip_accent_rgb=pal.get("tip"),
        state_mode=w_mode,
        bone_rgb=pal.get("bone", (188, 178, 152)),
        nether_iron=(mode == "dread"),
        seed=seed + 119,
    )
    canvas = P.alpha_over(canvas, fw_hi)

    corpse_1x = P.downsample_clean_1x(canvas, (cw, ch))
    if is_wreck:
        return corpse_1x, None

    # Severed eagle head (`_dead_head`) at (+52, -14)
    hcanvas = np.zeros((H, W, 4), dtype=np.uint8)
    hm = Image.new("L", (W, H), 0)
    hd = ImageDraw.Draw(hm)
    hd.polygon(_poly([(40, -7), (56, -8), (60, -17), (42, -19)], ox, oy), fill=255)
    hcanvas = P.alpha_over(hcanvas, P.shade_gouache_layer(np.asarray(hm, dtype=np.uint8), pal["head"], material="fine_feathers", seed=seed + 127, outline_px=2))
    bm = Image.new("L", (W, H), 0)
    ImageDraw.Draw(bm).polygon(_poly([(55, -10), (66, -14), (63, -20), (54, -16)], ox, oy), fill=255)
    hcanvas = P.alpha_over(hcanvas, P.shade_gouache_layer(np.asarray(bm, dtype=np.uint8), pal["beak"], material="bone", seed=seed + 131, outline_px=2))
    return corpse_1x, P.downsample_clean_1x(hcanvas, (cw, ch))


# ---------------------------------------------------------------------------
# 3. Build Solo Flyer: wild_gryphon (x4 v0..v3) -> pale_gryphon_beasts.brush
# ---------------------------------------------------------------------------

def build_solo_wild_gryphon(staged_dir: Path) -> dict:
    """
    Build pale_gryphon_beasts.brush (35 brushes), 4 turn-bar orientation icons, and 4 tamed pet 70x70 icons.
    Verifies grounded head top <= +24 px (+18 lift + 3 bob <= +45 < +46 px HP bar!).
    """
    entries: List[dict] = []
    orient_entries: List[dict] = []
    audit: Dict[str, dict] = {}
    samples: Dict[str, np.ndarray] = {}

    van_arrows_im, van_arrows_meta = P.load_vanilla_sprite("bust_body_01_dead_arrows")
    van_jav_im, van_jav_meta = P.load_vanilla_sprite("bust_body_01_dead_javelin")

    folded_canvases = []
    air_canvases = []
    seed_base = 6100
    o_pt = (SOLO_OX, SOLO_OY)

    for vi, pal in enumerate(WILD_AND_TAMED_VARIANTS):
        sfx = pal["tag"]

        torso_hi, mid_hi = _paint_gryphon_torso_ss(SOLO_W, SOLO_H, SOLO_OX, SOLO_OY, pal, "living", for_mount=False, scale=1.0, seed=seed_base)
        head_hi, _ = _paint_gryphon_head_and_mane_ss(SOLO_W, SOLO_H, SOLO_OX, SOLO_OY, pal, "living", "wild", solo_low=True, scale=1.0, seed=seed_base)

        def make_solo_wing(air: bool, side: str, sd: int) -> np.ndarray:
            cfg = _gryphon_wing_coords(air, side, solo_low=True, scale=1.0)
            return P.paint_feathered_wing_ss(
                SOLO_W, SOLO_H, SOLO_OX, SOLO_OY, SS,
                cfg["root"], cfg["wrist"], cfg["tip"], cfg["primaries"], cfg["secondaries"],
                covert_rgb=pal["covert"], primary_rgb=pal["prim"], tip_accent_rgb=pal["tip"],
                state_mode="living", seed=seed_base + sd,
            )

        # 1) Folded grounded
        comp_f = make_solo_wing(False, "back", 10)
        for lyr in (torso_hi, mid_hi, head_hi, make_solo_wing(False, "front", 20)):
            comp_f = P.alpha_over(comp_f, lyr)
        folded_1x = P.downsample_clean_1x(comp_f, (SOLO_W, SOLO_H))
        folded_1x = P.apply_pedestal_arc_clip(folded_1x, o_pt, arc_bottom_y=-46.0, arc_rx=45.0, arc_ry=14.0)
        folded_canvases.append(folded_1x)

        # Carve wingdmg protecting head box X=[+22..+72], Y=[-12..+26]
        folded_wd = P.carve_battle_damage_cutouts(
            folded_1x, undead=False, airborne=False, seed=seed_base + 50 + vi,
            protect_world_box=(SOLO_OX, SOLO_OY, 22.0, 72.0, -12.0, 26.0),
        )

        # 2) Spread airborne
        comp_a = make_solo_wing(True, "back", 30)
        for lyr in (torso_hi, mid_hi, head_hi, make_solo_wing(True, "front", 40)):
            comp_a = P.alpha_over(comp_a, lyr)
        air_1x = P.downsample_clean_1x(comp_a, (SOLO_W, SOLO_H))
        air_1x = P.apply_pedestal_arc_clip(air_1x, o_pt, arc_bottom_y=-46.0, arc_rx=45.0, arc_ry=14.0)
        air_canvases.append(air_1x)

        air_wd = P.carve_battle_damage_cutouts(
            air_1x, undead=False, airborne=True, seed=seed_base + 70 + vi,
            protect_world_box=(SOLO_OX, SOLO_OY, 22.0, 72.0, -12.0, 26.0),
        )

        # 3) Corpse & severed eagle head
        corpse_1x, dhead_1x = _paint_gryphon_corpse(pal, "living", is_wreck=False, seed=seed_base + vi)

        b_root = f"bust_wild_gryphon{sfx}"
        e_fold = P.trim_sprite_to_entry(folded_1x, o_pt, b_root)
        e_air = P.trim_sprite_to_entry(air_1x, o_pt, f"{b_root}_air")
        e_wd = P.trim_sprite_to_entry(folded_wd, o_pt, f"{b_root}_wingdmg")
        e_awd = P.trim_sprite_to_entry(air_wd, o_pt, f"{b_root}_air_wingdmg")
        e_dead = P.trim_sprite_to_entry(corpse_1x, (90, 64), f"{b_root}_dead")
        e_dhead = P.trim_sprite_to_entry(dhead_1x, (90, 64), f"{b_root}_dead_head")
        entries.extend([e_fold, e_air, e_wd, e_awd, e_dead, e_dhead])

        # Verify strict HP-bar clearance: grounded head top <= +24.0 px!
        assert e_fold["xy"][3] <= 24.0, f"{b_root} grounded top {e_fold['xy'][3]} > +24 px!"
        assert e_air["xy"][3] <= 24.0, f"{b_root}_air top {e_air['xy'][3]} > +24 px!"

        arr_np = np.asarray(van_arrows_im, dtype=np.uint8).copy()
        jav_np = np.asarray(van_jav_im, dtype=np.uint8).copy()
        entries.append({
            "name": f"{b_root}_dead_arrows",
            "img": Image.fromarray(arr_np, mode="RGBA"),
            "rgba": arr_np,
            "canvas": (180, 128),
            "xy": tuple(van_arrows_meta["xy"]),
        })
        entries.append({
            "name": f"{b_root}_dead_javelin",
            "img": Image.fromarray(jav_np, mode="RGBA"),
            "rgba": jav_np,
            "canvas": (180, 128),
            "xy": tuple(van_jav_meta["xy"]),
        })

        # Turn-bar orientation icon (70x70 PNG + 46x46 brush) & 70x70 left-facing tamed pet icon
        orient_70 = P.render_icon_70x70_from_bust(air_1x, mirror_left=True, collar_badge=False)
        orient_path = staged_dir / "gfx/ui/orientation" / f"wild_gryphon{sfx}_orientation.png"
        orient_path.parent.mkdir(parents=True, exist_ok=True)
        orient_70.save(orient_path, optimize=True)

        orient_46 = orient_70.resize((46, 46), Image.Resampling.LANCZOS)
        orient_entries.append({
            "name": f"wild_gryphon{sfx}_orientation",
            "img": orient_46,
            "rgba": np.asarray(orient_46, dtype=np.uint8),
            "canvas": (46, 46),
            "xy": (-23.0, 23.0, -23.0, 23.0),
        })

        pet_70 = P.render_icon_70x70_from_bust(folded_1x, mirror_left=True, collar_badge=True)
        pet_path = staged_dir / "gfx/ui/items/accessory/companions" / f"pale_pet_wild_gryphon{sfx}_70x70.png"
        pet_path.parent.mkdir(parents=True, exist_ok=True)
        pet_70.save(pet_path, optimize=True)

        ped = P.audit_pedestal_fit(folded_1x, o_pt, arc_bottom_y=-46.0, arc_rx=45.0, arc_ry=14.0)
        assert ped["tilt_deg"] <= 0.5 and ped["mean_dy"] <= 0.7 and ped["miss"] == 0, f"Wild gryphon pedestal fail: {ped}"
        qf = P.audit_rgba_quality(folded_1x)
        qa = P.audit_rgba_quality(air_1x)
        qwd = P.audit_rgba_quality(folded_wd)
        qawd = P.audit_rgba_quality(air_wd)
        assert qf["all_spill"] == 0 and qa["all_spill"] == 0
        assert qf["white_edge_px"] == 0 and qa["white_edge_px"] == 0
        assert qwd["opaque_px"] < qf["opaque_px"] * 0.95
        assert qawd["opaque_px"] < qa["opaque_px"] * 0.95

        samples[f"fold_v{vi}"] = folded_1x
        samples[f"air_v{vi}"] = air_1x
        samples[f"wd_v{vi}"] = folded_wd
        samples[f"awd_v{vi}"] = air_wd
        samples[f"dead_v{vi}"] = corpse_1x
        samples[f"dhead_v{vi}"] = dhead_1x

        audit[b_root] = {
            "pedestal": ped,
            "grounded_top_y": e_fold["xy"][3],
            "air_top_y": e_air["xy"][3],
            "folded_px": qf["opaque_px"],
            "wingdmg_px": qwd["opaque_px"],
            "all_spill": qf["all_spill"] + qa["all_spill"],
            "white_edge_px": qf["white_edge_px"] + qa["white_edge_px"],
        }

    ious = [round(P.compute_mask_iou(folded_canvases[0], folded_canvases[k]), 4) for k in range(1, 4)]
    assert min(ious) >= 0.97, f"wild_gryphon variant IoU < 0.97: {ious}"
    audit["wild_gryphon_variant_ious"] = ious

    inj_f = P.paint_injury_slash_overlay(folded_canvases[0], undead=False, seed=seed_base + 111)
    inj_a = P.paint_injury_slash_overlay(air_canvases[0], undead=False, seed=seed_base + 122)
    entries.append(P.trim_sprite_to_entry(inj_f, o_pt, "bust_wild_gryphon_injured"))
    entries.append(P.trim_sprite_to_entry(inj_a, o_pt, "bust_wild_gryphon_air_injured"))

    bp = Image.new("RGBA", (96, 56), (0, 0, 0, 0))
    bpd = ImageDraw.Draw(bp)
    bpd.ellipse([10, 14, 86, 46], fill=(82, 16, 14, 215))
    bpd.ellipse([22, 20, 74, 40], fill=(48, 10, 10, 235))
    entries.append({
        "name": "bust_wild_gryphon_head_bloodpool",
        "img": bp,
        "rgba": np.asarray(bp, dtype=np.uint8),
        "canvas": (180, 128),
        "xy": (-48.0, 48.0, -56.0, 0.0),
    })

    pack_info = P.pack_brush_v17(
        entries,
        staged_dir / "brushes/pale_gryphon_beasts.brush",
        staged_dir / "gfx/pale_gryphon_beasts.png",
        "gfx/pale_gryphon_beasts.png",
        category_byte=1,
    )
    return {
        "brush_info": pack_info,
        "audit": audit,
        "orient_entries": orient_entries,
        "samples": samples,
    }


# ---------------------------------------------------------------------------
# 4. Build 5 Gryphon Flying Mounts x 4 Variants + Camp Sheets
# ---------------------------------------------------------------------------

def build_gryphon_mounts(staged_dir: Path) -> Tuple[List[dict], List[dict], dict, dict]:
    mount_defs = {
        "dread_gryphon":   {"mode": "dread",  "gear": "dread",   "scale": 1.04, "vars": DREAD_GRYPHON_VARIANTS},
        "royal_gryphon":   {"mode": "living", "gear": "royal",   "scale": 1.04, "vars": ROYAL_GRYPHON_VARIANTS},
        "sanctum_gryphon": {"mode": "living", "gear": "sanctum", "scale": 1.04, "vars": SANCTUM_GRYPHON_VARIANTS},
        "tamed_gryphon":   {"mode": "living", "gear": "tamed",   "scale": 0.99, "vars": WILD_AND_TAMED_VARIANTS},
        "undead_gryphon":  {"mode": "rotten", "gear": "undead",  "scale": 0.99, "vars": UNDEAD_GRYPHON_VARIANTS},
    }

    mount_entries: List[dict] = []
    wreck_entries: List[dict] = []
    audit: Dict[str, dict] = {}
    preview_cells: Dict[Tuple[int, str, int], Image.Image] = {}
    samples: Dict[str, dict] = {}
    o_pt = (MNT_OX, MNT_OY)

    # Human rider face mask at Gryphon human seat [-2, 24]
    hum_head_im, hum_head_meta = P.load_vanilla_sprite("bust_head_01")
    hum_head_np = np.asarray(hum_head_im, dtype=np.uint8)
    face_mask = np.zeros((MNT_H, MNT_W), dtype=bool)
    hl, hr, hb, ht = hum_head_meta["xy"]
    hx0 = int(round(MNT_OX - 2 + hl))
    hy0 = int(round(MNT_OY - (24 + ht)))
    for py in range(hum_head_np.shape[0]):
        for px in range(hum_head_np.shape[1]):
            ty, tx = hy0 + py, hx0 + px
            if 0 <= ty < MNT_H and 0 <= tx < MNT_W and hum_head_np[py, px, 3] >= 128:
                face_mask[ty, tx] = True
    face_px = max(1, int(np.sum(face_mask)))

    for m_idx, mid in enumerate(GRYPHON_SORTED_IDS):
        mdef = mount_defs[mid]
        mode = mdef["mode"]
        gear = mdef["gear"]
        sc = mdef["scale"]
        is_undead = mode in ("rotten", "dread")
        w_mode = "skeletal" if mode == "dread" else ("rotten" if mode == "rotten" else "living")
        seed_base = 6500 + m_idx * 100

        v_silhouettes = []
        first_fold_comp = None
        first_air_comp = None

        for vi, pal in enumerate(mdef["vars"]):
            sfx = pal["tag"]

            torso_hi, mid_hi = _paint_gryphon_torso_ss(MNT_W, MNT_H, MNT_OX, MNT_OY, pal, mode, for_mount=True, scale=sc, seed=seed_base)
            head_hi, tack_hi = _paint_gryphon_head_and_mane_ss(MNT_W, MNT_H, MNT_OX, MNT_OY, pal, mode, gear, solo_low=False, scale=sc, seed=seed_base)
            saddle_1x = P.downsample_clean_1x(mid_hi, (MNT_W, MNT_H))
            tack_1x = P.downsample_clean_1x(tack_hi, (MNT_W, MNT_H))

            def make_mnt_wing_1x(air: bool, side: str, sd: int) -> np.ndarray:
                cfg = _gryphon_wing_coords(air, side, solo_low=False, scale=sc)
                hi = P.paint_feathered_wing_ss(
                    MNT_W, MNT_H, MNT_OX, MNT_OY, SS,
                    cfg["root"], cfg["wrist"], cfg["tip"], cfg["primaries"], cfg["secondaries"],
                    covert_rgb=pal.get("covert", pal["mane"]),
                    primary_rgb=pal["prim"],
                    tip_accent_rgb=pal.get("tip"),
                    state_mode=w_mode,
                    bone_rgb=pal.get("bone", (188, 178, 152)),
                    nether_iron=(mode == "dread"),
                    seed=seed_base + sd,
                )
                return P.downsample_clean_1x(hi, (MNT_W, MNT_H))

            wing_fb = make_mnt_wing_1x(False, "back", 10)
            wing_ff = make_mnt_wing_1x(False, "front", 20)
            wing_ab = make_mnt_wing_1x(True, "back", 30)
            wing_af = make_mnt_wing_1x(True, "front", 40)

            wing_fb_wd = P.carve_battle_damage_cutouts(wing_fb, undead=is_undead, airborne=False, seed=seed_base + 51)
            wing_ff_wd = P.carve_battle_damage_cutouts(wing_ff, undead=is_undead, airborne=False, seed=seed_base + 53)
            wing_ab_wd = P.carve_battle_damage_cutouts(wing_ab, undead=is_undead, airborne=True, seed=seed_base + 55)
            wing_af_wd = P.carve_battle_damage_cutouts(wing_af, undead=is_undead, airborne=True, seed=seed_base + 57)

            torso_1x = P.downsample_clean_1x(torso_hi, (MNT_W, MNT_H))
            head_1x = P.downsample_clean_1x(head_hi, (MNT_W, MNT_H))

            arc_rx = 54.0 * sc
            back_1x = P.apply_pedestal_arc_clip(P.alpha_over(wing_fb, torso_1x), o_pt, arc_bottom_y=-67.8, arc_rx=arc_rx, arc_ry=30.5)
            back_wd = P.apply_pedestal_arc_clip(P.alpha_over(wing_fb_wd, torso_1x), o_pt, arc_bottom_y=-67.8, arc_rx=arc_rx, arc_ry=30.5)
            front_1x = P.apply_pedestal_arc_clip(P.alpha_over(head_1x, wing_ff), o_pt, arc_bottom_y=-67.8, arc_rx=arc_rx, arc_ry=30.5)
            front_wd = P.apply_pedestal_arc_clip(P.alpha_over(head_1x, wing_ff_wd), o_pt, arc_bottom_y=-67.8, arc_rx=arc_rx, arc_ry=30.5)

            aback_1x = P.apply_pedestal_arc_clip(P.alpha_over(wing_ab, torso_1x), o_pt, arc_bottom_y=-67.8, arc_rx=arc_rx, arc_ry=30.5)
            aback_wd = P.apply_pedestal_arc_clip(P.alpha_over(wing_ab_wd, torso_1x), o_pt, arc_bottom_y=-67.8, arc_rx=arc_rx, arc_ry=30.5)
            afront_1x = P.apply_pedestal_arc_clip(P.alpha_over(head_1x, wing_af), o_pt, arc_bottom_y=-67.8, arc_rx=arc_rx, arc_ry=30.5)
            afront_wd = P.apply_pedestal_arc_clip(P.alpha_over(head_1x, wing_af_wd), o_pt, arc_bottom_y=-67.8, arc_rx=arc_rx, arc_ry=30.5)
            saddle_air_1x = saddle_1x.copy()

            mount_entries.extend([
                P.trim_sprite_to_entry(back_1x, o_pt, f"pale_mount_back_{mid}{sfx}"),
                P.trim_sprite_to_entry(saddle_1x, o_pt, f"pale_mount_saddle_{mid}{sfx}"),
                P.trim_sprite_to_entry(front_1x, o_pt, f"pale_mount_front_{mid}{sfx}"),
                P.trim_sprite_to_entry(tack_1x, o_pt, f"pale_tack_{mid}{sfx}"),
                P.trim_sprite_to_entry(back_wd, o_pt, f"pale_mount_back_{mid}{sfx}_wingdmg"),
                P.trim_sprite_to_entry(saddle_1x, o_pt, f"pale_mount_saddle_{mid}{sfx}_wingdmg"),
                P.trim_sprite_to_entry(front_wd, o_pt, f"pale_mount_front_{mid}{sfx}_wingdmg"),
                P.trim_sprite_to_entry(aback_1x, o_pt, f"pale_mount_back_{mid}{sfx}_air"),
                P.trim_sprite_to_entry(saddle_air_1x, o_pt, f"pale_mount_saddle_{mid}{sfx}_air"),
                P.trim_sprite_to_entry(afront_1x, o_pt, f"pale_mount_front_{mid}{sfx}_air"),
                P.trim_sprite_to_entry(aback_wd, o_pt, f"pale_mount_back_{mid}{sfx}_air_wingdmg"),
                P.trim_sprite_to_entry(saddle_air_1x, o_pt, f"pale_mount_saddle_{mid}{sfx}_air_wingdmg"),
                P.trim_sprite_to_entry(afront_wd, o_pt, f"pale_mount_front_{mid}{sfx}_air_wingdmg"),
            ])

            wreck_1x, _ = _paint_gryphon_corpse(pal, mode, is_wreck=True, seed=seed_base + vi)
            wreck_entries.append(P.trim_sprite_to_entry(wreck_1x, (90, 64), f"pale_mount_wreck_{mid}_v{vi}"))
            if vi == 0:
                wreck_entries.append(P.trim_sprite_to_entry(wreck_1x.copy(), (90, 64), f"pale_mount_wreck_{mid}"))

            fold_comp = P.alpha_over(P.alpha_over(back_1x, saddle_1x), P.alpha_over(front_1x, tack_1x))
            air_comp = P.alpha_over(P.alpha_over(aback_1x, saddle_air_1x), P.alpha_over(afront_1x, tack_1x))
            v_silhouettes.append(fold_comp)
            if vi == 0:
                first_fold_comp = fold_comp
                first_air_comp = air_comp

            samples[f"{mid}_v{vi}"] = {
                "back": back_1x, "saddle": saddle_1x, "front": front_1x, "tack": tack_1x,
                "aback": aback_1x, "asaddle": saddle_air_1x, "afront": afront_1x,
                "aback_wd": aback_wd, "afront_wd": afront_wd, "wreck": wreck_1x,
            }

            ic70 = P.render_icon_70x70_from_bust(fold_comp, mirror_left=True, collar_badge=False)
            ic_path = staged_dir / "gfx/ui/items/mounts" / f"pale_mount_{mid}{sfx}_70x70.png"
            ic_path.parent.mkdir(parents=True, exist_ok=True)
            ic70.save(ic_path, optimize=True)

            cells_10 = [
                crop_camp_cell(P.alpha_over(back_1x, saddle_1x)),
                crop_camp_cell(P.alpha_over(front_1x, tack_1x)),
                crop_camp_cell(P.alpha_over(back_wd, saddle_1x)),
                crop_camp_cell(P.alpha_over(front_wd, tack_1x)),
                crop_camp_cell(aback_1x),
                crop_camp_cell(saddle_air_1x),
                crop_camp_cell(P.alpha_over(afront_1x, tack_1x)),
                crop_camp_cell(aback_wd),
                crop_camp_cell(saddle_air_1x),
                crop_camp_cell(P.alpha_over(afront_wd, tack_1x)),
            ]
            border_clip = sum(P.audit_camp_cell_bounds(c_im) for c_im in cells_10)
            assert border_clip == 0, f"Camp cell border clip on {mid}{sfx}: {border_clip} px"
            for slot_i, c_im in enumerate(cells_10):
                preview_cells[(vi, mid, slot_i)] = c_im

            ped = P.audit_pedestal_fit(fold_comp, o_pt, arc_bottom_y=-67.8, arc_rx=arc_rx, arc_ry=30.5)
            assert ped["tilt_deg"] <= 0.5 and ped["mean_dy"] <= 0.7 and ped["miss"] == 0, f"Gryphon pedestal fail {mid}{sfx}: {ped}"

            front_op = (front_1x[:, :, 3] >= 96) | (afront_1x[:, :, 3] >= 96)
            face_ov = float(np.sum(front_op & face_mask)) / float(face_px)
            assert face_ov == 0.0, f"Gryphon {mid}{sfx} overlaps human rider face: {face_ov:.3f}"

            qf = P.audit_rgba_quality(fold_comp)
            qa = P.audit_rgba_quality(air_comp)
            assert qf["all_spill"] == 0 and qa["all_spill"] == 0
            assert qf["white_edge_px"] == 0 and qa["white_edge_px"] == 0

            audit[f"{mid}{sfx}"] = {
                "pedestal": ped,
                "face_overlap_pct": 0.0,
                "all_spill": qf["all_spill"] + qa["all_spill"],
                "white_edge_px": qf["white_edge_px"] + qa["white_edge_px"],
                "camp_border_clip_px": border_clip,
            }

        ious = [round(P.compute_mask_iou(v_silhouettes[0], v_silhouettes[k]), 4) for k in range(1, 4)]
        assert min(ious) >= 0.97, f"Gryphon {mid} variant IoU < 0.97: {ious}"
        audit[f"{mid}_variant_ious"] = ious

        inj_f = P.paint_injury_slash_overlay(first_fold_comp, undead=is_undead, seed=seed_base + 141)
        inj_a = P.paint_injury_slash_overlay(first_air_comp, undead=is_undead, seed=seed_base + 143)
        mount_entries.append(P.trim_sprite_to_entry(inj_f, o_pt, f"pale_mount_inj_{mid}"))
        mount_entries.append(P.trim_sprite_to_entry(inj_a, o_pt, f"pale_mount_inj_{mid}_air"))

    # Assemble 4 Camp Preview Sheets: flight_gryphon_v0..v3.png (5 mounts * 10 = 50 cells -> 9x6 = 1548x888)
    rows_cnt = math.ceil((len(GRYPHON_SORTED_IDS) * 10) / CAMP_COLS)
    sheet_w, sheet_h = CAMP_COLS * CAMP_CELL_W, rows_cnt * CAMP_CELL_H
    for vi in range(4):
        sheet = Image.new("RGBA", (sheet_w, sheet_h), (0, 0, 0, 0))
        for fam_idx, mid in enumerate(GRYPHON_SORTED_IDS):
            for slot in range(10):
                cidx = fam_idx * 10 + slot
                col = cidx % CAMP_COLS
                row = cidx // CAMP_COLS
                sheet.paste(preview_cells[(vi, mid, slot)], (col * CAMP_CELL_W, row * CAMP_CELL_H))
        sp_out = staged_dir / "gfx/ui/mounts/preview" / f"flight_gryphon_v{vi}.png"
        sp_out.parent.mkdir(parents=True, exist_ok=True)
        sheet.save(sp_out, optimize=True)

    return mount_entries, wreck_entries, audit, samples


# ---------------------------------------------------------------------------
# 5. Build 6 Gryphon Wing Bardings x 4 Variants (Pixel-Locked to Gryphon Torso!)
# ---------------------------------------------------------------------------

def _paint_gryphon_barding_pair(
    kind: str,
    vpal: dict,
    airborne: bool,
    damaged: bool,
    seed: int,
) -> Tuple[np.ndarray, np.ndarray]:
    """
    Paint pixel-locked right-facing Gryphon `back` (crupper skirt / heraldic caparison / bone-scale flank)
    and `front` (leonine breastplate, wing-root cutout guard, Sanctum cross + censer chain, or shattered Nether cross + blue fissure)
    at SSx!
    """
    W, H = MNT_W * SS, MNT_H * SS
    mat_map = {"mail": "mail", "plate": "steel", "blessed": "cloth", "nether": "steel", "cloth": "cloth", "bone": "bone"}
    mat = mat_map[kind]
    style = vpal["style"]

    def pat_barding(rgb: np.ndarray, ux: np.ndarray, uy: np.ndarray, mask: np.ndarray, sd: int) -> np.ndarray:
        out = rgb.copy()
        if style == "red_white_stripes":
            stripes = (np.floor(ux * 7.0) % 2.0) == 0
            out[mask & stripes] = out[mask & stripes] * 0.25 + np.array(P.SANCTUM_MAROON, dtype=np.float32) * 0.75
        elif style == "checkered_cloth":
            chk = ((np.floor(ux * 6.0) + np.floor(uy * 4.0)) % 2.0) == 0
            sub = mask & (uy > 0.45) & chk
            out[sub] = out[sub] * 0.35 + np.array([142.0, 44.0, 38.0], dtype=np.float32) * 0.65
        return out

    # --- BACK LAYER (hindquarter caparison / scale crupper skirt) ---
    b_canvas = np.zeros((H, W, 4), dtype=np.uint8)
    bmask = Image.new("L", (W, H), 0)
    bd = ImageDraw.Draw(bmask)
    skirt_poly = P.catmull_rom_chain([
        (-44, -26), (-36, -9), (-22, -3), (-10, -4), (-7, -26), (-8, -46), (-26, -58), (-43, -46), (-44, -26)
    ], samples_per_seg=6)
    bd.polygon(_poly(skirt_poly, MNT_OX, MNT_OY), fill=255)
    b_canvas = P.alpha_over(
        b_canvas,
        P.shade_gouache_layer(np.asarray(bmask, dtype=np.uint8), vpal["main"], material=mat, seed=seed + 11, outline_px=2, pattern_fn=pat_barding),
    )

    # Border trim / tassels / bone ribs on rear skirt
    btmask = Image.new("L", (W, H), 0)
    btd = ImageDraw.Draw(btmask)
    P.draw_tapered_limb(btd, _poly([(-42, -45), (-26, -56), (-8, -45)], MNT_OX, MNT_OY), [2.1 * SS, 2.3 * SS, 2.0 * SS])
    b_canvas = P.alpha_over(
        b_canvas,
        P.shade_gouache_layer(np.asarray(btmask, dtype=np.uint8), vpal["trim"], material="steel" if kind in ("plate", "nether") else "cloth", seed=seed + 17, outline_px=1),
    )

    # --- FRONT LAYER (leonine chest armor + tailored wing-root cutout guard) ---
    f_canvas = np.zeros((H, W, 4), dtype=np.uint8)
    fmask = Image.new("L", (W, H), 0)
    fd = ImageDraw.Draw(fmask)
    # Broad chestplate wrapping right-facing gryphon breast (+12..+45, -46..-8) with clean wing-root cutout on left!
    chest_poly = P.catmull_rom_chain([
        (14, -13), (24, -4), (38, -9), (45, -22), (45, -41), (32, -56), (16, -48), (13, -30), (14, -13)
    ], samples_per_seg=6)
    fd.polygon(_poly(chest_poly, MNT_OX, MNT_OY), fill=255)

    # Near wing-shoulder pauldron cuff framing wing root (+6, -16) cleanly without covering feathers!
    if airborne:
        cuff_poly = [(-2, -16), (6, -8), (15, -13), (12, -26), (0, -25)]
    else:
        cuff_poly = [(-2, -18), (8, -10), (16, -16), (13, -28), (1, -27)]
    fd.polygon(_poly(cuff_poly, MNT_OX, MNT_OY), fill=255)

    front_main_rgb = vpal.get("plate", vpal["main"]) if kind == "blessed" else vpal["main"]
    front_mat = "steel" if kind == "blessed" else mat
    f_canvas = P.alpha_over(
        f_canvas,
        P.shade_gouache_layer(np.asarray(fmask, dtype=np.uint8), front_main_rgb, material=front_mat, seed=seed + 23, outline_px=2),
    )

    # Bespoke heraldic / Sanctum / Nether details on front breastplate & back skirt!
    amask = Image.new("L", (W, H), 0)
    ad = ImageDraw.Draw(amask)

    if kind == "plate":
        # Embossed blank knightly escutcheon shield relief on breastplate (§8.1.4 E: 盾纹浮雕, 不画具体家徽)
        ad.polygon(_poly([(28, -16), (39, -18), (38, -30), (33, -36), (27, -29)], MNT_OX, MNT_OY), fill=255)
        P.draw_tapered_limb(ad, _poly([(15, -39), (32, -45), (44, -33)], MNT_OX, MNT_OY), [1.7 * SS, 1.9 * SS, 1.7 * SS])
        f_canvas = P.alpha_over(f_canvas, P.shade_gouache_layer(np.asarray(amask, dtype=np.uint8), vpal["trim"], material="steel", seed=seed + 31, outline_px=1))

    elif kind == "blessed":
        # Forged silver chestplate + antique old-gold Latin cross relief + hanging censer chain (§8.1.2 & §8.1.4 E)!
        # Back caparison Latin cross (when covered in cloth styles v0..v2)
        if style != "pure_silver_plate":
            bx_m = Image.new("L", (W, H), 0)
            bxd = ImageDraw.Draw(bx_m)
            bxd.rectangle([_w2p(-27.5, -15, MNT_OX, MNT_OY)[0], _w2p(-27.5, -15, MNT_OX, MNT_OY)[1], _w2p(-24.5, -31, MNT_OX, MNT_OY)[0], _w2p(-24.5, -31, MNT_OX, MNT_OY)[1]], fill=255)
            bxd.rectangle([_w2p(-31.5, -20, MNT_OX, MNT_OY)[0], _w2p(-31.5, -20, MNT_OX, MNT_OY)[1], _w2p(-20.5, -23, MNT_OX, MNT_OY)[0], _w2p(-20.5, -23, MNT_OX, MNT_OY)[1]], fill=255)
            b_canvas = P.alpha_over(b_canvas, P.shade_gouache_layer(np.asarray(bx_m, dtype=np.uint8), P.SANCTUM_OLD_GOLD, material="steel", seed=seed + 33, outline_px=1))

        # Front old-gold Latin cross + censer chain & brass censer ball at (+22, -38)
        ad.rectangle([_w2p(32.5, -17, MNT_OX, MNT_OY)[0], _w2p(32.5, -17, MNT_OX, MNT_OY)[1], _w2p(35.5, -33, MNT_OX, MNT_OY)[0], _w2p(35.5, -33, MNT_OX, MNT_OY)[1]], fill=255)
        ad.rectangle([_w2p(28.5, -22, MNT_OX, MNT_OY)[0], _w2p(28.5, -22, MNT_OX, MNT_OY)[1], _w2p(39.5, -25, MNT_OX, MNT_OY)[0], _w2p(39.5, -25, MNT_OX, MNT_OY)[1]], fill=255)
        P.draw_tapered_limb(ad, _poly([(16, -24), (21, -35)], MNT_OX, MNT_OY), [1.2 * SS, 1.2 * SS])
        cx_c, cy_c = _w2p(21, -38, MNT_OX, MNT_OY)
        ad.ellipse([cx_c - 3.0 * SS, cy_c - 3.4 * SS, cx_c + 3.0 * SS, cy_c + 3.4 * SS], fill=255)
        f_canvas = P.alpha_over(f_canvas, P.shade_gouache_layer(np.asarray(amask, dtype=np.uint8), P.SANCTUM_OLD_GOLD, material="steel", seed=seed + 35, outline_px=1))

    elif kind == "nether":
        # Desecrated shattered Latin cross (two broken offset halves!) + restrained cold-blue soul fissure (§8.1.2 & §8.1.4 E)!
        # Broken upper & lower cross fragments with gap cleaved diagonally through center
        ad.polygon(_poly([(32, -16), (36, -16), (35, -23), (31, -22)], MNT_OX, MNT_OY), fill=255)
        ad.polygon(_poly([(33, -27), (37, -28), (36, -35), (32, -35)], MNT_OX, MNT_OY), fill=255)
        ad.polygon(_poly([(27, -21), (31, -22), (30, -25), (27, -24)], MNT_OX, MNT_OY), fill=255)
        ad.polygon(_poly([(37, -24), (41, -23), (41, -26), (36, -27)], MNT_OX, MNT_OY), fill=255)
        f_canvas = P.alpha_over(f_canvas, P.shade_gouache_layer(np.asarray(amask, dtype=np.uint8), vpal["trim"], material="steel", seed=seed + 37, outline_px=1))

        # Restrained cold-blue / crimson soul fissure crack cleaving the shattered cross
        fis = Image.new("RGBA", (W, H), (0, 0, 0, 0))
        fd_g = ImageDraw.Draw(fis)
        ar, ag, ab = vpal["accent"]
        pts_f = _poly([(26, -17), (34, -25), (41, -33)], MNT_OX, MNT_OY)
        fd_g.line(pts_f, fill=(ar, ag, ab, 195), width=2 * SS)
        fd_g.line(pts_f, fill=(215, 245, 252, 220), width=max(1, SS - 1))
        f_canvas = P.alpha_over(f_canvas, np.asarray(fis, dtype=np.uint8))

    else:
        # Mail / Cloth / Bone trim straps, feather bundles, or bone splints
        P.draw_tapered_limb(ad, _poly([(16, -20), (33, -24), (44, -18)], MNT_OX, MNT_OY), [1.9 * SS, 2.2 * SS, 1.8 * SS])
        if kind == "cloth":
            # Feather bundle / tassels hanging from shoulder strap
            for tx_o in (22, 28, 34):
                ad.polygon(_poly([(tx_o - 1.8, -23), (tx_o + 1.8, -23), (tx_o, -33)], MNT_OX, MNT_OY), fill=255)
        f_canvas = P.alpha_over(f_canvas, P.shade_gouache_layer(np.asarray(amask, dtype=np.uint8), vpal["trim"], material="bone" if kind == "bone" else "leather", seed=seed + 39, outline_px=1))

    back_1x = P.downsample_clean_1x(b_canvas, (MNT_W, MNT_H))
    front_1x = P.downsample_clean_1x(f_canvas, (MNT_W, MNT_H))

    if damaged:
        is_ud = kind in ("nether", "bone")
        back_1x = P.carve_battle_damage_cutouts(back_1x, undead=is_ud, airborne=airborne, seed=seed + 61)
        front_1x = P.carve_battle_damage_cutouts(front_1x, undead=is_ud, airborne=airborne, seed=seed + 63)

    return back_1x, front_1x


def build_gryphon_bardings(staged_dir: Path) -> Tuple[List[dict], dict]:
    """
    Build all 6 Gryphon bardings x 4 variants (`_gryphon` + base stems for the 4 new Gryphon-exclusive bardings,
    `_gryphon` stem for cross-family `feathered_caparison` & `bone_wyvern_barding`), 16 `70x70` icons,
    and `172x148` `(80,74)` camp preview barding PNGs!
    """
    entries: List[dict] = []
    samples: Dict[str, dict] = {}
    o_pt = (MNT_OX, MNT_OY)
    ic_dir = staged_dir / "gfx/ui/items/mounts/armor"
    ic_dir.mkdir(parents=True, exist_ok=True)
    prev_dir = staged_dir / "gfx/ui/mounts/preview"
    prev_dir.mkdir(parents=True, exist_ok=True)

    icon_count = 0
    for b_idx, bspec in enumerate(GRYPHON_BARDING_SPECS):
        aid = bspec["id"]
        kind = bspec["kind"]
        emit_ic = bspec["emit_icons"]
        v_silhouettes = []

        for vi, vpal in enumerate(bspec["variants"]):
            vtag = vpal["tag"]
            seed_b = 7100 + b_idx * 100  # Constant geometric seed across v0..v3 -> IoU >= 0.98!

            b_fold, f_fold = _paint_gryphon_barding_pair(kind, vpal, False, False, seed_b)
            b_fdmg, f_fdmg = _paint_gryphon_barding_pair(kind, vpal, False, True, seed_b)
            b_air, f_air = _paint_gryphon_barding_pair(kind, vpal, True, False, seed_b)
            b_admg, f_admg = _paint_gryphon_barding_pair(kind, vpal, True, True, seed_b)

            assert int(np.sum(f_fdmg[:, :, 3] >= 128)) < int(np.sum(f_fold[:, :, 3] >= 128))
            assert int(np.sum(f_admg[:, :, 3] >= 128)) < int(np.sum(f_air[:, :, 3] >= 128))

            merged_fold = P.alpha_over(b_fold, f_fold)
            v_silhouettes.append(merged_fold)

            stems = [f"{aid}_gryphon{vtag}"]
            if emit_ic:
                stems.append(f"{aid}{vtag}")

            for stem in stems:
                entries.extend([
                    P.trim_sprite_to_entry(b_fold.copy(), o_pt, f"pale_marmor_back_{stem}"),
                    P.trim_sprite_to_entry(f_fold.copy(), o_pt, f"pale_marmor_front_{stem}"),
                    P.trim_sprite_to_entry(b_fdmg.copy(), o_pt, f"pale_marmor_back_{stem}_damaged"),
                    P.trim_sprite_to_entry(f_fdmg.copy(), o_pt, f"pale_marmor_front_{stem}_damaged"),
                    P.trim_sprite_to_entry(b_air.copy(), o_pt, f"pale_marmor_back_{stem}_air"),
                    P.trim_sprite_to_entry(f_air.copy(), o_pt, f"pale_marmor_front_{stem}_air"),
                    P.trim_sprite_to_entry(b_admg.copy(), o_pt, f"pale_marmor_back_{stem}_damaged_air"),
                    P.trim_sprite_to_entry(f_admg.copy(), o_pt, f"pale_marmor_front_{stem}_damaged_air"),
                ])

            if emit_ic:
                ic70 = P.render_icon_70x70_from_bust(merged_fold, mirror_left=True, collar_badge=False)
                ic70.save(ic_dir / f"pale_marmor_{aid}{vtag}.png", optimize=True)
                ic70.save(ic_dir / f"pale_marmor_{aid}{vtag}_70x70.png", optimize=True)
                icon_count += 1

            for side, suf, arr_l in [
                ("back", "", b_fold),
                ("front", "", f_fold),
                ("back", "_damaged", b_fdmg),
                ("front", "_damaged", f_fdmg),
                ("back", "_air", b_air),
                ("front", "_air", f_air),
                ("back", "_damaged_air", b_admg),
                ("front", "_damaged_air", f_admg),
            ]:
                cell_im = crop_camp_cell(arr_l)
                assert P.audit_camp_cell_bounds(cell_im) == 0
                if vi == 0:
                    cell_im.save(prev_dir / f"{aid}_gryphon_{side}{suf}.png", optimize=True)
                cell_im.save(prev_dir / f"{aid}_gryphon_{side}{suf}_v{vi}.png", optimize=True)

            samples[f"{aid}_v{vi}"] = {
                "b_fold": b_fold, "f_fold": f_fold,
                "b_air": b_air, "f_air": f_air,
                "b_admg": b_admg, "f_admg": f_admg,
            }

        ious = [round(P.compute_mask_iou(v_silhouettes[0], v_silhouettes[k]), 4) for k in range(1, 4)]
        assert min(ious) >= 0.97, f"Barding {aid} variant IoU < 0.97: {ious}"

    assert icon_count == 16, f"Expected 16 new Gryphon barding 70x70 icons, got {icon_count}"
    return entries, samples
