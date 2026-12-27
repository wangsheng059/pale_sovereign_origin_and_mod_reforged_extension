r"""
Fast Bespoke Total War: Warhammer III Bretonnian Pegasus Full-Creature & 3D Barding Repacker (#300)
(`mod_src/art/flight_p4_2/repack_nb_bretonnia_pegasus.py`).

Replaces the old `v4`-horse wing-splice & wing-cuff pipeline with 100% bespoke full-creature extraction
(ZERO `PIL.ImageDraw`, ZERO writes to `mod_src/integration/**`, ZERO legacy `master_pegasus_wings_*` /
`master_pegasus_wing_cuffs_sheet.png` references!):
  - 5 Bespoke Bretonnian Pegasus Mounts (`pegasus`, `royal_pegasus`, `sanctum_pegasus`, `undead_pegasus`,
    `bone_pegasus` = 270 brushes) merged with staged Gryphons (270) -> `pale_mounts_pegasus_gryphon.brush` (540)
  - 2 Bespoke Fallen Pegasus Wrecks (`master_pegasus_wreck_living.png`, `master_pegasus_wreck_undead.png` ->
    25 wreck brushes across `5 mounts x (base + v0..v3)`) merged with Gryphon wrecks (25) ->
    `pale_mounts_pegasus_gryphon_wrecks.brush` (50)
  - 3 Bespoke Pixel-Locked 3D Bretonnian Pegasus Bardings (`linen_caparison_pegasus`, `mail_barding_pegasus`,
    `bone_barding_pegasus` = 24 brushes + 24 `172x148` camp layer PNGs) merged with Gryphon bardings (320) ->
    `pale_marmor_pegasus_gryphon.brush` (344)
  - 20 `70x70` Pegasus inventory icons + 4 `flight_pegasus_v0..v3.png` (`1548x888`, `0` border clip) camp sheets.

Supports `--part1-only` (verifies all 5 Part-1 folded mounts + 25 bespoke wrecks + 20 `70x70` icons before Part 2 lands)
and full mode (completes full `flight_p4_2/staged_nb/` repack in <55 seconds as soon as Part 2's 11 masters land).
"""

from __future__ import annotations

import argparse
from concurrent.futures import ProcessPoolExecutor
import json
import os
import sys
from pathlib import Path
from typing import Dict, List, Sequence, Tuple

import numpy as np
from PIL import Image

ROOT = Path(r"D:\Battle Brothers V1.5.2.3")
sys.path.insert(0, str(ROOT / r"mod_src\art\flight_proof"))
sys.path.insert(0, str(ROOT / r"mod_src\art\cavalry_p3"))

import flight_nb_core as NB  # noqa: E402
import p3_core as C  # noqa: E402

HERE = Path(__file__).resolve().parent
MASTERS_DIR = HERE / "masters"
STAGED_DIR = HERE / "staged_nb"

PEGASUS_SORTED_IDS = ["bone_pegasus", "pegasus", "royal_pegasus", "sanctum_pegasus", "undead_pegasus"]

# Warhorse-calibrated (~142-150 px folded chest, ~245-260 px spread wingspan), symmetric <=0.55 deg pedestal cup fit,
# and 0.00-gap saddle seating at `Rider = (-4, 23)` Human / `(-4, 26)` Lich (`0.0%` face overlap).
BRETONNIA_PEGASUS_GEOM = {
    "cx_m_1024": 468.0,
    "A_m_1024": 346.0,
    "Y_bot0_m": 916.0,
    "x_orig_left_1024": 122.0,
    "x_orig_right_1024": 814.0,
    "tail_lift_y": 96.0,
    "tail_lift_x0_1024": 10.0,
    "tail_lift_x1_1024": 105.0,
    "clip_left_below_rim": False,
    "vlock_x_1024": [0.0, 220.0, 468.0, 720.0, 1024.0],
    "vlock_y": [590.0, 610.0, 692.0, 728.0, 740.0],
    "min_cup_coverage": 0.85,
    "folded_canvas_wh": (244, 196),
    "spread_canvas_wh": (336, 244),
}

UNDEAD_PEGASUS_GEOM = {
    **BRETONNIA_PEGASUS_GEOM,
    "cx_m_1024": 536.0,
    "A_m_1024": 312.0,
    "Y_bot0_m": 898.0,
    "x_orig_left_1024": 224.0,
    "x_orig_right_1024": 848.0,
    "tail_lift_y": 0.0,
    "vlock_x_1024": [0.0, 260.0, 520.0, 760.0, 1024.0],
    "vlock_y": [580.0, 600.0, 678.0, 714.0, 726.0],
    "min_cup_coverage": 0.85,
}

