"""
Pale Sovereign Cavalry P3 (Phase 2 Full Production) - Complete Icon, Banner & .brush Builder.

Part 1 (--part1):
  - 5 remaining Active Skills (56x56 square dark-steel frame + _sw.png)
  - 5 remaining Horsemanship Perks + Perk Group (56x56 circular pewter medallion + _sw.png)
  - 9 remaining Status Effect icons (56x56 circular dark-iron frame)
  - Spectral Knight background (56x56 transparent RGBA with subtle dark shadow)
  - Enemy cavalry intel orientation icon (70x70 RGBA)
  - 3 Calibrated 640x256 dark-medieval oil event banners (p90-p10 in [80, 112], LapRMS in [35, 45])
  - brushes/pale_cavalry_icons.brush + OpenGL-flipped gfx/pale_cavalry_icons.png
      (pale_mounted_bleed_mini 20x20 + pale_mounted_bleed 56x56 + all 7 active overlays 56x56)
  - Review sheet: phase2_sheet_all_skill_perk_status_banners.png

Part 2 (--part2):
  - All 34 mount inventory icons (70x70 RGBA) + pale_mount_wreck_overlay_70x70.png
  - All 14 mount armor inventory icons (70x70 RGBA)
  - pale_cavalry_orientation.png (70x70 RGBA) + pale_cavalry_theme.png (32x32 RGBA)
  - Review sheet: phase2_sheet_all_mount_armor_icons.png
  - Refresh phase2_sheet_all_skill_perk_status_banners.png with final orientation/theme icons
  - Full quantitative audit of all produced assets & .brush strict EOF check
"""

import argparse
import math
import os
import struct
import sys
from collections import deque
import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont, ImageOps

ROOT = r"d:\Battle Brothers V1.5.2.3"
ART_DIR = os.path.join(ROOT, "mod_src", "art", "cavalry_p3_icons")
MASTER_DIR = os.path.join(ART_DIR, "masters")
MOUNT_MASTER_DIR = os.path.join(ROOT, "mod_src", "art", "cavalry_p3", "masters")
PROC224_DIR = os.path.join(ART_DIR, "processed_224")
TMPL_DIR = os.path.join(ART_DIR, "templates")
REFS_DIR = os.path.join(ART_DIR, "refs")
MOD_DIR = os.path.join(ROOT, "mod_src", "integration", "pale_sovereign")
GFX_DIR = os.path.join(MOD_DIR, "gfx")
BRUSH_DIR = os.path.join(MOD_DIR, "brushes")


# ───────────────────────── Core Image Processing Utilities ─────────────────────────

def bilateral_soften_rgb(rgb: np.ndarray, radius: int = 2, sigma_s: float = 1.4, sigma_r: float = 20.0, blend: float = 0.25) -> np.ndarray:
    h, w, _ = rgb.shape
    src = rgb.astype(np.float32)
    padded = np.pad(src, ((radius, radius), (radius, radius), (0, 0)), mode="edge")
    acc = np.zeros_like(src)
    wsum = np.zeros((h, w, 1), dtype=np.float32)
    inv_2s2 = 1.0 / (2.0 * sigma_s * sigma_s)
    inv_2r2 = 1.0 / (2.0 * sigma_r * sigma_r)
    for dy in range(-radius, radius + 1):
        for dx in range(-radius, radius + 1):
            ws = math.exp(-(dx * dx + dy * dy) * inv_2s2)
            patch = padded[radius + dy : radius + dy + h, radius + dx : radius + dx + w, :]
            diff = patch - src
            dist2 = (diff[:, :, 0] ** 2 + diff[:, :, 1] ** 2 + diff[:, :, 2] ** 2) / 3.0
            wt = ws * np.exp(-dist2 * inv_2r2)[:, :, None]
            acc += patch * wt
            wsum += wt
    filt = acc / np.maximum(wsum, 1e-6)
    return np.clip(src * (1.0 - blend) + filt * blend, 0.0, 255.0)


def black_point_soft_curve(rgb: np.ndarray, shadow_lift: float = 0.03, sat_scale: float = 0.96, gamma: float = 1.0, gain: float = 1.0) -> np.ndarray:
    x = np.clip(rgb.astype(np.float32) / 255.0, 0.0, 1.0)
    if gamma != 1.0:
        x = np.power(x, gamma)
    if gain != 1.0:
        x = np.clip(x * gain, 0.0, 1.0)
    if shadow_lift != 0.0:
        lift = shadow_lift * x * np.power(1.0 - x, 2.5) * 4.5
        x = np.clip(x + lift, 0.0, 1.0)
    if sat_scale != 1.0:
        lum = 0.299 * x[:, :, 0:1] + 0.587 * x[:, :, 1:2] + 0.114 * x[:, :, 2:3]
        x = np.clip(lum + (x - lum) * sat_scale, 0.0, 1.0)
    return np.clip(x * 255.0, 0.0, 255.0)


def rgb_pre_diffuse(rgba: np.ndarray, alpha_thresh: int = 24, iterations: int = 16) -> np.ndarray:
    out = rgba.astype(np.float32).copy()
    a = out[:, :, 3]
    valid = a >= alpha_thresh
    rgb = out[:, :, :3].copy()
    for _ in range(iterations):
        if valid.all():
            break
        v_f = valid.astype(np.float32)
        p_rgb = np.pad(rgb * v_f[:, :, None], ((1, 1), (1, 1), (0, 0)), mode="edge")
        p_v = np.pad(v_f, ((1, 1), (1, 1)), mode="edge")
        sum_rgb = np.zeros_like(rgb)
        sum_v = np.zeros_like(v_f)
        for dy, dx, wt in [
            (-1, 0, 1.0), (1, 0, 1.0), (0, -1, 1.0), (0, 1, 1.0),
            (-1, -1, 0.7), (-1, 1, 0.7), (1, -1, 0.7), (1, 1, 0.7),
        ]:
            sum_rgb += p_rgb[1 + dy : 1 + dy + rgb.shape[0], 1 + dx : 1 + dx + rgb.shape[1]] * wt
            sum_v += p_v[1 + dy : 1 + dy + rgb.shape[0], 1 + dx : 1 + dx + rgb.shape[1]] * wt
        fill = (~valid) & (sum_v > 1e-4)
        if not fill.any():
            break
        rgb[fill] = sum_rgb[fill] / sum_v[fill, None]
        valid = valid | fill
    out[:, :, :3] = np.clip(rgb, 0.0, 255.0)
    return out


def premultiplied_lanczos_resize(rgba: np.ndarray, size: tuple[int, int]) -> np.ndarray:
    diff = rgb_pre_diffuse(rgba, alpha_thresh=32, iterations=18)
    a = np.clip(diff[:, :, 3:4] / 255.0, 0.0, 1.0)
    premul_rgb = diff[:, :, :3] * a
    ch_out = []
    for c in range(3):
        im_c = Image.fromarray(premul_rgb[:, :, c].astype(np.float32), mode="F")
        ch_out.append(np.array(im_c.resize(size, Image.Resampling.LANCZOS), dtype=np.float32))
    im_a = Image.fromarray(diff[:, :, 3].astype(np.float32), mode="F")
    a_out = np.clip(np.array(im_a.resize(size, Image.Resampling.LANCZOS), dtype=np.float32), 0.0, 255.0)
    rgb_out = np.stack(ch_out, axis=-1)
    a_norm = a_out / 255.0
    nonzero = a_norm > (1.0 / 255.0)
    final_rgb = np.zeros_like(rgb_out)
    final_rgb[nonzero] = np.clip(rgb_out[nonzero] / a_norm[nonzero, None], 0.0, 255.0)
    res = np.concatenate([final_rgb, a_out[:, :, None]], axis=-1)
    res = rgb_pre_diffuse(res, alpha_thresh=16, iterations=8)
    res[:, :, 3] = np.where(res[:, :, 3] < 4.0, 0.0, res[:, :, 3])
    return np.clip(np.round(res), 0, 255).astype(np.uint8)


def dilate_bool(mask: np.ndarray, steps: int) -> np.ndarray:
    out = mask.copy()
    for _ in range(steps):
        p = np.pad(out, 1, mode="edge")
        out = (
            out
            | p[:-2, 1:-1] | p[2:, 1:-1] | p[1:-1, :-2] | p[1:-1, 2:]
            | p[:-2, :-2] | p[:-2, 2:] | p[2:, :-2] | p[2:, 2:]
        )
    return out


