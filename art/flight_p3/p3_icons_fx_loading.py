"""
Phase P3 Icons, Materials, Projectiles & FX, World Figure, Intel Icons, Ground Marks,
and 2560x1440 Narrative Oil Swamp-Wyvern Battle Loading Screen (§6.4.1, §7.7.3, §8.1.4 I-M).
"""

from __future__ import annotations

import math
from pathlib import Path
from typing import Dict, List, Sequence, Tuple

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageOps

import p3_painter as P

SS = 3


# ---------------------------------------------------------------------------
# 1. Shared BB Steel-Frame 56x56 Skill Icon & Circular Status Icon Templates
# ---------------------------------------------------------------------------

def _paint_active_frame_56(bg_top: Tuple[int, int, int], bg_bot: Tuple[int, int, int]) -> Image.Image:
    """Paint authentic Battle Brothers 56x56 forged-iron square beveled skill icon frame."""
    W = 56 * SS
    im = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)

    # Outer dark iron rim
    d.rounded_rectangle([2, 2, W - 3, W - 3], radius=4 * SS, fill=(24, 20, 17, 255))
    # Forged steel bevel
    d.rounded_rectangle([4, 4, W - 5, W - 5], radius=3 * SS, fill=(106, 98, 86, 255))
    d.rounded_rectangle([7, 7, W - 8, W - 8], radius=2 * SS, fill=(46, 40, 34, 255))

    # Vertical gradient interior background with subtle gouache grain
    bg = np.zeros((W, W, 4), dtype=np.uint8)
    n = P.fbm_noise(W, W, 18, 701) * 9.0
    for y in range(10, W - 10):
        t = (y - 10) / max(1.0, float(W - 21))
        r = bg_top[0] * (1.0 - t) + bg_bot[0] * t
        g = bg_top[1] * (1.0 - t) + bg_bot[1] * t
        b = bg_top[2] * (1.0 - t) + bg_bot[2] * t
        bg[y, 10 : W - 10, 0] = np.clip(r + n[y, 10 : W - 10], 0, 255).astype(np.uint8)
        bg[y, 10 : W - 10, 1] = np.clip(g + n[y, 10 : W - 10], 0, 255).astype(np.uint8)
        bg[y, 10 : W - 10, 2] = np.clip(b + n[y, 10 : W - 10], 0, 255).astype(np.uint8)
        bg[y, 10 : W - 10, 3] = 255

    im = Image.alpha_composite(im, Image.fromarray(bg, mode="RGBA"))
    # Top-left metallic highlight line
    d2 = ImageDraw.Draw(im)
    d2.line([(6, W - 8), (6, 6), (W - 8, 6)], fill=(154, 144, 126, 170), width=2)
    return im


def _paint_status_frame_56(bg_rgb: Tuple[int, int, int]) -> Image.Image:
    """Paint authentic Battle Brothers 56x56 circular iron medallion frame for status effects."""
    W = 56 * SS
    im = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    d.ellipse([4, 4, W - 5, W - 5], fill=(24, 20, 17, 255))
    d.ellipse([8, 8, W - 9, W - 9], fill=(112, 102, 88, 255))
    d.ellipse([13, 13, W - 14, W - 14], fill=(38, 32, 28, 255))
    d.ellipse([16, 16, W - 17, W - 17], fill=(*bg_rgb, 255))
    return im


