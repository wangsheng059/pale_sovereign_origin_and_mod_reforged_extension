"""
Shared dark-medieval narrative oil compositor, read-only finalized sprite/master loader,
authentic multi-layer Battle Brothers character & creature assembler, directional rim-light shader,
and post-JPEG quantitative calibrator (640x256 RGB JPG, p90-p10 in [80, 112],
4-neighbor Laplacian RMS in [35, 45]) for Flight System Phase P5 Event Banners Shard 2 (#16-#29).

STRICT ISOLATION: Reads finalized assets read-only; writes ONLY under mod_src/art/flight_p5_banners/shard2/
unless --install is explicitly invoked on build_p5_banners_shard2.py.
"""

from __future__ import annotations

import hashlib
import io
import math
import os
import sys
import zipfile
from pathlib import Path
from typing import Dict, List, Optional, Sequence, Tuple

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageOps
from scipy import ndimage

ROOT = Path(r"D:\Battle Brothers V1.5.2.3")
MOD_ROOT = ROOT / "mod_src" / "integration" / "pale_sovereign"
SCREENS_DIR = MOD_ROOT / "gfx" / "ui" / "screens"
EVENTS_PALE_DIR = MOD_ROOT / "gfx" / "ui" / "events" / "pale"
CAVALRY_DIR = ROOT / "mod_src" / "art" / "cavalry_p3"
MASTERS_V4_DIR = CAVALRY_DIR / "masters_v4"
FULL_COMP_DIR = CAVALRY_DIR / "sprites_upright" / "full_composites"

P3_STAGED = ROOT / "mod_src" / "art" / "flight_p3" / "staged"
P4_2_STAGED = ROOT / "mod_src" / "art" / "flight_p4_2" / "staged"
P4_34_STAGED = ROOT / "mod_src" / "art" / "flight_p4_34" / "staged"

sys.path.insert(0, str(CAVALRY_DIR))
sys.path.insert(0, str(ROOT / "mod_src" / "art" / "flight_p4_2"))

import p3_core as C  # noqa: E402
import p4_2_painter as P42  # noqa: E402

W2, H2 = 1280, 512
W1, H1 = 640, 256

# Canonical palettes
SOUL_CYAN = (84, 224, 214)
SOUL_DEEP = (34, 118, 128)
FIRE_CORE = (255, 226, 148)
FIRE_AMBER = (242, 142, 54)
FIRE_UMBER = (138, 56, 22)
MOON_ICE = (176, 204, 232)
MOON_SLATE = (74, 96, 124)
SANCTUM_MAROON = (126, 26, 24)
SANCTUM_IVORY = (214, 202, 176)
SANCTUM_GOLD = (198, 158, 70)

_MASTER_CACHE: Dict[Tuple[str, bool], Image.Image] = {}
_BRUSH_ATLAS_CACHE: Dict[str, Tuple[Dict[str, dict], Image.Image]] = {}
_VANILLA_INDEX: Optional[Dict[str, Tuple[Path, str, dict]]] = None
_VANILLA_SPRITE_CACHE: Dict[str, Tuple[Image.Image, dict]] = {}


# ---------------------------------------------------------------------------
# 1. Read-Only Loaders for Finalized Game Sprites, Masters & 2K Oil Screens
# ---------------------------------------------------------------------------

def trim_rgba(im: Image.Image, pad: int = 2, alpha_min: int = 8) -> Image.Image:
    arr = np.asarray(im.convert("RGBA"))
    ys, xs = np.where(arr[:, :, 3] >= alpha_min)
    if len(xs) == 0:
        return im.convert("RGBA")
    x0 = max(0, int(xs.min()) - pad)
    y0 = max(0, int(ys.min()) - pad)
    x1 = min(im.width, int(xs.max()) + 1 + pad)
    y1 = min(im.height, int(ys.max()) + 1 + pad)
    return im.crop((x0, y0, x1, y1))


def resize_premult(im: Image.Image, size: Tuple[int, int]) -> Image.Image:
    """Premultiplied-alpha Lanczos resize preventing any dark/light fringe."""
    w, h = max(1, int(round(size[0]))), max(1, int(round(size[1])))
    arr = np.asarray(im.convert("RGBA"), dtype=np.float32)
    a = arr[:, :, 3:4] / 255.0
    pm = np.concatenate([arr[:, :, :3] * a, arr[:, :, 3:4]], axis=2)
    pm_u8 = np.clip(np.round(pm), 0, 255).astype(np.uint8)
    scaled = np.asarray(Image.fromarray(pm_u8, "RGBA").resize((w, h), Image.Resampling.LANCZOS), dtype=np.float32)
    sa = scaled[:, :, 3:4] / 255.0
    rgb = np.where(sa > 1e-3, scaled[:, :, :3] / np.maximum(sa, 1e-3), 0.0)
    out = np.concatenate([np.clip(rgb, 0, 255), scaled[:, :, 3:4]], axis=2)
    out_u8 = np.clip(np.round(out), 0, 255).astype(np.uint8)
    diff = C.rgb_pre_diffuse(out_u8, alpha_thresh=150, iterations=6)
    diff[:, :, 3] = out_u8[:, :, 3]
    return Image.fromarray(np.clip(np.round(diff), 0, 255).astype(np.uint8), "RGBA")


def scale_rgba(im: Image.Image, factor: float) -> Image.Image:
    return resize_premult(im, (max(1, int(round(im.width * factor))), max(1, int(round(im.height * factor)))))


def tint_rgba(im: Image.Image, mul_rgb: Tuple[float, float, float], add_rgb: Tuple[float, float, float] = (0.0, 0.0, 0.0)) -> Image.Image:
    arr = np.asarray(im.convert("RGBA"), dtype=np.float32).copy()
    arr[:, :, 0] = np.clip(arr[:, :, 0] * mul_rgb[0] + add_rgb[0], 0, 255)
    arr[:, :, 1] = np.clip(arr[:, :, 1] * mul_rgb[1] + add_rgb[1], 0, 255)
    arr[:, :, 2] = np.clip(arr[:, :, 2] * mul_rgb[2] + add_rgb[2], 0, 255)
    return Image.fromarray(np.round(arr).astype(np.uint8), "RGBA")


def load_master_v4_rgba(filename: str, mirror_x: bool = False, trim: bool = True) -> Image.Image:
    """Load 1024x1024 HD mount illustration from cavalry_p3/masters_v4 with clean chroma-key."""
    key = (filename, mirror_x)
    if key not in _MASTER_CACHE:
        path = MASTERS_V4_DIR / filename
        probe = np.asarray(Image.open(path).convert("RGB"), dtype=np.float32)
        c = probe[4, 4]
        mode = "magenta" if (min(c[0], c[2]) > c[1] + 60.0) else "green"
        rgba = C.chroma_key_master(str(path), mode=mode, mirror_x=mirror_x)
        rgba = C.remove_small_components(rgba, min_area=60, alpha_thresh=16)
        im = Image.fromarray(rgba, "RGBA")
        if trim:
            im = trim_rgba(im, pad=4)
        _MASTER_CACHE[key] = im
    return _MASTER_CACHE[key].copy()


