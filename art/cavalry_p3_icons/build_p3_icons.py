"""
Pale Sovereign Cavalry P3 (Phase 1 Gate) - Icon Processing, Calibration & Dual-BG Review Sheet Builder.

Processes 7 high-resolution Nano Banana master images into 10 production Battle Brothers RGBA PNG icons:
  - 3 inventory item icons (70x70 RGBA, transparent bg, no frame):
      warhorse, dire_mount_wolf, mail_barding
  - 2 active skill pairs (56x56 RGBA + _sw.png, vanilla square dark-steel frame 52x52 a>=88 / 50x50 a>=160):
      pale_mounted_charge, pale_mount_bite
  - 1 horsemanship perk pair (56x56 RGBA + _sw.png, vanilla circular pewter medallion relief, no square frame):
      pale_iron_hooves
  - 1 status effect icon (56x56 RGBA, vanilla circular dark-iron frame):
      pale_mounted_status

Follows claude_project/模组美术规范.md:
  - Chroma-key + edge despill + RGB pre-diffusion (zero white/green/black edge halo)
  - Edge-preserving bilateral micro-contrast softening + black-point anchor curve
  - Premultiplied-alpha Lanczos resampling from >=224x224 intermediates
  - Byte-identical Alpha channel & 1.00 Rec.601 luminance ratio for all _sw.png pairs
"""

import os
import sys
import math
from collections import deque
import numpy as np
from PIL import Image, ImageDraw, ImageFont

ROOT = r"d:\Battle Brothers V1.5.2.3"
ART_DIR = os.path.join(ROOT, "mod_src", "art", "cavalry_p3_icons")
MASTER_DIR = os.path.join(ART_DIR, "masters")
PROC224_DIR = os.path.join(ART_DIR, "processed_224")
TMPL_DIR = os.path.join(ART_DIR, "templates")
REFS_DIR = os.path.join(ART_DIR, "refs")
GFX_DIR = os.path.join(ROOT, "mod_src", "integration", "pale_sovereign", "gfx")

OUT_PATHS = {
    "warhorse": os.path.join(GFX_DIR, "ui", "items", "mounts", "pale_mount_warhorse_70x70.png"),
    "dire_mount_wolf": os.path.join(GFX_DIR, "ui", "items", "mounts", "pale_mount_dire_mount_wolf_70x70.png"),
    "mail_barding": os.path.join(GFX_DIR, "ui", "items", "mounts", "armor", "pale_marmor_mail_barding.png"),
    "mounted_charge": os.path.join(GFX_DIR, "skills", "pale_mounted_charge.png"),
    "mounted_charge_sw": os.path.join(GFX_DIR, "skills", "pale_mounted_charge_sw.png"),
    "mount_bite": os.path.join(GFX_DIR, "skills", "pale_mount_bite.png"),
    "mount_bite_sw": os.path.join(GFX_DIR, "skills", "pale_mount_bite_sw.png"),
    "iron_hooves": os.path.join(GFX_DIR, "ui", "perks", "pale_iron_hooves.png"),
    "iron_hooves_sw": os.path.join(GFX_DIR, "ui", "perks", "pale_iron_hooves_sw.png"),
    "mounted_status": os.path.join(GFX_DIR, "skills", "pale_mounted_status.png"),
}


def ensure_dirs():
    os.makedirs(PROC224_DIR, exist_ok=True)
    for p in OUT_PATHS.values():
        os.makedirs(os.path.dirname(p), exist_ok=True)


def bilateral_soften_rgb(rgb: np.ndarray, radius: int = 2, sigma_s: float = 1.6, sigma_r: float = 22.0, blend: float = 0.35) -> np.ndarray:
    """Fast edge-preserving bilateral filter in pure NumPy to tame over-sharpened micro-contrast."""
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
            wr = np.exp(-dist2 * inv_2r2)[:, :, None]
            wt = ws * wr
            acc += patch * wt
            wsum += wt
    filt = acc / np.maximum(wsum, 1e-6)
    return np.clip(src * (1.0 - blend) + filt * blend, 0.0, 255.0)


