"""
Pale Sovereign Cavalry System P3 - Core Art, Warp, Pedestal Audit & Binary .brush Engine.
Shared by Phase-2 full production (34 mounts, 14 cross-family armors, 13 wrecks, 5x10 Hexwraith knights).
"""

import math
import os
import struct
import zipfile
import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageOps

ROOT = r"d:\Battle Brothers V1.5.2.3"
ART_DIR = os.path.join(ROOT, r"mod_src\art\cavalry_p3")
MASTERS_DIR = os.path.join(ART_DIR, "masters")
MASTERS_V4_DIR = os.path.join(ART_DIR, "masters_v4")
EXPORT_UPRIGHT_DIR = os.path.join(ART_DIR, "sprites_upright")
FULL_COMP_DIR = os.path.join(EXPORT_UPRIGHT_DIR, "full_composites")
MOD_ROOT = os.path.join(ROOT, r"mod_src\integration\pale_sovereign")

BRUSH_MOUNTS = os.path.join(MOD_ROOT, r"brushes\pale_mounts.brush")
ATLAS_MOUNTS = os.path.join(MOD_ROOT, r"gfx\pale_mounts_atlas.png")
BRUSH_MOUNTS_V1 = os.path.join(MOD_ROOT, r"brushes\pale_mounts_var1.brush")
ATLAS_MOUNTS_V1 = os.path.join(MOD_ROOT, r"gfx\pale_mounts_var1_atlas.png")
BRUSH_MOUNTS_V2 = os.path.join(MOD_ROOT, r"brushes\pale_mounts_var2.brush")
ATLAS_MOUNTS_V2 = os.path.join(MOD_ROOT, r"gfx\pale_mounts_var2_atlas.png")
BRUSH_MOUNTS_V3 = os.path.join(MOD_ROOT, r"brushes\pale_mounts_var3.brush")
ATLAS_MOUNTS_V3 = os.path.join(MOD_ROOT, r"gfx\pale_mounts_var3_atlas.png")
BRUSH_WRECKS = os.path.join(MOD_ROOT, r"brushes\pale_mounts_wrecks.brush")
ATLAS_WRECKS = os.path.join(MOD_ROOT, r"gfx\pale_mounts_wrecks_atlas.png")
BRUSH_ARMORS = os.path.join(MOD_ROOT, r"brushes\pale_mounts_armors.brush")
ATLAS_ARMORS = os.path.join(MOD_ROOT, r"gfx\pale_mounts_armors_atlas.png")
BRUSH_SPECTRAL = os.path.join(MOD_ROOT, r"brushes\pale_mounts_spectral.brush")
ATLAS_SPECTRAL = os.path.join(MOD_ROOT, r"gfx\pale_mounts_spectral_atlas.png")

PREVIEW_DIR = os.path.join(MOD_ROOT, r"gfx\ui\mounts\preview")
ITEMS_MOUNTS_ICON_DIR = os.path.join(MOD_ROOT, r"gfx\ui\items\mounts")
DATA_001 = os.path.join(ROOT, r"data\data_001.dat")
LICH_BRUSH = os.path.join(MOD_ROOT, r"brushes\pale_lich.brush")
LICH_ATLAS = os.path.join(MOD_ROOT, r"gfx\pale_lich_atlas.png")

os.makedirs(EXPORT_UPRIGHT_DIR, exist_ok=True)
os.makedirs(FULL_COMP_DIR, exist_ok=True)
os.makedirs(PREVIEW_DIR, exist_ok=True)


# ───────────────────────── Chroma-Key, Despill & Pre-Diffusion ─────────────────────────

def rgb_pre_diffuse(rgba_arr, alpha_thresh=180, iterations=14):
    """Outward RGB pre-diffusion from opaque pixels into semi-transparent/transparent edges."""
    out = rgba_arr.astype(np.float32).copy()
    valid = out[:, :, 3] >= alpha_thresh
    rgb = out[:, :, :3].copy()
    for _ in range(iterations):
        inv = ~valid
        if not np.any(inv):
            break
        acc = np.zeros_like(rgb)
        cnt = np.zeros(valid.shape, dtype=np.float32)
        for dy, dx in [(-1, 0), (1, 0), (0, -1), (0, 1), (-1, -1), (-1, 1), (1, -1), (1, 1)]:
            w = 1.0 if (dy == 0 or dx == 0) else 0.7071
            shifted_v = np.zeros_like(valid)
            shifted_c = np.zeros_like(rgb)
            sy0 = max(0, -dy)
            sy1 = valid.shape[0] - max(0, dy)
            sx0 = max(0, -dx)
            sx1 = valid.shape[1] - max(0, dx)
            ty0 = max(0, dy)
            ty1 = valid.shape[0] - max(0, -dy)
            tx0 = max(0, dx)
            tx1 = valid.shape[1] - max(0, -dx)
            shifted_v[ty0:ty1, tx0:tx1] = valid[sy0:sy1, sx0:sx1]
            shifted_c[ty0:ty1, tx0:tx1] = rgb[sy0:sy1, sx0:sx1]
            m = shifted_v & inv
            if np.any(m):
                acc[m] += shifted_c[m] * w
                cnt[m] += w
        newly = inv & (cnt > 0)
        if not np.any(newly):
            break
        rgb[newly] = acc[newly] / cnt[newly, None]
        valid[newly] = True
    out[:, :, :3] = np.clip(rgb, 0, 255)
    return out


def bilateral_approx_rgb(rgb_f, spatial_radius=1, range_sigma=18.0, strength=0.28):
    """Edge-preserving micro-contrast softening keeping crisp dark ink outlines."""
    h, w, _ = rgb_f.shape
    num = rgb_f.copy()
    den = np.ones((h, w, 1), dtype=np.float32)
    inv_2s2 = 1.0 / (2.0 * range_sigma * range_sigma)
    for dy in range(-spatial_radius, spatial_radius + 1):
        for dx in range(-spatial_radius, spatial_radius + 1):
            if dy == 0 and dx == 0:
                continue
            ws = 0.75 if (dy == 0 or dx == 0) else 0.5
            shifted = np.pad(rgb_f, ((max(0, -dy), max(0, dy)), (max(0, -dx), max(0, dx)), (0, 0)), mode="edge")
            sy0 = max(0, dy)
            sx0 = max(0, dx)
            nb = shifted[sy0:sy0 + h, sx0:sx0 + w]
            diff2 = np.sum((nb - rgb_f) ** 2, axis=2, keepdims=True) / 3.0
            wr = np.exp(-diff2 * inv_2s2) * ws
            num += nb * wr
            den += wr
    filt = num / den
    return rgb_f * (1.0 - strength) + filt * strength


def rgb_to_hsv_np(rgb_f):
    r = rgb_f[:, :, 0] / 255.0
    g = rgb_f[:, :, 1] / 255.0
    b = rgb_f[:, :, 2] / 255.0
    cmax = np.maximum(np.maximum(r, g), b)
    cmin = np.minimum(np.minimum(r, g), b)
    delta = cmax - cmin
    h = np.zeros_like(cmax)
    nz = delta > 1e-6
    m_r = nz & (cmax == r)
    m_g = nz & (cmax == g) & (~m_r)
    m_b = nz & (~m_r) & (~m_g)
    h[m_r] = (60.0 * (((g[m_r] - b[m_r]) / delta[m_r]) % 6.0))
    h[m_g] = (60.0 * (((b[m_g] - r[m_g]) / delta[m_g]) + 2.0))
    h[m_b] = (60.0 * (((r[m_b] - g[m_b]) / delta[m_b]) + 4.0))
    s = np.where(cmax > 1e-6, delta / np.maximum(cmax, 1e-6), 0.0)
    return h, s, cmax


