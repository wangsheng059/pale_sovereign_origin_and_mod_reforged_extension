"""
Phase P4-3 & P4-4 Solo Flyers Formal Art Generator (§6.3, §8.1.2, §8.1.4 C):
  1. vampiric_bat (x4 v0..v3)
  2. rf_draugr_frost_raven (x4 v0..v3)
  3. pale_barrow_crows (x4 v0..v3: 4-5 distinct countable crows/hex; wingdmg = 1 fewer crow; corpse = scattered crows & feathers)
  4. bp_gargoyle (x4 v0..v3: lion / eagle / hound-wedge / broken-horn weathered obsidian faces; wingdmg = snapped stone wing; corpse = shattered obsidian rubble)
  5. bp_flamewing_wyvern_boss (x4 v0..v3: COMPLETE Phase-1 folded/airborne spread-wing set AND COMPLETE Phase-2 broken-wing enraged grounded set + Phase-2 corpse!)

Outputs:
  - staged/brushes/pale_dark_endgame_beasts.brush + staged/gfx/pale_dark_endgame_beasts.png
  - Turn-bar orientation icons (70x70 PNG + 46x46 brush entries)
  - 12 (3x4 + aliases) 70x70 soulbound/companion pet icons for bat, frost raven, and barrow crows
"""

from __future__ import annotations

import math
from pathlib import Path
from typing import Dict, List, Optional, Sequence, Tuple

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

import p4_34_painter as P

SS = 3

SOLO_W, SOLO_H = 188, 156
SOLO_OX, SOLO_OY = 94, 78

BOSS_W, BOSS_H = 216, 172
BOSS_OX, BOSS_OY = 108, 86


def _w2p(wx: float, wy: float, ox: int, oy: int) -> Tuple[float, float]:
    return ((ox + wx) * SS, (oy - wy) * SS)


def _poly(pts: Sequence[Tuple[float, float]], ox: int, oy: int) -> List[Tuple[float, float]]:
    return [_w2p(x, y, ox, oy) for x, y in pts]


# ---------------------------------------------------------------------------
# 1. Variant Color & Marking Specs (§8.1.4 C)
# ---------------------------------------------------------------------------

VAMPIRIC_BAT_VARIANTS = [
    {"tag": "",    "vname": "v0_coal_crimson",   "fur": (42, 38, 40),   "belly": (58, 48, 50),   "mem": (82, 32, 36),  "ear": (92, 46, 48),  "eye": (214, 54, 46), "pat": "crimson_vein"},
    {"tag": "_v1", "vname": "v1_ash_whitebelly", "fur": (88, 74, 64),   "belly": (182, 176, 166),"mem": (76, 62, 58),  "ear": (108, 78, 72), "eye": (216, 128, 44),"pat": "white_belly"},
    {"tag": "_v2", "vname": "v2_jet_scarlet",    "fur": (28, 26, 30),   "belly": (42, 34, 36),   "mem": (112, 30, 30), "ear": (84, 34, 36),  "eye": (228, 46, 42), "pat": "blood_rim"},
    {"tag": "_v3", "vname": "v3_pale_mangy",     "fur": (164, 156, 148),"belly": (132, 118, 116),"mem": (96, 82, 92),  "ear": (138, 104, 106),"eye": (218, 72, 74), "pat": "mange_patch"},
]

FROST_RAVEN_VARIANTS = [
    {"tag": "",    "vname": "v0_slate_frost",    "plum": (68, 86, 104), "tip": (176, 198, 212), "bone": (186, 192, 196), "glow": (118, 216, 232), "extra_bone": False, "cracked_beak": False},
    {"tag": "_v1", "vname": "v1_ash_icetail",    "plum": (98, 104, 110),"tip": (216, 226, 234), "bone": (192, 196, 198), "glow": (132, 224, 238), "extra_bone": False, "cracked_beak": False},
    {"tag": "_v2", "vname": "v2_black_exposed",  "plum": (38, 42, 48),  "tip": (138, 158, 174), "bone": (188, 182, 166), "glow": (96, 206, 224),  "extra_bone": True,  "cracked_beak": False},
    {"tag": "_v3", "vname": "v3_lead_cyan_beak", "plum": (56, 84, 90),  "tip": (164, 196, 204), "bone": (172, 184, 188), "glow": (110, 228, 214), "extra_bone": False, "cracked_beak": True},
]

BARROW_CROWS_VARIANTS = [
    # Each crow tuple: (cx, cy, scale, bone_crow, wing_up); last crow sits in upper sky so wingdmg (-1 crow) removes a clear upper silhouette!
    {
        "tag": "", "vname": "v0_four_ring", "mist": (64, 68, 72),
        "crows": [(-8, -14, 1.02, False, True), (26, -15, 0.92, False, True), (-30, 9, 0.98, False, True), (20, 14, 0.96, False, False)],
    },
    {
        "tag": "_v1", "vname": "v1_five_diagonal", "mist": (58, 60, 66),
        "crows": [(-36, -13, 0.90, False, True), (14, -17, 0.94, False, True), (-16, 1, 0.95, False, False), (4, 11, 0.96, False, True), (26, 16, 0.94, False, True)],
    },
    {
        "tag": "_v2", "vname": "v2_bone_pair", "mist": (70, 68, 62),
        "crows": [(-10, -15, 1.00, False, False), (25, -15, 0.92, True, True), (-28, 11, 0.98, True, True), (21, 13, 0.96, False, True)],
    },
    {
        "tag": "_v3", "vname": "v3_heavy_mist_five", "mist": (98, 106, 112),
        "crows": [(-18, -16, 0.96, False, True), (18, -17, 0.94, False, True), (-34, 5, 0.92, False, False), (-6, 14, 0.92, False, True), (24, 12, 0.96, False, True)],
    },
]

GARGOYLE_VARIANTS = [
    {"tag": "",    "vname": "v0_obsidian_lion",   "stone": (56, 58, 64), "vein": (132, 108, 58), "eye": (204, 162, 54), "face": "lion"},
    {"tag": "_v1", "vname": "v1_obsidian_eagle",  "stone": (46, 50, 58), "vein": (118, 104, 66), "eye": (212, 172, 62), "face": "eagle"},
    {"tag": "_v2", "vname": "v2_obsidian_hound",  "stone": (64, 60, 58), "vein": (166, 132, 62), "eye": (218, 168, 48), "face": "hound"},
    {"tag": "_v3", "vname": "v3_broken_weathered","stone": (78, 76, 72), "vein": (114, 96, 68),  "eye": (188, 144, 52), "face": "broken_horn"},
]

FLAMEWING_BOSS_VARIANTS = [
    {"tag": "",    "vname": "v0_charred_crimson", "scale": (38, 34, 36),  "mem": (56, 32, 30),  "fissure": (208, 64, 36),  "eye": (238, 112, 42)},
    {"tag": "_v1", "vname": "v1_ashwhite_gold",   "scale": (136, 132, 126),"mem": (88, 78, 68), "fissure": (226, 168, 52), "eye": (242, 196, 64)},
    {"tag": "_v2", "vname": "v2_bronze_amber",    "scale": (92, 64, 46),  "mem": (74, 48, 36),  "fissure": (228, 118, 38), "eye": (238, 152, 46)},
    {"tag": "_v3", "vname": "v3_obsidian_garnet", "scale": (30, 28, 36),  "mem": (52, 28, 38),  "fissure": (188, 44, 68),  "eye": (226, 64, 86)},
]


def _injury_overlay(rgba_ref: np.ndarray, mode: str, seed: int) -> np.ndarray:
    """Clipped battle-wound overlay ('blood' | 'bone' | 'stone' | 'magma')."""
    h, w, _ = rgba_ref.shape
    interior = rgba_ref[:, :, 3] >= 200
    pil_in = Image.fromarray((interior.astype(np.uint8) * 255), mode="L").filter(ImageFilter.MinFilter(size=5))
    mask_in = np.asarray(pil_in, dtype=np.float32) / 255.0

    ov = Image.new("RGBA", (w * 2, h * 2), (0, 0, 0, 0))
    d = ImageDraw.Draw(ov)
    ys, xs = np.where(interior)
    if len(ys) > 20:
        cx = int(np.median(xs)) * 2
        cy = int(np.median(ys)) * 2
        if mode == "stone":
            c_out, c_in = (26, 26, 30, 210), (146, 122, 74, 195)
        elif mode == "magma":
            c_out, c_in = (48, 22, 18, 215), (222, 92, 38, 235)
        elif mode == "bone":
            c_out, c_in = (54, 44, 36, 195), (24, 18, 14, 240)
        else:
            c_out, c_in = (76, 18, 16, 195), (132, 22, 18, 240)
        for dx0, dy0, dx1, dy1, wd in [(-26, -16, 18, 16, 6), (-10, 8, 24, 22, 5), (8, -20, 26, -2, 4)]:
            d.line([(cx + dx0, cy + dy0), (cx + dx1, cy + dy1)], fill=c_out, width=wd + 3)
            d.line([(cx + dx0, cy + dy0), (cx + dx1, cy + dy1)], fill=c_in, width=wd)

    sm = np.asarray(ov.resize((w, h), Image.Resampling.LANCZOS), dtype=np.float32)
    sm[:, :, 3] *= mask_in
    sm[sm[:, :, 3] < 14.0, 3] = 0.0
    return np.clip(np.round(sm), 0, 255).astype(np.uint8)


# ---------------------------------------------------------------------------
# 2. Species 1: Vampiric Bat (`vampiric_bat` x4)
# ---------------------------------------------------------------------------

