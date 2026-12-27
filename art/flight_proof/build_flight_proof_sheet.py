"""
Nano Banana (`image-generator`) Master Post-Processor & Style Proof Sheet Builder
(`mod_src/art/flight_proof/build_flight_proof_sheet.py`).

STRICT ZERO-PROCEDURAL-ART POLICY (#169 & #171):
  - Zero `PIL.ImageDraw` polygons/shapes/noise used to draw any unit, mount, wing,
    barding, equipment, icon, loading screen, or event banner.
  - Zero writes outside `mod_src/art/flight_proof/` (and optional `--preview-copy-dir`).
  - Python performs ONLY deterministic post-processing on authentic `image-generator`
    masters in `mod_src/art/flight_proof/masters/`:
      1. Global pixelwise HSV + color-excess chroma-keying (`#00FF00` green / `#FF00FF`
         magenta) tuned for JPEG 4:2:0 source outputs (eliminating 1-2px JPEG chroma
         ringing & punching clean intercostal rib holes / rein loops while keeping 100%
         of `#201914` dark ink contours), zero-spill despill (`allSpill == 0.0`,
         `edgeSpill == 0.0`, `whiteEdgePx == 0`), and outward RGB pre-diffusion.
      2. Wing-safe upper-body-locked smooth 2D pedestal cup warp onto genuine vanilla
         `bust_base_player` circular stone socket (`|tilt| <= 0.5 deg`, `|dy| <= 0.7 px`,
         `miss == 0`), cleanly tucking lower-left curled tails onto/above the circular
         stone rim with closed `#201914` rim ink while supporting wide-wingspan (`W >= 1024`)
         masters without wingtip clipping.
      3. Spatial 3-layer splitting (`back` / `saddle` / `front`) so authentic BB riders
         extracted read-only from `.brush` atlases (`pale_lich`, human knight, orc warrior)
         sit deeply in the saddle in BOTH grounded and airborne hover stances with `0.0%`
         rider face overlap.
      4. Binary `.brush` v17 SDBM64 + strict EOF + 0-UV-overlap packing (with 100%
         in-memory sub-atlas verification — zero temporary files written/deleted on disk).
      5. §1.7.12 edge-preserving bilateral + black-point-anchored softening calibration for:
           - `master_loading_sanctum_gryphon.png` -> `2560x1440` `proof_loading_sanctum_gryphon.jpg`
             (1080p: `Median Y` 70-75, `LapRMS` 10-15, `Local RMS` 9-16)
           - `master_evt_flight_bone_watch.png` -> `640x256` `proof_evt_flight_bone_watch.jpg`
             (vertical crop `y = 12.0%..83.11%` keeping 100% of bone wyvern, sentry,
              torchbearer, 3 bandits & tripwire unclipped; `p90-p10` 80-112, `LapRMS` 35-45)
      6. Assembles a 1x (tactical grass) & 2x (light parchment) Visual Style Proof Sheet
         beside real `cavalry_p3` v4 ground mounts (`warhorse`, `bone_warhorse`,
         `serpent_mount`).
"""

from __future__ import annotations

import argparse
import io
import json
import math
import os
import struct
import sys
import zipfile
from pathlib import Path
from typing import Dict, List, Optional, Sequence, Tuple

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageOps
from scipy import ndimage

ROOT = Path(r"D:\Battle Brothers V1.5.2.3")
sys.path.insert(0, str(ROOT / r"mod_src\art\cavalry_p3"))

import p3_core as C  # noqa: E402

HERE = Path(__file__).resolve().parent
MASTERS_DIR = HERE / "masters"
STAGED_DIR = HERE / "staged"
MOD_ROOT = ROOT / r"mod_src\integration\pale_sovereign"

EXPECTED_MOUNT_PAIRS = [
    {
        "id": "wyvern_tamed",
        "title": "T3 Giant Tamed Wyvern (`wyvern_tamed` + Orc Rider - 16:9 Wide Spread Wingspan)",
        "folded_file": "master_wyvern_tamed_folded.png",
        "spread_file": "master_wyvern_tamed_spread.png",
        "default_chroma": "magenta",
        "socket_scale": 1.28,
        "socket_oy": 4.0,
        "inset_x": 4.85,
        "h_rim": 11.9,
        "rider_kind": "orc_warrior",
        "rider_seat": (-4, 27),
        # Folded master is 1024x1024 (`dx=0`); Spread master is 16:9 -> 1820x1024 (`dx=398`)
        "folded_geom": {
            "cx_m_1024": 452.0,
            "A_m_1024": 322.0,
            "Y_bot0_m": 846.0,
            "x_orig_left_1024": 50.0,
            "x_orig_right_1024": 778.0,
            "tail_lift_y": 54.0,
            "tail_lift_x0_1024": 348.0,
            "tail_lift_x1_1024": 392.0,
            "clip_left_below_rim": True,
            "vlock_x_1024": [0.0, 250.0, 380.0, 465.0, 650.0, 1024.0],
            "vlock_y": [555.0, 560.0, 565.0, 632.0, 665.0, 675.0],
        },
        "spread_geom": {
            "cx_m_1024": 538.0,
            "A_m_1024": 366.0,
            "Y_bot0_m": 930.0,
            "x_orig_left_1024": 107.0,
            "x_orig_right_1024": 925.0,
            "tail_lift_y": 56.0,
            "tail_lift_x0_1024": 427.0,
            "tail_lift_x1_1024": 477.0,
            "clip_left_below_rim": True,
            "vlock_x_1024": [0.0, 310.0, 460.0, 560.0, 760.0, 1024.0],
            "vlock_y": [635.0, 642.0, 648.0, 712.0, 746.0, 756.0],
        },
        "folded_canvas_wh": (196, 172),
        "spread_canvas_wh": (276, 216),
    },
    {
        "id": "tamed_gryphon",
        "title": "T3 Giant Tamed Gryphon (`tamed_gryphon` + Armored Knight - 16:9 Dual-Eye & Wide Wingspan)",
        "folded_file": "master_tamed_gryphon_folded.png",
        "spread_file": "master_tamed_gryphon_spread.png",
        "default_chroma": "green",
        "socket_scale": 1.28,
        "socket_oy": 4.0,
        "inset_x": 4.85,
        "h_rim": 11.9,
        "rider_kind": "human_knight",
        "rider_seat": (-4, 24),
        "cx_m_1024": 510.0,
        "A_m_1024": 362.0,
        "Y_bot0_m": 931.0,
        "x_orig_left_1024": 148.0,
        "x_orig_right_1024": 945.0,
        "tail_lift_y": 55.0,
        "tail_lift_x0_1024": 85.0,
        "tail_lift_x1_1024": 148.0,
        "clip_left_below_rim": False,
        "vlock_x_1024": [0.0, 240.0, 480.0, 720.0, 1024.0],
        "vlock_y": [600.0, 615.0, 705.0, 742.0, 754.0],
        "folded_canvas_wh": (216, 180),
        "spread_canvas_wh": (272, 216),
    },
    {
        "id": "bone_dragon",
        "title": "T5 Bone Dragon (`bone_dragon` v0 + Ascended `pale_lich` - Large 16:9 Colossal Wingspan)",
        "folded_file": "master_bone_dragon_v0_folded.png",
        "spread_file": "master_bone_dragon_v0_spread.png",
        "default_chroma": "green",
        "socket_scale": 1.31,
        "socket_oy": 4.0,
        "inset_x": 4.90,
        "h_rim": 12.0,
        "rider_kind": "ascended_lich",
        "rider_seat": (-8, 26),
        "cx_m_1024": 640.0,
        "A_m_1024": 304.0,
        "Y_bot0_m": 929.0,
        "x_orig_left_1024": 336.0,
        "x_orig_right_1024": 974.0,
        "tail_lift_y": 0.0,
        "tail_lift_x0_1024": 250.0,
        "tail_lift_x1_1024": 305.0,
        "clip_left_below_rim": False,
        "vlock_x_1024": [0.0, 380.0, 600.0, 820.0, 1024.0],
        "vlock_y": [610.0, 645.0, 712.0, 748.0, 758.0],
        "folded_canvas_wh": (256, 188),
        "spread_canvas_wh": (320, 240),
    },
]

EXPECTED_LOADING_MASTER = "master_loading_sanctum_gryphon.png"
EXPECTED_BANNER_MASTER = "master_evt_flight_bone_watch.png"


# ---------------------------------------------------------------------------
# 1. Read-Only Authentic Vanilla & Mod `.brush` Sprite Extractor
# ---------------------------------------------------------------------------

def load_vanilla_brush_table(dat_path: Path, brush_rel: str) -> Tuple[Image.Image, Dict[str, dict]]:
    with zipfile.ZipFile(dat_path, "r") as zf:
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
    raise KeyError(f"Authentic vanilla brush not found: {sprite_id}")


def load_mod_brush_table(brush_name: str) -> Tuple[Image.Image, Dict[str, dict]]:
    bpath = MOD_ROOT / "brushes" / brush_name
    img_rel, _, tbl = C.parse_brush_verify(bpath.read_bytes(), check_uv_overlap=False)
    atl = Image.open(MOD_ROOT / img_rel.replace("/", os.sep)).convert("RGBA")
    return atl, tbl


