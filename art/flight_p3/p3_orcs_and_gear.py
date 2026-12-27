"""
Phase P3 Orc Units & Shaman Equipment Formal Art Generator (§6.2, §8.1.4 F & G).
Sculpts Orc Shaman heads, one-bare-shoulder bone/pelt vestments, open-face skull crowns,
gnarled totem staffs, and Sky-Raider / Wyvern-Rider adornments directly harmonized with
Overhype Studios' hand-painted vanilla orc brushwork (entity_2.brush).
"""

from __future__ import annotations

import math
from pathlib import Path
from typing import Dict, List, Sequence, Tuple

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageOps

import p3_painter as P

SS = 3

ORC_W, ORC_H = 174, 214
ORC_OX, ORC_OY = 87, 107

DEAD_W, DEAD_H = 238, 186
DEAD_OX, DEAD_OY = 119, 93

WEP_W, WEP_H = 144, 142
WEP_OX, WEP_OY = 72, 71


def _w2p(wx: float, wy: float, ox: int, oy: int) -> Tuple[float, float]:
    return ((ox + wx) * SS, (oy - wy) * SS)


def _poly(pts: Sequence[Tuple[float, float]], ox: int, oy: int) -> List[Tuple[float, float]]:
    return [_w2p(x, y, ox, oy) for x, y in pts]


def _place_vanilla_on_orc_canvas(
    brush_id: str,
    scale_xy: Tuple[float, float] = (1.0, 1.0),
    shift_xy: Tuple[int, int] = (0, 0),
) -> np.ndarray:
    """Place an upright vanilla orc sprite onto the full 174x214 (origin 87, 107) canvas."""
    im, meta = P.load_vanilla_sprite(brush_id)
    l, r, b, t = meta["xy"]
    sx, sy = scale_xy
    if abs(sx - 1.0) > 1e-3 or abs(sy - 1.0) > 1e-3:
        nw = max(4, int(round(im.width * sx)))
        nh = max(4, int(round(im.height * sy)))
        im = im.resize((nw, nh), Image.Resampling.LANCZOS)
        cx_w = 0.5 * (l + r) * sx
        cy_w = 0.5 * (b + t) * sy
        px = int(round(ORC_OX + cx_w - nw * 0.5 + shift_xy[0]))
        py = int(round(ORC_OY - cy_w - nh * 0.5 - shift_xy[1]))
    else:
        px = int(round(ORC_OX + l + shift_xy[0]))
        py = int(round(ORC_OY - t - shift_xy[1]))

    canvas = Image.new("RGBA", (ORC_W, ORC_H), (0, 0, 0, 0))
    canvas.paste(im, (px, py))
    return np.array(canvas, dtype=np.uint8, copy=True)


def _regrade_rgb_preserving_shading(
    rgba: np.ndarray,
    target_rgb: Tuple[int, int, int],
    sat_mix: float = 0.78,
    gain: float = 1.0,
) -> np.ndarray:
    """Re-pigment an authentic hand-painted sprite while preserving 100% of its brush volume & ink lines."""
    out = rgba.astype(np.float32)
    vis = out[:, :, 3] > 8
    if not np.any(vis):
        return rgba.copy()
    luma = 0.299 * out[:, :, 0] + 0.587 * out[:, :, 1] + 0.114 * out[:, :, 2]
    med_l = max(24.0, float(np.median(luma[out[:, :, 3] >= 160])))
    rel = (luma / med_l) * gain
    # Preserve very dark ink outlines (< 38 luma) unmodified
    ink_w = np.clip((luma - 28.0) / 36.0, 0.0, 1.0)[:, :, None]
    tgt = np.array(target_rgb, dtype=np.float32)[None, None, :] * rel[:, :, None]
    blended = out[:, :, :3] * (1.0 - sat_mix * ink_w) + tgt * (sat_mix * ink_w)
    out[:, :, :3] = np.clip(blended, 0.0, 255.0)
    return np.round(out).astype(np.uint8)


# ---------------------------------------------------------------------------
# 1. Orc Shaman Heads x 4 Variants (Gaunt/Hunched Vanilla Sculpt + Warpaint)
# ---------------------------------------------------------------------------

SHAMAN_HEAD_SPECS = [
    {"idx": "01", "src": "bust_orc_01_head_01", "skin": (94, 122, 70),  "mark": "white_handprint"},
    {"idx": "02", "src": "bust_orc_01_head_02", "skin": (110, 118, 102),"mark": "elder_one_eye"},
    {"idx": "03", "src": "bust_orc_01_head_03", "skin": (64, 94, 58),   "mark": "red_ochre_spiral"},
    {"idx": "04", "src": "bust_orc_02_head_01", "skin": (124, 126, 68), "mark": "bone_piercings"},
]