def _paint_vampiric_bat(pal: dict, airborne: bool, seed: int) -> np.ndarray:
    W, H = SOLO_W * SS, SOLO_H * SS
    ox, oy = SOLO_OX, SOLO_OY
    canvas = np.zeros((H, W, 4), dtype=np.uint8)

    def mem_pat(rgb, ux, uy, m, sd):
        out = rgb.copy()
        if pal["pat"] == "blood_rim":
            sel = m & (uy > 0.58)
            out[sel] = out[sel] * 0.55 + np.array([136.0, 26.0, 26.0], dtype=np.float32) * 0.45
        return out

    def fur_pat(rgb, ux, uy, m, sd):
        out = rgb.copy()
        n = P.fbm_noise(out.shape[0], out.shape[1], 10, sd + 91)
        if pal["pat"] == "mange_patch":
            sel = m & (n > 0.22)
            out[sel] *= np.array([0.74, 0.68, 0.68], dtype=np.float32)
        return out

    # Far bat wing (back)
    bw_mask = Image.new("L", (W, H), 0)
    bwd = ImageDraw.Draw(bw_mask)
    if airborne:
        far_web = [(-10, -14), (-34, 17), (-72, 22), (-64, 8), (-66, -2), (-50, -10), (-36, -20), (-14, -24)]
        far_arm = [(-10, -8), (-34, 17), (-72, 22)]
        far_f1, far_f2 = [(-34, 17), (-66, -2)], [(-34, 17), (-50, -10)]
    else:
        far_web = [(-12, -12), (-26, 12), (-46, -6), (-40, -24), (-22, -30)]
        far_arm = [(-12, -8), (-26, 12), (-46, -6)]
        far_f1, far_f2 = [(-26, 12), (-40, -24)], [(-26, 12), (-28, -28)]
    bwd.polygon(_poly(far_web, ox, oy), fill=255)
    canvas = P.alpha_over(canvas, P.shade_gouache_p434(np.asarray(bw_mask, dtype=np.uint8), pal["mem"], material="membrane", seed=seed + 5, outline_px=2, pattern_fn=mem_pat))

    bs_mask = Image.new("L", (W, H), 0)
    bsd = ImageDraw.Draw(bs_mask)
    P.draw_tapered_limb(bsd, _poly(far_arm, ox, oy), [3.4 * SS, 2.5 * SS, 1.3 * SS])
    P.draw_tapered_limb(bsd, _poly(far_f1, ox, oy), [1.7 * SS, 0.9 * SS])
    P.draw_tapered_limb(bsd, _poly(far_f2, ox, oy), [1.6 * SS, 0.9 * SS])
    canvas = P.alpha_over(canvas, P.shade_gouache_p434(np.asarray(bs_mask, dtype=np.uint8), pal["fur"], material="fur", seed=seed + 9, outline_px=2))

    # Gaunt furred torso + ribcage pedestal bust (wide enough [-37..+37] down to -56 for miss=0 pedestal fit!)
    t_mask = Image.new("L", (W, H), 0)
    td = ImageDraw.Draw(t_mask)
    td.polygon(_poly([(-37, -56), (-35, -20), (-22, 0), (4, 3), (26, -6), (36, -24), (37, -56)], ox, oy), fill=255)
    t_np = np.asarray(t_mask, dtype=np.uint8)
    torso = P.shade_gouache_p434(t_np, pal["fur"], material="fur", seed=seed + 15, outline_px=2, pattern_fn=fur_pat)

    # Gaunt ribs / pale belly fur patch
    bel_mask = Image.new("L", (W, H), 0)
    bld = ImageDraw.Draw(bel_mask)
    bld.polygon(_poly([(-31, -46), (-29, -14), (-10, -8), (-8, -46)], ox, oy), fill=255)
    belly = P.shade_gouache_p434(np.asarray(bel_mask, dtype=np.uint8), pal["belly"], material="fur", seed=seed + 19, outline_px=1)
    belly[:, :, 3] = np.minimum(belly[:, :, 3], t_np)
    torso = P.alpha_over(torso, belly)
    # Subtle gaunt rib hollows
    rmask = Image.new("L", (W, H), 0)
    rd = ImageDraw.Draw(rmask)
    for ri in range(3):
        ry = -16 - ri * 6.5
        P.draw_tapered_limb(rd, _poly([(-27, ry), (-18, ry - 2.0), (-11, ry)], ox, oy), [1.3 * SS, 1.5 * SS, 1.1 * SS])
    ribs = P.shade_gouache_p434(np.asarray(rmask, dtype=np.uint8), (30, 22, 24), material="bone", seed=seed + 21, ink_outline=False)
    ribs[:, :, 3] = np.minimum(ribs[:, :, 3], t_np)
    canvas = P.alpha_over(canvas, P.alpha_over(torso, ribs))

    # Left-facing 3/4 binocular bat head + twin large ribbed ears + leaf nose + needle fangs (top <= +22!)
    ay = -1.5 if airborne else 0.0
    # Far ear & near ear
    ear_mask = Image.new("L", (W, H), 0)
    ed = ImageDraw.Draw(ear_mask)
    ed.polygon(_poly([(-36, 6 + ay), (-43, 21 + ay), (-31, 14 + ay)], ox, oy), fill=255)
    ed.polygon(_poly([(-22, 6 + ay), (-18, 22 + ay), (-11, 10 + ay)], ox, oy), fill=255)
    canvas = P.alpha_over(canvas, P.shade_gouache_p434(np.asarray(ear_mask, dtype=np.uint8), pal["ear"], material="membrane", seed=seed + 25, outline_px=2))

    h_mask = Image.new("L", (W, H), 0)
    hd = ImageDraw.Draw(h_mask)
    P.draw_tapered_limb(hd, _poly([(-14, -12), (-25, -4 + ay), (-32, 1 + ay)], ox, oy), [9.5 * SS, 8.2 * SS, 7.6 * SS])
    # Snarling bat muzzle + upturned nose-leaf
    hd.polygon(_poly([(-24, 9 + ay), (-44, 7 + ay), (-49, 1 + ay), (-45, -7 + ay), (-26, -8 + ay)], ox, oy), fill=255)
    hd.polygon(_poly([(-45, 2 + ay), (-48, 10 + ay), (-42, 6 + ay)], ox, oy), fill=255)  # Leaf nose
    canvas = P.alpha_over(canvas, P.shade_gouache_p434(np.asarray(h_mask, dtype=np.uint8), pal["fur"], material="fur", seed=seed + 29, outline_px=2, pattern_fn=fur_pat))

    # Gaping red maw + needle white fangs + 3/4 binocular twin eyes!
    det = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    dd = ImageDraw.Draw(det)
    dd.polygon(_poly([(-46, -1 + ay), (-34, -2 + ay), (-36, -6.5 + ay), (-45, -6 + ay)], ox, oy), fill=(72, 18, 22, 255))
    for fx in (-44.0, -39.5):
        dd.polygon(_poly([(fx - 0.9, -1.2 + ay), (fx - 0.2, -5.0 + ay), (fx + 0.9, -1.3 + ay)], ox, oy), fill=(228, 220, 204, 255))
    # Far eye & near eye (true 3/4 binocular perspective!)
    er, eg, eb = pal["eye"]
    for ex_w, ey_w, er_s in [(-42.5, 3.6 + ay, 1.5), (-34.0, 3.0 + ay, 2.0)]:
        px, py = _w2p(ex_w, ey_w, ox, oy)
        dd.ellipse([px - (er_s + 0.6) * SS, py - (er_s + 0.5) * SS, px + (er_s + 0.6) * SS, py + (er_s + 0.5) * SS], fill=(22, 16, 16, 255))
        dd.ellipse([px - er_s * SS, py - er_s * 0.8 * SS, px + er_s * SS, py + er_s * 0.8 * SS], fill=(er, eg, eb, 255))
        dd.ellipse([px - 0.5 * SS, py - 0.5 * SS, px + 0.4 * SS, py + 0.4 * SS], fill=(248, 216, 196, 240))
    canvas = P.alpha_over(canvas, np.asarray(det, dtype=np.uint8))

    # Near bat wing (front)
    fw_mask = Image.new("L", (W, H), 0)
    fwd = ImageDraw.Draw(fw_mask)
    if airborne:
        near_web = [(8, -18), (36, 15), (76, 23), (67, 10), (70, -3), (54, -12), (38, -22), (14, -26)]
        near_arm = [(10, -10), (36, 15), (76, 23)]
        nf1, nf2 = [(36, 15), (70, -3)], [(36, 15), (54, -12)]
    else:
        near_web = [(6, -16), (26, 7), (54, -10), (46, -28), (30, -38), (10, -34)]
        near_arm = [(8, -10), (26, 7), (54, -10)]
        nf1, nf2 = [(26, 7), (46, -28)], [(26, 7), (30, -38)]
    fwd.polygon(_poly(near_web, ox, oy), fill=255)
    canvas = P.alpha_over(canvas, P.shade_gouache_p434(np.asarray(fw_mask, dtype=np.uint8), pal["mem"], material="membrane", seed=seed + 35, outline_px=2, pattern_fn=mem_pat))

    fs_mask = Image.new("L", (W, H), 0)
    fsd = ImageDraw.Draw(fs_mask)
    P.draw_tapered_limb(fsd, _poly(near_arm, ox, oy), [3.6 * SS, 2.7 * SS, 1.4 * SS])
    P.draw_tapered_limb(fsd, _poly(nf1, ox, oy), [1.8 * SS, 0.9 * SS])
    P.draw_tapered_limb(fsd, _poly(nf2, ox, oy), [1.7 * SS, 0.9 * SS])
    # Wing-thumb claw
    cx_t, cy_t = (35, 20) if airborne else (25, 12)
    wx_j, wy_j = near_arm[1]
    fsd.polygon(_poly([(wx_j - 1.8, wy_j + 1), (cx_t, cy_t), (wx_j + 1.8, wy_j - 1)], ox, oy), fill=255)
    canvas = P.alpha_over(canvas, P.shade_gouache_p434(np.asarray(fs_mask, dtype=np.uint8), pal["fur"], material="fur", seed=seed + 39, outline_px=2))

    out_1x = P.downsample_clean_1x(canvas, (SOLO_W, SOLO_H))
    return P.apply_pedestal_arc_clip(out_1x, (ox, oy), arc_bottom_y=-46.0, arc_rx=39.0, arc_ry=14.0)


def _paint_vampiric_bat_corpse(pal: dict, seed: int) -> Tuple[np.ndarray, np.ndarray]:
    cw, ch, ox, oy = 180, 128, 90, 64
    W, H = cw * SS, ch * SS
    canvas = np.zeros((H, W, 4), dtype=np.uint8)

    bm = Image.new("L", (W, H), 0)
    ImageDraw.Draw(bm).ellipse([_w2p(-36, 12, ox, oy)[0], _w2p(-36, 12, ox, oy)[1], _w2p(34, -18, ox, oy)[0], _w2p(34, -18, ox, oy)[1]], fill=185)
    canvas = P.alpha_over(canvas, P.shade_gouache_p434(np.asarray(bm, dtype=np.uint8), (74, 16, 18), material="hide", seed=seed + 1, ink_outline=False))

    wm = Image.new("L", (W, H), 0)
    wd = ImageDraw.Draw(wm)
    wd.polygon(_poly([(-12, 4), (-44, 24), (-58, 10), (-36, -6)], ox, oy), fill=255)
    wd.polygon(_poly([(4, -2), (42, 20), (58, 4), (36, -16)], ox, oy), fill=255)
    canvas = P.alpha_over(canvas, P.shade_gouache_p434(np.asarray(wm, dtype=np.uint8), pal["mem"], material="membrane", seed=seed + 5, outline_px=2))

    tm = Image.new("L", (W, H), 0)
    P.draw_tapered_limb(ImageDraw.Draw(tm), _poly([(-26, -3), (0, 2), (24, -6)], ox, oy), [10.0 * SS, 11.5 * SS, 8.0 * SS])
    canvas = P.alpha_over(canvas, P.shade_gouache_p434(np.asarray(tm, dtype=np.uint8), pal["fur"], material="fur", seed=seed + 9, outline_px=2))

    hm = Image.new("L", (W, H), 0)
    hd = ImageDraw.Draw(hm)
    hd.polygon(_poly([(-28, 3), (-46, 0), (-48, -10), (-28, -11)], ox, oy), fill=255)
    hd.polygon(_poly([(-34, 3), (-40, 12), (-30, 7)], ox, oy), fill=255)
    hcanvas = P.shade_gouache_p434(np.asarray(hm, dtype=np.uint8), pal["fur"], material="fur", seed=seed + 13, outline_px=2)
    return P.downsample_clean_1x(canvas, (cw, ch)), P.downsample_clean_1x(hcanvas, (cw, ch))


