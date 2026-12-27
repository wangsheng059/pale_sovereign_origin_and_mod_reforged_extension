r"""
Pure-NumPy Builder for `飞龙毒骨标枪` (`wyvern_bone_javelin` & `named_wyvern_bone_javelin`) (#350)
(`mod_src/art/flight_p3/build_wyvern_bone_javelin_art.py`).

Zero `PIL.ImageDraw` procedural drawing:
  1. Archives both approved Nano Banana master sheets as lossless PNGs in `mod_src/art/flight_p3/masters/`:
       - `master_wyvern_bone_javelin_sheet.png`
       - `master_named_wyvern_bone_javelin_sheet.png`
  2. Chromakey-extracts each 3-column sheet (`held javelin | full 5-javelin quiver | empty 0-ammo quiver`),
     removing all `#00FF00` background & strap-loop holes while preserving 100% of the painted green
     wyvern-venom grooves inside the barbed bone spearheads (`edgeSpill == 0.0`, `whiteEdgePx == 0`).
  3. Exports the 8 inventory PNGs (`70x140` & `70x70`, full & empty at matched quiver-pouch scale) to
     both `mod_src/art/flight_p3/staged_nb/gfx/ui/items/weapons/ranged/` and
     `mod_src/integration/pale_sovereign/gfx/ui/items/weapons/ranged/`.
  4. Packs the 4 right-native tactical held armament sprites (`icon_wyvern_bone_javelin`,
     `icon_wyvern_bone_javelin_bloodied`, `icon_named_wyvern_bone_javelin`,
     `icon_named_wyvern_bone_javelin_bloodied`, calibrated 1:1 to vanilla `icon_javelins_heavy_01` /
     `icon_named_javelin_01` `xy = [7..49, -59..17]` on `130x142` canvas) into `pale_orc_flight.brush`
     (`48 -> 52` brushes), promotes to `mod_src/integration/pale_sovereign/`, and syncs
     `mod_src/art/flight_proof/full_repaint_manifest.json`.
"""

from __future__ import annotations

import json
import os
import shutil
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
import repack_nb_wave3b_gear_icons_fx as WG  # noqa: E402

HERE = Path(__file__).resolve().parent
MASTERS_DIR = HERE / "masters"
STAGED_ROOT = HERE / "staged_nb"
INTEG_ROOT = ROOT / r"mod_src\integration\pale_sovereign"
MANIFEST_JSON = ROOT / r"mod_src\art\flight_proof\full_repaint_manifest.json"
COORD_BRAIN = Path(r"C:\Users\61014\.gemini\antigravity\brain\d561c73e-4ff2-405e-8c7d-b0e7452b1a26")

JAVELIN_SPECS = [
    {
        "raw_src": COORD_BRAIN / "master_wyvern_bone_javelin_sheet_v2_1798346337140.jpg",
        "master_png": "master_wyvern_bone_javelin_sheet.png",
        "item_stem": "wyvern_bone_javelin",
        "brush_id": "icon_wyvern_bone_javelin",
    },
    {
        "raw_src": COORD_BRAIN / "master_named_wyvern_bone_javelin_sheet_1798346394354.jpg",
        "master_png": "master_named_wyvern_bone_javelin_sheet.png",
        "item_stem": "named_wyvern_bone_javelin",
        "brush_id": "icon_named_wyvern_bone_javelin",
    },
]


def ensure_masters_archived() -> None:
    MASTERS_DIR.mkdir(parents=True, exist_ok=True)
    for spec in JAVELIN_SPECS:
        dst = MASTERS_DIR / spec["master_png"]
        if not dst.is_file():
            src = spec["raw_src"]
            assert src.is_file(), f"Missing raw master sheet: {src}"
            Image.open(src).convert("RGB").save(dst, "PNG", optimize=True)