def load_cavalry_comp(filename: str, mirror_x: bool = False, trim: bool = True) -> Image.Image:
    """Load finalized upright cavalry composite RGBA from cavalry_p3/sprites_upright/full_composites."""
    im = Image.open(FULL_COMP_DIR / filename).convert("RGBA")
    if mirror_x:
        im = ImageOps.mirror(im)
    if trim:
        im = trim_rgba(im, pad=2)
    return im


def load_brush_sprite(brush_path: Path, atlas_dir_root: Path, brush_id: str) -> Tuple[Image.Image, dict]:
    """
    Extract an upright RGBA sprite + metadata from any .brush v17 binary.
    IMPORTANT: .brush v17 stores UV tuple as (u0, u1, v0, v1) in OpenGL-flipped atlas space!
    Crop directly from the disk PNG using (u0*aw, v0*ah, u1*aw, v1*ah) and call ImageOps.flip(crop)!
    """
    bkey = str(brush_path.resolve())
    if bkey not in _BRUSH_ATLAS_CACHE:
        entries = P42.read_brush_any(brush_path.read_bytes())
        any_meta = next(iter(entries.values()))
        sheet_rel = any_meta["sheet"].replace("\\", "/").replace("/", os.sep)
        atlas_path = atlas_dir_root / sheet_rel
        if not atlas_path.exists():
            atlas_path = brush_path.parent.parent / sheet_rel
        atlas_disk = Image.open(atlas_path).convert("RGBA")
        _BRUSH_ATLAS_CACHE[bkey] = (entries, atlas_disk)

    entries, atlas_disk = _BRUSH_ATLAS_CACHE[bkey]
    if brush_id not in entries:
        raise KeyError(f"Brush {brush_id} not found in {brush_path.name}")
    meta = dict(entries[brush_id])
    aw, ah = atlas_disk.size
    u0, u1, v0, v1 = meta["uv"]
    x0, x1 = round(min(u0, u1) * aw), round(max(u0, u1) * aw)
    y0, y1 = round(min(v0, v1) * ah), round(max(v0, v1) * ah)
    crop_flipped = atlas_disk.crop((max(0, x0), max(0, y0), min(aw, x1), min(ah, y1)))
    upright = ImageOps.flip(crop_flipped)
    return upright, meta


def _ensure_vanilla_index() -> Dict[str, Tuple[Path, str, dict]]:
    global _VANILLA_INDEX
    if _VANILLA_INDEX is None:
        idx: Dict[str, Tuple[Path, str, dict]] = {}
        for zp in sorted((ROOT / "data").glob("data_*.dat")):
            with zipfile.ZipFile(zp, "r") as zf:
                names = set(zf.namelist())
                for bf in sorted(n for n in names if n.startswith("brushes/") and n.endswith(".brush")):
                    try:
                        table = P42.read_brush_any(zf.read(bf))
                    except Exception:
                        continue
                    for k, e in table.items():
                        sr = e["sheet"].replace("\\", "/")
                        if sr in names and k not in idx:
                            idx[k] = (zp, sr, e)
        _VANILLA_INDEX = idx
    return _VANILLA_INDEX


def load_vanilla_sprite(brush_id: str) -> Tuple[Image.Image, dict]:
    """O(1) indexed read-only vanilla sprite loader (0.3s startup instead of linear archive scans)."""
    if brush_id in _VANILLA_SPRITE_CACHE:
        im, meta = _VANILLA_SPRITE_CACHE[brush_id]
        return im.copy(), dict(meta)
    idx = _ensure_vanilla_index()
    if brush_id not in idx:
        raise KeyError(f"Vanilla brush not found: {brush_id}")
    zp, sr, entry = idx[brush_id]
    with zipfile.ZipFile(zp, "r") as zf:
        atlas_disk = Image.open(io.BytesIO(zf.read(sr))).convert("RGBA")
    aw, ah = atlas_disk.size
    u0, u1, v0, v1 = entry["uv"]
    crop_flipped = atlas_disk.crop((round(min(u0, u1) * aw), round(min(v0, v1) * ah), round(max(u0, u1) * aw), round(max(v0, v1) * ah)))
    upright = ImageOps.flip(crop_flipped)
    _VANILLA_SPRITE_CACHE[brush_id] = (upright, entry)
    return upright.copy(), dict(entry)


def assemble_world_layers(
    layers: Sequence[Tuple[Image.Image, dict]],
    world_box: Tuple[float, float, float, float] = (-150.0, 150.0, -95.0, 145.0),
    scale: float = 2.0,
    mirror_x: bool = False,
    trim: bool = True,
) -> Image.Image:
    """Composite multiple BB sprite layers in exact world coordinates meta['xy'] = (left, right, bottom, top)."""
    wx0, wx1, wy0, wy1 = world_box
    cw = int(round((wx1 - wx0) * scale))
    ch = int(round((wy1 - wy0) * scale))
    canvas = Image.new("RGBA", (cw, ch), (0, 0, 0, 0))
    for im, meta in layers:
        left, right, bottom, top = meta["xy"]
        w_sp = max(1, int(round(abs(right - left) * scale)))
        h_sp = max(1, int(round(abs(top - bottom) * scale)))
        sp = resize_premult(im, (w_sp, h_sp))
        x_px = int(round((min(left, right) - wx0) * scale))
        y_top_world = max(bottom, top)
        y_px = int(round((wy1 - y_top_world) * scale))
        canvas.alpha_composite(sp, (x_px, y_px))
    if mirror_x:
        canvas = ImageOps.mirror(canvas)
    if trim:
        canvas = trim_rgba(canvas, pad=3)
    return canvas


def load_screen_region(
    screen_jpg: str,
    crop_norm: Tuple[float, float, float, float] = (0.0, 0.0, 1.0, 0.36),
    out_size: Tuple[int, int] = (W2, H2),
    mirror_x: bool = False,
) -> np.ndarray:
    """Read-only crop from a verified clean sky/landscape/interior region of a 2K oil screen."""
    im = Image.open(SCREENS_DIR / screen_jpg).convert("RGB")
    if mirror_x:
        im = ImageOps.mirror(im)
    w, h = im.size
    x0 = int(round(crop_norm[0] * w))
    y0 = int(round(crop_norm[1] * h))
    x1 = int(round(crop_norm[2] * w))
    y1 = int(round(crop_norm[3] * h))
    reg = im.crop((max(0, x0), max(0, y0), min(w, x1), min(h, y1))).resize(out_size, Image.Resampling.LANCZOS)
    return np.asarray(reg, dtype=np.float32)


# ---------------------------------------------------------------------------
# 2. Smooth Painterly Oil Brushwork, Props & Atmospheric Lighting
# ---------------------------------------------------------------------------