# ---------------------------------------------------------------------------
# 3. Species 2: Draugr Frost Raven (`rf_draugr_frost_raven` x4)
# ---------------------------------------------------------------------------

def _paint_frost_raven(pal: dict, airborne: bool, seed: int) -> np.ndarray:
    W, H = SOLO_W * SS, SOLO_H * SS
    ox, oy = SOLO_OX, SOLO_OY
    canvas = np.zeros((H, W, 4), dtype=np.uint8)

    def frost_pat(rgb, ux, uy, m, sd):
        out = rgb.copy()
        n = P.fbm_noise(out.shape[0], out.shape[1], 10, sd + 77)
        tips = m & ((ux > 0.72) | (ux < 0.24) | (uy > 0.68)) & (n > -0.10)
        tc = np.array(pal["tip"], dtype=np.float32)
        out[tips] = out[tips] * 0.45 + tc * 0.55
        return out

    # Far feathered raven wing
    bw_m = Image.new("L", (W, H), 0)
    bwd = ImageDraw.Draw(bw_m)
    if airborne:
        bwd.polygon(_poly([(-10, -10), (-36, 18), (-70, 22), (-62, 11), (-68, 3), (-54, -5), (-40, -15), (-14, -20)], ox, oy), fill=255)
    else:
        bwd.polygon(_poly([(-12, -10), (-26, 9), (-44, -8), (-36, -24), (-18, -28)], ox, oy), fill=255)
    canvas = P.alpha_over(canvas, P.shade_gouache_p434(np.asarray(bw_m, dtype=np.uint8), pal["plum"], material="feathers", seed=seed + 5, outline_px=2, pattern_fn=frost_pat))

    # Raven breast & pedestal bust
    t_m = Image.new("L", (W, H), 0)
    ImageDraw.Draw(t_m).polygon(_poly([(-37, -56), (-35, -18), (-22, 2), (6, 4), (28, -6), (36, -24), (37, -56)], ox, oy), fill=255)
    t_np = np.asarray(t_m, dtype=np.uint8)
    torso = P.shade_gouache_p434(t_np, pal["plum"], material="feathers", seed=seed + 13, outline_px=2, pattern_fn=frost_pat)

    # Exposed undead sternum & ribs (larger bone patch on v2 `extra_bone`)
    rb_m = Image.new("L", (W, H), 0)
    rbd = ImageDraw.Draw(rb_m)
    n_ribs = 4 if pal["extra_bone"] else 2
    for ri in range(n_ribs):
        ry = -14 - ri * 6.5
        P.draw_tapered_limb(rbd, _poly([(-28, ry), (-18, ry - 2.5), (-9, ry + 0.5)], ox, oy), [1.7 * SS, 2.0 * SS, 1.5 * SS])
    ribs = P.shade_gouache_p434(np.asarray(rb_m, dtype=np.uint8), pal["bone"], material="bone", seed=seed + 17, outline_px=1)
    ribs[:, :, 3] = np.minimum(ribs[:, :, 3], t_np)
    canvas = P.alpha_over(canvas, P.alpha_over(torso, ribs))

    # 3/4 binocular corvid head + half-exposed white bird cranium + frost-crusted hooked beak (§8.1.4 C!)
    ay = -1.5 if airborne else 0.0
    hm = Image.new("L", (W, H), 0)
    hd = ImageDraw.Draw(hm)
    P.draw_tapered_limb(hd, _poly([(-14, -8), (-25, 1 + ay), (-32, 6 + ay)], ox, oy), [10.0 * SS, 8.6 * SS, 7.8 * SS])
    hd.ellipse([_w2p(-43, 15 + ay, ox, oy)[0], _w2p(-43, 15 + ay, ox, oy)[1], _w2p(-23, -1 + ay, ox, oy)[0], _w2p(-23, -1 + ay, ox, oy)[1]], fill=255)
    canvas = P.alpha_over(canvas, P.shade_gouache_p434(np.asarray(hm, dtype=np.uint8), pal["plum"], material="feathers", seed=seed + 23, outline_px=2))

    # Half-exposed bleached avian skull dome &frost-rimed corvid beak
    sk_m = Image.new("L", (W, H), 0)
    skd = ImageDraw.Draw(sk_m)
    sk_bot = 2.0 if pal["extra_bone"] else 5.5
    skd.polygon(_poly([(-42, 7 + ay), (-39, 15.5 + ay), (-27, 14.5 + ay), (-26, sk_bot + ay)], ox, oy), fill=255)
    # Hooked raven upper & lower beak
    skd.polygon(_poly([(-40, 9.5 + ay), (-56, 5.5 + ay), (-54, 2.0 + ay), (-39, 4.0 + ay)], ox, oy), fill=255)
    skd.polygon(_poly([(-39, 3.2 + ay), (-52, 0.8 + ay), (-40, -0.8 + ay)], ox, oy), fill=255)
    if pal["cracked_beak"]:
        skd.polygon(_poly([(-49, 6.2 + ay), (-47, 2.5 + ay), (-45, 6.0 + ay)], ox, oy), fill=0)
    canvas = P.alpha_over(canvas, P.shade_gouache_p434(np.asarray(sk_m, dtype=np.uint8), pal["bone"], material="bone", seed=seed + 29, outline_px=2))

    # Twin cold-cyan undead raven eyes (3/4 binocular) + frost rime crystals on beak
    det = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    dd = ImageDraw.Draw(det)
    gr, gg, gb = pal["glow"]
    for ex_w, ey_w, rs in [(-40.5, 7.8 + ay, 1.4), (-33.5, 7.4 + ay, 1.9)]:
        px, py = _w2p(ex_w, ey_w, ox, oy)
        dd.ellipse([px - (rs + 0.6) * SS, py - (rs + 0.5) * SS, px + (rs + 0.6) * SS, py + (rs + 0.5) * SS], fill=(18, 20, 24, 255))
        dd.ellipse([px - rs * SS, py - rs * 0.8 * SS, px + rs * SS, py + rs * 0.8 * SS], fill=(gr, gg, gb, 230))
    canvas = P.alpha_over(canvas, np.asarray(det, dtype=np.uint8))

    # Near feathered wing (splayed primary tips!)
    fw_m = Image.new("L", (W, H), 0)
    fwd = ImageDraw.Draw(fw_m)
    if airborne:
        fwd.polygon(_poly([(8, -14), (36, 16), (74, 23), (66, 12), (72, 4), (60, -4), (64, -11), (42, -19), (14, -24)], ox, oy), fill=255)
    else:
        fwd.polygon(_poly([(6, -14), (26, 7), (54, -12), (48, -24), (36, -34), (22, -38), (8, -32)], ox, oy), fill=255)
    canvas = P.alpha_over(canvas, P.shade_gouache_p434(np.asarray(fw_m, dtype=np.uint8), pal["plum"], material="feathers", seed=seed + 35, outline_px=2, pattern_fn=frost_pat))

    out_1x = P.downsample_clean_1x(canvas, (SOLO_W, SOLO_H))
    return P.apply_pedestal_arc_clip(out_1x, (ox, oy), arc_bottom_y=-46.0, arc_rx=39.0, arc_ry=14.0)


def _paint_frost_raven_corpse(pal: dict, seed: int) -> Tuple[np.ndarray, np.ndarray]:
    cw, ch, ox, oy = 180, 128, 90, 64
    W, H = cw * SS, ch * SS
    canvas = np.zeros((H, W, 4), dtype=np.uint8)

    wm = Image.new("L", (W, H), 0)
    wd = ImageDraw.Draw(wm)
    wd.polygon(_poly([(-10, 4), (-42, 22), (-54, 8), (-32, -6)], ox, oy), fill=255)
    wd.polygon(_poly([(4, -2), (40, 18), (54, 2), (32, -16)], ox, oy), fill=255)
    P.draw_tapered_limb(wd, _poly([(-24, -2), (2, 2), (28, -8)], ox, oy), [9.0 * SS, 10.5 * SS, 6.0 * SS])
    canvas = P.alpha_over(canvas, P.shade_gouache_p434(np.asarray(wm, dtype=np.uint8), pal["plum"], material="feathers", seed=seed + 5, outline_px=2))

    hm = Image.new("L", (W, H), 0)
    hd = ImageDraw.Draw(hm)
    hd.polygon(_poly([(-26, 2), (-42, 3), (-52, -4), (-38, -9), (-26, -8)], ox, oy), fill=255)
    hcanvas = P.shade_gouache_p434(np.asarray(hm, dtype=np.uint8), pal["bone"], material="bone", seed=seed + 11, outline_px=2)
    return P.downsample_clean_1x(canvas, (cw, ch)), P.downsample_clean_1x(hcanvas, (cw, ch))


# ---------------------------------------------------------------------------
# 4. Species 3: Barrow Crows Swarm (`pale_barrow_crows` x4: 4-5 Countable Crows!)
# ---------------------------------------------------------------------------

