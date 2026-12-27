r"""
Wave-3B Enemy Rider Gear, Taxidermy Upgrades, Shields, Crafting Loot, Skill/Status Icons & VFX Repacker
(`mod_src/art/flight_proof/repack_nb_wave3b_gear_icons_fx.py`).

Pure post-processing of authentic Nano Banana Wave-3B composite sheets
(ZERO `PIL.ImageDraw`, ZERO writes to `mod_src/integration/**`):
  1. Enemy Rider Gear (4 `.brush` atlases):
       - `flight_p3/staged_nb/brushes/pale_orc_flight.brush` (48 left-native Orc Shaman / Raider / Wyvern Rider)
       - `flight_p3/staged_nb/brushes/pale_orc_flight_corpse_marks.brush` (8 borrowed vanilla corpse arrow/javelin decals)
       - `flight_p4_2/staged_nb/brushes/pale_noble_flight.brush` (36 right-native Noble Gryphon/Pegasus helms & trims)
       - `flight_p4_34/staged_nb/brushes/pale_goblin_flight.brush` (12 mirrored left-native Goblin Bat Rider masks & trims)
  2. Taxidermy Armor Upgrades, Dragon/Wyvern Shields & Eagle Quiver (3 `.brush` atlases):
       - `flight_p4_1/staged_nb/brushes/pale_taxidermy_p4_1.brush` (48: `wyvern_scales`, `ash_vulture_cloak`)
       - `flight_p4_2/staged_nb/brushes/pale_taxidermy_p4_2.brush` (78: `gryphon_mantle` family)
       - `flight_p4_34/staged_nb/brushes/pale_taxidermy_p4_34.brush` (210: `frost_eagle_cloak`, `gargoyle_obsidian_plate`,
         `wyvern_scale_shield`, `flamewing_wyvern_shield`, `bust_eagle_quiver*`)
  3. All `304` `item_and_upgrade_icons` (`70x70` & `70x140`, incl. `44` `accessory/companions/pale_pet_*_70x70.png`),
     all `50` `gfx/ui/orientation/*.png` (`70x70`), all `88` `gfx/skills/*.png` (`56x56` + `38` exact Rec.601 `1.00` `*_sw.png`),
     and `2` `gfx/ui/icons/pale_intel_flying_{rider,squad}.png` (`32x32`).
  4. All `6` `pale_flight*_icons.brush` atlases (`110` total Overlay + `20x20` IconMini + `46x46` orientation entries)
     and all `3` `pale_flight*_fx.brush` atlases (`42` total VFX/utility sprites), plus `pale_charge_marks.brush`
     staged cleanly into `flight_p1/staged_nb/` so 41/41 manifest `.brush` files are staged.
"""

from __future__ import annotations

import json
import os
import shutil
import sys
from pathlib import Path
from typing import Dict, List, Optional, Sequence, Tuple

import numpy as np
from PIL import Image, ImageOps
from scipy import ndimage

ROOT = Path(r"D:\Battle Brothers V1.5.2.3")
sys.path.insert(0, str(ROOT / r"mod_src\art\flight_proof"))
sys.path.insert(0, str(ROOT / r"mod_src\art\cavalry_p3"))

import flight_nb_core as NB  # noqa: E402
import p3_core as C  # noqa: E402

ART = ROOT / r"mod_src\art"
INTEG = ROOT / r"mod_src\integration\pale_sovereign"
HERE = Path(__file__).resolve().parent
MASTERS = HERE / "masters"


# ---------------------------------------------------------------------------
# 1. Zero-Overlap Sheet Valley Slicing & Premultiplied Fitting Utilities
# ---------------------------------------------------------------------------

