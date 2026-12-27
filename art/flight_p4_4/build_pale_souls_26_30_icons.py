r"""
Pure-NumPy Slicer, Despiller & Archiver for Pale Sovereign Soul Medallion Icons #26–#30 + 2 Debuffs (#335)
(`mod_src/art/flight_p4_4/build_pale_souls_26_30_icons.py`).

Zero `PIL.ImageDraw` procedural drawing:
  1. Archives both approved Nano Banana master sheets as lossless PNGs in `mod_src/art/flight_p4_4/masters/`:
       - `master_pale_souls_26_28_sheet.png`:
           `pale_soul_wyvern_rider`, `pale_soul_gryphon`, `pale_soul_orc_shaman`, `pale_soul_totem_curse`
       - `master_pale_souls_29_30_sheet.png`:
           `pale_soul_sky_hunter`, `pale_soul_eagle`, `pale_soul_eagle_offbalance`
  2. Fits each medallion's exact sub-pixel outer bronze rim circle `(cx, cy, R)`, preserves 100% of
     interior emerald/venom/lightning paint (`r < R - 4.5`), despills & RGB-pre-diffuses the outer
     bronze bezel against `#00FF00` (`0.0` outer border green spill, `0` white/green halo), and
     area-integrates (`4x` supersampling) onto `56x56` RGBA matching `pale_soul_crusader_cleric.png`'s
     exact `[52x52]` (`bbox 2..53`) diameter & `(27.50, 27.50)` center.
  3. Generates paired Rec.601 `1.00` disabled `_sw.png` icons (`14` PNGs total) into both
     `mod_src/art/flight_p4_4/staged_nb/gfx/skills/` and `mod_src/integration/pale_sovereign/gfx/skills/`,
     and syncs `mod_src/art/flight_proof/full_repaint_manifest.json`.
"""

from __future__ import annotations

import json
import sys
from pathlib import Path
from typing import Dict, List, Sequence, Tuple

import numpy as np
from PIL import Image
from scipy import ndimage

ROOT = Path(r"D:\Battle Brothers V1.5.2.3")
sys.path.insert(0, str(ROOT / r"mod_src\art\cavalry_p3"))
sys.path.insert(0, str(ROOT / r"mod_src\art\flight_proof"))

import p3_core as C  # noqa: E402
import flight_nb_core as NB  # noqa: E402

HERE = Path(__file__).resolve().parent
MASTERS_DIR = HERE / "masters"
STAGED_SKILLS = HERE / "staged_nb/gfx/skills"
INTEG_SKILLS = ROOT / r"mod_src\integration\pale_sovereign\gfx\skills"
MANIFEST_JSON = ROOT / r"mod_src\art\flight_proof\full_repaint_manifest.json"
COORD_BRAIN = Path(r"C:\Users\61014\.gemini\antigravity\brain\d561c73e-4ff2-405e-8c7d-b0e7452b1a26")

SHEET_SPECS = [
    {
        "raw_src": COORD_BRAIN / "master_pale_souls_26_28_sheet_1798343539444.jpg",
        "master_png": "master_pale_souls_26_28_sheet.png",
        "icons": [
            "pale_soul_wyvern_rider",
            "pale_soul_gryphon",
            "pale_soul_orc_shaman",
            "pale_soul_totem_curse",
        ],
    },
    {
        "raw_src": COORD_BRAIN / "master_pale_souls_29_30_sheet_1798343620692.jpg",
        "master_png": "master_pale_souls_29_30_sheet.png",
        "icons": [
            "pale_soul_sky_hunter",
            "pale_soul_eagle",
            "pale_soul_eagle_offbalance",
        ],
    },
]


def ensure_masters_archived() -> None:
    MASTERS_DIR.mkdir(parents=True, exist_ok=True)
    for spec in SHEET_SPECS:
        dst = MASTERS_DIR / spec["master_png"]
        if not dst.is_file():
            src = spec["raw_src"]
            assert src.is_file(), f"Missing raw master source: {src}"
            Image.open(src).convert("RGB").save(dst, "PNG", optimize=True)