def _paint_single_mini_crow(
    canvas: np.ndarray,
    ox: int,
    oy: int,
    cx: float,
    cy: float,
    sc: float,
    bone_crow: bool,
    airborne: bool,
    wing_up: bool,
    seed: int,
) -> np.ndarray:
    """Paint one distinct, crisp, countable miniature grave crow (beak, twin eyes, body, fanned tail, dual wings)."""
    W, H = canvas.shape[1], canvas.shape[0]
    body_rgb = (182, 174, 150) if bone_crow else (36, 38, 44)
    wing_rgb = (148, 140, 118) if bone_crow else (46, 50, 58)
    mat = "bone" if bone_crow else "feathers"

    # Far wing
    fw_m = Image.new("L", (W, H), 0)
    fwd = ImageDraw.Draw(fw_m)
    if airborne or wing_up:
        fwd.polygon(_poly([(cx - 2 * sc, cy + 1 * sc), (cx - 10 * sc, cy + 13 * sc), (cx + 4 * sc, cy + 15 * sc), (cx + 5 * sc, cy + 3 * sc)], ox, oy), fill=255)
    else:
        fwd.polygon(_poly([(cx - 1 * sc, cy + 2 * sc), (cx + 12 * sc, cy + 8 * sc), (cx + 14 * sc, cy + 1 * sc)], ox, oy), fill=255)
    out = P.alpha_over(canvas, P.shade_gouache_p434(np.asarray(fw_m, dtype=np.uint8), wing_rgb, material=mat, seed=seed + 3, outline_px=2))

    # Crow body + fanned tail + head + sharp beak
    bm = Image.new("L", (W, H), 0)
    bd = ImageDraw.Draw(bm)
    P.draw_tapered_limb(bd, _poly([(cx - 9 * sc, cy + 2 * sc), (cx, cy), (cx + 11 * sc, cy - 3 * sc)], ox, oy), [4.6 * sc * SS, 5.2 * sc * SS, 2.8 * sc * SS])
    # Fanned tail
    bd.polygon(_poly([(cx + 9 * sc, cy - 2 * sc), (cx + 19 * sc, cy + 2 * sc), (cx + 18 * sc, cy - 7 * sc), (cx + 9 * sc, cy - 5 * sc)], ox, oy), fill=255)
    # Beak pointing left
    bd.polygon(_poly([(cx - 11 * sc, cy + 4.5 * sc), (cx - 19 * sc, cy + 1.8 * sc), (cx - 11 * sc, cy - 0.5 * sc)], ox, oy), fill=255)
    out = P.alpha_over(out, P.shade_gouache_p434(np.asarray(bm, dtype=np.uint8), body_rgb, material=mat, seed=seed + 7, outline_px=2))

    # Near wing
    nw_m = Image.new("L", (W, H), 0)
    nwd = ImageDraw.Draw(nw_m)
    if airborne:
        vy = 14 * sc if wing_up else -12 * sc
        nwd.polygon(_poly([(cx - 1 * sc, cy), (cx + 11 * sc, cy + vy), (cx + 22 * sc, cy + vy * 0.7), (cx + 10 * sc, cy - 2 * sc)], ox, oy), fill=255)
    else:
        nwd.polygon(_poly([(cx - 2 * sc, cy + 1 * sc), (cx + 13 * sc, cy + 4 * sc), (cx + 15 * sc, cy - 5 * sc), (cx + 1 * sc, cy - 4 * sc)], ox, oy), fill=255)
    out = P.alpha_over(out, P.shade_gouache_p434(np.asarray(nw_m, dtype=np.uint8), wing_rgb, material=mat, seed=seed + 11, outline_px=2))

    # Crisp pale cyan/ivory eye glint so every individual crow pops at 1x!
    det = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    px, py = _w2p(cx - 9.5 * sc, cy + 2.8 * sc, ox, oy)
    ImageDraw.Draw(det).ellipse([px - 1.2 * SS, py - 1.0 * SS, px + 1.2 * SS, py + 1.0 * SS], fill=(136, 226, 234, 245))
    return P.alpha_over(out, np.asarray(det, dtype=np.uint8))


def _paint_barrow_crows(pal: dict, airborne: bool, wing_injured: bool, seed: int) -> np.ndarray:
    """
    Paint 4-5 distinct grave crows swirling above a dense barrow-earth & grave-mist tabletop bust cup
    (pedestal fitted miss=0!). When wing_injured=True, explicitly draws 1 FEWER crow + loose falling feathers (§8.1.4 C).
    """
    W, H = SOLO_W * SS, SOLO_H * SS
    ox, oy = SOLO_OX, SOLO_OY
    canvas = np.zeros((H, W, 4), dtype=np.uint8)

    # Dense grave-mist & barrow-mound bust base filling pedestal cup [-38..+38, -56..-16] so pedestal miss=0!
    m_mask = Image.new("L", (W, H), 0)
    md = ImageDraw.Draw(m_mask)
    md.polygon(_poly([(-38, -56), (-37, -22), (-24, -14), (0, -11), (25, -14), (37, -22), (38, -56)], ox, oy), fill=235)
    # Translucent upper grave-fog tendrils (<120 alpha so upper crows remain individually silhouetted!)
    md.ellipse([_w2p(-44, 4, ox, oy)[0], _w2p(-44, 4, ox, oy)[1], _w2p(44, -28, ox, oy)[0], _w2p(44, -28, ox, oy)[1]], fill=112 if pal["vname"].endswith("five") else 84)
    m_blur = m_mask.filter(ImageFilter.GaussianBlur(radius=3.0))
    mist_rgba = P.shade_gouache_p434(np.asarray(m_blur, dtype=np.uint8), pal["mist"], material="hide", seed=seed + 3, outline_px=2)
    canvas = P.alpha_over(canvas, mist_rgba)

    # Select crows: drop 1 crow when wing_injured!
    crow_list = pal["crows"][:-1] if wing_injured else pal["crows"]
    spread_x = 1.24 if airborne else 1.0
    spread_y = 1.12 if airborne else 1.0
    for ci, (cx, cy, sc, is_bone, w_up) in enumerate(crow_list):
        canvas = _paint_single_mini_crow(
            canvas, ox, oy,
            cx * spread_x, min(16.0, cy * spread_y), sc,
            bone_crow=is_bone, airborne=airborne, wing_up=w_up,
            seed=seed + 20 + ci * 17,
        )

    # Loose falling feathers when wing_injured
    if wing_injured:
        fm = Image.new("L", (W, H), 0)
        fd = ImageDraw.Draw(fm)
        for fx, fy in [(18, -2), (30, -10), (-22, -18), (8, -24)]:
            fd.polygon(_poly([(fx - 3, fy + 2), (fx + 4, fy + 4), (fx + 2, fy - 2), (fx - 4, fy - 3)], ox, oy), fill=255)
        canvas = P.alpha_over(canvas, P.shade_gouache_p434(np.asarray(fm, dtype=np.uint8), (44, 46, 52), material="feathers", seed=seed + 99, outline_px=1))

    out_1x = P.downsample_clean_1x(canvas, (SOLO_W, SOLO_H))
    return P.apply_pedestal_arc_clip(out_1x, (ox, oy), arc_bottom_y=-46.0, arc_rx=39.0, arc_ry=14.0)


def _paint_barrow_crows_corpse(pal: dict, seed: int) -> Tuple[np.ndarray, np.ndarray]:
    """Corpse is scattered dead small crows & loose feathers across the hex ground (§8.1.4 C)."""
    cw, ch, ox, oy = 180, 128, 90, 64
    W, H = cw * SS, ch * SS
    canvas = np.zeros((H, W, 4), dtype=np.uint8)

    has_bone = any(c[3] for c in pal["crows"])
    spots = [(-26, 6, False), (14, 10, has_bone), (-4, -12, False)]
    for si, (sx, sy, is_b) in enumerate(spots):
        cm = Image.new("L", (W, H), 0)
        cd = ImageDraw.Draw(cm)
        P.draw_tapered_limb(cd, _poly([(sx - 9, sy), (sx, sy + 2), (sx + 10, sy - 3)], ox, oy), [3.8 * SS, 4.4 * SS, 2.5 * SS])
        cd.polygon(_poly([(sx - 3, sy + 2), (sx + 6, sy + 11), (sx + 12, sy + 3)], ox, oy), fill=255)
        cd.polygon(_poly([(sx - 9, sy + 2), (sx - 15, sy - 1), (sx - 9, sy - 2)], ox, oy), fill=255)
        rgb_c = (178, 170, 146) if is_b else (38, 40, 46)
        canvas = P.alpha_over(canvas, P.shade_gouache_p434(np.asarray(cm, dtype=np.uint8), rgb_c, material="bone" if is_b else "feathers", seed=seed + si * 11, outline_px=2))

    # Scattered loose primary feathers
    fm = Image.new("L", (W, H), 0)
    fd = ImageDraw.Draw(fm)
    for fx, fy, dx, dy in [(-42, -6, 9, 3), (32, -8, -8, 4), (-18, 18, 8, -3), (24, -18, 9, 2), (4, 3, -7, 4)]:
        fd.polygon(_poly([(fx, fy), (fx + dx, fy + dy), (fx + dx * 0.7, fy + dy - 3.5)], ox, oy), fill=255)
    canvas = P.alpha_over(canvas, P.shade_gouache_p434(np.asarray(fm, dtype=np.uint8), (48, 50, 56), material="feathers", seed=seed + 51, outline_px=1))

    # Extra dead crow piece in _dead_head
    hm = Image.new("L", (W, H), 0)
    P.draw_tapered_limb(ImageDraw.Draw(hm), _poly([(-38, -14), (-28, -16)], ox, oy), [3.5 * SS, 2.5 * SS])
    hcanvas = P.shade_gouache_p434(np.asarray(hm, dtype=np.uint8), (178, 170, 146) if has_bone else (40, 42, 48), material="feathers", seed=seed + 61, outline_px=2)
    return P.downsample_clean_1x(canvas, (cw, ch)), P.downsample_clean_1x(hcanvas, (cw, ch))


# ---------------------------------------------------------------------------
# 5. Species 4: Black Pyramid Obsidian Gargoyle (`bp_gargoyle` x4: 4 Carved Faces!)
# ---------------------------------------------------------------------------

