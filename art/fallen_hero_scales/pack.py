"""Pack the 3 Fallen Hero Named scale armor variants from archived image-generator masters.

Generates:
  - gfx/ui/items/pale/fh_scale_{key}_{70,140}.png
  - brushes/pale_fallen_hero_scales.brush + gfx/pale_fallen_hero_scales.png
    containing bust_fh_scale_{key}, _damaged, and _dead
  - dist/fallen_hero_scales_preview.png (visual QA sheet on grass & vanilla head reference)

No armor pixels are synthesized by PIL.ImageDraw; only deterministic chroma-key extraction,
3px magenta despill, alpha-masked wear darkening for _damaged, and corpse rest-pose transform.
"""
from __future__ import annotations

import hashlib
import json
from pathlib import Path
import struct
import sys
import zipfile
import io

import numpy as np
from PIL import Image, ImageEnhance, ImageOps
from scipy import ndimage as ndi

ROOT = Path(__file__).resolve().parent
MOD_SRC = ROOT.parents[1]
OUT = MOD_SRC / "integration" / "pale_sovereign"
GAME = MOD_SRC.parent
MASTERS = ROOT / "masters"

sys.path.insert(0, str(MOD_SRC / "art" / "flight_proof"))
sys.path.insert(0, str(MOD_SRC / "art" / "cavalry_p3"))
import flight_nb_core as B  # noqa: E402
from p3_core import sdbm64  # noqa: E402

VARIANTS = {
    "buried_king": ("buried_king_icon_sample.jpg", "buried_king_bust_sample.jpg"),
    "black_thread": ("black_thread_icon.jpg", "black_thread_bust.jpg"),
    "fallen_realm": ("fallen_realm_icon.jpg", "fallen_realm_bust.jpg"),
}
RESIZE = Image.Resampling.LANCZOS


def extract_magenta(path: Path) -> Image.Image:
    """Chroma-key flat #FF00FF background using border-connected flood fill + 3px despill."""
    im = Image.open(path).convert("RGB")
    arr = np.asarray(im, dtype=np.float32)
    r, g, b = arr[..., 0], arr[..., 1], arr[..., 2]

    # Sample actual border median color in case JPEG slightly drifted from pure (255, 0, 255).
    border = np.concatenate([arr[:6].reshape(-1, 3), arr[-6:].reshape(-1, 3),
                             arr[:, :6].reshape(-1, 3), arr[:, -6:].reshape(-1, 3)], axis=0)
    key = np.median(border, axis=0)
    dist = np.sqrt(np.sum((arr - key) ** 2, axis=2))

    # Candidate background: close to magenta key OR strongly magenta-dominated (R,B high, G very low).
    magenta_dom = np.minimum(r, b) - g
    bg_cand = (dist < 105.0) | ((magenta_dom > 85.0) & (g < 120.0))

    # Border-connected flood fill protects interior armor colors completely,
    # while bright pure chroma-key magenta trapped inside chainmail loop holes is also cleared.
    lbl, _ = ndi.label(bg_cand)
    edge_labels = set(np.unique(np.concatenate([lbl[0], lbl[-1], lbl[:, 0], lbl[:, -1]])))
    edge_labels.discard(0)
    interior_key = (magenta_dom > 90.0) & (g < 115.0) & (r > 150.0) & (b > 150.0)
    bg_mask = np.isin(lbl, list(edge_labels)) | interior_key

    # Soft feather 1.5px around exterior boundary and 3px magenta despill on remaining fringe pixels.
    alpha = np.where(bg_mask, 0.0, 255.0)
    dist_from_bg = ndi.distance_transform_edt(~bg_mask)
    fringe = (~bg_mask) & (dist_from_bg <= 3.5)

    # Despill: suppress excess R+B magenta cast on edge pixels (clamp to max(g + small margin) where magenta_dom > 0).
    out_rgb = arr.copy()
    if np.any(fringe):
        strength = np.clip((3.5 - dist_from_bg[fringe]) / 3.5, 0.0, 1.0)
        m_dom = np.maximum(0.0, np.minimum(r[fringe], b[fringe]) - g[fringe])
        # If pixel is strongly magenta inside thin JPEG anti-alias edge, fade its alpha too.
        fade = np.clip(1.0 - (m_dom / 110.0) * strength, 0.0, 1.0)
        alpha[fringe] *= fade
        # Despill excess red & blue toward neutral luminance.
        neutral = (r[fringe] + b[fringe]) * 0.25 + g[fringe] * 0.5
        cut = np.minimum(m_dom, 180.0) * (0.65 + 0.35 * strength)
        cap_val = np.maximum(g[fringe] + 18.0, neutral)
        out_rgb[fringe, 0] = np.where(m_dom > 12.0, np.minimum(r[fringe], np.maximum(cap_val, r[fringe] - cut)), r[fringe])
        out_rgb[fringe, 2] = np.where(m_dom > 12.0, np.minimum(b[fringe], np.maximum(cap_val, b[fringe] - cut)), b[fringe])

    # Remove tiny detached JPEG speckles (< 200 px).
    solid = alpha > 40.0
    sl, _ = ndi.label(solid)
    sizes = np.bincount(sl.ravel())
    keep = sizes >= 200
    keep[0] = False
    clean = np.where(keep[sl], alpha, 0.0)

    rgba = np.dstack([np.clip(out_rgb, 0, 255), np.clip(clean, 0, 255)]).astype(np.uint8)
    result = Image.fromarray(rgba, mode="RGBA")
    bbox = result.getbbox()
    if bbox is None:
        raise ValueError(f"Empty cutout from {path}")
    return result.crop(bbox)