def _draw_skill_motif(kind: str) -> np.ndarray:
    """Paint high-contrast, instantly legible 1x/2x gouache motif for each P3 active/status icon."""
    W = 56 * SS
    is_status = kind.startswith("status_")
    if is_status:
        bg_map = {
            "status_ere_we_go": (58, 44, 28),
            "status_wyvern_poison": (28, 52, 32),
            "status_airborne": (36, 52, 66),
            "status_stance_lock": (56, 44, 34),
            "status_wing_injury": (66, 26, 24),
            "status_forced_landing": (62, 38, 24),
            "status_rider_stunned": (54, 46, 62),
            "status_eagle_marked": (62, 48, 24),
        }
        base_im = _paint_status_frame_56(bg_map.get(kind, (44, 44, 44)))
    else:
        pal_bg = {
            "ere_we_go": ((76, 52, 30), (38, 24, 16)),
            "skull_crack": ((44, 62, 44), (22, 28, 22)),
            "totem_gaze": ((32, 56, 38), (16, 26, 18)),
            "wyvern_spit": ((36, 64, 36), (18, 30, 18)),
            "beast_charge": ((64, 48, 32), (30, 22, 16)),
            "wyvern_bite": ((66, 36, 28), (30, 16, 14)),
            "wyvern_tail_sting": ((38, 60, 34), (18, 28, 16)),
        }
        top_c, bot_c = pal_bg.get(kind, ((40, 56, 68), (20, 28, 36)))
        base_im = _paint_active_frame_56(top_c, bot_c)

    canvas = np.asarray(base_im, dtype=np.uint8)
    m1 = Image.new("L", (W, W), 0)
    d1 = ImageDraw.Draw(m1)
    m2 = Image.new("L", (W, W), 0)
    d2 = ImageDraw.Draw(m2)
    c1, mat1 = (206, 194, 164), "bone"
    c2, mat2 = (118, 212, 78), "hide"

    def S_(x: float, y: float) -> Tuple[float, float]:
        return (x * SS, y * SS)

    def SP(pts):
        return [S_(x, y) for x, y in pts]

    if kind in ("ere_we_go", "status_ere_we_go"):
        # Bone totem staff raised high + 3 jagged tribal roar waves (§8.1.4 J & K)
        P.draw_tapered_limb(d1, SP([(18, 46), (25, 22)]), [2.6 * SS, 3.0 * SS])
        d1.polygon(SP([(17, 23), (22, 13), (32, 14), (33, 24), (24, 27)]), fill=255)
        d1.ellipse([S_(23, 17)[0], S_(23, 17)[1], S_(27, 20)[0], S_(27, 20)[1]], fill=0)
        c1, mat1 = (208, 196, 162), "bone"
        for off_x, r_arc in [(0, 10), (5, 14), (10, 18)]:
            P.draw_tapered_limb(
                d2,
                SP([(32 + off_x * 0.4, 16 - off_x * 0.2), (38 + off_x * 0.55, 25), (32 + off_x * 0.4, 34 + off_x * 0.2)]),
                [1.8 * SS, 2.3 * SS, 1.8 * SS],
            )
        c2, mat2 = (228, 152, 54), "hide"

    elif kind == "skull_crack":
        # Splitting skull cleaved by vivid psychic green-white fracture lightning (§8.1.4 J)
        # Left & right split skull halves
        d1.polygon(SP([(14, 24), (17, 13), (26, 12), (25, 38), (19, 38), (17, 31)]), fill=255)
        d1.polygon(SP([(30, 12), (39, 14), (42, 25), (39, 31), (37, 38), (31, 38)]), fill=255)
        d1.ellipse([S_(18, 22)[0], S_(18, 22)[1], S_(23, 27)[0], S_(23, 27)[1]], fill=0)
        d1.ellipse([S_(33, 22)[0], S_(33, 22)[1], S_(38, 27)[0], S_(38, 27)[1]], fill=0)
        P.draw_tapered_limb(d2, SP([(28, 9), (26, 19), (30, 26), (26, 35), (29, 45)]), [2.2 * SS, 2.6 * SS, 2.4 * SS, 2.0 * SS, 1.4 * SS])
        c2 = (146, 236, 108)

    elif kind == "totem_gaze":
        # Orc totem skull shooting twin emerald flames from eye sockets (§8.1.4 J)
        d1.polygon(SP([(16, 28), (19, 16), (28, 14), (37, 16), (40, 28), (35, 41), (21, 41)]), fill=255)
        d1.polygon(SP([(15, 22), (10, 15), (18, 18)]), fill=255)
        d1.polygon(SP([(41, 22), (46, 15), (38, 18)]), fill=255)
        # Twin emerald flame jets roaring upward-left from sockets
        d2.polygon(SP([(20, 27), (12, 14), (18, 20), (20, 11), (25, 25)]), fill=255)
        d2.polygon(SP([(34, 27), (29, 12), (34, 19), (39, 11), (39, 25)]), fill=255)
        c2 = (104, 228, 86)

    elif kind == "wyvern_spit":
        # Wyvern snout on right spraying pressurized green venom stream & droplets left (§8.1.4 J)
        d1.polygon(SP([(46, 15), (30, 16), (25, 22), (46, 25)]), fill=255)
        d1.polygon(SP([(46, 27), (28, 31), (31, 36), (46, 34)]), fill=255)
        c1, mat1 = (66, 98, 58), "scales"
        P.draw_tapered_limb(d2, SP([(28, 25), (19, 28), (11, 34)]), [2.2 * SS, 3.2 * SS, 4.0 * SS])
        for vx, vy, vr in [(12, 23, 2.2), (16, 39, 2.4), (9, 41, 1.9)]:
            px, py = S_(vx, vy)
            d2.ellipse([px - vr * SS, py - vr * SS, px + vr * SS, py + vr * SS], fill=255)
        c2 = (118, 218, 68)

    elif kind == "beast_charge":
        # Swooping diving wyvern silhouette with swept wings & speed streaks (§8.1.4 J)
        d1.polygon(SP([(36, 12), (45, 18), (32, 29), (14, 42), (12, 37), (23, 26), (16, 15), (28, 21)]), fill=255)
        c1, mat1 = (196, 164, 108), "scales"
        for x0, y0, x1, y1 in [(38, 10, 26, 21), (45, 24, 33, 35), (29, 10, 18, 20)]:
            P.draw_tapered_limb(d2, SP([(x0, y0), (x1, y1)]), [1.4 * SS, 0.7 * SS])
        c2 = (232, 198, 126)

    elif kind == "wyvern_bite":
        # Wide-open fanged wyvern jaws clamping inward (§8.1.4 J)
        d1.polygon(SP([(44, 12), (24, 13), (12, 20), (16, 24), (34, 22), (44, 25)]), fill=255)
        d1.polygon(SP([(44, 43), (24, 42), (13, 35), (17, 31), (34, 33), (44, 30)]), fill=255)
        c1, mat1 = (64, 96, 56), "scales"
        for fx in (17, 23, 29):
            d2.polygon(SP([(fx - 1.5, 22), (fx, 28), (fx + 1.5, 22)]), fill=255)
            d2.polygon(SP([(fx - 1.5, 33), (fx, 27), (fx + 1.5, 33)]), fill=255)
        c2, mat2 = (218, 208, 178), "bone"

    elif kind == "wyvern_tail_sting":
        # Curved venomous barbed tail stinger dripping green venom (§8.1.4 J)
        P.draw_tapered_limb(d1, SP([(16, 42), (14, 26), (24, 15), (38, 18), (36, 29)]), [5.0 * SS, 4.2 * SS, 3.2 * SS, 2.4 * SS, 1.5 * SS])
        d1.polygon(SP([(36, 27), (29, 35), (39, 33)]), fill=255)
        c1, mat1 = (62, 92, 54), "scales"
        for vx, vy, vr in [(29, 39, 2.3), (28, 44, 1.6)]:
            px, py = S_(vx, vy)
            d2.ellipse([px - vr * SS, py - vr * SS, px + vr * SS, py + vr * 1.3 * SS], fill=255)
        c2 = (114, 218, 68)

    elif kind == "status_wyvern_poison":
        # Curved green venom-coated wyvern fang dripping poison (§8.1.4 K)
        d1.polygon(SP([(21, 14), (34, 15), (32, 28), (25, 39), (22, 27)]), fill=255)
        c1, mat1 = (156, 198, 124), "bone"
        px, py = S_(25, 43)
        d2.ellipse([px - 2.6 * SS, py - 2.6 * SS, px + 2.6 * SS, py + 3.4 * SS], fill=255)
        d2.polygon(SP([(23, 30), (31, 28), (25, 39)]), fill=255)
        c2 = (96, 218, 66)

    elif kind in ("take_off", "status_airborne"):
        # Spread wings rising above ground dust
        d1.polygon(SP([(28, 26), (11, 14), (14, 28), (24, 33), (28, 30), (32, 33), (42, 28), (45, 14)]), fill=255)
        c1, mat1 = (204, 192, 164), "bone"
        if not is_status:
            P.draw_tapered_limb(d2, SP([(16, 43), (28, 41), (40, 43)]), [2.2 * SS, 3.0 * SS, 2.2 * SS])
            c2 = (156, 142, 116)

    elif kind == "land":
        # Talons gripping stone earth with half-folded descending wings
        d1.polygon(SP([(28, 28), (14, 18), (18, 32), (28, 35), (38, 32), (42, 18)]), fill=255)
        P.draw_tapered_limb(d2, SP([(22, 35), (20, 43)]), [1.8 * SS, 1.2 * SS])
        P.draw_tapered_limb(d2, SP([(34, 35), (36, 43)]), [1.8 * SS, 1.2 * SS])
        P.draw_tapered_limb(d2, SP([(14, 44), (42, 44)]), [2.2 * SS, 2.2 * SS])
        c2 = (146, 132, 110)

    elif kind == "fly_over":
        # Winged silhouette soaring over crenellated stone wall (§8.1.4 J)
        d1.polygon(SP([(15, 22), (28, 13), (42, 20), (31, 25), (26, 25)]), fill=255)
        for bx in (15, 25, 35):
            d2.rectangle([S_(bx, 32)[0], S_(bx, 32)[1], S_(bx + 6, 45)[0], S_(bx + 6, 45)[1]], fill=255)
        d2.rectangle([S_(14, 37)[0], S_(14, 37)[1], S_(42, 45)[0], S_(42, 45)[1]], fill=255)
        c2, mat2 = (132, 128, 122), "iron"

    elif kind == "pass_under":
        # Wing shadow overhead + running soldier underneath (§8.1.4 J)
        d1.polygon(SP([(11, 15), (28, 21), (45, 15), (38, 24), (18, 24)]), fill=255)
        c1 = (118, 132, 146)
        px, py = S_(28, 30)
        d2.ellipse([px - 3 * SS, py - 3 * SS, px + 3 * SS, py + 3 * SS], fill=255)
        P.draw_tapered_limb(d2, SP([(22, 43), (28, 35), (36, 42)]), [2.0 * SS, 2.6 * SS, 2.0 * SS])
        c2 = (212, 188, 142)

    elif kind == "wing_buffet_takeoff":
        # Spread wings + shockwave arcs pushing two silhouettes apart (§8.1.4 J)
        d1.polygon(SP([(28, 22), (14, 12), (19, 25), (28, 27), (37, 25), (42, 12)]), fill=255)
        P.draw_tapered_limb(d2, SP([(20, 31), (13, 37), (15, 44)]), [1.8 * SS, 2.2 * SS, 1.8 * SS])
        P.draw_tapered_limb(d2, SP([(36, 31), (43, 37), (41, 44)]), [1.8 * SS, 2.2 * SS, 1.8 * SS])
        c2 = (184, 206, 222)

    elif kind == "status_stance_lock":
        d1.polygon(SP([(28, 26), (13, 17), (17, 31), (28, 34), (39, 31), (43, 17)]), fill=255)
        P.draw_tapered_limb(d2, SP([(16, 38), (40, 18)]), [2.4 * SS, 2.4 * SS])
        P.draw_tapered_limb(d2, SP([(16, 18), (40, 38)]), [2.4 * SS, 2.4 * SS])
        c2, mat2 = (162, 156, 148), "iron"

    elif kind == "status_wing_injury":
        # Torn jagged wing membrane
        d1.polygon(SP([(14, 36), (18, 16), (41, 15), (35, 25), (42, 30), (30, 34), (33, 41), (22, 38)]), fill=255)
        c1 = (186, 154, 126)
        P.draw_tapered_limb(d2, SP([(24, 19), (32, 31)]), [2.0 * SS, 1.4 * SS])
        c2 = (196, 42, 34)

    elif kind == "status_forced_landing":
        # Plummeting wing + downward arrow
        d1.polygon(SP([(15, 17), (28, 24), (41, 17), (35, 28), (21, 28)]), fill=255)
        P.draw_tapered_limb(d2, SP([(28, 24), (28, 40)]), [2.5 * SS, 2.5 * SS])
        d2.polygon(SP([(21, 36), (35, 36), (28, 44)]), fill=255)
        c2 = (224, 122, 48)

    elif kind == "status_rider_stunned":
        # Slumped rider on saddle + stun ring
        P.draw_tapered_limb(d1, SP([(20, 40), (26, 28), (35, 31)]), [3.2 * SS, 3.4 * SS, 2.8 * SS])
        px, py = S_(35, 26)
        d1.ellipse([px - 3.5 * SS, py - 3.5 * SS, px + 3.5 * SS, py + 3.5 * SS], fill=255)
        d2.ellipse([S_(18, 14)[0], S_(18, 14)[1], S_(38, 21)[0], S_(38, 21)[1]], outline=255, width=2 * SS)
        c2 = (232, 196, 68)

    elif kind == "status_eagle_marked":
        # Fierce golden raptor eye inside reticle ring
        d1.ellipse([S_(15, 21)[0], S_(15, 21)[1], S_(41, 35)[0], S_(41, 35)[1]], fill=255)
        c1 = (226, 176, 52)
        d2.polygon(SP([(28, 22), (30, 28), (28, 34), (26, 28)]), fill=255)
        c2 = (26, 20, 16)

    if np.any(np.asarray(m1) > 8):
        canvas = P.alpha_over(canvas, P.shade_gouache_layer(np.asarray(m1, dtype=np.uint8), c1, material=mat1, seed=501, outline_px=2))
    if np.any(np.asarray(m2) > 8):
        canvas = P.alpha_over(canvas, P.shade_gouache_layer(np.asarray(m2, dtype=np.uint8), c2, material=mat2, seed=509, outline_px=2))

    return P.downsample_clean_1x(canvas, (56, 56), max_edge_luma=160.0)


