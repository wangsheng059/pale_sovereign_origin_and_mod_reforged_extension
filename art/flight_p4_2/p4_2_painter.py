"""
Core painterly gouache renderer, avian feather & chainmail/plate material synthesizers,
read-only vanilla/mod sprite loader, closed-ink outliner, pedestal arc fitter,
quantitative gate auditor, and .brush v17 SDBM64 binary packer for
Battle Brothers Flight System Phase P4-2 (Pegasus, Gryphons, Noble Gear & Sanctum).

STRICT ISOLATION: All outputs stay inside mod_src/art/flight_p4_2/ unless --install is passed.
"""

from __future__ import annotations

import io
import math
import struct
import sys
import zipfile
from pathlib import Path
from typing import Dict, List, Optional, Sequence, Tuple

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageOps

ROOT = Path(r"d:\Battle Brothers V1.5.2.3")
MOD_DIR = ROOT / "mod_src/integration/pale_sovereign"
sys.path.insert(0, str(ROOT / r"mod_src\art\cavalry_p3"))

import p3_core as C  # noqa: E402

INK_DARK = (30, 23, 18)       # #1e1712 warm dark-umber BB ink contour
INK_BONE = (38, 30, 23)       # #261e17 warm weathered bone contour
INK_IRON = (24, 22, 22)       # #181616 forged steel contour

# Exact Sanctum Crusader palette sampled from gfx/ui/banners/banner_91.png
SANCTUM_IVORY = (212, 200, 174)
SANCTUM_MAROON = (126, 26, 24)
SANCTUM_OLD_GOLD = (196, 156, 68)
SANCTUM_SILVER = (182, 186, 192)


# ---------------------------------------------------------------------------
# 1. Read-Only Vanilla & Mod Sprite Extractors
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
_MOD_CACHE: Dict[str, Tuple[Image.Image, dict]] = {}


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


def load_mod_sprite(brush_file_stem: str, brush_id: str) -> Tuple[Image.Image, dict]:
    """Extract an upright RGBA sprite read-only from mod_src/integration/pale_sovereign/brushes/<stem>.brush."""
    ck = f"{brush_file_stem}:{brush_id}"
    if ck in _MOD_CACHE:
        im, meta = _MOD_CACHE[ck]
        return im.copy(), dict(meta)

    bpath = MOD_DIR / "brushes" / f"{brush_file_stem}.brush"
    table = read_brush_any(bpath.read_bytes())
    if brush_id not in table:
        raise KeyError(f"Mod brush {brush_id} not found in {bpath}")
    entry = table[brush_id]
    apath = MOD_DIR / entry["sheet"].replace("\\", "/")
    atlas = Image.open(apath).convert("RGBA")
    aw, ah = atlas.size
    u0, u1, v0, v1 = entry["uv"]
    crop_flipped = atlas.crop((round(u0 * aw), round(v0 * ah), round(u1 * aw), round(v1 * ah)))
    upright = ImageOps.flip(crop_flipped)
    _MOD_CACHE[ck] = (upright, entry)
    return upright.copy(), dict(entry)


def place_entry_on_world_canvas(
    im: Image.Image,
    meta: dict,
    canvas_wh: Tuple[int, int],
    origin_xy: Tuple[int, int],
    shift_xy: Tuple[float, float] = (0.0, 0.0),
    scale_xy: Tuple[float, float] = (1.0, 1.0),
) -> np.ndarray:
    """Place an upright sprite with world xy=(l, r, b, t) onto a 1x world canvas (w, h) at origin (ox, oy)."""
    cw, ch = canvas_wh
    ox, oy = origin_xy
    l, r, b, t = meta["xy"]
    sx, sy = scale_xy
    if abs(sx - 1.0) > 1e-3 or abs(sy - 1.0) > 1e-3:
        nw = max(2, int(round(im.width * sx)))
        nh = max(2, int(round(im.height * sy)))
        im_use = im.resize((nw, nh), Image.Resampling.LANCZOS)
        cx_w = 0.5 * (l + r) * sx
        cy_w = 0.5 * (b + t) * sy
        px = int(round(ox + cx_w - nw * 0.5 + shift_xy[0]))
        py = int(round(oy - cy_w - nh * 0.5 - shift_xy[1]))
    else:
        im_use = im
        px = int(round(ox + l + shift_xy[0]))
        py = int(round(oy - t - shift_xy[1]))

    out = Image.new("RGBA", (cw, ch), (0, 0, 0, 0))
    out.paste(im_use, (px, py))
    return sanitize_rgba_1x(np.array(out, dtype=np.uint8, copy=True))


def sanitize_rgba_1x(rgba: np.ndarray, max_edge_luma: float = 138.0) -> np.ndarray:
    """Enforce zero white-halo edge pixels (0 < a < 180 with luma > max_edge_luma) and zero chroma spill."""
    arr = rgba.astype(np.float32)
    sa = arr[:, :, 3]
    y_luma = 0.299 * arr[:, :, 0] + 0.587 * arr[:, :, 1] + 0.114 * arr[:, :, 2]
    semi_bright = (sa > 0.0) & (sa < 215.0) & (y_luma > max_edge_luma)
    if np.any(semi_bright):
        sc = max_edge_luma / np.maximum(1.0, y_luma[semi_bright])
        arr[semi_bright, :3] *= sc[:, None]
    r_c, g_c, b_c = arr[:, :, 0], arr[:, :, 1], arr[:, :, 2]
    neon_g = (sa > 0.0) & (g_c > 210.0) & ((g_c - np.maximum(r_c, b_c)) > 65.0)
    if np.any(neon_g):
        arr[neon_g, 1] = np.maximum(r_c[neon_g], b_c[neon_g]) + 40.0
    neon_m = (sa > 0.0) & (r_c > 210.0) & (b_c > 210.0) & ((np.minimum(r_c, b_c) - g_c) > 75.0)
    if np.any(neon_m):
        arr[neon_m, 0] = g_c[neon_m] + 55.0
        arr[neon_m, 2] = g_c[neon_m] + 55.0
    return np.clip(np.round(arr), 0, 255).astype(np.uint8)


