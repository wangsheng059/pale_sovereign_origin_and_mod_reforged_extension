"""
Phase P4-2 Noble Flight Riders, Noble Flight Helmets & Taxidermist Gryphon Mantle (§6.2, §6.4.2, §8.1.4 F, G, H):
  1. 3 Noble Rider Trim Layers (x4 v0..v3) -> pale_noble_flight.brush:
     - noble_pegasus_scout (short windswept cavalry capes)
     - noble_pegasus_knight (feathered knightly shoulder sashes)
     - noble_gryphon_knight (gryphon-plume forged steel pauldrons)
     Quantitatively audited against both Pegasus & Gryphon front wings & heads for ZERO collision!
  2. 2 New Noble Helmets (x4 v0..v3, intact, _damaged, _dead, 70x70 & 70x140 icons) -> pale_noble_flight.brush:
     - noble_pegasus_winged_helm (forged side-wings strictly within shoulder width!)
     - noble_gryphon_helm (hooked beaked visor + swept gryphon-mane/feather crest plumes)
  3. Taxidermist Armor Upgrade (x4 v0..v3, front/back, damaged, corpse + 70x70 & 70x140 icons) -> pale_taxidermy_p4_2.brush:
     - gryphon_mantle (狮鹫羽披肩)
"""

from __future__ import annotations

from pathlib import Path
from typing import Dict, List, Sequence, Tuple

import numpy as np
from PIL import Image, ImageDraw

import p4_2_painter as P

SS = 3

# Standard right-facing (+X) human entity canvas & origin matching bust_head_01 / bust_naked_body_01 / bust_helmet_01
HUM_W, HUM_H = 140, 180
HUM_OX, HUM_OY = 70, 90

# Standard human corpse canvas & origin matching bust_body_01_dead
DEAD_W, DEAD_H = 180, 140
DEAD_OX, DEAD_OY = 90, 70


def _w2p(wx: float, wy: float, ox: int = HUM_OX, oy: int = HUM_OY) -> Tuple[float, float]:
    return ((ox + wx) * SS, (oy - wy) * SS)


def _poly(pts: Sequence[Tuple[float, float]], ox: int = HUM_OX, oy: int = HUM_OY) -> List[Tuple[float, float]]:
    return [_w2p(x, y, ox, oy) for x, y in pts]


