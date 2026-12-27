"""
Phase P4-1 Raptor & Vulture Formal Art Generator (§3.2, §6.3, §8.1.4 C, D, M):
  A. 3 Solo Flyers x 4 Variants (wild_eagle, frost_eagle, bp_ash_vulture)
     -> pale_raptor_vulture_beasts.brush + 12 orientation icons + 12 pet icons
  B. 8 Flying Mounts x 4 Variants = 32 appearances:
     - raptor (6, sorted): bone_eagle, desert_eagle, frost_eagle_mount, golden_eagle, tamed_eagle, undead_eagle
     - vulture (2, sorted): ash_vulture, carrion_vulture
     -> pale_mounts_raptor_vulture.brush + pale_mounts_raptor_vulture_wrecks.brush
     + 32 mount 70x70 icons + 8 camp preview sheets (flight_raptor_v0..v3.png & flight_vulture_v0..v3.png)

Strictly isolated under mod_src/art/flight_p4_1/.
"""

from __future__ import annotations

import math
import sys
from pathlib import Path
from typing import Dict, List, Optional, Sequence, Tuple

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent / "flight_p3"))
import p3_painter as P  # noqa: E402

SS = 3

SOLO_W, SOLO_H = 184, 152
SOLO_OX, SOLO_OY = 92, 76

MNT_W, MNT_H = 184, 156
MNT_OX, MNT_OY = 92, 82

CAMP_CELL_W, CAMP_CELL_H = 172, 148
CAMP_OX, CAMP_OY = 80, 74
CAMP_COLS = 9

# Exact lexicographical order matching flight_ui.nut:2249 `arr.sort()`!
RAPTOR_SORTED_IDS = [
    "bone_eagle",
    "desert_eagle",
    "frost_eagle_mount",
    "golden_eagle",
    "tamed_eagle",
    "undead_eagle",
]

VULTURE_SORTED_IDS = [
    "ash_vulture",
    "carrion_vulture",
]


# ---------------------------------------------------------------------------
# 1. Variant Palettes (Strictly Locked to §8.1.4 C & D)
# ---------------------------------------------------------------------------

WILD_EAGLE_VARS = [
    {"tag": "",    "body": (136, 98, 54),  "wing": (98, 68, 38),  "neck": (158, 120, 72), "beak": (212, 168, 56), "eye": (232, 186, 42), "pat": "tawny"},
    {"tag": "_v1", "body": (122, 74, 42),  "wing": (88, 52, 30),  "neck": (206, 198, 182),"beak": (208, 162, 54), "eye": (228, 178, 44), "pat": "white_shoulder"},
    {"tag": "_v2", "body": (72, 52, 38),   "wing": (52, 38, 28),  "neck": (184, 146, 74), "beak": (214, 172, 58), "eye": (236, 190, 48), "pat": "gold_hackle"},
    {"tag": "_v3", "body": (166, 152, 126),"wing": (128, 116, 96),"neck": (186, 174, 148),"beak": (198, 158, 64), "eye": (224, 182, 52), "pat": "sand_barred"},
]

FROST_EAGLE_VARS = [
    {"tag": "",    "body": (182, 190, 198),"wing": (118, 128, 140),"neck": (208, 214, 220),"beak": (132, 148, 162),"eye": (164, 218, 236),"pat": "frost_rime"},
    {"tag": "_v1", "body": (138, 158, 178),"wing": (92, 112, 134), "neck": (186, 200, 214),"beak": (124, 140, 156),"eye": (152, 214, 238),"pat": "ice_slate"},
    {"tag": "_v2", "body": (216, 220, 224),"wing": (204, 210, 216),"neck": (226, 228, 232),"beak": (118, 126, 136),"eye": (176, 222, 240),"pat": "black_tips"},
    {"tag": "_v3", "body": (146, 150, 156),"wing": (108, 112, 118),"neck": (174, 178, 184),"beak": (128, 134, 142),"eye": (168, 212, 228),"pat": "smoke_barred"},
]

ASH_VULTURE_VARS = [
    {"tag": "",    "body": (76, 62, 50),   "wing": (58, 48, 38),  "neck": (154, 88, 78),  "beak": (168, 154, 132),"eye": (214, 146, 48), "pat": "sand_dusted"},
    {"tag": "_v1", "body": (104, 102, 100),"wing": (78, 76, 76),  "neck": (176, 64, 58),  "beak": (174, 160, 140),"eye": (220, 156, 46), "pat": "ash_crimson"},
    {"tag": "_v2", "body": (48, 46, 48),   "wing": (36, 34, 36),  "neck": (148, 82, 74),  "beak": (158, 148, 132),"eye": (218, 164, 52), "pat": "white_ruff"},
    {"tag": "_v3", "body": (108, 72, 52),  "wing": (82, 54, 40),  "neck": (162, 96, 78),  "beak": (166, 150, 126),"eye": (212, 148, 44), "pat": "rust_mottle"},
]

DESERT_EAGLE_VARS = [
    {"tag": "",    "body": (178, 146, 94), "wing": (136, 106, 64),"neck": (196, 166, 114),"beak": (212, 170, 62), "eye": (232, 184, 44), "pat": "tawny"},
    {"tag": "_v1", "body": (148, 82, 50),  "wing": (108, 56, 34), "neck": (172, 104, 66), "beak": (208, 164, 58), "eye": (228, 176, 42), "pat": "rust_mottle"},
    {"tag": "_v2", "body": (152, 126, 92), "wing": (116, 92, 64), "neck": (212, 204, 188),"beak": (204, 162, 60), "eye": (226, 182, 48), "pat": "white_shoulder"},
    {"tag": "_v3", "body": (154, 146, 130),"wing": (118, 110, 96),"neck": (176, 168, 152),"beak": (194, 156, 64), "eye": (220, 178, 52), "pat": "sand_barred"},
]

GOLDEN_EAGLE_VARS = [
    {"tag": "",    "body": (164, 116, 48), "wing": (118, 78, 30), "neck": (204, 158, 68), "beak": (222, 180, 62), "eye": (242, 198, 48), "pat": "gold_hackle"},
    {"tag": "_v1", "body": (146, 102, 38), "wing": (46, 42, 40),  "neck": (192, 144, 56), "beak": (218, 174, 58), "eye": (238, 192, 44), "pat": "tawny"},
    {"tag": "_v2", "body": (172, 128, 54), "wing": (128, 92, 38), "neck": (224, 218, 204),"beak": (220, 178, 64), "eye": (240, 196, 52), "pat": "white_shoulder"},
    {"tag": "_v3", "body": (168, 96, 44),  "wing": (124, 68, 32), "neck": (206, 138, 58), "beak": (216, 172, 58), "eye": (236, 188, 46), "pat": "sand_barred"},
]

UNDEAD_EAGLE_VARS = [
    {"tag": "",    "bone": (166, 158, 140),"wing": (84, 78, 70),  "glow": (96, 202, 212), "pat": "rot_grey"},
    {"tag": "_v1", "bone": (132, 110, 86), "wing": (72, 56, 44),  "glow": (102, 194, 206),"pat": "rot_brown"},
    {"tag": "_v2", "bone": (144, 152, 136),"wing": (64, 78, 66),  "glow": (104, 212, 186),"pat": "rot_moss"},
    {"tag": "_v3", "bone": (152, 148, 142),"wing": (42, 40, 42),  "glow": (94, 196, 214), "pat": "rot_black"},
]