def regrade_preserving_volume(
    rgba: np.ndarray,
    target_rgb: Tuple[int, int, int],
    sat_mix: float = 0.80,
    gain: float = 1.0,
    contrast: float = 1.0,
) -> np.ndarray:
    """Re-pigment a hand-painted gouache sprite while preserving 100% of its brush relief & dark ink contours."""
    out = rgba.astype(np.float32)
    vis = out[:, :, 3] > 10
    if not np.any(vis):
        return rgba.copy()
    luma = 0.299 * out[:, :, 0] + 0.587 * out[:, :, 1] + 0.114 * out[:, :, 2]
    opaque = out[:, :, 3] >= 160
    med_l = max(26.0, float(np.median(luma[opaque])) if np.any(opaque) else 96.0)
    rel = ((luma / med_l - 1.0) * contrast + 1.0) * gain
    rel = np.clip(rel, 0.18, 2.15)
    # Keep dark umber ink outlines (< 36 luma) intact
    ink_w = np.clip((luma - 28.0) / 34.0, 0.0, 1.0)[:, :, None]
    tgt = np.clip(np.array(target_rgb, dtype=np.float32)[None, None, :] * rel[:, :, None], 0.0, 244.0)
    blended = out[:, :, :3] * (1.0 - sat_mix * ink_w) + tgt * (sat_mix * ink_w)
    out[:, :, :3] = np.clip(blended, 0.0, 255.0)
    return sanitize_rgba_1x(np.round(out).astype(np.uint8))


# ---------------------------------------------------------------------------
# 2. Procedural Multi-Octave Noise & Gouache Material Shaders
# ---------------------------------------------------------------------------

_NOISE_BANK: Dict[Tuple[int, int, int, int], np.ndarray] = {}