def _paint_shaman_head(spec: dict, seed: int) -> Tuple[np.ndarray, np.ndarray]:
    """
    Sculpt gaunt, hunched shaman head (`0.85x` width, `-2px` hunched forward-down) from genuine
    hand-painted vanilla orc head brushwork, integrating warpaint into the skin's luminance relief.
    """
    sx = 0.80 if spec["src"] == "bust_orc_02_head_01" else 0.86
    sy = 0.90 if spec["src"] == "bust_orc_02_head_01" else 0.96
    base_1x = _place_vanilla_on_orc_canvas(spec["src"], scale_xy=(sx, sy), shift_xy=(-2, -1))
    graded = _regrade_rgb_preserving_shading(base_1x, spec["skin"], sat_mix=0.72)

    # Upsample 3x to paint crisp luminance-integrated warpaint/scars/piercings, then downsample cleanly
    W, H = ORC_W * SS, ORC_H * SS
    hi_im = Image.fromarray(graded, mode="RGBA").resize((W, H), Image.Resampling.BICUBIC)
    hi = np.array(hi_im, dtype=np.float32, copy=True)
    luma_hi = (0.299 * hi[:, :, 0] + 0.587 * hi[:, :, 1] + 0.114 * hi[:, :, 2]) / 255.0
    skin_alpha = hi[:, :, 3]

    ov = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    md = ImageDraw.Draw(ov)
    mk = spec["mark"]

    if mk == "white_handprint":
        # Chalky white-clay palm print across left-center face + 5 splayed fingers across brow
        px, py = _w2p(-11, 12, ORC_OX, ORC_OY)
        md.ellipse([px - 7.5 * SS, py - 5.5 * SS, px + 6.5 * SS, py + 6.5 * SS], fill=(228, 224, 210, 210))
        for fx_d, fy_d in [(-20, 29), (-14, 33), (-8, 32), (-2, 28), (4, 17)]:
            md.line([_w2p(-11, 13, ORC_OX, ORC_OY), _w2p(fx_d, fy_d, ORC_OX, ORC_OY)], fill=(228, 224, 210, 205), width=2 * SS + 1)
    elif mk == "elder_one_eye":
        # Vertical battle scar + milky blind right/left eye + elder ash brow marks
        md.line([_w2p(-19, 30, ORC_OX, ORC_OY), _w2p(-17, 2, ORC_OX, ORC_OY)], fill=(48, 22, 20, 225), width=2 * SS)
        ex, ey = _w2p(-18, 17.5, ORC_OX, ORC_OY)
        md.ellipse([ex - 2.4 * SS, ey - 1.6 * SS, ex + 2.4 * SS, ey + 1.6 * SS], fill=(206, 214, 208, 235))
        for dx_a in (-12, -6, 0):
            ax, ay = _w2p(dx_a, 29, ORC_OX, ORC_OY)
            md.ellipse([ax - 1.5 * SS, ay - 1.5 * SS, ax + 1.5 * SS, ay + 1.5 * SS], fill=(214, 210, 196, 195))
    elif mk == "red_ochre_spiral":
        ochre = (176, 52, 34, 215)
        spiral = [(-11, 25), (-16, 28), (-15, 33), (-7, 34), (-2, 29), (-5, 22), (-16, 21)]
        md.line(_poly(spiral, ORC_OX, ORC_OY), fill=ochre, width=2 * SS + 1)
        md.line(_poly([(-24, 10), (-14, 7)], ORC_OX, ORC_OY), fill=ochre, width=2 * SS)
        md.line(_poly([(-1, 7), (9, 10)], ORC_OX, ORC_OY), fill=ochre, width=2 * SS)
    elif mk == "bone_piercings":
        bone_c = (224, 212, 182, 248)
        ink_c = (28, 22, 16, 245)
        for bx, by, br in [(-14, 7, 2.8), (2, 24, 2.3), (7, 6, 2.3), (18, 14, 2.6)]:
            cx_b, cy_b = _w2p(bx, by, ORC_OX, ORC_OY)
            md.ellipse([cx_b - (br + 0.5) * SS, cy_b - (br + 0.5) * SS, cx_b + (br + 0.5) * SS, cy_b + (br + 0.5) * SS], outline=ink_c, width=3)
            md.ellipse([cx_b - br * SS, cy_b - br * SS, cx_b + br * SS, cy_b + br * SS], outline=bone_c, width=2)

    ov_np = np.array(ov, dtype=np.float32, copy=True)
    if mk != "bone_piercings":
        # Multiply warpaint RGB by underlying orc skin shading relief so pores, wrinkles & eye hollows show through!
        relief = np.clip(0.45 + 0.85 * luma_hi, 0.35, 1.18)[:, :, None]
        ov_np[:, :, :3] = np.clip(ov_np[:, :, :3] * relief, 0.0, 255.0)
        # Keep dark ink lines / deep eye sockets intact
        eye_keep = np.clip((luma_hi - 0.16) / 0.16, 0.15, 1.0)
        ov_np[:, :, 3] = np.minimum(ov_np[:, :, 3], skin_alpha) * eye_keep

    comp_hi = P.alpha_over(hi.astype(np.uint8), np.clip(np.round(ov_np), 0, 255).astype(np.uint8))
    alive_1x = P.downsample_clean_1x(comp_hi, (ORC_W, ORC_H))

    # Severed corpse head on 238x186 dead canvas
    ys, xs = np.where(alive_1x[:, :, 3] > 12)
    crop = alive_1x[int(ys.min()) : int(ys.max()) + 1, int(xs.min()) : int(xs.max()) + 1]
    rot = Image.fromarray(crop, mode="RGBA").rotate(-72, expand=True, resample=Image.Resampling.BICUBIC)
    dead_im = Image.new("RGBA", (DEAD_W, DEAD_H), (0, 0, 0, 0))
    dead_im.paste(rot, (DEAD_OX + 10, DEAD_OY - 18))
    dead_1x = P.downsample_clean_1x(np.array(dead_im, dtype=np.uint8, copy=True), (DEAD_W, DEAD_H))
    return alive_1x, dead_1x