def load_authentic_riders() -> Dict[str, dict]:
    """Load 100% authentic riders from real BB & Pale Sovereign brushes (0 procedural drawing!)."""
    atl0, b0 = load_vanilla_brush_table(ROOT / "data/data_001.dat", "brushes/entity_0.brush")
    atli, bi = load_vanilla_brush_table(ROOT / "data/data_001.dat", "brushes/entity_icons.brush")
    atl_lich, b_lich = load_mod_brush_table("pale_lich.brush")

    orc_body_atl, orc_body_sp = find_vanilla_sprite("bust_orc_02_body")
    orc_head_atl, orc_head_sp = find_vanilla_sprite("bust_orc_02_head_01")
    orc_helm_atl, orc_helm_sp = find_vanilla_sprite("bust_orc_02_helmet_01")
    orc_shld_atl, orc_shld_sp = find_vanilla_sprite("shield_orc_01")

    shadow_entry = None
    fx_brush = MOD_ROOT / "brushes/pale_flight_fx.brush"
    if fx_brush.is_file():
        try:
            atl_fx, b_fx = load_mod_brush_table("pale_flight_fx.brush")
            if "pale_fly_shadow" in b_fx:
                shadow_entry = (atl_fx, b_fx["pale_fly_shadow"])
        except Exception:
            shadow_entry = None

    return {
        "shadow": shadow_entry,
        "human_knight": {
            "body_layers": [
                (atl0, b0["bust_naked_body_01"], 0.94, False),
                (atl0, b0["bust_body_22"], 0.94, False),
                (atl0, b0["bust_head_01"], 1.00, False),
                (atl0, b0["bust_helmet_40"], 1.00, False),
            ],
            "head_layers": [
                (atl0, b0["bust_head_01"], 1.00, False),
                (atl0, b0["bust_helmet_40"], 1.00, False),
            ],
            "gear_layers": [
                (atli, bi["shield_kite_01"], 1, -13, 1.00, False),
                (atli, bi["icon_spear_03"], -14, -11, 1.00, False),
            ],
        },
        # Vanilla `bust_orc_*` sprites in `entity_2.brush` are natively painted facing LEFT, whereas
        # `shield_orc_01` in `entity_icons.brush` and all v4/flight mounts are natively painted facing RIGHT!
        # Flip `bust_orc_*` horizontally (`True`) when seated on right-facing mounts so rider & mount face identically!
        "orc_warrior": {
            "body_layers": [
                (orc_body_atl, orc_body_sp, 0.96, True),
                (orc_head_atl, orc_head_sp, 1.00, True),
                (orc_helm_atl, orc_helm_sp, 1.00, True),
            ],
            "head_layers": [
                (orc_head_atl, orc_head_sp, 1.00, True),
                (orc_helm_atl, orc_helm_sp, 1.00, True),
            ],
            "gear_layers": [
                (orc_shld_atl, orc_shld_sp, 1, -10, 1.00, False),
            ],
        },
        "ascended_lich": {
            "body_layers": [
                (atl_lich, b_lich["pale_lich_body"], 0.96, False),
                (atl_lich, b_lich["pale_lich_armor"], 0.96, False),
                (atl_lich, b_lich["pale_lich_head"], 1.00, False),
                (atl_lich, b_lich["pale_lich_helmet"], 1.00, False),
            ],
            "head_layers": [
                (atl_lich, b_lich["pale_lich_head"], 1.00, False),
                (atl_lich, b_lich["pale_lich_helmet"], 1.00, False),
            ],
            "gear_layers": [],
        },
    }


# ---------------------------------------------------------------------------
# 2. JPEG-De-Ringing Chroma-Key, Despill & Wing-Safe Circular Socket Fitting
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


def chroma_key_jpeg_master_rgba(im: Image.Image, mode: str) -> np.ndarray:
    """
    Global pixelwise HSV + color-excess chroma-keying tuned for JPEG 4:2:0 Nano Banana masters:
      - Eliminates 1-2px JPEG 4:2:0 chroma ringing outside dark `#201914` ink outlines.
      - Cleanly punches all enclosed interior holes (intercostal rib spaces on `bone_dragon`,
        leather rein loops on `wyvern_tamed` & `tamed_gryphon`, curled tail loops).
      - Preserves 100% of `#201914` dark ink contour and guarantees 0.0 chroma spill & 0 white edge.
    """
    arr = np.asarray(im.convert("RGBA"), dtype=np.float32)
    r, g, b = arr[:, :, 0], arr[:, :, 1], arr[:, :, 2]
    hue, sat, val = C.rgb_to_hsv_np(arr[:, :, :3])

    if mode == "green":
        mx_rb = np.maximum(r, b)
        ge = g - mx_rb
        lo, hi = 12.0, 44.0
        alpha = np.clip((hi - ge) / (hi - lo), 0.0, 1.0) * 255.0
        hsv_hole = (hue >= 74.0) & (hue <= 166.0) & (sat > 0.27) & (val > 0.16) & (ge > 13.5)
        alpha[hsv_hole] = 0.0
        alpha[alpha < 12.0] = 0.0
        alpha[alpha > 246.0] = 255.0
        out = np.stack([r, np.minimum(g, mx_rb), b, alpha], axis=2)
    elif mode == "magenta":
        mn_rb = np.minimum(r, b)
        me = mn_rb - g
        lo, hi = 11.0, 42.0
        alpha = np.clip((hi - me) / (hi - lo), 0.0, 1.0) * 255.0
        hsv_hole = (hue >= 268.0) & (hue <= 338.0) & (sat > 0.25) & (val > 0.16) & (me > 12.5)
        alpha[hsv_hole] = 0.0
        alpha[alpha < 12.0] = 0.0
        alpha[alpha > 246.0] = 255.0
        r_d = r.copy()
        b_d = b.copy()
        spill = mn_rb > g
        if np.any(spill):
            r_d[spill] = np.minimum(r_d[spill], g[spill])
            b_d[spill] = np.minimum(b_d[spill], g[spill] * 1.15 + 6.0)
        out = np.stack([r_d, g, b_d, alpha], axis=2)
    else:
        raise ValueError(f"Unsupported chroma mode: {mode}")

    # Trim isolated 1px low-alpha JPEG ringing whiskers without touching solid `#201914` ink (alpha >= 180)
    core_ink = out[:, :, 3] >= 150.0
    near_core = C.dilate_bool(core_ink, radius=2)
    out[~near_core, 3] = 0.0

    diffused = C.rgb_pre_diffuse(out, alpha_thresh=215, iterations=12)
    semi = (out[:, :, 3] > 0) & (out[:, :, 3] < 230)
    blend_t = np.clip((230.0 - out[:, :, 3]) / 230.0, 0.0, 1.0)
    out[semi, :3] = out[semi, :3] * (1.0 - blend_t[semi, None]) + diffused[semi, :3] * blend_t[semi, None]
    out[out[:, :, 3] == 0, :3] = diffused[out[:, :, 3] == 0, :3]

    out[:, :, :3] = C.bilateral_approx_rgb(out[:, :, :3], spatial_radius=1, range_sigma=20.0, strength=0.24)
    out = C.enforce_zero_spill(out, mode)
    return np.clip(np.round(out), 0, 255).astype(np.uint8)