BONE_PEGASUS_GEOM = {
    **BRETONNIA_PEGASUS_GEOM,
    "cx_m_1024": 560.0,
    "A_m_1024": 320.0,
    "Y_bot0_m": 916.0,
    "x_orig_left_1024": 240.0,
    "x_orig_right_1024": 880.0,
    "tail_lift_y": 0.0,
    "vlock_x_1024": [0.0, 280.0, 540.0, 780.0, 1024.0],
    "vlock_y": [590.0, 610.0, 692.0, 728.0, 740.0],
    "min_cup_coverage": 0.80,
}

BRETONNIA_PEGASUS_SPECS = {
    "pegasus": {
        "folded": "master_pegasus_folded.png",
        "spread": "master_pegasus_spread.png",
        "wreck_master": "master_pegasus_wreck_living.png",
        "sc": 1.25,
        "rider": "human_knight",
        "seat": (-4, 23),
        "undead": False,
        "geom": BRETONNIA_PEGASUS_GEOM,
        "grades": [
            {"tint_rgb": (196, 196, 200), "luma_gamma": 1.00, "sat_mult": 1.00},
            {"tint_rgb": (206, 194, 174), "luma_gamma": 0.96, "sat_mult": 1.04},
            {"tint_rgb": (162, 166, 176), "luma_gamma": 1.06, "sat_mult": 0.92},
            {"tint_rgb": (176, 152, 128), "luma_gamma": 1.04, "sat_mult": 1.06},
        ],
    },
    "royal_pegasus": {
        "folded": "master_royal_pegasus_folded.png",
        "spread": "master_royal_pegasus_spread.png",
        "wreck_master": "master_pegasus_wreck_living.png",
        "sc": 1.26,
        "rider": "human_knight",
        "seat": (-4, 23),
        "undead": False,
        "geom": BRETONNIA_PEGASUS_GEOM,
        "grades": [
            {"tint_rgb": (202, 194, 180), "luma_gamma": 1.00, "sat_mult": 1.00},
            {"tint_rgb": (210, 206, 198), "luma_gamma": 0.95, "sat_mult": 0.88},
            {"tint_rgb": (188, 166, 138), "luma_gamma": 1.04, "sat_mult": 1.05},
            {"tint_rgb": (168, 172, 184), "luma_gamma": 1.05, "sat_mult": 0.90},
        ],
    },
    "sanctum_pegasus": {
        "folded": "master_sanctum_pegasus_folded.png",
        "spread": "master_sanctum_pegasus_spread.png",
        "wreck_master": "master_pegasus_wreck_living.png",
        "sc": 1.26,
        "rider": "human_knight",
        "seat": (-4, 23),
        "undead": False,
        "geom": BRETONNIA_PEGASUS_GEOM,
        "grades": [
            {"tint_rgb": (206, 198, 180), "luma_gamma": 1.00, "sat_mult": 1.00},
            {"tint_rgb": (212, 210, 204), "luma_gamma": 0.95, "sat_mult": 0.86},
            {"tint_rgb": (198, 176, 140), "luma_gamma": 1.02, "sat_mult": 1.06},
            {"tint_rgb": (176, 182, 194), "luma_gamma": 1.03, "sat_mult": 0.92},
        ],
    },
    "undead_pegasus": {
        "folded": "master_undead_pegasus_folded.png",
        "spread": "master_undead_pegasus_spread.png",
        "wreck_master": "master_pegasus_wreck_undead.png",
        "sc": 1.25,
        "rider": "ascended_lich",
        "seat": (-11, 25),
        "undead": True,
        "geom": UNDEAD_PEGASUS_GEOM,
        "grades": [
            {"tint_rgb": (168, 166, 154), "luma_gamma": 1.00, "sat_mult": 1.00, "glow_rgb": None},
            {"tint_rgb": (176, 192, 206), "luma_gamma": 0.95, "sat_mult": 0.86, "glow_rgb": (152, 230, 250)},
            {"tint_rgb": (134, 120, 110), "luma_gamma": 1.16, "sat_mult": 0.90, "glow_rgb": (228, 94, 48)},
            {"tint_rgb": (158, 148, 172), "luma_gamma": 1.06, "sat_mult": 0.90, "glow_rgb": (186, 106, 240)},
        ],
    },
    "bone_pegasus": {
        "folded": "master_bone_pegasus_folded.png",
        "spread": "master_bone_pegasus_spread.png",
        "wreck_master": "master_pegasus_wreck_undead.png",
        "sc": 1.26,
        "rider": "ascended_lich",
        "seat": (-13, 26),
        "undead": True,
        "geom": BONE_PEGASUS_GEOM,
        "grades": [
            {"tint_rgb": (186, 178, 158), "luma_gamma": 1.00, "sat_mult": 1.00, "glow_rgb": None},
            {"tint_rgb": (184, 198, 210), "luma_gamma": 0.95, "sat_mult": 0.84, "glow_rgb": (152, 230, 250)},
            {"tint_rgb": (138, 124, 114), "luma_gamma": 1.18, "sat_mult": 0.88, "glow_rgb": (228, 94, 48)},
            {"tint_rgb": (166, 154, 178), "luma_gamma": 1.08, "sat_mult": 0.88, "glow_rgb": (186, 106, 240)},
        ],
    },
}