def enforce_zero_spill(arr_f, mode="green"):
    if mode == "green":
        arr_f[:, :, 1] = np.minimum(arr_f[:, :, 1], np.maximum(arr_f[:, :, 0], arr_f[:, :, 2]))
    elif mode == "magenta":
        mn = np.minimum(arr_f[:, :, 0], arr_f[:, :, 2])
        m = mn > arr_f[:, :, 1]
        if np.any(m):
            arr_f[m, 0] = np.minimum(arr_f[m, 0], arr_f[m, 1])
        edge_b = (arr_f[:, :, 3] < 225.0) & (arr_f[:, :, 2] > arr_f[:, :, 1] * 1.25 + 12.0)
        if np.any(edge_b):
            arr_f[edge_b, 2] = arr_f[edge_b, 1] * 1.25 + 12.0
    elif mode == "none":
        pass
    return arr_f


def chroma_key_master(path, mode="green", mirror_x=False, preserve_green_hue=False):
    """
    Global pixelwise HSV + color-excess chroma-keying (handles ALL enclosed interior holes:
    reins loops, fang crevices, armpits, ribcage gaps — NEVER exterior-only floodfill!).
    """
    im = Image.open(path).convert("RGBA")
    if mirror_x:
        im = ImageOps.mirror(im)
    arr = np.array(im, dtype=np.float32)
    r, g, b = arr[:, :, 0], arr[:, :, 1], arr[:, :, 2]
    hue, sat, val = rgb_to_hsv_np(arr[:, :, :3])

    if mode == "green":
        mx_rb = np.maximum(r, b)
        ge = g - mx_rb
        lo, hi = 15.0, 58.0
        alpha = np.clip((hi - ge) / (hi - lo), 0.0, 1.0) * 255.0
        hsv_green_hole = (hue >= 75.0) & (hue <= 165.0) & (sat > 0.32) & (val > 0.20) & (ge > 18.0)
        alpha[hsv_green_hole] = 0.0
        alpha[alpha < 10.0] = 0.0
        alpha[alpha > 246.0] = 255.0
        out = np.stack([r, g if preserve_green_hue else np.minimum(g, mx_rb), b, alpha], axis=2)
    elif mode == "magenta":
        mn_rb = np.minimum(r, b)
        me = mn_rb - g
        lo, hi = 14.0, 56.0
        alpha = np.clip((hi - me) / (hi - lo), 0.0, 1.0) * 255.0
        hsv_mag_hole = (hue >= 270.0) & (hue <= 335.0) & (sat > 0.30) & (val > 0.20) & (me > 16.0)
        alpha[hsv_mag_hole] = 0.0
        alpha[alpha < 10.0] = 0.0
        alpha[alpha > 246.0] = 255.0
        r_d = r.copy()
        b_d = b.copy()
        spill = mn_rb > g
        if np.any(spill):
            r_d[spill] = np.minimum(r_d[spill], g[spill])
            b_d[spill] = np.minimum(b_d[spill], g[spill] * 1.15 + 6.0)
        out = np.stack([r_d, g, b_d, alpha], axis=2)
    else:
        raise ValueError(f"Unknown chroma mode: {mode}")

    diffused = rgb_pre_diffuse(out, alpha_thresh=220, iterations=12)
    semi = (alpha > 0) & (alpha < 230)
    blend_t = np.clip((230.0 - alpha) / 230.0, 0.0, 1.0)
    out[semi, :3] = out[semi, :3] * (1.0 - blend_t[semi, None]) + diffused[semi, :3] * blend_t[semi, None]
    out[alpha == 0, :3] = diffused[alpha == 0, :3]

    out[:, :, :3] = bilateral_approx_rgb(out[:, :, :3], spatial_radius=1, range_sigma=20.0, strength=0.25)
    if not preserve_green_hue:
        out = enforce_zero_spill(out, mode)
    return np.clip(out, 0, 255).astype(np.uint8)


def remove_small_components(rgba_u8, min_area, alpha_thresh=12):
    from scipy import ndimage
    a = rgba_u8[:, :, 3]
    labeled, n = ndimage.label(a >= alpha_thresh)
    if n <= 1:
        return rgba_u8
    counts = np.bincount(labeled.ravel())
    keep = counts >= min_area
    keep[0] = False
    mask = keep[labeled]
    out = rgba_u8.copy()
    out[~mask, 3] = 0
    return out


def poly_mask(shape_hw, points):
    h, w = shape_hw
    im = Image.new("L", (w, h), 0)
    ImageDraw.Draw(im).polygon(points, fill=255)
    return np.array(im, dtype=np.float32) / 255.0


def soft_mask(mask_f, blur_r=2.0):
    im = Image.fromarray(np.clip(mask_f * 255.0, 0, 255).astype(np.uint8), "L")
    if blur_r > 0:
        im = im.filter(ImageFilter.GaussianBlur(radius=blur_r))
    return np.array(im, dtype=np.float32) / 255.0


def apply_mask(rgba_u8, mask_f):
    out = rgba_u8.astype(np.float32).copy()
    out[:, :, 3] *= np.clip(mask_f, 0.0, 1.0)
    out[out[:, :, 3] < 3.0, 3] = 0.0
    return np.clip(np.round(out), 0, 255).astype(np.uint8)


def add_ink_seam(rgba_u8, seam_points, width=5, color=(32, 25, 20, 235)):
    im = Image.fromarray(rgba_u8, "RGBA")
    overlay = Image.new("RGBA", im.size, (0, 0, 0, 0))
    draw = ImageDraw.Draw(overlay)
    draw.line(seam_points, fill=color, width=width, joint="curve")
    ov = np.array(overlay, dtype=np.float32)
    base_a = rgba_u8[:, :, 3].astype(np.float32) / 255.0
    ov[:, :, 3] *= np.clip((base_a - 0.08) / 0.4, 0.0, 1.0)
    ov_im = Image.fromarray(np.clip(ov, 0, 255).astype(np.uint8), "RGBA")
    im.alpha_composite(ov_im)
    return np.array(im, dtype=np.uint8)


def dilate_bool(mask_b, radius=2):
    from scipy import ndimage
    return ndimage.maximum_filter(mask_b.astype(np.uint8), size=2 * radius + 1) > 0


def erode_bool(mask_b, radius=2):
    from scipy import ndimage
    return ndimage.minimum_filter(mask_b.astype(np.uint8), size=2 * radius + 1) > 0


# ───────────────────────── v3 Upper-Body-Locked Smooth 2D Warp & Socket Ellipse Fit ─────────────────────────

def quintic_smoothstep(e0, e1, x):
    diff = e1 - e0
    denom = np.where(np.abs(diff) < 1e-6, 1.0, diff)
    t = np.clip((x - e0) / denom, 0.0, 1.0)
    return t * t * t * (t * (t * 6.0 - 15.0) + 10.0)


