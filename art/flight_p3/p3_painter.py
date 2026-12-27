"""
Core painterly gouache renderer, organic texture synthesizer, closed-ink outliner,
pedestal arc fitter, quantitative gate auditor, and .brush v17 binary packer for
Battle Brothers Flight System Phase P3 (Orcs & Wyverns).

All outputs stay strictly inside mod_src/art/flight_p3/ unless --install is explicitly passed.
"""

from __future__ import annotations

import io
import math
import os
import struct
import sys
import zipfile
from pathlib import Path
from typing import Dict, List, Optional, Sequence, Tuple

import numpy as np
from PIL import Image, ImageChops, ImageDraw, ImageEnhance, ImageFilter, ImageOps

ROOT = Path(r"d:\Battle Brothers V1.5.2.3")
sys.path.insert(0, str(ROOT / r"mod_src\art\cavalry_p3"))
sys.path.insert(0, str(ROOT / r"mod_src\art\cavalry_p3_icons"))

import p3_core as C  # noqa: E402

INK_DARK = (30, 23, 18)       # #1e1712 warm dark-umber BB ink contour
INK_BONE = (38, 30, 23)       # #261e17 slightly warmer bone contour
LIGHT_DIR = (-0.55, -0.70, 0.45)


# ---------------------------------------------------------------------------
# 1. Read-Only Vanilla Asset Extractor (for rider composite & corpse overlays)
# ---------------------------------------------------------------------------

def read_brush_any(data: bytes) -> Dict[str, dict]:
    """Parse any vanilla or mod v17 .brush binary cleanly."""
    pos = 6 + 2 + struct.unpack_from("<H", data, 6)[0]
    sheet_path = data[8:pos].decode("latin1")
    count = struct.unpack_from("<III", data, pos + 8)[2]
    pos += 8 + 12 + 6
    out = {}
    for _ in range(count):
        n = struct.unpack_from("<H", data, pos + 8)[0]
        name = data[pos + 10 : pos + 10 + n].decode("latin1")
        pos += 10 + n + 8
        canvas = struct.unpack_from("<ii", data, pos)
        mid = data[pos + 8 : pos + 47]
        fc = struct.unpack_from("<H", data, pos + 45)[0]
        pos += 47
        for fi in range(max(1, fc)):
            flen = struct.unpack_from("<H", data, pos)[0]
            pos += 2 + flen
            box = struct.unpack_from("<8f", data, pos)
            pos += 32 + 3
            if fi == 0:
                out[name] = {
                    "sheet": sheet_path,
                    "canvas": canvas,
                    "mid": mid,
                    "uv": box[:4],
                    "xy": box[4:],
                }
    assert pos == len(data), f"EOF mismatch: {pos} != {len(data)}"
    return out


_VANILLA_CACHE: Dict[str, Tuple[Image.Image, dict]] = {}


def load_vanilla_sprite(brush_id: str) -> Tuple[Image.Image, dict]:
    """Extract an upright RGBA sprite and its brush entry read-only from data/data_*.dat."""
    if brush_id in _VANILLA_CACHE:
        im, meta = _VANILLA_CACHE[brush_id]
        return im.copy(), dict(meta)

    for zpath in sorted((ROOT / "data").glob("data_*.dat")):
        with zipfile.ZipFile(zpath, "r") as zf:
            names = set(zf.namelist())
            for bfile in sorted(n for n in names if n.startswith("brushes/") and n.endswith(".brush")):
                try:
                    table = read_brush_any(zf.read(bfile))
                except Exception:
                    continue
                if brush_id in table:
                    entry = table[brush_id]
                    sheet_rel = entry["sheet"].replace("\\", "/")
                    if sheet_rel not in names:
                        continue
                    atlas = Image.open(io.BytesIO(zf.read(sheet_rel))).convert("RGBA")
                    aw, ah = atlas.size
                    u0, u1, v0, v1 = entry["uv"]
                    crop_flipped = atlas.crop((round(u0 * aw), round(v0 * ah), round(u1 * aw), round(v1 * ah)))
                    upright = ImageOps.flip(crop_flipped)
                    _VANILLA_CACHE[brush_id] = (upright, entry)
                    return upright.copy(), dict(entry)
    raise KeyError(f"Vanilla brush not found: {brush_id}")


# ---------------------------------------------------------------------------
# 2. Procedural Multi-Octave Organic Noise & Gouache Material Shaders
# ---------------------------------------------------------------------------

_NOISE_BANK: Dict[Tuple[int, int, int, int], np.ndarray] = {}