def detect_medallion_circles(rgb: np.ndarray, expected_count: int) -> List[Tuple[float, float, float]]:
    """Detect & least-squares fit `(cx, cy, R)` of each circular medallion left-to-right."""
    ge = rgb[:, :, 1] - np.maximum(rgb[:, :, 0], rgb[:, :, 2])
    discs = ndimage.binary_fill_holes(ge < 85.0)
    lbl, n_lbl = ndimage.label(discs)
    comps: List[Tuple[float, int]] = []
    for k in range(1, n_lbl + 1):
        area = int(np.sum(lbl == k))
        if area >= 4000:
            xs = np.where(lbl == k)[1]
            comps.append((float(xs.mean()), k))
    comps.sort(key=lambda t: t[0])
    assert len(comps) == expected_count, f"Expected {expected_count} medallions, found {len(comps)}"

    H, W = rgb.shape[:2]
    Y, X = np.mgrid[0:H, 0:W].astype(np.float64)
    fitted: List[Tuple[float, float, float]] = []
    for _, k in comps:
        m = lbl == k
        ys, xs = np.where(m)
        cx0 = float(xs.mean())
        cy0 = float(ys.mean())
        r0 = float(np.sqrt(len(xs) / np.pi))

        # Fit exact circle on the `#00FF00` -> dark bronze ink transition band (`22 <= ge <= 105`)
        dist0 = np.hypot(X - cx0, Y - cy0)
        rim_band = (np.abs(dist0 - r0) <= 8.0) & (ge >= 22.0) & (ge <= 105.0)
        ry, rx = np.where(rim_band)
        xf = rx.astype(np.float64)
        yf = ry.astype(np.float64)
        A = np.column_stack([2.0 * xf, 2.0 * yf, np.ones_like(xf)])
        b = xf * xf + yf * yf
        sol, _, _, _ = np.linalg.lstsq(A, b, rcond=None)
        cx_f, cy_f = float(sol[0]), float(sol[1])
        r_f = float(np.sqrt(max(1.0, sol[2] + cx_f * cx_f + cy_f * cy_f)))
        fitted.append((cx_f, cy_f, r_f))
    return fitted


