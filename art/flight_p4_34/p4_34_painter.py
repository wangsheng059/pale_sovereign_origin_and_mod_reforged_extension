"""
Core painterly gouache renderer, specialized P4-3/P4-4 material shaders
(obsidian, frost/grave feathers, nether-iron, volcanic magma scales),
pedestal arc fitter, quantitative gate auditor, and .brush v17 binary packer
for Battle Brothers Flight System Phase P4-3 & P4-4.

All outputs stay strictly inside mod_src/art/flight_p4_34/ unless --install is passed.
"""

from __future__ import annotations

import math
import struct
import sys
from pathlib import Path
from typing import Dict, List, Optional, Sequence, Tuple

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageOps

ROOT = Path(r"d:\Battle Brothers V1.5.2.3")
sys.path.insert(0, str(ROOT / r"mod_src\art\flight_p3"))
sys.path.insert(0, str(ROOT / r"mod_src\art\cavalry_p3"))
sys.path.insert(0, str(ROOT / r"mod_src\art\cavalry_p3_icons"))

import p3_core as C  # noqa: E402
import p3_painter as P3  # noqa: E402

INK_DARK = P3.INK_DARK
INK_BONE = P3.INK_BONE
INK_OBSIDIAN = (18, 18, 22)

# Re-export verified core utilities from P3 painter
read_brush_any = P3.read_brush_any
load_vanilla_sprite = P3.load_vanilla_sprite
smooth_noise = P3.smooth_noise
fbm_noise = P3.fbm_noise
reptilian_scale_field = P3.reptilian_scale_field
alpha_over = P3.alpha_over
downsample_clean_1x = P3.downsample_clean_1x
catmull_rom_chain = P3.catmull_rom_chain
draw_tapered_limb = P3.draw_tapered_limb
apply_pedestal_arc_clip = P3.apply_pedestal_arc_clip
carve_wing_injury_damage = P3.carve_wing_injury_damage
trim_sprite_to_entry = P3.trim_sprite_to_entry
make_sw_grayscale_icon = P3.make_sw_grayscale_icon
verify_brush_strict = P3.verify_brush_strict
audit_rgba_quality = P3.audit_rgba_quality
compute_mask_iou = P3.compute_mask_iou
audit_pedestal_fit = P3.audit_pedestal_fit


def feather_barb_field(h: int, w: int, pitch: float = 6.2, seed: int = 311) -> np.ndarray:
    """Layered directional feather plumage relief in [-1, 1] for frost ravens, crows, and cloaks."""
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    wx = xx + smooth_noise(h, w, 16, seed) * 2.4
    wy = yy + smooth_noise(h, w, 16, seed + 19) * 2.0
    vane = np.sin((wx * 0.65 + wy * 0.35) / max(1.5, pitch * 0.32) * math.pi)
    tier = ((wy / pitch) % 1.0) - 0.5
    barbs = smooth_noise(h, w, 3, seed + 47) * 0.22
    return np.clip(vane * 0.42 - tier * 0.48 + barbs, -1.0, 1.0)


def obsidian_facet_field(h: int, w: int, seed: int = 419) -> np.ndarray:
    """Chiseled Black Pyramid obsidian masonry facets & weathered tomb cracks in [-1, 1]."""
    n_coarse = smooth_noise(h, w, 18, seed)
    n_mid = smooth_noise(h, w, 9, seed + 23)
    # Quantize planes slightly to evoke carved stone facets
    planes = np.round((0.65 * n_coarse + 0.35 * n_mid) * 4.5) / 4.5
    chisel = -np.exp(-((smooth_noise(h, w, 7, seed + 71)) ** 2) / 0.006) * 0.62
    grit = smooth_noise(h, w, 3, seed + 97) * 0.14
    return np.clip(planes * 0.72 + chisel + grit, -1.0, 1.0)