def black_point_soft_curve(
    rgb: np.ndarray,
    shadow_lift: float = 0.04,
    sat_scale: float = 0.94,
    gamma: float = 1.0,
    gain: float = 1.0,
) -> np.ndarray:
    """Black-point anchored soft tone curve (prevents crushed blacks while keeping dark ink outlines anchored)."""
    x = np.clip(rgb.astype(np.float32) / 255.0, 0.0, 1.0)
    if gamma != 1.0:
        x = np.power(x, gamma)
    if gain != 1.0:
        # Smooth highlight-preserving gain anchored at 0
        x = np.clip(x * gain, 0.0, 1.0)
    # Anchor x=0 -> 0 and x=1 -> 1; gently open dark mid-shadows around x=0.15..0.35
    if shadow_lift != 0.0:
        lift = shadow_lift * x * np.power(1.0 - x, 2.5) * 4.5
        x = np.clip(x + lift, 0.0, 1.0)
    # Mild saturation calibration to align with Battle Brothers matte gouache palette
    if sat_scale != 1.0:
        lum = 0.299 * x[:, :, 0:1] + 0.587 * x[:, :, 1:2] + 0.114 * x[:, :, 2:3]
        x = np.clip(lum + (x - lum) * sat_scale, 0.0, 1.0)
    return np.clip(x * 255.0, 0.0, 255.0)


def rgb_pre_diffuse(rgba: np.ndarray, alpha_thresh: int = 24, iterations: int = 16) -> np.ndarray:
    """Diffuse foreground RGB colors outward into transparent regions to eliminate edge fringes."""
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
    """Premultiplied-alpha Lanczos resize with RGB pre-diffusion to guarantee zero dark/white fringes."""
    diff = rgb_pre_diffuse(rgba, alpha_thresh=32, iterations=20)
    a = np.clip(diff[:, :, 3:4] / 255.0, 0.0, 1.0)
    premul_rgb = diff[:, :, :3] * a

    # Resize premultiplied channels & alpha independently via float PIL images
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
    # Pre-diffuse RGB into fully transparent pixels as well (safe for GPU bilinear sampling)
    res = rgb_pre_diffuse(res, alpha_thresh=16, iterations=8)
    # Clean tiny alpha noise (<4 -> 0)
    res[:, :, 3] = np.where(res[:, :, 3] < 4.0, 0.0, res[:, :, 3])
    return np.clip(np.round(res), 0, 255).astype(np.uint8)


def key_chroma_green_item(img: Image.Image, despill_strength: float = 1.0) -> np.ndarray:
    """
    Floodfill-guided chroma-green keying with smooth edge alpha & complete green despill.
    Handles slight green variations from AI generators cleanly.
    """
    arr = np.array(img.convert("RGBA"), dtype=np.float32)
    h, w, _ = arr.shape
    r, g, b = arr[:, :, 0], arr[:, :, 1], arr[:, :, 2]

    # Sample border background color (robust median)
    border = np.concatenate([
        arr[:8, :, :3].reshape(-1, 3),
        arr[-8:, :, :3].reshape(-1, 3),
        arr[:, :8, :3].reshape(-1, 3),
        arr[:, -8:, :3].reshape(-1, 3),
    ], axis=0)
    bg_rgb = np.median(border, axis=0)
    print(f"  [key] detected border median RGB = ({bg_rgb[0]:.1f}, {bg_rgb[1]:.1f}, {bg_rgb[2]:.1f})")

    is_green_bg = (bg_rgb[1] > bg_rgb[0] + 40) and (bg_rgb[1] > bg_rgb[2] + 40)
    if is_green_bg:
        # Green dominance score: high on background, <=0 on neutral/warm horse/wolf/steel
        g_excess = g - np.maximum(r, b)
        bg_dist = np.sqrt(((arr[:, :, :3] - bg_rgb[None, None, :]) ** 2).sum(axis=-1))
        # Definitely background seed mask (connected to image border)
        bg_candidate = (g_excess > 22.0) | (bg_dist < 58.0)
    else:
        # Fallback: uniform non-green background floodfill
        bg_dist = np.sqrt(((arr[:, :, :3] - bg_rgb[None, None, :]) ** 2).sum(axis=-1))
        bg_candidate = bg_dist < 38.0
        g_excess = np.zeros((h, w), dtype=np.float32)

    # Flood-fill from all border pixels to avoid punching holes inside enclosed details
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

    # Also catch small enclosed green holes (e.g., between bridle straps) if very pure green
    if is_green_bg:
        pure_green_holes = (g_excess > 70.0) & (g > 150.0) & (r < 110.0) & (b < 110.0)
        bg_mask = visited | pure_green_holes
    else:
        bg_mask = visited

    # Dilate bg_mask by 3 px to define an edge transition zone for smooth anti-aliased alpha
    edge_zone = bg_mask.copy()
    for _ in range(3):
        p = np.pad(edge_zone, 1, mode="edge")
        edge_zone = (
            edge_zone
            | p[:-2, 1:-1] | p[2:, 1:-1] | p[1:-1, :-2] | p[1:-1, 2:]
            | p[:-2, :-2] | p[:-2, 2:] | p[2:, :-2] | p[2:, 2:]
        )
    fringe = edge_zone & (~bg_mask)

    alpha = np.where(bg_mask, 0.0, 255.0).astype(np.float32)
    if is_green_bg:
        # Smooth ramp in fringe pixels & outer boundary of bg_mask with low green excess
        # Pixels in fringe with mild green excess get soft alpha
        alpha_fringe = np.clip((1.0 - (g_excess - 4.0) / 36.0) * 255.0, 0.0, 255.0)
        alpha = np.where(fringe, alpha_fringe, alpha)
        # Complete green despill on entire foreground (horse/wolf/mail have zero bright chroma-green)
        if despill_strength > 0.0:
            max_rb = np.maximum(r, b)
            spill = np.maximum(0.0, g - max_rb)
            g_clean = g - spill * despill_strength
            # Slightly restore luminance on dark outline pixels that had green contamination
            arr[:, :, 1] = g_clean
            # On fringe pixels, pull residual green-mix brightness down toward dark outline if very bright
            fringe_hi = fringe & (spill > 8.0)
            arr[fringe_hi, 0] = np.clip(arr[fringe_hi, 0] * 0.92, 0, 255)
            arr[fringe_hi, 2] = np.clip(arr[fringe_hi, 2] * 0.92, 0, 255)

    # Erode 1 px of very low alpha outer speck noise
    arr[:, :, 3] = alpha
    # Pre-diffuse RGB from solid interior (alpha >= 200) outward before softening
    arr = rgb_pre_diffuse(arr, alpha_thresh=200, iterations=18)
    return arr