def smooth_noise(h: int, w: int, cell: int, seed: int) -> np.ndarray:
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
    n1 = smooth_noise(h, w, base_cell, seed)
    n2 = smooth_noise(h, w, max(3, base_cell // 2), seed + 37)
    n3 = smooth_noise(h, w, max(2, base_cell // 5), seed + 89)
    return np.clip((0.55 * n1 + 0.30 * n2 + 0.15 * n3) * 1.25, -1.0, 1.0)


def feather_plumage_field(h: int, w: int, pitch: float = 8.5, angle_deg: float = -22.0, seed: int = 311) -> np.ndarray:
    """Overlapping avian covert/secondary feather vane relief in [-1, 1] for Pegasus & Gryphon plumage."""
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    rad = math.radians(angle_deg)
    ca, sa = math.cos(rad), math.sin(rad)
    xr = xx * ca - yy * sa + smooth_noise(h, w, 18, seed) * (pitch * 0.25)
    yr = xx * sa + yy * ca + smooth_noise(h, w, 18, seed + 17) * (pitch * 0.25)

    row = np.floor(yr / (pitch * 0.85))
    fy = (yr / (pitch * 0.85)) - row
    fx = ((xr + (row % 2.0) * (pitch * 0.5)) / pitch) % 1.0 - 0.5
    dist = np.sqrt((fx * 1.22) ** 2 + ((fy - 0.44) * 0.95) ** 2)
    vane = np.clip(0.95 - dist * 1.55, -0.45, 0.72)
    rachis = np.exp(-((fx * 6.5) ** 2)) * 0.22 * np.clip(1.0 - fy, 0.0, 1.0)
    barbs = smooth_noise(h, w, 3, seed + 43) * 0.14
    rim = -np.exp(-((dist - 0.56) ** 2) / 0.014) * 0.80
    return np.clip(vane + rachis + rim + barbs, -1.0, 1.0)


def chain_scale_field(h: int, w: int, pitch: float = 6.5, seed: int = 419) -> np.ndarray:
    """Forged chainmail & overlapping scale relief in [-1, 1] for mail/scale bardings."""
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    row = np.floor(yy / (pitch * 0.72))
    fy = (yy / (pitch * 0.72)) - row
    fx = ((xx + (row % 2.0) * (pitch * 0.5)) / pitch) % 1.0 - 0.5
    dist = np.sqrt((fx * 1.2) ** 2 + ((fy - 0.45) * 1.1) ** 2)
    dome = np.clip(0.90 - dist * 1.75, -0.5, 0.75)
    rim = -np.exp(-((dist - 0.52) ** 2) / 0.010) * 0.90
    return np.clip(dome + rim + smooth_noise(h, w, 3, seed) * 0.12, -1.0, 1.0)


def shade_gouache_layer(
    mask_u8: np.ndarray,
    base_rgb: Tuple[int, int, int],
    shadow_rgb: Optional[Tuple[int, int, int]] = None,
    highlight_rgb: Optional[Tuple[int, int, int]] = None,
    material: str = "feathers",
    seed: int = 1,
    ink_outline: bool = True,
    ink_rgb: Tuple[int, int, int] = INK_DARK,
    outline_px: int = 2,
    light_bias: Tuple[float, float] = (-0.50, -0.74),
    feather_angle: float = -22.0,
    pattern_fn=None,
) -> np.ndarray:
    """
    Shade a supersampled binary/antialiased mask (H, W) into a rich matte Battle Brothers
    gouache RGBA layer with directional form pillow, material micro-relief, and closed ink contour.
    """
    h, w = mask_u8.shape
    if not np.any(mask_u8 > 8):
        return np.zeros((h, w, 4), dtype=np.uint8)

    base = np.array(base_rgb, dtype=np.float32)
    shad = np.array(shadow_rgb, dtype=np.float32) if shadow_rgb is not None else np.clip(base * 0.54 - 6.0, 8.0, 255.0)
    high = np.array(highlight_rgb, dtype=np.float32) if highlight_rgb is not None else np.clip(base * 1.24 + 13.0, 0.0, 240.0)

    m_pil = Image.fromarray(mask_u8, mode="L")
    blur_wide = np.asarray(m_pil.filter(ImageFilter.GaussianBlur(radius=max(2.5, min(h, w) * 0.042))), dtype=np.float32) / 255.0
    blur_mid = np.asarray(m_pil.filter(ImageFilter.GaussianBlur(radius=3.0)), dtype=np.float32) / 255.0

    gy, gx = np.gradient(blur_wide)
    gnorm = np.sqrt(gx * gx + gy * gy + 0.0025)
    nx = -gx / gnorm
    ny = -gy / gnorm
    nz = np.clip(blur_wide * 1.25, 0.15, 1.0)

    lx, ly = light_bias
    lz = 0.54
    ll = math.sqrt(lx * lx + ly * ly + lz * lz)
    ndotl = nx * (lx / ll) + ny * (ly / ll) + nz * (lz / ll)

    ys, xs = np.where(mask_u8 > 16)
    y0, y1 = int(ys.min()), int(ys.max()) + 1
    x0, x1 = int(xs.min()), int(xs.max()) + 1
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    ux = np.clip((xx - x0) / max(1.0, float(x1 - x0)), 0.0, 1.0)
    uy = np.clip((yy - y0) / max(1.0, float(y1 - y0)), 0.0, 1.0)
    global_lit = (1.0 - ux) * 0.28 + (1.0 - uy) * 0.72 - 0.48

    if material == "feathers":
        tex = feather_plumage_field(h, w, pitch=8.6, angle_deg=feather_angle, seed=seed) * 0.26 + fbm_noise(h, w, 16, seed + 9) * 0.10
    elif material == "fine_feathers":
        tex = feather_plumage_field(h, w, pitch=5.8, angle_deg=feather_angle, seed=seed) * 0.24 + fbm_noise(h, w, 14, seed + 9) * 0.09
    elif material == "mane":
        strands = smooth_noise(h, w, 3, seed + 21) * 0.22 + smooth_noise(h, w, 7, seed + 53) * 0.20 + fbm_noise(h, w, 15, seed) * 0.12
        tex = strands
    elif material == "fur":
        tex = smooth_noise(h, w, 4, seed + 23) * 0.18 + fbm_noise(h, w, 14, seed + 61) * 0.16
    elif material == "mail":
        tex = chain_scale_field(h, w, pitch=6.2, seed=seed) * 0.30 + fbm_noise(h, w, 12, seed + 7) * 0.10
    elif material == "steel":
        pits = np.minimum(0.0, smooth_noise(h, w, 3, seed + 31)) * 0.22
        tex = fbm_noise(h, w, 13, seed) * 0.18 + pits
    elif material == "bone":
        striations = smooth_noise(h, w, 5, seed + 19) * 0.14
        pitting = np.minimum(0.0, smooth_noise(h, w, 3, seed + 41)) * 0.22
        tex = fbm_noise(h, w, 14, seed) * 0.18 + striations + pitting
    else:  # cloth / leather / hide
        tex = fbm_noise(h, w, 13, seed) * 0.18 + smooth_noise(h, w, 4, seed + 17) * 0.08

    lit = np.clip(0.50 + ndotl * 0.43 + global_lit * 0.33 + tex, 0.0, 1.0)
    ao = np.clip(0.68 + 0.32 * blur_mid, 0.65, 1.0)

    low_t = np.clip(lit * 2.0, 0.0, 1.0)[:, :, None]
    hi_t = np.clip((lit - 0.5) * 2.0, 0.0, 1.0)[:, :, None]
    rgb_low = shad[None, None, :] * (1.0 - low_t) + base[None, None, :] * low_t
    rgb_hi = base[None, None, :] * (1.0 - hi_t) + high[None, None, :] * hi_t
    rgb = np.where(lit[:, :, None] < 0.5, rgb_low, rgb_hi)

    if pattern_fn is not None:
        rgb = pattern_fn(rgb, ux, uy, mask_u8 > 16, seed)

    if material in ("steel", "mail", "bone"):
        spec_strength = 26.0 if material == "steel" else (16.0 if material == "mail" else 10.0)
        rim_mask = np.clip((lit - 0.72) / 0.28, 0.0, 1.0) * np.clip(blur_mid * 1.4, 0.0, 1.0)
        rgb += rim_mask[:, :, None] * spec_strength

    rgb *= ao[:, :, None]

    alpha = mask_u8.astype(np.float32)
    if ink_outline and outline_px > 0:
        eroded = np.asarray(m_pil.filter(ImageFilter.MinFilter(size=outline_px * 2 + 1)), dtype=np.float32)
        edge_band = np.clip((alpha - eroded) / 215.0, 0.0, 1.0)
        shadow_weight = np.clip(0.76 + 0.34 * (ux * 0.4 + uy * 0.6), 0.72, 1.0)
        ink_t = np.clip(edge_band * shadow_weight, 0.0, 1.0)[:, :, None]
        ink_arr = np.array(ink_rgb, dtype=np.float32)[None, None, :]
        rgb = rgb * (1.0 - ink_t) + ink_arr * ink_t

    out = np.zeros((h, w, 4), dtype=np.uint8)
    out[:, :, :3] = np.clip(np.round(rgb), 0, 255).astype(np.uint8)
    out[:, :, 3] = np.clip(np.round(alpha), 0, 255).astype(np.uint8)
    return out


def alpha_over(dst: np.ndarray, src: np.ndarray) -> np.ndarray:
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
    """Premultiplied-alpha Lanczos downsample with RGB pre-diffusion and strict zero white-edge clamp."""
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

    diff = C.rgb_pre_diffuse(out, alpha_thresh=185, iterations=12)
    low_a = (sa_clean > 0.0) & (sa_clean < 185.0)
    blend_t = np.clip((185.0 - sa_clean[low_a]) / 185.0, 0.0, 1.0)[:, None]
    out[low_a, :3] = out[low_a, :3] * (1.0 - blend_t) + diff[low_a, :3] * blend_t

    # Clamp semi-transparent edge luminance so whiteEdgePx == 0 even on bright white Pegasus/Sanctum feathers!
    y_luma = 0.299 * out[:, :, 0] + 0.587 * out[:, :, 1] + 0.114 * out[:, :, 2]
    semi_bright = (sa_clean > 0.0) & (sa_clean < 225.0) & (y_luma > max_edge_luma)
    if np.any(semi_bright):
        sc = max_edge_luma / np.maximum(1.0, y_luma[semi_bright])
        out[semi_bright, :3] *= sc[:, None]

    # Also ensure no neon green/magenta spill anywhere
    r_c, g_c, b_c = out[:, :, 0], out[:, :, 1], out[:, :, 2]
    neon_g = (sa_clean > 0.0) & (g_c > 210.0) & ((g_c - np.maximum(r_c, b_c)) > 65.0)
    if np.any(neon_g):
        out[neon_g, 1] = np.maximum(r_c[neon_g], b_c[neon_g]) + 40.0
    neon_m = (sa_clean > 0.0) & (r_c > 210.0) & (b_c > 210.0) & ((np.minimum(r_c, b_c) - g_c) > 75.0)
    if np.any(neon_m):
        out[neon_m, 0] = g_c[neon_m] + 55.0
        out[neon_m, 2] = g_c[neon_m] + 55.0

    out[sa_clean == 0.0, :3] = diff[sa_clean == 0.0, :3]
    return np.clip(np.round(out), 0, 255).astype(np.uint8)


# ---------------------------------------------------------------------------
# 3. Geometry Helpers, Feathered Wing Builder, Pedestal Clipper & Battle Tears
# ---------------------------------------------------------------------------

def catmull_rom_chain(pts: Sequence[Tuple[float, float]], samples_per_seg: int = 10) -> List[Tuple[float, float]]:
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
            x = 0.5 * ((2.0 * p1[0]) + (-p0[0] + p2[0]) * t + (2.0 * p0[0] - 5.0 * p1[0] + 4.0 * p2[0] - p3[0]) * t2 + (-p0[0] + 3.0 * p1[0] - 3.0 * p2[0] + p3[0]) * t3)
            y = 0.5 * ((2.0 * p1[1]) + (-p0[1] + p2[1]) * t + (2.0 * p0[1] - 5.0 * p1[1] + 4.0 * p2[1] - p3[1]) * t2 + (-p0[1] + 3.0 * p1[1] - 3.0 * p2[1] + p3[1]) * t3)
            out.append((x, y))
    out.append(pts[-1])
    return out


def draw_tapered_limb(
    draw: ImageDraw.ImageDraw,
    pts: Sequence[Tuple[float, float]],
    radii: Sequence[float],
    fill: int = 255,
) -> None:
    curve = catmull_rom_chain(pts, samples_per_seg=10)
    n = len(curve)
    for i, (cx, cy) in enumerate(curve):
        u = i / max(1.0, float(n - 1))
        pos = u * (len(radii) - 1)
        idx = min(len(radii) - 2, int(pos))
        frac = pos - idx
        r = radii[idx] * (1.0 - frac) + radii[idx + 1] * frac
        draw.ellipse([cx - r, cy - r, cx + r, cy + r], fill=fill)


def paint_feathered_wing_ss(
    w_1x: int,
    h_1x: int,
    ox: int,
    oy: int,
    ss: int,
    root_xy: Tuple[float, float],
    wrist_xy: Tuple[float, float],
    tip_xy: Tuple[float, float],
    primary_tips: Sequence[Tuple[float, float]],
    secondary_tips: Sequence[Tuple[float, float]],
    covert_rgb: Tuple[int, int, int],
    primary_rgb: Tuple[int, int, int],
    tip_accent_rgb: Optional[Tuple[int, int, int]] = None,
    state_mode: str = "living",   # "living" | "rotten" | "skeletal"
    bone_rgb: Tuple[int, int, int] = (188, 178, 152),
    nether_iron: bool = False,
    seed: int = 101,
) -> np.ndarray:
    """
    Paint a 3-tier layered avian wing (primaries -> secondaries -> upper scapular coverts,
    or exposed humerus/radius/metacarpal wing-bones + sparse tattered feathers for skeletal/rotten undead)
    at SSx supersampling so individual overlapping primary quills read crisply at 1x!
    """
    W, H = w_1x * ss, h_1x * ss
    canvas = np.zeros((H, W, 4), dtype=np.uint8)

    def P_(wx: float, wy: float) -> Tuple[float, float]:
        return ((ox + wx) * ss, (oy - wy) * ss)

    rx, ry = root_xy
    wx, wy = wrist_xy
    tx, ty = tip_xy

    if state_mode == "skeletal":
        # 1) Sparse hanging tattered primary/secondary remnant feathers behind the wing bones
        rem_mask = Image.new("L", (W, H), 0)
        rd = ImageDraw.Draw(rem_mask)
        all_tips = list(primary_tips) + list(secondary_tips)
        for idx, (fx, fy) in enumerate(all_tips):
            if idx % 2 == 1:
                continue  # Only sparse remnants clinging to wing bone (§8.1.4 D)
            u = idx / max(1.0, float(len(all_tips) - 1))
            ax = wx * (1.0 - u * 0.65) + rx * (u * 0.65)
            ay = wy * (1.0 - u * 0.65) + ry * (u * 0.65)
            mx = 0.5 * (ax + fx)
            my = 0.5 * (ay + fy) - 1.5
            perp_x = -(fy - ay)
            perp_y = (fx - ax)
            plen = max(1.0, math.hypot(perp_x, perp_y))
            hw = 2.1 / plen
            poly = [
                P_(ax - perp_x * hw * 0.6, ay - perp_y * hw * 0.6),
                P_(mx - perp_x * hw, my - perp_y * hw),
                P_(fx, fy),
                P_(mx + perp_x * hw * 0.8, my + perp_y * hw * 0.8),
                P_(ax + perp_x * hw * 0.5, ay + perp_y * hw * 0.5),
            ]
            rd.polygon(poly, fill=255)
        canvas = alpha_over(
            canvas,
            shade_gouache_layer(np.asarray(rem_mask, dtype=np.uint8), primary_rgb, material="fine_feathers", seed=seed + 7, ink_rgb=INK_BONE, outline_px=2),
        )

        # 2) Anatomical avian wing skeleton (humerus -> radius/ulna double-bone -> carpometacarpus & phalanges)
        bmask = Image.new("L", (W, H), 0)
        bd = ImageDraw.Draw(bmask)
        draw_tapered_limb(bd, [P_(rx, ry), P_(wx, wy), P_(tx, ty)], [3.6 * ss, 2.9 * ss, 1.3 * ss])
        # Parallel ulna bone creating genuine gap between forearm bones
        ux_m = 0.5 * (rx + wx)
        uy_m = 0.5 * (ry + wy) - 3.2
        draw_tapered_limb(bd, [P_(rx, ry - 2.2), P_(ux_m, uy_m), P_(wx, wy - 1.8)], [2.2 * ss, 1.8 * ss, 1.6 * ss])
        # Alula thumb spur at wrist
        draw_tapered_limb(bd, [P_(wx, wy), P_(wx + (tx - wx) * 0.22, wy + 5.0)], [1.7 * ss, 0.8 * ss])
        canvas = alpha_over(
            canvas,
            shade_gouache_layer(np.asarray(bmask, dtype=np.uint8), bone_rgb, material="bone", seed=seed + 19, ink_rgb=INK_BONE, outline_px=2),
        )

        if nether_iron:
            # Forged nether-iron bone cuffs & rivets at wrist and wing-shoulder (`dread_gryphon` §8.1.4 D)
            imask = Image.new("L", (W, H), 0)
            idraw = ImageDraw.Draw(imask)
            for cx_i, cy_i, rw_i in [(wx, wy, 3.8), (0.55 * rx + 0.45 * wx, 0.55 * ry + 0.45 * wy, 3.5)]:
                px_i, py_i = P_(cx_i, cy_i)
                idraw.ellipse([px_i - rw_i * ss, py_i - rw_i * 0.8 * ss, px_i + rw_i * ss, py_i + rw_i * 0.8 * ss], fill=255)
            canvas = alpha_over(
                canvas,
                shade_gouache_layer(np.asarray(imask, dtype=np.uint8), (58, 62, 68), material="steel", seed=seed + 29, ink_rgb=INK_IRON, outline_px=2),
            )
        return canvas

    # --- LIVING OR ROTTEN FEATHERED WING (Batch-shaded per tier + hand-inked overlapping feather seams!) ---
    # Layer 1: Fanned primary flight feathers (wrist -> tip)
    pmask = Image.new("L", (W, H), 0)
    pd = ImageDraw.Draw(pmask)
    seam_im = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    smd = ImageDraw.Draw(seam_im)
    tip_mask = Image.new("L", (W, H), 0)
    tpd = ImageDraw.Draw(tip_mask)

    for idx, (fx, fy) in enumerate(primary_tips):
        if state_mode == "rotten" and idx in (2, 5):
            continue
        u = idx / max(1.0, float(len(primary_tips) - 1))
        ax = wx + (tx - wx) * (0.55 * (1.0 - u))
        ay = wy + (ty - wy) * (0.55 * (1.0 - u))
        dx, dy = fx - ax, fy - ay
        plen = max(1.0, math.hypot(dx, dy))
        nx_p, ny_p = -dy / plen, dx / plen
        w_half = 3.5 if state_mode == "living" else 2.5
        mx, my = ax + dx * 0.56, ay + dy * 0.56
        poly = [
            P_(ax - nx_p * w_half * 0.55, ay - ny_p * w_half * 0.55),
            P_(mx - nx_p * w_half, my - ny_p * w_half),
            P_(fx - nx_p * w_half * 0.28, fy - ny_p * w_half * 0.28),
            P_(fx, fy),
            P_(fx + nx_p * w_half * 0.32, fy + ny_p * w_half * 0.32),
            P_(mx + nx_p * w_half * 0.92, my + ny_p * w_half * 0.92),
            P_(ax + nx_p * w_half * 0.55, ay + ny_p * w_half * 0.55),
        ]
        pd.polygon(poly, fill=255)
        if tip_accent_rgb is not None and idx < 4:
            tpd.polygon(poly[1:6], fill=255)
        # Hand-inked overlapping feather edge + central rachis shaft
        smd.line([poly[1], poly[2], poly[3], poly[4], poly[5]], fill=(*INK_DARK, 210), width=max(2, ss - 1))
        rachis_hi = tuple(min(240, int(primary_rgb[c] * 1.18 + 16)) for c in range(3))
        smd.line([P_(ax, ay), P_(fx * 0.92 + ax * 0.08, fy * 0.92 + ay * 0.08)], fill=(*rachis_hi, 140), width=max(1, ss - 1))

    p_np = np.asarray(pmask, dtype=np.uint8)
    prim_rgba = shade_gouache_layer(p_np, base_rgb=primary_rgb, material="fine_feathers", seed=seed + 7, outline_px=2)
    if tip_accent_rgb is not None and np.any(np.asarray(tip_mask) > 8):
        t_col = tuple(int(round(primary_rgb[c] * 0.42 + tip_accent_rgb[c] * 0.58)) for c in range(3))
        t_rgba = shade_gouache_layer(np.asarray(tip_mask, dtype=np.uint8), base_rgb=t_col, material="fine_feathers", seed=seed + 13, ink_outline=False)
        t_rgba[:, :, 3] = np.minimum(t_rgba[:, :, 3], p_np)
        prim_rgba = alpha_over(prim_rgba, t_rgba)
    seam_np = np.asarray(seam_im, dtype=np.uint8).copy()
    seam_np[:, :, 3] = np.minimum(seam_np[:, :, 3], p_np)
    canvas = alpha_over(canvas, alpha_over(prim_rgba, seam_np))

    # Layer 2: Overlapping secondary feathers (root -> wrist)
    smask = Image.new("L", (W, H), 0)
    sd = ImageDraw.Draw(smask)
    sseam_im = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    ssd = ImageDraw.Draw(sseam_im)
    for idx, (fx, fy) in enumerate(secondary_tips):
        if state_mode == "rotten" and idx == 2:
            continue
        u = (idx + 0.5) / max(1.0, float(len(secondary_tips)))
        ax = wx * (1.0 - u) + rx * u
        ay = wy * (1.0 - u) + ry * u
        dx, dy = fx - ax, fy - ay
        plen = max(1.0, math.hypot(dx, dy))
        nx_p, ny_p = -dy / plen, dx / plen
        w_half = 4.0 if state_mode == "living" else 2.8
        mx, my = ax + dx * 0.55, ay + dy * 0.55
        poly = [
            P_(ax - nx_p * w_half * 0.65, ay - ny_p * w_half * 0.65),
            P_(mx - nx_p * w_half, my - ny_p * w_half),
            P_(fx - nx_p * w_half * 0.35, fy - ny_p * w_half * 0.35),
            P_(fx, fy),
            P_(fx + nx_p * w_half * 0.35, fy + ny_p * w_half * 0.35),
            P_(mx + nx_p * w_half, my + ny_p * w_half),
            P_(ax + nx_p * w_half * 0.65, ay + ny_p * w_half * 0.65),
        ]
        sd.polygon(poly, fill=255)
        ssd.line([poly[1], poly[2], poly[3], poly[4], poly[5]], fill=(*INK_DARK, 195), width=max(2, ss - 1))

    s_np = np.asarray(smask, dtype=np.uint8)
    mid_rgb = tuple(int(round(primary_rgb[c] * 0.55 + covert_rgb[c] * 0.45)) for c in range(3))
    sec_rgba = shade_gouache_layer(s_np, base_rgb=mid_rgb, material="feathers", seed=seed + 61, outline_px=2)
    sseam_np = np.asarray(sseam_im, dtype=np.uint8).copy()
    sseam_np[:, :, 3] = np.minimum(sseam_np[:, :, 3], s_np)
    canvas = alpha_over(canvas, alpha_over(sec_rgba, sseam_np))

    # Layer 3: Thick upper wing covert & leading-edge plumage blanket
    cmask = Image.new("L", (W, H), 0)
    cd = ImageDraw.Draw(cmask)
    mid_s = secondary_tips[len(secondary_tips) // 2] if secondary_tips else (0.5 * (rx + wx), ry - 10.0)
    c_end = (0.35 * wx + 0.65 * tx, 0.35 * wy + 0.65 * ty)
    c_trail1 = (0.55 * wx + 0.45 * mid_s[0], 0.55 * wy + 0.45 * mid_s[1])
    c_trail2 = (0.62 * rx + 0.38 * secondary_tips[-1][0], 0.62 * ry + 0.38 * secondary_tips[-1][1]) if secondary_tips else (rx, ry - 8.0)
    draw_tapered_limb(cd, [P_(rx, ry), P_(wx, wy), P_(*c_end)], [5.2 * ss, 4.4 * ss, 2.2 * ss])
    cd.polygon([P_(rx, ry), P_(wx, wy), P_(*c_end), P_(*c_trail1), P_(*c_trail2)], fill=255)

    canvas = alpha_over(
        canvas,
        shade_gouache_layer(np.asarray(cmask, dtype=np.uint8), covert_rgb, material="feathers", seed=seed + 111, outline_px=2),
    )

    if state_mode == "rotten":
        # Exposed pale wing-joint bone poking through rotten undead covert hide
        jmask = Image.new("L", (W, H), 0)
        jd = ImageDraw.Draw(jmask)
        draw_tapered_limb(jd, [P_(0.4 * rx + 0.6 * wx, 0.4 * ry + 0.6 * wy), P_(wx, wy), P_(0.65 * wx + 0.35 * tx, 0.65 * wy + 0.35 * ty)], [1.8 * ss, 2.1 * ss, 1.3 * ss])
        canvas = alpha_over(
            canvas,
            shade_gouache_layer(np.asarray(jmask, dtype=np.uint8), bone_rgb, material="bone", seed=seed + 131, ink_rgb=INK_BONE, outline_px=1),
        )

    return canvas


def apply_pedestal_arc_clip(
    rgba_1x: np.ndarray,
    canvas_origin: Tuple[int, int],
    arc_cx: float = 0.0,
    arc_bottom_y: float = -54.0,
    arc_rx: float = 47.0,
    arc_ry: float = 15.0,
) -> np.ndarray:
    """
    Clip legless mount/solo bottom bust cleanly along a horizontal elliptical pedestal cup
    matching Battle Brothers bust_base_player (|tilt| <= 0.2 deg, |dy| <= 0.4 px, miss = 0),
    painting a closed dark-umber ink rim along the cut.
    """
    h, w, _ = rgba_1x.shape
    ox, oy = canvas_origin
    out = rgba_1x.copy()
    alpha = out[:, :, 3].copy()

    for px in range(w):
        wx = (px - ox) - arc_cx
        u = wx / arc_rx
        if abs(u) <= 1.15:
            u_c = min(1.0, abs(u))
            wy_floor = arc_bottom_y + arc_ry * (1.0 - math.sqrt(max(0.0, 1.0 - u_c * u_c)))
        else:
            wy_floor = arc_bottom_y + arc_ry + (abs(u) - 1.0) * 10.0

        py_cut = int(math.floor(oy - wy_floor))
        if py_cut + 1 < h:
            alpha[max(0, py_cut + 1) :, px] = 0
        for dy_ink in (0, -1):
            py_r = py_cut + dy_ink
            if 0 <= py_r < h and alpha[py_r, px] > 60:
                t = 0.76 if dy_ink == 0 else 0.42
                out[py_r, px, 0] = int(round(out[py_r, px, 0] * (1.0 - t) + INK_DARK[0] * t))
                out[py_r, px, 1] = int(round(out[py_r, px, 1] * (1.0 - t) + INK_DARK[1] * t))
                out[py_r, px, 2] = int(round(out[py_r, px, 2] * (1.0 - t) + INK_DARK[2] * t))

    out[:, :, 3] = alpha
    return out


def carve_battle_damage_cutouts(
    rgba_1x: np.ndarray,
    undead: bool = False,
    airborne: bool = False,
    seed: int = 77,
    protect_world_box: Optional[Tuple[int, int, float, float, float, float]] = None,
) -> np.ndarray:
    """
    Carve unmistakable asymmetric Alpha=0 broken-feather notches, snapped quills, or shattered armor plates
    into a 1x sprite while optionally protecting a core torso/head box (e.g. horse head) so wing injuries
    tear the wings cleanly and armor damage tears armor cleanly.
    """
    out = rgba_1x.copy()
    h, w, _ = out.shape
    a = out[:, :, 3].copy()

    if protect_world_box is not None:
        ox, oy, wx0, wx1, wy0, wy1 = protect_world_box
        px0 = max(0, int(round(ox + wx0)))
        px1 = min(w, int(round(ox + wx1)))
        py0 = max(0, int(round(oy - wy1)))
        py1 = min(h, int(round(oy - wy0)))
        a_scan = a.copy()
        a_scan[py0:py1, px0:px1] = 0
    else:
        a_scan = a

    ys, xs = np.where(a_scan > 110)
    if len(ys) < 30:
        ys, xs = np.where(a > 110)
        a_scan = a
    if len(ys) < 25:
        return out

    y_min, y_max = int(ys.min()), int(ys.max())
    span_h = max(10, y_max - y_min)
    cut_mask = Image.new("L", (w, h), 0)
    cd = ImageDraw.Draw(cut_mask)

    notch_fracs = (0.16, 0.35, 0.56, 0.74) if airborne else (0.20, 0.42, 0.64)
    for idx, frac in enumerate(notch_fracs):
        ry = min(h - 2, max(1, int(round(y_min + span_h * frac))))
        rxs = np.where(a_scan[ry, :] > 100)[0]
        if len(rxs) < 7:
            continue
        rw = int(rxs.max() - rxs.min())
        depth = max(6, int(round(rw * (0.28 if idx == 0 else 0.22))))
        half_h = max(3, int(round(span_h * 0.085)))
        if idx % 2 == 0:
            ex = int(rxs.min()) - 2
            ix = min(int(rxs.max()) - 2, ex + depth)
            cd.polygon([(ex, ry - half_h), (ix, ry + 1), (ex, ry + half_h + 1)], fill=255)
        else:
            ex = int(rxs.max()) + 2
            ix = max(int(rxs.min()) + 2, ex - depth)
            cd.polygon([(ex, ry - half_h), (ix, ry - 1), (ex, ry + half_h + 1)], fill=255)
        if rw >= 18:
            hx = int(round(rxs.min() + rw * (0.38 if idx % 2 == 0 else 0.66)))
            hr = max(2, min(4, rw // 14))
            cd.ellipse([hx - hr, ry - hr, hx + hr, ry + hr], fill=255)

    if protect_world_box is not None:
        ImageDraw.Draw(cut_mask).rectangle([px0, py0, px1, py1], fill=0)

    cut_np = np.asarray(cut_mask, dtype=np.uint8)
    rim_dil = np.asarray(cut_mask.filter(ImageFilter.MaxFilter(size=3)), dtype=np.uint8)
    rim = (rim_dil > 80) & (cut_np == 0) & (out[:, :, 3] > 60)

    out[cut_np > 128, 3] = 0
    tear_rgb = (50, 40, 32) if undead else (92, 24, 20)
    for c in range(3):
        out[rim, c] = np.clip(np.round(out[rim, c] * 0.40 + tear_rgb[c] * 0.60), 0, 255).astype(np.uint8)

    out_f = out.astype(np.float32)
    diff = C.rgb_pre_diffuse(out_f, alpha_thresh=160, iterations=6)
    out_f[out_f[:, :, 3] == 0, :3] = diff[out_f[:, :, 3] == 0, :3]
    return np.clip(np.round(out_f), 0, 255).astype(np.uint8)


def paint_injury_slash_overlay(rgba_ref: np.ndarray, undead: bool, seed: int) -> np.ndarray:
    """Paint blood slash / bone fracture overlay clipped strictly inside rgba_ref's interior."""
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
        c_outer = (54, 42, 32, 190) if undead else (76, 18, 16, 195)
        c_inner = (22, 16, 12, 240) if undead else (128, 22, 18, 240)
        for dx0, dy0, dx1, dy1, wd in [(-24, -18, 18, 16, 6), (-10, 6, 24, 24, 5), (8, -22, 26, -2, 4)]:
            d.line([(cx + dx0, cy + dy0), (cx + dx1, cy + dy1)], fill=c_outer, width=wd + 3)
            d.line([(cx + dx0, cy + dy0), (cx + dx1, cy + dy1)], fill=c_inner, width=wd)

    sm = np.asarray(ov.resize((w, h), Image.Resampling.LANCZOS), dtype=np.float32)
    sm[:, :, 3] *= mask_in
    sm[sm[:, :, 3] < 14.0, 3] = 0.0
    return np.clip(np.round(sm), 0, 255).astype(np.uint8)


def render_icon_70x70_from_bust(
    rgba_1x: np.ndarray,
    mirror_left: bool = True,
    collar_badge: bool = False,
) -> Image.Image:
    """
    Fit mount/pet/barding bust cleanly into a 70x70 transparent inventory icon.
    Matches cavalry_p3 left-facing mount icon convention when mirror_left=True!
    """
    src = np.fliplr(rgba_1x).copy() if mirror_left else rgba_1x
    ys, xs = np.where(src[:, :, 3] > 16)
    crop = src[max(0, int(ys.min()) - 1) : int(ys.max()) + 2, max(0, int(xs.min()) - 1) : int(xs.max()) + 2]
    ch, cw, _ = crop.shape
    scale = min(64.0 / max(1, cw), 62.0 / max(1, ch))
    tw, th = max(4, int(round(cw * scale))), max(4, int(round(ch * scale)))
    sm = downsample_clean_1x(crop, (tw, th))

    out = Image.new("RGBA", (70, 70), (0, 0, 0, 0))
    out.paste(Image.fromarray(sm, mode="RGBA"), ((70 - tw) // 2, (70 - th) // 2 + 1))

    if collar_badge:
        bd = ImageDraw.Draw(out)
        bd.ellipse([50, 50, 65, 65], fill=(64, 46, 30, 235), outline=(28, 20, 14, 255), width=2)
        bd.ellipse([54, 54, 61, 61], outline=(178, 152, 98, 245), width=2)
    return out


# ---------------------------------------------------------------------------
# 4. Crop-to-Bounding-Box & .brush v17 Packers + Strict Quantitative Audits
# ---------------------------------------------------------------------------

def trim_sprite_to_entry(
    rgba_1x: np.ndarray,
    origin_xy: Tuple[int, int],
    brush_name: str,
    pad: int = 1,
) -> dict:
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
    """Shelf-pack upright RGBA sprites, flip atlas vertically for OpenGL, write v17 .brush & verify."""
    brush_out_path.parent.mkdir(parents=True, exist_ok=True)
    png_out_path.parent.mkdir(parents=True, exist_ok=True)

    # Deduplicate check
    seen_names = set()
    for e in entries:
        assert e["name"] not in seen_names, f"Duplicate brush name in {brush_out_path.name}: {e['name']}"
        seen_names.add(e["name"])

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
        sy0 = atlas_h - (py_up + ih)
        sy1 = atlas_h - py_up
        u0 = px / float(atlas_w)
        u1 = (px + iw) / float(atlas_w)
        v0 = sy0 / float(atlas_h)
        v1 = sy1 / float(atlas_h)

        left, right, bottom, top = e["xy"]
        src_file = f"flight_p4_2/{name}.png".encode("ascii")

        buf += struct.pack("<QH", C.sdbm64(name), len(nb)) + nb
        buf += struct.pack("<Qii", 0xBF795EF4D3FE85C5, int(cw), int(ch))
        buf += mid
        buf += struct.pack("<H", len(src_file)) + src_file
        buf += struct.pack("<8f", u0, u1, v0, v1, float(left), float(right), float(bottom), float(top))
        buf += b"\x00\x00\x00"

    raw_bytes = bytes(buf)
    brush_out_path.write_bytes(raw_bytes)

    C.parse_brush_verify(raw_bytes, check_uv_overlap=True)
    return verify_brush_strict(raw_bytes, (atlas_w, atlas_h))


def verify_brush_strict(raw: bytes, expected_wh: Optional[Tuple[int, int]] = None) -> dict:
    magic, ver, slen = struct.unpack_from("<IHH", raw, 0)
    assert magic == 0xBAADFAAD and ver == 17, f"Bad brush header: {hex(magic)} v{ver}"
    pos = 8 + slen
    aw, ah, cat, _, _, _ = struct.unpack_from("<HH4B", raw, pos)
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
        u0, u1, v0, v1, _, _, _, _ = struct.unpack_from("<8f", raw, pos)
        pos += 32 + 3
        x0, x1 = int(round(u0 * aw)), int(round(u1 * aw))
        y0, y1 = int(round(v0 * ah)), int(round(v1 * ah))
        assert x1 > x0 and y1 > y0, f"Degenerate UV box on {name}: {(x0, y0, x1, y1)}"
        rects.append((name, x0, y0, x1, y1))
        names.append(name)

    assert pos == len(raw), f"Non-EOF trailing bytes: {pos} != {len(raw)}"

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


def audit_rgba_quality(rgba: np.ndarray) -> dict:
    arr = rgba.astype(np.float32)
    r, g, b, a = arr[:, :, 0], arr[:, :, 1], arr[:, :, 2], arr[:, :, 3]
    vis = a > 0
    if not np.any(vis):
        return {"opaque_px": 0, "all_spill": 0, "edge_spill": 0, "white_edge_px": 0}

    neon_green = vis & (g > 215) & ((g - np.maximum(r, b)) > 75)
    neon_mag = vis & (r > 215) & (b > 215) & ((np.minimum(r, b) - g) > 85)
    spill = neon_green | neon_mag
    edge = (a > 0) & (a < 220)
    luma = 0.299 * r + 0.587 * g + 0.114 * b
    white_edge = (a > 0) & (a < 180) & (luma > 195.0)
    return {
        "opaque_px": int(np.sum(a >= 128)),
        "all_spill": int(np.sum(spill)),
        "edge_spill": int(np.sum(spill & edge)),
        "white_edge_px": int(np.sum(white_edge)),
    }


def compute_mask_iou(rgba_a: np.ndarray, rgba_b: np.ndarray) -> float:
    ma = rgba_a[:, :, 3] >= 96
    mb = rgba_b[:, :, 3] >= 96
    inter = int(np.sum(ma & mb))
    union = int(np.sum(ma | mb))
    return float(inter) / max(1.0, float(union))


def audit_pedestal_fit(
    rgba_1x: np.ndarray,
    origin_xy: Tuple[int, int],
    arc_cx: float = 0.0,
    arc_bottom_y: float = -54.0,
    arc_rx: float = 47.0,
    arc_ry: float = 15.0,
    scan_half_w: int = 28,
) -> dict:
    """Audit bottom bust fit against scaled bust_base_player cup: |tilt| <= 0.5 deg, mean_dy <= 0.7 px, miss == 0."""
    ox, oy = origin_xy
    h, w, _ = rgba_1x.shape
    a = rgba_1x[:, :, 3]

    xs_fit = []
    dys = []
    miss = 0
    for dx in range(-scan_half_w, scan_half_w + 1):
        px = int(round(ox + arc_cx + dx))
        if not (0 <= px < w):
            continue
        col_ys = np.where(a[:, px] >= 96)[0]
        if len(col_ys) == 0:
            if abs(dx) <= 20:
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

    slope, _ = np.polyfit(np.array(xs_fit), np.array(dys), 1)
    tilt_deg = abs(math.degrees(math.atan(float(slope))))
    mean_dy = float(np.mean(np.abs(dys)))
    return {
        "tilt_deg": round(tilt_deg, 3),
        "mean_dy": round(mean_dy, 3),
        "miss": int(miss),
    }


def audit_camp_cell_bounds(cell_im: Image.Image) -> int:
    """Return number of non-transparent pixels touching the 1px outer border of a 172x148 camp cell."""
    a = np.asarray(cell_im, dtype=np.uint8)[:, :, 3]
    border = int(np.sum(a[0, :] > 16) + np.sum(a[-1, :] > 16) + np.sum(a[1:-1, 0] > 16) + np.sum(a[1:-1, -1] > 16))
    return border