def key_chroma_green(
    img: Image.Image,
    glow_mode: bool = False,
    preserve_interior_green: bool = False,
    catch_enclosed_holes: bool = True,
    strict_halo_cut: bool = False,
    glow_boost: float = 0.25,
) -> np.ndarray:
    """
    Chroma-green keying supporting both crisp inked subjects and translucent glowing VFX.
    - glow_mode=True: analytically preserves soft alpha of glowing cyan/gold/white mist over green.
    - preserve_interior_green=True: only despills near exterior boundary so interior green venom/eyes stay vivid.
    - strict_halo_cut=True: aggressively strips translucent yellow-green aura / green smoke outside dark outlines.
    """
    arr = np.array(img.convert("RGBA"), dtype=np.float32)
    h, w, _ = arr.shape
    r, g, b = arr[:, :, 0], arr[:, :, 1], arr[:, :, 2]

    border = np.concatenate([
        arr[:4, :, :3].reshape(-1, 3),
        arr[-4:, :, :3].reshape(-1, 3),
        arr[:, :4, :3].reshape(-1, 3),
        arr[:, -4:, :3].reshape(-1, 3),
    ], axis=0)
    bg_rgb = np.median(border, axis=0)
    g_excess = g - np.maximum(r, b)
    bg_dist = np.sqrt(((arr[:, :, :3] - bg_rgb[None, None, :]) ** 2).sum(axis=-1))

    if glow_mode:
        bg_candidate = (g_excess > 125.0) & (r < 85.0) & (b < 85.0)
    elif strict_halo_cut:
        # Cut translucent yellow-green holy halo & green-tinted smoke right up to dark #201914 outlines
        bg_candidate = (g_excess > 8.0) | (bg_dist < 78.0) | ((g > 125.0) & (g > b + 18.0) & (g > r - 18.0))
    else:
        bg_candidate = (g_excess > 26.0) | (bg_dist < 56.0)

    visited = np.zeros((h, w), dtype=bool)
    q = deque()
    for x in range(w):
        for y in (0, h - 1):
            if bg_candidate[y, x] and not visited[y, x]:
                visited[y, x] = True
                q.append((y, x))
    for y in range(h):
        for x in (0, w - 1):
            if bg_candidate[y, x] and not visited[y, x]:
                visited[y, x] = True
                q.append((y, x))
    while q:
        cy, cx = q.popleft()
        for ny, nx in ((cy - 1, cx), (cy + 1, cx), (cy, cx - 1), (cy, cx + 1)):
            if 0 <= ny < h and 0 <= nx < w and not visited[ny, nx] and bg_candidate[ny, nx]:
                visited[ny, nx] = True
                q.append((ny, nx))

    if catch_enclosed_holes and not preserve_interior_green:
        pure_holes = (g_excess > 72.0) & (g > 155.0) & (r < 105.0) & (b < 105.0)
        bg_mask = visited | pure_holes
    elif catch_enclosed_holes and preserve_interior_green:
        pure_holes = (g_excess > 135.0) & (g > 215.0) & (r < 65.0) & (b < 65.0)
        bg_mask = visited | pure_holes
    else:
        bg_mask = visited

    if glow_mode:
        bg_g = max(200.0, float(bg_rgb[1]))
        spill = np.maximum(0.0, g_excess)
        alpha_soft = np.clip((1.0 - (spill - 6.0) / (bg_g - 20.0)) * 255.0, 0.0, 255.0)
        alpha = np.where(bg_mask, 0.0, alpha_soft).astype(np.float32)
        max_rb = np.maximum(r, b)
        arr[:, :, 1] = np.minimum(g, max_rb)
        semi = (~bg_mask) & (alpha > 10.0) & (alpha < 235.0)
        a_frac = np.maximum(0.32, alpha[semi] / 255.0)
        if glow_boost > 0.0:
            for c in range(3):
                arr[semi, c] = np.clip(arr[semi, c] / np.power(a_frac, glow_boost), 0.0, 255.0)
        arr[:, :, 3] = alpha
        arr = rgb_pre_diffuse(arr, alpha_thresh=48, iterations=12)
        return arr

    edge_zone = dilate_bool(bg_mask, 3)
    fringe = edge_zone & (~bg_mask)
    alpha = np.where(bg_mask, 0.0, 255.0).astype(np.float32)
    alpha_fringe = np.clip((1.0 - (g_excess - 4.0) / 36.0) * 255.0, 0.0, 255.0)
    alpha = np.where(fringe, alpha_fringe, alpha)

    max_rb = np.maximum(r, b)
    spill = np.maximum(0.0, g - max_rb)
    if preserve_interior_green:
        despill_zone = dilate_bool(bg_mask, 6)
        arr[:, :, 1] = np.where(despill_zone, g - spill, g)
    else:
        arr[:, :, 1] = g - spill

    fringe_hi = fringe & (spill > 8.0)
    arr[fringe_hi, 0] = np.clip(arr[fringe_hi, 0] * 0.92, 0.0, 255.0)
    arr[fringe_hi, 2] = np.clip(arr[fringe_hi, 2] * 0.92, 0.0, 255.0)
    arr[:, :, 3] = alpha
    arr = rgb_pre_diffuse(arr, alpha_thresh=190, iterations=16)
    return arr


def split_grid_cell(sheet: Image.Image, rows: int, cols: int, r: int, c: int, inset_px: int = 4) -> Image.Image:
    w, h = sheet.size
    cw = w / float(cols)
    ch = h / float(rows)
    x0 = max(0, int(round(c * cw)) + inset_px)
    y0 = max(0, int(round(r * ch)) + inset_px)
    x1 = min(w, int(round((c + 1) * cw)) - inset_px)
    y1 = min(h, int(round((r + 1) * ch)) - inset_px)
    return sheet.crop((x0, y0, x1, y1))


def make_radial_bg(size: int, center_rgb: tuple[int, int, int], edge_rgb: tuple[int, int, int], glow_pow: float = 1.6) -> np.ndarray:
    yy, xx = np.mgrid[0:size, 0:size].astype(np.float32)
    half = (size - 1) * 0.5
    rr = np.sqrt(((xx - half) / half) ** 2 + ((yy - half) / half) ** 2)
    t = np.clip(rr, 0.0, 1.0) ** glow_pow
    c0 = np.array(center_rgb, dtype=np.float32)[None, None, :]
    c1 = np.array(edge_rgb, dtype=np.float32)[None, None, :]
    bg = c0 * (1.0 - t[:, :, None]) + c1 * t[:, :, None]
    # Subtle painterly grain so backgrounds never look sterile plastic
    rng = np.random.default_rng(42)
    noise = rng.normal(0.0, 2.2, (size, size, 1)).astype(np.float32)
    return np.clip(bg + noise, 0.0, 255.0)


def composite_motif_on_bg(
    motif_rgba: np.ndarray,
    bg_rgb_224: np.ndarray,
    fill_frac: float = 0.84,
    offset_xy: tuple[float, float] = (0.0, 0.0),
    shadow_alpha: float = 0.55,
    sat_scale: float = 1.0,
    gamma: float = 0.95,
    gain: float = 1.04,
) -> np.ndarray:
    """Tightly crop keyed motif, apply subtle drop shadow, composite over 224x224 moody painterly background."""
    ys, xs = np.where(motif_rgba[:, :, 3] >= 24)
    if len(xs) == 0:
        return bg_rgb_224.copy()
    y0, y1 = max(0, int(ys.min()) - 2), min(motif_rgba.shape[0], int(ys.max()) + 3)
    x0, x1 = max(0, int(xs.min()) - 2), min(motif_rgba.shape[1], int(xs.max()) + 3)
    crop = motif_rgba[y0:y1, x0:x1, :].copy()

    # Tone-calibrate RGB only
    crop[:, :, :3] = bilateral_soften_rgb(crop[:, :, :3], radius=1, sigma_s=1.2, sigma_r=18.0, blend=0.22)
    crop[:, :, :3] = black_point_soft_curve(crop[:, :, :3], shadow_lift=0.03, sat_scale=sat_scale, gamma=gamma, gain=gain)

    ch, cw = crop.shape[:2]
    target = int(round(224 * fill_frac))
    scale = min(target / float(cw), target / float(ch))
    tw, th = max(1, int(round(cw * scale))), max(1, int(round(ch * scale)))
    resized = premultiplied_lanczos_resize(crop, (tw, th)).astype(np.float32)

    canvas = np.zeros((224, 224, 4), dtype=np.float32)
    ox = int(round((224 - tw) * 0.5 + offset_xy[0] * 224))
    oy = int(round((224 - th) * 0.5 + offset_xy[1] * 224))
    dst_x0, dst_y0 = max(0, ox), max(0, oy)
    src_x0, src_y0 = max(0, -ox), max(0, -oy)
    cw_c = min(tw - src_x0, 224 - dst_x0)
    ch_c = min(th - src_y0, 224 - dst_y0)
    canvas[dst_y0 : dst_y0 + ch_c, dst_x0 : dst_x0 + cw_c] = resized[src_y0 : src_y0 + ch_c, src_x0 : src_x0 + cw_c]

    # Soft dark drop shadow behind motif for crisp 56x56 figure-ground separation
    if shadow_alpha > 0.0:
        sh_im = Image.fromarray(np.clip(canvas[:, :, 3], 0, 255).astype(np.uint8), "L")
        sh_blur = np.array(sh_im.filter(ImageFilter.GaussianBlur(radius=6.0)), dtype=np.float32) / 255.0
        sh_shift = np.zeros_like(sh_blur)
        sh_shift[3:, 2:] = sh_blur[:-3, :-2]
        bg = bg_rgb_224 * (1.0 - shadow_alpha * sh_shift[:, :, None])
    else:
        bg = bg_rgb_224.copy()

    a = np.clip(canvas[:, :, 3:4] / 255.0, 0.0, 1.0)
    comp = canvas[:, :, :3] * a + bg * (1.0 - a)
    return np.clip(comp, 0.0, 255.0)


def make_sw_exact(rgba: np.ndarray) -> np.ndarray:
    arr = rgba.astype(np.float32)
    y = np.clip(np.round(0.299 * arr[:, :, 0] + 0.587 * arr[:, :, 1] + 0.114 * arr[:, :, 2]), 0, 255).astype(np.uint8)
    sw = np.empty_like(rgba)
    sw[:, :, 0] = y
    sw[:, :, 1] = y
    sw[:, :, 2] = y
    sw[:, :, 3] = rgba[:, :, 3]
    return sw


def frame_square_active(art224: np.ndarray, out_path: str, out_sw_path: str, key_name: str):
    Image.fromarray(np.clip(np.round(art224), 0, 255).astype(np.uint8), "RGB").save(
        os.path.join(PROC224_DIR, f"{key_name}_224.png")
    )
    art48 = np.array(
        Image.fromarray(np.clip(np.round(art224), 0, 255).astype(np.uint8), "RGB").resize((48, 48), Image.Resampling.LANCZOS),
        dtype=np.float32,
    )
    frame = np.array(Image.open(os.path.join(TMPL_DIR, "vanilla_active_median.png")).convert("RGBA"), dtype=np.float32)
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
    sw_u8 = make_sw_exact(out_u8)
    os.makedirs(os.path.dirname(out_path), exist_ok=True)
    Image.fromarray(out_u8, "RGBA").save(out_path)
    Image.fromarray(sw_u8, "RGBA").save(out_sw_path)
    return out_u8, sw_u8