def key_javelin_sheet_preserving_venom(master_path: Path) -> List[np.ndarray]:
    """
    Split a 3-column `#00FF00` master sheet (`held | full_quiver | empty_quiver`) into 3 tight RGBA crops:
      - Removes outer `#00FF00` background, inter-spearhead `#00FF00` gaps, and `#00FF00` strap-loop holes
        (`ge = G - max(R,B) > 105 & R < 85 & B < 85`),
      - Preserves 100% of enclosed olive/chartreuse venom grooves inside the barbed bone spearheads,
      - Despills & RGB-pre-diffuses the 3-px outer silhouette border (`edgeSpill == 0.0`, `whiteEdgePx == 0`).
    """
    rgb = np.asarray(Image.open(master_path).convert("RGB"), dtype=np.float32)
    H, W = rgb.shape[:2]
    r, g, b = rgb[:, :, 0], rgb[:, :, 1], rgb[:, :, 2]
    mx_rb = np.maximum(r, b)
    ge = g - mx_rb

    # Pure #00FF00 screen cores (including closed strap loops & inter-tip gaps) have high green excess and low R/B;
    # Painted olive/chartreuse venom inside bone blades has R >= 68 (standard) or R >= 120 (named) and ge <= 85!
    screen_core = (ge > 105.0) & (r < 85.0) & (b < 85.0)
    lbl_bg, n_bg = ndimage.label(screen_core)
    bg_Sizes = np.bincount(lbl_bg.ravel())
    # Keep all screen regions >= 35 px (outer background + strap loops + between-javelin V-notches)
    true_bg_core = (lbl_bg > 0) & (bg_Sizes[lbl_bg] >= 35)

    # Distance in pixels from confirmed `#00FF00` screen regions
    dist_bg = ndimage.distance_transform_edt(~true_bg_core)

    # Soft alpha transition ONLY within 3.5 px of confirmed `#00FF00` screen regions;
    # Interior pixels (`dist_bg > 3.5`, including bright green venom grooves!) stay 100% opaque (`alpha = 255`)!
    raw_alpha = np.clip((92.0 - ge) / (92.0 - 16.0), 0.0, 1.0) * 255.0
    raw_alpha[true_bg_core] = 0.0
    alpha = np.where(dist_bg > 3.5, 255.0, raw_alpha)
    alpha[alpha < 12.0] = 0.0
    alpha[alpha > 246.0] = 255.0

    # Despill green ONLY within 4.0 px of `#00FF00` background so interior venom grooves keep 100% vivid green!
    out = np.stack([r, g, b, alpha], axis=2)
    border_band = dist_bg <= 4.0
    out[border_band, 1] = np.minimum(out[border_band, 1], mx_rb[border_band])

    diff = C.rgb_pre_diffuse(out, alpha_thresh=215, iterations=12)
    semi = (out[:, :, 3] > 0.0) & (out[:, :, 3] < 230.0) & border_band
    bt = np.clip((230.0 - out[:, :, 3]) / 230.0, 0.0, 1.0)
    out[semi, :3] = out[semi, :3] * (1.0 - bt[semi, None]) + diff[semi, :3] * bt[semi, None]
    out[out[:, :, 3] == 0.0, :3] = diff[out[:, :, 3] == 0.0, :3]

    # Clamp bright edge halo on semi-transparent silhouette pixels
    semi_e = (out[:, :, 3] > 0.0) & (out[:, :, 3] < 220.0)
    if np.any(semi_e):
        luma = 0.299 * out[:, :, 0] + 0.587 * out[:, :, 1] + 0.114 * out[:, :, 2]
        kl = np.where(semi_e & (luma > 135.0), 135.0 / np.maximum(luma, 1.0), 1.0)
        out[:, :, :3] *= kl[:, :, None]

    u8 = C.remove_small_components(np.clip(np.round(out), 0, 255).astype(np.uint8), min_area=180, alpha_thresh=14)

    # Split 3 separated objects left-to-right via 1D column projection valleys
    fg_cols = (u8[:, :, 3] > 16).sum(axis=0)
    # Find the 3 major foreground column spans
    in_span = fg_cols > 0
    lbl_c, n_c = ndimage.label(in_span)
    spans: List[Tuple[int, int]] = []
    for k in range(1, n_c + 1):
        xs = np.where(lbl_c == k)[0]
        if len(xs) >= 30:
            spans.append((int(xs.min()), int(xs.max()) + 1))
    assert len(spans) == 3, f"{master_path.name}: expected 3 column objects, got {len(spans)} ({spans})"

    crops: List[np.ndarray] = []
    for x0, x1 in spans:
        sub = u8[:, x0:x1]
        ys, xs = np.where(sub[:, :, 3] > 10)
        cr = sub[int(ys.min()) : int(ys.max()) + 1, int(xs.min()) : int(xs.max()) + 1].copy()
        crops.append(cr)
    return crops


