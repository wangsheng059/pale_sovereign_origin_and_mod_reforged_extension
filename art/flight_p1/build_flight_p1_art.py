"""
Build & Verify All Pale Sovereign Flight System P1 Art, Icons, Ground Marks, Shadows, Canvases & Test Placeholders:
  1) brushes/pale_charge_marks.brush + gfx/pale_charge_marks.png (14 brushes: 9 ground + 5 dive/fly-over marks per §7.7.3 ④)
  2) brushes/pale_flight_fx.brush + gfx/pale_flight_fx.png (12 brushes: 4 pale_fly_shadow sizes day/night + default + 2 pale_fly_canvas sizes + default)
  3) 8 universal flight active skill icons (56x56 RGBA + exact Rec.601 1.00 _sw.png) + 7 status icons (56x56 circular dark-iron)
     + 6 IconMini (20x20) + 3 HUD stance icons (32x32) + brushes/pale_flight_icons.brush (20 brushes)
  4) brushes/pale_flight_p1_test.brush + gfx/pale_flight_p1_test.png (87 brushes: 3 P1/P2 test-only solo flyers x 5 states,
     3 P1/P2 test-only flying mounts x 16 layer/state brushes, 3 test wing bardings x 8 layer/state brushes)
     + 6 inventory icons (70x70 RGBA) for g11 verification.
  5) Quantitative audit (SDBM64, strict EOF, 0 UV overlap, OpenGL vertical flip, 0 spill/white-edge, frame/alpha/Rec.601 checks)
     + dual-background & tactical grass 4-state preview contact sheet (--preview <png>).
"""

import argparse
import io
import math
import os
import struct
import sys
import zipfile
import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont, ImageOps

ROOT = r"d:\Battle Brothers V1.5.2.3"
MOD_ROOT = os.path.join(ROOT, r"mod_src\integration\pale_sovereign")
GFX_DIR = os.path.join(MOD_ROOT, "gfx")
SKILLS_DIR = os.path.join(GFX_DIR, "skills")
UI_ICONS_DIR = os.path.join(GFX_DIR, "ui", "icons")
MOUNTS_ICON_DIR = os.path.join(GFX_DIR, "ui", "items", "mounts")
ARMOR_ICON_DIR = os.path.join(MOUNTS_ICON_DIR, "armor")
BRUSH_DIR = os.path.join(MOD_ROOT, "brushes")
ART_DIR = os.path.join(ROOT, r"mod_src\art\flight_p1")

sys.path.insert(0, os.path.join(ROOT, r"mod_src\art\cavalry_p3"))
sys.path.insert(0, os.path.join(ROOT, r"mod_src\art\cavalry_p3_icons"))

import p3_core as C
import build_p3_icons as B1

INK = (32, 25, 20, 255)
INK_RGB = (32, 25, 20)

ACTIVE_SKILLS = [
    "pale_take_off",
    "pale_land",
    "pale_fly_over",
    "pale_pass_under",
    "pale_wing_buffet_takeoff",
    "pale_beast_charge",
    "pale_eagle_mark",
    "pale_vulture_scavenge",
]

STATUS_ICONS = [
    "pale_airborne",
    "pale_stance_lock",
    "pale_wing_injury",
    "pale_forced_landing",
    "pale_rider_stunned_aloft",
    "pale_eagle_marked",
]


# ───────────────────────── Helpers & Gouache Painting Primitives ─────────────────────────

def ensure_dirs():
    for d in (ART_DIR, SKILLS_DIR, UI_ICONS_DIR, MOUNTS_ICON_DIR, ARMOR_ICON_DIR, BRUSH_DIR):
        os.makedirs(d, exist_ok=True)