def compute_cup_params(sock_fit, socket_scale, socket_oy, inset_x, h_rim):
    cx_s = sock_fit["cx"] * socket_scale
    A_s = sock_fit["A"] * socket_scale
    Y_ends_s = sock_fit["Y_ends"] * socket_scale + socket_oy
    dY_s = sock_fit["dY"] * socket_scale
    A_cup = A_s - inset_x

    y_bot0 = (Y_ends_s - dY_s) + h_rim
    x85 = 0.85 * A_cup
    y_rim85 = Y_ends_s - dY_s * math.sqrt(max(0.0, 1.0 - (x85 / A_s) ** 2))
    y_bot85 = y_rim85 + h_rim
    dY_c = (y_bot85 - y_bot0) / (1.0 - math.sqrt(1.0 - 0.85 ** 2))
    Y_ends_c = y_bot0 + dY_c
    return {
        "socket_scale": socket_scale,
        "socket_oy": socket_oy,
        "cx_s": cx_s,
        "A_s": A_s,
        "Y_ends_s": Y_ends_s,
        "dY_s": dY_s,
        "A_cup": A_cup,
        "Y_ends_c": Y_ends_c,
        "dY_c": dY_c,
        "y_bot0": y_bot0,
        "h_rim": h_rim,
    }


def compute_mount_warp_field(ref_u8, cfg):
    """
    Upper-body-locked strictly-monotonic smooth 2D inverse warp field (Y_src, X_src) + cup alpha/rim masks.
    Guarantees dx_src/dx_dst >= 1.0 (zero folding), 0.0 deg horizontal symmetric bottom ellipse,
    and upper-body lock (0 px displacement on saddle, neck, head, bridle).
    """
    from scipy import ndimage

    H, W = ref_u8.shape[:2]
    Y, X = np.mgrid[0:H, 0:W].astype(np.float32)
    x_cols = np.arange(W, dtype=np.float32)

    cx_m = float(cfg["cx_m"])
    A_m = float(cfg["A_m"])
    Y_bot0_m = float(cfg["Y_bot0_m"])
    dY_m = float(cfg["dY_m"])
    Y_ends_m = Y_bot0_m - dY_m

    def stage1_inv(x_grid, y_grid):
        xg = x_grid.copy()
        yg = y_grid.copy()

        neck_lean_x = float(cfg.get("neck_lean_x", 0.0))
        if abs(neck_lean_x) > 1e-4:
            y0_ln = float(cfg.get("neck_lean_y0", 540.0))
            y1_ln = float(cfg.get("neck_lean_y1", 260.0))
            x0_ln = float(cfg.get("neck_lean_x0", 420.0))
            x1_ln = float(cfg.get("neck_lean_x1", 540.0))
            w_ln = (1.0 - quintic_smoothstep(y1_ln, y0_ln, yg)) * quintic_smoothstep(x0_ln, x1_ln, xg)
            xg = xg - neck_lean_x * w_ln

        head_deg = float(cfg.get("head_rot_deg", 0.0))
        head_lift = float(cfg.get("head_lift_y", 0.0))
        if abs(head_deg) > 1e-4 or abs(head_lift) > 1e-4:
            px, py = cfg["head_pivot"]
            w_h = quintic_smoothstep(cfg["head_blend_x0"], cfg["head_blend_x1"], xg)
            ang = math.radians(-head_deg) * w_h
            ca = np.cos(ang)
            sa = np.sin(ang)
            dx = xg - px
            dy = (yg + head_lift * w_h) - py
            xg = px + dx * ca - dy * sa
            yg = py + dx * sa + dy * ca

        y_lock_r = np.interp(xg, cfg["chest_lock_x"], cfg["chest_lock_y"])
        wy_r = quintic_smoothstep(y_lock_r, y_lock_r + float(cfg["chest_ramp_y"]), yg)
        x_ll = float(cfg["x_lock_left"])
        x_nr = float(cfg["x_new_right"])
        dx_r = max(0.0, float(cfg["x_orig_right"]) - x_nr)
        if dx_r > 0.0:
            tx_r = np.clip((xg - x_ll) / max(1.0, x_nr - x_ll), 0.0, 1.0)
            xg = xg + dx_r * tx_r * wy_r

        if "x_orig_left" in cfg and float(cfg["x_new_left"]) > float(cfg["x_orig_left"]):
            x_lr = float(cfg["x_lock_right_leftside"])
            x_nl = float(cfg["x_new_left"])
            dx_l = float(cfg["x_new_left"]) - float(cfg["x_orig_left"])
            y_tl = float(cfg["y_left_lock"])
            wy_l = quintic_smoothstep(y_tl, y_tl + float(cfg.get("left_ramp_y", 95.0)), yg)
            tx_l = np.clip((x_lr - xg) / max(1.0, x_lr - x_nl), 0.0, 1.0)
            xg = xg - dx_l * tx_l * wy_l

        return xg, yg

    X_s1, Y_s1 = stage1_inv(X, Y)
    a_ref = ref_u8[:, :, 3].astype(np.float32)
    a_s1 = ndimage.map_coordinates(a_ref, [Y_s1, X_s1], order=1, mode="constant", cval=0.0)
    m_s1 = a_s1 > 55.0

    y_cur_bot = np.full(W, np.nan, dtype=np.float32)
    for xi in range(W):
        ys = np.where(m_s1[:, xi])[0]
        if len(ys) > 0:
            y_cur_bot[xi] = float(ys.max())
    valid_x = np.where(~np.isnan(y_cur_bot))[0]
    y_cur_bot = np.interp(x_cols, valid_x.astype(np.float32), y_cur_bot[valid_x]).astype(np.float32)
    y_cur_bot_smooth = ndimage.gaussian_filter1d(y_cur_bot, sigma=float(cfg.get("bot_sigma", 14.0)), mode="nearest")

    u_col = np.clip((x_cols - cx_m) / A_m, -1.0, 1.0)
    y_target_col = Y_ends_m + dY_m * np.sqrt(np.maximum(0.0, 1.0 - u_col * u_col))
    y_vlock_col = np.interp(x_cols, cfg["vlock_x"], cfg["vlock_y"]).astype(np.float32)
    y_vlock_col = ndimage.gaussian_filter1d(y_vlock_col, sigma=16.0, mode="nearest")

    cup_w_fade = 1.0 - quintic_smoothstep(A_m * 0.98, A_m * 1.14, np.abs(x_cols - cx_m))
    h_dst_col = np.maximum(35.0, y_target_col - y_vlock_col)
    h_src_col = np.maximum(35.0, y_cur_bot_smooth - y_vlock_col)
    v_ratio_col = 1.0 + (h_src_col / h_dst_col - 1.0) * cup_w_fade
    v_ratio_col = np.clip(v_ratio_col, 0.55, 1.65)

    Y_vlock_2d = y_vlock_col[None, :]
    V_ratio_2d = v_ratio_col[None, :]
    below_vlock = Y > Y_vlock_2d
    Y_stage2 = np.where(below_vlock, Y_vlock_2d + (Y - Y_vlock_2d) * V_ratio_2d, Y)

    X_src, Y_src = stage1_inv(X, Y_stage2)

    u_2d = (X - cx_m) / A_m
    u_clamped = np.clip(u_2d, -0.998, 0.998)
    y_tgt_2d = Y_ends_m + dY_m * np.sqrt(np.maximum(0.0, 1.0 - u_clamped * u_clamped))
    slope_2d = -(dY_m / A_m) * u_clamped / np.sqrt(np.maximum(0.035, 1.0 - u_clamped * u_clamped))
    norm_2d = np.sqrt(1.0 + slope_2d * slope_2d)

    dist_bot_perp = (y_tgt_2d - Y) / norm_2d
    inside_x = np.abs(X - cx_m) <= A_m

    side_clip_y = float(cfg.get("side_clip_y", Y_ends_m + 4.0))
    w_lower = quintic_smoothstep(side_clip_y - 12.0, side_clip_y + 14.0, Y)
    dist_side = A_m - np.abs(X - cx_m)
    side_max_x = float(cfg.get("side_trim_max_x", cx_m + A_m + 60.0))
    in_side_band = (X <= side_max_x)
    strict_bot_aa = np.clip((dist_bot_perp + 1.5) / 3.5, 0.0, 1.0)
    side_aa = np.clip((dist_side + 1.5) / 3.5, 0.0, 1.0)
    cup_mask = np.ones_like(X, dtype=np.float32)
    cup_mask = np.where(inside_x, strict_bot_aa, cup_mask)
    outside_torso_low = (~inside_x) & in_side_band
    cup_mask = np.where(outside_torso_low, (1.0 - w_lower) + w_lower * side_aa, cup_mask)

    rim_dist = np.full_like(X, 999.0, dtype=np.float32)
    on_bottom_arc = inside_x & (Y > Y_ends_m - 12.0) & (dist_bot_perp >= -2.0)
    rim_dist = np.where(on_bottom_arc, np.maximum(0.0, dist_bot_perp), rim_dist)
    corner_band = inside_x & (Y > Y_ends_m + 8.0) & (dist_side < 20.0)
    rim_dist = np.where(corner_band, np.minimum(rim_dist, np.maximum(0.0, dist_side)), rim_dist)

    return {
        "X_src": X_src.astype(np.float32),
        "Y_src": Y_src.astype(np.float32),
        "cup_mask": np.clip(cup_mask, 0.0, 1.0).astype(np.float32),
        "rim_dist": rim_dist.astype(np.float32),
        "w_lower": w_lower.astype(np.float32),
        "cx_m": cx_m,
        "A_m": A_m,
        "Y_bot0_m": Y_bot0_m,
        "Y_ends_m": Y_ends_m,
        "dY_m": dY_m,
    }


