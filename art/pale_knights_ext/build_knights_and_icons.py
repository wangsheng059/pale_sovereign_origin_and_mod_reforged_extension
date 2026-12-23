"""
Build brushes/pale_knights_ext.brush (Headless Rider & Necropolis Knight busts, injured & corpse),
all 8 new knight/serpent skill/status/background/armor UI icons, update pale_cavalry_icons.brush
with pale_mount_serpent_bite, and render a full visual alignment & dual-BG review sheet.
"""

import io
import math
import os
import sys
import zipfile
from collections import deque
import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont, ImageOps

ROOT = r"d:\Battle Brothers V1.5.2.3"
sys.path.insert(0, os.path.join(ROOT, r"mod_src\art\cavalry_p3"))
sys.path.insert(0, os.path.join(ROOT, r"mod_src\art\cavalry_p3_icons"))

import p3_core as C
import build_p3_phase2 as IC

EXT_DIR = os.path.join(ROOT, r"mod_src\art\pale_knights_ext")
MOD_ROOT = os.path.join(ROOT, r"mod_src\integration\pale_sovereign")
GFX_DIR = os.path.join(MOD_ROOT, "gfx")
BRUSH_DIR = os.path.join(MOD_ROOT, "brushes")
ICON_MASTERS = os.path.join(ROOT, r"mod_src\art\cavalry_p3_icons\masters")


def key_chroma_magenta(img: Image.Image, glow_mode: bool = False) -> np.ndarray:
    """Global flood+interior magenta (#FF00FF) chroma-keyer preserving vivid emerald/cyan flames & venom."""
    arr = np.array(img.convert("RGBA"), dtype=np.float32)
    h, w, _ = arr.shape
    r, g, b = arr[:, :, 0], arr[:, :, 1], arr[:, :, 2]

    mn_rb = np.minimum(r, b)
    m_excess = mn_rb - g
    hue, sat, val = C.rgb_to_hsv_np(arr[:, :, :3])

    if glow_mode:
        # Smooth analytical alpha for soft glowing flame edges over magenta
        alpha = np.clip((1.0 - (m_excess - 12.0) / 145.0) * 255.0, 0.0, 255.0)
        bg_hard = (m_excess > 145.0) & (g < 85.0) & (hue >= 275.0) & (hue <= 330.0)
        alpha[bg_hard] = 0.0
        alpha[alpha < 10.0] = 0.0
        alpha[alpha > 246.0] = 255.0
    else:
        lo, hi = 16.0, 62.0
        alpha = np.clip((hi - m_excess) / (hi - lo), 0.0, 1.0) * 255.0
        hsv_mag = (hue >= 272.0) & (hue <= 332.0) & (sat > 0.30) & (val > 0.20) & (m_excess > 16.0)
        alpha[hsv_mag] = 0.0
        alpha[alpha < 10.0] = 0.0
        alpha[alpha > 246.0] = 255.0

    # Despill magenta (suppress purple R+B excess over G cleanly)
    r_d = r.copy()
    b_d = b.copy()
    spill = (mn_rb > g) & ((hue >= 255.0) | (hue <= 350.0)) & (sat > 0.12)
    if np.any(spill):
        # Clamp whichever of R/B causes magenta tint (keep cyan/blue intact!)
        r_d[spill] = np.minimum(r_d[spill], g[spill])
        pure_mag_edge = spill & (alpha < 235.0)
        b_d[pure_mag_edge] = np.minimum(b_d[pure_mag_edge], g[pure_mag_edge] * 1.12 + 8.0)

    out = np.stack([r_d, g, b_d, alpha], axis=2)
    diff = C.rgb_pre_diffuse(out, alpha_thresh=210, iterations=14)
    semi = (alpha > 0) & (alpha < 225)
    bt = np.clip((225.0 - alpha) / 225.0, 0.0, 1.0)
    out[semi, :3] = out[semi, :3] * (1.0 - bt[semi, None]) + diff[semi, :3] * bt[semi, None]
    out[alpha == 0, :3] = diff[alpha == 0, :3]
    out[:, :, :3] = C.bilateral_approx_rgb(out[:, :, :3], spatial_radius=1, range_sigma=18.0, strength=0.22)
    return np.clip(out, 0, 255).astype(np.uint8)