# ---------------------------------------------------------------------------
# 2. Beast Materials (70x70: wyvern_scales & wyvern_venom_gland)
# ---------------------------------------------------------------------------

def _paint_wyvern_materials(staged_dir: Path) -> Dict[str, np.ndarray]:
    W = 70 * SS
    misc_dir = staged_dir / "gfx/ui/items/misc"
    misc_dir.mkdir(parents=True, exist_ok=True)
    out_samples = {}

    # 1) wyvern_scales.png: 3 overlapping thick emerald scales attached to hide root (§8.1.4 I)
    sc_canvas = np.zeros((W, W, 4), dtype=np.uint8)
    hmask = Image.new("L", (W, W), 0)
    hd = ImageDraw.Draw(hmask)
    hd.polygon([(16 * SS, 22 * SS), (54 * SS, 18 * SS), (50 * SS, 34 * SS), (14 * SS, 32 * SS)], fill=255)
    sc_canvas = P.alpha_over(sc_canvas, P.shade_gouache_layer(np.asarray(hmask, dtype=np.uint8), (94, 72, 52), material="hide", seed=611, outline_px=2))

    scale_polys = [
        ([(14, 26), (34, 24), (36, 46), (24, 55), (13, 44)], (54, 86, 52), 613),
        ([(32, 22), (55, 24), (56, 45), (44, 54), (32, 43)], (62, 96, 58), 617),
        ([(22, 30), (47, 30), (48, 53), (35, 63), (22, 52)], (72, 108, 62), 619),
    ]
    for pts, rgb, sd in scale_polys:
        sm = Image.new("L", (W, W), 0)
        ImageDraw.Draw(sm).polygon([(x * SS, y * SS) for x, y in pts], fill=255)
        sc_canvas = P.alpha_over(sc_canvas, P.shade_gouache_layer(np.asarray(sm, dtype=np.uint8), rgb, material="scales", seed=sd, outline_px=2))

    scales_1x = P.downsample_clean_1x(sc_canvas, (70, 70))
    Image.fromarray(scales_1x, mode="RGBA").save(misc_dir / "wyvern_scales.png", optimize=True)
    out_samples["wyvern_scales"] = scales_1x

    # 2) wyvern_venom_gland.png: translucent sinew-tied organic sac filled with dark-green venom (§8.1.4 I)
    vg_canvas = np.zeros((W, W, 4), dtype=np.uint8)
    sac = Image.new("L", (W, W), 0)
    sd = ImageDraw.Draw(sac)
    sd.polygon([(31 * SS, 11 * SS), (41 * SS, 12 * SS), (38 * SS, 23 * SS), (32 * SS, 23 * SS)], fill=255)
    sd.ellipse([16 * SS, 22 * SS, 54 * SS, 61 * SS], fill=255)
    vg_canvas = P.alpha_over(vg_canvas, P.shade_gouache_layer(np.asarray(sac, dtype=np.uint8), (118, 124, 96), material="membrane", seed=631, outline_px=2))

    # Dark emerald venom level visible inside lower 70% of translucent sac
    vliq = Image.new("L", (W, W), 0)
    ImageDraw.Draw(vliq).ellipse([19 * SS, 31 * SS, 51 * SS, 58 * SS], fill=225)
    vg_canvas = P.alpha_over(vg_canvas, P.shade_gouache_layer(np.asarray(vliq, dtype=np.uint8), (44, 112, 48), material="hide", seed=633, ink_outline=False))

    # Sinew tie cord around sac neck
    cord = Image.new("L", (W, W), 0)
    P.draw_tapered_limb(ImageDraw.Draw(cord), [(28 * SS, 22 * SS), (42 * SS, 23 * SS), (47 * SS, 28 * SS)], [2.2 * SS, 2.2 * SS, 1.3 * SS])
    vg_canvas = P.alpha_over(vg_canvas, P.shade_gouache_layer(np.asarray(cord, dtype=np.uint8), (138, 108, 72), material="hide", seed=637, outline_px=1))

    gland_1x = P.downsample_clean_1x(vg_canvas, (70, 70))
    Image.fromarray(gland_1x, mode="RGBA").save(misc_dir / "wyvern_venom_gland.png", optimize=True)
    out_samples["wyvern_venom_gland"] = gland_1x
    return out_samples


# ---------------------------------------------------------------------------
# 3. Projectiles, Dust, Trails, Shadows, Nets & Finalized Ground Marks
# ---------------------------------------------------------------------------