def shade_gouache_p434(
    mask_u8: np.ndarray,
    base_rgb: Tuple[int, int, int],
    shadow_rgb: Optional[Tuple[int, int, int]] = None,
    highlight_rgb: Optional[Tuple[int, int, int]] = None,
    material: str = "hide",
    seed: int = 1,
    ink_outline: bool = True,
    ink_rgb: Tuple[int, int, int] = INK_DARK,
    outline_px: int = 2,
    light_bias: Tuple[float, float] = (-0.55, -0.72),
    pattern_fn=None,
    fissure_rgb: Optional[Tuple[int, int, int]] = None,
) -> np.ndarray:
    """
    Extended Battle Brothers gouache shader supporting P3 materials plus:
      - 'feathers': layered overlapping avian plumage
      - 'obsidian': faceted chiseled dark stone with crisp plane bevels
      - 'nether_iron': dark forged nether-iron with optional inner soul-seam glow
      - 'magma_scales': volcanic dragon scales with sub-surface ember fissures
    """
    if material in ("scales", "small_scales", "bone", "membrane", "iron", "fur", "hide") and fissure_rgb is None:
        return P3.shade_gouache_layer(
            mask_u8,
            base_rgb=base_rgb,
            shadow_rgb=shadow_rgb,
            highlight_rgb=highlight_rgb,
            material=material,
            seed=seed,
            ink_outline=ink_outline,
            ink_rgb=ink_rgb,
            outline_px=outline_px,
            light_bias=light_bias,
            pattern_fn=pattern_fn,
        )

    h, w = mask_u8.shape
    if not np.any(mask_u8 > 8):
        return np.zeros((h, w, 4), dtype=np.uint8)

    base = np.array(base_rgb, dtype=np.float32)
    shad = np.array(shadow_rgb, dtype=np.float32) if shadow_rgb is not None else np.clip(base * 0.50 - 6.0, 8.0, 255.0)
    high = np.array(highlight_rgb, dtype=np.float32) if highlight_rgb is not None else np.clip(base * 1.32 + 16.0, 0.0, 238.0)

    m_pil = Image.fromarray(mask_u8, mode="L")
    blur_wide = np.asarray(m_pil.filter(ImageFilter.GaussianBlur(radius=max(2.5, min(h, w) * 0.045))), dtype=np.float32) / 255.0
    blur_mid = np.asarray(m_pil.filter(ImageFilter.GaussianBlur(radius=3.0)), dtype=np.float32) / 255.0

    gy, gx = np.gradient(blur_wide)
    gnorm = np.sqrt(gx * gx + gy * gy + 0.0025)
    nx = -gx / gnorm
    ny = -gy / gnorm
    nz = np.clip(blur_wide * 1.25, 0.15, 1.0)

    lx, ly = light_bias
    lz = 0.52
    ll = math.sqrt(lx * lx + ly * ly + lz * lz)
    ndotl = nx * (lx / ll) + ny * (ly / ll) + nz * (lz / ll)

    ys, xs = np.where(mask_u8 > 16)
    y0, y1 = int(ys.min()), int(ys.max()) + 1
    x0, x1 = int(xs.min()), int(xs.max()) + 1
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    ux = np.clip((xx - x0) / max(1.0, float(x1 - x0)), 0.0, 1.0)
    uy = np.clip((yy - y0) / max(1.0, float(y1 - y0)), 0.0, 1.0)
    global_lit = (1.0 - ux) * 0.35 + (1.0 - uy) * 0.65 - 0.48

    if material == "feathers":
        tex = feather_barb_field(h, w, pitch=6.5, seed=seed) * 0.27 + fbm_noise(h, w, 14, seed + 11) * 0.12
    elif material == "obsidian":
        tex = obsidian_facet_field(h, w, seed=seed) * 0.34
    elif material == "nether_iron":
        pits = np.minimum(0.0, smooth_noise(h, w, 3, seed + 31)) * 0.30
        facets = obsidian_facet_field(h, w, seed=seed + 13) * 0.22
        tex = facets + pits
    elif material == "magma_scales":
        tex = reptilian_scale_field(h, w, pitch=8.4, seed=seed) * 0.30 + fbm_noise(h, w, 15, seed + 9) * 0.12
    else:
        tex = fbm_noise(h, w, 13, seed) * 0.20

    lit = np.clip(0.50 + ndotl * 0.44 + global_lit * 0.34 + tex, 0.0, 1.0)
    ao = np.clip(0.68 + 0.32 * blur_mid, 0.65, 1.0)

    low_t = np.clip(lit * 2.0, 0.0, 1.0)[:, :, None]
    hi_t = np.clip((lit - 0.5) * 2.0, 0.0, 1.0)[:, :, None]
    rgb_low = shad[None, None, :] * (1.0 - low_t) + base[None, None, :] * low_t
    rgb_hi = base[None, None, :] * (1.0 - hi_t) + high[None, None, :] * hi_t
    rgb = np.where(lit[:, :, None] < 0.5, rgb_low, rgb_hi)

    if pattern_fn is not None:
        rgb = pattern_fn(rgb, ux, uy, mask_u8 > 16, seed)

    # Crisp stone/nether-iron bevel highlights
    if material in ("obsidian", "nether_iron", "magma_scales"):
        spec = 26.0 if material == "obsidian" else (22.0 if material == "nether_iron" else 14.0)
        rim_mask = np.clip((lit - 0.72) / 0.28, 0.0, 1.0) * np.clip(blur_mid * 1.4, 0.0, 1.0)
        rgb += rim_mask[:, :, None] * spec

    rgb *= ao[:, :, None]

    # Sub-surface ember or soul-fire fissures strictly inside interior crevices (capped at torch brightness, 0 neon spill!)
    if fissure_rgb is not None:
        f_vein = np.abs(smooth_noise(h, w, 7, seed + 601))
        crevice = (f_vein < 0.075) & (blur_mid > 0.52)
        if np.any(crevice):
            strength = np.clip((0.075 - f_vein[crevice]) / 0.075, 0.0, 1.0)[:, None] * 0.78
            fc = np.array(fissure_rgb, dtype=np.float32)[None, :]
            rgb[crevice] = rgb[crevice] * (1.0 - strength) + fc * strength

    alpha = mask_u8.astype(np.float32)
    if ink_outline and outline_px > 0:
        eroded = np.asarray(m_pil.filter(ImageFilter.MinFilter(size=outline_px * 2 + 1)), dtype=np.float32)
        edge_band = np.clip((alpha - eroded) / 220.0, 0.0, 1.0)
        shadow_weight = np.clip(0.76 + 0.34 * (ux * 0.5 + uy * 0.5), 0.72, 1.0)
        ink_t = np.clip(edge_band * shadow_weight, 0.0, 1.0)[:, :, None]
        ink_arr = np.array(ink_rgb, dtype=np.float32)[None, None, :]
        rgb = rgb * (1.0 - ink_t) + ink_arr * ink_t

    out = np.zeros((h, w, 4), dtype=np.uint8)
    out[:, :, :3] = np.clip(np.round(rgb), 0, 255).astype(np.uint8)
    out[:, :, 3] = np.clip(np.round(alpha), 0, 255).astype(np.uint8)
    return out