def apply_mount_warp(rgba_u8, wf, spill_mode="green"):
    from scipy import ndimage
    arr = rgba_u8.astype(np.float32)
    af = arr[:, :, 3:4] / 255.0
    pm_rgb = arr[:, :, :3] * af
    coords = [wf["Y_src"], wf["X_src"]]
    out_pm = np.zeros_like(arr)
    for c in range(3):
        out_pm[:, :, c] = ndimage.map_coordinates(pm_rgb[:, :, c], coords, order=1, mode="constant", cval=0.0)
    out_pm[:, :, 3] = ndimage.map_coordinates(arr[:, :, 3], coords, order=1, mode="constant", cval=0.0)

    ra = out_pm[:, :, 3]
    out = np.zeros_like(arr)
    nz = ra > 2.0
    out[nz, :3] = np.clip(out_pm[nz, :3] / (ra[nz, None] / 255.0), 0.0, 255.0)
    out[:, :, 3] = np.clip(ra * wf["cup_mask"], 0.0, 255.0)
    out[out[:, :, 3] < 4.0, 3] = 0.0

    diff = rgb_pre_diffuse(out, alpha_thresh=195, iterations=8)
    low_a = (out[:, :, 3] > 0.0) & (out[:, :, 3] < 180.0)
    out[low_a, :3] = diff[low_a, :3]
    out[out[:, :, 3] == 0.0, :3] = diff[out[:, :, 3] == 0.0, :3]
    out = enforce_zero_spill(out, spill_mode)
    return np.clip(np.round(out), 0, 255).astype(np.uint8)


def paint_cup_rim(rgba_u8, wf, outline_rgb=(28, 21, 16), ink_px=13.5, ao_px=32.0, spill_mode="green"):
    out = rgba_u8.astype(np.float32).copy()
    a = out[:, :, 3]
    rd = wf["rim_dist"]
    vis = a > 12.0
    w_ao = quintic_smoothstep(ao_px, ink_px * 0.85, rd) * 0.24 * (a / 255.0)
    w_ink = quintic_smoothstep(ink_px, ink_px * 0.35, rd) * 0.90
    w_tot = np.clip(np.maximum(w_ao, w_ink), 0.0, 0.92)
    active = vis & (w_tot > 0.005)
    if np.any(active):
        col = np.array(outline_rgb, dtype=np.float32)
        wt = w_tot[active, None]
        out[active, :3] = out[active, :3] * (1.0 - wt) + col[None, :] * wt
    diff = rgb_pre_diffuse(out, alpha_thresh=195, iterations=6)
    out[a == 0.0, :3] = diff[a == 0.0, :3]
    out = enforce_zero_spill(out, spill_mode)
    return np.clip(np.round(out), 0, 255).astype(np.uint8)


# ───────────────────────── Barding Extraction & Gouache Injuries ─────────────────────────

def extract_mail_barding(bare_u8, mail_u8, region_mask_f, is_damaged=False):
    b_rgb = bare_u8[:, :, :3].astype(np.float32)
    m_rgb = mail_u8[:, :, :3].astype(np.float32)
    m_a = mail_u8[:, :, 3].astype(np.float32) / 255.0

    diff = np.linalg.norm(m_rgb - b_rgb, axis=2)
    b_warm = b_rgb[:, :, 0] - b_rgb[:, :, 2]
    m_warm = m_rgb[:, :, 0] - m_rgb[:, :, 2]
    warm_drop = b_warm - m_warm
    outside_bare = (bare_u8[:, :, 3] < 80) & (mail_u8[:, :, 3] > 120)

    raw = (
        (diff > (24.0 if is_damaged else 20.0))
        | ((warm_drop > 15.0) & (diff > 13.0))
        | outside_bare
    ) & (region_mask_f > 0.35) & (m_a > 0.25)

    if is_damaged:
        exposed_hide = (diff < 24.0) & (m_warm > 20.0) & (m_rgb[:, :, 0] > 46.0) & (b_warm > 20.0)
        raw = raw & (~exposed_hide)

    closed = erode_bool(dilate_bool(raw, radius=3), radius=2)
    ink_border = dilate_bool(closed, radius=4) & (np.mean(m_rgb, axis=2) < 62.0) & (m_a > 0.3)
    armor_b = (closed | ink_border) & (region_mask_f > 0.2) & (m_a > 0.15)
    if is_damaged:
        armor_b = armor_b & (~((diff < 18.0) & (m_warm > 18.0) & (m_rgb[:, :, 0] > 52.0)))

    mask_f = soft_mask(armor_b.astype(np.float32), blur_r=1.3) * region_mask_f
    mask_f = np.clip((mask_f - 0.12) / 0.72, 0.0, 1.0)
    out = apply_mask(mail_u8, mask_f)
    out = remove_small_components(out, min_area=1500, alpha_thresh=16)
    if is_damaged:
        a_bin = out[:, :, 3] > 120
        edge = a_bin & (~erode_bool(a_bin, radius=2))
        out[edge, 0] = (out[edge, 0].astype(np.float32) * 0.55 + 32 * 0.45).astype(np.uint8)
        out[edge, 1] = (out[edge, 1].astype(np.float32) * 0.55 + 25 * 0.45).astype(np.uint8)
        out[edge, 2] = (out[edge, 2].astype(np.float32) * 0.55 + 20 * 0.45).astype(np.uint8)
    return out