def fit_on_canvas(im: Image.Image, wh: tuple[int, int], max_box: tuple[int, int], top_y: int | None = None) -> Image.Image:
    w, h = wh
    mw, mh = max_box
    k = min(mw / im.width, mh / im.height)
    nw, nh = max(1, round(im.width * k)), max(1, round(im.height * k))
    scaled = im.convert("RGBa").resize((nw, nh), RESIZE).convert("RGBA")
    canvas = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    px = (w - nw) // 2
    py = top_y if top_y is not None else (h - nh) // 2
    canvas.alpha_composite(scaled, (px, py))
    return canvas


def make_damaged(bust: Image.Image) -> Image.Image:
    """Deterministic battle-wear variant: weathered darkening, desaturated scuffs & notched lower fringe."""
    arr = np.asarray(bust, dtype=np.float32).copy()
    h, w = arr.shape[:2]
    rng = np.random.default_rng(42)

    # Slight overall grime/desaturation & darkening.
    lum = 0.299 * arr[..., 0] + 0.587 * arr[..., 1] + 0.114 * arr[..., 2]
    arr[..., 0] = (arr[..., 0] * 0.72 + lum * 0.16) * 0.88
    arr[..., 1] = (arr[..., 1] * 0.72 + lum * 0.16) * 0.86
    arr[..., 2] = (arr[..., 2] * 0.72 + lum * 0.16) * 0.84

    # Deterministic diagonal scrape bands across torso + small chipped lower notches.
    yy, xx = np.mgrid[:h, :w]
    d1 = np.abs((yy - h * 0.45) - 0.55 * (xx - w * 0.48))
    d2 = np.abs((yy - h * 0.58) + 0.35 * (xx - w * 0.55))
    mask = arr[..., 3] > 80
    scrape = mask & (((d1 < 1.3) & (xx > w * 0.32) & (xx < w * 0.66)) | ((d2 < 1.0) & (xx > w * 0.38) & (xx < w * 0.68)))
    arr[scrape, :3] *= 0.42

    # Tiny asymmetric battle dents along bottom hem only (never touch collar neckline!).
    bottom_zone = yy > h * 0.72
    noise = ndi.gaussian_filter(rng.random((h, w)), sigma=1.6)
    notch = mask & bottom_zone & (noise > 0.69) & (ndi.binary_erosion(mask, iterations=3) == False)
    arr[notch, 3] = 0.0

    # Slight dried rust-brown patina in bottom 30%.
    low_grad = np.clip((yy - h * 0.55) / (h * 0.45), 0.0, 1.0)[..., None]
    arr[..., 0] += low_grad[..., 0] * 8.0 * mask
    arr[..., 1] -= low_grad[..., 0] * 6.0 * mask
    arr[..., 2] -= low_grad[..., 0] * 10.0 * mask

    return Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8), mode="RGBA")


def make_corpse(bust: Image.Image) -> Image.Image:
    """Create matching _dead rest-pose sprite matching vanilla bust_body_01_dead (~104x86 inside 131x125)."""
    tilted = bust.rotate(-72, resample=Image.Resampling.BICUBIC, expand=True)
    # Scale directly to fill ~106x86 inside the 131x125 corpse canvas.
    k = min(106.0 / tilted.width, 86.0 / tilted.height)
    nw, nh = max(1, round(tilted.width * k)), max(1, round(tilted.height * k))
    flat = tilted.convert("RGBa").resize((nw, nh), RESIZE).convert("RGBA")

    arr = np.asarray(flat, dtype=np.float32)
    lum = 0.299 * arr[..., 0] + 0.587 * arr[..., 1] + 0.114 * arr[..., 2]
    arr[..., 0] = arr[..., 0] * 0.62 + lum * 0.20 + 4.0
    arr[..., 1] = arr[..., 1] * 0.62 + lum * 0.20
    arr[..., 2] = arr[..., 2] * 0.58 + lum * 0.18 - 4.0
    arr[..., :3] *= 0.82
    return Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8), mode="RGBA")


def sprite_entry(im: Image.Image, xy_origin: tuple[int, int], canvas: tuple[int, int], oy_m: int = 0) -> dict:
    box = im.getbbox()
    if box is None:
        raise ValueError("Blank sprite")
    l, t, r, b = box
    x, y = xy_origin
    return {
        "rgba": np.asarray(im.crop(box), dtype=np.uint8),
        "xy": (x + l, x + r, y - b, y - t),
        "canvas": canvas,
        "is_decal": False,
        "oy_m": oy_m,
    }