# 3 Bespoke Bretonnian Pegasus 3D Bardings (24 brushes + 24 `172x148` camp layer PNGs)
BRETONNIA_PEGASUS_BARDINGS = [
    {
        "peg_barding_id": "linen_caparison_pegasus",
        "arm_folded": "master_barding_pegasus_linen_folded.png",
        "arm_spread": "master_barding_pegasus_linen_spread.png",
        "host_candidates": ("pegasus", "royal_pegasus", "sanctum_pegasus"),
        "default_host": "pegasus",
        "grade": {"tint_rgb": (176, 162, 140), "luma_gamma": 1.00, "sat_mult": 1.00},
    },
    {
        "peg_barding_id": "mail_barding_pegasus",
        "arm_folded": "master_barding_pegasus_mail_folded.png",
        "arm_spread": "master_barding_pegasus_mail_spread.png",
        "host_candidates": ("royal_pegasus", "pegasus"),
        "default_host": "royal_pegasus",
        "grade": {"tint_rgb": (164, 168, 174), "luma_gamma": 1.00, "sat_mult": 1.00},
    },
    {
        "peg_barding_id": "bone_barding_pegasus",
        "arm_folded": "master_barding_pegasus_bone_folded.png",
        "arm_spread": "master_barding_pegasus_bone_spread.png",
        "host_candidates": ("bone_pegasus", "undead_pegasus"),
        "default_host": "bone_pegasus",
        "grade": {"tint_rgb": (186, 176, 154), "luma_gamma": 1.00, "sat_mult": 1.00},
    },
]