def tapered_slash_poly(pts, max_half_w):
    dense = []
    for i in range(len(pts) - 1):
        x0, y0 = pts[i]
        x1, y1 = pts[i + 1]
        steps = 12
        for s in range(steps):
            t = s / float(steps)
            dense.append((x0 + (x1 - x0) * t, y0 + (y1 - y0) * t))
    dense.append(pts[-1])
    n = len(dense)
    left_side, right_side = [], []
    for i, (x, y) in enumerate(dense):
        p_prev = dense[max(0, i - 1)]
        p_next = dense[min(n - 1, i + 1)]
        dx, dy = p_next[0] - p_prev[0], p_next[1] - p_prev[1]
        length = math.hypot(dx, dy) + 1e-6
        nx, ny = -dy / length, dx / length
        u = i / float(n - 1)
        hw = max_half_w * (math.sin(math.pi * u) ** 1.15)
        left_side.append((x + nx * hw, y + ny * hw))
        right_side.append((x - nx * hw, y - ny * hw))
    return left_side + list(reversed(right_side))


def paint_mount_injury_layer(front_u8, wounds, blood_style="crimson"):
    """Paint tapered gouache battle wounds clipped strictly inside mount front silhouette."""
    h, w, _ = front_u8.shape
    ov = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    draw = ImageDraw.Draw(ov)
    palettes = {
        "crimson": ((86, 20, 17, 165), (138, 27, 22, 232), (40, 11, 9, 245), (104, 21, 18, 195), (92, 18, 16, 200)),
        "ichor": ((36, 48, 22, 175), (72, 92, 34, 232), (24, 30, 14, 245), (56, 72, 26, 195), (48, 62, 22, 200)),
        "bone_crack": ((38, 30, 22, 185), (22, 16, 12, 240), (14, 10, 8, 250), (54, 44, 34, 175), (44, 36, 28, 170)),
        "hellfire": ((120, 32, 14, 185), (185, 62, 20, 235), (44, 12, 8, 248), (150, 44, 16, 200), (110, 28, 12, 195)),
        "spectral": ((18, 56, 72, 185), (48, 152, 182, 230), (10, 26, 36, 245), (32, 112, 138, 195), (24, 88, 112, 190)),
    }
    c_halo, c_mid, c_core, c_drip, c_drop = palettes.get(blood_style, palettes["crimson"])
    for wd in wounds:
        kind = wd["kind"]
        if kind == "slash":
            pts, wid = wd["pts"], wd["w"]
            draw.polygon(tapered_slash_poly(pts, wid * 1.15), fill=c_halo)
            draw.polygon(tapered_slash_poly(pts, wid * 0.72), fill=c_mid)
            draw.polygon(tapered_slash_poly(pts, max(2.2, wid * 0.30)), fill=c_core)
        elif kind == "drip":
            x0, y0, length, wid = wd["x"], wd["y"], wd["len"], wd["w"]
            pts = [(x0, y0), (x0 - wid * 0.35, y0 + length * 0.5), (x0 + wid * 0.15, y0 + length)]
            draw.polygon(tapered_slash_poly(pts, wid * 0.55), fill=c_drip)
            draw.ellipse([x0 - wid * 0.45, y0 + length - wid * 0.5, x0 + wid * 0.75, y0 + length + wid * 0.55], fill=c_drop)
        elif kind == "splatter":
            cx, cy, rx, ry = wd["x"], wd["y"], wd["rx"], wd["ry"]
            draw.ellipse([cx - rx, cy - ry, cx + rx, cy + ry], fill=c_halo)

    ov = ov.filter(ImageFilter.GaussianBlur(radius=1.0))
    ov_arr = np.array(ov, dtype=np.float32)
    inside = erode_bool(front_u8[:, :, 3] > 180, radius=5).astype(np.float32)
    inside = soft_mask(inside, blur_r=1.5)
    ov_arr[:, :, 3] *= inside
    ov_arr[ov_arr[:, :, 3] < 8.0, 3] = 0.0
    if blood_style != "ichor":
        ov_arr[:, :, 1] = np.minimum(ov_arr[:, :, 1], np.maximum(ov_arr[:, :, 0], ov_arr[:, :, 2]))
    return np.clip(np.round(ov_arr), 0, 255).astype(np.uint8)


# ───────────────────────── Coordinate Mapping: Master -> BB World Quad ─────────────────────────

# v4 retired legacy 2D mesh head stretching: all 8 families now use genuinely repainted
# 1024x1024 three-quarter dual-eye masters downsampled cleanly in a single premultiplied pass.
HEAD_FITS = {}


def head_projection(fit, width, height, left, top, dx, dy, horn=False):
    """Map supersampled brush coordinates back to the shared master rig."""
    px, py, ratio, neck, cheek, jaw, chest = fit
    # Align mesh knots to master space, independent of per-layer cropping.
    def knots(start, step, size):
        grid = np.arange(-128, 1201, 16)
        return np.unique(np.clip(np.rint((grid - start) / step), 0, size).astype(int)).tolist()

    xs, ys = knots(left, dx, width), knots(top, dy, height)
    x, y = np.meshgrid(left + np.asarray(xs) * dx, top + np.asarray(ys) * dy)
    # Blend the neck into the shoulder over a broad arc. Keep the projecting
    # muzzle independent of the shorter chest transition to preserve nostrils.
    muzzle = quintic_smoothstep(729, 856, x)
    bridge = quintic_smoothstep(chest, jaw - 142, y)
    k = quintic_smoothstep(neck, cheek, x) * (1.0 - 1.0 / ratio)
    kx = k * (bridge + (1 - bridge) * muzzle)
    ky = k * (bridge + (1 - bridge) * muzzle * 0.42)
    uv = np.stack([x + (px - x) * kx, y + (py - y) * ky], axis=-1)
    if horn:
        # Steepen only the horn tip, leaving the common brow and bridle untouched.
        uv[:, :, 0] += 24 * quintic_smoothstep(875, 978, x) * quintic_smoothstep(225, 98, y)
    mesh = []
    for j, (y0, y1) in enumerate(zip(ys, ys[1:])):
        for i, (x0, x1) in enumerate(zip(xs, xs[1:])):
            quad = uv[j:j+2, i:i+2][[0, 1, 1, 0], [0, 0, 1, 1]]
            mesh.append(((x0, y0, x1, y1), tuple(quad.ravel())))
    return mesh