def process_inventory_item(
    master_name: str,
    out_key: str,
    align_mode: str = "bust_br",
    pad_px: int = 2,
    zoom: float = 1.0,
    sat_scale: float = 0.92,
    shadow_lift: float = 0.03,
    gamma: float = 1.0,
    gain: float = 1.0,
):
    """Process a chroma-green high-res master into a 70x70 RGBA inventory icon + 224x224 intermediate."""
    mpath = os.path.join(MASTER_DIR, master_name)
    print(f"[ITEM] Processing {master_name} -> {OUT_PATHS[out_key]}")
    im = Image.open(mpath)
    rgba = key_chroma_green_item(im, despill_strength=1.0)

    # Apply edge-preserving softening + tone calibration on RGB only, keeping Alpha intact
    rgb_cal = bilateral_soften_rgb(rgba[:, :, :3], radius=2, sigma_s=1.5, sigma_r=20.0, blend=0.28)
    rgb_cal = black_point_soft_curve(rgb_cal, shadow_lift=shadow_lift, sat_scale=sat_scale, gamma=gamma, gain=gain)
    rgba[:, :, :3] = rgb_cal

    # Tight bounding box on alpha >= 32
    ys, xs = np.where(rgba[:, :, 3] >= 32)
    y0, y1 = max(0, int(ys.min()) - 2), min(rgba.shape[0], int(ys.max()) + 3)
    x0, x1 = max(0, int(xs.min()) - 2), min(rgba.shape[1], int(xs.max()) + 3)
    crop = rgba[y0:y1, x0:x1, :]
    ch, cw = crop.shape[:2]

    # Place into a square 224x224 master canvas matching vanilla framing
    canvas_size = 224
    if align_mode == "bust_br":
        # Match vanilla hound_01 / wolf_01: fills ~68-70px height/width, neck anchored flush at bottom-right
        max_w = canvas_size - int(round(pad_px * 3.2))
        max_h = canvas_size - int(round(pad_px * 3.2))
        scale = min(max_w / cw, max_h / ch) * zoom
        tw, th = max(1, int(round(cw * scale))), max(1, int(round(ch * scale)))
        resized = premultiplied_lanczos_resize(crop, (tw, th))
        canvas = np.zeros((canvas_size, canvas_size, 4), dtype=np.uint8)
        # Anchor top-left head safely inside canvas (never clip ears or snout!) while filling bottom-right
        ox = min(canvas_size - tw, max(0, canvas_size - tw - int(round(pad_px * 1.2))))
        oy = max(int(round(pad_px * 1.6)), canvas_size - th)
        # Clip source cleanly if zoom overflows bottom/right slightly (like vanilla cropped bust chest)
        dst_x0, dst_y0 = max(0, ox), max(0, oy)
        src_x0, src_y0 = max(0, -ox), max(0, -oy)
        copy_w = min(tw - src_x0, canvas_size - dst_x0)
        copy_h = min(th - src_y0, canvas_size - dst_y0)
        canvas[dst_y0 : dst_y0 + copy_h, dst_x0 : dst_x0 + copy_w] = resized[src_y0 : src_y0 + copy_h, src_x0 : src_x0 + copy_w]
    else:
        # Centered item (e.g. mail_barding armor piece)
        inner = canvas_size - int(round(pad_px * 2 * 3.2))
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

    # Save 224x224 transparent intermediate master
    p224 = os.path.join(PROC224_DIR, f"{out_key}_224.png")
    Image.fromarray(canvas, "RGBA").save(p224)

    # Premultiplied Lanczos downscale 224 -> 70x70
    out70 = premultiplied_lanczos_resize(canvas.astype(np.float32), (70, 70))
    # Final post-resize residual green-spill guard on neutral/warm subjects
    r70, g70, b70 = out70[:, :, 0], out70[:, :, 1], out70[:, :, 2]
    out70[:, :, 1] = np.minimum(g70, np.maximum(r70, b70))
    Image.fromarray(out70, "RGBA").save(OUT_PATHS[out_key])
    return out70