def resize_premult_clean(crop_u8: np.ndarray, nw: int, nh: int) -> np.ndarray:
    """Premultiplied LANCZOS downsample preserving interior venom green while keeping 0.0 edge green spill & 0 white halo."""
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
    out[:, :, 3] = np.where(ra < 8.0, 0.0, np.where(ra > 248.0, 255.0, ra))

    # Despill & anti-halo ONLY on the 1.5-px outer silhouette edge (`alpha < 245`) so interior venom stays green!
    edge_px = (out[:, :, 3] > 0.0) & (out[:, :, 3] < 245.0)
    out[edge_px, 1] = np.minimum(out[edge_px, 1], np.maximum(out[edge_px, 0], out[edge_px, 2]))
    semi_e = (out[:, :, 3] > 0.0) & (out[:, :, 3] < 220.0)
    if np.any(semi_e):
        luma = 0.299 * out[:, :, 0] + 0.587 * out[:, :, 1] + 0.114 * out[:, :, 2]
        kl = np.where(semi_e & (luma > 135.0), 135.0 / np.maximum(luma, 1.0), 1.0)
        out[:, :, :3] *= kl[:, :, None]

    diff = C.rgb_pre_diffuse(out, alpha_thresh=205, iterations=8)
    out[out[:, :, 3] == 0.0, :3] = diff[out[:, :, 3] == 0.0, :3]
    u8 = np.clip(np.round(out), 0, 255).astype(np.uint8)
    qa = C.check_edge_metrics("javelin_asset", u8, "green")
    assert qa["edgeSpill"] == 0.0 and qa["whiteEdgePx"] == 0, f"Edge QA fail: {qa}"
    return u8