BONE_EAGLE_VARS = [
    {"tag": "",    "bone": (196, 188, 166),"wing": (116, 108, 94),"glow": (102, 208, 220),"pat": "clean_bone"},
    {"tag": "_v1", "bone": (88, 80, 74),   "wing": (54, 48, 44),  "glow": (108, 198, 214),"pat": "char_cracks"},
    {"tag": "_v2", "bone": (176, 156, 114),"wing": (112, 98, 74), "glow": (98, 204, 196), "pat": "sand_bone"},
    {"tag": "_v3", "bone": (174, 192, 206),"wing": (104, 120, 134),"glow": (132, 224, 242),"pat": "frost_rime"},
]

ASH_MOUNT_VARS = [
    {"tag": "",    "bone": (62, 56, 54),   "wing": (46, 40, 38),  "glow": (224, 92, 44),  "pat": "ember_red"},
    {"tag": "_v1", "bone": (158, 152, 144),"wing": (86, 80, 74),  "glow": (238, 142, 48), "pat": "ember_orange"},
    {"tag": "_v2", "bone": (118, 86, 60),  "wing": (68, 52, 40),  "glow": (236, 182, 58), "pat": "ember_gold"},
    {"tag": "_v3", "bone": (42, 38, 42),   "wing": (32, 28, 32),  "glow": (196, 54, 58),  "pat": "ember_crimson"},
]


def _w2p(wx: float, wy: float, ox: int, oy: int) -> Tuple[float, float]:
    return ((ox + wx) * SS, (oy - wy) * SS)


def _poly(pts: Sequence[Tuple[float, float]], ox: int, oy: int) -> List[Tuple[float, float]]:
    return [_w2p(x, y, ox, oy) for x, y in pts]


def _bird_pattern_fn(pat: str):
    def fn(rgb: np.ndarray, ux: np.ndarray, uy: np.ndarray, mask: np.ndarray, seed: int) -> np.ndarray:
        out = rgb.copy()
        h, w, _ = out.shape
        n = P.fbm_noise(h, w, 10, seed + 207)
        if pat in ("sand_barred", "smoke_barred"):
            bars = np.sin(uy * 26.0 + ux * 5.0 + n * 1.4)
            sel = mask & (bars > 0.30)
            out[sel] *= 0.74
        elif pat == "white_shoulder":
            sh = mask & (uy < 0.42) & (ux > 0.25) & (ux < 0.75)
            out[sh] = out[sh] * 0.35 + np.array([218.0, 212.0, 198.0], dtype=np.float32) * 0.65
        elif pat == "black_tips":
            tips = mask & ((ux < 0.20) | (ux > 0.80) | (uy > 0.78))
            out[tips] *= 0.28
        elif pat == "frost_rime":
            rime = mask & ((uy < 0.34) | (n > 0.26))
            out[rime] = np.clip(out[rime] * 0.55 + np.array([224.0, 236.0, 244.0], dtype=np.float32) * 0.45, 0, 248)
        elif pat == "sand_dusted":
            dust = mask & (uy > 0.52) & (n > -0.05)
            out[dust] = out[dust] * 0.58 + np.array([158.0, 138, 102], dtype=np.float32) * 0.42
        elif pat == "rust_mottle":
            mot = mask & (n > 0.16)
            out[mot] *= np.array([1.14, 0.78, 0.68], dtype=np.float32)
        elif pat == "char_cracks":
            cr = mask & (np.abs(P.smooth_noise(h, w, 5, seed + 91)) < 0.08)
            out[cr] *= 0.48
        elif pat.startswith("ember_"):
            emb_map = {
                "ember_red": (214, 72, 38),
                "ember_orange": (236, 136, 44),
                "ember_gold": (232, 178, 54),
                "ember_crimson": (184, 46, 54),
            }
            ec = np.array(emb_map[pat], dtype=np.float32)
            rim = mask & ((ux > 0.76) | (uy > 0.74)) & (n > 0.02)
            out[rim] = out[rim] * 0.38 + ec * 0.62
        return out
    return fn


# ---------------------------------------------------------------------------
# 2. Avian Wing, Torso & Raptor/Vulture Head Gouache Painters
# ---------------------------------------------------------------------------

def _paint_feathered_wing(
    w_1x: int,
    h_1x: int,
    ox: int,
    oy: int,
    kind: str,       # "eagle" | "frost_eagle" | "golden_eagle" | "vulture" | "undead_eagle" | "bone_eagle" | "ash_vulture"
    airborne: bool,
    side: str,       # "back" | "front"
    pal: dict,
    seed: int,
) -> np.ndarray:
    """Paint layered primary/secondary flight-feathered avian wing (or skeletal bone-and-remnant-feather wing)."""
    W, H = w_1x * SS, h_1x * SS
    canvas = np.zeros((H, W, 4), dtype=np.uint8)
    s = 1.10 if kind in ("frost_eagle", "golden_eagle") else (0.98 if "vulture" in kind else 1.00)
    is_skel = kind in ("bone_eagle", "ash_vulture")
    is_undead = is_skel or kind == "undead_eagle"
    droop = -4.0 if "vulture" in kind and not airborne else 0.0

    # 1) Primary + secondary flight-feather fan silhouette (scalloped feather tips!)
    fmask = Image.new("L", (W, H), 0)
    fd = ImageDraw.Draw(fmask)
    if not airborne:
        if side == "back":
            poly = [
                (-12 * s, -10), (-26 * s, 10 * s + droop), (-48 * s, -6 + droop),
                (-44 * s, -18), (-38 * s, -28), (-24 * s, -26),
            ]
        else:
            # Sweeps down-right across flank, leaving rider torso & face 100% unobstructed!
            poly = [
                (8, -10), (26 * s, 4 * s + droop), (58 * s, -14 + droop),
                (52 * s, -24), (54 * s, -32), (42 * s, -40), (26 * s, -42), (10, -34),
            ]
    else:
        if side == "back":
            poly = [
                (-10, -6), (-36 * s, 18 * s), (-74 * s, 26 * s), (-68 * s, 16 * s),
                (-72 * s, 8 * s), (-60 * s, 0), (-56 * s, -8 * s), (-36 * s, -16 * s), (-16, -18),
            ]
        else:
            poly = [
                (14, -10), (40 * s, 14 * s), (78 * s, 26 * s), (72 * s, 17 * s),
                (76 * s, 9 * s), (64 * s, 0), (58 * s, -9 * s), (40 * s, -18 * s), (18, -24),
            ]

    if is_skel:
        # Sparse ragged primary feathers hanging from wing bone!
        pts_p = _poly(poly, ox, oy)
        cx_p, cy_p = pts_p[1]
        for ti in range(2, len(pts_p) - 1):
            tx, ty = pts_p[ti]
            nx, ny = pts_p[ti + 1]
            fd.polygon([cx_p, cy_p, tx, ty, (tx + nx) * 0.5, (ty + ny) * 0.5], fill=255 if ti % 2 == 0 else 180)
    else:
        fd.polygon(_poly(poly, ox, oy), fill=255)
        if kind == "undead_eagle":
            # Missing feather gaps in molting undead eagle wing
            for gx, gy in ([(-44 * s, 6 * s), (-32 * s, -4 * s)] if side == "back" else [(48 * s, 4 * s), (36 * s, -8 * s)]):
                px, py = _w2p(gx, gy, ox, oy)
                fd.ellipse([px - 4 * SS, py - 2.5 * SS, px + 4 * SS, py + 2.5 * SS], fill=0)

    wing_rgb = pal["wing"]
    canvas = P.alpha_over(
        canvas,
        P.shade_gouache_layer(
            np.asarray(fmask, dtype=np.uint8),
            wing_rgb,
            material="fur",
            seed=seed + 13,
            outline_px=2,
            pattern_fn=_bird_pattern_fn(pal["pat"]),
        ),
    )

    # 2) Upper wing-coverts mantle (living) or exposed avian humerus/ulna/metacarpal wing bones (undead)
    cmask = Image.new("L", (W, H), 0)
    cd = ImageDraw.Draw(cmask)
    if not airborne:
        arm_pts = [(-12 * s, -8), (-25 * s, 9 * s + droop), (-42 * s, -6 + droop)] if side == "back" else [(8, -10), (26 * s, 4 * s + droop), (50 * s, -12 + droop)]
    else:
        arm_pts = [(-10, -6), (-36 * s, 18 * s), (-68 * s, 23 * s)] if side == "back" else [(14, -10), (40 * s, 14 * s), (72 * s, 23 * s)]

    P.draw_tapered_limb(cd, _poly(arm_pts, ox, oy), [4.5 * SS, 3.6 * SS, 1.8 * SS] if not is_skel else [3.4 * SS, 2.8 * SS, 1.4 * SS])
    cov_rgb = pal["bone"] if is_undead else pal["body"]
    canvas = P.alpha_over(
        canvas,
        P.shade_gouache_layer(
            np.asarray(cmask, dtype=np.uint8),
            cov_rgb,
            material="bone" if is_undead else "fur",
            seed=seed + 29,
            outline_px=2,
            pattern_fn=_bird_pattern_fn(pal["pat"]),
        ),
    )
    return canvas


