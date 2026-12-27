r"""
Pure-Post-Processing `5x4` Nano Banana Icon Slicer & `#00FF00` Chromakey Builder for `mod_maxi_tooltips`
(`mod_src/art/maxi_tooltips/build_maxi_tooltips_icons.py`).

Zero `PIL.ImageDraw` procedural drawing:
  1. Archives lossless PNG master at `mod_src/art/maxi_tooltips/masters/master_maxi_tooltips_icons_sheet.png`.
  2. Slices the `5x4` `#00FF00` grid via 1D zero-alpha valley projection (`0` cross-cell overlap),
     preserves fine sparks & dashed motion arcs, runs premultiplied RGB alpha-edge bleed + strict
     zero-green-spill (`allSpill == 0.0`, `edgeSpill == 0.0`, `whiteEdgePx == 0`), and downscales
     each icon to crisp `30x30` RGBA PNG in `mod_src/interface/maxi_tooltips/gfx/ui/icons/`.
"""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path
from typing import List

import numpy as np
from PIL import Image

ROOT = Path(r"D:\Battle Brothers V1.5.2.3")
sys.path.insert(0, str(ROOT / r"mod_src\art\flight_proof"))
sys.path.insert(0, str(ROOT / r"mod_src\art\cavalry_p3"))

import flight_nb_core as NB  # noqa: E402
import p3_core as C  # noqa: E402

HERE = Path(__file__).resolve().parent
MASTERS_DIR = HERE / "masters"
MASTER_PNG = MASTERS_DIR / "master_maxi_tooltips_icons_sheet.png"
DEFAULT_SRC_JPG = Path(
    r"C:\Users\61014\.gemini\antigravity\brain\d561c73e-4ff2-405e-8c7d-b0e7452b1a26\master_maxi_tooltips_icons_sheet_final_1798334835163.jpg"
)
OUT_ICONS_DIR = ROOT / r"mod_src\interface\maxi_tooltips\gfx\ui\icons"

ICON_GRID_5X4: List[List[str]] = [
    [
        "maxi_tt_marginal_kill.png",
        "maxi_tt_overall_kill_given_hit.png",
        "maxi_tt_kill_given_hit.png",
        "maxi_tt_health_damage.png",
        "maxi_tt_calculation_time.png",
    ],
    [
        "maxi_tt_head_armor_damage.png",
        "maxi_tt_body_armor_damage.png",
        "maxi_tt_generic_hit_chance.png",
        "maxi_tt_head_hit_chance.png",
        "maxi_tt_body_hit_chance.png",
    ],
    [
        "maxi_tt_splitman_head_hit_chance.png",
        "maxi_tt_splitman_body_hit_chance.png",
        "maxi_tt_multihit_head_hit_chance.png",
        "maxi_tt_multihit_body_hit_chance.png",
        "maxi_tt_split_man_tag.png",
    ],
    [
        "maxi_tt_num_hits_0.png",
        "maxi_tt_num_hits_1.png",
        "maxi_tt_num_hits_2.png",
        "maxi_tt_num_hits_3.png",
        "maxi_tt_nine_lives_tag.png",
    ],
]