def carve_stone_wing_snap(
    rgba_1x: np.ndarray,
    airborne: bool = False,
    seed: int = 88,
) -> np.ndarray:
    """
    Carve a clean angular snapped-obsidian wing fracture on Gargoyle (`_wingdmg` / `_air_wingdmg` per §8.1.4 C:
    '翼伤是断一截石翼'), scanning actual right-wing opaque rows and snapping off an entire outer stone wing slab.
    """
    out = rgba_1x.copy()
    h, w, _ = out.shape
    a = out[:, :, 3]
    ys, xs = np.where(a > 110)
    if len(ys) < 40:
        return out

    y_min, y_max = int(ys.min()), int(ys.max())
    x_min, x_max = int(xs.min()), int(xs.max())
    span_h = max(14, y_max - y_min)
    span_w = max(14, x_max - x_min)

    # Locate the row where the right stone wing reaches widest extent
    wing_rows = [ry for ry in range(y_min, y_min + int(span_h * 0.78)) if np.any(a[ry, :] > 110)]
    if not wing_rows:
        return out
    r_max_per_row = [(ry, int(np.where(a[ry, :] > 110)[0].max())) for ry in wing_rows]
    peak_ry, peak_rx = max(r_max_per_row, key=lambda t: t[1])

    cut_mask = Image.new("L", (w, h), 0)
    cd = ImageDraw.Draw(cut_mask)

    # Snap off the entire outer 34% of the right stone wing along a jagged chiseled fracture plane
    rx_cut = int(round(peak_rx - span_w * (0.28 if airborne else 0.25)))
    ry_top = max(0, peak_ry - int(span_h * 0.32))
    ry_bot = min(h - 1, peak_ry + int(span_h * 0.26))
    zig = [
        (rx_cut - 2, ry_top),
        (rx_cut + 4, ry_top + int((ry_bot - ry_top) * 0.28)),
        (rx_cut - 3, ry_top + int((ry_bot - ry_top) * 0.56)),
        (peak_rx + 4, ry_bot),
        (peak_rx + 4, ry_top),
    ]
    cd.polygon(zig, fill=255)

    if airborne and span_w > 50:
        lx_cut = int(round(x_min + span_w * 0.20))
        cd.polygon([
            (x_min - 2, y_min - 2),
            (lx_cut, y_min - 2),
            (lx_cut - 4, y_min + int(span_h * 0.34)),
            (x_min - 2, y_min + int(span_h * 0.44)),
        ], fill=255)

    cut_np = np.asarray(cut_mask, dtype=np.uint8)
    rim_dil = np.asarray(cut_mask.filter(ImageFilter.MaxFilter(size=3)), dtype=np.uint8)
    rim = (rim_dil > 80) & (cut_np == 0) & (out[:, :, 3] > 60)

    out[cut_np > 128, 3] = 0
    # Fresh fractured obsidian inner stone edge (cool ash-slate bevel + dark ink)
    fracture_rgb = (68, 72, 78)
    for c in range(3):
        out[rim, c] = np.clip(np.round(out[rim, c] * 0.45 + fracture_rgb[c] * 0.55), 0, 255).astype(np.uint8)

    out_f = out.astype(np.float32)
    diff = C.rgb_pre_diffuse(out_f, alpha_thresh=160, iterations=6)
    out_f[out_f[:, :, 3] == 0, :3] = diff[out_f[:, :, 3] == 0, :3]
    return np.clip(np.round(out_f), 0, 255).astype(np.uint8)