def _paint_bird_torso_and_head(
    w_1x: int,
    h_1x: int,
    ox: int,
    oy: int,
    kind: str,
    pal: dict,
    seed: int,
    airborne: bool,
    for_mount: bool,
    gear: str = "none",  # "none" | "hood" | "desert_tassel" | "frost_fur" | "brass_brow" | "vulture_wrap"
) -> Tuple[np.ndarray, np.ndarray, np.ndarray]:
    """Return (chest_hi, saddle_tail_hi, neck_head_hi) at SSx."""
    W, H = w_1x * SS, h_1x * SS
    is_vulture = "vulture" in kind
    is_skel = kind in ("bone_eagle", "ash_vulture")
    is_undead = is_skel or kind == "undead_eagle"
    sc = 1.12 if kind in ("frost_eagle", "golden_eagle") else 0.96

    # 1) Broad avian keel/breast pedestal bust
    cmask = Image.new("L", (W, H), 0)
    cd = ImageDraw.Draw(cmask)
    bot_y = -58 if for_mount else -50
    chest_poly = [
        (-38 * sc, bot_y), (-37 * sc, -22), (-26 * sc, -3),
        (-4 * sc, 2 if not for_mount else -2), (22 * sc, -3 if not for_mount else -6),
        (35 * sc, -22), (36 * sc, bot_y),
    ]
    cd.polygon(_poly(chest_poly, ox, oy), fill=255)
    body_rgb = pal["bone"] if is_undead else pal["body"]
    chest_hi = P.shade_gouache_layer(
        np.asarray(cmask, dtype=np.uint8),
        body_rgb,
        material="bone" if is_undead else "fur",
        seed=seed + 37,
        outline_px=2,
        pattern_fn=_bird_pattern_fn(pal["pat"]),
    )

    if is_undead:
        # Exposed avian sternum keel & dark rib hollows
        rmask = Image.new("L", (W, H), 0)
        rd = ImageDraw.Draw(rmask)
        for ri in range(4):
            ry = -12 - ri * 6.5
            P.draw_tapered_limb(rd, _poly([(-26 * sc, ry + 1), (-8 * sc, ry - 2), (8 * sc, ry)], ox, oy), [1.7 * SS, 2.0 * SS, 1.4 * SS])
        rib_h = P.shade_gouache_layer(np.asarray(rmask, dtype=np.uint8), (32, 26, 22), material="bone", seed=seed + 41, ink_outline=False)
        rib_h[:, :, 3] = np.minimum(rib_h[:, :, 3], np.asarray(cmask, dtype=np.uint8))
        chest_hi = P.alpha_over(chest_hi, rib_h)

    # 2) Saddle hollow & fanned avian tail feathers behind right hip
    mid_hi = np.zeros((H, W, 4), dtype=np.uint8)
    tmask = Image.new("L", (W, H), 0)
    td = ImageDraw.Draw(tmask)
    tail_fan = [(16, -16), (44 * sc, -8), (52 * sc, -18), (46 * sc, -30), (20, -28)]
    td.polygon(_poly(tail_fan, ox, oy), fill=255)
    mid_hi = P.alpha_over(
        mid_hi,
        P.shade_gouache_layer(np.asarray(tmask, dtype=np.uint8), pal["wing"], material="fur", seed=seed + 47, outline_px=2, pattern_fn=_bird_pattern_fn(pal["pat"])),
    )
    if for_mount:
        pmask = Image.new("L", (W, H), 0)
        ImageDraw.Draw(pmask).polygon(_poly([(-13, -4), (1, 1), (15, -4), (13, -15), (-11, -14)], ox, oy), fill=255)
        mid_hi = P.alpha_over(mid_hi, P.shade_gouache_layer(np.asarray(pmask, dtype=np.uint8), (82, 62, 44), material="hide", seed=seed + 51, outline_px=2))

    # 3) Forward-left neck, ruff, & hooked raptor/vulture head (kept strictly clear of rider face X=[-34..+26], Y>=+8!)
    head_hi = np.zeros((H, W, 4), dtype=np.uint8)
    ay = -1.5 if airborne else 0.0

    # Fluffy neck ruff (frost_eagle / white_ruff vulture / fur collar)
    nmask = Image.new("L", (W, H), 0)
    nd = ImageDraw.Draw(nmask)
    if is_vulture:
        # Hunched low scavenger S-neck!
        neck_pts = [(-18, -17), (-33, -14 + ay), (-45, -4 + ay)]
        neck_r = [9.5 * SS, 7.2 * SS, 6.4 * SS]
        hx, hy = -47.0, -2.5 + ay
    else:
        r_mult = 1.22 if kind == "frost_eagle" else 1.0
        neck_pts = [(-18, -16), (-32, -8 + ay), (-44, 1 + ay)]
        neck_r = [11.2 * r_mult * SS, 9.6 * r_mult * SS, 8.2 * SS]
        hx, hy = -46.0, 2.5 + ay

    P.draw_tapered_limb(nd, _poly(neck_pts, ox, oy), neck_r)
    neck_rgb = pal["bone"] if is_undead else pal["neck"]
    neck_mat = "bone" if is_undead else ("hide" if is_vulture else "fur")
    head_hi = P.alpha_over(head_hi, P.shade_gouache_layer(np.asarray(nmask, dtype=np.uint8), neck_rgb, material=neck_mat, seed=seed + 59, outline_px=2))

    # Vulture downy neck collar ruff at base of bare neck
    if is_vulture and not is_skel:
        rf_mask = Image.new("L", (W, H), 0)
        ImageDraw.Draw(rf_mask).polygon(_poly([(-16, -8), (-28, -6 + ay), (-30, -22 + ay), (-16, -24)], ox, oy), fill=255)
        rf_rgb = (212, 208, 198) if pal["pat"] == "white_ruff" else pal["body"]
        head_hi = P.alpha_over(head_hi, P.shade_gouache_layer(np.asarray(rf_mask, dtype=np.uint8), rf_rgb, material="fur", seed=seed + 61, outline_px=2))

    # Mount-specific neck adornments (§8.1.4 D)
    if gear == "desert_tassel":
        gmask = Image.new("L", (W, H), 0)
        gd = ImageDraw.Draw(gmask)
        P.draw_tapered_limb(gd, _poly([(-34, -4 + ay), (-26, -16 + ay)], ox, oy), [2.0 * SS, 2.0 * SS])
        # Red-brown nomad tassels + brass ring
        for tx_d in (-33, -29, -25):
            gd.polygon(_poly([(tx_d - 1.5, -14 + ay), (tx_d + 1.5, -14 + ay), (tx_d, -24 + ay)], ox, oy), fill=255)
        head_hi = P.alpha_over(head_hi, P.shade_gouache_layer(np.asarray(gmask, dtype=np.uint8), (156, 54, 38), material="hide", seed=seed + 63, outline_px=1))
    elif gear == "frost_fur":
        gmask = Image.new("L", (W, H), 0)
        ImageDraw.Draw(gmask).polygon(_poly([(-38, -2 + ay), (-24, -4 + ay), (-26, -19 + ay), (-40, -16 + ay)], ox, oy), fill=255)
        head_hi = P.alpha_over(head_hi, P.shade_gouache_layer(np.asarray(gmask, dtype=np.uint8), (94, 74, 56), material="fur", seed=seed + 65, outline_px=2))
    elif gear == "vulture_wrap":
        gmask = Image.new("L", (W, H), 0)
        P.draw_tapered_limb(ImageDraw.Draw(gmask), _poly([(-40, -7 + ay), (-32, -13 + ay), (-25, -17 + ay)], ox, oy), [3.4 * SS, 3.6 * SS, 3.4 * SS])
        head_hi = P.alpha_over(head_hi, P.shade_gouache_layer(np.asarray(gmask, dtype=np.uint8), (146, 134, 110), material="hide", seed=seed + 67, outline_px=1))

    # Cranium + fierce high brow ridge
    hmask = Image.new("L", (W, H), 0)
    hd = ImageDraw.Draw(hmask)
    cran_poly = [
        (hx + 6, hy - 5), (hx + 4, hy + 7.5), (hx - 9, hy + 8.0),
        (hx - 14, hy + 2.5), (hx - 12, hy - 5.5),
    ]
    hd.polygon(_poly(cran_poly, ox, oy), fill=255)
    head_hi = P.alpha_over(head_hi, P.shade_gouache_layer(np.asarray(hmask, dtype=np.uint8), neck_rgb, material=neck_mat, seed=seed + 71, outline_px=2))

    # Sharp hooked raptorial beak
    bmask = Image.new("L", (W, H), 0)
    bd = ImageDraw.Draw(bmask)
    beak_poly = [
        (hx - 11, hy + 4.5), (hx - 21, hy + 1.5), (hx - 23.5, hy - 5.5),
        (hx - 19, hy - 2.5), (hx - 11, hy - 4.0),
    ]
    bd.polygon(_poly(beak_poly, ox, oy), fill=255)
    beak_rgb = pal["bone"] if is_undead else pal["beak"]
    head_hi = P.alpha_over(head_hi, P.shade_gouache_layer(np.asarray(bmask, dtype=np.uint8), beak_rgb, material="bone", seed=seed + 73, outline_px=2))

    # Falconer leather hood pushed up onto forehead (`tamed_eagle`) or polished brass brow-guard (`golden_eagle`)
    if gear == "hood":
        kmask = Image.new("L", (W, H), 0)
        ImageDraw.Draw(kmask).polygon(_poly([(hx - 10, hy + 5), (hx - 2, hy + 10.5), (hx + 5, hy + 7), (hx + 3, hy + 2)], ox, oy), fill=255)
        head_hi = P.alpha_over(head_hi, P.shade_gouache_layer(np.asarray(kmask, dtype=np.uint8), (98, 66, 42), material="hide", seed=seed + 77, outline_px=2))
    elif gear == "brass_brow":
        kmask = Image.new("L", (W, H), 0)
        ImageDraw.Draw(kmask).polygon(_poly([(hx - 13, hy + 4), (hx - 4, hy + 9.5), (hx + 4, hy + 6.5), (hx - 3, hy + 1.5)], ox, oy), fill=255)
        head_hi = P.alpha_over(head_hi, P.shade_gouache_layer(np.asarray(kmask, dtype=np.uint8), (196, 156, 66), material="iron", seed=seed + 79, outline_px=2))

    # Raptor golden eye / cold-cyan undead spark / smoldering ember eye
    eye_im = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    ed = ImageDraw.Draw(eye_im)
    ex, ey = _w2p(hx - 6.5, hy + 1.8, ox, oy)
    ed.ellipse([ex - 2.6 * SS, ey - 1.9 * SS, ex + 2.6 * SS, ey + 1.9 * SS], fill=(22, 18, 15, 255))
    ec = pal["glow"] if is_undead else pal["eye"]
    ed.ellipse([ex - 1.8 * SS, ey - 1.3 * SS, ex + 1.8 * SS, ey + 1.3 * SS], fill=(*ec, 245))
    if not is_undead:
        ed.ellipse([ex - 0.8 * SS, ey - 0.8 * SS, ex + 0.6 * SS, ey + 0.8 * SS], fill=(18, 14, 12, 255))
    head_hi = P.alpha_composite_np(head_hi, np.asarray(eye_im, dtype=np.uint8)) if hasattr(P, "alpha_composite_np") else P.alpha_over(head_hi, np.asarray(eye_im, dtype=np.uint8))

    return chest_hi, mid_hi, head_hi


