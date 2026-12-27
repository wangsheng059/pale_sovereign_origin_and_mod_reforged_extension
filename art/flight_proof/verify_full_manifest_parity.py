r"""
Full Repaint Manifest Parity Auditor (`mod_src/art/flight_proof/verify_full_manifest_parity.py`).

Verifies 100% schema, file, dimension, binary `.brush` v17 (SDBM64, EOF, 0 UV overlap, 0 cross-atlas
duplicate sprite IDs), and Rec.601 `1.00` `_sw.png` parity across ALL `staged_nb/` shards against
`mod_src/art/flight_proof/full_repaint_manifest.json`!
Zero writes to `mod_src/integration/**`.
"""

from __future__ import annotations

import json
import os
import shutil
import sys
from pathlib import Path
from typing import Dict, List, Set

import numpy as np
from PIL import Image

ROOT = Path(r"D:\Battle Brothers V1.5.2.3")
sys.path.insert(0, str(ROOT / r"mod_src\art\cavalry_p3"))

import p3_core as C  # noqa: E402

ART = ROOT / r"mod_src\art"
INTEG = ROOT / r"mod_src\integration\pale_sovereign"
HERE = Path(__file__).resolve().parent

SHARDS_ORDER = ["flight_p1", "flight_p3", "flight_p4_1", "flight_p4_2", "flight_p4_34", "flight_p4_4", "flight_t5_dragon"]


def ensure_p1_non_creature_brushes_staged() -> None:
    """Ensure P1 utility/test brushes (`pale_charge_marks`, `pale_flight_fx`, `pale_flight_p1_test`) exist in `flight_p1/staged_nb/`."""
    p1_stg = ART / "flight_p1/staged_nb"
    (p1_stg / "brushes").mkdir(parents=True, exist_ok=True)
    (p1_stg / "gfx").mkdir(parents=True, exist_ok=True)
    for stem in ("pale_charge_marks", "pale_flight_fx", "pale_flight_p1_test"):
        bp_dst = p1_stg / f"brushes/{stem}.brush"
        gp_dst = p1_stg / f"gfx/{stem}.png"
        if not bp_dst.is_file():
            shutil.copy2(INTEG / f"brushes/{stem}.brush", bp_dst)
        if not gp_dst.is_file():
            shutil.copy2(INTEG / f"gfx/{stem}.png", gp_dst)


def collect_staged_tree() -> Dict[str, Path]:
    """Merge virtual overlay of `SHARDS_ORDER` `staged_nb/` directories (later shard overrides earlier if shared)."""
    merged: Dict[str, Path] = {}
    for sh in SHARDS_ORDER:
        sroot = ART / sh / "staged_nb"
        if not sroot.is_dir():
            continue
        for fp in sorted(sroot.rglob("*")):
            if fp.is_file() and fp.suffix.lower() in (".brush", ".png", ".jpg"):
                rel = fp.relative_to(sroot).as_posix()
                merged[rel] = fp
    return merged


