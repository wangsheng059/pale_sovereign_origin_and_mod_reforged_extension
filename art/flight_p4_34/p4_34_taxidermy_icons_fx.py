"""
Phase P4-3 & P4-4 Materials, Taxidermist Gear/Shields/Quiver/Trophy/Elixir,
Skill & Status Icons, FX, World Map Figures, and 2x 2560x1440 Oil Loading Screens
(§6.4, §7.7.3, §8.1.4 H, I, J, K, L, M).
"""

from __future__ import annotations

import io
import math
import zipfile
from pathlib import Path
from typing import Dict, List, Sequence, Tuple

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

import p4_34_painter as P

SS = 3


def _w2p(wx: float, wy: float, ox: int, oy: int) -> Tuple[float, float]:
    return ((ox + wx) * SS, (oy - wy) * SS)


def _poly(pts: Sequence[Tuple[float, float]], ox: int, oy: int) -> List[Tuple[float, float]]:
    return [_w2p(x, y, ox, oy) for x, y in pts]


# ---------------------------------------------------------------------------
# 1. Four Beast Materials (70x70 in staged/gfx/ui/items/misc/)
# ---------------------------------------------------------------------------

def build_p4_34_materials(staged_dir: Path) -> Dict[str, np.ndarray]:
    W = 70 * SS
    misc_dir = staged_dir / "gfx/ui/items/misc"
    misc_dir.mkdir(parents=True, exist_ok=True)
    out: Dict[str, np.ndarray] = {}

    def SP(pts):
        return [(x * SS, y * SS) for x, y in pts]

    # 1) frost_raven_feathers.png: slate-blue frost feathers attached to bleached wing-bone (§8.1.4 I)
    c1 = np.zeros((W, W, 4), dtype=np.uint8)
    for pts, col, sd in [
        ([(16, 46), (34, 15), (44, 18), (28, 52)], (62, 84, 102), 9101),
        ([(24, 52), (48, 18), (57, 24), (35, 57)], (76, 100, 118), 9103),
        ([(32, 56), (56, 30), (61, 38), (40, 60)], (168, 198, 216), 9105),
    ]:
        m = Image.new("L", (W, W), 0)
        ImageDraw.Draw(m).polygon(SP(pts), fill=255)
        c1 = P.alpha_over(c1, P.shade_gouache_p434(np.asarray(m, dtype=np.uint8), col, material="feathers", seed=sd, outline_px=2))
    bm = Image.new("L", (W, W), 0)
    P.draw_tapered_limb(ImageDraw.Draw(bm), SP([(12, 42), (24, 52), (38, 60)]), [3.2 * SS, 2.6 * SS, 3.0 * SS])
    c1 = P.alpha_over(c1, P.shade_gouache_p434(np.asarray(bm, dtype=np.uint8), (196, 194, 184), material="bone", seed=9109, outline_px=2))
    im1 = P.downsample_clean_1x(c1, (70, 70))
    Image.fromarray(im1, mode="RGBA").save(misc_dir / "frost_raven_feathers.png", optimize=True)
    out["frost_raven_feathers"] = im1

    # 2) vampiric_bat_membrane.png: folded translucent dark-crimson membrane with clawed wing-finger (§8.1.4 I)
    c2 = np.zeros((W, W, 4), dtype=np.uint8)
    mm1 = Image.new("L", (W, W), 0)
    ImageDraw.Draw(mm1).polygon(SP([(14, 24), (48, 14), (58, 42), (42, 58), (16, 48)]), fill=255)
    c2 = P.alpha_over(c2, P.shade_gouache_p434(np.asarray(mm1, dtype=np.uint8), (96, 30, 34), material="membrane", seed=9111, outline_px=2))
    mm2 = Image.new("L", (W, W), 0)
    ImageDraw.Draw(mm2).polygon(SP([(20, 32), (52, 24), (48, 54), (24, 58)]), fill=255)
    c2 = P.alpha_over(c2, P.shade_gouache_p434(np.asarray(mm2, dtype=np.uint8), (118, 36, 40), material="membrane", seed=9113, outline_px=2))
    sm = Image.new("L", (W, W), 0)
    sd_d = ImageDraw.Draw(sm)
    P.draw_tapered_limb(sd_d, SP([(14, 24), (48, 14), (58, 42)]), [2.2 * SS, 2.0 * SS, 1.1 * SS])
    sd_d.polygon(SP([(47, 14), (53, 8), (50, 16)]), fill=255)
    c2 = P.alpha_over(c2, P.shade_gouache_p434(np.asarray(sm, dtype=np.uint8), (54, 42, 42), material="bone", seed=9117, outline_px=2))
    im2 = P.downsample_clean_1x(c2, (70, 70))
    Image.fromarray(im2, mode="RGBA").save(misc_dir / "vampiric_bat_membrane.png", optimize=True)
    out["vampiric_bat_membrane"] = im2

    # 3) gargoyle_obsidian.png: two razor-edged chiseled black obsidian slabs with ancient chisel marks (§8.1.4 I)
    c3 = np.zeros((W, W, 4), dtype=np.uint8)
    for pts, col, sd in [
        ([(13, 38), (28, 14), (46, 22), (38, 54), (16, 52)], (48, 50, 58), 9121),
        ([(30, 32), (50, 18), (60, 36), (50, 59), (28, 55)], (58, 60, 68), 9125),
    ]:
        om = Image.new("L", (W, W), 0)
        ImageDraw.Draw(om).polygon(SP(pts), fill=255)
        c3 = P.alpha_over(c3, P.shade_gouache_p434(np.asarray(om, dtype=np.uint8), col, material="obsidian", seed=sd, ink_rgb=P.INK_OBSIDIAN, outline_px=2))
    gm = Image.new("L", (W, W), 0)
    P.draw_tapered_limb(ImageDraw.Draw(gm), SP([(38, 28), (45, 42), (41, 50)]), [1.4 * SS, 1.6 * SS, 1.1 * SS])
    c3 = P.alpha_over(c3, P.shade_gouache_p434(np.asarray(gm, dtype=np.uint8), (164, 132, 64), material="iron", seed=9129, outline_px=1))
    im3 = P.downsample_clean_1x(c3, (70, 70))
    Image.fromarray(im3, mode="RGBA").save(misc_dir / "gargoyle_obsidian.png", optimize=True)
    out["gargoyle_obsidian"] = im3

    # 4) flamewing_wyvern_remains.png: EXTRA FULL-FRAME (~64x64 inside 70x70!) charred dragon skull fragment + wing bone + ember cracks (§8.1.4 I!)
    c4 = np.zeros((W, W, 4), dtype=np.uint8)
    wb_m = Image.new("L", (W, W), 0)
    wbd = ImageDraw.Draw(wb_m)
    P.draw_tapered_limb(wbd, SP([(8, 58), (34, 38), (63, 12)]), [5.0 * SS, 4.4 * SS, 3.2 * SS])
    wbd.polygon(SP([(55, 16), (66, 6), (64, 21)]), fill=255)
    c4 = P.alpha_over(c4, P.shade_gouache_p434(np.asarray(wb_m, dtype=np.uint8), (48, 42, 42), material="magma_scales", seed=9131, outline_px=2, fissure_rgb=(218, 72, 38)))

    sk_m = Image.new("L", (W, W), 0)
    skd = ImageDraw.Draw(sk_m)
    skd.polygon(SP([(6, 36), (16, 12), (46, 8), (58, 24), (56, 48), (34, 62), (10, 52)]), fill=255)
    skd.polygon(SP([(38, 10), (56, 4), (48, 16)]), fill=255)  # Massive boss horn
    skd.ellipse([22 * SS, 22 * SS, 35 * SS, 33 * SS], fill=0)  # Hollow dragon eye orbit
    c4 = P.alpha_over(c4, P.shade_gouache_p434(np.asarray(sk_m, dtype=np.uint8), (40, 36, 38), material="magma_scales", seed=9135, outline_px=2, fissure_rgb=(224, 78, 38)))

    # Glowing ember seam inside orbit & jaw fangs
    det = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    dd = ImageDraw.Draw(det)
    dd.ellipse([25 * SS, 25 * SS, 32 * SS, 30 * SS], fill=(226, 94, 42, 225))
    for fx, fy in [(14, 48), (22, 53), (30, 57)]:
        dd.polygon(SP([(fx - 2, fy - 3), (fx, fy + 5), (fx + 2, fy - 2)]), fill=(214, 202, 176, 250))
    c4 = P.alpha_over(c4, np.asarray(det, dtype=np.uint8))
    im4 = P.downsample_clean_1x(c4, (70, 70))
    Image.fromarray(im4, mode="RGBA").save(misc_dir / "flamewing_wyvern_remains.png", optimize=True)
    out["flamewing_wyvern_remains"] = im4

    return out


# ---------------------------------------------------------------------------
# 2. Taxidermist Gear (`pale_taxidermy_p4_34.brush` + UI Icons)
# ---------------------------------------------------------------------------

CLOAK_VARIANTS = [
    {"idx": "01", "plum": (196, 204, 212), "tip": (228, 236, 242), "clasp": (146, 152, 160), "style": "frost_white"},
    {"idx": "02", "plum": (116, 144, 166), "tip": (198, 220, 234), "clasp": (158, 166, 174), "style": "ice_slate"},
    {"idx": "03", "plum": (210, 214, 218), "tip": (42, 44, 50),    "clasp": (162, 146, 114), "style": "snow_blacktip"},
    {"idx": "04", "plum": (124, 126, 130), "tip": (182, 188, 194), "clasp": (136, 132, 126), "style": "smoke_barred"},
]

PLATE_VARIANTS = [
    {"idx": "01", "stone": (48, 50, 58), "frame": (112, 114, 120), "accent": (148, 126, 72), "motif": "cracked"},
    {"idx": "02", "stone": (54, 54, 62), "frame": (128, 118, 96),  "accent": (186, 152, 74), "motif": "lion"},
    {"idx": "03", "stone": (42, 46, 56), "frame": (118, 122, 128), "accent": (176, 148, 82), "motif": "eagle"},
    {"idx": "04", "stone": (62, 58, 56), "frame": (106, 100, 94),  "accent": (194, 154, 68), "motif": "wedges"},
]

WYVERN_SHIELD_VARIANTS = [
    {"idx": "01", "scale": (52, 86, 54),  "rim": (116, 120, 124), "boss": (146, 148, 152), "motif": "iron_rim"},
    {"idx": "02", "scale": (64, 82, 92),  "rim": (86, 92, 98),    "boss": (198, 188, 160), "motif": "bone_studs"},
    {"idx": "03", "scale": (108, 62, 46), "rim": (96, 78, 62),    "boss": (188, 164, 122), "motif": "beast_face"},
    {"idx": "04", "scale": (56, 58, 56),  "rim": (164, 120, 68),  "boss": (184, 138, 76),  "motif": "bronze_rim"},
]