def make_sw_exact(rgba: np.ndarray) -> np.ndarray:
    """
    Convert 56x56 RGBA icon to disabled grayscale (_sw.png):
    - Exact byte-for-byte identical Alpha channel (max_diff == 0)
    - Exact 1.00 Rec.601 luminance ratio (Y = 0.299*R + 0.587*G + 0.114*B)
    """
    arr = rgba.astype(np.float32)
    y = np.clip(np.round(0.299 * arr[:, :, 0] + 0.587 * arr[:, :, 1] + 0.114 * arr[:, :, 2]), 0, 255).astype(np.uint8)
    sw = np.empty_like(rgba)
    sw[:, :, 0] = y
    sw[:, :, 1] = y
    sw[:, :, 2] = y
    sw[:, :, 3] = rgba[:, :, 3]  # byte-for-byte identical alpha
    return sw


def load_vanilla_square_frame() -> np.ndarray:
    """
    Build the exact vanilla Battle Brothers 56x56 square metallic active-skill frame
    from vanilla_active_median.png (median of 162 vanilla active skills):
      - Outer 3px soft black drop shadow (a>=88 bbox = [2..53] = 52x52)
      - 1px beveled dark-steel rim at x/y = 3 and 52 (a>=160 bbox = [3..52] = 50x50)
      - Subtle inner 1px dark chamfer vignette at x/y = 4 and 51
    """
    med = np.array(Image.open(os.path.join(TMPL_DIR, "vanilla_active_median.png")).convert("RGBA"), dtype=np.float32)
    return med


def process_active_skill(
    master_name: str,
    out_key: str,
    crop_frac: float = 0.90,
    shift_xy: tuple[float, float] = (0.0, 0.0),
    sat_scale: float = 1.04,
    shadow_lift: float = 0.03,
    gamma: float = 0.88,
    gain: float = 1.06,
):
    """
    Process a full-bleed square master into a 56x56 square-framed active skill icon + _sw.png
    and save a >=224x224 framed master in processed_224/.
    """
    mpath = os.path.join(MASTER_DIR, master_name)
    print(f"[ACTIVE] Processing {master_name} -> {OUT_PATHS[out_key]} (+ _sw)")
    im = Image.open(mpath).convert("RGB")
    w, h = im.size
    side = int(round(min(w, h) * crop_frac))
    x0 = int(round((w - side) / 2.0 + shift_xy[0] * w))
    y0 = int(round((h - side) / 2.0 + shift_xy[1] * h))
    x0 = max(0, min(w - side, x0))
    y0 = max(0, min(h - side, y0))
    im_sq = im.crop((x0, y0, x0 + side, y0 + side))

    # Downscale to 224x224 first, then apply edge-preserving softening + tone calibration
    art224 = np.array(im_sq.resize((224, 224), Image.Resampling.LANCZOS), dtype=np.float32)
    art224 = bilateral_soften_rgb(art224, radius=2, sigma_s=1.3, sigma_r=18.0, blend=0.22)
    art224 = black_point_soft_curve(art224, shadow_lift=shadow_lift, sat_scale=sat_scale, gamma=gamma, gain=gain)
    Image.fromarray(np.clip(np.round(art224), 0, 255).astype(np.uint8), "RGB").save(
        os.path.join(PROC224_DIR, f"{out_key}_224.png")
    )

    # Downscale interior artwork to 48x48 (occupies [4..51, 4..51] inside the 50x50 steel rim [3..52])
    art48 = np.array(
        Image.fromarray(np.clip(np.round(art224), 0, 255).astype(np.uint8), "RGB").resize((48, 48), Image.Resampling.LANCZOS),
        dtype=np.float32,
    )

    # Composite with exact vanilla square metallic frame & outer drop shadow
    frame = load_vanilla_square_frame()
    out = np.zeros((56, 56, 4), dtype=np.float32)
    # 1) Copy outer drop shadow & steel rim directly from vanilla median frame
    out[:, :, :] = frame
    # Subtle steel bevel lift on top/left rim (x=3 or y=3) to match active_61 metallic glint
    out[3, 3:53, :3] = np.clip(out[3, 3:53, :3] * 1.16, 0, 255)
    out[3:53, 3, :3] = np.clip(out[3:53, 3, :3] * 1.12, 0, 255)
    # 2) Place 48x48 interior artwork at [4..51, 4..51] with full alpha=255
    out[4:52, 4:52, :3] = art48
    out[4:52, 4:52, 3] = 255.0
    # 3) Subtle 1px dark inner bevel recess at [4, 51] so the metallic steel rim pops cleanly
    inner_edge = np.zeros((56, 56), dtype=bool)
    inner_edge[4, 4:52] = True
    inner_edge[51, 4:52] = True
    inner_edge[4:52, 4] = True
    inner_edge[4:52, 51] = True
    out[inner_edge, :3] = out[inner_edge, :3] * 0.72 + np.array([12.0, 13.0, 15.0]) * 0.28

    # Keep exact vanilla alpha channel byte-for-byte!
    out[:, :, 3] = frame[:, :, 3]
    out_u8 = np.clip(np.round(out), 0, 255).astype(np.uint8)
    sw_u8 = make_sw_exact(out_u8)

    Image.fromarray(out_u8, "RGBA").save(OUT_PATHS[out_key])
    Image.fromarray(sw_u8, "RGBA").save(OUT_PATHS[out_key + "_sw"])
    return out_u8, sw_u8