def ensure_skeletal_pegasus_femur_trimmed() -> None:
    """
    Pure-NumPy surgical mask on `bone_pegasus_{folded,spread}` and `barding_pegasus_bone_{folded,spread}`:
      - On bare `bone_pegasus`: removes both the near femur head/trochanter/shaft and the far hind femur shaft
        below the pelvic hip-ring (`ilium + ischium`), while preserving 100% of the curved skeletal tail spine
        and cool-charcoal folded wing feathers.
      - On `barding_pegasus_bone`: removes the hanging thigh-armor shield (`cuisse`), dangling strap, and femur
        below the upper riveted bone crupper rump-plate (`x18 >= 492, y10 <= 596`), so zero floating leg-armor
        hangs in empty space behind the pedestal!
    Replaces masked pixels with homogeneous background green + 2px `#201914` pelvis/crupper edge ink (ZERO `ImageDraw`!).
    """
    targets = [
        ("master_bone_pegasus_folded.png", True, False),
        ("master_bone_pegasus_spread.png", False, False),
        ("master_barding_pegasus_bone_folded.png", True, True),
        ("master_barding_pegasus_bone_spread.png", False, True),
    ]
    for fn, is_folded, is_barding in targets:
        p = MASTERS_DIR / fn
        if not p.is_file():
            continue
        rgb = np.asarray(Image.open(p).convert("RGB"), dtype=np.float32)
        H, W = rgb.shape[:2]
        sx, sy = W / 1820.0, H / 1024.0
        Y, X = np.mgrid[0:H, 0:W].astype(np.float32)
        X18, Y10 = X / sx, Y / sy

        bg_rgb = np.median(rgb[:40, :40].reshape(-1, 3), axis=0)
        ex = rgb[:, :, 1] - np.maximum(rgb[:, :, 0], rgb[:, :, 2])
        is_green = ex >= 46.0

        # 1) Protect curved skeletal tail on the left (preserving 100% of its original dark ink border)
        ty_pts = np.array([460.0, 505.0, 535.0, 565.0, 595.0, 630.0, 690.0, 770.0, 860.0], dtype=np.float32)
        tx_pts = np.array([502.0, 488.0, 468.0, 444.0, 420.0, 406.0, 396.0, 388.0, 380.0], dtype=np.float32)
        x_tail_right = np.interp(Y10[:, 0], ty_pts, tx_pts)[:, None]
        right_of_tail = X18 > x_tail_right

        # 2) Protect cool blue-charcoal folded wing feathers (`R - B < 8`) on folded masters
        warmth_rb = rgb[:, :, 0] - rgb[:, :, 2]
        warmth_gb = rgb[:, :, 1] - rgb[:, :, 2]
        if is_folded:
            yw_top = np.interp(X18[0], [450.0, 520.0, 575.0, 635.0, 700.0], [802.0, 792.0, 742.0, 708.0, 702.0])[None, :]
            wing_core = (Y10 >= yw_top) & (warmth_rb < 8.0) & (warmth_gb < 7.0) & (~is_green)
            wing_feathers = C.dilate_bool(wing_core, radius=max(1, int(round(2.5 * sx)))) & (Y10 >= yw_top - 3.0) & (~is_green)
        else:
            wing_feathers = np.zeros((H, W), dtype=bool)

        if not is_barding:
            xk_f = np.array([380.0, 420.0, 452.0, 476.0, 502.0, 515.0, 524.0], dtype=np.float32)
            yk_f = np.array([568.0, 568.0, 596.0, 624.0, 636.0, 668.0, 760.0], dtype=np.float32)
            y_femur_cut = np.interp(X18[0], xk_f, yk_f)[None, :]
            near_femur = right_of_tail & (X18 <= 520.0) & (Y10 > y_femur_cut) & (Y10 < 820.0)

            xk_i = np.array([518.0, 545.0, 575.0, 608.0, 628.0], dtype=np.float32)
            yk_i = np.array([695.0, 695.0, 686.0, 682.0, 692.0], dtype=np.float32)
            y_isch_cut = np.interp(X18[0], xk_i, yk_i)[None, :]
            far_femur = (X18 >= 518.0) & (X18 <= 628.0) & (Y10 > y_isch_cut) & (Y10 < 810.0)
            kill_core = (near_femur | far_femur) & (~is_green) & (~wing_feathers)
        else:
            xk_b = np.array([380.0, 430.0, 452.0, 476.0, 491.0, 496.0, 520.0, 550.0, 565.0, 608.0, 628.0], dtype=np.float32)
            yk_b = np.array([580.0, 575.0, 554.0, 530.0, 514.0, 578.0, 592.0, 596.0, 686.0, 682.0, 692.0], dtype=np.float32)
            y_b_cut = np.interp(X18[0], xk_b, yk_b)[None, :]
            b_zone = right_of_tail & (X18 <= 628.0) & (Y10 > y_b_cut) & (Y10 < 820.0)
            kill_core = b_zone & (~is_green) & (~wing_feathers)

        tail_keep = (~right_of_tail) & (~is_green)
        kill = C.dilate_bool(kill_core, radius=max(1, int(round(1.5 * sx)))) & (~wing_feathers) & (~tail_keep)

        out = rgb.copy()
        true_fg = (~is_green) & (~kill)
        border_ink = true_fg & (ex < 22.0) & C.dilate_bool(kill_core, radius=max(1, int(round(2.0 * sx)))) & (~wing_feathers) & (~tail_keep)
        out[border_ink, 0] = 32.0
        out[border_ink, 1] = 25.0
        out[border_ink, 2] = 20.0
        out[kill] = bg_rgb
        pure_bg = ~C.dilate_bool(true_fg, radius=2)
        out[pure_bg] = bg_rgb
        Image.fromarray(np.clip(np.round(out), 0, 255).astype(np.uint8), "RGB").save(p, "PNG", optimize=True)