def master_to_bb_sprite(rgba_src, anchor_m, anchor_bb, scale_x, scale_y=None, canvas_wh=(144, 142), is_decal=False, spill_mode="green", core_alpha_boost=False, max_edge_luma=158.0, head_family=None):
    if scale_y is None:
        scale_y = scale_x
    a = rgba_src[:, :, 3]
    ys, xs = np.where(a > 6)
    if len(xs) == 0:
        raise ValueError("Empty sprite mask!")

    mx0 = max(0, int(xs.min()) - 8)
    mx1 = min(rgba_src.shape[1], int(xs.max()) + 9)
    my0 = max(0, int(ys.min()) - 8)
    my1 = min(rgba_src.shape[0], int(ys.max()) + 9)
    fit = HEAD_FITS.get("horse" if head_family == "unicorn" else head_family)
    if fit:
        # Include crown, horn and muzzle overscan before the final alpha crop.
        mx0 = min(mx0, 480)
        mx1 = max(mx1, 1080)
        my0 = min(my0, -32)
        my1 = max(my1, 720)

    x0 = int(math.floor(anchor_bb[0] + (mx0 - anchor_m[0]) * scale_x))
    x1 = int(math.ceil(anchor_bb[0] + (mx1 - anchor_m[0]) * scale_x))
    y1 = int(math.ceil(anchor_bb[1] - (my0 - anchor_m[1]) * scale_y))
    y0 = int(math.floor(anchor_bb[1] - (my1 - anchor_m[1]) * scale_y))
    tw = max(2, x1 - x0)
    th = max(2, y1 - y0)

    src_mx0 = anchor_m[0] + (x0 - anchor_bb[0]) / scale_x
    src_my0 = anchor_m[1] - (y1 - anchor_bb[1]) / scale_y

    arr = rgba_src.astype(np.float32)
    af = arr[:, :, 3:4] / 255.0
    pm = np.concatenate([arr[:, :, :3] * af, arr[:, :, 3:4]], axis=2)
    pm_im = Image.fromarray(np.clip(pm, 0, 255).astype(np.uint8), "RGBA")

    sup_w, sup_h = tw * 4, th * 4
    dx, dy = 1.0 / (scale_x * 4.0), 1.0 / (scale_y * 4.0)
    if fit:
        mesh = head_projection(fit, sup_w, sup_h, src_mx0, src_my0, dx, dy, horn=head_family == "unicorn")
        sup_pm = pm_im.transform((sup_w, sup_h), Image.Transform.MESH, mesh, Image.Resampling.BILINEAR)
    else:
        sup_pm = pm_im.transform((sup_w, sup_h), Image.Transform.AFFINE,
                                 (dx, 0.0, src_mx0, 0.0, dy, src_my0), Image.Resampling.BILINEAR)
    final_pm = np.array(sup_pm.resize((tw, th), Image.Resampling.LANCZOS), dtype=np.float32)

    ra = final_pm[:, :, 3]
    out = np.zeros_like(final_pm)
    nz = ra > 2.0
    out[nz, :3] = np.clip(final_pm[nz, :3] / (ra[nz, None] / 255.0), 0.0, 255.0)
    out[:, :, 3] = np.where(ra < 4.0, 0.0, ra)

    if core_alpha_boost:
        core = out[:, :, 3] >= 195.0
        out[core, 3] = np.clip(out[core, 3] * 1.04, 245.0, 255.0)

    diff = rgb_pre_diffuse(out, alpha_thresh=195, iterations=12)
    low_a = (out[:, :, 3] > 0) & (out[:, :, 3] < 140.0)
    out[low_a, :3] = diff[low_a, :3]
    mid_a = (out[:, :, 3] >= 140.0) & (out[:, :, 3] < 225.0)
    if np.any(mid_a):
        bt = ((225.0 - out[mid_a, 3]) / 85.0) * 0.65
        out[mid_a, :3] = out[mid_a, :3] * (1.0 - bt[:, None]) + diff[mid_a, :3] * bt[:, None]
    y_luma = 0.299 * out[:, :, 0] + 0.587 * out[:, :, 1] + 0.114 * out[:, :, 2]
    bright_edge = (out[:, :, 3] > 0) & (out[:, :, 3] < 225) & (y_luma > max_edge_luma)
    out[bright_edge, :3] = diff[bright_edge, :3]
    y_luma2 = 0.299 * out[:, :, 0] + 0.587 * out[:, :, 1] + 0.114 * out[:, :, 2]
    still_bright = (out[:, :, 3] > 0) & (out[:, :, 3] < 225) & (y_luma2 > max_edge_luma + 4.0)
    if np.any(still_bright):
        scale_down = max_edge_luma / np.maximum(1.0, y_luma2[still_bright])
        out[still_bright, :3] *= scale_down[:, None]
    out[out[:, :, 3] == 0, :3] = diff[out[:, :, 3] == 0, :3]
    out = enforce_zero_spill(out, spill_mode)
    out_u8 = np.clip(np.round(out), 0, 255).astype(np.uint8)

    ay, ax = np.where(out_u8[:, :, 3] > 0)
    tx0, tx1 = int(ax.min()), int(ax.max()) + 1
    ty0, ty1 = int(ay.min()), int(ay.max()) + 1
    out_u8 = out_u8[ty0:ty1, tx0:tx1]
    nx0 = x0 + tx0
    nx1 = x0 + tx1
    ny1 = y1 - ty0
    ny0 = y1 - ty1

    return {
        "rgba": out_u8,
        "xy": (float(nx0), float(nx1), float(ny0), float(ny1)),
        "canvas": canvas_wh,
        "is_decal": is_decal,
        "spill_mode": spill_mode,
    }


def check_edge_metrics(name, rgba_u8, spill_mode="green"):
    r = rgba_u8[:, :, 0].astype(np.float32)
    g = rgba_u8[:, :, 1].astype(np.float32)
    b = rgba_u8[:, :, 2].astype(np.float32)
    a = rgba_u8[:, :, 3]
    vis = a > 0
    edge = (a > 0) & (a < 220)
    if spill_mode == "green":
        sp_map = np.maximum(0.0, g - np.maximum(r, b))
    elif spill_mode == "magenta":
        sp_map = np.maximum(0.0, np.minimum(r, b) - g)
    else:
        sp_map = np.zeros_like(r)
    spill_all = float(np.max(sp_map[vis])) if np.any(vis) else 0.0
    spill_edge = float(np.max(sp_map[edge])) if np.any(edge) else 0.0
    luma = 0.299 * r + 0.587 * g + 0.114 * b
    white_edge_px = int(np.sum(edge & (luma > 180.0)))
    core_alpha = float(np.median(a[a >= 128])) if np.any(a >= 128) else 0.0
    mean_y = float(np.mean(luma[a > 128])) if np.any(a > 128) else 0.0
    return {
        "name": name,
        "mode": spill_mode,
        "size": (int(rgba_u8.shape[1]), int(rgba_u8.shape[0])),
        "allSpill": round(spill_all, 3),
        "edgeSpill": round(spill_edge, 3),
        "whiteEdgePx": white_edge_px,
        "coreAlpha": round(core_alpha, 1),
        "meanY": round(mean_y, 1),
    }


# ───────────────────────── Binary .brush v17 Writer & Strict Verifier ─────────────────────────

def sdbm64(s):
    h = 0
    for c in s.encode("ascii"):
        h = (c + (h << 6) + (h << 16) - h) & 0xFFFFFFFFFFFFFFFF
    return h