def _paint_gargoyle(pal: dict, airborne: bool, seed: int) -> np.ndarray:
    W, H = SOLO_W * SS, SOLO_H * SS
    ox, oy = SOLO_OX, SOLO_OY
    canvas = np.zeros((H, W, 4), dtype=np.uint8)
    face = pal["face"]

    def stone_pat(rgb, ux, uy, m, sd):
        out = rgb.copy()
        if face == "broken_horn":
            # Heavy desert sand-erosion cracks & weathered pitting
            cr = np.abs(P.smooth_noise(out.shape[0], out.shape[1], 6, sd + 333)) < 0.08
            out[m & cr] *= 0.56
        return out

    # Chiseled angular obsidian far wing
    bw_m = Image.new("L", (W, H), 0)
    bwd = ImageDraw.Draw(bw_m)
    if airborne:
        bwd.polygon(_poly([(-12, -8), (-38, 21), (-76, 24), (-66, 7), (-56, -8), (-36, -18), (-16, -22)], ox, oy), fill=255)
    else:
        bwd.polygon(_poly([(-14, -8), (-28, 16), (-48, -4), (-40, -26), (-20, -30)], ox, oy), fill=255)
    canvas = P.alpha_over(canvas, P.shade_gouache_p434(np.asarray(bw_m, dtype=np.uint8), pal["stone"], material="obsidian", seed=seed + 5, ink_rgb=P.INK_OBSIDIAN, outline_px=2, pattern_fn=stone_pat))

    # Heavy chiseled obsidian chest & shoulder block seated squarely on pedestal [-41..+41, -56..+5]
    tm = Image.new("L", (W, H), 0)
    ImageDraw.Draw(tm).polygon(_poly([(-41, -56), (-40, -18), (-28, 4), (10, 5), (32, -8), (40, -24), (41, -56)], ox, oy), fill=255)
    t_np = np.asarray(tm, dtype=np.uint8)
    torso = P.shade_gouache_p434(t_np, pal["stone"], material="obsidian", seed=seed + 13, ink_rgb=P.INK_OBSIDIAN, outline_px=2, pattern_fn=stone_pat)

    # Ancient Black Pyramid dull-gold masonry collar inlay across upper stone chest
    gm = Image.new("L", (W, H), 0)
    P.draw_tapered_limb(ImageDraw.Draw(gm), _poly([(-30, -14), (-12, -20), (10, -14)], ox, oy), [2.2 * SS, 2.6 * SS, 2.0 * SS])
    gold_inlay = P.shade_gouache_p434(np.asarray(gm, dtype=np.uint8), pal["vein"], material="iron", seed=seed + 17, outline_px=1)
    gold_inlay[:, :, 3] = np.minimum(gold_inlay[:, :, 3], t_np)
    canvas = P.alpha_over(canvas, P.alpha_over(torso, gold_inlay))

    # 4 Distinct Carved Obsidian Heads (§8.1.4 C: v0 Lion / v1 Eagle / v2 Hound+Wedge / v3 Broken-Horn Weathered)
    ay = -1.0 if airborne else 0.0
    hm = Image.new("L", (W, H), 0)
    hd = ImageDraw.Draw(hm)

    if face == "lion":
        # Angular carved stone lion mane blocks + broad square roaring feline muzzle
        hd.polygon(_poly([(-14, -8), (-16, 17 + ay), (-36, 19 + ay), (-44, 9 + ay), (-42, -12 + ay), (-20, -16)], ox, oy), fill=255)
        hd.polygon(_poly([(-38, 8 + ay), (-51, 5 + ay), (-50, -6 + ay), (-37, -8 + ay)], ox, oy), fill=255)
    elif face == "eagle":
        # Faceted obsidian raptor cranium + sharp hooked stone beak
        hd.polygon(_poly([(-16, -6), (-22, 15 + ay), (-41, 14 + ay), (-44, 1 + ay), (-26, -10)], ox, oy), fill=255)
        hd.polygon(_poly([(-40, 10 + ay), (-57, 4 + ay), (-54, -2 + ay), (-40, 1 + ay)], ox, oy), fill=255)
    elif face == "hound":
        # Tall pointed Anubis-jackal obsidian ears + angular canine snout
        hd.polygon(_poly([(-33, 10 + ay), (-38, 24 + ay), (-28, 13 + ay)], ox, oy), fill=255)
        hd.polygon(_poly([(-21, 10 + ay), (-18, 24 + ay), (-14, 9 + ay)], ox, oy), fill=255)
        hd.polygon(_poly([(-16, -6), (-20, 12 + ay), (-40, 11 + ay), (-54, 3 + ay), (-51, -4 + ay), (-32, -8)], ox, oy), fill=255)
    else:  # broken_horn
        # Intact swept left-back horn + jagged snapped near horn stub + chipped demon-gargoyle face
        hd.polygon(_poly([(-34, 11 + ay), (-26, 23 + ay), (-24, 12 + ay)], ox, oy), fill=255)  # intact horn
        hd.polygon(_poly([(-20, 11 + ay), (-18, 16 + ay), (-14, 15 + ay), (-14, 9 + ay)], ox, oy), fill=255)  # snapped horn stub!
        hd.polygon(_poly([(-16, -7), (-19, 12 + ay), (-42, 13 + ay), (-49, 3 + ay), (-46, -7 + ay), (-28, -10)], ox, oy), fill=255)

    head_rgba = P.shade_gouache_p434(np.asarray(hm, dtype=np.uint8), pal["stone"], material="obsidian", seed=seed + 25, ink_rgb=P.INK_OBSIDIAN, outline_px=2, pattern_fn=stone_pat)
    canvas = P.alpha_over(canvas, head_rgba)

    # Hound forehead cuneiform wedge rune (v2) + oxidized dull-gold 3/4 binocular stone eyes on all 4!
    det = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    dd = ImageDraw.Draw(det)
    if face == "hound":
        dd.polygon(_poly([(-35, 10.5 + ay), (-31, 10.5 + ay), (-33, 5.5 + ay)], ox, oy), fill=(*pal["vein"], 240))
    er, eg, eb = pal["eye"]
    for ex_w, ey_w, rs in [(-42.0, 6.2 + ay, 1.5), (-33.5, 5.8 + ay, 2.0)]:
        px, py = _w2p(ex_w, ey_w, ox, oy)
        dd.ellipse([px - (rs + 0.6) * SS, py - (rs + 0.5) * SS, px + (rs + 0.6) * SS, py + (rs + 0.5) * SS], fill=(16, 16, 20, 255))
        dd.ellipse([px - rs * SS, py - rs * 0.75 * SS, px + rs * SS, py + rs * 0.75 * SS], fill=(er, eg, eb, 245))
    canvas = P.alpha_over(canvas, np.asarray(det, dtype=np.uint8))

    # Chiseled angular obsidian near wing with sharp stone ribs
    fw_m = Image.new("L", (W, H), 0)
    fwd = ImageDraw.Draw(fw_m)
    if airborne:
        fwd.polygon(_poly([(10, -14), (38, 19), (80, 24), (70, 8), (74, -4), (56, -14), (38, -24), (14, -26)], ox, oy), fill=255)
    else:
        fwd.polygon(_poly([(8, -12), (28, 13), (58, -8), (50, -28), (34, -38), (12, -34)], ox, oy), fill=255)
    canvas = P.alpha_over(canvas, P.shade_gouache_p434(np.asarray(fw_m, dtype=np.uint8), pal["stone"], material="obsidian", seed=seed + 35, ink_rgb=P.INK_OBSIDIAN, outline_px=2, pattern_fn=stone_pat))

    out_1x = P.downsample_clean_1x(canvas, (SOLO_W, SOLO_H))
    return P.apply_pedestal_arc_clip(out_1x, (ox, oy), arc_bottom_y=-46.0, arc_rx=42.0, arc_ry=14.5)


def _paint_gargoyle_rubble_corpse(pal: dict, seed: int) -> Tuple[np.ndarray, np.ndarray]:
    """Corpse is shattered angular obsidian rubble pile + broken carved stone head (§8.1.4 C)."""
    cw, ch, ox, oy = 180, 128, 90, 64
    W, H = cw * SS, ch * SS
    canvas = np.zeros((H, W, 4), dtype=np.uint8)

    # Ash-dust bed + 6 angular fractured obsidian slabs
    slabs = [
        [(-46, -6), (-22, 14), (-6, 4), (-26, -16)],
        [(-12, 8), (22, 16), (34, -2), (2, -12)],
        [(16, 4), (52, 8), (46, -14), (18, -18)],
        [(-32, -14), (-4, -6), (8, -22), (-24, -26)],
        [(-56, 4), (-42, 12), (-38, 0)],
        [(36, -12), (58, -6), (50, -22)],
    ]
    for si, poly_s in enumerate(slabs):
        sm = Image.new("L", (W, H), 0)
        ImageDraw.Draw(sm).polygon(_poly(poly_s, ox, oy), fill=255)
        canvas = P.alpha_over(canvas, P.shade_gouache_p434(np.asarray(sm, dtype=np.uint8), pal["stone"], material="obsidian", seed=seed + si * 9, ink_rgb=P.INK_OBSIDIAN, outline_px=2))

    # Cracked stone head block (`_dead_head`) with extinguished gold eye seam
    hm = Image.new("L", (W, H), 0)
    ImageDraw.Draw(hm).polygon(_poly([(-34, 4), (-52, 2), (-56, -10), (-36, -14), (-28, -4)], ox, oy), fill=255)
    hcanvas = P.shade_gouache_p434(np.asarray(hm, dtype=np.uint8), pal["stone"], material="obsidian", seed=seed + 71, ink_rgb=P.INK_OBSIDIAN, outline_px=2)
    return P.downsample_clean_1x(canvas, (cw, ch)), P.downsample_clean_1x(hcanvas, (cw, ch))


# ---------------------------------------------------------------------------
# 6. Species 5: 2-Phase Flamewing Wyvern Boss (`bp_flamewing_wyvern_boss` x4)
# ---------------------------------------------------------------------------