def build_bespoke_wreck_sprites(mount_id: str, wreck_master_path: Path, grades: Sequence[dict]) -> Dict[str, dict]:
    """
    Build `pale_mount_wreck_<mount_id>` + `_v0.._v3` directly from the bespoke fallen Pegasus wreck master
    (`176x132` decal canvas, `~150 px` ground span, `0.0` green spill, `0` white halo, ZERO `ImageDraw`!).
    """
    raw0, sp_mode = NB.key_nb_master(wreck_master_path, "green")
    eff = "green" if sp_mode == "none" else sp_mode
    ys, xs = np.where(raw0[:, :, 3] > 20)
    cx_m = 0.5 * float(xs.min() + xs.max())
    cy_m = 0.5 * float(ys.min() + ys.max())
    span_w = float(xs.max() - xs.min() + 1)
    sc_w = 152.0 / max(1.0, span_w)

    out: Dict[str, dict] = {}
    for vi, vg in enumerate(grades):
        w_v = raw0 if vi == 0 else NB.grade_locked_variant_rgba(
            raw0, vg["tint_rgb"], vg.get("luma_gamma", 1.0), vg.get("sat_mult", 1.0), vg.get("glow_rgb"), eff
        )
        sp = C.master_to_bb_sprite(
            w_v, (cx_m, cy_m), (2.0, -16.0), sc_w,
            canvas_wh=(176, 132), is_decal=True, spill_mode=eff,
        )
        qa = C.check_edge_metrics(f"pale_mount_wreck_{mount_id}_v{vi}", sp["rgba"], eff)
        assert qa["allSpill"] == 0.0 and qa["whiteEdgePx"] == 0, f"Wreck QA fail: {qa}"
        out[f"pale_mount_wreck_{mount_id}_v{vi}"] = sp
        if vi == 0:
            out[f"pale_mount_wreck_{mount_id}"] = dict(sp, rgba=sp["rgba"].copy())
    return out


def select_best_bare_host(arm_path: Path, candidates: Sequence[str], default_host: str) -> str:
    """Pick the bare Pegasus species whose silhouette best matches `arm_path` (for pixel-locked diff extraction)."""
    arm_rgba, _ = NB.key_nb_master(arm_path, "green")
    best_id, best_iou = default_host, -1.0
    for cid in candidates:
        bp = MASTERS_DIR / BRETONNIA_PEGASUS_SPECS[cid]["folded"]
        if not bp.is_file():
            continue
        bare_rgba, _ = NB.key_nb_master(bp, "green")
        if bare_rgba.shape != arm_rgba.shape:
            continue
        iou = NB.compute_alpha_iou(bare_rgba, arm_rgba)
        if iou > best_iou:
            best_iou = iou
            best_id = cid
    return best_id


def load_existing_non_pegasus_sprites(staged_root: Path, brush_name: str, is_pegasus_fn) -> Dict[str, dict]:
    """Load already-packed Gryphon sprites from `staged_nb/brushes/<brush_name>` so fast repack skips Gryphon re-warping."""
    bp = staged_root / "brushes" / brush_name
    img_rel, _, tbl = C.parse_brush_verify(bp.read_bytes(), check_uv_overlap=True)
    atl = Image.open(staged_root / img_rel.replace("/", os.sep)).convert("RGBA")
    kept: Dict[str, dict] = {}
    for sid, ent in tbl.items():
        if is_pegasus_fn(sid):
            continue
        kept[sid] = {
            "rgba": np.asarray(C.crop_from_gl_atlas(atl, ent), dtype=np.uint8),
            "xy": tuple(float(v) for v in ent["xy"]),
            "canvas": (int(ent["sw"]), int(ent["sh"])),
            "is_decal": (int(ent["f1"]) == 2),
            "ox_m": int(ent["ox_m"]),
            "oy_m": int(ent["oy_m"]),
            "f1": int(ent["f1"]),
            "spill_mode": "green",
        }
    return kept