# ---------------------------------------------------------------------------
# 2. Orc Shaman Robe x 4 Variants (Vanilla Hide/Bone Sculpt + Stitched Fetishes)
# ---------------------------------------------------------------------------

ROBE_SPECS = [
    {"idx": "01", "cloth": (122, 110, 88), "overlay_src": "bust_orc_02_armor_02", "trim": "ribs"},
    {"idx": "02", "cloth": (138, 80, 48),  "overlay_src": "bust_orc_02_armor_01", "trim": "fangs"},
    {"idx": "03", "cloth": (52, 48, 48),   "overlay_src": "bust_orc_01_armor_02", "trim": "feathers"},
    {"idx": "04", "cloth": (102, 104, 102),"overlay_src": "bust_orc_02_armor_02", "trim": "wyvern_scales"},
]


def _paint_shaman_robe(spec: dict, damaged: bool, seed: int) -> np.ndarray:
    """
    Combine genuine Overhype draped orc tunic (`bust_orc_01_armor_01` carved asymmetrically to expose
    one bare shoulder per §8.1.4 G!) with genuine Overhype bone/fang/fur overlays + custom fetishes.
    """
    base_tunic = _place_vanilla_on_orc_canvas("bust_orc_01_armor_01")
    tunic_graded = _regrade_rgb_preserving_shading(base_tunic, spec["cloth"], sat_mix=0.80)

    # Carve diagonal one-bare-shoulder cut on left orc shoulder (X < -16, Y > -8) with clean dark seam
    W, H = ORC_W * SS, ORC_H * SS
    tunic_hi = np.array(Image.fromarray(tunic_graded, mode="RGBA").resize((W, H), Image.Resampling.BICUBIC), dtype=np.uint8, copy=True)
    cut_m = Image.new("L", (W, H), 255)
    ImageDraw.Draw(cut_m).polygon(_poly([(-56, 34), (-6, 34), (-20, -10), (-56, -4)], ORC_OX, ORC_OY), fill=0)
    cut_np = np.asarray(cut_m, dtype=np.uint8)
    tunic_hi[:, :, 3] = np.minimum(tunic_hi[:, :, 3], cut_np)

    # Layer genuine Overhype bone-rib / fang-necklace / fur harness (`overlay_src`)
    ov_van = _place_vanilla_on_orc_canvas(spec["overlay_src"])
    if spec["trim"] == "wyvern_scales":
        ov_van = _regrade_rgb_preserving_shading(ov_van, (62, 98, 56), sat_mix=0.82)
    elif spec["trim"] == "feathers":
        ov_van = _regrade_rgb_preserving_shading(ov_van, (46, 44, 46), sat_mix=0.75)
    ov_hi = np.array(Image.fromarray(ov_van, mode="RGBA").resize((W, H), Image.Resampling.BICUBIC), dtype=np.uint8, copy=True)
    canvas = P.alpha_over(tunic_hi, ov_hi)

    # Additional distinct gouache fetishes for feathers (v2) and shed wyvern scales (v3)
    if spec["trim"] in ("feathers", "wyvern_scales"):
        fmask = Image.new("L", (W, H), 0)
        fd = ImageDraw.Draw(fmask)
        if spec["trim"] == "feathers":
            for fx, fy in [(14, 14), (24, 11), (33, 5), (-10, -16), (0, -21), (10, -24)]:
                fd.polygon(_poly([(fx - 3, fy + 3), (fx + 2, fy - 14), (fx + 5.5, fy - 2)], ORC_OX, ORC_OY), fill=255)
            f_rgb, f_mat = (62, 82, 74), "hide"
        else:
            for sx, sy in [(12, 10), (23, 8), (33, 2), (18, -5), (29, -9), (-8, -18), (3, -23), (14, -26)]:
                fd.polygon(_poly([(sx - 5.2, sy + 3.2), (sx + 5.2, sy + 3.2), (sx + 3.5, sy - 6.5), (sx - 3.5, sy - 6.5)], ORC_OX, ORC_OY), fill=255)
            f_rgb, f_mat = (58, 96, 54), "scales"
        canvas = P.alpha_over(canvas, P.shade_gouache_layer(np.asarray(fmask, dtype=np.uint8), f_rgb, material=f_mat, seed=seed + 27, outline_px=2))

    out_1x = P.downsample_clean_1x(canvas, (ORC_W, ORC_H))
    if damaged:
        out_1x = P.carve_wing_injury_damage(out_1x, undead=False, airborne=False, seed=seed + 55)
    return out_1x