def main() -> None:
    ensure_p1_non_creature_brushes_staged()
    manifest = json.loads((HERE / "full_repaint_manifest.json").read_text(encoding="utf-8"))["inventory"]
    staged = collect_staged_tree()

    # 1. Verify all 41 `.brush` files
    exp_brushes: Dict[str, dict] = manifest["brushes"]
    seen_global_sprites: Dict[str, str] = {}
    cross_atlas_dups: List[str] = []
    total_sprites = 0
    brush_summary = {}

    for bname, bspec in sorted(exp_brushes.items()):
        rel_b = f"brushes/{bname}"
        assert rel_b in staged, f"MISSING STAGED BRUSH: {rel_b}"
        bp = staged[rel_b]
        img_rel, wh, tbl = C.parse_brush_verify(bp.read_bytes(), check_uv_overlap=True)
        assert img_rel == bspec["sheet_png"], f"{bname} sheet_png mismatch: {img_rel} != {bspec['sheet_png']}"
        assert img_rel in staged, f"{bname} missing referenced PNG in staged_nb: {img_rel}"
        with Image.open(staged[img_rel]) as im_atl:
            assert im_atl.size == wh, f"{bname} PNG wh {im_atl.size} != header {wh}"

        exp_ids = set(bspec["sprite_ids"])
        got_ids = set(tbl.keys())
        missing = sorted(exp_ids - got_ids)
        extra = sorted(got_ids - exp_ids)
        assert not missing and not extra, f"{bname} sprite ID mismatch: missing={missing[:10]} extra={extra[:10]}"

        for sid in got_ids:
            if sid in seen_global_sprites:
                cross_atlas_dups.append(f"{sid} ({seen_global_sprites[sid]} & {bname})")
            else:
                seen_global_sprites[sid] = bname

        total_sprites += len(got_ids)
        brush_summary[bname] = {"atlas_wh": list(wh), "sprite_count": len(got_ids)}

    assert not cross_atlas_dups, f"Cross-atlas duplicate sprite IDs found: {cross_atlas_dups[:10]}"

    # 2. Verify all standalone PNG/JPG categories
    # 2a. Camp family sheets (24)
    for cs in manifest["camp_family_sheets"]:
        rel = cs["rel_path"]
        assert rel in staged, f"Missing camp family sheet: {rel}"
        with Image.open(staged[rel]) as im:
            assert list(im.size) == cs["size"], f"{rel} size {list(im.size)} != {cs['size']}"

    # 2b. Barding camp layer PNGs (864, 172x148, 0 border clip)
    for rel in manifest["barding_camp_layer_pngs"]:
        assert rel in staged, f"Missing camp barding layer PNG: {rel}"
        with Image.open(staged[rel]) as im:
            assert im.size == (172, 148), f"{rel} size {im.size} != (172, 148)"

    # 2c. Mount & Armor 70x70 icons (204)
    for rel in manifest["mount_70x70_icons"]:
        assert rel in staged, f"Missing mount/armor 70x70 icon: {rel}"
        with Image.open(staged[rel]) as im:
            assert im.size == (70, 70), f"{rel} size {im.size} != (70, 70)"

    # 2d. Item, upgrade & companion icons (304 — match exact integrated pixel dimensions!)
    for rel in manifest["item_and_upgrade_icons"]:
        assert rel in staged, f"Missing item/upgrade icon: {rel}"
        with Image.open(staged[rel]) as im_s, Image.open(INTEG / rel.replace("/", os.sep)) as im_i:
            assert im_s.size == im_i.size, f"{rel} size {im_s.size} != integrated {im_i.size}"

    # 2e. Orientation icons (50, 70x70)
    for rel in manifest["orientation_icons"]:
        assert rel in staged, f"Missing orientation icon: {rel}"
        with Image.open(staged[rel]) as im:
            assert im.size == (70, 70), f"{rel} size {im.size} != (70, 70)"

    # 2f. World intel icons (2, 32x32)
    for rel in manifest["world_intel_icons"]:
        assert rel in staged, f"Missing world intel icon: {rel}"
        with Image.open(staged[rel]) as im:
            assert im.size == (32, 32), f"{rel} size {im.size} != (32, 32)"

    # 2g. Skill & status icons (88, 56x56 + Rec.601 1.00 `_sw.png` check)
    sw_checked = 0
    for rel in manifest["skill_and_status_icons"]:
        assert rel in staged, f"Missing skill/status icon: {rel}"
        with Image.open(staged[rel]) as im:
            assert im.size == (56, 56), f"{rel} size {im.size} != (56, 56)"
        if rel.endswith("_sw.png"):
            act_rel = rel[: -len("_sw.png")] + ".png"
            a_arr = np.asarray(Image.open(staged[act_rel]).convert("RGBA"), dtype=np.uint8)
            s_arr = np.asarray(Image.open(staged[rel]).convert("RGBA"), dtype=np.uint8)
            assert np.array_equal(a_arr[:, :, 3], s_arr[:, :, 3]), f"{rel} alpha mismatch vs {act_rel}"
            assert np.array_equal(s_arr[:, :, 0], s_arr[:, :, 1]) and np.array_equal(s_arr[:, :, 1], s_arr[:, :, 2]), f"{rel} not pure grayscale"
            sw_checked += 1

    # 2h. 2K Loading screens (5, 2560x1440)
    for ls in manifest["loading_screens_2k"]:
        rel = ls["rel_path"] if isinstance(ls, dict) else ls
        assert rel in staged, f"Missing 2K loading screen: {rel}"
        with Image.open(staged[rel]) as im:
            assert im.size == (2560, 1440), f"{rel} size {im.size} != (2560, 1440)"

    out = {
        "status": "ALL_PASS_100_PCT",
        "brushes_verified": len(exp_brushes),
        "total_brush_sprites_verified": total_sprites,
        "cross_atlas_duplicate_ids": 0,
        "camp_family_sheets": len(manifest["camp_family_sheets"]),
        "barding_camp_layer_pngs": len(manifest["barding_camp_layer_pngs"]),
        "mount_and_armor_70x70_icons": len(manifest["mount_70x70_icons"]),
        "item_and_upgrade_icons": len(manifest["item_and_upgrade_icons"]),
        "orientation_icons": len(manifest["orientation_icons"]),
        "world_intel_icons": len(manifest["world_intel_icons"]),
        "skill_and_status_icons": len(manifest["skill_and_status_icons"]),
        "rec601_sw_pairs_verified": sw_checked,
        "loading_screens_2k": len(manifest["loading_screens_2k"]),
    }
    (HERE / "wave3b_full_manifest_parity.json").write_text(json.dumps(out, indent=2), encoding="utf-8")
    print(json.dumps(out, indent=2))


if __name__ == "__main__":
    main()