def fit_to_slot(rgba_u8: np.ndarray, slot_wh: tuple[int, int], target_ink_wh: tuple[int, int],
                align_x="center", align_y="bottom", pad_bottom=0, pad_top=0, shift_xy=(0, 0),
                spill_mode="green", max_edge_luma=155.0) -> np.ndarray:
    """Tightly crop rgba_u8, premultiplied-Lanczos resize to target_ink_wh, and place inside slot_wh."""
    sw, sh = slot_wh
    a = rgba_u8[:, :, 3]
    ys, xs = np.where(a >= 24)
    y0, y1 = max(0, int(ys.min()) - 2), min(rgba_u8.shape[0], int(ys.max()) + 3)
    x0, x1 = max(0, int(xs.min()) - 2), min(rgba_u8.shape[1], int(xs.max()) + 3)
    crop = rgba_u8[y0:y1, x0:x1].copy()
    ch, cw = crop.shape[:2]

    scale = min(target_ink_wh[0] / float(cw), target_ink_wh[1] / float(ch))
    tw = max(2, int(round(cw * scale)))
    th = max(2, int(round(ch * scale)))
    resized = IC.premultiplied_lanczos_resize(crop.astype(np.float32), (tw, th))

    canvas = np.zeros((sh, sw, 4), dtype=np.uint8)
    if align_x == "center":
        ox = (sw - tw) // 2 + shift_xy[0]
    elif align_x == "left":
        ox = shift_xy[0]
    else:
        ox = sw - tw + shift_xy[0]

    if align_y == "bottom":
        oy = sh - th - pad_bottom + shift_xy[1]
    elif align_y == "top":
        oy = pad_top + shift_xy[1]
    else:
        oy = (sh - th) // 2 + shift_xy[1]

    dx0, dy0 = max(0, ox), max(0, oy)
    sx0, sy0 = max(0, -ox), max(0, -oy)
    cw_c = min(tw - sx0, sw - dx0)
    ch_c = min(th - sy0, sh - dy0)
    canvas[dy0 : dy0 + ch_c, dx0 : dx0 + cw_c] = resized[sy0 : sy0 + ch_c, sx0 : sx0 + cw_c]

    out = canvas.astype(np.float32)
    diff = C.rgb_pre_diffuse(out, alpha_thresh=185, iterations=10)
    low_a = (out[:, :, 3] > 0) & (out[:, :, 3] < 160)
    out[low_a, :3] = diff[low_a, :3]
    y_luma = 0.299 * out[:, :, 0] + 0.587 * out[:, :, 1] + 0.114 * out[:, :, 2]
    bright_edge = (out[:, :, 3] > 0) & (out[:, :, 3] < 220) & (y_luma > max_edge_luma)
    if np.any(bright_edge):
        sc_d = max_edge_luma / np.maximum(1.0, y_luma[bright_edge])
        out[bright_edge, :3] *= sc_d[:, None]
    out[out[:, :, 3] == 0, :3] = diff[out[:, :, 3] == 0, :3]
    out = C.enforce_zero_spill(out, spill_mode)
    return np.clip(np.round(out), 0, 255).astype(np.uint8)


def paint_bust_injury_overlay(body_rgba: np.ndarray, body_xy: tuple, style="ichor") -> np.ndarray:
    """Paint crisp 72x58 xy=(-36,36,-48,10) injured overlay clipped strictly inside body_rgba."""
    # Map body_rgba from body_xy into injured canvas (72x58, xy=(-36,36,-48,10))
    bx0, bx1, by0, by1 = [int(round(v)) for v in body_xy]
    ix0, ix1, iy0, iy1 = -36, 36, -48, 10
    iw, ih = ix1 - ix0, iy1 - iy0  # 72, 58

    mask = np.zeros((ih, iw), dtype=bool)
    for py in range(ih):
        wy = iy1 - py - 0.5
        by = int(math.floor(by1 - wy))
        if not (0 <= by < body_rgba.shape[0]):
            continue
        for px in range(iw):
            wx = ix0 + px + 0.5
            bx = int(math.floor(wx - bx0))
            if 0 <= bx < body_rgba.shape[1] and body_rgba[by, bx, 3] > 180:
                mask[py, px] = True

    mask_in = C.erode_bool(mask, radius=2)
    ov = Image.new("RGBA", (iw * 4, ih * 4), (0, 0, 0, 0))
    d = ImageDraw.Draw(ov)
    if style == "ichor":
        c_halo, c_mid, c_core = (62, 22, 18, 195), (108, 24, 20, 235), (34, 12, 10, 248)
    else:
        c_halo, c_mid, c_core = (48, 38, 28, 195), (26, 20, 16, 238), (12, 9, 7, 250)

    slashes = [
        ([(88, 72), (144, 118), (192, 148)], 11),
        ([(112, 134), (160, 168), (200, 182)], 8),
        ([(148, 66), (176, 98)], 7),
    ]
    for pts, w in slashes:
        d.polygon(C.tapered_slash_poly(pts, w * 1.15), fill=c_halo)
        d.polygon(C.tapered_slash_poly(pts, w * 0.72), fill=c_mid)
        d.polygon(C.tapered_slash_poly(pts, max(2.0, w * 0.32)), fill=c_core)

    ov_sm = np.array(ov.resize((iw, ih), Image.Resampling.LANCZOS), dtype=np.float32)
    ov_sm[:, :, 3] *= mask_in.astype(np.float32)
    ov_sm[ov_sm[:, :, 3] < 10.0, 3] = 0.0
    ov_sm = C.enforce_zero_spill(ov_sm, "green")
    return np.clip(np.round(ov_sm), 0, 255).astype(np.uint8)