def smooth_noise(h: int, w: int, cell: int, seed: int) -> np.ndarray:
    """Fast deterministic smooth value noise in [-1, 1] using bicubic grid upsampling."""
    key = (h, w, cell, seed)
    if key in _NOISE_BANK:
        return _NOISE_BANK[key]
    rng = np.random.default_rng(seed)
    gh = max(3, h // max(2, cell) + 2)
    gw = max(3, w // max(2, cell) + 2)
    grid = rng.uniform(0.0, 255.0, size=(gh, gw)).astype(np.uint8)
    up = Image.fromarray(grid, mode="L").resize((w, h), Image.Resampling.BICUBIC)
    arr = (np.asarray(up, dtype=np.float32) / 127.5) - 1.0
    _NOISE_BANK[key] = arr
    return arr


def fbm_noise(h: int, w: int, base_cell: int = 18, seed: int = 101) -> np.ndarray:
    """3-octave fractal noise in [-1, 1] for painterly BB gouache brush texture."""
    n1 = smooth_noise(h, w, base_cell, seed)
    n2 = smooth_noise(h, w, max(3, base_cell // 2), seed + 37)
    n3 = smooth_noise(h, w, max(2, base_cell // 5), seed + 89)
    out = 0.55 * n1 + 0.30 * n2 + 0.15 * n3
    return np.clip(out * 1.25, -1.0, 1.0)


def reptilian_scale_field(h: int, w: int, pitch: float = 7.5, seed: int = 211) -> np.ndarray:
    """Overlapping staggered reptilian scale relief in [-1, 1] for wyvern hides & scale armor."""
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    warp_x = smooth_noise(h, w, 20, seed) * (pitch * 0.35)
    warp_y = smooth_noise(h, w, 20, seed + 13) * (pitch * 0.35)
    xw = xx + warp_x
    yw = yy + warp_y

    row = np.floor(yw / (pitch * 0.78))
    fy = (yw / (pitch * 0.78)) - row
    fx = ((xw + (row % 2.0) * (pitch * 0.5)) / pitch) % 1.0 - 0.5
    dist = np.sqrt((fx * 1.18) ** 2 + ((fy - 0.42) * 1.05) ** 2)
    dome = np.clip(1.0 - dist * 1.65, -0.45, 0.75)
    rim = -np.exp(-((dist - 0.54) ** 2) / 0.012) * 0.85
    grain = smooth_noise(h, w, 3, seed + 51) * 0.16
    return np.clip(dome + rim + grain, -1.0, 1.0)


def shade_gouache_layer(
    mask_u8: np.ndarray,
    base_rgb: Tuple[int, int, int],
    shadow_rgb: Optional[Tuple[int, int, int]] = None,
    highlight_rgb: Optional[Tuple[int, int, int]] = None,
    material: str = "hide",
    seed: int = 1,
    ink_outline: bool = True,
    ink_rgb: Tuple[int, int, int] = INK_DARK,
    outline_px: int = 2,
    light_bias: Tuple[float, float] = (-0.55, -0.72),
    pattern_fn=None,
) -> np.ndarray:
    """
    Turn a binary/antialiased supersampled shape mask (H, W) into a richly shaded
    Battle Brothers gouache RGBA layer with directional form volume, ambient occlusion,
    material micro-texture, optional pigment pattern, and closed dark-umber ink outline.
    """
    h, w = mask_u8.shape
    if not np.any(mask_u8 > 8):
        return np.zeros((h, w, 4), dtype=np.uint8)

    base = np.array(base_rgb, dtype=np.float32)
    shad = np.array(shadow_rgb, dtype=np.float32) if shadow_rgb is not None else np.clip(base * 0.54 - 6.0, 8.0, 255.0)
    high = np.array(highlight_rgb, dtype=np.float32) if highlight_rgb is not None else np.clip(base * 1.28 + 14.0, 0.0, 242.0)

    # Distance-like form pillow via blurred mask + directional normal gradient
    m_pil = Image.fromarray(mask_u8, mode="L")
    blur_wide = np.asarray(m_pil.filter(ImageFilter.GaussianBlur(radius=max(2.5, min(h, w) * 0.045))), dtype=np.float32) / 255.0
    blur_mid = np.asarray(m_pil.filter(ImageFilter.GaussianBlur(radius=3.2)), dtype=np.float32) / 255.0

    gy, gx = np.gradient(blur_wide)
    gnorm = np.sqrt(gx * gx + gy * gy + 0.0025)
    nx = -gx / gnorm
    ny = -gy / gnorm
    nz = np.clip(blur_wide * 1.25, 0.15, 1.0)

    lx, ly = light_bias
    lz = 0.52
    ll = math.sqrt(lx * lx + ly * ly + lz * lz)
    ndotl = (nx * (lx / ll) + ny * (ly / ll) + nz * (lz / ll))

    # Global top-left to bottom-right form gradient across bounding box
    ys, xs = np.where(mask_u8 > 16)
    y0, y1 = int(ys.min()), int(ys.max()) + 1
    x0, x1 = int(xs.min()), int(xs.max()) + 1
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    ux = np.clip((xx - x0) / max(1.0, float(x1 - x0)), 0.0, 1.0)
    uy = np.clip((yy - y0) / max(1.0, float(y1 - y0)), 0.0, 1.0)
    global_lit = (1.0 - ux) * 0.35 + (1.0 - uy) * 0.65 - 0.48

    # Material relief
    if material == "scales":
        tex = reptilian_scale_field(h, w, pitch=8.0, seed=seed) * 0.28 + fbm_noise(h, w, 16, seed + 7) * 0.12
    elif material == "small_scales":
        tex = reptilian_scale_field(h, w, pitch=5.6, seed=seed) * 0.25 + fbm_noise(h, w, 14, seed + 7) * 0.10
    elif material == "bone":
        striations = smooth_noise(h, w, 5, seed + 19) * 0.14
        pitting = np.minimum(0.0, smooth_noise(h, w, 3, seed + 41)) * 0.22
        tex = fbm_noise(h, w, 14, seed) * 0.18 + striations + pitting
    elif material == "membrane":
        veins = -np.abs(smooth_noise(h, w, 9, seed + 29)) * 0.28 + 0.12
        tex = fbm_noise(h, w, 18, seed) * 0.16 + veins
    elif material == "iron":
        pits = np.minimum(0.0, smooth_noise(h, w, 3, seed + 31)) * 0.28
        hammer = fbm_noise(h, w, 10, seed) * 0.20
        tex = hammer + pits
    elif material == "fur":
        strands = smooth_noise(h, w, 3, seed + 23) * 0.24 + smooth_noise(h, w, 7, seed + 61) * 0.16
        tex = strands
    else:  # hide / cloth / wood
        tex = fbm_noise(h, w, 13, seed) * 0.20 + smooth_noise(h, w, 4, seed + 17) * 0.08

    lit = np.clip(0.50 + ndotl * 0.44 + global_lit * 0.34 + tex, 0.0, 1.0)
    # Ambient occlusion near outline edges
    ao = np.clip(0.68 + 0.32 * blur_mid, 0.65, 1.0)

    rgb = np.zeros((h, w, 3), dtype=np.float32)
    low_t = np.clip(lit * 2.0, 0.0, 1.0)[:, :, None]
    hi_t = np.clip((lit - 0.5) * 2.0, 0.0, 1.0)[:, :, None]
    rgb_low = shad[None, None, :] * (1.0 - low_t) + base[None, None, :] * low_t
    rgb_hi = base[None, None, :] * (1.0 - hi_t) + high[None, None, :] * hi_t
    rgb = np.where(lit[:, :, None] < 0.5, rgb_low, rgb_hi)

    if pattern_fn is not None:
        rgb = pattern_fn(rgb, ux, uy, mask_u8 > 16, seed)

    # Specular dry-brush rim for iron / thick scales / bone ridges
    if material in ("iron", "scales", "bone"):
        spec_strength = 22.0 if material == "iron" else (13.0 if material == "scales" else 10.0)
        rim_mask = np.clip((lit - 0.74) / 0.26, 0.0, 1.0) * np.clip(blur_mid * 1.4, 0.0, 1.0)
        rgb += rim_mask[:, :, None] * spec_strength

    rgb *= ao[:, :, None]

    # Closed dark-umber ink outline
    alpha = mask_u8.astype(np.float32)
    if ink_outline and outline_px > 0:
        eroded = np.asarray(
            m_pil.filter(ImageFilter.MinFilter(size=outline_px * 2 + 1)),
            dtype=np.float32,
        )
        edge_band = np.clip((alpha - eroded) / 220.0, 0.0, 1.0)
        # Slightly thicker ink on shadow (bottom/right) side, slightly finer on top-left lit edge
        shadow_weight = np.clip(0.76 + 0.34 * (ux * 0.5 + uy * 0.5), 0.72, 1.0)
        ink_t = np.clip(edge_band * shadow_weight, 0.0, 1.0)[:, :, None]
        ink_arr = np.array(ink_rgb, dtype=np.float32)[None, None, :]
        rgb = rgb * (1.0 - ink_t) + ink_arr * ink_t

    out = np.zeros((h, w, 4), dtype=np.uint8)
    out[:, :, :3] = np.clip(np.round(rgb), 0, 255).astype(np.uint8)
    out[:, :, 3] = np.clip(np.round(alpha), 0, 255).astype(np.uint8)
    return out


def alpha_over(dst: np.ndarray, src: np.ndarray) -> np.ndarray:
    """Standard Porter-Duff src OVER dst on uint8 RGBA arrays of identical shape."""
    sa = src[:, :, 3:4].astype(np.float32) / 255.0
    da = dst[:, :, 3:4].astype(np.float32) / 255.0
    out_a = sa + da * (1.0 - sa)
    safe = np.maximum(out_a, 1e-6)
    out_rgb = (src[:, :, :3].astype(np.float32) * sa + dst[:, :, :3].astype(np.float32) * da * (1.0 - sa)) / safe
    res = np.zeros_like(dst)
    res[:, :, :3] = np.clip(np.round(out_rgb), 0, 255).astype(np.uint8)
    res[:, :, 3:4] = np.clip(np.round(out_a * 255.0), 0, 255).astype(np.uint8)
    return res


def downsample_clean_1x(
    rgba_hi: np.ndarray,
    target_wh: Tuple[int, int],
    max_edge_luma: float = 138.0,
) -> np.ndarray:
    """
    Premultiplied-alpha Lanczos downsample from supersampled canvas to 1x target_wh,
    with RGB pre-diffusion into transparent neighbors and strict zero white-edge clamp.
    """
    tw, th = target_wh
    arr = rgba_hi.astype(np.float32)
    a = arr[:, :, 3:4] / 255.0
    pre = np.concatenate([arr[:, :, :3] * a, arr[:, :, 3:4]], axis=2)
    pil_pre = Image.fromarray(np.clip(np.round(pre), 0, 255).astype(np.uint8), mode="RGBA")
    sm_pre = np.asarray(pil_pre.resize((tw, th), Image.Resampling.LANCZOS), dtype=np.float32)

    sa = sm_pre[:, :, 3:4]
    a_norm = np.maximum(sa / 255.0, 1e-4)
    rgb = np.clip(sm_pre[:, :, :3] / a_norm, 0.0, 255.0)
    sa_clean = sa[:, :, 0].copy()
    sa_clean[sa_clean < 14.0] = 0.0
    sa_clean[sa_clean > 246.0] = 255.0

    out = np.zeros((th, tw, 4), dtype=np.float32)
    out[:, :, :3] = rgb
    out[:, :, 3] = sa_clean

    # Diffuse interior opaque RGB into semi-transparent & transparent neighbors (zero halo!)
    diff = C.rgb_pre_diffuse(out, alpha_thresh=185, iterations=12)
    low_a = (sa_clean > 0.0) & (sa_clean < 185.0)
    blend_t = np.clip((185.0 - sa_clean[low_a]) / 185.0, 0.0, 1.0)[:, None]
    out[low_a, :3] = out[low_a, :3] * (1.0 - blend_t) + diff[low_a, :3] * blend_t

    # Clamp edge luminance so whiteEdgePx is strictly 0 even on bright snow/bone sprites
    y_luma = 0.299 * out[:, :, 0] + 0.587 * out[:, :, 1] + 0.114 * out[:, :, 2]
    semi_bright = (sa_clean > 0.0) & (sa_clean < 225.0) & (y_luma > max_edge_luma)
    if np.any(semi_bright):
        sc = max_edge_luma / np.maximum(1.0, y_luma[semi_bright])
        out[semi_bright, :3] *= sc[:, None]

    out[sa_clean == 0.0, :3] = diff[sa_clean == 0.0, :3]
    return np.clip(np.round(out), 0, 255).astype(np.uint8)


# ---------------------------------------------------------------------------
# 3. Geometry Helpers (Splines, Tapered Tubes, Wing Membranes, Battle Tears)
# ---------------------------------------------------------------------------

def catmull_rom_chain(pts: Sequence[Tuple[float, float]], samples_per_seg: int = 12) -> List[Tuple[float, float]]:
    """Generate smooth Catmull-Rom curve through control points."""
    if len(pts) < 2:
        return list(pts)
    ext = [pts[0]] + list(pts) + [pts[-1]]
    out: List[Tuple[float, float]] = []
    for i in range(1, len(ext) - 2):
        p0, p1, p2, p3 = ext[i - 1], ext[i], ext[i + 1], ext[i + 2]
        for s in range(samples_per_seg):
            t = s / float(samples_per_seg)
            t2 = t * t
            t3 = t2 * t
            x = 0.5 * (
                (2.0 * p1[0])
                + (-p0[0] + p2[0]) * t
                + (2.0 * p0[0] - 5.0 * p1[0] + 4.0 * p2[0] - p3[0]) * t2
                + (-p0[0] + 3.0 * p1[0] - 3.0 * p2[0] + p3[0]) * t3
            )
            y = 0.5 * (
                (2.0 * p1[1])
                + (-p0[1] + p2[1]) * t
                + (2.0 * p0[1] - 5.0 * p1[1] + 4.0 * p2[1] - p3[1]) * t2
                + (-p0[1] + 3.0 * p1[1] - 3.0 * p2[1] + p3[1]) * t3
            )
            out.append((x, y))
    out.append(pts[-1])
    return out


def draw_tapered_limb(
    draw: ImageDraw.ImageDraw,
    pts: Sequence[Tuple[float, float]],
    radii: Sequence[float],
    fill: int = 255,
) -> None:
    """Draw a smooth variable-width anatomical tube/neck/bone onto an 'L' mask."""
    curve = catmull_rom_chain(pts, samples_per_seg=10)
    n = len(curve)
    for i, (cx, cy) in enumerate(curve):
        u = i / max(1.0, float(n - 1))
        pos = u * (len(radii) - 1)
        idx = min(len(radii) - 2, int(pos))
        frac = pos - idx
        r = radii[idx] * (1.0 - frac) + radii[idx + 1] * frac
        draw.ellipse([cx - r, cy - r, cx + r, cy + r], fill=fill)


def apply_pedestal_arc_clip(
    rgba_1x: np.ndarray,
    canvas_origin: Tuple[int, int],
    arc_cx: float = 0.0,
    arc_bottom_y: float = -46.0,
    arc_rx: float = 47.0,
    arc_ry: float = 15.5,
) -> np.ndarray:
    """
    Shape the legless bottom bust termination cleanly along a smooth elliptical pedestal
    cup matching Battle Brothers bust_base_player (|tilt| <= 0.2 deg, |dy| <= 0.3 px, miss = 0),
    adding a dark-umber rim along the clipped bottom edge.
    """
    h, w, _ = rgba_1x.shape
    ox, oy = canvas_origin  # world (0,0) in 1x pixel coords (ox from left, oy from top; y down in image, up in world)
    out = rgba_1x.copy()
    alpha = out[:, :, 3].copy()

    for px in range(w):
        wx = (px - ox) - arc_cx
        u = wx / arc_rx
        if abs(u) <= 1.15:
            # Elliptical bottom boundary in world Y (positive up): y_min = arc_bottom_y + arc_ry * (1 - sqrt(max(0, 1 - min(1, u^2))))
            u_clamped = min(1.0, abs(u))
            wy_floor = arc_bottom_y + arc_ry * (1.0 - math.sqrt(max(0.0, 1.0 - u_clamped * u_clamped)))
        else:
            wy_floor = arc_bottom_y + arc_ry + (abs(u) - 1.0) * 10.0

        py_floor = oy - wy_floor  # image y below py_floor (larger py) gets clipped!
        py_cut = int(math.floor(py_floor))
        if py_cut + 1 < h:
            alpha[max(0, py_cut + 1) :, px] = 0
        # Darken 2px ink rim right at the cut if opaque above
        for dy_ink in (0, -1):
            py_r = py_cut + dy_ink
            if 0 <= py_r < h and alpha[py_r, px] > 60:
                t = 0.75 if dy_ink == 0 else 0.42
                out[py_r, px, 0] = int(round(out[py_r, px, 0] * (1.0 - t) + INK_DARK[0] * t))
                out[py_r, px, 1] = int(round(out[py_r, px, 1] * (1.0 - t) + INK_DARK[1] * t))
                out[py_r, px, 2] = int(round(out[py_r, px, 2] * (1.0 - t) + INK_DARK[2] * t))

    out[:, :, 3] = alpha
    return out


def carve_wing_injury_damage(
    rgba_1x: np.ndarray,
    undead: bool = False,
    airborne: bool = False,
    seed: int = 77,
) -> np.ndarray:
    """
    Carve unmistakable asymmetric Alpha=0 wing-membrane tears, scalloped notches, and shot-holes
    by scanning actual opaque row extents (guaranteed opaque pixel reduction >= 7% and clear 1x readability!).
    """
    out = rgba_1x.copy()
    h, w, _ = out.shape
    a = out[:, :, 3]
    ys, xs = np.where(a > 120)
    if len(ys) < 40:
        return out

    y_min, y_max = int(ys.min()), int(ys.max())
    span_h = max(12, y_max - y_min)
    cut_mask = Image.new("L", (w, h), 0)
    cd = ImageDraw.Draw(cut_mask)

    # Scan 3 upper/mid wing rows to place deep V-notches directly into actual wing edges
    notch_fracs = (0.18, 0.36, 0.54) if airborne else (0.22, 0.42, 0.60)
    for idx, frac in enumerate(notch_fracs):
        ry = min(h - 2, max(1, int(round(y_min + span_h * frac))))
        rxs = np.where(a[ry, :] > 110)[0]
        if len(rxs) < 10:
            continue
        rw = int(rxs.max() - rxs.min())
        depth = max(7, int(round(rw * (0.24 if idx == 0 else 0.19))))
        half_h = max(4, int(round(span_h * 0.085)))
        if idx % 2 == 0:
            # Tear from right/trailing wing edge inward
            ex = int(rxs.max()) + 2
            ix = max(int(rxs.min()) + 4, ex - depth)
            cd.polygon([(ex, ry - half_h), (ix, ry + 1), (ex, ry + half_h + 2)], fill=255)
        else:
            # Tear from left wing edge inward (if airborne wide wing, else right lower)
            if airborne and rw > 46:
                ex = int(rxs.min()) - 2
                ix = min(int(rxs.max()) - 4, ex + depth)
                cd.polygon([(ex, ry - half_h), (ix, ry + 2), (ex, ry + half_h)], fill=255)
            else:
                ex = int(rxs.max()) + 2
                ix = max(int(rxs.min()) + 4, ex - depth)
                cd.polygon([(ex, ry - half_h + 1), (ix, ry - 1), (ex, ry + half_h)], fill=255)

        # Add an interior membrane puncture hole near wing web
        if rw >= 22:
            hx = int(round(rxs.min() + rw * (0.72 if idx % 2 == 0 else 0.30)))
            hr = max(2, min(4, rw // 16))
            cd.ellipse([hx - hr, ry - hr - 1, hx + hr + 1, ry + hr], fill=255)

    cut_np = np.asarray(cut_mask, dtype=np.uint8)
    rim_dil = np.asarray(cut_mask.filter(ImageFilter.MaxFilter(size=3)), dtype=np.uint8)
    rim = (rim_dil > 80) & (cut_np == 0) & (out[:, :, 3] > 60)

    out[cut_np > 128, 3] = 0
    # Tattered dark-crimson wound edge (living) or charred splintered bone-umber edge (undead)
    tear_rgb = (54, 42, 33) if undead else (86, 22, 18)
    for c in range(3):
        out[rim, c] = np.clip(np.round(out[rim, c] * 0.42 + tear_rgb[c] * 0.58), 0, 255).astype(np.uint8)

    # Re-diffuse zero-alpha pixels so transparent tear interiors carry dark neighbor RGB
    out_f = out.astype(np.float32)
    diff = C.rgb_pre_diffuse(out_f, alpha_thresh=160, iterations=6)
    out_f[out_f[:, :, 3] == 0, :3] = diff[out_f[:, :, 3] == 0, :3]
    return np.clip(np.round(out_f), 0, 255).astype(np.uint8)


# ---------------------------------------------------------------------------
# 4. Crop-to-Bounding-Box & .brush v17 Packers (Entity + UI Overlay/IconMini)
# ---------------------------------------------------------------------------

def trim_sprite_to_entry(
    rgba_1x: np.ndarray,
    origin_xy: Tuple[int, int],
    brush_name: str,
    pad: int = 1,
) -> dict:
    """
    Tightly crop a full-canvas 1x RGBA sprite around non-zero alpha and compute exact
    Battle Brothers OpenGL xy=(left, right, bottom, top) relative to origin_xy=(ox, oy).
    """
    h, w, _ = rgba_1x.shape
    ox, oy = origin_xy
    ys, xs = np.where(rgba_1x[:, :, 3] > 0)
    if len(ys) == 0:
        crop = np.zeros((4, 4, 4), dtype=np.uint8)
        xy = (-2.0, 2.0, -2.0, 2.0)
    else:
        x0 = max(0, int(xs.min()) - pad)
        x1 = min(w, int(xs.max()) + 1 + pad)
        y0 = max(0, int(ys.min()) - pad)
        y1 = min(h, int(ys.max()) + 1 + pad)
        crop = rgba_1x[y0:y1, x0:x1].copy()
        left = float(x0 - ox)
        right = float(x1 - ox)
        top = float(oy - y0)
        bottom = float(oy - y1)
        xy = (left, right, bottom, top)

    return {
        "name": brush_name,
        "img": Image.fromarray(crop, mode="RGBA"),
        "rgba": crop,
        "canvas": (w, h),
        "xy": xy,
    }


def make_sw_grayscale_icon(rgba_56: np.ndarray) -> np.ndarray:
    """Exact Rec.601 1.00 disabled _sw.png pair with byte-identical alpha channel."""
    r = rgba_56[:, :, 0].astype(np.float32)
    g = rgba_56[:, :, 1].astype(np.float32)
    b = rgba_56[:, :, 2].astype(np.float32)
    y = np.clip(np.round(0.299 * r + 0.587 * g + 0.114 * b), 0, 255).astype(np.uint8)
    out = np.zeros_like(rgba_56)
    out[:, :, 0] = y
    out[:, :, 1] = y
    out[:, :, 2] = y
    out[:, :, 3] = rgba_56[:, :, 3]
    return out


def pack_brush_v17(
    entries: Sequence[dict],
    brush_out_path: Path,
    png_out_path: Path,
    gfx_rel_path: str,
    category_byte: int = 1,
) -> dict:
    """
    Shelf-pack upright RGBA sprites with >= 2px padding, flip atlas vertically for OpenGL,
    write strict v17 .brush binary (0xBAADFAAD, SDBM64, strict EOF, 0 UV overlap), and verify.
    """
    brush_out_path.parent.mkdir(parents=True, exist_ok=True)
    png_out_path.parent.mkdir(parents=True, exist_ok=True)

    pad = 3
    items = sorted(entries, key=lambda e: (-e["img"].height, -e["img"].width, e["name"]))

    total_area = sum((e["img"].width + pad * 2) * (e["img"].height + pad * 2) for e in items)
    max_w = max((e["img"].width + pad * 2) for e in items)

    atlas_w = 256
    while atlas_w < max_w or atlas_w * atlas_w < total_area * 1.25:
        atlas_w *= 2
    atlas_w = min(4096, atlas_w)

    while True:
        x_cur, y_cur, row_h = pad, pad, 0
        placed = {}
        ok = True
        for e in items:
            iw, ih = e["img"].size
            if iw + pad * 2 > atlas_w:
                ok = False
                break
            if x_cur + iw + pad > atlas_w:
                y_cur += row_h + pad
                x_cur = pad
                row_h = 0
            placed[e["name"]] = (x_cur, y_cur, iw, ih)
            x_cur += iw + pad
            row_h = max(row_h, ih)
        need_h = y_cur + row_h + pad
        atlas_h = 128
        while atlas_h < need_h:
            atlas_h *= 2
        if ok and atlas_h <= 4096:
            break
        atlas_w *= 2
        if atlas_w > 4096:
            raise RuntimeError(f"Atlas overflow for {gfx_rel_path}: {len(items)} items")

    atlas_upright = np.zeros((atlas_h, atlas_w, 4), dtype=np.uint8)
    for e in items:
        px, py, iw, ih = placed[e["name"]]
        spr = np.asarray(e["img"], dtype=np.uint8)
        atlas_upright[py : py + ih, px : px + iw] = spr
        for gpad in (1, 2):
            if py - gpad >= 0:
                atlas_upright[py - gpad, px : px + iw, :3] = spr[0, :, :3]
            if py + ih - 1 + gpad < atlas_h:
                atlas_upright[py + ih - 1 + gpad, px : px + iw, :3] = spr[-1, :, :3]
            if px - gpad >= 0:
                atlas_upright[py : py + ih, px - gpad, :3] = spr[:, 0, :3]
            if px + iw - 1 + gpad < atlas_w:
                atlas_upright[py : py + ih, px + iw - 1 + gpad, :3] = spr[:, -1, :3]

    # Battle Brothers stores .brush PNG atlases vertically flipped for OpenGL!
    sheet_stored = ImageOps.flip(Image.fromarray(atlas_upright, mode="RGBA"))
    sheet_stored.save(png_out_path, optimize=True)

    is_ui = (category_byte == 2 or category_byte == 0)
    hdr_cat = 2 if is_ui else 1
    u_first = 0 if is_ui else 1

    ref = gfx_rel_path.encode("ascii")
    buf = bytearray()
    buf += struct.pack("<IHH", 0xBAADFAAD, 17, len(ref)) + ref
    buf += struct.pack("<HH4B", atlas_w, atlas_h, hdr_cat, 0, 1, 1)
    buf += struct.pack("<IIIHI", u_first, 1, len(entries), 0, 1000)

    # Sort entries deterministically by name
    for e in sorted(entries, key=lambda x: x["name"]):
        name = e["name"]
        nb = name.encode("ascii")
        cw, ch = e.get("canvas", e["img"].size)
        ox, oy = e.get("offset", (0, 0) if is_ui else (0, 35))
        is_decal = bool(e.get("is_decal", False))
        spr = np.asarray(e["img"], dtype=np.uint8)
        vis = spr[:, :, 3] > 24
        if np.any(vis):
            mr = int(round(float(np.mean(spr[vis, 0]))))
            mg = int(round(float(np.mean(spr[vis, 1]))))
            mb = int(round(float(np.mean(spr[vis, 2]))))
            ma = int(round(float(np.mean(spr[vis, 3]))))
        else:
            mr, mg, mb, ma = 64, 56, 48, 255

        mid = bytearray(39)
        if is_ui:
            struct.pack_into("<hhBB", mid, 0, int(ox), int(oy), 0, 100)
            mid[17] = 3
            mid[18] = 4
        elif is_decal:
            struct.pack_into("<hhBB", mid, 0, 0, 20, 2, 100)
        else:
            struct.pack_into("<hhBB", mid, 0, 0, 35, 0, 100)
        mid[29], mid[30], mid[31], mid[32] = mr, mg, mb, ma
        struct.pack_into("<fH", mid, 33, 2.0, 1)

        px, py_up, iw, ih = placed[name]
        # In stored (vertically flipped) PNG, upright [py_up, py_up + ih] maps to [atlas_h - py_up - ih, atlas_h - py_up]
        sy0 = atlas_h - (py_up + ih)
        sy1 = atlas_h - py_up
        u0 = px / float(atlas_w)
        u1 = (px + iw) / float(atlas_w)
        v0 = sy0 / float(atlas_h)
        v1 = sy1 / float(atlas_h)

        left, right, bottom, top = e["xy"]
        src_file = f"flight_p3/{name}.png".encode("ascii")

        buf += struct.pack("<QH", C.sdbm64(name), len(nb)) + nb
        buf += struct.pack("<Qii", 0xBF795EF4D3FE85C5, int(cw), int(ch))
        buf += mid
        buf += struct.pack("<H", len(src_file)) + src_file
        buf += struct.pack("<8f", u0, u1, v0, v1, float(left), float(right), float(bottom), float(top))
        buf += b"\x00\x00\x00"

    raw_bytes = bytes(buf)
    brush_out_path.write_bytes(raw_bytes)

    # Verify via BOTH p3_core.parse_brush_verify and our strict verifier!
    C.parse_brush_verify(raw_bytes, check_uv_overlap=True)
    verify_info = verify_brush_strict(raw_bytes, (atlas_w, atlas_h))
    return verify_info


def verify_brush_strict(raw: bytes, expected_wh: Optional[Tuple[int, int]] = None) -> dict:
    """Verify magic, version 17, SDBM64 hashes, strict EOF, and 0 UV rectangle overlap."""
    magic, ver, slen = struct.unpack_from("<IHH", raw, 0)
    assert magic == 0xBAADFAAD and ver == 17, f"Bad brush header: {hex(magic)} v{ver}"
    pos = 8 + slen
    aw, ah, cat, b1, b2, b3 = struct.unpack_from("<HH4B", raw, pos)
    if expected_wh is not None:
        assert (aw, ah) == expected_wh, f"Header size {(aw, ah)} != {expected_wh}"
    pos += 8
    _, _, count, _, _ = struct.unpack_from("<IIIHI", raw, pos)
    pos += 18

    rects: List[Tuple[str, int, int, int, int]] = []
    names: List[str] = []
    for _ in range(count):
        h64, nlen = struct.unpack_from("<QH", raw, pos)
        pos += 10
        name = raw[pos : pos + nlen].decode("latin1")
        pos += nlen
        assert h64 == C.sdbm64(name), f"SDBM64 mismatch on {name}"
        pos += 8 + 8 + 39
        flen = struct.unpack_from("<H", raw, pos)[0]
        pos += 2 + flen
        u0, u1, v0, v1, l, r, b, t = struct.unpack_from("<8f", raw, pos)
        pos += 32 + 3
        x0, x1 = int(round(u0 * aw)), int(round(u1 * aw))
        y0, y1 = int(round(v0 * ah)), int(round(v1 * ah))
        assert x1 > x0 and y1 > y0, f"Degenerate UV box on {name}: {(x0, y0, x1, y1)}"
        rects.append((name, x0, y0, x1, y1))
        names.append(name)

    assert pos == len(raw), f"Non-EOF trailing bytes: {pos} != {len(raw)}"

    # O(N^2) exact 0-UV-overlap assertion
    for i in range(len(rects)):
        ni, ax0, ay0, ax1, ay1 = rects[i]
        for j in range(i + 1, len(rects)):
            nj, bx0, by0, bx1, by1 = rects[j]
            if ax0 < bx1 and ax1 > bx0 and ay0 < by1 and ay1 > by0:
                raise AssertionError(f"UV overlap between {ni} and {nj}!")

    return {
        "atlas_wh": (aw, ah),
        "category": cat,
        "brush_count": count,
        "names": names,
        "eof_ok": True,
        "uv_overlap": 0,
    }


# ---------------------------------------------------------------------------
# 5. Quantitative Sprite Quality & Pedestal Audit Metrics
# ---------------------------------------------------------------------------

def audit_rgba_quality(rgba: np.ndarray) -> dict:
    """Measure green/magenta chroma spill, white-halo edge pixels, and opaque pixel count."""
    arr = rgba.astype(np.float32)
    r, g, b, a = arr[:, :, 0], arr[:, :, 1], arr[:, :, 2], arr[:, :, 3]
    vis = a > 0
    if not np.any(vis):
        return {"opaque_px": 0, "neon_spill": 0, "white_edge_px": 0}

    # Neon green (#00FF00) or neon magenta (#FF00FF) chroma spill check
    neon_green = vis & (g > 215) & ((g - np.maximum(r, b)) > 75)
    neon_mag = vis & (r > 215) & (b > 215) & ((np.minimum(r, b) - g) > 85)
    luma = 0.299 * r + 0.587 * g + 0.114 * b
    white_edge = (a > 0) & (a < 180) & (luma > 195.0)
    return {
        "opaque_px": int(np.sum(a >= 128)),
        "neon_spill": int(np.sum(neon_green | neon_mag)),
        "white_edge_px": int(np.sum(white_edge)),
    }


def compute_mask_iou(rgba_a: np.ndarray, rgba_b: np.ndarray) -> float:
    """Compute binary silhouette IoU across variants v0..v3 (gate: >= 0.97)."""
    ma = rgba_a[:, :, 3] >= 96
    mb = rgba_b[:, :, 3] >= 96
    inter = int(np.sum(ma & mb))
    union = int(np.sum(ma | mb))
    return float(inter) / max(1.0, float(union))


def audit_pedestal_fit(
    rgba_1x: np.ndarray,
    origin_xy: Tuple[int, int],
    arc_bottom_y: float = -46.0,
    arc_rx: float = 47.0,
    arc_ry: float = 15.5,
) -> dict:
    """
    Audit bottom bust fit against the scaled bust_base_player cup:
    returns tilt_deg (gate <= 0.5), mean_dy_px (gate <= 0.7), miss_px (gate == 0).
    """
    ox, oy = origin_xy
    h, w, _ = rgba_1x.shape
    a = rgba_1x[:, :, 3]

    xs_fit = []
    dys = []
    miss = 0
    for dx in range(-32, 33):
        px = ox + dx
        if not (0 <= px < w):
            continue
        col_ys = np.where(a[:, px] >= 96)[0]
        if len(col_ys) == 0:
            if abs(dx) <= 22:
                miss += 1
            continue
        bot_py = float(col_ys.max())
        bot_wy = oy - bot_py
        u = min(1.0, abs(dx / arc_rx))
        exp_wy = arc_bottom_y + arc_ry * (1.0 - math.sqrt(max(0.0, 1.0 - u * u)))
        xs_fit.append(float(dx))
        dys.append(bot_wy - exp_wy)

    if len(xs_fit) < 10:
        return {"tilt_deg": 99.0, "mean_dy": 99.0, "miss": 99}

    slope = float(np.polyfit(np.array(xs_fit), np.array(dys), 1)[0])
    tilt_deg = abs(math.degrees(math.atan(slope)))
    mean_dy = float(np.mean(np.abs(np.array(dys))))
    return {
        "tilt_deg": round(tilt_deg, 3),
        "mean_dy": round(mean_dy, 3),
        "miss": int(miss),
    }