def valley_cuts_1d(proj: np.ndarray, k: int) -> List[int]:
    length = len(proj)
    cuts = [0]
    for i in range(1, k):
        center = int(round(length * i / k))
        win = max(24, length // (k * 4))
        lo, hi = max(1, center - win), min(length - 1, center + win)
        sub = proj[lo:hi]
        m = int(sub.min())
        assert m == 0, f"Non-zero valley ({m}) at split {i}/{k}!"
        idxs = np.where(sub == m)[0]
        cuts.append(lo + int(idxs[len(idxs) // 2]))
    cuts.append(length)
    return cuts


def downscale_crop_to_30x30(crop_u8: np.ndarray) -> np.ndarray:
    """
    Premultiplied supersampled Lanczos downscale into `30x30` RGBA (`28x28` interior fit = 1px clean
    anti-aliased breathing margin) with RGB alpha-edge bleed, zero green spill, and zero white halo.
    """
    ch, cw = crop_u8.shape[:2]
    sc = min(28.0 / float(max(1, cw)), 28.0 / float(max(1, ch)))
    nw = max(1, int(round(cw * sc)))
    nh = max(1, int(round(ch * sc)))

    arr = crop_u8.astype(np.float32)
    af = arr[:, :, 3:4] / 255.0
    pm = Image.fromarray(
        np.clip(np.round(np.concatenate([arr[:, :, :3] * af, arr[:, :, 3:4]], axis=2)), 0, 255).astype(np.uint8),
        "RGBA",
    )
    pm_s = np.asarray(pm.resize((nw, nh), Image.Resampling.LANCZOS), dtype=np.float32)
    ra = pm_s[:, :, 3]
    out = np.zeros_like(pm_s)
    nz = ra > 2.5
    out[nz, :3] = np.clip(pm_s[nz, :3] / (ra[nz, None] / 255.0), 0.0, 255.0)
    out[:, :, 3] = np.where(ra < 6.0, 0.0, ra)

    diff = C.rgb_pre_diffuse(out, alpha_thresh=185, iterations=8)
    low_a = (out[:, :, 3] > 0) & (out[:, :, 3] < 150.0)
    out[low_a, :3] = diff[low_a, :3]
    mid_a = (out[:, :, 3] >= 150.0) & (out[:, :, 3] < 225.0)
    if np.any(mid_a):
        bt = ((225.0 - out[mid_a, 3]) / 75.0) * 0.55
        out[mid_a, :3] = out[mid_a, :3] * (1.0 - bt[:, None]) + diff[mid_a, :3] * bt[:, None]
    out[out[:, :, 3] == 0, :3] = diff[out[:, :, 3] == 0, :3]
    out = C.enforce_zero_spill(out, "green")

    # Cap semi-transparent outer AA fringe luma (`<= 152`) so `whiteEdgePx == 0` on bright silver/cyan swooshes
    semi = (out[:, :, 3] > 0) & (out[:, :, 3] < 220.0)
    if np.any(semi):
        ly = 0.299 * out[:, :, 0] + 0.587 * out[:, :, 1] + 0.114 * out[:, :, 2]
        kl = np.where(semi & (ly > 152.0), 152.0 / np.maximum(ly, 1.0), 1.0)
        out[:, :, :3] *= kl[:, :, None]
    out = C.enforce_zero_spill(out, "green")

    canvas = np.zeros((30, 30, 4), dtype=np.uint8)
    ox = (30 - nw) // 2
    oy = (30 - nh) // 2
    canvas[oy : oy + nh, ox : ox + nw] = np.clip(np.round(out), 0, 255).astype(np.uint8)
    # Bleed RGB into transparent canvas border as well
    c_f = canvas.astype(np.float32)
    c_diff = C.rgb_pre_diffuse(c_f, alpha_thresh=180, iterations=6)
    c_f[c_f[:, :, 3] == 0, :3] = c_diff[c_f[:, :, 3] == 0, :3]
    return np.clip(np.round(c_f), 0, 255).astype(np.uint8)


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--src", type=str, default=str(DEFAULT_SRC_JPG))
    args = ap.parse_args()

    MASTERS_DIR.mkdir(parents=True, exist_ok=True)
    OUT_ICONS_DIR.mkdir(parents=True, exist_ok=True)

    src_p = Path(args.src)
    if not MASTER_PNG.is_file():
        assert src_p.is_file(), f"Missing master image: {src_p}"
        Image.open(src_p).convert("RGB").save(MASTER_PNG, "PNG", optimize=True)

    raw_rgb = np.asarray(Image.open(MASTER_PNG).convert("RGB"), dtype=np.float32)
    rgba, sp_mode = NB.key_nb_master(MASTER_PNG, "green")
    assert sp_mode == "green"
    mask = rgba[:, :, 3] > 24
    yc = valley_cuts_1d(mask.sum(axis=1), 4)
    xc = valley_cuts_1d(mask.sum(axis=0), 5)

    audit = {}
    for r in range(4):
        for c in range(5):
            fn = ICON_GRID_5X4[r][c]
            cell = rgba[yc[r] : yc[r + 1], xc[c] : xc[c + 1]].copy()
            if fn == "maxi_tt_num_hits_0.png":
                # Recover semi-transparent iron-grey dashed miss-arc (`RGB ~ [37, 184, 42]` vs pure `#00FF00` bg `ex >= 245`)
                rc = raw_rgb[yc[r] : yc[r + 1], xc[c] : xc[c + 1]]
                ex = rc[:, :, 1] - np.maximum(rc[:, :, 0], rc[:, :, 2])
                semi_arc = (cell[:, :, 3] < 40) & (ex < 218.0) & (rc[:, :, 1] < 236.0)
                if np.any(semi_arc):
                    af = np.clip((228.0 - ex[semi_arc]) / 105.0, 0.0, 0.92)
                    denom = np.maximum(0.26, af)
                    ur = np.clip(rc[semi_arc, 0] / denom, 0.0, 178.0)
                    ub = np.clip(rc[semi_arc, 2] / denom, 0.0, 184.0)
                    ug = np.minimum(np.clip((rc[semi_arc, 1] - (1.0 - af) * 255.0) / denom, 0.0, 180.0), np.maximum(ur, ub))
                    cell[semi_arc, 0] = np.round(ur).astype(np.uint8)
                    cell[semi_arc, 1] = np.round(np.maximum(ug, 0.5 * (ur + ub))).astype(np.uint8)
                    cell[semi_arc, 1] = np.minimum(cell[semi_arc, 1], np.maximum(cell[semi_arc, 0], cell[semi_arc, 2]))
                    cell[semi_arc, 2] = np.round(ub).astype(np.uint8)
                    cell[semi_arc, 3] = np.round(np.clip(af * 245.0, 0.0, 235.0)).astype(np.uint8)
            # Remove only tiny 1-3 px JPEG dust specks (`min_area=20`) while keeping dashed arcs & sparks!
            cell = C.remove_small_components(cell, min_area=20, alpha_thresh=14)
            ys, xs = np.where(cell[:, :, 3] > 16)
            assert len(ys) > 0, f"Empty cell ({r},{c}) for {fn}"
            crop = cell[int(ys.min()) : int(ys.max()) + 1, int(xs.min()) : int(xs.max()) + 1].copy()

            icon30 = downscale_crop_to_30x30(crop)
            qa = C.check_edge_metrics(fn, icon30, "green")
            assert icon30.shape == (30, 30, 4), f"{fn} shape {icon30.shape} != (30, 30, 4)"
            assert qa["allSpill"] == 0.0 and qa["edgeSpill"] == 0.0 and qa["whiteEdgePx"] == 0, f"{fn} QA fail: {qa}"

            out_p = OUT_ICONS_DIR / fn
            Image.fromarray(icon30, "RGBA").save(out_p, "PNG", optimize=True)
            audit[fn] = {
                "size": [30, 30],
                "crop_master_wh": [int(crop.shape[1]), int(crop.shape[0])],
                "opaque_px_30x30": int(np.sum(icon30[:, :, 3] > 20)),
                "allSpill": qa["allSpill"],
                "edgeSpill": qa["edgeSpill"],
                "whiteEdgePx": qa["whiteEdgePx"],
            }

    assert len(audit) == 20
    (HERE / "maxi_tooltips_icons_audit.json").write_text(json.dumps(audit, indent=2), encoding="utf-8")
    print(json.dumps({"status": "ALL_20_ICONS_30X30_PASS", "master_archived": str(MASTER_PNG), "out_dir": str(OUT_ICONS_DIR), "count": len(audit)}, indent=2))


if __name__ == "__main__":
    main()