def valley_cuts_1d(proj: np.ndarray, k: int) -> List[int]:
    L = len(proj)
    cuts = [0]
    for i in range(1, k):
        c = int(round(L * i / k))
        w = max(20, L // (k * 4))
        lo, hi = max(1, c - w), min(L - 1, c + w)
        sub = proj[lo:hi]
        m = sub.min()
        assert m == 0, f"Non-zero valley cut ({m}) at {i}/{k}"
        idxs = np.where(sub == m)[0]
        cuts.append(lo + int(idxs[len(idxs) // 2]))
    cuts.append(L)
    return cuts


def slice_green_grid(sheet_name: str, nx: int, ny: int) -> List[List[np.ndarray]]:
    rgba, _ = NB.key_nb_master(MASTERS / sheet_name, "green")
    m = rgba[:, :, 3] > 24
    yc = valley_cuts_1d(m.sum(axis=1), ny)
    xc = valley_cuts_1d(m.sum(axis=0), nx)
    grid: List[List[np.ndarray]] = []
    for r in range(ny):
        row_cells = []
        for c in range(nx):
            cell = rgba[yc[r] : yc[r + 1], xc[c] : xc[c + 1]]
            cell = C.remove_small_components(cell, min_area=180, alpha_thresh=14)
            ys, xs = np.where(cell[:, :, 3] > 16)
            assert len(ys) > 0, f"Empty cell ({r},{c}) in {sheet_name}"
            crop = cell[int(ys.min()) : int(ys.max()) + 1, int(xs.min()) : int(xs.max()) + 1].copy()
            row_cells.append(crop)
        grid.append(row_cells)
    return grid


def slice_green_variable_rows(sheet_name: str, cols_per_row: Sequence[int]) -> List[List[np.ndarray]]:
    rgba, _ = NB.key_nb_master(MASTERS / sheet_name, "green")
    m = rgba[:, :, 3] > 24
    yc = valley_cuts_1d(m.sum(axis=1), len(cols_per_row))
    rows: List[List[np.ndarray]] = []
    for r, k in enumerate(cols_per_row):
        band = rgba[yc[r] : yc[r + 1], :]
        bm = m[yc[r] : yc[r + 1], :]
        xc = valley_cuts_1d(bm.sum(axis=0), k)
        rcells = []
        for c in range(k):
            cell = C.remove_small_components(band[:, xc[c] : xc[c + 1]], min_area=180, alpha_thresh=14)
            ys, xs = np.where(cell[:, :, 3] > 16)
            assert len(ys) > 0, f"Empty variable cell ({r},{c}) in {sheet_name}"
            rcells.append(cell[int(ys.min()) : int(ys.max()) + 1, int(xs.min()) : int(xs.max()) + 1].copy())
        rows.append(rcells)
    return rows


def slice_black_vfx_grid(sheet_name: str, nx: int = 4, ny: int = 3) -> List[List[np.ndarray]]:
    """
    Extract glowing/translucent VFX sprites from `#000000` black background via smooth max-channel
    unpremultiplication (`alpha = clip((max(R,G,B) - 5) * 1.16, 0, 255)`) — zero black box, zero `ImageDraw`!
    """
    im = Image.open(MASTERS / sheet_name).convert("RGB")
    rgb = np.asarray(im, dtype=np.float32)
    mx = rgb.max(axis=2)
    m = mx > 18.0
    yc = valley_cuts_1d(m.sum(axis=1), ny)
    xc = valley_cuts_1d(m.sum(axis=0), nx)

    alpha = np.clip((mx - 5.0) * 1.18, 0.0, 255.0)
    # Boost alpha slightly on dark smoky/obsidian cores surrounded by bright rim pixels
    core = ndimage.gaussian_filter((mx > 24.0).astype(np.float32), sigma=2.0)
    alpha = np.maximum(alpha, np.where(mx > 14.0, np.clip(core * 215.0, 0.0, 215.0), 0.0))
    alpha[alpha < 8.0] = 0.0

    unpm_rgb = np.zeros_like(rgb)
    nz = alpha > 4.0
    af = np.maximum(0.18, alpha / 255.0)
    unpm_rgb[nz] = np.clip(rgb[nz] / af[nz, None], 0.0, 255.0)
    rgba = np.concatenate([np.clip(np.round(unpm_rgb), 0, 255), np.clip(np.round(alpha), 0, 255)[:, :, None]], axis=2).astype(np.uint8)

    grid: List[List[np.ndarray]] = []
    for r in range(ny):
        rcells = []
        for c in range(nx):
            cell = rgba[yc[r] : yc[r + 1], xc[c] : xc[c + 1]].copy()
            ys, xs = np.where(cell[:, :, 3] > 12)
            assert len(ys) > 0, f"Empty VFX cell ({r},{c})"
            rcells.append(cell[int(ys.min()) : int(ys.max()) + 1, int(xs.min()) : int(xs.max()) + 1])
        grid.append(rcells)
    return grid


def resize_premult_rgba(crop_u8: np.ndarray, nw: int, nh: int, enforce_green_despill: bool = True) -> np.ndarray:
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
    if enforce_green_despill:
        out = C.enforce_zero_spill(out, "green")
    return np.clip(np.round(out), 0, 255).astype(np.uint8)


def fit_crop_into_canvas_im(
    crop_u8: np.ndarray,
    canvas_wh: Tuple[int, int],
    pad: int = 4,
    mirror_x: bool = False,
    enforce_green_despill: bool = True,
) -> Image.Image:
    src = crop_u8[:, ::-1, :].copy() if mirror_x else crop_u8
    ys, xs = np.where(src[:, :, 3] > 12)
    tight = src[int(ys.min()) : int(ys.max()) + 1, int(xs.min()) : int(xs.max()) + 1]
    ch, cw = tight.shape[:2]
    tw, th = canvas_wh
    avail_w, avail_h = max(1, tw - 2 * pad), max(1, th - 2 * pad)
    sc = min(avail_w / float(cw), avail_h / float(ch))
    nw, nh = max(1, int(round(cw * sc))), max(1, int(round(ch * sc)))
    scaled = resize_premult_rgba(tight, nw, nh, enforce_green_despill=enforce_green_despill)
    out = Image.new("RGBA", (tw, th), (0, 0, 0, 0))
    out.paste(Image.fromarray(scaled, "RGBA"), ((tw - nw) // 2, (th - nh) // 2))
    return out


def fit_crop_to_bb_xy(
    crop_u8: np.ndarray,
    target_xy: Tuple[float, float, float, float],
    canvas_wh: Tuple[int, int],
    oy_m: int = 35,
    f1: int = 0,
    is_decal: bool = False,
    enforce_green_despill: bool = True,
) -> dict:
    """Premultiplied-Lanczos fit a tight RGBA crop into a target `(x0, x1, y0, y1)` BB world box."""
    ys, xs = np.where(crop_u8[:, :, 3] > 10)
    tight = crop_u8[int(ys.min()) : int(ys.max()) + 1, int(xs.min()) : int(xs.max()) + 1]
    ch, cw = tight.shape[:2]
    tx0, tx1, ty0, ty1 = target_xy
    tw, th = max(4.0, tx1 - tx0), max(4.0, ty1 - ty0)
    sc = min(tw / float(cw), th / float(ch))
    nw, nh = max(1, int(round(cw * sc))), max(1, int(round(ch * sc)))
    rgba = resize_premult_rgba(tight, nw, nh, enforce_green_despill=enforce_green_despill)
    cx = 0.5 * (tx0 + tx1)
    cy = 0.5 * (ty0 + ty1)
    x0 = float(int(round(cx - nw * 0.5)))
    y0 = float(int(round(cy - nh * 0.5)))
    return {
        "rgba": rgba,
        "xy": (x0, x0 + nw, y0, y0 + nh),
        "canvas": canvas_wh,
        "is_decal": is_decal,
        "ox_m": 0,
        "oy_m": oy_m,
        "f1": f1,
        "spill_mode": "green" if enforce_green_despill else "none",
    }


def rotate_corpse_rgba(crop_u8: np.ndarray, angle_deg: float, squash_y: float = 0.82) -> np.ndarray:
    """Premultiplied bicubic rotation + vertical ground foreshortening + subtle lower AO for `_dead` sprites."""
    arr = crop_u8.astype(np.float32)
    af = arr[:, :, 3:4] / 255.0
    pm = Image.fromarray(np.clip(np.round(np.concatenate([arr[:, :, :3] * af, arr[:, :, 3:4]], axis=2)), 0, 255).astype(np.uint8), "RGBA")
    rot = pm.rotate(angle_deg, resample=Image.Resampling.BICUBIC, expand=True)
    rw, rh = rot.size
    rot = rot.resize((rw, max(4, int(round(rh * squash_y)))), Image.Resampling.LANCZOS)
    rarr = np.asarray(rot, dtype=np.float32)
    ra = rarr[:, :, 3]
    out = np.zeros_like(rarr)
    nz = ra > 3.0
    out[nz, :3] = np.clip(rarr[nz, :3] / (ra[nz, None] / 255.0), 0.0, 255.0)
    out[:, :, 3] = np.where(ra < 6.0, 0.0, ra)
    ys, xs = np.where(out[:, :, 3] > 16.0)
    if len(ys) > 0:
        ylo, yhi = float(ys.min()), float(ys.max())
        Yg = np.arange(out.shape[0], dtype=np.float32)[:, None]
        ao = 1.0 - 0.20 * C.quintic_smoothstep(yhi - 0.35 * max(12.0, yhi - ylo), yhi, Yg)
        out[:, :, :3] *= ao[:, :, None]
    out = C.enforce_zero_spill(out, "green")
    u8 = np.clip(np.round(out), 0, 255).astype(np.uint8)
    ys2, xs2 = np.where(u8[:, :, 3] > 10)
    return u8[int(ys2.min()) : int(ys2.max()) + 1, int(xs2.min()) : int(xs2.max()) + 1].copy()


def make_damaged_crop(crop_u8: np.ndarray) -> np.ndarray:
    h, w = crop_u8.shape[:2]
    try:
        return NB.derive_wing_damaged_layer(crop_u8, w * 0.5, w * 0.28, "green")
    except AssertionError:
        return crop_u8.copy()


def make_bloodied_weapon_crop(crop_u8: np.ndarray) -> np.ndarray:
    """Apply subtle dried-crimson battle blood tint onto upper 42% striking head of staff (zero `ImageDraw`!)."""
    out = crop_u8.astype(np.float32).copy()
    h, w = out.shape[:2]
    Y, X = np.mgrid[0:h, 0:w].astype(np.float32)
    wave = 0.5 + 0.5 * np.sin(X * 0.09 + Y * 0.07)
    w_top = (1.0 - C.quintic_smoothstep(h * 0.24, h * 0.48, Y)) * np.clip(0.35 + 0.65 * wave, 0.0, 1.0)
    vis = out[:, :, 3] > 20
    blood = np.array([116.0, 24.0, 18.0], dtype=np.float32)
    blend = (w_top * 0.52)[:, :, None]
    out[:, :, :3] = np.where(vis[:, :, None], out[:, :, :3] * (1.0 - blend) + blood[None, None, :] * blend, out[:, :, :3])
    out = C.enforce_zero_spill(out, "green")
    res = np.clip(np.round(out), 0, 255).astype(np.uint8)
    res[:, :, 3] = crop_u8[:, :, 3]
    return res


def split_armor_upgrade_world_sprites(
    crop_u8: np.ndarray,
    world_xy: Tuple[float, float, float, float],
    alive_canvas: Tuple[int, int],
    dead_back_xy: Tuple[float, float, float, float],
    dead_front_xy: Tuple[float, float, float, float],
    dead_canvas: Tuple[int, int],
    head_keepout_world: np.ndarray,
    box_origin: Tuple[int, int] = (100, 100),
    box_wh: Tuple[int, int] = (200, 200),
) -> Dict[str, dict]:
    """
    Fit the full upgrade mantle/cloak/plate ONCE onto `world_xy` wrapping the human `bust_body_22`
    shoulders (`x: -46..+44, y: -48..+20`), then split `back` (collar + rear cape behind head/torso)
    and `front` (pauldrons + chest straps in front of armor, with `bust_head_01` chin/face keepout carved out)
    at identical 1:1 world scale so `back` and `front` lock seamlessly on the mercenary bust!
    """
    full_sp = fit_crop_to_bb_xy(crop_u8, world_xy, alive_canvas)
    w_box = NB.render_sprite_on_world_box([full_sp], box_wh, box_origin).astype(np.float32)
    bw, bh = box_wh
    ox, oy = box_origin
    Yp, Xp = np.mgrid[0:bh, 0:bw].astype(np.float32)
    wx = Xp - float(ox)
    wy = float(oy) - Yp

    # `front`: chest & outer pauldrons (`wy <= 12`), smoothly excluding the central `bust_head_01` face/neck zone
    w_front = (1.0 - C.quintic_smoothstep(8.0, 18.0, wy)) * np.clip(1.0 - head_keepout_world * 1.15, 0.0, 1.0)
    # `back`: upper collar/hood/fur ruff (`wy >= -14`) + rear cape behind neck/head
    w_back = np.clip(C.quintic_smoothstep(-28.0, -6.0, wy) + head_keepout_world * 0.95, 0.0, 1.0)

    def _box_to_sp(mask_2d: np.ndarray) -> Tuple[dict, np.ndarray]:
        arr = w_box.copy()
        arr[:, :, 3] *= np.clip(mask_2d, 0.0, 1.0)
        arr = C.enforce_zero_spill(arr, "green")
        u8 = np.clip(np.round(arr), 0, 255).astype(np.uint8)
        ys, xs = np.where(u8[:, :, 3] > 4)
        if len(ys) == 0:
            ys, xs = np.array([oy]), np.array([ox])
        x0_p, x1_p = int(xs.min()), int(xs.max()) + 1
        y0_p, y1_p = int(ys.min()), int(ys.max()) + 1
        sub = u8[y0_p:y1_p, x0_p:x1_p].copy()
        sp = {
            "rgba": sub,
            "xy": (float(x0_p - ox), float(x1_p - ox), float(oy - y1_p), float(oy - y0_p)),
            "canvas": alive_canvas,
            "is_decal": False,
            "ox_m": 0,
            "oy_m": 35,
            "f1": 0,
            "spill_mode": "green",
        }
        return sp, sub

    sp_b_ok, b_sub = _box_to_sp(w_back)
    sp_f_ok, f_sub = _box_to_sp(w_front)
    b_dm = make_damaged_crop(b_sub)
    f_dm = make_damaged_crop(f_sub)
    sp_b_dm = dict(sp_b_ok, rgba=b_dm)
    sp_f_dm = dict(sp_f_ok, rgba=f_dm)
    sp_b_dd = fit_crop_to_bb_xy(rotate_corpse_rgba(b_sub, -76.0), dead_back_xy, dead_canvas)
    sp_f_dd = fit_crop_to_bb_xy(rotate_corpse_rgba(f_sub, -76.0), dead_front_xy, dead_canvas)
    return {
        "_back": sp_b_ok,
        "_back_damaged": sp_b_dm,
        "_back_dead": sp_b_dd,
        "_front": sp_f_ok,
        "_front_damaged": sp_f_dm,
        "_front_dead": sp_f_dd,
    }


# ---------------------------------------------------------------------------
# 2. Four-Variant Grading Palettes (`01..04`)
# ---------------------------------------------------------------------------

ORC_SKIN_GRADES = [
    {"tint_rgb": (136, 146, 96),  "luma_gamma": 1.00, "sat_mult": 1.00},
    {"tint_rgb": (122, 134, 88),  "luma_gamma": 1.06, "sat_mult": 0.92},
    {"tint_rgb": (148, 138, 92),  "luma_gamma": 0.97, "sat_mult": 0.96},
    {"tint_rgb": (112, 122, 92),  "luma_gamma": 1.12, "sat_mult": 0.86},
]

WARM_GEAR_GRADES = [
    {"tint_rgb": (156, 136, 110), "luma_gamma": 1.00, "sat_mult": 1.00},
    {"tint_rgb": (142, 132, 120), "luma_gamma": 1.04, "sat_mult": 0.88},
    {"tint_rgb": (166, 126, 96),  "luma_gamma": 0.98, "sat_mult": 1.04},
    {"tint_rgb": (124, 118, 114), "luma_gamma": 1.10, "sat_mult": 0.84},
]

STEEL_GOLD_GRADES = [
    {"tint_rgb": (166, 156, 136), "luma_gamma": 1.00, "sat_mult": 1.00},
    {"tint_rgb": (172, 176, 182), "luma_gamma": 0.96, "sat_mult": 0.86},
    {"tint_rgb": (178, 152, 116), "luma_gamma": 0.99, "sat_mult": 1.05},
    {"tint_rgb": (138, 140, 146), "luma_gamma": 1.08, "sat_mult": 0.84},
]

COOL_PLUME_GRADES = [
    {"tint_rgb": (162, 174, 186), "luma_gamma": 1.00, "sat_mult": 1.00},
    {"tint_rgb": (182, 190, 198), "luma_gamma": 0.94, "sat_mult": 0.88},
    {"tint_rgb": (144, 160, 178), "luma_gamma": 1.05, "sat_mult": 0.96},
    {"tint_rgb": (148, 150, 158), "luma_gamma": 1.08, "sat_mult": 0.80},
]

OBSIDIAN_GRADES = [
    {"tint_rgb": (118, 116, 122), "luma_gamma": 1.00, "sat_mult": 1.00},
    {"tint_rgb": (130, 134, 142), "luma_gamma": 0.96, "sat_mult": 0.88},
    {"tint_rgb": (128, 114, 102), "luma_gamma": 1.04, "sat_mult": 0.96},
    {"tint_rgb": (102, 100, 116), "luma_gamma": 1.10, "sat_mult": 0.90},
]


def grade_4(crop_u8: np.ndarray, grades: Sequence[dict]) -> List[np.ndarray]:
    out = []
    for vi, g in enumerate(grades):
        if vi == 0 and g.get("keep_v0", True):
            out.append(crop_u8.copy())
        else:
            out.append(NB.grade_locked_variant_rgba(crop_u8, g["tint_rgb"], g.get("luma_gamma", 1.0), g.get("sat_mult", 1.0), g.get("glow_rgb"), "green"))
    return out


# ---------------------------------------------------------------------------
# 3. Main Repack Pipeline
# ---------------------------------------------------------------------------

def load_integrated_brush(brush_name: str) -> Tuple[str, Image.Image, Dict[str, dict]]:
    bp = INTEG / "brushes" / brush_name
    img_rel, _, tbl = C.parse_brush_verify(bp.read_bytes(), check_uv_overlap=False)
    atl = Image.open(INTEG / img_rel.replace("/", os.sep)).convert("RGBA")
    return img_rel, atl, tbl


def main() -> None:
    manifest = json.loads((HERE / "full_repaint_manifest.json").read_text(encoding="utf-8"))["inventory"]
    report = {"brushes": {}, "item_icons": 0, "skill_icons": 0, "intel_icons": 0, "orientation_icons": 0}

    written_items: Dict[str, Path] = {}
    written_skills: Dict[str, Path] = {}
    written_intel: Dict[str, Path] = {}

    def save_item_png(shard: str, rel_path: str, im: Image.Image) -> None:
        dst = ART / shard / "staged_nb" / rel_path.replace("/", os.sep)
        dst.parent.mkdir(parents=True, exist_ok=True)
        im.save(dst, optimize=True)
        written_items[rel_path] = dst

    # =========================================================================
    # A. Enemy Rider Gear (`pale_orc_flight`, `pale_noble_flight`, `pale_goblin_flight`)
    # =========================================================================
    orc_grid = slice_green_grid("master_gear_orc_flight_sheet.png", 3, 2)
    ng_grid = slice_green_grid("master_gear_noble_goblin_shields_sheet.png", 3, 2)

    # 1. `pale_orc_flight.brush` (48) + `pale_orc_flight_corpse_marks.brush` (8) -> `flight_p3`
    _, _, tbl_orc = load_integrated_brush("pale_orc_flight.brush")
    orc_sprites: Dict[str, dict] = {}
    heads_4 = grade_4(orc_grid[0][0], ORC_SKIN_GRADES)
    robes_4 = grade_4(orc_grid[0][1], WARM_GEAR_GRADES)
    crowns_4 = grade_4(orc_grid[0][2], WARM_GEAR_GRADES)
    raider_4 = grade_4(orc_grid[1][0], WARM_GEAR_GRADES)
    wrider_4 = grade_4(orc_grid[1][1], WARM_GEAR_GRADES)
    staff_4 = grade_4(orc_grid[1][2], WARM_GEAR_GRADES)

    for i in range(4):
        v = f"0{i + 1}"
        # Head + dead
        orc_sprites[f"bust_orc_shaman_head_{v}"] = fit_crop_to_bb_xy(heads_4[i], (-38.0, 25.0, -21.0, 41.0), (174, 214))
        orc_sprites[f"bust_orc_shaman_head_{v}_dead"] = fit_crop_to_bb_xy(rotate_corpse_rgba(heads_4[i], -74.0), (15.0, 78.0, -46.0, 15.0), (238, 186))
        # Robe + damaged + dead
        orc_sprites[f"bust_orc_shaman_robe_{v}"] = fit_crop_to_bb_xy(robes_4[i], (-53.0, 55.0, -57.0, 29.0), (174, 214))
        orc_sprites[f"bust_orc_shaman_robe_{v}_damaged"] = fit_crop_to_bb_xy(make_damaged_crop(robes_4[i]), (-53.0, 55.0, -57.0, 29.0), (174, 214))
        orc_sprites[f"bust_orc_shaman_robe_{v}_dead"] = fit_crop_to_bb_xy(rotate_corpse_rgba(robes_4[i], -78.0), (-42.0, 44.0, -52.0, 57.0), (238, 186))
        # Crown + damaged + dead (wide horned bone crown wrapping `bust_orc_shaman_head` `(-38..25, -21..41)`)
        orc_sprites[f"bust_orc_shaman_crown_{v}"] = fit_crop_to_bb_xy(crowns_4[i], (-44.0, 32.0, 0.0, 58.0), (174, 214))
        orc_sprites[f"bust_orc_shaman_crown_{v}_damaged"] = fit_crop_to_bb_xy(make_damaged_crop(crowns_4[i]), (-44.0, 32.0, 0.0, 58.0), (174, 214))
        orc_sprites[f"bust_orc_shaman_crown_{v}_dead"] = fit_crop_to_bb_xy(rotate_corpse_rgba(crowns_4[i], -74.0), (18.0, 63.0, -43.0, 16.0), (238, 186))
        # Trims seated squarely on `bust_orc_01_body` / `bust_orc_02_body` shoulders (`(-49..57, -60..28)`)
        orc_sprites[f"bust_orc_sky_raider_trim_{v}"] = fit_crop_to_bb_xy(raider_4[i], (-48.0, 54.0, -50.0, 20.0), (174, 214))
        orc_sprites[f"bust_orc_wyvern_rider_trim_{v}"] = fit_crop_to_bb_xy(wrider_4[i], (-50.0, 56.0, -52.0, 20.0), (174, 214))
        # Staff + bloodied (strictly RIGHT-native `↗` forward hold so `arms_icon.Flip = !isAlliedWithPlayer()` places it in front for both Allied & Enemy!)
        orc_sprites[f"icon_orc_shaman_staff_{v}"] = fit_crop_to_bb_xy(staff_4[i], (8.0, 62.0, -58.0, 32.0), (144, 142))
        orc_sprites[f"icon_orc_shaman_staff_{v}_bloodied"] = fit_crop_to_bb_xy(make_bloodied_weapon_crop(staff_4[i]), (8.0, 62.0, -58.0, 32.0), (144, 142))

        # Orc item PNGs (robe 8, crown 8, staff 8 = 24)
        save_item_png("flight_p3", f"gfx/ui/items/armor/icon_orc_shaman_robe_{v}.png", fit_crop_into_canvas_im(robes_4[i], (70, 70)))
        save_item_png("flight_p3", f"gfx/ui/items/armor/inventory_orc_shaman_robe_{v}.png", fit_crop_into_canvas_im(robes_4[i], (70, 140), pad=6))
        save_item_png("flight_p3", f"gfx/ui/items/helmets/icon_orc_shaman_crown_{v}.png", fit_crop_into_canvas_im(crowns_4[i], (70, 70)))
        save_item_png("flight_p3", f"gfx/ui/items/helmets/inventory_orc_shaman_crown_{v}.png", fit_crop_into_canvas_im(crowns_4[i], (70, 70)))
        save_item_png("flight_p3", f"gfx/ui/items/weapons/orc_shaman_staff_{v}.png", fit_crop_into_canvas_im(staff_4[i], (70, 140), pad=5))
        save_item_png("flight_p3", f"gfx/ui/items/weapons/orc_shaman_staff_{v}_70x70.png", fit_crop_into_canvas_im(staff_4[i], (70, 70)))

    assert set(orc_sprites) == set(tbl_orc), f"pale_orc_flight mismatch: {set(tbl_orc) ^ set(orc_sprites)}"
    report["brushes"]["pale_orc_flight.brush"] = NB.write_packed_brush_and_png(
        orc_sprites, ART / "flight_p3/staged_nb", "pale_orc_flight.brush", "gfx/pale_orc_flight.png"
    )

    # Borrowed vanilla corpse arrow/javelin decals for `pale_orc_flight_corpse_marks.brush` (8)
    atl_arr, sp_arr_v = NB.find_vanilla_sprite("bust_body_01_dead_arrows")
    atl_jav, sp_jav_v = NB.find_vanilla_sprite("bust_body_01_dead_javelin")
    arr_rgba = np.asarray(C.crop_from_gl_atlas(atl_arr, sp_arr_v), dtype=np.uint8)
    jav_rgba = np.asarray(C.crop_from_gl_atlas(atl_jav, sp_jav_v), dtype=np.uint8)
    orc_cm_sprites: Dict[str, dict] = {}
    for i in range(4):
        v = f"0{i + 1}"
        orc_cm_sprites[f"bust_orc_shaman_robe_{v}_dead_arrows"] = {
            "rgba": arr_rgba.copy(), "xy": tuple(float(x) for x in sp_arr_v["xy"]),
            "canvas": (238, 186), "is_decal": False, "ox_m": 0, "oy_m": 35, "f1": 0, "spill_mode": "none",
        }
        orc_cm_sprites[f"bust_orc_shaman_robe_{v}_dead_javelin"] = {
            "rgba": jav_rgba.copy(), "xy": tuple(float(x) for x in sp_jav_v["xy"]),
            "canvas": (238, 186), "is_decal": False, "ox_m": 0, "oy_m": 35, "f1": 0, "spill_mode": "none",
        }
    report["brushes"]["pale_orc_flight_corpse_marks.brush"] = NB.write_packed_brush_and_png(
        orc_cm_sprites, ART / "flight_p3/staged_nb", "pale_orc_flight_corpse_marks.brush", "gfx/pale_orc_flight_corpse_marks.png"
    )

    # 2. `pale_noble_flight.brush` (36) -> `flight_p4_2`
    _, _, tbl_nob = load_integrated_brush("pale_noble_flight.brush")
    nob_sprites: Dict[str, dict] = {}
    ghelm_4 = grade_4(ng_grid[0][0], STEEL_GOLD_GRADES)
    phelm_4 = grade_4(ng_grid[0][1], STEEL_GOLD_GRADES)
    trim_gk_4 = grade_4(ng_grid[0][2], [
        {"keep_v0": True, "tint_rgb": (172, 118, 98)},
        {"keep_v0": False, "tint_rgb": (184, 136, 96), "luma_gamma": 0.98, "sat_mult": 1.02},
        {"keep_v0": False, "tint_rgb": (146, 98, 92),  "luma_gamma": 1.06, "sat_mult": 0.96},
        {"keep_v0": False, "tint_rgb": (162, 148, 126), "luma_gamma": 1.02, "sat_mult": 0.86},
    ])
    trim_pk_4 = grade_4(ng_grid[0][2], [
        {"keep_v0": False, "tint_rgb": (118, 142, 174), "luma_gamma": 0.98, "sat_mult": 0.96},
        {"keep_v0": False, "tint_rgb": (154, 168, 184), "luma_gamma": 0.95, "sat_mult": 0.88},
        {"keep_v0": False, "tint_rgb": (136, 122, 166), "luma_gamma": 1.04, "sat_mult": 0.94},
        {"keep_v0": False, "tint_rgb": (174, 162, 132), "luma_gamma": 0.98, "sat_mult": 0.92},
    ])
    trim_ps_4 = grade_4(ng_grid[0][2], [
        {"keep_v0": False, "tint_rgb": (122, 144, 118), "luma_gamma": 1.02, "sat_mult": 0.90},
        {"keep_v0": False, "tint_rgb": (148, 138, 114), "luma_gamma": 1.00, "sat_mult": 0.92},
        {"keep_v0": False, "tint_rgb": (118, 128, 138), "luma_gamma": 1.05, "sat_mult": 0.86},
        {"keep_v0": False, "tint_rgb": (138, 118, 98),  "luma_gamma": 1.06, "sat_mult": 0.94},
    ])

    for i in range(4):
        v = f"0{i + 1}"
        # Helms flush over `bust_head_01` (`(-21..29, -20..48)`), trims wrapping full `bust_body_22` (`(-42..40, -49..9)`)
        nob_sprites[f"bust_noble_gryphon_helm_{v}"] = fit_crop_to_bb_xy(ghelm_4[i], (-36.0, 34.0, -20.0, 58.0), (140, 180))
        nob_sprites[f"bust_noble_gryphon_helm_{v}_damaged"] = fit_crop_to_bb_xy(make_damaged_crop(ghelm_4[i]), (-36.0, 34.0, -20.0, 58.0), (140, 180))
        nob_sprites[f"bust_noble_gryphon_helm_{v}_dead"] = fit_crop_to_bb_xy(rotate_corpse_rgba(ghelm_4[i], 74.0), (-24.0, 51.0, -26.0, 44.0), (180, 140))

        nob_sprites[f"bust_noble_pegasus_winged_helm_{v}"] = fit_crop_to_bb_xy(phelm_4[i], (-28.0, 34.0, -20.0, 60.0), (140, 180))
        nob_sprites[f"bust_noble_pegasus_winged_helm_{v}_damaged"] = fit_crop_to_bb_xy(make_damaged_crop(phelm_4[i]), (-28.0, 34.0, -20.0, 60.0), (140, 180))
        nob_sprites[f"bust_noble_pegasus_winged_helm_{v}_dead"] = fit_crop_to_bb_xy(rotate_corpse_rgba(phelm_4[i], 74.0), (-19.0, 52.0, -21.0, 44.0), (180, 140))

        nob_sprites[f"bust_noble_gryphon_knight_trim_{v}"] = fit_crop_to_bb_xy(trim_gk_4[i], (-44.0, 42.0, -46.0, 15.0), (140, 180))
        nob_sprites[f"bust_noble_pegasus_knight_trim_{v}"] = fit_crop_to_bb_xy(trim_pk_4[i], (-44.0, 42.0, -46.0, 15.0), (140, 180))
        nob_sprites[f"bust_noble_pegasus_scout_trim_{v}"] = fit_crop_to_bb_xy(trim_ps_4[i], (-44.0, 42.0, -46.0, 15.0), (140, 180))

        # Noble helmet icons (`mirror_x=True` for left-facing vanilla helmet inventory style, 24 total)
        for h_id, h_crop in (("noble_gryphon_helm", ghelm_4[i]), ("noble_pegasus_winged_helm", phelm_4[i])):
            ic70 = fit_crop_into_canvas_im(h_crop, (70, 70), mirror_x=True)
            ic140 = fit_crop_into_canvas_im(h_crop, (70, 140), pad=6, mirror_x=True)
            save_item_png("flight_p4_2", f"gfx/ui/items/helmets/icon_{h_id}_{v}.png", ic70)
            save_item_png("flight_p4_2", f"gfx/ui/items/helmets/inventory_{h_id}_{v}.png", ic70)
            save_item_png("flight_p4_2", f"gfx/ui/items/helmets/{h_id}_{v}_70x140.png", ic140)

    assert set(nob_sprites) == set(tbl_nob), f"pale_noble_flight mismatch: {set(tbl_nob) ^ set(nob_sprites)}"
    report["brushes"]["pale_noble_flight.brush"] = NB.write_packed_brush_and_png(
        nob_sprites, ART / "flight_p4_2/staged_nb", "pale_noble_flight.brush", "gfx/pale_noble_flight.png"
    )

    # 3. `pale_goblin_flight.brush` (12, mirrored to left-native Goblin facing!) -> `flight_p4_34`
    _, _, tbl_gob = load_integrated_brush("pale_goblin_flight.brush")
    gob_full_left = ng_grid[1][0][:, ::-1, :].copy()
    gh, gw = gob_full_left.shape[:2]
    Yg = np.arange(gh, dtype=np.float32)[:, None] / max(1.0, float(gh))
    gob_mask_crop = C.apply_mask(gob_full_left, 1.0 - C.quintic_smoothstep(0.49, 0.57, np.broadcast_to(Yg, (gh, gw))))
    gob_trim_crop = C.apply_mask(gob_full_left, C.quintic_smoothstep(0.47, 0.56, np.broadcast_to(Yg, (gh, gw))))
    gmask_4 = grade_4(gob_mask_crop, WARM_GEAR_GRADES)
    gtrim_br_4 = grade_4(gob_trim_crop, WARM_GEAR_GRADES)
    gtrim_sh_4 = grade_4(gob_trim_crop, OBSIDIAN_GRADES)

    gob_sprites: Dict[str, dict] = {}
    for i in range(4):
        v = f"0{i + 1}"
        gob_sprites[f"bust_goblin_bat_rider_mask_{v}"] = fit_crop_to_bb_xy(gmask_4[i], (-36.0, 26.0, -4.0, 44.0), (144, 168))
        gob_sprites[f"bust_goblin_bat_rider_trim_{v}"] = fit_crop_to_bb_xy(gtrim_br_4[i], (-35.0, 37.0, -42.0, 16.0), (144, 168))
        gob_sprites[f"bust_goblin_sky_hunter_trim_{v}"] = fit_crop_to_bb_xy(gtrim_sh_4[i], (-35.0, 37.0, -42.0, 16.0), (144, 168))

    assert set(gob_sprites) == set(tbl_gob), f"pale_goblin_flight mismatch: {set(tbl_gob) ^ set(gob_sprites)}"
    report["brushes"]["pale_goblin_flight.brush"] = NB.write_packed_brush_and_png(
        gob_sprites, ART / "flight_p4_34/staged_nb", "pale_goblin_flight.brush", "gfx/pale_goblin_flight.png"
    )

    # =========================================================================
    # B. Taxidermy Upgrades, Shields, Quiver & Crafting Loot (`3` brushes + `212` item PNGs)
    # =========================================================================
    tax_grid = slice_green_grid("master_taxidermy_and_ammo_sheet.png", 4, 2)
    craft_rows = slice_green_variable_rows("master_crafting_materials_sheet.png", (5, 4, 4))

    # Precompute authentic human `bust_head_01` keepout mask on `(200, 200)` world box at `(100, 100)`
    atl0_v, b0_v = NB.load_vanilla_brush_table("data/data_001.dat", "brushes/entity_0.brush")
    c_hkeep = Image.new("RGBA", (200, 200), (0, 0, 0, 0))
    C.paste_bb_sprite(c_hkeep, 100, 100, atl0_v, b0_v["bust_head_01"])
    human_head_keepout = ndimage.gaussian_filter(
        C.dilate_bool(np.asarray(c_hkeep)[:, :, 3] >= 64, radius=2).astype(np.float32), sigma=1.1
    )

    def build_upgrade_family(
        crop_u8: np.ndarray,
        grades: Sequence[dict],
        brush_prefixes: Sequence[str],
        include_unnumbered_prefixes: Sequence[str],
        world_xy: Tuple[float, float, float, float],
        dead_back_xy: Tuple[float, float, float, float],
        dead_front_xy: Tuple[float, float, float, float],
        alive_canvas: Tuple[int, int],
        dead_canvas: Tuple[int, int],
        shard: str,
        icon_stems: Sequence[str],
        include_unnumbered_icons: Sequence[str],
    ) -> Dict[str, dict]:
        vars_4 = grade_4(crop_u8, grades)
        sp_out: Dict[str, dict] = {}

        def _emit_6(pref: str, c_var: np.ndarray) -> None:
            six = split_armor_upgrade_world_sprites(
                c_var, world_xy, alive_canvas, dead_back_xy, dead_front_xy, dead_canvas, human_head_keepout
            )
            for suf, spx in six.items():
                sp_out[f"{pref}{suf}"] = spx

        for i in range(4):
            v = f"0{i + 1}"
            for bp in brush_prefixes:
                _emit_6(f"{bp}_{v}", vars_4[i])
            ic70 = fit_crop_into_canvas_im(vars_4[i], (70, 70), mirror_x=True)
            ic140 = fit_crop_into_canvas_im(vars_4[i], (70, 140), pad=6, mirror_x=True)
            for ist in icon_stems:
                save_item_png(shard, f"gfx/ui/items/armor_upgrades/{ist}_{v}.png", ic70)
                save_item_png(shard, f"gfx/ui/items/armor_upgrades/icon_{ist}_{v}.png", ic70)
                save_item_png(shard, f"gfx/ui/items/armor_upgrades/inventory_{ist}_{v}.png", ic140)

        for ubp in include_unnumbered_prefixes:
            _emit_6(ubp, vars_4[0])
        ic70_0 = fit_crop_into_canvas_im(vars_4[0], (70, 70), mirror_x=True)
        ic140_0 = fit_crop_into_canvas_im(vars_4[0], (70, 140), pad=6, mirror_x=True)
        for uist in include_unnumbered_icons:
            save_item_png(shard, f"gfx/ui/items/armor_upgrades/{uist}.png", ic70_0)
            save_item_png(shard, f"gfx/ui/items/armor_upgrades/icon_{uist}.png", ic70_0)
            save_item_png(shard, f"gfx/ui/items/armor_upgrades/inventory_{uist}.png", ic140_0)

        return sp_out

    # 1. `pale_taxidermy_p4_1.brush` (48) -> `flight_p4_1`
    _, _, tbl_tx1 = load_integrated_brush("pale_taxidermy_p4_1.brush")
    tx1_sprites: Dict[str, dict] = {}
    tx1_sprites.update(build_upgrade_family(
        tax_grid[0][0], WARM_GEAR_GRADES,
        brush_prefixes=("upgrade_wyvern_scales",), include_unnumbered_prefixes=(),
        world_xy=(-46.0, 44.0, -46.0, 16.0),
        dead_back_xy=(-35.0, 36.0, -59.0, 38.0), dead_front_xy=(-22.0, 24.0, -55.0, 36.0),
        alive_canvas=(140, 248), dead_canvas=(191, 185),
        shard="flight_p4_1",
        icon_stems=("wyvern_scales", "upgrade_wyvern_scales"),
        include_unnumbered_icons=("wyvern_scales", "upgrade_wyvern_scales"),
    ))
    tx1_sprites.update(build_upgrade_family(
        tax_grid[0][1], OBSIDIAN_GRADES,
        brush_prefixes=("upgrade_ash_vulture_cloak",), include_unnumbered_prefixes=(),
        world_xy=(-48.0, 46.0, -48.0, 18.0),
        dead_back_xy=(-35.0, 36.0, -59.0, 38.0), dead_front_xy=(-18.0, 22.0, -54.0, 36.0),
        alive_canvas=(140, 248), dead_canvas=(191, 185),
        shard="flight_p4_1",
        icon_stems=("ash_vulture_cloak", "upgrade_ash_vulture_cloak"),
        include_unnumbered_icons=("ash_vulture_cloak", "upgrade_ash_vulture_cloak"),
    ))
    assert set(tx1_sprites) == set(tbl_tx1), f"pale_taxidermy_p4_1 mismatch: {set(tbl_tx1) ^ set(tx1_sprites)}"
    report["brushes"]["pale_taxidermy_p4_1.brush"] = NB.write_packed_brush_and_png(
        tx1_sprites, ART / "flight_p4_1/staged_nb", "pale_taxidermy_p4_1.brush", "gfx/pale_taxidermy_p4_1.png"
    )

    # 2. `pale_taxidermy_p4_2.brush` (78) -> `flight_p4_2`
    _, _, tbl_tx2 = load_integrated_brush("pale_taxidermy_p4_2.brush")
    tx2_sprites = build_upgrade_family(
        tax_grid[0][2], WARM_GEAR_GRADES,
        brush_prefixes=("gryphon_mantle", "gryphon_mantle_upgrade", "upgrade_gryphon_mantle"),
        include_unnumbered_prefixes=("upgrade_gryphon_mantle",),
        world_xy=(-48.0, 44.0, -46.0, 20.0),
        dead_back_xy=(-25.0, 31.0, -43.0, 45.0), dead_front_xy=(-15.0, 20.0, -41.0, 45.0),
        alive_canvas=(140, 180), dead_canvas=(180, 140),
        shard="flight_p4_2",
        icon_stems=("gryphon_mantle", "gryphon_mantle_upgrade", "upgrade_gryphon_mantle"),
        include_unnumbered_icons=("gryphon_mantle", "upgrade_gryphon_mantle"),
    )
    assert set(tx2_sprites) == set(tbl_tx2), f"pale_taxidermy_p4_2 mismatch: {set(tbl_tx2) ^ set(tx2_sprites)}"
    report["brushes"]["pale_taxidermy_p4_2.brush"] = NB.write_packed_brush_and_png(
        tx2_sprites, ART / "flight_p4_2/staged_nb", "pale_taxidermy_p4_2.brush", "gfx/pale_taxidermy_p4_2.png"
    )

    # 3. `pale_taxidermy_p4_34.brush` (210) -> `flight_p4_34`
    _, _, tbl_tx34 = load_integrated_brush("pale_taxidermy_p4_34.brush")
    tx34_sprites: Dict[str, dict] = {}
    tx34_sprites.update(build_upgrade_family(
        tax_grid[0][3], COOL_PLUME_GRADES,
        brush_prefixes=("bust_frost_eagle_cloak", "upgrade_frost_eagle_cloak"),
        include_unnumbered_prefixes=("bust_frost_eagle_cloak", "upgrade_frost_eagle_cloak"),
        world_xy=(-48.0, 46.0, -46.0, 22.0),
        dead_back_xy=(-28.0, 37.0, -78.0, 23.0), dead_front_xy=(-17.0, 26.0, -70.0, 18.0),
        alive_canvas=(140, 248), dead_canvas=(191, 185),
        shard="flight_p4_34",
        icon_stems=("frost_eagle_cloak", "upgrade_frost_eagle_cloak"),
        include_unnumbered_icons=("frost_eagle_cloak", "upgrade_frost_eagle_cloak"),
    ))
    tx34_sprites.update(build_upgrade_family(
        tax_grid[1][0], OBSIDIAN_GRADES,
        brush_prefixes=("bust_gargoyle_obsidian_plate", "upgrade_gargoyle_obsidian_plate"),
        include_unnumbered_prefixes=("bust_gargoyle_obsidian_plate", "upgrade_gargoyle_obsidian_plate"),
        world_xy=(-45.0, 43.0, -48.0, 16.0),
        dead_back_xy=(-14.0, 25.0, -67.0, 13.0), dead_front_xy=(-23.0, 33.0, -58.0, 8.0),
        alive_canvas=(140, 248), dead_canvas=(191, 185),
        shard="flight_p4_34",
        icon_stems=("gargoyle_obsidian_plate", "upgrade_gargoyle_obsidian_plate"),
        include_unnumbered_icons=("gargoyle_obsidian_plate", "upgrade_gargoyle_obsidian_plate"),
    ))

    # Quiver (`bust_eagle_quiver*` 10 brushes + `ammo/*.png` 10 icons)
    quiv_full_4 = grade_4(tax_grid[1][1], WARM_GEAR_GRADES)
    quiv_empty_4 = grade_4(tax_grid[1][2], WARM_GEAR_GRADES)
    for pref in ("bust_eagle_quiver", "bust_eagle_quiver_of_arrows"):
        tx34_sprites[pref] = fit_crop_to_bb_xy(quiv_full_4[0], (-38.0, -2.0, -24.0, 37.0), (104, 142))
        for i in range(4):
            tx34_sprites[f"{pref}_0{i + 1}"] = fit_crop_to_bb_xy(quiv_full_4[i], (-38.0, -2.0, -24.0, 37.0), (104, 142))
    save_item_png("flight_p4_34", "gfx/ui/items/ammo/eagle_quiver_of_arrows.png", fit_crop_into_canvas_im(quiv_full_4[0], (70, 70)))
    save_item_png("flight_p4_34", "gfx/ui/items/ammo/eagle_quiver_of_arrows_empty.png", fit_crop_into_canvas_im(quiv_empty_4[0], (70, 70)))
    for i in range(4):
        v = f"0{i + 1}"
        save_item_png("flight_p4_34", f"gfx/ui/items/ammo/eagle_quiver_of_arrows_{v}.png", fit_crop_into_canvas_im(quiv_full_4[i], (70, 70)))
        save_item_png("flight_p4_34", f"gfx/ui/items/ammo/eagle_quiver_of_arrows_{v}_empty.png", fit_crop_into_canvas_im(quiv_empty_4[i], (70, 70)))

    # Gryphon Talon Trophy (`accessory/gryphon_talon_trophy*.png` 5 icons)
    talon_trophy_4 = grade_4(tax_grid[1][3], WARM_GEAR_GRADES)
    save_item_png("flight_p4_2", "gfx/ui/items/accessory/gryphon_talon_trophy.png", fit_crop_into_canvas_im(talon_trophy_4[0], (70, 70)))
    for i in range(4):
        save_item_png("flight_p4_2", f"gfx/ui/items/accessory/gryphon_talon_trophy_0{i + 1}.png", fit_crop_into_canvas_im(talon_trophy_4[i], (70, 70)))

    # 2 Dragon/Wyvern Shields (`wyvern_scale_shield` & `flamewing_wyvern_shield` = 80 brushes + 20 `shields/*.png`)
    for sh_id, sh_crop, sh_xy in (
        ("wyvern_scale_shield", ng_grid[1][1], (9.0, 57.0, -70.0, 19.0)),
        ("flamewing_wyvern_shield", ng_grid[1][2], (7.0, 60.0, -71.0, 20.0)),
    ):
        sh_4 = grade_4(sh_crop, WARM_GEAR_GRADES)

        def _emit_shield_4(pref: str, c_var: np.ndarray) -> None:
            dm = make_damaged_crop(c_var)
            dd = rotate_corpse_rgba(dm, 78.0, squash_y=0.72)
            tx34_sprites[pref] = fit_crop_to_bb_xy(c_var, sh_xy, (130, 142))
            tx34_sprites[f"{pref}_damaged"] = fit_crop_to_bb_xy(dm, sh_xy, (130, 142))
            tx34_sprites[f"{pref}_dead"] = fit_crop_to_bb_xy(dd, (-29.0, 32.0, -24.0, 17.0), (80, 64))
            tx34_sprites[f"{pref}_destroyed"] = fit_crop_to_bb_xy(dd, (-29.0, 32.0, -24.0, 17.0), (80, 64))

        for bp in (f"shield_{sh_id}", f"bust_shield_{sh_id}"):
            _emit_shield_4(bp, sh_4[0])
            for i in range(4):
                _emit_shield_4(f"{bp}_0{i + 1}", sh_4[i])

        save_item_png("flight_p4_34", f"gfx/ui/items/shields/icon_{sh_id}.png", fit_crop_into_canvas_im(sh_4[0], (70, 70), mirror_x=True))
        save_item_png("flight_p4_34", f"gfx/ui/items/shields/inventory_{sh_id}.png", fit_crop_into_canvas_im(sh_4[0], (70, 140), pad=6, mirror_x=True))
        for i in range(4):
            v = f"0{i + 1}"
            save_item_png("flight_p4_34", f"gfx/ui/items/shields/icon_{sh_id}_{v}.png", fit_crop_into_canvas_im(sh_4[i], (70, 70), mirror_x=True))
            save_item_png("flight_p4_34", f"gfx/ui/items/shields/inventory_{sh_id}_{v}.png", fit_crop_into_canvas_im(sh_4[i], (70, 140), pad=6, mirror_x=True))

    assert set(tx34_sprites) == set(tbl_tx34), f"pale_taxidermy_p4_34 mismatch: {set(tbl_tx34) ^ set(tx34_sprites)}"
    report["brushes"]["pale_taxidermy_p4_34.brush"] = NB.write_packed_brush_and_png(
        tx34_sprites, ART / "flight_p4_34/staged_nb", "pale_taxidermy_p4_34.brush", "gfx/pale_taxidermy_p4_34.png"
    )

    # 13 Crafting Materials + 2 Consumables (`misc/` 13 + `consumables/` 2 = 15 PNGs)
    crafting_layout = [
        # Row 0 (5)
        [
            ("wyvern_scales", "flight_p3", False),
            ("wyvern_venom_gland", "flight_p3", False),
            ("wyvern_venom_paste", "flight_p3", True),
            ("eagle_feathers", "flight_p4_1", False),
            ("frost_eagle_plumes", "flight_p4_1", False),
        ],
        # Row 1 (4)
        [
            ("ash_vulture_feathers", "flight_p4_1", False),
            ("gryphon_feathers", "flight_p4_2", False),
            ("gryphon_talons", "flight_p4_2", False),
            ("frost_raven_feathers", "flight_p4_34", False),
        ],
        # Row 2 (4)
        [
            ("vampiric_bat_membrane", "flight_p4_34", False),
            ("night_bat_hawk_elixir", "flight_p4_34", True),
            ("gargoyle_obsidian", "flight_p4_34", False),
            ("flamewing_wyvern_remains", "flight_p4_34", False),
        ],
    ]
    for ri, rspec in enumerate(crafting_layout):
        for ci, (item_id, shard, also_consumable) in enumerate(rspec):
            ic70 = fit_crop_into_canvas_im(craft_rows[ri][ci], (70, 70))
            save_item_png(shard, f"gfx/ui/items/misc/{item_id}.png", ic70)
            if also_consumable:
                save_item_png(shard, f"gfx/ui/items/consumables/{item_id}.png", ic70)

    # Consolidate all `44` `gfx/ui/items/accessory/companions/pale_pet_*_70x70.png` from staged solo flyers!
    pet_sources = [
        ("flight_p3", "wild_wyvern", "wild_wyvern"),
        ("flight_p3", "wild_wyvern_young", "wild_wyvern_young"),
        ("flight_p4_1", "wild_eagle", "wild_eagle"),
        ("flight_p4_1", "frost_eagle", "frost_eagle"),
        ("flight_p4_1", "bp_ash_vulture", "bp_ash_vulture"),
        ("flight_p4_2", "wild_gryphon", "wild_gryphon"),
        ("flight_p4_34", "vampiric_bat", "vampiric_bat"),
        ("flight_p4_34", "pale_barrow_crows", "pale_barrow_crows"),
        ("flight_p4_34", "pale_barrow_crows", "barrow_crows"),
        ("flight_p4_34", "rf_draugr_frost_raven", "rf_draugr_frost_raven"),
        ("flight_p4_34", "rf_draugr_frost_raven", "frost_raven"),
    ]
    for shard, src_id, dst_id in pet_sources:
        for vtag in ("", "_v1", "_v2", "_v3"):
            src_p = ART / shard / "staged_nb/gfx/ui/items/companions" / f"pale_pet_{src_id}{vtag}_70x70.png"
            assert src_p.is_file(), f"Missing staged solo pet icon: {src_p}"
            save_item_png(shard, f"gfx/ui/items/accessory/companions/pale_pet_{dst_id}{vtag}_70x70.png", Image.open(src_p).convert("RGBA"))

    exp_items = sorted(manifest["item_and_upgrade_icons"])
    assert sorted(written_items.keys()) == exp_items, (
        f"Item/upgrade icon parity mismatch: {len(written_items)} vs {len(exp_items)}, "
        f"diff={sorted(set(exp_items) ^ set(written_items.keys()))[:12]}"
    )
    report["item_icons"] = len(written_items)
    print(f"[ITEMS] 304/304 item_and_upgrade_icons staged & verified!", flush=True)

    # =========================================================================
    # C. Skill/Status Icons (`88` PNGs), World Intel (`2` PNGs), Orientation (`50` PNGs)
    #    & All `6` `pale_flight*_icons.brush` Atlases (`110` Sprites)
    # =========================================================================
    skills_1 = slice_green_grid("master_skills_sheet_1_core.png", 3, 3)
    skills_2 = slice_green_grid("master_skills_sheet_2_wyvern_dragon.png", 3, 3)
    skills_3 = slice_green_grid("master_skills_sheet_3_boss_orc.png", 3, 3)
    skills_4 = slice_green_grid("master_skills_sheet_4_eagles_vultures.png", 3, 3)
    skills_5 = slice_green_grid("master_skills_sheet_5_gryphon_bats_crows.png", 3, 3)
    skills_6 = slice_green_variable_rows("master_skills_sheet_6_raven_gargoyle_intel.png", (4, 3))

    skill_cells: List[Tuple[str, str, np.ndarray]] = [
        # Sheet 1 (9)
        ("pale_take_off", "flight_p3", skills_1[0][0]),
        ("pale_land", "flight_p3", skills_1[0][1]),
        ("pale_fly_over", "flight_p3", skills_1[0][2]),
        ("pale_pass_under", "flight_p3", skills_1[1][0]),
        ("pale_wing_buffet_takeoff", "flight_p3", skills_1[1][1]),
        ("pale_airborne", "flight_p3", skills_1[1][2]),
        ("pale_forced_landing", "flight_p3", skills_1[2][0]),
        ("pale_wing_injury", "flight_p3", skills_1[2][1]),
        ("pale_stance_lock", "flight_p3", skills_1[2][2]),
        # Sheet 2 (9)
        ("pale_rider_stunned_aloft", "flight_p3", skills_2[0][0]),
        ("pale_beast_charge", "flight_p3", skills_2[0][1]),
        ("pale_wyvern_bite", "flight_p3", skills_2[0][2]),
        ("pale_wyvern_tail_sting", "flight_p3", skills_2[1][0]),
        ("pale_wyvern_spit", "flight_p3", skills_2[1][1]),
        ("pale_mount_wyvern_spit", "flight_p3", skills_2[1][2]),
        ("pale_wyvern_poison", "flight_p3", skills_2[2][0]),
        ("pale_mount_bone_dragon_breath", "flight_t5_dragon", skills_2[2][1]),
        ("pale_flamewing_bite", "flight_p4_34", skills_2[2][2]),
        # Sheet 3 (9)
        ("pale_flamewing_tail", "flight_p4_34", skills_3[0][0]),
        ("pale_flamewing_breath", "flight_p4_34", skills_3[0][1]),
        ("orc_shaman_skull_crack", "flight_p3", skills_3[0][2]),
        ("orc_shaman_totem_gaze", "flight_p3", skills_3[1][0]),
        ("orc_shaman_ere_we_go", "flight_p3", skills_3[1][1]),
        ("pale_orc_skull_crush", "flight_p3", skills_3[1][2]),
        ("pale_orc_totem_gaze", "flight_p3", skills_3[2][0]),
        ("pale_orc_ere_we_go", "flight_p3", skills_3[2][1]),
        ("pale_orc_ere_we_go_effect", "flight_p3", skills_3[2][2]),
        # Sheet 4 (9)
        ("pale_eagle_peck", "flight_p4_1", skills_4[0][0]),
        ("pale_eagle_scratch", "flight_p4_1", skills_4[0][1]),
        ("pale_eagle_mark", "flight_p1", skills_4[0][2]),
        ("pale_eagle_marked", "flight_p3", skills_4[1][0]),
        ("pale_vulture_bite", "flight_p4_1", skills_4[1][1]),
        ("pale_vulture_scavenge", "flight_p1", skills_4[1][2]),
        ("pale_vulture_ember", "flight_p4_1", skills_4[2][0]),
        ("pale_mount_vulture_ember", "flight_p4_1", skills_4[2][1]),
        ("pale_gryphon_beak", "flight_p4_2", skills_4[2][2]),
        # Sheet 5 (9)
        ("pale_gryphon_claw", "flight_p4_2", skills_5[0][0]),
        ("pale_bat_bite", "flight_p4_34", skills_5[0][1]),
        ("pale_bat_shriek", "flight_p4_34", skills_5[0][2]),
        ("pale_mount_bat_shriek", "flight_p4_34", skills_5[1][0]),
        ("pale_bat_shrieked", "flight_p4_34", skills_5[1][1]),
        ("pale_crow_peck", "flight_p4_34", skills_5[1][2]),
        ("pale_crow_blind", "flight_p4_34", skills_5[2][0]),
        ("pale_crow_blinded", "flight_p4_34", skills_5[2][1]),
        ("pale_frost_peck", "flight_p4_1", skills_5[2][2]),
        # Sheet 6 (5 skills)
        ("pale_frost_raven_cry", "flight_p4_34", skills_6[0][0]),
        ("pale_frost_unbalance", "flight_p4_1", skills_6[0][1]),
        ("pale_gargoyle_smash", "flight_p4_34", skills_6[0][2]),
        ("pale_gargoyle_petrify", "flight_p4_34", skills_6[0][3]),
        ("pale_gargoyle_petrified", "flight_p4_34", skills_6[1][0]),
    ]

    exp_skills_set = set(manifest["skill_and_status_icons"])
    skill_56_by_id: Dict[str, Image.Image] = {}
    for sk_id, shard, sk_crop in skill_cells:
        im56 = fit_crop_into_canvas_im(sk_crop, (56, 56), pad=2)
        skill_56_by_id[sk_id] = im56
        rel_act = f"gfx/skills/{sk_id}.png"
        dst_act = ART / shard / "staged_nb" / rel_act.replace("/", os.sep)
        dst_act.parent.mkdir(parents=True, exist_ok=True)
        im56.save(dst_act, optimize=True)
        written_skills[rel_act] = dst_act

        rel_sw = f"gfx/skills/{sk_id}_sw.png"
        if rel_sw in exp_skills_set:
            im_sw = NB.make_rec601_disabled_sw_icon(im56)
            dst_sw = ART / shard / "staged_nb" / rel_sw.replace("/", os.sep)
            im_sw.save(dst_sw, optimize=True)
            written_skills[rel_sw] = dst_sw

    assert set(written_skills.keys()) == exp_skills_set, (
        f"Skill/status PNG parity mismatch: {set(exp_skills_set) ^ set(written_skills.keys())}"
    )
    report["skill_icons"] = len(written_skills)

    # 2 World Intel Icons (`32x32` in `gfx/ui/icons/` AND `70x70` in `gfx/ui/orientation/`)
    for intel_id, intel_crop in (
        ("pale_intel_flying_rider", skills_6[1][1]),
        ("pale_intel_flying_squad", skills_6[1][2]),
    ):
        im32 = fit_crop_into_canvas_im(intel_crop, (32, 32), pad=1)
        rel32 = f"gfx/ui/icons/{intel_id}.png"
        dst32 = ART / "flight_p3/staged_nb" / rel32.replace("/", os.sep)
        dst32.parent.mkdir(parents=True, exist_ok=True)
        im32.save(dst32, optimize=True)
        written_intel[rel32] = dst32

        im70 = fit_crop_into_canvas_im(intel_crop, (70, 70), pad=4)
        dst70 = ART / "flight_p3/staged_nb/gfx/ui/orientation" / f"{intel_id}_70x70.png"
        dst70.parent.mkdir(parents=True, exist_ok=True)
        im70.save(dst70, optimize=True)

    assert sorted(written_intel.keys()) == sorted(manifest["world_intel_icons"])
    report["intel_icons"] = len(written_intel)

    # Normalize all 48 staged `gfx/ui/orientation/*_orientation.png` to `70x70` (and keep `46x46` RGBA for `.brush`)
    orient_46_by_id: Dict[str, np.ndarray] = {}
    written_orient: List[str] = [
        "gfx/ui/orientation/pale_intel_flying_rider_70x70.png",
        "gfx/ui/orientation/pale_intel_flying_squad_70x70.png",
    ]
    for shard in ("flight_p3", "flight_p4_1", "flight_p4_2", "flight_p4_34"):
        odir = ART / shard / "staged_nb/gfx/ui/orientation"
        if not odir.is_dir():
            continue
        for op in sorted(odir.glob("*_orientation.png")):
            src_rgba = np.asarray(Image.open(op).convert("RGBA"), dtype=np.uint8)
            im46 = fit_crop_into_canvas_im(src_rgba, (46, 46), pad=2, enforce_green_despill=False)
            orient_46_by_id[op.stem] = np.asarray(im46, dtype=np.uint8)
            if src_rgba.shape[:2] != (70, 70):
                im70 = fit_crop_into_canvas_im(src_rgba, (70, 70), pad=4, enforce_green_despill=False)
                im70.save(op, optimize=True)
            written_orient.append(f"gfx/ui/orientation/{op.name}")

    assert sorted(set(written_orient)) == sorted(manifest["orientation_icons"]), (
        f"Orientation PNG parity mismatch: {sorted(set(manifest['orientation_icons']) ^ set(written_orient))}"
    )
    report["orientation_icons"] = len(set(written_orient))

    # Pack all 6 `pale_flight*_icons.brush` atlases (`110` sprites total)
    icon_brush_targets = [
        ("flight_p1",        "pale_flight_icons.brush",           "gfx/pale_flight_icons.png"),
        ("flight_p3",        "pale_flight_p3_icons.brush",        "gfx/ui/pale_flight_p3_icons.png"),
        ("flight_p4_1",      "pale_flight_p4_1_icons.brush",      "gfx/ui/pale_flight_p4_1_icons.png"),
        ("flight_p4_2",      "pale_flight_p4_2_icons.brush",      "gfx/ui/pale_flight_p4_2_icons.png"),
        ("flight_p4_34",     "pale_flight_p4_34_icons.brush",     "gfx/ui/pale_flight_p4_34_icons.png"),
        ("flight_t5_dragon", "pale_flight_t5_dragon_icons.brush", "gfx/ui/pale_flight_t5_dragon_icons.png"),
    ]
    for shard, bname, img_rel in icon_brush_targets:
        exp_ids = manifest["brushes"][bname]["sprite_ids"]
        sp_map: Dict[str, dict] = {}
        for sid in exp_ids:
            if sid.endswith("_orientation"):
                rgba46 = orient_46_by_id[sid]
                sp_map[sid] = {
                    "rgba": rgba46, "xy": (-23.0, 23.0, -23.0, 23.0), "canvas": (46, 46),
                    "is_decal": False, "ox_m": 0, "oy_m": 0, "f1": 0, "spill_mode": "none",
                }
            elif sid.endswith("_mini"):
                base_sk = sid[: -len("_mini")]
                im20 = fit_crop_into_canvas_im(np.asarray(skill_56_by_id[base_sk], dtype=np.uint8), (20, 20), pad=1, enforce_green_despill=False)
                sp_map[sid] = {
                    "rgba": np.asarray(im20, dtype=np.uint8), "xy": (-10.0, 10.0, 10.0, 30.0), "canvas": (20, 20),
                    "is_decal": False, "ox_m": 0, "oy_m": 0, "f1": 0, "spill_mode": "none",
                }
            else:
                rgba56 = np.asarray(skill_56_by_id[sid], dtype=np.uint8)
                sp_map[sid] = {
                    "rgba": rgba56, "xy": (-28.0, 28.0, -28.0, 28.0), "canvas": (56, 56),
                    "is_decal": False, "ox_m": 0, "oy_m": 0, "f1": 0, "spill_mode": "none",
                }
        report["brushes"][bname] = NB.write_packed_brush_and_png(sp_map, ART / shard / "staged_nb", bname, img_rel)
        print(f"[ICON BRUSH] {bname}: {len(sp_map)} sprites -> {shard}/staged_nb", flush=True)

    # =========================================================================
    # D. Painted VFX Atlases (`pale_flight_p3_fx`, `p4_1_fx`, `p4_34_fx`) + `pale_charge_marks.brush`
    # =========================================================================
    vfx_grid = slice_black_vfx_grid("master_vfx_particles_sheet.png", 4, 3)

    vfx_cell_map: Dict[str, np.ndarray] = {
        "pale_proj_totem_gaze":           vfx_grid[0][0],
        "pale_proj_totem_gaze_splash":    vfx_grid[0][1],
        "pale_proj_wyvern_venom":         vfx_grid[0][2],
        "pale_proj_wyvern_venom_splash":  vfx_grid[0][3],
        "pale_proj_vulture_ember":        vfx_grid[1][0],
        "pale_fx_flamewing_breath_jet":   vfx_grid[1][0],
        "pale_proj_vulture_ember_splash": vfx_grid[1][1],
        "pale_fx_flamewing_breath_cone":  vfx_grid[1][1],
        "pale_fx_undead_wing_wisp":       vfx_grid[1][2],
        "pale_fx_undead_wing_cold_glow":  vfx_grid[1][2],
        "pale_fx_ash_vulture_ember_aura": vfx_grid[1][3],
        "pale_fx_flamewing_ground_scorch": vfx_grid[1][3],
        "pale_fx_bat_shriek_wave":        vfx_grid[2][0],
        "pale_fx_crow_feathers_burst":    vfx_grid[2][1],
        "pale_fx_frost_eagle_rime":       vfx_grid[2][2],
        "pale_fx_frost_raven_mist":       vfx_grid[2][2],
        "pale_fx_obsidian_shards":        vfx_grid[2][3],
    }

    for shard, fx_brush in (
        ("flight_p3",    "pale_flight_p3_fx.brush"),
        ("flight_p4_1",  "pale_flight_p4_1_fx.brush"),
        ("flight_p4_34", "pale_flight_p4_34_fx.brush"),
    ):
        img_rel, atl_i, tbl_i = load_integrated_brush(fx_brush)
        fx_sprites: Dict[str, dict] = {}
        for sid, ent in tbl_i.items():
            cw, ch = int(ent["sw"]), int(ent["sh"])
            txy = tuple(float(v) for v in ent["xy"])
            oy_m, f1 = int(ent["oy_m"]), int(ent["f1"])
            if sid in vfx_cell_map:
                fx_sprites[sid] = fit_crop_to_bb_xy(
                    vfx_cell_map[sid], txy, (cw, ch), oy_m=oy_m, f1=f1,
                    is_decal=(f1 == 2), enforce_green_despill=False,
                )
            elif sid == "pale_fly_canvas_rider":
                # #268: Enlarged zero-alpha portrait canvas (`360x260`, `xy=[-180..+180, -110..+150]`) so `+22 px` coupled hover never clips wingtips or rider helmets
                fx_sprites[sid] = {
                    "rgba": np.zeros((8, 8, 4), dtype=np.uint8),
                    "xy": (-180.0, 180.0, -110.0, 150.0), "canvas": (360, 260), "is_decal": False,
                    "ox_m": int(ent["ox_m"]), "oy_m": oy_m, "f1": f1, "spill_mode": "none",
                }
            elif sid == "pale_fly_canvas_solo":
                # #268: Enlarged zero-alpha portrait canvas (`344x256`, `xy=[-172..+172, -108..+148]`) so `+26 px` solo hover never clips boss/beast wingtips
                fx_sprites[sid] = {
                    "rgba": np.zeros((8, 8, 4), dtype=np.uint8),
                    "xy": (-172.0, 172.0, -108.0, 148.0), "canvas": (344, 256), "is_decal": False,
                    "ox_m": int(ent["ox_m"]), "oy_m": oy_m, "f1": f1, "spill_mode": "none",
                }
            else:
                # Non-creature utility decals (`pale_fly_shadow*`, `pale_net_*`, `pale_fx_takeoff_dust*`)
                fx_sprites[sid] = {
                    "rgba": np.asarray(C.crop_from_gl_atlas(atl_i, ent), dtype=np.uint8),
                    "xy": txy, "canvas": (cw, ch), "is_decal": (f1 == 2),
                    "ox_m": int(ent["ox_m"]), "oy_m": oy_m, "f1": f1, "spill_mode": "none",
                }
        assert set(fx_sprites) == set(tbl_i)
        report["brushes"][fx_brush] = NB.write_packed_brush_and_png(fx_sprites, ART / shard / "staged_nb", fx_brush, img_rel)
        print(f"[FX BRUSH] {fx_brush}: {len(fx_sprites)} sprites -> {shard}/staged_nb", flush=True)

    # Copy non-creature ground tile ring atlas `pale_charge_marks.brush` & rebuild `pale_flight_fx.brush` (`pale_fly_canvas` 360x346) in `flight_p1/staged_nb/`
    p1_stg = ART / "flight_p1/staged_nb"
    (p1_stg / "brushes").mkdir(parents=True, exist_ok=True)
    (p1_stg / "gfx").mkdir(parents=True, exist_ok=True)
    shutil.copy2(INTEG / "brushes/pale_charge_marks.brush", p1_stg / "brushes/pale_charge_marks.brush")
    shutil.copy2(INTEG / "gfx/pale_charge_marks.png", p1_stg / "gfx/pale_charge_marks.png")
    p1_fx_rel, p1_fx_atl, p1_fx_tbl = load_integrated_brush("pale_flight_fx.brush")
    p1_fx_sprites: Dict[str, dict] = {}
    for sid, ent in p1_fx_tbl.items():
        if sid == "pale_fly_canvas":
            p1_fx_sprites[sid] = {
                "rgba": np.zeros((8, 8, 4), dtype=np.uint8),
                "xy": (-180.0, 180.0, -173.0, 173.0), "canvas": (360, 346), "is_decal": False,
                "ox_m": int(ent["ox_m"]), "oy_m": int(ent["oy_m"]), "f1": int(ent["f1"]), "spill_mode": "none",
            }
        else:
            p1_fx_sprites[sid] = {
                "rgba": np.asarray(C.crop_from_gl_atlas(p1_fx_atl, ent), dtype=np.uint8),
                "xy": tuple(float(v) for v in ent["xy"]), "canvas": (int(ent["sw"]), int(ent["sh"])),
                "is_decal": (int(ent["f1"]) == 2), "ox_m": int(ent["ox_m"]), "oy_m": int(ent["oy_m"]),
                "f1": int(ent["f1"]), "spill_mode": "none",
            }
    report["brushes"]["pale_flight_fx.brush"] = NB.write_packed_brush_and_png(p1_fx_sprites, p1_stg, "pale_flight_fx.brush", p1_fx_rel)

    (HERE / "wave3b_gear_icons_fx_audit.json").write_text(json.dumps(report, indent=2), encoding="utf-8")
    print("ALL WAVE-3B GEAR, TAXIDERMY, ICONS & VFX DONE!", flush=True)


if __name__ == "__main__":
    main()