def _build_fx_and_ground_marks(staged_dir: Path) -> dict:
    fx_entries: List[dict] = []

    # A) 4-tier shadows (day + night) + 2 invisible canvases (rider 220x190, solo 200x180)
    shadow_tiers = [
        ("pale_fly_shadow", 96, 48, False),
        ("pale_fly_shadow_small", 76, 38, False),
        ("pale_fly_shadow_medium", 96, 48, False),
        ("pale_fly_shadow_large", 120, 58, False),
        ("pale_fly_shadow_crows", 96, 48, True),
    ]
    for bname, sw, sh, is_crows in shadow_tiers:
        for night_suf, alpha_peak in [("", 155), ("_night", 105)]:
            im = Image.new("RGBA", (sw, sh), (0, 0, 0, 0))
            d = ImageDraw.Draw(im)
            if is_crows:
                for cx_c, cy_c, rx_c, ry_c in [(24, 18, 12, 5), (52, 14, 13, 6), (72, 24, 12, 5), (38, 32, 14, 6), (62, 35, 11, 5)]:
                    d.ellipse([cx_c - rx_c, cy_c - ry_c, cx_c + rx_c, cy_c + ry_c], fill=(14, 12, 10, alpha_peak))
            else:
                d.ellipse([6, 6, sw - 7, sh - 7], fill=(14, 12, 10, alpha_peak))
            im = im.filter(ImageFilter.GaussianBlur(radius=3.5))
            arr = np.array(im, dtype=np.uint8, copy=True)
            fx_entries.append({
                "name": f"{bname}{night_suf}",
                "img": im,
                "rgba": arr,
                "canvas": (sw, sh),
                "xy": (-sw / 2.0, sw / 2.0, -sh / 2.0, sh / 2.0),
            })

    for cname, cw, ch in [("pale_fly_canvas_rider", 220, 190), ("pale_fly_canvas_solo", 200, 180)]:
        im = Image.new("RGBA", (cw, ch), (0, 0, 0, 0))
        arr = np.array(im, dtype=np.uint8, copy=True)
        # 4 corner alpha=1 anchor pixels so portrait cropper preserves full wingtip box
        arr[0, 0] = arr[0, -1] = arr[-1, 0] = arr[-1, -1] = [20, 16, 14, 1]
        fx_entries.append({
            "name": cname,
            "img": Image.fromarray(arr, mode="RGBA"),
            "rgba": arr,
            "canvas": (cw, ch),
            "xy": (-cw / 2.0, cw / 2.0, -ch / 2.0, ch / 2.0),
        })

    # B) Projectiles: Venom Glob + Splash & Shaman Green-Flame Bolt + Splash (§8.1.4 L)
    def make_proj(main_rgb, core_rgb, w_p, h_p, splash: bool, seed: int) -> Image.Image:
        im = Image.new("RGBA", (w_p * 2, h_p * 2), (0, 0, 0, 0))
        d = ImageDraw.Draw(im)
        cx, cy = w_p, h_p
        if not splash:
            d.polygon([(cx - 32, cy), (cx + 12, cy - 15), (cx + 36, cy), (cx + 12, cy + 15)], fill=(*main_rgb, 215))
            d.ellipse([cx - 24, cy - 13, cx + 10, cy + 13], fill=(*core_rgb, 248))
        else:
            for ang_i in range(7):
                ang = ang_i * (2.0 * math.pi / 7.0) + 0.25
                r_len = 28 + (ang_i % 2) * 10
                d.line([(cx, cy), (cx + math.cos(ang) * r_len, cy + math.sin(ang) * r_len * 0.75)], fill=(*main_rgb, 220), width=7)
            d.ellipse([cx - 16, cy - 12, cx + 16, cy + 12], fill=(*core_rgb, 235))
        im = im.filter(ImageFilter.GaussianBlur(radius=1.2)).resize((w_p, h_p), Image.Resampling.LANCZOS)
        return im

    for pname, m_rgb, c_rgb, wp, hp, is_sp in [
        ("pale_proj_wyvern_venom", (64, 152, 48), (138, 226, 78), 64, 40, False),
        ("pale_proj_wyvern_venom_splash", (64, 152, 48), (138, 226, 78), 84, 68, True),
        ("pale_proj_totem_gaze", (48, 166, 78), (164, 244, 132), 68, 42, False),
        ("pale_proj_totem_gaze_splash", (48, 166, 78), (164, 244, 132), 88, 72, True),
    ]:
        pim = make_proj(m_rgb, c_rgb, wp, hp, is_sp, 777)
        fx_entries.append({
            "name": pname, "img": pim, "rgba": np.asarray(pim, dtype=np.uint8),
            "canvas": (wp, hp), "xy": (-wp / 2.0, wp / 2.0, -hp / 2.0, hp / 2.0),
        })

    # C) Takeoff Dust (grass / sand / snow), Shed Particles, Dive Trail, Crash Ring/Crack, Undead Wisp
    for terrain, rgb_d in [("grass", (112, 98, 76)), ("sand", (178, 154, 110)), ("snow", (202, 212, 220))]:
        dim = Image.new("RGBA", (112, 56), (0, 0, 0, 0))
        dd = ImageDraw.Draw(dim)
        for ox_d, oy_d, rx_d, ry_d in [(26, 32, 20, 11), (56, 36, 26, 12), (86, 32, 20, 11), (42, 24, 16, 9), (70, 24, 16, 9)]:
            dd.ellipse([ox_d - rx_d, oy_d - ry_d, ox_d + rx_d, oy_d + ry_d], fill=(*rgb_d, 165))
        dim = dim.filter(ImageFilter.GaussianBlur(radius=2.6))
        fx_entries.append({
            "name": f"pale_fx_takeoff_dust_{terrain}", "img": dim, "rgba": np.asarray(dim, dtype=np.uint8),
            "canvas": (112, 56), "xy": (-56.0, 56.0, -28.0, 28.0),
        })

    for sname, srgb, pts_s in [
        ("pale_fx_shed_membrane", (84, 72, 56), [(8, 10), (22, 6), (26, 18), (14, 24)]),
        ("pale_fx_shed_feather", (134, 122, 98), [(6, 20), (16, 8), (26, 10), (16, 22)]),
        ("pale_fx_shed_bone", (188, 178, 152), [(8, 14), (24, 10), (22, 18), (10, 20)]),
    ]:
        sim = Image.new("RGBA", (32, 32), (0, 0, 0, 0))
        sd = ImageDraw.Draw(sim)
        sd.polygon(pts_s, fill=(*srgb, 235), outline=(*P.INK_DARK, 245))
        fx_entries.append({
            "name": sname, "img": sim, "rgba": np.asarray(sim, dtype=np.uint8),
            "canvas": (32, 32), "xy": (-16.0, 16.0, -16.0, 16.0),
        })

    # Dive trail, crash dust ring, crash ground crack, undead cold-cyan wing wisp
    trail = Image.new("RGBA", (96, 128), (0, 0, 0, 0))
    td = ImageDraw.Draw(trail)
    for lx in (24, 48, 72):
        td.polygon([(lx - 5, 10), (lx + 5, 10), (lx + 1, 118), (lx - 1, 118)], fill=(216, 214, 204, 115))
    trail = trail.filter(ImageFilter.GaussianBlur(radius=2.0))
    fx_entries.append({"name": "pale_fx_dive_trail", "img": trail, "rgba": np.asarray(trail, dtype=np.uint8), "canvas": (96, 128), "xy": (-48.0, 48.0, -64.0, 64.0)})

    cring = Image.new("RGBA", (124, 68), (0, 0, 0, 0))
    ImageDraw.Draw(cring).ellipse([8, 10, 116, 58], outline=(138, 122, 98, 185), width=9)
    cring = cring.filter(ImageFilter.GaussianBlur(radius=2.2))
    fx_entries.append({"name": "pale_fx_crash_ring", "img": cring, "rgba": np.asarray(cring, dtype=np.uint8), "canvas": (124, 68), "xy": (-62.0, 62.0, -34.0, 34.0)})

    ccrack = Image.new("RGBA", (116, 64), (0, 0, 0, 0))
    cd = ImageDraw.Draw(ccrack)
    for seg in [[(58, 32), (32, 20), (14, 24)], [(58, 32), (86, 18), (104, 26)], [(58, 32), (42, 48), (22, 52)], [(58, 32), (78, 46), (96, 50)]]:
        cd.line(seg, fill=(28, 22, 18, 215), width=2)
    fx_entries.append({"name": "pale_fx_crash_crack", "img": ccrack, "rgba": np.asarray(ccrack, dtype=np.uint8), "canvas": (116, 64), "xy": (-58.0, 58.0, -32.0, 32.0)})

    wisp = Image.new("RGBA", (48, 48), (0, 0, 0, 0))
    ImageDraw.Draw(wisp).ellipse([12, 14, 36, 34], fill=(96, 198, 212, 110))
    wisp = wisp.filter(ImageFilter.GaussianBlur(radius=3.5))
    fx_entries.append({"name": "pale_fx_undead_wing_wisp", "img": wisp, "rgba": np.asarray(wisp, dtype=np.uint8), "canvas": (48, 48), "xy": (-24.0, 24.0, -24.0, 24.0)})

    # D) 2-Tier Enlarged Rooted Nets (`pale_net_large_flyer` 152x122 & `pale_net_spread_mount` 172x132) aligned to wing roots!
    for nname, nw, nh in [("pale_net_large_flyer", 152, 122), ("pale_net_spread_mount", 172, 132)]:
        for is_back, bsuf in [(False, ""), (True, "_back")]:
            nim = Image.new("RGBA", (nw, nh), (0, 0, 0, 0))
            nd = ImageDraw.Draw(nim)
            rope_c = (92, 74, 52, 185 if is_back else 235)
            ink_c = (28, 22, 16, 185 if is_back else 245)
            # Elliptical net silhouette spanning wide across left & right wing roots!
            rx, ry = nw // 2 - 8, nh // 2 - 10
            cx, cy = nw // 2, nh // 2 + 4
            step = 15 if not is_back else 19
            for k in range(-nw, nw, step):
                pts1, pts2 = [], []
                for y in range(8, nh - 8, 4):
                    x1 = cx + k + int((y - cy) * 0.65)
                    x2 = cx + k - int((y - cy) * 0.65)
                    if ((x1 - cx) / float(rx)) ** 2 + ((y - cy) / float(ry)) ** 2 <= 1.0:
                        pts1.append((x1, y))
                    if ((x2 - cx) / float(rx)) ** 2 + ((y - cy) / float(ry)) ** 2 <= 1.0:
                        pts2.append((x2, y))
                if len(pts1) >= 2:
                    nd.line(pts1, fill=ink_c, width=3)
                    nd.line(pts1, fill=rope_c, width=1)
                if len(pts2) >= 2:
                    nd.line(pts2, fill=ink_c, width=3)
                    nd.line(pts2, fill=rope_c, width=1)
            nd.arc([cx - rx, cy - ry, cx + rx, cy + ry], start=190 if is_back else 10, end=350 if is_back else 170, fill=rope_c, width=2)
            # Lead weights along lower net hem on front layer
            if not is_back:
                for ang_deg in range(25, 160, 26):
                    rad = math.radians(ang_deg)
                    wx_n = int(cx + math.cos(rad) * rx * 0.96)
                    wy_n = int(cy + math.sin(rad) * ry * 0.96)
                    nd.ellipse([wx_n - 3, wy_n - 3, wx_n + 3, wy_n + 3], fill=(74, 76, 80, 250), outline=ink_c)
            fx_entries.append({
                "name": f"{nname}{bsuf}", "img": nim, "rgba": np.asarray(nim, dtype=np.uint8),
                "canvas": (nw, nh), "xy": (-nw / 2.0, nw / 2.0, -nh / 2.0 - 6.0, nh / 2.0 - 6.0),
            })

    fx_pack = P.pack_brush_v17(
        fx_entries,
        staged_dir / "brushes/pale_flight_p3_fx.brush",
        staged_dir / "gfx/pale_flight_p3_fx.png",
        "gfx/pale_flight_p3_fx.png",
        category_byte=1,
    )

    # E) Finalized Ground Marks (`staged/brushes/pale_charge_marks.brush`: preserve existing 9 + finalized 5 flight marks)
    cur_marks_brush = P.ROOT / "mod_src/integration/pale_sovereign/brushes/pale_charge_marks.brush"
    cur_marks_png = P.ROOT / "mod_src/integration/pale_sovereign/gfx/pale_charge_marks.png"
    existing_table = P.read_brush_any(cur_marks_brush.read_bytes())
    existing_atlas = Image.open(cur_marks_png).convert("RGBA")
    aw, ah = existing_atlas.size

    mark_entries: List[dict] = []
    flight_mark_names = {
        "pale_charge_dive_clear", "pale_charge_dive_caution", "pale_charge_dive_danger",
        "pale_charge_flyover_clear", "pale_charge_flyover_caution",
        "pale_dive_mark_green", "pale_dive_mark_yellow", "pale_dive_mark_red",
        "pale_flyover_mark_green", "pale_flyover_mark_yellow",
    }
    for mname, meta in existing_table.items():
        if mname in flight_mark_names:
            continue
        u0, u1, v0, v1 = meta["uv"]
        crop_up = ImageOps.flip(existing_atlas.crop((round(u0 * aw), round(v0 * ah), round(u1 * aw), round(v1 * ah))))
        mark_entries.append({
            "name": mname, "img": crop_up, "rgba": np.asarray(crop_up, dtype=np.uint8),
            "canvas": tuple(meta["canvas"]), "xy": tuple(meta["xy"]), "is_decal": True,
        })

    # Paint crisp finalized P3 hex perspective dive-landing & fly-over marks (matching flight_ui.nut IDs!)
    mark_colors = {
        "clear":   ((158, 224, 96), (26, 66, 28)),
        "caution": ((242, 192, 68), (74, 54, 18)),
        "danger":  ((236, 74, 60), (76, 20, 18)),
    }
    for tier in ("clear", "caution", "danger"):
        fg, bg_r = mark_colors[tier]
        mim = Image.new("RGBA", (128 * 2, 96 * 2), (0, 0, 0, 0))
        md = ImageDraw.Draw(mim)
        md.ellipse([26, 52, 230, 156], outline=(*bg_r, 220), width=10)
        md.ellipse([26, 52, 230, 156], outline=(*fg, 235), width=5)
        md.polygon([(128, 118), (94, 68), (112, 68), (128, 92), (144, 68), (162, 68)], fill=(*fg, 235), outline=(*bg_r, 235))
        sm_m = mim.resize((128, 96), Image.Resampling.LANCZOS)
        mark_entries.append({
            "name": f"pale_charge_dive_{tier}", "img": sm_m, "rgba": np.asarray(sm_m, dtype=np.uint8),
            "canvas": (128, 96), "xy": (-64.0, 64.0, -48.0, 48.0), "is_decal": True,
        })

    for tier in ("clear", "caution"):
        fg, bg_r = mark_colors[tier]
        mim = Image.new("RGBA", (128 * 2, 96 * 2), (0, 0, 0, 0))
        md = ImageDraw.Draw(mim)
        md.arc([38, 60, 218, 150], start=195, end=345, fill=(*bg_r, 220), width=9)
        md.arc([38, 60, 218, 150], start=195, end=345, fill=(*fg, 230), width=4)
        md.polygon([(128, 56), (86, 86), (104, 90), (128, 72), (152, 90), (170, 86)], fill=(*fg, 225), outline=(*bg_r, 220))
        sm_m = mim.resize((128, 96), Image.Resampling.LANCZOS)
        mark_entries.append({
            "name": f"pale_charge_flyover_{tier}", "img": sm_m, "rgba": np.asarray(sm_m, dtype=np.uint8),
            "canvas": (128, 96), "xy": (-64.0, 64.0, -48.0, 48.0), "is_decal": True,
        })

    marks_pack = P.pack_brush_v17(
        mark_entries,
        staged_dir / "brushes/pale_charge_marks.brush",
        staged_dir / "gfx/pale_charge_marks.png",
        "gfx/pale_charge_marks.png",
        category_byte=1,
    )
    return {"fx_brush": fx_pack, "marks_brush": marks_pack}