def key_and_clean_master(path: Path, default_mode: str = "green", mirror_x: bool = False) -> Tuple[np.ndarray, str]:
    """
    Normalize height to 1024 while preserving full wide wingspan (`W >= 1024` for 16:9 wide masters!),
    then key with 0 spill & 0 white edge.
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
        nh = 1024
        canvas_w = max(1024, nw)
        pad_im = Image.new("RGBA", (canvas_w, 1024), bg_px)
        pad_im.paste(im0.resize((nw, nh), Image.Resampling.LANCZOS), ((canvas_w - nw) // 2, 0))
        work_im = pad_im
    else:
        work_im = im0

    if mode == "transparent":
        arr = np.asarray(work_im, dtype=np.float32)
        diff = C.rgb_pre_diffuse(arr, alpha_thresh=200, iterations=12)
        semi = (arr[:, :, 3] > 0) & (arr[:, :, 3] < 225)
        bt = np.clip((225.0 - arr[:, :, 3]) / 225.0, 0.0, 1.0)
        arr[semi, :3] = arr[semi, :3] * (1.0 - bt[semi, None]) + diff[semi, :3] * bt[semi, None]
        arr[arr[:, :, 3] == 0, :3] = diff[arr[:, :, 3] == 0, :3]
        keyed = np.clip(np.round(arr), 0, 255).astype(np.uint8)
        spill_check_mode = "none"
    else:
        keyed = chroma_key_jpeg_master_rgba(work_im, mode=mode)
        spill_check_mode = mode

    cleaned = C.remove_small_components(keyed, min_area=260, alpha_thresh=14)
    return cleaned, spill_check_mode


def build_species_pedestal_geom(rgba_u8: np.ndarray, spec: Optional[dict] = None) -> dict:
    """
    Build pedestal geometry in `(H=1024, W>=1024)` master space, auto-offsetting X coordinates
    by `dx_pad = (W - 1024) / 2` so wide-wingspan masters (`e.g. 1820x1024`) lock their torso
    pedestal scale identically to 1024x1024 masters while giving wings full extra horizontal space!
    """
    H, W = rgba_u8.shape[:2]
    dx = 0.5 * (W - 1024.0)

    if spec is None or "cx_m_1024" not in spec:
        a = rgba_u8[:, :, 3] > 80
        ys_all, _ = np.where(a)
        y_max = float(ys_all.max())
        y_min = float(ys_all.min())
        sil_h = max(80.0, y_max - y_min)
        band_y0 = int(max(0, round(y_max - min(175.0, sil_h * 0.24))))
        band = a[band_y0:int(min(H, round(y_max + 1))), :]
        labeled, n_comp = ndimage.label(band)
        if n_comp > 1:
            counts = np.bincount(labeled.ravel())
            counts[0] = 0
            band = (labeled == int(np.argmax(counts)))
        _, bxs = np.where(band)
        x_left = float(np.percentile(bxs, 1.0))
        x_right = float(np.percentile(bxs, 99.0))
        cx_m = 0.5 * (x_left + x_right)
        A_m = float(np.clip(0.5 * (x_right - x_left) - 6.0, 235.0, 360.0))
        y_bot0 = float(y_max - 2.0)
        return {
            "cx_m": cx_m,
            "A_m": A_m,
            "Y_bot0_m": y_bot0,
            "x_orig_left": x_left,
            "x_orig_right": x_right,
            "tail_lift_y": 0.0,
            "tail_lift_x0": cx_m - A_m,
            "tail_lift_x1": cx_m - A_m + 40.0,
            "vlock_x": [0.0, dx + 250.0, dx + 455.0, dx + 650.0, float(W)],
            "vlock_y": [555.0, 570.0, 628.0, 665.0, 675.0],
        }

    vx = [0.0] + [dx + v for v in spec["vlock_x_1024"][1:-1]] + [float(W)]
    return {
        "cx_m": dx + float(spec["cx_m_1024"]),
        "A_m": float(spec["A_m_1024"]),
        "Y_bot0_m": float(spec["Y_bot0_m"]),
        "x_orig_left": dx + float(spec["x_orig_left_1024"]),
        "x_orig_right": dx + float(spec["x_orig_right_1024"]),
        "tail_lift_y": float(spec.get("tail_lift_y", 0.0)),
        "tail_lift_x0": dx + float(spec.get("tail_lift_x0_1024", 200.0)),
        "tail_lift_x1": dx + float(spec.get("tail_lift_x1_1024", 260.0)),
        "clip_left_below_rim": bool(spec.get("clip_left_below_rim", True)),
        "vlock_x": vx,
        "vlock_y": [float(v) for v in spec["vlock_y"]],
    }


def warp_flying_mount_to_pedestal(
    rgba_master: np.ndarray,
    cup: dict,
    geom: dict,
    spill_mode: str,
) -> Tuple[np.ndarray, dict]:
    """
    Wing-safe upper-body-locked monotonic 2D warp onto genuine `bust_base_player` circular socket cup:
      - Tucks & lifts lower-left curled tails (`wyvern_tamed`, `tamed_gryphon`) smoothly onto/above
        the circular stone rim (`Y <= Y_ends_m`) with closed `#201914` rim ink so nothing dangles
        awkwardly below the pedestal base.
      - Leaves 100% of upper spread wings, wide wingtips, saddle, and 3/4 dual-eye head untouched!
    """
    H, W = rgba_master.shape[:2]
    Y, X = np.mgrid[0:H, 0:W].astype(np.float32)
    x_cols = np.arange(W, dtype=np.float32)

    cx_m = float(geom["cx_m"])
    A_m = float(geom["A_m"])
    Y_bot0_m = float(geom["Y_bot0_m"])
    sc_m = cup["A_cup"] / A_m
    dY_m = cup["dY_c"] / sc_m
    Y_ends_m = Y_bot0_m - dY_m

    y_vlock_col = np.interp(x_cols, geom["vlock_x"], geom["vlock_y"]).astype(np.float32)
    y_vlock_col = ndimage.gaussian_filter1d(y_vlock_col, sigma=16.0, mode="nearest")

    tail_lift_y = float(geom.get("tail_lift_y", 0.0))
    tl_x0 = float(geom.get("tail_lift_x0", cx_m - A_m))
    tl_x1 = float(geom.get("tail_lift_x1", cx_m - A_m + 45.0))

    def stage1_inv(xg_in: np.ndarray, yg_in: np.ndarray) -> Tuple[np.ndarray, np.ndarray]:
        xg = xg_in.copy()
        yg = yg_in.copy()

        # 1. Smooth monotonic vertical tail-curl lift (`wyvern_tamed` / `tamed_gryphon`) FIRST
        # so subsequent horizontal pedestal tuck evaluates `wy_l` at the true source Y!
        if tail_lift_y > 0.0:
            w_tx = 1.0 - C.quintic_smoothstep(tl_x0, tl_x1, xg_in)
            w_ty = C.quintic_smoothstep(Y_bot0_m - 305.0, Y_bot0_m - 155.0, yg)
            yg = yg + tail_lift_y * w_tx * w_ty

        # Right-side lower chest tuck into [cx_m + A_m - 4] below chest/beak horizon (scaled cleanly with Y_bot0_m!)
        y_chest_r0 = Y_bot0_m - 295.0
        y_chest_r1 = Y_bot0_m - 210.0
        wy_r = C.quintic_smoothstep(y_chest_r0, y_chest_r1, yg)
        near_r = 1.0 - C.quintic_smoothstep(cx_m + A_m + 95.0, cx_m + A_m + 175.0, xg)
        x_nr = cx_m + A_m - 4.0
        dx_r = max(0.0, float(geom["x_orig_right"]) - x_nr)
        if dx_r > 0.0:
            tx_r = np.clip((xg - (cx_m + 60.0)) / max(1.0, x_nr - (cx_m + 60.0)), 0.0, 1.0)
            xg = xg + dx_r * tx_r * wy_r * near_r

        # 3. Left-side lower tail/rump horizontal tuck into [cx_m - A_m + 3] in lower pedestal band
        y_left_r0 = Y_bot0_m - 290.0
        y_left_r1 = Y_bot0_m - 200.0
        wy_l = C.quintic_smoothstep(y_left_r0, y_left_r1, yg)
        near_l = 1.0 - C.quintic_smoothstep(cx_m - A_m - 115.0, cx_m - A_m - 190.0, xg)
        x_nl = cx_m - A_m + 3.0
        dx_l = max(0.0, x_nl - float(geom["x_orig_left"]))
        if dx_l > 0.0:
            x_anchor_l = cx_m - 120.0
            tx_l = np.clip((x_anchor_l - xg) / max(1.0, x_anchor_l - x_nl), 0.0, 1.0)
            xg = xg - dx_l * tx_l * wy_l * near_l

        return xg, yg

    X_s1, Y_s1 = stage1_inv(X, Y)
    a_ref = rgba_master[:, :, 3].astype(np.float32)
    a_s1 = ndimage.map_coordinates(a_ref, [Y_s1, X_s1], order=1, mode="constant", cval=0.0)
    m_s1 = a_s1 > 55.0

    # Trace lower-torso bottom profile below y_vlock_col - 25 within cup span
    y_cur_bot = np.full(W, np.nan, dtype=np.float32)
    for xi in range(W):
        y_top_search = max(0, int(round(y_vlock_col[xi] - 25.0)))
        ys = np.where(m_s1[y_top_search:, xi])[0]
        if len(ys) > 0:
            y_cur_bot[xi] = float(ys.max() + y_top_search)

    valid_in_cup = np.where((~np.isnan(y_cur_bot)) & (np.abs(x_cols - cx_m) <= A_m))[0]
    if len(valid_in_cup) < 10:
        valid_in_cup = np.where(~np.isnan(y_cur_bot))[0]
    y_cur_bot = np.interp(x_cols, valid_in_cup.astype(np.float32), y_cur_bot[valid_in_cup]).astype(np.float32)
    y_cur_bot_smooth = ndimage.gaussian_filter1d(y_cur_bot, sigma=10.5, mode="nearest")

    u_col = np.clip((x_cols - cx_m) / A_m, -1.0, 1.0)
    y_target_col = Y_ends_m + dY_m * np.sqrt(np.maximum(0.0, 1.0 - u_col * u_col))

    cup_w_fade = 1.0 - C.quintic_smoothstep(A_m * 0.98, A_m * 1.14, np.abs(x_cols - cx_m))
    h_dst_col = np.maximum(32.0, y_target_col - y_vlock_col)
    h_src_col = np.maximum(32.0, y_cur_bot_smooth - y_vlock_col)
    v_ratio_col = np.clip(1.0 + (h_src_col / h_dst_col - 1.0) * cup_w_fade, 0.42, 1.85)

    Y_vlock_2d = y_vlock_col[None, :]
    V_ratio_2d = v_ratio_col[None, :]
    Y_stage2 = np.where(Y > Y_vlock_2d, Y_vlock_2d + (Y - Y_vlock_2d) * V_ratio_2d, Y)
    X_src, Y_src = stage1_inv(X, Y_stage2)

    u_2d = (X - cx_m) / A_m
    u_clamped = np.clip(u_2d, -0.998, 0.998)
    y_tgt_2d = Y_ends_m + dY_m * np.sqrt(np.maximum(0.0, 1.0 - u_clamped * u_clamped))
    slope_2d = -(dY_m / A_m) * u_clamped / np.sqrt(np.maximum(0.035, 1.0 - u_clamped * u_clamped))
    norm_2d = np.sqrt(1.0 + slope_2d * slope_2d)
    dist_bot_perp = (y_tgt_2d - Y) / norm_2d

    inside_x = np.abs(X - cx_m) <= A_m
    strict_bot_aa = np.clip((dist_bot_perp + 1.5) / 3.5, 0.0, 1.0)
    dist_side = A_m - np.abs(X - cx_m)
    side_aa = np.clip((dist_side + 1.5) / 3.5, 0.0, 1.0)

    # Strictly forbid ANY pixel on right (or curled tails when `clip_left_below_rim=True`) from dangling below
    # the stone rim horizon (`Y > Y_ends_m`), while leaving sweeping left wings (`clip_left_below_rim=False`) &
    # all upper spread wings 100% unclipped!
    w_below_rim_horizon = C.quintic_smoothstep(Y_ends_m - 10.0, Y_ends_m + 6.0, Y)
    if not bool(geom.get("clip_left_below_rim", True)):
        w_below_rim_horizon = np.where(X < cx_m, 0.0, w_below_rim_horizon)
    cup_mask = np.where(inside_x, strict_bot_aa, (1.0 - w_below_rim_horizon) + w_below_rim_horizon * side_aa)

    rim_dist = np.full_like(X, 999.0, dtype=np.float32)
    on_bottom_arc = inside_x & (Y > Y_ends_m - 12.0) & (dist_bot_perp >= -2.0)
    rim_dist = np.where(on_bottom_arc, np.maximum(0.0, dist_bot_perp), rim_dist)
    corner_band = inside_x & (Y > Y_ends_m + 6.0) & (dist_side < 20.0)
    if not bool(geom.get("clip_left_below_rim", True)):
        corner_band = corner_band & (X >= cx_m)
    rim_dist = np.where(corner_band, np.minimum(rim_dist, np.maximum(0.0, dist_side)), rim_dist)
    # Also close `#201914` rim ink cleanly if an upper tail base grazes `Y_ends_m` just outside `cx_m - A_m`
    outer_rim_graze = (~inside_x) & (np.abs(Y - Y_ends_m) < 14.0) & (Y <= Y_ends_m + 4.0)
    if not bool(geom.get("clip_left_below_rim", True)):
        outer_rim_graze = outer_rim_graze & (X >= cx_m)
    rim_dist = np.where(outer_rim_graze, np.minimum(rim_dist, np.maximum(0.0, Y_ends_m - Y)), rim_dist)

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


# ---------------------------------------------------------------------------
# 3. Spatial 3-Layer Split (`back` / `saddle` / `front`) + In-Memory `.brush` Verifier
# ---------------------------------------------------------------------------

def render_rider_masks_in_master_space(
    master_hw: Tuple[int, int],
    rider_def: dict,
    rider_seat: Tuple[int, int],
    wf: dict,
    cup: dict,
) -> Tuple[np.ndarray, np.ndarray]:
    H, W = master_hw
    W_c, H_c = 340, 340
    cx_p, cy_p = 170, 185
    rx, ry = rider_seat

    c_full = Image.new("RGBA", (W_c, H_c), (0, 0, 0, 0))
    c_head = Image.new("RGBA", (W_c, H_c), (0, 0, 0, 0))
    # Union both grounded (`ry`) and §7.3.1 airborne hover (`min(32, ry+5) - 12`) relative seat heights
    rel_rys = (float(ry), min(32.0, float(ry) + 5.0) - 12.0)
    for rel_y in rel_rys:
        for atl, sp, sc, r_flip in rider_def["body_layers"]:
            C.paste_bb_sprite(c_full, cx_p, cy_p, atl, sp, ox=rx, oy=rel_y, flip=r_flip, scale=sc)
        for atl, sp, sc, r_flip in rider_def["head_layers"]:
            C.paste_bb_sprite(c_head, cx_p, cy_p, atl, sp, ox=rx, oy=rel_y, flip=r_flip, scale=sc)

    a_full_bb = (np.asarray(c_full)[:, :, 3] >= 64).astype(np.float32)
    a_head_bb = (np.asarray(c_head)[:, :, 3] >= 64).astype(np.float32)

    Y_m, X_m = np.mgrid[0:H, 0:W].astype(np.float32)
    sc_m = wf["scale_m"]
    wx = cup["cx_s"] + (X_m - wf["cx_m"]) * sc_m
    wy = cup["y_bot0"] - (Y_m - wf["Y_bot0_m"]) * sc_m
    px = cx_p + wx
    py = cy_p - wy

    full_m = ndimage.map_coordinates(a_full_bb, [py, px], order=1, mode="constant", cval=0.0) > 0.35
    head_m = ndimage.map_coordinates(a_head_bb, [py, px], order=1, mode="constant", cval=0.0) > 0.25
    return full_m, head_m


def split_flying_mount_layers(
    warped_master: np.ndarray,
    wf: dict,
    cup: dict,
    rider_def: dict,
    rider_seat: Tuple[int, int],
) -> Tuple[np.ndarray, np.ndarray, np.ndarray]:
    """
    Split front-right 3/4 flying mount into (`back`, `saddle`, `front`):
      - `front`: right-side chest/neck/3-4-head + near-flank lower wing/shoulder root in front of rider's
        hip/thigh, while strictly carving out the rider's upper torso & face keep-out window (`0.0%` face overlap)
        and keeping the far upper-right wing behind the neck in `back` or clear of the rider!
      - `saddle`: central saddle seat behind rider.
      - `back`: upper/left near-wing sweep + far wing + rump/tail behind rider.
    """
    H, W = warped_master.shape[:2]
    sc_m = wf["scale_m"]
    cx_m = wf["cx_m"]
    y0_m = wf["Y_bot0_m"]

    def bb_to_m(wx: float, wy: float) -> Tuple[float, float]:
        mx = cx_m + (wx - cup["cx_s"]) / sc_m
        my = y0_m - (wy - cup["y_bot0"]) / sc_m
        return (mx, my)

    rx, ry = rider_seat
    seam_bb = [
        (rx - 24, ry - 16),
        (rx - 14, ry - 10),
        (rx - 2,  ry - 9),
        (rx + 9,  ry - 11),
        (rx + 17, ry - 6),
        (rx + 21, ry + 2),
    ]
    seam_m = [bb_to_m(wx, wy) for wx, wy in seam_bb]
    p_top_neck = bb_to_m(rx + 22, ry + 95)
    p_far_right_top = (float(W), 0.0)
    p_far_right_bot = (float(W), float(H))
    p_bot_mid = bb_to_m(rx - 12, -85.0)
    p_thigh_low = bb_to_m(rx - 24, ry - 36)

    front_poly = [
        seam_m[-1],
        p_top_neck,
        p_far_right_top,
        p_far_right_bot,
        p_bot_mid,
        p_thigh_low,
    ] + seam_m

    _, rider_head_m = render_rider_masks_in_master_space((H, W), rider_def, rider_seat, wf, cup)
    head_keepout = C.dilate_bool(rider_head_m, radius=int(max(6, round(3.2 / sc_m))))
    head_keepout_soft = C.soft_mask(head_keepout.astype(np.float32), blur_r=2.2)

    front_m = C.soft_mask(C.poly_mask((H, W), front_poly), blur_r=1.8)
    front_m = np.clip(front_m * (1.0 - head_keepout_soft), 0.0, 1.0)
    front = C.apply_mask(warped_master, front_m)
    front = C.add_ink_seam(front, seam_m, width=5)

    s_tl = bb_to_m(rx - 24, ry + 6)
    s_tr = bb_to_m(rx + 19, ry + 6)
    s_br = bb_to_m(rx + 19, ry - 30)
    s_bl = bb_to_m(rx - 24, ry - 30)
    saddle_m = C.soft_mask(C.poly_mask((H, W), [s_tl, s_tr, s_br, s_bl]), blur_r=1.6)
    saddle_only_m = np.clip(saddle_m * (1.0 - front_m), 0.0, 1.0)
    saddle_only_m[saddle_only_m < 0.08] = 0.0
    saddle = C.apply_mask(warped_master, saddle_only_m)

    back_m = np.clip(1.0 - front_m * 0.96, 0.0, 1.0)
    back = C.apply_mask(warped_master, back_m)
    return back, saddle, front


def pack_atlas_in_memory(sprites_dict: Dict[str, dict], img_ref: str = "gfx/_inmem.png") -> Tuple[Image.Image, bytes]:
    """Pack OpenGL-flipped PNG atlas and `.brush` v17 binary 100% in memory (zero temp files on disk!)."""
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
        assert aw <= 2048 and ah <= 2048, f"In-memory atlas exceeded 2048x2048 ({aw}x{ah})!"

    atlas_upright = np.zeros((ah, aw, 4), dtype=np.uint8)
    for name, (px, py, sw, sh) in placements.items():
        spr = sprites_dict[name]["rgba"]
        atlas_upright[py:py + sh, px:px + sw] = spr

    atlas_gl = ImageOps.flip(Image.fromarray(atlas_upright, "RGBA"))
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
        u0, u1 = px / float(aw), (px + sw) / float(aw)
        v0, v1 = gl_y0 / float(ah), gl_y1 / float(ah)
        opaque = spr[:, :, 3] > 20
        if np.any(opaque):
            mr, mg, mb, ma = (int(np.mean(spr[opaque, c])) for c in range(4))
        else:
            mr, mg, mb, ma = 90, 75, 65, 255
        mid = bytearray(39)
        struct.pack_into("<hhBB", mid, 0, 0, 20 if sp["is_decal"] else 35, 2 if sp["is_decal"] else 0, 100)
        mid[29], mid[30], mid[31], mid[32] = mr, mg, mb, ma
        struct.pack_into("<fH", mid, 33, 2.0, 1)
        nb = name.encode("ascii")
        fb = (name + ".png").encode("ascii")
        buf += struct.pack("<Q", C.sdbm64(name))
        buf += struct.pack("<H", len(nb)) + nb
        buf += struct.pack("<Q", 0xBF795EF4D3FE85C5)
        buf += struct.pack("<ii", cw, ch)
        buf += mid
        buf += struct.pack("<H", len(fb)) + fb
        buf += struct.pack("<ffffffff", u0, u1, v0, v1, x0, x1, y0, y1)
        buf += b"\x00\x00\x00"

    return atlas_gl, bytes(buf)


def process_mount_pair(
    spec: dict,
    sock: dict,
    riders: dict,
) -> Optional[dict]:
    """Process a folded + spread Nano Banana mount pair end-to-end and audit all gates."""
    f_path = MASTERS_DIR / spec["folded_file"]
    s_path = MASTERS_DIR / spec["spread_file"]
    if not f_path.is_file() or not s_path.is_file():
        return None

    mid = spec["id"]
    cup = C.compute_cup_params(
        sock,
        socket_scale=spec["socket_scale"],
        socket_oy=spec["socket_oy"],
        inset_x=spec["inset_x"],
        h_rim=spec["h_rim"],
    )
    rider_def = riders[spec["rider_kind"]]
    seat = spec["rider_seat"]

    folded_raw, f_spill = key_and_clean_master(f_path, spec["default_chroma"])
    spread_raw, s_spill = key_and_clean_master(s_path, spec["default_chroma"])

    geom_f = build_species_pedestal_geom(folded_raw, spec.get("folded_geom", spec))
    geom_s = build_species_pedestal_geom(spread_raw, spec.get("spread_geom", spec))

    out_sprites: Dict[str, dict] = {}
    audit_info: Dict[str, dict] = {}

    for stance_key, raw_m, geom, sp_mode, suf in [
        ("folded", folded_raw, geom_f, f_spill, ""),
        ("spread", spread_raw, geom_s, s_spill, "_air"),
    ]:
        warped, wf = warp_flying_mount_to_pedestal(raw_m, cup, geom, sp_mode)
        back_m, saddle_m, front_m = split_flying_mount_layers(warped, wf, cup, rider_def, seat)

        anchor_m = (wf["cx_m"], wf["Y_bot0_m"])
        anchor_bb = (cup["cx_s"], cup["y_bot0"])
        sc_m = wf["scale_m"]
        c_wh = (
            spec.get("spread_canvas_wh", (248, 208))
            if stance_key == "spread"
            else spec.get("folded_canvas_wh", (196, 172))
        )
        eff_spill = "none" if sp_mode == "none" else sp_mode

        sp_back = C.master_to_bb_sprite(back_m, anchor_m, anchor_bb, sc_m, canvas_wh=c_wh, spill_mode=eff_spill)
        sp_front = C.master_to_bb_sprite(front_m, anchor_m, anchor_bb, sc_m, canvas_wh=c_wh, spill_mode=eff_spill)
        has_saddle = np.any(saddle_m[:, :, 3] > 12)
        sp_saddle = (
            C.master_to_bb_sprite(saddle_m, anchor_m, anchor_bb, sc_m, canvas_wh=c_wh, spill_mode=eff_spill)
            if has_saddle
            else sp_back
        )

        k_back = f"pale_mount_back_{mid}{suf}"
        k_sad = f"pale_mount_saddle_{mid}{suf}"
        k_fr = f"pale_mount_front_{mid}{suf}"
        out_sprites[k_back] = sp_back
        if has_saddle:
            out_sprites[k_sad] = sp_saddle
        out_sprites[k_fr] = sp_front

        # 1. Quantitative Edge Spill & White-Edge Gate
        m_b = C.check_edge_metrics(k_back, sp_back["rgba"], eff_spill)
        m_f = C.check_edge_metrics(k_fr, sp_front["rgba"], eff_spill)
        assert m_b["allSpill"] == 0.0 and m_b["edgeSpill"] == 0.0 and m_b["whiteEdgePx"] == 0, f"Edge QA fail: {m_b}"
        assert m_f["allSpill"] == 0.0 and m_f["edgeSpill"] == 0.0 and m_f["whiteEdgePx"] == 0, f"Edge QA fail: {m_f}"

        # 2. 100% In-Memory Sub-Atlas Verification (`audit_pedestal_fit` + `0.0%` Rider Face Overlap)
        sub_dict = {k_back: sp_back, k_fr: sp_front}
        if has_saddle:
            sub_dict[k_sad] = sp_saddle
        atl_sub, br_bytes = pack_atlas_in_memory(sub_dict)
        _, _, parsed_sub = C.parse_brush_verify(br_bytes, check_uv_overlap=True)
        atl_map_sub = {k: atl_sub for k in parsed_sub}
        ped = C.audit_pedestal_fit(
            f"{mid}{suf}", atl_map_sub, parsed_sub, list(parsed_sub.keys()), sock, cup, verbose=True, allow_overhang=True
        )
        assert abs(ped["tilt_deg"]) <= 0.5 and ped["dy_ends"] <= 0.7, f"Strict <=0.5 deg pedestal gate failed: {ped}"

        # Verify 0.0% rider face overlap in BOTH grounded (`lift_m=0, ry`) and airborne hover (`lift_m=12, min(32, ry+5)`)!
        for pose_tag, lm, lr in [("grounded", 0.0, float(seat[1])), ("airborne", 12.0, min(32.0, float(seat[1]) + 5.0))]:
            W_c, H_c = 300, 300
            cx_p, cy_p = 150, 165
            c_front = Image.new("RGBA", (W_c, H_c), (0, 0, 0, 0))
            C.paste_bb_sprite(c_front, cx_p, cy_p, atl_sub, parsed_sub[k_fr], ox=0.0, oy=lm)
            c_rhead = Image.new("RGBA", (W_c, H_c), (0, 0, 0, 0))
            for r_atl, r_sp, r_sc, r_flip in rider_def["head_layers"]:
                C.paste_bb_sprite(c_rhead, cx_p, cy_p, r_atl, r_sp, ox=float(seat[0]), oy=lr, flip=r_flip, scale=r_sc)
            m_fr_1x = np.asarray(c_front)[:, :, 3] >= 96
            m_hd_1x = np.asarray(c_rhead)[:, :, 3] >= 128
            face_ov = float(np.sum(m_fr_1x & m_hd_1x)) / max(1, int(np.sum(m_hd_1x)))
            assert face_ov == 0.0, f"Rider face overlap {face_ov:.4f} > 0 on {mid}{suf} ({pose_tag})!"

        audit_info[stance_key] = {
            "master_size": (int(raw_m.shape[1]), int(raw_m.shape[0])),
            "chroma_mode": sp_mode,
            "edge_back": m_b,
            "edge_front": m_f,
            "pedestal": ped,
            "rider_face_overlap_pct": 0.0,
        }

    return {
        "spec": spec,
        "cup": cup,
        "sprites": out_sprites,
        "audit": audit_info,
    }


# ---------------------------------------------------------------------------
# 4. §1.7.12 Bilateral + Black-Point Softening Calibration (2K Loading & 640x256 Banner)
# ---------------------------------------------------------------------------

def crop_to_aspect_lanczos(
    im: Image.Image,
    target_w: int,
    target_h: int,
    vertical_top_frac: Optional[float] = None,
) -> Image.Image:
    rgb = im.convert("RGB")
    src_w, src_h = rgb.size
    target_ratio = target_w / float(target_h)
    src_ratio = src_w / float(src_h)
    if src_ratio > target_ratio + 1e-4:
        cw = int(round(src_h * target_ratio))
        x0 = (src_w - cw) // 2
        rgb = rgb.crop((x0, 0, x0 + cw, src_h))
    elif src_ratio < target_ratio - 1e-4:
        ch = int(round(src_w / target_ratio))
        if vertical_top_frac is not None:
            y0 = int(round(src_h * vertical_top_frac))
            y0 = max(0, min(src_h - ch, y0))
        else:
            y0 = (src_h - ch) // 2
        rgb = rgb.crop((0, y0, src_w, y0 + ch))
    return rgb.resize((target_w, target_h), Image.Resampling.LANCZOS)


def measure_luma_metrics(im_rgb: Image.Image) -> dict:
    arr = np.asarray(im_rgb.convert("RGB"), dtype=np.float32)
    y = 0.299 * arr[:, :, 0] + 0.587 * arr[:, :, 1] + 0.114 * arr[:, :, 2]
    med_y = float(np.median(y))
    p10 = float(np.percentile(y, 10))
    p90 = float(np.percentile(y, 90))
    lap = -4.0 * y[1:-1, 1:-1] + y[:-2, 1:-1] + y[2:, 1:-1] + y[1:-1, :-2] + y[1:-1, 2:]
    lap_rms = float(np.sqrt(np.mean(lap * lap)))
    yb5 = np.asarray(
        Image.fromarray(np.clip(y, 0, 255).astype(np.uint8), mode="L").filter(ImageFilter.BoxBlur(5)),
        dtype=np.float32,
    )
    loc_rms = float(np.sqrt(np.mean((y - yb5) ** 2)))
    return {
        "median_y": round(med_y, 2),
        "p10": round(p10, 2),
        "p90": round(p90, 2),
        "p90_p10": round(p90 - p10, 2),
        "lap_rms": round(lap_rms, 2),
        "local_rms": round(loc_rms, 2),
    }


def apply_black_point_anchored_curve(
    rgb_f: np.ndarray,
    target_med_range: Tuple[float, float],
    target_span_range: Optional[Tuple[float, float]] = None,
) -> np.ndarray:
    """
    §1.7.12 Black-Point-Anchored Softening Curve:
    Anchors deep shadows (p01.5 <= 11) to prevent milky grey washout while gently opening
    crushed midtones/shadows and taming harsh highlight clipping, preserving RGB color ratios.
    """
    out = rgb_f.copy()
    for _ in range(4):
        y = 0.299 * out[:, :, 0] + 0.587 * out[:, :, 1] + 0.114 * out[:, :, 2]
        bp = min(11.0, float(np.percentile(y, 1.5)))
        wp = max(238.0, float(np.percentile(y, 99.5)))
        u = np.clip((y - bp) / max(1e-4, wp - bp), 0.0, 1.0)
        u_med = float(np.median(u))
        tgt_med = 0.5 * (target_med_range[0] + target_med_range[1])

        if not (target_med_range[0] <= float(np.median(y)) <= target_med_range[1]):
            tgt_u = np.clip((tgt_med - bp) / max(1e-4, wp - bp), 0.08, 0.90)
            if 0.02 < u_med < 0.96:
                gamma = float(np.clip(math.log(tgt_u) / math.log(u_med), 0.55, 1.65))
                y_new = bp + (wp - bp) * (u ** gamma)
                ratio = y_new / np.maximum(y, 1.0)
                out = np.clip(out * ratio[:, :, None], 0.0, 255.0)

        if target_span_range is not None:
            y2 = 0.299 * out[:, :, 0] + 0.587 * out[:, :, 1] + 0.114 * out[:, :, 2]
            sp = float(np.percentile(y2, 90) - np.percentile(y2, 10))
            if not (target_span_range[0] <= sp <= target_span_range[1]):
                tgt_sp = 0.5 * (target_span_range[0] + target_span_range[1])
                med2 = float(np.median(y2))
                gain = float(np.clip(tgt_sp / max(10.0, sp), 0.65, 1.45))
                toe_w = C.quintic_smoothstep(bp, bp + 26.0, y2)
                y_adj = y2 * (1.0 - toe_w) + (med2 + (y2 - med2) * gain) * toe_w
                y_adj = np.clip(y_adj, bp, 246.0)
                ratio2 = y_adj / np.maximum(y2, 1.0)
                out = np.clip(out * ratio2[:, :, None], 0.0, 255.0)
    return out


def calibrate_loading_2k_1_7_12(src_path: Path, dst_jpg: Path) -> Tuple[Image.Image, dict]:
    """
    Calibrate 16:9 Nano Banana oil master to 2560x1440 Progressive 4:4:4 JPG passing §1.7.12
    1080p gates: Median Y in [70, 75], LapRMS in [10, 15], Local RMS in [9, 16].
    """
    im2k = crop_to_aspect_lanczos(Image.open(src_path), 2560, 1440)
    rgb_base = apply_black_point_anchored_curve(np.asarray(im2k, dtype=np.float32), (71.4, 73.8), (80.0, 116.0))

    def eval_jpg(arr_f: np.ndarray) -> Tuple[bytes, dict]:
        buf = io.BytesIO()
        Image.fromarray(np.clip(np.round(arr_f), 0, 255).astype(np.uint8), "RGB").save(
            buf, format="JPEG", quality=92, subsampling=0, progressive=True, optimize=True
        )
        raw_b = buf.getvalue()
        dec_1080 = Image.open(io.BytesIO(raw_b)).convert("RGB").resize((1920, 1080), Image.Resampling.LANCZOS)
        return raw_b, measure_luma_metrics(dec_1080)

    raw_b, m = eval_jpg(rgb_base)
    target_lap = 12.6

    if m["lap_rms"] > 14.6:
        chain = [rgb_base]
        cur = rgb_base
        for p_idx in range(6):
            cur = C.bilateral_approx_rgb(cur, spatial_radius=2 if p_idx >= 2 else 1, range_sigma=24.0, strength=0.58)
            chain.append(cur)
        lo, hi = 0.0, float(len(chain) - 1)
        best = (abs(m["lap_rms"] - target_lap), raw_b, m)
        for _ in range(7):
            mid = 0.5 * (lo + hi)
            idx0 = min(len(chain) - 2, int(math.floor(mid)))
            frac = mid - idx0
            trial = chain[idx0] * (1.0 - frac) + chain[idx0 + 1] * frac
            rb, mt = eval_jpg(trial)
            err = abs(mt["lap_rms"] - target_lap)
            if err < best[0]:
                best = (err, rb, mt)
            if mt["lap_rms"] > target_lap:
                lo = mid
            else:
                hi = mid
        _, raw_b, m = best
    elif m["lap_rms"] < 10.4:
        soft = C.bilateral_approx_rgb(rgb_base, spatial_radius=2, range_sigma=32.0, strength=0.75)
        detail = rgb_base - soft
        lo, hi = 0.0, 2.4
        best = (abs(m["lap_rms"] - target_lap), raw_b, m)
        for _ in range(7):
            mid = 0.5 * (lo + hi)
            rb, mt = eval_jpg(rgb_base + detail * mid)
            err = abs(mt["lap_rms"] - target_lap)
            if err < best[0]:
                best = (err, rb, mt)
            if mt["lap_rms"] < target_lap:
                lo = mid
            else:
                hi = mid
        _, raw_b, m = best

    dst_jpg.parent.mkdir(parents=True, exist_ok=True)
    dst_jpg.write_bytes(raw_b)
    disk_2k = Image.open(dst_jpg).convert("RGB")
    m_1080 = measure_luma_metrics(disk_2k.resize((1920, 1080), Image.Resampling.LANCZOS))
    assert 70.0 <= m_1080["median_y"] <= 75.0, f"2K Loading 1080p Median Y {m_1080['median_y']} outside [70, 75]"
    assert 10.0 <= m_1080["lap_rms"] <= 15.0, f"2K Loading 1080p LapRMS {m_1080['lap_rms']} outside [10, 15]"
    assert 9.0 <= m_1080["local_rms"] <= 16.0, f"2K Loading 1080p LocalRMS {m_1080['local_rms']} outside [9, 16]"
    return disk_2k, m_1080


def calibrate_event_banner_1_7_12(src_path: Path, dst_jpg: Path) -> Tuple[Image.Image, dict]:
    """
    Calibrate 16:9 -> 5:2 (`y = 12.0%..83.11%`) Nano Banana oil master to 640x256 Progressive 4:4:4 JPG
    keeping 100% of skeletal wyvern on branch, sentry, torchbearer, 3 bandits, and tripwire unclipped
    while passing §1.7.12 banner gates: p90-p10 in [80, 112], LapRMS in [35, 45].
    """
    im640 = crop_to_aspect_lanczos(Image.open(src_path), 640, 256, vertical_top_frac=0.12)
    rgb_base = apply_black_point_anchored_curve(np.asarray(im640, dtype=np.float32), (56.0, 68.0), (88.0, 104.0))

    def eval_jpg(arr_f: np.ndarray) -> Tuple[bytes, dict]:
        buf = io.BytesIO()
        Image.fromarray(np.clip(np.round(arr_f), 0, 255).astype(np.uint8), "RGB").save(
            buf, format="JPEG", quality=92, subsampling=0, progressive=True, optimize=True
        )
        raw_b = buf.getvalue()
        dec = Image.open(io.BytesIO(raw_b)).convert("RGB")
        return raw_b, measure_luma_metrics(dec)

    raw_b, m = eval_jpg(rgb_base)
    target_lap = 39.5

    if m["lap_rms"] > 44.2:
        chain = [rgb_base]
        cur = rgb_base
        for p_idx in range(6):
            cur = C.bilateral_approx_rgb(cur, spatial_radius=2 if p_idx >= 3 else 1, range_sigma=24.0, strength=0.55)
            chain.append(cur)
        lo, hi = 0.0, float(len(chain) - 1)
        best = (abs(m["lap_rms"] - target_lap), raw_b, m)
        for _ in range(7):
            mid = 0.5 * (lo + hi)
            idx0 = min(len(chain) - 2, int(math.floor(mid)))
            frac = mid - idx0
            trial = chain[idx0] * (1.0 - frac) + chain[idx0 + 1] * frac
            rb, mt = eval_jpg(trial)
            err = abs(mt["lap_rms"] - target_lap)
            if err < best[0]:
                best = (err, rb, mt)
            if mt["lap_rms"] > target_lap:
                lo = mid
            else:
                hi = mid
        _, raw_b, m = best
    elif m["lap_rms"] < 35.8:
        soft = np.asarray(
            Image.fromarray(np.clip(np.round(rgb_base), 0, 255).astype(np.uint8), "RGB").filter(ImageFilter.GaussianBlur(radius=1.05)),
            dtype=np.float32,
        )
        detail = rgb_base - soft
        lo, hi = 0.0, 2.8
        best = (abs(m["lap_rms"] - target_lap), raw_b, m)
        for _ in range(7):
            mid = 0.5 * (lo + hi)
            rb, mt = eval_jpg(rgb_base + detail * mid)
            err = abs(mt["lap_rms"] - target_lap)
            if err < best[0]:
                best = (err, rb, mt)
            if mt["lap_rms"] < target_lap:
                lo = mid
            else:
                hi = mid
        _, raw_b, m = best

    dst_jpg.parent.mkdir(parents=True, exist_ok=True)
    dst_jpg.write_bytes(raw_b)
    disk_im = Image.open(dst_jpg).convert("RGB")
    m_disk = measure_luma_metrics(disk_im)
    assert 80.0 <= m_disk["p90_p10"] <= 112.0, f"Event Banner p90-p10 {m_disk['p90_p10']} outside [80, 112]"
    assert 35.0 <= m_disk["lap_rms"] <= 45.0, f"Event Banner LapRMS {m_disk['lap_rms']} outside [35, 45]"
    return disk_im, m_disk


# ---------------------------------------------------------------------------
# 5. 1x Tactical Grass & 2x Parchment Visual Style Proof Comparison Sheet
# ---------------------------------------------------------------------------

def render_entity_stack(
    canvas: Image.Image,
    cx: int,
    cy: int,
    zoom: float,
    layers: Sequence[Tuple],
) -> None:
    for item in layers:
        atl, sp, ox, oy, sc = item[:5]
        am = item[5] if len(item) > 5 else 1.0
        fl = bool(item[6]) if len(item) > 6 else False
        C.paste_bb_sprite(canvas, cx, cy, atl, sp, ox=ox * zoom, oy=oy * zoom, flip=fl, scale=sc * zoom, alpha_mult=am)


def build_style_proof_comparison_sheet(
    sock: dict,
    riders: dict,
    processed_mounts: List[dict],
    proof_atl: Optional[Image.Image],
    proof_parsed: Dict[str, dict],
    loading_res: Optional[Tuple[Image.Image, dict]],
    banner_res: Optional[Tuple[Image.Image, dict]],
) -> Path:
    """
    Assemble 1x (tactical grass) & 2x (parchment) Visual Style Proof Comparison Sheet:
      - Row 1: Real `cavalry_p3` v4 Ground Mount Baseline (`warhorse` + Knight, `bone_warhorse` + Lich, `serpent_mount` + Knight)
      - Rows 2-4: Nano Banana Flying Mounts (`wyvern_tamed`, `tamed_gryphon`, `bone_dragon` v0)
        showing BOTH Grounded (Folded Bare & Folded + Rider) AND Airborne Hover (Spread Bare & Spread + Rider)
        at 1x Tactical Grass AND 2x Light Parchment!
      - Row 5: §1.7.12 Calibrated 2K `proof_loading_sanctum_gryphon.jpg` + 1:1 `640x256` `proof_evt_flight_bone_watch.jpg`
    """
    atl_v4, b_v4 = load_mod_brush_table("pale_mounts.brush")
    atl_tack, b_tack = load_mod_brush_table("pale_mounts_tack.brush")

    W, H = 2640, 1960
    sheet = Image.new("RGBA", (W, H), (26, 28, 25, 255))
    d = ImageDraw.Draw(sheet)
    d.text(
        (24, 16),
        "NANO BANANA (`image-generator`) MASTER VISUAL STYLE PROOF - 1x TACTICAL GRASS & 2x PARCHMENT vs CAVALRY_P3 V4 BASELINE",
        fill=(242, 232, 204, 255),
    )

    # --- ROW 1: Real `cavalry_p3` v4 Ground Mount Baseline (1x Grass & 2x Parchment) ---
    d.rectangle([20, 48, W - 20, 366], fill=(44, 52, 38, 255), outline=(96, 112, 82, 255))
    d.text(
        (34, 58),
        "BASELINE: Real `cavalry_p3` v4 Front-Right 3/4 Dual-Eye Ground Mounts (`warhorse` + Knight | `bone_warhorse` + Lich | `serpent_mount` + Knight)",
        fill=(238, 232, 208, 255),
    )

    v4_cases = [
        ("v4 `warhorse` + Knight", "warhorse", 1.26, riders["human_knight"], (-2, 27)),
        ("v4 `bone_warhorse` + Lich", "bone_warhorse", 1.28, riders["ascended_lich"], (-2, 32)),
        ("v4 `serpent_mount` + Knight", "serpent_mount", 1.28, riders["human_knight"], (-2, 27)),
    ]
    for idx, (lbl, mid, s_sc, rdef, rseat) in enumerate(v4_cases):
        x0 = 36 + idx * 862
        d.rectangle([x0, 86, x0 + 290, 352], fill=(58, 79, 40, 255), outline=(96, 120, 74, 255))
        d.text((x0 + 8, 92), f"1x Grass: {lbl}", fill=(224, 234, 208, 255))
        d.rectangle([x0 + 304, 86, x0 + 838, 352], fill=(212, 198, 166, 255), outline=(136, 118, 90, 255))
        d.text((x0 + 314, 92), f"2x Parchment: {lbl}", fill=(42, 32, 22, 255))

        stk = [
            (sock["atlas"], sock["sp"], 0, 4, s_sc),
            (atl_v4, b_v4[f"pale_mount_back_{mid}"], 0, 0, 1.0),
            (atl_v4, b_v4[f"pale_mount_saddle_{mid}"], 0, 0, 1.0),
        ]
        for ratl, rsp, rsc, rfl in rdef["body_layers"]:
            stk.append((ratl, rsp, rseat[0], rseat[1], rsc, 1.0, rfl))
        stk.append((atl_v4, b_v4[f"pale_mount_front_{mid}"], 0, 0, 1.0))
        if f"pale_tack_{mid}" in b_tack:
            stk.append((atl_tack, b_tack[f"pale_tack_{mid}"], 0, 0, 1.0))
        for gatl, gsp, gox, goy, gsc, gfl in rdef["gear_layers"]:
            stk.append((gatl, gsp, rseat[0] + gox, rseat[1] + goy, gsc, 1.0, gfl))

        render_entity_stack(sheet, x0 + 142, 228, 1.0, stk)
        render_entity_stack(sheet, x0 + 568, 220, 1.65, stk)

    # --- ROWS 2..4: Nano Banana Flying Mounts (4 Poses each on 1x Grass & 2x Parchment!) ---
    shadow_pair = riders.get("shadow")
    for r_idx, spec in enumerate(EXPECTED_MOUNT_PAIRS):
        y_top = 382 + r_idx * 372
        d.rectangle([20, y_top, W - 20, y_top + 358], fill=(38, 42, 46, 255), outline=(88, 96, 104, 255))
        pm = next((m for m in processed_mounts if m["spec"]["id"] == spec["id"]), None)
        if pm is None or proof_atl is None:
            d.text(
                (36, y_top + 14),
                f"{spec['title']} - PENDING Nano Banana masters ({spec['folded_file']} / {spec['spread_file']})",
                fill=(232, 188, 116, 255),
            )
            continue

        mid = spec["id"]
        s_sc = spec["socket_scale"]
        rdef = riders[spec["rider_kind"]]
        rx, ry = spec["rider_seat"]
        ped_f = pm["audit"]["folded"]["pedestal"]
        ped_s = pm["audit"]["spread"]["pedestal"]
        d.text(
            (34, y_top + 10),
            f"NANO BANANA: {spec['title']} | Folded tilt={ped_f['tilt_deg']:+.2f}deg |dy|={ped_f['dy_ends']:.2f}px miss=0 | "
            f"Spread tilt={ped_s['tilt_deg']:+.2f}deg |dy|={ped_s['dy_ends']:.2f}px miss=0 | Spill=0.0 WhiteEdge=0 FaceOverlap=0.0%",
            fill=(206, 242, 192, 255),
        )

        def make_stack(air: bool, with_rider: bool) -> List[Tuple]:
            suf = "_air" if air else ""
            # Show exact §7.3.1 in-game airborne hover lift (+12px mount, min(32, ry+5) rider + ground shadow) on mounted hover,
            # and socket-contact fit (`lift=0`) on bare folded/spread & grounded rider!
            hover = air and with_rider
            lift_m = 12.0 if hover else 0.0
            lift_r = min(32.0, float(ry) + 5.0) if hover else float(ry)
            stk_f: List[Tuple] = [(sock["atlas"], sock["sp"], 0.0, 4.0, s_sc)]
            if hover and shadow_pair is not None:
                stk_f.append((shadow_pair[0], shadow_pair[1], 0.0, -8.0, 0.80, 0.70))
            stk_f.append((proof_atl, proof_parsed[f"pale_mount_back_{mid}{suf}"], 0.0, lift_m, 1.0))
            if f"pale_mount_saddle_{mid}{suf}" in proof_parsed:
                stk_f.append((proof_atl, proof_parsed[f"pale_mount_saddle_{mid}{suf}"], 0.0, lift_m, 1.0))
            if with_rider:
                for ratl, rsp, rsc, rfl in rdef["body_layers"]:
                    stk_f.append((ratl, rsp, float(rx), lift_r, rsc, 1.0, rfl))
            stk_f.append((proof_atl, proof_parsed[f"pale_mount_front_{mid}{suf}"], 0.0, lift_m, 1.0))
            if with_rider:
                for gatl, gsp, gox, goy, gsc, gfl in rdef["gear_layers"]:
                    stk_f.append((gatl, gsp, float(rx + gox), lift_r + goy, gsc, 1.0, gfl))
            return stk_f

        # Left block: 4 poses at 1x Tactical Grass (Folded Bare | Grounded+Rider | Spread Bare | Hover+Rider)
        d.rectangle([34, y_top + 38, 1134, y_top + 344], fill=(58, 79, 40, 255), outline=(96, 120, 74, 255))
        d.text(
            (44, y_top + 44),
            "1x Tactical Grass (Folded Bare | Grounded + Rider | Spread `_air` Bare | Airborne Hover + Rider)",
            fill=(226, 236, 210, 255),
        )
        z2 = 1.32 if mid == "bone_dragon" else 1.48
        x1_poses = (192, 434, 704, 996) if mid == "bone_dragon" else (150, 365, 625, 935)
        x2_poses = (1356, 1674, 2026, 2424) if mid == "bone_dragon" else (1300, 1575, 1945, 2365)
        render_entity_stack(sheet, x1_poses[0], y_top + 216, 1.0, make_stack(False, False))
        render_entity_stack(sheet, x1_poses[1], y_top + 216, 1.0, make_stack(False, True))
        render_entity_stack(sheet, x1_poses[2], y_top + 216, 1.0, make_stack(True, False))
        render_entity_stack(sheet, x1_poses[3], y_top + 224, 1.0, make_stack(True, True))

        # Right block: 4 poses at Light Parchment Closeup (Folded Bare | Grounded+Rider | Spread Bare | Hover+Rider)
        d.rectangle([1150, y_top + 38, W - 34, y_top + 344], fill=(212, 198, 166, 255), outline=(136, 118, 90, 255))
        d.text(
            (1162, y_top + 44),
            f"{z2:.2f}x Light Parchment Closeup (Folded Bare | Grounded + Rider | Spread `_air` Bare | Airborne Hover + Rider)",
            fill=(42, 32, 22, 255),
        )
        render_entity_stack(sheet, x2_poses[0], y_top + 218, z2, make_stack(False, False))
        render_entity_stack(sheet, x2_poses[1], y_top + 218, z2, make_stack(False, True))
        render_entity_stack(sheet, x2_poses[2], y_top + 218, z2, make_stack(True, False))
        render_entity_stack(sheet, x2_poses[3], y_top + 228, z2, make_stack(True, True))

    # --- ROW 5: §1.7.12 Calibrated 2K Loading Screen & 1:1 640x256 Event Banner ---
    y5 = 1506
    d.rectangle([20, y5, W - 20, H - 20], fill=(32, 30, 34, 255), outline=(92, 84, 74, 255))

    if loading_res is not None:
        ld_im, ld_m = loading_res
        d.text(
            (36, y5 + 10),
            f"2K Loading Screen (`proof_loading_sanctum_gryphon.jpg`, 2560x1440) | 1080p: MedY={ld_m['median_y']} [70-75], LapRMS={ld_m['lap_rms']} [10-15], LocalRMS={ld_m['local_rms']} [9-16]",
            fill=(206, 242, 192, 255),
        )
        ld_prev = ld_im.resize((640, 360), Image.Resampling.LANCZOS)
        sheet.paste(ld_prev, (36, y5 + 38))
        # 1:1 unscaled detail crop around the Gryphon Knight vs Undead clash in 2560x1440
        ld_crop = ld_im.crop((1360, 260, 1960, 620))
        sheet.paste(ld_crop, (694, y5 + 38))
        d.text((702, y5 + 44), "1:1 2560x1440 Sanctum Gryphon Brushwork Detail", fill=(242, 232, 204, 255))
    else:
        d.text((36, y5 + 16), f"2K Loading Screen PENDING ({EXPECTED_LOADING_MASTER})", fill=(232, 188, 116, 255))

    if banner_res is not None:
        bn_im, bn_m = banner_res
        d.text(
            (1560, y5 + 10),
            f"P5 Event Banner (`proof_evt_flight_bone_watch.jpg`, 1:1 640x256) | p90-p10={bn_m['p90_p10']} [80-112], LapRMS={bn_m['lap_rms']} [35-45]",
            fill=(206, 242, 192, 255),
        )
        sheet.paste(bn_im, (1560, y5 + 78))
    else:
        d.text((1560, y5 + 16), f"P5 Event Banner PENDING ({EXPECTED_BANNER_MASTER})", fill=(232, 188, 116, 255))

    out_path = HERE / "nano_banana_style_proof_sheet.png"
    sheet.convert("RGB").save(out_path, optimize=True)
    return out_path


# ---------------------------------------------------------------------------
# 6. Pipeline Runner & Non-Writing Self-Test Mode
# ---------------------------------------------------------------------------

def run_self_test_in_memory(sock: dict, riders: dict) -> None:
    """Verify post-processing math end-to-end in memory on real `master_warhorse_bare_v4.png`."""
    v4_wh = ROOT / r"mod_src\art\cavalry_p3\masters_v4\master_warhorse_bare_v4.png"
    cleaned, sp_mode = key_and_clean_master(v4_wh, "green")
    geom = build_species_pedestal_geom(cleaned, None)
    cup = C.compute_cup_params(sock, socket_scale=1.26, socket_oy=4.0, inset_x=4.80, h_rim=11.8)
    warped, wf = warp_flying_mount_to_pedestal(cleaned, cup, geom, sp_mode)
    back, _, front = split_flying_mount_layers(warped, wf, cup, riders["human_knight"], (-2, 24))
    sp_b = C.master_to_bb_sprite(back, (wf["cx_m"], wf["Y_bot0_m"]), (cup["cx_s"], cup["y_bot0"]), wf["scale_m"], canvas_wh=(188, 168), spill_mode="green")
    sp_f = C.master_to_bb_sprite(front, (wf["cx_m"], wf["Y_bot0_m"]), (cup["cx_s"], cup["y_bot0"]), wf["scale_m"], canvas_wh=(188, 168), spill_mode="green")
    mb = C.check_edge_metrics("selftest_back", sp_b["rgba"], "green")
    mf = C.check_edge_metrics("selftest_front", sp_f["rgba"], "green")
    assert mb["allSpill"] == 0.0 and mb["whiteEdgePx"] == 0
    assert mf["allSpill"] == 0.0 and mf["whiteEdgePx"] == 0
    print(f"[SELF-TEST PASS] Chroma-key + wing-safe socket warp + 3-layer rider split verified: back={mb['size']}, front={mf['size']}, spill=0.0, whiteEdge=0")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--self-test", action="store_true", help="Run non-writing self-test on existing v4 warhorse master.")
    parser.add_argument(
        "--preview-copy-dir",
        action="append",
        default=[],
        help="Optional artifact directory (repeatable) to copy nano_banana_style_proof_sheet.png.",
    )
    args = parser.parse_args()

    sock = C.measure_socket_pedestal()
    riders = load_authentic_riders()

    if args.self_test:
        run_self_test_in_memory(sock, riders)
        return

    MASTERS_DIR.mkdir(parents=True, exist_ok=True)
    STAGED_DIR.mkdir(parents=True, exist_ok=True)

    expected_8 = [
        *(s["folded_file"] for s in EXPECTED_MOUNT_PAIRS),
        *(s["spread_file"] for s in EXPECTED_MOUNT_PAIRS),
        EXPECTED_LOADING_MASTER,
        EXPECTED_BANNER_MASTER,
    ]
    present = [f for f in expected_8 if (MASTERS_DIR / f).is_file()]
    missing = [f for f in expected_8 if f not in present]
    print(f"[FLIGHT PROOF MASTERS] Ready: {len(present)}/8 | Missing: {missing}")

    processed_mounts: List[dict] = []
    all_proof_sprites: Dict[str, dict] = {}
    for spec in EXPECTED_MOUNT_PAIRS:
        res = process_mount_pair(spec, sock, riders)
        if res is not None:
            processed_mounts.append(res)
            all_proof_sprites.update(res["sprites"])

    proof_atl = None
    proof_parsed: Dict[str, dict] = {}
    if all_proof_sprites:
        atl_p = STAGED_DIR / "gfx/pale_flight_proof.png"
        br_p = STAGED_DIR / "brushes/pale_flight_proof.brush"
        atl_p.parent.mkdir(parents=True, exist_ok=True)
        br_p.parent.mkdir(parents=True, exist_ok=True)
        C.pack_atlas_and_write_brush(all_proof_sprites, str(atl_p), str(br_p), "gfx/pale_flight_proof.png")
        _, _, proof_parsed = C.parse_brush_verify(br_p.read_bytes(), check_uv_overlap=True)
        proof_atl = Image.open(atl_p).convert("RGBA")

    loading_res = None
    ld_master = MASTERS_DIR / EXPECTED_LOADING_MASTER
    if ld_master.is_file():
        loading_res = calibrate_loading_2k_1_7_12(
            ld_master, STAGED_DIR / "proof_loading_sanctum_gryphon.jpg"
        )
        print(f"  [2K LOADING PASS] 1080p metrics: {loading_res[1]}")

    banner_res = None
    bn_master = MASTERS_DIR / EXPECTED_BANNER_MASTER
    if bn_master.is_file():
        banner_res = calibrate_event_banner_1_7_12(
            bn_master, STAGED_DIR / "proof_evt_flight_bone_watch.jpg"
        )
        print(f"  [EVENT BANNER PASS] 640x256 metrics: {banner_res[1]}")

    sheet_path = build_style_proof_comparison_sheet(
        sock, riders, processed_mounts, proof_atl, proof_parsed, loading_res, banner_res
    )
    for cdir_str in args.preview_copy_dir:
        if cdir_str:
            cdir = Path(cdir_str)
            cdir.mkdir(parents=True, exist_ok=True)
            Image.open(sheet_path).save(cdir / sheet_path.name, optimize=True)

    report = {
        "masters_ready_count": len(present),
        "masters_present": present,
        "masters_missing": missing,
        "mounts_processed": {m["spec"]["id"]: m["audit"] for m in processed_mounts},
        "loading_1080p_metrics": loading_res[1] if loading_res else None,
        "banner_640x256_metrics": banner_res[1] if banner_res else None,
        "proof_sheet": str(sheet_path),
    }
    (HERE / "proof_audit_report.json").write_text(json.dumps(report, indent=2, ensure_ascii=False), encoding="utf-8")
    print(f"Saved proof sheet -> {sheet_path}")


if __name__ == "__main__":
    main()