def process_circular_icon(
    master_name: str,
    out_key: str,
    template_file: str,
    make_sw: bool = False,
    crop_frac: float = 0.84,
    shift_xy: tuple[float, float] = (0.0, 0.0),
    rim_tint: tuple[float, float, float] = (1.0, 1.0, 1.0),
    sat_scale: float = 1.02,
    shadow_lift: float = 0.03,
    gamma: float = 0.90,
    gain: float = 1.05,
):
    """
    Process a circular-composition master into a 56x56 circular framed icon (perk medallion or circular iron status).
    Uses the exact vanilla circular bezel (r >= 24.0) and outer drop shadow from data_001.dat median template.
    """
    mpath = os.path.join(MASTER_DIR, master_name)
    print(f"[CIRCLE] Processing {master_name} -> {OUT_PATHS[out_key]}" + (" (+ _sw)" if make_sw else ""))
    im = Image.open(mpath).convert("RGB")
    w, h = im.size
    side = int(round(min(w, h) * crop_frac))
    x0 = int(round((w - side) / 2.0 + shift_xy[0] * w))
    y0 = int(round((h - side) / 2.0 + shift_xy[1] * h))
    x0 = max(0, min(w - side, x0))
    y0 = max(0, min(h - side, y0))
    im_sq = im.crop((x0, y0, x0 + side, y0 + side))

    art224 = np.array(im_sq.resize((224, 224), Image.Resampling.LANCZOS), dtype=np.float32)
    art224 = bilateral_soften_rgb(art224, radius=2, sigma_s=1.3, sigma_r=18.0, blend=0.22)
    art224 = black_point_soft_curve(art224, shadow_lift=shadow_lift, sat_scale=sat_scale, gamma=gamma, gain=gain)
    Image.fromarray(np.clip(np.round(art224), 0, 255).astype(np.uint8), "RGB").save(
        os.path.join(PROC224_DIR, f"{out_key}_224.png")
    )

    # Render interior artwork into a 50x50 square centered at [3..52, 3..52]
    art50 = np.array(
        Image.fromarray(np.clip(np.round(art224), 0, 255).astype(np.uint8), "RGB").resize((50, 50), Image.Resampling.LANCZOS),
        dtype=np.float32,
    )
    art56 = np.zeros((56, 56, 3), dtype=np.float32)
    art56[3:53, 3:53, :] = art50

    tmpl = np.array(Image.open(os.path.join(TMPL_DIR, template_file)).convert("RGBA"), dtype=np.float32)
    yy, xx = np.mgrid[0:56, 0:56]
    rr = np.sqrt((xx - 27.5) ** 2 + (yy - 27.5) ** 2)

    # Smooth transition between interior art (r <= 23.0) and vanilla metallic circular rim (r >= 24.4)
    # Include a subtle inner recess shadow ring at r in [22.4, 24.0]
    rim_w = np.clip((rr - 23.1) / 1.2, 0.0, 1.0)[:, :, None]
    # Inner dark recess groove right inside the iron bezel
    groove = np.exp(-((rr - 23.2) / 0.85) ** 2)[:, :, None]
    art_shaded = art56 * (1.0 - 0.38 * groove)

    rim_rgb = np.clip(tmpl[:, :, :3] * np.array(rim_tint, dtype=np.float32)[None, None, :], 0.0, 255.0)
    # Slight directional metallic bevel boost on rim (top-left light, bottom-right dark)
    ang = np.arctan2(yy - 27.5, xx - 27.5)  # -3pi/4 is top-left
    bevel = 1.0 + 0.14 * np.cos(ang + 0.75 * math.pi)
    rim_ring = (rr >= 23.6) & (rr <= 26.2)
    rim_rgb[rim_ring] = np.clip(rim_rgb[rim_ring] * bevel[rim_ring, None], 0.0, 255.0)

    out_rgb = art_shaded * (1.0 - rim_w) + rim_rgb * rim_w
    out_a = tmpl[:, :, 3]
    out = np.concatenate([out_rgb, out_a[:, :, None]], axis=-1)
    out_u8 = np.clip(np.round(out), 0, 255).astype(np.uint8)
    Image.fromarray(out_u8, "RGBA").save(OUT_PATHS[out_key])

    if make_sw:
        sw_u8 = make_sw_exact(out_u8)
        Image.fromarray(sw_u8, "RGBA").save(OUT_PATHS[out_key + "_sw"])
        return out_u8, sw_u8
    return out_u8, None