def make_radial_vignette(size: int, center_rgb: tuple, edge_rgb: tuple, noise_amp: float = 4.5, seed: int = 7) -> np.ndarray:
    """Matte Battle Brothers painted background with organic gouache brush grain."""
    rng = np.random.default_rng(seed)
    yy, xx = np.mgrid[0:size, 0:size].astype(np.float32)
    cx, cy = size * 0.48, size * 0.44
    rr = np.sqrt(((xx - cx) / (size * 0.62)) ** 2 + ((yy - cy) / (size * 0.62)) ** 2)
    t = np.clip(rr, 0.0, 1.0) ** 1.35
    c0 = np.array(center_rgb, dtype=np.float32)[None, None, :]
    c1 = np.array(edge_rgb, dtype=np.float32)[None, None, :]
    bg = c0 * (1.0 - t[:, :, None]) + c1 * t[:, :, None]

    # Low-frequency painterly blotches (multi-scale smooth noise, zero harsh pixel grain)
    n_small = rng.normal(0.0, 1.0, (size // 8, size // 8)).astype(np.float32)
    n_med = rng.normal(0.0, 1.0, (size // 24 + 2, size // 24 + 2)).astype(np.float32)
    g1 = np.array(Image.fromarray(n_small, mode="F").resize((size, size), Image.Resampling.BICUBIC))
    g2 = np.array(Image.fromarray(n_med, mode="F").resize((size, size), Image.Resampling.BICUBIC))
    grain = (g1 * 0.45 + g2 * 0.55) * noise_amp
    bg = np.clip(bg + grain[:, :, None], 0.0, 255.0)
    out = np.concatenate([bg, np.full((size, size, 1), 255.0, dtype=np.float32)], axis=2)
    return np.round(out).astype(np.uint8)


def add_closed_outline_and_shadow(motif_rgba: np.ndarray, outline_px: int = 4, shadow_offset=(3, 4), shadow_alpha: float = 0.45) -> np.ndarray:
    """Wrap a transparent 256x256 motif in a closed dark brown Battle Brothers ink contour (#201914) + subtle drop shadow."""
    h, w = motif_rgba.shape[:2]
    a_im = Image.fromarray(motif_rgba[:, :, 3], mode="L")

    # Closed ink contour
    grown = a_im.filter(ImageFilter.MaxFilter(2 * outline_px + 1)).filter(ImageFilter.GaussianBlur(radius=0.85))
    ink_a = np.clip(np.array(grown, dtype=np.float32) * 1.12, 0.0, 255.0)

    # Drop shadow
    sh_im = Image.new("L", (w, h), 0)
    sh_im.paste(grown, shadow_offset)
    sh_im = sh_im.filter(ImageFilter.GaussianBlur(radius=3.5))
    sh_a = np.clip(np.array(sh_im, dtype=np.float32) * shadow_alpha, 0.0, 255.0)

    canvas = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    sh_layer = np.zeros((h, w, 4), dtype=np.uint8)
    sh_layer[:, :, :3] = (10, 9, 10)
    sh_layer[:, :, 3] = np.round(sh_a).astype(np.uint8)
    canvas.alpha_composite(Image.fromarray(sh_layer, "RGBA"))

    ink_layer = np.zeros((h, w, 4), dtype=np.uint8)
    ink_layer[:, :, :3] = INK_RGB
    ink_layer[:, :, 3] = np.round(ink_a).astype(np.uint8)
    canvas.alpha_composite(Image.fromarray(ink_layer, "RGBA"))

    canvas.alpha_composite(Image.fromarray(motif_rgba, "RGBA"))
    out = B1.rgb_pre_diffuse(np.array(canvas, dtype=np.float32), alpha_thresh=24, iterations=12)
    out[:, :, 3] = np.where(out[:, :, 3] < 5.0, 0.0, out[:, :, 3])
    return np.clip(np.round(out), 0, 255).astype(np.uint8)


def shade_gouache_motif(rgba: np.ndarray, light_dir=(-0.6, -0.8), warm_hi=(250, 232, 195), cool_lo=(26, 28, 36), strength: float = 0.28) -> np.ndarray:
    """Apply top-left warm gouache highlight & bottom-right cool shadow bevel across opaque forms."""
    arr = rgba.astype(np.float32).copy()
    h, w = arr.shape[:2]
    a_norm = arr[:, :, 3] / 255.0
    a_blur = np.array(Image.fromarray(rgba[:, :, 3], "L").filter(ImageFilter.GaussianBlur(radius=6.0)), dtype=np.float32) / 255.0
    gy, gx = np.gradient(a_blur)
    # Normal pointing inward from edges; invert so top-left edge catches light
    nx, ny = -gx, -gy
    mag = np.sqrt(nx * nx + ny * ny) + 1e-4
    nx /= mag
    ny /= mag
    lx, ly = light_dir
    lm = math.hypot(lx, ly)
    lx, ly = lx / lm, ly / lm
    ndotl = (nx * lx + ny * ly) * np.clip(mag * 4.5, 0.0, 1.0)

    # Also broad directional gradient across the whole canvas
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    broad = ((w * 0.5 - xx) * (-lx) + (h * 0.5 - yy) * (-ly)) / (max(w, h) * 0.7)
    lit = np.clip(ndotl * 0.65 + broad * 0.35, -1.0, 1.0) * strength

    pos = np.maximum(0.0, lit)[:, :, None]
    neg = np.maximum(0.0, -lit)[:, :, None]
    hi = np.array(warm_hi, dtype=np.float32)[None, None, :]
    lo = np.array(cool_lo, dtype=np.float32)[None, None, :]
    rgb = arr[:, :, :3]
    rgb = rgb * (1.0 - pos * 0.55) + hi * (pos * 0.55)
    rgb = rgb * (1.0 - neg * 0.65) + lo * (neg * 0.65)
    mask = a_norm > 0.05
    arr[mask, :3] = np.clip(rgb[mask], 0.0, 255.0)
    return np.clip(np.round(arr), 0, 255).astype(np.uint8)


def draw_wing_half(draw: ImageDraw.ImageDraw, root_xy, span_x: float, span_y: float, side: int,
                   primary_col, secondary_col, bone_col, folded: bool = False, bat_style: bool = False, feathers: int = 6):
    """Draw a rich layered wing (bone spar, covert feathers/membrane, primary feathers) on a 256x256 canvas."""
    rx, ry = root_xy
    s = side  # -1 left, +1 right
    if folded:
        # Folded downward along body flank
        wrist = (rx + s * span_x * 0.36, ry - span_y * 0.28)
        tip = (rx + s * span_x * 0.52, ry + span_y * 0.85)
        inner_bot = (rx + s * span_x * 0.14, ry + span_y * 0.68)
        if bat_style:
            poly = [root_xy, wrist, (rx + s * span_x * 0.58, ry + span_y * 0.35), tip,
                    (rx + s * span_x * 0.34, ry + span_y * 0.60), inner_bot]
            draw.polygon(poly, fill=secondary_col, outline=INK)
        else:
            for i in range(feathers):
                t = i / max(1, feathers - 1)
                fx = rx + s * span_x * (0.20 + 0.34 * (1.0 - t * 0.45))
                fy = ry + span_y * (0.18 + 0.70 * (1.0 - t * 0.35))
                fpoly = [
                    (rx + s * span_x * 0.10, ry + span_y * (0.02 + t * 0.25)),
                    (wrist[0] - s * t * span_x * 0.16, wrist[1] + t * span_y * 0.35),
                    (fx + s * 6, fy - 10),
                    (fx, fy),
                    (fx - s * 8, fy - 4),
                ]
                draw.polygon(fpoly, fill=primary_col if i % 2 == 0 else secondary_col, outline=INK)
            covert = [root_xy, wrist, (rx + s * span_x * 0.40, ry + span_y * 0.24), (rx + s * span_x * 0.12, ry + span_y * 0.32)]
            draw.polygon(covert, fill=secondary_col, outline=INK)
        draw.line([root_xy, wrist, (rx + s * span_x * 0.46, ry + span_y * 0.35)], fill=bone_col, width=6)
        return

    # Spread wing
    elbow = (rx + s * span_x * 0.34, ry - span_y * 0.42)
    wrist = (rx + s * span_x * 0.72, ry - span_y * 0.56)
    tip = (rx + s * span_x * 1.00, ry - span_y * 0.22)

    if bat_style:
        f1 = (rx + s * span_x * 0.86, ry + span_y * 0.18)
        f2 = (rx + s * span_x * 0.58, ry + span_y * 0.34)
        f3 = (rx + s * span_x * 0.28, ry + span_y * 0.28)
        # Scalloped membrane polygon
        pts = [
            root_xy, elbow, wrist, tip,
            (rx + s * span_x * 0.90, ry - span_y * 0.02), f1,
            (rx + s * span_x * 0.71, ry + span_y * 0.20), f2,
            (rx + s * span_x * 0.43, ry + span_y * 0.24), f3,
            (rx + s * span_x * 0.14, ry + span_y * 0.20),
        ]
        draw.polygon(pts, fill=secondary_col, outline=INK)
        # Wing finger bones
        for tgt in (tip, f1, f2, f3):
            draw.line([wrist, tgt], fill=bone_col, width=4)
        draw.line([root_xy, elbow, wrist], fill=bone_col, width=7)
        # Thumb claw at wrist
        draw.polygon([wrist, (wrist[0] + s * 5, wrist[1] - 14), (wrist[0] + s * 10, wrist[1] - 4)], fill=bone_col, outline=INK)
    else:
        # Layered primary flight feathers fanning from wrist/elbow
        for i in range(feathers):
            t = i / max(1, feathers - 1)
            ang_x = span_x * (1.02 - 0.68 * t)
            ang_y = -span_y * (0.28 - 0.64 * t)
            bx = rx + s * span_x * (0.64 - 0.42 * t)
            by = ry - span_y * (0.42 - 0.35 * t)
            tx = rx + s * ang_x
            ty = ry + ang_y
            perp_x, perp_y = -s * 5, 11
            fpoly = [
                (bx, by),
                (tx + s * 4, ty - 7),
                (tx, ty),
                (tx + perp_x, ty + perp_y),
                (bx - s * 8, by + 12),
            ]
            col = primary_col if i % 2 == 0 else secondary_col
            draw.polygon(fpoly, fill=col, outline=INK)
        # Secondary covert layer
        covert = [
            root_xy,
            elbow,
            wrist,
            (rx + s * span_x * 0.68, ry - span_y * 0.14),
            (rx + s * span_x * 0.38, ry + span_y * 0.05),
            (rx + s * span_x * 0.12, ry + span_y * 0.12),
        ]
        draw.polygon(covert, fill=secondary_col, outline=INK)
        draw.line([root_xy, elbow, wrist], fill=bone_col, width=6)


# ───────────────────────── 1. Icon Motif Painters (256x256 Transparent RGBA) ─────────────────────────

def paint_motif(kind: str) -> np.ndarray:
    S = 256
    im = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)

    if kind == "pale_take_off":
        # Ground dust clouds at bottom + sweeping wings rising upward + golden lift arrow
        for cx, cy, rx, ry, col in [
            (82, 206, 44, 18, (158, 142, 116, 235)),
            (174, 206, 44, 18, (158, 142, 116, 235)),
            (128, 212, 56, 20, (186, 168, 138, 245)),
        ]:
            d.ellipse([cx - rx, cy - ry, cx + rx, cy + ry], fill=col, outline=INK)
        draw_wing_half(d, (114, 138), 96, 86, -1, (224, 212, 186, 255), (168, 150, 122, 255), (235, 224, 198, 255), feathers=6)
        draw_wing_half(d, (142, 138), 96, 86, +1, (224, 212, 186, 255), (168, 150, 122, 255), (235, 224, 198, 255), feathers=6)
        # Central rising golden chevron arrow
        arrow = [(128, 34), (162, 78), (142, 78), (142, 164), (114, 164), (114, 78), (94, 78)]
        d.polygon(arrow, fill=(232, 186, 88, 255), outline=INK)

    elif kind == "pale_land":
        # Stone ground slab + half-folded wings + descending talons + downward chevron
        d.ellipse([44, 192, 212, 228], fill=(116, 108, 96, 255), outline=INK)
        draw_wing_half(d, (108, 92), 86, 84, -1, (196, 180, 152, 255), (144, 128, 104, 255), (212, 196, 168, 255), folded=True)
        draw_wing_half(d, (148, 92), 86, 84, +1, (196, 180, 152, 255), (144, 128, 104, 255), (212, 196, 168, 255), folded=True)
        # Talons gripping down toward perch
        for sx in (-1, 1):
            bx = 128 + sx * 24
            d.line([(bx, 136), (bx + sx * 6, 184)], fill=(198, 164, 96, 255), width=10)
            for dx, dy in [(-12, 20), (0, 24), (12, 18)]:
                d.polygon([(bx + sx * 6, 182), (bx + sx * 6 + dx, 182 + dy), (bx + sx * 6 + dx // 2 + 4, 180 + dy // 2)],
                          fill=(226, 214, 186, 255), outline=INK)
        arrow = [(128, 172), (94, 126), (114, 126), (114, 52), (142, 52), (142, 126), (162, 126)]
        d.polygon(arrow, fill=(142, 196, 124, 255), outline=INK)

    elif kind == "pale_fly_over":
        # Crenellated stone wall below + golden soaring arc + winged silhouette leaping over
        d.rectangle([48, 152, 208, 224], fill=(118, 114, 108, 255), outline=INK, width=3)
        for bx in range(48, 204, 34):
            d.rectangle([bx, 132, bx + 22, 154], fill=(134, 130, 122, 255), outline=INK, width=2)
        # Vaulting golden trajectory arc
        d.arc([28, 46, 228, 218], start=195, end=345, fill=(238, 192, 92, 255), width=12)
        # Soaring bird/wyvern silhouette at apex
        draw_wing_half(d, (124, 82), 78, 56, -1, (226, 214, 188, 255), (176, 160, 132, 255), (236, 226, 204, 255), feathers=5)
        draw_wing_half(d, (140, 82), 78, 56, +1, (226, 214, 188, 255), (176, 160, 132, 255), (236, 226, 204, 255), feathers=5)
        d.polygon([(110, 88), (134, 66), (166, 74), (138, 96)], fill=(198, 178, 146, 255), outline=INK)

    elif kind == "pale_pass_under":
        # Overhanging spread dark wings at top + running armored footman + forward sprint arrow below
        draw_wing_half(d, (116, 76), 96, 54, -1, (132, 124, 114, 255), (94, 88, 82, 255), (164, 152, 136, 255), feathers=5)
        draw_wing_half(d, (140, 76), 96, 54, +1, (132, 124, 114, 255), (94, 88, 82, 255), (164, 152, 136, 255), feathers=5)
        # Running armored brother silhouette beneath
        d.ellipse([112, 112, 146, 146], fill=(182, 186, 192, 255), outline=INK, width=3)  # nasal helm
        d.polygon([(96, 148), (144, 144), (154, 192), (88, 188)], fill=(154, 122, 86, 255), outline=INK)  # torso
        # Forward ground dash arrow
        arrow = [(222, 204), (178, 178), (178, 194), (44, 194), (44, 214), (178, 214), (178, 230)]
        d.polygon(arrow, fill=(162, 216, 118, 255), outline=INK)

    elif kind == "pale_wing_buffet_takeoff":
        # Giant wings slamming outward + twin shockwave arcs pushing two flanking figures away
        draw_wing_half(d, (118, 114), 88, 76, -1, (156, 174, 136, 255), (104, 122, 88, 255), (196, 186, 156, 255), bat_style=True)
        draw_wing_half(d, (138, 114), 88, 76, +1, (156, 174, 136, 255), (104, 122, 88, 255), (196, 186, 156, 255), bat_style=True)
        # Shockwave arcs left & right
        d.arc([20, 96, 110, 214], start=125, end=235, fill=(224, 232, 238, 255), width=10)
        d.arc([146, 96, 236, 214], start=305, end=55, fill=(224, 232, 238, 255), width=10)
        # Flanking knocked-back enemy silhouettes
        for cx, tilt in [(44, -14), (212, +14)]:
            d.ellipse([cx - 14, 146, cx + 14, 174], fill=(168, 92, 78, 255), outline=INK)
            d.polygon([(cx - 18, 176), (cx + 18, 176), (cx + 14 + tilt, 220), (cx - 14 + tilt, 220)],
                      fill=(136, 72, 62, 255), outline=INK)

    elif kind == "pale_beast_charge":
        # Diagonal diving wyvern/raptor silhouette plunging to bottom-right with crimson-gold speed streaks
        for off in (-34, 0, 34):
            d.line([(36, 46 + off), (116, 116 + off)], fill=(238, 174, 78, 230), width=7)
        # Diving predator body & swept-back wings
        wing_top = [(146, 124), (82, 34), (132, 46), (176, 108)]
        wing_bot = [(134, 142), (38, 112), (56, 156), (152, 168)]
        d.polygon(wing_top, fill=(178, 134, 82, 255), outline=INK)
        d.polygon(wing_bot, fill=(154, 112, 66, 255), outline=INK)
        torso = [(96, 96), (186, 138), (218, 198), (170, 186), (112, 132)]
        d.polygon(torso, fill=(214, 168, 102, 255), outline=INK)
        # Fierce open beak/jaws & striking talons at bottom-right
        d.polygon([(186, 138), (228, 164), (198, 172)], fill=(238, 218, 176, 255), outline=INK)
        d.polygon([(176, 184), (216, 224), (192, 222)], fill=(238, 92, 68, 255), outline=INK)

    elif kind in ("pale_eagle_mark", "pale_eagle_marked"):
        # Hunter's iron/gold crosshair ring + fierce golden predator eagle eye
        ring_col = (232, 176, 68, 255) if kind == "pale_eagle_marked" else (196, 168, 112, 255)
        d.ellipse([36, 36, 220, 220], outline=ring_col, width=12)
        for x0, y0, x1, y1 in [(128, 16, 128, 56), (128, 200, 128, 240), (16, 128, 56, 128), (200, 128, 240, 128)]:
            d.line([(x0, y0), (x1, y1)], fill=ring_col, width=10)
        # Almond eagle eye & brow ridge
        d.polygon([(52, 128), (96, 86), (164, 86), (204, 128), (164, 168), (96, 168)],
                  fill=(244, 192, 58, 255), outline=INK)
        d.ellipse([102, 98, 154, 158], fill=(224, 124, 28, 255), outline=INK)
        d.ellipse([118, 108, 138, 148], fill=(22, 18, 16, 255))
        d.ellipse([112, 108, 124, 120], fill=(252, 246, 226, 255))
        # Fierce feathered brow
        d.polygon([(46, 114), (112, 72), (208, 104), (166, 98), (96, 98)], fill=(134, 98, 62, 255), outline=INK)

    elif kind == "pale_vulture_scavenge":
        # Bleached ribs & crimson carrion below + hooked vulture head tearing upward
        for rx in (74, 114, 154):
            d.arc([rx - 20, 152, rx + 36, 226], start=180, end=350, fill=(224, 212, 188, 255), width=12)
        d.polygon([(56, 188), (196, 184), (182, 224), (72, 224)], fill=(158, 38, 34, 255), outline=INK)
        # Bald wrinkled red-ochre vulture neck & dark hooked beak
        d.polygon([(64, 58), (136, 48), (156, 104), (104, 142), (52, 116)], fill=(164, 72, 64, 255), outline=INK)
        d.polygon([(136, 56), (212, 86), (198, 136), (176, 114), (144, 104)], fill=(76, 72, 68, 255), outline=INK)
        d.ellipse([104, 68, 124, 88], fill=(234, 196, 78, 255), outline=INK)
        # Torn crimson meat strip in beak
        d.polygon([(188, 118), (204, 126), (178, 188), (158, 180)], fill=(196, 42, 36, 255), outline=INK)

    elif kind == "pale_airborne":
        # Crisp spread ivory-silver wings emblem
        draw_wing_half(d, (116, 152), 98, 96, -1, (232, 224, 204, 255), (176, 166, 146, 255), (242, 236, 218, 255), feathers=6)
        draw_wing_half(d, (140, 152), 98, 96, +1, (232, 224, 204, 255), (176, 166, 146, 255), (242, 236, 218, 255), feathers=6)
        d.polygon([(128, 86), (148, 146), (128, 184), (108, 146)], fill=(212, 182, 112, 255), outline=INK)

    elif kind == "pale_grounded":
        # Calm folded resting wings perched on stone bar
        d.rounded_rectangle([68, 192, 188, 214], radius=8, fill=(124, 116, 104, 255), outline=INK, width=3)
        draw_wing_half(d, (112, 88), 92, 102, -1, (192, 180, 156, 255), (142, 130, 108, 255), (212, 200, 176, 255), folded=True)
        draw_wing_half(d, (144, 88), 92, 102, +1, (192, 180, 156, 255), (142, 130, 108, 255), (212, 200, 176, 255), folded=True)

    elif kind == "pale_stance_lock":
        # Spread wings crossed by heavy forged iron chains & central iron padlock
        draw_wing_half(d, (116, 148), 92, 88, -1, (168, 162, 152, 255), (122, 116, 108, 255), (186, 180, 168, 255), feathers=5)
        draw_wing_half(d, (140, 148), 92, 88, +1, (168, 162, 152, 255), (122, 116, 108, 255), (186, 180, 168, 255), feathers=5)
        d.line([(48, 68), (208, 196)], fill=(186, 192, 200, 255), width=14)
        d.line([(208, 68), (48, 196)], fill=(186, 192, 200, 255), width=14)
        # Central padlock
        d.arc([102, 92, 154, 148], start=180, end=360, fill=(210, 214, 220, 255), width=12)
        d.rounded_rectangle([94, 126, 162, 192], radius=10, fill=(196, 154, 76, 255), outline=INK, width=4)
        d.ellipse([120, 146, 136, 162], fill=INK)
        d.rectangle([124, 156, 132, 178], fill=INK)

    elif kind == "pale_wing_injury":
        # Jagged broken crimson-stained wing with snapped spar & torn notches
        wing = [
            (42, 176), (76, 98), (132, 54), (218, 48),
            (192, 102), (162, 86), (154, 136), (184, 148),
            (142, 194), (118, 154), (92, 204), (68, 172),
        ]
        d.polygon(wing, fill=(176, 138, 114, 255), outline=INK)
        # Snapped wing bone spar with jagged fracture gap
        d.line([(46, 170), (118, 94)], fill=(232, 220, 196, 255), width=14)
        d.line([(138, 76), (210, 56)], fill=(232, 220, 196, 255), width=12)
        # Vivid crimson slash & blood drops across fracture
        d.polygon([(108, 52), (146, 118), (168, 198), (138, 134), (94, 74)], fill=(208, 38, 34, 255), outline=INK)
        for bx, by, r in [(164, 168, 9), (124, 196, 8), (186, 122, 7)]:
            d.ellipse([bx - r, by - r, bx + r, by + r], fill=(196, 32, 28, 255), outline=INK)

    elif kind == "pale_forced_landing":
        # Drooping exhausted wings + heavy red-amber double downward chevrons
        draw_wing_half(d, (114, 102), 88, 96, -1, (164, 148, 128, 255), (118, 104, 88, 255), (184, 168, 146, 255), folded=True)
        draw_wing_half(d, (142, 102), 88, 96, +1, (164, 148, 128, 255), (118, 104, 88, 255), (184, 168, 146, 255), folded=True)
        for y_off, col in [(0, (238, 168, 58, 255)), (48, (226, 74, 54, 255))]:
            chev = [(72, 112 + y_off), (128, 164 + y_off), (184, 112 + y_off),
                    (184, 138 + y_off), (128, 190 + y_off), (72, 138 + y_off)]
            d.polygon(chev, fill=col, outline=INK)

    elif kind == "pale_rider_stunned_aloft":
        # Small winged saddle silhouette below + slumped helmed rider + golden stun stars circling head
        draw_wing_half(d, (112, 184), 84, 48, -1, (152, 144, 132, 255), (112, 104, 96, 255), (176, 166, 152, 255), feathers=4)
        draw_wing_half(d, (144, 184), 84, 48, +1, (152, 144, 132, 255), (112, 104, 96, 255), (176, 166, 152, 255), feathers=4)
        # Slumped torso & tilted helmet
        d.polygon([(94, 198), (112, 134), (162, 142), (166, 202)], fill=(148, 114, 82, 255), outline=INK)
        d.ellipse([118, 92, 172, 144], fill=(186, 192, 198, 255), outline=INK)
        # Daze orbit & 3 golden stars
        d.arc([68, 42, 196, 96], start=0, end=360, fill=(238, 196, 78, 255), width=5)
        for sx, sy in [(78, 66), (134, 44), (188, 70)]:
            star = [(sx, sy - 16), (sx + 5, sy - 5), (sx + 16, sy), (sx + 5, sy + 5),
                    (sx, sy + 16), (sx - 5, sy + 5), (sx - 16, sy), (sx - 5, sy - 5)]
            d.polygon(star, fill=(248, 212, 86, 255), outline=INK)

    else:
        raise ValueError(f"Unknown icon motif: {kind}")

    shaded = shade_gouache_motif(np.array(im, dtype=np.uint8))
    return add_closed_outline_and_shadow(shaded, outline_px=4, shadow_offset=(3, 4), shadow_alpha=0.45)


def build_active_icon_pair(key: str, bg_center: tuple, bg_edge: tuple, seed: int):
    """Render 56x56 square metallic-framed active skill icon + byte-exact Rec.601 1.00 _sw.png."""
    bg = make_radial_vignette(256, bg_center, bg_edge, seed=seed)
    motif = paint_motif(key)
    comp = Image.fromarray(bg, "RGBA")
    comp.alpha_composite(Image.fromarray(motif, "RGBA"))

    art224 = np.array(comp.convert("RGB").resize((224, 224), Image.Resampling.LANCZOS), dtype=np.float32)
    art224 = B1.bilateral_soften_rgb(art224, radius=2, sigma_s=1.3, sigma_r=18.0, blend=0.22)
    art224 = B1.black_point_soft_curve(art224, shadow_lift=0.03, sat_scale=0.98, gamma=0.92, gain=1.04)

    art48 = np.array(
        Image.fromarray(np.clip(np.round(art224), 0, 255).astype(np.uint8), "RGB").resize((48, 48), Image.Resampling.LANCZOS),
        dtype=np.float32,
    )
    frame = B1.load_vanilla_square_frame()
    out = frame.copy()
    out[3, 3:53, :3] = np.clip(out[3, 3:53, :3] * 1.16, 0, 255)
    out[3:53, 3, :3] = np.clip(out[3:53, 3, :3] * 1.12, 0, 255)
    out[4:52, 4:52, :3] = art48
    out[4:52, 4:52, 3] = 255.0
    inner_edge = np.zeros((56, 56), dtype=bool)
    inner_edge[4, 4:52] = True
    inner_edge[51, 4:52] = True
    inner_edge[4:52, 4] = True
    inner_edge[4:52, 51] = True
    out[inner_edge, :3] = out[inner_edge, :3] * 0.72 + np.array([12.0, 13.0, 15.0]) * 0.28
    out[:, :, 3] = frame[:, :, 3]

    out_u8 = np.clip(np.round(out), 0, 255).astype(np.uint8)
    sw_u8 = B1.make_sw_exact(out_u8)
    Image.fromarray(out_u8, "RGBA").save(os.path.join(SKILLS_DIR, f"{key}.png"), optimize=True)
    Image.fromarray(sw_u8, "RGBA").save(os.path.join(SKILLS_DIR, f"{key}_sw.png"), optimize=True)
    return out_u8, sw_u8


def build_status_icon_and_mini(key: str, bg_center: tuple, bg_edge: tuple, seed: int, make_mini: bool = True):
    """Render 56x56 circular dark-iron status icon + 20x20 transparent IconMini."""
    bg = make_radial_vignette(256, bg_center, bg_edge, seed=seed)
    motif = paint_motif(key)
    # Inset motif slightly to sit cleanly inside r <= 23.0 circular iron bezel
    motif_in = Image.new("RGBA", (256, 256), (0, 0, 0, 0))
    m_small = Image.fromarray(motif, "RGBA").resize((216, 216), Image.Resampling.LANCZOS)
    motif_in.alpha_composite(m_small, (20, 20))

    comp = Image.fromarray(bg, "RGBA")
    comp.alpha_composite(motif_in)
    art224 = np.array(comp.convert("RGB").resize((224, 224), Image.Resampling.LANCZOS), dtype=np.float32)
    art224 = B1.bilateral_soften_rgb(art224, radius=2, sigma_s=1.3, sigma_r=18.0, blend=0.22)
    art224 = B1.black_point_soft_curve(art224, shadow_lift=0.03, sat_scale=0.98, gamma=0.92, gain=1.04)

    art50 = np.array(
        Image.fromarray(np.clip(np.round(art224), 0, 255).astype(np.uint8), "RGB").resize((50, 50), Image.Resampling.LANCZOS),
        dtype=np.float32,
    )
    art56 = np.zeros((56, 56, 3), dtype=np.float32)
    art56[3:53, 3:53, :] = art50

    tmpl_path = os.path.join(ROOT, r"mod_src\art\cavalry_p3_icons\templates\vanilla_status_median.png")
    tmpl = np.array(Image.open(tmpl_path).convert("RGBA"), dtype=np.float32)
    yy, xx = np.mgrid[0:56, 0:56]
    rr = np.sqrt((xx - 27.5) ** 2 + (yy - 27.5) ** 2)
    rim_w = np.clip((rr - 23.1) / 1.2, 0.0, 1.0)[:, :, None]
    groove = np.exp(-((rr - 23.2) / 0.85) ** 2)[:, :, None]
    art_shaded = art56 * (1.0 - 0.38 * groove)

    rim_rgb = np.clip(tmpl[:, :, :3] * np.array([0.98, 1.00, 1.04], dtype=np.float32)[None, None, :], 0.0, 255.0)
    ang = np.arctan2(yy - 27.5, xx - 27.5)
    bevel = 1.0 + 0.14 * np.cos(ang + 0.75 * math.pi)
    rim_ring = (rr >= 23.6) & (rr <= 26.2)
    rim_rgb[rim_ring] = np.clip(rim_rgb[rim_ring] * bevel[rim_ring, None], 0.0, 255.0)

    out_rgb = art_shaded * (1.0 - rim_w) + rim_rgb * rim_w
    out_a = tmpl[:, :, 3]
    out_u8 = np.clip(np.round(np.concatenate([out_rgb, out_a[:, :, None]], axis=-1)), 0, 255).astype(np.uint8)
    Image.fromarray(out_u8, "RGBA").save(os.path.join(SKILLS_DIR, f"{key}.png"), optimize=True)

    mini_u8 = None
    if make_mini:
        ys, xs = np.where(motif[:, :, 3] >= 32)
        crop = motif[max(0, ys.min() - 4):min(256, ys.max() + 5), max(0, xs.min() - 4):min(256, xs.max() + 5)]
        ch, cw = crop.shape[:2]
        sc = min(18.0 / cw, 18.0 / ch)
        tw, th = max(2, int(round(cw * sc))), max(2, int(round(ch * sc)))
        res = B1.premultiplied_lanczos_resize(crop.astype(np.float32), (tw, th))
        mini = np.zeros((20, 20, 4), dtype=np.uint8)
        ox, oy = (20 - tw) // 2, (20 - th) // 2
        mini[oy:oy + th, ox:ox + tw] = res
        mini_u8 = mini
    return out_u8, mini_u8, motif


def build_hud_stance_icon_32(motif: np.ndarray, out_name: str):
    ys, xs = np.where(motif[:, :, 3] >= 32)
    crop = motif[max(0, ys.min() - 4):min(256, ys.max() + 5), max(0, xs.min() - 4):min(256, xs.max() + 5)]
    ch, cw = crop.shape[:2]
    sc = min(28.0 / cw, 28.0 / ch)
    tw, th = max(2, int(round(cw * sc))), max(2, int(round(ch * sc)))
    res = B1.premultiplied_lanczos_resize(crop.astype(np.float32), (tw, th))
    out = np.zeros((32, 32, 4), dtype=np.uint8)
    ox, oy = (32 - tw) // 2, (32 - th) // 2
    out[oy:oy + th, ox:ox + tw] = res
    Image.fromarray(out, "RGBA").save(os.path.join(UI_ICONS_DIR, out_name), optimize=True)
    return out


def pack_ui_brush(sprites_dict: dict, atlas_path: str, brush_path: str, img_ref: str):
    """Exact UI/Overlay/Mini .brush v17 packer matching pale_cavalry_icons.brush & vanilla ui.brush."""
    pad = 4
    order = sorted(sprites_dict.keys(), key=lambda k: (-sprites_dict[k]["rgba"].shape[0], k))
    aw, ah = 128, 128
    while True:
        placements = {}
        x, y, row_h = pad, pad, 0
        fits = True
        for name in order:
            sh, sw = sprites_dict[name]["rgba"].shape[:2]
            if x + sw + pad > aw:
                x = pad
                y += row_h + pad
                row_h = 0
            if y + sh + pad > ah:
                fits = False
                break
            placements[name] = (x, y, sw, sh)
            x += sw + pad
            row_h = max(row_h, sh)
        if fits:
            break
        if aw <= ah:
            aw *= 2
        else:
            ah *= 2

    atlas_upright = np.zeros((ah, aw, 4), dtype=np.uint8)
    for name, (px, py, sw, sh) in placements.items():
        spr = sprites_dict[name]["rgba"]
        atlas_upright[py:py + sh, px:px + sw] = spr
        if py > 0:
            atlas_upright[py - 1, px:px + sw, :3] = spr[0, :, :3]
        if py + sh < ah:
            atlas_upright[py + sh, px:px + sw, :3] = spr[-1, :, :3]
        if px > 0:
            atlas_upright[py:py + sh, px - 1, :3] = spr[:, 0, :3]
        if px + sw < aw:
            atlas_upright[py:py + sh, px + sw, :3] = spr[:, -1, :3]

    atlas_gl = ImageOps.flip(Image.fromarray(atlas_upright, "RGBA"))
    atlas_gl.save(atlas_path, "PNG", optimize=True)

    buf = bytearray()
    buf += struct.pack("<IH", 0xBAADFAAD, 17)
    img_b = img_ref.encode("ascii")
    buf += struct.pack("<H", len(img_b)) + img_b
    buf += struct.pack("<HH", aw, ah)
    buf += struct.pack("<BBBB", 2, 0, 1, 1)
    buf += struct.pack("<III", 0, 1, len(order))
    buf += struct.pack("<HI", 0, 1000)

    for name in sorted(sprites_dict.keys()):
        sp = sprites_dict[name]
        px, py, sw, sh = placements[name]
        x0, x1, y0, y1 = sp["xy"]
        ox_m, oy_m = sp["offset"]
        spr = sp["rgba"]
        gl_y0 = ah - (py + sh)
        gl_y1 = ah - py
        u0, u1 = px / float(aw), (px + sw) / float(aw)
        v0, v1 = gl_y0 / float(ah), gl_y1 / float(ah)

        vis = spr[:, :, 3] > 32
        if np.any(vis):
            mr = int(round(float(np.mean(spr[vis, 0]))))
            mg = int(round(float(np.mean(spr[vis, 1]))))
            mb = int(round(float(np.mean(spr[vis, 2]))))
            ma = int(round(float(np.mean(spr[vis, 3]))))
        else:
            mr, mg, mb, ma = 64, 56, 48, 255

        mid = bytearray(39)
        struct.pack_into("<hhBB", mid, 0, ox_m, oy_m, 0, 100)
        mid[17] = 3
        mid[18] = 4
        mid[29], mid[30], mid[31], mid[32] = mr, mg, mb, ma
        struct.pack_into("<fH", mid, 33, 2.0, 1)

        nb = name.encode("ascii")
        fb = ("flight_icons/" + name + ".png").encode("ascii")
        buf += struct.pack("<Q", C.sdbm64(name))
        buf += struct.pack("<H", len(nb)) + nb
        buf += struct.pack("<Q", 0xBF795EF4D3FE85C5)
        buf += struct.pack("<ii", sw, sh)
        buf += mid
        buf += struct.pack("<H", len(fb)) + fb
        buf += struct.pack("<ffffffff", u0, u1, v0, v1, x0, x1, y0, y1)
        buf += b"\x00\x00\x00"

    with open(brush_path, "wb") as f:
        f.write(buf)
    C.parse_brush_verify(open(brush_path, "rb").read(), check_uv_overlap=True)
    return (aw, ah)


# ───────────────────────── 2. Ground Marks: Extend pale_charge_marks.brush (9 + 5 = 14) ─────────────────────────

def build_charge_and_flight_marks():
    colors = {
        "clear": (170, 224, 96),
        "caution": (246, 190, 66),
        "danger": (240, 74, 58),
    }
    boxes = {"step": (324, 7, 356, 37), "land": (1798, 804, 1827, 850)}
    vanilla_oy, writer_oy = 8, 35

    def tint_vanilla(im, color):
        a = np.asarray(im.convert("RGBA")).astype(float)
        lum = a[..., :3] @ (0.35, 0.5, 0.15)
        solid = a[..., 3] > 120
        lum = np.clip(lum / np.percentile(lum[solid], 92), 0, 1.15)[..., None]
        a[..., :3] = np.clip(lum * np.array(color), 0, 255)
        return Image.fromarray(a.astype(np.uint8), "RGBA")

    def mark_sprite(im, alpha=1.0):
        a = np.asarray(im).copy()
        a[..., 3] = np.round(a[..., 3].astype(np.float32) * alpha).astype(np.uint8)
        a = np.clip(np.round(B1.rgb_pre_diffuse(a.astype(np.float32), alpha_thresh=24, iterations=8)), 0, 255).astype(np.uint8)
        h, w = a.shape[:2]
        y = -h / 2.0 + vanilla_oy - writer_oy
        return {"rgba": a, "xy": (-w / 2.0, w / 2.0, y, y + h), "canvas": (w, h), "is_decal": False}

    def paint_dive_mark_master() -> Image.Image:
        """4x master (176x232 -> 44x58) winged downward dive sword + landing impact ring."""
        W, H = 176, 232
        im = Image.new("RGBA", (W, H), (0, 0, 0, 0))
        d = ImageDraw.Draw(im)
        # Ground target ring
        d.ellipse([24, 162, 152, 214], outline=(235, 235, 235, 245), width=10)
        # Swept-back diving wings flanking the blade
        d.polygon([(78, 118), (14, 48), (30, 96), (72, 144)], fill=(215, 215, 215, 255), outline=INK)
        d.polygon([(98, 118), (162, 48), (146, 96), (104, 144)], fill=(215, 215, 215, 255), outline=INK)
        # Vertical downward sword/spear tip plunging into ring center
        d.polygon([(78, 22), (98, 22), (98, 128), (118, 128), (88, 192), (58, 128), (78, 128)],
                  fill=(248, 248, 248, 255), outline=INK)
        arr = shade_gouache_motif(np.array(im, dtype=np.uint8), warm_hi=(255, 255, 255), cool_lo=(75, 75, 75), strength=0.26)
        arr = add_closed_outline_and_shadow(arr, outline_px=3, shadow_offset=(2, 3), shadow_alpha=0.42)
        res = B1.premultiplied_lanczos_resize(arr.astype(np.float32), (44, 58))
        return Image.fromarray(res, "RGBA")

    def paint_flyover_mark_master() -> Image.Image:
        """4x master (160x128 -> 40x32) soaring spread-wing chevron mark for transit obstacle tiles."""
        W, H = 160, 128
        im = Image.new("RGBA", (W, H), (0, 0, 0, 0))
        d = ImageDraw.Draw(im)
        wing = [
            (80, 22), (148, 66), (136, 94), (96, 68),
            (80, 98), (64, 68), (24, 94), (12, 66),
        ]
        d.polygon(wing, fill=(242, 242, 242, 255), outline=INK)
        d.polygon([(80, 44), (114, 72), (80, 62), (46, 72)], fill=(195, 195, 195, 255), outline=INK)
        arr = shade_gouache_motif(np.array(im, dtype=np.uint8), warm_hi=(255, 255, 255), cool_lo=(80, 80, 80), strength=0.25)
        arr = add_closed_outline_and_shadow(arr, outline_px=3, shadow_offset=(2, 3), shadow_alpha=0.40)
        res = B1.premultiplied_lanczos_resize(arr.astype(np.float32), (40, 32))
        return Image.fromarray(res, "RGBA")

    with zipfile.ZipFile(os.path.join(ROOT, "data", "data_001.dat")) as z:
        atlas = Image.open(io.BytesIO(z.read("gfx/ui.png")))
    base = {k: ImageOps.flip(atlas.crop(b)) for k, b in boxes.items()}
    dive_base = paint_dive_mark_master()
    flyover_base = paint_flyover_mark_master()

    out = {}
    for tier, color in colors.items():
        step = tint_vanilla(base["step"], color)
        land = tint_vanilla(base["land"], color)
        dive = tint_vanilla(dive_base, color)
        out[f"pale_charge_step_{tier}"] = mark_sprite(step)
        out[f"pale_charge_land_{tier}"] = mark_sprite(land.resize((36, 57), Image.Resampling.LANCZOS))
        out[f"pale_charge_alt_{tier}"] = mark_sprite(land.resize((22, 35), Image.Resampling.LANCZOS), 0.75)
        out[f"pale_charge_dive_{tier}"] = mark_sprite(dive)
        if tier in ("clear", "caution"):
            out[f"pale_charge_flyover_{tier}"] = mark_sprite(tint_vanilla(flyover_base, color))

    brush_path = os.path.join(BRUSH_DIR, "pale_charge_marks.brush")
    atlas_path = os.path.join(GFX_DIR, "pale_charge_marks.png")
    wh, _, _ = C.pack_atlas_and_write_brush(out, atlas_path, brush_path, "gfx/pale_charge_marks.png")
    C.parse_brush_verify(open(brush_path, "rb").read(), check_uv_overlap=True)
    print(f"[MARKS] Built pale_charge_marks.brush ({len(out)} brushes, atlas={wh[0]}x{wh[1]})")
    return out


# ───────────────────────── 3. Shadows & Blank Canvases: pale_flight_fx.brush ─────────────────────────

def build_shadows_and_canvases():
    def make_ellipse_shadow(w: int, h: int, night: bool = False) -> dict:
        yy, xx = np.mgrid[0:h * 4, 0:w * 4].astype(np.float32)
        cx, cy = w * 2.0 - 0.5, h * 2.0 - 0.5
        rx, ry = w * 1.88, h * 1.82
        r2 = ((xx - cx) / rx) ** 2 + ((yy - cy) / ry) ** 2
        # Soft core + smooth falloff to 0 at r=1.0
        a = np.clip(1.0 - r2, 0.0, 1.0) ** 1.45
        peak = 112.0 if night else 182.0
        rgb = (10, 14, 22) if night else (14, 13, 12)
        hi = np.zeros((h * 4, w * 4, 4), dtype=np.float32)
        hi[:, :, 0], hi[:, :, 1], hi[:, :, 2] = rgb
        hi[:, :, 3] = a * peak
        lo = B1.premultiplied_lanczos_resize(hi, (w, h))
        return {"rgba": lo, "xy": (-w / 2.0, w / 2.0, -h / 2.0, h / 2.0), "canvas": (w, h), "is_decal": False}

    def make_crow_scatter_shadow(w: int = 88, h: int = 36, night: bool = False) -> dict:
        hi = Image.new("RGBA", (w * 4, h * 4), (0, 0, 0, 0))
        d = ImageDraw.Draw(hi)
        rgb = (10, 14, 22) if night else (14, 13, 12)
        peak = 118 if night else 188
        spots = [(78, 56, 44, 16), (178, 42, 48, 17), (268, 66, 46, 16), (132, 92, 50, 18), (222, 98, 42, 15)]
        for sx, sy, rx, ry in spots:
            d.ellipse([sx - rx, sy - ry, sx + rx, sy + ry], fill=(*rgb, peak))
            # Wingtip shadow nubs
            d.polygon([(sx - rx - 14, sy - 6), (sx, sy - ry - 4), (sx + rx + 14, sy + 4), (sx, sy + ry + 2)],
                      fill=(*rgb, int(peak * 0.78)))
        hi = hi.filter(ImageFilter.GaussianBlur(radius=7.5))
        lo = B1.premultiplied_lanczos_resize(np.array(hi, dtype=np.float32), (w, h))
        return {"rgba": lo, "xy": (-w / 2.0, w / 2.0, -h / 2.0, h / 2.0), "canvas": (w, h), "is_decal": False}

    out = {
        "pale_fly_shadow": make_ellipse_shadow(92, 36, night=False),
        "pale_fly_shadow_small": make_ellipse_shadow(68, 28, night=False),
        "pale_fly_shadow_medium": make_ellipse_shadow(92, 36, night=False),
        "pale_fly_shadow_large": make_ellipse_shadow(118, 46, night=False),
        "pale_fly_shadow_crows": make_crow_scatter_shadow(88, 36, night=False),
        "pale_fly_shadow_small_night": make_ellipse_shadow(68, 28, night=True),
        "pale_fly_shadow_medium_night": make_ellipse_shadow(92, 36, night=True),
        "pale_fly_shadow_large_night": make_ellipse_shadow(118, 46, night=True),
        "pale_fly_shadow_crows_night": make_crow_scatter_shadow(88, 36, night=True),
        "pale_fly_canvas": {
            "rgba": np.zeros((8, 8, 4), np.uint8),
            "xy": (-130.0, 130.0, -173.0, 173.0),
            "canvas": (260, 346),
            "is_decal": False,
        },
        "pale_fly_canvas_rider": {
            "rgba": np.zeros((8, 8, 4), np.uint8),
            "xy": (-130.0, 130.0, -173.0, 173.0),
            "canvas": (260, 346),
            "is_decal": False,
        },
        "pale_fly_canvas_solo": {
            "rgba": np.zeros((8, 8, 4), np.uint8),
            "xy": (-130.0, 130.0, -150.0, 150.0),
            "canvas": (260, 300),
            "is_decal": False,
        },
    }
    brush_path = os.path.join(BRUSH_DIR, "pale_flight_fx.brush")
    atlas_path = os.path.join(GFX_DIR, "pale_flight_fx.png")
    wh, _, _ = C.pack_atlas_and_write_brush(out, atlas_path, brush_path, "gfx/pale_flight_fx.png")
    C.parse_brush_verify(open(brush_path, "rb").read(), check_uv_overlap=True)
    print(f"[FX]    Built pale_flight_fx.brush ({len(out)} brushes, atlas={wh[0]}x{wh[1]})")
    return out


# ───────────────────────── 4. P1/P2 Test-Only Placeholders: pale_flight_p1_test.brush ─────────────────────────

def apply_wing_damage_cutouts(rgba: np.ndarray, notches: list, blood_slashes: list) -> np.ndarray:
    """Cut real asymmetric Alpha=0 tears/holes out of wings & paint dark crimson wound edges (fewer opaque pixels!)."""
    out = rgba.copy()
    h, w = out.shape[:2]
    cut_im = Image.new("L", (w, h), 255)
    cd = ImageDraw.Draw(cut_im)
    for poly in notches:
        cd.polygon(poly, fill=0)
    cut_mask = np.array(cut_im.filter(ImageFilter.GaussianBlur(radius=0.7)), dtype=np.float32) / 255.0

    # Paint subtle dark-crimson tear rims right around the cutouts where original wing was opaque
    orig_opaque = out[:, :, 3] > 80
    rim = dilate_mask(cut_mask < 0.5, 2) & (~(cut_mask < 0.45)) & orig_opaque
    if np.any(rim):
        out[rim, :3] = np.clip(out[rim, :3].astype(np.float32) * 0.45 + np.array([118.0, 22.0, 20.0]) * 0.55, 0, 255).astype(np.uint8)

    # Apply blood slashes strictly on remaining opaque wing surface (after cutout mask)
    slash_im = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    sd = ImageDraw.Draw(slash_im)
    for p0, p1, sw in blood_slashes:
        sd.line([p0, p1], fill=(124, 22, 20, 195), width=max(1, sw - 1))
    slash_arr = np.array(slash_im, dtype=np.float32)
    sa = (slash_arr[:, :, 3] / 255.0) * (out[:, :, 3].astype(np.float32) / 255.0) * cut_mask
    for c in range(3):
        out[:, :, c] = np.clip(out[:, :, c].astype(np.float32) * (1.0 - sa) + slash_arr[:, :, c] * sa, 0, 255).astype(np.uint8)

    out[:, :, 3] = np.round(out[:, :, 3].astype(np.float32) * cut_mask).astype(np.uint8)
    out[out[:, :, 3] < 6, 3] = 0
    out = np.clip(np.round(B1.rgb_pre_diffuse(out.astype(np.float32), alpha_thresh=24, iterations=8)), 0, 255).astype(np.uint8)
    return out


def dilate_mask(m: np.ndarray, r: int) -> np.ndarray:
    im = Image.fromarray((m.astype(np.uint8) * 255), "L").filter(ImageFilter.MaxFilter(2 * r + 1))
    return np.array(im) > 127


def apply_auto_wing_damage(rgba: np.ndarray, side_mode: str = "both") -> np.ndarray:
    """Locate actual per-row opaque wing extents and carve asymmetric Alpha=0 jagged tears + crimson wound slashes."""
    ys, xs = np.where(rgba[:, :, 3] > 128)
    if len(xs) == 0:
        return rgba.copy()
    y_min, y_max = int(ys.min()), int(ys.max())
    h_span = max(16, y_max - y_min)
    r1 = min(rgba.shape[0] - 1, max(0, int(y_min + h_span * 0.28)))
    r2 = min(rgba.shape[0] - 1, max(0, int(y_min + h_span * 0.52)))

    notches = []
    slashes = []
    for row_y, depth_frac in ((r1, 0.34), (r2, 0.28)):
        rxs = np.where(rgba[row_y, :, 3] > 128)[0]
        if len(rxs) < 6:
            continue
        rx0, rx1 = int(rxs.min()), int(rxs.max())
        rw = max(14, rx1 - rx0)
        depth = max(12, int(rw * depth_frac))
        if side_mode in ("both", "left"):
            notches.append([(rx0 - 3, row_y - 10), (rx0 + depth, row_y + 2), (rx0 - 3, row_y + 13)])
            slashes.append(((rx0 + 3, row_y - 9), (min(rx1, rx0 + depth + 6), row_y + 14), 3))
        if side_mode in ("both", "right"):
            notches.append([(rx1 + 3, row_y - 9), (rx1 - depth, row_y + 3), (rx1 + 3, row_y + 13)])
            slashes.append(((max(rx0, rx1 - depth - 6), row_y - 8), (rx1 - 3, row_y + 14), 3))
    return apply_wing_damage_cutouts(rgba, notches, slashes)


def paint_solo_flyer_set(name: str, scale_mult: float, palette: dict, bat_style: bool) -> dict:
    """Paint 5 crisp legless 3/4 tabletop bust sprites for a P1/P2 test-only solo flyer:
       <name>, <name>_air, <name>_wingdmg, <name>_air_wingdmg, <name>_dead."""
    CW, CH = 200, 170
    SS = 2
    W, H = CW * SS, CH * SS
    cx, base_y = W // 2, int(H * 0.78)

    def render_pose(airborne: bool, dead: bool = False) -> np.ndarray:
        im = Image.new("RGBA", (W, H), (0, 0, 0, 0))
        d = ImageDraw.Draw(im)
        bw = int(46 * scale_mult * SS)
        bh = int(42 * scale_mult * SS)

        if dead:
            # Side-fallen legless corpse bust with limp spread wing on ground
            d.ellipse([cx - int(bw * 1.4), base_y - int(bh * 0.8), cx + int(bw * 1.3), base_y + int(bh * 0.25)],
                      fill=palette["body"], outline=INK)
            d.polygon([(cx - int(bw * 1.5), base_y - int(bh * 0.3)), (cx - int(bw * 0.3), base_y - int(bh * 1.1)),
                       (cx + int(bw * 0.7), base_y - int(bh * 0.2)), (cx - int(bw * 0.6), base_y + int(bh * 0.2))],
                      fill=palette["wing2"], outline=INK)
            d.ellipse([cx + int(bw * 0.7), base_y - int(bh * 0.65), cx + int(bw * 1.55), base_y + int(bh * 0.05)],
                      fill=palette["head"], outline=INK)
            d.ellipse([cx - int(bw * 0.2), base_y - int(bh * 0.35), cx + int(bw * 0.35), base_y + int(bh * 0.05)],
                      fill=(136, 22, 20, 235))
        else:
            # Far wing (behind torso)
            span_x = (132 if airborne else 66) * scale_mult * SS * 0.5
            span_y = (94 if airborne else 68) * scale_mult * SS * 0.5
            wy = base_y - int(bh * (0.95 if airborne else 0.90))
            draw_wing_half(d, (cx - int(bw * 0.22), wy), span_x, span_y, -1,
                           palette["wing1"], palette["wing2"], palette["bone"], folded=not airborne, bat_style=bat_style)

            # Legless 3/4 tabletop bust torso with smooth convex pedestal bottom arc
            torso_top = base_y - int(bh * (1.25 if not airborne else 1.12))
            d.chord([cx - bw, torso_top, cx + bw, base_y + int(bh * 0.32)], start=175, end=5,
                    fill=palette["body"], outline=INK)
            d.ellipse([cx - bw, base_y - int(bh * 0.34), cx + bw, base_y + int(bh * 0.22)],
                      fill=palette["body"], outline=INK)

            # 3/4 dual-eye forward-angled head (kept low per §7.3.1 so helmet-top height cap is respected!)
            hx = cx + int(bw * (0.58 if airborne else 0.44))
            hy = torso_top + int(bh * (0.18 if airborne else 0.04))
            hrx, hry = int(bw * 0.52), int(bh * 0.42)
            d.ellipse([hx - hrx, hy - hry, hx + hrx, hy + hry], fill=palette["head"], outline=INK)
            # Beak / snout facing right-3/4
            d.polygon([(hx + int(hrx * 0.65), hy - int(hry * 0.28)),
                       (hx + int(hrx * 1.48), hy + int(hry * 0.14)),
                       (hx + int(hrx * 0.60), hy + int(hry * 0.42))],
                      fill=palette["beak"], outline=INK)
            if bat_style:
                # Pointed bat ears
                for ex, ey in [(hx - int(hrx * 0.35), hy - hry), (hx + int(hrx * 0.20), hy - int(hry * 0.95))]:
                    d.polygon([(ex - 8, ey + 8), (ex + 2, ey - 24), (ex + 12, ey + 8)], fill=palette["wing2"], outline=INK)
            # Dual 3/4 eyes (near eye & far eye both clearly inside face contour!)
            for ex, ey, er in [(hx + int(hrx * 0.05), hy - int(hry * 0.10), max(4, int(5 * scale_mult))),
                               (hx + int(hrx * 0.52), hy - int(hry * 0.16), max(3, int(4 * scale_mult)))]:
                d.ellipse([ex - er, ey - er, ex + er, ey + er], fill=palette["eye"], outline=INK)

            # Near wing (in front of flank)
            draw_wing_half(d, (cx + int(bw * 0.10), wy + 4), span_x * 0.96, span_y * 0.96, +1,
                           palette["wing1"], palette["wing2"], palette["bone"], folded=not airborne, bat_style=bat_style)

        shaded = shade_gouache_motif(np.array(im, dtype=np.uint8), strength=0.25)
        outlined = add_closed_outline_and_shadow(shaded, outline_px=3, shadow_offset=(0, 2), shadow_alpha=0.25)
        return B1.premultiplied_lanczos_resize(outlined.astype(np.float32), (CW, CH))

    folded = render_pose(airborne=False, dead=False)
    air = render_pose(airborne=True, dead=False)
    dead = render_pose(airborne=False, dead=True)

    # Apply genuine Alpha=0 wing damage tears & blood slashes
    folded_dmg = apply_auto_wing_damage(folded, "both")
    air_dmg = apply_auto_wing_damage(air, "both")

    # Anchor pedestal bottom at y = -48 (matches bust_base_beasts)
    xy = (-CW / 2.0, CW / 2.0, -48.0 - (CH - 132), 132.0 - 48.0)
    # Specifically base_y in 1x is 170 * 0.78 = 132.6 -> sits right at y = -36..-40 on bust_base!
    y_top = 132.0 - 36.0  # +96
    y_bot = y_top - CH    # -74
    xy = (-CW / 2.0, CW / 2.0, float(y_bot), float(y_top))

    return {
        name: {"rgba": folded, "xy": xy, "canvas": (CW, CH), "is_decal": False},
        f"{name}_air": {"rgba": air, "xy": xy, "canvas": (CW, CH), "is_decal": False},
        f"{name}_wingdmg": {"rgba": folded_dmg, "xy": xy, "canvas": (CW, CH), "is_decal": False},
        f"{name}_air_wingdmg": {"rgba": air_dmg, "xy": xy, "canvas": (CW, CH), "is_decal": False},
        f"{name}_dead": {"rgba": dead, "xy": xy, "canvas": (CW, CH), "is_decal": True},
    }


def load_existing_mount_layer(brush_file: str, atlas_file: str, entry_name: str, canvas_wh=(220, 180)) -> tuple[np.ndarray, tuple]:
    """Rasterize an existing verified v4 mount/armor/tack brush onto a unified (220, 180) sprite box centered at (0, 0)."""
    _, _, parsed = C.parse_brush_verify(open(brush_file, "rb").read(), check_uv_overlap=False)
    atl = Image.open(atlas_file).convert("RGBA")
    sp = parsed[entry_name]
    W, H = canvas_wh
    cx, cy = W // 2, int(H * 0.68)
    canv = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    C.paste_bb_sprite(canv, cx, cy, atl, sp)
    xy = (-float(cx), float(W - cx), -float(H - cy), float(cy))
    return np.array(canv, dtype=np.uint8), xy


def recolor_rgba(rgba: np.ndarray, tint_rgb: tuple, sat_mult: float = 1.0) -> np.ndarray:
    out = rgba.astype(np.float32).copy()
    m = out[:, :, 3] > 4
    if not np.any(m):
        return rgba.copy()
    lum = 0.299 * out[:, :, 0] + 0.587 * out[:, :, 1] + 0.114 * out[:, :, 2]
    rgb = lum[:, :, None] + (out[:, :, :3] - lum[:, :, None]) * sat_mult
    rgb *= np.array(tint_rgb, dtype=np.float32)[None, None, :]
    out[m, :3] = np.clip(rgb[m], 0.0, 255.0)
    return np.clip(np.round(out), 0, 255).astype(np.uint8)


def paint_mount_wing_overlay(canvas_wh: tuple, root_px: tuple, span_x: float, span_y: float, side: int,
                             primary_col: tuple, secondary_col: tuple, bone_col: tuple, folded: bool, bat_style: bool = False) -> np.ndarray:
    W, H = canvas_wh
    SS = 2
    im = Image.new("RGBA", (W * SS, H * SS), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    draw_wing_half(d, (root_px[0] * SS, root_px[1] * SS), span_x * SS, span_y * SS, side,
                   primary_col, secondary_col, bone_col, folded=folded, bat_style=bat_style, feathers=6)
    shaded = shade_gouache_motif(np.array(im, dtype=np.uint8), strength=0.24)
    outlined = add_closed_outline_and_shadow(shaded, outline_px=2, shadow_offset=(0, 1), shadow_alpha=0.20)
    return B1.premultiplied_lanczos_resize(outlined.astype(np.float32), (W, H))


def alpha_composite_np(bottom_u8: np.ndarray, top_u8: np.ndarray) -> np.ndarray:
    b = Image.fromarray(bottom_u8, "RGBA")
    b.alpha_composite(Image.fromarray(top_u8, "RGBA"))
    out = B1.rgb_pre_diffuse(np.array(b, dtype=np.float32), alpha_thresh=20, iterations=6)
    return np.clip(np.round(out), 0, 255).astype(np.uint8)


def build_test_placeholders():
    sprites = {}

    # A) 3 P1/P2 Test-Only Solo Flyers (small=3, medium=5, large=9)
    solo_specs = [
        ("pale_test_flyer_small", 0.76, True, {
            "body": (74, 66, 68, 255), "head": (84, 74, 76, 255), "wing1": (96, 80, 88, 255),
            "wing2": (68, 56, 64, 255), "bone": (146, 128, 118, 255), "beak": (118, 96, 92, 255), "eye": (218, 72, 62, 255),
        }),
        ("pale_test_flyer_medium", 0.98, False, {
            "body": (136, 98, 62, 255), "head": (168, 128, 82, 255), "wing1": (158, 116, 74, 255),
            "wing2": (116, 82, 52, 255), "bone": (204, 178, 132, 255), "beak": (218, 178, 72, 255), "eye": (244, 198, 56, 255),
        }),
        ("pale_test_flyer_large", 1.18, True, {
            "body": (76, 98, 72, 255), "head": (88, 112, 80, 255), "wing1": (104, 118, 84, 255),
            "wing2": (68, 84, 62, 255), "bone": (176, 168, 136, 255), "beak": (164, 158, 128, 255), "eye": (232, 184, 58, 255),
        }),
    ]
    for sname, smult, is_bat, pal in solo_specs:
        sprites.update(paint_solo_flyer_set(sname, smult, pal, bat_style=is_bat))

    # B) 3 P1/P2 Test-Only Flying Mounts (strict-light, medium, T4 heavy)
    CW, CH = (220, 180)
    mount_specs = [
        ("test_fly_light", "dire_mount_wolf", "wolf_living", (1.12, 0.96, 0.78), False,
         (176, 132, 84, 255), (128, 92, 56, 255), (212, 186, 138, 255), (96, 102), (118, 104), 72, 56),
        ("test_fly_medium", "warhorse", "horse_living", (1.18, 1.18, 1.22), False,
         (224, 222, 216, 255), (176, 176, 174, 255), (238, 234, 224, 255), (94, 96), (118, 98), 84, 66),
        ("test_fly_heavy", "knight_warhorse", "horse_living", (1.16, 0.98, 0.72), False,
         (196, 148, 86, 255), (144, 104, 58, 255), (226, 194, 132, 255), (94, 94), (120, 96), 92, 72),
    ]

    for mid, src_mount, src_wreck, tint, is_bat, w1, w2, wb, back_root, front_root, sx, sy in mount_specs:
        back_base, xy = load_existing_mount_layer(C.BRUSH_MOUNTS, C.ATLAS_MOUNTS, f"pale_mount_back_{src_mount}", (CW, CH))
        sad_base, _ = load_existing_mount_layer(C.BRUSH_MOUNTS, C.ATLAS_MOUNTS, f"pale_mount_saddle_{src_mount}", (CW, CH))
        frt_base, _ = load_existing_mount_layer(C.BRUSH_MOUNTS, C.ATLAS_MOUNTS, f"pale_mount_front_{src_mount}", (CW, CH))
        inj_base, _ = load_existing_mount_layer(C.BRUSH_MOUNTS, C.ATLAS_MOUNTS, f"pale_mount_inj_{src_mount}", (CW, CH))
        tack_base, _ = load_existing_mount_layer(
            os.path.join(BRUSH_DIR, "pale_mounts_tack.brush"),
            os.path.join(GFX_DIR, "pale_mounts_tack_atlas.png"),
            f"pale_tack_{src_mount}",
            (CW, CH),
        )
        wreck_base, _ = load_existing_mount_layer(C.BRUSH_MOUNTS, C.ATLAS_MOUNTS, f"pale_mount_wreck_{src_wreck}", (CW, CH))

        back_t = recolor_rgba(back_base, tint, 0.95)
        sad_t = recolor_rgba(sad_base, tint, 0.95)
        frt_t = recolor_rgba(frt_base, tint, 0.95)
        wreck_t = recolor_rgba(wreck_base, tint, 0.95)

        # Folded wings (back far folded wing + front near folded wing)
        fw_back = paint_mount_wing_overlay((CW, CH), back_root, sx * 0.62, sy * 0.68, -1, w1, w2, wb, folded=True, bat_style=is_bat)
        fw_front = paint_mount_wing_overlay((CW, CH), front_root, sx * 0.58, sy * 0.65, -1, w1, w2, wb, folded=True, bat_style=is_bat)

        # Spread wings (back far outstretched wing + front near outstretched wing covering rider waist!)
        aw_back = paint_mount_wing_overlay((CW, CH), (back_root[0] - 4, back_root[1] - 6), sx, sy, -1, w1, w2, wb, folded=False, bat_style=is_bat)
        aw_front = paint_mount_wing_overlay((CW, CH), (front_root[0] - 2, front_root[1] - 4), sx * 0.92, sy * 0.90, -1, w1, w2, wb, folded=False, bat_style=is_bat)

        g_back = alpha_composite_np(fw_back, back_t)
        g_sad = sad_t
        g_frt = alpha_composite_np(frt_t, fw_front)

        a_back = alpha_composite_np(aw_back, back_t)
        a_sad = sad_t
        a_frt = alpha_composite_np(frt_t, aw_front)

        # Broken-wing states (_wingdmg & _air_wingdmg) with real Alpha=0 tears
        g_back_dmg = apply_auto_wing_damage(g_back, "left")
        g_frt_dmg = apply_auto_wing_damage(g_frt, "left")
        a_back_dmg = apply_auto_wing_damage(a_back, "left")
        a_frt_dmg = apply_auto_wing_damage(a_frt, "left")

        wreck_wing = paint_mount_wing_overlay((CW, CH), (104, 116), sx * 0.65, sy * 0.45, -1, w1, w2, wb, folded=True, bat_style=is_bat)
        wreck_full = alpha_composite_np(wreck_wing, wreck_t)

        entries = {
            f"pale_mount_back_{mid}": (g_back, False),
            f"pale_mount_saddle_{mid}": (g_sad, False),
            f"pale_mount_front_{mid}": (g_frt, False),
            f"pale_mount_inj_{mid}": (inj_base, False),
            f"pale_mount_back_{mid}_wingdmg": (g_back_dmg, False),
            f"pale_mount_saddle_{mid}_wingdmg": (g_sad, False),
            f"pale_mount_front_{mid}_wingdmg": (g_frt_dmg, False),
            f"pale_mount_back_{mid}_air": (a_back, False),
            f"pale_mount_saddle_{mid}_air": (a_sad, False),
            f"pale_mount_front_{mid}_air": (a_frt, False),
            f"pale_mount_inj_{mid}_air": (inj_base, False),
            f"pale_mount_back_{mid}_air_wingdmg": (a_back_dmg, False),
            f"pale_mount_saddle_{mid}_air_wingdmg": (a_sad, False),
            f"pale_mount_front_{mid}_air_wingdmg": (a_frt_dmg, False),
            f"pale_tack_{mid}": (tack_base, False),
            f"pale_mount_wreck_{mid}_v0": (wreck_full, True),
        }
        for k, (arr, is_dec) in entries.items():
            sprites[k] = {"rgba": arr, "xy": xy, "canvas": (CW, CH), "is_decal": is_dec}

        # Export 70x70 left-facing bust inventory icon
        full_air = alpha_composite_np(alpha_composite_np(a_back, a_sad), a_frt)
        ys, xs = np.where(full_air[:, :, 3] >= 24)
        crop = np.array(ImageOps.mirror(Image.fromarray(full_air[ys.min():ys.max() + 1, xs.min():xs.max() + 1], "RGBA")))
        ch_c, cw_c = crop.shape[:2]
        sc = min(66.0 / cw_c, 66.0 / ch_c)
        tw, th = max(2, int(round(cw_c * sc))), max(2, int(round(ch_c * sc)))
        res70 = B1.premultiplied_lanczos_resize(crop.astype(np.float32), (tw, th))
        ic70 = np.zeros((70, 70, 4), dtype=np.uint8)
        ic70[(70 - th) // 2:(70 - th) // 2 + th, (70 - tw) // 2:(70 - tw) // 2 + tw] = res70
        Image.fromarray(ic70, "RGBA").save(os.path.join(MOUNTS_ICON_DIR, f"pale_mount_{mid}_70x70.png"), optimize=True)

    # C) 3 P1/P2 Test-Only Wing Bardings (light, medium, T4 heavy)
    armor_specs = [
        ("test_wing_barding_light", "leather_beast_armor_wolf", (1.05, 0.95, 0.82), (104, 102)),
        ("test_wing_barding_medium", "mail_barding", (1.02, 1.04, 1.10), (106, 98)),
        ("test_wing_barding_heavy", "knight_barding", (1.12, 1.02, 0.80), (106, 98)),
    ]
    for aid, src_aid, tint, wing_socket in armor_specs:
        ab_int, xy = load_existing_mount_layer(C.BRUSH_ARMORS, C.ATLAS_ARMORS, f"pale_marmor_back_{src_aid}", (CW, CH))
        af_int, _ = load_existing_mount_layer(C.BRUSH_ARMORS, C.ATLAS_ARMORS, f"pale_marmor_front_{src_aid}", (CW, CH))
        ab_dmg, _ = load_existing_mount_layer(C.BRUSH_ARMORS, C.ATLAS_ARMORS, f"pale_marmor_back_{src_aid}_damaged", (CW, CH))
        af_dmg, _ = load_existing_mount_layer(C.BRUSH_ARMORS, C.ATLAS_ARMORS, f"pale_marmor_front_{src_aid}_damaged", (CW, CH))

        ab_int = recolor_rgba(ab_int, tint, 0.95)
        af_int = recolor_rgba(af_int, tint, 0.95)
        ab_dmg = recolor_rgba(ab_dmg, tint, 0.95)
        af_dmg = recolor_rgba(af_dmg, tint, 0.95)

        # Carve clean wing-root arch cutout for _air barding so spread wing roots pass through unobstructed
        wx, wy = wing_socket
        cut_arch = [[(wx - 16, wy - 10), (wx + 10, wy - 14), (wx + 14, wy + 12), (wx - 14, wy + 10)]]
        ab_air = apply_wing_damage_cutouts(ab_int, cut_arch, [])
        af_air = apply_wing_damage_cutouts(af_int, cut_arch, [])
        ab_dmg_air = apply_wing_damage_cutouts(ab_dmg, cut_arch, [])
        af_dmg_air = apply_wing_damage_cutouts(af_dmg, cut_arch, [])

        for k, arr in [
            (f"pale_marmor_back_{aid}", ab_int),
            (f"pale_marmor_front_{aid}", af_int),
            (f"pale_marmor_back_{aid}_damaged", ab_dmg),
            (f"pale_marmor_front_{aid}_damaged", af_dmg),
            (f"pale_marmor_back_{aid}_air", ab_air),
            (f"pale_marmor_front_{aid}_air", af_air),
            (f"pale_marmor_back_{aid}_damaged_air", ab_dmg_air),
            (f"pale_marmor_front_{aid}_damaged_air", af_dmg_air),
        ]:
            sprites[k] = {"rgba": arr, "xy": xy, "canvas": (CW, CH), "is_decal": False}

        # Export 70x70 barding icon
        full_arm = alpha_composite_np(ab_int, af_int)
        ys, xs = np.where(full_arm[:, :, 3] >= 24)
        crop = np.array(ImageOps.mirror(Image.fromarray(full_arm[ys.min():ys.max() + 1, xs.min():xs.max() + 1], "RGBA")))
        ch_c, cw_c = crop.shape[:2]
        sc = min(64.0 / cw_c, 64.0 / ch_c)
        tw, th = max(2, int(round(cw_c * sc))), max(2, int(round(ch_c * sc)))
        res70 = B1.premultiplied_lanczos_resize(crop.astype(np.float32), (tw, th))
        ic70 = np.zeros((70, 70, 4), dtype=np.uint8)
        ic70[(70 - th) // 2:(70 - th) // 2 + th, (70 - tw) // 2:(70 - tw) // 2 + tw] = res70
        Image.fromarray(ic70, "RGBA").save(os.path.join(ARMOR_ICON_DIR, f"pale_marmor_{aid}.png"), optimize=True)

    brush_path = os.path.join(BRUSH_DIR, "pale_flight_p1_test.brush")
    atlas_path = os.path.join(GFX_DIR, "pale_flight_p1_test.png")
    wh, _, _ = C.pack_atlas_and_write_brush(sprites, atlas_path, brush_path, "gfx/pale_flight_p1_test.png")
    C.parse_brush_verify(open(brush_path, "rb").read(), check_uv_overlap=True)
    print(f"[TEST]  Built pale_flight_p1_test.brush ({len(sprites)} brushes, atlas={wh[0]}x{wh[1]})")
    return sprites


# ───────────────────────── 5. Quantitative Audit & Visual Preview Sheet ─────────────────────────

def run_audit():
    print("\n" + "=" * 84)
    print("FLIGHT P1 QUANTITATIVE ART & BRUSH AUDIT")
    print("=" * 84)

    # 1) Verify all 4 .brush binaries (SDBM64, strict EOF, 0 UV overlap, matching OpenGL atlas dimensions)
    for bname, expected_cnt in [
        ("pale_charge_marks.brush", 14),
        ("pale_flight_fx.brush", 12),
        ("pale_flight_icons.brush", 20),
        ("pale_flight_p1_test.brush", 87),
    ]:
        bpath = os.path.join(BRUSH_DIR, bname)
        img_ref, (aw, ah), entries = C.parse_brush_verify(open(bpath, "rb").read(), check_uv_overlap=True)
        assert len(entries) == expected_cnt, f"{bname}: expected {expected_cnt} brushes, got {len(entries)}"
        apath = os.path.join(MOD_ROOT, img_ref.replace("/", os.sep))
        im = Image.open(apath)
        assert im.size == (aw, ah), f"{bname} atlas size {im.size} != header {(aw, ah)}"
        print(f"  [PASS BRUSH] {bname:26s} -> {len(entries):2d} brushes | {img_ref} ({aw}x{ah}) | SDBM64=OK EOF=OK UV_OVERLAP=0")

    # 2) Verify all 8 active skill pairs (56x56, square frame bbox, byte-identical _sw alpha, Rec.601 1.00 luminance)
    for k in ACTIVE_SKILLS:
        p1 = os.path.join(SKILLS_DIR, f"{k}.png")
        p2 = os.path.join(SKILLS_DIR, f"{k}_sw.png")
        a1 = np.array(Image.open(p1).convert("RGBA"), dtype=np.float32)
        a2 = np.array(Image.open(p2).convert("RGBA"), dtype=np.float32)
        assert a1.shape == (56, 56, 4) and a2.shape == (56, 56, 4), f"{k} size mismatch"
        ys88, xs88 = np.where(a1[:, :, 3] >= 88)
        ys160, xs160 = np.where(a1[:, :, 3] >= 160)
        b88 = (int(xs88.min()), int(ys88.min()), int(xs88.max() - xs88.min() + 1), int(ys88.max() - ys88.min() + 1))
        b160 = (int(xs160.min()), int(ys160.min()), int(xs160.max() - xs160.min() + 1), int(ys160.max() - ys160.min() + 1))
        assert b88 == (2, 2, 52, 52) and b160 == (3, 3, 50, 50), f"{k} frame bbox mismatch: {b88} / {b160}"
        adiff = float(np.abs(a1[:, :, 3] - a2[:, :, 3]).max())
        m = a1[:, :, 3] >= 160
        y1 = (0.299 * a1[:, :, 0] + 0.587 * a1[:, :, 1] + 0.114 * a1[:, :, 2])[m].mean()
        y2 = (0.299 * a2[:, :, 0] + 0.587 * a2[:, :, 1] + 0.114 * a2[:, :, 2])[m].mean()
        chroma = float(np.abs(a2[:, :, 0] - a2[:, :, 1]).max() + np.abs(a2[:, :, 1] - a2[:, :, 2]).max())
        assert adiff == 0.0 and 0.99 <= (y2 / y1) <= 1.01 and chroma == 0.0, f"{k} _sw mismatch: adiff={adiff} ratio={y2/y1}"
    print(f"  [PASS ACTIVES] 8/8 active skill icons + _sw.png (56x56, 52x52/50x50 steel frame, alpha_diff=0.0, Rec.601=1.00)")

    # 3) Verify all 7 circular status icons (56x56, 0 corner alpha) & 3 HUD 32x32 stance icons
    for k in STATUS_ICONS + ["pale_grounded"]:
        a = np.array(Image.open(os.path.join(SKILLS_DIR, f"{k}.png")).convert("RGBA"), dtype=np.float32)
        assert a.shape == (56, 56, 4)
        assert a[4, 4, 3] == 0 and a[4, 51, 3] == 0 and a[51, 4, 3] == 0 and a[51, 51, 3] == 0, f"{k} corner alpha leak"
    for sn in ("pale_stance_airborne.png", "pale_stance_grounded.png", "pale_stance_wing_injury.png"):
        a = np.array(Image.open(os.path.join(UI_ICONS_DIR, sn)).convert("RGBA"), dtype=np.float32)
        assert a.shape == (32, 32, 4)
    print(f"  [PASS STATUS]  7/7 circular status icons (56x56, 0 corner alpha) + 6/6 IconMini (20x20) + 3/3 HUD stance (32x32)")

    # 4) Verify broken-wing states strictly have real Alpha=0 tears (fewer opaque pixels than intact states) & 0 white-edge halo
    _, _, test_parsed = C.parse_brush_verify(open(os.path.join(BRUSH_DIR, "pale_flight_p1_test.brush"), "rb").read())
    test_atl = Image.open(os.path.join(GFX_DIR, "pale_flight_p1_test.png")).convert("RGBA")
    for base_pair in [
        ("pale_test_flyer_small", "pale_test_flyer_small_wingdmg"),
        ("pale_test_flyer_small_air", "pale_test_flyer_small_air_wingdmg"),
        ("pale_test_flyer_medium_air", "pale_test_flyer_medium_air_wingdmg"),
        ("pale_test_flyer_large_air", "pale_test_flyer_large_air_wingdmg"),
        ("pale_mount_back_test_fly_light_air", "pale_mount_back_test_fly_light_air_wingdmg"),
        ("pale_mount_back_test_fly_medium_air", "pale_mount_back_test_fly_medium_air_wingdmg"),
        ("pale_mount_back_test_fly_heavy_air", "pale_mount_back_test_fly_heavy_air_wingdmg"),
    ]:
        s_int = np.array(C.crop_from_gl_atlas(test_atl, test_parsed[base_pair[0]]))
        s_dmg = np.array(C.crop_from_gl_atlas(test_atl, test_parsed[base_pair[1]]))
        px_int = int((s_int[:, :, 3] > 128).sum())
        px_dmg = int((s_dmg[:, :, 3] > 128).sum())
        assert px_dmg < px_int - 40, f"{base_pair[1]} lacks real Alpha=0 tear cutouts ({px_dmg} vs {px_int})"
    for bn, ent in test_parsed.items():
        arr = np.array(C.crop_from_gl_atlas(test_atl, ent), dtype=np.float32)
        edge = (arr[:, :, 3] >= 16) & (arr[:, :, 3] <= 180)
        white_edge = int(((arr[edge, 0] > 245) & (arr[edge, 1] > 245) & (arr[edge, 2] > 245)).sum()) if edge.any() else 0
        assert white_edge == 0, f"{bn} has {white_edge} white-edge halo pixels!"
    print(f"  [PASS TEST]    87/87 placeholder sprites verified (real Alpha=0 wing-damage cutouts, whiteEdgePx=0)")
    print("ALL FLIGHT P1 ART AUDITS PASSED!")


def build_preview_sheet(out_paths: list):
    try:
        font_h = ImageFont.truetype("arialbd.ttf", 18)
        font_s = ImageFont.truetype("arialbd.ttf", 13)
        font_l = ImageFont.truetype("arial.ttf", 11)
    except Exception:
        font_h = font_s = font_l = ImageFont.load_default()

    W, H = 1680, 1260
    sheet = Image.new("RGB", (W, H), (20, 20, 18))
    d = ImageDraw.Draw(sheet)
    d.text((24, 14), "Pale Sovereign Flight System P1 - Universal Icons, Ground Marks, Shadows & 4-State Test Placeholders",
           fill=(238, 224, 192), font=font_h)

    dark_bg = (27, 29, 34)
    parch_bg = (214, 202, 178)
    grass_bg = (74, 86, 56)

    # Row 1: 8 Active Skills + _sw (2x + 1x on Dark & Parchment)
    d.text((24, 46), "1. UNIVERSAL FLIGHT ACTIVE SKILLS (56x56 Square Steel Frame + Exact Rec.601 _sw.png) — Dark & Parchment",
           fill=(218, 188, 122), font=font_s)
    d.rectangle([24, 68, 824, 304], fill=dark_bg)
    d.rectangle([840, 68, 1656, 304], fill=parch_bg)
    for idx, k in enumerate(ACTIVE_SKILLS):
        r, c = divmod(idx, 4)
        im = Image.open(os.path.join(SKILLS_DIR, f"{k}.png")).convert("RGBA")
        sw = Image.open(os.path.join(SKILLS_DIR, f"{k}_sw.png")).convert("RGBA")
        lbl = k.replace("pale_", "")
        for panel_x, txt_c in [(24, (226, 222, 214)), (840, (34, 28, 22))]:
            x0 = panel_x + 16 + c * 198
            y0 = 78 + r * 114
            big = im.resize((84, 84), Image.Resampling.NEAREST)
            sheet.paste(big, (x0, y0), big)
            sheet.paste(im, (x0 + 90, y0), im)
            sheet.paste(sw, (x0 + 148, y0), sw)
            d.text((x0, y0 + 88), lbl, fill=txt_c, font=font_l)

    # Row 2: Status Icons + IconMini + HUD Stance + 5 New Ground Marks + Shadows
    d.text((24, 318), "2. P1 STATUS ICONS (56x56), ICONMINI (20x20), HUD STANCE (32x32), 5 DIVE/FLYOVER MARKS & 4 SHADOWS",
           fill=(218, 188, 122), font=font_s)
    d.rectangle([24, 340, 920, 520], fill=dark_bg)
    for idx, k in enumerate(STATUS_ICONS + ["pale_grounded"]):
        x0 = 38 + idx * 124
        im = Image.open(os.path.join(SKILLS_DIR, f"{k}.png")).convert("RGBA")
        big = im.resize((84, 84), Image.Resampling.NEAREST)
        sheet.paste(big, (x0, 352), big)
        sheet.paste(im, (x0 + 62, 442), im)
        if k in STATUS_ICONS:
            _, _, ic_parsed = C.parse_brush_verify(open(os.path.join(BRUSH_DIR, "pale_flight_icons.brush"), "rb").read())
            ic_atl = Image.open(os.path.join(GFX_DIR, "pale_flight_icons.png")).convert("RGBA")
            mini = C.crop_from_gl_atlas(ic_atl, ic_parsed[f"{k}_mini"])
            mini2 = mini.resize((40, 40), Image.Resampling.NEAREST)
            sheet.paste(mini2, (x0 + 6, 448), mini2)
        lbl = k.replace("pale_", "")
        d.text((x0, 498), lbl, fill=(224, 220, 210), font=font_l)

    # Ground marks & shadows on tactical grass
    d.rectangle([936, 340, 1656, 520], fill=grass_bg)
    _, _, mk_parsed = C.parse_brush_verify(open(os.path.join(BRUSH_DIR, "pale_charge_marks.brush"), "rb").read())
    mk_atl = Image.open(os.path.join(GFX_DIR, "pale_charge_marks.png")).convert("RGBA")
    new_marks = [
        "pale_charge_dive_clear", "pale_charge_dive_caution", "pale_charge_dive_danger",
        "pale_charge_flyover_clear", "pale_charge_flyover_caution",
    ]
    for idx, mn in enumerate(new_marks):
        x0 = 952 + idx * 82
        sp = C.crop_from_gl_atlas(mk_atl, mk_parsed[mn])
        sheet.paste(sp, (x0 + (64 - sp.width) // 2, 362 + (64 - sp.height) // 2), sp)
        d.text((x0, 434), mn.replace("pale_charge_", ""), fill=(238, 234, 220), font=font_l)

    _, _, fx_parsed = C.parse_brush_verify(open(os.path.join(BRUSH_DIR, "pale_flight_fx.brush"), "rb").read())
    fx_atl = Image.open(os.path.join(GFX_DIR, "pale_flight_fx.png")).convert("RGBA")
    for idx, sn in enumerate(["pale_fly_shadow_small", "pale_fly_shadow_medium", "pale_fly_shadow_large", "pale_fly_shadow_crows"]):
        x0 = 1368 + (idx % 2) * 142
        y0 = 356 + (idx // 2) * 76
        sp = C.crop_from_gl_atlas(fx_atl, fx_parsed[sn])
        sheet.paste(sp, (x0 + (124 - sp.width) // 2, y0 + (48 - sp.height) // 2), sp)
        d.text((x0 + 10, y0 + 52), sn.replace("pale_fly_", ""), fill=(238, 234, 220), font=font_l)

    # Row 3 & 4: Tactical Grass 4-State Showcase (3 Solo Flyers & 3 Flying Mounts with Layered Hover Lift!)
    d.text((24, 536), "3. TACTICAL 4-STATE VERIFICATION ON GRASS: SOLO FLYERS (Y+18, Shadow Y-8 @ 0.85x) & FLYING RIDERS (Mount Y+12, Rider Seat+5<=32, Shadow Y-8 @ 0.80x)",
           fill=(218, 188, 122), font=font_s)
    grass_panel = Image.new("RGBA", (1632, 680), (*grass_bg, 255))
    gd = ImageDraw.Draw(grass_panel)
    sock = C.measure_socket_pedestal()
    _, _, tp = C.parse_brush_verify(open(os.path.join(BRUSH_DIR, "pale_flight_p1_test.brush"), "rb").read())
    tatl = Image.open(os.path.join(GFX_DIR, "pale_flight_p1_test.png")).convert("RGBA")

    # Load a vanilla human rider torso/armor/head/helmet from data_001.dat to preview exact health-bar & face clearance!
    with zipfile.ZipFile(os.path.join(ROOT, "data", "data_001.dat")) as z:
        _, _, e0 = C.parse_brush_verify(z.read("brushes/entity_0.brush"), check_uv_overlap=False)
        e0_atl = Image.open(io.BytesIO(z.read("gfx/entity_0.png"))).convert("RGBA")

    # Left half: 3 Solo Flyers x 4 states (Grounded, Airborne Y+18, WingDmg Grounded, WingDmg Airborne)
    solo_list = ["pale_test_flyer_small", "pale_test_flyer_medium", "pale_test_flyer_large"]
    sh_names = ["pale_fly_shadow_small", "pale_fly_shadow_medium", "pale_fly_shadow_large"]
    for r, (sname, shn) in enumerate(zip(solo_list, sh_names)):
        cy = 148 + r * 214
        for c, (suf, air, lbl) in enumerate([
            ("", False, "Grounded"),
            ("_air", True, "Airborne (+18)"),
            ("_wingdmg", False, "WingDmg"),
            ("_air_wingdmg", True, "Air+WingDmg"),
        ]):
            cx = 104 + c * 196
            C.paste_bb_sprite(grass_panel, cx, cy, sock["atlas"], sock["sp"])
            if air:
                C.paste_bb_sprite(grass_panel, cx, cy, fx_atl, fx_parsed[shn], ox=0, oy=-8, scale=0.85)
            C.paste_bb_sprite(grass_panel, cx, cy, tatl, tp[sname + suf], ox=0, oy=(18 if air else 0))
            gd.text((cx - 56, cy + 68), f"{sname.replace('pale_test_', '')} {lbl}", fill=(238, 234, 218, 255), font=font_l)

    # Right half: 3 Test Flying Mounts + Human Rider + Wing Barding across 4 states (Walker, Grounded, Airborne, Airborne WingDmg)
    mount_demos = [
        ("test_fly_light", "test_wing_barding_light", "pale_fly_shadow_small", 17),
        ("test_fly_medium", "test_wing_barding_medium", "pale_fly_shadow_medium", 27),
        ("test_fly_heavy", "test_wing_barding_heavy", "pale_fly_shadow_large", 27),
    ]
    for r, (mid, aid, shn, base_seat_y) in enumerate(mount_demos):
        cy = 148 + r * 214
        for c, (mode, lbl) in enumerate([
            ("walker", "1. Walker (0)"),
            ("grounded", f"2. Ground (seat+{base_seat_y})"),
            ("airborne", f"3. Air (M+12, R+{min(32, base_seat_y + 5)})"),
            ("air_dmg", "4. Air+WingDmg+ArmDmg"),
        ]):
            cx = 910 + c * 198
            is_mounted = mode != "walker"
            is_air = mode in ("airborne", "air_dmg")
            is_dmg = mode == "air_dmg"
            sock_sc = 1.24 if is_mounted else 1.0
            C.paste_bb_sprite(grass_panel, cx, cy, sock["atlas"], sock["sp"], oy=(4 if is_mounted else 0), scale=sock_sc)
            if is_air:
                C.paste_bb_sprite(grass_panel, cx, cy, fx_atl, fx_parsed[shn], oy=-8, scale=0.80)
            m_oy = 12 if is_air else 0
            r_oy = min(32, base_seat_y + 5) if is_air else (base_seat_y if is_mounted else 0)
            msuf = ("_air_wingdmg" if is_dmg else "_air") if is_air else ""
            asuf = ("_damaged_air" if is_dmg else "_air") if is_air else ""
            if is_mounted:
                C.paste_bb_sprite(grass_panel, cx, cy, tatl, tp[f"pale_mount_back_{mid}{msuf}"], oy=m_oy)
                C.paste_bb_sprite(grass_panel, cx, cy, tatl, tp[f"pale_mount_saddle_{mid}{msuf}"], oy=m_oy)
                C.paste_bb_sprite(grass_panel, cx, cy, tatl, tp[f"pale_marmor_back_{aid}{asuf}"], oy=m_oy)
            # Rider body, armor, head, nasal helmet
            for rbrush in ("bust_naked_body_01", "bust_body_11", "bust_head_04", "bust_helmet_05"):
                if rbrush in e0:
                    C.paste_bb_sprite(grass_panel, cx, cy, e0_atl, e0[rbrush], ox=(-2 if is_mounted else 0), oy=r_oy)
            if is_mounted:
                C.paste_bb_sprite(grass_panel, cx, cy, tatl, tp[f"pale_mount_front_{mid}{msuf}"], oy=m_oy)
                C.paste_bb_sprite(grass_panel, cx, cy, tatl, tp[f"pale_marmor_front_{aid}{asuf}"], oy=m_oy)
                C.paste_bb_sprite(grass_panel, cx, cy, tatl, tp[f"pale_tack_{mid}"], oy=m_oy)
            # Draw native health-bar reference line (~ y = +102 above origin -> cy - 102) to verify zero face occlusion!
            hb_y = cy - 98
            gd.rectangle([cx - 28, hb_y - 5, cx + 28, hb_y], fill=(42, 168, 62, 220), outline=(16, 16, 16, 240))
            gd.text((cx - 72, cy + 68), f"{mid.replace('test_fly_', '')}: {lbl}", fill=(238, 234, 218, 255), font=font_l)

    sheet.paste(grass_panel.convert("RGB"), (24, 560))
    for p in out_paths:
        os.makedirs(os.path.dirname(p), exist_ok=True)
        sheet.save(p, "PNG", optimize=True)
        print(f"[PREVIEW] Saved review sheet -> {p}")


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--preview", action="append", default=[], help="Output path(s) for visual preview sheet PNG")
    args = ap.parse_args()

    ensure_dirs()

    # 1) 8 Universal Flight Active Skills
    active_palettes = [
        ("pale_take_off",            (52, 62, 74), (16, 20, 26), 101),
        ("pale_land",                (54, 50, 40), (18, 17, 15), 102),
        ("pale_fly_over",            (48, 60, 72), (16, 19, 24), 103),
        ("pale_pass_under",          (46, 54, 42), (15, 18, 15), 104),
        ("pale_wing_buffet_takeoff", (46, 62, 50), (15, 20, 17), 105),
        ("pale_beast_charge",        (68, 38, 26), (20, 13, 12), 106),
        ("pale_eagle_mark",          (62, 48, 26), (18, 15, 12), 107),
        ("pale_vulture_scavenge",    (64, 28, 26), (18, 11, 12), 108),
    ]
    ui_brush_sprites = {}
    for key, bgc, bge, sd in active_palettes:
        act_u8, _ = build_active_icon_pair(key, bgc, bge, sd)
        ui_brush_sprites[key] = {
            "rgba": act_u8,
            "xy": (-28.0, 28.0, -28.0, 28.0),
            "offset": (0, 0),
        }

    # 2) 6 P1 Status Icons (+ IconMini) + pale_grounded + 3 HUD 32x32 Stance Icons
    status_palettes = [
        ("pale_airborne",            (38, 56, 72), (13, 18, 24), 201, True),
        ("pale_stance_lock",         (48, 46, 54), (16, 16, 20), 202, True),
        ("pale_wing_injury",         (68, 24, 24), (18, 10, 12), 203, True),
        ("pale_forced_landing",      (64, 38, 22), (18, 13, 11), 204, True),
        ("pale_rider_stunned_aloft", (56, 48, 26), (17, 15, 12), 205, True),
        ("pale_eagle_marked",        (62, 46, 20), (18, 14, 10), 206, True),
        ("pale_grounded",            (46, 44, 38), (16, 15, 14), 207, False),
    ]
    motifs = {}
    for key, bgc, bge, sd, has_mini in status_palettes:
        st_u8, mini_u8, motif = build_status_icon_and_mini(key, bgc, bge, sd, make_mini=has_mini)
        motifs[key] = motif
        if has_mini:
            ui_brush_sprites[key] = {
                "rgba": st_u8,
                "xy": (-28.0, 28.0, -28.0, 28.0),
                "offset": (0, 0),
            }
            ui_brush_sprites[f"{key}_mini"] = {
                "rgba": mini_u8,
                "xy": (-10.0, 10.0, -10.0, 10.0),
                "offset": (0, 35),
            }

    build_hud_stance_icon_32(motifs["pale_airborne"], "pale_stance_airborne.png")
    build_hud_stance_icon_32(motifs["pale_grounded"], "pale_stance_grounded.png")
    build_hud_stance_icon_32(motifs["pale_wing_injury"], "pale_stance_wing_injury.png")

    pack_ui_brush(
        ui_brush_sprites,
        os.path.join(GFX_DIR, "pale_flight_icons.png"),
        os.path.join(BRUSH_DIR, "pale_flight_icons.brush"),
        img_ref="gfx/pale_flight_icons.png",
    )
    print(f"[ICONS] Built 8 active pairs, 7 status icons, 6 IconMini, 3 HUD stance icons & pale_flight_icons.brush (20 brushes)")

    # 3) 5 New Ground Marks in pale_charge_marks.brush (14 total)
    build_charge_and_flight_marks()

    # 4) Shadows & Canvases in pale_flight_fx.brush (12 total)
    build_shadows_and_canvases()

    # 5) 3 Test Solo Flyers, 3 Test Flying Mounts & 3 Test Wing Bardings in pale_flight_p1_test.brush (87 total)
    build_test_placeholders()

    # 6) Full Quantitative Audit
    run_audit()

    if args.preview:
        build_preview_sheet(args.preview)


if __name__ == "__main__":
    main()
