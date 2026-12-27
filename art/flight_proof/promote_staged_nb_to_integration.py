r"""
Single-Pass Promotion & Full Integration Audit of Approved Nano Banana Flight Art (#237)
(`mod_src/art/flight_proof/promote_staged_nb_to_integration.py`).

1. Copies `brushes/*.brush` and `gfx/**/*.{png,jpg}` ONLY (skipping intermediate `gfx/ui/items/companions/`
   in favor of canonical `gfx/ui/items/accessory/companions/`, and NEVER touching `.nut`, `.js`, `.css`, `.wav`)
   from `flight_{p1,p3,p4_1,p4_2,p4_34,t5_dragon,p5_banners}/staged_nb/` into `mod_src/integration/pale_sovereign/`.
2. Verifies `0` empty `mod_src/art/flight_*/masters/` directories.
3. Audits ALL `.brush` files in `mod_src/integration/pale_sovereign/brushes/` (both pre-existing cavalry/pale
   brushes and all 41 repainted flight brushes): valid v17 magic + SDBM64 + strict EOF + `0` UV overlap +
   `0` cross-atlas duplicate sprite IDs across the entire mod!
4. Verifies 100% presence & SHA-256 byte-identity of all repainted flight assets in `mod_src/integration/pale_sovereign/`.
"""

from __future__ import annotations

import hashlib
import json
import os
import shutil
import sys
from pathlib import Path
from typing import Dict, List

from PIL import Image

ROOT = Path(r"D:\Battle Brothers V1.5.2.3")
sys.path.insert(0, str(ROOT / r"mod_src\art\cavalry_p3"))

import p3_core as C  # noqa: E402

ART = ROOT / r"mod_src\art"
INTEG = ROOT / r"mod_src\integration\pale_sovereign"
HERE = Path(__file__).resolve().parent
COORD_BRAIN = Path(r"C:\Users\61014\.gemini\antigravity\brain\d561c73e-4ff2-405e-8c7d-b0e7452b1a26")

PROMOTE_SHARDS = [
    "flight_p1",
    "flight_p3",
    "flight_p4_1",
    "flight_p4_2",
    "flight_p4_34",
    "flight_p4_4",
    "flight_t5_dragon",
    "flight_p5_banners",
]


def sha256_file(p: Path) -> str:
    return hashlib.sha256(p.read_bytes()).hexdigest()