def audit_all_icons():
    """Run quantitative pixel verification on all 10 generated icons."""
    print("\n" + "=" * 80)
    print("QUANTITATIVE ICON AUDIT")
    print("=" * 80)
    ok = True
    for k, path in OUT_PATHS.items():
        im = Image.open(path).convert("RGBA")
        arr = np.array(im, dtype=np.float32)
        a = arr[:, :, 3]
        ys88, xs88 = np.where(a >= 88)
        ys160, xs160 = np.where(a >= 160)
        m = a >= 160
        Y = 0.299 * arr[:, :, 0] + 0.587 * arr[:, :, 1] + 0.114 * arr[:, :, 2]
        yv = Y[m]
        b88 = (int(xs88.min()), int(ys88.min()), int(xs88.max() - xs88.min() + 1), int(ys88.max() - ys88.min() + 1))
        b160 = (int(xs160.min()), int(ys160.min()), int(xs160.max() - xs160.min() + 1), int(ys160.max() - ys160.min() + 1))
        # Check semi-transparent edge pixels for white/green halo
        semi = (a >= 16) & (a <= 200)
        g_spill = float(np.maximum(0, arr[semi, 1] - np.maximum(arr[semi, 0], arr[semi, 2])).max()) if semi.any() else 0.0
        print(f"{k:20s} size={str(im.size):9s} a88={str(b88):16s} a160={str(b160):16s} Y={yv.mean():5.1f} p10={np.percentile(yv,10):4.1f} p90={np.percentile(yv,90):5.1f} maxGspill={g_spill:4.1f}")

        if k in ("warhorse", "dire_mount_wolf", "mail_barding"):
            if im.size != (70, 70):
                print(f"  [FAIL] {k} size != 70x70"); ok = False
        else:
            if im.size != (56, 56):
                print(f"  [FAIL] {k} size != 56x56"); ok = False
        if k in ("mounted_charge", "mounted_charge_sw", "mount_bite", "mount_bite_sw"):
            if b88 != (2, 2, 52, 52) or b160 != (3, 3, 50, 50):
                print(f"  [FAIL] {k} active frame bbox mismatch: a88={b88}, a160={b160}"); ok = False
        if k in ("iron_hooves", "iron_hooves_sw", "mounted_status"):
            if a[4, 4] > 0 or a[4, 51] > 0 or a[51, 4] > 0 or a[51, 51] > 0:
                print(f"  [FAIL] {k} corner alpha non-zero (square leak!)"); ok = False

    print("\n--- _sw PAIR CHECKS ---")
    for base in ("mounted_charge", "mount_bite", "iron_hooves"):
        a1 = np.array(Image.open(OUT_PATHS[base]).convert("RGBA"), dtype=np.float32)
        a2 = np.array(Image.open(OUT_PATHS[base + "_sw"]).convert("RGBA"), dtype=np.float32)
        adiff = float(np.abs(a1[:, :, 3] - a2[:, :, 3]).max())
        m = a1[:, :, 3] >= 160
        y1 = (0.299 * a1[:, :, 0] + 0.587 * a1[:, :, 1] + 0.114 * a1[:, :, 2])[m].mean()
        y2 = (0.299 * a2[:, :, 0] + 0.587 * a2[:, :, 1] + 0.114 * a2[:, :, 2])[m].mean()
        chroma = float(np.abs(a2[:, :, 0] - a2[:, :, 1]).max() + np.abs(a2[:, :, 1] - a2[:, :, 2]).max())
        ratio = y2 / y1
        print(f"  {base:16s}: alpha_max_diff={adiff:.1f}, Y_sw/Y_rgb={ratio:.4f}, sw_chroma={chroma:.1f}")
        if adiff != 0.0 or abs(ratio - 1.0) > 0.01 or chroma != 0.0:
            print(f"  [FAIL] {base} _sw check failed!"); ok = False
    print("OVERALL AUDIT:", "PASS" if ok else "FAIL")
    return ok