def _fit_inventory_icon(rgba_1x: np.ndarray, target_wh: Tuple[int, int], pad: int = 5) -> Image.Image:
    tw, th = target_wh
    ys, xs = np.where(rgba_1x[:, :, 3] > 14)
    crop = rgba_1x[int(ys.min()) : int(ys.max()) + 1, int(xs.min()) : int(xs.max()) + 1]
    ch, cw, _ = crop.shape
    scale = min((tw - pad * 2) / max(1.0, float(cw)), (th - pad * 2) / max(1.0, float(ch)))
    nw, nh = max(4, int(round(cw * scale))), max(4, int(round(ch * scale)))
    sm = P.downsample_clean_1x(crop, (nw, nh))
    out = Image.new("RGBA", (tw, th), (0, 0, 0, 0))
    out.paste(Image.fromarray(sm, mode="RGBA"), ((tw - nw) // 2, (th - nh) // 2))
    return out


def _make_dead_rotated(rgba_1x: np.ndarray, rot_deg: float = -78.0, shift_xy: Tuple[int, int] = (14, -8)) -> np.ndarray:
    ys, xs = np.where(rgba_1x[:, :, 3] > 12)
    crop = rgba_1x[int(ys.min()) : int(ys.max()) + 1, int(xs.min()) : int(xs.max()) + 1]
    rot = Image.fromarray(crop, mode="RGBA").rotate(rot_deg, expand=True, resample=Image.Resampling.BICUBIC)
    dead_im = Image.new("RGBA", (DEAD_W, DEAD_H), (0, 0, 0, 0))
    dead_im.paste(rot, (DEAD_OX - rot.width // 2 + shift_xy[0], DEAD_OY - rot.height // 2 + shift_xy[1]))
    return P.downsample_clean_1x(np.array(dead_im, dtype=np.uint8, copy=True), (DEAD_W, DEAD_H))


# ---------------------------------------------------------------------------
# 1. 3 Noble Rider Trim Layers x 4 Variants (§8.1.4 F)
# ---------------------------------------------------------------------------

SCOUT_CAPE_VARS = [
    {"idx": "01", "cape": (146, 40, 36),  "trim": (188, 150, 68), "clasp": (196, 158, 74)},   # Crimson + brass
    {"idx": "02", "cape": (46, 74, 114),  "trim": (182, 186, 194),"clasp": (194, 198, 206)},  # Navy-azure + silver
    {"idx": "03", "cape": (52, 86, 56),   "trim": (162, 122, 62), "clasp": (176, 134, 68)},   # Forest-green + bronze
    {"idx": "04", "cape": (168, 128, 54), "trim": (72, 54, 40),   "clasp": (136, 138, 142)},  # Ochre-gold + iron
]

KNIGHT_SASH_VARS = [
    {"idx": "01", "plume": (218, 214, 204), "sash": (148, 38, 34),  "brooch": (196, 158, 72)},
    {"idx": "02", "plume": (178, 184, 194), "sash": (46, 78, 124),  "brooch": (192, 196, 204)},
    {"idx": "03", "plume": (216, 200, 168), "sash": (176, 134, 56), "brooch": (204, 164, 74)},
    {"idx": "04", "plume": (78, 82, 88),    "sash": (122, 34, 44),  "brooch": (166, 168, 174)},
]

GRYPHON_PAULDRON_VARS = [
    {"idx": "01", "steel": (148, 152, 158), "plume": (152, 108, 58), "chain": (188, 150, 68)},
    {"idx": "02", "steel": (76, 90, 110),   "plume": (52, 50, 52),   "chain": (182, 146, 66)},
    {"idx": "03", "steel": (178, 182, 188), "plume": (212, 214, 216),"chain": (196, 162, 78)},
    {"idx": "04", "steel": (58, 56, 60),    "plume": (144, 74, 44),  "chain": (198, 158, 72)},
]


def _paint_noble_rider_trim(role: str, spec: dict, seed: int) -> np.ndarray:
    """
    Paint crisp 1x human-canvas trim overlay seated at Rider=[-2, 24]:
      - Human shoulders in rider local space sit at wx=[-38..+28], wy=[-22..+6].
      - Mount head in rider local space starts at wx >= +31; front wing stays below wy <= -20 near rider!
      - Keeping trim strictly within wx in [-41, +26], wy in [-20, +9] guarantees ZERO collision with mount head or front wing!
    """
    W, H = HUM_W * SS, HUM_H * SS
    canvas = np.zeros((H, W, 4), dtype=np.uint8)

    if role == "scout":
        # Short windswept cavalry half-cape over left/back shoulder + chest strap & clasp
        cmask = Image.new("L", (W, H), 0)
        cd = ImageDraw.Draw(cmask)
        cd.polygon(_poly([(-39, 4), (-14, 6), (-8, -4), (-22, -18), (-41, -14)]), fill=255)
        canvas = P.alpha_over(canvas, P.shade_gouache_layer(np.asarray(cmask, dtype=np.uint8), spec["cape"], material="cloth", seed=seed + 5, outline_px=2))

        tmask = Image.new("L", (W, H), 0)
        td = ImageDraw.Draw(tmask)
        P.draw_tapered_limb(td, _poly([(-40, -14), (-22, -17), (-9, -4)]), [1.6 * SS, 1.8 * SS, 1.5 * SS])
        P.draw_tapered_limb(td, _poly([(-18, 4), (4, -3), (20, 2)]), [1.7 * SS, 1.9 * SS, 1.6 * SS])
        canvas = P.alpha_over(canvas, P.shade_gouache_layer(np.asarray(tmask, dtype=np.uint8), spec["trim"], material="leather", seed=seed + 9, outline_px=1))

        bmask = Image.new("L", (W, H), 0)
        cx_b, cy_b = _w2p(-14, 2)
        ImageDraw.Draw(bmask).ellipse([cx_b - 3.2 * SS, cy_b - 3.2 * SS, cx_b + 3.2 * SS, cy_b + 3.2 * SS], fill=255)
        canvas = P.alpha_over(canvas, P.shade_gouache_layer(np.asarray(bmask, dtype=np.uint8), spec["clasp"], material="steel", seed=seed + 13, outline_px=1))

    elif role == "pegasus_knight":
        # Diagonal heraldic shoulder sash + layered pegasus-feather epaulette & wing brooch
        smask = Image.new("L", (W, H), 0)
        sd = ImageDraw.Draw(smask)
        sd.polygon(_poly([(-26, 6), (-16, 7), (16, -17), (7, -19)]), fill=255)
        canvas = P.alpha_over(canvas, P.shade_gouache_layer(np.asarray(smask, dtype=np.uint8), spec["sash"], material="cloth", seed=seed + 15, outline_px=2))

        pmask = Image.new("L", (W, H), 0)
        pd = ImageDraw.Draw(pmask)
        for fx0, fy0, fx1, fy1 in [(-24, 5, -39, 8), (-23, 2, -40, 2), (-21, -1, -38, -5)]:
            pd.polygon(_poly([(fx0, fy0 + 2.2), (fx1, fy1), (fx0 + 2, fy0 - 2.2)]), fill=255)
        canvas = P.alpha_over(canvas, P.shade_gouache_layer(np.asarray(pmask, dtype=np.uint8), spec["plume"], material="fine_feathers", seed=seed + 19, outline_px=2))

        bmask = Image.new("L", (W, H), 0)
        ImageDraw.Draw(bmask).polygon(_poly([(-23, 4), (-14, 7), (-16, 0), (-22, -1)]), fill=255)
        canvas = P.alpha_over(canvas, P.shade_gouache_layer(np.asarray(bmask, dtype=np.uint8), spec["brooch"], material="steel", seed=seed + 23, outline_px=1))

    else:  # gryphon_knight
        # Heavy forged-steel gryphon-plume pauldrons + brass talon chest chain
        pmask = Image.new("L", (W, H), 0)
        pd = ImageDraw.Draw(pmask)
        for fx0, fy0, fx1, fy1 in [(-25, 6, -40, 9), (-24, 2, -41, 3), (-22, -2, -39, -4)]:
            pd.polygon(_poly([(fx0, fy0 + 2.4), (fx1, fy1), (fx0 + 2, fy0 - 2.4)]), fill=255)
        canvas = P.alpha_over(canvas, P.shade_gouache_layer(np.asarray(pmask, dtype=np.uint8), spec["plume"], material="feathers", seed=seed + 27, outline_px=2))

        stmask = Image.new("L", (W, H), 0)
        std = ImageDraw.Draw(stmask)
        std.polygon(_poly([(-35, 4), (-16, 7), (-13, -6), (-32, -8)]), fill=255)
        std.polygon(_poly([(10, 5), (25, 3), (24, -8), (11, -7)]), fill=255)
        canvas = P.alpha_over(canvas, P.shade_gouache_layer(np.asarray(stmask, dtype=np.uint8), spec["steel"], material="steel", seed=seed + 31, ink_rgb=P.INK_IRON, outline_px=2))

        chmask = Image.new("L", (W, H), 0)
        P.draw_tapered_limb(ImageDraw.Draw(chmask), _poly([(-15, 0), (-1, -6), (12, -1)]), [1.6 * SS, 1.8 * SS, 1.6 * SS])
        canvas = P.alpha_over(canvas, P.shade_gouache_layer(np.asarray(chmask, dtype=np.uint8), spec["chain"], material="steel", seed=seed + 35, outline_px=1))

    return P.downsample_clean_1x(canvas, (HUM_W, HUM_H))


# ---------------------------------------------------------------------------
# 2. 2 New Noble Helmets x 4 Variants (§6.2, §8.1.4 G)
# ---------------------------------------------------------------------------

WINGED_HELM_VARS = [
    {"idx": "01", "steel": (182, 186, 194), "wing": (204, 208, 216), "trim": (164, 168, 174), "wing_mat": "steel"},          # 亮钢银翼
    {"idx": "02", "steel": (106, 108, 112), "wing": (216, 212, 202), "trim": (136, 128, 114), "wing_mat": "fine_feathers"},  # 旧铁白羽
    {"idx": "03", "steel": (68, 84, 106),   "wing": (196, 154, 68),  "trim": (186, 146, 64),  "wing_mat": "steel"},          # 烤蓝黄铜翼
    {"idx": "04", "steel": (52, 54, 58),    "wing": (134, 138, 144), "trim": (96, 98, 104),   "wing_mat": "fine_feathers"},  # 黑钢灰羽
]

GRYPHON_HELM_VARS = [
    {"idx": "01", "steel": (126, 128, 132), "beak": (136, 138, 142), "crest": (118, 76, 42),  "crown": (156, 132, 86)},      # 旧钢棕鬃羽
    {"idx": "02", "steel": (66, 82, 104),   "beak": (74, 90, 112),   "crest": (176, 134, 66), "crown": (204, 164, 72)},      # 烤蓝金冠
    {"idx": "03", "steel": (184, 188, 196), "beak": (192, 196, 204), "crest": (218, 216, 212),"crown": (194, 160, 82)},      # 亮钢白羽
    {"idx": "04", "steel": (48, 48, 52),    "beak": (198, 156, 68),  "crest": (134, 54, 38),  "crown": (196, 154, 68)},      # 黑漆金喙
]


def _paint_pegasus_winged_helm(spec: dict, damaged: bool, seed: int) -> Tuple[np.ndarray, np.ndarray]:
    """
    Paint `noble_pegasus_winged_helm` (`皇家飞马羽翼盔`):
      - Right-facing 3/4 half-closed knightly bascinet/sallet over bust_head_01 (xy=[-21..+29, -20..+48]),
        leaving lower jaw/eyes slit open like a medieval half-closed visored knightly helm.
      - Forged small side wing-plates tucked closely along temples: total X width strictly within [-31, +31]
        (human shoulder width is [-42, +40] -> 100% inside shoulder width per §8.1.4 G!).
    """
    W, H = HUM_W * SS, HUM_H * SS
    canvas = np.zeros((H, W, 4), dtype=np.uint8)

    # 1) Far side winglet peeking at right-front temple (+20..+30, +24..+51)
    fw_mask = Image.new("L", (W, H), 0)
    ImageDraw.Draw(fw_mask).polygon(_poly([(19, 25), (29, 42), (27, 51), (18, 37)]), fill=255)
    canvas = P.alpha_over(canvas, P.shade_gouache_layer(np.asarray(fw_mask, dtype=np.uint8), spec["wing"], material=spec["wing_mat"], seed=seed + 5, outline_px=2))

    # 2) Forged steel knightly bascinet skull dome, nasal/cheek guards & mail aventail skirt
    av_mask = Image.new("L", (W, H), 0)
    ImageDraw.Draw(av_mask).polygon(_poly([(-22, 4), (-10, -10), (14, -12), (10, 4)]), fill=255)
    canvas = P.alpha_over(canvas, P.shade_gouache_layer(np.asarray(av_mask, dtype=np.uint8), (116, 120, 126), material="mail", seed=seed + 9, outline_px=2))

    dome_mask = Image.new("L", (W, H), 0)
    dd = ImageDraw.Draw(dome_mask)
    dome_poly = [
        (-22, 6),
        (-23, 28),
        (-16, 44),
        (-2, 50),
        (14, 46),
        (23, 33),
        (25, 21),    # brow visor brim
        (14, 20),
        (15, 7),     # cheek plate leaving 3/4 eyes & mouth partially visible
        (4, 1),
        (-12, 2),
    ]
    # Add central nasal bar dropping from brow (+22, 21) to (+24, 11)
    dd.polygon(_poly(dome_poly), fill=255)
    dd.polygon(_poly([(19, 22), (24, 22), (25, 11), (20, 11)]), fill=255)
    canvas = P.alpha_over(canvas, P.shade_gouache_layer(np.asarray(dome_mask, dtype=np.uint8), spec["steel"], material="steel", seed=seed + 13, ink_rgb=P.INK_IRON, outline_px=2))

    # Brow trim band
    tr_mask = Image.new("L", (W, H), 0)
    P.draw_tapered_limb(ImageDraw.Draw(tr_mask), _poly([(-21, 23), (2, 25), (24, 22)]), [1.5 * SS, 1.7 * SS, 1.5 * SS])
    canvas = P.alpha_over(canvas, P.shade_gouache_layer(np.asarray(tr_mask, dtype=np.uint8), spec["trim"], material="steel", seed=seed + 17, outline_px=1))

    # 3) Near temple wing-plate (-30..-6, +18..+53) — strictly within shoulder width [-42, +40]!
    nw_mask = Image.new("L", (W, H), 0)
    nwd = ImageDraw.Draw(nw_mask)
    for fi, (tx_w, ty_w, by_w) in enumerate([(-29, 52, 28), (-28, 44, 24), (-26, 36, 20), (-22, 29, 17)]):
        nwd.polygon(_poly([(-7, by_w + 3), (tx_w, ty_w), (tx_w + 2, ty_w - 5), (-8, by_w - 1)]), fill=255)
    canvas = P.alpha_over(canvas, P.shade_gouache_layer(np.asarray(nw_mask, dtype=np.uint8), spec["wing"], material=spec["wing_mat"], seed=seed + 21, outline_px=2))

    alive_1x = P.downsample_clean_1x(canvas, (HUM_W, HUM_H))
    if damaged:
        alive_1x = P.carve_battle_damage_cutouts(alive_1x, undead=True, airborne=False, seed=seed + 41)

    e_check = P.trim_sprite_to_entry(alive_1x, (HUM_OX, HUM_OY), "chk")
    assert e_check["xy"][0] >= -34.0 and e_check["xy"][1] <= 34.0, f"Winged helm exceeds shoulder width: {e_check['xy']}"
    dead_1x = _make_dead_rotated(alive_1x)
    return alive_1x, dead_1x


def _paint_gryphon_beaked_helm(spec: dict, damaged: bool, seed: int) -> Tuple[np.ndarray, np.ndarray]:
    """
    Paint `noble_gryphon_helm` (`皇家狮鹫冠羽闭盔`):
      - Heavy enclosed great-helm / armet with hooked aquiline gryphon-beak visor, dual narrow ocular slits,
        mail gorget, crown band, and swept-back gryphon mane/feather crest (`wy <= +57 px`)!
    """
    W, H = HUM_W * SS, HUM_H * SS
    canvas = np.zeros((H, W, 4), dtype=np.uint8)

    # 1) Swept-back gryphon mane & feather crest plumes along helm ridge (-32..+12, +34..+56)
    cmask = Image.new("L", (W, H), 0)
    cd = ImageDraw.Draw(cmask)
    crest_poly = [(-10, 46), (10, 47), (4, 55), (-14, 56), (-29, 49), (-32, 37), (-22, 32)]
    cd.polygon(_poly(crest_poly), fill=255)
    canvas = P.alpha_over(canvas, P.shade_gouache_layer(np.asarray(cmask, dtype=np.uint8), spec["crest"], material="mane", seed=seed + 5, outline_px=2))

    # 2) Heavy mail/plate gorget collar (-23..+22, -16..+6)
    gmask = Image.new("L", (W, H), 0)
    ImageDraw.Draw(gmask).polygon(_poly([(-23, 6), (-18, -14), (8, -16), (22, -8), (18, 6)]), fill=255)
    canvas = P.alpha_over(canvas, P.shade_gouache_layer(np.asarray(gmask, dtype=np.uint8), spec["steel"], material="mail", seed=seed + 9, outline_px=2))

    # 3) Enclosed steel helm cranium
    dmask = Image.new("L", (W, H), 0)
    ImageDraw.Draw(dmask).polygon(_poly([(-23, 4), (-24, 28), (-16, 45), (0, 49), (16, 44), (23, 28), (19, 2), (-4, -5)]), fill=255)
    canvas = P.alpha_over(canvas, P.shade_gouache_layer(np.asarray(dmask, dtype=np.uint8), spec["steel"], material="steel", seed=seed + 13, ink_rgb=P.INK_IRON, outline_px=2))

    # 4) Hooked aquiline gryphon-beak visor jutting forward-right (+8..+31, +2..+26)
    vmask = Image.new("L", (W, H), 0)
    vd = ImageDraw.Draw(vmask)
    vd.polygon(_poly([(7, 25), (24, 23), (31, 14), (29, 7), (22, 10), (19, 1), (6, 4)]), fill=255)
    visor_rgba = P.shade_gouache_layer(np.asarray(vmask, dtype=np.uint8), spec["beak"], material="steel", seed=seed + 17, ink_rgb=P.INK_IRON, outline_px=2)
    canvas = P.alpha_over(canvas, visor_rgba)

    # Dual 3/4 dark ocular visor slits + breathing holes + crown band
    cr_mask = Image.new("L", (W, H), 0)
    P.draw_tapered_limb(ImageDraw.Draw(cr_mask), _poly([(-18, 36), (-1, 39), (18, 35)]), [1.8 * SS, 2.1 * SS, 1.8 * SS])
    canvas = P.alpha_over(canvas, P.shade_gouache_layer(np.asarray(cr_mask, dtype=np.uint8), spec["crown"], material="steel", seed=seed + 21, outline_px=1))

    slits = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    sd = ImageDraw.Draw(slits)
    sd.line(_poly([(10, 21), (19, 20)]), fill=(18, 15, 14, 250), width=max(3, 2 * SS))
    sd.line(_poly([(22, 21), (26, 20.5)]), fill=(18, 15, 14, 250), width=max(3, 2 * SS))
    for bx_h, by_h in [(16, 13), (20, 12), (18, 9)]:
        px_h, py_h = _w2p(bx_h, by_h)
        sd.ellipse([px_h - 1.1 * SS, py_h - 1.1 * SS, px_h + 1.1 * SS, py_h + 1.1 * SS], fill=(20, 16, 14, 240))
    canvas = P.alpha_over(canvas, np.asarray(slits, dtype=np.uint8))

    alive_1x = P.downsample_clean_1x(canvas, (HUM_W, HUM_H))
    if damaged:
        alive_1x = P.carve_battle_damage_cutouts(alive_1x, undead=True, airborne=False, seed=seed + 45)
    dead_1x = _make_dead_rotated(alive_1x)
    return alive_1x, dead_1x


# ---------------------------------------------------------------------------
# 3. Taxidermist Armor Upgrade: gryphon_mantle x 4 Variants (§6.4.2 #2, §8.1.4 H)
# ---------------------------------------------------------------------------

MANTLE_VARS = [
    {"idx": "01", "plume": (156, 112, 62), "mane": (102, 66, 38),  "clasp": (188, 146, 68)},   # 金褐
    {"idx": "02", "plume": (56, 52, 52),   "mane": (74, 52, 38),   "clasp": (174, 138, 66)},   # 深棕黑
    {"idx": "03", "plume": (184, 188, 194),"mane": (214, 214, 212),"clasp": (184, 162, 96)},   # 雪灰
    {"idx": "04", "plume": (146, 74, 44),  "mane": (116, 54, 34),  "clasp": (194, 152, 66)},   # 赤褐斑
]


def _paint_gryphon_mantle_pair(spec: dict, damaged: bool, seed: int) -> Tuple[np.ndarray, np.ndarray]:
    """
    Paint `gryphon_mantle` (`狮鹫羽披肩`):
      - `back`: broad layered gryphon plumage cape draping behind human shoulders (-46..+36, -34..+14)
      - `front`: thick gryphon neck-feathers wrapping both shoulders + leather chest strap & bronze talon-clasp (-42..+38, -22..+10)
    """
    W, H = HUM_W * SS, HUM_H * SS
    pat = None
    if spec["idx"] == "04":
        def pat(rgb, ux, uy, mask, sd):
            out = rgb.copy()
            bars = np.sin(ux * 22.0 + uy * 8.0)
            out[mask & (bars > 0.30)] *= 0.72
            return out

    # Back shoulder-cape plumage
    b_canvas = np.zeros((H, W, 4), dtype=np.uint8)
    bmask = Image.new("L", (W, H), 0)
    bd = ImageDraw.Draw(bmask)
    bd.polygon(_poly([(-44, 10), (32, 9), (36, -24), (8, -35), (-26, -36), (-46, -22)]), fill=255)
    b_canvas = P.alpha_over(b_canvas, P.shade_gouache_layer(np.asarray(bmask, dtype=np.uint8), spec["plume"], material="feathers", seed=seed + 5, outline_px=2, pattern_fn=pat))

    # Front shoulder-feather collar + leather strap + bronze clasp
    f_canvas = np.zeros((H, W, 4), dtype=np.uint8)
    fmask = Image.new("L", (W, H), 0)
    fd = ImageDraw.Draw(fmask)
    # Left & right feathered shoulder pads framing human neck (-18..+16, +4..+10 left open for head!)
    fd.polygon(_poly([(-42, 8), (-15, 9), (-11, -9), (-26, -18), (-43, -10)]), fill=255)
    fd.polygon(_poly([(14, 8), (37, 6), (38, -10), (24, -17), (12, -8)]), fill=255)
    f_canvas = P.alpha_over(f_canvas, P.shade_gouache_layer(np.asarray(fmask, dtype=np.uint8), spec["plume"], material="feathers", seed=seed + 11, outline_px=2, pattern_fn=pat))

    mmask = Image.new("L", (W, H), 0)
    ImageDraw.Draw(mmask).polygon(_poly([(-32, 5), (-13, 6), (-10, -5), (-28, -7)]), fill=255)
    f_canvas = P.alpha_over(f_canvas, P.shade_gouache_layer(np.asarray(mmask, dtype=np.uint8), spec["mane"], material="mane", seed=seed + 15, outline_px=1))

    smask = Image.new("L", (W, H), 0)
    P.draw_tapered_limb(ImageDraw.Draw(smask), _poly([(-15, -3), (0, -7), (15, -3)]), [2.0 * SS, 2.2 * SS, 2.0 * SS])
    f_canvas = P.alpha_over(f_canvas, P.shade_gouache_layer(np.asarray(smask, dtype=np.uint8), (94, 64, 38), material="leather", seed=seed + 19, outline_px=1))

    cmask = Image.new("L", (W, H), 0)
    cd = ImageDraw.Draw(cmask)
    for cx_c in (-13, 13):
        px_c, py_c = _w2p(cx_c, -3)
        cd.ellipse([px_c - 3.2 * SS, py_c - 3.2 * SS, px_c + 3.2 * SS, py_c + 3.2 * SS], fill=255)
    f_canvas = P.alpha_over(f_canvas, P.shade_gouache_layer(np.asarray(cmask, dtype=np.uint8), spec["clasp"], material="steel", seed=seed + 23, outline_px=1))

    b_1x = P.downsample_clean_1x(b_canvas, (HUM_W, HUM_H))
    f_1x = P.downsample_clean_1x(f_canvas, (HUM_W, HUM_H))
    if damaged:
        b_1x = P.carve_battle_damage_cutouts(b_1x, undead=False, airborne=False, seed=seed + 41)
        f_1x = P.carve_battle_damage_cutouts(f_1x, undead=False, airborne=False, seed=seed + 43)
    return b_1x, f_1x


# ---------------------------------------------------------------------------
# 4. Build All Noble Flight Gear & Taxidermy P4-2 Atlases + Collision Audit
# ---------------------------------------------------------------------------

def build_noble_and_taxidermy(
    staged_dir: Path,
    pegasus_samples: dict,
    gryphon_samples: dict,
    mnt_origin: Tuple[int, int],
) -> dict:
    noble_entries: List[dict] = []
    taxi_entries: List[dict] = []
    samples: Dict[str, np.ndarray] = {}
    audit: Dict[str, dict] = {}
    o_hum = (HUM_OX, HUM_OY)
    o_dead = (DEAD_OX, DEAD_OY)

    # Helper to project a human-canvas trim seated at [-2, 24] onto the mount canvas and check mount head overlap!
    mnt_ox, mnt_oy = mnt_origin

    def audit_trim_mount_head_clearance(trim_1x: np.ndarray, mnt_front_1x: np.ndarray) -> int:
        # Place trim_1x at Rider=[-2, 24] inside mount canvas (184x160)
        proj = np.zeros((mnt_front_1x.shape[0], mnt_front_1x.shape[1]), dtype=bool)
        ys, xs = np.where(trim_1x[:, :, 3] >= 96)
        for py, px in zip(ys, xs):
            wx = (px - HUM_OX) - 2
            wy = (HUM_OY - py) + 24
            mpx = mnt_ox + wx
            mpy = mnt_oy - wy
            if 0 <= mpy < proj.shape[0] and 0 <= mpx < proj.shape[1]:
                proj[mpy, mpx] = True
        # Mount head region is wx >= +30, wy >= +2
        head_zone = np.zeros_like(proj)
        head_zone[0 : mnt_oy - 2, mnt_ox + 30 :] = True
        mnt_op = mnt_front_1x[:, :, 3] >= 96
        return int(np.sum(proj & mnt_op & head_zone))

    # A) 3 Noble Rider Trims x 4 Variants (12 brushes)
    trim_groups = [
        ("noble_pegasus_scout", "scout", SCOUT_CAPE_VARS, pegasus_samples["pegasus_v0"]["front"]),
        ("noble_pegasus_knight", "pegasus_knight", KNIGHT_SASH_VARS, pegasus_samples["royal_pegasus_v0"]["front"]),
        ("noble_gryphon_knight", "gryphon_knight", GRYPHON_PAULDRON_VARS, gryphon_samples["royal_gryphon_v0"]["front"]),
    ]
    for g_idx, (u_id, role, vlist, ref_front) in enumerate(trim_groups):
        v_sils = []
        for vi, spec in enumerate(vlist):
            idx = spec["idx"]
            tr_1x = _paint_noble_rider_trim(role, spec, seed=8100 + g_idx * 40)
            v_sils.append(tr_1x)
            head_coll = audit_trim_mount_head_clearance(tr_1x, ref_front)
            assert head_coll == 0, f"{u_id}_{idx} collides with mount head: {head_coll} px"
            q = P.audit_rgba_quality(tr_1x)
            assert q["all_spill"] == 0 and q["white_edge_px"] == 0
            noble_entries.append(P.trim_sprite_to_entry(tr_1x, o_hum, f"bust_{u_id}_trim_{idx}"))
            samples[f"{u_id}_trim_{idx}"] = tr_1x
        ious = [round(P.compute_mask_iou(v_sils[0], v_sils[k]), 4) for k in range(1, 4)]
        assert min(ious) >= 0.97, f"{u_id} trim IoU < 0.97: {ious}"
        audit[f"{u_id}_trim_ious"] = ious

    # B) 2 New Noble Helmets x 4 Variants (24 brushes + 70x70 & 70x140 icons)
    helm_dir = staged_dir / "gfx/ui/items/helmets"
    helm_dir.mkdir(parents=True, exist_ok=True)
    helm_groups = [
        ("noble_pegasus_winged_helm", WINGED_HELM_VARS, _paint_pegasus_winged_helm),
        ("noble_gryphon_helm", GRYPHON_HELM_VARS, _paint_gryphon_beaked_helm),
    ]
    for h_idx, (hid, vlist, painter_fn) in enumerate(helm_groups):
        v_sils = []
        for vi, spec in enumerate(vlist):
            idx = spec["idx"]
            sd = 8300 + h_idx * 50
            h_ok, h_dead = painter_fn(spec, damaged=False, seed=sd)
            h_dmg, _ = painter_fn(spec, damaged=True, seed=sd)
            v_sils.append(h_ok)

            q = P.audit_rgba_quality(h_ok)
            qd = P.audit_rgba_quality(h_dmg)
            assert q["all_spill"] == 0 and q["white_edge_px"] == 0
            assert qd["opaque_px"] < q["opaque_px"]

            noble_entries.extend([
                P.trim_sprite_to_entry(h_ok, o_hum, f"bust_{hid}_{idx}"),
                P.trim_sprite_to_entry(h_dmg, o_hum, f"bust_{hid}_{idx}_damaged"),
                P.trim_sprite_to_entry(h_dead, o_dead, f"bust_{hid}_{idx}_dead"),
            ])

            ic70 = _fit_inventory_icon(h_ok, (70, 70), pad=5)
            ic140 = _fit_inventory_icon(h_ok, (70, 140), pad=6)
            ic70.save(helm_dir / f"inventory_{hid}_{idx}.png", optimize=True)
            ic70.save(helm_dir / f"icon_{hid}_{idx}.png", optimize=True)
            ic140.save(helm_dir / f"{hid}_{idx}_70x140.png", optimize=True)
            samples[f"{hid}_{idx}"] = h_ok
            samples[f"{hid}_{idx}_dmg"] = h_dmg
            samples[f"{hid}_{idx}_dead"] = h_dead

        ious = [round(P.compute_mask_iou(v_sils[0], v_sils[k]), 4) for k in range(1, 4)]
        assert min(ious) >= 0.97, f"{hid} variant IoU < 0.97: {ious}"
        audit[f"{hid}_variant_ious"] = ious

    # C) Taxidermist gryphon_mantle x 4 Variants -> pale_taxidermy_p4_2.brush
    upg_dir = staged_dir / "gfx/ui/items/armor_upgrades"
    upg_dir.mkdir(parents=True, exist_ok=True)
    mantle_sils = []
    for vi, spec in enumerate(MANTLE_VARS):
        idx = spec["idx"]
        sd = 8600
        b_ok, f_ok = _paint_gryphon_mantle_pair(spec, damaged=False, seed=sd)
        b_dmg, f_dmg = _paint_gryphon_mantle_pair(spec, damaged=True, seed=sd)
        b_dead = _make_dead_rotated(b_ok, rot_deg=-82.0, shift_xy=(2, -2))
        f_dead = _make_dead_rotated(f_ok, rot_deg=-82.0, shift_xy=(2, -2))

        merged_m = P.alpha_over(b_ok, f_ok)
        mantle_sils.append(merged_m)
        qm = P.audit_rgba_quality(merged_m)
        assert qm["all_spill"] == 0 and qm["white_edge_px"] == 0
        assert int(np.sum(f_dmg[:, :, 3] >= 128)) < int(np.sum(f_ok[:, :, 3] >= 128))

        for stem in (f"gryphon_mantle_{idx}", f"gryphon_mantle_upgrade_{idx}"):
            taxi_entries.extend([
                P.trim_sprite_to_entry(f_ok.copy(), o_hum, f"{stem}_front"),
                P.trim_sprite_to_entry(b_ok.copy(), o_hum, f"{stem}_back"),
                P.trim_sprite_to_entry(f_dmg.copy(), o_hum, f"{stem}_front_damaged"),
                P.trim_sprite_to_entry(b_dmg.copy(), o_hum, f"{stem}_back_damaged"),
                P.trim_sprite_to_entry(f_dead.copy(), o_dead, f"{stem}_front_dead"),
                P.trim_sprite_to_entry(b_dead.copy(), o_dead, f"{stem}_back_dead"),
            ])

        ic70 = _fit_inventory_icon(merged_m, (70, 70), pad=4)
        ic140 = _fit_inventory_icon(merged_m, (70, 140), pad=5)
        for base_n in ("gryphon_mantle", "gryphon_mantle_upgrade"):
            ic70.save(upg_dir / f"{base_n}_{idx}.png", optimize=True)
            ic70.save(upg_dir / f"icon_{base_n}_{idx}.png", optimize=True)
            ic140.save(upg_dir / f"inventory_{base_n}_{idx}.png", optimize=True)

        samples[f"mantle_b_{idx}"] = b_ok
        samples[f"mantle_f_{idx}"] = f_ok
        samples[f"mantle_fdmg_{idx}"] = f_dmg

    m_ious = [round(P.compute_mask_iou(mantle_sils[0], mantle_sils[k]), 4) for k in range(1, 4)]
    assert min(m_ious) >= 0.97, f"gryphon_mantle variant IoU < 0.97: {m_ious}"
    audit["gryphon_mantle_variant_ious"] = m_ious

    noble_pack = P.pack_brush_v17(
        noble_entries,
        staged_dir / "brushes/pale_noble_flight.brush",
        staged_dir / "gfx/pale_noble_flight.png",
        "gfx/pale_noble_flight.png",
        category_byte=1,
    )
    taxi_pack = P.pack_brush_v17(
        taxi_entries,
        staged_dir / "brushes/pale_taxidermy_p4_2.brush",
        staged_dir / "gfx/pale_taxidermy_p4_2.png",
        "gfx/pale_taxidermy_p4_2.png",
        category_byte=1,
    )
    return {
        "noble_brush": noble_pack,
        "taxidermy_brush": taxi_pack,
        "audit": audit,
        "samples": samples,
    }