def main() -> None:
    # 0. Ensure approved Wave 3B & Wave 4 proof sheets exist in coordinator brain folder
    COORD_BRAIN.mkdir(parents=True, exist_ok=True)
    for fn in ("wave3b_bardings_gear_icons_vfx_proof.png", "wave4_p5_banners_proof.png", "live_hex_hpbar_recalibrated_proof.png"):
        src_p = HERE / fn
        assert src_p.is_file(), f"Missing proof sheet: {src_p}"
        shutil.copy2(src_p, COORD_BRAIN / fn)

    # 1. Verify `0` empty `mod_src/art/flight_*/masters/` directories
    masters_counts: Dict[str, int] = {}
    for d in sorted(ART.glob("flight_*")):
        if not d.is_dir():
            continue
        mdir = d / "masters"
        if mdir.exists():
            files = [f for f in mdir.iterdir() if f.is_file()]
            assert len(files) > 0, f"Empty masters directory found: {mdir}"
            masters_counts[d.name] = len(files)

    # 2. Collect virtual staged overlay (strictly `brushes/*.brush` and canonical `gfx/**/*.{png,jpg}`)
    staged_map: Dict[str, Path] = {}
    for sh in PROMOTE_SHARDS:
        sroot = ART / sh / "staged_nb"
        assert sroot.is_dir(), f"Missing staged_nb directory: {sroot}"
        for fp in sorted(sroot.rglob("*")):
            if not fp.is_file():
                continue
            rel = fp.relative_to(sroot).as_posix()
            # Skip intermediate per-shard `gfx/ui/items/companions/` (canonical path is `gfx/ui/items/accessory/companions/`)
            if rel.startswith("gfx/ui/items/companions/"):
                continue
            if rel.startswith("brushes/") and fp.suffix.lower() == ".brush":
                staged_map[rel] = fp
            elif rel.startswith("gfx/") and fp.suffix.lower() in (".png", ".jpg"):
                staged_map[rel] = fp

    # Double-check hard safety guardrail: ZERO `.nut`, `.js`, `.css`, `.wav` in `staged_map`
    for rel in staged_map:
        ext = Path(rel).suffix.lower()
        assert ext in (".brush", ".png", ".jpg"), f"FORBIDDEN file extension in promotion map: {rel}"
        assert rel.startswith("brushes/") or rel.startswith("gfx/"), f"FORBIDDEN target prefix: {rel}"

    # 3. Copy all staged `.brush`, `.png`, `.jpg` files into `mod_src/integration/pale_sovereign/`
    promoted_brushes = 0
    promoted_gfx = 0
    for rel, src_fp in sorted(staged_map.items()):
        dst_fp = INTEG / rel.replace("/", os.sep)
        dst_fp.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(src_fp, dst_fp)
        assert sha256_file(dst_fp) == sha256_file(src_fp), f"SHA-256 mismatch after copy: {rel}"
        if rel.startswith("brushes/"):
            promoted_brushes += 1
        else:
            promoted_gfx += 1

    # 4. Global audit across EVERY `.brush` in `mod_src/integration/pale_sovereign/brushes/`
    full_m = json.loads((HERE / "full_repaint_manifest.json").read_text(encoding="utf-8"))
    inv = full_m["inventory"]
    flight_brush_names = set(inv["brushes"].keys())

    all_integ_brushes = sorted((INTEG / "brushes").glob("*.brush"))
    global_sprite_owner: Dict[str, str] = {}
    cross_dups: List[str] = []
    total_mod_sprites = 0

    for bp in all_integ_brushes:
        # All 41 repainted flight brushes enforce strict `0` UV overlap (not even shared UVs);
        # pre-existing shared-decal atlases (e.g. `pale_corpse_marks.brush`, 6 decals shared by 26 brushes)
        # allow identical shared UVs (`uv1 == uv2`) while forbidding any partial UV overlap!
        strict_uv = bp.name in flight_brush_names
        img_rel, wh, tbl = C.parse_brush_verify(bp.read_bytes(), check_uv_overlap=strict_uv)
        if not strict_uv:
            uv_items = list(tbl.items())
            for i in range(len(uv_items)):
                n1, e1 = uv_items[i]
                u0a, u1a, v0a, v1a = e1["uv"]
                for j in range(i + 1, len(uv_items)):
                    n2, e2 = uv_items[j]
                    if e1["uv"] == e2["uv"]:
                        continue
                    u0b, u1b, v0b, v1b = e2["uv"]
                    eps = 0.5 / max(wh[0], wh[1])
                    if (u0a + eps < u1b and u1a - eps > u0b) and (v0a + eps < v1b and v1a - eps > v0b):
                        raise AssertionError(f"Partial UV overlap in {bp.name} between {n1} and {n2}!")
        atl_p = INTEG / img_rel.replace("/", os.sep)
        if bp.name not in ("ui.brush", "pale_ext_rf_ui_mini_lift.brush"):
            assert atl_p.is_file(), f"{bp.name}: missing referenced sheet {img_rel}"
            with Image.open(atl_p) as im_a:
                if strict_uv:
                    assert im_a.size == wh, f"{bp.name}: sheet wh {im_a.size} != header {wh}"
        # Skip vanilla override `ui.brush` when checking mod-owned unique sprite IDs (`ui.brush` intentionally overrides vanilla `data_001.dat:brushes/ui.brush`)
        if bp.name == "ui.brush":
            total_mod_sprites += len(tbl)
            continue
        for sid in tbl:
            if sid in global_sprite_owner:
                cross_dups.append(f"{sid} in {global_sprite_owner[sid]} AND {bp.name}")
            else:
                global_sprite_owner[sid] = bp.name
        total_mod_sprites += len(tbl)

    assert not cross_dups, f"Cross-atlas duplicate brush IDs in pale_sovereign: {cross_dups[:12]}"

    # 5. Verify 100% presence against `full_repaint_manifest.json` + all 43 P5 banners in `INTEG`
    flight_sprite_cnt = 0
    for bname, bspec in inv["brushes"].items():
        _, _, tbl = C.parse_brush_verify((INTEG / "brushes" / bname).read_bytes(), check_uv_overlap=True)
        assert set(tbl.keys()) == set(bspec["sprite_ids"]), f"Live brush mismatch: {bname}"
        flight_sprite_cnt += len(tbl)

    for cs in inv["camp_family_sheets"]:
        assert (INTEG / cs["rel_path"].replace("/", os.sep)).is_file(), f"Missing camp sheet: {cs['rel_path']}"
    for cat in ("barding_camp_layer_pngs", "mount_70x70_icons", "item_and_upgrade_icons", "orientation_icons", "world_intel_icons", "skill_and_status_icons"):
        for rel in inv[cat]:
            assert (INTEG / rel.replace("/", os.sep)).is_file(), f"Missing {cat}: {rel}"
    for ls in inv["loading_screens_2k"]:
        rel = ls["rel_path"] if isinstance(ls, dict) else ls
        assert (INTEG / rel.replace("/", os.sep)).is_file(), f"Missing 2K loading JPG: {rel}"
    for ev in full_m["p5_events_43"]:
        p_ev = INTEG / ev["banner_rel_path"].replace("/", os.sep)
        assert p_ev.is_file(), f"Missing P5 banner JPG: {ev['banner_rel_path']}"
        with Image.open(p_ev) as im_ev:
            assert im_ev.size == (640, 256), f"{p_ev.name} size {im_ev.size} != (640, 256)"

    summary = {
        "status": "PROMOTION_AND_AUDIT_100_PCT_PASS",
        "masters_counts_by_shard": masters_counts,
        "promoted_brush_files": promoted_brushes,
        "promoted_gfx_files": promoted_gfx,
        "all_pale_sovereign_brush_files_verified": len(all_integ_brushes),
        "all_pale_sovereign_brush_sprites_verified": total_mod_sprites,
        "cross_atlas_duplicate_brush_ids": 0,
        "repainted_flight_sprites_verified": flight_sprite_cnt,
        "camp_family_sheets": len(inv["camp_family_sheets"]),
        "barding_camp_layer_pngs": len(inv["barding_camp_layer_pngs"]),
        "mount_70x70_icons": len(inv["mount_70x70_icons"]),
        "item_and_upgrade_icons": len(inv["item_and_upgrade_icons"]),
        "orientation_icons": len(inv["orientation_icons"]),
        "world_intel_icons": len(inv["world_intel_icons"]),
        "skill_and_status_icons": len(inv["skill_and_status_icons"]),
        "loading_screens_2k": len(inv["loading_screens_2k"]),
        "p5_event_banners_640x256": len(full_m["p5_events_43"]),
    }
    (HERE / "post_promotion_audit.json").write_text(json.dumps(summary, indent=2), encoding="utf-8")
    print(json.dumps(summary, indent=2))


if __name__ == "__main__":
    main()