def build_dual_bg_review_sheet():
    """
    Build sample_sheet_icons_dual_bg.png:
    On BOTH dark skill-bar bg (#1b1e23) AND light parchment bg (#d9d0be):
      - All 10 new icons at 1x native size AND 3x crisp nearest-neighbor detail
      - Side-by-side vanilla neighbor icons for instant style/scale/frame/contrast comparison
    """
    def load_img(path):
        return Image.open(path).convert("RGBA")

    rows_spec = [
        ("INVENTORY ITEMS (70x70 RGBA, Transparent, No Frame) vs Vanilla Tools & Armor Upgrades", [
            ("warhorse (NEW)", load_img(OUT_PATHS["warhorse"])),
            ("hound_01_armor (REF)", load_img(os.path.join(REFS_DIR, "hound_01_armor_01_70x70.png"))),
            ("dire_mount_wolf (NEW)", load_img(OUT_PATHS["dire_mount_wolf"])),
            ("wolf_01 (REF)", load_img(os.path.join(REFS_DIR, "wolf_01_70x70.png"))),
            ("mail_barding (NEW)", load_img(OUT_PATHS["mail_barding"])),
            ("upgrade_02 (REF)", load_img(os.path.join(REFS_DIR, "upgrade_02.png"))),
        ]),
        ("ACTIVE SKILLS (56x56 Square Dark-Steel Frame + _sw) vs Vanilla/Reforged Actives", [
            ("mounted_charge", load_img(OUT_PATHS["mounted_charge"])),
            ("charge_sw", load_img(OUT_PATHS["mounted_charge_sw"])),
            ("active_52 (REF)", load_img(os.path.join(REFS_DIR, "active_52.png"))),
            ("mount_bite", load_img(OUT_PATHS["mount_bite"])),
            ("bite_sw", load_img(OUT_PATHS["mount_bite_sw"])),
            ("active_61 (REF)", load_img(os.path.join(REFS_DIR, "active_61.png"))),
        ]),
        ("HORSEMANSHIP PERK & MOUNTED STATUS (56x56 Circular Metal/Iron) vs Vanilla Perk & Status", [
            ("iron_hooves (PERK)", load_img(OUT_PATHS["iron_hooves"])),
            ("iron_hooves_sw", load_img(OUT_PATHS["iron_hooves_sw"])),
            ("perk_37 (REF)", load_img(os.path.join(REFS_DIR, "perk_37.png"))),
            ("perk_37_sw (REF)", load_img(os.path.join(REFS_DIR, "perk_37_sw.png"))),
            ("mounted_status", load_img(OUT_PATHS["mounted_status"])),
            ("status_01 (REF)", load_img(os.path.join(REFS_DIR, "status_effect_01.png"))),
        ]),
    ]

    col_w = 240
    cols = 6
    margin = 24
    width = margin * 2 + cols * col_w
    band_h = 342
    section_h = 34 + (band_h + 6) * 2 + 16
    header_h = 46
    height = header_h + len(rows_spec) * section_h + 24

    sheet = Image.new("RGB", (width, height), (20, 22, 26))
    draw = ImageDraw.Draw(sheet)
    try:
        font_title = ImageFont.truetype("arialbd.ttf", 18)
        font_sub = ImageFont.truetype("arialbd.ttf", 14)
        font_lbl = ImageFont.truetype("arial.ttf", 12)
    except Exception:
        font_title = font_sub = font_lbl = ImageFont.load_default()

    draw.text(
        (margin, 12),
        "Pale Sovereign Cavalry P3 (Phase 1 Gate) - 10 Sample Icons | Dark Skill-Bar (#1B1E23) & Parchment (#D9D0BE) | 3x Detail + 1x Native",
        fill=(235, 228, 210),
        font=font_title,
    )

    y = header_h
    dark_bg = (27, 30, 35)
    light_bg = (217, 208, 190)

    for sec_title, items in rows_spec:
        draw.text((margin, y + 6), sec_title, fill=(215, 195, 145), font=font_sub)
        y += 30
        for bg_name, bg_col, txt_col in [
            ("DARK UI BG (#1B1E23)", dark_bg, (220, 224, 230)),
            ("PARCHMENT BG (#D9D0BE)", light_bg, (35, 30, 24)),
        ]:
            draw.rectangle([margin, y, width - margin, y + band_h], fill=bg_col)
            draw.text((margin + 8, y + 6), bg_name, fill=txt_col, font=font_lbl)
            for idx, (lbl, im) in enumerate(items):
                cx = margin + idx * col_w + col_w // 2
                # 3x nearest-neighbor detail inside [y+24 .. y+234] (210px slot)
                big = im.resize((im.width * 3, im.height * 3), Image.Resampling.NEAREST)
                bx = cx - big.width // 2
                by = y + 24 + (210 - big.height) // 2
                sheet.paste(big, (bx, by), big)
                # Label cleanly below 3x preview with zero overlap
                tw = draw.textlength(lbl, font=font_lbl)
                draw.text((cx - tw / 2, y + 240), lbl, fill=txt_col, font=font_lbl)
                # 1x native size cleanly below label inside [y+260 .. y+332] (72px slot)
                nx = cx - im.width // 2
                ny = y + 260 + (72 - im.height) // 2
                sheet.paste(im, (nx, ny), im)
            y += band_h + 6
        y += 14

    out_sheet = os.path.join(ART_DIR, "sample_sheet_icons_dual_bg.png")
    sheet.save(out_sheet)
    print(f"\nSaved dual-background review sheet: {out_sheet} ({sheet.size})")