def _paint_flamewing_boss(pal: dict, airborne: bool, phase2: bool, seed: int) -> np.ndarray:
    """
    Colossal Black Pyramid Two-Phase Flamewing Wyvern Boss:
      - Phase 1 (phase2=False): folded or massive looming spread-wing volcanic dragon with chest & membrane ember cracks.
      - Phase 2 (phase2=True): permanently grounded broken-wing enraged state — half-collapsed shattered smoldering wings,
        hanging shredded wing membranes, wide-open roaring fanged jaws glowing molten hot, intensified chest furnace fissures!
    """
    W, H = BOSS_W * SS, BOSS_H * SS
    ox, oy = BOSS_OX, BOSS_OY
    canvas = np.zeros((H, W, 4), dtype=np.uint8)
    fiss = pal["fissure"]

    # 1) Far volcanic wing
    bw_m = Image.new("L", (W, H), 0)
    bwd = ImageDraw.Draw(bw_m)
    bs_m = Image.new("L", (W, H), 0)
    bsd = ImageDraw.Draw(bs_m)

    if phase2:
        # Phase-2 shattered half-collapsed smoldering wing drooping low with ragged torn cutouts!
        bwd.polygon(_poly([(-16, -10), (-34, 8), (-64, -12), (-54, -22), (-60, -34), (-38, -32), (-22, -36)], ox, oy), fill=255)
        bwd.polygon(_poly([(-54, -16), (-44, -24), (-48, -34)], ox, oy), fill=0)  # Deep ragged tear!
        P.draw_tapered_limb(bsd, _poly([(-16, -6), (-34, 8), (-56, -8)], ox, oy), [5.6 * SS, 4.4 * SS, 2.4 * SS])
    elif airborne:
        bwd.polygon(_poly([(-12, -12), (-46, 22), (-94, 28), (-84, 15), (-88, 3), (-70, -6), (-52, -16), (-20, -22)], ox, oy), fill=255)
        P.draw_tapered_limb(bsd, _poly([(-12, -6), (-46, 22), (-94, 28)], ox, oy), [5.8 * SS, 4.4 * SS, 2.2 * SS])
        P.draw_tapered_limb(bsd, _poly([(-46, 22), (-88, 3)], ox, oy), [2.6 * SS, 1.2 * SS])
        P.draw_tapered_limb(bsd, _poly([(-46, 22), (-70, -6)], ox, oy), [2.4 * SS, 1.1 * SS])
    else:
        bwd.polygon(_poly([(-16, -10), (-32, 18), (-62, -6), (-52, -26), (-34, -34)], ox, oy), fill=255)
        P.draw_tapered_limb(bsd, _poly([(-16, -6), (-32, 18), (-62, -6)], ox, oy), [5.6 * SS, 4.2 * SS, 2.2 * SS])

    canvas = P.alpha_over(canvas, P.shade_gouache_p434(np.asarray(bw_m, dtype=np.uint8), pal["mem"], material="membrane", seed=seed + 5, outline_px=2, fissure_rgb=fiss))
    canvas = P.alpha_over(canvas, P.shade_gouache_p434(np.asarray(bs_m, dtype=np.uint8), pal["scale"], material="magma_scales", seed=seed + 9, outline_px=2, fissure_rgb=fiss))

    # 2) Massive volcanic chest, jagged dorsal spines & heavy barbed tail (larger than standard adult wyvern!)
    tm = Image.new("L", (W, H), 0)
    td = ImageDraw.Draw(tm)
    td.polygon(_poly([(-48, -58), (-46, -20), (-32, 4), (4, 8), (32, 0), (46, -22), (48, -58)], ox, oy), fill=255)
    # Coiled heavy tail + volcanic mace/barb tip
    P.draw_tapered_limb(td, _poly([(22, -22), (46, -18), (64, -4), (62, 14), (50, 22)], ox, oy), [7.6 * SS, 6.0 * SS, 4.4 * SS, 3.2 * SS, 2.2 * SS])
    td.polygon(_poly([(52, 20), (40, 26), (50, 27), (56, 21)], ox, oy), fill=255)
    for sx, sy, sh in [(-8, 7, 9.5), (4, 7, 9.0), (16, 4, 8.2), (28, -3, 7.0)]:
        td.polygon(_poly([(sx - 4, sy - 2), (sx + 2, sy + sh), (sx + 4.5, sy - 2)], ox, oy), fill=255)
    t_np = np.asarray(tm, dtype=np.uint8)
    torso = P.shade_gouache_p434(t_np, pal["scale"], material="magma_scales", seed=seed + 17, outline_px=2, fissure_rgb=fiss)

    # Furnace chest core cracks (extra bright molten core in Phase 2!)
    cm = Image.new("L", (W, H), 0)
    cd = ImageDraw.Draw(cm)
    n_cracks = 5 if phase2 else 3
    for ci in range(n_cracks):
        ry = -12 - ci * 7.0
        P.draw_tapered_limb(cd, _poly([(-36 + ci, ry), (-22, ry - 3.0), (-10 - ci, ry + 0.5)], ox, oy), [1.6 * SS, (2.4 if phase2 else 1.8) * SS, 1.3 * SS])
    furnace = P.shade_gouache_p434(np.asarray(cm, dtype=np.uint8), fiss, material="hide", seed=seed + 21, ink_outline=False)
    furnace[:, :, 3] = np.minimum(furnace[:, :, 3], t_np)
    canvas = P.alpha_over(canvas, P.alpha_over(torso, furnace))

    # 3) Powerful volcanic neck & 3/4 binocular horned dragon skull (Phase-2 lunges lower with wide-open roaring molten jaws!)
    ay = -3.0 if phase2 else (-1.5 if airborne else 0.0)
    nm = Image.new("L", (W, H), 0)
    nd = ImageDraw.Draw(nm)
    P.draw_tapered_limb(nd, _poly([(-22, -16), (-40, -6 + ay), (-56, 3 + ay)], ox, oy), [14.0 * SS, 12.0 * SS, 10.2 * SS])
    # Swept volcanic horns (kept <= +23 px grounded!)
    nd.polygon(_poly([(-54, 10 + ay), (-44, 22 + ay), (-46, 8 + ay)], ox, oy), fill=255)
    nd.polygon(_poly([(-47, 11 + ay), (-36, 23 + ay), (-39, 8 + ay)], ox, oy), fill=255)
    # Upper draconic skull & snout
    nd.polygon(_poly([(-46, 1 + ay), (-48, 13 + ay), (-68, 11 + ay), (-82, 4 + ay), (-79, -2 + ay), (-56, -3 + ay)], ox, oy), fill=255)
    # Lower jaw (wide open roaring at -15 px in Phase 2 vs parted -9 px in Phase 1!)
    jaw_drop = -15.5 if phase2 else -9.5
    nd.polygon(_poly([(-50, -3 + ay), (-76, jaw_drop + 3 + ay), (-72, jaw_drop + ay), (-48, -8 + ay)], ox, oy), fill=255)
    canvas = P.alpha_over(canvas, P.shade_gouache_p434(np.asarray(nm, dtype=np.uint8), pal["scale"], material="magma_scales", seed=seed + 29, outline_px=2, fissure_rgb=fiss))

    # Glowing furnace throat + fangs + 3/4 binocular molten dragon eyes
    det = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    dd = ImageDraw.Draw(det)
    if phase2:
        dd.polygon(_poly([(-76, -2 + ay), (-54, -3 + ay), (-56, -10 + ay), (-73, -11 + ay)], ox, oy), fill=(*fiss, 235))
    for fx in (-76.0, -69.0, -62.0):
        dd.polygon(_poly([(fx - 1.3, -1.8 + ay), (fx - 0.3, -6.2 + ay), (fx + 1.3, -2.0 + ay)], ox, oy), fill=(224, 212, 186, 255))
    er, eg, eb = pal["eye"]
    for ex_w, ey_w, rs in [(-66.0, 6.2 + ay, 1.8), (-57.5, 5.8 + ay, 2.4)]:
        px, py = _w2p(ex_w, ey_w, ox, oy)
        dd.ellipse([px - (rs + 0.7) * SS, py - (rs + 0.5) * SS, px + (rs + 0.7) * SS, py + (rs + 0.5) * SS], fill=(18, 14, 14, 255))
        dd.ellipse([px - rs * SS, py - rs * 0.75 * SS, px + rs * SS, py + rs * 0.75 * SS], fill=(er, eg, eb, 255))
    canvas = P.alpha_over(canvas, np.asarray(det, dtype=np.uint8))

    # 4) Near volcanic wing (looming spread in Phase 1 airborne; broken half-collapsed in Phase 2!)
    fw_m = Image.new("L", (W, H), 0)
    fwd = ImageDraw.Draw(fw_m)
    fs_m = Image.new("L", (W, H), 0)
    fsd = ImageDraw.Draw(fs_m)

    if phase2:
        # Phase-2 broken fractured wing: snapped main wing bone jutting out + shredded hanging membrane!
        fwd.polygon(_poly([(8, -16), (34, 4), (66, -16), (54, -24), (58, -40), (38, -34), (26, -44), (10, -36)], ox, oy), fill=255)
        fwd.polygon(_poly([(52, -18), (40, -28), (46, -38)], ox, oy), fill=0)  # Large shredded membrane gap!
        # Snapped wing-bone spar + jagged broken bone stub
        P.draw_tapered_limb(fsd, _poly([(10, -10), (34, 4), (50, -4)], ox, oy), [6.0 * SS, 4.8 * SS, 3.2 * SS])
        P.draw_tapered_limb(fsd, _poly([(48, -6), (66, -18)], ox, oy), [2.6 * SS, 1.4 * SS])
    elif airborne:
        fwd.polygon(_poly([(12, -18), (50, 20), (96, 28), (86, 15), (92, 2), (74, -8), (54, -20), (18, -26)], ox, oy), fill=255)
        P.draw_tapered_limb(fsd, _poly([(14, -10), (50, 20), (96, 28)], ox, oy), [6.0 * SS, 4.5 * SS, 2.3 * SS])
        P.draw_tapered_limb(fsd, _poly([(50, 20), (92, 2)], ox, oy), [2.6 * SS, 1.2 * SS])
        P.draw_tapered_limb(fsd, _poly([(50, 20), (74, -8)], ox, oy), [2.4 * SS, 1.1 * SS])
    else:
        fwd.polygon(_poly([(8, -16), (34, 10), (70, -18), (58, -34), (38, -42), (12, -36)], ox, oy), fill=255)
        P.draw_tapered_limb(fsd, _poly([(10, -10), (34, 10), (70, -18)], ox, oy), [5.8 * SS, 4.4 * SS, 2.3 * SS])

    canvas = P.alpha_over(canvas, P.shade_gouache_p434(np.asarray(fw_m, dtype=np.uint8), pal["mem"], material="membrane", seed=seed + 37, outline_px=2, fissure_rgb=fiss))
    canvas = P.alpha_over(canvas, P.shade_gouache_p434(np.asarray(fs_m, dtype=np.uint8), pal["scale"], material="magma_scales", seed=seed + 41, outline_px=2, fissure_rgb=fiss))

    out_1x = P.downsample_clean_1x(canvas, (BOSS_W, BOSS_H))
    return P.apply_pedestal_arc_clip(out_1x, (ox, oy), arc_bottom_y=-46.0, arc_rx=49.0, arc_ry=15.5)


def _paint_flamewing_boss_corpse(pal: dict, seed: int) -> Tuple[np.ndarray, np.ndarray]:
    """Phase-2 shattered-wing volcanic dragon corpse sprawling across the ground (§8.1.4 C)."""
    cw, ch, ox, oy = 204, 140, 102, 70
    W, H = cw * SS, ch * SS
    canvas = np.zeros((H, W, 4), dtype=np.uint8)

    # Cooling ash & ember scorch bed
    sm = Image.new("L", (W, H), 0)
    ImageDraw.Draw(sm).ellipse([_w2p(-64, 20, ox, oy)[0], _w2p(-64, 20, ox, oy)[1], _w2p(62, -28, ox, oy)[0], _w2p(62, -28, ox, oy)[1]], fill=190)
    canvas = P.alpha_over(canvas, P.shade_gouache_p434(np.asarray(sm, dtype=np.uint8), (32, 24, 22), material="hide", seed=seed + 1, ink_outline=False))

    # Torn Phase-2 broken wings sprawled flat
    wm = Image.new("L", (W, H), 0)
    wd = ImageDraw.Draw(wm)
    wd.polygon(_poly([(-18, 6), (-54, 34), (-82, 18), (-64, 2), (-72, -10), (-40, -8)], ox, oy), fill=255)
    wd.polygon(_poly([(6, -4), (54, 28), (84, 8), (62, -12), (68, -24), (28, -26)], ox, oy), fill=255)
    canvas = P.alpha_over(canvas, P.shade_gouache_p434(np.asarray(wm, dtype=np.uint8), pal["mem"], material="membrane", seed=seed + 5, outline_px=2, fissure_rgb=pal["fissure"]))

    # Massive collapsed volcanic ribcage & barbed tail
    tm = Image.new("L", (W, H), 0)
    P.draw_tapered_limb(ImageDraw.Draw(tm), _poly([(-42, -4), (-10, 4), (26, -6), (64, -20)], ox, oy), [15.5 * SS, 17.5 * SS, 11.5 * SS, 3.5 * SS])
    canvas = P.alpha_over(canvas, P.shade_gouache_p434(np.asarray(tm, dtype=np.uint8), pal["scale"], material="magma_scales", seed=seed + 11, outline_px=2, fissure_rgb=pal["fissure"]))

    # Severed horned boss skull (`_dead_head`)
    hm = Image.new("L", (W, H), 0)
    hd = ImageDraw.Draw(hm)
    hd.polygon(_poly([(-44, 4), (-74, 0), (-78, -12), (-46, -15)], ox, oy), fill=255)
    hd.polygon(_poly([(-52, 4), (-42, 13), (-46, 2)], ox, oy), fill=255)
    hcanvas = P.shade_gouache_p434(np.asarray(hm, dtype=np.uint8), pal["scale"], material="magma_scales", seed=seed + 17, outline_px=2, fissure_rgb=pal["fissure"])
    return P.downsample_clean_1x(canvas, (cw, ch)), P.downsample_clean_1x(hcanvas, (cw, ch))


# ---------------------------------------------------------------------------
# 7. Public Builder for All 5 P4-3 & P4-4 Solo Flyers
# ---------------------------------------------------------------------------