def extract_one_medallion_56(rgb_sheet: np.ndarray, circle: Tuple[float, float, float], icon_name: str) -> Tuple[Image.Image, dict]:
    """
    Extract a `56x56` RGBA circular soul medallion centered at `(27.50, 27.50)` (`52x52` diameter,
    `bbox 2..53`) preserving 100% of interior green/teal artwork while eliminating 100% of outer
    `#00FF00` border chroma bleed.
    """
    cx_s, cy_s, r_s = circle
    H, W = rgb_sheet.shape[:2]
    pad = int(np.ceil(r_s + 14.0))
    x0, x1 = max(0, int(round(cx_s)) - pad), min(W, int(round(cx_s)) + pad)
    y0, y1 = max(0, int(round(cy_s)) - pad), min(H, int(round(cy_s)) + pad)

    sub = rgb_sheet[y0:y1, x0:x1].copy().astype(np.float32)
    sh, sw = sub.shape[:2]
    Ys, Xs = np.mgrid[0:sh, 0:sw].astype(np.float32)
    R_local = np.hypot((Xs + x0) - cx_s, (Ys + y0) - cy_s)

    # Interior (`R_local < r_s - 5.5`) is 100% untouched painted artwork (venom, runes, lightning);
    # Outer bronze bezel (`R_local >= r_s - 5.5`) is despilled & RGB-pre-diffused out from clean bronze!
    bezel_outer = R_local >= (r_s - 5.5)
    mx_rb = np.maximum(sub[:, :, 0], sub[:, :, 2])
    sub_desp = sub.copy()
    sub_desp[bezel_outer, 1] = np.minimum(sub_desp[bezel_outer, 1], mx_rb[bezel_outer])

    # Build temporary RGBA where pixels beyond `r_s - 1.6` (JPEG green-blended edge) are diffused from clean dark bronze rim
    a_clean = np.where(R_local <= (r_s - 1.6), 255.0, 0.0).astype(np.float32)
    rgba_tmp = np.concatenate([sub_desp, a_clean[:, :, None]], axis=2)
    diff = C.rgb_pre_diffuse(rgba_tmp, alpha_thresh=240, iterations=14)
    clean_rgb = np.where((R_local > (r_s - 1.6))[:, :, None], diff[:, :, :3], sub_desp)

    # 4x supersampled (`224 x 224`) area-integrated resampling onto `56 x 56` (`R_tgt = 25.48` -> bbox 2..53 = 52x52)
    SS = 4
    TW = TH = 56
    SW, SH = TW * SS, TH * SS
    r_tgt = 25.48
    # Pull 0.35 source px slightly inward so the outer dark-ink bronze rim sits right on the 52x52 circle boundary
    sc_s_per_56 = (r_s - 0.35) / r_tgt

    Yg, Xg = np.mgrid[0:SH, 0:SW].astype(np.float32)
    # Map supersampled pixel centers `(0..223)` -> `56x56` continuous coords where `56x56` pixel centers are `0..55`, center `27.5`
    x56 = (Xg + 0.5) / SS - 0.5
    y56 = (Yg + 0.5) / SS - 0.5
    dx56 = x56 - 27.5
    dy56 = y56 - 27.5
    r56_ss = np.hypot(dx56, dy56)

    xs_map = (cx_s - x0) + dx56 * sc_s_per_56
    ys_map = (cy_s - y0) + dy56 * sc_s_per_56

    rgb_ss = np.zeros((SH, SW, 3), dtype=np.float32)
    for ch in range(3):
        rgb_ss[:, :, ch] = np.clip(
            ndimage.map_coordinates(clean_rgb[:, :, ch], [ys_map, xs_map], order=3, mode="nearest"),
            0.0,
            255.0,
        )

    # Smooth 0.45-px sub-pixel feather at `r_tgt` + exact 4x4 premultiplied box integration
    a_ss = np.clip((r_tgt + 0.22 - r56_ss) / 0.44, 0.0, 1.0)
    pm_ss = rgb_ss * a_ss[:, :, None]

    pm_56 = pm_ss.reshape(TH, SS, TW, SS, 3).mean(axis=(1, 3))
    a_56 = a_ss.reshape(TH, SS, TW, SS).mean(axis=(1, 3)) * 255.0
    a_56 = np.where(a_56 < 4.0, 0.0, np.where(a_56 > 252.0, 255.0, a_56))

    out = np.zeros((TH, TW, 4), dtype=np.float32)
    nz = a_56 > 0.0
    out[nz, :3] = np.clip(pm_56[nz] / (a_56[nz, None] / 255.0), 0.0, 255.0)
    out[:, :, 3] = a_56

    # Enforce zero green spill & anti-halo dark rim ONLY on outer ring (`r56 >= 23.0`) so interior green paint stays 100% vivid!
    Y56, X56 = np.mgrid[0:TH, 0:TW].astype(np.float32)
    R56 = np.hypot(X56 - 27.5, Y56 - 27.5)
    outer_ring = (R56 >= 23.0) & (out[:, :, 3] > 0.0)
    out[outer_ring, 1] = np.minimum(out[outer_ring, 1], np.maximum(out[outer_ring, 0], out[outer_ring, 2]))
    semi_edge = (out[:, :, 3] > 0.0) & (out[:, :, 3] < 225.0)
    if np.any(semi_edge):
        luma = 0.299 * out[:, :, 0] + 0.587 * out[:, :, 1] + 0.114 * out[:, :, 2]
        kl = np.where(semi_edge & (luma > 135.0), 135.0 / np.maximum(luma, 1.0), 1.0)
        out[:, :, :3] *= kl[:, :, None]

    # Pre-diffuse RGB into transparent background pixels
    diff56 = C.rgb_pre_diffuse(out, alpha_thresh=210, iterations=8)
    out[out[:, :, 3] == 0.0, :3] = diff56[out[:, :, 3] == 0.0, :3]

    u8 = np.clip(np.round(out), 0, 255).astype(np.uint8)
    ys_b, xs_b = np.where(u8[:, :, 3] > 10)
    bbox10 = (int(xs_b.min()), int(xs_b.max()), int(ys_b.min()), int(ys_b.max()))
    assert bbox10 == (2, 53, 2, 53), f"{icon_name} bbox10 {bbox10} != (2, 53, 2, 53) (52x52)!"

    # Verify 0.0 green spill on outer bezel (`R56 >= 23.0`) and 0 white-edge halo pixels
    uf = u8.astype(np.float32)
    outer_ge = np.maximum(0.0, uf[:, :, 1] - np.maximum(uf[:, :, 0], uf[:, :, 2]))
    outer_spill = float(np.max(outer_ge[R56 >= 23.0]))
    edge_qa = C.check_edge_metrics(icon_name, u8, "green")
    assert outer_spill == 0.0 and edge_qa["edgeSpill"] == 0.0 and edge_qa["whiteEdgePx"] == 0, (
        f"{icon_name} edge QA fail: outer_spill={outer_spill}, qa={edge_qa}"
    )

    metrics = {
        "circle_src": [round(cx_s, 2), round(cy_s, 2), round(r_s, 2)],
        "bbox10": list(bbox10),
        "diameter_px": [bbox10[1] - bbox10[0] + 1, bbox10[3] - bbox10[2] + 1],
        "outer_rim_spill": outer_spill,
        "edge_spill": edge_qa["edgeSpill"],
        "white_edge_px": edge_qa["whiteEdgePx"],
    }
    return Image.fromarray(u8, "RGBA"), metrics