def build_inventory_quiver_icons(full_crop: np.ndarray, empty_crop: np.ndarray) -> Dict[str, Image.Image]:
    """
    Build `140` (`70x140`) and `70` (`70x70`) full & empty quiver icons:
      - `full_140`: fitted to `64 x 132` centered on `70 x 140` (matching vanilla `javelins_01.png` `bbox (1..66, 3..138)`),
      - `empty_140`: scaled by the EXACT SAME pixel factor as `full_140` and bottom-aligned to `full_140`'s bottom baseline
        so throwing the last javelin empties the quiver without changing the leather quiver's size (matching vanilla `javelins_01_bag.png`!),
      - `full_70` & `empty_70`: fitted cleanly onto `70 x 70` (`64 x 64` full, matched-quiver-scale empty centered on `70 x 70`).
    """
    fh, fw = full_crop.shape[:2]
    eh, ew = empty_crop.shape[:2]

    # 1) 70x140 pair
    sc_140 = min(64.0 / fw, 132.0 / fh)
    fw_140, fh_140 = max(1, int(round(fw * sc_140))), max(1, int(round(fh * sc_140)))
    ew_140, eh_140 = min(66, max(1, int(round(ew * sc_140)))), min(132, max(1, int(round(eh * sc_140))))

    full_140_u8 = resize_premult_clean(full_crop, fw_140, fh_140)
    empty_140_u8 = resize_premult_clean(empty_crop, ew_140, eh_140)

    im_full_140 = Image.new("RGBA", (70, 140), (0, 0, 0, 0))
    fy_top = (140 - fh_140) // 2
    fy_bot = fy_top + fh_140
    im_full_140.paste(Image.fromarray(full_140_u8, "RGBA"), ((70 - fw_140) // 2, fy_top))

    im_empty_140 = Image.new("RGBA", (70, 140), (0, 0, 0, 0))
    # Bottom-align empty quiver pouch to `fy_bot - 4` (clamped cleanly inside `70x140`)
    ey_top = max(6, min(140 - eh_140 - 4, fy_bot - eh_140))
    im_empty_140.paste(Image.fromarray(empty_140_u8, "RGBA"), ((70 - ew_140) // 2, ey_top))

    # 2) 70x70 pair
    sc_70 = min(64.0 / fw, 64.0 / fh)
    fw_70, fh_70 = max(1, int(round(fw * sc_70))), max(1, int(round(fh * sc_70)))
    # Slightly larger empty pouch readability on 70x70 (`1.12x` of `sc_70`, capped to `62x62`)
    sc_70_e = min(62.0 / ew, 62.0 / eh, sc_70 * 1.15)
    ew_70, eh_70 = max(1, int(round(ew * sc_70_e))), max(1, int(round(eh * sc_70_e)))

    im_full_70 = Image.new("RGBA", (70, 70), (0, 0, 0, 0))
    im_full_70.paste(Image.fromarray(resize_premult_clean(full_crop, fw_70, fh_70), "RGBA"), ((70 - fw_70) // 2, (70 - fh_70) // 2))

    im_empty_70 = Image.new("RGBA", (70, 70), (0, 0, 0, 0))
    im_empty_70.paste(Image.fromarray(resize_premult_clean(empty_crop, ew_70, eh_70), "RGBA"), ((70 - ew_70) // 2, (70 - eh_70) // 2))

    return {
        "_140": im_full_140,
        "_70": im_full_70,
        "_empty_140": im_empty_140,
        "_empty_70": im_empty_70,
    }


def make_bloodied_javelin_rgba(clean_u8: np.ndarray) -> np.ndarray:
    """Apply subtle dried-crimson blood spatters along the upper 40% barbed bone spearhead (ZERO `ImageDraw`!)."""
    out = clean_u8.astype(np.float32).copy()
    h, w = out.shape[:2]
    Y, X = np.mgrid[0:h, 0:w].astype(np.float32)
    wave = 0.5 + 0.5 * np.sin(X * 0.24 + Y * 0.19) * np.cos(X * 0.13 - Y * 0.21)
    w_tip = (1.0 - C.quintic_smoothstep(h * 0.20, h * 0.44, Y)) * np.clip(0.28 + 0.72 * wave, 0.0, 1.0)
    vis = out[:, :, 3] > 18.0
    blood = np.array([118.0, 20.0, 16.0], dtype=np.float32)
    blend = (w_tip * 0.56)[:, :, None]
    out[:, :, :3] = np.where(vis[:, :, None], out[:, :, :3] * (1.0 - blend) + blood[None, None, :] * blend, out[:, :, :3])

    edge_px = (out[:, :, 3] > 0.0) & (out[:, :, 3] < 245.0)
    out[edge_px, 1] = np.minimum(out[edge_px, 1], np.maximum(out[edge_px, 0], out[edge_px, 2]))
    diff = C.rgb_pre_diffuse(out, alpha_thresh=205, iterations=6)
    out[out[:, :, 3] == 0.0, :3] = diff[out[:, :, 3] == 0.0, :3]
    res = np.clip(np.round(out), 0, 255).astype(np.uint8)
    res[:, :, 3] = clean_u8[:, :, 3]
    qa = C.check_edge_metrics("javelin_bloodied", res, "green")
    assert qa["edgeSpill"] == 0.0 and qa["whiteEdgePx"] == 0, f"Bloodied QA fail: {qa}"
    return res


def build_tactical_held_javelin_sprites(held_crop_left_up: np.ndarray, brush_id: str) -> Dict[str, dict]:
    """
    Flip left-up held javelin horizontally so tip points UP-AND-RIGHT (`top_x > bot_x`), matching vanilla
    `icon_javelins_heavy_01` / `icon_named_javelin_01` (`size ~42x76`, `canvas = (130, 142)`,
    `xy = [7.0, 7.0+nw, -59.0, -59.0+nh]`, `ox_m=0, oy_m=35, f1=0`).
    """
    right_up = np.fliplr(held_crop_left_up).copy()
    hh, hw = right_up.shape[:2]
    sc = min(44.0 / hw, 76.0 / hh)
    nw, nh = max(1, int(round(hw * sc))), max(1, int(round(hh * sc)))
    clean_u8 = resize_premult_clean(right_up, nw, nh)

    # Confirm tip points UP-AND-RIGHT like vanilla `icon_javelins_heavy_01`
    top_xs = np.where(clean_u8[:12, :, 3] > 40)[1]
    bot_xs = np.where(clean_u8[-12:, :, 3] > 40)[1]
    assert float(top_xs.mean()) > float(bot_xs.mean()) + 12.0, "Held javelin must point UP-AND-RIGHT (right-native)!"

    # Center grip at `(wx = 28.0, wy = -21.0)` matching vanilla `icon_javelins_heavy_01` `[6..48, -59..17]`
    x0 = float(round(28.0 - 0.5 * nw))
    y0 = float(round(-21.0 - 0.5 * nh))
    xy = (x0, x0 + float(nw), y0, y0 + float(nh))

    blood_u8 = make_bloodied_javelin_rgba(clean_u8)
    base_entry = {
        "xy": xy,
        "canvas": (130, 142),
        "is_decal": False,
        "ox_m": 0,
        "oy_m": 35,
        "f1": 0,
        "spill_mode": "green",
    }
    return {
        brush_id: dict(base_entry, rgba=clean_u8),
        f"{brush_id}_bloodied": dict(base_entry, rgba=blood_u8),
    }


def load_existing_orc_flight_sprites(staged_root: Path, exclude_prefixes: Sequence[str]) -> Dict[str, dict]:
    bp = staged_root / "brushes/pale_orc_flight.brush"
    img_rel, _, tbl = C.parse_brush_verify(bp.read_bytes(), check_uv_overlap=True)
    atl = Image.open(staged_root / img_rel.replace("/", os.sep)).convert("RGBA")
    kept: Dict[str, dict] = {}
    for sid, ent in tbl.items():
        if any(sid.startswith(pfx) for pfx in exclude_prefixes):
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


def sync_manifest(new_item_rels: Sequence[str], new_brush_ids: Sequence[str]) -> dict:
    data = json.loads(MANIFEST_JSON.read_text(encoding="utf-8"))
    inv = data["inventory"]

    items = list(inv["item_and_upgrade_icons"])
    for rel in new_item_rels:
        if rel not in items:
            items.append(rel)
    items.sort()
    inv["item_and_upgrade_icons"] = items

    orc_b = inv["brushes"]["pale_orc_flight.brush"]
    sids = list(orc_b["sprite_ids"])
    for bid in new_brush_ids:
        if bid not in sids:
            sids.append(bid)
    sids.sort()
    orc_b["sprite_ids"] = sids
    orc_b["count"] = len(sids)

    MANIFEST_JSON.write_text(json.dumps(data, ensure_ascii=False, indent=2), encoding="utf-8")
    return {"item_and_upgrade_icons": len(items), "pale_orc_flight_count": len(sids)}


def main() -> None:
    ensure_masters_archived()

    stg_ranged = STAGED_ROOT / "gfx/ui/items/weapons/ranged"
    int_ranged = INTEG_ROOT / "gfx/ui/items/weapons/ranged"
    stg_ranged.mkdir(parents=True, exist_ok=True)
    int_ranged.mkdir(parents=True, exist_ok=True)

    orc_sprites = load_existing_orc_flight_sprites(
        STAGED_ROOT,
        ("icon_wyvern_bone_javelin", "icon_named_wyvern_bone_javelin", "icon_orc_shaman_staff_"),
    )
    assert len(orc_sprites) == 40, f"Expected 40 non-weapon base pale_orc_flight sprites, got {len(orc_sprites)}"

    # Rebuild all 8 `icon_orc_shaman_staff_01..04` (+ `_bloodied`) sprites strictly RIGHT-native `(8.0, 62.0, -58.0, 32.0)` (#353)!
    orc_grid = WG.slice_green_grid("master_gear_orc_flight_sheet.png", 3, 2)
    staff_4 = WG.grade_4(orc_grid[1][2], WG.WARM_GEAR_GRADES)
    for i in range(4):
        v = f"0{i + 1}"
        st_clean = WG.fit_crop_to_bb_xy(staff_4[i], (8.0, 62.0, -58.0, 32.0), (144, 142))
        st_blood = WG.fit_crop_to_bb_xy(WG.make_bloodied_weapon_crop(staff_4[i]), (8.0, 62.0, -58.0, 32.0), (144, 142))
        # Verify strictly right-native (`cx > 0` and skull head `top_x > bot_x` leaning `↗` forward-right!)
        tx_s = np.where(st_clean["rgba"][:16, :, 3] > 40)[1]
        bx_s = np.where(st_clean["rgba"][-16:, :, 3] > 40)[1]
        assert 0.5 * (st_clean["xy"][0] + st_clean["xy"][1]) > 20.0 and float(tx_s.mean()) > float(bx_s.mean()) + 10.0
        orc_sprites[f"icon_orc_shaman_staff_{v}"] = st_clean
        orc_sprites[f"icon_orc_shaman_staff_{v}_bloodied"] = st_blood

    written_item_rels: List[str] = []
    added_brush_ids: List[str] = []
    audit_items: Dict[str, dict] = {}

    for spec in JAVELIN_SPECS:
        mp = MASTERS_DIR / spec["master_png"]
        held_cr, full_cr, empty_cr = key_javelin_sheet_preserving_venom(mp)

        inv_icons = build_inventory_quiver_icons(full_cr, empty_cr)
        stem = spec["item_stem"]
        for suf, im in inv_icons.items():
            fn = f"{stem}{suf}.png"
            rel = f"gfx/ui/items/weapons/ranged/{fn}"
            im.save(stg_ranged / fn, "PNG", optimize=True)
            im.save(int_ranged / fn, "PNG", optimize=True)
            written_item_rels.append(rel)

        held_sps = build_tactical_held_javelin_sprites(held_cr, spec["brush_id"])
        orc_sprites.update(held_sps)
        added_brush_ids.extend(sorted(held_sps.keys()))

        sp0 = held_sps[spec["brush_id"]]
        audit_items[stem] = {
            "held_sprite_wh": [int(sp0["rgba"].shape[1]), int(sp0["rgba"].shape[0])],
            "held_xy": list(sp0["xy"]),
            "icons": [f"{stem}{s}.png" for s in inv_icons],
        }

    assert len(orc_sprites) == 52, f"Expected 52 total pale_orc_flight sprites, got {len(orc_sprites)}"
    b_info = NB.write_packed_brush_and_png(
        orc_sprites, STAGED_ROOT, "pale_orc_flight.brush", "gfx/pale_orc_flight.png"
    )
    # Promote `pale_orc_flight.brush` + `gfx/pale_orc_flight.png` into `mod_src/integration/pale_sovereign/`
    shutil.copy2(STAGED_ROOT / "brushes/pale_orc_flight.brush", INTEG_ROOT / "brushes/pale_orc_flight.brush")
    shutil.copy2(STAGED_ROOT / "gfx/pale_orc_flight.png", INTEG_ROOT / "gfx/pale_orc_flight.png")

    m_sync = sync_manifest(written_item_rels, added_brush_ids)
    report = {
        "status": "WYVERN_BONE_JAVELIN_ALL_PASS",
        "archived_masters": [s["master_png"] for s in JAVELIN_SPECS],
        "inventory_pngs_written": len(written_item_rels),
        "brush_packed": b_info,
        "manifest_sync": m_sync,
        "details": audit_items,
    }
    (HERE / "wyvern_bone_javelin_audit.json").write_text(json.dumps(report, indent=2), encoding="utf-8")
    print(json.dumps(report, indent=2))


if __name__ == "__main__":
    main()