def frame_circular_icon(
    art224: np.ndarray,
    out_path: str,
    template_file: str,
    key_name: str,
    out_sw_path: str | None = None,
    rim_tint: tuple[float, float, float] = (1.0, 1.0, 1.0),
):
    Image.fromarray(np.clip(np.round(art224), 0, 255).astype(np.uint8), "RGB").save(
        os.path.join(PROC224_DIR, f"{key_name}_224.png")
    )
    art50 = np.array(
        Image.fromarray(np.clip(np.round(art224), 0, 255).astype(np.uint8), "RGB").resize((50, 50), Image.Resampling.LANCZOS),
        dtype=np.float32,
    )
    art56 = np.zeros((56, 56, 3), dtype=np.float32)
    art56[3:53, 3:53, :] = art50
    tmpl = np.array(Image.open(os.path.join(TMPL_DIR, template_file)).convert("RGBA"), dtype=np.float32)
    yy, xx = np.mgrid[0:56, 0:56]
    rr = np.sqrt((xx - 27.5) ** 2 + (yy - 27.5) ** 2)
    rim_w = np.clip((rr - 23.1) / 1.2, 0.0, 1.0)[:, :, None]
    groove = np.exp(-((rr - 23.2) / 0.85) ** 2)[:, :, None]
    art_shaded = art56 * (1.0 - 0.38 * groove)
    rim_rgb = np.clip(tmpl[:, :, :3] * np.array(rim_tint, dtype=np.float32)[None, None, :], 0.0, 255.0)
    ang = np.arctan2(yy - 27.5, xx - 27.5)
    bevel = 1.0 + 0.14 * np.cos(ang + 0.75 * math.pi)
    rim_ring = (rr >= 23.6) & (rr <= 26.2)
    rim_rgb[rim_ring] = np.clip(rim_rgb[rim_ring] * bevel[rim_ring, None], 0.0, 255.0)
    out_rgb = art_shaded * (1.0 - rim_w) + rim_rgb * rim_w
    out = np.concatenate([out_rgb, tmpl[:, :, 3:4]], axis=-1)
    out_u8 = np.clip(np.round(out), 0, 255).astype(np.uint8)
    os.makedirs(os.path.dirname(out_path), exist_ok=True)
    Image.fromarray(out_u8, "RGBA").save(out_path)
    if out_sw_path:
        sw_u8 = make_sw_exact(out_u8)
        Image.fromarray(sw_u8, "RGBA").save(out_sw_path)
        return out_u8, sw_u8
    return out_u8, None


def export_transparent_icon(
    rgba: np.ndarray,
    out_path: str,
    target_size: int,
    align_mode: str = "center",
    pad_px: int = 2,
    zoom: float = 1.0,
    sat_scale: float = 0.94,
    shadow_lift: float = 0.04,
    gamma: float = 0.92,
    gain: float = 1.04,
    drop_shadow: bool = False,
    preserve_green: bool = False,
    save_224_key: str | None = None,
):
    """Export clean transparent RGBA icon (70x70, 56x56, 32x32, or 20x20) with RGB pre-diffusion & zero halo."""
    arr = rgba.copy().astype(np.float32)
    arr[:, :, :3] = bilateral_soften_rgb(arr[:, :, :3], radius=1, sigma_s=1.3, sigma_r=18.0, blend=0.22)
    arr[:, :, :3] = black_point_soft_curve(arr[:, :, :3], shadow_lift=shadow_lift, sat_scale=sat_scale, gamma=gamma, gain=gain)

    ys, xs = np.where(arr[:, :, 3] >= 28)
    y0, y1 = max(0, int(ys.min()) - 2), min(arr.shape[0], int(ys.max()) + 3)
    x0, x1 = max(0, int(xs.min()) - 2), min(arr.shape[1], int(xs.max()) + 3)
    crop = arr[y0:y1, x0:x1, :]
    ch, cw = crop.shape[:2]

    canvas_size = 224
    scale_ratio = canvas_size / float(target_size)
    if align_mode == "bust_br":
        max_w = canvas_size - int(round(pad_px * scale_ratio))
        max_h = canvas_size - int(round(pad_px * scale_ratio))
        scale = min(max_w / cw, max_h / ch) * zoom
        tw, th = max(1, int(round(cw * scale))), max(1, int(round(ch * scale)))
        resized = premultiplied_lanczos_resize(crop, (tw, th))
        canvas = np.zeros((canvas_size, canvas_size, 4), dtype=np.uint8)
        ox = min(canvas_size - tw, max(0, canvas_size - tw - int(round(pad_px * 0.4 * scale_ratio))))
        oy = max(int(round(pad_px * 0.5 * scale_ratio)), canvas_size - th)
    else:
        inner = canvas_size - int(round(pad_px * 2 * scale_ratio))
        scale = min(inner / cw, inner / ch) * zoom
        tw, th = max(1, int(round(cw * scale))), max(1, int(round(ch * scale)))
        resized = premultiplied_lanczos_resize(crop, (tw, th))
        canvas = np.zeros((canvas_size, canvas_size, 4), dtype=np.uint8)
        ox = (canvas_size - tw) // 2
        oy = (canvas_size - th) // 2

    dst_x0, dst_y0 = max(0, ox), max(0, oy)
    src_x0, src_y0 = max(0, -ox), max(0, -oy)
    copy_w = min(tw - src_x0, canvas_size - dst_x0)
    copy_h = min(th - src_y0, canvas_size - dst_y0)
    canvas[dst_y0 : dst_y0 + copy_h, dst_x0 : dst_x0 + copy_w] = resized[src_y0 : src_y0 + copy_h, src_x0 : src_x0 + copy_w]

    if drop_shadow:
        # Soft dark drop shadow matching vanilla ui/backgrounds & ui/orientation
        sh_im = Image.fromarray(canvas[:, :, 3], "L").filter(ImageFilter.GaussianBlur(radius=8.0))
        sh_a = np.array(sh_im, dtype=np.float32) * 0.65
        fg_a = canvas[:, :, 3].astype(np.float32) / 255.0
        out_a = fg_a + (sh_a / 255.0) * (1.0 - fg_a)
        out_rgb = np.zeros((canvas_size, canvas_size, 3), dtype=np.float32)
        nz = out_a > 1e-4
        out_rgb[nz] = (canvas[:, :, :3].astype(np.float32)[nz] * fg_a[nz, None]) / out_a[nz, None]
        canvas = np.clip(np.round(np.concatenate([out_rgb, (out_a * 255.0)[:, :, None]], axis=-1)), 0, 255).astype(np.uint8)

    if save_224_key:
        Image.fromarray(canvas, "RGBA").save(os.path.join(PROC224_DIR, f"{save_224_key}_224.png"))

    out = premultiplied_lanczos_resize(canvas.astype(np.float32), (target_size, target_size))
    if not preserve_green:
        r0, g0, b0 = out[:, :, 0], out[:, :, 1], out[:, :, 2]
        out[:, :, 1] = np.minimum(g0, np.maximum(r0, b0))
    os.makedirs(os.path.dirname(out_path), exist_ok=True)
    Image.fromarray(out, "RGBA").save(out_path)
    return out


# ───────────────────────── Event Banner Calibration (640x256 JPG) ─────────────────────────

def measure_banner(rgb_u8: np.ndarray) -> dict:
    arr = rgb_u8.astype(np.float32)
    Y = 0.299 * arr[:, :, 0] + 0.587 * arr[:, :, 1] + 0.114 * arr[:, :, 2]
    lap = -4.0 * Y[1:-1, 1:-1] + Y[:-2, 1:-1] + Y[2:, 1:-1] + Y[1:-1, :-2] + Y[1:-1, 2:]
    lrms = float(np.sqrt(np.mean(lap ** 2)))
    p10, p50, p90 = [float(v) for v in np.percentile(Y, [10, 50, 90])]
    return {"Y": round(float(Y.mean()), 2), "p10": round(p10, 1), "p50": round(p50, 1), "p90": round(p90, 1), "p90_p10": round(p90 - p10, 1), "lapRMS": round(lrms, 2)}