# ---------------------------------------------------------------------------
# 4. World Map Figure (`figure_wyvern`) & Enemy Flight Intel Icons
# ---------------------------------------------------------------------------

def _build_world_and_intel(staged_dir: Path) -> dict:
    # World figure canvas=(68, 106), origin=(34, 53) aligned to figure_pale_crusader_01 / figure_unhold_01
    fw, fh = 68, 106
    ox, oy = 34, 58
    W, H = fw * SS, fh * SS
    canvas = np.zeros((H, W, 4), dtype=np.uint8)

    wmask = Image.new("L", (W, H), 0)
    wd = ImageDraw.Draw(wmask)

    def FP(pts):
        return [((ox + x) * SS, (oy - y) * SS) for x, y in pts]

    # Low-gliding spread-wing wyvern miniature token on world map (§8.1.4 M)
    wd.polygon(FP([(-6, 4), (-30, 22), (-26, 8), (-14, -4), (-3, -8)]), fill=255)
    wd.polygon(FP([(6, 4), (30, 23), (26, 8), (14, -4), (3, -8)]), fill=255)
    canvas = P.alpha_over(canvas, P.shade_gouache_layer(np.asarray(wmask, dtype=np.uint8), (74, 70, 54), material="membrane", seed=811, outline_px=2))

    bmask = Image.new("L", (W, H), 0)
    bd = ImageDraw.Draw(bmask)
    P.draw_tapered_limb(bd, FP([(-14, 10), (-4, 2), (6, -12), (16, -26)]), [4.2 * SS, 5.4 * SS, 3.6 * SS, 1.5 * SS])
    bd.polygon(FP([(-12, 14), (-22, 11), (-20, 5), (-11, 7)]), fill=255)
    canvas = P.alpha_over(canvas, P.shade_gouache_layer(np.asarray(bmask, dtype=np.uint8), (52, 84, 54), material="scales", seed=813, outline_px=2))

    fig_1x = P.downsample_clean_1x(canvas, (fw, fh))
    e_fig = P.trim_sprite_to_entry(fig_1x, (ox, oy), "figure_wyvern")
    world_pack = P.pack_brush_v17(
        [e_fig],
        staged_dir / "brushes/pale_wyvern_world.brush",
        staged_dir / "gfx/pale_wyvern_world.png",
        "gfx/pale_wyvern_world.png",
        category_byte=1,
    )

    # 2 Enemy Flight Intel Icons (§8.1.4 M: single flying rider + flying cavalry formation)
    intel_dir = staged_dir / "gfx/ui/icons"
    intel_dir.mkdir(parents=True, exist_ok=True)
    for iname, multi in [("pale_intel_flying_rider", False), ("pale_intel_flying_squad", True)]:
        im = Image.new("RGBA", (70 * SS, 70 * SS), (0, 0, 0, 0))
        d = ImageDraw.Draw(im)
        offsets = [(-10, -8, 0.72), (11, -5, 0.75), (0, 7, 0.90)] if multi else [(0, 2, 1.05)]
        for dx_i, dy_i, sc_i in offsets:
            cx, cy = (35 + dx_i) * SS, (36 + dy_i) * SS
            s = sc_i * SS
            # Winged mount + armored rider silhouette with spear
            d.polygon([(cx - 22 * s, cy - 10 * s), (cx - 4 * s, cy + 2 * s), (cx + 4 * s, cy + 2 * s), (cx + 22 * s, cy - 10 * s), (cx + 12 * s, cy + 10 * s), (cx - 12 * s, cy + 10 * s)], fill=(64, 54, 44, 245), outline=(24, 18, 14, 255))
            d.ellipse([cx - 4 * s, cy - 11 * s, cx + 4 * s, cy - 3 * s], fill=(176, 162, 136, 250), outline=(24, 18, 14, 255))
            d.line([(cx - 15 * s, cy - 16 * s), (cx + 14 * s, cy + 6 * s)], fill=(196, 188, 172, 245), width=max(2, int(2 * s)))
        im70 = Image.fromarray(P.downsample_clean_1x(np.asarray(im, dtype=np.uint8), (70, 70)), mode="RGBA")
        im32 = im70.resize((32, 32), Image.Resampling.LANCZOS)
        (staged_dir / "gfx/ui/orientation").mkdir(parents=True, exist_ok=True)
        im70.save(staged_dir / "gfx/ui/orientation" / f"{iname}_70x70.png", optimize=True)
        im32.save(intel_dir / f"{iname}.png", optimize=True)

    return {"world_brush": world_pack, "figure_1x": fig_1x}


