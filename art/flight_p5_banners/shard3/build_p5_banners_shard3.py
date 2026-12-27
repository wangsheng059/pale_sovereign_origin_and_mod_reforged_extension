"""
Reproducible Narrative Oil Event Banner Builder & Quantitative Gate Auditor for
Flight System Phase P5 — Shard 3 (Events #30-#43, Groups E & F of §5.4).

Strictly isolated inside mod_src/art/flight_p5_banners/shard3/ by default:
  - Stages 14 640x256 (5:2) 4:4:4 RGB JPG banners under:
      staged/gfx/ui/events/pale/<filename>.jpg
  - Cross-checks and oil-harmonizes finalized in-game sprites from Pale Sovereign & P3/P4:
      * Hooded Necromancer Mentor (`bust_head_necro_01` + dark plum-charcoal peaked cowl + `pale_staff`)
      * Ascended Lich King Mentor (`pale_lich.brush`: `pale_lich_body/armor/head/helmet`, transparent RGBA)
      * Pure-spectral T2/T3 Ghosts (`pale_ghost_bodies.brush` + `pale_ghost_heads.brush`, 0 armor/gold masks)
      * Headless Horseman (`pale_headless_rider_body`, empty neck) + Undead Rotten Warhorse (`pale_mounts.brush`)
      * Skeleton King (`pale_skeleton_king_*` + crown), Flesh Colossus (`pale_colossus_*`),
        Blademaster & Bone-Blade (`pale_blademaster_*`, `pale_bone_blade_*`),
        Skeleton Archers (`pale_skeleton_archer_*`), Stitched Zombie (`pale_summon_zombie_1_*`),
        Grave Guard (`pale_grave_guard_*`), and P3 T3 Undead Wyvern (`undead_wyvern` + `wyvern_hide_saddle`).
  - Enforces 模组美术规范.md §一 & §三 1.7.12 softening calibration gates on every saved JPG:
      size == (640, 256), p90 - p10 in [80, 112], 4-neighbor Laplacian RMS in [35, 45].
"""

from __future__ import annotations

import argparse
import hashlib
import io
import json
import math
import shutil
import sys
import time
from pathlib import Path
from typing import Dict, List, Optional, Sequence, Tuple

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageOps

ROOT = Path(r"d:\Battle Brothers V1.5.2.3")
sys.path.insert(0, str(ROOT / r"mod_src\art\flight_p4_34"))
sys.path.insert(0, str(ROOT / r"mod_src\art\flight_p3"))

import p4_34_painter as P  # noqa: E402

HERE = Path(__file__).resolve().parent
STAGED_DIR = HERE / "staged"
MOD_DIR = ROOT / "mod_src/integration/pale_sovereign"
P3_DIR = ROOT / "mod_src/art/flight_p3/staged"

BW, BH = 640, 256
SS = 2
W2, H2 = BW * SS, BH * SS  # 1280 x 512 supersampled narrative canvas


# ---------------------------------------------------------------------------
# 1. Read-Only Mod & Vanilla Sprite Loader + Premultiplied Resizer
# ---------------------------------------------------------------------------

_MOD_BRUSH_CACHE: Dict[str, Tuple[dict, Image.Image]] = {}


def trim_rgba(im: Image.Image, pad: int = 3, alpha_min: int = 10) -> Image.Image:
    arr = np.asarray(im.convert("RGBA"), dtype=np.uint8)
    ys, xs = np.where(arr[:, :, 3] >= alpha_min)
    if len(xs) == 0:
        return im.convert("RGBA")
    x0 = max(0, int(xs.min()) - pad)
    y0 = max(0, int(ys.min()) - pad)
    x1 = min(im.width, int(xs.max()) + 1 + pad)
    y1 = min(im.height, int(ys.max()) + 1 + pad)
    return im.crop((x0, y0, x1, y1))


def resize_premult(im: Image.Image, size: Tuple[int, int]) -> Image.Image:
    w, h = max(1, int(round(size[0]))), max(1, int(round(size[1])))
    arr = np.asarray(im.convert("RGBA"), dtype=np.float32)
    a = arr[:, :, 3:4] / 255.0
    pm = np.concatenate([arr[:, :, :3] * a, arr[:, :, 3:4]], axis=2)
    scaled = np.asarray(
        Image.fromarray(np.clip(np.round(pm), 0, 255).astype(np.uint8), "RGBA").resize((w, h), Image.Resampling.LANCZOS),
        dtype=np.float32,
    )
    sa = scaled[:, :, 3:4] / 255.0
    rgb = np.where(sa > 1e-3, scaled[:, :, :3] / np.maximum(sa, 1e-3), 0.0)
    out = np.concatenate([np.clip(rgb, 0, 255), scaled[:, :, 3:4]], axis=2)
    return Image.fromarray(np.clip(np.round(out), 0, 255).astype(np.uint8), "RGBA")


def load_mod_sprite(brush_rel_dir: Path, brush_filename: str, sprite_name: str) -> Tuple[Image.Image, dict]:
    """Load an upright RGBA sprite and its xy metadata from any mod .brush + .png atlas."""
    cache_key = f"{brush_rel_dir}/{brush_filename}"
    if cache_key not in _MOD_BRUSH_CACHE:
        bbytes = (brush_rel_dir / "brushes" / brush_filename).read_bytes()
        table = P.read_brush_any(bbytes)
        any_entry = next(iter(table.values()))
        atlas = Image.open(brush_rel_dir / any_entry["sheet"]).convert("RGBA")
        _MOD_BRUSH_CACHE[cache_key] = (table, atlas)
    table, atlas = _MOD_BRUSH_CACHE[cache_key]
    entry = table[sprite_name]
    aw, ah = atlas.size
    u0, u1, v0, v1 = entry["uv"]
    x0, x1 = int(round(min(u0, u1) * aw)), int(round(max(u0, u1) * aw))
    y0, y1 = int(round(min(v0, v1) * ah)), int(round(max(v0, v1) * ah))
    # Note: P.read_brush_any returns (u0, u1, v0, v1); let's match exact p4_34_painter UV convention:
    crop_fl = atlas.crop((round(u0 * aw), round(v0 * ah), round(u1 * aw), round(v1 * ah)))
    return ImageOps.flip(crop_fl), dict(entry)


def assemble_entity_bust(
    layers: Sequence[Tuple[Image.Image, dict, int, int]],
    box_wh: Tuple[int, int] = (240, 250),
    origin_xy: Tuple[int, int] = (120, 140),
    trim_pedestal_px: int = 16,
) -> Image.Image:
    """
    Assemble multi-layer Battle Brothers entity sprites by exact world xy=(left, right, bottom, top),
    softly feathering out the bottom circular tabletop socket cut.
    """
    cw, ch = box_wh
    ox, oy = origin_xy
    canvas = Image.new("RGBA", (cw, ch), (0, 0, 0, 0))
    for im, meta, dx, dy in layers:
        l, r, b, t = meta["xy"]
        w_sp = max(1, int(round(abs(r - l))))
        h_sp = max(1, int(round(abs(t - b))))
        sp = resize_premult(im, (w_sp, h_sp)) if im.size != (w_sp, h_sp) else im
        px = int(round(ox + dx + min(l, r)))
        py = int(round(oy - dy - max(b, t)))
        tmp = Image.new("RGBA", (cw, ch), (0, 0, 0, 0))
        tmp.paste(sp, (px, py))
        canvas.alpha_composite(tmp)

    arr = np.array(canvas, dtype=np.float32, copy=True)
    ys = np.where(arr[:, :, 3] > 12)[0]
    if len(ys) > 10 and trim_pedestal_px > 0:
        y_max = int(ys.max())
        y_fade0 = max(0, y_max - trim_pedestal_px)
        for y in range(y_fade0, y_max + 1):
            t_f = (y_max - y) / max(1.0, float(trim_pedestal_px))
            arr[y, :, 3] *= (t_f ** 0.85)
    return trim_rgba(Image.fromarray(np.clip(np.round(arr), 0, 255).astype(np.uint8), mode="RGBA"), pad=3)


# ---------------------------------------------------------------------------
# 2. Painterly Oil Primitives, Architectural Environments & Rim Relighting
# ---------------------------------------------------------------------------