FLAMEWING_SHIELD_VARIANTS = [
    {"idx": "01", "scale": (38, 34, 38),  "rim": (52, 54, 60),  "fiss": (214, 66, 38)},
    {"idx": "02", "scale": (132, 128, 122),"rim": (68, 68, 74), "fiss": (228, 172, 54)},
    {"idx": "03", "scale": (92, 64, 46),  "rim": (58, 48, 44),  "fiss": (228, 118, 40)},
    {"idx": "04", "scale": (30, 28, 38),  "rim": (46, 44, 52),  "fiss": (192, 48, 74)},
]

QUIVER_VARIANTS = [
    {"idx": "01", "bag": (96, 68, 44), "fletch": (196, 156, 78),  "tip": (146, 112, 54)},
    {"idx": "02", "bag": (112, 64, 42),"fletch": (218, 214, 204), "tip": (142, 82, 52)},
    {"idx": "03", "bag": (68, 52, 42), "fletch": (212, 172, 64),  "tip": (78, 58, 42)},
    {"idx": "04", "bag": (106, 98, 84),"fletch": (168, 162, 148), "tip": (118, 112, 98)},
]

TROPHY_VARIANTS = [
    {"idx": "01", "claw": (196, 184, 152), "cord": (112, 74, 44), "cap": (182, 134, 68),  "mode": "single_bronze"},
    {"idx": "02", "claw": (184, 170, 138), "cord": (88, 58, 38),  "cap": (136, 102, 64),  "mode": "twin_leather"},
    {"idx": "03", "claw": (48, 46, 52),    "cord": (74, 68, 62),  "cap": (204, 194, 168), "mode": "black_bone"},
    {"idx": "04", "claw": (216, 218, 222), "cord": (58, 96, 136), "cap": (166, 176, 186), "mode": "white_blue"},
]