def build_knight_brushes():
    print("1) Building Headless Rider & Necropolis Knight sprites -> brushes/pale_knights_ext.brush...")
    # A) Headless Rider body + dead corpse (from 2-panel horizontal green-screen master)
    hr_sheet = Image.open(os.path.join(EXT_DIR, "master_headless_rider_body_and_dead.png")).convert("RGBA")
    hw, hh = hr_sheet.size
    hr_body_raw = hr_sheet.crop((0, 0, hw // 2, hh))
    hr_dead_raw = hr_sheet.crop((hw // 2, 0, hw, hh))

    # Save temp crops to chroma_key_master (actually key directly with preserve_green_hue=False?
    # Note: zombie skin is grey-green #828c7b — preserve interior subtle green while stripping pure neon green!)
    hr_body_key = IC.key_chroma_green(hr_body_raw, glow_mode=False, preserve_interior_green=True)
    hr_body_key = C.remove_small_components(np.clip(np.round(hr_body_key), 0, 255).astype(np.uint8), min_area=600)
    hr_dead_key = IC.key_chroma_green(hr_dead_raw, glow_mode=False, preserve_interior_green=True)
    hr_dead_key = C.remove_small_components(np.clip(np.round(hr_dead_key), 0, 255).astype(np.uint8), min_area=600)

    # T3 Zombie standard body slot: 82x58, xy=(-41, 41, -49, 9)
    hr_body = fit_to_slot(
        hr_body_key, slot_wh=(82, 58), target_ink_wh=(78, 56),
        align_x="center", align_y="bottom", pad_bottom=1, spill_mode="none",
    )
    hr_body_inj = paint_bust_injury_overlay(hr_body, (-41.0, 41.0, -49.0, 9.0), style="ichor")

    # T3 Zombie standard dead corpse slot: 131x110, xy=(-65, 66, -57, 53)
    hr_dead = fit_to_slot(
        hr_dead_key, slot_wh=(131, 110), target_ink_wh=(122, 96),
        align_x="center", align_y="center", spill_mode="none",
    )

    # B) Headless Rider neck-flame ("head" slot, 54x68, xy=(-23, 31, -20, 48))
    # Key cleanly from pure magenta (#FF00FF), crop closely around collar + flame,
    # tilt collar slightly CCW (+8 deg) so collar sits level on horizontal shoulders,
    # and position collar at bottom of head slot (y=-14..+4) with emerald soulfire rising to y=+45!
    hr_flame_im = Image.open(os.path.join(EXT_DIR, "master_headless_rider_flame.png")).convert("RGBA")
    hr_flame_key = key_chroma_magenta(hr_flame_im, glow_mode=False)
    hr_flame_key = C.remove_small_components(hr_flame_key, min_area=200)
    # Trim collar's lowest dangling breastplate bib slightly below y=780 so it hugs neck collar cleanly over armor!
    ys_f, xs_f = np.where(hr_flame_key[:, :, 3] > 24)
    f_h = ys_f.max() - ys_f.min()
    # Keep full flame + spiked gorget rim; rotate +6 deg CCW to level the gorget cleanly on shoulders
    rot_f = Image.fromarray(hr_flame_key, "RGBA").rotate(6.0, resample=Image.Resampling.BICUBIC, expand=False)
    hr_flame_arr = np.array(rot_f, dtype=np.uint8)
    # Softly fade the very bottom 14% of the hanging chest plate skirt so only the spiked iron neck collar & full flame sit cleanly over any body armor!
    ys2, _ = np.where(hr_flame_arr[:, :, 3] > 24)
    cut_y0 = int(ys2.max() - (ys2.max() - ys2.min()) * 0.14)
    cut_y1 = int(ys2.max() - (ys2.max() - ys2.min()) * 0.05)
    yy_f = np.arange(hr_flame_arr.shape[0])[:, None]
    fade_bot = np.clip((cut_y1 - yy_f) / max(1.0, float(cut_y1 - cut_y0)), 0.0, 1.0)
    hr_flame_arr[:, :, 3] = np.clip(hr_flame_arr[:, :, 3].astype(np.float32) * fade_bot, 0, 255).astype(np.uint8)

    hr_head = fit_to_slot(
        hr_flame_arr, slot_wh=(54, 68), target_ink_wh=(46, 56),
        align_x="center", align_y="bottom", pad_bottom=8, shift_xy=(1, 0),
        spill_mode="magenta", max_edge_luma=170.0,
    )

    # C) Necropolis Knight body + head (from 2-panel horizontal green-screen master 1920x1080)
    nk_sheet = Image.open(os.path.join(EXT_DIR, "master_necropolis_knight_parts.png")).convert("RGBA")
    nw, nh = nk_sheet.size
    nk_body_raw = nk_sheet.crop((0, 0, nw // 2, nh))
    nk_head_raw = nk_sheet.crop((nw // 2, 0, nw, nh))

    nk_body_key = IC.key_chroma_green(nk_body_raw, glow_mode=False, preserve_interior_green=False)
    nk_body_key = C.remove_small_components(np.clip(np.round(nk_body_key), 0, 255).astype(np.uint8), min_area=400)
    nk_head_key = IC.key_chroma_green(nk_head_raw, glow_mode=False, preserve_interior_green=False)
    nk_head_key = C.remove_small_components(np.clip(np.round(nk_head_key), 0, 255).astype(np.uint8), min_area=400)

    # T3 Skeleton standard body slot: 90x58, xy=(-39, 51, -50, 8)
    nk_body = fit_to_slot(
        nk_body_key, slot_wh=(90, 58), target_ink_wh=(84, 56),
        align_x="center", align_y="bottom", pad_bottom=1, shift_xy=(-2, 0), spill_mode="green",
    )
    nk_body_inj = paint_bust_injury_overlay(nk_body, (-39.0, 51.0, -50.0, 8.0), style="bone_crack")

    # T3 Skeleton standard head slot: 50x64, xy=(-20, 30, -19, 45)
    # Match pale_barrow_knight_head & bust_skeleton_head: ink ~41x52, top of skull at y=+43..+44 (pad_top=2)
    nk_head = fit_to_slot(
        nk_head_key, slot_wh=(50, 64), target_ink_wh=(42, 52),
        align_x="center", align_y="top", pad_top=2, shift_xy=(1, 0), spill_mode="green",
    )

    sprites = {
        "pale_headless_rider_body": {
            "rgba": hr_body, "xy": (-41.0, 41.0, -49.0, 9.0),
            "canvas": (104, 142), "is_decal": False, "spill_mode": "none",
        },
        "pale_headless_rider_head": {
            "rgba": hr_head, "xy": (-23.0, 31.0, -20.0, 48.0),
            "canvas": (104, 142), "is_decal": False, "spill_mode": "magenta",
        },
        "pale_headless_rider_body_dead": {
            "rgba": hr_dead, "xy": (-65.0, 66.0, -57.0, 53.0),
            "canvas": (131, 110), "is_decal": True, "spill_mode": "none",
        },
        "pale_headless_rider_body_injured": {
            "rgba": hr_body_inj, "xy": (-36.0, 36.0, -48.0, 10.0),
            "canvas": (104, 142), "is_decal": False, "spill_mode": "green",
        },
        "pale_necropolis_knight_body": {
            "rgba": nk_body, "xy": (-39.0, 51.0, -50.0, 8.0),
            "canvas": (104, 142), "is_decal": False, "spill_mode": "green",
        },
        "pale_necropolis_knight_head": {
            "rgba": nk_head, "xy": (-20.0, 30.0, -19.0, 45.0),
            "canvas": (104, 142), "is_decal": False, "spill_mode": "green",
        },
        "pale_necropolis_knight_body_injured": {
            "rgba": nk_body_inj, "xy": (-36.0, 36.0, -48.0, 10.0),
            "canvas": (104, 142), "is_decal": False, "spill_mode": "green",
        },
    }

    for name, sp in sprites.items():
        m = C.check_edge_metrics(name, sp["rgba"], sp["spill_mode"])
        print(f"  {name:36s}: sz={m['size']} allSpill={m['allSpill']} edgeSpill={m['edgeSpill']} whiteEdge={m['whiteEdgePx']}")
        assert m["whiteEdgePx"] == 0, f"White edge in {name}: {m}"

    atlas_path = os.path.join(GFX_DIR, "pale_knights_ext_atlas.png")
    brush_path = os.path.join(BRUSH_DIR, "pale_knights_ext.brush")
    asz, _, bsz = C.pack_atlas_and_write_brush(sprites, atlas_path, brush_path, "gfx/pale_knights_ext_atlas.png")
    img_v, sz_v, parsed = C.parse_brush_verify(open(brush_path, "rb").read())
    assert len(parsed) == len(sprites) and sz_v == asz
    print(f"  VERIFIED pale_knights_ext.brush: {bsz}B, {len(parsed)} sprites, atlas={img_v} {sz_v}, SDBM64+EOF+UV OK!")
    return parsed, Image.open(atlas_path).convert("RGBA")


def build_new_icons():
    print("2) Building 8 new UI icons + updating pale_cavalry_icons.brush...")
    os.makedirs(IC.PROC224_DIR, exist_ok=True)
    sh_mag = Image.open(os.path.join(ICON_MASTERS, "master_serpent_knights_icons_magenta_2x2.png")).convert("RGBA")
    sh_grn = Image.open(os.path.join(ICON_MASTERS, "master_serpent_knights_icons_green_2x2.png")).convert("RGBA")

    # Magenta 2x2:
    # (0,0) bg_headless_rider  | (0,1) status_headless_ride
    # (1,0) active_serpent_bite | (1,1) status_serpent_venom
    c_bg_hr = key_chroma_magenta(IC.split_grid_cell(sh_mag, 2, 2, 0, 0, inset_px=8), glow_mode=False)
    c_st_hr = key_chroma_magenta(IC.split_grid_cell(sh_mag, 2, 2, 0, 1, inset_px=8), glow_mode=False)
    c_ac_sb = key_chroma_magenta(IC.split_grid_cell(sh_mag, 2, 2, 1, 0, inset_px=8), glow_mode=False)
    c_st_sv = key_chroma_magenta(IC.split_grid_cell(sh_mag, 2, 2, 1, 1, inset_px=8), glow_mode=False)

    # Green 2x2:
    # (0,0) bg_necropolis_knight  | (0,1) status_necropolis_ride
    # (1,0) armor_bone_scale      | (1,1) armor_nether_gold
    c_bg_nk = IC.key_chroma_green(IC.split_grid_cell(sh_grn, 2, 2, 0, 0, inset_px=8), glow_mode=False)
    c_st_nk = IC.key_chroma_green(IC.split_grid_cell(sh_grn, 2, 2, 0, 1, inset_px=8), glow_mode=False)
    c_ar_bs = IC.key_chroma_green(IC.split_grid_cell(sh_grn, 2, 2, 1, 0, inset_px=8), glow_mode=False)
    c_ar_ng = IC.key_chroma_green(IC.split_grid_cell(sh_grn, 2, 2, 1, 1, inset_px=8), glow_mode=False)

    # 1-2) Backgrounds (56x56 RGBA transparent w/ soft drop shadow, matching pale_spectral_knight.png)
    IC.export_transparent_icon(
        c_bg_hr, os.path.join(GFX_DIR, "ui", "backgrounds", "pale_headless_rider.png"),
        target_size=56, align_mode="center", pad_px=2, zoom=1.02, sat_scale=1.02,
        gamma=0.92, gain=1.06, drop_shadow=True, preserve_green=True, save_224_key="bg_pale_headless_rider",
    )
    IC.export_transparent_icon(
        c_bg_nk, os.path.join(GFX_DIR, "ui", "backgrounds", "pale_necropolis_knight.png"),
        target_size=56, align_mode="center", pad_px=2, zoom=1.02, sat_scale=1.02,
        gamma=0.92, gain=1.06, drop_shadow=True, preserve_green=False, save_224_key="bg_pale_necropolis_knight",
    )

    # 3) Status: pale_headless_ride_status.png (56x56 circular dark-iron frame)
    art_hr = IC.composite_motif_on_bg(c_st_hr.astype(np.float32), IC.make_radial_bg(224, (18, 46, 48), (10, 14, 18)), fill_frac=0.84, sat_scale=1.04, gamma=0.94, gain=1.05)
    IC.frame_circular_icon(art_hr, os.path.join(GFX_DIR, "skills", "pale_headless_ride_status.png"), "vanilla_status_median.png", "status_pale_headless_ride", rim_tint=(0.98, 1.00, 1.04))

    # 4) Status: pale_necropolis_ride_status.png (56x56 circular dark-iron frame)
    art_nk = IC.composite_motif_on_bg(c_st_nk.astype(np.float32), IC.make_radial_bg(224, (54, 40, 22), (14, 13, 16)), fill_frac=0.84, sat_scale=1.04, gamma=0.94, gain=1.06)
    IC.frame_circular_icon(art_nk, os.path.join(GFX_DIR, "skills", "pale_necropolis_ride_status.png"), "vanilla_status_median.png", "status_pale_necropolis_ride", rim_tint=(1.02, 0.99, 0.94))

    # 5) Active: pale_mount_serpent_bite.png + _sw.png (56x56 square dark-steel frame)
    art_sb = IC.composite_motif_on_bg(c_ac_sb.astype(np.float32), IC.make_radial_bg(224, (24, 52, 32), (10, 16, 14)), fill_frac=0.88, sat_scale=1.05, gamma=0.94, gain=1.06)
    IC.frame_square_active(
        art_sb,
        os.path.join(GFX_DIR, "skills", "pale_mount_serpent_bite.png"),
        os.path.join(GFX_DIR, "skills", "pale_mount_serpent_bite_sw.png"),
        "pale_mount_serpent_bite",
    )

    # 6) Status: pale_mount_serpent_venom.png (56x56 circular dark-iron frame)
    art_sv = IC.composite_motif_on_bg(c_st_sv.astype(np.float32), IC.make_radial_bg(224, (20, 50, 26), (10, 15, 13)), fill_frac=0.84, sat_scale=1.06, gamma=0.94, gain=1.05)
    IC.frame_circular_icon(art_sv, os.path.join(GFX_DIR, "skills", "pale_mount_serpent_venom.png"), "vanilla_status_median.png", "status_pale_mount_serpent_venom", rim_tint=(0.94, 1.04, 0.96))

    # 7-8) Armor inventory icons (70x70 RGBA)
    IC.export_transparent_icon(
        c_ar_bs, os.path.join(GFX_DIR, "ui", "items", "mounts", "armor", "pale_marmor_bone_scale_serpent.png"),
        target_size=70, align_mode="center", pad_px=1, zoom=1.04, sat_scale=0.96,
        shadow_lift=0.04, gamma=0.93, gain=1.05, drop_shadow=False, save_224_key="pale_marmor_bone_scale_serpent",
    )
    IC.export_transparent_icon(
        c_ar_ng, os.path.join(GFX_DIR, "ui", "items", "mounts", "armor", "pale_marmor_nether_gold_serpent.png"),
        target_size=70, align_mode="center", pad_px=1, zoom=1.04, sat_scale=0.98,
        shadow_lift=0.04, gamma=0.90, gain=1.08, drop_shadow=False, save_224_key="pale_marmor_nether_gold_serpent",
    )

    # Rebuild brushes/pale_cavalry_icons.brush preserving all 9 existing sprites + adding pale_mount_serpent_bite!
    old_brush_path = os.path.join(BRUSH_DIR, "pale_cavalry_icons.brush")
    old_atlas_path = os.path.join(GFX_DIR, "pale_cavalry_icons.png")
    _, _, old_parsed = C.parse_brush_verify(open(old_brush_path, "rb").read())
    old_atlas = Image.open(old_atlas_path).convert("RGBA")
    brush_sprites = {}
    for name, sp in old_parsed.items():
        spr_im = C.crop_from_gl_atlas(old_atlas, sp)
        brush_sprites[name] = {
            "rgba": np.array(spr_im, dtype=np.uint8),
            "xy": sp["xy"],
            "offset": (sp["ox_m"], sp["oy_m"]),
        }
    brush_sprites["pale_mount_serpent_bite"] = {
        "rgba": np.array(Image.open(os.path.join(GFX_DIR, "skills", "pale_mount_serpent_bite.png")).convert("RGBA")),
        "xy": (-28.0, 28.0, -28.0, 28.0),
        "offset": (0, 0),
    }
    IC.pack_ui_brush(brush_sprites, old_atlas_path, old_brush_path, img_ref="gfx/pale_cavalry_icons.png")
    print(f"  Updated pale_cavalry_icons.brush -> {len(brush_sprites)} sprites (added pale_mount_serpent_bite)!")


def render_review_sheet(ext_parsed, ext_atlas):
    print("3) Rendering review_knights_and_icons.png for mandatory visual inspection...")
    with zipfile.ZipFile(C.DATA_001, "r") as z:
        _, _, b0 = C.parse_brush_verify(z.read("brushes/entity_0.brush"), check_uv_overlap=False)
        img0 = Image.open(io.BytesIO(z.read("gfx/entity_0.png"))).convert("RGBA")
        _, _, b1 = C.parse_brush_verify(z.read("brushes/entity_1.brush"), check_uv_overlap=False)
        img1 = Image.open(io.BytesIO(z.read("gfx/entity_1.png"))).convert("RGBA")
    _, _, b_tier = C.parse_brush_verify(open(os.path.join(BRUSH_DIR, "pale_tier.brush"), "rb").read(), check_uv_overlap=False)
    img_tier = Image.open(os.path.join(GFX_DIR, "pale_tier_atlas.png")).convert("RGBA")
    _, _, b_mnt = C.parse_brush_verify(open(os.path.join(BRUSH_DIR, "pale_mounts.brush"), "rb").read(), check_uv_overlap=False)
    img_mnt = Image.open(os.path.join(GFX_DIR, "pale_mounts_atlas.png")).convert("RGBA")

    W_s, H_s = 1660, 1180
    sheet = Image.new("RGBA", (W_s, H_s), (24, 26, 22, 255))
    d = ImageDraw.Draw(sheet)
    d.text((20, 12), "HEADLESS RIDER & NECROPOLIS KNIGHT BUSTS (pale_knights_ext.brush) + 8 NEW UI ICONS (DUAL-BG)", fill=(244, 236, 210, 255))

    def stamp_list(canvas, cx, cy, zoom, items):
        for atl, sp, ox, oy, sc in items:
            C.paste_bb_sprite(canvas, cx, cy, atl, sp, ox=ox * zoom, oy=oy * zoom, scale=sc * zoom)

    # Row 1: Knight busts comparison (8 boxes on dark tactical grass #3a4f28, 1.5x zoom)
    skel_b = (img1, b1["bust_skeleton_body_01"]) if "bust_skeleton_body_01" in b1 else (img0, b0["bust_naked_body_01"])
    skel_h = (img1, b1["bust_skeleton_head"]) if "bust_skeleton_head" in b1 else (img0, b0["bust_head_01"])
    boxes = [
        ("1. Vanilla Ref 1.00x", [(img0, b0["bust_base_player"], 0, 0, 1.0), (skel_b[0], skel_b[1], 0, 0, 1.0), (skel_h[0], skel_h[1], 0, 0, 1.0)]),
        ("2. Death Knight 1.18x (Ref)", [(img0, b0["bust_base_player"], 0, 0, 1.0), (img_tier, b_tier["pale_barrow_knight_body"], 0, 0, 1.18), (img_tier, b_tier["pale_barrow_knight_head"], 0, 0, 1.18)]),
        ("3. Necropolis Knight Naked 1.17x", [(img0, b0["bust_base_player"], 0, 0, 1.0), (ext_atlas, ext_parsed["pale_necropolis_knight_body"], 0, 0, 1.17), (ext_atlas, ext_parsed["pale_necropolis_knight_head"], 0, 0, 1.17)]),
        ("4. Necropolis Knight + Open Helm", [(img0, b0["bust_base_player"], 0, 0, 1.0), (ext_atlas, ext_parsed["pale_necropolis_knight_body"], 0, 0, 1.17), (img0, b0["bust_body_22"], 0, 0, 1.17), (ext_atlas, ext_parsed["pale_necropolis_knight_head"], 0, 0, 1.17), (img0, b0["bust_helmet_01"], 0, 0, 1.17)]),
        ("5. Headless Rider Naked 1.16x", [(img0, b0["bust_base_player"], 0, 0, 1.0), (ext_atlas, ext_parsed["pale_headless_rider_body"], 0, 0, 1.16), (ext_atlas, ext_parsed["pale_headless_rider_head"], 0, 0, 1.16)]),
        ("6. Headless Rider + Heavy Armor", [(img0, b0["bust_base_player"], 0, 0, 1.0), (ext_atlas, ext_parsed["pale_headless_rider_body"], 0, 0, 1.16), (img0, b0["bust_body_22"], 0, 0, 1.16), (ext_atlas, ext_parsed["pale_headless_rider_head"], 0, 0, 1.16)]),
        ("7. Headless Injured + Light Armor", [(img0, b0["bust_base_player"], 0, 0, 1.0), (ext_atlas, ext_parsed["pale_headless_rider_body"], 0, 0, 1.16), (ext_atlas, ext_parsed["pale_headless_rider_body_injured"], 0, 0, 1.16), (ext_atlas, ext_parsed["pale_headless_rider_head"], 0, 0, 1.16)]),
        ("8. Headless Corpse Decal", [(ext_atlas, ext_parsed["pale_headless_rider_body_dead"], 0, 0, 1.0)]),
    ]
    bw, bh = 196, 250
    for i, (title, items) in enumerate(boxes):
        px = 20 + i * (bw + 7)
        py = 44
        d.rectangle([px, py, px + bw, py + bh], fill=(58, 79, 40, 255), outline=(96, 120, 74, 255))
        d.text((px + 6, py + 6), title[:26], fill=(244, 238, 214, 255))
        cx, cy = px + bw // 2, py + 154
        d.line([(px + 8, cy - int(45 * 1.45)), (px + bw - 8, cy - int(45 * 1.45))], fill=(120, 165, 195, 160), width=1)
        stamp_list(sheet, cx, cy, 1.45 if i < 7 else 1.25, items)

    # Row 2: Light parchment check + Mounted Headless Rider on Rotten Warhorse!
    y2 = 308
    light_boxes = [
        ("Necropolis Naked [Light BG]", [(ext_atlas, ext_parsed["pale_necropolis_knight_body"], 0, 0, 1.17), (ext_atlas, ext_parsed["pale_necropolis_knight_head"], 0, 0, 1.17)]),
        ("Necropolis Injured [Light BG]", [(ext_atlas, ext_parsed["pale_necropolis_knight_body"], 0, 0, 1.17), (ext_atlas, ext_parsed["pale_necropolis_knight_body_injured"], 0, 0, 1.17), (ext_atlas, ext_parsed["pale_necropolis_knight_head"], 0, 0, 1.17)]),
        ("Headless Naked [Light BG]", [(ext_atlas, ext_parsed["pale_headless_rider_body"], 0, 0, 1.16), (ext_atlas, ext_parsed["pale_headless_rider_head"], 0, 0, 1.16)]),
        ("Headless + Armor [Light BG]", [(ext_atlas, ext_parsed["pale_headless_rider_body"], 0, 0, 1.16), (img0, b0["bust_body_22"], 0, 0, 1.16), (ext_atlas, ext_parsed["pale_headless_rider_head"], 0, 0, 1.16)]),
        ("Headless Corpse [Light BG]", [(ext_atlas, ext_parsed["pale_headless_rider_body_dead"], 0, 0, 1.0)]),
    ]
    for i, (title, items) in enumerate(light_boxes):
        px = 20 + i * (bw + 7)
        d.rectangle([px, y2, px + bw, y2 + 230], fill=(218, 209, 189, 255), outline=(155, 144, 122, 255))
        d.text((px + 6, y2 + 6), title, fill=(44, 36, 28, 255))
        stamp_list(sheet, px + bw // 2, y2 + 144, 1.42 if i < 4 else 1.2, items)

    # Mounted Headless Rider on Rotten Warhorse preview (wide box on right of row 2)
    mx = 20 + 5 * (bw + 7)
    mw = W_s - mx - 20
    d.rectangle([mx, y2, mx + mw, y2 + 230], fill=(58, 79, 40, 255), outline=(96, 120, 74, 255))
    d.text((mx + 10, y2 + 6), "Headless Rider (1.16x) Mounted on Rotten Warhorse (Dark Grass + Light BG)", fill=(244, 238, 214, 255))
    d.rectangle([mx + mw // 2, y2 + 26, mx + mw - 8, y2 + 222], fill=(218, 209, 189, 255))
    for k_side, cx_m in enumerate([mx + mw // 4, mx + 3 * mw // 4]):
        cy_m = y2 + 132
        z_m = 1.45
        stamp_list(sheet, cx_m, cy_m, z_m, [
            (img0, b0["bust_base_player"], 0, 4, 1.22),
            (img_mnt, b_mnt["pale_mount_back_rotten_warhorse"], 0, 0, 1.06),
            (img_mnt, b_mnt["pale_mount_saddle_rotten_warhorse"], 0, 0, 1.06),
            (ext_atlas, ext_parsed["pale_headless_rider_body"], -2, 26, 1.16 * 0.94),
            (img0, b0["bust_body_22"], -2, 26, 1.16 * 0.94),
            (ext_atlas, ext_parsed["pale_headless_rider_head"], -2, 26, 1.16),
            (img_mnt, b_mnt["pale_mount_front_rotten_warhorse"], 0, 0, 1.06),
        ])

    # Row 3 & 4: All 9 UI Icon files (incl _sw) on Dark Stash (#1B1714) & Parchment (#D9C5A0)
    icon_files = [
        ("bg_headless", os.path.join(GFX_DIR, "ui", "backgrounds", "pale_headless_rider.png")),
        ("bg_necropolis", os.path.join(GFX_DIR, "ui", "backgrounds", "pale_necropolis_knight.png")),
        ("st_headless", os.path.join(GFX_DIR, "skills", "pale_headless_ride_status.png")),
        ("st_necropolis", os.path.join(GFX_DIR, "skills", "pale_necropolis_ride_status.png")),
        ("act_serp_bite", os.path.join(GFX_DIR, "skills", "pale_mount_serpent_bite.png")),
        ("act_serp_bite_sw", os.path.join(GFX_DIR, "skills", "pale_mount_serpent_bite_sw.png")),
        ("st_serp_venom", os.path.join(GFX_DIR, "skills", "pale_mount_serpent_venom.png")),
        ("arm_bone_scale", os.path.join(GFX_DIR, "ui", "items", "mounts", "armor", "pale_marmor_bone_scale_serpent.png")),
        ("arm_nether_gold", os.path.join(GFX_DIR, "ui", "items", "mounts", "armor", "pale_marmor_nether_gold_serpent.png")),
    ]
    iw_cell = (W_s - 40) // len(icon_files)
    for band_idx, (band_title, bgc, tc) in enumerate([
        ("NEW UI ICONS (2x Detail + 1x Native) - DARK STASH (#1B1714)", (27, 23, 20, 255), (235, 228, 212, 255)),
        ("NEW UI ICONS (2x Detail + 1x Native) - PARCHMENT (#D9C5A0)", (217, 197, 160, 255), (36, 28, 22, 255)),
    ]):
        yb = 560 + band_idx * 300
        d.text((20, yb), band_title, fill=(224, 198, 146, 255))
        d.rectangle([20, yb + 22, W_s - 20, yb + 286], fill=bgc)
        for i, (lbl, fp) in enumerate(icon_files):
            im = Image.open(fp).convert("RGBA")
            x0 = 20 + i * iw_cell
            big = im.resize((im.width * 2, im.height * 2), Image.Resampling.NEAREST)
            sheet.alpha_composite(big, (x0 + (iw_cell - big.width) // 2, yb + 34))
            sheet.alpha_composite(im, (x0 + (iw_cell - im.width) // 2, yb + 186))
            d.text((x0 + 14, yb + 264), lbl, fill=tc)

    out_p = os.path.join(EXT_DIR, "review_knights_and_icons.png")
    sheet.save(out_p, "PNG", optimize=True)
    print(f"  Saved {out_p} ({W_s}x{H_s})")


if __name__ == "__main__":
    parsed, atlas = build_knight_brushes()
    build_new_icons()
    render_review_sheet(parsed, atlas)
    print("DONE: pale_knights_ext.brush + 8 icons + pale_cavalry_icons.brush!")