def fbm_noise(h: int, w: int, seed: int, octaves: Sequence[Tuple[int, float]] = ((72, 0.55), (28, 0.30), (12, 0.15))) -> np.ndarray:
    rng = np.random.default_rng(seed)
    acc = np.zeros((h, w), dtype=np.float32)
    for cell, weight in octaves:
        gh = max(2, h // cell + 2)
        gw = max(2, w // cell + 2)
        grid = rng.standard_normal((gh, gw)).astype(np.float32)
        up = np.asarray(
            Image.fromarray(((grid * 0.2 + 0.5) * 255.0).clip(0, 255).astype(np.uint8), "L").resize(
                (w, h), Image.Resampling.BICUBIC
            ),
            dtype=np.float32,
        )
        up = (up / 255.0 - 0.5) / 0.2
        acc += up * weight
    return acc / (float(np.std(acc)) + 1e-6)


def directional_bristle_field(h: int, w: int, angle_deg: float, seed: int, scale: int = 5) -> np.ndarray:
    """Smooth low-frequency oil brushstroke flow field (never harsh hair static!)."""
    rng = np.random.default_rng(seed)
    base = rng.standard_normal((max(4, h // 4), max(4, w // 4))).astype(np.float32)
    im = Image.fromarray(np.clip((base * 32.0 + 128.0), 0, 255).astype(np.uint8), "L").resize((w, h), Image.Resampling.BICUBIC)
    arr = (np.asarray(im, dtype=np.float32) - 128.0) / 32.0
    rad = math.radians(angle_deg)
    dx, dy = math.cos(rad), math.sin(rad)
    acc = arr.copy()
    wsum = 1.0
    for k in range(1, scale + 1):
        ox = int(round(dx * k * 2.2))
        oy = int(round(dy * k * 2.2))
        wk = math.exp(-0.5 * (k / (scale * 0.7)) ** 2)
        acc += np.roll(np.roll(arr, oy, axis=0), ox, axis=1) * wk
        acc += np.roll(np.roll(arr, -oy, axis=0), -ox, axis=1) * wk
        wsum += 2.0 * wk
    out = acc / wsum
    return out / (float(np.std(out)) + 1e-6)


def grade_backdrop(
    rgb: np.ndarray,
    mul_rgb: Tuple[float, float, float] = (1.0, 1.0, 1.0),
    add_rgb: Tuple[float, float, float] = (0.0, 0.0, 0.0),
    gamma: float = 1.0,
    blur_px: float = 0.8,
) -> np.ndarray:
    im = Image.fromarray(np.clip(rgb, 0, 255).astype(np.uint8), "RGB")
    if blur_px > 0.05:
        im = im.filter(ImageFilter.GaussianBlur(radius=blur_px))
    arr = np.asarray(im, dtype=np.float32) / 255.0
    if abs(gamma - 1.0) > 1e-3:
        arr = np.power(np.clip(arr, 1e-4, 1.0), gamma)
    arr = arr * 255.0
    arr[:, :, 0] = arr[:, :, 0] * mul_rgb[0] + add_rgb[0]
    arr[:, :, 1] = arr[:, :, 1] * mul_rgb[1] + add_rgb[1]
    arr[:, :, 2] = arr[:, :, 2] * mul_rgb[2] + add_rgb[2]
    return np.clip(arr, 0.0, 255.0)


def blend_horizon_strata(
    top_rgb: np.ndarray,
    bot_rgb: np.ndarray,
    y_split: float = 0.52,
    feather: float = 0.16,
    wave_seed: int = 11,
) -> np.ndarray:
    h, w, _ = top_rgb.shape
    xs = np.linspace(0.0, 1.0, w, dtype=np.float32)[None, :]
    ys = np.linspace(0.0, 1.0, h, dtype=np.float32)[:, None]
    rng = np.random.default_rng(wave_seed)
    p1, p2 = float(rng.uniform(0, 6.28)), float(rng.uniform(0, 6.28))
    undul = 0.018 * np.sin(xs * 5.2 + p1) + 0.008 * np.cos(xs * 12.0 + p2)
    t = np.clip((ys - (y_split + undul)) / max(0.02, feather) + 0.5, 0.0, 1.0)
    t = t * t * (3.0 - 2.0 * t)
    return top_rgb * (1.0 - t[:, :, None]) + bot_rgb * t[:, :, None]


def paint_oil_polygon(
    canvas: np.ndarray,
    pts: Sequence[Tuple[float, float]],
    base_rgb: Tuple[int, int, int],
    light_dir: Tuple[float, float] = (-0.7, -0.7),
    bristle_angle: float = 12.0,
    relief_amp: float = 4.2,
    rim_rgb: Optional[Tuple[int, int, int]] = None,
    rim_strength: float = 0.28,
    outline_rgb: Tuple[int, int, int] = (20, 15, 12),
    outline_alpha: float = 0.58,
    alpha: float = 1.0,
    feather_px: float = 1.1,
    seed: int = 101,
) -> None:
    """Paint a smoothly shaded oil volume form with subtle brushwork (default relief_amp=4.2, never noisy!)."""
    h, w, _ = canvas.shape
    mask_im = Image.new("L", (w, h), 0)
    draw = ImageDraw.Draw(mask_im)
    draw.polygon([(float(x), float(y)) for x, y in pts], fill=255)
    if feather_px > 0.1:
        mask_im = mask_im.filter(ImageFilter.GaussianBlur(radius=feather_px))
    m = np.asarray(mask_im, dtype=np.float32) / 255.0
    ys, xs = np.where(m > 0.02)
    if len(xs) == 0:
        return
    x0, x1 = max(0, int(xs.min()) - 3), min(w, int(xs.max()) + 4)
    y0, y1 = max(0, int(ys.min()) - 3), min(h, int(ys.max()) + 4)
    sub_m = m[y0:y1, x0:x1]
    sh, sw = sub_m.shape

    dist = ndimage.distance_transform_edt(sub_m > 0.35).astype(np.float32)
    max_d = max(4.0, float(dist.max()))
    dome = np.clip(dist / (max_d * 0.72), 0.0, 1.0)
    gy, gx = np.gradient(ndimage.gaussian_filter(dome, sigma=3.2))
    lx, ly = light_dir
    ln = math.hypot(lx, ly) + 1e-6
    lx, ly = lx / ln, ly / ln
    ndotl = np.clip((-gx * lx + -gy * ly) * 4.0, -1.0, 1.0)

    bristle = directional_bristle_field(sh, sw, bristle_angle, seed=seed, scale=5)
    blotch = fbm_noise(sh, sw, seed=seed + 17, octaves=((48, 0.70), (18, 0.30)))
    amp = min(relief_amp, 5.5)

    rgb = np.zeros((sh, sw, 3), dtype=np.float32)
    for c in range(3):
        rgb[:, :, c] = (
            base_rgb[c] * (0.76 + 0.28 * dome + 0.20 * ndotl)
            + bristle * amp * (0.5 + 0.5 * dome)
            + blotch * (amp * 0.55)
        )

    if rim_rgb is not None and rim_strength > 0.01:
        edge_band = np.exp(-((dist - 2.2) ** 2) / (2.0 * 3.2 ** 2)) * np.clip(ndotl + 0.35, 0.0, 1.2)
        for c in range(3):
            rgb[:, :, c] = rgb[:, :, c] * (1.0 - edge_band * rim_strength * 0.45) + rim_rgb[c] * (edge_band * rim_strength)

    if outline_alpha > 0.01:
        ink_band = np.clip(1.0 - dist / 2.2, 0.0, 1.0) * (sub_m > 0.15)
        for c in range(3):
            rgb[:, :, c] = rgb[:, :, c] * (1.0 - ink_band * outline_alpha) + outline_rgb[c] * (ink_band * outline_alpha)

    blend = np.clip(sub_m * alpha, 0.0, 1.0)[:, :, None]
    canvas[y0:y1, x0:x1] = canvas[y0:y1, x0:x1] * (1.0 - blend) + np.clip(rgb, 0.0, 255.0) * blend


def paint_oak_table(
    canvas: np.ndarray,
    x_left: float,
    x_right: float,
    y_top: float,
    y_front: float,
    rim_col: Tuple[int, int, int] = FIRE_AMBER,
    with_legs: bool = False,
    seed: int = 310,
) -> None:
    """Paint a rich multi-plank medieval weathered oak table with beveled edge & subtle wood grain."""
    # Top surface divided into 3 horizontal oak planks
    n_planks = 3
    for pi in range(n_planks):
        t0 = pi / n_planks
        t1 = (pi + 1) / n_planks
        py0 = y_top + (y_front - y_top) * t0
        py1 = y_top + (y_front - y_top) * t1
        xl0 = x_left - pi * 12
        xr0 = x_right + pi * 12
        xl1 = x_left - (pi + 1) * 12
        xr1 = x_right + (pi + 1) * 12
        shade = (68 + pi * 4, 47 + pi * 3, 32 + pi * 2)
        paint_oil_polygon(
            canvas,
            [(xl0, py0), (xr0, py0), (xr1, py1 + 2), (xl1, py1 + 2)],
            shade, light_dir=(0.0, -1.0), bristle_angle=2.0, relief_amp=3.6,
            rim_rgb=rim_col, rim_strength=0.20 if pi == 0 else 0.10,
            outline_rgb=(24, 16, 11), outline_alpha=0.55, seed=seed + pi,
        )
    # Front thick beveled apron edge
    xl_f = x_left - n_planks * 12
    xr_f = x_right + n_planks * 12
    paint_oil_polygon(
        canvas,
        [(xl_f, y_front), (xr_f, y_front), (xr_f + 4, y_front + 26), (xl_f - 4, y_front + 26)],
        (46, 31, 21), light_dir=(0.0, -1.0), bristle_angle=2.0, relief_amp=3.0,
        rim_rgb=rim_col, rim_strength=0.24, seed=seed + 10,
    )
    if with_legs:
        for lx in [xl_f + 86, xr_f - 118]:
            paint_oil_polygon(
                canvas,
                [(lx, y_front + 24), (lx + 42, y_front + 24), (lx + 46, H2), (lx - 4, H2)],
                (38, 26, 18), bristle_angle=88.0, relief_amp=3.2, seed=seed + int(lx),
            )


def add_radial_glow(
    canvas: np.ndarray,
    cx: float,
    cy: float,
    rx: float,
    ry: float,
    color_rgb: Tuple[int, int, int],
    strength: float = 0.45,
    power: float = 1.8,
) -> None:
    h, w, _ = canvas.shape
    x0 = max(0, int(cx - rx * 2.2))
    x1 = min(w, int(cx + rx * 2.2) + 1)
    y0 = max(0, int(cy - ry * 2.2))
    y1 = min(h, int(cy + ry * 2.2) + 1)
    if x1 <= x0 or y1 <= y0:
        return
    yy, xx = np.mgrid[y0:y1, x0:x1].astype(np.float32)
    d2 = ((xx - cx) / max(1.0, rx)) ** 2 + ((yy - cy) / max(1.0, ry)) ** 2
    fall = np.exp(-np.power(np.maximum(d2, 0.0), power * 0.5) * 1.45) * strength
    sub = canvas[y0:y1, x0:x1]
    col = np.array(color_rgb, dtype=np.float32)[None, None, :]
    lifted = 255.0 - (255.0 - sub) * (1.0 - (col / 255.0) * fall[:, :, None])
    canvas[y0:y1, x0:x1] = np.clip(lifted, 0.0, 255.0)


def paint_flame_tongues(
    canvas: np.ndarray,
    cx: float,
    base_y: float,
    width: float = 54.0,
    height: float = 72.0,
    soul_mode: bool = False,
    seed: int = 77,
    sparks: int = 14,
) -> None:
    rng = np.random.default_rng(seed)
    mid_col = SOUL_CYAN if soul_mode else FIRE_AMBER
    core_col = (205, 252, 248) if soul_mode else FIRE_CORE

    add_radial_glow(canvas, cx, base_y - height * 0.35, width * 2.5, height * 2.0, mid_col, strength=0.38)
    add_radial_glow(canvas, cx, base_y - height * 0.25, width * 0.90, height * 0.90, core_col, strength=0.40)

    n_tongues = 7
    for i in range(n_tongues):
        frac = (i / max(1, n_tongues - 1)) - 0.5
        tx = cx + frac * width * 0.78 + float(rng.uniform(-4, 4))
        th = height * (1.0 - 0.52 * abs(frac) * 1.4) * float(rng.uniform(0.82, 1.12))
        tw = width * 0.24 * float(rng.uniform(0.8, 1.2))
        lean = float(rng.uniform(-0.22, 0.28)) * tw
        pts_out = [
            (tx - tw, base_y),
            (tx - tw * 0.75 + lean * 0.3, base_y - th * 0.42),
            (tx + lean, base_y - th),
            (tx + tw * 0.72 + lean * 0.4, base_y - th * 0.38),
            (tx + tw, base_y),
        ]
        paint_oil_polygon(canvas, pts_out, mid_col, bristle_angle=-82.0, relief_amp=4.0, outline_alpha=0.0, alpha=0.68, feather_px=3.0, seed=seed + i * 7)
        pts_in = [
            (tx - tw * 0.48, base_y - 2),
            (tx - tw * 0.3 + lean * 0.3, base_y - th * 0.35),
            (tx + lean * 0.7, base_y - th * 0.68),
            (tx + tw * 0.32 + lean * 0.3, base_y - th * 0.30),
            (tx + tw * 0.48, base_y - 2),
        ]
        paint_oil_polygon(canvas, pts_in, core_col, bristle_angle=-85.0, relief_amp=3.0, outline_alpha=0.0, alpha=0.72, feather_px=2.2, seed=seed + 50 + i)

    for _ in range(sparks):
        sx = cx + float(rng.normal(0, width * 0.65))
        sy = base_y - float(rng.uniform(height * 0.25, height * 1.95))
        sr = float(rng.uniform(1.5, 3.4))
        add_radial_glow(canvas, sx, sy, sr * 2.2, sr * 2.2, core_col, strength=float(rng.uniform(0.35, 0.72)))


def apply_vignette(canvas: np.ndarray, strength: float = 0.34, tint_rgb: Tuple[int, int, int] = (10, 11, 15)) -> None:
    h, w, _ = canvas.shape
    yy = np.linspace(-1.0, 1.0, h, dtype=np.float32)[:, None]
    xx = np.linspace(-1.0, 1.0, w, dtype=np.float32)[None, :]
    r2 = (xx * 0.96) ** 2 + (yy * 1.08) ** 2
    vig = np.clip((r2 - 0.36) / 1.15, 0.0, 1.0) ** 1.35 * strength
    tint = np.array(tint_rgb, dtype=np.float32)[None, None, :]
    canvas[:, :, :] = canvas * (1.0 - vig[:, :, None]) + tint * vig[:, :, None]


# ---------------------------------------------------------------------------
# 3. Subject Oil-Integration & Directional Relighting
# ---------------------------------------------------------------------------

def paste_lit_subject(
    canvas: np.ndarray,
    subject_rgba: Image.Image,
    pos_xy: Tuple[int, int],
    ambient_mul: Tuple[float, float, float] = (0.86, 0.88, 0.92),
    ambient_add: Tuple[float, float, float] = (0.0, 0.0, 0.0),
    key_dir: Tuple[float, float] = (-0.8, -0.4),
    key_rgb: Tuple[int, int, int] = (235, 180, 115),
    key_strength: float = 0.32,
    rim_dir: Optional[Tuple[float, float]] = (0.85, -0.35),
    rim_rgb: Tuple[int, int, int] = (110, 195, 215),
    rim_strength: float = 0.30,
    shadow_offset: Tuple[int, int] = (10, 14),
    shadow_alpha: float = 0.48,
    ground_fade_frac: float = 0.16,
    ground_tint: Optional[Tuple[int, int, int]] = None,
    oil_soften: float = 0.22,
) -> None:
    hc, wc, _ = canvas.shape
    arr = np.asarray(subject_rgba.convert("RGBA"), dtype=np.float32)
    sh, sw, _ = arr.shape
    px, py = int(pos_xy[0]), int(pos_xy[1])

    if shadow_alpha > 0.01:
        a_u8 = np.clip(arr[:, :, 3], 0, 255).astype(np.uint8)
        v_grad = np.linspace(0.25, 1.0, sh, dtype=np.float32)[:, None]
        sh_mask = Image.fromarray(np.clip(a_u8 * v_grad, 0, 255).astype(np.uint8), "L").filter(ImageFilter.GaussianBlur(radius=9.5))
        sm = (np.asarray(sh_mask, dtype=np.float32) / 255.0) * shadow_alpha
        sx, sy = px + shadow_offset[0], py + shadow_offset[1]
        cx0, cy0 = max(0, sx), max(0, sy)
        cx1, cy1 = min(wc, sx + sw), min(hc, sy + sh)
        if cx1 > cx0 and cy1 > cy0:
            sub_sm = sm[cy0 - sy : cy1 - sy, cx0 - sx : cx1 - sx][:, :, None]
            canvas[cy0:cy1, cx0:cx1] *= (1.0 - sub_sm * 0.78)

    cx0, cy0 = max(0, px), max(0, py)
    cx1, cy1 = min(wc, px + sw), min(hc, py + sh)
    if cx1 <= cx0 or cy1 <= cy0:
        return

    rgb = arr[:, :, :3].copy()
    alpha = arr[:, :, 3] / 255.0

    rgba_diff = C.rgb_pre_diffuse(np.concatenate([rgb, arr[:, :, 3:4]], axis=2), alpha_thresh=165, iterations=8)
    rgb = rgba_diff[:, :, :3]
    if oil_soften > 0.01:
        rgb = C.bilateral_approx_rgb(rgb, spatial_radius=1, range_sigma=22.0, strength=oil_soften)

    rgb[:, :, 0] = rgb[:, :, 0] * ambient_mul[0] + ambient_add[0]
    rgb[:, :, 1] = rgb[:, :, 1] * ambient_mul[1] + ambient_add[1]
    rgb[:, :, 2] = rgb[:, :, 2] * ambient_mul[2] + ambient_add[2]

    dist = ndimage.distance_transform_edt(alpha > 0.25).astype(np.float32)
    luma = (0.299 * rgb[:, :, 0] + 0.587 * rgb[:, :, 1] + 0.114 * rgb[:, :, 2]) / 255.0
    height_map = ndimage.gaussian_filter(np.clip(dist / 22.0, 0.0, 1.0) * 0.72 + luma * 0.28, sigma=2.0)
    gy, gx = np.gradient(height_map)
    nx, ny = -gx, -gy
    n_len = np.sqrt(nx * nx + ny * ny + 0.012)
    nx /= n_len
    ny /= n_len

    if key_strength > 0.01:
        kx, ky = key_dir
        kn = math.hypot(kx, ky) + 1e-6
        kdot = np.clip(nx * (kx / kn) + ny * (ky / kn), 0.0, 1.0)
        k_mask = (kdot ** 1.15) * key_strength
        kcol = np.array(key_rgb, dtype=np.float32)[None, None, :]
        rgb = rgb + (kcol - rgb * 0.35) * k_mask[:, :, None]

    if rim_dir is not None and rim_strength > 0.01:
        rx, ry = rim_dir
        rn = math.hypot(rx, ry) + 1e-6
        rdot = np.clip(nx * (rx / rn) + ny * (ry / rn), 0.0, 1.0)
        edge_band = np.exp(-((dist - 2.6) ** 2) / (2.0 * 4.2 ** 2))
        r_mask = edge_band * (0.25 + 0.75 * rdot) * rim_strength * 1.45
        rcol = np.array(rim_rgb, dtype=np.float32)[None, None, :]
        rgb = rgb * (1.0 - r_mask[:, :, None] * 0.4) + rcol * r_mask[:, :, None]

    if ground_fade_frac > 0.01:
        ys_norm = np.linspace(0.0, 1.0, sh, dtype=np.float32)[:, None]
        fade_start = 1.0 - ground_fade_frac
        g_t = np.clip((ys_norm - fade_start) / max(0.02, ground_fade_frac), 0.0, 1.0)
        if ground_tint is not None:
            gt = np.array(ground_tint, dtype=np.float32)[None, None, :]
            rgb = rgb * (1.0 - g_t[:, :, None] * 0.75) + gt * (g_t[:, :, None] * 0.75)
        alpha = alpha * (1.0 - (g_t ** 1.55) * 0.94)

    sub_rgb = np.clip(rgb[cy0 - py : cy1 - py, cx0 - px : cx1 - px], 0.0, 255.0)
    sub_a = np.clip(alpha[cy0 - py : cy1 - py, cx0 - px : cx1 - px], 0.0, 1.0)[:, :, None]
    canvas[cy0:cy1, cx0:cx1] = canvas[cy0:cy1, cx0:cx1] * (1.0 - sub_a) + sub_rgb * sub_a


# ---------------------------------------------------------------------------
# 4. Authentic Multi-Layer BB Character & Flying-Mount Assemblers
# ---------------------------------------------------------------------------

def _extend_draped_robe_below_bust(
    bust: Image.Image,
    skirt_h: int = 110,
    robe_rgb: Tuple[int, int, int] = (34, 26, 38),
    seed: int = 330,
) -> Image.Image:
    """
    Smoothly extend a dark draped cloak/tunic/mail skirt underneath a Battle Brothers bust
    (NO cartoon stick legs!) so waist-down figures blend organically into shadow/mist/terrain.
    """
    bw, bh = bust.size
    arr_b = np.asarray(bust)
    # Measure actual opaque horizontal span near lower bust (78% height)
    probe_y = min(bh - 2, int(bh * 0.76))
    xs = np.where(arr_b[max(0, probe_y - 8) : min(bh, probe_y + 8), :, 3] > 120)[1]
    if len(xs) > 10:
        x_l, x_r = int(np.percentile(xs, 4)), int(np.percentile(xs, 96))
    else:
        x_l, x_r = int(bw * 0.18), int(bw * 0.82)

    pad_x = 28
    cw = bw + pad_x * 2
    ch = bh + skirt_h
    surf = np.zeros((ch, cw, 3), dtype=np.float32)
    mask = Image.new("L", (cw, ch), 0)

    y_join = int(bh * 0.68)
    pts = [
        (x_l + pad_x + 4, y_join),
        (x_r + pad_x - 4, y_join),
        (x_r + pad_x + 18, ch - 6),
        (x_l + pad_x - 16, ch - 6),
    ]
    paint_oil_polygon(
        surf, pts, robe_rgb, light_dir=(-0.6, -0.5), bristle_angle=86.0,
        relief_amp=3.4, outline_rgb=(16, 12, 12), outline_alpha=0.55, feather_px=1.4, seed=seed,
    )
    ImageDraw.Draw(mask).polygon([(float(x), float(y)) for x, y in pts], fill=255)
    # 2 subtle darker vertical fold shadows
    mid_x = 0.5 * (x_l + x_r) + pad_x
    for off in (-18, 16):
        fpts = [(mid_x + off - 7, y_join + 16), (mid_x + off + 7, y_join + 16), (mid_x + off + 12, ch - 8), (mid_x + off - 10, ch - 8)]
        dark_fold = (max(10, int(robe_rgb[0] * 0.72)), max(8, int(robe_rgb[1] * 0.72)), max(10, int(robe_rgb[2] * 0.74)))
        paint_oil_polygon(surf, fpts, dark_fold, bristle_angle=88.0, relief_amp=2.2, outline_alpha=0.0, alpha=0.55, feather_px=2.2, seed=seed + off + 30)

    out = Image.fromarray(
        np.concatenate([np.clip(surf, 0, 255).astype(np.uint8), np.asarray(mask)[:, :, None]], axis=2), "RGBA"
    )
    out.alpha_composite(bust, (pad_x, 0))
    return trim_rgba(out, pad=3)


def build_mentor_figure(
    pose: str = "standing",
    facing_right: bool = True,
    with_staff: bool = False,
    arm_action: str = "calm",
    soul_flame: bool = False,
    lich_mode: bool = False,
    seed: int = 301,
) -> Image.Image:
    """
    Assemble the 100% authentic Battle Brothers Necromancer Mentor using real BB gouache layers:
      - `bust_naked_body_01`
      - `bust_body_19` (tinted deep plum-charcoal `#38293e`)
      - `bust_body_74` (authentic dark draped necromancer mantle with circular bronze clasp!)
      - `bust_head_necro_01` + `bust_helmet_63` (authentic sculpted necromancer dark cowl!)
      - Optional `pale_staff` (`brushes/pale_staff.brush`) and subtle posed dark sleeve/hand!
    """
    if lich_mode:
        lp = MOD_ROOT / "brushes" / "pale_lich.brush"
        layers = [
            load_brush_sprite(lp, MOD_ROOT, "pale_lich_body"),
            load_brush_sprite(lp, MOD_ROOT, "pale_lich_armor"),
            load_brush_sprite(lp, MOD_ROOT, "pale_lich_head"),
            load_brush_sprite(lp, MOD_ROOT, "pale_lich_helmet"),
        ]
    else:
        b_naked = load_vanilla_sprite("bust_naked_body_01")
        b_robe_im, b_robe_m = load_vanilla_sprite("bust_body_19")
        b_robe_im = tint_rgba(b_robe_im, (1.12, 0.88, 1.34), (6, 2, 12))
        b_mantle_im, b_mantle_m = load_vanilla_sprite("bust_body_74")
        b_mantle_im = tint_rgba(b_mantle_im, (1.06, 0.90, 1.18), (4, 0, 8))
        h_necro = load_vanilla_sprite("bust_head_necro_01")
        h_cowl_im, h_cowl_m = load_vanilla_sprite("bust_helmet_63")
        h_cowl_im = tint_rgba(h_cowl_im, (0.96, 0.84, 1.12), (2, 0, 6))
        layers = [
            b_naked,
            (b_robe_im, b_robe_m),
            (b_mantle_im, b_mantle_m),
            h_necro,
            (h_cowl_im, h_cowl_m),
        ]

    bust = assemble_world_layers(layers, world_box=(-76, 76, -58, 66), scale=2.35, mirror_x=False, trim=True)

    skirt_h = 0 if pose == "mounted" else (20 if pose == "seated" else (54 if pose == "kneeling" else 108))
    draped = bust if skirt_h == 0 else _extend_draped_robe_below_bust(bust, skirt_h=skirt_h, robe_rgb=(38, 28, 42), seed=seed)

    # Expand canvas to accommodate optional `pale_staff` and subtle soul-fire mote (pure BB bust grammar, no stick arms!)
    cw, ch = draped.width + 90, draped.height + 64
    canvas = Image.new("RGBA", (cw, ch), (0, 0, 0, 0))
    bx, by = 18, 44

    if with_staff:
        staff_im, _ = load_brush_sprite(MOD_ROOT / "brushes" / "pale_staff.brush", MOD_ROOT, "pale_staff")
        staff_sc = scale_rgba(trim_rgba(staff_im), 2.10).rotate(-10, resample=Image.Resampling.BICUBIC, expand=True)
        canvas.alpha_composite(staff_sc, (bx + draped.width - 44, max(0, by - 40)))

    canvas.alpha_composite(draped, (bx, by))

    if arm_action == "writing_quill":
        # Subtle goose-feather quill poised near lower desk edge in pure painterly style
        q_rgb = np.zeros((ch, cw, 3), dtype=np.float32)
        q_m = Image.new("L", (cw, ch), 0)
        qx, qy = bx + draped.width - 8, by + int(bust.height * 0.86)
        qpts = [(qx, qy + 18), (qx + 34, qy - 36), (qx + 42, qy - 28), (qx + 22, qy - 2), (qx + 4, qy + 20)]
        paint_oil_polygon(q_rgb, qpts, (214, 202, 178), bristle_angle=-52.0, relief_amp=2.6, outline_alpha=0.55, seed=seed + 5)
        ImageDraw.Draw(q_m).polygon([(float(x), float(y)) for x, y in qpts], fill=255)
        canvas.alpha_composite(
            Image.fromarray(np.concatenate([np.clip(q_rgb, 0, 255).astype(np.uint8), np.asarray(q_m)[:, :, None]], axis=2), "RGBA")
        )

    if soul_flame:
        arr_f = np.asarray(canvas, dtype=np.float32)
        rgb_f = arr_f[:, :, :3].copy()
        fx, fy = bx + draped.width + 6, by + int(bust.height * 0.58)
        paint_flame_tongues(rgb_f, cx=fx, base_y=fy + 16, width=24, height=34, soul_mode=True, seed=seed + 19, sparks=5)
        # Soft cyan alpha aura for the soul-flame wisp
        yy, xx = np.mgrid[0:ch, 0:cw].astype(np.float32)
        wisp_a = np.exp(-(((xx - fx) / 20.0) ** 2 + ((yy - fy) / 24.0) ** 2) * 1.4) * 185.0
        arr_f[:, :, :3] = rgb_f
        arr_f[:, :, 3] = np.maximum(arr_f[:, :, 3], wisp_a)
        canvas = Image.fromarray(np.clip(arr_f, 0, 255).astype(np.uint8), "RGBA")

    if not facing_right:
        canvas = ImageOps.mirror(canvas)
    return trim_rgba(canvas, pad=4)


def build_humanoid_actor(
    role: str,
    variant: int = 0,
    facing_right: bool = True,
    drape_skirt: bool = True,
    shield_id: Optional[str] = None,
    snow_cap: float = 0.0,
) -> Image.Image:
    """
    Assemble 100% authentic multi-layer BB humanoid figures (skeleton, stitched permanent zombie,
    PaleSoulbound Ancient Legionnaire, PaleFormerLiving skeleton brother, or living mercenary).
    Uses a smooth dark lower tunic/cloak skirt instead of cartoon stick legs!
    """
    ub_path = MOD_ROOT / "brushes" / "pale_undead_bodies.brush"
    uh_path = MOD_ROOT / "brushes" / "pale_undead_heads.brush"
    kn_path = MOD_ROOT / "brushes" / "pale_knights_ext.brush"

    layers: List[Tuple[Image.Image, dict]] = []
    skirt_rgb = (40, 34, 30)
    eye_glow = False

    if role == "skeleton":
        b_idx = (variant % 6) + 1
        h_idx = (variant % 12) + 1
        layers.append(load_brush_sprite(ub_path, MOD_ROOT, f"pale_summon_skeleton_1_body_{b_idx:02d}"))
        armors = ["bust_body_10", "bust_body_25", "bust_body_34", "bust_body_69"]
        layers.append(load_vanilla_sprite(armors[variant % len(armors)]))
        layers.append(load_brush_sprite(uh_path, MOD_ROOT, f"pale_summon_skeleton_1_head_{h_idx:02d}"))
        helms = ["bust_helmet_08", "bust_helmet_14", "bust_helmet_64", "bust_helmet_65"]
        if variant % 4 != 3:
            layers.append(load_vanilla_sprite(helms[variant % len(helms)]))
        skirt_rgb = (42, 36, 32)
        eye_glow = True
    elif role == "zombie":
        b_idx = (variant % 6) + 1
        h_idx = (variant % 12) + 1
        b_im, b_m = load_brush_sprite(ub_path, MOD_ROOT, f"pale_summon_zombie_1_body_{b_idx:02d}")
        b_im = tint_rgba(b_im, (0.72, 0.80, 0.66))
        layers.append((b_im, b_m))
        if variant % 2 == 0:
            layers.append(load_vanilla_sprite("bust_body_10" if variant % 4 == 0 else "bust_body_34"))
        h_im, h_m = load_brush_sprite(uh_path, MOD_ROOT, f"pale_summon_zombie_1_head_{h_idx:02d}")
        h_im = tint_rgba(h_im, (0.74, 0.82, 0.68))
        layers.append((h_im, h_m))
        skirt_rgb = (38, 42, 34)
    elif role == "soulbound":
        # Authentic Ancient Legionnaire / Necropolis Soulbound in patinated bronze lorica & crested legion helm (#27)!
        layers.append(load_brush_sprite(kn_path, MOD_ROOT, "pale_necropolis_knight_body"))
        layers.append(load_vanilla_sprite("bust_body_69"))
        layers.append(load_brush_sprite(kn_path, MOD_ROOT, "pale_necropolis_knight_head"))
        layers.append(load_vanilla_sprite("bust_helmet_66"))
        skirt_rgb = (46, 40, 34)
        eye_glow = True
    elif role == "former_living":
        # Resurrected former-living mercenary brother: skeleton in dented mercenary mail & kettle helm (#29)!
        layers.append(load_brush_sprite(ub_path, MOD_ROOT, "pale_summon_skeleton_2_body_02"))
        layers.append(load_vanilla_sprite("bust_body_52"))
        layers.append(load_brush_sprite(uh_path, MOD_ROOT, "pale_summon_skeleton_2_head_03"))
        layers.append(load_vanilla_sprite("bust_helmet_08"))
        skirt_rgb = (44, 38, 34)
        eye_glow = True
    else:
        heads = ["bust_head_01", "bust_head_02", "bust_head_03", "bust_head_04", "bust_head_05"]
        armors = ["bust_body_34", "bust_body_52", "bust_body_25", "bust_body_16", "bust_body_10"]
        helms = ["bust_helmet_08", "bust_helmet_14", "bust_helmet_26", None, "bust_helmet_05"]
        layers.append(load_vanilla_sprite("bust_naked_body_01"))
        layers.append(load_vanilla_sprite(armors[variant % len(armors)]))
        layers.append(load_vanilla_sprite(heads[variant % len(heads)]))
        hm = helms[variant % len(helms)]
        if hm is not None:
            layers.append(load_vanilla_sprite(hm))
        skirt_rgb = (46, 38, 32)

    if shield_id is not None:
        sh_im, sh_m = load_vanilla_sprite(shield_id)
        sh_m2 = dict(sh_m)
        l, r, b, t = sh_m["xy"]
        sh_m2["xy"] = (l + 15.0, r + 15.0, b - 4.0, t - 4.0)
        layers.append((sh_im, sh_m2))

    bust = assemble_world_layers(layers, world_box=(-82, 82, -62, 72), scale=2.25, mirror_x=False, trim=True)

    if drape_skirt:
        bust = _extend_draped_robe_below_bust(bust, skirt_h=72, robe_rgb=skirt_rgb, seed=410 + variant * 11)

    if snow_cap > 0.02:
        arr = np.asarray(bust, dtype=np.float32)
        a = arr[:, :, 3] / 255.0
        above_empty = np.zeros_like(a)
        above_empty[4:, :] = 1.0 - a[:-4, :]
        above_empty[:4, :] = 1.0
        top_edge = ndimage.gaussian_filter((a > 0.45) * above_empty, sigma=2.4)
        noise = (fbm_noise(arr.shape[0], arr.shape[1], seed=900 + variant) * 0.22 + 0.78).clip(0.25, 1.15)
        s_mask = np.clip(top_edge * snow_cap * 2.15 * noise, 0.0, 0.90) * (a > 0.2)
        snow_rgb = np.array([218.0, 228.0, 240.0], dtype=np.float32)[None, None, :]
        arr[:, :, :3] = arr[:, :, :3] * (1.0 - s_mask[:, :, None]) + snow_rgb * s_mask[:, :, None]
        bust = Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8), "RGBA")

    if eye_glow:
        arr = np.asarray(bust, dtype=np.float32)
        rgb = arr[:, :, :3].copy()
        add_radial_glow(rgb, bust.width * 0.56, bust.height * 0.22, 13, 9, SOUL_CYAN, strength=0.34)
        arr[:, :, :3] = rgb
        bust = Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8), "RGBA")

    if not facing_right:
        bust = ImageOps.mirror(bust)
    return bust


def build_flying_mount_composite(
    mount_id: str,
    airborne: bool = True,
    facing_right: bool = True,
    rider_rgba: Optional[Image.Image] = None,
) -> Image.Image:
    """Assemble finalized P3 (`undead_wyvern`) or P4-2 (`dread_gryphon`, `sanctum_gryphon`, `sanctum_pegasus`) mounts."""
    if "wyvern" in mount_id:
        bp = P3_STAGED / "brushes" / "pale_mounts_wyvern.brush"
        root = P3_STAGED
    else:
        bp = P4_2_STAGED / "brushes" / "pale_mounts_pegasus_gryphon.brush"
        root = P4_2_STAGED

    sfx = "_air" if airborne else ""
    layers: List[Tuple[Image.Image, dict]] = []
    layers.append(load_brush_sprite(bp, root, f"pale_mount_back_{mount_id}{sfx}"))
    tack_id = f"pale_saddle_{mount_id}_air" if airborne else f"pale_tack_{mount_id}"
    try:
        layers.append(load_brush_sprite(bp, root, tack_id))
    except KeyError:
        pass

    base_im = assemble_world_layers(layers, world_box=(-155, 155, -95, 145), scale=2.2, mirror_x=False, trim=False)
    if rider_rgba is not None:
        rw, rh = rider_rgba.size
        # Seat rider snugly in the mount saddle socket (world origin (0, -15) -> pixel (341, 352))
        rx = int(base_im.width * 0.46 - rw * 0.48)
        ry = int(base_im.height * 0.65 - rh * 0.80)
        base_im.alpha_composite(rider_rgba, (rx, ry))

    front_im, front_m = load_brush_sprite(bp, root, f"pale_mount_front_{mount_id}{sfx}")
    front_canvas = assemble_world_layers([(front_im, front_m)], world_box=(-155, 155, -95, 145), scale=2.2, mirror_x=False, trim=False)
    base_im.alpha_composite(front_canvas)
    if not facing_right:
        base_im = ImageOps.mirror(base_im)
    return trim_rgba(base_im, pad=4)


# ---------------------------------------------------------------------------
# 5. Post-JPEG Quantitative Metrics & 1.7.12 Softening Calibrator
# ---------------------------------------------------------------------------

def measure_banner_metrics(rgb_u8: np.ndarray) -> Dict[str, float]:
    arr = rgb_u8.astype(np.float32)
    y = 0.299 * arr[:, :, 0] + 0.587 * arr[:, :, 1] + 0.114 * arr[:, :, 2]
    p10, p50, p90 = np.percentile(y, [10, 50, 90])
    lap4 = (
        -4.0 * y[1:-1, 1:-1]
        + y[:-2, 1:-1]
        + y[2:, 1:-1]
        + y[1:-1, :-2]
        + y[1:-1, 2:]
    )
    lap_rms = float(np.sqrt(np.mean(lap4 * lap4)))
    return {
        "p10": round(float(p10), 2),
        "median_y": round(float(p50), 2),
        "p90": round(float(p90), 2),
        "p90_p10": round(float(p90 - p10), 2),
        "lap_rms": round(lap_rms, 2),
    }


def calibrate_and_save_banner_jpg(
    canvas_2x: np.ndarray,
    out_jpg_path: Path,
    target_range: float = 93.0,
    target_p10: float = 21.5,
    target_lap: float = 39.8,
    seed: int = 505,
) -> Dict[str, object]:
    im_2x = Image.fromarray(np.clip(canvas_2x, 0, 255).astype(np.uint8), "RGB")
    im_1x = im_2x.resize((W1, H1), Image.Resampling.LANCZOS)
    base = np.asarray(im_1x, dtype=np.float32)

    oil_grain = directional_bristle_field(H1, W1, angle_deg=14.0, seed=seed, scale=3) * 0.65 + (
        directional_bristle_field(H1, W1, angle_deg=-76.0, seed=seed + 19, scale=2) * 0.35
    )
    y0 = 0.299 * base[:, :, 0] + 0.587 * base[:, :, 1] + 0.114 * base[:, :, 2]
    gy, gx = np.gradient(y0)
    edge_w = np.clip(np.hypot(gx, gy) / 14.0, 0.28, 1.0)

    gain_range = 1.0
    lift_p10 = 0.0
    detail_k = 0.0
    out_jpg_path.parent.mkdir(parents=True, exist_ok=True)
    jpg_bytes = b""

    for _ in range(10):
        y = 0.299 * base[:, :, 0] + 0.587 * base[:, :, 1] + 0.114 * base[:, :, 2]
        p10_cur, p90_cur = np.percentile(y, [10, 90])
        span_cur = max(12.0, float(p90_cur - p10_cur))
        y_mapped = (y - p10_cur) * ((target_range * gain_range) / span_cur) + (target_p10 + lift_p10)
        y_mapped = 6.0 + np.maximum(0.0, y_mapped - 6.0)
        over = np.maximum(0.0, y_mapped - 218.0)
        y_mapped = np.minimum(y_mapped, 218.0) + 34.0 * (1.0 - np.exp(-over / 34.0))

        ratio = y_mapped / np.maximum(y, 3.0)
        work = base * (0.12 + 0.88 * ratio[:, :, None]) + (y_mapped - y)[:, :, None] * 0.12
        work = np.clip(work, 0.0, 255.0)

        if detail_k < -0.02:
            strength = min(0.88, -detail_k)
            work = C.bilateral_approx_rgb(work, spatial_radius=1, range_sigma=24.0, strength=strength)
            if detail_k < -0.55:
                work = C.bilateral_approx_rgb(work, spatial_radius=1, range_sigma=28.0, strength=min(0.65, -detail_k - 0.45))
        elif detail_k > 0.02:
            blur = np.asarray(
                Image.fromarray(np.clip(work, 0, 255).astype(np.uint8), "RGB").filter(ImageFilter.GaussianBlur(radius=0.95)),
                dtype=np.float32,
            )
            high = work - blur
            work = np.clip(work + high * (detail_k * 1.45) + (oil_grain * edge_w * detail_k * 3.0)[:, :, None], 0.0, 255.0)

        buf = io.BytesIO()
        Image.fromarray(np.clip(np.round(work), 0, 255).astype(np.uint8), "RGB").save(
            buf, format="JPEG", quality=92, subsampling=0, optimize=True
        )
        jpg_bytes = buf.getvalue()
        reloaded = np.asarray(Image.open(io.BytesIO(jpg_bytes)).convert("RGB"), dtype=np.uint8)
        m = measure_banner_metrics(reloaded)

        rng_err = target_range - m["p90_p10"]
        p10_err = target_p10 - m["p10"]
        lap_err = target_lap - m["lap_rms"]

        if (83.0 <= m["p90_p10"] <= 108.0) and (36.8 <= m["lap_rms"] <= 43.2) and (15.5 <= m["p10"] <= 31.5):
            out_jpg_path.write_bytes(jpg_bytes)
            break

        gain_range *= float(np.clip(1.0 + 0.55 * (rng_err / max(40.0, target_range)), 0.82, 1.22))
        lift_p10 += float(np.clip(p10_err * 0.65, -6.0, 6.0))
        detail_k += float(np.clip(lap_err * 0.045, -0.28, 0.28))
        detail_k = float(np.clip(detail_k, -1.15, 1.35))
    else:
        out_jpg_path.write_bytes(jpg_bytes)

    disk_im = Image.open(out_jpg_path)
    assert disk_im.size == (W1, H1) and disk_im.mode == "RGB", f"Bad JPEG format on {out_jpg_path}"
    disk_m = measure_banner_metrics(np.asarray(disk_im, dtype=np.uint8))
    assert 80.0 <= disk_m["p90_p10"] <= 112.0, f"{out_jpg_path.name} p90-p10={disk_m['p90_p10']} outside [80, 112]!"
    assert 35.0 <= disk_m["lap_rms"] <= 45.0, f"{out_jpg_path.name} lap_rms={disk_m['lap_rms']} outside [35, 45]!"
    sha256 = hashlib.sha256(out_jpg_path.read_bytes()).hexdigest()
    return {
        "file": out_jpg_path.name,
        "width": W1,
        "height": H1,
        "bytes": out_jpg_path.stat().st_size,
        "sha256": sha256,
        **disk_m,
    }