def main():
    icon_dir = OUT / "gfx" / "ui" / "items" / "pale"
    icon_dir.mkdir(parents=True, exist_ok=True)

    sprites = {}
    records = {}
    preview_rows = []

    for key, (icon_file, bust_file) in VARIANTS.items():
        ip = MASTERS / icon_file
        bp = MASTERS / bust_file
        records[key] = {
            "icon": hashlib.sha256(ip.read_bytes()).hexdigest(),
            "bust": hashlib.sha256(bp.read_bytes()).hexdigest(),
        }

        icon_cut = extract_magenta(ip)
        icon_70 = fit_on_canvas(icon_cut, (70, 70), (60, 56))
        icon_140 = fit_on_canvas(icon_cut, (70, 140), (60, 62))
        icon_70.save(icon_dir / f"fh_scale_{key}_70.png", optimize=True)
        icon_140.save(icon_dir / f"fh_scale_{key}_140.png", optimize=True)

        bust_cut = extract_magenta(bp)
        # Match vanilla bust_body_01 / bust_pc_paladin_plate: canvas (104, 142), aTop = +14, bottom ≈ -62.
        # In xy_origin = (-52, 71): top row t -> y = 71 - t. So t = 57 puts aTop = +14!
        bust_fit = fit_on_canvas(bust_cut, (104, 142), (90, 76), top_y=57)
        bust_dmg = make_damaged(bust_fit)
        bust_dead = fit_on_canvas(make_corpse(bust_cut), (131, 125), (112, 92))

        sprites[f"bust_fh_scale_{key}"] = sprite_entry(bust_fit, (-52, 71), (104, 142), 0)
        sprites[f"bust_fh_scale_{key}_damaged"] = sprite_entry(bust_dmg, (-52, 71), (104, 142), 0)
        sprites[f"bust_fh_scale_{key}_dead"] = sprite_entry(bust_dead, (-65, 62), (131, 125), 0)

        preview_rows.append((key, icon_70, bust_fit, bust_dmg, bust_dead))

    info = B.write_packed_brush_and_png(
        sprites,
        OUT,
        "pale_fallen_hero_scales.brush",
        "gfx/pale_fallen_hero_scales.png",
    )
    print("Packed:", info)

    # Verify exact aTop & bounds.
    _, _, tbl = B.C.parse_brush_verify((OUT / "brushes" / "pale_fallen_hero_scales.brush").read_bytes(), check_uv_overlap=True)
    for k in sorted(tbl):
        print(f"  {k}: canvas=({tbl[k]['sw']},{tbl[k]['sh']}) xy={tbl[k]['xy']}")

    # Save visual QA sheet comparing against vanilla human head on grass-olive backdrop.
    head = None
    try:
        with zipfile.ZipFile(GAME / "data" / "data_001.dat") as z:
            _, _, vtbl = B.C.parse_brush_verify(z.read("brushes/entity_0.brush"), check_uv_overlap=False)
            vatlas = Image.open(io.BytesIO(z.read("gfx/entity_0.png"))).convert("RGBA")
            if "bust_head_01" in vtbl:
                e = vtbl["bust_head_01"]
                uv = e["uv"]
                w, h = vatlas.size
                head = (vatlas.crop((round(uv[0] * w), round(uv[2] * h), round(uv[1] * w), round(uv[3] * h))).transpose(Image.FLIP_TOP_BOTTOM), e["xy"])
    except Exception as exc:
        print("Head ref unavailable:", exc)

    sheet = Image.new("RGBA", (620, len(preview_rows) * 180 + 20), (88, 96, 70, 255))
    for r_idx, (key, i70, b_fit, b_dmg, b_dead) in enumerate(preview_rows):
        y0 = 10 + r_idx * 180
        # 1. icon 70x70
        sheet.alpha_composite(i70, (25, y0 + 50))
        # 2. intact bust + head alignment
        cx, cy = 185, y0 + 95
        b_e = tbl[f"bust_fh_scale_{key}"]
        sheet.alpha_composite(b_fit, (cx - 52, cy - 71))
        if head is not None:
            hp, hxy = head
            sheet.alpha_composite(hp, (round(cx + hxy[0]), round(cy - hxy[3])))
        # 3. damaged bust + head alignment
        cx2 = 345
        sheet.alpha_composite(b_dmg, (cx2 - 52, cy - 71))
        if head is not None:
            hp, hxy = head
            sheet.alpha_composite(hp, (round(cx2 + hxy[0]), round(cy - hxy[3])))
        # 4. dead corpse layer (aligned with vanilla bust_body_01_dead ~106x86 inside 131x125)
        sheet.alpha_composite(b_dead, (465, y0 + 30))

    qa_path = MOD_SRC / "dist" / "fallen_hero_scales_preview.png"
    qa_path.parent.mkdir(parents=True, exist_ok=True)
    sheet.convert("RGB").save(qa_path)
    print("QA preview:", qa_path)

    (ROOT / "assets.json").write_text(json.dumps({"masters": records, "atlas": info}, indent=2) + "\n", encoding="utf8")


if __name__ == "__main__":
    main()