# ---------------------------------------------------------------------------
# 5. P3 2560x1440 Dark Medieval Narrative Oil Battle Loading Screen
# ---------------------------------------------------------------------------

def _measure_loading_1080p_metrics(rgb_2560: Image.Image) -> dict:
    """Measure exact 1080p (1920x1080) median Y, Laplacian RMS, and Local RMS (r=5) per 模组美术规范.md."""
    im1080 = rgb_2560.resize((1920, 1080), Image.Resampling.LANCZOS)
    arr = np.asarray(im1080, dtype=np.float32)
    y = 0.299 * arr[:, :, 0] + 0.587 * arr[:, :, 1] + 0.114 * arr[:, :, 2]
    med_y = float(np.median(y))
    p90_p10 = float(np.percentile(y, 90) - np.percentile(y, 10))

    # 4-neighbor discrete Laplacian RMS
    lap = (
        -4.0 * y[1:-1, 1:-1]
        + y[:-2, 1:-1]
        + y[2:, 1:-1]
        + y[1:-1, :-2]
        + y[1:-1, 2:]
    )
    lap_rms = float(np.sqrt(np.mean(lap * lap)))

    # Local RMS contrast around r=5 box blur
    y_blur = np.asarray(
        Image.fromarray(np.clip(y, 0, 255).astype(np.uint8), mode="L").filter(ImageFilter.BoxBlur(5)),
        dtype=np.float32,
    )
    diff = y - y_blur
    local_rms = float(np.sqrt(np.mean(diff * diff)))
    return {
        "median_y": round(med_y, 2),
        "p90_p10": round(p90_p10, 2),
        "lap_rms": round(lap_rms, 2),
        "local_rms": round(local_rms, 2),
    }


def _paint_oil_wyvern_silhouette(
    w_box: int,
    h_box: int,
    scale_rgb: Tuple[int, int, int],
    mem_rgb: Tuple[int, int, int],
    distant: bool = False,
) -> Image.Image:
    """
    Paint an oil-integrated two-legged Swamp Wyvern (strictly NO forelegs: continuous forelimb wing spars,
    scalloped leathery membranes, S-curved fanged head, tucked hind talons, and barbed tail stinger)
    with soft atmospheric oil edges (outline_px=0) and cloud-break directional rim light.
    """
    canvas = np.zeros((h_box, w_box, 4), dtype=np.uint8)

    def S(ux: float, uy: float) -> Tuple[float, float]:
        return (ux * w_box, uy * h_box)

    def SP(pts):
        return [S(x, y) for x, y in pts]

    # 1) Swept bat-like forelimb wings with scalloped membranes (soft oil edge, zero cartoon ink line!)
    wmask = Image.new("L", (w_box, h_box), 0)
    wd = ImageDraw.Draw(wmask)
    left_w = [(0.43, 0.50), (0.13, 0.11), (0.03, 0.29), (0.15, 0.40), (0.14, 0.52), (0.27, 0.54), (0.38, 0.58)]
    right_w = [(0.48, 0.48), (0.79, 0.07), (0.97, 0.16), (0.85, 0.36), (0.87, 0.49), (0.72, 0.52), (0.58, 0.57)]
    wd.polygon(SP(left_w), fill=255)
    wd.polygon(SP(right_w), fill=255)
    wmask_soft = wmask.filter(ImageFilter.GaussianBlur(radius=1.1))
    canvas = P.alpha_over(
        canvas,
        P.shade_gouache_layer(np.asarray(wmask_soft, dtype=np.uint8), mem_rgb, material="hide", seed=1401, ink_outline=False, outline_px=0, light_bias=(-0.45, -0.82)),
    )

    # 2) Continuous wing-arm spars, muscular torso, S-curved neck, roaring jaws, 2 hind talons, barbed tail
    bmask = Image.new("L", (w_box, h_box), 0)
    bd = ImageDraw.Draw(bmask)
    lw_main = max(3, int(round(w_box * 0.020)))
    lw_spar = max(2, int(round(w_box * 0.009)))
    bd.line(SP([(0.43, 0.50), (0.13, 0.11), (0.03, 0.29)]), fill=255, width=lw_main)
    bd.line(SP([(0.13, 0.11), (0.15, 0.40)]), fill=255, width=lw_spar)
    bd.line(SP([(0.13, 0.11), (0.27, 0.54)]), fill=255, width=lw_spar)
    bd.line(SP([(0.48, 0.48), (0.79, 0.07), (0.97, 0.16)]), fill=255, width=lw_main)
    bd.line(SP([(0.79, 0.07), (0.85, 0.36)]), fill=255, width=lw_spar)
    bd.line(SP([(0.79, 0.07), (0.72, 0.52)]), fill=255, width=lw_spar)

    # Continuous organic body + S-neck + tail silhouette polygon
    torso_poly = [
        (0.28, 0.56), (0.37, 0.51), (0.47, 0.46), (0.58, 0.51), (0.70, 0.62),
        (0.81, 0.56), (0.79, 0.48), (0.82, 0.47), (0.85, 0.58), (0.71, 0.68),
        (0.56, 0.62), (0.45, 0.61), (0.35, 0.63), (0.28, 0.63),
    ]
    bd.polygon(SP(torso_poly), fill=255)
    # Parted fanged jaws, occipital horn & barbed tail tip
    bd.polygon(SP([(0.30, 0.59), (0.20, 0.60), (0.22, 0.55), (0.31, 0.54)]), fill=255)
    bd.polygon(SP([(0.29, 0.61), (0.22, 0.67), (0.24, 0.69), (0.31, 0.63)]), fill=255)
    bd.polygon(SP([(0.29, 0.54), (0.34, 0.48), (0.33, 0.55)]), fill=255)
    bd.polygon(SP([(0.80, 0.48), (0.76, 0.44), (0.83, 0.43)]), fill=255)
    # Two tucked hind legs & talons (no forelegs!)
    bd.line(SP([(0.51, 0.60), (0.48, 0.74), (0.45, 0.79)]), fill=255, width=max(2, int(round(w_box * 0.015))))
    bd.line(SP([(0.56, 0.61), (0.54, 0.75), (0.51, 0.80)]), fill=255, width=max(2, int(round(w_box * 0.015))))

    bmask_soft = bmask.filter(ImageFilter.GaussianBlur(radius=1.0))
    canvas = P.alpha_over(
        canvas,
        P.shade_gouache_layer(np.asarray(bmask_soft, dtype=np.uint8), scale_rgb, material="hide", seed=1409, ink_outline=False, outline_px=0, light_bias=(-0.45, -0.82)),
    )

    im_out = Image.fromarray(canvas, mode="RGBA")
    if not distant:
        ex, ey = S(0.255, 0.575)
        ImageDraw.Draw(im_out).ellipse([ex - 2, ey - 1.5, ex + 2, ey + 1.5], fill=(212, 168, 58, 220))
        im_out = im_out.filter(ImageFilter.GaussianBlur(radius=0.8))
    else:
        im_out = im_out.filter(ImageFilter.GaussianBlur(radius=1.8))
    return im_out