def directional_bristle(h: int, w: int, angle_deg: float, seed: int, scale: int = 4) -> np.ndarray:
    rng = np.random.default_rng(seed)
    base = rng.standard_normal((max(4, h // 2), max(4, w // 2))).astype(np.float32)
    im = Image.fromarray(np.clip(base * 36.0 + 128.0, 0, 255).astype(np.uint8), "L").resize((w, h), Image.Resampling.BILINEAR)
    arr = (np.asarray(im, dtype=np.float32) - 128.0) / 36.0
    rad = math.radians(angle_deg)
    dx, dy = math.cos(rad), math.sin(rad)
    acc = arr.copy()
    wsum = 1.0
    for k in range(1, scale + 1):
        ox, oy = int(round(dx * k * 1.5)), int(round(dy * k * 1.5))
        wk = math.exp(-0.5 * (k / (scale * 0.65)) ** 2)
        acc += np.roll(np.roll(arr, oy, axis=0), ox, axis=1) * wk
        acc += np.roll(np.roll(arr, -oy, axis=0), -ox, axis=1) * wk
        wsum += 2.0 * wk
    out = acc / wsum
    return out / (float(np.std(out)) + 1e-6)


def paint_gouache_poly_onto(
    target: Image.Image,
    poly_pts: Sequence[Tuple[float, float]],
    rgb: Tuple[int, int, int],
    material: str = "hide",
    seed: int = 101,
    blur_r: float = 0.55,
    outline: bool = True,
    alpha_scale: float = 1.0,
) -> None:
    xs = [p[0] for p in poly_pts]
    ys = [p[1] for p in poly_pts]
    x0, y0 = max(0, int(min(xs)) - 14), max(0, int(min(ys)) - 14)
    x1, y1 = min(target.width, int(max(xs)) + 15), min(target.height, int(max(ys)) + 15)
    if x1 <= x0 + 2 or y1 <= y0 + 2:
        return
    m = Image.new("L", (x1 - x0, y1 - y0), 0)
    ImageDraw.Draw(m).polygon([(p[0] - x0, p[1] - y0) for p in poly_pts], fill=255)
    m = m.filter(ImageFilter.GaussianBlur(radius=0.75))
    rgba = P.shade_gouache_p434(
        np.asarray(m, dtype=np.uint8), rgb, material=material, seed=seed,
        ink_outline=outline, outline_px=1 if outline else 0,
    )
    if alpha_scale < 0.999:
        rgba = rgba.copy()
        rgba[:, :, 3] = np.clip(np.round(rgba[:, :, 3].astype(np.float32) * alpha_scale), 0, 255).astype(np.uint8)
    im = Image.fromarray(rgba, mode="RGBA")
    if blur_r > 0:
        im = im.filter(ImageFilter.GaussianBlur(radius=blur_r))
    tmp = Image.new("RGBA", target.size, (0, 0, 0, 0))
    tmp.paste(im, (x0, y0))
    target.alpha_composite(tmp)


def build_clean_environment_backdrop(
    sky_screen_rel: str,
    sky_crop: Tuple[float, float, float, float],
    ground_col: Tuple[int, int, int],
    sky_tint: Tuple[float, float, float] = (1.0, 1.0, 1.0),
    horizon_y: int = 315,
    interior_mode: Optional[str] = None,
    seed: int = 500,
) -> Image.Image:
    """
    Construct a pure, scale-coherent 1280x512 3-plane oil environment backdrop (sky/distant horizon +
    midground architectural silhouettes + textured foreground terrain/floor), completely free of any
    out-of-scale cropped characters from battle loading screens!
    """
    rng = np.random.default_rng(seed)
    im_src = Image.open(ROOT / sky_screen_rel).convert("RGB")
    if seed % 2 == 1:
        im_src = ImageOps.mirror(im_src)
    sw, sh = im_src.size
    x0, y0, x1, y1 = sky_crop
    sky_reg = im_src.crop((int(sw * x0), int(sh * y0), int(sw * x1), int(sh * y1))).resize((W2, H2), Image.Resampling.LANCZOS)
    sky_reg = sky_reg.filter(ImageFilter.GaussianBlur(radius=3.4))
    sky_arr = np.asarray(sky_reg, dtype=np.float32)
    sky_arr[:, :, 0] *= sky_tint[0]
    sky_arr[:, :, 1] *= sky_tint[1]
    sky_arr[:, :, 2] *= sky_tint[2]

    # Rich painterly oil ground / floor stratum with fBm + anisotropic brushstrokes
    fbm1 = P.fbm_noise(H2, W2, 42, seed + 3)
    fbm2 = P.fbm_noise(H2, W2, 14, seed + 7)
    bristle = directional_bristle(H2, W2, angle_deg=6.0, seed=seed + 11, scale=5)
    yy, xx = np.mgrid[0:H2, 0:W2].astype(np.float32)

    g_base = np.array(ground_col, dtype=np.float32)[None, None, :]
    depth_grad = np.clip((yy - horizon_y * 0.7) / max(40.0, float(H2 - horizon_y * 0.7)), 0.0, 1.2)[:, :, None]
    gnd_arr = g_base * (0.68 + 0.44 * depth_grad) + (fbm1 * 16.0 + fbm2 * 10.0 + bristle * 6.5)[:, :, None]
    gnd_arr[:, :, 0] += fbm2 * 4.0
    gnd_arr[:, :, 2] -= fbm2 * 3.5
    gnd_arr = np.clip(gnd_arr, 8.0, 235.0)

    if interior_mode in ("tent", "workshop", "forge", "study"):
        # Warm/dark interior timber & canvas walls instead of open sky
        wall_col = {
            "tent": (56, 42, 34),
            "workshop": (52, 44, 38),
            "forge": (40, 36, 38),
            "study": (48, 40, 36),
        }[interior_mode]
        w_base = np.array(wall_col, dtype=np.float32)[None, None, :]
        v_bristle = directional_bristle(H2, W2, angle_deg=86.0, seed=seed + 19, scale=5)
        sky_arr = 0.25 * sky_arr + 0.75 * (w_base + (fbm1 * 15.0 + fbm2 * 8.0 + v_bristle * 6.0)[:, :, None])

    # Smooth undulating horizon blend between upper stratum and lower ground/floor
    undul = 9.0 * np.sin(xx / 185.0 + float(rng.uniform(0, 6.2))) + 5.0 * np.cos(xx / 75.0)
    t_gnd = np.clip((yy - (horizon_y + undul)) / 56.0 + 0.5, 0.0, 1.0)[:, :, None]
    comp = sky_arr * (1.0 - t_gnd) + gnd_arr * t_gnd

    # Gentle cinematic vignette framing center narrative action
    nx = (xx / float(W2) - 0.5) * 2.0
    ny = (yy / float(H2) - 0.5) * 2.0
    vig = 1.0 - 0.28 * np.clip(0.52 * nx * nx + 0.78 * ny * ny, 0.0, 1.25)
    comp *= vig[:, :, None]

    scene = Image.fromarray(np.clip(np.round(comp), 0, 255).astype(np.uint8), "RGB").convert("RGBA")

    # Midground architectural / landscape depth silhouettes
    if interior_mode == "tent" or interior_mode == "workshop":
        # Timber tent ridge poles & heavy draped canvas flaps
        for px in (110, 640, 1170):
            paint_gouache_poly_onto(scene, [(px - 16, 0), (px + 16, 0), (px + 20, horizon_y + 35), (px - 20, horizon_y + 35)], (54, 38, 28), "hide", seed + px, blur_r=1.6, alpha_scale=0.82)
        paint_gouache_poly_onto(scene, [(0, 0), (260, 0), (140, 390), (0, 420)], (48, 36, 30), "hide", seed + 41, blur_r=2.0, alpha_scale=0.72)
        paint_gouache_poly_onto(scene, [(1020, 0), (1280, 0), (1280, 420), (1140, 390)], (46, 34, 28), "hide", seed + 43, blur_r=2.0, alpha_scale=0.72)
    elif interior_mode == "forge":
        # Stone masonry arches & chimney hood
        for arch_x in (220, 640, 1060):
            paint_gouache_poly_onto(scene, [(arch_x - 36, 0), (arch_x + 36, 0), (arch_x + 42, horizon_y + 30), (arch_x - 42, horizon_y + 30)], (46, 44, 48), "obsidian", seed + arch_x, blur_r=1.8, alpha_scale=0.78)
        paint_gouache_poly_onto(scene, [(40, 0), (320, 0), (355, 220), (25, 220)], (52, 46, 46), "obsidian", seed + 55, blur_r=1.6, alpha_scale=0.85)
    elif interior_mode == "study":
        # Stone library pilasters & wooden shelving in background shadow
        for px in (150, 520, 890, 1180):
            paint_gouache_poly_onto(scene, [(px - 28, 0), (px + 28, 0), (px + 32, horizon_y + 25), (px - 32, horizon_y + 25)], (54, 46, 40), "hide", seed + px, blur_r=1.8, alpha_scale=0.76)
        paint_gouache_poly_onto(scene, [(200, 75), (480, 75), (480, 92), (200, 92)], (62, 44, 32), "hide", seed + 61, blur_r=1.4, alpha_scale=0.75)
        paint_gouache_poly_onto(scene, [(200, 165), (480, 165), (480, 182), (200, 182)], (62, 44, 32), "hide", seed + 62, blur_r=1.4, alpha_scale=0.75)
    else:
        # Distant dark treeline / gothic ruin silhouettes along horizon for atmospheric depth
        sil = Image.new("RGBA", (W2, H2), (0, 0, 0, 0))
        sd = ImageDraw.Draw(sil)
        pts = [(0, horizon_y + 30)]
        for x in range(0, W2 + 40, 38):
            h_var = int(rng.integers(18, 86))
            pts.append((x, horizon_y - h_var))
        pts.append((W2, horizon_y + 30))
        sd.polygon(pts, fill=(24, 26, 32, 138))
        scene.alpha_composite(sil.filter(ImageFilter.GaussianBlur(radius=3.5)))

    return scene


def add_light_bloom(scene: Image.Image, cx: int, cy: int, rx: int, ry: int, rgb: Tuple[int, int, int], alpha: int = 115, blur_r: float = 28.0) -> None:
    ov = Image.new("RGBA", scene.size, (0, 0, 0, 0))
    ImageDraw.Draw(ov).ellipse([cx - rx, cy - ry, cx + rx, cy + ry], fill=(*rgb, alpha))
    scene.alpha_composite(ov.filter(ImageFilter.GaussianBlur(radius=blur_r)))


def harmonize_figure_to_oil(
    fig: Image.Image,
    scale: float = 1.0,
    flip_x: bool = False,
    ambient_rgb: Tuple[int, int, int] = (54, 60, 70),
    ambient_mix: float = 0.22,
    rim_left_rgb: Optional[Tuple[int, int, int]] = None,
    rim_right_rgb: Optional[Tuple[int, int, int]] = None,
    spectral_alpha: float = 1.0,
) -> Image.Image:
    im = ImageOps.mirror(fig) if flip_x else fig.copy()
    if abs(scale - 1.0) > 1e-3:
        im = resize_premult(im, (max(8, int(round(im.width * scale))), max(8, int(round(im.height * scale)))))

    arr = np.array(im, dtype=np.float32, copy=True)
    a = arr[:, :, 3]
    if not np.any(a > 6):
        return im

    nh, nw = a.shape
    tex = P.fbm_noise(nh, nw, 11, 401) * 7.0
    amb = np.array(ambient_rgb, dtype=np.float32)[None, None, :]
    arr[:, :, :3] = arr[:, :, :3] * (1.0 - ambient_mix) + amb * ambient_mix + tex[:, :, None]

    a_blur = np.asarray(Image.fromarray(np.clip(a, 0, 255).astype(np.uint8), "L").filter(ImageFilter.GaussianBlur(radius=4.2)), dtype=np.float32) / 255.0
    _, gx = np.gradient(a_blur)
    if rim_left_rgb is not None:
        rl_w = np.clip(gx * 3.8, 0.0, 0.74)[:, :, None]
        rc = np.array(rim_left_rgb, dtype=np.float32)[None, None, :]
        arr[:, :, :3] = arr[:, :, :3] * (1.0 - rl_w * 0.52) + rc * (rl_w * 0.76)
    if rim_right_rgb is not None:
        rr_w = np.clip(-gx * 3.8, 0.0, 0.74)[:, :, None]
        rc = np.array(rim_right_rgb, dtype=np.float32)[None, None, :]
        arr[:, :, :3] = arr[:, :, :3] * (1.0 - rr_w * 0.52) + rc * (rr_w * 0.76)

    a_soft = np.asarray(Image.fromarray(np.clip(a, 0, 255).astype(np.uint8), "L").filter(ImageFilter.GaussianBlur(radius=0.75)), dtype=np.float32)
    arr[:, :, 3] = np.clip(a_soft * spectral_alpha, 0.0, 255.0)
    arr[:, :, :3] = np.clip(arr[:, :, :3], 0.0, 255.0)
    return Image.fromarray(np.round(arr).astype(np.uint8), "RGBA").filter(ImageFilter.GaussianBlur(radius=0.35))


def place_grounded_actor(
    scene: Image.Image,
    actor: Image.Image,
    cx: int,
    foot_y: int,
    shadow_rx: int = 95,
    ground_fog_rgb: Optional[Tuple[int, int, int]] = None,
) -> None:
    """Composite a full-body/legged figure cleanly onto the terrain with elliptical contact shadow."""
    sh = Image.new("RGBA", scene.size, (0, 0, 0, 0))
    ImageDraw.Draw(sh).ellipse([cx - shadow_rx, foot_y - 22, cx + shadow_rx, foot_y + 20], fill=(10, 9, 10, 148))
    scene.alpha_composite(sh.filter(ImageFilter.GaussianBlur(radius=11.0)))

    im = actor.copy()
    arr = np.array(im, dtype=np.float32, copy=True)
    ys, xs = np.where(arr[:, :, 3] > 14)
    if len(ys) == 0:
        return
    vis_bot = int(ys.max())
    vis_cx = int(round(0.5 * (xs.min() + xs.max())))

    if ground_fog_rgb is not None:
        h = arr.shape[0]
        y_start = max(0, vis_bot - int(h * 0.16))
        fc = np.array(ground_fog_rgb, dtype=np.float32)
        for y in range(y_start, vis_bot + 1):
            tf = (y - y_start) / max(1.0, float(vis_bot - y_start))
            arr[y, :, :3] = arr[y, :, :3] * (1.0 - tf * 0.55) + fc * (tf * 0.55)
            arr[y, :, 3] *= (1.0 - (tf ** 1.7) * 0.45)
        im = Image.fromarray(np.clip(np.round(arr), 0, 255).astype(np.uint8), "RGBA")

    tmp = Image.new("RGBA", scene.size, (0, 0, 0, 0))
    tmp.paste(im, (cx - vis_cx, foot_y - vis_bot))
    scene.alpha_composite(tmp)


# ---------------------------------------------------------------------------
# 3. Authentic Full-Body Character & Creature Builders (100% Sprite-Verified!)
# ---------------------------------------------------------------------------

def build_hooded_mentor(
    facing_right: bool = True,
    with_staff: bool = True,
    staff_id: str = "pale_staff_champion",
    arm_pose: str = "reach",
    soul_fire: bool = False,
    seed: int = 801,
) -> Image.Image:
    """
    Build the authentic full-body Hooded Human Necromancer Mentor (consistent across P5 shards!):
      - Vanilla `bust_head_necro_01` gaunt bearded face framed inside a peaked dark plum-charcoal cowl
      - Multi-fold necromancer cloak, tattered mantle, bronze circular clasp, leather belt
      - Posed foreground sleeve & weathered hand (+ optional `pale_staff` & cyan soul-fire!)
    """
    cw, ch = 360, 440
    fig = Image.new("RGBA", (cw, ch), (0, 0, 0, 0))
    robe_dark = (36, 26, 40)
    robe_mid = (56, 40, 60)
    robe_trim = (82, 58, 64)
    hand_col = (172, 154, 138)

    # Back billowing cape & multi-fold full-length lower robe
    paint_gouache_poly_onto(fig, [(62, 134), (168, 128), (150, 398), (82, 412), (38, 374), (46, 236)], robe_dark, "hide", seed + 1, blur_r=0.45)
    paint_gouache_poly_onto(fig, [(94, 184), (224, 184), (256, 400), (218, 416), (184, 402), (152, 418), (112, 404), (72, 412), (58, 330)], robe_mid, "hide", seed + 2, blur_r=0.45)
    for fi, fx in enumerate([118, 154, 188]):
        paint_gouache_poly_onto(
            fig, [(fx - 12, 192), (fx + 10, 192), (fx + 20, 398), (fx - 6, 402)],
            robe_dark if fi % 2 == 0 else robe_trim, "hide", seed + 10 + fi, blur_r=0.5, outline=False
        )

    # Torso, tattered shoulder mantle & belt
    paint_gouache_poly_onto(fig, [(84, 138), (220, 134), (234, 228), (86, 230), (68, 184)], robe_mid, "hide", seed + 20, blur_r=0.45)
    paint_gouache_poly_onto(fig, [(74, 128), (218, 126), (228, 178), (186, 188), (146, 174), (104, 188), (66, 168)], robe_trim, "hide", seed + 21, blur_r=0.45)
    paint_gouache_poly_onto(fig, [(92, 214), (224, 212), (226, 226), (90, 228)], (62, 42, 30), "hide", seed + 22, blur_r=0.4)

    # Deep cowl shadow cavity + authentic `bust_head_necro_01` face
    hx, hy = 118, 42
    paint_gouache_poly_onto(fig, [(92, hy + 16), (196, hy + 10), (208, hy + 104), (88, hy + 108)], (20, 14, 22), "hide", seed + 30, blur_r=0.5)
    necro_head, _ = P.load_vanilla_sprite("bust_head_necro_01")
    fig.alpha_composite(resize_premult(necro_head, (96, 118)), (hx, hy))

    # Overhanging peaked necromancer cowl leaving bearded 3/4 face open + bronze clasp
    paint_gouache_poly_onto(
        fig,
        [(76, hy + 34), (104, hy - 6), (170, hy - 10), (216, hy + 18), (204, hy + 36), (162, hy + 28), (144, hy + 46), (138, hy + 96), (158, hy + 112), (90, hy + 114), (70, hy + 78)],
        robe_mid, "hide", seed + 35, blur_r=0.45,
    )
    paint_gouache_poly_onto(fig, [(168, 146), (186, 142), (194, 158), (184, 170), (168, 164)], (176, 142, 74), "iron", seed + 38, blur_r=0.35)

    if with_staff:
        st_im, _ = load_mod_sprite(MOD_DIR, "pale_staff.brush", staff_id)
        st_sc = resize_premult(st_im, (int(st_im.width * 2.0), int(st_im.height * 2.0))).rotate(-8, resample=Image.Resampling.BICUBIC, expand=True)
        fig.alpha_composite(st_sc, (196, 46))

    # Posed sleeve & weathered hand
    if arm_pose == "reach":
        paint_gouache_poly_onto(fig, [(154, 164), (244, 158), (308, 150), (310, 176), (242, 188), (154, 198)], robe_mid, "hide", seed + 45, blur_r=0.45)
        paint_gouache_poly_onto(fig, [(304, 146), (338, 142), (340, 164), (306, 168)], hand_col, "bone", seed + 46, blur_r=0.4)
        fx, fy = 332, 146
    elif arm_pose == "raise":
        paint_gouache_poly_onto(fig, [(160, 166), (242, 136), (296, 118), (302, 144), (240, 176), (168, 198)], robe_mid, "hide", seed + 47, blur_r=0.45)
        paint_gouache_poly_onto(fig, [(292, 114), (324, 108), (326, 132), (296, 138)], hand_col, "bone", seed + 48, blur_r=0.4)
        fx, fy = 318, 110
    else:
        paint_gouache_poly_onto(fig, [(140, 168), (226, 188), (258, 196), (250, 222), (196, 218), (134, 198)], robe_mid, "hide", seed + 49, blur_r=0.45)
        paint_gouache_poly_onto(fig, [(248, 194), (278, 196), (276, 216), (246, 214)], hand_col, "bone", seed + 50, blur_r=0.4)
        fx, fy = 270, 196

    if soul_fire:
        add_light_bloom(fig, fx, fy - 6, 44, 38, (76, 224, 236), alpha=175, blur_r=13.0)
        fl = Image.new("RGBA", (cw, ch), (0, 0, 0, 0))
        fd = ImageDraw.Draw(fl)
        # Organic multi-tongue wispy soul-flame (no geometric triangle!)
        fd.polygon([(fx - 11, fy + 6), (fx - 14, fy - 8), (fx - 5, fy - 26), (fx + 2, fy - 36), (fx + 8, fy - 18), (fx + 12, fy - 4), (fx + 7, fy + 8)], fill=(88, 228, 240, 205))
        fd.polygon([(fx - 6, fy + 4), (fx - 8, fy - 14), (fx - 1, fy - 28), (fx + 5, fy - 12), (fx + 4, fy + 5)], fill=(196, 252, 255, 232))
        fd.ellipse([fx - 16, fy - 24, fx - 10, fy - 16], fill=(156, 246, 252, 180))
        fd.ellipse([fx + 9, fy - 30, fx + 14, fy - 22], fill=(156, 246, 252, 170))
        fig.alpha_composite(fl.filter(ImageFilter.GaussianBlur(radius=2.0)))

    if not facing_right:
        fig = ImageOps.mirror(fig)
    return trim_rgba(fig, pad=4)


def build_lich_king_mentor(facing_right: bool = True, seed: int = 880) -> Image.Image:
    """
    Assemble the Ascended Lich King Mentor from transparent `pale_lich.brush`
    (`pale_lich_body`, `pale_lich_armor`, `pale_lich_head`, `pale_lich_helmet`) over royal
    dark-violet/obsidian Lich vestments, with articulated skeletal hands extended toward the fire (#38)!
    """
    lich_layers = [
        (*load_mod_sprite(MOD_DIR, "pale_lich.brush", "pale_lich_body"), 0, 0),
        (*load_mod_sprite(MOD_DIR, "pale_lich.brush", "pale_lich_armor"), 0, 0),
        (*load_mod_sprite(MOD_DIR, "pale_lich.brush", "pale_lich_head"), 0, 0),
        (*load_mod_sprite(MOD_DIR, "pale_lich.brush", "pale_lich_helmet"), 0, 0),
    ]
    bust = assemble_entity_bust(lich_layers, (260, 260), (130, 150), trim_pedestal_px=18)
    bust_2x = resize_premult(bust, (int(bust.width * 2.15), int(bust.height * 2.15)))

    cw, ch = bust_2x.width + 130, bust_2x.height + 150
    fig = Image.new("RGBA", (cw, ch), (0, 0, 0, 0))
    cx = bust_2x.width // 2 + 24
    y_hip = bust_2x.height - 34

    # Seated/crouched royal Lich dark-plum & gold-trimmed lower vestments
    paint_gouache_poly_onto(fig, [(cx - 92, y_hip - 12), (cx + 88, y_hip - 12), (cx + 124, ch - 18), (cx - 106, ch - 18)], (38, 26, 46), "hide", seed + 1, blur_r=0.5)
    for fi, fx in enumerate([cx - 46, cx, cx + 44]):
        paint_gouache_poly_onto(fig, [(fx - 14, y_hip + 4), (fx + 14, y_hip + 4), (fx + 24, ch - 22), (fx - 10, ch - 22)], (56, 38, 64) if fi % 2 == 0 else (28, 20, 34), "hide", seed + 5 + fi, blur_r=0.5, outline=False)

    fig.alpha_composite(bust_2x, (24, 0))

    # Extended tattered Lich sleeve + bare ivory skeletal forearm & finger-bones reaching right toward fire!
    sy = int(bust_2x.height * 0.58)
    paint_gouache_poly_onto(fig, [(cx + 28, sy), (cx + 112, sy + 14), (cx + 110, sy + 44), (cx + 22, sy + 36)], (48, 32, 56), "hide", seed + 12, blur_r=0.45)
    paint_gouache_poly_onto(fig, [(cx + 108, sy + 18), (cx + 162, sy + 22), (cx + 162, sy + 32), (cx + 108, sy + 30)], (204, 192, 166), "bone", seed + 14, blur_r=0.35)
    for fi, dy_f in enumerate([-9, -3, 4, 10]):
        paint_gouache_poly_onto(
            fig,
            [(cx + 158, sy + 24 + dy_f * 0.4), (cx + 190 - abs(dy_f), sy + 22 + dy_f), (cx + 190 - abs(dy_f), sy + 27 + dy_f), (cx + 158, sy + 29 + dy_f * 0.4)],
            (214, 202, 176), "bone", seed + 20 + fi, blur_r=0.3,
        )

    if not facing_right:
        fig = ImageOps.mirror(fig)
    return trim_rgba(fig, pad=4)


def add_anatomical_legs_to_bust(
    bust: Image.Image,
    scale: float = 2.15,
    tunic_rgb: Tuple[int, int, int] = (58, 48, 40),
    leg_rgb: Tuple[int, int, int] = (72, 60, 48),
    boot_rgb: Tuple[int, int, int] = (40, 32, 26),
    kneeling: bool = False,
    wide_colossus: bool = False,
    seed: int = 601,
) -> Image.Image:
    """Attach natural oil-painted tassets/tunic folds, articulated legs/greaves, and boots under any bust."""
    b_sc = resize_premult(bust, (max(12, int(round(bust.width * scale))), max(12, int(round(bust.height * scale)))))
    bw, bh = b_sc.size
    leg_h = int(round(bh * (0.30 if kneeling else 0.52)))
    fw, fh = bw + 48, bh + leg_h
    full = Image.new("RGBA", (fw, fh), (0, 0, 0, 0))
    cx = fw // 2
    y_hip = bh - 28
    w_k = 1.32 if wide_colossus else 1.0

    # Layered longer medieval surcoat / tassets + organic tapered thighs, knees, calves & grounded dark boots
    hw = int(54 * w_k)
    dk_leg = (max(16, int(leg_rgb[0] * 0.62)), max(16, int(leg_rgb[1] * 0.60)), max(16, int(leg_rgb[2] * 0.58)))
    dk_boot = (max(14, int(boot_rgb[0] * 0.72)), max(14, int(boot_rgb[1] * 0.70)), max(14, int(boot_rgb[2] * 0.68)))
    paint_gouache_poly_onto(full, [(cx - hw, y_hip - 8), (cx + hw, y_hip - 8), (cx + int(hw * 1.20), y_hip + 62), (cx + 8, y_hip + 54), (cx - 8, y_hip + 58), (cx - int(hw * 1.18), y_hip + 60)], tunic_rgb, "hide", seed + 1, blur_r=0.5)

    if kneeling:
        paint_gouache_poly_onto(full, [(cx - int(46 * w_k), y_hip + 36), (cx + int(48 * w_k), y_hip + 34), (cx + int(66 * w_k), fh - 12), (cx - int(54 * w_k), fh - 10)], dk_leg, "hide", seed + 2, blur_r=0.5)
        paint_gouache_poly_onto(full, [(cx - int(62 * w_k), fh - 26), (cx + int(22 * w_k), fh - 24), (cx + int(28 * w_k), fh - 6), (cx - int(66 * w_k), fh - 6)], dk_boot, "hide", seed + 3, blur_r=0.5)
    else:
        lw = int(25 * w_k)
        gap = int(11 * w_k)
        y_knee = y_hip + int((fh - y_hip) * 0.54)
        # Left leg (thigh -> knee -> calf -> dark leather boot)
        paint_gouache_poly_onto(full, [(cx - gap - lw, y_hip + 44), (cx - gap, y_hip + 44), (cx - gap - 3, y_knee + 8), (cx - gap - lw + 2, y_knee + 8)], dk_leg, "hide", seed + 4, blur_r=0.5)
        paint_gouache_poly_onto(full, [(cx - gap - lw + 1, y_knee + 2), (cx - gap - 3, y_knee + 2), (cx - gap - 5, fh - 24), (cx - gap - lw - 4, fh - 24)], dk_boot, "hide", seed + 6, blur_r=0.5)
        paint_gouache_poly_onto(full, [(cx - gap - lw - 12, fh - 28), (cx - gap - 3, fh - 28), (cx - gap - 1, fh - 8), (cx - gap - lw - 16, fh - 8)], (28, 22, 18), "hide", seed + 8, blur_r=0.5)
        # Right leg
        paint_gouache_poly_onto(full, [(cx + gap, y_hip + 44), (cx + gap + lw, y_hip + 44), (cx + gap + lw - 2, y_knee + 8), (cx + gap + 3, y_knee + 8)], dk_leg, "hide", seed + 5, blur_r=0.5)
        paint_gouache_poly_onto(full, [(cx + gap + 3, y_knee + 2), (cx + gap + lw - 1, y_knee + 2), (cx + gap + lw + 4, fh - 24), (cx + gap + 5, fh - 24)], dk_boot, "hide", seed + 7, blur_r=0.5)
        paint_gouache_poly_onto(full, [(cx + gap + 3, fh - 28), (cx + gap + lw + 12, fh - 28), (cx + gap + lw + 16, fh - 8), (cx + gap + 1, fh - 8)], (28, 22, 18), "hide", seed + 9, blur_r=0.5)

    # Subtle ambient ground shadow fade over lowest 22px of boots so feet sink organically into terrain!
    full.alpha_composite(b_sc, (24, 0))
    f_arr = np.array(full, dtype=np.float32, copy=True)
    for y in range(max(0, fh - 28), fh):
        tf = (y - (fh - 28)) / 28.0
        f_arr[y, :, :3] *= (1.0 - 0.42 * tf)
    return trim_rgba(Image.fromarray(np.clip(np.round(f_arr), 0, 255).astype(np.uint8), "RGBA"), pad=3)


def make_ghost_bust(body_id: str, head_id: str) -> Image.Image:
    """Load exact pure-spectral T2/T3 Ghost (`pale_ghost_bodies.brush` + `pale_ghost_heads.brush`, 0 armor/gold!)."""
    gb = load_mod_sprite(MOD_DIR, "pale_ghost_bodies.brush", body_id)
    gh = load_mod_sprite(MOD_DIR, "pale_ghost_heads.brush", head_id)
    return assemble_entity_bust([(*gb, 0, 0), (*gh, 0, 0)], trim_pedestal_px=26)


def make_living_brother_full(
    armor_id: str,
    head_id: str,
    helmet_id: Optional[str] = None,
    scale: float = 2.15,
    tunic_rgb: Tuple[int, int, int] = (64, 52, 42),
    leg_rgb: Tuple[int, int, int] = (74, 60, 46),
    custom_turban_rgb: Optional[Tuple[int, int, int]] = None,
    seed: int = 701,
) -> Image.Image:
    layers = [
        (*P.load_vanilla_sprite("bust_naked_body_01"), 0, 0),
        (*P.load_vanilla_sprite(armor_id), 0, 0),
        (*P.load_vanilla_sprite(head_id), 0, 0),
    ]
    if helmet_id:
        layers.append((*P.load_vanilla_sprite(helmet_id), 0, 0))
    bust = assemble_entity_bust(layers)
    if custom_turban_rgb is not None:
        # Paint authentic wrapped Southern Groom headcloth wrap over top of forehead (#43)
        bw, bh = bust.size
        wrap = Image.new("RGBA", (bw, bh + 16), (0, 0, 0, 0))
        wrap.alpha_composite(bust, (0, 16))
        cx = bw // 2 + 2
        paint_gouache_poly_onto(wrap, [(cx - 26, 16), (cx - 16, 4), (cx + 18, 4), (cx + 28, 18), (cx + 22, 34), (cx - 22, 32)], custom_turban_rgb, "hide", seed + 91, blur_r=0.4)
        paint_gouache_poly_onto(wrap, [(cx - 24, 22), (cx + 24, 20), (cx + 22, 32), (cx - 22, 32)], (168, 134, 82), "hide", seed + 92, blur_r=0.4)
        bust = trim_rgba(wrap, pad=2)
    return add_anatomical_legs_to_bust(bust, scale=scale, tunic_rgb=tunic_rgb, leg_rgb=leg_rgb, seed=seed)


def paint_campfire_or_candles(scene: Image.Image, cx: int, cy: int, scale: float = 1.0, candles: int = 0) -> None:
    if candles > 0:
        for ci in range(candles):
            ox = cx + (ci - (candles - 1) * 0.5) * 38 * scale
            # Brass candle holder saucer + dripping tallow wax cylinder
            paint_gouache_poly_onto(scene, [(ox - 16 * scale, cy + 4), (ox + 16 * scale, cy + 4), (ox + 12 * scale, cy - 4), (ox - 12 * scale, cy - 4)], (154, 122, 64), "iron", 300 + ci)
            paint_gouache_poly_onto(scene, [(ox - 8 * scale, cy - 2), (ox + 8 * scale, cy - 2), (ox + 7 * scale, cy - 52 * scale), (ox - 7 * scale, cy - 52 * scale)], (214, 198, 162), "bone", 310 + ci)
            add_light_bloom(scene, int(ox), int(cy - 64 * scale), int(105 * scale), int(85 * scale), (246, 162, 58), alpha=112, blur_r=24.0)
            fl = Image.new("RGBA", scene.size, (0, 0, 0, 0))
            fd = ImageDraw.Draw(fl)
            fd.polygon([(ox - 7 * scale, cy - 53 * scale), (ox, cy - 82 * scale), (ox + 7 * scale, cy - 53 * scale)], fill=(250, 174, 62, 238))
            fd.polygon([(ox - 3.5 * scale, cy - 55 * scale), (ox, cy - 72 * scale), (ox + 3.5 * scale, cy - 55 * scale)], fill=(255, 240, 172, 248))
            scene.alpha_composite(fl.filter(ImageFilter.GaussianBlur(radius=1.0)))
        return

    # Stone-ringed medieval campfire logs + glowing embers + organic flickering flame tongues
    for si in range(-3, 4):
        sx = cx + si * 22 * scale
        sy = cy + 12 * scale + abs(si) * 2
        paint_gouache_poly_onto(scene, [(sx - 12, sy - 7), (sx + 12, sy - 7), (sx + 14, sy + 8), (sx - 14, sy + 8)], (68, 66, 68), "obsidian", 315 + si)
    for li, (dx0, dy0, dx1, dy1) in enumerate([(-52, 8, 48, -10), (-44, -12, 52, 10), (-20, 12, 24, -16)]):
        paint_gouache_poly_onto(
            scene,
            [(cx + dx0 * scale, cy + dy0 * scale), (cx + dx1 * scale, cy + dy1 * scale), (cx + dx1 * scale, cy + (dy1 + 13) * scale), (cx + dx0 * scale, cy + (dy0 + 13) * scale)],
            (54, 38, 28), "hide", 325 + li,
        )
    add_light_bloom(scene, cx, int(cy - 34 * scale), int(220 * scale), int(155 * scale), (240, 132, 44), alpha=130, blur_r=34.0)
    fl = Image.new("RGBA", scene.size, (0, 0, 0, 0))
    fd = ImageDraw.Draw(fl)
    for fx_o, fh_o, fw_o in [(-24, 68, 17), (2, 92, 22), (24, 58, 16), (-10, 52, 14)]:
        fd.polygon([(cx + (fx_o - fw_o) * scale, cy), (cx + fx_o * scale, cy - fh_o * scale), (cx + (fx_o + fw_o) * scale, cy)], fill=(246, 138, 44, 218))
        fd.polygon([(cx + (fx_o - fw_o * 0.48) * scale, cy), (cx + fx_o * scale, cy - fh_o * 0.68 * scale), (cx + (fx_o + fw_o * 0.48) * scale, cy)], fill=(255, 220, 118, 236))
    scene.alpha_composite(fl.filter(ImageFilter.GaussianBlur(radius=1.8)))


# ---------------------------------------------------------------------------
# 4. Individual Scene Compositors for Events #30 .. #43 (§5.4 Groups E & F)
# ---------------------------------------------------------------------------

BANNER_SPECS = [
    (30, "evt_mentor_t2_ghost.jpg",          "pale_evt_mentor_t2_ghost",          "#30 Fading Spectral Blade in the Copper Basin"),
    (31, "evt_mentor_headless_oath.jpg",     "pale_evt_mentor_headless_oath",     "#31 Ancient Knightly Salute of the Headless Rider"),
    (32, "evt_mentor_skeleton_lord.jpg",     "pale_evt_mentor_skeleton_lord",     "#32 Kneeling Skeleton King Presenting Notched Blade"),
    (33, "evt_mentor_t3_ghost.jpg",          "pale_evt_mentor_t3_ghost",          "#33 Lunar Eclipse Resonance of the T3 Nether Reaper"),
    (34, "evt_mentor_heavy_zombie.jpg",      "pale_evt_mentor_heavy_zombie",      "#34 Flesh Colossus Lifting Broken-Axle Wagon in Mud"),
    (35, "evt_mentor_swift_spar.jpg",        "pale_evt_mentor_swift_spar",        "#35 Midnight Blade Spar of Blademaster & Bone-Blade"),
    (36, "evt_mentor_ranged_skeleton.jpg",   "pale_evt_mentor_ranged_skeleton",   "#36 Skeleton Archers Calibrating Bows on Foggy Ridge"),
    (37, "evt_mentor_afterlife_pact.jpg",    "pale_evt_mentor_afterlife_pact",    "#37 Twin-Candle Afterlife Pact Inside Command Tent"),
    (38, "evt_mentor_lich_cloak.jpg",        "pale_evt_mentor_lich_cloak",        "#38 Ascended Lich King by Campfire & Veteran's Cloak"),
    (39, "evt_mentor_tailor_anatomist.jpg",  "pale_evt_mentor_tailor_anatomist",  "#39 Tailor Stitching Zombie Shoulder & Anatomist"),
    (40, "evt_mentor_smith_miner_mason.jpg", "pale_evt_mentor_smith_miner_mason", "#40 Smith Forging Soul-Chains & Rock-Salt Quench"),
    (41, "evt_mentor_historian_peddler_noble.jpg", "pale_evt_mentor_historian_peddler_noble", "#41 Tomb-Stele Rubbing, Gold Coins & Merchant Ledger"),
    (42, "evt_mentor_executioner_manhunter.jpg",   "pale_evt_mentor_executioner_manhunter",   "#42 Executioner & Graverobber by Shackle Corpse-Cart"),
    (43, "evt_mentor_groom_saddles.jpg",     "pale_evt_mentor_groom_saddles",     "#43 Southern Groom Fitting Felt Pad on Undead Wyvern"),
]


def _compose_scene(num: int) -> Tuple[Image.Image, float, float]:
    """Compose supersampled 1280x512 dark-medieval narrative oil painting for banner `num` in 30..43."""

    if num == 30:
        # #30《镜中消散的幽刃》: Quiet moonlit night camp, copper water basin on tripod, Hooded Mentor channeling cyan soul-fire to T2 Soul-Reaver Ghost!
        sc = build_clean_environment_backdrop(
            "mod_src/integration/pale_sovereign/gfx/ui/screens/pale_sovereign_battle_moon.jpg",
            (0.02, 0.0, 0.98, 0.30), ground_col=(36, 42, 48), sky_tint=(0.82, 0.95, 1.12), horizon_y=310, seed=3000,
        )
        add_light_bloom(sc, 730, 290, 260, 185, (86, 212, 224), alpha=118, blur_r=38.0)

        # Hooded Necromancer Mentor on left reaching out with cyan soul-fire
        mentor = build_hooded_mentor(facing_right=True, with_staff=True, arm_pose="reach", soul_fire=True, seed=3001)
        m_oil = harmonize_figure_to_oil(mentor, scale=0.98, ambient_rgb=(36, 52, 66), rim_right_rgb=(116, 232, 244))
        place_grounded_actor(sc, m_oil, 320, 504, shadow_rx=105)

        # Pure-spectral T2 Soul-Reaver Ghost (0 armor/gold!) rising & rippling above copper basin
        g_t2 = make_ghost_bust("pale_ghost_soul_reaver_body_03", "pale_ghost_soul_reaver_head_01")
        g_oil = harmonize_figure_to_oil(g_t2, scale=2.38, flip_x=False, ambient_rgb=(98, 202, 216), rim_left_rgb=(188, 248, 255), spectral_alpha=0.88)
        place_grounded_actor(sc, g_oil, 855, 420, shadow_rx=70, ground_fog_rgb=(92, 196, 210))

        # Tripod stand + hammered copper basin + dark rippling water reflection
        for lx0, lx1 in [(545, 515), (610, 610), (675, 705)]:
            paint_gouache_poly_onto(sc, [(lx0 - 8, 412), (lx0 + 8, 412), (lx1 + 9, 510), (lx1 - 9, 510)], (58, 42, 30), "hide", 3005 + lx0)
        paint_gouache_poly_onto(sc, [(482, 376), (738, 376), (704, 426), (516, 426)], (168, 102, 54), "iron", 3011)
        paint_gouache_poly_onto(sc, [(500, 378), (720, 378), (704, 398), (516, 398)], (28, 68, 82), "iron", 3013)
        rip = Image.new("RGBA", sc.size, (0, 0, 0, 0))
        rd = ImageDraw.Draw(rip)
        for rx_r, ry_r in [(78, 8), (52, 5), (26, 3)]:
            rd.ellipse([610 - rx_r, 388 - ry_r, 610 + rx_r, 388 + ry_r], outline=(146, 236, 244, 155), width=2)
        sc.alpha_composite(rip.filter(ImageFilter.GaussianBlur(radius=0.8)))
        return sc, 95.0, 20.5

    elif num == 31:
        # #31《无首鞍上的旧誓》: Dusk camp paddock, tethered Undead Warhorse, dismounted Headless Horseman saluting vertically with broadsword before Hooded Mentor!
        sc = build_clean_environment_backdrop(
            "mod_src/integration/pale_sovereign/gfx/ui/screens/pale_sovereign_battle_field_out_4.jpg",
            (0.05, 0.0, 0.95, 0.34), ground_col=(48, 42, 38), sky_tint=(0.94, 0.88, 1.02), horizon_y=305, seed=3100,
        )
        # Wooden hitching post & rail on left + Undead Rotten Warhorse with 4 articulated equine skeletal/rotten legs & hooves!
        paint_gouache_poly_onto(sc, [(72, 290), (92, 290), (94, 485), (70, 485)], (70, 50, 36), "hide", 3101)
        paint_gouache_poly_onto(sc, [(60, 320), (310, 326), (310, 342), (60, 336)], (66, 48, 34), "hide", 3102)
        wh_layers = [
            (*load_mod_sprite(MOD_DIR, "pale_mounts.brush", "pale_mount_back_rotten_warhorse"), 0, 0),
            (*load_mod_sprite(MOD_DIR, "pale_mounts.brush", "pale_mount_front_rotten_warhorse"), 0, 0),
        ]
        wh_bust = resize_premult(assemble_entity_bust(wh_layers, (240, 230), (120, 125), 14), (310, 285))
        wh_canvas = Image.new("RGBA", (340, 410), (0, 0, 0, 0))
        # 4 slender equine legs (hind pair on right before flip_x, fore pair on left before flip_x)
        for li, (lx_top, lx_knee, lx_hoof, col_l) in enumerate([
            (88, 82, 78, (64, 56, 46)), (114, 108, 106, (82, 72, 58)),
            (208, 218, 210, (62, 54, 44)), (232, 242, 236, (80, 70, 56)),
        ]):
            paint_gouache_poly_onto(wh_canvas, [(lx_top - 9, 225), (lx_top + 9, 225), (lx_knee + 7, 315), (lx_knee - 7, 315)], col_l, "bone", 3120 + li, blur_r=0.4)
            paint_gouache_poly_onto(wh_canvas, [(lx_knee - 6, 310), (lx_knee + 6, 310), (lx_hoof + 5, 384), (lx_hoof - 5, 384)], col_l, "bone", 3130 + li, blur_r=0.4)
            paint_gouache_poly_onto(wh_canvas, [(lx_hoof - 9, 380), (lx_hoof + 8, 380), (lx_hoof + 10, 396), (lx_hoof - 11, 396)], (32, 28, 26), "iron", 3140 + li, blur_r=0.4)
        wh_canvas.alpha_composite(wh_bust, (15, 0))
        place_grounded_actor(sc, harmonize_figure_to_oil(trim_rgba(wh_canvas), flip_x=True, ambient_rgb=(54, 52, 60), rim_right_rgb=(196, 152, 98)), 255, 496, shadow_rx=140)

        # Dismounted Headless Horseman (`pale_headless_rider_body`, strictly empty neck!) at full knightly shoulder height saluting with broadsword
        hh_im, hh_m = load_mod_sprite(MOD_DIR, "pale_knights_ext.brush", "pale_headless_rider_body")
        hh_full = add_anatomical_legs_to_bust(
            assemble_entity_bust([(hh_im, hh_m, 0, 0)], (210, 220), (105, 120), 14),
            scale=2.72, tunic_rgb=(44, 42, 48), leg_rgb=(68, 70, 76), boot_rgb=(44, 44, 50), seed=3105,
        )
        place_grounded_actor(sc, harmonize_figure_to_oil(hh_full, ambient_rgb=(50, 52, 64), rim_left_rgb=(204, 156, 96), rim_right_rgb=(104, 218, 234)), 625, 504, shadow_rx=110)
        # Subtle cyan soul-wisp rising from empty gorget neck cavity + vertical knightly broadsword salute
        add_light_bloom(sc, 625, 198, 42, 28, (94, 218, 232), alpha=130, blur_r=14.0)
        paint_gouache_poly_onto(sc, [(634, 118), (643, 98), (652, 118), (649, 304), (637, 304)], (168, 174, 184), "iron", 3107, blur_r=0.35)
        paint_gouache_poly_onto(sc, [(612, 300), (674, 300), (674, 312), (612, 312)], (152, 124, 72), "iron", 3108, blur_r=0.35)
        paint_gouache_poly_onto(sc, [(636, 312), (650, 312), (652, 350), (634, 350)], (78, 56, 42), "iron", 3109, blur_r=0.35)

        # Hooded Necromancer Mentor facing the Headless Knight from right
        mentor = build_hooded_mentor(facing_right=False, with_staff=True, arm_pose="calm", soul_fire=False, seed=3111)
        place_grounded_actor(sc, harmonize_figure_to_oil(mentor, scale=0.98, ambient_rgb=(48, 44, 56), rim_left_rgb=(116, 214, 230)), 985, 504, shadow_rx=105)
        return sc, 95.0, 21.0

    elif num == 32:
        # #32《骷髅王的旧冠与沉默》: Dying campfire embers at night, kneeling Skeleton King presenting notched ancient broadsword horizontally to Hooded Mentor!
        sc = build_clean_environment_backdrop(
            "mod_src/integration/pale_sovereign/gfx/ui/screens/pale_sovereign_battle_embers.jpg",
            (0.05, 0.0, 0.95, 0.32), ground_col=(44, 36, 34), sky_tint=(0.96, 0.86, 0.84), horizon_y=312, seed=3200,
        )
        paint_campfire_or_candles(sc, 650, 474, scale=0.88)

        # Kneeling Skeleton King (`pale_skeleton_king_body` + `head`) lowered in royal crimson-umber surcoat
        sk_layers = [
            (*load_mod_sprite(MOD_DIR, "pale_tier.brush", "pale_skeleton_king_body"), 0, 0),
            (*load_mod_sprite(MOD_DIR, "pale_tier.brush", "pale_skeleton_king_head"), 0, 0),
        ]
        sk_full = add_anatomical_legs_to_bust(
            assemble_entity_bust(sk_layers), scale=2.22, tunic_rgb=(74, 38, 36), leg_rgb=(96, 86, 72), boot_rgb=(54, 48, 44), kneeling=True, seed=3201,
        )
        place_grounded_actor(sc, harmonize_figure_to_oil(sk_full, flip_x=True, ambient_rgb=(58, 46, 42), rim_right_rgb=(244, 152, 62)), 395, 502, shadow_rx=115)

        # Notched ancient steel broadsword presented horizontally across bony hands toward Mentor!
        paint_gouache_poly_onto(sc, [(430, 364), (685, 352), (708, 359), (682, 370), (572, 369), (566, 361), (558, 370), (430, 378)], (176, 182, 190), "iron", 3205, blur_r=0.35)
        paint_gouache_poly_onto(sc, [(444, 342), (456, 342), (456, 398), (444, 398)], (168, 134, 72), "iron", 3206, blur_r=0.35)
        paint_gouache_poly_onto(sc, [(475, 368), (502, 366), (502, 384), (475, 384)], (198, 186, 160), "bone", 3207, blur_r=0.35)
        paint_gouache_poly_onto(sc, [(585, 364), (612, 362), (612, 380), (585, 380)], (198, 186, 160), "bone", 3208, blur_r=0.35)

        # Standing Hooded Mentor on right looking down quietly at the offered blade
        mentor = build_hooded_mentor(facing_right=False, with_staff=True, arm_pose="calm", seed=3209)
        place_grounded_actor(sc, harmonize_figure_to_oil(mentor, scale=1.0, ambient_rgb=(54, 42, 46), rim_left_rgb=(244, 154, 64)), 940, 504, shadow_rx=108)
        return sc, 96.0, 20.0

    elif num == 33:
        # #33《冥镰与哀嚎的共鸣》: Blood-umbra Lunar Eclipse night moor, towering pure-spectral T3 Nether Reaper & Mourning Banshee + Hooded Mentor!
        sc = build_clean_environment_backdrop(
            "mod_src/integration/pale_sovereign/gfx/ui/screens/pale_sovereign_battle_tomb.jpg",
            (0.04, 0.0, 0.94, 0.30), ground_col=(34, 42, 50), sky_tint=(0.76, 0.88, 1.08), horizon_y=315, seed=3300,
        )
        # Blood-umbra Lunar Eclipse high in sky
        ec = Image.new("RGBA", sc.size, (0, 0, 0, 0))
        ed = ImageDraw.Draw(ec)
        ed.ellipse([610, 22, 762, 174], fill=(182, 208, 228, 138))
        ed.ellipse([634, 42, 744, 152], fill=(186, 92, 68, 190))
        ed.ellipse([644, 48, 738, 142], fill=(28, 24, 30, 236))
        sc.alpha_composite(ec.filter(ImageFilter.GaussianBlur(radius=2.8)))
        add_light_bloom(sc, 430, 285, 290, 200, (106, 218, 238), alpha=122, blur_r=40.0)

        # Pure-spectral T3 Mourning Banshee & T3 Nether-Scythe Reaper (0 armor/gold masks!)
        g_m = make_ghost_bust("pale_ghost_mourning_banshee_body_01", "pale_ghost_mourning_banshee_head_01")
        g_r = make_ghost_bust("pale_ghost_nether_reaper_body_02", "pale_ghost_nether_reaper_head_01")
        place_grounded_actor(sc, harmonize_figure_to_oil(g_m, scale=2.12, flip_x=True, ambient_rgb=(110, 206, 224), rim_right_rgb=(196, 248, 255), spectral_alpha=0.84), 245, 450, shadow_rx=65, ground_fog_rgb=(98, 196, 216))
        place_grounded_actor(sc, harmonize_figure_to_oil(g_r, scale=2.52, flip_x=True, ambient_rgb=(96, 198, 224), rim_right_rgb=(208, 250, 255), spectral_alpha=0.92), 510, 472, shadow_rx=85, ground_fog_rgb=(98, 196, 216))

        # Hooded Mentor raising skull staff on right + crystalline white frost rime spreading across foreground stones
        mentor = build_hooded_mentor(facing_right=False, with_staff=True, arm_pose="raise", soul_fire=True, seed=3305)
        place_grounded_actor(sc, harmonize_figure_to_oil(mentor, scale=0.99, ambient_rgb=(42, 56, 72), rim_left_rgb=(152, 238, 250)), 965, 504, shadow_rx=108, ground_fog_rgb=(168, 204, 224))
        return sc, 96.0, 20.0

    elif num == 34:
        # #34《尸山巨像与断轴大车》: Rain-lashed muddy rutted road, broken-axle timber supply wagon bogged in mud, T3 Flesh Colossus heaving it free!
        sc = build_clean_environment_backdrop(
            "mod_src/integration/pale_sovereign/gfx/ui/screens/pale_sovereign_battle_smoke.jpg",
            (0.05, 0.0, 0.95, 0.34), ground_col=(50, 44, 36), sky_tint=(0.82, 0.88, 0.94), horizon_y=295, seed=3400,
        )
        # Tilted wooden plank supply wagon + canvas tarp + iron bands + broken spoked wheel in muddy puddle
        paint_gouache_poly_onto(sc, [(150, 155), (675, 118), (695, 225), (140, 255)], (134, 122, 98), "hide", 3401)
        for pi, py_off in enumerate([0, 34, 68]):
            paint_gouache_poly_onto(sc, [(135, 232 + py_off), (705, 188 + py_off), (712, 224 + py_off), (142, 268 + py_off)], (84, 58, 38), "hide", 3403 + pi)
        for sx_b in (210, 420, 630):
            paint_gouache_poly_onto(sc, [(sx_b, 208), (sx_b + 14, 206), (sx_b + 20, 316), (sx_b + 6, 318)], (56, 58, 62), "iron", 3410 + sx_b)
        # Mud puddle & snapped wooden wheel at front-left
        paint_gouache_poly_onto(sc, [(180, 435), (520, 430), (550, 485), (150, 490)], (64, 68, 72), "iron", 3415, blur_r=2.0, alpha_scale=0.65)
        wh = Image.new("RGBA", sc.size, (0, 0, 0, 0))
        wd = ImageDraw.Draw(wh)
        wd.arc([230, 310, 425, 485], 155, 35, fill=(76, 52, 34, 248), width=18)
        for ang in (185, 230, 275, 325, 10):
            ra = math.radians(ang)
            wd.line([(328, 398), (328 + math.cos(ra) * 88, 398 + math.sin(ra) * 80)], fill=(70, 48, 32, 242), width=8)
        sc.alpha_composite(wh.filter(ImageFilter.GaussianBlur(radius=0.7)))

        # Massive T3 Flesh Colossus (`pale_colossus_body` + `head`) bracing thick shoulder & arms under rear wagon bed!
        col_l = [(*load_mod_sprite(MOD_DIR, "pale_tier.brush", "pale_colossus_body"), 0, 0), (*load_mod_sprite(MOD_DIR, "pale_tier.brush", "pale_colossus_head"), 0, 0)]
        col_full = add_anatomical_legs_to_bust(assemble_entity_bust(col_l), scale=2.45, tunic_rgb=(54, 56, 48), leg_rgb=(98, 108, 92), boot_rgb=(48, 46, 40), wide_colossus=True, seed=3421)
        place_grounded_actor(sc, harmonize_figure_to_oil(col_full, ambient_rgb=(62, 70, 64), rim_left_rgb=(152, 168, 166)), 665, 506, shadow_rx=145)

        # Rain-soaked living mercenary brother watching from right + diagonal rain streaks
        bro = make_living_brother_full("bust_body_25", "bust_head_03", "bust_helmet_08", scale=2.08, seed=3425)
        place_grounded_actor(sc, harmonize_figure_to_oil(bro, flip_x=True, ambient_rgb=(60, 66, 72), rim_left_rgb=(164, 178, 190)), 1025, 504, shadow_rx=102)
        rain = Image.new("RGBA", sc.size, (0, 0, 0, 0))
        rd = ImageDraw.Draw(rain)
        rng = np.random.default_rng(3431)
        for _ in range(110):
            rx, ry = int(rng.integers(0, W2)), int(rng.integers(0, H2))
            rd.line([(rx, ry), (rx - 20, ry + 58)], fill=(186, 198, 210, 66), width=2)
        sc.alpha_composite(rain.filter(ImageFilter.GaussianBlur(radius=0.65)))
        return sc, 94.0, 22.0

    elif num == 35:
        # #35《墓影与骨刃的午夜拆招》: Moonlit clearing, Bone-Blade & Grave-Shadow Blademaster crossing steel blades in silent spark shower + Hooded Mentor!
        sc = build_clean_environment_backdrop(
            "mod_src/integration/pale_sovereign/gfx/ui/screens/pale_sovereign_battle_moon.jpg",
            (0.05, 0.02, 0.92, 0.30), ground_col=(36, 40, 48), sky_tint=(0.80, 0.90, 1.08), horizon_y=312, seed=3500,
        )
        # Hooded Mentor on left guiding footwork with cyan soul-fire fingertip
        mentor = build_hooded_mentor(facing_right=True, with_staff=False, arm_pose="reach", soul_fire=True, seed=3501)
        place_grounded_actor(sc, harmonize_figure_to_oil(mentor, scale=0.96, ambient_rgb=(40, 50, 64), rim_right_rgb=(116, 228, 242)), 230, 504, shadow_rx=100)

        # T2 Bone-Blade Duelist vs T3 Grave-Shadow Blademaster lunging with clashing blades!
        bb_l = [(*load_mod_sprite(MOD_DIR, "pale_tier.brush", "pale_bone_blade_body"), 0, 0), (*load_mod_sprite(MOD_DIR, "pale_tier.brush", "pale_bone_blade_head"), 0, 0)]
        bm_l = [(*load_mod_sprite(MOD_DIR, "pale_tier.brush", "pale_blademaster_body"), 0, 0), (*load_mod_sprite(MOD_DIR, "pale_tier.brush", "pale_blademaster_head"), 0, 0)]
        bb_full = add_anatomical_legs_to_bust(assemble_entity_bust(bb_l), scale=2.12, tunic_rgb=(46, 44, 54), leg_rgb=(112, 102, 86), boot_rgb=(40, 38, 44), seed=3503)
        bm_full = add_anatomical_legs_to_bust(assemble_entity_bust(bm_l), scale=2.20, tunic_rgb=(40, 40, 50), leg_rgb=(64, 66, 74), boot_rgb=(36, 36, 42), seed=3505)
        place_grounded_actor(sc, harmonize_figure_to_oil(bb_full, flip_x=True, ambient_rgb=(46, 56, 70), rim_right_rgb=(220, 232, 246)), 590, 504, shadow_rx=100)
        place_grounded_actor(sc, harmonize_figure_to_oil(bm_full, flip_x=False, ambient_rgb=(46, 56, 70), rim_left_rgb=(220, 232, 246)), 975, 504, shadow_rx=105)

        # Tapered steel dueling blades crossing at (782, 252) + cold spark burst
        paint_gouache_poly_onto(sc, [(638, 336), (866, 174), (878, 180), (646, 346)], (188, 196, 208), "iron", 3507, blur_r=0.3)
        paint_gouache_poly_onto(sc, [(926, 336), (698, 174), (686, 180), (918, 346)], (182, 190, 202), "iron", 3509, blur_r=0.3)
        add_light_bloom(sc, 782, 252, 88, 72, (182, 226, 248), alpha=152, blur_r=16.0)
        sp = Image.new("RGBA", sc.size, (0, 0, 0, 0))
        spd = ImageDraw.Draw(sp)
        for dx_s, dy_s in [(-42, -28), (46, -34), (-48, 24), (38, 32), (10, -48), (-14, 42), (54, 6), (-52, -6)]:
            spd.line([(782, 252), (782 + dx_s, 252 + dy_s)], fill=(238, 248, 255, 238), width=3)
        sc.alpha_composite(sp.filter(ImageFilter.GaussianBlur(radius=0.55)))
        return sc, 96.0, 20.5

    elif num == 36:
        # #36《雾坡上的骨箭校准》: Heavy white dawn fog on ridge, two Skeleton Archers drawing curved warbows into mist + Hooded Mentor & arrow quiver!
        sc = build_clean_environment_backdrop(
            "mod_src/integration/pale_sovereign/gfx/ui/screens/pale_sovereign_battle_smoke.jpg",
            (0.08, 0.04, 0.92, 0.36), ground_col=(58, 62, 62), sky_tint=(0.94, 1.00, 1.05), horizon_y=308, seed=3600,
        )
        add_light_bloom(sc, 1020, 225, 360, 195, (212, 224, 232), alpha=125, blur_r=46.0)

        # Hooded Mentor behind archers on left
        mentor = build_hooded_mentor(facing_right=True, with_staff=True, arm_pose="calm", seed=3601)
        place_grounded_actor(sc, harmonize_figure_to_oil(mentor, scale=0.96, ambient_rgb=(74, 84, 94), rim_right_rgb=(202, 218, 228)), 235, 504, shadow_rx=102, ground_fog_rgb=(172, 184, 192))

        # Two Ranged Skeletons (`pale_skeleton_archer_*`) aiming right into dawn fog + ridge boulder w/ quiver & bone-wax pot
        paint_gouache_poly_onto(sc, [(420, 426), (520, 418), (540, 496), (402, 498)], (76, 78, 80), "obsidian", 3602)
        paint_gouache_poly_onto(sc, [(450, 355), (484, 352), (476, 430), (442, 432)], (96, 68, 44), "hide", 3603)  # Open quiver

        for ai, (ax, ay_b, asc, hd_i) in enumerate([(605, 504, 2.12, "01"), (885, 490, 1.90, "03")]):
            ar_l = [
                (*load_mod_sprite(MOD_DIR, "pale_undead_bodies.brush", f"pale_skeleton_archer_body_0{ai+1}"), 0, 0),
                (*load_mod_sprite(MOD_DIR, "pale_undead_details.brush", f"pale_skeleton_archer_body_0{ai+1}_detail_01"), 0, 0),
                (*load_mod_sprite(MOD_DIR, "pale_undead_heads.brush", f"pale_skeleton_archer_head_{hd_i}"), 0, 0),
            ]
            ar_full = add_anatomical_legs_to_bust(assemble_entity_bust(ar_l), scale=asc, tunic_rgb=(58, 52, 48), leg_rgb=(126, 114, 94), boot_rgb=(48, 42, 36), seed=3605 + ai)
            place_grounded_actor(sc, harmonize_figure_to_oil(ar_full, flip_x=True, ambient_rgb=(82, 94, 104), rim_right_rgb=(214, 228, 238)), ax, ay_b, shadow_rx=95, ground_fog_rgb=(176, 188, 196))
            bx = ax + int(62 * asc / 2.1)
            by = ay_b - int(225 * asc / 2.1)
            bw_im = Image.new("RGBA", sc.size, (0, 0, 0, 0))
            bwd = ImageDraw.Draw(bw_im)
            bwd.arc([bx - 38, by - 96, bx + 44, by + 96], 280, 80, fill=(92, 64, 40, 246), width=8)
            bwd.line([(bx + 6, by - 90), (bx - 24, by), (bx + 6, by + 90)], fill=(208, 204, 192, 205), width=2)
            bwd.line([(bx - 24, by), (bx + 80, by - 6)], fill=(198, 188, 164, 244), width=4)
            sc.alpha_composite(bw_im.filter(ImageFilter.GaussianBlur(radius=0.45)))
            add_light_bloom(sc, ax + 14, by - 42, 22, 16, (108, 228, 244), alpha=155, blur_r=8.0)
        return sc, 92.0, 26.0

    elif num == 37:
        # #37《烛火下的身后契》: Dark canvas command tent interior, bold mercenary veteran & Hooded Mentor across plank desk with twin candles & contract!
        sc = build_clean_environment_backdrop(
            "mod_src/integration/pale_sovereign/gfx/ui/screens/pale_sovereign_camp_loading.jpg",
            (0.10, 0.02, 0.88, 0.28), ground_col=(48, 36, 28), sky_tint=(0.94, 0.84, 0.74), horizon_y=325, interior_mode="tent", seed=3700,
        )
        add_light_bloom(sc, 640, 315, 290, 200, (246, 164, 62), alpha=125, blur_r=38.0)

        vet = make_living_brother_full("bust_body_10", "bust_head_04", None, scale=2.22, tunic_rgb=(74, 54, 40), seed=3701)
        place_grounded_actor(sc, harmonize_figure_to_oil(vet, flip_x=True, ambient_rgb=(62, 46, 36), rim_right_rgb=(250, 180, 84)), 340, 512, shadow_rx=110)

        mentor = build_hooded_mentor(facing_right=False, with_staff=False, arm_pose="reach", soul_fire=False, seed=3703)
        place_grounded_actor(sc, harmonize_figure_to_oil(mentor, scale=1.0, ambient_rgb=(54, 40, 44), rim_left_rgb=(250, 176, 80)), 940, 512, shadow_rx=110)

        # Heavy oak field table + unrolled parchment contract w/ crimson wax seal + inkpot/quill + 2 lit candles!
        paint_gouache_poly_onto(sc, [(360, 402), (920, 402), (960, 512), (320, 512)], (72, 50, 34), "hide", 3705)
        paint_gouache_poly_onto(sc, [(520, 410), (760, 408), (782, 462), (498, 464)], (210, 192, 152), "bone", 3707)
        paint_gouache_poly_onto(sc, [(718, 442), (738, 442), (740, 454), (716, 454)], (158, 38, 34), "hide", 3708)  # Red wax seal
        paint_campfire_or_candles(sc, 640, 408, scale=1.10, candles=2)
        return sc, 96.0, 19.5

    elif num == 38:
        # #38《登阶后的体温》: Cold snowy night campfire, Ascended Lich King Mentor (`pale_lich.brush`) stretching bare finger-bones to fire + veteran offering cloak!
        sc = build_clean_environment_backdrop(
            "mod_src/integration/pale_sovereign/gfx/ui/screens/pale_sovereign_battle_snow_out_2.jpg",
            (0.06, 0.02, 0.94, 0.32), ground_col=(56, 62, 72), sky_tint=(0.82, 0.90, 1.06), horizon_y=310, seed=3800,
        )
        # Ascended Lich King Mentor seated/crouched on left stretching bony fingers toward fire!
        lich = build_lich_king_mentor(facing_right=True, seed=3801)
        lich_oil = harmonize_figure_to_oil(lich, scale=0.92, ambient_rgb=(46, 52, 68), rim_right_rgb=(248, 154, 64), rim_left_rgb=(104, 214, 236))
        place_grounded_actor(sc, lich_oil, 355, 504, shadow_rx=125)

        paint_campfire_or_candles(sc, 640, 470, scale=0.98)

        # Grizzled veteran mercenary brother on right respectfully holding out a folded dry wool travel cloak!
        old_bro = make_living_brother_full("bust_body_34", "bust_head_05", None, scale=2.16, tunic_rgb=(68, 54, 42), seed=3805)
        place_grounded_actor(sc, harmonize_figure_to_oil(old_bro, flip_x=False, ambient_rgb=(58, 50, 48), rim_left_rgb=(248, 158, 68)), 955, 504, shadow_rx=110)
        # Folded heavy brown wool cloak draped over the veteran's outstretched forearms
        paint_gouache_poly_onto(sc, [(768, 316), (884, 306), (892, 422), (835, 434), (758, 408)], (102, 76, 54), "hide", 3807)
        paint_gouache_poly_onto(sc, [(780, 324), (874, 316), (876, 350), (776, 356)], (124, 94, 66), "hide", 3808)
        return sc, 97.0, 20.5

    elif num == 39:
        # #39《裁缝针脚与解剖刀》: Lantern-lit workshop tent, Tailor stitching grey-green permanent zombie shoulder + Anatomist w/ tools + Hooded Mentor!
        sc = build_clean_environment_backdrop(
            "mod_src/integration/pale_sovereign/gfx/ui/screens/pale_sovereign_camp_loading.jpg",
            (0.12, 0.02, 0.88, 0.28), ground_col=(50, 40, 32), sky_tint=(0.94, 0.86, 0.78), horizon_y=320, interior_mode="workshop", seed=3900,
        )
        # Hanging brass oil lantern at top center casting warm amber pool
        paint_gouache_poly_onto(sc, [(626, 0), (634, 0), (634, 64), (626, 64)], (64, 60, 56), "iron", 3900)
        paint_gouache_poly_onto(sc, [(610, 62), (650, 62), (644, 112), (616, 112)], (176, 134, 66), "iron", 3901)
        add_light_bloom(sc, 630, 96, 260, 180, (248, 176, 76), alpha=130, blur_r=34.0)

        # Anatomist on left beside surgical instrument tray
        anat = make_living_brother_full("bust_body_10", "bust_head_06", None, scale=2.04, tunic_rgb=(58, 50, 44), seed=3902)
        place_grounded_actor(sc, harmonize_figure_to_oil(anat, flip_x=True, ambient_rgb=(62, 52, 44), rim_right_rgb=(244, 178, 86)), 215, 506, shadow_rx=98)
        paint_gouache_poly_onto(sc, [(295, 418), (435, 418), (445, 510), (285, 510)], (72, 50, 34), "hide", 3903)
        paint_gouache_poly_onto(sc, [(320, 406), (395, 406), (402, 420), (314, 420)], (176, 182, 188), "iron", 3904)  # Surgical tray & scalpel

        # Seated Stitched Permanent Zombie (`pale_summon_zombie_1_*`) in center + Tailor stitching shoulder
        zom_l = [(*load_mod_sprite(MOD_DIR, "pale_ranged_art.brush", "pale_summon_zombie_1_body"), 0, 0), (*load_mod_sprite(MOD_DIR, "pale_ranged_art.brush", "pale_summon_zombie_1_head"), 0, 0)]
        zom_full = add_anatomical_legs_to_bust(assemble_entity_bust(zom_l), scale=2.12, tunic_rgb=(56, 56, 48), leg_rgb=(104, 114, 96), kneeling=True, seed=3905)
        place_grounded_actor(sc, harmonize_figure_to_oil(zom_full, ambient_rgb=(68, 76, 62), rim_right_rgb=(240, 178, 88)), 545, 506, shadow_rx=105)

        tailor = make_living_brother_full("bust_body_25", "bust_head_02", None, scale=2.08, tunic_rgb=(84, 64, 46), seed=3907)
        place_grounded_actor(sc, harmonize_figure_to_oil(tailor, flip_x=False, ambient_rgb=(66, 56, 46), rim_left_rgb=(246, 182, 92)), 785, 506, shadow_rx=100)

        # Hooded Necromancer Mentor observing from right
        mentor = build_hooded_mentor(facing_right=False, with_staff=True, arm_pose="calm", seed=3909)
        place_grounded_actor(sc, harmonize_figure_to_oil(mentor, scale=0.95, ambient_rgb=(54, 44, 50), rim_left_rgb=(234, 170, 82)), 1065, 506, shadow_rx=102)
        return sc, 94.0, 21.0

    elif num == 40:
        # #40《铁砧上的锁魂链与矿盐窖》: Dark stone forge, Blacksmith forging glowing brass/iron Soul-Chains on anvil, rock-salt crate & Hooded Mentor cyan soul-fire!
        sc = build_clean_environment_backdrop(
            "mod_src/integration/pale_sovereign/gfx/ui/screens/pale_sovereign_battle_embers.jpg",
            (0.10, 0.02, 0.90, 0.30), ground_col=(44, 42, 44), sky_tint=(0.90, 0.88, 0.96), horizon_y=320, interior_mode="forge", seed=4000,
        )
        # Glowing stone coal hearth on far left + dual orange-forge / cyan-soulfire bloom over anvil
        paint_gouache_poly_onto(sc, [(20, 215), (210, 215), (225, 485), (15, 485)], (54, 50, 52), "obsidian", 4001)
        paint_gouache_poly_onto(sc, [(55, 295), (175, 295), (180, 375), (50, 375)], (236, 112, 36), "iron", 4002, blur_r=1.4)
        add_light_bloom(sc, 580, 345, 220, 155, (246, 134, 46), alpha=125, blur_r=30.0)
        add_light_bloom(sc, 705, 295, 160, 120, (92, 226, 244), alpha=125, blur_r=26.0)

        # Blacksmith with hammer/tongs on left + Hooded Mentor channeling cyan soul-fire on right
        smith = make_living_brother_full("bust_body_52", "bust_head_05", None, scale=2.20, tunic_rgb=(76, 52, 36), seed=4003)
        place_grounded_actor(sc, harmonize_figure_to_oil(smith, flip_x=True, ambient_rgb=(68, 52, 44), rim_right_rgb=(248, 148, 56)), 320, 506, shadow_rx=112)

        mentor = build_hooded_mentor(facing_right=False, with_staff=False, arm_pose="reach", soul_fire=True, seed=4005)
        place_grounded_actor(sc, harmonize_figure_to_oil(mentor, scale=0.99, ambient_rgb=(46, 54, 68), rim_left_rgb=(122, 236, 248)), 985, 506, shadow_rx=108)

        # Horned iron anvil + glowing red-gold Soul-Chain links + timber crate brimming with white-blue rock-salt crystals!
        paint_gouache_poly_onto(sc, [(465, 382), (755, 382), (710, 442), (735, 508), (505, 508), (528, 442)], (62, 66, 74), "iron", 4007)
        for ci, cx_c in enumerate(range(535, 705, 28)):
            paint_gouache_poly_onto(sc, [(cx_c - 12, 366), (cx_c + 12, 366), (cx_c + 14, 384), (cx_c - 14, 384)], (246, 162, 60) if ci % 2 == 0 else (142, 234, 246), "iron", 4010 + ci, blur_r=0.45)
        paint_gouache_poly_onto(sc, [(775, 422), (905, 422), (915, 508), (765, 508)], (82, 58, 38), "hide", 4020)
        paint_gouache_poly_onto(sc, [(786, 396), (826, 376), (866, 382), (896, 404), (888, 428), (792, 428)], (202, 220, 232), "bone", 4022)
        return sc, 96.0, 20.5

    elif num == 41:
        # #41《古币拓片与行商的账本》: Lantern-lit study tent, Historian, Merchant/Noble & Hooded Mentor around oak table with stele rubbing, ledger & gold coins!
        sc = build_clean_environment_backdrop(
            "mod_src/integration/pale_sovereign/gfx/ui/screens/pale_sovereign_camp_loading.jpg",
            (0.15, 0.02, 0.85, 0.26), ground_col=(48, 38, 32), sky_tint=(0.92, 0.86, 0.78), horizon_y=325, interior_mode="study", seed=4100,
        )
        add_light_bloom(sc, 640, 295, 275, 185, (244, 178, 78), alpha=122, blur_r=34.0)

        hist = make_living_brother_full("bust_body_10", "bust_head_01", None, scale=2.10, tunic_rgb=(66, 56, 46), seed=4101)
        merch = make_living_brother_full("bust_body_25", "bust_head_02", None, scale=2.12, tunic_rgb=(96, 46, 38), custom_turban_rgb=(124, 38, 42), seed=4103)
        place_grounded_actor(sc, harmonize_figure_to_oil(hist, flip_x=True, ambient_rgb=(64, 54, 44), rim_right_rgb=(246, 186, 92)), 255, 510, shadow_rx=102)
        place_grounded_actor(sc, harmonize_figure_to_oil(merch, flip_x=True, ambient_rgb=(68, 54, 44), rim_right_rgb=(246, 186, 92)), 525, 510, shadow_rx=105)

        mentor = build_hooded_mentor(facing_right=False, with_staff=False, arm_pose="reach", seed=4105)
        place_grounded_actor(sc, harmonize_figure_to_oil(mentor, scale=0.98, ambient_rgb=(54, 44, 50), rim_left_rgb=(246, 182, 88)), 985, 510, shadow_rx=108)

        # Wide oak table + dark charcoal tomb-stele rubbing + open parchment ledger + ancient gold coins + brass lantern
        paint_gouache_poly_onto(sc, [(310, 404), (950, 404), (990, 512), (270, 512)], (76, 54, 36), "hide", 4107)
        paint_gouache_poly_onto(sc, [(395, 412), (595, 408), (612, 472), (378, 476)], (64, 62, 60), "obsidian", 4109)
        paint_gouache_poly_onto(sc, [(670, 410), (855, 412), (872, 472), (658, 470)], (212, 196, 154), "bone", 4111)
        for gx_c, gy_c in [(632, 434), (646, 444), (624, 450), (642, 458)]:
            paint_gouache_poly_onto(sc, [(gx_c - 9, gy_c - 5), (gx_c + 9, gy_c - 5), (gx_c + 9, gy_c + 5), (gx_c - 9, gy_c + 5)], (228, 184, 66), "iron", 4115 + gx_c)
        return sc, 95.0, 20.5

    elif num == 42:
        # #42《镣铐、囚车与刽子手的眼力》: Dusk corpse/prisoner cart & hanging shackles, Executioner appraising sturdy Grave-Guard Skeleton + Hooded Mentor!
        sc = build_clean_environment_backdrop(
            "mod_src/integration/pale_sovereign/gfx/ui/screens/pale_sovereign_battle_field_out_4.jpg",
            (0.06, 0.0, 0.94, 0.34), ground_col=(46, 42, 40), sky_tint=(0.88, 0.86, 0.96), horizon_y=306, seed=4200,
        )
        # Iron-barred wooden prisoner/corpse cage cart + spoked wheel + hanging iron shackles on left
        paint_gouache_poly_onto(sc, [(24, 168), (302, 182), (296, 398), (18, 388)], (68, 48, 34), "hide", 4201)
        paint_gouache_poly_onto(sc, [(36, 196), (284, 208), (280, 362), (32, 352)], (28, 24, 26), "obsidian", 4202)
        for bx_bar in range(58, 280, 36):
            paint_gouache_poly_onto(sc, [(bx_bar, 194), (bx_bar + 8, 194), (bx_bar + 8, 364), (bx_bar, 364)], (72, 76, 82), "iron", 4203 + bx_bar)
        wh = Image.new("RGBA", sc.size, (0, 0, 0, 0))
        ImageDraw.Draw(wh).ellipse([90, 345, 250, 495], outline=(72, 50, 34, 248), width=16)
        sc.alpha_composite(wh.filter(ImageFilter.GaussianBlur(radius=0.7)))

        # Burly Executioner / Manhunter + sturdy armored Grave-Guard Skeleton (`pale_grave_guard_*`) + Hooded Mentor
        exec_bro = make_living_brother_full("bust_body_34", "bust_head_05", "bust_helmet_14", scale=2.14, tunic_rgb=(50, 42, 42), seed=4211)
        place_grounded_actor(sc, harmonize_figure_to_oil(exec_bro, flip_x=True, ambient_rgb=(58, 52, 54), rim_right_rgb=(220, 164, 98)), 405, 504, shadow_rx=105)

        gg_l = [(*load_mod_sprite(MOD_DIR, "pale_tier.brush", "pale_grave_guard_body"), 0, 0), (*load_mod_sprite(MOD_DIR, "pale_tier.brush", "pale_grave_guard_head"), 0, 0)]
        gg_full = add_anatomical_legs_to_bust(assemble_entity_bust(gg_l), scale=2.18, tunic_rgb=(54, 50, 48), leg_rgb=(98, 92, 82), boot_rgb=(46, 44, 44), seed=4213)
        place_grounded_actor(sc, harmonize_figure_to_oil(gg_full, flip_x=False, ambient_rgb=(60, 58, 64), rim_left_rgb=(216, 164, 102)), 705, 504, shadow_rx=106)

        mentor = build_hooded_mentor(facing_right=False, with_staff=True, arm_pose="calm", seed=4215)
        place_grounded_actor(sc, harmonize_figure_to_oil(mentor, scale=0.98, ambient_rgb=(50, 46, 56), rim_left_rgb=(198, 158, 102)), 1015, 504, shadow_rx=106)
        return sc, 95.0, 21.0

    else:
        # #43《给亡骨备鞍的南境马夫》: Warm oil-lamp-lit night saddle yard, finalized P3 T3 Undead Wyvern w/ felt-lined `wyvern_hide_saddle`, Southern Groom & Hooded Mentor!
        sc = build_clean_environment_backdrop(
            "mod_src/integration/pale_sovereign/gfx/ui/screens/pale_sovereign_battle_desert_out_2.jpg",
            (0.06, 0.0, 0.94, 0.30), ground_col=(54, 44, 36), sky_tint=(0.82, 0.86, 0.98), horizon_y=308, seed=4300,
        )
        add_light_bloom(sc, 605, 290, 265, 185, (248, 174, 74), alpha=128, blur_r=34.0)

        # Finalized P3 T3 Undead Wyvern (`pale_mounts_wyvern.brush` + `wyvern_hide_saddle`) at generous hero scale!
        wyv_layers = [
            (*load_mod_sprite(P3_DIR, "pale_mounts_wyvern.brush", "pale_mount_back_undead_wyvern"), 0, 0),
            (*load_mod_sprite(P3_DIR, "pale_mounts_wyvern.brush", "pale_mount_saddle_undead_wyvern"), 0, 0),
            (*load_mod_sprite(P3_DIR, "pale_marmor_wyvern.brush", "pale_marmor_back_wyvern_hide_saddle"), 0, 0),
            (*load_mod_sprite(P3_DIR, "pale_mounts_wyvern.brush", "pale_mount_front_undead_wyvern"), 0, 0),
            (*load_mod_sprite(P3_DIR, "pale_marmor_wyvern.brush", "pale_marmor_front_wyvern_hide_saddle"), 0, 0),
        ]
        wyv_bust = assemble_entity_bust(wyv_layers, (260, 230), (130, 130), trim_pedestal_px=12)
        wyv_oil = harmonize_figure_to_oil(wyv_bust, scale=3.05, flip_x=True, ambient_rgb=(58, 56, 62), rim_right_rgb=(248, 180, 84))
        place_grounded_actor(sc, wyv_oil, 315, 494, shadow_rx=165)

        # Timber saddle-rack sawhorse + thick stitched Southern felt saddle pad & leather straps + glowing brass lamp
        paint_gouache_poly_onto(sc, [(540, 368), (748, 368), (768, 506), (740, 506), (724, 402), (564, 402), (548, 506), (520, 506)], (78, 54, 36), "hide", 4303)
        paint_gouache_poly_onto(sc, [(570, 334), (718, 334), (734, 412), (554, 412)], (152, 122, 78), "hide", 4305)
        paint_gouache_poly_onto(sc, [(626, 334), (662, 334), (666, 424), (622, 424)], (84, 54, 34), "hide", 4306)  # Leather cinch strap

        # Southern Groom (wrapped desert headcloth turban) + Hooded Necromancer Mentor inspecting the saddle fit
        groom = make_living_brother_full("bust_body_25", "bust_head_04", None, scale=2.12, tunic_rgb=(88, 66, 46), custom_turban_rgb=(196, 178, 142), seed=4307)
        place_grounded_actor(sc, harmonize_figure_to_oil(groom, flip_x=False, ambient_rgb=(66, 56, 46), rim_left_rgb=(248, 184, 88)), 815, 504, shadow_rx=104)

        mentor = build_hooded_mentor(facing_right=False, with_staff=True, arm_pose="calm", seed=4309)
        place_grounded_actor(sc, harmonize_figure_to_oil(mentor, scale=0.98, ambient_rgb=(52, 46, 56), rim_left_rgb=(242, 172, 82)), 1055, 504, shadow_rx=106)
        return sc, 96.0, 20.5


# ---------------------------------------------------------------------------
# 5. Edge-Preserving 1.7.12 Post-JPEG Calibrator (p90-p10 [80,112], LapRMS [35,45])
# ---------------------------------------------------------------------------

def measure_banner_metrics(im640: Image.Image) -> dict:
    arr = np.asarray(im640.convert("RGB"), dtype=np.float32)
    y = 0.299 * arr[:, :, 0] + 0.587 * arr[:, :, 1] + 0.114 * arr[:, :, 2]
    p10, p50, p90 = np.percentile(y, [10, 50, 90])
    lap = -4.0 * y[1:-1, 1:-1] + y[:-2, 1:-1] + y[2:, 1:-1] + y[1:-1, :-2] + y[1:-1, 2:]
    lap_rms = float(np.sqrt(np.mean(lap * lap)))
    return {
        "p10": round(float(p10), 2),
        "median_y": round(float(p50), 2),
        "p90": round(float(p90), 2),
        "p90_p10": round(float(p90 - p10), 2),
        "lap_rms": round(lap_rms, 2),
    }


def calibrate_and_save_banner_640x256(
    scene_1280: Image.Image,
    out_jpg: Path,
    target_span: float = 95.0,
    target_p10: float = 20.5,
    target_lap: float = 39.6,
    seed: int = 701,
) -> Tuple[Image.Image, dict]:
    """
    Downsample 1280x512 -> 640x256 via Lanczos and converge post-JPEG luminance span & brushstroke
    micro-contrast using 1.7.12 black-point-anchored tonal mapping + edge-weighted oil bristle accent
    (zero uniform Gaussian salt noise!).
    """
    im1x = scene_1280.convert("RGB").resize((BW, BH), Image.Resampling.LANCZOS)
    base = np.asarray(im1x, dtype=np.float32)

    rng_c = np.random.default_rng(seed + 77)
    gf = rng_c.standard_normal((BH, BW)).astype(np.float32)
    fine_linen = 0.58 * gf + 0.28 * np.roll(gf, 1, axis=1) + 0.14 * np.roll(gf, 1, axis=0)
    fine_linen = (fine_linen - float(np.mean(fine_linen))) / (float(np.std(fine_linen)) + 1e-6)

    oil_grain = (
        directional_bristle(BH, BW, angle_deg=12.0, seed=seed, scale=2) * 0.46
        + directional_bristle(BH, BW, angle_deg=-78.0, seed=seed + 19, scale=2) * 0.22
        + fine_linen * 0.52
    )
    oil_grain /= (float(np.std(oil_grain)) + 1e-6)

    y0 = 0.299 * base[:, :, 0] + 0.587 * base[:, :, 1] + 0.114 * base[:, :, 2]
    gy, gx = np.gradient(y0)
    yn0 = np.clip(y0 / 255.0, 0.0, 1.0)
    mid_w = np.clip(3.6 * yn0 * (1.0 - 0.82 * yn0), 0.35, 1.0)
    edge_w = np.clip(0.42 + 0.58 * np.clip(np.hypot(gx, gy) / 13.0, 0.0, 1.0), 0.42, 1.0) * mid_w

    gain_span = 1.0
    lift_p10 = 0.0
    detail_k = 0.0
    out_jpg.parent.mkdir(parents=True, exist_ok=True)
    jpg_bytes = b""
    best_bytes = b""
    best_err = 1e9

    for _ in range(16):
        y = 0.299 * base[:, :, 0] + 0.587 * base[:, :, 1] + 0.114 * base[:, :, 2]
        p10_c, p90_c = np.percentile(y, [10, 90])
        sp_c = max(12.0, float(p90_c - p10_c))
        y_map = (y - p10_c) * ((target_span * gain_span) / sp_c) + (target_p10 + lift_p10)
        y_map = 6.0 + np.maximum(0.0, y_map - 6.0)
        over = np.maximum(0.0, y_map - 218.0)
        y_map = np.minimum(y_map, 218.0) + 34.0 * (1.0 - np.exp(-over / 34.0))

        ratio = y_map / np.maximum(y, 3.0)
        work = np.clip(base * (0.12 + 0.88 * ratio[:, :, None]) + (y_map - y)[:, :, None] * 0.12, 0.0, 255.0)

        if detail_k < -0.005:
            rad = min(1.55, 0.35 + (-detail_k) * 0.55)
            blur = np.asarray(Image.fromarray(np.round(work).astype(np.uint8), "RGB").filter(ImageFilter.GaussianBlur(radius=rad)), dtype=np.float32)
            mix = min(0.96, (-detail_k) * 0.58)
            work = work * (1.0 - mix) + blur * mix
        elif detail_k > 0.005:
            blur = np.asarray(Image.fromarray(np.round(work).astype(np.uint8), "RGB").filter(ImageFilter.GaussianBlur(radius=0.90)), dtype=np.float32)
            high = work - blur
            work = np.clip(work + high * (detail_k * 1.35) + (oil_grain * edge_w * detail_k * 4.2)[:, :, None], 0.0, 255.0)

        buf = io.BytesIO()
        Image.fromarray(np.clip(np.round(work), 0, 255).astype(np.uint8), "RGB").save(
            buf, format="JPEG", quality=92, subsampling=0, optimize=True
        )
        jpg_bytes = buf.getvalue()
        reloaded = Image.open(io.BytesIO(jpg_bytes)).convert("RGB")
        m = measure_banner_metrics(reloaded)

        err = abs(m["lap_rms"] - target_lap) * 2.0 + abs(m["p90_p10"] - target_span) * 0.5 + abs(m["p10"] - target_p10) * 0.5
        if err < best_err and (80.5 <= m["p90_p10"] <= 111.5) and (35.5 <= m["lap_rms"] <= 44.5):
            best_err = err
            best_bytes = jpg_bytes

        if (83.0 <= m["p90_p10"] <= 108.0) and (37.2 <= m["lap_rms"] <= 42.6) and (15.5 <= m["p10"] <= 31.0):
            out_jpg.write_bytes(jpg_bytes)
            break

        gain_span *= float(np.clip(1.0 + 0.55 * ((target_span - m["p90_p10"]) / max(40.0, target_span)), 0.82, 1.22))
        lift_p10 += float(np.clip((target_p10 - m["p10"]) * 0.65, -6.0, 6.0))
        detail_k = float(np.clip(detail_k + np.clip((target_lap - m["lap_rms"]) * 0.045, -0.25, 0.45), -1.80, 3.60))
    else:
        out_jpg.write_bytes(best_bytes if best_bytes else jpg_bytes)

    disk_im = Image.open(out_jpg).convert("RGB")
    jm = measure_banner_metrics(disk_im)
    assert disk_im.size == (BW, BH)
    assert 80.0 <= jm["p90_p10"] <= 112.0, f"{out_jpg.name} p90-p10={jm['p90_p10']} out of [80, 112]!"
    assert 35.0 <= jm["lap_rms"] <= 45.0, f"{out_jpg.name} lap_rms={jm['lap_rms']} out of [35, 45]!"
    jm["bytes"] = out_jpg.stat().st_size
    jm["sha256"] = hashlib.sha256(out_jpg.read_bytes()).hexdigest()
    return disk_im, jm


# ---------------------------------------------------------------------------
# 6. Visual Inspection Sheet & CLI Runner
# ---------------------------------------------------------------------------

def render_shard3_review_sheet(results: List[Tuple[int, str, str, Image.Image, dict]]) -> Path:
    W, H = 1360, 2140
    sheet = Image.new("RGB", (W, H), (22, 22, 26))
    d = ImageDraw.Draw(sheet)
    d.text((24, 14), "P5 NARRATIVE OIL EVENT BANNERS — SHARD 3 (#30-#43, 640x256 RGB JPG, 1.7.12 Calibration: p90-p10 [80-112], LapRMS [35-45])", fill=(236, 224, 196))

    for idx, (num, fname, lbl, im, m) in enumerate(results):
        col = idx % 2
        row = idx // 2
        x0 = 24 + col * 668
        y0 = 48 + row * 296
        d.text((x0, y0), f"{lbl} ({fname}) — p90-p10={m['p90_p10']}, LapRMS={m['lap_rms']}, MedY={m['median_y']}, p10={m['p10']}", fill=(216, 206, 180))
        d.rectangle([x0 - 2, y0 + 20, x0 + 641, y0 + 279], outline=(94, 84, 68))
        sheet.paste(im, (x0, y0 + 22))

    out_path = HERE / "flight_p5_banners_shard3_sheet.png"
    sheet.save(out_path, optimize=True)
    return out_path


def main() -> None:
    parser = argparse.ArgumentParser(description="Build & audit P5 Oil Event Banners Shard 3 (#30-#43).")
    parser.add_argument("--install", action="store_true", help="Copy staged banners into mod_src/integration/pale_sovereign/ (OFF by default until Mega-Acceptance 1 commits!).")
    parser.add_argument("--preview-copy-dir", type=str, default="", help="Optional brain artifact directory to copy review sheet PNG.")
    args = parser.parse_args()

    t0 = time.time()
    out_dir = STAGED_DIR / "gfx/ui/events/pale"
    out_dir.mkdir(parents=True, exist_ok=True)

    results = []
    audit_banners = {}
    prompts_map = {}

    for num, fname, ev_id, desc in BANNER_SPECS:
        scene_hi, t_span, t_p10 = _compose_scene(num)
        jpg_path = out_dir / fname
        im640, metrics = calibrate_and_save_banner_640x256(scene_hi, jpg_path, target_span=t_span, target_p10=t_p10, target_lap=39.6, seed=7000 + num * 31)
        results.append((num, fname, desc, im640, metrics))
        audit_banners[fname] = {"event_id": ev_id, "size": [640, 256], **metrics}
        prompts_map[fname] = desc
        print(f"  [#{num}] {fname}: p90-p10={metrics['p90_p10']} [80-112], LapRMS={metrics['lap_rms']} [35-45], MedY={metrics['median_y']}, p10={metrics['p10']}")

    sheet_path = render_shard3_review_sheet(results)
    if args.preview_copy_dir:
        cdir = Path(args.preview_copy_dir)
        cdir.mkdir(parents=True, exist_ok=True)
        shutil.copy2(sheet_path, cdir / sheet_path.name)

    if args.install:
        dst_dir = MOD_DIR / "gfx/ui/events/pale"
        dst_dir.mkdir(parents=True, exist_ok=True)
        for _, fname, _, _, _ in results:
            shutil.copy2(out_dir / fname, dst_dir / fname)
        print(f"Installed 14 Shard-3 banners into {dst_dir}")

    report = {
        "elapsed_sec": round(time.time() - t0, 2),
        "installed_to_mod": bool(args.install),
        "banner_count": len(results),
        "staged_rel_dir": "gfx/ui/events/pale",
        "banners": audit_banners,
        "preview_sheet": str(sheet_path),
    }
    (HERE / "p5_shard3_audit_report.json").write_text(json.dumps(report, indent=2, ensure_ascii=False), encoding="utf-8")
    (HERE / "prompts.json").write_text(json.dumps(prompts_map, indent=2, ensure_ascii=False), encoding="utf-8")
    print(f"DONE in {report['elapsed_sec']}s: {len(results)} 640x256 oil banners staged in {out_dir}")


if __name__ == "__main__":
    main()