def pack_atlas_and_write_brush(sprites_dict, atlas_path, brush_path, img_ref):
    pad = 6
    order = sorted(sprites_dict.keys(), key=lambda k: (-sprites_dict[k]["rgba"].shape[0], k))
    aw, ah = 512, 512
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
        assert aw <= 2048 and ah <= 2048, f"Atlas exceeded 2048x2048 ({aw}x{ah}) for {brush_path}!"

    atlas_upright = np.zeros((ah, aw, 4), dtype=np.uint8)
    for name, (px, py, sw, sh) in placements.items():
        spr = sprites_dict[name]["rgba"]
        atlas_upright[py:py + sh, px:px + sw] = spr
        for gpad in (1, 2):
            if py - gpad >= 0:
                atlas_upright[py - gpad, px:px + sw, :3] = spr[0, :, :3]
            if py + sh - 1 + gpad < ah:
                atlas_upright[py + sh - 1 + gpad, px:px + sw, :3] = spr[-1, :, :3]
            if px - gpad >= 0:
                atlas_upright[py:py + sh, px - gpad, :3] = spr[:, 0, :3]
            if px + sw - 1 + gpad < aw:
                atlas_upright[py:py + sh, px + sw - 1 + gpad, :3] = spr[:, -1, :3]

    atlas_gl = ImageOps.flip(Image.fromarray(atlas_upright, "RGBA"))
    atlas_gl.save(atlas_path, "PNG", optimize=True)

    buf = bytearray()
    buf += struct.pack("<IH", 0xBAADFAAD, 17)
    img_b = img_ref.encode("ascii")
    buf += struct.pack("<H", len(img_b)) + img_b
    buf += struct.pack("<HH", aw, ah)
    buf += struct.pack("<BBBB", 1, 0, 1, 1)
    buf += struct.pack("<III", 1, 1, len(order))
    buf += struct.pack("<HI", 0, 1000)

    for name in sorted(sprites_dict.keys()):
        sp = sprites_dict[name]
        px, py, sw, sh = placements[name]
        x0, x1, y0, y1 = sp["xy"]
        cw, ch = sp["canvas"]
        spr = sp["rgba"]

        gl_y0 = ah - (py + sh)
        gl_y1 = ah - py
        u0 = px / float(aw)
        u1 = (px + sw) / float(aw)
        v0 = gl_y0 / float(ah)
        v1 = gl_y1 / float(ah)

        opaque = spr[:, :, 3] > 20
        if np.any(opaque):
            mr = int(np.mean(spr[opaque, 0]))
            mg = int(np.mean(spr[opaque, 1]))
            mb = int(np.mean(spr[opaque, 2]))
            ma = int(np.mean(spr[opaque, 3]))
        else:
            mr, mg, mb, ma = 90, 75, 65, 255

        mid = bytearray(39)
        if sp["is_decal"]:
            struct.pack_into("<hhBB", mid, 0, 0, 20, 2, 100)
        else:
            struct.pack_into("<hhBB", mid, 0, 0, 35, 0, 100)
        mid[29] = mr
        mid[30] = mg
        mid[31] = mb
        mid[32] = ma
        struct.pack_into("<fH", mid, 33, 2.0, 1)

        nb = name.encode("ascii")
        fb = (name + ".png").encode("ascii")
        buf += struct.pack("<Q", sdbm64(name))
        buf += struct.pack("<H", len(nb)) + nb
        buf += struct.pack("<Q", 0xBF795EF4D3FE85C5)
        buf += struct.pack("<ii", cw, ch)
        buf += mid
        buf += struct.pack("<H", len(fb)) + fb
        buf += struct.pack("<ffffffff", u0, u1, v0, v1, x0, x1, y0, y1)
        buf += b"\x00\x00\x00"

    with open(brush_path, "wb") as f:
        f.write(buf)

    return (aw, ah), placements, len(buf)


def parse_brush_verify(brush_bytes, check_uv_overlap=True):
    pos = 0
    magic, ver = struct.unpack_from("<IH", brush_bytes, pos); pos += 6
    assert magic == 0xBAADFAAD and ver == 17, f"Invalid header: {hex(magic)} v{ver}"
    sl = struct.unpack_from("<H", brush_bytes, pos)[0]; pos += 2
    img = brush_bytes[pos:pos + sl].decode("ascii"); pos += sl
    aw, ah = struct.unpack_from("<HH", brush_bytes, pos); pos += 4
    pos += 4  # flags
    u1, u2, n = struct.unpack_from("<III", brush_bytes, pos); pos += 12
    pos += 6  # cat
    out = {}
    rects = []
    for _ in range(n):
        h64 = struct.unpack_from("<Q", brush_bytes, pos)[0]; pos += 8
        nl = struct.unpack_from("<H", brush_bytes, pos)[0]; pos += 2
        name = brush_bytes[pos:pos + nl].decode("ascii"); pos += nl
        assert h64 == sdbm64(name), f"SDBM64 hash mismatch for {name}"
        pos += 8  # h2
        sw, sh = struct.unpack_from("<ii", brush_bytes, pos); pos += 8
        mid = brush_bytes[pos:pos + 39]; pos += 39
        num_frames = struct.unpack_from("<H", mid, 37)[0]
        assert num_frames >= 1, f"Invalid num_frames={num_frames} for {name}"
        uv_xy = None
        fname = ""
        for fi in range(num_frames):
            fnl = struct.unpack_from("<H", brush_bytes, pos)[0]; pos += 2
            fn_cur = brush_bytes[pos:pos + fnl].decode("ascii"); pos += fnl
            uv_xy_cur = struct.unpack_from("<ffffffff", brush_bytes, pos); pos += 32
            if fi == 0:
                fname = fn_cur
                uv_xy = uv_xy_cur
        tail = brush_bytes[pos:pos + 3]; pos += 3
        if num_frames == 1:
            assert tail == b"\x00\x00\x00", f"Bad tail for {name}"
        u0, u1_v, v0, v1_v = uv_xy[:4]
        assert 0.0 <= u0 < u1_v <= 1.0 and 0.0 <= v0 < v1_v <= 1.0, f"UV out of bounds for {name}: {uv_xy[:4]}"
        rects.append((name, u0 * aw, u1_v * aw, v0 * ah, v1_v * ah))
        ox_m, oy_m, f1, f2 = struct.unpack_from("<hhBB", mid, 0)
        out[name] = {
            "img": img, "aw": aw, "ah": ah, "sw": sw, "sh": sh,
            "ox_m": ox_m, "oy_m": oy_m, "f1": f1,
            "uv": uv_xy[:4], "xy": uv_xy[4:], "fname": fname,
        }
    assert pos == len(brush_bytes), f"Strict EOF failed: pos={pos} != len={len(brush_bytes)}"
    # Verify 0 UV rect overlap for custom packed brushes
    if check_uv_overlap:
        for i in range(len(rects)):
            n1, ax0, ax1, ay0, ay1 = rects[i]
            for j in range(i + 1, len(rects)):
                n2, bx0, bx1, by0, by1 = rects[j]
                if ax0 < bx1 - 0.1 and ax1 > bx0 + 0.1 and ay0 < by1 - 0.1 and ay1 > by0 + 0.1:
                    raise AssertionError(f"UV overlap between {n1} and {n2}!")
    return img, (aw, ah), out


def crop_from_gl_atlas(atlas_gl, sp):
    aw, ah = atlas_gl.size
    u0, u1, v0, v1 = sp["uv"]
    px0 = int(round(u0 * aw))
    px1 = int(round(u1 * aw))
    py0 = int(round(v0 * ah))
    py1 = int(round(v1 * ah))
    return ImageOps.flip(atlas_gl.crop((px0, py0, px1, py1)))