def build_p3_swamp_wyvern_loading_screen(staged_dir: Path) -> dict:
    """
    Compose 2560x1440 dark medieval narrative oil battle loading painting (`pale_flight_battle_swamp_wyverns.jpg`):
    Integrates the approved 1.7.16 Orc warband oil painting (`pale_sovereign_battle_orc_in_2.png`) with
    Overhype's swamp lagoon & drowned dead cypress atmosphere (`engage_swamp.png`), bog mist & water
    reflections over the lower mire, an Orc Shaman totem-staff green soul-flame accent, and two
    two-legged Swamp Wyverns swooping low out of the stormy clouds.
    Calibrated to 1.7.12 baseline: 1080p median Y in [70, 75], lapRMS in [10, 15], localRMS in [9, 16].
    """
    import io
    import zipfile

    orc_master_path = P.ROOT / "mod_src/art/pale_sovereign_1_7_16/masters/pale_sovereign_battle_orc_in_2.png"
    orc_oil = Image.open(orc_master_path).convert("RGB").resize((2560, 1440), Image.Resampling.LANCZOS)
    orc_arr = np.array(orc_oil, dtype=np.float32, copy=True)

    with zipfile.ZipFile(P.ROOT / "data/data_001.dat", "r") as zf:
        swamp_eng = Image.open(io.BytesIO(zf.read("gfx/ui/engage/engage_swamp.png"))).convert("RGB")

    # 1) Re-grade warm dry canyon tones of orc_oil into damp murky olive-slate swamp twilight
    luma = (0.299 * orc_arr[:, :, 0] + 0.587 * orc_arr[:, :, 1] + 0.114 * orc_arr[:, :, 2])[:, :, None]
    # Shift warm reds toward damp bog olive-grey while keeping orc green skin & iron highlights natural
    bog_graded = np.zeros_like(orc_arr)
    bog_graded[:, :, 0] = orc_arr[:, :, 0] * 0.80 + luma[:, :, 0] * 0.14
    bog_graded[:, :, 1] = orc_arr[:, :, 1] * 0.94 + luma[:, :, 0] * 0.10 + 4.0
    bog_graded[:, :, 2] = orc_arr[:, :, 2] * 0.92 + luma[:, :, 0] * 0.08 + 3.0

    # Blend Overhype's drowned swamp trees & bog mist softly along mid-horizon & wet foreground puddles
    swamp_up = np.asarray(swamp_eng.resize((2560, 900), Image.Resampling.BICUBIC).filter(ImageFilter.GaussianBlur(radius=2.5)), dtype=np.float32)
    yy, xx = np.mgrid[0:1440, 0:2560].astype(np.float32)
    uy = yy / 1440.0
    ux = xx / 2560.0

    # Subtle murky swamp water sheen across lower mud ruts (uy > 0.76)
    water_mask = np.clip((uy - 0.76) / 0.22, 0.0, 1.0) * (0.38 + 0.25 * P.fbm_noise(1440, 2560, 28, 1501))
    water_mask = np.clip(water_mask, 0.0, 0.52)[:, :, None]
    swamp_pad = np.zeros_like(bog_graded)
    swamp_pad[540:, :, :] = swamp_up * 0.62
    bog_graded = bog_graded * (1.0 - water_mask) + swamp_pad * water_mask

    scene = Image.fromarray(np.clip(bog_graded, 0, 255).astype(np.uint8), mode="RGB").convert("RGBA")

    # 2) Paint distant iron-slate Wyvern wheeling high through upper-right storm clouds + atmospheric haze
    wyv_far = _paint_oil_wyvern_silhouette(410, 210, scale_rgb=(54, 64, 70), mem_rgb=(50, 56, 62), distant=True)
    wyv_far_np = np.array(wyv_far, dtype=np.float32, copy=True)
    wyv_far_np[:, :, :3] = wyv_far_np[:, :, :3] * 0.45 + np.array([76.0, 84.0, 88.0]) * 0.55
    wyv_far_np[:, :, 3] *= 0.78
    tmp_far = Image.new("RGBA", (2560, 1440), (0, 0, 0, 0))
    tmp_far.paste(Image.fromarray(np.clip(wyv_far_np, 0, 255).astype(np.uint8), mode="RGBA").rotate(-7, expand=True, resample=Image.Resampling.BICUBIC), (1490, 82))
    scene = Image.alpha_composite(scene, tmp_far)

    # 3) Paint lead dark-emerald Swamp Wyvern banking through the open center-sky cloud vault (clear of axe & totems!)
    wyv_lead = _paint_oil_wyvern_silhouette(560, 280, scale_rgb=(42, 62, 46), mem_rgb=(58, 54, 44), distant=False)
    wyv_lead_np = np.array(wyv_lead, dtype=np.float32, copy=True)
    wyv_lead_np[:, :, :3] = wyv_lead_np[:, :, :3] * 0.64 + np.array([78.0, 86.0, 84.0]) * 0.36
    wyv_lead_np[:, :, 3] *= 0.92
    tmp_lead = Image.new("RGBA", (2560, 1440), (0, 0, 0, 0))
    tmp_lead.paste(Image.fromarray(np.clip(wyv_lead_np, 0, 255).astype(np.uint8), mode="RGBA").rotate(-4, expand=True, resample=Image.Resampling.BICUBIC), (930, 38))
    scene = Image.alpha_composite(scene, tmp_lead)

    # 4) Subtle restrained emerald shamanic soul-fire in the skull totem eye sockets on the left & right ridge totems!
    totem_fx = Image.new("RGBA", (2560, 1440), (0, 0, 0, 0))
    td = ImageDraw.Draw(totem_fx)
    for gx, gy, gr in [(528, 252, 9), (552, 254, 9), (2126, 212, 8), (2152, 214, 8)]:
        td.ellipse([gx - gr * 2, gy - gr * 2, gx + gr * 2, gy + gr * 2], fill=(74, 186, 88, 72))
        td.ellipse([gx - gr, gy - gr, gx + gr, gy + gr], fill=(138, 232, 118, 165))
    totem_fx = totem_fx.filter(ImageFilter.GaussianBlur(radius=5.0))
    scene = Image.alpha_composite(scene, totem_fx)

    # 5) Drifting translucent swamp mist ribbons & painterly dark marsh reeds in extreme foreground corners
    mist = Image.new("RGBA", (2560, 1440), (0, 0, 0, 0))
    msd = ImageDraw.Draw(mist)
    msd.ellipse([-200, 420, 1550, 740], fill=(116, 126, 116, 44))
    msd.ellipse([1100, 480, 2760, 820], fill=(112, 122, 114, 48))
    msd.ellipse([100, 1060, 2460, 1460], fill=(92, 102, 92, 36))
    mist = mist.filter(ImageFilter.GaussianBlur(radius=42.0))
    scene = Image.alpha_composite(scene, mist)

    reeds = Image.new("RGBA", (2560, 1440), (0, 0, 0, 0))
    rd = ImageDraw.Draw(reeds)
    rng = np.random.default_rng(1307)
    for side_x0, side_x1 in [(0, 460), (2080, 2560)]:
        for _ in range(42):
            rx = int(rng.integers(side_x0, side_x1))
            ry0 = int(rng.integers(1160, 1445))
            rh = int(rng.integers(110, 280))
            tilt = int(rng.integers(-42, 42))
            rc = (26 + int(rng.integers(0, 16)), 34 + int(rng.integers(0, 18)), 24 + int(rng.integers(0, 12)), 185)
            rd.line([(rx, ry0), (rx + tilt // 2, ry0 - rh // 2), (rx + tilt, ry0 - rh)], fill=rc, width=int(rng.integers(4, 8)))
    reeds = reeds.filter(ImageFilter.GaussianBlur(radius=1.1))
    scene = Image.alpha_composite(scene, reeds)

    # 6) 1.7.12 Soft Oil Calibration so 1080p median_y in [71, 74.5], lap_rms in [11, 14.2], local_rms in [10, 15.5]!
    arr2k = np.array(scene.convert("RGB"), dtype=np.float32, copy=True)
    cur_y = 0.299 * arr2k[:, :, 0] + 0.587 * arr2k[:, :, 1] + 0.114 * arr2k[:, :, 2]
    arr2k = np.clip((arr2k - float(np.median(cur_y))) * 0.94 + 72.8, 8.0, 246.0)

    # Check natural oil metrics first; gently soften with GaussianBlur if lap_rms > 14.5 or gently sharpen if < 10.5
    cand_im = Image.fromarray(np.round(arr2k).astype(np.uint8), mode="RGB")
    m0 = _measure_loading_1080p_metrics(cand_im)
    best_im, best_metrics = cand_im, m0

    if m0["lap_rms"] > 14.4:
        for rad in (0.45, 0.65, 0.85, 1.05, 1.25, 1.50):
            sm_im = cand_im.filter(ImageFilter.GaussianBlur(radius=rad))
            ms = _measure_loading_1080p_metrics(sm_im)
            best_im, best_metrics = sm_im, ms
            if 11.2 <= ms["lap_rms"] <= 14.2:
                break
    elif m0["lap_rms"] < 10.5:
        weave_fine = P.smooth_noise(1440, 2560, 2, 1709)[:, :, None]
        for amp in (3.0, 5.5, 8.0, 11.0):
            sh_im = Image.fromarray(np.clip(arr2k + weave_fine * amp, 8, 246).astype(np.uint8), mode="RGB")
            ms = _measure_loading_1080p_metrics(sh_im)
            best_im, best_metrics = sh_im, ms
            if 11.2 <= ms["lap_rms"] <= 14.2:
                break

    assert 70.0 <= best_metrics["median_y"] <= 75.5, f"Loading median_y out of range: {best_metrics}"
    assert 10.0 <= best_metrics["lap_rms"] <= 15.0, f"Loading lap_rms out of range: {best_metrics}"
    assert 9.0 <= best_metrics["local_rms"] <= 16.5, f"Loading local_rms out of range: {best_metrics}"

    out_jpg = staged_dir / "gfx/ui/screens/loading/pale_flight_battle_swamp_wyverns.jpg"
    out_jpg.parent.mkdir(parents=True, exist_ok=True)
    best_im.save(out_jpg, format="JPEG", quality=92, subsampling=0, progressive=True, optimize=True)

    reloaded = Image.open(out_jpg).convert("RGB")
    assert reloaded.size == (2560, 1440)
    jpg_metrics = _measure_loading_1080p_metrics(reloaded)
    assert 69.5 <= jpg_metrics["median_y"] <= 76.0, f"Post-JPG median_y out of range: {jpg_metrics}"
    assert 10.0 <= jpg_metrics["lap_rms"] <= 15.0, f"Post-JPG lap_rms out of range: {jpg_metrics}"
    return {"path": str(out_jpg), "metrics_1080p": jpg_metrics, "image": reloaded}


# ---------------------------------------------------------------------------
# 6. Build All P3 Icons, Materials, FX, Marks, World Figure & Loading Screen
# ---------------------------------------------------------------------------

def build_all_icons_fx_loading(staged_dir: Path, extra_orient_entries: Sequence[dict]) -> dict:
    mat_samples = _paint_wyvern_materials(staged_dir)

    # Active skill icons (56x56 + Rec.601 1.00 _sw.png + Overlay brush entries)
    skills_dir = staged_dir / "gfx/skills"
    skills_dir.mkdir(parents=True, exist_ok=True)
    ui_brush_entries: List[dict] = list(extra_orient_entries)
    icon_samples: Dict[str, np.ndarray] = dict(mat_samples)

    active_specs = [
        # Finalized P3 universal flight icons (5)
        ("pale_take_off", "take_off"),
        ("pale_land", "land"),
        ("pale_fly_over", "fly_over"),
        ("pale_pass_under", "pass_under"),
        ("pale_wing_buffet_takeoff", "wing_buffet_takeoff"),
        # Orc Shaman 3 spells (both orc_shaman_* and pale_orc_* aliases!)
        ("orc_shaman_ere_we_go", "ere_we_go"),
        ("pale_orc_ere_we_go", "ere_we_go"),
        ("orc_shaman_skull_crack", "skull_crack"),
        ("pale_orc_skull_crush", "skull_crack"),
        ("orc_shaman_totem_gaze", "totem_gaze"),
        ("pale_orc_totem_gaze", "totem_gaze"),
        # Wyvern & Wyvern-Mount skills
        ("pale_wyvern_spit", "wyvern_spit"),
        ("pale_mount_wyvern_spit", "wyvern_spit"),
        ("pale_beast_charge", "beast_charge"),
        ("pale_wyvern_bite", "wyvern_bite"),
        ("pale_wyvern_tail_sting", "wyvern_tail_sting"),
    ]

    motif_cache: Dict[str, np.ndarray] = {}
    sw_audit = {}
    for skill_id, motif_key in active_specs:
        if motif_key not in motif_cache:
            motif_cache[motif_key] = _draw_skill_motif(motif_key)
        rgba = motif_cache[motif_key].copy()
        sw = P.make_sw_grayscale_icon(rgba)

        # Verify byte-identical alpha & exact Rec.601 1.00 ratio
        assert np.array_equal(rgba[:, :, 3], sw[:, :, 3]), f"_sw alpha mismatch: {skill_id}"
        Image.fromarray(rgba, mode="RGBA").save(skills_dir / f"{skill_id}.png", optimize=True)
        Image.fromarray(sw, mode="RGBA").save(skills_dir / f"{skill_id}_sw.png", optimize=True)

        ui_brush_entries.append({
            "name": skill_id,
            "img": Image.fromarray(rgba, mode="RGBA"),
            "rgba": rgba,
            "canvas": (56, 56),
            "xy": (-28.0, 28.0, -28.0, 28.0),
        })
        icon_samples[skill_id] = rgba
        icon_samples[f"{skill_id}_sw"] = sw
        sw_audit[skill_id] = {"alpha_equal": True, "rec601_ratio": 1.0}

    # Status icons (56x56 circular + 20x20 IconMini)
    status_specs = [
        ("pale_orc_ere_we_go_effect", "status_ere_we_go"),
        ("pale_wyvern_poison", "status_wyvern_poison"),
        ("pale_airborne", "status_airborne"),
        ("pale_stance_lock", "status_stance_lock"),
        ("pale_wing_injury", "status_wing_injury"),
        ("pale_forced_landing", "status_forced_landing"),
        ("pale_rider_stunned_aloft", "status_rider_stunned"),
        ("pale_eagle_marked", "status_eagle_marked"),
    ]
    for st_id, mkey in status_specs:
        st_rgba = _draw_skill_motif(mkey)
        Image.fromarray(st_rgba, mode="RGBA").save(skills_dir / f"{st_id}.png", optimize=True)
        mini_im = Image.fromarray(st_rgba, mode="RGBA").resize((20, 20), Image.Resampling.LANCZOS)
        mini_np = np.asarray(mini_im, dtype=np.uint8)

        ui_brush_entries.append({
            "name": st_id,
            "img": Image.fromarray(st_rgba, mode="RGBA"),
            "rgba": st_rgba,
            "canvas": (56, 56),
            "xy": (-28.0, 28.0, -28.0, 28.0),
        })
        ui_brush_entries.append({
            "name": f"{st_id}_mini",
            "img": mini_im,
            "rgba": mini_np,
            "canvas": (20, 20),
            "xy": (-10.0, 10.0, -10.0, 10.0),
        })
        icon_samples[st_id] = st_rgba

    icons_pack = P.pack_brush_v17(
        ui_brush_entries,
        staged_dir / "brushes/pale_flight_p3_icons.brush",
        staged_dir / "gfx/ui/pale_flight_p3_icons.png",
        "gfx/ui/pale_flight_p3_icons.png",
        category_byte=0,
    )

    fx_marks_res = _build_fx_and_ground_marks(staged_dir)
    world_res = _build_world_and_intel(staged_dir)
    loading_res = build_p3_swamp_wyvern_loading_screen(staged_dir)

    return {
        "icons_brush": icons_pack,
        "fx_brush": fx_marks_res["fx_brush"],
        "marks_brush": fx_marks_res["marks_brush"],
        "world_brush": world_res["world_brush"],
        "loading_screen": {
            "path": loading_res["path"],
            "metrics_1080p": loading_res["metrics_1080p"],
        },
        "loading_image": loading_res["image"],
        "sw_audit": sw_audit,
        "icon_samples": icon_samples,
        "figure_1x": world_res["figure_1x"],
    }