def _make_dead_upgrade(rgba_1x: np.ndarray) -> np.ndarray:
    """Rotate standing 140x248 armor upgrade layer onto vanilla 191x185 dead human corpse canvas."""
    ys, xs = np.where(rgba_1x[:, :, 3] > 12)
    if len(ys) == 0:
        return np.zeros((185, 191, 4), dtype=np.uint8)
    crop = rgba_1x[int(ys.min()) : int(ys.max()) + 1, int(xs.min()) : int(xs.max()) + 1]
    rot = Image.fromarray(crop, mode="RGBA").rotate(-82, expand=True, resample=Image.Resampling.BICUBIC)
    out = Image.new("RGBA", (191, 185), (0, 0, 0, 0))
    out.paste(rot, (95 - rot.width // 2 + 4, 118 - rot.height // 2))
    return P.downsample_clean_1x(np.asarray(out, dtype=np.uint8), (191, 185))


def _paint_frost_eagle_cloak(vpal: dict, damaged: bool, seed: int) -> Tuple[np.ndarray, np.ndarray]:
    """Paint front & back shoulder cloak layers on vanilla upgrade canvas (140x248, origin 70,124)."""
    cw, ch, ox, oy = 140, 248, 70, 124
    W, H = cw * SS, ch * SS

    def fpat(rgb, ux, uy, m, sd):
        out = rgb.copy()
        tc = np.array(vpal["tip"], dtype=np.float32)
        if vpal["style"] == "smoke_barred":
            bars = np.sin(uy * 24.0) > 0.28
            out[m & bars] = out[m & bars] * 0.55 + tc * 0.45
        else:
            tips = m & (uy > 0.66)
            out[tips] = out[tips] * 0.35 + tc * 0.65
        return out

    # Back thick fluffy frost-plume mantle behind neck & shoulders (X=[-46..+46], Y=[-36..+24])
    bm = Image.new("L", (W, H), 0)
    ImageDraw.Draw(bm).polygon(_poly([(-44, 12), (-26, 23), (18, 22), (44, 10), (48, -28), (18, -36), (-22, -34), (-46, -22)], ox, oy), fill=255)
    back_hi = P.shade_gouache_p434(np.asarray(bm, dtype=np.uint8), vpal["plum"], material="feathers", seed=seed + 5, outline_px=2, pattern_fn=fpat)

    # Front shoulder plume lapels + iron chest clasp (X=[-44..+36], Y=[-24..+12], leaving head Y>+10 open!)
    fm = Image.new("L", (W, H), 0)
    fd = ImageDraw.Draw(fm)
    fd.polygon(_poly([(-44, 9), (-22, 11), (-10, -4), (-16, -24), (-38, -20)], ox, oy), fill=255)
    fd.polygon(_poly([(10, 8), (34, 9), (38, -18), (16, -22), (8, -4)], ox, oy), fill=255)
    front_hi = P.shade_gouache_p434(np.asarray(fm, dtype=np.uint8), vpal["plum"], material="feathers", seed=seed + 13, outline_px=2, pattern_fn=fpat)

    cm = Image.new("L", (W, H), 0)
    P.draw_tapered_limb(ImageDraw.Draw(cm), _poly([(-16, -4), (0, -7), (14, -4)], ox, oy), [2.2 * SS, 2.8 * SS, 2.2 * SS])
    front_hi = P.alpha_over(front_hi, P.shade_gouache_p434(np.asarray(cm, dtype=np.uint8), vpal["clasp"], material="iron", seed=seed + 19, outline_px=1))

    b_1x = P.downsample_clean_1x(back_hi, (cw, ch))
    f_1x = P.downsample_clean_1x(front_hi, (cw, ch))
    if damaged:
        b_1x = P.carve_wing_injury_damage(b_1x, undead=True, airborne=False, seed=seed + 31)
        f_1x = P.carve_wing_injury_damage(f_1x, undead=True, airborne=False, seed=seed + 33)
    return b_1x, f_1x


def _paint_gargoyle_obsidian_plate(vpal: dict, damaged: bool, seed: int) -> Tuple[np.ndarray, np.ndarray]:
    """Paint carved obsidian chest-plate clamped in forged iron frame on upgrade canvas (140x248, origin 70,124)."""
    cw, ch, ox, oy = 140, 248, 70, 124
    W, H = cw * SS, ch * SS

    # Back iron shoulder-harness straps (aligned to vanilla upgrade_18_back)
    bm = Image.new("L", (W, H), 0)
    bd = ImageDraw.Draw(bm)
    P.draw_tapered_limb(bd, _poly([(-34, 8), (-22, -16)], ox, oy), [2.8 * SS, 2.6 * SS])
    P.draw_tapered_limb(bd, _poly([(22, 8), (34, -18)], ox, oy), [2.8 * SS, 2.6 * SS])
    back_hi = P.shade_gouache_p434(np.asarray(bm, dtype=np.uint8), vpal["frame"], material="iron", seed=seed + 5, outline_px=2)

    # Front iron clamp straps + octagonal carved obsidian breastplate over chest X=[-32..+22], Y=[-38..+3]
    front_hi = np.zeros((H, W, 4), dtype=np.uint8)
    sm = Image.new("L", (W, H), 0)
    sd = ImageDraw.Draw(sm)
    P.draw_tapered_limb(sd, _poly([(-34, 6), (-22, -8)], ox, oy), [2.6 * SS, 2.6 * SS])
    P.draw_tapered_limb(sd, _poly([(20, 6), (12, -8)], ox, oy), [2.6 * SS, 2.6 * SS])
    sd.polygon(_poly([(-30, 1), (18, 1), (22, -22), (8, -38), (-20, -38), (-33, -22)], ox, oy), fill=255)
    front_hi = P.alpha_over(front_hi, P.shade_gouache_p434(np.asarray(sm, dtype=np.uint8), vpal["frame"], material="iron", seed=seed + 11, outline_px=2))

    pm = Image.new("L", (W, H), 0)
    ImageDraw.Draw(pm).polygon(_poly([(-26, -2), (14, -2), (18, -21), (6, -34), (-18, -34), (-29, -21)], ox, oy), fill=255)
    front_hi = P.alpha_over(front_hi, P.shade_gouache_p434(np.asarray(pm, dtype=np.uint8), vpal["stone"], material="obsidian", seed=seed + 17, ink_rgb=P.INK_OBSIDIAN, outline_px=2))

    # Relief motif in center of obsidian plate (cracked / lion / eagle / cuneiform wedges)
    mm = Image.new("L", (W, H), 0)
    md = ImageDraw.Draw(mm)
    mt = vpal["motif"]
    if mt == "lion":
        md.polygon(_poly([(-14, -10), (2, -10), (5, -22), (-6, -28), (-17, -22)], ox, oy), fill=255)
    elif mt == "eagle":
        md.polygon(_poly([(-18, -14), (-6, -9), (6, -14), (-2, -25), (-11, -22)], ox, oy), fill=255)
    elif mt == "wedges":
        for wx_w in (-16, -6, 4):
            md.polygon(_poly([(wx_w - 2.5, -12), (wx_w + 2.5, -12), (wx_w, -25)], ox, oy), fill=255)
    else:
        P.draw_tapered_limb(md, _poly([(-18, -8), (-6, -18), (4, -30)], ox, oy), [1.4 * SS, 1.8 * SS, 1.2 * SS])
    front_hi = P.alpha_over(front_hi, P.shade_gouache_p434(np.asarray(mm, dtype=np.uint8), vpal["accent"], material="iron", seed=seed + 23, outline_px=1))

    b_1x = P.downsample_clean_1x(back_hi, (cw, ch))
    f_1x = P.downsample_clean_1x(front_hi, (cw, ch))
    if damaged:
        b_1x = P.carve_wing_injury_damage(b_1x, undead=True, airborne=False, seed=seed + 31)
        f_1x = P.carve_stone_wing_snap(f_1x, airborne=False, seed=seed + 35)
    return b_1x, f_1x


def _paint_shield(is_tower: bool, vpal: dict, state: str, seed: int) -> np.ndarray:
    """
    Paint `wyvern_scale_shield` (kite shield) or `flamewing_wyvern_shield` (legendary tower shield)
    aligned strictly to vanilla shield canvas (130x142, origin 65,71 -> xy=[+8..+58, -71..+18]),
    or shattered ground decal (80x64, origin 40,32) when state == 'destroyed'.
    """
    if state == "destroyed":
        cw, ch, ox, oy = 80, 64, 40, 32
        W, H = cw * SS, ch * SS
        canvas = np.zeros((H, W, 4), dtype=np.uint8)
        fiss = vpal.get("fiss")
        for si, pts in enumerate([
            [(-28, 6), (-4, 16), (6, -2), (-18, -12)],
            [(4, 10), (30, 6), (22, -16), (-2, -10)],
            [(-16, -10), (8, -8), (2, -22), (-22, -20)],
        ]):
            m = Image.new("L", (W, H), 0)
            ImageDraw.Draw(m).polygon(_poly(pts, ox, oy), fill=255)
            canvas = P.alpha_over(canvas, P.shade_gouache_p434(np.asarray(m, dtype=np.uint8), vpal["scale"], material="magma_scales" if is_tower else "scales", seed=seed + si * 7, outline_px=2, fissure_rgb=fiss))
        return P.downsample_clean_1x(canvas, (cw, ch))

    cw, ch, ox, oy = 130, 142, 65, 71
    W, H = cw * SS, ch * SS
    canvas = np.zeros((H, W, 4), dtype=np.uint8)
    fiss = vpal.get("fiss")

    if not is_tower:
        # Kite shield silhouette in [10..56, -69..+18] matching vanilla shield_kite_01!
        outer = [(12, 16), (34, 18), (54, 13), (55, -18), (44, -48), (33, -68), (21, -48), (11, -18)]
        inner = [(16, 12), (34, 14), (50, 9), (51, -17), (41, -44), (33, -62), (24, -44), (15, -17)]
    else:
        # Tall curved legendary Flamewing tower shield in [9..58, -71..+18] matching vanilla shield_tower_01!
        outer = [(10, 15), (34, 19), (57, 14), (58, -28), (52, -62), (34, -71), (16, -62), (9, -28)]
        inner = [(15, 10), (34, 14), (52, 10), (53, -27), (48, -57), (34, -65), (20, -57), (14, -27)]

    rm = Image.new("L", (W, H), 0)
    ImageDraw.Draw(rm).polygon(_poly(outer, ox, oy), fill=255)
    canvas = P.alpha_over(canvas, P.shade_gouache_p434(np.asarray(rm, dtype=np.uint8), vpal["rim"], material="nether_iron" if is_tower else "iron", seed=seed + 5, outline_px=2))

    im = Image.new("L", (W, H), 0)
    ImageDraw.Draw(im).polygon(_poly(inner, ox, oy), fill=255)
    canvas = P.alpha_over(canvas, P.shade_gouache_p434(np.asarray(im, dtype=np.uint8), vpal["scale"], material="magma_scales" if is_tower else "scales", seed=seed + 11, outline_px=2, fissure_rgb=fiss))

    # Central boss / emblem
    bm = Image.new("L", (W, H), 0)
    bd = ImageDraw.Draw(bm)
    if is_tower:
        # Flaming dragon spine crest & ember core down center of tower shield
        for cy_s in (4, -10, -24, -38, -50):
            bd.polygon(_poly([(30, cy_s), (34, cy_s + 7), (38, cy_s), (34, cy_s - 5)], ox, oy), fill=255)
        canvas = P.alpha_over(canvas, P.shade_gouache_p434(np.asarray(bm, dtype=np.uint8), fiss, material="iron", seed=seed + 17, outline_px=1))
    else:
        px, py = _w2p(33, -16, ox, oy)
        bd.ellipse([px - 6.5 * SS, py - 7.5 * SS, px + 6.5 * SS, py + 7.5 * SS], fill=255)
        canvas = P.alpha_over(canvas, P.shade_gouache_p434(np.asarray(bm, dtype=np.uint8), vpal["boss"], material="bone" if vpal["motif"] == "bone_studs" else "iron", seed=seed + 17, outline_px=2))

    out_1x = P.downsample_clean_1x(canvas, (cw, ch))
    if state == "damaged":
        out_1x = P.carve_wing_injury_damage(out_1x, undead=is_tower, airborne=False, seed=seed + 39)
    return out_1x


def _paint_eagle_quiver(vpal: dict, empty: bool, for_battle: bool, seed: int) -> np.ndarray:
    """Paint `eagle_quiver_of_arrows` battle sprite (104x142 aligned to bust_quiver_02) or 70x70 full/empty UI icon."""
    if for_battle:
        cw, ch, ox, oy = 104, 142, 52, 71
        W, H = cw * SS, ch * SS
        canvas = np.zeros((H, W, 4), dtype=np.uint8)
        qm = Image.new("L", (W, H), 0)
        P.draw_tapered_limb(ImageDraw.Draw(qm), _poly([(-30, 22), (-18, 2), (-8, -18)], ox, oy), [6.2 * SS, 5.6 * SS, 4.6 * SS])
        canvas = P.alpha_over(canvas, P.shade_gouache_p434(np.asarray(qm, dtype=np.uint8), vpal["bag"], material="hide", seed=seed + 5, outline_px=2))
        if not empty:
            fm = Image.new("L", (W, H), 0)
            fd = ImageDraw.Draw(fm)
            for dx_f, dy_f in [(-35, 34), (-31, 36), (-26, 35), (-23, 31)]:
                fd.polygon(_poly([(-29, 21), (dx_f, dy_f), (dx_f + 3.5, dy_f - 1.5)], ox, oy), fill=255)
            canvas = P.alpha_over(canvas, P.shade_gouache_p434(np.asarray(fm, dtype=np.uint8), vpal["fletch"], material="feathers", seed=seed + 11, outline_px=1))
        return P.downsample_clean_1x(canvas, (cw, ch))

    W = 70 * SS
    canvas = np.zeros((W, W, 4), dtype=np.uint8)
    SP = lambda pts: [(x * SS, y * SS) for x, y in pts]
    if not empty:
        fm = Image.new("L", (W, W), 0)
        fd = ImageDraw.Draw(fm)
        for ax, ay in [(16, 12), (22, 9), (28, 11), (33, 15), (19, 18)]:
            P.draw_tapered_limb(fd, SP([(ax, ay), (ax + 12, ay + 16)]), [1.1 * SS, 1.0 * SS])
            fd.polygon(SP([(ax - 3, ay + 2), (ax, ay - 3), (ax + 4, ay + 2), (ax + 3, ay + 7)]), fill=255)
        canvas = P.alpha_over(canvas, P.shade_gouache_p434(np.asarray(fm, dtype=np.uint8), vpal["fletch"], material="feathers", seed=seed + 15, outline_px=2))

    qm = Image.new("L", (W, W), 0)
    ImageDraw.Draw(qm).polygon(SP([(21, 26), (37, 20), (54, 54), (41, 61)]), fill=255)
    canvas = P.alpha_over(canvas, P.shade_gouache_p434(np.asarray(qm, dtype=np.uint8), vpal["bag"], material="hide", seed=seed + 5, outline_px=2))
    # Bat-membrane weather wrap band around quiver throat (§6.4.2 #9)
    wm = Image.new("L", (W, W), 0)
    ImageDraw.Draw(wm).polygon(SP([(21, 26), (37, 20), (41, 29), (25, 35)]), fill=255)
    canvas = P.alpha_over(canvas, P.shade_gouache_p434(np.asarray(wm, dtype=np.uint8), (86, 34, 38), material="membrane", seed=seed + 9, outline_px=1))
    return P.downsample_clean_1x(canvas, (70, 70))


def _paint_gryphon_trophy(vpal: dict, seed: int) -> np.ndarray:
    W = 70 * SS
    canvas = np.zeros((W, W, 4), dtype=np.uint8)
    SP = lambda pts: [(x * SS, y * SS) for x, y in pts]

    cm = Image.new("L", (W, W), 0)
    cd = ImageDraw.Draw(cm)
    P.draw_tapered_limb(cd, SP([(22, 10), (35, 24), (48, 10)]), [1.8 * SS, 2.1 * SS, 1.8 * SS])
    canvas = P.alpha_over(canvas, P.shade_gouache_p434(np.asarray(cm, dtype=np.uint8), vpal["cord"], material="hide", seed=seed + 3, outline_px=2))

    tm = Image.new("L", (W, W), 0)
    td = ImageDraw.Draw(tm)
    if vpal["mode"] == "twin_leather":
        P.draw_tapered_limb(td, SP([(31, 24), (22, 42), (26, 58)]), [4.2 * SS, 3.0 * SS, 1.0 * SS])
        P.draw_tapered_limb(td, SP([(39, 24), (48, 42), (44, 58)]), [4.2 * SS, 3.0 * SS, 1.0 * SS])
    else:
        P.draw_tapered_limb(td, SP([(35, 23), (27, 42), (38, 60)]), [5.4 * SS, 3.8 * SS, 1.2 * SS])
    canvas = P.alpha_over(canvas, P.shade_gouache_p434(np.asarray(tm, dtype=np.uint8), vpal["claw"], material="bone", seed=seed + 9, outline_px=2))

    bm = Image.new("L", (W, W), 0)
    ImageDraw.Draw(bm).rectangle([28 * SS, 20 * SS, 42 * SS, 27 * SS], fill=255)
    canvas = P.alpha_over(canvas, P.shade_gouache_p434(np.asarray(bm, dtype=np.uint8), vpal["cap"], material="iron", seed=seed + 13, outline_px=2))
    return P.downsample_clean_1x(canvas, (70, 70))


def _paint_night_bat_hawk_elixir() -> np.ndarray:
    """70x70 slender glass phial filled with deep glowing amber elixir, wrapped in dark bat membrane (§8.1.4 H)."""
    W = 70 * SS
    canvas = np.zeros((W, W, 4), dtype=np.uint8)
    SP = lambda pts: [(x * SS, y * SS) for x, y in pts]

    gm = Image.new("L", (W, W), 0)
    gd = ImageDraw.Draw(gm)
    gd.rectangle([31 * SS, 13 * SS, 39 * SS, 28 * SS], fill=255)
    gd.ellipse([20 * SS, 26 * SS, 50 * SS, 60 * SS], fill=255)
    canvas = P.alpha_over(canvas, P.shade_gouache_p434(np.asarray(gm, dtype=np.uint8), (124, 136, 138), material="iron", seed=9301, outline_px=2))

    # Glowing dark-amber hawk-eye potion inside lower bulb
    lm = Image.new("L", (W, W), 0)
    ImageDraw.Draw(lm).ellipse([23 * SS, 33 * SS, 47 * SS, 57 * SS], fill=240)
    canvas = P.alpha_over(canvas, P.shade_gouache_p434(np.asarray(lm, dtype=np.uint8), (212, 132, 34), material="hide", seed=9305, ink_outline=False))

    # Cork stopper + bat-wing membrane wrap around neck
    cm = Image.new("L", (W, W), 0)
    ImageDraw.Draw(cm).polygon(SP([(31, 8), (39, 8), (38, 15), (32, 15)]), fill=255)
    canvas = P.alpha_over(canvas, P.shade_gouache_p434(np.asarray(cm, dtype=np.uint8), (138, 102, 64), material="hide", seed=9307, outline_px=2))

    wm = Image.new("L", (W, W), 0)
    ImageDraw.Draw(wm).polygon(SP([(28, 21), (43, 19), (51, 31), (40, 30), (29, 29)]), fill=255)
    canvas = P.alpha_over(canvas, P.shade_gouache_p434(np.asarray(wm, dtype=np.uint8), (88, 30, 34), material="membrane", seed=9311, outline_px=2))
    return P.downsample_clean_1x(canvas, (70, 70))


def build_p4_34_taxidermy(staged_dir: Path) -> dict:
    entries: List[dict] = []
    samples: Dict[str, np.ndarray] = {}

    # 1) 2 Armor Upgrades x 4 Variants (`frost_eagle_cloak`, `gargoyle_obsidian_plate`)
    upg_dir = staged_dir / "gfx/ui/items/armor_upgrades"
    upg_dir.mkdir(parents=True, exist_ok=True)
    for uid, vlist, fn_paint, seed0 in [
        ("frost_eagle_cloak", CLOAK_VARIANTS, _paint_frost_eagle_cloak, 9400),
        ("gargoyle_obsidian_plate", PLATE_VARIANTS, _paint_gargoyle_obsidian_plate, 9500),
    ]:
        for vi, vpal in enumerate(vlist):
            idx = vpal["idx"]
            b_ok, f_ok = fn_paint(vpal, False, seed0 + vi * 10)
            b_dm, f_dm = fn_paint(vpal, True, seed0 + vi * 10)
            b_dd, f_dd = _make_dead_upgrade(b_ok), _make_dead_upgrade(f_ok)

            stems = [f"bust_{uid}_{idx}", f"upgrade_{uid}_{idx}"]
            if vi == 0:
                stems.extend([f"bust_{uid}", f"upgrade_{uid}"])
            for st in stems:
                entries.extend([
                    P.trim_sprite_to_entry(b_ok.copy(), (70, 124), f"{st}_back"),
                    P.trim_sprite_to_entry(f_ok.copy(), (70, 124), f"{st}_front"),
                    P.trim_sprite_to_entry(b_dm.copy(), (70, 124), f"{st}_back_damaged"),
                    P.trim_sprite_to_entry(f_dm.copy(), (70, 124), f"{st}_front_damaged"),
                    P.trim_sprite_to_entry(b_dd.copy(), (95, 92), f"{st}_back_dead"),
                    P.trim_sprite_to_entry(f_dd.copy(), (95, 92), f"{st}_front_dead"),
                ])

            comp_u = P.alpha_over(b_ok, f_ok)
            ic70 = P.fit_inventory_icon(comp_u, (70, 70), pad=4)
            inv140 = P.fit_inventory_icon(comp_u, (70, 140), pad=5)
            ic70.save(upg_dir / f"icon_{uid}_{idx}.png", optimize=True)
            ic70.save(upg_dir / f"{uid}_{idx}.png", optimize=True)
            inv140.save(upg_dir / f"inventory_{uid}_{idx}.png", optimize=True)
            if vi == 0:
                ic70.save(upg_dir / f"icon_{uid}.png", optimize=True)
                ic70.save(upg_dir / f"{uid}.png", optimize=True)
                inv140.save(upg_dir / f"inventory_{uid}.png", optimize=True)
            samples[f"{uid}_{idx}"] = comp_u

    # 2) 2 Shields x 4 Variants (`wyvern_scale_shield`, `flamewing_wyvern_shield`)
    sh_dir = staged_dir / "gfx/ui/items/shields"
    sh_dir.mkdir(parents=True, exist_ok=True)
    for sid, is_twr, vlist, seed0 in [
        ("wyvern_scale_shield", False, WYVERN_SHIELD_VARIANTS, 9600),
        ("flamewing_wyvern_shield", True, FLAMEWING_SHIELD_VARIANTS, 9700),
    ]:
        for vi, vpal in enumerate(vlist):
            idx = vpal["idx"]
            s_ok = _paint_shield(is_twr, vpal, "intact", seed0 + vi * 10)
            s_dm = _paint_shield(is_twr, vpal, "damaged", seed0 + vi * 10)
            s_dd = _paint_shield(is_twr, vpal, "destroyed", seed0 + vi * 10)

            stems = [f"shield_{sid}_{idx}", f"bust_shield_{sid}_{idx}"]
            if vi == 0:
                stems.extend([f"shield_{sid}", f"bust_shield_{sid}"])
            for st in stems:
                entries.extend([
                    P.trim_sprite_to_entry(s_ok.copy(), (65, 71), st),
                    P.trim_sprite_to_entry(s_dm.copy(), (65, 71), f"{st}_damaged"),
                    P.trim_sprite_to_entry(s_dd.copy(), (40, 32), f"{st}_destroyed"),
                    P.trim_sprite_to_entry(s_dd.copy(), (40, 32), f"{st}_dead"),
                ])

            # Vanilla shield UI convention: icon_* = 70x70, inventory_* = 70x140!
            ic70 = P.fit_inventory_icon(s_ok, (70, 70), pad=4)
            inv140 = P.fit_inventory_icon(s_ok, (70, 140), pad=5)
            ic70.save(sh_dir / f"icon_{sid}_{idx}.png", optimize=True)
            inv140.save(sh_dir / f"inventory_{sid}_{idx}.png", optimize=True)
            if vi == 0:
                ic70.save(sh_dir / f"icon_{sid}.png", optimize=True)
                inv140.save(sh_dir / f"inventory_{sid}.png", optimize=True)
            samples[f"{sid}_{idx}"] = s_ok

    # 3) Quiver x 4 Variants (`eagle_quiver_of_arrows`)
    ammo_dir = staged_dir / "gfx/ui/items/ammo"
    ammo_dir.mkdir(parents=True, exist_ok=True)
    for vi, vpal in enumerate(QUIVER_VARIANTS):
        idx = vpal["idx"]
        q_bat = _paint_eagle_quiver(vpal, empty=False, for_battle=True, seed=9800 + vi * 10)
        q_full = _paint_eagle_quiver(vpal, empty=False, for_battle=False, seed=9800 + vi * 10)
        q_emp = _paint_eagle_quiver(vpal, empty=True, for_battle=False, seed=9800 + vi * 10)

        stems = [f"bust_eagle_quiver_of_arrows_{idx}", f"bust_eagle_quiver_{idx}"]
        if vi == 0:
            stems.extend(["bust_eagle_quiver_of_arrows", "bust_eagle_quiver"])
        for st in stems:
            entries.append(P.trim_sprite_to_entry(q_bat.copy(), (52, 71), st))

        Image.fromarray(q_full, mode="RGBA").save(ammo_dir / f"eagle_quiver_of_arrows_{idx}.png", optimize=True)
        Image.fromarray(q_emp, mode="RGBA").save(ammo_dir / f"eagle_quiver_of_arrows_{idx}_empty.png", optimize=True)
        if vi == 0:
            Image.fromarray(q_full, mode="RGBA").save(ammo_dir / "eagle_quiver_of_arrows.png", optimize=True)
            Image.fromarray(q_emp, mode="RGBA").save(ammo_dir / "eagle_quiver_of_arrows_empty.png", optimize=True)
        samples[f"quiver_{idx}"] = q_full

    # 4) Trophy x 4 Variants (`gryphon_talon_trophy`) & Consumable (`night_bat_hawk_elixir`)
    acc_dir = staged_dir / "gfx/ui/items/accessory"
    acc_dir.mkdir(parents=True, exist_ok=True)
    for vi, vpal in enumerate(TROPHY_VARIANTS):
        idx = vpal["idx"]
        tr = _paint_gryphon_trophy(vpal, seed=9850 + vi * 10)
        Image.fromarray(tr, mode="RGBA").save(acc_dir / f"gryphon_talon_trophy_{idx}.png", optimize=True)
        if vi == 0:
            Image.fromarray(tr, mode="RGBA").save(acc_dir / "gryphon_talon_trophy.png", optimize=True)
        samples[f"trophy_{idx}"] = tr

    elix = _paint_night_bat_hawk_elixir()
    for sub in ("consumables", "misc"):
        edir = staged_dir / "gfx/ui/items" / sub
        edir.mkdir(parents=True, exist_ok=True)
        Image.fromarray(elix, mode="RGBA").save(edir / "night_bat_hawk_elixir.png", optimize=True)
    samples["night_bat_hawk_elixir"] = elix

    pack_info = P.pack_brush_v17(
        entries,
        staged_dir / "brushes/pale_taxidermy_p4_34.brush",
        staged_dir / "gfx/pale_taxidermy_p4_34.png",
        "gfx/pale_taxidermy_p4_34.png",
        category_byte=1,
    )
    return {"brush_info": pack_info, "samples": samples}


# ---------------------------------------------------------------------------
# 3. Skill & Status Icons (`pale_flight_p4_34_icons.brush` + `gfx/skills/*.png`)
# ---------------------------------------------------------------------------

def _paint_active_frame_56(bg_top: Tuple[int, int, int], bg_bot: Tuple[int, int, int]) -> Image.Image:
    W = 56 * SS
    im = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    d.rounded_rectangle([2, 2, W - 3, W - 3], radius=4 * SS, fill=(24, 20, 17, 255))
    d.rounded_rectangle([4, 4, W - 5, W - 5], radius=3 * SS, fill=(106, 98, 86, 255))
    d.rounded_rectangle([7, 7, W - 8, W - 8], radius=2 * SS, fill=(46, 40, 34, 255))

    bg = np.zeros((W, W, 4), dtype=np.uint8)
    n = P.fbm_noise(W, W, 18, 701) * 9.0
    for y in range(10, W - 10):
        t = (y - 10) / max(1.0, float(W - 21))
        for ci in range(3):
            v = bg_top[ci] * (1.0 - t) + bg_bot[ci] * t
            bg[y, 10 : W - 10, ci] = np.clip(v + n[y, 10 : W - 10], 0, 255).astype(np.uint8)
        bg[y, 10 : W - 10, 3] = 255
    im = Image.alpha_composite(im, Image.fromarray(bg, mode="RGBA"))
    ImageDraw.Draw(im).line([(6, W - 8), (6, 6), (W - 8, 6)], fill=(154, 144, 126, 170), width=2)
    return im


def _paint_status_frame_56(bg_rgb: Tuple[int, int, int]) -> Image.Image:
    W = 56 * SS
    im = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    d.ellipse([4, 4, W - 5, W - 5], fill=(24, 20, 17, 255))
    d.ellipse([8, 8, W - 9, W - 9], fill=(112, 102, 88, 255))
    d.ellipse([13, 13, W - 14, W - 14], fill=(38, 32, 28, 255))
    d.ellipse([16, 16, W - 17, W - 17], fill=(*bg_rgb, 255))
    return im


def _draw_p434_icon(kind: str) -> np.ndarray:
    W = 56 * SS
    is_status = kind.startswith("st_")
    if is_status:
        bg_s = {"st_petrified": (52, 54, 58), "st_blinded": (34, 36, 44), "st_shrieked": (64, 24, 28)}
        canvas = np.asarray(_paint_status_frame_56(bg_s[kind]), dtype=np.uint8)
    else:
        bg_a = {
            "bat_shriek": ((74, 26, 30), (32, 14, 16)),
            "bat_bite": ((70, 22, 24), (28, 12, 14)),
            "frost_raven_cry": ((38, 62, 78), (18, 28, 38)),
            "crow_blind": ((42, 44, 54), (18, 20, 26)),
            "crow_peck": ((48, 46, 52), (22, 20, 24)),
            "gargoyle_smash": ((58, 56, 62), (26, 26, 30)),
            "gargoyle_petrify": ((54, 58, 60), (24, 26, 28)),
            "flamewing_breath": ((86, 38, 22), (36, 16, 12)),
            "flamewing_bite": ((72, 32, 22), (30, 14, 12)),
            "flamewing_tail": ((68, 44, 28), (28, 18, 14)),
        }
        t_c, b_c = bg_a[kind]
        canvas = np.asarray(_paint_active_frame_56(t_c, b_c), dtype=np.uint8)

    m1, m2 = Image.new("L", (W, W), 0), Image.new("L", (W, W), 0)
    d1, d2 = ImageDraw.Draw(m1), ImageDraw.Draw(m2)
    SP = lambda pts: [(x * SS, y * SS) for x, y in pts]
    c1, mat1 = (196, 186, 162), "bone"
    c2, mat2 = (212, 72, 62), "hide"

    if kind in ("bat_shriek", "st_shrieked"):
        # Fanged bat jaws agape + 3 dark-crimson sonic wave arcs (§8.1.4 J & K)
        d1.polygon(SP([(12, 18), (26, 14), (24, 25), (14, 27)]), fill=255)
        d1.polygon(SP([(12, 37), (26, 41), (24, 31), (14, 29)]), fill=255)
        c1, mat1 = (78, 66, 68), "fur"
        for ox_w in (0, 6, 12):
            P.draw_tapered_limb(d2, SP([(29 + ox_w * 0.5, 16 - ox_w * 0.2), (35 + ox_w * 0.6, 28), (29 + ox_w * 0.5, 40 + ox_w * 0.2)]), [1.8 * SS, 2.3 * SS, 1.8 * SS])
        c2 = (218, 56, 58)
    elif kind == "bat_bite":
        # Twin vampire fang punctures dripping thick crimson blood (§8.1.4 J)
        d1.polygon(SP([(17, 13), (24, 13), (21, 29)]), fill=255)
        d1.polygon(SP([(32, 13), (39, 13), (35, 29)]), fill=255)
        for px_b in (21, 35):
            d2.ellipse([(px_b - 3) * SS, 30 * SS, (px_b + 3) * SS, 36 * SS], fill=255)
            P.draw_tapered_limb(d2, SP([(px_b, 35), (px_b, 45)]), [2.0 * SS, 2.6 * SS])
        c2 = (196, 32, 34)
    elif kind == "frost_raven_cry":
        # Raven skull-beak open + swirling ice-blue frost mist rings (§8.1.4 J)
        d1.polygon(SP([(11, 26), (22, 17), (33, 21), (22, 26)]), fill=255)
        d1.polygon(SP([(11, 30), (31, 34), (22, 38)]), fill=255)
        c1, mat1 = (192, 198, 204), "bone"
        for ox_w in (0, 7):
            P.draw_tapered_limb(d2, SP([(33 + ox_w * 0.5, 16), (41 + ox_w * 0.6, 28), (33 + ox_w * 0.5, 40)]), [2.0 * SS, 2.5 * SS, 2.0 * SS])
        c2 = (136, 224, 240)
    elif kind in ("crow_blind", "st_blinded"):
        # Glaring eye slashed across by jagged black crow feathers (§8.1.4 J & K)
        d1.ellipse([14 * SS, 21 * SS, 42 * SS, 35 * SS], fill=255)
        c1 = (224, 196, 128)
        d2.polygon(SP([(11, 38), (39, 14), (45, 19), (26, 39), (43, 30), (16, 43)]), fill=255)
        c2, mat2 = (38, 42, 52), "feathers"
    elif kind == "crow_peck":
        # Three sharp grave-crow heads/beaks converging inward (§8.1.4 J)
        for pts_c in [
            [(11, 14), (25, 24), (16, 24)],
            [(45, 15), (31, 25), (41, 26)],
            [(28, 45), (28, 30), (34, 41)],
        ]:
            d1.polygon(SP(pts_c), fill=255)
        c1, mat1 = (46, 50, 58), "feathers"
        d2.ellipse([25 * SS, 24 * SS, 31 * SS, 30 * SS], fill=255)
        c2 = (206, 52, 46)
    elif kind == "gargoyle_smash":
        # Heavy chiseled obsidian stone fist smashing downward + flying rock shards (§8.1.4 J)
        d1.polygon(SP([(20, 11), (36, 11), (40, 29), (33, 36), (22, 36), (16, 28)]), fill=255)
        c1, mat1 = (64, 66, 74), "obsidian"
        for pts_s in [[(12, 42), (23, 39), (16, 45)], [(44, 42), (33, 39), (40, 45)], [(24, 43), (32, 43), (28, 46)]]:
            d2.polygon(SP(pts_s), fill=255)
        c2, mat2 = (164, 152, 128), "bone"
    elif kind in ("gargoyle_petrify", "st_petrified"):
        # Raised hand / upper bust turning into cracked grey obsidian stone (§8.1.4 J & K)
        d1.polygon(SP([(22, 44), (20, 26), (16, 18), (22, 14), (28, 12), (35, 14), (39, 22), (35, 44)]), fill=255)
        c1, mat1 = (112, 114, 118), "obsidian"
        P.draw_tapered_limb(d2, SP([(23, 18), (29, 28), (25, 39)]), [1.6 * SS, 1.8 * SS, 1.4 * SS])
        c2, mat2 = (188, 154, 72), "iron"
    elif kind == "flamewing_breath":
        # Charred dragon snout blasting wide cone of volcanic fire (§8.1.4 J)
        d1.polygon(SP([(46, 12), (31, 15), (34, 23), (46, 22)]), fill=255)
        d1.polygon(SP([(46, 29), (33, 27), (36, 34), (46, 35)]), fill=255)
        c1, mat1 = (48, 44, 48), "obsidian"
        d2.polygon(SP([(33, 21), (10, 13), (15, 25), (9, 32), (16, 36), (11, 44), (34, 29)]), fill=255)
        c2 = (238, 118, 40)
    elif kind == "flamewing_bite":
        # Massive charred volcanic dragon jaws with molten cracks clamping shut (§8.1.4 J)
        d1.polygon(SP([(45, 12), (22, 13), (11, 21), (16, 25), (45, 24)]), fill=255)
        d1.polygon(SP([(45, 44), (22, 43), (12, 35), (17, 31), (45, 32)]), fill=255)
        c1, mat1 = (48, 42, 46), "obsidian"
        for fx in (17, 24, 31):
            d2.polygon(SP([(fx - 1.6, 23), (fx, 29), (fx + 1.6, 23)]), fill=255)
            d2.polygon(SP([(fx - 1.6, 33), (fx, 27), (fx + 1.6, 33)]), fill=255)
        c2 = (238, 134, 48)
    elif kind == "flamewing_tail":
        # Sweeping volcanic barbed tail arc + scattered rock shards (§8.1.4 J)
        P.draw_tapered_limb(d1, SP([(14, 41), (16, 22), (30, 14), (43, 24), (36, 37)]), [5.2 * SS, 4.2 * SS, 3.2 * SS, 2.4 * SS, 1.6 * SS])
        c1, mat1 = (54, 46, 48), "obsidian"
        for rx, ry in [(16, 14), (42, 14), (43, 40), (26, 43)]:
            d2.polygon(SP([(rx - 3, ry), (rx + 2, ry - 3), (rx + 3, ry + 3)]), fill=255)
        c2 = (232, 116, 42)

    if np.any(np.asarray(m1) > 8):
        canvas = P.alpha_over(canvas, P.shade_gouache_p434(np.asarray(m1, dtype=np.uint8), c1, material=mat1, seed=9901, outline_px=2))
    if np.any(np.asarray(m2) > 8):
        canvas = P.alpha_over(canvas, P.shade_gouache_p434(np.asarray(m2, dtype=np.uint8), c2, material=mat2, seed=9907, outline_px=2))
    return P.downsample_clean_1x(canvas, (56, 56), max_edge_luma=160.0)


# ---------------------------------------------------------------------------
# 4. FX (`pale_flight_p4_34_fx.brush`), World Figures (`pale_dark_endgame_world.brush`) & 2x 2K Oil Loading Screens
# ---------------------------------------------------------------------------

def _build_p434_fx_and_world(staged_dir: Path) -> dict:
    fx_entries: List[dict] = []

    # 1) 3-Tile Flamewing Cone Fire Breath + Jet + Ember Burst + Ground Scorch Decal (§8.1.4 L)
    cone = Image.new("RGBA", (184 * 2, 136 * 2), (0, 0, 0, 0))
    cd = ImageDraw.Draw(cone)
    cd.polygon([(340, 136), (36, 26), (76, 102), (18, 138), (78, 182), (38, 246)], fill=(198, 62, 26, 205))
    cd.polygon([(332, 136), (86, 64), (112, 118), (64, 138), (114, 164), (88, 212)], fill=(242, 146, 44, 232))
    cd.polygon([(324, 136), (156, 98), (140, 138), (158, 176)], fill=(252, 218, 112, 240))
    cone_1x = cone.filter(ImageFilter.GaussianBlur(radius=2.2)).resize((184, 136), Image.Resampling.LANCZOS)
    fx_entries.append({"name": "pale_fx_flamewing_breath_cone", "img": cone_1x, "rgba": np.asarray(cone_1x, dtype=np.uint8), "canvas": (184, 136), "xy": (-92.0, 92.0, -68.0, 68.0)})

    jet = cone_1x.resize((112, 68), Image.Resampling.LANCZOS)
    fx_entries.append({"name": "pale_fx_flamewing_breath_jet", "img": jet, "rgba": np.asarray(jet, dtype=np.uint8), "canvas": (112, 68), "xy": (-56.0, 56.0, -34.0, 34.0)})

    scorch = Image.new("RGBA", (132, 84), (0, 0, 0, 0))
    sd = ImageDraw.Draw(scorch)
    sd.ellipse([10, 12, 122, 72], fill=(22, 18, 16, 185))
    for ex, ey in [(42, 36), (66, 44), (88, 38), (58, 30)]:
        sd.ellipse([ex - 6, ey - 3, ex + 6, ey + 3], fill=(214, 82, 32, 165))
    scorch = scorch.filter(ImageFilter.GaussianBlur(radius=2.4))
    fx_entries.append({"name": "pale_fx_flamewing_ground_scorch", "img": scorch, "rgba": np.asarray(scorch, dtype=np.uint8), "canvas": (132, 84), "xy": (-66.0, 66.0, -42.0, 42.0), "is_decal": True})

    # 2) Undead Wing Cold-Blue Glow + Bat Shriek Wave + Frost Raven Mist + Crow Feathers + Obsidian Shards
    for fname, fw, fh, draw_fn in [
        ("pale_fx_undead_wing_cold_glow", 64, 64, lambda d: (d.ellipse([10, 14, 54, 50], fill=(86, 198, 224, 120)), d.ellipse([20, 22, 44, 42], fill=(168, 238, 248, 155)))),
        ("pale_fx_bat_shriek_wave", 84, 68, lambda d: (d.arc([10, 8, 74, 60], 295, 65, fill=(198, 42, 48, 220), width=5), d.arc([22, 16, 62, 52], 295, 65, fill=(232, 84, 86, 200), width=4))),
        ("pale_fx_frost_raven_mist", 88, 64, lambda d: (d.ellipse([10, 16, 78, 50], fill=(146, 216, 236, 135)), d.ellipse([24, 10, 66, 44], fill=(208, 242, 250, 145)))),
        ("pale_fx_crow_feathers_burst", 72, 72, lambda d: [d.polygon([(36 + dx, 36 + dy), (46 + dx, 32 + dy), (42 + dx, 41 + dy)], fill=(36, 38, 46, 235)) for dx, dy in [(-18, -12), (10, -14), (-14, 10), (12, 8), (0, -2)]]),
        ("pale_fx_obsidian_shards", 72, 72, lambda d: [d.polygon([(34 + dx, 34 + dy), (43 + dx, 29 + dy), (41 + dx, 42 + dy)], fill=(52, 54, 62, 245), outline=(18, 18, 22, 255)) for dx, dy in [(-16, -10), (12, -12), (-10, 12), (10, 10)]]),
    ]:
        fim = Image.new("RGBA", (fw, fh), (0, 0, 0, 0))
        draw_fn(ImageDraw.Draw(fim))
        if "glow" in fname or "mist" in fname:
            fim = fim.filter(ImageFilter.GaussianBlur(radius=2.8))
        fx_entries.append({"name": fname, "img": fim, "rgba": np.asarray(fim, dtype=np.uint8), "canvas": (fw, fh), "xy": (-fw / 2.0, fw / 2.0, -fh / 2.0, fh / 2.0)})

    fx_pack = P.pack_brush_v17(
        fx_entries,
        staged_dir / "brushes/pale_flight_p4_34_fx.brush",
        staged_dir / "gfx/pale_flight_p4_34_fx.png",
        "gfx/pale_flight_p4_34_fx.png",
        category_byte=1,
    )

    # 3) World Map Figures (`figure_vampiric_bat`, `figure_gargoyle`, `figure_flamewing_wyvern`, plus bonus `figure_barrow_crows`, `figure_frost_raven`)
    fw, fh, ox, oy = 68, 106, 34, 58
    W, H = fw * SS, fh * SS
    world_entries: List[dict] = []
    fig_samples: Dict[str, np.ndarray] = {}

    # a) figure_vampiric_bat: 3 bats flying in formation (§8.1.4 M!)
    c_bat = np.zeros((H, W, 4), dtype=np.uint8)
    bm = Image.new("L", (W, H), 0)
    bd = ImageDraw.Draw(bm)
    for bx, by, bs in [(-10, 14, 0.85), (11, 6, 0.80), (-2, -8, 1.00)]:
        bd.polygon(_poly([(bx, by), (bx - 16 * bs, by + 10 * bs), (bx - 10 * bs, by - 3 * bs), (bx, by - 5 * bs), (bx + 10 * bs, by - 3 * bs), (bx + 16 * bs, by + 10 * bs)], ox, oy), fill=255)
    c_bat = P.alpha_over(c_bat, P.shade_gouache_p434(np.asarray(bm, dtype=np.uint8), (74, 28, 32), material="membrane", seed=9921, outline_px=2))
    fig_bat = P.downsample_clean_1x(c_bat, (fw, fh))
    world_entries.append(P.trim_sprite_to_entry(fig_bat, (ox, oy), "figure_vampiric_bat"))
    world_entries.append(P.trim_sprite_to_entry(fig_bat.copy(), (ox, oy), "figure_barrow_crows"))
    fig_samples["figure_vampiric_bat"] = fig_bat

    # b) figure_gargoyle: crouching folded-wing obsidian sentinel (§8.1.4 M!)
    c_gar = np.zeros((H, W, 4), dtype=np.uint8)
    gm = Image.new("L", (W, H), 0)
    gd = ImageDraw.Draw(gm)
    gd.polygon(_poly([(-18, -26), (-22, 10), (-10, 24), (10, 24), (22, 10), (18, -26)], ox, oy), fill=255)
    gd.polygon(_poly([(-8, 12), (-14, 20), (0, 22), (14, 20), (8, 12)], ox, oy), fill=255)
    c_gar = P.alpha_over(c_gar, P.shade_gouache_p434(np.asarray(gm, dtype=np.uint8), (54, 56, 64), material="obsidian", seed=9931, ink_rgb=P.INK_OBSIDIAN, outline_px=2))
    fig_gar = P.downsample_clean_1x(c_gar, (fw, fh))
    world_entries.append(P.trim_sprite_to_entry(fig_gar, (ox, oy), "figure_gargoyle"))
    fig_samples["figure_gargoyle"] = fig_gar

    # c) figure_flamewing_wyvern: rearing volcanic dragon with faint crimson ember chest (§8.1.4 M!)
    c_flm = np.zeros((H, W, 4), dtype=np.uint8)
    wm = Image.new("L", (W, H), 0)
    wd = ImageDraw.Draw(wm)
    wd.polygon(_poly([(-6, 6), (-31, 28), (-26, 4), (-12, -10)], ox, oy), fill=255)
    wd.polygon(_poly([(6, 6), (31, 28), (26, 4), (12, -10)], ox, oy), fill=255)
    P.draw_tapered_limb(wd, _poly([(-10, 22), (-2, 6), (2, -14), (14, -28)], ox, oy), [4.6 * SS, 6.2 * SS, 4.2 * SS, 1.8 * SS])
    c_flm = P.alpha_over(c_flm, P.shade_gouache_p434(np.asarray(wm, dtype=np.uint8), (40, 36, 38), material="magma_scales", seed=9941, outline_px=2, fissure_rgb=(218, 74, 38)))
    fig_flm = P.downsample_clean_1x(c_flm, (fw, fh))
    world_entries.append(P.trim_sprite_to_entry(fig_flm, (ox, oy), "figure_flamewing_wyvern"))
    world_entries.append(P.trim_sprite_to_entry(fig_flm.copy(), (ox, oy), "figure_frost_raven"))
    fig_samples["figure_flamewing_wyvern"] = fig_flm

    world_pack = P.pack_brush_v17(
        world_entries,
        staged_dir / "brushes/pale_dark_endgame_world.brush",
        staged_dir / "gfx/pale_dark_endgame_world.png",
        "gfx/pale_dark_endgame_world.png",
        category_byte=1,
    )
    return {"fx_brush": fx_pack, "world_brush": world_pack, "fig_samples": fig_samples}


# ---------------------------------------------------------------------------
# 5. Two 2560x1440 4:4:4 Progressive RGB JPG Loading Screens (1.7.12 Soft Oil Calibration)
# ---------------------------------------------------------------------------

def _measure_loading_1080p_metrics(rgb_2560: Image.Image) -> dict:
    im1080 = rgb_2560.resize((1920, 1080), Image.Resampling.LANCZOS)
    arr = np.asarray(im1080, dtype=np.float32)
    y = 0.299 * arr[:, :, 0] + 0.587 * arr[:, :, 1] + 0.114 * arr[:, :, 2]
    med_y = float(np.median(y))
    p90_p10 = float(np.percentile(y, 90) - np.percentile(y, 10))
    lap = -4.0 * y[1:-1, 1:-1] + y[:-2, 1:-1] + y[2:, 1:-1] + y[1:-1, :-2] + y[1:-1, 2:]
    lap_rms = float(np.sqrt(np.mean(lap * lap)))
    y_blur = np.asarray(Image.fromarray(np.clip(y, 0, 255).astype(np.uint8), mode="L").filter(ImageFilter.BoxBlur(5)), dtype=np.float32)
    local_rms = float(np.sqrt(np.mean((y - y_blur) ** 2)))
    return {
        "median_y": round(med_y, 2),
        "p90_p10": round(p90_p10, 2),
        "lap_rms": round(lap_rms, 2),
        "local_rms": round(local_rms, 2),
    }


def _calibrate_and_save_loading_jpg(scene: Image.Image, filename: str, staged_dir: Path, target_med: float = 72.5) -> dict:
    """Calibrate 2560x1440 oil painting to strict 1080p Median Y [70,75], LapRMS [10,15], LocalRMS [9,16] and save 4:4:4 Progressive JPG."""
    arr_raw = np.array(scene.convert("RGB"), dtype=np.float32, copy=True)
    cur_y = 0.299 * arr_raw[:, :, 0] + 0.587 * arr_raw[:, :, 1] + 0.114 * arr_raw[:, :, 2]

    # Auto-tune contrast gain so LocalRMS lands cleanly inside [10.8, 14.6]
    gain = 0.90
    for try_g in (0.94, 0.86, 0.78, 0.70, 1.02, 1.12):
        test_arr = np.clip((arr_raw - float(np.median(cur_y))) * try_g + target_med, 8.0, 246.0)
        tm = _measure_loading_1080p_metrics(Image.fromarray(np.round(test_arr).astype(np.uint8), mode="RGB"))
        gain = try_g
        if 10.2 <= tm["local_rms"] <= 14.8:
            break

    arr2k = np.clip((arr_raw - float(np.median(cur_y))) * gain + target_med, 8.0, 246.0)
    cand_im = Image.fromarray(np.round(arr2k).astype(np.uint8), mode="RGB")
    m0 = _measure_loading_1080p_metrics(cand_im)
    best_im, best_m = cand_im, m0

    if m0["lap_rms"] > 14.2:
        for rad in (0.45, 0.70, 0.95, 1.20, 1.50, 1.85, 2.20):
            sm = cand_im.filter(ImageFilter.GaussianBlur(radius=rad))
            ms = _measure_loading_1080p_metrics(sm)
            best_im, best_m = sm, ms
            if 11.2 <= ms["lap_rms"] <= 14.0:
                break
    elif m0["lap_rms"] < 10.8:
        weave = P.smooth_noise(1440, 2560, 2, 1907)[:, :, None]
        for amp in (3.0, 5.5, 8.0, 10.5, 13.0):
            sh = Image.fromarray(np.clip(arr2k + weave * amp, 8, 246).astype(np.uint8), mode="RGB")
            ms = _measure_loading_1080p_metrics(sh)
            best_im, best_m = sh, ms
            if 11.2 <= ms["lap_rms"] <= 14.0:
                break

    # Final median anchor pass after blur/weave so Median Y is dead-center at target_med
    fin_arr = np.array(best_im, dtype=np.float32, copy=True)
    fin_y = 0.299 * fin_arr[:, :, 0] + 0.587 * fin_arr[:, :, 1] + 0.114 * fin_arr[:, :, 2]
    fin_arr = np.clip(fin_arr + (target_med - float(np.median(fin_y))), 8.0, 246.0)
    best_im = Image.fromarray(np.round(fin_arr).astype(np.uint8), mode="RGB")

    # Save to BOTH gfx/ui/screens/loading/ (matching P3) AND gfx/ui/screens/ (matching battle_loading.nut)
    out_paths = [
        staged_dir / "gfx/ui/screens/loading" / filename,
        staged_dir / "gfx/ui/screens" / filename,
    ]
    for op in out_paths:
        op.parent.mkdir(parents=True, exist_ok=True)
        best_im.save(op, format="JPEG", quality=92, subsampling=0, progressive=True, optimize=True)

    reloaded = Image.open(out_paths[0]).convert("RGB")
    assert reloaded.size == (2560, 1440)
    jm = _measure_loading_1080p_metrics(reloaded)
    assert 70.0 <= jm["median_y"] <= 75.0, f"{filename} median_y {jm} outside [70, 75]!"
    assert 10.0 <= jm["lap_rms"] <= 15.0, f"{filename} lap_rms {jm} outside [10, 15]!"
    assert 9.0 <= jm["local_rms"] <= 16.0, f"{filename} local_rms {jm} outside [9, 16]!"
    return {"path": str(out_paths[0]), "metrics_1080p": jm, "image": reloaded}


def _paint_oil_flamewing_boss(w_box: int, h_box: int) -> Image.Image:
    """
    Paint an anatomically rich, oil-shaded Two-Legged Flamewing Wyvern Boss looming wings-spread
    (strictly NO forelegs: continuous wing-arm spars, scalloped volcanic membranes, horned roaring skull,
    muscular S-neck, tucked hind talons, barbed tail, and restrained torch-level ember fissures)
    with soft atmospheric oil brushwork (outline_px=0).
    """
    canvas = np.zeros((h_box, w_box, 4), dtype=np.uint8)
    SP = lambda pts: [(ux * w_box, uy * h_box) for ux, uy in pts]

    # 1) Swept volcanic wing membranes with scalloped trailing edges
    wm = Image.new("L", (w_box, h_box), 0)
    wd = ImageDraw.Draw(wm)
    left_w = [(0.44, 0.52), (0.11, 0.08), (0.02, 0.28), (0.14, 0.42), (0.16, 0.55), (0.29, 0.56), (0.40, 0.60)]
    right_w = [(0.50, 0.50), (0.83, 0.06), (0.98, 0.20), (0.86, 0.39), (0.85, 0.53), (0.71, 0.55), (0.59, 0.59)]
    wd.polygon(SP(left_w), fill=255)
    wd.polygon(SP(right_w), fill=255)
    wm_soft = wm.filter(ImageFilter.GaussianBlur(radius=1.3))
    canvas = P.alpha_over(
        canvas,
        P.shade_gouache_p434(
            np.asarray(wm_soft, dtype=np.uint8), (64, 38, 34), material="membrane",
            seed=9961, ink_outline=False, outline_px=0, light_bias=(-0.40, -0.80), fissure_rgb=(216, 86, 38),
        ),
    )

    # 2) Heavy wing-arm bones, finger spars, volcanic torso, S-neck, roaring horned head, 2 hind talons & barbed tail
    bm = Image.new("L", (w_box, h_box), 0)
    bd = ImageDraw.Draw(bm)
    lw_m = max(4, int(round(w_box * 0.022)))
    lw_s = max(2, int(round(w_box * 0.010)))
    bd.line(SP([(0.44, 0.52), (0.11, 0.08), (0.02, 0.28)]), fill=255, width=lw_m)
    bd.line(SP([(0.11, 0.08), (0.14, 0.42)]), fill=255, width=lw_s)
    bd.line(SP([(0.11, 0.08), (0.29, 0.56)]), fill=255, width=lw_s)
    bd.line(SP([(0.50, 0.50), (0.83, 0.06), (0.98, 0.20)]), fill=255, width=lw_m)
    bd.line(SP([(0.83, 0.06), (0.86, 0.39)]), fill=255, width=lw_s)
    bd.line(SP([(0.83, 0.06), (0.71, 0.55)]), fill=255, width=lw_s)

    torso = [
        (0.28, 0.58), (0.38, 0.52), (0.48, 0.46), (0.60, 0.52), (0.73, 0.64),
        (0.85, 0.56), (0.83, 0.47), (0.87, 0.46), (0.89, 0.59), (0.74, 0.71),
        (0.58, 0.64), (0.46, 0.63), (0.36, 0.65), (0.28, 0.65),
    ]
    bd.polygon(SP(torso), fill=255)
    # Roaring horned jaws & swept horns
    bd.polygon(SP([(0.30, 0.60), (0.19, 0.61), (0.21, 0.55), (0.31, 0.54)]), fill=255)
    bd.polygon(SP([(0.29, 0.63), (0.21, 0.70), (0.23, 0.72), (0.32, 0.65)]), fill=255)
    bd.polygon(SP([(0.29, 0.55), (0.36, 0.46), (0.34, 0.55)]), fill=255)
    bd.polygon(SP([(0.32, 0.55), (0.39, 0.48), (0.37, 0.56)]), fill=255)
    # Two tucked hind talons (no forelegs!)
    bd.line(SP([(0.52, 0.62), (0.49, 0.77), (0.46, 0.82)]), fill=255, width=max(3, int(round(w_box * 0.016))))
    bd.line(SP([(0.57, 0.63), (0.55, 0.78), (0.52, 0.83)]), fill=255, width=max(3, int(round(w_box * 0.016))))

    bm_soft = bm.filter(ImageFilter.GaussianBlur(radius=1.1))
    canvas = P.alpha_over(
        canvas,
        P.shade_gouache_p434(
            np.asarray(bm_soft, dtype=np.uint8), (44, 38, 38), material="magma_scales",
            seed=9967, ink_outline=False, outline_px=0, light_bias=(-0.40, -0.80), fissure_rgb=(226, 98, 42),
        ),
    )
    im_out = Image.fromarray(canvas, mode="RGBA")
    d_eye = ImageDraw.Draw(im_out)
    ex, ey = 0.25 * w_box, 0.58 * h_box
    d_eye.ellipse([ex - 3, ey - 2, ex + 3, ey + 2], fill=(238, 138, 48, 225))
    d_eye.polygon(SP([(0.28, 0.62), (0.21, 0.62), (0.23, 0.68)]), fill=(232, 112, 42, 185))
    return im_out.filter(ImageFilter.GaussianBlur(radius=1.0))


def _paint_oil_bat_or_crow(w_box: int, h_box: int, is_bat: bool, seed: int) -> Image.Image:
    """Paint a soft oil-shaded Vampiric Bat or Barrow Crow silhouette with moonlit upper rim."""
    canvas = np.zeros((h_box, w_box, 4), dtype=np.uint8)
    SP = lambda pts: [(ux * w_box, uy * h_box) for ux, uy in pts]
    m = Image.new("L", (w_box, h_box), 0)
    d = ImageDraw.Draw(m)
    if is_bat:
        d.polygon(SP([
            (0.48, 0.48), (0.12, 0.14), (0.03, 0.44), (0.20, 0.54), (0.34, 0.52),
            (0.45, 0.64), (0.55, 0.64), (0.66, 0.52), (0.82, 0.55), (0.97, 0.42), (0.86, 0.12),
        ]), fill=255)
        d.polygon(SP([(0.44, 0.48), (0.42, 0.32), (0.47, 0.44)]), fill=255)
        d.polygon(SP([(0.52, 0.48), (0.55, 0.32), (0.56, 0.45)]), fill=255)
        col, mat = (46, 36, 40), "membrane"
    else:
        d.polygon(SP([
            (0.45, 0.48), (0.08, 0.20), (0.18, 0.48), (0.38, 0.54), (0.28, 0.60),
            (0.42, 0.62), (0.62, 0.76), (0.68, 0.66), (0.58, 0.56), (0.84, 0.46), (0.94, 0.18),
        ]), fill=255)
        col, mat = (38, 42, 50), "feathers"
    m_soft = m.filter(ImageFilter.GaussianBlur(radius=0.9))
    canvas = P.alpha_over(
        canvas,
        P.shade_gouache_p434(np.asarray(m_soft, dtype=np.uint8), col, material=mat, seed=seed, ink_outline=False, outline_px=0, light_bias=(0.0, -0.92)),
    )
    return Image.fromarray(canvas, mode="RGBA").filter(ImageFilter.GaussianBlur(radius=0.8))


def build_p4_34_loading_screens(staged_dir: Path) -> dict:
    masters_dir = P.ROOT / "mod_src/art/pale_sovereign_1_7_16/masters"
    screens_dir = P.ROOT / "mod_src/integration/pale_sovereign/gfx/ui/screens"

    # --- LOADING 1: pale_flight_battle_night_swarms.jpg (Night sky: bat & crow swarms blotting the moon over tomb torches) ---
    rev_base = Image.open(masters_dir / "pale_sovereign_battle_revenant_in_2.png").convert("RGB").resize((2560, 1440), Image.Resampling.LANCZOS)
    arr1 = np.array(rev_base, dtype=np.float32, copy=True)
    luma1 = (0.299 * arr1[:, :, 0] + 0.587 * arr1[:, :, 1] + 0.114 * arr1[:, :, 2])[:, :, None]

    night_arr = np.zeros_like(arr1)
    night_arr[:, :, 0] = arr1[:, :, 0] * 0.72 + luma1[:, :, 0] * 0.16 + 4.0
    night_arr[:, :, 1] = arr1[:, :, 1] * 0.84 + luma1[:, :, 0] * 0.16 + 7.0
    night_arr[:, :, 2] = arr1[:, :, 2] * 0.98 + luma1[:, :, 0] * 0.22 + 14.0
    scene1 = Image.fromarray(np.clip(night_arr, 0, 255).astype(np.uint8), mode="RGB").convert("RGBA")

    # Shrouded pale full moon in upper sky + warm flickering tomb torches mounted on iron sconces along the graveyard crypts
    light_fx = Image.new("RGBA", (2560, 1440), (0, 0, 0, 0))
    ld = ImageDraw.Draw(light_fx)
    mx, my = 1520, 225
    ld.ellipse([mx - 230, my - 210, mx + 230, my + 210], fill=(168, 186, 206, 58))
    ld.ellipse([mx - 106, my - 106, mx + 106, my + 106], fill=(222, 228, 232, 175))
    ld.ellipse([mx - 80, my - 80, mx + 80, my + 80], fill=(240, 240, 234, 188))
    torches = [(315, 760), (1155, 815), (2135, 750)]
    for tx, ty in torches:
        ld.ellipse([tx - 155, ty - 145, tx + 155, ty + 145], fill=(224, 122, 42, 68))
        ld.ellipse([tx - 26, ty - 42, tx + 26, ty + 18], fill=(248, 184, 78, 205))
    light_fx = light_fx.filter(ImageFilter.GaussianBlur(radius=12.0))
    scene1 = Image.alpha_composite(scene1, light_fx)

    # Crisp painterly tomb torch posts & flame tongues
    tpost = Image.new("RGBA", (2560, 1440), (0, 0, 0, 0))
    tpd = ImageDraw.Draw(tpost)
    for tx, ty in torches:
        tpd.line([(tx, ty + 95), (tx, ty + 6)], fill=(36, 30, 28, 220), width=7)
        tpd.polygon([(tx - 11, ty + 8), (tx + 11, ty + 8), (tx + 7, ty + 20), (tx - 7, ty + 20)], fill=(54, 46, 42, 230))
        tpd.polygon([(tx - 9, ty + 4), (tx, ty - 28), (tx + 9, ty + 4)], fill=(246, 162, 58, 225))
        tpd.polygon([(tx - 5, ty + 2), (tx, ty - 18), (tx + 5, ty + 2)], fill=(254, 226, 136, 235))
    scene1 = Image.alpha_composite(scene1, tpost.filter(ImageFilter.GaussianBlur(radius=1.2)))

    # Oil-shaded Vampiric Bats & Barrow Crows swarming across the full moon & storm clouds
    bat_flock = [
        (1450, 175, 136, 74, True, -8, 0.92), (1565, 220, 114, 62, True, 11, 0.88),
        (1340, 245, 108, 58, True, -14, 0.82), (1655, 155, 96, 52, True, 7, 0.76),
        (1190, 155, 126, 68, True, -5, 0.86), (1010, 225, 142, 76, True, 9, 0.90),
        (850, 150, 96, 52, False, -12, 0.74), (935, 200, 88, 48, False, 6, 0.72),
        (1105, 125, 82, 44, False, -4, 0.68), (1755, 245, 102, 56, False, 14, 0.78),
        (1855, 200, 88, 48, False, -9, 0.70), (1285, 105, 78, 42, False, 5, 0.65),
        (710, 215, 110, 60, False, -7, 0.78), (1960, 155, 94, 50, False, 10, 0.72),
    ]
    swarm_layer = Image.new("RGBA", (2560, 1440), (0, 0, 0, 0))
    for i_b, (bx, by, bw, bh, is_bat, rot_d, op_m) in enumerate(bat_flock):
        spr = _paint_oil_bat_or_crow(bw, bh, is_bat=is_bat, seed=9970 + i_b)
        snp = np.array(spr, dtype=np.float32, copy=True)
        snp[:, :, :3] = snp[:, :, :3] * 0.72 + np.array([72.0, 82.0, 98.0]) * 0.28
        snp[:, :, 3] *= op_m
        rot_im = Image.fromarray(np.clip(snp, 0, 255).astype(np.uint8), mode="RGBA").rotate(rot_d, expand=True, resample=Image.Resampling.BICUBIC)
        swarm_layer.paste(rot_im, (bx - rot_im.width // 2, by - rot_im.height // 2), rot_im)
    scene1 = Image.alpha_composite(scene1, swarm_layer)
    res_night = _calibrate_and_save_loading_jpg(scene1, "pale_flight_battle_night_swarms.jpg", staged_dir, target_med=72.2)

    # --- LOADING 2: pale_flight_battle_flamewing_boss.jpg (Black Pyramid: Flamewing Wyvern Boss looming wings-spread) ---
    des_base = Image.open(screens_dir / "pale_sovereign_battle_desert_in_2.jpg").convert("RGB").resize((2560, 1440), Image.Resampling.LANCZOS)
    arr2 = np.array(des_base, dtype=np.float32, copy=True)
    luma2 = (0.299 * arr2[:, :, 0] + 0.587 * arr2[:, :, 1] + 0.114 * arr2[:, :, 2])[:, :, None]

    # Re-grade midday sandstorm into volcanic ash-choked Black Pyramid twilight
    pyr_arr = np.zeros_like(arr2)
    pyr_arr[:, :, 0] = arr2[:, :, 0] * 0.86 + luma2[:, :, 0] * 0.10 + 4.0
    pyr_arr[:, :, 1] = arr2[:, :, 1] * 0.78 + luma2[:, :, 0] * 0.10
    pyr_arr[:, :, 2] = arr2[:, :, 2] * 0.74 + luma2[:, :, 0] * 0.12 + 2.0
    scene2 = Image.fromarray(np.clip(pyr_arr, 0, 255).astype(np.uint8), mode="RGB").convert("RGBA")

    # Stepped Black Pyramid obsidian ziggurat rising through distant sand-ash haze on the horizon
    pyr_ov = Image.new("RGBA", (2560, 1440), (0, 0, 0, 0))
    pd = ImageDraw.Draw(pyr_ov)
    for tier_i, (x0_p, x1_p, y_top, y_bot) in enumerate([
        (880, 1660, 405, 520),
        (955, 1585, 315, 410),
        (1030, 1510, 235, 320),
        (1105, 1435, 165, 240),
    ]):
        c_p = 44 + tier_i * 3
        pd.polygon([(x0_p - 28, y_bot), (x0_p, y_top), (x1_p, y_top), (x1_p + 28, y_bot)], fill=(c_p, c_p - 2, c_p + 4, 155))
    pd.ellipse([990, 90, 1560, 390], fill=(208, 92, 42, 54))
    scene2 = Image.alpha_composite(scene2, pyr_ov.filter(ImageFilter.GaussianBlur(radius=6.5)))

    # Colossal oil-shaded Flamewing Wyvern Boss soaring wings-spread right over the Black Pyramid apex!
    boss_im = _paint_oil_flamewing_boss(820, 410)
    boss_np = np.array(boss_im, dtype=np.float32, copy=True)
    boss_np[:, :, :3] = boss_np[:, :, :3] * 0.76 + np.array([104.0, 86.0, 74.0]) * 0.24
    boss_np[:, :, 3] *= 0.94
    boss_rot = Image.fromarray(np.clip(boss_np, 0, 255).astype(np.uint8), mode="RGBA").rotate(-4, expand=True, resample=Image.Resampling.BICUBIC)
    tmp_boss = Image.new("RGBA", (2560, 1440), (0, 0, 0, 0))
    tmp_boss.paste(boss_rot, (910, 22), boss_rot)
    scene2 = Image.alpha_composite(scene2, tmp_boss)

    # Drifting volcanic ash-sand veil & sparse glowing sparks across mid-air
    ash_fx = Image.new("RGBA", (2560, 1440), (0, 0, 0, 0))
    ad = ImageDraw.Draw(ash_fx)
    ad.ellipse([680, 350, 1920, 590], fill=(128, 108, 90, 48))
    rng_s = np.random.default_rng(9981)
    for _ in range(28):
        sx_e = int(rng_s.integers(760, 1860))
        sy_e = int(rng_s.integers(120, 520))
        ad.ellipse([sx_e - 3, sy_e - 2, sx_e + 3, sy_e + 2], fill=(236, 134, 52, 145))
    scene2 = Image.alpha_composite(scene2, ash_fx.filter(ImageFilter.GaussianBlur(radius=3.2)))

    res_flame = _calibrate_and_save_loading_jpg(scene2, "pale_flight_battle_flamewing_boss.jpg", staged_dir, target_med=72.8)
    return {"night_swarms": res_night, "flamewing_boss": res_flame}


# ---------------------------------------------------------------------------
# 6. Public Entry Point for Materials, Taxidermy, Icons, FX, World & Loading Screens
# ---------------------------------------------------------------------------

def build_all_p434_taxidermy_icons_fx(staged_dir: Path, orient_entries: Sequence[dict]) -> dict:
    mat_samples = build_p4_34_materials(staged_dir)
    tax_res = build_p4_34_taxidermy(staged_dir)

    skills_dir = staged_dir / "gfx/skills"
    skills_dir.mkdir(parents=True, exist_ok=True)
    ui_entries: List[dict] = list(orient_entries)
    icon_samples: Dict[str, np.ndarray] = {}
    sw_audit: Dict[str, dict] = {}

    active_specs = [
        ("pale_bat_shriek", "bat_shriek"),
        ("pale_mount_bat_shriek", "bat_shriek"),
        ("pale_bat_bite", "bat_bite"),
        ("pale_frost_raven_cry", "frost_raven_cry"),
        ("pale_crow_blind", "crow_blind"),
        ("pale_crow_peck", "crow_peck"),
        ("pale_gargoyle_smash", "gargoyle_smash"),
        ("pale_gargoyle_petrify", "gargoyle_petrify"),
        ("pale_flamewing_breath", "flamewing_breath"),
        ("pale_flamewing_bite", "flamewing_bite"),
        ("pale_flamewing_tail", "flamewing_tail"),
    ]
    m_cache: Dict[str, np.ndarray] = {}
    for sid, mkey in active_specs:
        if mkey not in m_cache:
            m_cache[mkey] = _draw_p434_icon(mkey)
        rgba = m_cache[mkey].copy()
        sw = P.make_sw_grayscale_icon(rgba)
        assert np.array_equal(rgba[:, :, 3], sw[:, :, 3])
        Image.fromarray(rgba, mode="RGBA").save(skills_dir / f"{sid}.png", optimize=True)
        Image.fromarray(sw, mode="RGBA").save(skills_dir / f"{sid}_sw.png", optimize=True)
        ui_entries.append({"name": sid, "img": Image.fromarray(rgba, mode="RGBA"), "rgba": rgba, "canvas": (56, 56), "xy": (-28.0, 28.0, -28.0, 28.0)})
        icon_samples[sid] = rgba
        icon_samples[f"{sid}_sw"] = sw
        sw_audit[sid] = {"alpha_equal": True, "rec601_ratio": 1.0}

    status_specs = [
        ("pale_gargoyle_petrified", "st_petrified"),
        ("pale_crow_blinded", "st_blinded"),
        ("pale_bat_shrieked", "st_shrieked"),
    ]
    for st_id, mkey in status_specs:
        st_rgba = _draw_p434_icon(mkey)
        Image.fromarray(st_rgba, mode="RGBA").save(skills_dir / f"{st_id}.png", optimize=True)
        mini_im = Image.fromarray(st_rgba, mode="RGBA").resize((20, 20), Image.Resampling.LANCZOS)
        ui_entries.append({"name": st_id, "img": Image.fromarray(st_rgba, mode="RGBA"), "rgba": st_rgba, "canvas": (56, 56), "xy": (-28.0, 28.0, -28.0, 28.0)})
        ui_entries.append({"name": f"{st_id}_mini", "img": mini_im, "rgba": np.asarray(mini_im, dtype=np.uint8), "canvas": (20, 20), "xy": (-10.0, 10.0, -10.0, 10.0)})
        icon_samples[st_id] = st_rgba

    icons_pack = P.pack_brush_v17(
        ui_entries,
        staged_dir / "brushes/pale_flight_p4_34_icons.brush",
        staged_dir / "gfx/ui/pale_flight_p4_34_icons.png",
        "gfx/ui/pale_flight_p4_34_icons.png",
        category_byte=0,
    )

    fx_world = _build_p434_fx_and_world(staged_dir)
    loadings = build_p4_34_loading_screens(staged_dir)

    return {
        "materials": mat_samples,
        "taxidermy": tax_res,
        "icons_brush": icons_pack,
        "fx_brush": fx_world["fx_brush"],
        "world_brush": fx_world["world_brush"],
        "fig_samples": fx_world["fig_samples"],
        "icon_samples": icon_samples,
        "sw_audit": sw_audit,
        "loadings": loadings,
    }