def build_p4_34_solo_flyers(staged_dir: Path) -> dict:
    entries: List[dict] = []
    orient_entries: List[dict] = []
    audit: Dict[str, dict] = {}
    samples: Dict[str, np.ndarray] = {}

    van_arr_im, van_arr_meta = P.load_vanilla_sprite("bust_body_01_dead_arrows")
    van_jav_im, van_jav_meta = P.load_vanilla_sprite("bust_body_01_dead_javelin")

    def add_dead_projectiles(b_root: str, cw: int = 180, ch: int = 128) -> None:
        arr_np = np.asarray(van_arr_im, dtype=np.uint8).copy()
        jav_np = np.asarray(van_jav_im, dtype=np.uint8).copy()
        entries.append({"name": f"{b_root}_dead_arrows", "img": Image.fromarray(arr_np, mode="RGBA"), "rgba": arr_np, "canvas": (cw, ch), "xy": tuple(van_arr_meta["xy"])})
        entries.append({"name": f"{b_root}_dead_javelin", "img": Image.fromarray(jav_np, mode="RGBA"), "rgba": jav_np, "canvas": (cw, ch), "xy": tuple(van_jav_meta["xy"])})

    def save_orient_and_pet(sp_id: str, sfx: str, air_1x: np.ndarray, fold_1x: np.ndarray, pet_aliases: Sequence[str]) -> None:
        o70 = P.render_icon_70x70_from_bust(air_1x, badge_kind="none")
        op = staged_dir / "gfx/ui/orientation" / f"{sp_id}{sfx}_orientation.png"
        op.parent.mkdir(parents=True, exist_ok=True)
        o70.save(op, optimize=True)
        o46 = o70.resize((46, 46), Image.Resampling.LANCZOS)
        orient_entries.append({"name": f"{sp_id}{sfx}_orientation", "img": o46, "rgba": np.asarray(o46, dtype=np.uint8), "canvas": (46, 46), "xy": (-23.0, 23.0, -23.0, 23.0)})

        if pet_aliases:
            p70 = P.render_icon_70x70_from_bust(fold_1x, badge_kind="soulbound")
            pdir = staged_dir / "gfx/ui/items/accessory/companions"
            pdir.mkdir(parents=True, exist_ok=True)
            for palias in pet_aliases:
                p70.save(pdir / f"pale_pet_{palias}{sfx}_70x70.png", optimize=True)

    # --- 1) vampiric_bat & 2) rf_draugr_frost_raven ---
    standard_species = [
        ("vampiric_bat", VAMPIRIC_BAT_VARIANTS, _paint_vampiric_bat, _paint_vampiric_bat_corpse, "blood", False, ["vampiric_bat"], 5100),
        ("rf_draugr_frost_raven", FROST_RAVEN_VARIANTS, _paint_frost_raven, _paint_frost_raven_corpse, "bone", True, ["rf_draugr_frost_raven", "frost_raven"], 5300),
    ]
    for sp_id, vlist, fn_live, fn_dead, inj_mode, is_und, pet_names, seed0 in standard_species:
        folds, airs = [], []
        for vi, pal in enumerate(vlist):
            sfx = pal["tag"]
            b_root = f"bust_{sp_id}{sfx}"
            f1x = fn_live(pal, False, seed0)
            a1x = fn_live(pal, True, seed0 + 10)
            fwd = P.carve_wing_injury_damage(f1x, undead=is_und, airborne=False, seed=seed0 + vi)
            awd = P.carve_wing_injury_damage(a1x, undead=is_und, airborne=True, seed=seed0 + 40 + vi)
            dead_1x, dhead_1x = fn_dead(pal, seed0 + vi)

            folds.append(f1x)
            airs.append(a1x)
            e_f = P.trim_sprite_to_entry(f1x, (SOLO_OX, SOLO_OY), b_root)
            e_a = P.trim_sprite_to_entry(a1x, (SOLO_OX, SOLO_OY), f"{b_root}_air")
            entries.extend([
                e_f, e_a,
                P.trim_sprite_to_entry(fwd, (SOLO_OX, SOLO_OY), f"{b_root}_wingdmg"),
                P.trim_sprite_to_entry(awd, (SOLO_OX, SOLO_OY), f"{b_root}_air_wingdmg"),
                P.trim_sprite_to_entry(dead_1x, (90, 64), f"{b_root}_dead"),
                P.trim_sprite_to_entry(dhead_1x, (90, 64), f"{b_root}_dead_head"),
            ])
            add_dead_projectiles(b_root)
            save_orient_and_pet(sp_id, sfx, a1x, f1x, pet_names)
            samples[f"{sp_id}_v{vi}_fold"] = f1x
            samples[f"{sp_id}_v{vi}_air"] = a1x
            samples[f"{sp_id}_v{vi}_wd"] = awd
            samples[f"{sp_id}_v{vi}_dead"] = P.alpha_over(dead_1x, dhead_1x)

            ped = P.audit_pedestal_fit(f1x, (SOLO_OX, SOLO_OY), arc_bottom_y=-46.0, arc_rx=39.0, arc_ry=14.0)
            qf, qa, qwd = P.audit_rgba_quality(f1x), P.audit_rgba_quality(a1x), P.audit_rgba_quality(fwd)
            assert ped["tilt_deg"] <= 0.5 and ped["mean_dy"] <= 0.7 and ped["miss"] == 0, f"Pedestal fail {b_root}: {ped}"
            assert e_f["xy"][3] <= 26.0, f"{b_root} head top {e_f['xy'][3]} exceeds HP-bar budget"
            assert qf["neon_spill"] + qa["neon_spill"] == 0 and qf["white_edge_px"] + qa["white_edge_px"] == 0
            assert qwd["opaque_px"] < qf["opaque_px"] * 0.96
            audit[b_root] = {"pedestal": ped, "top_y": e_f["xy"][3], "folded_px": qf["opaque_px"], "wingdmg_px": qwd["opaque_px"]}

        ious = [round(P.compute_mask_iou(folds[0], folds[k]), 4) for k in range(1, 4)]
        assert min(ious) >= 0.97, f"{sp_id} IoU < 0.97: {ious}"
        audit[f"{sp_id}_ious"] = ious

        entries.append(P.trim_sprite_to_entry(_injury_overlay(folds[0], inj_mode, seed0 + 77), (SOLO_OX, SOLO_OY), f"bust_{sp_id}_injured"))
        entries.append(P.trim_sprite_to_entry(_injury_overlay(airs[0], inj_mode, seed0 + 88), (SOLO_OX, SOLO_OY), f"bust_{sp_id}_air_injured"))
        bp = Image.new("RGBA", (80, 48), (0, 0, 0, 0))
        ImageDraw.Draw(bp).ellipse([10, 12, 70, 38], fill=(42, 34, 30, 195) if is_und else (78, 16, 16, 215))
        entries.append({"name": f"bust_{sp_id}_head_bloodpool", "img": bp, "rgba": np.asarray(bp, dtype=np.uint8), "canvas": (180, 128), "xy": (-40.0, 40.0, -48.0, 0.0)})

    # --- 3) pale_barrow_crows (4-5 distinct crows; wingdmg = 1 fewer crow; corpse = scattered crows & feathers) ---
    sp_crows = "pale_barrow_crows"
    c_folds, c_airs = [], []
    for vi, pal in enumerate(BARROW_CROWS_VARIANTS):
        sfx = pal["tag"]
        b_root = f"bust_{sp_crows}{sfx}"
        f1x = _paint_barrow_crows(pal, airborne=False, wing_injured=False, seed=5500 + vi * 20)
        a1x = _paint_barrow_crows(pal, airborne=True, wing_injured=False, seed=5510 + vi * 20)
        fwd = _paint_barrow_crows(pal, airborne=False, wing_injured=True, seed=5500 + vi * 20)
        awd = _paint_barrow_crows(pal, airborne=True, wing_injured=True, seed=5510 + vi * 20)
        dead_1x, dhead_1x = _paint_barrow_crows_corpse(pal, 5580 + vi * 15)

        c_folds.append(f1x)
        c_airs.append(a1x)
        e_f = P.trim_sprite_to_entry(f1x, (SOLO_OX, SOLO_OY), b_root)
        entries.extend([
            e_f,
            P.trim_sprite_to_entry(a1x, (SOLO_OX, SOLO_OY), f"{b_root}_air"),
            P.trim_sprite_to_entry(fwd, (SOLO_OX, SOLO_OY), f"{b_root}_wingdmg"),
            P.trim_sprite_to_entry(awd, (SOLO_OX, SOLO_OY), f"{b_root}_air_wingdmg"),
            P.trim_sprite_to_entry(dead_1x, (90, 64), f"{b_root}_dead"),
            P.trim_sprite_to_entry(dhead_1x, (90, 64), f"{b_root}_dead_head"),
        ])
        add_dead_projectiles(b_root)
        save_orient_and_pet(sp_crows, sfx, a1x, f1x, ["pale_barrow_crows", "barrow_crows"])
        samples[f"{sp_crows}_v{vi}_fold"] = f1x
        samples[f"{sp_crows}_v{vi}_air"] = a1x
        samples[f"{sp_crows}_v{vi}_wd"] = awd
        samples[f"{sp_crows}_v{vi}_dead"] = P.alpha_over(dead_1x, dhead_1x)

        ped = P.audit_pedestal_fit(f1x, (SOLO_OX, SOLO_OY), arc_bottom_y=-46.0, arc_rx=39.0, arc_ry=14.0)
        qf, qwd = P.audit_rgba_quality(f1x), P.audit_rgba_quality(fwd)
        assert ped["tilt_deg"] <= 0.5 and ped["mean_dy"] <= 0.7 and ped["miss"] == 0, f"Pedestal fail {b_root}: {ped}"
        assert qwd["opaque_px"] < qf["opaque_px"] * 0.94, f"{b_root} 1-fewer-crow wingdmg not distinct"
        assert qf["neon_spill"] == 0 and qf["white_edge_px"] == 0
        audit[b_root] = {"pedestal": ped, "crow_count": len(pal["crows"]), "wingdmg_crow_count": len(pal["crows"]) - 1, "folded_px": qf["opaque_px"], "wingdmg_px": qwd["opaque_px"]}

    entries.append(P.trim_sprite_to_entry(_injury_overlay(c_folds[0], "bone", 5591), (SOLO_OX, SOLO_OY), f"bust_{sp_crows}_injured"))
    entries.append(P.trim_sprite_to_entry(_injury_overlay(c_airs[0], "bone", 5592), (SOLO_OX, SOLO_OY), f"bust_{sp_crows}_air_injured"))
    bp_c = Image.new("RGBA", (80, 48), (0, 0, 0, 0))
    ImageDraw.Draw(bp_c).ellipse([12, 14, 68, 36], fill=(34, 36, 40, 175))
    entries.append({"name": f"bust_{sp_crows}_head_bloodpool", "img": bp_c, "rgba": np.asarray(bp_c, dtype=np.uint8), "canvas": (180, 128), "xy": (-40.0, 40.0, -48.0, 0.0)})

    # --- 4) bp_gargoyle (4 obsidian faces; wingdmg = snapped stone wing; corpse = shattered rubble) ---
    sp_garg = "bp_gargoyle"
    g_folds, g_airs = [], []
    for vi, pal in enumerate(GARGOYLE_VARIANTS):
        sfx = pal["tag"]
        b_root = f"bust_{sp_garg}{sfx}"
        f1x = _paint_gargoyle(pal, airborne=False, seed=5700 + vi * 20)
        a1x = _paint_gargoyle(pal, airborne=True, seed=5710 + vi * 20)
        fwd = P.carve_stone_wing_snap(f1x, airborne=False, seed=5750 + vi)
        awd = P.carve_stone_wing_snap(a1x, airborne=True, seed=5760 + vi)
        dead_1x, dhead_1x = _paint_gargoyle_rubble_corpse(pal, 5780 + vi * 15)

        g_folds.append(f1x)
        g_airs.append(a1x)
        e_f = P.trim_sprite_to_entry(f1x, (SOLO_OX, SOLO_OY), b_root)
        entries.extend([
            e_f,
            P.trim_sprite_to_entry(a1x, (SOLO_OX, SOLO_OY), f"{b_root}_air"),
            P.trim_sprite_to_entry(fwd, (SOLO_OX, SOLO_OY), f"{b_root}_wingdmg"),
            P.trim_sprite_to_entry(awd, (SOLO_OX, SOLO_OY), f"{b_root}_air_wingdmg"),
            P.trim_sprite_to_entry(dead_1x, (90, 64), f"{b_root}_dead"),
            P.trim_sprite_to_entry(dhead_1x, (90, 64), f"{b_root}_dead_head"),
        ])
        add_dead_projectiles(b_root)
        save_orient_and_pet(sp_garg, sfx, a1x, f1x, [])
        samples[f"{sp_garg}_v{vi}_fold"] = f1x
        samples[f"{sp_garg}_v{vi}_air"] = a1x
        samples[f"{sp_garg}_v{vi}_wd"] = awd
        samples[f"{sp_garg}_v{vi}_dead"] = P.alpha_over(dead_1x, dhead_1x)

        ped = P.audit_pedestal_fit(f1x, (SOLO_OX, SOLO_OY), arc_bottom_y=-46.0, arc_rx=42.0, arc_ry=14.5)
        qf, qwd = P.audit_rgba_quality(f1x), P.audit_rgba_quality(fwd)
        assert ped["tilt_deg"] <= 0.5 and ped["mean_dy"] <= 0.7 and ped["miss"] == 0, f"Pedestal fail {b_root}: {ped}"
        assert qwd["opaque_px"] < qf["opaque_px"] * 0.93, f"{b_root} snapped stone wing too subtle"
        assert qf["neon_spill"] == 0 and qf["white_edge_px"] == 0
        audit[b_root] = {"pedestal": ped, "face": pal["face"], "top_y": e_f["xy"][3], "folded_px": qf["opaque_px"], "wingdmg_px": qwd["opaque_px"]}

    entries.append(P.trim_sprite_to_entry(_injury_overlay(g_folds[0], "stone", 5791), (SOLO_OX, SOLO_OY), f"bust_{sp_garg}_injured"))
    entries.append(P.trim_sprite_to_entry(_injury_overlay(g_airs[0], "stone", 5792), (SOLO_OX, SOLO_OY), f"bust_{sp_garg}_air_injured"))
    bp_g = Image.new("RGBA", (80, 48), (0, 0, 0, 0))
    ImageDraw.Draw(bp_g).ellipse([12, 14, 68, 36], fill=(54, 52, 50, 195))
    entries.append({"name": f"bust_{sp_garg}_head_bloodpool", "img": bp_g, "rgba": np.asarray(bp_g, dtype=np.uint8), "canvas": (180, 128), "xy": (-40.0, 40.0, -48.0, 0.0)})

    # --- 5) bp_flamewing_wyvern_boss (TWO Complete Sets per Variant: Phase-1 + Phase-2 Enraged + Phase-2 Corpse!) ---
    sp_boss = "bp_flamewing_wyvern_boss"
    p1_folds, p1_airs, p2_grounds = [], [], []
    for vi, pal in enumerate(FLAMEWING_BOSS_VARIANTS):
        sfx = pal["tag"]
        b_p1 = f"bust_{sp_boss}{sfx}"
        f_p1 = _paint_flamewing_boss(pal, airborne=False, phase2=False, seed=6100)
        a_p1 = _paint_flamewing_boss(pal, airborne=True, phase2=False, seed=6110)
        fwd_p1 = P.carve_wing_injury_damage(f_p1, undead=False, airborne=False, seed=6120 + vi)
        awd_p1 = P.carve_wing_injury_damage(a_p1, undead=False, airborne=True, seed=6130 + vi)

        # Phase-2 broken-wing enraged grounded set!
        g_p2 = _paint_flamewing_boss(pal, airborne=False, phase2=True, seed=6200)
        gwd_p2 = P.carve_wing_injury_damage(g_p2, undead=False, airborne=False, seed=6220 + vi)
        dead_p2, dhead_p2 = _paint_flamewing_boss_corpse(pal, 6260 + vi)

        p1_folds.append(f_p1)
        p1_airs.append(a_p1)
        p2_grounds.append(g_p2)

        e_p1 = P.trim_sprite_to_entry(f_p1, (BOSS_OX, BOSS_OY), b_p1)
        e_p2 = P.trim_sprite_to_entry(g_p2, (BOSS_OX, BOSS_OY), f"bust_{sp_boss}_p2{sfx}")
        entries.extend([
            e_p1,
            P.trim_sprite_to_entry(a_p1, (BOSS_OX, BOSS_OY), f"{b_p1}_air"),
            P.trim_sprite_to_entry(fwd_p1, (BOSS_OX, BOSS_OY), f"{b_p1}_wingdmg"),
            P.trim_sprite_to_entry(awd_p1, (BOSS_OX, BOSS_OY), f"{b_p1}_air_wingdmg"),
            # Phase-2 primary `_p2{sfx}` + `_phase2{sfx}` + `{sfx}_p2` aliases so any script brush convention resolves!
            e_p2,
            P.trim_sprite_to_entry(gwd_p2.copy(), (BOSS_OX, BOSS_OY), f"bust_{sp_boss}_p2{sfx}_wingdmg"),
            P.trim_sprite_to_entry(g_p2.copy(), (BOSS_OX, BOSS_OY), f"bust_{sp_boss}_phase2{sfx}"),
            P.trim_sprite_to_entry(gwd_p2.copy(), (BOSS_OX, BOSS_OY), f"bust_{sp_boss}_phase2{sfx}_wingdmg"),
            # Phase-2 corpse for both base boss root & _p2 root!
            P.trim_sprite_to_entry(dead_p2, (102, 70), f"{b_p1}_dead"),
            P.trim_sprite_to_entry(dhead_p2, (102, 70), f"{b_p1}_dead_head"),
            P.trim_sprite_to_entry(dead_p2.copy(), (102, 70), f"bust_{sp_boss}_p2{sfx}_dead"),
            P.trim_sprite_to_entry(dhead_p2.copy(), (102, 70), f"bust_{sp_boss}_p2{sfx}_dead_head"),
        ])
        if sfx != "":
            entries.append(P.trim_sprite_to_entry(g_p2.copy(), (BOSS_OX, BOSS_OY), f"{b_p1}_p2"))
        add_dead_projectiles(b_p1, 204, 140)
        add_dead_projectiles(f"bust_{sp_boss}_p2{sfx}", 204, 140)

        save_orient_and_pet(sp_boss, sfx, a_p1, f_p1, [])
        save_orient_and_pet(f"{sp_boss}_p2", sfx, g_p2, g_p2, [])

        samples[f"{sp_boss}_v{vi}_p1_air"] = a_p1
        samples[f"{sp_boss}_v{vi}_p1_fold"] = f_p1
        samples[f"{sp_boss}_v{vi}_p2"] = g_p2
        samples[f"{sp_boss}_v{vi}_dead"] = P.alpha_over(dead_p2, dhead_p2)

        ped1 = P.audit_pedestal_fit(f_p1, (BOSS_OX, BOSS_OY), arc_bottom_y=-46.0, arc_rx=49.0, arc_ry=15.5)
        ped2 = P.audit_pedestal_fit(g_p2, (BOSS_OX, BOSS_OY), arc_bottom_y=-46.0, arc_rx=49.0, arc_ry=15.5)
        qp1, qp2 = P.audit_rgba_quality(a_p1), P.audit_rgba_quality(g_p2)
        assert ped1["tilt_deg"] <= 0.5 and ped1["miss"] == 0, f"Boss P1 pedestal fail: {ped1}"
        assert ped2["tilt_deg"] <= 0.5 and ped2["miss"] == 0, f"Boss P2 pedestal fail: {ped2}"
        assert qp1["neon_spill"] + qp2["neon_spill"] == 0 and qp1["white_edge_px"] + qp2["white_edge_px"] == 0
        audit[b_p1] = {"p1_pedestal": ped1, "p2_pedestal": ped2, "p1_top_y": e_p1["xy"][3], "p2_top_y": e_p2["xy"][3]}

    ious_p1 = [round(P.compute_mask_iou(p1_folds[0], p1_folds[k]), 4) for k in range(1, 4)]
    ious_p2 = [round(P.compute_mask_iou(p2_grounds[0], p2_grounds[k]), 4) for k in range(1, 4)]
    assert min(ious_p1) >= 0.97 and min(ious_p2) >= 0.97, f"Boss IoU fail: {ious_p1} / {ious_p2}"
    audit[f"{sp_boss}_p1_ious"] = ious_p1
    audit[f"{sp_boss}_p2_ious"] = ious_p2

    entries.append(P.trim_sprite_to_entry(_injury_overlay(p1_folds[0], "magma", 6301), (BOSS_OX, BOSS_OY), f"bust_{sp_boss}_injured"))
    entries.append(P.trim_sprite_to_entry(_injury_overlay(p1_airs[0], "magma", 6302), (BOSS_OX, BOSS_OY), f"bust_{sp_boss}_air_injured"))
    entries.append(P.trim_sprite_to_entry(_injury_overlay(p2_grounds[0], "magma", 6303), (BOSS_OX, BOSS_OY), f"bust_{sp_boss}_p2_injured"))
    bp_b = Image.new("RGBA", (104, 60), (0, 0, 0, 0))
    ImageDraw.Draw(bp_b).ellipse([10, 14, 94, 48], fill=(64, 24, 18, 220))
    entries.append({"name": f"bust_{sp_boss}_head_bloodpool", "img": bp_b, "rgba": np.asarray(bp_b, dtype=np.uint8), "canvas": (204, 140), "xy": (-52.0, 52.0, -60.0, 0.0)})
    entries.append({"name": f"bust_{sp_boss}_p2_head_bloodpool", "img": bp_b.copy(), "rgba": np.asarray(bp_b, dtype=np.uint8).copy(), "canvas": (204, 140), "xy": (-52.0, 52.0, -60.0, 0.0)})

    pack_info = P.pack_brush_v17(
        entries,
        staged_dir / "brushes/pale_dark_endgame_beasts.brush",
        staged_dir / "gfx/pale_dark_endgame_beasts.png",
        "gfx/pale_dark_endgame_beasts.png",
        category_byte=1,
    )
    return {
        "brush_info": pack_info,
        "audit": audit,
        "orient_entries": orient_entries,
        "samples": samples,
    }