def paste_bb_sprite(canvas, cx, cy, atlas_gl, sp, ox=0, oy=0, flip=False, scale=1.0, tint=None, alpha_mult=1.0):
    spr = crop_from_gl_atlas(atlas_gl, sp)
    x0, x1, y0, y1 = sp["xy"]
    w = max(1, int(round((x1 - x0) * scale)))
    h = max(1, int(round((y1 - y0) * scale)))
    if spr.size != (w, h):
        spr = spr.resize((w, h), Image.Resampling.LANCZOS)
    if flip:
        spr = ImageOps.mirror(spr)
        nx0 = -x1 * scale + ox
    else:
        nx0 = x0 * scale + ox
    ny1 = y1 * scale + oy
    if tint is not None or alpha_mult < 0.999:
        arr = np.array(spr, dtype=np.float32)
        if tint is not None:
            arr[:, :, 0] *= tint[0] / 255.0
            arr[:, :, 1] *= tint[1] / 255.0
            arr[:, :, 2] *= tint[2] / 255.0
        arr[:, :, 3] *= alpha_mult
        spr = Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8), "RGBA")
    px = int(round(cx + nx0))
    py = int(round(cy - ny1))
    cw, ch = canvas.size
    sx0 = max(0, -px)
    sy0 = max(0, -py)
    sx1 = min(spr.width, cw - px)
    sy1 = min(spr.height, ch - py)
    if sx1 > sx0 and sy1 > sy0:
        canvas.alpha_composite(spr.crop((sx0, sy0, sx1, sy1)), (px + sx0, py + sy0))


def measure_socket_pedestal():
    with zipfile.ZipFile(DATA_001, "r") as z:
        _, _, b0 = parse_brush_verify(z.read("brushes/entity_0.brush"), check_uv_overlap=False)
        sp = b0["bust_base_player"]
        with z.open("gfx/entity_0.png") as f:
            atl = Image.open(f).convert("RGBA")
    crop = crop_from_gl_atlas(atl, sp)
    arr = np.array(crop)
    x0, x1, y0, y1 = sp["xy"]
    ys, xs = np.where(arr[:, :, 3] > 60)

    cols = []
    for px in range(arr.shape[1]):
        cy = np.where(arr[:, px, 3] > 80)[0]
        if len(cy) > 0:
            cols.append((x0 + px + 0.5, y1 - cy.max() - 0.5, y1 - cy.min() - 0.5))
    cols = np.array(cols, dtype=np.float64)
    A = (cols[:, 0].max() - cols[:, 0].min()) * 0.5
    cx = (cols[:, 0].min() + cols[:, 0].max()) * 0.5
    m = np.abs(cols[:, 0] - cx) <= 0.92 * A
    sq = np.sqrt(np.clip(1.0 - ((cols[m, 0] - cx) / A) ** 2, 0.0, 1.0))
    Y_ends, dY = np.linalg.lstsq(np.column_stack([np.ones_like(sq), -sq]), cols[m, 1], rcond=None)[0]
    return {
        "xy": sp["xy"],
        "ox_m": sp["ox_m"],
        "oy_m": sp["oy_m"],
        "opaque_x": (float(x0 + xs.min()), float(x0 + xs.max())),
        "opaque_y": (float(y1 - ys.max()), float(y1 - ys.min())),
        "opaque_w": float(xs.max() - xs.min() + 1),
        "cx": float(cx),
        "A": float(A),
        "Y_ends": float(Y_ends),
        "dY": float(dY),
        "sp": sp,
        "atlas": atl,
    }


def audit_pedestal_fit(label, atlas_map, parsed_map, brush_names, sock, cup, verbose=True, allow_overhang=False):
    W_c, H_c = 260, 260
    cx_p, cy_p = 130, 130
    c_sock = Image.new("RGBA", (W_c, H_c), (0, 0, 0, 0))
    paste_bb_sprite(c_sock, cx_p, cy_p, sock["atlas"], sock["sp"], ox=0, oy=cup["socket_oy"], scale=cup["socket_scale"])
    a_sock = np.array(c_sock)[:, :, 3] > 80

    c_mnt = Image.new("RGBA", (W_c, H_c), (0, 0, 0, 0))
    for bn in brush_names:
        paste_bb_sprite(c_mnt, cx_p, cy_p, atlas_map[bn], parsed_map[bn])
    a_mnt = np.array(c_mnt)[:, :, 3] > 60

    s_ys_all, s_xs_all = np.where(a_sock)
    sock_cx_px = 0.5 * (s_xs_all.min() + s_xs_all.max())
    half_span = int(math.floor(0.85 * cup["A_cup"]))
    x_lo = int(round(sock_cx_px)) - half_span
    x_hi = int(round(sock_cx_px)) + half_span
    rim_bands = []
    xs_prof, ys_prof = [], []
    missing_cols = 0
    for px in range(x_lo, x_hi + 1):
        s_ys = np.where(a_sock[:, px])[0]
        m_ys = np.where(a_mnt[:, px])[0]
        if len(s_ys) == 0 or len(m_ys) == 0:
            missing_cols += 1
            continue
        sy_bot = cy_p - s_ys.max()
        my_bot = cy_p - m_ys.max()
        rim_bands.append(float(my_bot - sy_bot))
        xs_prof.append(float(px - cx_p))
        ys_prof.append(float(my_bot))

    y_left = float(np.mean(ys_prof[:3]))
    y_right = float(np.mean(ys_prof[-3:]))
    dy_ends = abs(y_left - y_right)
    span_x = float(xs_prof[-1] - xs_prof[0])
    tilt_deg = math.degrees(math.atan2(y_right - y_left, max(1.0, span_x)))
    rim_std = float(np.std(rim_bands))
    rim_mean = float(np.mean(rim_bands))

    y_cup_top_px = int(math.ceil(cy_p - cup["Y_ends_c"])) + (10 if allow_overhang else 0)
    _, xs_torso_low = np.where(a_mnt[y_cup_top_px:, :])
    x_torso_max = float(xs_torso_low.max() - cx_p) if len(xs_torso_low) > 0 else -999.0
    right_cup_lim = cup["cx_s"] + cup["A_cup"]

    if verbose:
        print(
            f"  {label:28s} | yL={y_left:+5.1f} yR={y_right:+5.1f} |dy|={dy_ends:.2f}px tilt={tilt_deg:+.2f}deg | "
            f"rim={rim_mean:.1f}±{rim_std:.2f}px (miss={missing_cols}) | cupTorso={x_torso_max:+.1f} <= {right_cup_lim:+.1f}"
        )
    assert dy_ends <= 1.0, f"{label}: |yL - yR| = {dy_ends:.2f} > 1.0 px!"
    assert abs(tilt_deg) <= 0.8, f"{label}: |tilt_deg| = {abs(tilt_deg):.2f} > 0.8 deg!"
    assert rim_std <= 1.2, f"{label}: rim_std = {rim_std:.2f} > 1.2 px!"
    assert missing_cols == 0, f"{label}: missing base coverage in {missing_cols} columns!"
    assert x_torso_max <= right_cup_lim + 0.5, f"{label}: lower-torso xMax={x_torso_max:.1f} exceeds +A_cup ({right_cup_lim:.1f})!"
    return {
        "label": label, "dy_ends": dy_ends, "tilt_deg": tilt_deg,
        "rim_mean": rim_mean, "rim_std": rim_std, "x_torso_max": x_torso_max, "right_cup_lim": right_cup_lim,
    }