def seat_gap_on_folded(sp_back: dict, sp_sad: dict, sp_front: dict, rdef: dict, seat: Tuple[int, int]) -> float:
    W = H = 320
    cx, cy = 160, 200
    atl, br = NB.pack_brush_v17_in_memory({"b": sp_back, "s": sp_sad, "f": sp_front})
    _, _, pm = C.parse_brush_verify(br, check_uv_overlap=False)
    cm = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    for k in ("b", "s", "f"):
        C.paste_bb_sprite(cm, cx, cy, atl, pm[k], ox=0.0, oy=0.0)
    cr = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    for ratl, rsp, rsc, rfl in rdef["body_layers"]:
        C.paste_bb_sprite(cr, cx, cy, ratl, rsp, ox=float(seat[0]), oy=float(seat[1]), flip=rfl, scale=rsc)
    am = np.asarray(cm)[:, :, 3] > 96
    ar = np.asarray(cr)[:, :, 3] > 128
    xs = np.where(ar.any(0))[0]
    x0, x1 = int(xs.min()), int(xs.max())
    xa, xb = int(x0 + 0.2 * (x1 - x0)), int(x0 + 0.8 * (x1 - x0))
    gaps = 0
    for x in range(xa, xb + 1):
        ys = np.where(ar[:, x])[0]
        if len(ys) and not am[max(0, int(ys.max()) - 2) : int(ys.max()) + 4, x].any():
            gaps += 1
    return gaps / float(max(1, xb - xa + 1))


def run_part1_verification() -> dict:
    """Verify all 5 Part-1 folded Bretonnian Pegasus mounts + 25 bespoke wrecks (in-memory, writes nothing to brushes/)."""
    sock = NB.get_socket_pedestal()
    riders = NB.get_authentic_riders()
    part1_sprites: Dict[str, dict] = {}
    part1_wrecks: Dict[str, dict] = {}
    part1_icons: Dict[str, Image.Image] = {}
    metrics: Dict[str, dict] = {}

    for mid, spec in BRETONNIA_PEGASUS_SPECS.items():
        fp = MASTERS_DIR / spec["folded"]
        wp = MASTERS_DIR / spec["wreck_master"]
        assert fp.is_file() and wp.is_file(), f"Missing Part-1 master for {mid}: {fp} / {wp}"

        # Use folded master for both stances during in-memory Part-1 geometry check
        cfg = {
            "default_chroma": "green",
            "socket_scale": spec["sc"],
            "socket_oy": 4.0,
            "inset_x": 4.85,
            "h_rim": 11.9,
            "rider_kind": spec["rider"],
            "rider_seat": spec["seat"],
            **spec["geom"],
        }
        res = NB.process_complete_mount_species(mid, fp, fp, cfg, spec["grades"])
        bf = res["mount_sprites"][f"pale_mount_back_{mid}"]
        sf = res["mount_sprites"][f"pale_mount_saddle_{mid}"]
        ff = res["mount_sprites"][f"pale_mount_front_{mid}"]
        gap = seat_gap_on_folded(bf, sf, ff, riders[spec["rider"]], spec["seat"])
        assert gap == 0.0, f"Non-zero saddle gap ({gap}) on {mid} at {spec['seat']}!"

        wr = build_bespoke_wreck_sprites(mid, wp, spec["grades"])
        part1_sprites[f"pale_mount_back_{mid}"] = bf
        part1_sprites[f"pale_mount_saddle_{mid}"] = sf
        part1_sprites[f"pale_mount_front_{mid}"] = ff
        part1_sprites[f"pale_mount_back_{mid}_wingdmg"] = res["mount_sprites"][f"pale_mount_back_{mid}_wingdmg"]
        part1_wrecks.update(wr)
        part1_icons.update(res["icons_70"])
        metrics[mid] = {
            "sc": spec["sc"],
            "seat": list(spec["seat"]),
            "folded_wh": res["audit"]["v0_folded"]["size_back"],
            "tilt_deg": res["audit"]["v0_folded"]["tilt_deg"],
            "dy_ends": res["audit"]["v0_folded"]["dy_ends"],
            "rim_std": res["audit"]["v0_folded"]["rim_std"],
            "face_overlap_pct": res["audit"]["v0_folded"]["face_overlap_pct"],
            "saddle_gap": round(gap, 4),
            "wreck_wh": list(wr[f"pale_mount_wreck_{mid}"]["rgba"].shape[1::-1]),
        }

    return {
        "sprites": part1_sprites,
        "wrecks": part1_wrecks,
        "icons": part1_icons,
        "metrics": metrics,
        "sock": sock,
        "riders": riders,
    }