def _paint_bird_corpse(kind: str, pal: dict, seed: int, is_wreck: bool = False) -> Tuple[np.ndarray, Optional[np.ndarray]]:
    cw, ch = 172, 122
    ox, oy = 86, 61
    W, H = cw * SS, ch * SS
    canvas = np.zeros((H, W, 4), dtype=np.uint8)
    is_undead = kind in ("undead_eagle", "bone_eagle", "ash_vulture")
    body_rgb = pal["bone"] if is_undead else pal["body"]

    if not is_wreck and not is_undead:
        bm = Image.new("L", (W, H), 0)
        p0, p1 = _w2p(-38, 14, ox, oy), _w2p(36, -22, ox, oy)
        ImageDraw.Draw(bm).ellipse([p0[0], p0[1], p1[0], p1[1]], fill=185)
        canvas = P.alpha_over(canvas, P.shade_gouache_layer(np.asarray(bm, dtype=np.uint8), (78, 18, 16), material="hide", seed=seed + 5, ink_outline=False))

    wm = Image.new("L", (W, H), 0)
    wd = ImageDraw.Draw(wm)
    wd.polygon(_poly([(-14, 4), (-44, 28), (-62, 14), (-36, -4)], ox, oy), fill=255)
    wd.polygon(_poly([(4, -4), (42, 24), (64, 8), (36, -18)], ox, oy), fill=255)
    canvas = P.alpha_over(canvas, P.shade_gouache_layer(np.asarray(wm, dtype=np.uint8), pal["wing"], material="fur", seed=seed + 11, outline_px=2, pattern_fn=_bird_pattern_fn(pal["pat"])))

    tm = Image.new("L", (W, H), 0)
    td = ImageDraw.Draw(tm)
    P.draw_tapered_limb(td, _poly([(-28, -4), (-4, 2), (24, -8), (44, -16)], ox, oy), [11 * SS, 13 * SS, 9 * SS, 5 * SS])
    if is_wreck:
        P.draw_tapered_limb(td, _poly([(-26, -4), (-48, -12)], ox, oy), [7.5 * SS, 4.5 * SS])
    canvas = P.alpha_over(canvas, P.shade_gouache_layer(np.asarray(tm, dtype=np.uint8), body_rgb, material="bone" if is_undead else "fur", seed=seed + 17, outline_px=2))
    corpse_1x = P.downsample_clean_1x(canvas, (cw, ch))
    if is_wreck:
        return corpse_1x, None

    hcanvas = np.zeros((H, W, 4), dtype=np.uint8)
    hm = Image.new("L", (W, H), 0)
    ImageDraw.Draw(hm).polygon(_poly([(-38, -6), (-56, -9), (-60, -16), (-40, -17)], ox, oy), fill=255)
    hcanvas = P.alpha_over(hcanvas, P.shade_gouache_layer(np.asarray(hm, dtype=np.uint8), pal["beak"] if not is_undead else body_rgb, material="bone", seed=seed + 23, outline_px=2))
    return corpse_1x, P.downsample_clean_1x(hcanvas, (cw, ch))