def process_event_banner(master_name: str, out_name: str, y_center_frac: float = 0.50, lift_darks: bool = False):
    """
    Center-crop 1344x756 oil painting master to 5:2 (640x256) and apply edge-preserving
    1.7.12 softening calibration so p90-p10 is strictly within [80, 112] and LapRMS squarely in [37, 42].
    """
    mpath = os.path.join(MASTER_DIR, master_name)
    out_path = os.path.join(GFX_DIR, "ui", "events", "pale", out_name)
    im = Image.open(mpath).convert("RGB")
    w, h = im.size
    target_h = int(round(w * (256.0 / 640.0)))  # 5:2 aspect
    yc = int(round(h * y_center_frac))
    y0 = max(0, min(h - target_h, yc - target_h // 2))
    cropped = im.crop((0, y0, w, y0 + target_h))
    base = np.array(cropped.resize((640, 256), Image.Resampling.LANCZOS), dtype=np.float32)

    if lift_darks:
        # Gently open crushed dark vault shadows while preserving candlelit mood (p10 >= 14)
        base = black_point_soft_curve(base, shadow_lift=0.09, sat_scale=0.98, gamma=0.88, gain=1.02)
        base = np.clip(base * 0.96 + 8.0, 0.0, 255.0)

    # 1) Edge-preserving bilateral softening until LapRMS lands cleanly in [37.5, 41.5]
    cur = base.copy()
    for _ in range(10):
        m = measure_banner(np.clip(np.round(cur), 0, 255).astype(np.uint8))
        if m["lapRMS"] <= 41.0:
            break
        cur = bilateral_soften_rgb(cur, radius=2, sigma_s=1.35, sigma_r=26.0, blend=0.40)

    # 2) Contrast calibration so p90-p10 lands inside [84, 106]
    m = measure_banner(np.clip(np.round(cur), 0, 255).astype(np.uint8))
    span = m["p90_p10"]
    if span > 106.0 or span < 84.0:
        target_span = 94.0
        pivot = m["p50"]
        scale = target_span / max(1.0, span)
        cur = np.clip(pivot + (cur - pivot) * scale, 0.0, 255.0)

    # Final LapRMS centering pass into [37.0, 41.8]
    for _ in range(6):
        m2 = measure_banner(np.clip(np.round(cur), 0, 255).astype(np.uint8))
        if m2["lapRMS"] <= 41.8:
            break
        cur = bilateral_soften_rgb(cur, radius=2, sigma_s=1.25, sigma_r=24.0, blend=0.32)

    out_u8 = np.clip(np.round(cur), 0, 255).astype(np.uint8)
    os.makedirs(os.path.dirname(out_path), exist_ok=True)
    Image.fromarray(out_u8, "RGB").save(out_path, "JPEG", quality=92, subsampling=0, optimize=True)
    saved = np.array(Image.open(out_path).convert("RGB"))
    fm = measure_banner(saved)
    print(f"[BANNER] {out_name:24s} -> Y={fm['Y']} p10={fm['p10']} p90={fm['p90']} p90-p10={fm['p90_p10']} lapRMS={fm['lapRMS']}")
    assert 80.0 <= fm["p90_p10"] <= 112.0, f"Banner {out_name} p90-p10 out of [80,112]: {fm}"
    assert 35.0 <= fm["lapRMS"] <= 45.0, f"Banner {out_name} lapRMS out of [35,45]: {fm}"
    return saved, fm


# ───────────────────────── Binary .brush v17 Writer & Strict Verifier ─────────────────────────

def sdbm64(s: str) -> int:
    h = 0
    for c in s.encode("ascii"):
        h = (c + (h << 6) + (h << 16) - h) & 0xFFFFFFFFFFFFFFFF
    return h


def pack_ui_brush(sprites_dict: dict, atlas_path: str, brush_path: str, img_ref: str = "gfx/pale_cavalry_icons.png"):
    """
    Pack UI overlay / mini status icons into Battle Brothers .brush v17 binary + OpenGL-flipped PNG atlas.
    Matches vanilla brushes/ui.brush and pale_crusader_mini.brush header (flags=(2,0,1,1), u=(0,1)).
    """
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
        atlas_upright[py : py + sh, px : px + sw] = spr
        # 1px edge color bleed (transparent alpha) to prevent bilinear bleed
        if py > 0:
            atlas_upright[py - 1, px : px + sw, :3] = spr[0, :, :3]
        if py + sh < ah:
            atlas_upright[py + sh, px : px + sw, :3] = spr[-1, :, :3]
        if px > 0:
            atlas_upright[py : py + sh, px - 1, :3] = spr[:, 0, :3]
        if px + sw < aw:
            atlas_upright[py : py + sh, px + sw, :3] = spr[:, -1, :3]

    # OpenGL bottom-to-top vertical flip!
    atlas_gl = ImageOps.flip(Image.fromarray(atlas_upright, "RGBA"))
    os.makedirs(os.path.dirname(atlas_path), exist_ok=True)
    os.makedirs(os.path.dirname(brush_path), exist_ok=True)
    atlas_gl.save(atlas_path, "PNG", optimize=True)

    buf = bytearray()
    buf += struct.pack("<IH", 0xBAADFAAD, 17)
    img_b = img_ref.encode("ascii")
    buf += struct.pack("<H", len(img_b)) + img_b
    buf += struct.pack("<HH", aw, ah)
    buf += struct.pack("<BBBB", 2, 0, 1, 1)  # UI brush flags matching vanilla ui.brush & pale_crusader_mini.brush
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
        u0 = px / float(aw)
        u1 = (px + sw) / float(aw)
        v0 = gl_y0 / float(ah)
        v1 = gl_y1 / float(ah)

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
        mid[29] = mr
        mid[30] = mg
        mid[31] = mb
        mid[32] = ma
        struct.pack_into("<fH", mid, 33, 2.0, 1)

        nb = name.encode("ascii")
        fb = ("cavalry_icons/" + name + ".png").encode("ascii")
        buf += struct.pack("<Q", sdbm64(name))
        buf += struct.pack("<H", len(nb)) + nb
        buf += struct.pack("<Q", 0xBF795EF4D3FE85C5)
        buf += struct.pack("<ii", sw, sh)
        buf += mid
        buf += struct.pack("<H", len(fb)) + fb
        buf += struct.pack("<ffffffff", u0, u1, v0, v1, x0, x1, y0, y1)
        buf += b"\x00\x00\x00"

    with open(brush_path, "wb") as f:
        f.write(buf)

    # Strict self-verification back from disk!
    raw = open(brush_path, "rb").read()
    pos = 0
    magic, ver = struct.unpack_from("<IH", raw, pos); pos += 6
    assert magic == 0xBAADFAAD and ver == 17
    sl = struct.unpack_from("<H", raw, pos)[0]; pos += 2
    img_read = raw[pos : pos + sl].decode("ascii"); pos += sl
    assert img_read == img_ref
    rw, rh = struct.unpack_from("<HH", raw, pos); pos += 4
    assert (rw, rh) == (aw, ah)
    pos += 4  # flags
    u1_r, u2_r, cnt = struct.unpack_from("<III", raw, pos); pos += 12
    assert cnt == len(sprites_dict)
    pos += 6  # cat
    for _ in range(cnt):
        h64 = struct.unpack_from("<Q", raw, pos)[0]; pos += 8
        nl = struct.unpack_from("<H", raw, pos)[0]; pos += 2
        nm = raw[pos : pos + nl].decode("ascii"); pos += nl
        assert h64 == sdbm64(nm)
        pos += 8 + 8 + 39
        fnl = struct.unpack_from("<H", raw, pos)[0]; pos += 2
        pos += fnl
        uv = struct.unpack_from("<ffffffff", raw, pos); pos += 32
        assert 0.0 <= uv[0] < uv[1] <= 1.0 and 0.0 <= uv[2] < uv[3] <= 1.0
        tail = raw[pos : pos + 3]; pos += 3
        assert tail == b"\x00\x00\x00"
    assert pos == len(raw), f"EOF mismatch {pos} != {len(raw)}"
    print(f"[BRUSH] Verified {os.path.basename(brush_path)} ({len(raw)}B, {cnt} sprites, atlas={aw}x{ah} OpenGL-flipped, STRICT EOF=True)")
    return (aw, ah), placements


# ───────────────────────── Part 1: Skills, Perks, Statuses, Banners, Brush ─────────────────────────

def run_part1():
    os.makedirs(PROC224_DIR, exist_ok=True)
    sheet_3x4 = Image.open(os.path.join(MASTER_DIR, "master_cavalry_skill_perk_motifs_3x4.png")).convert("RGBA")
    sheet_3x3 = Image.open(os.path.join(MASTER_DIR, "master_cavalry_status_motifs_3x3.png")).convert("RGBA")

    # --- 1) 5 Remaining Active Skills (56x56 Square Dark-Steel Frame + _sw) ---
    # (Already have Phase 1: pale_mounted_charge, pale_mount_bite)
    active_specs = [
        # (key, sheet, rows, cols, r, c, glow_mode, bg_center, bg_edge, fill, off, sat, gamma, gain)
        ("pale_spectral_charge", sheet_3x4, 3, 4, 0, 0, True,  (22, 48, 56),  (9, 15, 20),  0.88, (0.0, 0.0),   1.06, 0.94, 1.05),
        ("pale_slay_mount",      sheet_3x4, 3, 4, 0, 1, False, (62, 22, 22),  (16, 11, 13), 0.90, (0.0, 0.0),   1.04, 0.94, 1.06),
        ("pale_wheel_about",     sheet_3x4, 3, 4, 0, 2, True,  (54, 42, 24),  (16, 15, 14), 0.88, (0.0, 0.0),   1.04, 0.94, 1.06),
        ("pale_mount_devour",    sheet_3x4, 3, 4, 0, 3, False, (68, 20, 20),  (17, 10, 12), 0.90, (0.0, 0.0),   1.06, 0.94, 1.05),
        ("pale_mount_web",       sheet_3x4, 3, 4, 1, 0, True,  (22, 44, 42),  (10, 14, 16), 0.90, (0.0, 0.0),   1.00, 0.92, 1.06),
    ]
    for key, sh, rows, cols, r, c, glow, bgc, bge, fill, off, sat, gam, gn in active_specs:
        cell = split_grid_cell(sh, rows, cols, r, c, inset_px=4)
        keyed = key_chroma_green(cell, glow_mode=glow)
        bg = make_radial_bg(224, bgc, bge)
        art224 = composite_motif_on_bg(keyed, bg, fill_frac=fill, offset_xy=off, sat_scale=sat, gamma=gam, gain=gn)
        frame_square_active(
            art224,
            os.path.join(GFX_DIR, "skills", f"{key}.png"),
            os.path.join(GFX_DIR, "skills", f"{key}_sw.png"),
            key,
        )
        print(f"[ACTIVE] Built {key}.png + _sw.png")

    # --- 2) 5 Remaining Horsemanship Perks + 1 Perk Group (56x56 Circular Pewter Medallion + _sw) ---
    # (Already have Phase 1: pale_iron_hooves)
    perk_specs = [
        ("pale_mounted_combat",  sheet_3x4, 3, 4, 1, 1, False, (48, 44, 40), (16, 16, 18), 0.82, (0.0, 0.01), 1.02, 0.92, 1.08),
        ("pale_mounted_archery", sheet_3x4, 3, 4, 1, 2, False, (42, 54, 48), (16, 20, 21), 0.86, (0.0, 0.0),  1.04, 0.85, 1.14),
        ("pale_trample",         sheet_3x4, 3, 4, 1, 3, False, (52, 34, 24), (16, 14, 14), 0.84, (0.0, 0.0),  1.04, 0.90, 1.10),
        ("pale_wheel_about",     sheet_3x3, 3, 3, 0, 0, True,  (48, 42, 30), (15, 16, 18), 0.84, (0.0, 0.0),  1.02, 0.94, 1.06),
        ("pale_pg_horsemanship", sheet_3x4, 3, 4, 2, 0, False, (56, 46, 32), (18, 17, 18), 0.86, (0.0, 0.0),  1.06, 0.85, 1.15),
    ]
    for key, sh, rows, cols, r, c, glow, bgc, bge, fill, off, sat, gam, gn in perk_specs:
        cell = split_grid_cell(sh, rows, cols, r, c, inset_px=4)
        keyed = key_chroma_green(cell, glow_mode=glow)
        bg = make_radial_bg(224, bgc, bge)
        art224 = composite_motif_on_bg(keyed, bg, fill_frac=fill, offset_xy=off, sat_scale=sat, gamma=gam, gain=gn)
        frame_circular_icon(
            art224,
            os.path.join(GFX_DIR, "ui", "perks", f"{key}.png"),
            "vanilla_perk_median.png",
            f"perk_{key}",
            out_sw_path=os.path.join(GFX_DIR, "ui", "perks", f"{key}_sw.png"),
            rim_tint=(1.05, 1.03, 0.99),
        )
        print(f"[PERK]   Built ui/perks/{key}.png + _sw.png")

    # --- 3) 9 Remaining Status Effect Icons (56x56 Circular Dark-Iron Frame) ---
    # (Already have Phase 1: pale_mounted_status)
    status_specs = [
        ("pale_mounted_bleed",         sheet_3x3, 3, 3, 0, 1, False, (54, 18, 18), (14, 9, 11),  0.80, (0.0, 0.0),  1.10, 0.92, 1.08),
        ("pale_mounted_bogged",        sheet_3x4, 3, 4, 2, 2, False, (56, 26, 22), (16, 13, 14), 0.82, (0.0, 0.0),  1.04, 0.90, 1.10),
        ("pale_mounted_charge_lock",   sheet_3x3, 3, 3, 2, 1, False, (46, 50, 60), (16, 18, 22), 0.82, (0.0, 0.0),  1.04, 0.86, 1.14),
        ("pale_mounted_dismounted",    sheet_3x4, 3, 4, 2, 3, False, (58, 40, 30), (18, 16, 18), 0.84, (0.0, 0.0),  1.06, 0.86, 1.14),
        ("pale_spectral_ride_status",  sheet_3x3, 3, 3, 0, 2, True,  (20, 42, 50), (9, 14, 18),  0.82, (0.0, 0.0),  1.04, 1.04, 0.94),
        ("pale_mount_nightmare_haunt", sheet_3x3, 3, 3, 1, 0, True,  (44, 22, 56), (13, 10, 18), 0.82, (0.0, 0.0),  1.08, 0.94, 1.04),
        ("pale_mount_frost_fang",      sheet_3x3, 3, 3, 1, 1, True,  (20, 38, 56), (10, 14, 22), 0.82, (0.0, 0.0),  1.04, 1.04, 0.94),
        ("pale_mount_holy_aura",       sheet_3x3, 3, 3, 1, 2, True,  (56, 42, 18), (16, 13, 11), 0.82, (0.0, 0.0),  1.04, 1.02, 0.95),
        ("pale_mount_holy_charge",     sheet_3x3, 3, 3, 2, 0, True,  (40, 34, 22), (14, 15, 24), 0.82, (0.0, 0.0),  1.02, 1.08, 0.92),
    ]
    bleed_keyed_motif = None
    for key, sh, rows, cols, r, c, glow, bgc, bge, fill, off, sat, gam, gn in status_specs:
        cell = split_grid_cell(sh, rows, cols, r, c, inset_px=4)
        keyed = key_chroma_green(cell, glow_mode=glow)
        if key == "pale_mounted_bleed":
            bleed_keyed_motif = keyed
        bg = make_radial_bg(224, bgc, bge)
        art224 = composite_motif_on_bg(keyed, bg, fill_frac=fill, offset_xy=off, sat_scale=sat, gamma=gam, gain=gn)
        frame_circular_icon(
            art224,
            os.path.join(GFX_DIR, "skills", f"{key}.png"),
            "vanilla_status_median.png",
            f"status_{key}",
            out_sw_path=None,
            rim_tint=(0.98, 1.00, 1.04),
        )
        print(f"[STATUS] Built skills/{key}.png")

    # --- 4) Spectral Knight Background (56x56 RGBA transparent with subtle dark shadow) ---
    sk_cell = split_grid_cell(sheet_3x4, 3, 4, 2, 1, inset_px=4)
    sk_keyed = key_chroma_green(sk_cell, glow_mode=False)
    export_transparent_icon(
        sk_keyed,
        os.path.join(GFX_DIR, "ui", "backgrounds", "pale_spectral_knight.png"),
        target_size=56,
        align_mode="center",
        pad_px=2,
        zoom=1.02,
        sat_scale=1.02,
        gamma=0.92,
        gain=1.06,
        drop_shadow=True,
        save_224_key="bg_pale_spectral_knight",
    )
    print("[BG]     Built ui/backgrounds/pale_spectral_knight.png (56x56)")

    # --- 5) Enemy Cavalry Intel Orientation (70x70 RGBA) ---
    intel_cell = split_grid_cell(sheet_3x3, 3, 3, 2, 2, inset_px=4)
    intel_keyed = key_chroma_green(intel_cell, glow_mode=False)
    export_transparent_icon(
        intel_keyed,
        os.path.join(GFX_DIR, "ui", "orientation", "pale_cavalry_intel_orientation.png"),
        target_size=70,
        align_mode="center",
        pad_px=2,
        zoom=1.04,
        sat_scale=1.02,
        gamma=0.92,
        gain=1.06,
        drop_shadow=True,
        save_224_key="orient_cavalry_intel",
    )
    print("[ORIENT] Built ui/orientation/pale_cavalry_intel_orientation.png (70x70)")

    # --- 6) 3 Narrative Oil Event Banners (640x256 JPG) ---
    process_event_banner("banner_mounts_prep.png", "mounts_prep.jpg", y_center_frac=0.52, lift_darks=False)
    process_event_banner("banner_mounts_bonecraft.png", "mounts_bonecraft.jpg", y_center_frac=0.55, lift_darks=True)
    process_event_banner("banner_mounts_drill.png", "mounts_drill.jpg", y_center_frac=0.52, lift_darks=False)

    # --- 7) brushes/pale_cavalry_icons.brush + gfx/pale_cavalry_icons.png ---
    # Mini bleed status icon (20x20 transparent crimson claw slashes with soft dark outline shadow, readable over HP bar)
    mini_bleed_path = os.path.join(PROC224_DIR, "pale_mounted_bleed_mini_20.png")
    mini_bleed_rgba = export_transparent_icon(
        bleed_keyed_motif,
        mini_bleed_path,
        target_size=20,
        align_mode="center",
        pad_px=1,
        zoom=1.08,
        sat_scale=1.18,
        gamma=0.88,
        gain=1.12,
        drop_shadow=True,
    )
    brush_sprites = {
        "pale_mounted_bleed_mini": {
            "rgba": mini_bleed_rgba,
            "xy": (-10.0, 10.0, -10.0, 10.0),
            "offset": (0, 35),
        },
        "pale_mounted_bleed": {
            "rgba": np.array(Image.open(os.path.join(GFX_DIR, "skills", "pale_mounted_bleed.png")).convert("RGBA")),
            "xy": (-28.0, 28.0, -28.0, 28.0),
            "offset": (0, 0),
        },
    }
    for act_name in [
        "pale_mounted_charge",
        "pale_spectral_charge",
        "pale_slay_mount",
        "pale_wheel_about",
        "pale_mount_bite",
        "pale_mount_devour",
        "pale_mount_web",
    ]:
        brush_sprites[act_name] = {
            "rgba": np.array(Image.open(os.path.join(GFX_DIR, "skills", f"{act_name}.png")).convert("RGBA")),
            "xy": (-28.0, 28.0, -28.0, 28.0),
            "offset": (0, 0),
        }
    pack_ui_brush(
        brush_sprites,
        os.path.join(GFX_DIR, "pale_cavalry_icons.png"),
        os.path.join(BRUSH_DIR, "pale_cavalry_icons.brush"),
        img_ref="gfx/pale_cavalry_icons.png",
    )


# ───────────────────────── Part 2: All 34 Mounts, 14 Armors, Badges & Review Sheets ─────────────────────────

def extract_bust_from_bare_mount(master_filename: str, head_crop_box: tuple[float, float, float, float], preserve_green: bool = False) -> np.ndarray:
    """
    Extract a left-facing 3/4 bust portrait from a right-facing battlefield bare mount master in cavalry_p3/masters/.
    head_crop_box = (x0_frac, y0_frac, x1_frac, y1_frac) in the ORIGINAL right-facing image.
    Flips horizontally so all 34 mount inventory icons face LEFT cohesively!
    """
    im = Image.open(os.path.join(MOUNT_MASTER_DIR, master_filename)).convert("RGBA")
    w, h = im.size
    x0, y0, x1, y1 = head_crop_box
    crop = im.crop((int(w * x0), int(h * y0), int(w * x1), int(h * y1)))
    crop = ImageOps.mirror(crop)  # flip right-facing battlefield sprite to left-facing bust portrait!
    rgba = key_chroma_green(crop, glow_mode=False, preserve_interior_green=preserve_green)
    # Soft curved bust fade/cut along right-bottom truncation edge if crop cut through torso
    ch, cw = rgba.shape[:2]
    yy, xx = np.mgrid[0:ch, 0:cw].astype(np.float32)
    # Only soften the right edge (last 4% of width where torso was cropped) cleanly along a curved shoulder arc
    right_mask = xx > (cw * 0.94)
    if right_mask.any():
        fade = np.clip((cw - 1.0 - xx) / (cw * 0.06), 0.0, 1.0)
        rgba[:, :, 3] = np.where(right_mask, rgba[:, :, 3] * fade, rgba[:, :, 3])
    return rgba


def run_part2():
    os.makedirs(PROC224_DIR, exist_ok=True)
    req_grids = [
        "master_mount_armors_and_badges_4x4.png",
        "master_mounts_undead_variants_4x3.png",
        "master_mounts_living_and_misc_4x3.png",
    ]
    missing = [g for g in req_grids if not os.path.exists(os.path.join(MASTER_DIR, g))]
    if missing:
        print("Part 2 waiting for master grids:", missing)
        sys.exit(1)

    grid_armors = Image.open(os.path.join(MASTER_DIR, "master_mount_armors_and_badges_4x4.png")).convert("RGBA")
    grid_undead = Image.open(os.path.join(MASTER_DIR, "master_mounts_undead_variants_4x3.png")).convert("RGBA")
    grid_living = Image.open(os.path.join(MASTER_DIR, "master_mounts_living_and_misc_4x3.png")).convert("RGBA")

    # --- 1) 8 Mounts from bespoke battlefield masters in cavalry_p3/masters/ (flipped left-facing busts!) ---
    bare_mount_specs = [
        # (mount_id, filename, crop_box(x0,y0,x1,y1), pad, zoom, gam, gain)
        ("bone_warhorse", "master_bone_warhorse.png",  (0.42, 0.16, 0.98, 0.76), 1, 1.05, 0.94, 1.04),
        ("unicorn",       "master_unicorn_bare.png",   (0.44, 0.12, 0.99, 0.76), 1, 1.04, 0.98, 1.00),
        ("nightmare",     "master_nightmare_bare.png", (0.42, 0.14, 0.98, 0.76), 1, 1.05, 0.92, 1.06),
        ("war_boar",      "master_boar_bare.png",      (0.46, 0.24, 0.98, 0.76), 1, 1.06, 0.90, 1.08),
        ("camel",         "master_camel_bare.png",     (0.44, 0.20, 0.98, 0.76), 1, 1.05, 0.94, 1.04),
        ("tamed_hyena",   "master_hyena_bare.png",     (0.46, 0.24, 0.97, 0.76), 1, 1.06, 0.94, 1.04),
        ("spider",        "master_spider_bare.png",    (0.44, 0.25, 0.98, 0.76), 1, 1.06, 0.88, 1.10),
        ("hellhound",     "master_hellhound_bare.png", (0.46, 0.26, 0.98, 0.76), 1, 1.06, 0.90, 1.08),
    ]
    for mid, fn, box, pad, zoom, gam, gn in bare_mount_specs:
        bust = extract_bust_from_bare_mount(fn, box)
        export_transparent_icon(
            bust,
            os.path.join(GFX_DIR, "ui", "items", "mounts", f"pale_mount_{mid}_70x70.png"),
            target_size=70,
            align_mode="bust_br",
            pad_px=pad,
            zoom=zoom,
            sat_scale=0.96,
            shadow_lift=0.04,
            gamma=gam,
            gain=gn,
            save_224_key=f"mount_{mid}",
        )
        print(f"[MOUNT]  Built pale_mount_{mid}_70x70.png (from {fn})")

    # --- 2) 12 Undead Mount Variants from master_mounts_undead_variants_4x3.png ---
    undead_grid_map = [
        (0, 0, "bone_nag",               False, 0.94, 1.04),
        (0, 1, "rotten_warhorse",        True,  0.90, 1.06),
        (0, 2, "hellfire_destrier",      False, 0.92, 1.06),
        (0, 3, "rotten_wolf",            True,  0.92, 1.05),
        (1, 0, "undead_direwolf",        False, 0.94, 1.04),
        (1, 1, "frenzied_hellwolf",      False, 0.90, 1.08),
        (1, 2, "hellwolf_king",          False, 0.92, 1.06),
        (1, 3, "rotten_hyena",           True,  0.92, 1.05),
        (2, 0, "frenzied_rotten_hyena",  True,  0.92, 1.05),
        (2, 1, "rotten_boar",            True,  0.90, 1.08),
        (2, 2, "ironmane_rotten_boar",   True,  0.90, 1.08),
        (2, 3, "bone_camel",             False, 0.94, 1.04),
    ]
    for r, c, mid, keep_g, gam, gn in undead_grid_map:
        cell = split_grid_cell(grid_undead, 3, 4, r, c, inset_px=4)
        strict_cut = mid in ("frenzied_hellwolf", "hellwolf_king")
        keyed = key_chroma_green(cell, glow_mode=False, preserve_interior_green=keep_g, strict_halo_cut=strict_cut)
        export_transparent_icon(
            keyed,
            os.path.join(GFX_DIR, "ui", "items", "mounts", f"pale_mount_{mid}_70x70.png"),
            target_size=70,
            align_mode="bust_br",
            pad_px=1,
            zoom=1.05,
            sat_scale=0.96,
            shadow_lift=0.04,
            gamma=gam,
            gain=gn,
            preserve_green=keep_g,
            save_224_key=f"mount_{mid}",
        )
        print(f"[MOUNT]  Built pale_mount_{mid}_70x70.png (undead grid {r},{c})")

    # --- 3) 12 Remaining Living & Misc Mount Variants from master_mounts_living_and_misc_4x3.png ---
    living_grid_map = [
        (0, 0, "nag",               False, 0.94, 1.04),
        (0, 1, "knight_warhorse",   False, 0.88, 1.10),
        (0, 2, "sanctum_warhorse",  False, 0.98, 1.00),
        (0, 3, "tamed_direwolf",    False, 0.92, 1.06),
        (1, 0, "frenzied_direwolf", False, 0.90, 1.06),
        (1, 1, "frenzied_hyena",    False, 0.92, 1.06),
        (1, 2, "ironmane_boar",     False, 0.90, 1.08),
        (1, 3, "war_camel",         False, 0.94, 1.04),
        (2, 0, "bone_war_camel",    False, 0.94, 1.04),
        (2, 1, "rotten_spider",     True,  0.90, 1.08),
        (2, 2, "undead_spider",     False, 0.90, 1.08),
        (2, 3, "venomfang_spider",  True,  0.90, 1.08),
    ]
    for r, c, mid, keep_g, gam, gn in living_grid_map:
        cell = split_grid_cell(grid_living, 3, 4, r, c, inset_px=4)
        strict_cut = mid in ("sanctum_warhorse", "undead_spider")
        keyed = key_chroma_green(cell, glow_mode=False, preserve_interior_green=keep_g, strict_halo_cut=strict_cut)
        export_transparent_icon(
            keyed,
            os.path.join(GFX_DIR, "ui", "items", "mounts", f"pale_mount_{mid}_70x70.png"),
            target_size=70,
            align_mode="bust_br",
            pad_px=1,
            zoom=1.05,
            sat_scale=0.96,
            shadow_lift=0.04,
            gamma=gam,
            gain=gn,
            preserve_green=keep_g,
            save_224_key=f"mount_{mid}",
        )
        print(f"[MOUNT]  Built pale_mount_{mid}_70x70.png (living grid {r},{c})")

    # --- 4) 13 Remaining Mount Armors + Wreck Overlay + Cavalry Orientation + Cavalry Theme from 4x4 grid ---
    # (Already have Phase 1: pale_marmor_mail_barding.png)
    armor_grid_map = [
        (0, 0, os.path.join(GFX_DIR, "ui", "items", "mounts", "armor", "pale_marmor_linen_caparison.png"),    70, "center", 1, 1.04, 0.95, 1.03, False),
        (0, 1, os.path.join(GFX_DIR, "ui", "items", "mounts", "armor", "pale_marmor_knight_barding.png"),     70, "center", 1, 1.04, 0.88, 1.10, False),
        (0, 2, os.path.join(GFX_DIR, "ui", "items", "mounts", "armor", "pale_marmor_blessed_barding.png"),    70, "center", 1, 1.04, 0.96, 1.02, False),
        (0, 3, os.path.join(GFX_DIR, "ui", "items", "mounts", "armor", "pale_marmor_bone_barding.png"),       70, "center", 1, 1.04, 0.94, 1.04, False),
        (1, 0, os.path.join(GFX_DIR, "ui", "items", "mounts", "armor", "pale_marmor_nether_iron_barding.png"),70, "center", 1, 1.04, 0.88, 1.10, False),
        (1, 1, os.path.join(GFX_DIR, "ui", "items", "mounts", "armor", "pale_marmor_leather_beast.png"),      70, "center", 1, 1.04, 0.90, 1.08, False),
        (1, 2, os.path.join(GFX_DIR, "ui", "items", "mounts", "armor", "pale_marmor_spiked_beast.png"),       70, "center", 1, 1.04, 0.88, 1.10, False),
        (1, 3, os.path.join(GFX_DIR, "ui", "items", "mounts", "armor", "pale_marmor_bone_plate_beast.png"),   70, "center", 1, 1.04, 0.94, 1.04, False),
        (2, 0, os.path.join(GFX_DIR, "ui", "items", "mounts", "armor", "pale_marmor_crude_boar.png"),         70, "center", 1, 1.04, 0.88, 1.10, False),
        (2, 1, os.path.join(GFX_DIR, "ui", "items", "mounts", "armor", "pale_marmor_ironmane_boar.png"),      70, "center", 1, 1.04, 0.88, 1.10, False),
        (2, 2, os.path.join(GFX_DIR, "ui", "items", "mounts", "armor", "pale_marmor_carpet_saddle.png"),      70, "center", 1, 1.04, 0.94, 1.04, False),
        (2, 3, os.path.join(GFX_DIR, "ui", "items", "mounts", "armor", "pale_marmor_scale_camel.png"),        70, "center", 1, 1.04, 0.92, 1.06, False),
        (3, 0, os.path.join(GFX_DIR, "ui", "items", "mounts", "armor", "pale_marmor_spider_carapace.png"),    70, "center", 1, 1.04, 0.90, 1.08, False),
        (3, 1, os.path.join(GFX_DIR, "ui", "items", "mounts", "pale_mount_wreck_overlay_70x70.png"),          70, "center", 2, 1.02, 0.92, 1.08, True),
        (3, 2, os.path.join(GFX_DIR, "ui", "orientation", "pale_cavalry_orientation.png"),                    70, "center", 2, 1.04, 0.92, 1.06, True),
        (3, 3, os.path.join(GFX_DIR, "ui", "icons", "pale_cavalry_theme.png"),                                32, "center", 1, 1.06, 0.90, 1.10, True),
    ]
    for r, c, outp, sz, mode, pad, zoom, gam, gn, shd in armor_grid_map:
        cell = split_grid_cell(grid_armors, 4, 4, r, c, inset_px=4)
        keyed = key_chroma_green(cell, glow_mode=False)
        export_transparent_icon(
            keyed,
            outp,
            target_size=sz,
            align_mode=mode,
            pad_px=pad,
            zoom=zoom,
            sat_scale=0.96,
            shadow_lift=0.04,
            gamma=gam,
            gain=gn,
            drop_shadow=shd,
            save_224_key=os.path.splitext(os.path.basename(outp))[0],
        )
        print(f"[ARMOR+] Built {os.path.basename(outp)} ({sz}x{sz})")


# ───────────────────────── Dual-BG Review Sheets & Quantitative Audit ─────────────────────────

ALL_34_MOUNTS = [
    # Undead (18)
    "bone_nag", "bone_warhorse", "rotten_warhorse", "hellfire_destrier", "nightmare",
    "rotten_wolf", "undead_direwolf", "frenzied_hellwolf", "hellwolf_king",
    "rotten_hyena", "frenzied_rotten_hyena",
    "rotten_boar", "ironmane_rotten_boar",
    "bone_camel", "bone_war_camel",
    "rotten_spider", "undead_spider", "hellhound",
    # Living (16)
    "nag", "warhorse", "knight_warhorse", "sanctum_warhorse", "unicorn",
    "war_boar", "ironmane_boar",
    "camel", "war_camel",
    "dire_mount_wolf", "tamed_direwolf", "frenzied_direwolf",
    "tamed_hyena", "frenzied_hyena",
    "spider", "venomfang_spider",
]

ALL_14_ARMORS = [
    "linen_caparison", "mail_barding", "knight_barding", "blessed_barding",
    "bone_barding", "nether_iron_barding",
    "leather_beast", "spiked_beast", "bone_plate_beast",
    "crude_boar", "ironmane_boar",
    "carpet_saddle", "scale_camel", "spider_carapace",
]

ALL_7_ACTIVES = [
    "pale_mounted_charge", "pale_spectral_charge", "pale_slay_mount",
    "pale_wheel_about", "pale_mount_bite", "pale_mount_devour", "pale_mount_web",
]

ALL_6_PERKS = [
    "pale_mounted_combat", "pale_mounted_archery", "pale_trample",
    "pale_wheel_about", "pale_iron_hooves", "pale_pg_horsemanship",
]

ALL_10_STATUSES = [
    "pale_mounted_status", "pale_mounted_bleed", "pale_mounted_bogged",
    "pale_mounted_charge_lock", "pale_mounted_dismounted", "pale_spectral_ride_status",
    "pale_mount_nightmare_haunt", "pale_mount_frost_fang", "pale_mount_holy_aura",
    "pale_mount_holy_charge",
]


def build_review_sheets():
    try:
        font_h = ImageFont.truetype("arialbd.ttf", 18)
        font_s = ImageFont.truetype("arialbd.ttf", 13)
        font_l = ImageFont.truetype("arial.ttf", 11)
    except Exception:
        font_h = font_s = font_l = ImageFont.load_default()

    dark_bg = (27, 23, 20)     # #1b1714 stash dark slot
    light_bg = (217, 197, 160) # #d9c5a0 parchment

    # --- Sheet 1: All 34 Mounts + Wreck Overlay + 14 Armors on Dual BG (1x + 2x) ---
    mount_paths = [(m, os.path.join(GFX_DIR, "ui", "items", "mounts", f"pale_mount_{m}_70x70.png")) for m in ALL_34_MOUNTS]
    mount_paths.append(("wreck_overlay", os.path.join(GFX_DIR, "ui", "items", "mounts", "pale_mount_wreck_overlay_70x70.png")))
    armor_paths = [(a, os.path.join(GFX_DIR, "ui", "items", "mounts", "armor", f"pale_marmor_{a}.png")) for a in ALL_14_ARMORS]

    if all(os.path.exists(p) for _, p in mount_paths + armor_paths):
        cols = 10
        cell_w, cell_h = 160, 174
        margin = 20
        W = margin * 2 + cols * cell_w

        def calc_rows(n):
            return (n + cols - 1) // cols

        groups = [
            ("ALL 34 MOUNTS + WRECK OVERLAY (70x70 RGBA) - DARK STASH (#1B1714)", mount_paths, dark_bg, (230, 224, 212)),
            ("ALL 34 MOUNTS + WRECK OVERLAY (70x70 RGBA) - PARCHMENT (#D9C5A0)", mount_paths, light_bg, (32, 26, 20)),
            ("ALL 14 MOUNT ARMORS (70x70 RGBA) - DARK STASH (#1B1714)", armor_paths, dark_bg, (230, 224, 212)),
            ("ALL 14 MOUNT ARMORS (70x70 RGBA) - PARCHMENT (#D9C5A0)", armor_paths, light_bg, (32, 26, 20)),
        ]
        H = 50 + sum(28 + calc_rows(len(items)) * cell_h + 14 for _, items, _, _ in groups)
        sheet1 = Image.new("RGB", (W, H), (18, 16, 15))
        draw = ImageDraw.Draw(sheet1)
        draw.text((margin, 12), "Pale Sovereign Cavalry P3 (Phase 2) - All 34 Mounts, Wreck Overlay & 14 Armors | Dual-BG (2x + 1x)", fill=(238, 226, 200), font=font_h)
        y = 46
        for title, items, bgc, txtc in groups:
            draw.text((margin, y + 4), title, fill=(218, 194, 142), font=font_s)
            y += 26
            r_cnt = calc_rows(len(items))
            band_h = r_cnt * cell_h
            draw.rectangle([margin, y, W - margin, y + band_h], fill=bgc)
            for idx, (lbl, p) in enumerate(items):
                r, c = divmod(idx, cols)
                cx = margin + c * cell_w + cell_w // 2
                cy = y + r * cell_h
                im = Image.open(p).convert("RGBA")
                # 2x left, 1x right? Better: 1.5x or 2x top (140px? cell_h=174 -> 105px top? Let's show 70x70 1x + 70x70 1x? No, 100px + 70px side-by-side!)
                # Side-by-side inside 160x174: 1.5x? Nearest 2x = 140x140 on top? Wait: 140 + 20 label = 160, no room for 1x below unless cell_h=240.
                # Instead: show 2x (140x140) on Dark/Parchment, AND 1x (70x70) beside it? Let's use cell_w=230, cols=7 -> W=1650!
                pass
            y += band_h + 14

        # Rebuild cleanly with cols=7, cell_w=236, cell_h=176 -> left=2x (140x140), right=1x (70x70), bottom=label!
        cols = 7
        cell_w, cell_h = 236, 174
        W = margin * 2 + cols * cell_w
        H = 54 + sum(28 + calc_rows(len(items)) * cell_h + 14 for _, items, _, _ in groups)
        sheet1 = Image.new("RGB", (W, H), (18, 16, 15))
        draw = ImageDraw.Draw(sheet1)
        draw.text((margin, 14), "Pale Sovereign Cavalry P3 (Phase 2) - All 34 Mounts, Wreck Overlay & 14 Armors | 2x Detail + 1x Native | Dark (#1B1714) & Parchment (#D9C5A0)", fill=(238, 226, 200), font=font_h)
        y = 50
        for title, items, bgc, txtc in groups:
            draw.text((margin, y + 4), title, fill=(218, 194, 142), font=font_s)
            y += 26
            r_cnt = calc_rows(len(items))
            band_h = r_cnt * cell_h
            draw.rectangle([margin, y, W - margin, y + band_h], fill=bgc)
            for idx, (lbl, p) in enumerate(items):
                r, c = divmod(idx, cols)
                x0 = margin + c * cell_w
                y0 = y + r * cell_h
                im = Image.open(p).convert("RGBA")
                big = im.resize((140, 140), Image.Resampling.NEAREST)
                sheet1.paste(big, (x0 + 8, y0 + 6), big)
                sheet1.paste(im, (x0 + 156, y0 + 41), im)
                tw = draw.textlength(lbl, font=font_l)
                draw.text((x0 + (cell_w - tw) / 2, y0 + 152), lbl, fill=txtc, font=font_l)
            y += band_h + 14
        out1 = os.path.join(ART_DIR, "phase2_sheet_all_mount_armor_icons.png")
        sheet1.save(out1)
        print(f"[SHEET1] Saved {out1} ({sheet1.size})")

    # --- Sheet 2: All 7 Active Pairs + 6 Perk Pairs + 10 Statuses + Mini + BG/Orient/Theme + 3 Oil Banners ---
    act_items = []
    for k in ALL_7_ACTIVES:
        act_items.append((k.replace("pale_", ""), os.path.join(GFX_DIR, "skills", f"{k}.png")))
        act_items.append((k.replace("pale_", "") + "_sw", os.path.join(GFX_DIR, "skills", f"{k}_sw.png")))
    perk_items = []
    for k in ALL_6_PERKS:
        perk_items.append((k.replace("pale_", ""), os.path.join(GFX_DIR, "ui", "perks", f"{k}.png")))
        perk_items.append((k.replace("pale_", "") + "_sw", os.path.join(GFX_DIR, "ui", "perks", f"{k}_sw.png")))
    stat_items = [(k.replace("pale_", ""), os.path.join(GFX_DIR, "skills", f"{k}.png")) for k in ALL_10_STATUSES]
    stat_items.append(("bleed_mini_20", os.path.join(PROC224_DIR, "pale_mounted_bleed_mini_20.png")))
    stat_items.append(("bg_spec_knight", os.path.join(GFX_DIR, "ui", "backgrounds", "pale_spectral_knight.png")))
    if os.path.exists(os.path.join(GFX_DIR, "ui", "orientation", "pale_cavalry_orientation.png")):
        stat_items.append(("orient_cav", os.path.join(GFX_DIR, "ui", "orientation", "pale_cavalry_orientation.png")))
    stat_items.append(("orient_intel", os.path.join(GFX_DIR, "ui", "orientation", "pale_cavalry_intel_orientation.png")))
    if os.path.exists(os.path.join(GFX_DIR, "ui", "icons", "pale_cavalry_theme.png")):
        stat_items.append(("theme_32", os.path.join(GFX_DIR, "ui", "icons", "pale_cavalry_theme.png")))

    cols2 = 7
    cw2, ch2 = 280, 152
    margin = 20
    W2 = margin * 2 + cols2 * cw2  # 2000px wide -> fits 3 x 640px banners cleanly in 1 row!

    def nrows2(n):
        return (n + cols2 - 1) // cols2

    sec2 = [
        ("ALL 7 ACTIVE SKILLS + _sw (56x56 Square Dark-Steel Frame) - DARK", act_items, dark_bg, (230, 224, 212)),
        ("ALL 7 ACTIVE SKILLS + _sw (56x56 Square Dark-Steel Frame) - PARCHMENT", act_items, light_bg, (32, 26, 20)),
        ("ALL 5 HORSEMANSHIP PERKS + PERK GROUP + _sw (56x56 Circular Pewter) - DARK", perk_items, dark_bg, (230, 224, 212)),
        ("ALL 5 HORSEMANSHIP PERKS + PERK GROUP + _sw (56x56 Circular Pewter) - PARCHMENT", perk_items, light_bg, (32, 26, 20)),
        ("ALL 10 STATUSES (56x56 Circular Iron) + MINI + BG + ORIENTATION + THEME - DARK", stat_items, dark_bg, (230, 224, 212)),
        ("ALL 10 STATUSES (56x56 Circular Iron) + MINI + BG + ORIENTATION + THEME - PARCHMENT", stat_items, light_bg, (32, 26, 20)),
    ]
    H2 = 54 + sum(26 + nrows2(len(it)) * ch2 + 12 for _, it, _, _ in sec2) + 330
    sheet2 = Image.new("RGB", (W2, H2), (18, 16, 15))
    draw2 = ImageDraw.Draw(sheet2)
    draw2.text((margin, 14), "Pale Sovereign Cavalry P3 (Phase 2) - All Skills, Perks, Statuses, UI Icons (2x + 1x Dual-BG) & 3 Oil Event Banners (640x256)", fill=(238, 226, 200), font=font_h)
    y = 48
    for title, items, bgc, txtc in sec2:
        draw2.text((margin, y + 4), title, fill=(218, 194, 142), font=font_s)
        y += 24
        bh = nrows2(len(items)) * ch2
        draw2.rectangle([margin, y, W2 - margin, y + bh], fill=bgc)
        for idx, (lbl, p) in enumerate(items):
            r, c = divmod(idx, cols2)
            x0 = margin + c * cw2
            y0 = y + r * ch2
            im = Image.open(p).convert("RGBA")
            sc = 2 if max(im.size) >= 48 else 3
            big = im.resize((im.width * sc, im.height * sc), Image.Resampling.NEAREST)
            bx = x0 + 18 + (140 - big.width) // 2
            by = y0 + 6 + (120 - big.height) // 2
            sheet2.paste(big, (bx, by), big)
            nx = x0 + 178 + (70 - im.width) // 2
            ny = y0 + 6 + (120 - im.height) // 2
            sheet2.paste(im, (nx, ny), im)
            tw = draw2.textlength(lbl, font=font_l)
            draw2.text((x0 + (cw2 - tw) / 2, y0 + 132), lbl, fill=txtc, font=font_l)
        y += bh + 12

    # Bottom row: 3 Oil Event Banners at 1:1 native 640x256!
    draw2.text((margin, y + 4), "3 NARRATIVE OIL EVENT BANNERS (Native 640x256 RGB JPG, 1.7.12 Calibrated: p90-p10 in [80,112], LapRMS in [35,45])", fill=(218, 194, 142), font=font_s)
    y += 26
    for i, bname in enumerate(["mounts_prep.jpg", "mounts_bonecraft.jpg", "mounts_drill.jpg"]):
        bp = os.path.join(GFX_DIR, "ui", "events", "pale", bname)
        bim = Image.open(bp).convert("RGB")
        bm = measure_banner(np.array(bim))
        bx = margin + i * 658
        sheet2.paste(bim, (bx, y))
        cap = f"{bname} | Y={bm['Y']} | p90-p10={bm['p90_p10']} | LapRMS={bm['lapRMS']}"
        draw2.text((bx, y + 262), cap, fill=(230, 224, 212), font=font_l)

    out2 = os.path.join(ART_DIR, "phase2_sheet_all_skill_perk_status_banners.png")
    sheet2.save(out2)
    print(f"[SHEET2] Saved {out2} ({sheet2.size})")


def run_full_audit():
    print("\n" + "=" * 88)
    print("PHASE 2 FULL QUANTITATIVE AUDIT")
    print("=" * 88)
    ok = True

    def check_png(path, expected_size, check_square=False, check_circle=False, allow_interior_green=False):
        nonlocal ok
        if not os.path.exists(path):
            print(f"[MISSING] {path}")
            ok = False
            return None
        im = Image.open(path).convert("RGBA")
        arr = np.array(im, dtype=np.float32)
        a = arr[:, :, 3]
        if im.size != expected_size:
            print(f"[FAIL SIZE] {os.path.basename(path)}: {im.size} != {expected_size}")
            ok = False
        ys88, xs88 = np.where(a >= 88)
        ys160, xs160 = np.where(a >= 160)
        b88 = (int(xs88.min()), int(ys88.min()), int(xs88.max() - xs88.min() + 1), int(ys88.max() - ys88.min() + 1))
        b160 = (int(xs160.min()), int(ys160.min()), int(xs160.max() - xs160.min() + 1), int(ys160.max() - ys160.min() + 1))
        if check_square and (b88 != (2, 2, 52, 52) or b160 != (3, 3, 50, 50)):
            print(f"[FAIL SQUARE] {os.path.basename(path)}: a88={b88} a160={b160}")
            ok = False
        if check_circle and (a[4, 4] > 0 or a[4, 51] > 0 or a[51, 4] > 0 or a[51, 51] > 0):
            print(f"[FAIL CIRCLE] {os.path.basename(path)}: corner alpha non-zero")
            ok = False
        edge = (a >= 16) & (a <= 210)
        gspill = float(np.maximum(0.0, arr[edge, 1] - np.maximum(arr[edge, 0], arr[edge, 2])).max()) if edge.any() else 0.0
        if not allow_interior_green and gspill > 2.0:
            print(f"[FAIL GSPILL] {os.path.basename(path)}: edge maxGspill={gspill:.1f}")
            ok = False
        return arr

    # Check actives + _sw
    for k in ALL_7_ACTIVES:
        a1 = check_png(os.path.join(GFX_DIR, "skills", f"{k}.png"), (56, 56), check_square=True)
        a2 = check_png(os.path.join(GFX_DIR, "skills", f"{k}_sw.png"), (56, 56), check_square=True)
        if a1 is not None and a2 is not None:
            ad = float(np.abs(a1[:, :, 3] - a2[:, :, 3]).max())
            m = a1[:, :, 3] >= 160
            y1 = (0.299 * a1[:, :, 0] + 0.587 * a1[:, :, 1] + 0.114 * a1[:, :, 2])[m].mean()
            y2 = (0.299 * a2[:, :, 0] + 0.587 * a2[:, :, 1] + 0.114 * a2[:, :, 2])[m].mean()
            ch = float(np.abs(a2[:, :, 0] - a2[:, :, 1]).max() + np.abs(a2[:, :, 1] - a2[:, :, 2]).max())
            if ad != 0.0 or not (0.98 <= y2 / y1 <= 1.02) or ch != 0.0:
                print(f"[FAIL SW] {k}: adiff={ad} ratio={y2/y1:.4f} chroma={ch}")
                ok = False
    print(f"Checked 7 active pairs (14 files): ok={ok}")

    # Check perks + _sw
    for k in ALL_6_PERKS:
        a1 = check_png(os.path.join(GFX_DIR, "ui", "perks", f"{k}.png"), (56, 56), check_circle=True)
        a2 = check_png(os.path.join(GFX_DIR, "ui", "perks", f"{k}_sw.png"), (56, 56), check_circle=True)
        if a1 is not None and a2 is not None:
            ad = float(np.abs(a1[:, :, 3] - a2[:, :, 3]).max())
            m = a1[:, :, 3] >= 160
            y1 = (0.299 * a1[:, :, 0] + 0.587 * a1[:, :, 1] + 0.114 * a1[:, :, 2])[m].mean()
            y2 = (0.299 * a2[:, :, 0] + 0.587 * a2[:, :, 1] + 0.114 * a2[:, :, 2])[m].mean()
            ch = float(np.abs(a2[:, :, 0] - a2[:, :, 1]).max() + np.abs(a2[:, :, 1] - a2[:, :, 2]).max())
            if ad != 0.0 or not (0.98 <= y2 / y1 <= 1.02) or ch != 0.0:
                print(f"[FAIL SW] perk {k}: adiff={ad} ratio={y2/y1:.4f} chroma={ch}")
                ok = False
    print(f"Checked 6 perk pairs (12 files): ok={ok}")

    # Check statuses
    for k in ALL_10_STATUSES:
        check_png(os.path.join(GFX_DIR, "skills", f"{k}.png"), (56, 56), check_circle=True)
    print(f"Checked 10 status icons: ok={ok}")

    # Check BG / Orient / Theme
    check_png(os.path.join(GFX_DIR, "ui", "backgrounds", "pale_spectral_knight.png"), (56, 56))
    check_png(os.path.join(GFX_DIR, "ui", "orientation", "pale_cavalry_intel_orientation.png"), (70, 70))
    if os.path.exists(os.path.join(GFX_DIR, "ui", "orientation", "pale_cavalry_orientation.png")):
        check_png(os.path.join(GFX_DIR, "ui", "orientation", "pale_cavalry_orientation.png"), (70, 70))
    if os.path.exists(os.path.join(GFX_DIR, "ui", "icons", "pale_cavalry_theme.png")):
        check_png(os.path.join(GFX_DIR, "ui", "icons", "pale_cavalry_theme.png"), (32, 32))

    # Check 34 mounts + wreck + 14 armors if present
    green_mounts = {"rotten_warhorse", "rotten_wolf", "rotten_hyena", "frenzied_rotten_hyena", "rotten_boar", "ironmane_rotten_boar", "rotten_spider", "venomfang_spider"}
    m_present = sum(1 for m in ALL_34_MOUNTS if os.path.exists(os.path.join(GFX_DIR, "ui", "items", "mounts", f"pale_mount_{m}_70x70.png")))
    a_present = sum(1 for a in ALL_14_ARMORS if os.path.exists(os.path.join(GFX_DIR, "ui", "items", "mounts", "armor", f"pale_marmor_{a}.png")))
    if m_present == 34:
        for m in ALL_34_MOUNTS:
            check_png(os.path.join(GFX_DIR, "ui", "items", "mounts", f"pale_mount_{m}_70x70.png"), (70, 70), allow_interior_green=(m in green_mounts))
        check_png(os.path.join(GFX_DIR, "ui", "items", "mounts", "pale_mount_wreck_overlay_70x70.png"), (70, 70))
        print(f"Checked 34 mounts + wreck overlay: ok={ok}")
    if a_present == 14:
        for a in ALL_14_ARMORS:
            check_png(os.path.join(GFX_DIR, "ui", "items", "mounts", "armor", f"pale_marmor_{a}.png"), (70, 70))
        print(f"Checked 14 mount armors: ok={ok}")

    # Check 3 banners
    for bn in ["mounts_prep.jpg", "mounts_bonecraft.jpg", "mounts_drill.jpg"]:
        bp = os.path.join(GFX_DIR, "ui", "events", "pale", bn)
        im = Image.open(bp).convert("RGB")
        fm = measure_banner(np.array(im))
        if im.size != (640, 256) or not (80.0 <= fm["p90_p10"] <= 112.0) or not (35.0 <= fm["lapRMS"] <= 45.0):
            print(f"[FAIL BANNER] {bn}: size={im.size} {fm}")
            ok = False
    print(f"Checked 3 oil banners: ok={ok}")
    print("AUDIT OVERALL:", "PASS" if ok else "FAIL")
    return ok


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--part1", action="store_true")
    ap.add_argument("--part2", action="store_true")
    ap.add_argument("--all", action="store_true")
    args = ap.parse_args()
    if args.all or (not args.part1 and not args.part2):
        run_part1()
        run_part2()
    else:
        if args.part1:
            run_part1()
        if args.part2:
            run_part2()
    build_review_sheets()
    ok = run_full_audit()
    sys.exit(0 if ok else 1)


if __name__ == "__main__":
    main()