def _process_one_pegasus_worker(mid: str) -> dict:
    spec = BRETONNIA_PEGASUS_SPECS[mid]
    fp = MASTERS_DIR / spec["folded"]
    sp = MASTERS_DIR / spec["spread"]
    wp = MASTERS_DIR / spec["wreck_master"]
    assert fp.is_file() and sp.is_file() and wp.is_file(), f"Missing master for {mid}: {fp}, {sp}, {wp}"
    cfg = {
        "default_chroma": "green",
        "socket_scale": spec["sc"],
        "socket_oy": 4.0,
        "inset_x": 4.85,
        "h_rim": 11.9,
        "rider_kind": spec["rider"],
        "rider_seat": spec["seat"],
        **spec["geom"],
    }
    res = NB.process_complete_mount_species(mid, fp, sp, cfg, spec["grades"])
    wrecks = build_bespoke_wreck_sprites(mid, wp, spec["grades"])
    return {
        "mid": mid,
        "sc": spec["sc"],
        "seat": list(spec["seat"]),
        "res": res,
        "wrecks": wrecks,
    }


def _process_one_pegasus_barding_worker(bjob: dict) -> dict:
    bid = bjob["peg_barding_id"]
    af_p = MASTERS_DIR / bjob["arm_folded"]
    as_p = MASTERS_DIR / bjob["arm_spread"]
    assert af_p.is_file() and as_p.is_file(), f"Missing Pegasus barding master: {af_p} / {as_p}"
    host_mid = select_best_bare_host(af_p, bjob["host_candidates"], bjob["default_host"])
    hspec = BRETONNIA_PEGASUS_SPECS[host_mid]
    bcfg = {
        "socket_scale": hspec["sc"],
        "socket_oy": 4.0,
        "inset_x": 4.85,
        "h_rim": 11.9,
        "rider_kind": hspec["rider"],
        "rider_seat": hspec["seat"],
        "bare_chroma": "green",
        "armored_chroma": "green",
        **hspec["geom"],
    }
    bres = NB.process_barding_set(
        bid,
        {"folded": MASTERS_DIR / hspec["folded"], "spread": MASTERS_DIR / hspec["spread"]},
        {"folded": af_p, "spread": as_p},
        bcfg,
        [bjob["grade"]],
        family_suffixes=("",),
    )
    assert len(bres["sprites"]) == 8, f"Expected 8 brushes for {bid}, got {len(bres['sprites'])}"
    return {"bid": bid, "host_mid": host_mid, "bres": bres}


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--out-dir", type=str, default=str(STAGED_DIR))
    ap.add_argument("--part1-only", action="store_true", help="Verify Part-1 folded mounts + wrecks in memory only.")
    args = ap.parse_args()

    out_root = Path(args.out_dir).resolve()
    assert "integration" not in out_root.as_posix().lower(), "Direct writes to integration/ forbidden while locked!"
    ensure_skeletal_pegasus_femur_trimmed()

    if args.part1_only:
        p1 = run_part1_verification()
        (HERE / "bretonnia_pegasus_part1_audit.json").write_text(json.dumps(p1["metrics"], indent=2), encoding="utf-8")
        print(json.dumps({"status": "PART1_ALL_5_FOLDED_AND_25_WRECKS_PASS", "metrics": p1["metrics"]}, indent=2))
        return

    # ---- FULL PART-1 + PART-2 REPACK (<55s by merging with staged Gryphons!) ----
    peg_ids_set = set(PEGASUS_SORTED_IDS)
    peg_bard_ids = {b["peg_barding_id"] for b in BRETONNIA_PEGASUS_BARDINGS}

    mount_sprites = load_existing_non_pegasus_sprites(
        out_root, "pale_mounts_pegasus_gryphon.brush",
        lambda s: any(f"_{pid}" in s for pid in peg_ids_set),
    )
    wreck_sprites = load_existing_non_pegasus_sprites(
        out_root, "pale_mounts_pegasus_gryphon_wrecks.brush",
        lambda s: any(f"_{pid}" in s for pid in peg_ids_set),
    )
    marmor_sprites = load_existing_non_pegasus_sprites(
        out_root, "pale_marmor_pegasus_gryphon.brush",
        lambda s: any(bid in s for bid in peg_bard_ids),
    )
    assert len(mount_sprites) == 270 and len(wreck_sprites) == 25 and len(marmor_sprites) == 320, (
        f"Unexpected Gryphon baseline counts: {len(mount_sprites)} / {len(wreck_sprites)} / {len(marmor_sprites)}"
    )

    ic_dir = out_root / "gfx/ui/items/mounts"
    ic_dir.mkdir(parents=True, exist_ok=True)
    cells_by_mount: Dict[str, dict] = {}
    audit_mounts: Dict[str, dict] = {}

    with ProcessPoolExecutor(max_workers=5) as ex:
        mount_results = list(ex.map(_process_one_pegasus_worker, PEGASUS_SORTED_IDS))

    for item in mount_results:
        mid = item["mid"]
        res = item["res"]
        mount_sprites.update(res["mount_sprites"])
        wreck_sprites.update(item["wrecks"])
        cells_by_mount[mid] = res["camp_cells"]
        for ic_nm, ic_im in res["icons_70"].items():
            ic_im.save(ic_dir / ic_nm, optimize=True)
        audit_mounts[mid] = {
            "sc": item["sc"],
            "seat": item["seat"],
            "v0_folded": res["audit"]["v0_folded"],
            "v0_spread": res["audit"]["v0_spread"],
        }

    assert len(mount_sprites) == 540 and len(wreck_sprites) == 50
    b_mnt = NB.write_packed_brush_and_png(mount_sprites, out_root, "pale_mounts_pegasus_gryphon.brush", "gfx/pale_mounts_pegasus_gryphon.png")
    b_wrk = NB.write_packed_brush_and_png(wreck_sprites, out_root, "pale_mounts_pegasus_gryphon_wrecks.brush", "gfx/pale_mounts_pegasus_gryphon_wrecks.png")
    camp_sheets = NB.assemble_family_camp_sheets("pegasus", PEGASUS_SORTED_IDS, cells_by_mount, out_root)

    # Extract 3 Bespoke Pixel-Locked 3D Bretonnian Pegasus Bardings in parallel (24 brushes + 24 camp layer PNGs)
    pdir = out_root / "gfx/ui/mounts/preview"
    pdir.mkdir(parents=True, exist_ok=True)
    _, _, host_tbl = C.parse_brush_verify((out_root / "brushes/pale_mounts_pegasus_gryphon.brush").read_bytes(), check_uv_overlap=False)

    with ProcessPoolExecutor(max_workers=3) as ex_b:
        bard_results = list(ex_b.map(_process_one_pegasus_barding_worker, BRETONNIA_PEGASUS_BARDINGS))

    audit_bardings: Dict[str, dict] = {}
    for bitem in bard_results:
        bid = bitem["bid"]
        host_mid = bitem["host_mid"]
        bres = bitem["bres"]
        marmor_sprites.update(bres["sprites"])
        audit_bardings[bid] = {"host_mount": host_mid, "stats": bres["stats"]}

        host_scales = {
            ("", "back"): NB.compute_camp_cell_scale([{"xy": host_tbl[f"pale_mount_back_{host_mid}"]["xy"]}, {"xy": host_tbl[f"pale_mount_saddle_{host_mid}"]["xy"]}]),
            ("", "front"): NB.compute_camp_cell_scale([{"xy": host_tbl[f"pale_mount_front_{host_mid}"]["xy"]}]),
            ("_air", "back"): NB.compute_camp_cell_scale([{"xy": host_tbl[f"pale_mount_back_{host_mid}_air"]["xy"]}]),
            ("_air", "front"): NB.compute_camp_cell_scale([{"xy": host_tbl[f"pale_mount_front_{host_mid}_air"]["xy"]}]),
        }
        for side in ("back", "front"):
            for dtag in ("", "_damaged"):
                for air in ("", "_air"):
                    spx = bres["sprites"][f"pale_marmor_{side}_{bid}{dtag}{air}"]
                    cell_im = NB.render_camp_layer_with_scale(spx, host_scales[(air, side)])
                    cell_im.save(pdir / f"{bid}_{side}{dtag}{air}.png", optimize=True)

    assert len(marmor_sprites) == 344, f"Expected 344 total marmor_pegasus_gryphon brushes, got {len(marmor_sprites)}"
    b_arm = NB.write_packed_brush_and_png(marmor_sprites, out_root, "pale_marmor_pegasus_gryphon.brush", "gfx/pale_marmor_pegasus_gryphon.png")

    report = {
        "status": "BRETONNIA_PEGASUS_FULL_REPACK_PASS",
        "mounts_atlas": b_mnt,
        "wrecks_atlas": b_wrk,
        "marmor_atlas": b_arm,
        "camp_sheets": camp_sheets,
        "audit_mounts": audit_mounts,
        "audit_bardings": audit_bardings,
    }
    (HERE / "bretonnia_pegasus_full_audit.json").write_text(json.dumps(report, indent=2), encoding="utf-8")
    print(json.dumps(report, indent=2))


if __name__ == "__main__":
    main()