def _render_icon_70(rgba_1x: np.ndarray, badge: bool = False) -> Image.Image:
    ys, xs = np.where(rgba_1x[:, :, 3] > 16)
    crop = rgba_1x[max(0, int(ys.min()) - 1) : int(ys.max()) + 2, max(0, int(xs.min()) - 1) : int(xs.max()) + 2]
    ch, cw, _ = crop.shape
    sc = min(64.0 / max(1, cw), 62.0 / max(1, ch))
    tw, th = max(4, int(round(cw * sc))), max(4, int(round(ch * sc)))
    sm = P.downsample_clean_1x(crop, (tw, th))
    out = Image.new("RGBA", (70, 70), (0, 0, 0, 0))
    out.paste(Image.fromarray(sm, mode="RGBA"), ((70 - tw) // 2, (70 - th) // 2 + 1))
    if badge:
        bd = ImageDraw.Draw(out)
        bd.ellipse([50, 50, 65, 65], fill=(64, 46, 30, 235), outline=(28, 20, 14, 255), width=2)
        bd.ellipse([54, 54, 61, 61], outline=(182, 156, 102, 245), width=2)
    return out


def _crop_camp_cell(rgba_mnt: np.ndarray) -> Image.Image:
    cell = Image.new("RGBA", (CAMP_CELL_W, CAMP_CELL_H), (0, 0, 0, 0))
    cell.paste(Image.fromarray(rgba_mnt, mode="RGBA"), (CAMP_OX - MNT_OX, CAMP_OY - MNT_OY))
    return cell


def _paint_injury_overlay(rgba_ref: np.ndarray, undead: bool, seed: int) -> np.ndarray:
    h, w, _ = rgba_ref.shape
    interior = rgba_ref[:, :, 3] >= 200
    mask_in = np.asarray(Image.fromarray((interior.astype(np.uint8) * 255), mode="L").filter(ImageFilter.MinFilter(size=5)), dtype=np.float32) / 255.0
    ov = Image.new("RGBA", (w * 2, h * 2), (0, 0, 0, 0))
    d = ImageDraw.Draw(ov)
    ys, xs = np.where(interior)
    if len(ys) > 20:
        cx, cy = int(np.median(xs)) * 2, int(np.median(ys)) * 2
        co = (54, 42, 32, 190) if undead else (76, 18, 16, 195)
        ci = (22, 16, 12, 240) if undead else (126, 22, 18, 240)
        for dx0, dy0, dx1, dy1, wd in [(-24, -16, 16, 14, 6), (-10, 6, 22, 22, 5)]:
            d.line([(cx + dx0, cy + dy0), (cx + dx1, cy + dy1)], fill=co, width=wd + 3)
            d.line([(cx + dx0, cy + dy0), (cx + dx1, cy + dy1)], fill=ci, width=wd)
    sm = np.array(ov.resize((w, h), Image.Resampling.LANCZOS), dtype=np.float32, copy=True)
    sm[:, :, 3] *= mask_in
    sm[sm[:, :, 3] < 14.0, 3] = 0.0
    return np.clip(np.round(sm), 0, 255).astype(np.uint8)


# ---------------------------------------------------------------------------
# 3. Build Solo Flyers (3 x 4) & Flying Mounts (8 x 4)
# ---------------------------------------------------------------------------

def build_solo_raptors_vultures(staged_dir: Path) -> dict:
    entries: List[dict] = []
    orient_entries: List[dict] = []
    audit: Dict[str, dict] = {}
    samples: Dict[str, np.ndarray] = {}

    van_arr_im, van_arr_meta = P.load_vanilla_sprite("bust_body_01_dead_arrows")
    van_jav_im, van_jav_meta = P.load_vanilla_sprite("bust_body_01_dead_javelin")

    specs = [
        ("wild_eagle", "eagle", WILD_EAGLE_VARS),
        ("frost_eagle", "frost_eagle", FROST_EAGLE_VARS),
        ("bp_ash_vulture", "vulture", ASH_VULTURE_VARS),
    ]

    for sp_i, (sp_id, kind, vars_list) in enumerate(specs):
        fold_list, air_list = [], []
        seed_b = 5100 + sp_i * 200
        rx_ped = 43.0 if kind == "frost_eagle" else 39.0

        for vi, pal in enumerate(vars_list):
            sfx = pal["tag"]
            wb = _paint_feathered_wing(SOLO_W, SOLO_H, SOLO_OX, SOLO_OY, kind, False, "back", pal, seed_b + vi)
            wf = _paint_feathered_wing(SOLO_W, SOLO_H, SOLO_OX, SOLO_OY, kind, False, "front", pal, seed_b + 30 + vi)
            ch_hi, mid_hi, hd_hi = _paint_bird_torso_and_head(SOLO_W, SOLO_H, SOLO_OX, SOLO_OY, kind, pal, seed_b + vi, False, False)

            comp_f = wb
            for lyr in (ch_hi, mid_hi, hd_hi, wf):
                comp_f = P.alpha_over(comp_f, lyr)
            fold_1x = P.apply_pedestal_arc_clip(P.downsample_clean_1x(comp_f, (SOLO_W, SOLO_H)), (SOLO_OX, SOLO_OY), arc_bottom_y=-44.0, arc_rx=rx_ped, arc_ry=13.5)
            fold_wd = P.carve_wing_injury_damage(fold_1x, undead=False, airborne=False, seed=seed_b + vi)
            fold_list.append(fold_1x)

            awb = _paint_feathered_wing(SOLO_W, SOLO_H, SOLO_OX, SOLO_OY, kind, True, "back", pal, seed_b + 10 + vi)
            awf = _paint_feathered_wing(SOLO_W, SOLO_H, SOLO_OX, SOLO_OY, kind, True, "front", pal, seed_b + 40 + vi)
            _, _, ahd_hi = _paint_bird_torso_and_head(SOLO_W, SOLO_H, SOLO_OX, SOLO_OY, kind, pal, seed_b + 10 + vi, True, False)
            comp_a = awb
            for lyr in (ch_hi, mid_hi, ahd_hi, awf):
                comp_a = P.alpha_over(comp_a, lyr)
            air_1x = P.apply_pedestal_arc_clip(P.downsample_clean_1x(comp_a, (SOLO_W, SOLO_H)), (SOLO_OX, SOLO_OY), arc_bottom_y=-44.0, arc_rx=rx_ped, arc_ry=13.5)
            air_wd = P.carve_wing_injury_damage(air_1x, undead=False, airborne=True, seed=seed_b + 60 + vi)
            air_list.append(air_1x)

            corpse_1x, dhead_1x = _paint_bird_corpse(kind, pal, seed_b + vi, is_wreck=False)
            b_root = f"bust_{sp_id}{sfx}"
            e_fold = P.trim_sprite_to_entry(fold_1x, (SOLO_OX, SOLO_OY), b_root)
            e_air = P.trim_sprite_to_entry(air_1x, (SOLO_OX, SOLO_OY), f"{b_root}_air")
            entries.extend([
                e_fold,
                e_air,
                P.trim_sprite_to_entry(fold_wd, (SOLO_OX, SOLO_OY), f"{b_root}_wingdmg"),
                P.trim_sprite_to_entry(air_wd, (SOLO_OX, SOLO_OY), f"{b_root}_air_wingdmg"),
                P.trim_sprite_to_entry(corpse_1x, (86, 61), f"{b_root}_dead"),
                P.trim_sprite_to_entry(dhead_1x, (86, 61), f"{b_root}_dead_head"),
                {"name": f"{b_root}_dead_arrows", "img": van_arr_im.copy(), "rgba": np.array(van_arr_im, dtype=np.uint8, copy=True), "canvas": (172, 122), "xy": tuple(van_arr_meta["xy"])},
                {"name": f"{b_root}_dead_javelin", "img": van_jav_im.copy(), "rgba": np.array(van_jav_im, dtype=np.uint8, copy=True), "canvas": (172, 122), "xy": tuple(van_jav_meta["xy"])},
            ])

            or70 = _render_icon_70(air_1x, badge=False)
            op = staged_dir / "gfx/ui/orientation" / f"{sp_id}{sfx}_orientation.png"
            op.parent.mkdir(parents=True, exist_ok=True)
            or70.save(op, optimize=True)
            or46 = or70.resize((46, 46), Image.Resampling.LANCZOS)
            orient_entries.append({"name": f"{sp_id}{sfx}_orientation", "img": or46, "rgba": np.array(or46, dtype=np.uint8, copy=True), "canvas": (46, 46), "xy": (-23.0, 23.0, -23.0, 23.0)})

            pet70 = _render_icon_70(fold_1x, badge=True)
            pp = staged_dir / "gfx/ui/items/accessory/companions" / f"pale_pet_{sp_id}{sfx}_70x70.png"
            pp.parent.mkdir(parents=True, exist_ok=True)
            pet70.save(pp, optimize=True)

            ped = P.audit_pedestal_fit(fold_1x, (SOLO_OX, SOLO_OY), arc_bottom_y=-44.0, arc_rx=rx_ped, arc_ry=13.5)
            assert ped["tilt_deg"] <= 0.5 and ped["mean_dy"] <= 0.7 and ped["miss"] == 0, f"Solo pedestal fail {b_root}: {ped}"
            audit[b_root] = {"pedestal": ped, "grounded_top_y": e_fold["xy"][3], "air_top_y": e_air["xy"][3]}
            samples[f"{sp_id}_v{vi}_fold"] = fold_1x
            samples[f"{sp_id}_v{vi}_air"] = air_1x
            samples[f"{sp_id}_v{vi}_wd"] = air_wd
            samples[f"{sp_id}_v{vi}_dead"] = corpse_1x

        ious = [round(P.compute_mask_iou(fold_list[0], fold_list[k]), 4) for k in range(1, 4)]
        assert min(ious) >= 0.97, f"{sp_id} IoU < 0.97: {ious}"
        audit[f"{sp_id}_ious"] = ious

        entries.append(P.trim_sprite_to_entry(_paint_injury_overlay(fold_list[0], False, seed_b + 77), (SOLO_OX, SOLO_OY), f"bust_{sp_id}_injured"))
        entries.append(P.trim_sprite_to_entry(_paint_injury_overlay(air_list[0], False, seed_b + 88), (SOLO_OX, SOLO_OY), f"bust_{sp_id}_air_injured"))
        bp = Image.new("RGBA", (92, 52), (0, 0, 0, 0))
        ImageDraw.Draw(bp).ellipse([10, 12, 82, 42], fill=(82, 16, 14, 215))
        entries.append({"name": f"bust_{sp_id}_head_bloodpool", "img": bp, "rgba": np.array(bp, dtype=np.uint8, copy=True), "canvas": (172, 122), "xy": (-46.0, 46.0, -52.0, 0.0)})

    pack = P.pack_brush_v17(
        entries,
        staged_dir / "brushes/pale_raptor_vulture_beasts.brush",
        staged_dir / "gfx/pale_raptor_vulture_beasts.png",
        "gfx/pale_raptor_vulture_beasts.png",
        category_byte=1,
    )
    return {"brush_info": pack, "orient_entries": orient_entries, "audit": audit, "samples": samples}


def build_raptor_vulture_mounts(staged_dir: Path) -> dict:
    mount_defs = {
        "bone_eagle":        {"fam": "raptor",  "kind": "bone_eagle",   "undead": True,  "gear": "none",          "vars": BONE_EAGLE_VARS},
        "desert_eagle":      {"fam": "raptor",  "kind": "eagle",        "undead": False, "gear": "desert_tassel", "vars": DESERT_EAGLE_VARS},
        "frost_eagle_mount": {"fam": "raptor",  "kind": "frost_eagle",  "undead": False, "gear": "frost_fur",     "vars": FROST_EAGLE_VARS},
        "golden_eagle":      {"fam": "raptor",  "kind": "golden_eagle", "undead": False, "gear": "brass_brow",    "vars": GOLDEN_EAGLE_VARS},
        "tamed_eagle":       {"fam": "raptor",  "kind": "eagle",        "undead": False, "gear": "hood",          "vars": WILD_EAGLE_VARS},
        "undead_eagle":      {"fam": "raptor",  "kind": "undead_eagle", "undead": True,  "gear": "none",          "vars": UNDEAD_EAGLE_VARS},
        "ash_vulture":       {"fam": "vulture", "kind": "ash_vulture",  "undead": True,  "gear": "none",          "vars": ASH_MOUNT_VARS},
        "carrion_vulture":   {"fam": "vulture", "kind": "vulture",      "undead": False, "gear": "vulture_wrap",  "vars": ASH_VULTURE_VARS},
    }

    mount_entries: List[dict] = []
    wreck_entries: List[dict] = []
    audit: Dict[str, dict] = {}
    samples: Dict[str, dict] = {}
    preview_cells: Dict[Tuple[str, int, str, int], Image.Image] = {}

    # Verify 0.0% rider face overlap against human/skeleton head seated at [-2, 22]
    hum_head_im, hum_head_meta = P.load_vanilla_sprite("bust_head_01")
    hum_head_np = np.asarray(hum_head_im, dtype=np.uint8)
    face_mask = np.zeros((MNT_H, MNT_W), dtype=bool)
    hl, hr, hb, ht = hum_head_meta["xy"]
    hx0, hy0 = int(round(MNT_OX - 2 + hl)), int(round(MNT_OY - (22 + ht)))
    for py in range(hum_head_np.shape[0]):
        for px in range(hum_head_np.shape[1]):
            ty, tx = hy0 + py, hx0 + px
            if 0 <= ty < MNT_H and 0 <= tx < MNT_W and hum_head_np[py, px, 3] >= 128:
                face_mask[ty, tx] = True
    face_px = max(1, int(np.sum(face_mask)))

    all_ordered = RAPTOR_SORTED_IDS + VULTURE_SORTED_IDS
    o_pt = (MNT_OX, MNT_OY)

    for m_i, mid in enumerate(all_ordered):
        md = mount_defs[mid]
        fam = md["fam"]
        kind = md["kind"]
        is_undead = md["undead"]
        gear = md["gear"]
        rx_ped = 46.0 if kind in ("frost_eagle", "golden_eagle") else 42.0
        seed_b = 6100 + m_i * 100

        v_comps = []
        first_fold, first_air = None, None
        for vi, pal in enumerate(md["vars"]):
            sfx = pal["tag"]
            ch_hi, mid_hi, hd_hi = _paint_bird_torso_and_head(MNT_W, MNT_H, MNT_OX, MNT_OY, kind, pal, seed_b + vi, False, True, gear=gear)
            _, _, ahd_hi = _paint_bird_torso_and_head(MNT_W, MNT_H, MNT_OX, MNT_OY, kind, pal, seed_b + 5 + vi, True, True, gear=gear)
            saddle_1x = P.downsample_clean_1x(mid_hi, (MNT_W, MNT_H))

            wb = _paint_feathered_wing(MNT_W, MNT_H, MNT_OX, MNT_OY, kind, False, "back", pal, seed_b + vi)
            wf = _paint_feathered_wing(MNT_W, MNT_H, MNT_OX, MNT_OY, kind, False, "front", pal, seed_b + 20 + vi)
            back_1x = P.apply_pedestal_arc_clip(P.downsample_clean_1x(P.alpha_over(wb, ch_hi), (MNT_W, MNT_H)), o_pt, arc_bottom_y=-52.0, arc_rx=rx_ped, arc_ry=14.5)
            front_1x = P.apply_pedestal_arc_clip(P.downsample_clean_1x(P.alpha_over(wf, hd_hi), (MNT_W, MNT_H)), o_pt, arc_bottom_y=-52.0, arc_rx=rx_ped, arc_ry=14.5)

            tkm = Image.new("L", (MNT_W * SS, MNT_H * SS), 0)
            P.draw_tapered_limb(ImageDraw.Draw(tkm), _poly([(-48, -2), (-24, 1), (-3, 9)], MNT_OX, MNT_OY), [1.4 * SS, 1.3 * SS, 1.2 * SS])
            tack_1x = P.downsample_clean_1x(P.shade_gouache_layer(np.asarray(tkm, dtype=np.uint8), (114, 84, 54), material="hide", seed=seed_b + 91, outline_px=1), (MNT_W, MNT_H))

            back_wd = P.carve_wing_injury_damage(back_1x, undead=is_undead, airborne=False, seed=seed_b + vi)
            front_wd = P.carve_wing_injury_damage(front_1x, undead=is_undead, airborne=False, seed=seed_b + 15 + vi)

            awb = _paint_feathered_wing(MNT_W, MNT_H, MNT_OX, MNT_OY, kind, True, "back", pal, seed_b + 5 + vi)
            awf = _paint_feathered_wing(MNT_W, MNT_H, MNT_OX, MNT_OY, kind, True, "front", pal, seed_b + 25 + vi)
            aback_1x = P.apply_pedestal_arc_clip(P.downsample_clean_1x(P.alpha_over(awb, ch_hi), (MNT_W, MNT_H)), o_pt, arc_bottom_y=-52.0, arc_rx=rx_ped, arc_ry=14.5)
            afront_1x = P.apply_pedestal_arc_clip(P.downsample_clean_1x(P.alpha_over(awf, ahd_hi), (MNT_W, MNT_H)), o_pt, arc_bottom_y=-52.0, arc_rx=rx_ped, arc_ry=14.5)
            aback_wd = P.carve_wing_injury_damage(aback_1x, undead=is_undead, airborne=True, seed=seed_b + 35 + vi)
            afront_wd = P.carve_wing_injury_damage(afront_1x, undead=is_undead, airborne=True, seed=seed_b + 45 + vi)

            mount_entries.extend([
                P.trim_sprite_to_entry(back_1x, o_pt, f"pale_mount_back_{mid}{sfx}"),
                P.trim_sprite_to_entry(saddle_1x, o_pt, f"pale_mount_saddle_{mid}{sfx}"),
                P.trim_sprite_to_entry(front_1x, o_pt, f"pale_mount_front_{mid}{sfx}"),
                P.trim_sprite_to_entry(tack_1x, o_pt, f"pale_tack_{mid}{sfx}"),
                P.trim_sprite_to_entry(back_wd, o_pt, f"pale_mount_back_{mid}{sfx}_wingdmg"),
                P.trim_sprite_to_entry(saddle_1x, o_pt, f"pale_mount_saddle_{mid}{sfx}_wingdmg"),
                P.trim_sprite_to_entry(front_wd, o_pt, f"pale_mount_front_{mid}{sfx}_wingdmg"),
                P.trim_sprite_to_entry(aback_1x, o_pt, f"pale_mount_back_{mid}{sfx}_air"),
                P.trim_sprite_to_entry(saddle_1x, o_pt, f"pale_mount_saddle_{mid}{sfx}_air"),
                P.trim_sprite_to_entry(afront_1x, o_pt, f"pale_mount_front_{mid}{sfx}_air"),
                P.trim_sprite_to_entry(aback_wd, o_pt, f"pale_mount_back_{mid}{sfx}_air_wingdmg"),
                P.trim_sprite_to_entry(saddle_1x, o_pt, f"pale_mount_saddle_{mid}{sfx}_air_wingdmg"),
                P.trim_sprite_to_entry(afront_wd, o_pt, f"pale_mount_front_{mid}{sfx}_air_wingdmg"),
            ])

            wreck_1x, _ = _paint_bird_corpse(kind, pal, seed_b + 70 + vi, is_wreck=True)
            wreck_entries.append(P.trim_sprite_to_entry(wreck_1x, (86, 61), f"pale_mount_wreck_{mid}_v{vi}"))
            if vi == 0:
                wreck_entries.append(P.trim_sprite_to_entry(wreck_1x.copy(), (86, 61), f"pale_mount_wreck_{mid}"))

            fold_comp = P.alpha_over(P.alpha_over(back_1x, saddle_1x), P.alpha_over(front_1x, tack_1x))
            air_comp = P.alpha_over(P.alpha_over(aback_1x, saddle_1x), P.alpha_over(afront_1x, tack_1x))
            v_comps.append(fold_comp)
            if vi == 0:
                first_fold, first_air = fold_comp, air_comp

            ic70 = _render_icon_70(fold_comp, badge=False)
            ic_p = staged_dir / "gfx/ui/items/mounts" / f"pale_mount_{mid}{sfx}_70x70.png"
            ic_p.parent.mkdir(parents=True, exist_ok=True)
            ic70.save(ic_p, optimize=True)

            preview_cells[(fam, vi, mid, 0)] = _crop_camp_cell(P.alpha_over(back_1x, saddle_1x))
            preview_cells[(fam, vi, mid, 1)] = _crop_camp_cell(P.alpha_over(front_1x, tack_1x))
            preview_cells[(fam, vi, mid, 2)] = _crop_camp_cell(P.alpha_over(back_wd, saddle_1x))
            preview_cells[(fam, vi, mid, 3)] = _crop_camp_cell(P.alpha_over(front_wd, tack_1x))
            preview_cells[(fam, vi, mid, 4)] = _crop_camp_cell(aback_1x)
            preview_cells[(fam, vi, mid, 5)] = _crop_camp_cell(saddle_1x)
            preview_cells[(fam, vi, mid, 6)] = _crop_camp_cell(P.alpha_over(afront_1x, tack_1x))
            preview_cells[(fam, vi, mid, 7)] = _crop_camp_cell(aback_wd)
            preview_cells[(fam, vi, mid, 8)] = _crop_camp_cell(saddle_1x)
            preview_cells[(fam, vi, mid, 9)] = _crop_camp_cell(P.alpha_over(afront_wd, tack_1x))

            ped = P.audit_pedestal_fit(fold_comp, o_pt, arc_bottom_y=-52.0, arc_rx=rx_ped, arc_ry=14.5)
            fov = float(np.sum(((front_1x[:, :, 3] >= 96) | (afront_1x[:, :, 3] >= 96)) & face_mask)) / float(face_px)
            assert fov == 0.0, f"{mid}{sfx} rider face overlap: {fov:.3f}"
            assert ped["tilt_deg"] <= 0.5 and ped["mean_dy"] <= 0.7 and ped["miss"] == 0, f"Pedestal fail {mid}{sfx}: {ped}"
            audit[f"{mid}{sfx}"] = {"pedestal": ped, "face_overlap_pct": 0.0}
            samples[f"{mid}_v{vi}"] = {
                "back": back_1x, "saddle": saddle_1x, "front": front_1x, "tack": tack_1x,
                "aback": aback_1x, "afront": afront_1x, "aback_wd": aback_wd, "afront_wd": afront_wd,
                "wreck": wreck_1x,
            }

        ious = [round(P.compute_mask_iou(v_comps[0], v_comps[k]), 4) for k in range(1, 4)]
        if min(ious) < 0.97:
            raise AssertionError(f"Mount {mid} IoU < 0.97: {ious}")
        audit[f"{mid}_ious"] = ious

        mount_entries.append(P.trim_sprite_to_entry(_paint_injury_overlay(first_fold, is_undead, seed_b + 111), o_pt, f"pale_mount_inj_{mid}"))
        mount_entries.append(P.trim_sprite_to_entry(_paint_injury_overlay(first_air, is_undead, seed_b + 122), o_pt, f"pale_mount_inj_{mid}_air"))

    # Assemble 8 Camp Preview Sheets: flight_raptor_v0..v3.png (1548x1036) & flight_vulture_v0..v3.png (1548x444)
    prev_dir = staged_dir / "gfx/ui/mounts/preview"
    prev_dir.mkdir(parents=True, exist_ok=True)
    for fam, id_list in [("raptor", RAPTOR_SORTED_IDS), ("vulture", VULTURE_SORTED_IDS)]:
        rows_cnt = math.ceil((len(id_list) * 10) / CAMP_COLS)
        sw, sh = CAMP_COLS * CAMP_CELL_W, rows_cnt * CAMP_CELL_H
        for vi in range(4):
            sheet = Image.new("RGBA", (sw, sh), (0, 0, 0, 0))
            for f_idx, mid in enumerate(id_list):
                for slot in range(10):
                    c_idx = f_idx * 10 + slot
                    sheet.paste(preview_cells[(fam, vi, mid, slot)], ((c_idx % CAMP_COLS) * CAMP_CELL_W, (c_idx // CAMP_COLS) * CAMP_CELL_H))
            sheet.save(prev_dir / f"flight_{fam}_v{vi}.png", optimize=True)

    pack_m = P.pack_brush_v17(
        mount_entries,
        staged_dir / "brushes/pale_mounts_raptor_vulture.brush",
        staged_dir / "gfx/pale_mounts_raptor_vulture.png",
        "gfx/pale_mounts_raptor_vulture.png",
        category_byte=1,
    )
    pack_w = P.pack_brush_v17(
        wreck_entries,
        staged_dir / "brushes/pale_mounts_raptor_vulture_wrecks.brush",
        staged_dir / "gfx/pale_mounts_raptor_vulture_wrecks.png",
        "gfx/pale_mounts_raptor_vulture_wrecks.png",
        category_byte=1,
    )
    return {"mounts_brush": pack_m, "wrecks_brush": pack_w, "audit": audit, "samples": samples}