def main():
    ensure_dirs()
    required_masters = [
        "master_mount_warhorse.png",
        "master_mount_dire_mount_wolf.png",
        "master_marmor_mail_barding.png",
        "master_skill_mounted_charge.png",
        "master_skill_mount_bite.png",
        "master_perk_iron_hooves.png",
        "master_status_mounted.png",
    ]
    missing = [m for m in required_masters if not os.path.exists(os.path.join(MASTER_DIR, m))]
    if missing:
        print("Waiting for masters:", missing)
        sys.exit(1)

    # 1) 3 Inventory Items (70x70 RGBA) - calibrated to vanilla hound_01/wolf_01/upgrade_02 visual mass & luminance
    process_inventory_item("master_mount_warhorse.png", "warhorse", align_mode="bust_br", pad_px=1, zoom=1.08, sat_scale=0.94, shadow_lift=0.05, gamma=0.87, gain=1.08)
    process_inventory_item("master_mount_dire_mount_wolf.png", "dire_mount_wolf", align_mode="bust_br", pad_px=1, zoom=1.05, sat_scale=0.94, shadow_lift=0.03, gamma=0.97, gain=1.02)
    process_inventory_item("master_marmor_mail_barding.png", "mail_barding", align_mode="center", pad_px=1, zoom=1.04, sat_scale=0.92, shadow_lift=0.05, gamma=0.83, gain=1.12)

    # 2) 2 Active Skills (56x56 Square Metallic Frame + _sw) - punchy 1x figure-ground contrast matching active_52/active_61
    process_active_skill("master_skill_mounted_charge.png", "mounted_charge", crop_frac=0.86, shift_xy=(-0.02, -0.02), sat_scale=1.08, shadow_lift=0.03, gamma=0.86, gain=1.10)
    process_active_skill("master_skill_mount_bite.png", "mount_bite", crop_frac=0.82, shift_xy=(0.04, 0.04), sat_scale=1.12, shadow_lift=0.03, gamma=0.83, gain=1.12)

    # 3) 1 Horsemanship Perk (56x56 Circular Pewter Medallion + _sw)
    process_circular_icon("master_perk_iron_hooves.png", "iron_hooves", "vanilla_perk_median.png", make_sw=True, crop_frac=0.84, shift_xy=(0.0, 0.01), rim_tint=(1.05, 1.03, 0.99), sat_scale=1.05, shadow_lift=0.03, gamma=0.92, gain=1.06)

    # 4) 1 Mounted Status Effect (56x56 Circular Dark-Iron Frame) - tight crop with clean top-ear & stirrup margin
    process_circular_icon("master_status_mounted.png", "mounted_status", "vanilla_status_median.png", make_sw=False, crop_frac=0.76, shift_xy=(0.0, -0.02), rim_tint=(0.98, 1.00, 1.04), sat_scale=1.04, shadow_lift=0.04, gamma=0.86, gain=1.10)

    audit_all_icons()
    build_dual_bg_review_sheet()


if __name__ == "__main__":
    main()
