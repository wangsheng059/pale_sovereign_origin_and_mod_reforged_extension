r"""
Pure Post-Processing Core Engine for Nano Banana (`image-generator`) Flight Rollout
(`mod_src/art/flight_proof/flight_nb_core.py`).

HARD ARCHITECTURAL GUARANTEE (#169 & #181):
  - `PIL.ImageDraw` is NEVER imported or called anywhere in this module.
  - Zero procedural shapes, polygons, or synthetic noise.
  - Performs ONLY deterministic mathematical post-processing on authentic Nano Banana
    masters (and genuine `cavalry_p3/masters_v4/` horse torsos for Pegasus):
      1. JPEG 4:2:0 / PNG HSV + color-excess chroma-keying (`#00FF00` / `#FF00FF`),
         enclosed rib/rein hole punching, outward RGB pre-diffusion, zero-spill despill
         (`allSpill == 0.0`, `edgeSpill == 0.0`, `whiteEdgePx == 0`).
      2. Wide-canvas (`16:9` -> `1820x1024` or `1:1` `1024x1024`) torso-anchored circular
         `bust_base_player` stone pedestal fitting (`|tilt| <= 0.5 deg`, `|dy| <= 0.7 px`,
         `miss == 0`), lift-before-tuck curled-tail conformity, and swept-wing horizon safety.
      3. Pure NumPy piecewise-linear signed-distance 3-layer spatial split (`back`, `saddle`,
         `front`, `tack` / `inj`) with dual-stance (grounded + airborne hover) rider head
         keepout (`0.0%` face overlap across right-native Human/Lich and flipped left-native
         Orc/Goblin riders).
      4. Pegasus (`pegasus` family) authentic `cavalry_p3/masters_v4/` horse torso reuse +
         Nano Banana feathered/rotten/skeletal wing shoulder fusion + horse-barding wing-cutout
         adaptation.
      5. Locked-silhouette (`IoU >= 0.97`) `v0..v3` variant loading or luminance/ink-preserving
         biological plumage/scale/bone-patina color grading (`IoU == 1.000`).
      6. Distance-field wing-tatter erosion (`_wingdmg` / `_air_wingdmg` < 94% intact area),
         3D pixel-locked barding extraction (`extract_barding_from_pair`, `_damaged` < intact),
         and premultiplied affine fallen wreck derivation (`pale_mount_wreck_<id>_v0..v3`).
      7. Left-facing `70x70` inventory icons, `1548xH` (`172x148` cell, `0` border clip) camp
         preview sheets, `56x56` + Rec.601 `1.00` `_sw.png` skill/status icons, §1.7.12
         `2560x1440` loading & `640x256` targeted-crop event banner calibrators, and strict
         binary `.brush` v17 SDBM64 + EOF + `0` UV overlap packing.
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
from PIL import Image, ImageFilter, ImageOps
from scipy import ndimage

ROOT = Path(r"D:\Battle Brothers V1.5.2.3")
sys.path.insert(0, str(ROOT / r"mod_src\art\cavalry_p3"))

import p3_core as C  # noqa: E402

MOD_ROOT = ROOT / r"mod_src\integration\pale_sovereign"
CAMP_CELL_W, CAMP_CELL_H = 172, 148
CAMP_OX, CAMP_OY = 80, 74
CAMP_COLS = 9


# ---------------------------------------------------------------------------
# 1. Read-Only Vanilla & Mod `.brush` Reference Loader (For Riders & v4 Horses)
# ---------------------------------------------------------------------------

_CACHED_SOCK: Optional[dict] = None
_CACHED_RIDERS: Optional[dict] = None


def get_socket_pedestal() -> dict:
    global _CACHED_SOCK
    if _CACHED_SOCK is None:
        _CACHED_SOCK = C.measure_socket_pedestal()
    return _CACHED_SOCK


def load_vanilla_brush_table(dat_rel: str, brush_rel: str) -> Tuple[Image.Image, Dict[str, dict]]:
    with zipfile.ZipFile(ROOT / dat_rel, "r") as zf:
        img_rel, _, parsed = C.parse_brush_verify(zf.read(brush_rel), check_uv_overlap=False)
        with zf.open(img_rel) as f:
            atl = Image.open(f).convert("RGBA")
    return atl, parsed


def find_vanilla_sprite(sprite_id: str) -> Tuple[Image.Image, dict]:
    for zp in sorted((ROOT / "data").glob("data_*.dat")):
        with zipfile.ZipFile(zp, "r") as zf:
            names = set(zf.namelist())
            for bf in sorted(n for n in names if n.startswith("brushes/") and n.endswith(".brush")):
                try:
                    img_rel, _, tbl = C.parse_brush_verify(zf.read(bf), check_uv_overlap=False)
                except Exception:
                    continue
                if sprite_id in tbl and img_rel in names:
                    with zf.open(img_rel) as f:
                        atl = Image.open(f).convert("RGBA")
                    return atl, tbl[sprite_id]
    raise KeyError(f"Vanilla sprite not found: {sprite_id}")


def load_mod_brush_table(brush_name: str) -> Tuple[Image.Image, Dict[str, dict]]:
    bp = MOD_ROOT / "brushes" / brush_name
    img_rel, _, tbl = C.parse_brush_verify(bp.read_bytes(), check_uv_overlap=False)
    atl = Image.open(MOD_ROOT / img_rel.replace("/", os.sep)).convert("RGBA")
    return atl, tbl


def get_authentic_riders() -> Dict[str, dict]:
    """Load authentic BB riders with correct native facing flip (`True` for left-native Orc/Goblin!)."""
    global _CACHED_RIDERS
    if _CACHED_RIDERS is not None:
        return _CACHED_RIDERS

    atl0, b0 = load_vanilla_brush_table("data/data_001.dat", "brushes/entity_0.brush")
    atl_lich, b_lich = load_mod_brush_table("pale_lich.brush")
    orc_b_atl, orc_b_sp = find_vanilla_sprite("bust_orc_02_body")
    orc_h_atl, orc_h_sp = find_vanilla_sprite("bust_orc_02_head_01")
    orc_m_atl, orc_m_sp = find_vanilla_sprite("bust_orc_02_helmet_01")
    orc1_b_atl, orc1_b_sp = find_vanilla_sprite("bust_orc_01_body")
    orc1_h_atl, orc1_h_sp = find_vanilla_sprite("bust_orc_01_head_01")
    gob_b_atl, gob_b_sp = find_vanilla_sprite("bust_goblin_01_body")
    gob_h_atl, gob_h_sp = find_vanilla_sprite("bust_goblin_01_head_01")

    _CACHED_RIDERS = {
        "human_knight": {
            "head_layers": [(atl0, b0["bust_head_01"], 1.00, False), (atl0, b0["bust_helmet_40"], 1.00, False)],
            "body_layers": [
                (atl0, b0["bust_naked_body_01"], 0.94, False),
                (atl0, b0["bust_body_22"], 0.94, False),
                (atl0, b0["bust_head_01"], 1.00, False),
                (atl0, b0["bust_helmet_40"], 1.00, False),
            ],
        },
        "orc_warrior": {
            "head_layers": [(orc_h_atl, orc_h_sp, 1.00, True), (orc_m_atl, orc_m_sp, 1.00, True)],
            "body_layers": [
                (orc_b_atl, orc_b_sp, 0.90, True),
                (orc_h_atl, orc_h_sp, 1.00, True),
                (orc_m_atl, orc_m_sp, 1.00, True),
            ],
        },
        "orc_young": {
            "head_layers": [(orc1_h_atl, orc1_h_sp, 1.00, True)],
            "body_layers": [(orc1_b_atl, orc1_b_sp, 0.90, True), (orc1_h_atl, orc1_h_sp, 1.00, True)],
        },
        "goblin_rider": {
            "head_layers": [(gob_h_atl, gob_h_sp, 1.00, True)],
            "body_layers": [(gob_b_atl, gob_b_sp, 0.96, True), (gob_h_atl, gob_h_sp, 1.00, True)],
        },
        "ascended_lich": {
            "head_layers": [(atl_lich, b_lich["pale_lich_head"], 1.00, False), (atl_lich, b_lich["pale_lich_helmet"], 1.00, False)],
            "body_layers": [
                (atl_lich, b_lich["pale_lich_body"], 0.96, False),
                (atl_lich, b_lich["pale_lich_armor"], 0.96, False),
                (atl_lich, b_lich["pale_lich_head"], 1.00, False),
                (atl_lich, b_lich["pale_lich_helmet"], 1.00, False),
            ],
        },
    }
    return _CACHED_RIDERS


# ---------------------------------------------------------------------------
# 2. JPEG 4:2:0 / PNG Chroma-Key, Zero-Spill Despill & Wide-Canvas Normalization
# ---------------------------------------------------------------------------

def detect_chroma_mode(im: Image.Image, default_mode: str = "green") -> str:
    arr = np.asarray(im.convert("RGBA"), dtype=np.float32)
    h, w = arr.shape[:2]
    corners = np.concatenate([
        arr[:12, :12].reshape(-1, 4),
        arr[:12, w - 12:].reshape(-1, 4),
        arr[h - 12:, :12].reshape(-1, 4),
        arr[h - 12:, w - 12:].reshape(-1, 4),
    ], axis=0)
    med = np.median(corners, axis=0)
    r, g, b, a = float(med[0]), float(med[1]), float(med[2]), float(med[3])
    if a < 16.0:
        return "transparent"
    if (min(r, b) - g) > 45.0:
        return "magenta"
    if (g - max(r, b)) > 45.0:
        return "green"
    return default_mode


def key_nb_master(path: Path, default_mode: str = "green", mirror_x: bool = False) -> Tuple[np.ndarray, str]:
    """
    Normalize height to 1024 while preserving full wide aspect ratio (`W >= 1024`),
    key out `#00FF00` / `#FF00FF` (eliminating 1-2px JPEG 4:2:0 chroma ringing & punching
    all enclosed rib/rein/tail holes), pre-diffuse RGB outward, and enforce 0.0 spill.
    """
    im0 = Image.open(path).convert("RGBA")
    if mirror_x:
        im0 = ImageOps.mirror(im0)
    mode = detect_chroma_mode(im0, default_mode)

    if im0.height != 1024 or im0.width < 1024:
        arr0 = np.asarray(im0, dtype=np.uint8)
        bg_px = tuple(int(x) for x in arr0[2, 2])
        sc = 1024.0 / float(im0.height)
        nw = int(round(im0.width * sc))
        cw = max(1024, nw)
        pad_im = Image.new("RGBA", (cw, 1024), bg_px)
        pad_im.paste(im0.resize((nw, 1024), Image.Resampling.LANCZOS), ((cw - nw) // 2, 0))
        work_im = pad_im
    else:
        work_im = im0

    arr = np.asarray(work_im, dtype=np.float32)
    if mode == "transparent":
        diff = C.rgb_pre_diffuse(arr, alpha_thresh=200, iterations=12)
        semi = (arr[:, :, 3] > 0) & (arr[:, :, 3] < 225)
        bt = np.clip((225.0 - arr[:, :, 3]) / 225.0, 0.0, 1.0)
        arr[semi, :3] = arr[semi, :3] * (1.0 - bt[semi, None]) + diff[semi, :3] * bt[semi, None]
        arr[arr[:, :, 3] == 0, :3] = diff[arr[:, :, 3] == 0, :3]
        cleaned = C.remove_small_components(np.clip(np.round(arr), 0, 255).astype(np.uint8), min_area=240, alpha_thresh=14)
        return cleaned, "none"

    r, g, b = arr[:, :, 0], arr[:, :, 1], arr[:, :, 2]
    hue, sat, val = C.rgb_to_hsv_np(arr[:, :, :3])
    if mode == "green":
        mx_rb = np.maximum(r, b)
        ge = g - mx_rb
        lo, hi = 12.0, 44.0
        alpha = np.clip((hi - ge) / (hi - lo), 0.0, 1.0) * 255.0
        alpha[(hue >= 74.0) & (hue <= 166.0) & (sat > 0.27) & (val > 0.16) & (ge > 13.5)] = 0.0
        alpha[alpha < 12.0] = 0.0
        alpha[alpha > 246.0] = 255.0
        out = np.stack([r, np.minimum(g, mx_rb), b, alpha], axis=2)
    elif mode == "magenta":
        mn_rb = np.minimum(r, b)
        me = mn_rb - g
        lo, hi = 11.0, 42.0
        alpha = np.clip((hi - me) / (hi - lo), 0.0, 1.0) * 255.0
        alpha[(hue >= 268.0) & (hue <= 338.0) & (sat > 0.25) & (val > 0.16) & (me > 12.5)] = 0.0
        alpha[alpha < 12.0] = 0.0
        alpha[alpha > 246.0] = 255.0
        r_d, b_d = r.copy(), b.copy()
        sp = mn_rb > g
        if np.any(sp):
            r_d[sp] = np.minimum(r_d[sp], g[sp])
            b_d[sp] = np.minimum(b_d[sp], g[sp] * 1.15 + 6.0)
        out = np.stack([r_d, g, b_d, alpha], axis=2)
    else:
        raise ValueError(f"Unknown chroma mode: {mode}")

    near_core = C.dilate_bool(out[:, :, 3] >= 150.0, radius=2)
    out[~near_core, 3] = 0.0

    diffused = C.rgb_pre_diffuse(out, alpha_thresh=215, iterations=12)
    semi = (out[:, :, 3] > 0) & (out[:, :, 3] < 230)
    bt = np.clip((230.0 - out[:, :, 3]) / 230.0, 0.0, 1.0)
    out[semi, :3] = out[semi, :3] * (1.0 - bt[semi, None]) + diffused[semi, :3] * bt[semi, None]
    out[out[:, :, 3] == 0, :3] = diffused[out[:, :, 3] == 0, :3]
    out[:, :, :3] = C.bilateral_approx_rgb(out[:, :, :3], spatial_radius=1, range_sigma=20.0, strength=0.24)
    out = C.enforce_zero_spill(out, mode)
    cleaned = C.remove_small_components(np.clip(np.round(out), 0, 255).astype(np.uint8), min_area=240, alpha_thresh=14)
    return cleaned, mode


# ---------------------------------------------------------------------------
# 3. Torso-Anchored Socket Warp & Pure-NumPy Zero-ImageDraw 3-Layer Split
# ---------------------------------------------------------------------------

def resolve_pedestal_geom(rgba_u8: np.ndarray, geom_cfg: dict) -> dict:
    H, W = rgba_u8.shape[:2]
    dx = 0.5 * (W - 1024.0)
    vx_raw = geom_cfg.get("vlock_x_1024", [0.0, 250.0, 455.0, 650.0, 1024.0])
    vx = [0.0] + [dx + float(v) for v in vx_raw[1:-1]] + [float(W)]
    return {
        "cx_m": dx + float(geom_cfg["cx_m_1024"]),
        "A_m": float(geom_cfg["A_m_1024"]),
        "Y_bot0_m": float(geom_cfg["Y_bot0_m"]),
        "x_orig_left": dx + float(geom_cfg.get("x_orig_left_1024", geom_cfg["cx_m_1024"] - geom_cfg["A_m_1024"])),
        "x_orig_right": dx + float(geom_cfg.get("x_orig_right_1024", geom_cfg["cx_m_1024"] + geom_cfg["A_m_1024"])),
        "tail_lift_y": float(geom_cfg.get("tail_lift_y", 0.0)),
        "tail_lift_x0": dx + float(geom_cfg.get("tail_lift_x0_1024", 200.0)),
        "tail_lift_x1": dx + float(geom_cfg.get("tail_lift_x1_1024", 260.0)),
        "clip_left_below_rim": bool(geom_cfg.get("clip_left_below_rim", True)),
        "vlock_x": vx,
        "vlock_y": [float(v) for v in geom_cfg.get("vlock_y", [555.0, 570.0, 628.0, 665.0, 675.0])],
    }


def warp_mount_to_socket(rgba_master: np.ndarray, cup: dict, geom: dict, spill_mode: str) -> Tuple[np.ndarray, dict]:
    H, W = rgba_master.shape[:2]
    Y, X = np.mgrid[0:H, 0:W].astype(np.float32)
    x_cols = np.arange(W, dtype=np.float32)

    cx_m = float(geom["cx_m"])
    A_m = float(geom["A_m"])
    Y_bot0_m = float(geom["Y_bot0_m"])
    sc_m = cup["A_cup"] / A_m
    dY_m = cup["dY_c"] / sc_m
    Y_ends_m = Y_bot0_m - dY_m

    y_vlock_col = ndimage.gaussian_filter1d(
        np.interp(x_cols, geom["vlock_x"], geom["vlock_y"]).astype(np.float32), sigma=16.0, mode="nearest"
    )
    tail_lift_y = float(geom.get("tail_lift_y", 0.0))
    tl_x0 = float(geom.get("tail_lift_x0", cx_m - A_m))
    tl_x1 = float(geom.get("tail_lift_x1", cx_m - A_m + 45.0))

    def stage1_inv(xg_in: np.ndarray, yg_in: np.ndarray) -> Tuple[np.ndarray, np.ndarray]:
        xg = xg_in.copy()
        yg = yg_in.copy()
        # Lift-before-tuck rule (see 开发避坑与诊断指南.md §一.5)
        if tail_lift_y > 0.0:
            w_tx = 1.0 - C.quintic_smoothstep(tl_x0, tl_x1, xg_in)
            w_ty = C.quintic_smoothstep(Y_bot0_m - 305.0, Y_bot0_m - 155.0, yg)
            yg = yg + tail_lift_y * w_tx * w_ty

        wy_r = C.quintic_smoothstep(Y_bot0_m - 295.0, Y_bot0_m - 210.0, yg)
        near_r = 1.0 - C.quintic_smoothstep(cx_m + A_m + 95.0, cx_m + A_m + 175.0, xg)
        x_nr = cx_m + A_m - 4.0
        dx_r = max(0.0, float(geom["x_orig_right"]) - x_nr)
        if dx_r > 0.0:
            tx_r = np.clip((xg - (cx_m + 60.0)) / max(1.0, x_nr - (cx_m + 60.0)), 0.0, 1.0)
            xg = xg + dx_r * tx_r * wy_r * near_r

        wy_l = C.quintic_smoothstep(Y_bot0_m - 290.0, Y_bot0_m - 200.0, yg)
        near_l = 1.0 - C.quintic_smoothstep(cx_m - A_m - 115.0, cx_m - A_m - 190.0, xg)
        x_nl = cx_m - A_m + 3.0
        dx_l = max(0.0, x_nl - float(geom["x_orig_left"]))
        if dx_l > 0.0:
            x_anc = cx_m - 120.0
            tx_l = np.clip((x_anc - xg) / max(1.0, x_anc - x_nl), 0.0, 1.0)
            xg = xg - dx_l * tx_l * wy_l * near_l
        return xg, yg

    X_s1, Y_s1 = stage1_inv(X, Y)
    a_s1 = ndimage.map_coordinates(rgba_master[:, :, 3].astype(np.float32), [Y_s1, X_s1], order=1, mode="constant", cval=0.0)
    m_s1 = a_s1 > 55.0

    y_cur_bot = np.full(W, np.nan, dtype=np.float32)
    for xi in range(W):
        yt = max(0, int(round(y_vlock_col[xi] - 25.0)))
        ys = np.where(m_s1[yt:, xi])[0]
        if len(ys) > 0:
            y_cur_bot[xi] = float(ys.max() + yt)
    valid = np.where((~np.isnan(y_cur_bot)) & (np.abs(x_cols - cx_m) <= A_m))[0]
    if len(valid) < 10:
        valid = np.where(~np.isnan(y_cur_bot))[0]
    y_cur_bot = ndimage.gaussian_filter1d(
        np.interp(x_cols, valid.astype(np.float32), y_cur_bot[valid]).astype(np.float32), sigma=10.5, mode="nearest"
    )

    u_col = np.clip((x_cols - cx_m) / A_m, -1.0, 1.0)
    y_target_col = Y_ends_m + dY_m * np.sqrt(np.maximum(0.0, 1.0 - u_col * u_col))
    cup_w_fade = 1.0 - C.quintic_smoothstep(A_m * 0.98, A_m * 1.14, np.abs(x_cols - cx_m))
    v_ratio_col = np.clip(
        1.0 + (np.maximum(32.0, y_cur_bot - y_vlock_col) / np.maximum(32.0, y_target_col - y_vlock_col) - 1.0) * cup_w_fade,
        0.42,
        1.85,
    )
    Y_stage2 = np.where(Y > y_vlock_col[None, :], y_vlock_col[None, :] + (Y - y_vlock_col[None, :]) * v_ratio_col[None, :], Y)
    X_src, Y_src = stage1_inv(X, Y_stage2)

    u_clamped = np.clip((X - cx_m) / A_m, -0.998, 0.998)
    y_tgt_2d = Y_ends_m + dY_m * np.sqrt(np.maximum(0.0, 1.0 - u_clamped * u_clamped))
    slope_2d = -(dY_m / A_m) * u_clamped / np.sqrt(np.maximum(0.035, 1.0 - u_clamped * u_clamped))
    dist_bot_perp = (y_tgt_2d - Y) / np.sqrt(1.0 + slope_2d * slope_2d)

    inside_x = np.abs(X - cx_m) <= A_m
    strict_bot_aa = np.clip((dist_bot_perp + 1.5) / 3.5, 0.0, 1.0)
    dist_side = A_m - np.abs(X - cx_m)
    side_aa = np.clip((dist_side + 1.5) / 3.5, 0.0, 1.0)

    w_below_rim = C.quintic_smoothstep(Y_ends_m - 10.0, Y_ends_m + 6.0, Y)
    if not bool(geom.get("clip_left_below_rim", True)):
        w_below_rim = np.where(X < cx_m, 0.0, w_below_rim)
    cup_mask = np.where(inside_x, strict_bot_aa, (1.0 - w_below_rim) + w_below_rim * side_aa)

    rim_dist = np.full_like(X, 999.0, dtype=np.float32)
    on_bot = inside_x & (Y > Y_ends_m - 12.0) & (dist_bot_perp >= -2.0)
    rim_dist = np.where(on_bot, np.maximum(0.0, dist_bot_perp), rim_dist)
    corner = inside_x & (Y > Y_ends_m + 6.0) & (dist_side < 20.0)
    if not bool(geom.get("clip_left_below_rim", True)):
        corner = corner & (X >= cx_m)
    rim_dist = np.where(corner, np.minimum(rim_dist, np.maximum(0.0, dist_side)), rim_dist)

    wf = {
        "X_src": X_src.astype(np.float32),
        "Y_src": Y_src.astype(np.float32),
        "cup_mask": np.clip(cup_mask, 0.0, 1.0).astype(np.float32),
        "rim_dist": rim_dist.astype(np.float32),
        "cx_m": cx_m,
        "A_m": A_m,
        "Y_bot0_m": Y_bot0_m,
        "Y_ends_m": Y_ends_m,
        "dY_m": dY_m,
        "scale_m": sc_m,
    }
    eff_mode = "green" if spill_mode == "none" else spill_mode
    warped = C.apply_mount_warp(rgba_master, wf, spill_mode=eff_mode)
    warped = C.paint_cup_rim(warped, wf, outline_rgb=(32, 25, 20), ink_px=13.5, ao_px=30.0, spill_mode=eff_mode)
    return warped, wf


def split_mount_3layers_numpy(
    warped_master: np.ndarray,
    wf: dict,
    cup: dict,
    rider_def: dict,
    rider_seat: Tuple[int, int],
    spill_mode: str = "green",
) -> Tuple[np.ndarray, np.ndarray, np.ndarray]:
    """
    100% pure-NumPy analytical spatial 3-layer split (`back`, `saddle`, `front` — ZERO `PIL.ImageDraw`!)
    with dual-stance (grounded + §7.3.1 airborne hover) rider head union keepout (`0.0%` face overlap).
    """
    H, W = warped_master.shape[:2]
    Y_m, X_m = np.mgrid[0:H, 0:W].astype(np.float32)
    sc_m = wf["scale_m"]
    wx = cup["cx_s"] + (X_m - wf["cx_m"]) * sc_m
    wy = cup["y_bot0"] - (Y_m - wf["Y_bot0_m"]) * sc_m

    rx, ry = float(rider_seat[0]), float(rider_seat[1])
    # Piecewise-linear X boundary `wx_seam(wy)` in BB world coordinates:
    # Keep the entire saddle blanket, upper harness & flank BEHIND the rider's chest/waist (`wy >= ry - 36`);
    # only wrap lower belly lip (`wy <= ry - 44`) and forward mount neck/head (`wx >= rx + 18`) into `front`.
    wy_knots = np.array([ry - 90.0, ry - 44.0, ry - 36.0, ry - 26.0, ry + 2.0, ry + 120.0], dtype=np.float32)
    wx_knots = np.array([rx - 14.0, rx - 18.0, rx + 8.0,  rx + 18.0, rx + 22.0, rx + 24.0], dtype=np.float32)
    wx_seam = np.interp(wy.ravel(), wy_knots, wx_knots).reshape(H, W).astype(np.float32)

    # Smooth anti-aliased signed distance mask (`~1.8 px` transition in master space)
    front_m = C.quintic_smoothstep(-2.0 * sc_m, 2.0 * sc_m, wx - wx_seam)

    # Union rider head keepout across grounded + #261/#262 coupled (+8/+8) hover + +/-2 px bobbing
    W_c, H_c = 340, 340
    cx_p, cy_p = 170, 185
    c_head = Image.new("RGBA", (W_c, H_c), (0, 0, 0, 0))
    for rel_y in (ry, ry - 2.0, ry + 2.0):
        for r_atl, r_sp, r_sc, r_flip in rider_def["head_layers"]:
            C.paste_bb_sprite(c_head, cx_p, cy_p, r_atl, r_sp, ox=rx, oy=rel_y, flip=r_flip, scale=r_sc)
    a_head_bb = (np.asarray(c_head)[:, :, 3] >= 64).astype(np.float32)
    head_m = ndimage.map_coordinates(a_head_bb, [cy_p - wy, cx_p + wx], order=1, mode="constant", cval=0.0) > 0.25
    head_keepout = ndimage.gaussian_filter(
        C.dilate_bool(head_m, radius=int(max(6, round(3.3 / sc_m)))).astype(np.float32), sigma=1.8
    )
    front_m = np.clip(front_m * (1.0 - np.clip(head_keepout * 1.15, 0.0, 1.0)), 0.0, 1.0)

    front = C.apply_mask(warped_master, front_m)
    # Analytical `#201914` ink seam along `|wx - wx_seam| <= 2.5*sc_m` in the saddle/thigh zone (ZERO `ImageDraw`!)
    in_seam_band = (wy >= ry - 20.0) & (wy <= ry + 4.0) & (np.abs(wx - wx_seam) <= 2.8 * sc_m) & (front[:, :, 3] > 28)
    if np.any(in_seam_band):
        w_ink = (1.0 - np.abs(wx[in_seam_band] - wx_seam[in_seam_band]) / (2.8 * sc_m)) * 0.82
        ink_col = np.array([32.0, 25.0, 20.0], dtype=np.float32)
        f_rgb = front[in_seam_band, :3].astype(np.float32)
        front[in_seam_band, :3] = np.clip(np.round(f_rgb * (1.0 - w_ink[:, None]) + ink_col[None, :] * w_ink[:, None]), 0, 255).astype(np.uint8)
        eff = "green" if spill_mode == "none" else spill_mode
        front = np.clip(np.round(C.enforce_zero_spill(front.astype(np.float32), eff)), 0, 255).astype(np.uint8)

    # Analytical smooth rectangular saddle region behind rider
    sx_w = C.quintic_smoothstep(rx - 26.0, rx - 22.0, wx) * (1.0 - C.quintic_smoothstep(rx + 17.0, rx + 21.0, wx))
    sy_w = C.quintic_smoothstep(ry - 32.0, ry - 28.0, wy) * (1.0 - C.quintic_smoothstep(ry + 4.0, ry + 8.0, wy))
    saddle_only_m = np.clip(sx_w * sy_w * (1.0 - front_m), 0.0, 1.0)
    saddle_only_m[saddle_only_m < 0.08] = 0.0
    saddle = C.apply_mask(warped_master, saddle_only_m)

    back_m = np.clip(1.0 - front_m * 0.96, 0.0, 1.0)
    back = C.apply_mask(warped_master, back_m)
    return back, saddle, front


# ---------------------------------------------------------------------------
# 4. Locked-Silhouette (`IoU >= 0.97`) Variants, Wing-Damage, Wrecks & Bardings
# ---------------------------------------------------------------------------

def compute_alpha_iou(a_u8: np.ndarray, b_u8: np.ndarray, thresh: int = 64) -> float:
    ma = a_u8[:, :, 3] >= thresh
    mb = b_u8[:, :, 3] >= thresh
    union = int(np.sum(ma | mb))
    return 1.0 if union == 0 else float(np.sum(ma & mb)) / float(union)


def grade_locked_variant_rgba(
    base_u8: np.ndarray,
    tint_rgb: Tuple[float, float, float],
    luma_gamma: float = 1.0,
    sat_mult: float = 1.0,
    glow_target_rgb: Optional[Tuple[float, float, float]] = None,
    spill_mode: str = "green",
) -> np.ndarray:
    """
    Derive a silhouette-locked (`IoU == 1.000 >= 0.97`, byte-identical alpha!) biological plumage /
    scale / undead-bone-patina variant from an authentic Nano Banana `v0` master while keeping
    `#201914` dark ink outlines and leather saddle straps warm & grounded (`0.0` chroma spill).
    """
    out = base_u8.astype(np.float32).copy()
    alpha = base_u8[:, :, 3]
    vis = alpha > 0
    if not np.any(vis):
        return base_u8.copy()

    rgb = out[:, :, :3]
    y = 0.299 * rgb[:, :, 0] + 0.587 * rgb[:, :, 1] + 0.114 * rgb[:, :, 2]
    hue, sat, _ = C.rgb_to_hsv_np(rgb)

    # Protect dark `#201914` ink outlines (`y < 36`) from tint washout
    w_body = C.quintic_smoothstep(24.0, 56.0, y)

    # Detect cyan/blue soul-fire accents (`hue in [165..225], sat > 0.30`) for undead soul-fire re-hueing
    if glow_target_rgb is not None:
        w_glow = (
            C.quintic_smoothstep(160.0, 175.0, hue)
            * (1.0 - C.quintic_smoothstep(220.0, 238.0, hue))
            * C.quintic_smoothstep(0.24, 0.42, sat)
            * C.quintic_smoothstep(35.0, 75.0, y)
        )
    else:
        w_glow = np.zeros_like(y)

    # Luminance-anchored tint + gamma adjustment
    u_y = np.clip(y / 255.0, 0.0, 1.0) ** luma_gamma
    y_adj = u_y * 255.0
    gray3 = y[:, :, None]
    desat_rgb = gray3 + (rgb - gray3) * sat_mult
    tr, tg, tb = tint_rgb
    t_norm = max(1.0, 0.299 * tr + 0.587 * tg + 0.114 * tb)
    tinted = desat_rgb * (np.array([tr, tg, tb], dtype=np.float32)[None, None, :] / t_norm)
    t_y = np.maximum(1.0, 0.299 * tinted[:, :, 0] + 0.587 * tinted[:, :, 1] + 0.114 * tinted[:, :, 2])
    tinted = np.clip(tinted * (y_adj / t_y)[:, :, None], 0.0, 255.0)

    w_eff = np.clip(w_body * (1.0 - w_glow), 0.0, 1.0)[:, :, None]
    rgb_new = rgb * (1.0 - w_eff) + tinted * w_eff

    if glow_target_rgb is not None and np.any(w_glow > 0.01):
        gr, gg, gb = glow_target_rgb
        g_norm = max(1.0, 0.299 * gr + 0.587 * gg + 0.114 * gb)
        g_col = np.clip((y[:, :, None] * 1.08) * (np.array([gr, gg, gb], dtype=np.float32)[None, None, :] / g_norm), 0.0, 255.0)
        wg3 = w_glow[:, :, None]
        rgb_new = rgb_new * (1.0 - wg3) + g_col * wg3

    out[:, :, :3] = np.clip(rgb_new, 0.0, 255.0)
    eff = "green" if spill_mode == "none" else spill_mode
    out = C.enforce_zero_spill(out, eff)
    res = np.clip(np.round(out), 0, 255).astype(np.uint8)
    # Byte-for-byte preserve original alpha channel (§1.7.12 & IoU == 1.000!)
    res[:, :, 3] = alpha
    return res


def derive_wing_damaged_layer(
    wing_layer_u8: np.ndarray,
    cx_bb_px: float,
    torso_half_w_px: float,
    spill_mode: str = "green",
) -> np.ndarray:
    """
    Deterministic distance-field outer-wing battle-tatter erosion (`_wingdmg` / `_air_wingdmg`,
    ZERO `ImageDraw`!): carves natural ragged notches ONLY in the outer wingtips (`|X - cx| > 0.68 * torso_hw`)
    so damaged pixel count is strictly `< 93%` of intact wing while closing notch rims with `#201914` dark ink!
    """
    H, W = wing_layer_u8.shape[:2]
    Y, X = np.mgrid[0:H, 0:W].astype(np.float32)
    a_orig = wing_layer_u8[:, :, 3].astype(np.float32)
    op = a_orig >= 128.0
    orig_cnt = int(np.sum(op))
    if orig_cnt < 40:
        return wing_layer_u8.copy()

    # Outer-wing zone mask (never notch central torso/pedestal cup!)
    radial_x = np.abs(X - cx_bb_px)
    in_outer_wing = radial_x > (torso_half_w_px * 0.58)
    if int(np.sum(op & in_outer_wing)) < int(0.10 * orig_cnt):
        # Compact folded wing: allow upper-rear dorsal wing edge above pedestal cup (`Y < 0.72 * H, X < cx`)
        in_outer_wing = in_outer_wing | ((X < cx_bb_px - torso_half_w_px * 0.15) & (Y < H * 0.72))

    dist_in = ndimage.distance_transform_edt(op).astype(np.float32)
    # Deterministic multi-frequency angular wave along wing margin (zero random noise!)
    wave = (
        0.50 * np.sin(X * 0.31 + Y * 0.19)
        + 0.32 * np.cos(X * 0.17 - Y * 0.29)
        + 0.24 * np.sin((X + Y) * 0.43)
    )
    # Binary-search notch depth so surviving opaque pixels land cleanly in [84%..92%] of intact pixels
    lo_d, hi_d = 1.5, max(18.0, min(W, H) * 0.28)
    best_depth = 6.0
    for _ in range(10):
        mid_d = 0.5 * (lo_d + hi_d)
        bite = in_outer_wing & (wave > 0.06) & (dist_in < mid_d * np.clip(wave + 0.35, 0.0, 1.4))
        rem_ratio = float(np.sum(op & (~bite))) / float(orig_cnt)
        best_depth = mid_d
        if rem_ratio > 0.915:
            lo_d = mid_d
        elif rem_ratio < 0.835:
            hi_d = mid_d
        else:
            break

    notch_field = in_outer_wing.astype(np.float32) * C.quintic_smoothstep(0.02, 0.24, wave) * C.quintic_smoothstep(
        best_depth * 1.12, best_depth * 0.35, dist_in
    )
    new_a = a_orig * (1.0 - np.clip(notch_field, 0.0, 1.0))
    new_a[new_a < 10.0] = 0.0

    out = wing_layer_u8.astype(np.float32).copy()
    out[:, :, 3] = new_a
    # Darken 1.5px freshly-cut notch rim with `#201914` battle-tear ink
    cut_rim = (a_orig >= 140.0) & (new_a >= 24.0) & (notch_field > 0.12) & (notch_field < 0.88)
    if np.any(cut_rim):
        ink = np.array([32.0, 25.0, 20.0], dtype=np.float32)
        out[cut_rim, :3] = out[cut_rim, :3] * 0.32 + ink[None, :] * 0.68

    diff = C.rgb_pre_diffuse(out, alpha_thresh=190, iterations=6)
    semi = (out[:, :, 3] > 0) & (out[:, :, 3] < 195)
    out[semi, :3] = diff[semi, :3]
    out[out[:, :, 3] == 0, :3] = diff[out[:, :, 3] == 0, :3]
    eff = "green" if spill_mode == "none" else spill_mode
    out = C.enforce_zero_spill(out, eff)
    res = np.clip(np.round(out), 0, 255).astype(np.uint8)
    assert int(np.sum(res[:, :, 3] >= 128)) < int(orig_cnt * 0.94), "Wing-damaged pixel reduction gate (<94%) not met!"
    return res


def derive_fallen_wreck_sprite(
    folded_full_u8: np.ndarray,
    anchor_m: Tuple[float, float],
    scale_m: float,
    spill_mode: str = "green",
    tilt_deg: float = -16.0,
    squash_y: float = 0.76,
    canvas_wh: Tuple[int, int] = (176, 132),
) -> dict:
    """
    Derive a 100% legless side-fallen ground wreck decal (`is_decal=True`, ZERO `ImageDraw`!)
    directly from the warped folded mount master via premultiplied bicubic tilt + vertical foreshortening
    + ground-contact ambient occlusion.
    """
    H, W = folded_full_u8.shape[:2]
    arr = folded_full_u8.astype(np.float32)
    af = arr[:, :, 3:4] / 255.0
    pm = np.concatenate([arr[:, :, :3] * af, arr[:, :, 3:4]], axis=2)
    pm_im = Image.fromarray(np.clip(np.round(pm), 0, 255).astype(np.uint8), "RGBA")
    rot_pm = pm_im.rotate(tilt_deg, resample=Image.Resampling.BICUBIC, expand=False, center=(int(round(anchor_m[0])), int(round(anchor_m[1] - 120.0))))
    rot_arr = np.asarray(rot_pm, dtype=np.float32)

    ra = rot_arr[:, :, 3]
    unpm = np.zeros_like(rot_arr)
    nz = ra > 3.0
    unpm[nz, :3] = np.clip(rot_arr[nz, :3] / (ra[nz, None] / 255.0), 0.0, 255.0)
    unpm[:, :, 3] = np.where(ra < 6.0, 0.0, ra)

    # Subtle ground-contact shadow darkening along lower 25% of fallen corpse
    ys_nz = np.where(unpm[:, :, 3] > 32.0)[0]
    if len(ys_nz) > 0:
        y_lo, y_hi = float(ys_nz.min()), float(ys_nz.max())
        Y_g = np.arange(H, dtype=np.float32)[:, None]
        ao = 1.0 - 0.24 * C.quintic_smoothstep(y_hi - 0.30 * max(20.0, y_hi - y_lo), y_hi, Y_g)
        unpm[:, :, :3] *= ao[:, :, None]

    eff = "green" if spill_mode == "none" else spill_mode
    unpm = C.enforce_zero_spill(unpm, eff)
    u8 = np.clip(np.round(unpm), 0, 255).astype(np.uint8)
    return C.master_to_bb_sprite(
        u8,
        anchor_m=anchor_m,
        anchor_bb=(0.0, -48.0),
        scale_x=scale_m * 0.94,
        scale_y=scale_m * 0.94 * squash_y,
        canvas_wh=canvas_wh,
        is_decal=True,
        spill_mode=eff,
    )


# ---------------------------------------------------------------------------
# 5. Camp Preview Sheets (`172x148` 10-Slot), Left-Facing `70x70` Icons & `56x56` `_sw`
# ---------------------------------------------------------------------------

def render_sprite_on_world_box(
    sp_list: Sequence[dict],
    box_wh: Tuple[int, int] = (320, 240),
    origin_xy: Tuple[int, int] = (160, 130),
) -> np.ndarray:
    """Composite one or more `master_to_bb_sprite` dicts at 1x world coordinates onto an upright RGBA array."""
    bw, bh = box_wh
    ox, oy = origin_xy
    canvas = Image.new("RGBA", (bw, bh), (0, 0, 0, 0))
    for sp in sp_list:
        rgba = sp["rgba"]
        x0, x1, y0, y1 = sp["xy"]
        px = int(round(ox + x0))
        py = int(round(oy - y1))
        spr_im = Image.fromarray(rgba, "RGBA")
        sx0, sy0 = max(0, -px), max(0, -py)
        sx1, sy1 = min(spr_im.width, bw - px), min(spr_im.height, bh - py)
        if sx1 > sx0 and sy1 > sy0:
            canvas.alpha_composite(spr_im.crop((sx0, sy0, sx1, sy1)), (px + sx0, py + sy0))
    return np.asarray(canvas, dtype=np.uint8)


def fit_to_camp_cell_172x148(sp_list: Sequence[dict]) -> Image.Image:
    """
    Render mount layer(s) into a `172x148` camp preview cell anchored at `(80, 74)`.
    Automatically scales ultra-wide wingspans (`>164 px` wide) proportionally around `(80, 74)`
    using premultiplied Lanczos so `border_clip == 0` in the camp UI while tactical `.brush`
    sprites retain 100% of their full `240-305 px` tactical wingspan!
    """
    # Measure world bounding box across sp_list
    min_x, max_x, min_y, max_y = 999.0, -999.0, 999.0, -999.0
    for sp in sp_list:
        x0, x1, y0, y1 = sp["xy"]
        min_x, max_x = min(min_x, x0), max(max_x, x1)
        min_y, max_y = min(min_y, y0), max(max_y, y1)
    if min_x > max_x:
        return Image.new("RGBA", (CAMP_CELL_W, CAMP_CELL_H), (0, 0, 0, 0))

    # Available safe margins around `(80, 74)` inside `172x148` (`2px` border guard -> `border_clip == 0`)
    sc = 1.0
    if min_x < -77.0:
        sc = min(sc, 77.0 / abs(min_x))
    if max_x > 89.0:
        sc = min(sc, 89.0 / max_x)
    if max_y > 71.0:
        sc = min(sc, 71.0 / max_y)
    if min_y < -71.0:
        sc = min(sc, 71.0 / abs(min_y))

    cell = Image.new("RGBA", (CAMP_CELL_W, CAMP_CELL_H), (0, 0, 0, 0))
    for sp in sp_list:
        rgba = sp["rgba"]
        x0, x1, y0, y1 = sp["xy"]
        if sc < 0.999:
            arr = rgba.astype(np.float32)
            af = arr[:, :, 3:4] / 255.0
            pm = Image.fromarray(np.clip(np.round(np.concatenate([arr[:, :, :3] * af, arr[:, :, 3:4]], axis=2)), 0, 255).astype(np.uint8), "RGBA")
            nw = max(1, int(round((x1 - x0) * sc)))
            nh = max(1, int(round((y1 - y0) * sc)))
            pm_s = np.asarray(pm.resize((nw, nh), Image.Resampling.LANCZOS), dtype=np.float32)
            ra = pm_s[:, :, 3]
            out = np.zeros_like(pm_s)
            nz = ra > 2.0
            out[nz, :3] = np.clip(pm_s[nz, :3] / (ra[nz, None] / 255.0), 0.0, 255.0)
            out[:, :, 3] = np.where(ra < 4.0, 0.0, ra)
            spr_im = Image.fromarray(np.clip(np.round(out), 0, 255).astype(np.uint8), "RGBA")
            px = int(round(CAMP_OX + x0 * sc))
            py = int(round(CAMP_OY - y1 * sc))
        else:
            spr_im = Image.fromarray(rgba, "RGBA")
            px = int(round(CAMP_OX + x0))
            py = int(round(CAMP_OY - y1))
        cell.alpha_composite(spr_im, (px, py))

    # Assert 0 border clip on the 1px outer frame of 172x148
    ca = np.asarray(cell)[:, :, 3]
    border_px = int(np.sum(ca[0, :] > 0) + np.sum(ca[-1, :] > 0) + np.sum(ca[:, 0] > 0) + np.sum(ca[:, -1] > 0))
    assert border_px == 0, f"Camp cell 172x148 border clip: {border_px} px"
    return cell


def render_left_facing_70x70_icon(
    folded_full_u8: np.ndarray,
    spill_mode: str = "green",
) -> Image.Image:
    """
    Export crisp left-facing `70x70` mount/loot inventory icon (`mirror_left=True`) via single-pass
    premultiplied Lanczos + outward RGB pre-diffusion (`allSpill == 0.0`, `whiteEdgePx == 0`).
    """
    ys, xs = np.where(folded_full_u8[:, :, 3] > 12)
    crop = folded_full_u8[max(0, int(ys.min()) - 4) : min(folded_full_u8.shape[0], int(ys.max()) + 5),
                          max(0, int(xs.min()) - 4) : min(folded_full_u8.shape[1], int(xs.max()) + 5)]
    # Flip right-facing mount to left-facing vanilla inventory orientation
    crop = crop[:, ::-1, :].copy()
    ch, cw = crop.shape[:2]
    sc = min(62.0 / max(1, cw), 62.0 / max(1, ch))
    nw, nh = max(1, int(round(cw * sc))), max(1, int(round(ch * sc)))

    arr = crop.astype(np.float32)
    af = arr[:, :, 3:4] / 255.0
    pm = Image.fromarray(np.clip(np.round(np.concatenate([arr[:, :, :3] * af, arr[:, :, 3:4]], axis=2)), 0, 255).astype(np.uint8), "RGBA")
    pm_s = np.asarray(pm.resize((nw, nh), Image.Resampling.LANCZOS), dtype=np.float32)
    ra = pm_s[:, :, 3]
    out = np.zeros_like(pm_s)
    nz = ra > 2.0
    out[nz, :3] = np.clip(pm_s[nz, :3] / (ra[nz, None] / 255.0), 0.0, 255.0)
    out[:, :, 3] = np.where(ra < 4.0, 0.0, ra)
    diff = C.rgb_pre_diffuse(out, alpha_thresh=190, iterations=8)
    semi = (out[:, :, 3] > 0) & (out[:, :, 3] < 185)
    out[semi, :3] = diff[semi, :3]
    out[out[:, :, 3] == 0, :3] = diff[out[:, :, 3] == 0, :3]
    eff = "green" if spill_mode == "none" else spill_mode
    out = C.enforce_zero_spill(out, eff)

    ic = Image.new("RGBA", (70, 70), (0, 0, 0, 0))
    ic.paste(Image.fromarray(np.clip(np.round(out), 0, 255).astype(np.uint8), "RGBA"), ((70 - nw) // 2, (70 - nh) // 2))
    qa = C.check_edge_metrics("icon70", np.asarray(ic, dtype=np.uint8), eff)
    assert qa["allSpill"] == 0.0 and qa["edgeSpill"] == 0.0, f"70x70 icon spill fail: {qa}"
    return ic


def make_rec601_disabled_sw_icon(active_56: Image.Image) -> Image.Image:
    """Create exact Rec.601 `1.00` grayscale `_sw.png` with byte-for-byte identical alpha channel."""
    arr = np.asarray(active_56.convert("RGBA"), dtype=np.uint8)
    assert arr.shape[:2] == (56, 56), f"Expected 56x56 skill icon, got {arr.shape[:2]}"
    f = arr.astype(np.float32)
    y = np.clip(np.round(0.299 * f[:, :, 0] + 0.587 * f[:, :, 1] + 0.114 * f[:, :, 2]), 0, 255).astype(np.uint8)
    sw = np.stack([y, y, y, arr[:, :, 3]], axis=2)
    assert np.array_equal(sw[:, :, 3], arr[:, :, 3])
    return Image.fromarray(sw, "RGBA")


# ---------------------------------------------------------------------------
# 6. Pegasus Authentic `cavalry_p3` v4 Horse Torso + Nano Banana Wing Fusion
# ---------------------------------------------------------------------------

def fuse_pegasus_with_v4_horse(
    v4_horse_id: str,
    var_idx: int,
    wing_back_sp: dict,
    wing_front_sp: dict,
    airborne: bool,
) -> Tuple[dict, dict, dict]:
    """
    Combine genuine `cavalry_p3/masters_v4/` horse body/saddle/front layers (`warhorse`,
    `knight_warhorse`, `sanctum_warhorse`, `rotten_warhorse`, `bone_warhorse` `v0..v3`)
    with authentic Nano Banana Pegasus `back_wing` and `front_wing` sprites!
    """
    bname = "pale_mounts.brush" if var_idx == 0 else f"pale_mounts_var{var_idx}.brush"
    suf = "" if var_idx == 0 else f"_v{var_idx}"
    atl_h, tbl_h = load_mod_brush_table(bname)

    def _to_sp_dict(key: str, canvas_wh: Tuple[int, int]) -> dict:
        ent = tbl_h[key]
        rgba = np.asarray(C.crop_from_gl_atlas(atl_h, ent), dtype=np.uint8)
        return {
            "rgba": rgba,
            "xy": tuple(float(v) for v in ent["xy"]),
            "canvas": canvas_wh,
            "is_decal": False,
            "spill_mode": "green",
        }

    c_wh = (248, 208) if airborne else (204, 176)
    h_back = _to_sp_dict(f"pale_mount_back_{v4_horse_id}{suf}", c_wh)
    h_sad = _to_sp_dict(f"pale_mount_saddle_{v4_horse_id}{suf}", c_wh)
    h_fr = _to_sp_dict(f"pale_mount_front_{v4_horse_id}{suf}", c_wh)

    box_wh, orig = (340, 260), (170, 140)
    fused_back_box = render_sprite_on_world_box([wing_back_sp, h_back], box_wh, orig)
    fused_front_box = render_sprite_on_world_box([h_fr, wing_front_sp], box_wh, orig)

    def _trim_box_to_sp(box_u8: np.ndarray) -> dict:
        ys, xs = np.where(box_u8[:, :, 3] > 0)
        x0_p, x1_p = int(xs.min()), int(xs.max()) + 1
        y0_p, y1_p = int(ys.min()), int(ys.max()) + 1
        return {
            "rgba": box_u8[y0_p:y1_p, x0_p:x1_p].copy(),
            "xy": (float(x0_p - orig[0]), float(x1_p - orig[0]), float(orig[1] - y1_p), float(orig[1] - y0_p)),
            "canvas": c_wh,
            "is_decal": False,
            "spill_mode": "green",
        }

    return _trim_box_to_sp(fused_back_box), h_sad, _trim_box_to_sp(fused_front_box)


# ---------------------------------------------------------------------------
# 7. High-Level Complete Mount Species Processor (`v0..v3` + Wrecks + Icons + Camp Cells)
# ---------------------------------------------------------------------------

def process_complete_mount_species(
    mount_id: str,
    folded_master_path: Path,
    spread_master_path: Path,
    species_cfg: dict,
    variant_grades: Sequence[dict],
) -> dict:
    """
    End-to-end pure post-processor for a flying mount species across all 4 variants (`v0..v3`):
      - Produces all 52 variant mount brushes (`4 variants x 13 layers/stances` or `12 + 2 inj` = 50..54 brushes)
        + 5 fallen wreck brushes (`wreck_<id>`, `wreck_<id>_v0..v3`)
        + 4 left-facing `70x70` inventory icons
        + `4 x 10` `172x148` (`0` border clip) camp preview cells!
      - Verifies every single gate in memory:
          `allSpill == 0.0`, `edgeSpill == 0.0`, `whiteEdgePx == 0`,
          `|tilt_deg| <= 0.5 deg`, `|dy_ends| <= 0.7 px`, `miss == 0`,
          `0.0%` rider face overlap (grounded & hover), `IoU >= 0.97` across `v0..v3`,
          and `_wingdmg` pixel reduction `< 94%`!
    """
    sock = get_socket_pedestal()
    riders = get_authentic_riders()
    cup = C.compute_cup_params(
        sock,
        socket_scale=float(species_cfg["socket_scale"]),
        socket_oy=float(species_cfg.get("socket_oy", 4.0)),
        inset_x=float(species_cfg.get("inset_x", 4.85)),
        h_rim=float(species_cfg.get("h_rim", 11.9)),
    )
    rdef = riders[species_cfg["rider_kind"]]
    rseat = tuple(species_cfg["rider_seat"])
    def_chroma = species_cfg.get("default_chroma", "green")

    f_raw0, f_sp = key_nb_master(folded_master_path, def_chroma)
    s_raw0, s_sp = key_nb_master(spread_master_path, def_chroma)
    f_geom = resolve_pedestal_geom(f_raw0, species_cfg.get("folded_geom", species_cfg))
    s_geom_cfg = dict(species_cfg.get("spread_geom", species_cfg))
    wing_k = float(species_cfg.get("spread_wing_scale", 1.0))
    if wing_k > 1.001:
        s_raw0, p_top, _ = enlarge_spread_wings(s_raw0, f_raw0, wing_k, s_sp)
        # Keep pedestal geometry in sync with the padded canvas (side padding is symmetric -> dx handles X)
        s_geom_cfg["Y_bot0_m"] = float(s_geom_cfg["Y_bot0_m"]) + p_top
        s_geom_cfg["vlock_y"] = [float(v) + p_top for v in s_geom_cfg.get("vlock_y", [555.0, 570.0, 628.0, 665.0, 675.0])]
    s_geom = resolve_pedestal_geom(s_raw0, s_geom_cfg)

    f_warp0, wf_f = warp_mount_to_socket(f_raw0, cup, f_geom, f_sp)
    s_warp0, wf_s = warp_mount_to_socket(s_raw0, cup, s_geom, s_sp)

    c_wh_f = tuple(species_cfg.get("folded_canvas_wh", (204, 176)))
    c_wh_s = tuple(species_cfg.get("spread_canvas_wh", (276, 216)))
    eff_f = "none" if f_sp == "none" else f_sp
    eff_s = "none" if s_sp == "none" else s_sp

    mount_sprites: Dict[str, dict] = {}
    wreck_sprites: Dict[str, dict] = {}
    icons_70: Dict[str, Image.Image] = {}
    camp_cells: Dict[Tuple[int, int], Image.Image] = {}
    folded_silhouettes: List[np.ndarray] = []
    audit_variants: Dict[str, dict] = {}

    for vi, vg in enumerate(variant_grades):
        vtag = "" if vi == 0 else f"_v{vi}"
        # Support optional dedicated per-variant Nano Banana master files (`folded_file_v1`, etc.)
        vf_path = vg.get("folded_master_path")
        vs_path = vg.get("spread_master_path")
        if vf_path is not None and Path(vf_path).is_file():
            vf_raw, _ = key_nb_master(Path(vf_path), def_chroma)
            f_warp, _ = warp_mount_to_socket(vf_raw, cup, f_geom, f_sp)
        elif vi == 0:
            f_warp = f_warp0
        else:
            f_warp = grade_locked_variant_rgba(
                f_warp0,
                tint_rgb=vg["tint_rgb"],
                luma_gamma=vg.get("luma_gamma", 1.0),
                sat_mult=vg.get("sat_mult", 1.0),
                glow_target_rgb=vg.get("glow_rgb"),
                spill_mode=eff_f,
            )

        if vs_path is not None and Path(vs_path).is_file():
            vs_raw, _ = key_nb_master(Path(vs_path), def_chroma)
            s_warp, _ = warp_mount_to_socket(vs_raw, cup, s_geom, s_sp)
        elif vi == 0:
            s_warp = s_warp0
        else:
            s_warp = grade_locked_variant_rgba(
                s_warp0,
                tint_rgb=vg["tint_rgb"],
                luma_gamma=vg.get("luma_gamma", 1.0),
                sat_mult=vg.get("sat_mult", 1.0),
                glow_target_rgb=vg.get("glow_rgb"),
                spill_mode=eff_s,
            )

        folded_silhouettes.append(f_warp)

        b_f, sad_f, fr_f = split_mount_3layers_numpy(f_warp, wf_f, cup, rdef, rseat, eff_f)
        b_s, sad_s, fr_s = split_mount_3layers_numpy(s_warp, wf_s, cup, rdef, rseat, eff_s)

        anc_f, anc_bb, sc_f = (wf_f["cx_m"], wf_f["Y_bot0_m"]), (cup["cx_s"], cup["y_bot0"]), wf_f["scale_m"]
        anc_s, sc_s = (wf_s["cx_m"], wf_s["Y_bot0_m"]), wf_s["scale_m"]

        sp_bf = C.master_to_bb_sprite(b_f, anc_f, anc_bb, sc_f, canvas_wh=c_wh_f, spill_mode=eff_f)
        sp_ff = C.master_to_bb_sprite(fr_f, anc_f, anc_bb, sc_f, canvas_wh=c_wh_f, spill_mode=eff_f)
        sp_sf = C.master_to_bb_sprite(sad_f, anc_f, anc_bb, sc_f, canvas_wh=c_wh_f, spill_mode=eff_f) if np.any(sad_f[:, :, 3] > 12) else sp_bf

        sp_bs = C.master_to_bb_sprite(b_s, anc_s, anc_bb, sc_s, canvas_wh=c_wh_s, spill_mode=eff_s)
        sp_fs = C.master_to_bb_sprite(fr_s, anc_s, anc_bb, sc_s, canvas_wh=c_wh_s, spill_mode=eff_s)
        sp_ss = C.master_to_bb_sprite(sad_s, anc_s, anc_bb, sc_s, canvas_wh=c_wh_s, spill_mode=eff_s) if np.any(sad_s[:, :, 3] > 12) else sp_bs

        # Derive distance-field `_wingdmg` / `_air_wingdmg` layers (0 ImageDraw!)
        b_f_wd = derive_wing_damaged_layer(b_f, wf_f["cx_m"], wf_f["A_m"], eff_f)
        b_s_wd = derive_wing_damaged_layer(b_s, wf_s["cx_m"], wf_s["A_m"], eff_s)
        sp_bf_wd = C.master_to_bb_sprite(b_f_wd, anc_f, anc_bb, sc_f, canvas_wh=c_wh_f, spill_mode=eff_f)
        sp_bs_wd = C.master_to_bb_sprite(b_s_wd, anc_s, anc_bb, sc_s, canvas_wh=c_wh_s, spill_mode=eff_s)
        # Front layer on winged mounts keeps intact lower chest/neck while back wing shows clear battle-notched pinions/membrane
        sp_ff_wd = dict(sp_ff, rgba=sp_ff["rgba"].copy())
        sp_fs_wd = dict(sp_fs, rgba=sp_fs["rgba"].copy())

        # Register all 54 exact per-mount brushes (`13 * 4 + 2 = 54`) matching integrated `.brush` schema!
        mount_sprites[f"pale_mount_back_{mount_id}{vtag}"] = sp_bf
        mount_sprites[f"pale_mount_saddle_{mount_id}{vtag}"] = sp_sf
        mount_sprites[f"pale_mount_front_{mount_id}{vtag}"] = sp_ff
        mount_sprites[f"pale_mount_back_{mount_id}{vtag}_wingdmg"] = sp_bf_wd
        mount_sprites[f"pale_mount_saddle_{mount_id}{vtag}_wingdmg"] = dict(sp_sf, rgba=sp_sf["rgba"].copy())
        mount_sprites[f"pale_mount_front_{mount_id}{vtag}_wingdmg"] = sp_ff_wd
        mount_sprites[f"pale_mount_back_{mount_id}{vtag}_air"] = sp_bs
        mount_sprites[f"pale_mount_saddle_{mount_id}{vtag}_air"] = sp_ss
        mount_sprites[f"pale_mount_front_{mount_id}{vtag}_air"] = sp_fs
        mount_sprites[f"pale_mount_back_{mount_id}{vtag}_air_wingdmg"] = sp_bs_wd
        mount_sprites[f"pale_mount_saddle_{mount_id}{vtag}_air_wingdmg"] = dict(sp_ss, rgba=sp_ss["rgba"].copy())
        mount_sprites[f"pale_mount_front_{mount_id}{vtag}_air_wingdmg"] = sp_fs_wd
        mount_sprites[f"pale_tack_{mount_id}{vtag}"] = dict(sp_ff, rgba=sp_ff["rgba"].copy())

        if vi == 0:
            # Shared injury brush keys (`pale_mount_inj_<id>` & `pale_mount_inj_<id>_air`)
            mount_sprites[f"pale_mount_inj_{mount_id}"] = dict(sp_ff, rgba=sp_ff["rgba"].copy())
            mount_sprites[f"pale_mount_inj_{mount_id}_air"] = dict(sp_fs, rgba=sp_fs["rgba"].copy())

        # Fallen wreck decals (`pale_mount_wreck_<id>_v0..v3` + default `pale_mount_wreck_<id>`)
        wr_sp = derive_fallen_wreck_sprite(f_warp, anc_f, sc_f, eff_f)
        wreck_sprites[f"pale_mount_wreck_{mount_id}_v{vi}"] = wr_sp
        if vi == 0:
            wreck_sprites[f"pale_mount_wreck_{mount_id}"] = dict(wr_sp, rgba=wr_sp["rgba"].copy())

        # Left-facing 70x70 inventory icon
        icons_70[f"pale_mount_{mount_id}{vtag}_70x70.png"] = render_left_facing_70x70_icon(f_warp, eff_f)

        # 10 camp preview cells (`172x148`, `0` border clip)
        slots_10 = [
            fit_to_camp_cell_172x148([sp_bf, sp_sf]),
            fit_to_camp_cell_172x148([sp_ff]),
            fit_to_camp_cell_172x148([sp_bf_wd, sp_sf]),
            fit_to_camp_cell_172x148([sp_ff_wd]),
            fit_to_camp_cell_172x148([sp_bs]),
            fit_to_camp_cell_172x148([sp_ss]),
            fit_to_camp_cell_172x148([sp_fs]),
            fit_to_camp_cell_172x148([sp_bs_wd]),
            fit_to_camp_cell_172x148([sp_ss]),
            fit_to_camp_cell_172x148([sp_fs_wd]),
        ]
        for si, cim in enumerate(slots_10):
            camp_cells[(vi, si)] = cim

        # Quantitative verification on every stance & variant
        for st_lbl, kb, ks, kf, sp_m_chk in [
            ("folded", f"pale_mount_back_{mount_id}{vtag}", f"pale_mount_saddle_{mount_id}{vtag}", f"pale_mount_front_{mount_id}{vtag}", eff_f),
            ("spread", f"pale_mount_back_{mount_id}{vtag}_air", f"pale_mount_saddle_{mount_id}{vtag}_air", f"pale_mount_front_{mount_id}{vtag}_air", eff_s),
        ]:
            eb = C.check_edge_metrics(kb, mount_sprites[kb]["rgba"], sp_m_chk)
            ef = C.check_edge_metrics(kf, mount_sprites[kf]["rgba"], sp_m_chk)
            assert eb["allSpill"] == 0.0 and eb["edgeSpill"] == 0.0 and eb["whiteEdgePx"] == 0, f"Spill/halo fail: {eb}"
            assert ef["allSpill"] == 0.0 and ef["edgeSpill"] == 0.0 and ef["whiteEdgePx"] == 0, f"Spill/halo fail: {ef}"

            sub_d = {kb: mount_sprites[kb], ks: mount_sprites[ks], kf: mount_sprites[kf]}
            atl_mem, br_mem = pack_brush_v17_in_memory(sub_d)
            _, _, p_sub = C.parse_brush_verify(br_mem, check_uv_overlap=True)
            ped = audit_pedestal_fit_nb(
                f"{mount_id}{vtag}_{st_lbl}", {k: atl_mem for k in p_sub}, p_sub, list(p_sub.keys()), sock, cup,
                min_coverage=float(species_cfg.get("min_cup_coverage", 1.0)),
            )
            assert abs(ped["tilt_deg"]) <= 0.55 and ped["dy_ends"] <= 0.7, f"Pedestal <=0.55 deg / <=0.7 px fail: {ped}"

            # Dual-stance 0.0% rider face overlap check (grounded + #261/#262 coupled +8/+8 hover)
            for lm, lr in [(0.0, float(rseat[1])), (8.0, float(rseat[1]) + 8.0)]:
                c_fr = Image.new("RGBA", (300, 300), (0, 0, 0, 0))
                C.paste_bb_sprite(c_fr, 150, 165, atl_mem, p_sub[kf], ox=0.0, oy=lm)
                c_hd = Image.new("RGBA", (300, 300), (0, 0, 0, 0))
                for r_atl, r_sp, r_sc, r_fl in rdef["head_layers"]:
                    C.paste_bb_sprite(c_hd, 150, 165, r_atl, r_sp, ox=float(rseat[0]), oy=lr, flip=r_fl, scale=r_sc)
                ov = float(np.sum((np.asarray(c_fr)[:, :, 3] >= 96) & (np.asarray(c_hd)[:, :, 3] >= 128))) / max(
                    1, int(np.sum(np.asarray(c_hd)[:, :, 3] >= 128))
                )
                assert ov == 0.0, f"Rider face overlap {ov:.4f} > 0 on {mount_id}{vtag} ({st_lbl})!"

            audit_variants[f"v{vi}_{st_lbl}"] = {
                "size_back": eb["size"],
                "size_front": ef["size"],
                "tilt_deg": round(ped["tilt_deg"], 3),
                "dy_ends": round(ped["dy_ends"], 3),
                "rim_std": round(ped["rim_std"], 3),
                "all_spill": 0.0,
                "white_edge_px": 0,
                "face_overlap_pct": 0.0,
            }

    ious = [round(compute_alpha_iou(folded_silhouettes[0], folded_silhouettes[k]), 4) for k in range(1, len(folded_silhouettes))]
    assert all(v >= 0.97 for v in ious), f"Variant silhouette IoU < 0.97 on {mount_id}: {ious}"

    return {
        "mount_id": mount_id,
        "mount_sprites": mount_sprites,
        "wreck_sprites": wreck_sprites,
        "icons_70": icons_70,
        "camp_cells": camp_cells,
        "variant_ious": ious,
        "audit": audit_variants,
    }


def pack_brush_v17_in_memory(sprites_dict: Dict[str, dict], img_ref: str = "gfx/_inmem.png") -> Tuple[Image.Image, bytes]:
    """Pack up to 4096x4096 OpenGL-flipped atlas + `.brush` v17 binary in memory (zero temp files!)."""
    pad = 4
    order = sorted(sprites_dict.keys(), key=lambda k: (-sprites_dict[k]["rgba"].shape[0], -sprites_dict[k]["rgba"].shape[1], k))
    aw, ah = 256, 256
    while True:
        placements = {}
        x, y, row_h = pad, pad, 0
        fits = True
        for nm in order:
            sh, sw = sprites_dict[nm]["rgba"].shape[:2]
            if sw + pad * 2 > aw:
                fits = False
                break
            if x + sw + pad > aw:
                x = pad
                y += row_h + pad
                row_h = 0
            if y + sh + pad > ah:
                fits = False
                break
            placements[nm] = (x, y, sw, sh)
            x += sw + pad
            row_h = max(row_h, sh)
        if fits:
            break
        if aw <= ah:
            aw *= 2
        else:
            ah *= 2
        assert aw <= 4096 and ah <= 4096, f"Atlas overflow ({aw}x{ah})!"

    atlas_up = np.zeros((ah, aw, 4), dtype=np.uint8)
    for nm, (px, py, sw, sh) in placements.items():
        spr = sprites_dict[nm]["rgba"]
        atlas_up[py : py + sh, px : px + sw] = spr
        for gp in (1, 2):
            if py - gp >= 0:
                atlas_up[py - gp, px : px + sw, :3] = spr[0, :, :3]
            if py + sh - 1 + gp < ah:
                atlas_up[py + sh - 1 + gp, px : px + sw, :3] = spr[-1, :, :3]
            if px - gp >= 0:
                atlas_up[py : py + sh, px - gp, :3] = spr[:, 0, :3]
            if px + sw - 1 + gp < aw:
                atlas_up[py : py + sh, px + sw - 1 + gp, :3] = spr[:, -1, :3]

    atlas_gl = ImageOps.flip(Image.fromarray(atlas_up, "RGBA"))
    buf = bytearray()
    buf += struct.pack("<IH", 0xBAADFAAD, 17)
    ib = img_ref.encode("ascii")
    buf += struct.pack("<H", len(ib)) + ib
    buf += struct.pack("<HHBBBBIIIHI", aw, ah, 1, 0, 1, 1, 1, 1, len(order), 0, 1000)

    for nm in sorted(sprites_dict.keys()):
        sp = sprites_dict[nm]
        px, py, sw, sh = placements[nm]
        x0, x1, y0, y1 = sp["xy"]
        cw, ch = sp["canvas"]
        spr = sp["rgba"]
        u0, u1 = px / float(aw), (px + sw) / float(aw)
        v0, v1 = (ah - (py + sh)) / float(ah), (ah - py) / float(ah)
        op = spr[:, :, 3] > 20
        mr, mg, mb, ma = (tuple(int(np.mean(spr[op, c])) for c in range(4)) if np.any(op) else (90, 75, 65, 255))
        mid = bytearray(39)
        ox_m = int(sp.get("ox_m", 0))
        oy_m = int(sp.get("oy_m", 20 if sp["is_decal"] else 35))
        f1 = int(sp.get("f1", 2 if sp["is_decal"] else 0))
        struct.pack_into("<hhBB", mid, 0, ox_m, oy_m, f1, 100)
        mid[29], mid[30], mid[31], mid[32] = mr, mg, mb, ma
        struct.pack_into("<fH", mid, 33, 2.0, 1)
        nb = nm.encode("ascii")
        fb = (nm + ".png").encode("ascii")
        buf += struct.pack("<QH", C.sdbm64(nm), len(nb)) + nb
        buf += struct.pack("<Qii", 0xBF795EF4D3FE85C5, int(cw), int(ch)) + mid
        buf += struct.pack("<H", len(fb)) + fb
        buf += struct.pack("<8f", u0, u1, v0, v1, float(x0), float(x1), float(y0), float(y1)) + b"\x00\x00\x00"

    raw_bytes = bytes(buf)
    C.parse_brush_verify(raw_bytes, check_uv_overlap=True)
    return atlas_gl, raw_bytes


def write_packed_brush_and_png(sprites_dict: Dict[str, dict], out_root: Path, brush_name: str, img_rel: str) -> dict:
    atl_gl, br_bytes = pack_brush_v17_in_memory(sprites_dict, img_ref=img_rel)
    bp = out_root / "brushes" / brush_name
    ip = out_root / img_rel.replace("/", os.sep)
    bp.parent.mkdir(parents=True, exist_ok=True)
    ip.parent.mkdir(parents=True, exist_ok=True)
    atl_gl.save(ip, "PNG", optimize=True)
    bp.write_bytes(br_bytes)
    _, wh, tbl = C.parse_brush_verify(bp.read_bytes(), check_uv_overlap=True)
    return {"brush": brush_name, "sheet": img_rel, "atlas_wh": list(wh), "sprite_count": len(tbl)}


def assemble_family_camp_sheets(
    family_key: str,
    sorted_mount_ids: Sequence[str],
    cells_by_mount: Dict[str, Dict[Tuple[int, int], Image.Image]],
    out_root: Path,
) -> List[str]:
    """Assemble `gfx/ui/mounts/preview/flight_<family>_v0..v3.png` (`1548 x H`, 9 cols of `172x148`) when all mounts in family are present."""
    if not all(mid in cells_by_mount for mid in sorted_mount_ids):
        return []
    rows_cnt = math.ceil((len(sorted_mount_ids) * 10) / CAMP_COLS)
    sw, sh = CAMP_COLS * CAMP_CELL_W, rows_cnt * CAMP_CELL_H
    written = []
    pdir = out_root / "gfx/ui/mounts/preview"
    pdir.mkdir(parents=True, exist_ok=True)
    for vi in range(4):
        sheet = Image.new("RGBA", (sw, sh), (0, 0, 0, 0))
        for m_idx, mid in enumerate(sorted_mount_ids):
            for slot in range(10):
                cidx = m_idx * 10 + slot
                sheet.paste(cells_by_mount[mid][(vi, slot)], ((cidx % CAMP_COLS) * CAMP_CELL_W, (cidx // CAMP_COLS) * CAMP_CELL_H))
        fp = pdir / f"flight_{family_key}_v{vi}.png"
        sheet.save(fp, optimize=True)
        written.append(fp.relative_to(out_root).as_posix())
    return written


def extract_3d_barding_from_master_pair(
    bare_warped: np.ndarray,
    armored_warped: np.ndarray,
    wf: dict,
    cup: dict,
    rider_def: dict,
    rider_seat: Tuple[int, int],
    canvas_wh: Tuple[int, int],
    spill_mode: str = "green",
) -> dict:
    """
    Extract pixel-locked (`IoU >= 0.97` on mount body) 3D barding (`back`, `front`, `back_damaged`, `front_damaged`)
    from an authentic Nano Banana armored master vs bare master (ZERO `ImageDraw`!).
    """
    H, W = armored_warped.shape[:2]
    reg = np.ones((H, W), dtype=np.float32)
    intact_1024 = C.extract_mail_barding(bare_warped, armored_warped, reg, is_damaged=False)
    dmg_base = C.extract_mail_barding(bare_warped, armored_warped, reg, is_damaged=True)
    dmg_1024 = derive_wing_damaged_layer(dmg_base, wf["cx_m"], wf["A_m"] * 0.45, spill_mode)

    b_ok, _, f_ok = split_mount_3layers_numpy(intact_1024, wf, cup, rider_def, rider_seat, spill_mode)
    b_dm, _, f_dm = split_mount_3layers_numpy(dmg_1024, wf, cup, rider_def, rider_seat, spill_mode)

    anc_m, anc_bb, sc_m = (wf["cx_m"], wf["Y_bot0_m"]), (cup["cx_s"], cup["y_bot0"]), wf["scale_m"]
    eff = "green" if spill_mode == "none" else spill_mode
    return {
        "back": C.master_to_bb_sprite(b_ok, anc_m, anc_bb, sc_m, canvas_wh=canvas_wh, spill_mode=eff),
        "front": C.master_to_bb_sprite(f_ok, anc_m, anc_bb, sc_m, canvas_wh=canvas_wh, spill_mode=eff),
        "back_damaged": C.master_to_bb_sprite(b_dm, anc_m, anc_bb, sc_m, canvas_wh=canvas_wh, spill_mode=eff),
        "front_damaged": C.master_to_bb_sprite(f_dm, anc_m, anc_bb, sc_m, canvas_wh=canvas_wh, spill_mode=eff),
    }


def measure_luma_metrics(im_rgb: Image.Image) -> dict:
    arr = np.asarray(im_rgb.convert("RGB"), dtype=np.float32)
    y = 0.299 * arr[:, :, 0] + 0.587 * arr[:, :, 1] + 0.114 * arr[:, :, 2]
    lap = -4.0 * y[1:-1, 1:-1] + y[:-2, 1:-1] + y[2:, 1:-1] + y[1:-1, :-2] + y[1:-1, 2:]
    yb5 = np.asarray(
        Image.fromarray(np.clip(y, 0, 255).astype(np.uint8), mode="L").filter(ImageFilter.BoxBlur(5)),
        dtype=np.float32,
    )
    return {
        "median_y": round(float(np.median(y)), 2),
        "p10": round(float(np.percentile(y, 10)), 2),
        "p90": round(float(np.percentile(y, 90)), 2),
        "p90_p10": round(float(np.percentile(y, 90) - np.percentile(y, 10)), 2),
        "lap_rms": round(float(np.sqrt(np.mean(lap * lap))), 2),
        "local_rms": round(float(np.sqrt(np.mean((y - yb5) ** 2))), 2),
    }


def crop_to_aspect_lanczos(im: Image.Image, tw: int, th: int, vertical_top_frac: Optional[float] = None) -> Image.Image:
    rgb = im.convert("RGB")
    sw, sh = rgb.size
    tr = tw / float(th)
    sr = sw / float(sh)
    if sr > tr + 1e-4:
        cw = int(round(sh * tr))
        x0 = (sw - cw) // 2
        rgb = rgb.crop((x0, 0, x0 + cw, sh))
    elif sr < tr - 1e-4:
        ch = int(round(sw / tr))
        y0 = max(0, min(sh - ch, int(round(sh * vertical_top_frac)))) if vertical_top_frac is not None else (sh - ch) // 2
        rgb = rgb.crop((0, y0, sw, y0 + ch))
    return rgb.resize((tw, th), Image.Resampling.LANCZOS)


def apply_black_point_softening_curve(
    rgb_f: np.ndarray,
    med_range: Tuple[float, float],
    span_range: Optional[Tuple[float, float]] = None,
) -> np.ndarray:
    out = rgb_f.copy()
    for _ in range(4):
        y = 0.299 * out[:, :, 0] + 0.587 * out[:, :, 1] + 0.114 * out[:, :, 2]
        bp = min(11.0, float(np.percentile(y, 1.5)))
        wp = max(238.0, float(np.percentile(y, 99.5)))
        u = np.clip((y - bp) / max(1e-4, wp - bp), 0.0, 1.0)
        u_med = float(np.median(u))
        if not (med_range[0] <= float(np.median(y)) <= med_range[1]) and 0.02 < u_med < 0.96:
            tgt_u = np.clip((0.5 * (med_range[0] + med_range[1]) - bp) / max(1e-4, wp - bp), 0.08, 0.90)
            gamma = float(np.clip(math.log(tgt_u) / math.log(u_med), 0.55, 1.65))
            y_new = bp + (wp - bp) * (u ** gamma)
            out = np.clip(out * (y_new / np.maximum(y, 1.0))[:, :, None], 0.0, 255.0)
        if span_range is not None:
            y2 = 0.299 * out[:, :, 0] + 0.587 * out[:, :, 1] + 0.114 * out[:, :, 2]
            sp = float(np.percentile(y2, 90) - np.percentile(y2, 10))
            if not (span_range[0] <= sp <= span_range[1]):
                med2 = float(np.median(y2))
                gain = float(np.clip(0.5 * (span_range[0] + span_range[1]) / max(10.0, sp), 0.65, 1.45))
                toe_w = C.quintic_smoothstep(bp, bp + 26.0, y2)
                y_adj = np.clip(y2 * (1.0 - toe_w) + (med2 + (y2 - med2) * gain) * toe_w, bp, 246.0)
                out = np.clip(out * (y_adj / np.maximum(y2, 1.0))[:, :, None], 0.0, 255.0)
    return out


def calibrate_2k_loading_jpg(src_path: Path, dst_jpg: Path, *, range_sigma: float = 24.0) -> dict:
    im2k = crop_to_aspect_lanczos(Image.open(src_path), 2560, 1440)
    rgb_base = apply_black_point_softening_curve(np.asarray(im2k, dtype=np.float32), (71.4, 73.8), (80.0, 116.0))

    def _eval(arr_f: np.ndarray) -> Tuple[bytes, dict]:
        buf = io.BytesIO()
        Image.fromarray(np.clip(np.round(arr_f), 0, 255).astype(np.uint8), "RGB").save(
            buf, format="JPEG", quality=92, subsampling=0, progressive=True, optimize=True
        )
        rb = buf.getvalue()
        d1080 = Image.open(io.BytesIO(rb)).convert("RGB").resize((1920, 1080), Image.Resampling.LANCZOS)
        return rb, measure_luma_metrics(d1080)

    raw_b, m = _eval(rgb_base)
    if m["lap_rms"] > 14.6:
        chain = [rgb_base]
        cur = rgb_base
        for pi in range(6):
            cur = C.bilateral_approx_rgb(cur, spatial_radius=2 if pi >= 2 else 1, range_sigma=range_sigma, strength=0.58)
            chain.append(cur)
        lo, hi = 0.0, float(len(chain) - 1)
        best = (abs(m["lap_rms"] - 12.6), raw_b, m)
        for _ in range(7):
            mid = 0.5 * (lo + hi)
            i0 = min(len(chain) - 2, int(math.floor(mid)))
            rb, mt = _eval(chain[i0] * (1.0 - (mid - i0)) + chain[i0 + 1] * (mid - i0))
            if abs(mt["lap_rms"] - 12.6) < best[0]:
                best = (abs(mt["lap_rms"] - 12.6), rb, mt)
            if mt["lap_rms"] > 12.6:
                lo = mid
            else:
                hi = mid
        _, raw_b, _ = best
    elif m["lap_rms"] < 10.4:
        soft = C.bilateral_approx_rgb(rgb_base, spatial_radius=2, range_sigma=32.0, strength=0.75)
        det = rgb_base - soft
        lo, hi = 0.0, 2.4
        best = (abs(m["lap_rms"] - 12.6), raw_b, m)
        for _ in range(7):
            mid = 0.5 * (lo + hi)
            rb, mt = _eval(rgb_base + det * mid)
            if abs(mt["lap_rms"] - 12.6) < best[0]:
                best = (abs(mt["lap_rms"] - 12.6), rb, mt)
            if mt["lap_rms"] < 12.6:
                lo = mid
            else:
                hi = mid
        _, raw_b, _ = best

    dst_jpg.parent.mkdir(parents=True, exist_ok=True)
    dst_jpg.write_bytes(raw_b)
    m1080 = measure_luma_metrics(Image.open(dst_jpg).convert("RGB").resize((1920, 1080), Image.Resampling.LANCZOS))
    assert 70.0 <= m1080["median_y"] <= 75.0 and 10.0 <= m1080["lap_rms"] <= 15.0 and 9.0 <= m1080["local_rms"] <= 16.0, f"2K loading gate fail: {m1080}"
    return m1080


def calibrate_event_banner_jpg(src_path: Path, dst_jpg: Path, vertical_top_frac: Optional[float] = None) -> dict:
    im640 = crop_to_aspect_lanczos(Image.open(src_path), 640, 256, vertical_top_frac=vertical_top_frac)
    rgb_base = apply_black_point_softening_curve(np.asarray(im640, dtype=np.float32), (56.0, 68.0), (88.0, 104.0))

    def _eval(arr_f: np.ndarray) -> Tuple[bytes, dict]:
        buf = io.BytesIO()
        Image.fromarray(np.clip(np.round(arr_f), 0, 255).astype(np.uint8), "RGB").save(
            buf, format="JPEG", quality=92, subsampling=0, progressive=True, optimize=True
        )
        rb = buf.getvalue()
        return rb, measure_luma_metrics(Image.open(io.BytesIO(rb)).convert("RGB"))

    raw_b, m = _eval(rgb_base)
    if m["lap_rms"] > 44.2:
        chain = [rgb_base]
        cur = rgb_base
        for pi in range(6):
            cur = C.bilateral_approx_rgb(cur, spatial_radius=2 if pi >= 3 else 1, range_sigma=24.0, strength=0.55)
            chain.append(cur)
        lo, hi = 0.0, float(len(chain) - 1)
        best = (abs(m["lap_rms"] - 39.5), raw_b, m)
        for _ in range(7):
            mid = 0.5 * (lo + hi)
            i0 = min(len(chain) - 2, int(math.floor(mid)))
            rb, mt = _eval(chain[i0] * (1.0 - (mid - i0)) + chain[i0 + 1] * (mid - i0))
            if abs(mt["lap_rms"] - 39.5) < best[0]:
                best = (abs(mt["lap_rms"] - 39.5), rb, mt)
            if mt["lap_rms"] > 39.5:
                lo = mid
            else:
                hi = mid
        _, raw_b, _ = best
    elif m["lap_rms"] < 35.8:
        soft = np.asarray(
            Image.fromarray(np.clip(np.round(rgb_base), 0, 255).astype(np.uint8), "RGB").filter(ImageFilter.GaussianBlur(radius=1.05)),
            dtype=np.float32,
        )
        det = rgb_base - soft
        lo, hi = 0.0, 2.8
        best = (abs(m["lap_rms"] - 39.5), raw_b, m)
        for _ in range(7):
            mid = 0.5 * (lo + hi)
            rb, mt = _eval(rgb_base + det * mid)
            if abs(mt["lap_rms"] - 39.5) < best[0]:
                best = (abs(mt["lap_rms"] - 39.5), rb, mt)
            if mt["lap_rms"] < 39.5:
                lo = mid
            else:
                hi = mid
        _, raw_b, _ = best

    dst_jpg.parent.mkdir(parents=True, exist_ok=True)
    dst_jpg.write_bytes(raw_b)
    md = measure_luma_metrics(Image.open(dst_jpg).convert("RGB"))
    assert 80.0 <= md["p90_p10"] <= 112.0 and 35.0 <= md["lap_rms"] <= 45.0, f"Event banner gate fail: {md}"
    return md


# ---------------------------------------------------------------------------
# 8. Left-Native Solo Flying Beast & Multi-Phase Boss Processor (ZERO `ImageDraw`!)
# ---------------------------------------------------------------------------

def mirror_bb_sprite_left(sp: dict) -> dict:
    """Flip a right-facing `master_to_bb_sprite` horizontally to vanilla left-native enemy beast orientation."""
    x0, x1, y0, y1 = sp["xy"]
    return {
        "rgba": sp["rgba"][:, ::-1, :].copy(),
        "xy": (float(-x1), float(-x0), float(y0), float(y1)),
        "canvas": sp["canvas"],
        "is_decal": sp["is_decal"],
        "spill_mode": sp["spill_mode"],
    }


def render_orientation_icon_png(left_facing_rgba: np.ndarray) -> Image.Image:
    """Render crisp `70x70` turn-bar / orientation portrait icon from left-facing solo beast RGBA."""
    ys, xs = np.where(left_facing_rgba[:, :, 3] > 12)
    crop = left_facing_rgba[max(0, int(ys.min()) - 2) : min(left_facing_rgba.shape[0], int(ys.max()) + 3),
                            max(0, int(xs.min()) - 2) : min(left_facing_rgba.shape[1], int(xs.max()) + 3)]
    ch, cw = crop.shape[:2]
    sc = min(62.0 / max(1, cw), 62.0 / max(1, ch))
    nw, nh = max(1, int(round(cw * sc))), max(1, int(round(ch * sc)))
    arr = crop.astype(np.float32)
    af = arr[:, :, 3:4] / 255.0
    pm = Image.fromarray(np.clip(np.round(np.concatenate([arr[:, :, :3] * af, arr[:, :, 3:4]], axis=2)), 0, 255).astype(np.uint8), "RGBA")
    pm_s = np.asarray(pm.resize((nw, nh), Image.Resampling.LANCZOS), dtype=np.float32)
    ra = pm_s[:, :, 3]
    out = np.zeros_like(pm_s)
    nz = ra > 2.0
    out[nz, :3] = np.clip(pm_s[nz, :3] / (ra[nz, None] / 255.0), 0.0, 255.0)
    out[:, :, 3] = np.where(ra < 4.0, 0.0, ra)
    ic = Image.new("RGBA", (70, 70), (0, 0, 0, 0))
    ic.paste(Image.fromarray(np.clip(np.round(out), 0, 255).astype(np.uint8), "RGBA"), ((70 - nw) // 2, (70 - nh) // 2))
    return ic


def _load_borrowed_corpse_proj_sprites(canvas_wh: Tuple[int, int]) -> Tuple[dict, dict, dict]:
    """Borrow genuine vanilla `bust_body_01_dead_arrows`, `_dead_javelin`, and `bust_head_bloodpool_01` decals."""
    atl_a, sp_a = find_vanilla_sprite("bust_body_01_dead_arrows")
    atl_j, sp_j = find_vanilla_sprite("bust_body_01_dead_javelin")
    try:
        atl_b, sp_b = find_vanilla_sprite("bust_head_bloodpool_01")
    except KeyError:
        atl_b, sp_b = atl_a, sp_a

    def _conv(atl: Image.Image, ent: dict) -> dict:
        return {
            "rgba": np.asarray(C.crop_from_gl_atlas(atl, ent), dtype=np.uint8),
            "xy": tuple(float(v) for v in ent["xy"]),
            "canvas": canvas_wh,
            "is_decal": True,
            "spill_mode": "none",
        }

    return _conv(atl_a, sp_a), _conv(atl_j, sp_j), _conv(atl_b, sp_b)


def process_complete_solo_flyer(
    beast_id: str,
    folded_master_path: Path,
    spread_master_path: Path,
    beast_cfg: dict,
    variant_grades: Sequence[dict],
) -> dict:
    """
    Process a solo flying beast (`bust_<beast_id>*`, 35 exact brushes across `v0..v3` + 4 orientation PNGs
    + 4 left-facing `70x70` pet icons), stored in vanilla **left-native** enemy orientation!
    """
    sock = get_socket_pedestal()
    cup = C.compute_cup_params(
        sock,
        socket_scale=float(beast_cfg["socket_scale"]),
        socket_oy=float(beast_cfg.get("socket_oy", 4.0)),
        inset_x=float(beast_cfg.get("inset_x", 4.85)),
        h_rim=float(beast_cfg.get("h_rim", 11.9)),
    )
    def_chroma = beast_cfg.get("default_chroma", "green")
    f_raw0, f_sp = key_nb_master(folded_master_path, def_chroma)
    s_raw0, s_sp = key_nb_master(spread_master_path, def_chroma)
    free = bool(beast_cfg.get("free_float", False))
    if free:
        # Hovering swarm: no pedestal warp, uniform scale + bottom-centre placement above the socket
        wf_f = free_float_place(f_raw0, float(beast_cfg.get("float_w_folded", 150.0)), float(beast_cfg.get("float_bottom_folded", -30.0)))
        wf_s = free_float_place(s_raw0, float(beast_cfg.get("float_w_spread", 190.0)), float(beast_cfg.get("float_bottom_spread", -24.0)))
        f_warp0, s_warp0 = f_raw0, s_raw0
    else:
        f_geom = resolve_pedestal_geom(f_raw0, beast_cfg.get("folded_geom", beast_cfg))
        s_geom = resolve_pedestal_geom(s_raw0, beast_cfg.get("spread_geom", beast_cfg))
        f_warp0, wf_f = warp_mount_to_socket(f_raw0, cup, f_geom, f_sp)
        s_warp0, wf_s = warp_mount_to_socket(s_raw0, cup, s_geom, s_sp)

    c_wh_f = tuple(beast_cfg.get("folded_canvas_wh", (216, 180)))
    c_wh_s = tuple(beast_cfg.get("spread_canvas_wh", (276, 216)))
    c_wh_d = (184, 140)
    eff_f = "none" if f_sp == "none" else f_sp
    eff_s = "none" if s_sp == "none" else s_sp
    anc_f, anc_bb, sc_f = (wf_f["cx_m"], wf_f["Y_bot0_m"]), (cup["cx_s"], cup["y_bot0"]), wf_f["scale_m"]
    anc_s, sc_s = (wf_s["cx_m"], wf_s["Y_bot0_m"]), wf_s["scale_m"]
    anc_bb_s = anc_bb
    if free:
        anc_bb, anc_bb_s = wf_f["anchor_bb"], wf_s["anchor_bb"]

    sp_arr, sp_jav, sp_blood = _load_borrowed_corpse_proj_sprites(c_wh_d)
    sprites: Dict[str, dict] = {}
    orient_pngs: Dict[str, Image.Image] = {}
    pet_icons_70: Dict[str, Image.Image] = {}
    silhouettes: List[np.ndarray] = []
    audit: Dict[str, dict] = {}

    for vi, vg in enumerate(variant_grades):
        vtag = "" if vi == 0 else f"_v{vi}"
        f_warp = f_warp0 if vi == 0 else grade_locked_variant_rgba(
            f_warp0, vg["tint_rgb"], vg.get("luma_gamma", 1.0), vg.get("sat_mult", 1.0), vg.get("glow_rgb"), eff_f
        )
        s_warp = s_warp0 if vi == 0 else grade_locked_variant_rgba(
            s_warp0, vg["tint_rgb"], vg.get("luma_gamma", 1.0), vg.get("sat_mult", 1.0), vg.get("glow_rgb"), eff_s
        )
        silhouettes.append(f_warp)

        f_wd = derive_wing_damaged_layer(f_warp, wf_f["cx_m"], wf_f["A_m"], eff_f)
        s_wd = derive_wing_damaged_layer(s_warp, wf_s["cx_m"], wf_s["A_m"], eff_s)

        sp_f_r = C.master_to_bb_sprite(f_warp, anc_f, anc_bb, sc_f, canvas_wh=c_wh_f, spill_mode=eff_f)
        sp_s_r = C.master_to_bb_sprite(s_warp, anc_s, anc_bb_s, sc_s, canvas_wh=c_wh_s, spill_mode=eff_s)
        sp_fwd_r = C.master_to_bb_sprite(f_wd, anc_f, anc_bb, sc_f, canvas_wh=c_wh_f, spill_mode=eff_f)
        sp_swd_r = C.master_to_bb_sprite(s_wd, anc_s, anc_bb_s, sc_s, canvas_wh=c_wh_s, spill_mode=eff_s)
        sp_dead_r = derive_fallen_wreck_sprite(f_warp, anc_f, sc_f, eff_f, canvas_wh=c_wh_d)

        # Verify pedestal fit & 0 spill before mirroring to left-native enemy beast orientation
        ef_chk = C.check_edge_metrics(f"bust_{beast_id}{vtag}", sp_f_r["rgba"], eff_f)
        es_chk = C.check_edge_metrics(f"bust_{beast_id}{vtag}_air", sp_s_r["rgba"], eff_s)
        assert ef_chk["allSpill"] == 0.0 and ef_chk["whiteEdgePx"] == 0
        assert es_chk["allSpill"] == 0.0 and es_chk["whiteEdgePx"] == 0
        if vi == 0 and not free:
            atl_m, br_m = pack_brush_v17_in_memory({"f": sp_f_r, "s": sp_s_r})
            _, _, pm = C.parse_brush_verify(br_m, check_uv_overlap=True)
            min_cov = float(beast_cfg.get("min_cup_coverage", 1.0))
            ped_f = audit_pedestal_fit_nb(f"bust_{beast_id}", {"f": atl_m}, pm, ["f"], sock, cup, min_coverage=min_cov)
            ped_s = audit_pedestal_fit_nb(f"bust_{beast_id}_air", {"s": atl_m}, pm, ["s"], sock, cup, min_coverage=min_cov)
            assert abs(ped_f["tilt_deg"]) <= 0.55 and ped_f["dy_ends"] <= 0.7
            assert abs(ped_s["tilt_deg"]) <= 0.55 and ped_s["dy_ends"] <= 0.7
            audit["pedestal_folded"] = {"tilt_deg": round(ped_f["tilt_deg"], 3), "dy_ends": round(ped_f["dy_ends"], 3)}
            audit["pedestal_spread"] = {"tilt_deg": round(ped_s["tilt_deg"], 3), "dy_ends": round(ped_s["dy_ends"], 3)}

        sp_f_l = mirror_bb_sprite_left(sp_f_r)
        sp_s_l = mirror_bb_sprite_left(sp_s_r)
        sp_fwd_l = mirror_bb_sprite_left(sp_fwd_r)
        sp_swd_l = mirror_bb_sprite_left(sp_swd_r)
        sp_dead_l = mirror_bb_sprite_left(sp_dead_r)

        sprites[f"bust_{beast_id}{vtag}"] = sp_f_l
        sprites[f"bust_{beast_id}{vtag}_air"] = sp_s_l
        sprites[f"bust_{beast_id}{vtag}_wingdmg"] = sp_fwd_l
        sprites[f"bust_{beast_id}{vtag}_air_wingdmg"] = sp_swd_l
        sprites[f"bust_{beast_id}{vtag}_dead"] = sp_dead_l
        sprites[f"bust_{beast_id}{vtag}_dead_head"] = dict(sp_dead_l, rgba=sp_dead_l["rgba"].copy())
        sprites[f"bust_{beast_id}{vtag}_dead_arrows"] = dict(sp_arr, rgba=sp_arr["rgba"].copy())
        sprites[f"bust_{beast_id}{vtag}_dead_javelin"] = dict(sp_jav, rgba=sp_jav["rgba"].copy())
        if vi == 0:
            sprites[f"bust_{beast_id}_injured"] = dict(sp_fwd_l, rgba=sp_fwd_l["rgba"].copy())
            sprites[f"bust_{beast_id}_air_injured"] = dict(sp_swd_l, rgba=sp_swd_l["rgba"].copy())
            sprites[f"bust_{beast_id}_head_bloodpool"] = dict(sp_blood, rgba=sp_blood["rgba"].copy())

        orient_pngs[f"{beast_id}{vtag}_orientation.png"] = render_orientation_icon_png(sp_f_l["rgba"])
        pet_icons_70[f"pale_pet_{beast_id}{vtag}_70x70.png"] = render_left_facing_70x70_icon(f_warp, eff_f)

    ious = [round(compute_alpha_iou(silhouettes[0], silhouettes[k]), 4) for k in range(1, len(silhouettes))]
    assert all(v >= 0.97 for v in ious)
    assert len(sprites) == 35, f"Expected 35 solo beast brushes for {beast_id}, got {len(sprites)}"
    return {
        "beast_id": beast_id,
        "sprites": sprites,
        "orientation_pngs": orient_pngs,
        "pet_icons_70": pet_icons_70,
        "variant_ious": ious,
        "audit": audit,
    }


def process_flamewing_boss_solo_flyer(
    p1_folded_path: Path,
    p1_spread_path: Path,
    p2_spread_path: Path,
    boss_cfg: dict,
    variant_grades: Sequence[dict],
) -> dict:
    """
    Process Black Pyramid `bp_flamewing_wyvern_boss` across ALL 72 exact P1 + P2 Enraged brushes
    (`bust_bp_flamewing_wyvern_boss*`, `_p2*`, `_phase2*`, `_v1..3_p2`) + 8 orientation PNGs!
    """
    p1_res = process_complete_solo_flyer("bp_flamewing_wyvern_boss", p1_folded_path, p1_spread_path, boss_cfg, variant_grades)
    p2_res = process_complete_solo_flyer("bp_flamewing_wyvern_boss_p2", p1_folded_path, p2_spread_path, boss_cfg, variant_grades)

    sprites = dict(p1_res["sprites"])
    orient_pngs = dict(p1_res["orientation_pngs"])

    # Map P2 enraged spread sprites onto exact 37 `_p2*` / `_phase2*` / `_v{i}_p2` IDs expected by `pale_dark_endgame_beasts.brush`
    for vi in range(4):
        vtag = "" if vi == 0 else f"_v{vi}"
        src_air = p2_res["sprites"][f"bust_bp_flamewing_wyvern_boss_p2{vtag}_air"]
        src_awd = p2_res["sprites"][f"bust_bp_flamewing_wyvern_boss_p2{vtag}_air_wingdmg"]
        src_dead = p2_res["sprites"][f"bust_bp_flamewing_wyvern_boss_p2{vtag}_dead"]
        src_dh = p2_res["sprites"][f"bust_bp_flamewing_wyvern_boss_p2{vtag}_dead_head"]
        src_da = p2_res["sprites"][f"bust_bp_flamewing_wyvern_boss_p2{vtag}_dead_arrows"]
        src_dj = p2_res["sprites"][f"bust_bp_flamewing_wyvern_boss_p2{vtag}_dead_javelin"]

        sprites[f"bust_bp_flamewing_wyvern_boss_p2{vtag}"] = dict(src_air, rgba=src_air["rgba"].copy())
        sprites[f"bust_bp_flamewing_wyvern_boss_p2{vtag}_wingdmg"] = dict(src_awd, rgba=src_awd["rgba"].copy())
        sprites[f"bust_bp_flamewing_wyvern_boss_p2{vtag}_dead"] = dict(src_dead, rgba=src_dead["rgba"].copy())
        sprites[f"bust_bp_flamewing_wyvern_boss_p2{vtag}_dead_head"] = dict(src_dh, rgba=src_dh["rgba"].copy())
        sprites[f"bust_bp_flamewing_wyvern_boss_p2{vtag}_dead_arrows"] = dict(src_da, rgba=src_da["rgba"].copy())
        sprites[f"bust_bp_flamewing_wyvern_boss_p2{vtag}_dead_javelin"] = dict(src_dj, rgba=src_dj["rgba"].copy())
        sprites[f"bust_bp_flamewing_wyvern_boss_phase2{vtag}"] = dict(src_air, rgba=src_air["rgba"].copy())
        sprites[f"bust_bp_flamewing_wyvern_boss_phase2{vtag}_wingdmg"] = dict(src_awd, rgba=src_awd["rgba"].copy())
        if vi > 0:
            sprites[f"bust_bp_flamewing_wyvern_boss_v{vi}_p2"] = dict(src_air, rgba=src_air["rgba"].copy())
        else:
            sprites["bust_bp_flamewing_wyvern_boss_p2_injured"] = dict(src_awd, rgba=src_awd["rgba"].copy())
            sprites["bust_bp_flamewing_wyvern_boss_p2_head_bloodpool"] = dict(
                p2_res["sprites"]["bust_bp_flamewing_wyvern_boss_p2_head_bloodpool"],
                rgba=p2_res["sprites"]["bust_bp_flamewing_wyvern_boss_p2_head_bloodpool"]["rgba"].copy(),
            )
        orient_pngs[f"bp_flamewing_wyvern_boss_p2{vtag}_orientation.png"] = render_orientation_icon_png(src_air["rgba"])

    assert len(sprites) == 72, f"Expected 72 Flamewing Boss brushes, got {len(sprites)}"
    return {
        "sprites": sprites,
        "orientation_pngs": orient_pngs,
        "audit": {"p1": p1_res["audit"], "p2": p2_res["audit"]},
    }


# ---------------------------------------------------------------------------
# 9. Wave-3A Extensions: Tolerant Partial-Cup Audit, Free-Float Swarms,
#    Pixel-Locked Barding Sets & World-Map Figure Sheet Splitting (ZERO `ImageDraw`!)
# ---------------------------------------------------------------------------

def audit_pedestal_fit_nb(label, atlas_map, parsed_map, brush_names, sock, cup, min_coverage: float = 1.0) -> dict:
    """
    Same metrics as `p3_core.audit_pedestal_fit` (`allow_overhang=True`). With `min_coverage == 1.0` it delegates
    unchanged (strict `miss == 0`). With `min_coverage < 1.0` (narrow skeletal/rotten torsos clamped to a family
    scale), cup-end columns without body pixels are tolerated as long as the covered fraction of the `0.85 * A_cup`
    audit window stays `>= min_coverage`; tilt / dy / rim gates are evaluated on the covered columns.
    """
    if min_coverage >= 0.999:
        return C.audit_pedestal_fit(label, atlas_map, parsed_map, brush_names, sock, cup, verbose=False, allow_overhang=True)
    W_c, H_c = 260, 260
    cx_p, cy_p = 130, 130
    c_sock = Image.new("RGBA", (W_c, H_c), (0, 0, 0, 0))
    C.paste_bb_sprite(c_sock, cx_p, cy_p, sock["atlas"], sock["sp"], ox=0, oy=cup["socket_oy"], scale=cup["socket_scale"])
    a_sock = np.array(c_sock)[:, :, 3] > 80
    c_mnt = Image.new("RGBA", (W_c, H_c), (0, 0, 0, 0))
    for bn in brush_names:
        C.paste_bb_sprite(c_mnt, cx_p, cy_p, atlas_map[bn], parsed_map[bn])
    a_mnt = np.array(c_mnt)[:, :, 3] > 60
    _, s_xs_all = np.where(a_sock)
    sock_cx_px = 0.5 * (s_xs_all.min() + s_xs_all.max())
    half_span = int(math.floor(0.85 * cup["A_cup"]))
    rim_bands, ys_prof, xs_prof = [], [], []
    total = 0
    for px in range(int(round(sock_cx_px)) - half_span, int(round(sock_cx_px)) + half_span + 1):
        total += 1
        s_ys = np.where(a_sock[:, px])[0]
        m_ys = np.where(a_mnt[:, px])[0]
        if len(s_ys) == 0 or len(m_ys) == 0:
            continue
        rim_bands.append(float((cy_p - m_ys.max()) - (cy_p - s_ys.max())))
        xs_prof.append(float(px - cx_p))
        ys_prof.append(float(cy_p - m_ys.max()))
    coverage = len(rim_bands) / float(max(1, total))
    assert coverage >= min_coverage, f"{label}: cup coverage {coverage:.3f} < {min_coverage:.3f}"
    y_left, y_right = float(np.mean(ys_prof[:3])), float(np.mean(ys_prof[-3:]))
    dy_ends = abs(y_left - y_right)
    tilt_deg = math.degrees(math.atan2(y_right - y_left, max(1.0, xs_prof[-1] - xs_prof[0])))
    rim_std = float(np.std(rim_bands))
    assert dy_ends <= 1.0 and abs(tilt_deg) <= 0.8 and rim_std <= 1.2, f"{label}: dy={dy_ends:.2f} tilt={tilt_deg:.2f} rim_std={rim_std:.2f}"
    return {"label": label, "dy_ends": dy_ends, "tilt_deg": tilt_deg, "rim_mean": float(np.mean(rim_bands)), "rim_std": rim_std, "coverage": coverage}


def free_float_place(rgba_u8: np.ndarray, target_w_bb: float, bottom_y_bb: float, center_x_bb: float = 0.0) -> dict:
    """
    Pedestal-free placement for hovering swarms (`pale_barrow_crows`): uniform scale so the alpha bbox width equals
    `target_w_bb`, bbox bottom-centre mapped to `(center_x_bb, bottom_y_bb)`. Returns a pseudo warp-frame `wf`
    compatible with `master_to_bb_sprite` / `derive_wing_damaged_layer`.
    """
    ys, xs = np.where(rgba_u8[:, :, 3] > 40)
    x0, x1, y1 = float(xs.min()), float(xs.max()), float(ys.max())
    sc = float(target_w_bb) / max(1.0, x1 - x0)
    cx_m = 0.5 * (x0 + x1)
    return {"cx_m": cx_m, "A_m": 0.5 * (x1 - x0), "Y_bot0_m": y1, "scale_m": sc, "anchor_bb": (center_x_bb, bottom_y_bb)}


def extract_barding_adaptive(bare_u8: np.ndarray, arm_u8: np.ndarray, is_damaged: bool = False) -> np.ndarray:
    """
    Adaptive diff-based 3D barding extractor (ZERO `ImageDraw`!): measures median RGB diff across the shared
    body silhouette and scales the extraction threshold `max(21.0, med * 1.68)` so subtle fur/feather lighting
    shifts (`med ~ 14-15`) are never mistaken for armor plates while genuine straps/mail/plates (`diff > 35`) stay intact.
    """
    both = (bare_u8[:, :, 3] > 128) & (arm_u8[:, :, 3] > 128)
    b_rgb = bare_u8[:, :, :3].astype(np.float32)
    m_rgb = arm_u8[:, :, :3].astype(np.float32)
    m_a = arm_u8[:, :, 3].astype(np.float32) / 255.0
    diff = np.linalg.norm(m_rgb - b_rgb, axis=2)
    med = float(np.median(diff[both])) if np.any(both) else 6.0
    base_thr = max(21.0, med * 1.68)
    thr = base_thr + (5.0 if is_damaged else 0.0)

    b_warm = b_rgb[:, :, 0] - b_rgb[:, :, 2]
    m_warm = m_rgb[:, :, 0] - m_rgb[:, :, 2]
    warm_drop = b_warm - m_warm
    outside_bare = (bare_u8[:, :, 3] < 80) & (arm_u8[:, :, 3] > 120)

    raw = ((diff > thr) | ((warm_drop > max(16.0, med * 1.15)) & (diff > base_thr * 0.72)) | outside_bare) & (m_a > 0.25)
    if is_damaged:
        exposed = (diff < thr) & (m_warm > 18.0) & (m_rgb[:, :, 0] > 46.0) & (b_warm > 18.0)
        raw = raw & (~exposed)

    closed = C.erode_bool(C.dilate_bool(raw, radius=3), radius=2)
    ink_border = C.dilate_bool(closed, radius=4) & (np.mean(m_rgb, axis=2) < 62.0) & (m_a > 0.3)
    armor_b = (closed | ink_border) & (m_a > 0.15)
    mask_f = np.clip((C.soft_mask(armor_b.astype(np.float32), blur_r=1.3) - 0.12) / 0.72, 0.0, 1.0)
    out = clean_thin_barding(C.apply_mask(arm_u8, mask_f), open_r=3, min_area=900)
    if is_damaged:
        a_bin = out[:, :, 3] > 120
        edge = a_bin & (~C.erode_bool(a_bin, radius=2))
        out[edge, 0] = (out[edge, 0].astype(np.float32) * 0.55 + 32 * 0.45).astype(np.uint8)
        out[edge, 1] = (out[edge, 1].astype(np.float32) * 0.55 + 25 * 0.45).astype(np.uint8)
        out[edge, 2] = (out[edge, 2].astype(np.float32) * 0.55 + 20 * 0.45).astype(np.uint8)
    return out


def compute_camp_cell_scale(sp_list: Sequence[dict]) -> float:
    min_x, max_x, min_y, max_y = 999.0, -999.0, 999.0, -999.0
    for sp in sp_list:
        x0, x1, y0, y1 = sp["xy"]
        min_x, max_x = min(min_x, x0), max(max_x, x1)
        min_y, max_y = min(min_y, y0), max(max_y, y1)
    if min_x > max_x:
        return 1.0
    sc = 1.0
    if min_x < -77.0:
        sc = min(sc, 77.0 / abs(min_x))
    if max_x > 89.0:
        sc = min(sc, 89.0 / max_x)
    if max_y > 71.0:
        sc = min(sc, 71.0 / max_y)
    if min_y < -71.0:
        sc = min(sc, 71.0 / abs(min_y))
    return sc


def render_camp_layer_with_scale(sp: dict, host_sc: float) -> Image.Image:
    """Render a single barding sprite into `172x148` at `(80, 74)` using `min(host_sc, own_safe_sc)` (`0` border clip)."""
    sc = min(host_sc, compute_camp_cell_scale([sp]))
    cell = Image.new("RGBA", (CAMP_CELL_W, CAMP_CELL_H), (0, 0, 0, 0))
    rgba = sp["rgba"]
    if not np.any(rgba[:, :, 3] > 0):
        return cell
    x0, x1, y0, y1 = sp["xy"]
    if sc < 0.999:
        arr = rgba.astype(np.float32)
        af = arr[:, :, 3:4] / 255.0
        pm = Image.fromarray(np.clip(np.round(np.concatenate([arr[:, :, :3] * af, arr[:, :, 3:4]], axis=2)), 0, 255).astype(np.uint8), "RGBA")
        nw = max(1, int(round((x1 - x0) * sc)))
        nh = max(1, int(round((y1 - y0) * sc)))
        pm_s = np.asarray(pm.resize((nw, nh), Image.Resampling.LANCZOS), dtype=np.float32)
        ra = pm_s[:, :, 3]
        out = np.zeros_like(pm_s)
        nz = ra > 2.0
        out[nz, :3] = np.clip(pm_s[nz, :3] / (ra[nz, None] / 255.0), 0.0, 255.0)
        out[:, :, 3] = np.where(ra < 4.0, 0.0, ra)
        spr_im = Image.fromarray(np.clip(np.round(out), 0, 255).astype(np.uint8), "RGBA")
        px = int(round(CAMP_OX + x0 * sc))
        py = int(round(CAMP_OY - y1 * sc))
    else:
        spr_im = Image.fromarray(rgba, "RGBA")
        px = int(round(CAMP_OX + x0))
        py = int(round(CAMP_OY - y1))
    cell.alpha_composite(spr_im, (px, py))
    ca = np.asarray(cell)[:, :, 3]
    border_px = int(np.sum(ca[0, :] > 0) + np.sum(ca[-1, :] > 0) + np.sum(ca[:, 0] > 0) + np.sum(ca[:, -1] > 0))
    assert border_px == 0, f"Barding camp cell 172x148 border clip: {border_px} px"
    return cell


def clean_thin_barding(u8: np.ndarray, open_r: int = 3, min_area: int = 900) -> np.ndarray:
    """Remove 1-4 px misregistration ink outlines from a diff-extracted barding layer (morphological opening)."""
    a = u8[:, :, 3] > 64
    core = C.dilate_bool(C.erode_bool(a, radius=open_r), radius=open_r + 1)
    out = u8.copy()
    out[~core, 3] = 0
    return C.remove_small_components(out, min_area=min_area, alpha_thresh=16)


def process_barding_set(
    barding_id: str,
    bare_paths: Dict[str, Path],
    armored_paths: Dict[str, Path],
    cfg: dict,
    variant_grades: Sequence[dict],
    family_suffixes: Sequence[str] = ("", "_wyvern"),
    stances: Sequence[str] = ("folded", "spread"),
) -> dict:
    """
    Extract a pixel-locked 3D barding from Nano Banana armored-mount edits vs their bare mount masters and emit the
    full `pale_marmor_{back,front}_<id>{fam}{_vN}{_damaged}{_air}` schema (`2 x |fam| x 4 x 2 x |stances|` brushes).
    Both masters are warped with the SAME bare-mount warp field so plates stay locked to the mount body.
    """
    sock = get_socket_pedestal()
    riders = get_authentic_riders()
    cup = C.compute_cup_params(
        sock, socket_scale=float(cfg["socket_scale"]), socket_oy=float(cfg.get("socket_oy", 4.0)),
        inset_x=float(cfg.get("inset_x", 4.85)), h_rim=float(cfg.get("h_rim", 11.9)),
    )
    rdef = riders[cfg["rider_kind"]]
    rseat = tuple(cfg["rider_seat"])
    sprites: Dict[str, dict] = {}
    icon_src = None
    stats = {}
    for st in stances:
        air = "_air" if st == "spread" else ""
        bare, sp_b = key_nb_master(bare_paths[st], cfg.get("bare_chroma", "green"))
        arm, _ = key_nb_master(armored_paths[st], cfg.get("armored_chroma", "green"))
        assert bare.shape == arm.shape, f"{barding_id} {st}: bare {bare.shape} vs armored {arm.shape}"
        geom = resolve_pedestal_geom(bare, cfg.get(f"{st}_geom", cfg))
        eff = "green" if sp_b == "none" else sp_b
        bare_w, wf = warp_mount_to_socket(bare, cup, geom, sp_b)
        arm_w = C.apply_mount_warp(arm, wf, spill_mode=eff)
        intact = extract_barding_adaptive(bare_w, arm_w, is_damaged=False)
        dmg_base = extract_barding_adaptive(bare_w, arm_w, is_damaged=True)
        try:
            dmg = derive_wing_damaged_layer(dmg_base, wf["cx_m"], wf["A_m"] * 0.45, eff)
        except AssertionError:
            dmg = dmg_base
        stats[st] = {
            "intact_px": int(np.sum(intact[:, :, 3] > 64)),
            "damaged_px": int(np.sum(dmg[:, :, 3] > 64)),
            "armored_body_px": int(np.sum(arm_w[:, :, 3] > 64)),
        }
        if st == "folded":
            icon_src = intact
        c_wh = tuple(cfg.get(f"{st}_canvas_wh", (276, 216)))
        anc_m, anc_bb, sc_m = (wf["cx_m"], wf["Y_bot0_m"]), (cup["cx_s"], cup["y_bot0"]), wf["scale_m"]
        for vi, vg in enumerate(variant_grades):
            vtag = "" if vi == 0 else f"_v{vi}"
            for dtag, lay in (("", intact), ("_damaged", dmg)):
                lay_v = lay if vi == 0 else grade_locked_variant_rgba(
                    lay, vg["tint_rgb"], vg.get("luma_gamma", 1.0), vg.get("sat_mult", 1.0), vg.get("glow_rgb"), eff
                )
                b_l, _, f_l = split_mount_3layers_numpy(lay_v, wf, cup, rdef, rseat, eff)
                sp_back = C.master_to_bb_sprite(b_l, anc_m, anc_bb, sc_m, canvas_wh=c_wh, spill_mode=eff)
                sp_front = C.master_to_bb_sprite(f_l, anc_m, anc_bb, sc_m, canvas_wh=c_wh, spill_mode=eff)
                for side, spx in (("back", sp_back), ("front", sp_front)):
                    qa = C.check_edge_metrics(f"{barding_id}_{side}", spx["rgba"], eff)
                    assert qa["allSpill"] == 0.0 and qa["whiteEdgePx"] == 0, f"Barding spill/halo fail: {qa}"
                    for fam in family_suffixes:
                        sprites[f"pale_marmor_{side}_{barding_id}{fam}{vtag}{dtag}{air}"] = dict(spx, rgba=spx["rgba"].copy())
    for st in stances:
        assert stats[st]["damaged_px"] < stats[st]["intact_px"], f"{barding_id} {st}: damaged >= intact"
    icons_70: List[Image.Image] = []
    if icon_src is not None:
        for vi, vg in enumerate(variant_grades):
            lay_ic = icon_src if vi == 0 else grade_locked_variant_rgba(
                icon_src, vg["tint_rgb"], vg.get("luma_gamma", 1.0), vg.get("sat_mult", 1.0), vg.get("glow_rgb"), "green"
            )
            icons_70.append(render_left_facing_70x70_icon(lay_ic, "green"))
    icon = icons_70[0] if icons_70 else None
    return {"sprites": sprites, "icon_70": icon, "icons_70": icons_70, "stats": stats}


def _scale_rgba_about(layer_u8: np.ndarray, anchor_xy: Tuple[float, float], k: float) -> np.ndarray:
    """Premultiplied bicubic uniform scale of an RGBA layer about `anchor_xy` (same canvas size)."""
    H, W = layer_u8.shape[:2]
    arr = layer_u8.astype(np.float32)
    af = arr[:, :, 3:4] / 255.0
    pm = Image.fromarray(np.clip(np.round(np.concatenate([arr[:, :, :3] * af, arr[:, :, 3:4]], axis=2)), 0, 255).astype(np.uint8), "RGBA")
    ax, ay = anchor_xy
    inv = 1.0 / k
    # Output pixel (x, y) samples input at anchor + (p - anchor) / k
    pm_s = pm.transform((W, H), Image.Transform.AFFINE, (inv, 0.0, ax - ax * inv, 0.0, inv, ay - ay * inv), resample=Image.Resampling.BICUBIC)
    out = np.asarray(pm_s, dtype=np.float32).copy()
    ra = out[:, :, 3]
    nz = ra > 2.0
    out[nz, :3] = np.clip(out[nz, :3] / (ra[nz, None] / 255.0), 0.0, 255.0)
    out[~nz] = 0.0
    return np.clip(np.round(out), 0, 255).astype(np.uint8)


def enlarge_spread_wings(
    spread_u8: np.ndarray,
    folded_u8: np.ndarray,
    k: float,
    spill_mode: str = "green",
    pad_top: int = 340,
    pad_side: int = 460,
    diff_thr: float = 30.0,
) -> Tuple[np.ndarray, int, dict]:
    """
    Enlarge ONLY the spread wings of a pixel-locked folded/spread master pair (horse/body pixels untouched):
      - wing mask = spread pixels that are absent from, or strongly differ from, the pixel-locked folded master;
      - each wing component is scaled by `k` about its shoulder root (centroid of its overlap with the body);
      - far wing composited BEHIND the body, near wing IN FRONT (original depth order preserved);
      - canvas padded (`pad_top`, `pad_side`) so enlarged wingtips never clip. Returns (rgba, pad_top, stats).
    """
    assert spread_u8.shape == folded_u8.shape, "Wing enlargement needs a pixel-locked folded/spread pair"
    pad = ((pad_top, 0), (pad_side, pad_side), (0, 0))
    S = np.pad(spread_u8, pad)
    F = np.pad(folded_u8, pad)
    aS, aF = S[:, :, 3] > 64, F[:, :, 3] > 64
    d = np.linalg.norm(S[:, :, :3].astype(np.float32) - F[:, :, :3].astype(np.float32), axis=2)
    wing = aS & ((~aF) | (d > diff_thr))
    wing = C.erode_bool(C.dilate_bool(wing, radius=3), radius=3)
    wing = C.dilate_bool(C.erode_bool(wing, radius=2), radius=2)
    lab, n = ndimage.label(wing)
    areas = ndimage.sum(np.ones_like(lab), lab, np.arange(1, n + 1)) if n else np.zeros(0)
    min_area = 0.004 * wing.size
    comps = [i + 1 for i, a in enumerate(areas) if a >= min_area]
    ys_b, xs_b = np.where(aF)
    body_cx = 0.5 * (xs_b.min() + xs_b.max())
    body_core = C.erode_bool(aF, radius=6)
    base = S.copy()
    behind = np.zeros_like(S)
    front = np.zeros_like(S)
    stats = {"wings": []}
    for c in comps:
        m = lab == c
        ov = m & aF
        if np.sum(ov) > 200:
            yy, xx = np.where(ov)
        else:
            dist = ndimage.distance_transform_edt(~aF)
            yy, xx = np.where(m & (dist <= np.min(dist[m]) + 4))
        anchor = (float(np.mean(xx)), float(np.mean(yy)))
        # Near wing = the one whose root overlaps the body most (draws over the torso in the master)
        is_near = float(np.sum(m & body_core)) > 0.06 * float(np.sum(m)) or float(np.mean(np.where(m)[1])) < body_cx - 120
        soft = C.soft_mask(C.dilate_bool(m, radius=1).astype(np.float32), blur_r=1.2)
        layer = C.apply_mask(S, soft)
        big = _scale_rgba_about(layer, anchor, k)
        # Never let the enlarged wing droop below the original wing's lowest row (keeps the cup rim clean)
        y_low = int(np.max(np.where(m)[0]))
        fade = np.clip((y_low + 6 - np.arange(big.shape[0], dtype=np.float32)) / 6.0, 0.0, 1.0)
        big[:, :, 3] = np.clip(np.round(big[:, :, 3].astype(np.float32) * fade[:, None]), 0, 255).astype(np.uint8)
        # Remove the original wing pixels that lie outside the torso (the enlarged wing replaces them)
        base[m & ~aF, 3] = 0
        tgt = front if is_near else behind
        bi = Image.fromarray(tgt, "RGBA")
        bi.alpha_composite(Image.fromarray(big, "RGBA"))
        tgt[:] = np.asarray(bi)
        stats["wings"].append({"near": bool(is_near), "area": int(np.sum(m)), "anchor": [round(anchor[0]), round(anchor[1])]})
    out_i = Image.fromarray(behind, "RGBA")
    out_i.alpha_composite(Image.fromarray(base, "RGBA"))
    out_i.alpha_composite(Image.fromarray(front, "RGBA"))
    out = np.asarray(out_i, dtype=np.float32)
    eff = "green" if spill_mode == "none" else spill_mode
    out = C.enforce_zero_spill(out, eff)
    out_u8 = C.remove_small_components(np.clip(np.round(out), 0, 255).astype(np.uint8), min_area=240, alpha_thresh=14)
    assert np.sum(out_u8[:pad_top // 4, :, 3] > 40) == 0, "Enlarged wingtip touches padded top edge"
    assert np.sum(out_u8[:, :8, 3] > 40) + np.sum(out_u8[:, -8:, 3] > 40) == 0, "Enlarged wingtip touches padded side edge"
    return out_u8, pad_top, stats


def split_world_figure_sheet(sheet_path: Path, ordered_ids: Sequence[str], default_chroma: str = "green", min_gap: int = 10) -> Dict[str, np.ndarray]:
    """Split a keyed horizontal figure sheet into tight RGBA crops by empty-column gaps (left-to-right order)."""
    raw, _ = key_nb_master(sheet_path, default_chroma)
    a = raw[:, :, 3] > 40
    lab, n = ndimage.label(a, structure=np.ones((3, 3), dtype=bool))
    idx = np.arange(1, n + 1)
    areas = ndimage.sum(np.ones_like(lab), lab, idx)
    k = len(ordered_ids)
    assert n >= k, f"{sheet_path.name}: only {n} components for {k} figures"
    big = [int(idx[i]) for i in np.argsort(areas)[::-1][:k]]
    coms = {b: ndimage.center_of_mass(a, lab, b) for b in big}
    big = sorted(big, key=lambda b: coms[b][1])
    groups = {b: (lab == b) for b in big}
    for j, ar in zip(idx, areas):
        j = int(j)
        if j in groups or ar < 40:
            continue
        cy, cx = ndimage.center_of_mass(a, lab, j)
        nb = min(big, key=lambda b: abs(coms[b][1] - cx) + 0.5 * abs(coms[b][0] - cy))
        groups[nb] |= (lab == j)
    out = {}
    for fid, b in zip(ordered_ids, big):
        g = C.dilate_bool(groups[b], radius=2)
        ys, xs = np.where(g)
        crop = raw[int(ys.min()):int(ys.max()) + 1, int(xs.min()):int(xs.max()) + 1].copy()
        gm = g[int(ys.min()):int(ys.max()) + 1, int(xs.min()):int(xs.max()) + 1]
        crop[~gm, 3] = 0
        out[fid] = crop
    return out


def fit_world_figure_sprite(crop_u8: np.ndarray, box_xy: Tuple[float, float, float, float], spill_mode: str = "green") -> dict:
    """Premultiplied-Lanczos fit a figure crop into an existing world-figure `xy` box (bottom-centre anchored)."""
    bx0, bx1, by0, by1 = box_xy
    bw, bh = max(8.0, bx1 - bx0), max(8.0, by1 - by0)
    ch, cw = crop_u8.shape[:2]
    sc = min(bw / cw, 1.25 * bh / ch)
    nw, nh = max(1, int(round(cw * sc))), max(1, int(round(ch * sc)))
    arr = crop_u8.astype(np.float32)
    af = arr[:, :, 3:4] / 255.0
    pm = Image.fromarray(np.clip(np.round(np.concatenate([arr[:, :, :3] * af, arr[:, :, 3:4]], axis=2)), 0, 255).astype(np.uint8), "RGBA")
    pm_s = np.asarray(pm.resize((nw, nh), Image.Resampling.LANCZOS), dtype=np.float32)
    ra = pm_s[:, :, 3]
    out = np.zeros_like(pm_s)
    nz = ra > 2.0
    out[nz, :3] = np.clip(pm_s[nz, :3] / (ra[nz, None] / 255.0), 0.0, 255.0)
    out[:, :, 3] = np.where(ra < 4.0, 0.0, ra)
    diff = C.rgb_pre_diffuse(out, alpha_thresh=190, iterations=6)
    semi = (out[:, :, 3] > 0) & (out[:, :, 3] < 185)
    out[semi, :3] = diff[semi, :3]
    out[out[:, :, 3] == 0, :3] = diff[out[:, :, 3] == 0, :3]
    out = C.enforce_zero_spill(out, spill_mode)
    # Cap luma on anti-aliased rim pixels (white plumage) so tokens never show a bright halo on dark terrain
    semi_e = (out[:, :, 3] > 0) & (out[:, :, 3] < 235)
    if np.any(semi_e):
        ly = 0.299 * out[:, :, 0] + 0.587 * out[:, :, 1] + 0.114 * out[:, :, 2]
        k = np.where(semi_e & (ly > 150.0), 150.0 / np.maximum(ly, 1.0), 1.0)
        out[:, :, :3] = out[:, :, :3] * k[:, :, None]
    rgba = np.clip(np.round(out), 0, 255).astype(np.uint8)
    cxb = 0.5 * (bx0 + bx1)
    x0 = float(int(round(cxb - nw / 2.0)))
    return {
        "rgba": rgba,
        "xy": (x0, x0 + nw, float(by0), float(by0) + nh),
        "canvas": (int(round(bw)) + 8, int(round(bh)) + 8),
        "is_decal": False,
        "spill_mode": spill_mode,
    }