def _make_dead_from_torso(rgba_1x: np.ndarray, target_box: Tuple[int, int] = (DEAD_W, DEAD_H)) -> np.ndarray:
    ys, xs = np.where(rgba_1x[:, :, 3] > 12)
    crop = rgba_1x[int(ys.min()) : int(ys.max()) + 1, int(xs.min()) : int(xs.max()) + 1]
    rot = Image.fromarray(crop, mode="RGBA").rotate(-82, expand=True, resample=Image.Resampling.BICUBIC)
    dw, dh = target_box
    out = Image.new("RGBA", (dw, dh), (0, 0, 0, 0))
    out.paste(rot, (dw // 2 - rot.width // 2 + 2, dh // 2 - rot.height // 2 - 2))
    return P.downsample_clean_1x(np.array(out, dtype=np.uint8, copy=True), (dw, dh))


# ---------------------------------------------------------------------------
# 3. Orc Shaman Crown x 4 Variants (Vanilla Beast-Skull Sculpt <= +47 px)
# ---------------------------------------------------------------------------

CROWN_SPECS = [
    {"idx": "01", "bone": (198, 186, 154), "accent": (72, 64, 52),  "kind": "beast_feathers"},
    {"idx": "02", "bone": (188, 178, 154), "accent": (122, 94, 62), "kind": "stag_antlers"},
    {"idx": "03", "bone": (180, 168, 138), "accent": (218, 206, 176),"kind": "boar_tusks"},
    {"idx": "04", "bone": (76, 102, 68),   "accent": (182, 172, 144),"kind": "wyvern_skull"},
]


def _paint_shaman_crown(spec: dict, damaged: bool, seed: int) -> Tuple[np.ndarray, np.ndarray]:
    """
    Sculpt open-face skull crown from genuine Overhype `bust_orc_02_helmet_01` cranium brushwork,
    capped strictly <= +48 px and leaving shaman face & eyes 100% unobstructed!
    """
    W, H = ORC_W * SS, ORC_H * SS
    canvas = np.zeros((H, W, 4), dtype=np.uint8)
    kd = spec["kind"]

    # Back accents (dried swamp feathers / compact stag antlers)
    amask = Image.new("L", (W, H), 0)
    ad = ImageDraw.Draw(amask)
    if kd == "beast_feathers":
        for fx0, fy0, fx1, fy1 in [(6, 33, 24, 44), (10, 27, 28, 35), (12, 21, 26, 25)]:
            ad.polygon(_poly([(fx0, fy0 + 2.5), (fx1, fy1), (fx0 + 3, fy0 - 3)], ORC_OX, ORC_OY), fill=255)
        canvas = P.alpha_over(canvas, P.shade_gouache_layer(np.asarray(amask, dtype=np.uint8), spec["accent"], material="hide", seed=seed + 5, outline_px=2))
    elif kd == "stag_antlers":
        P.draw_tapered_limb(ad, _poly([(-20, 33), (-31, 39), (-35, 43.5)], ORC_OX, ORC_OY), [2.3 * SS, 1.7 * SS, 0.9 * SS])
        P.draw_tapered_limb(ad, _poly([(-28, 38), (-25, 43.5)], ORC_OX, ORC_OY), [1.4 * SS, 0.8 * SS])
        P.draw_tapered_limb(ad, _poly([(4, 34), (17, 40), (23, 43.5)], ORC_OX, ORC_OY), [2.4 * SS, 1.7 * SS, 0.9 * SS])
        P.draw_tapered_limb(ad, _poly([(13, 38), (10, 43.5)], ORC_OX, ORC_OY), [1.4 * SS, 0.8 * SS])
        canvas = P.alpha_over(canvas, P.shade_gouache_layer(np.asarray(amask, dtype=np.uint8), spec["accent"], material="bone", seed=seed + 7, outline_px=2))

    # Sculpt upper beast-skull dome from vanilla `bust_orc_02_helmet_01` (scaled 0.76x, perched on brow Y=+19..+45)
    skull_1x = _place_vanilla_on_orc_canvas("bust_orc_02_helmet_01", scale_xy=(0.76, 0.72), shift_xy=(2, 4))
    skull_graded = _regrade_rgb_preserving_shading(skull_1x, spec["bone"], sat_mix=0.78 if kd == "wyvern_skull" else 0.45)
    skull_hi = np.array(Image.fromarray(skull_graded, mode="RGBA").resize((W, H), Image.Resampling.BICUBIC), dtype=np.uint8, copy=True)

    # Trim lower saberteeth below Y=+19 so eyes & warpaint stay 100% open!
    keep_m = Image.new("L", (W, H), 0)
    ImageDraw.Draw(keep_m).rectangle([0, int((ORC_OY - 45) * SS), W, int((ORC_OY - 18) * SS)], fill=255)
    skull_hi[:, :, 3] = np.minimum(skull_hi[:, :, 3], np.asarray(keep_m, dtype=np.uint8))
    canvas = P.alpha_over(canvas, skull_hi)

    # Forward tusks (v2 boar skull) or reptilian ridge horns (v3 young wyvern skull)
    if kd in ("boar_tusks", "wyvern_skull"):
        fmask = Image.new("L", (W, H), 0)
        fd = ImageDraw.Draw(fmask)
        if kd == "boar_tusks":
            P.draw_tapered_limb(fd, _poly([(-25, 24), (-36, 30), (-33, 39)], ORC_OX, ORC_OY), [2.5 * SS, 1.9 * SS, 0.9 * SS])
            P.draw_tapered_limb(fd, _poly([(-6, 23), (-15, 29), (-13, 37)], ORC_OX, ORC_OY), [2.4 * SS, 1.8 * SS, 0.9 * SS])
        else:
            fd.polygon(_poly([(-14, 38), (-4, 44), (2, 36)], ORC_OX, ORC_OY), fill=255)
            fd.polygon(_poly([(2, 36), (12, 42), (14, 33)], ORC_OX, ORC_OY), fill=255)
        canvas = P.alpha_over(canvas, P.shade_gouache_layer(np.asarray(fmask, dtype=np.uint8), spec["accent"], material="bone", seed=seed + 19, outline_px=2))

    alive_1x = P.downsample_clean_1x(canvas, (ORC_W, ORC_H))
    if damaged:
        alive_1x = P.carve_wing_injury_damage(alive_1x, undead=True, airborne=False, seed=seed + 41)

    ys, xs = np.where(alive_1x[:, :, 3] > 12)
    crop = alive_1x[int(ys.min()) : int(ys.max()) + 1, int(xs.min()) : int(xs.max()) + 1]
    rot = Image.fromarray(crop, mode="RGBA").rotate(-72, expand=True, resample=Image.Resampling.BICUBIC)
    dead_im = Image.new("RGBA", (DEAD_W, DEAD_H), (0, 0, 0, 0))
    dead_im.paste(rot, (DEAD_OX + 18, DEAD_OY - 20))
    dead_1x = P.downsample_clean_1x(np.array(dead_im, dtype=np.uint8, copy=True), (DEAD_W, DEAD_H))
    return alive_1x, dead_1x


# ---------------------------------------------------------------------------
# 4. Orc Shaman Totem Staff x 4 Variants & Rider Adornments
# ---------------------------------------------------------------------------

STAFF_SPECS = [
    {"idx": "01", "head": "skull_shards"},
    {"idx": "02", "head": "crossed_tusks"},
    {"idx": "03", "head": "three_skulls"},
    {"idx": "04", "head": "claw_obsidian"},
]


def _paint_shaman_staff(spec: dict, bloodied: bool, seed: int) -> np.ndarray:
    W, H = WEP_W * SS, WEP_H * SS
    canvas = np.zeros((H, W, 4), dtype=np.uint8)

    smask = Image.new("L", (W, H), 0)
    sd = ImageDraw.Draw(smask)
    shaft_pts = [(-12, -50), (-18, -24), (-22, 0), (-30, 22), (-33, 32)]
    P.draw_tapered_limb(sd, _poly(shaft_pts, WEP_OX, WEP_OY), [3.0 * SS, 3.2 * SS, 3.4 * SS, 3.8 * SS, 3.2 * SS])
    canvas = P.alpha_over(canvas, P.shade_gouache_layer(np.asarray(smask, dtype=np.uint8), (64, 48, 36), material="hide", seed=seed + 5, outline_px=2))

    gmask = Image.new("L", (W, H), 0)
    P.draw_tapered_limb(ImageDraw.Draw(gmask), _poly([(-18, -20), (-22, -2)], WEP_OX, WEP_OY), [3.9 * SS, 3.9 * SS])
    canvas = P.alpha_over(canvas, P.shade_gouache_layer(np.asarray(gmask, dtype=np.uint8), (114, 86, 58), material="hide", seed=seed + 9, outline_px=1))

    hmask = Image.new("L", (W, H), 0)
    hd = ImageDraw.Draw(hmask)
    hk = spec["head"]
    if hk == "skull_shards":
        hd.polygon(_poly([(-45, 32), (-38, 44), (-24, 43), (-22, 30), (-34, 24)], WEP_OX, WEP_OY), fill=255)
        for bx, by in [(-43, 21), (-38, 17), (-23, 20)]:
            hd.polygon(_poly([(bx - 1.8, by + 5), (bx + 1.8, by + 5), (bx, by - 4)], WEP_OX, WEP_OY), fill=255)
        sx, sy = _w2p(-36, 35, WEP_OX, WEP_OY)
        hd.ellipse([sx - 2.4 * SS, sy - 2.0 * SS, sx + 2.4 * SS, sy + 2.0 * SS], fill=0)
        canvas = P.alpha_over(canvas, P.shade_gouache_layer(np.asarray(hmask, dtype=np.uint8), (200, 188, 156), material="bone", seed=seed + 15, outline_px=2))
    elif hk == "crossed_tusks":
        P.draw_tapered_limb(hd, _poly([(-47, 24), (-32, 34), (-18, 45)], WEP_OX, WEP_OY), [1.4 * SS, 3.2 * SS, 1.1 * SS])
        P.draw_tapered_limb(hd, _poly([(-19, 23), (-33, 34), (-46, 46)], WEP_OX, WEP_OY), [1.4 * SS, 3.2 * SS, 1.1 * SS])
        canvas = P.alpha_over(canvas, P.shade_gouache_layer(np.asarray(hmask, dtype=np.uint8), (214, 202, 168), material="bone", seed=seed + 17, outline_px=2))
    elif hk == "three_skulls":
        for cy_s, r_s in [(22, 5.2), (33, 5.6), (43, 4.8)]:
            cx_p, cy_p = _w2p(-32, cy_s, WEP_OX, WEP_OY)
            hd.ellipse([cx_p - r_s * SS, cy_p - r_s * 0.85 * SS, cx_p + r_s * SS, cy_p + r_s * 0.85 * SS], fill=255)
            hd.ellipse([cx_p - 1.8 * SS, cy_p - 1.2 * SS, cx_p - 0.3 * SS, cy_p + 1.0 * SS], fill=0)
        canvas = P.alpha_over(canvas, P.shade_gouache_layer(np.asarray(hmask, dtype=np.uint8), (192, 180, 148), material="bone", seed=seed + 19, outline_px=2))
    else:
        omask = Image.new("L", (W, H), 0)
        ox_p, oy_p = _w2p(-33, 36, WEP_OX, WEP_OY)
        ImageDraw.Draw(omask).ellipse([ox_p - 6.5 * SS, oy_p - 7.5 * SS, ox_p + 6.5 * SS, oy_p + 7.5 * SS], fill=255)
        canvas = P.alpha_over(canvas, P.shade_gouache_layer(np.asarray(omask, dtype=np.uint8), (38, 56, 44), material="iron", seed=seed + 21, outline_px=2))
        for tx0, tx1 in [(-41, -37), (-33, -33), (-25, -29)]:
            P.draw_tapered_limb(hd, _poly([(-33, 27), (tx0, 36), (tx1, 45)], WEP_OX, WEP_OY), [2.2 * SS, 1.8 * SS, 0.9 * SS])
        canvas = P.alpha_over(canvas, P.shade_gouache_layer(np.asarray(hmask, dtype=np.uint8), (74, 98, 62), material="scales", seed=seed + 23, outline_px=2))

    out_1x = P.downsample_clean_1x(canvas, (WEP_W, WEP_H))
    if bloodied:
        h, w, _ = out_1x.shape
        ys, _ = np.where(out_1x[:, :, 3] >= 180)
        if len(ys) > 0:
            ov = np.zeros_like(out_1x)
            sel = (out_1x[:, :, 3] >= 180) & (np.arange(h)[:, None] < int(ys.min()) + 26) & (P.smooth_noise(h, w, 4, 808) > -0.15)
            ov[sel] = np.array([116, 20, 16, 210], dtype=np.uint8)
            out_1x = P.alpha_over(out_1x, ov)
    return out_1x


def _paint_rider_adornment(unit_kind: str, vi: int, seed: int) -> np.ndarray:
    W, H = ORC_W * SS, ORC_H * SS
    canvas = np.zeros((H, W, 4), dtype=np.uint8)
    mask = Image.new("L", (W, H), 0)
    d = ImageDraw.Draw(mask)

    if unit_kind == "sky_raider":
        P.draw_tapered_limb(d, _poly([(-29, 28), (-8, 30), (16, 27)], ORC_OX, ORC_OY), [1.8 * SS, 1.9 * SS, 1.8 * SS])
        P.draw_tapered_limb(d, _poly([(24, 8), (34, 38)], ORC_OX, ORC_OY), [1.5 * SS, 1.4 * SS])
        P.draw_tapered_limb(d, _poly([(29, 6), (40, 35)], ORC_OX, ORC_OY), [1.5 * SS, 1.4 * SS])
        canvas = P.alpha_over(canvas, P.shade_gouache_layer(np.asarray(mask, dtype=np.uint8), (98, 68, 44), material="hide", seed=seed + 3, outline_px=2))

        vmask = Image.new("L", (W, H), 0)
        vd = ImageDraw.Draw(vmask)
        if vi == 0:
            vd.polygon(_poly([(10, 14), (36, 16), (42, -4), (16, -6)], ORC_OX, ORC_OY), fill=255)
            v_rgb, v_mat = (66, 98, 56), "scales"
        elif vi == 1:
            for fx, fy in [(-22, 0), (-12, -5), (-2, -8), (8, -6), (18, 0)]:
                vd.polygon(_poly([(fx - 2, fy + 2), (fx, fy - 7.5), (fx + 2, fy + 2)], ORC_OX, ORC_OY), fill=255)
            v_rgb, v_mat = (212, 200, 168), "bone"
        elif vi == 2:
            vd.polygon(_poly([(4, 15), (38, 18), (44, -6), (12, -8)], ORC_OX, ORC_OY), fill=255)
            v_rgb, v_mat = (106, 108, 106), "fur"
        else:
            P.draw_tapered_limb(vd, _poly([(-30, 8), (-16, -2), (-2, -12)], ORC_OX, ORC_OY), [3.0 * SS, 2.8 * SS, 2.2 * SS])
            P.draw_tapered_limb(vd, _poly([(-26, 14), (-10, 4)], ORC_OX, ORC_OY), [2.4 * SS, 2.2 * SS])
            v_rgb, v_mat = (162, 54, 36), "hide"
        canvas = P.alpha_over(canvas, P.shade_gouache_layer(np.asarray(vmask, dtype=np.uint8), v_rgb, material=v_mat, seed=seed + 11, outline_px=2 if vi != 3 else 0))
    else:
        vmask = Image.new("L", (W, H), 0)
        vd = ImageDraw.Draw(vmask)
        if vi == 0:
            vd.polygon(_poly([(8, 18), (40, 20), (48, -6), (16, -8)], ORC_OX, ORC_OY), fill=255)
            vd.polygon(_poly([(-36, 14), (-18, 12), (-22, -6), (-40, -4)], ORC_OX, ORC_OY), fill=255)
            canvas = P.alpha_over(canvas, P.shade_gouache_layer(np.asarray(vmask, dtype=np.uint8), (48, 80, 52), material="scales", seed=seed + 21, outline_px=2))
        elif vi == 1:
            vd.polygon(_poly([(-28, -8), (28, -8), (34, -26), (-32, -26)], ORC_OX, ORC_OY), fill=255)
            canvas = P.alpha_over(canvas, P.shade_gouache_layer(np.asarray(vmask, dtype=np.uint8), (66, 82, 92), material="scales", seed=seed + 23, outline_px=2))
        elif vi == 2:
            vd.polygon(_poly([(-34, 14), (-8, 6), (22, 18), (42, 10), (34, -6), (-30, -4)], ORC_OX, ORC_OY), fill=255)
            canvas = P.alpha_over(canvas, P.shade_gouache_layer(np.asarray(vmask, dtype=np.uint8), (42, 40, 42), material="fur", seed=seed + 25, outline_px=2))
        else:
            vd.polygon(_poly([(6, 18), (40, 19), (46, -6), (12, -8)], ORC_OX, ORC_OY), fill=255)
            canvas = P.alpha_over(canvas, P.shade_gouache_layer(np.asarray(vmask, dtype=np.uint8), (112, 62, 46), material="scales", seed=seed + 27, outline_px=2))
            kmask = Image.new("L", (W, H), 0)
            kx, ky = _w2p(8, 6, ORC_OX, ORC_OY)
            ImageDraw.Draw(kmask).ellipse([kx - 5.2 * SS, ky - 4.6 * SS, kx + 5.2 * SS, ky + 4.6 * SS], fill=255)
            canvas = P.alpha_over(canvas, P.shade_gouache_layer(np.asarray(kmask, dtype=np.uint8), (200, 188, 156), material="bone", seed=seed + 29, outline_px=2))

    return P.downsample_clean_1x(canvas, (ORC_W, ORC_H))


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


def build_orcs_and_gear(staged_dir: Path) -> dict:
    """Build pale_orc_flight.brush (48 brushes), pale_orc_flight_corpse_marks.brush (8 brushes), and 32 gear icons."""
    entries: List[dict] = []
    corpse_mark_entries: List[dict] = []
    samples: Dict[str, np.ndarray] = {}

    orc_arr_im, orc_arr_meta = P.load_vanilla_sprite("bust_orc_01_armor_01_dead_arrows")
    orc_jav_im, orc_jav_meta = P.load_vanilla_sprite("bust_orc_01_armor_01_dead_javelin")

    for vi, hspec in enumerate(SHAMAN_HEAD_SPECS):
        idx = hspec["idx"]
        alive_h, dead_h = _paint_shaman_head(hspec, seed=4100 + vi * 20)
        entries.append(P.trim_sprite_to_entry(alive_h, (ORC_OX, ORC_OY), f"bust_orc_shaman_head_{idx}"))
        entries.append(P.trim_sprite_to_entry(dead_h, (DEAD_OX, DEAD_OY), f"bust_orc_shaman_head_{idx}_dead"))
        samples[f"head_{idx}"] = alive_h

    armor_dir = staged_dir / "gfx/ui/items/armor"
    armor_dir.mkdir(parents=True, exist_ok=True)
    for vi, rspec in enumerate(ROBE_SPECS):
        idx = rspec["idx"]
        robe_ok = _paint_shaman_robe(rspec, damaged=False, seed=4200 + vi * 10)
        robe_dmg = _paint_shaman_robe(rspec, damaged=True, seed=4200 + vi * 10)
        robe_dead = _make_dead_from_torso(robe_ok)

        entries.extend([
            P.trim_sprite_to_entry(robe_ok, (ORC_OX, ORC_OY), f"bust_orc_shaman_robe_{idx}"),
            P.trim_sprite_to_entry(robe_dmg, (ORC_OX, ORC_OY), f"bust_orc_shaman_robe_{idx}_damaged"),
            P.trim_sprite_to_entry(robe_dead, (DEAD_OX, DEAD_OY), f"bust_orc_shaman_robe_{idx}_dead"),
        ])

        arr_cp = np.array(orc_arr_im, dtype=np.uint8, copy=True)
        jav_cp = np.array(orc_jav_im, dtype=np.uint8, copy=True)
        corpse_mark_entries.extend([
            {
                "name": f"bust_orc_shaman_robe_{idx}_dead_arrows",
                "img": Image.fromarray(arr_cp, mode="RGBA"),
                "rgba": arr_cp,
                "canvas": tuple(orc_arr_meta["canvas"]),
                "xy": tuple(orc_arr_meta["xy"]),
            },
            {
                "name": f"bust_orc_shaman_robe_{idx}_dead_javelin",
                "img": Image.fromarray(jav_cp, mode="RGBA"),
                "rgba": jav_cp,
                "canvas": tuple(orc_jav_meta["canvas"]),
                "xy": tuple(orc_jav_meta["xy"]),
            },
        ])

        _fit_inventory_icon(robe_ok, (70, 140), pad=4).save(armor_dir / f"inventory_orc_shaman_robe_{idx}.png", optimize=True)
        _fit_inventory_icon(robe_ok, (70, 70), pad=4).save(armor_dir / f"icon_orc_shaman_robe_{idx}.png", optimize=True)
        samples[f"robe_{idx}"] = robe_ok
        samples[f"robe_dead_{idx}"] = robe_dead

    helm_dir = staged_dir / "gfx/ui/items/helmets"
    helm_dir.mkdir(parents=True, exist_ok=True)
    for vi, cspec in enumerate(CROWN_SPECS):
        idx = cspec["idx"]
        cr_ok, cr_dead = _paint_shaman_crown(cspec, damaged=False, seed=4300 + vi * 10)
        cr_dmg, _ = _paint_shaman_crown(cspec, damaged=True, seed=4300 + vi * 10)
        e_cr = P.trim_sprite_to_entry(cr_ok, (ORC_OX, ORC_OY), f"bust_orc_shaman_crown_{idx}")
        assert e_cr["xy"][3] <= 49.0, f"Crown {idx} exceeds vanilla orc helm height: {e_cr['xy'][3]}"
        entries.extend([
            e_cr,
            P.trim_sprite_to_entry(cr_dmg, (ORC_OX, ORC_OY), f"bust_orc_shaman_crown_{idx}_damaged"),
            P.trim_sprite_to_entry(cr_dead, (DEAD_OX, DEAD_OY), f"bust_orc_shaman_crown_{idx}_dead"),
        ])
        _fit_inventory_icon(cr_ok, (70, 70), pad=5).save(helm_dir / f"inventory_orc_shaman_crown_{idx}.png", optimize=True)
        _fit_inventory_icon(cr_ok, (70, 70), pad=5).save(helm_dir / f"icon_orc_shaman_crown_{idx}.png", optimize=True)
        samples[f"crown_{idx}"] = cr_ok

    wep_dir = staged_dir / "gfx/ui/items/weapons"
    wep_dir.mkdir(parents=True, exist_ok=True)
    for vi, sspec in enumerate(STAFF_SPECS):
        idx = sspec["idx"]
        st_ok = _paint_shaman_staff(sspec, bloodied=False, seed=4400 + vi * 10)
        st_bl = _paint_shaman_staff(sspec, bloodied=True, seed=4400 + vi * 10)
        entries.extend([
            P.trim_sprite_to_entry(st_ok, (WEP_OX, WEP_OY), f"icon_orc_shaman_staff_{idx}"),
            P.trim_sprite_to_entry(st_bl, (WEP_OX, WEP_OY), f"icon_orc_shaman_staff_{idx}_bloodied"),
        ])
        _fit_inventory_icon(st_ok, (70, 140), pad=5).save(wep_dir / f"orc_shaman_staff_{idx}.png", optimize=True)
        _fit_inventory_icon(st_ok, (70, 70), pad=4).save(wep_dir / f"orc_shaman_staff_{idx}_70x70.png", optimize=True)
        samples[f"staff_{idx}"] = st_ok

    for vi in range(4):
        idx = f"0{vi + 1}"
        sr_trim = _paint_rider_adornment("sky_raider", vi, seed=4500 + vi * 15)
        wr_trim = _paint_rider_adornment("wyvern_rider", vi, seed=4600 + vi * 15)
        entries.extend([
            P.trim_sprite_to_entry(sr_trim, (ORC_OX, ORC_OY), f"bust_orc_sky_raider_trim_{idx}"),
            P.trim_sprite_to_entry(wr_trim, (ORC_OX, ORC_OY), f"bust_orc_wyvern_rider_trim_{idx}"),
        ])
        samples[f"sky_raider_trim_{idx}"] = sr_trim
        samples[f"wyvern_rider_trim_{idx}"] = wr_trim

    pack_main = P.pack_brush_v17(
        entries,
        staged_dir / "brushes/pale_orc_flight.brush",
        staged_dir / "gfx/pale_orc_flight.png",
        "gfx/pale_orc_flight.png",
        category_byte=1,
    )
    pack_marks = P.pack_brush_v17(
        corpse_mark_entries,
        staged_dir / "brushes/pale_orc_flight_corpse_marks.brush",
        staged_dir / "gfx/pale_orc_flight_corpse_marks.png",
        "gfx/pale_orc_flight_corpse_marks.png",
        category_byte=1,
    )
    return {
        "orc_brush": pack_main,
        "corpse_marks_brush": pack_marks,
        "samples": samples,
    }