def sync_manifest_skill_icons(new_rels: Sequence[str]) -> int:
    data = json.loads(MANIFEST_JSON.read_text(encoding="utf-8"))
    sk_list = list(data["inventory"]["skill_and_status_icons"])
    for rel in new_rels:
        if rel not in sk_list:
            sk_list.append(rel)
    sk_list.sort()
    data["inventory"]["skill_and_status_icons"] = sk_list
    MANIFEST_JSON.write_text(json.dumps(data, ensure_ascii=False, indent=2), encoding="utf-8")
    return len(sk_list)


def main() -> None:
    ensure_masters_archived()
    STAGED_SKILLS.mkdir(parents=True, exist_ok=True)
    INTEG_SKILLS.mkdir(parents=True, exist_ok=True)

    written_rels: List[str] = []
    audit: Dict[str, dict] = {}

    for spec in SHEET_SPECS:
        mp = MASTERS_DIR / spec["master_png"]
        rgb = np.asarray(Image.open(mp).convert("RGB"), dtype=np.float32)
        circles = detect_medallion_circles(rgb, len(spec["icons"]))
        for ic_name, circ in zip(spec["icons"], circles):
            im_col, met = extract_one_medallion_56(rgb, circ, ic_name)
            im_sw = NB.make_rec601_disabled_sw_icon(im_col)

            for dst_dir in (STAGED_SKILLS, INTEG_SKILLS):
                im_col.save(dst_dir / f"{ic_name}.png", "PNG", optimize=True)
                im_sw.save(dst_dir / f"{ic_name}_sw.png", "PNG", optimize=True)

            written_rels.append(f"gfx/skills/{ic_name}.png")
            written_rels.append(f"gfx/skills/{ic_name}_sw.png")
            audit[ic_name] = met

    total_manifest_skills = sync_manifest_skill_icons(written_rels)
    summary = {
        "status": "PALE_SOULS_26_30_ICONS_ALL_14_PASS",
        "archived_masters": [s["master_png"] for s in SHEET_SPECS],
        "icons_written": len(written_rels),
        "manifest_skill_icons_total": total_manifest_skills,
        "metrics": audit,
    }
    (HERE / "pale_souls_26_30_audit.json").write_text(json.dumps(summary, indent=2), encoding="utf-8")
    print(json.dumps(summary, indent=2))


if __name__ == "__main__":
    main()