def render_icon_70x70_from_bust(rgba_1x: np.ndarray, badge_kind: str = "none") -> Image.Image:
    """
    Fit a 1x creature/mount/barding bust cleanly into a 70x70 transparent inventory icon.
    badge_kind: 'none' | 'tamed' (rawhide ring) | 'soulbound' (pale cyan rune ring)
    """
    ys, xs = np.where(rgba_1x[:, :, 3] > 16)
    crop = rgba_1x[max(0, int(ys.min()) - 1) : int(ys.max()) + 2, max(0, int(xs.min()) - 1) : int(xs.max()) + 2]
    ch, cw, _ = crop.shape
    scale = min(64.0 / max(1, cw), 62.0 / max(1, ch))
    tw, th = max(4, int(round(cw * scale))), max(4, int(round(ch * scale)))
    sm = downsample_clean_1x(crop, (tw, th))

    out = Image.new("RGBA", (70, 70), (0, 0, 0, 0))
    out.paste(Image.fromarray(sm, mode="RGBA"), ((70 - tw) // 2, (70 - th) // 2 + 1))

    if badge_kind == "tamed":
        bd = ImageDraw.Draw(out)
        bd.ellipse([50, 50, 65, 65], fill=(64, 46, 30, 235), outline=(28, 20, 14, 255), width=2)
        bd.ellipse([54, 54, 61, 61], outline=(178, 152, 98, 245), width=2)
    elif badge_kind == "soulbound":
        bd = ImageDraw.Draw(out)
        bd.ellipse([50, 50, 65, 65], fill=(28, 36, 42, 238), outline=(20, 18, 16, 255), width=2)
        bd.ellipse([53, 53, 62, 62], outline=(98, 198, 212, 235), width=2)
    return out


def fit_inventory_icon(rgba_1x: np.ndarray, target_wh: Tuple[int, int], pad: int = 5) -> Image.Image:
    """Fit an equipment sprite cleanly into (70, 70) or (70, 140) transparent UI icon."""
    tw, th = target_wh
    ys, xs = np.where(rgba_1x[:, :, 3] > 14)
    crop = rgba_1x[int(ys.min()) : int(ys.max()) + 1, int(xs.min()) : int(xs.max()) + 1]
    ch, cw, _ = crop.shape
    scale = min((tw - pad * 2) / max(1.0, float(cw)), (th - pad * 2) / max(1.0, float(ch)))
    nw, nh = max(4, int(round(cw * scale))), max(4, int(round(ch * scale)))
    sm = downsample_clean_1x(crop, (nw, nh))
    out = Image.new("RGBA", (tw, th), (0, 0, 0, 0))
    out.paste(Image.fromarray(sm, mode="RGBA"), ((tw - nw) // 2, (th - nh) // 2))
    return out


def pack_brush_v17(
    entries: Sequence[dict],
    brush_out_path: Path,
    png_out_path: Path,
    gfx_rel_path: str,
    category_byte: int = 1,
) -> dict:
    """
    Shelf-pack upright RGBA sprites with >= 3px padding + 2px RGB bleed guard,
    flip atlas vertically for OpenGL, write strict v17 .brush binary (0xBAADFAAD,
    SDBM64, strict EOF, 0 UV overlap), and verify via both verifiers.
    """
    brush_out_path.parent.mkdir(parents=True, exist_ok=True)
    png_out_path.parent.mkdir(parents=True, exist_ok=True)

    pad = 3
    items = sorted(entries, key=lambda e: (-e["img"].height, -e["img"].width, e["name"]))
    seen_names = set()
    for e in items:
        if e["name"] in seen_names:
            raise ValueError(f"Duplicate brush name in {gfx_rel_path}: {e['name']}")
        seen_names.add(e["name"])

    total_area = sum((e["img"].width + pad * 2) * (e["img"].height + pad * 2) for e in items)
    max_w = max((e["img"].width + pad * 2) for e in items)

    atlas_w = 256
    while atlas_w < max_w or atlas_w * atlas_w < total_area * 1.25:
        atlas_w *= 2
    atlas_w = min(4096, atlas_w)

    while True:
        x_cur, y_cur, row_h = pad, pad, 0
        placed = {}
        ok = True
        for e in items:
            iw, ih = e["img"].size
            if iw + pad * 2 > atlas_w:
                ok = False
                break
            if x_cur + iw + pad > atlas_w:
                y_cur += row_h + pad
                x_cur = pad
                row_h = 0
            placed[e["name"]] = (x_cur, y_cur, iw, ih)
            x_cur += iw + pad
            row_h = max(row_h, ih)
        need_h = y_cur + row_h + pad
        atlas_h = 128
        while atlas_h < need_h:
            atlas_h *= 2
        if ok and atlas_h <= 4096:
            break
        atlas_w *= 2
        if atlas_w > 4096:
            raise RuntimeError(f"Atlas overflow for {gfx_rel_path}: {len(items)} items")

    atlas_upright = np.zeros((atlas_h, atlas_w, 4), dtype=np.uint8)
    for e in items:
        px, py, iw, ih = placed[e["name"]]
        spr = np.asarray(e["img"], dtype=np.uint8)
        atlas_upright[py : py + ih, px : px + iw] = spr
        for gpad in (1, 2):
            if py - gpad >= 0:
                atlas_upright[py - gpad, px : px + iw, :3] = spr[0, :, :3]
            if py + ih - 1 + gpad < atlas_h:
                atlas_upright[py + ih - 1 + gpad, px : px + iw, :3] = spr[-1, :, :3]
            if px - gpad >= 0:
                atlas_upright[py : py + ih, px - gpad, :3] = spr[:, 0, :3]
            if px + iw - 1 + gpad < atlas_w:
                atlas_upright[py : py + ih, px + iw - 1 + gpad, :3] = spr[:, -1, :3]

    sheet_stored = ImageOps.flip(Image.fromarray(atlas_upright, mode="RGBA"))
    sheet_stored.save(png_out_path, optimize=True)

    is_ui = (category_byte == 2 or category_byte == 0)
    hdr_cat = 2 if is_ui else 1
    u_first = 0 if is_ui else 1

    ref = gfx_rel_path.encode("ascii")
    buf = bytearray()
    buf += struct.pack("<IHH", 0xBAADFAAD, 17, len(ref)) + ref
    buf += struct.pack("<HH4B", atlas_w, atlas_h, hdr_cat, 0, 1, 1)
    buf += struct.pack("<IIIHI", u_first, 1, len(entries), 0, 1000)

    for e in sorted(entries, key=lambda x: x["name"]):
        name = e["name"]
        nb = name.encode("ascii")
        cw, ch = e.get("canvas", e["img"].size)
        ox, oy = e.get("offset", (0, 0) if is_ui else (0, 35))
        is_decal = bool(e.get("is_decal", False))
        spr = np.asarray(e["img"], dtype=np.uint8)
        vis = spr[:, :, 3] > 24
        if np.any(vis):
            mr = int(round(float(np.mean(spr[vis, 0]))))
            mg = int(round(float(np.mean(spr[vis, 1]))))
            mb = int(round(float(np.mean(spr[vis, 2]))))
            ma = int(round(float(np.mean(spr[vis, 3]))))
        else:
            mr, mg, mb, ma = 64, 56, 48, 255

        mid = bytearray(39)
        if is_ui:
            struct.pack_into("<hhBB", mid, 0, int(ox), int(oy), 0, 100)
            mid[17] = 3
            mid[18] = 4
        elif is_decal:
            struct.pack_into("<hhBB", mid, 0, 0, 20, 2, 100)
        else:
            struct.pack_into("<hhBB", mid, 0, 0, 35, 0, 100)
        mid[29], mid[30], mid[31], mid[32] = mr, mg, mb, ma
        struct.pack_into("<fH", mid, 33, 2.0, 1)

        px, py_up, iw, ih = placed[name]
        sy0 = atlas_h - (py_up + ih)
        sy1 = atlas_h - py_up
        u0 = px / float(atlas_w)
        u1 = (px + iw) / float(atlas_w)
        v0 = sy0 / float(atlas_h)
        v1 = sy1 / float(atlas_h)

        left, right, bottom, top = e["xy"]
        src_file = f"flight_p4_34/{name}.png".encode("ascii")

        buf += struct.pack("<QH", C.sdbm64(name), len(nb)) + nb
        buf += struct.pack("<Qii", 0xBF795EF4D3FE85C5, int(cw), int(ch))
        buf += mid
        buf += struct.pack("<H", len(src_file)) + src_file
        buf += struct.pack("<8f", u0, u1, v0, v1, float(left), float(right), float(bottom), float(top))
        buf += b"\x00\x00\x00"

    raw_bytes = bytes(buf)
    brush_out_path.write_bytes(raw_bytes)

    C.parse_brush_verify(raw_bytes, check_uv_overlap=True)
    return verify_brush_strict(raw_bytes, (atlas_w, atlas_h))
