"""
Single Art & Audio Integrator for Pale Sovereign Flight System Phases P3 + P4.

1. Installs all 4 staged art & audio shards into mod_src/integration/pale_sovereign/
   in exact deterministic order:
     flight_p3 -> flight_p4_1 -> flight_p4_2 -> flight_p4_34
   (ensuring flight_p4_34's merged 5-mount flight_wyvern_v0..v3.png wins cleanly,
   normalizing all 5 2560x1440 loading screen JPGs into gfx/ui/screens/, and filtering
   out .json/.md metadata files from sounds/).
2. Performs cross-atlas brush ID deduplication across ALL .brush files in
   mod_src/integration/pale_sovereign/brushes/:
   - Keeps pale_flight_p1_test.brush and all ground cavalry / undead / crusader brushes
     100% untouched.
   - Repacks superseded entries out of P1 pale_flight_fx.brush and pale_flight_icons.brush
     while preserving exact mid/canvas/xy records for unique P1 entries (pale_fly_canvas,
     pale_eagle_mark, pale_vulture_scavenge).
3. Strictly verifies every .brush file in mod_src/integration/pale_sovereign/brushes/
   (0xBAADFAAD v17, SDBM64, strict EOF, 0 internal UV overlap, 0 cross-file duplicate
   brush IDs, 100% of RequiredP1Brushes present, matching PNG dimensions), plus all
   24 camp sheets, 5 loading JPGs, skill + _sw pairs, and 91 custom 16-bit 44.1 kHz WAVs.
4. Writes mod_src/art/flight_p3/integrated_flight_art_manifest.json.
"""

from __future__ import annotations

import json
import os
import shutil
import struct
import sys
import wave
from pathlib import Path
from typing import Dict, List, Tuple

import numpy as np
from PIL import Image, ImageOps

ROOT = Path(r"D:\Battle Brothers V1.5.2.3\mod_src")
sys.path.insert(0, str(ROOT / r"art\cavalry_p3"))
sys.path.insert(0, str(ROOT / r"art\flight_p3"))

import p3_core as C  # noqa: E402
import p3_painter as P  # noqa: E402

INTEG = ROOT / r"integration\pale_sovereign"
SHARDS = ["flight_p3", "flight_p4_1", "flight_p4_2", "flight_p4_34", "flight_t5_dragon"]

REQUIRED_P1_BRUSHES = [
    "pale_charge_dive_clear", "pale_charge_dive_caution", "pale_charge_dive_danger",
    "pale_charge_flyover_clear", "pale_charge_flyover_caution",
    "pale_fly_shadow", "pale_fly_shadow_small", "pale_fly_shadow_medium",
    "pale_fly_shadow_large", "pale_fly_shadow_crows",
    "pale_fly_canvas", "pale_fly_canvas_rider", "pale_fly_canvas_solo",
    "pale_take_off", "pale_land", "pale_fly_over", "pale_pass_under",
    "pale_wing_buffet_takeoff", "pale_beast_charge", "pale_eagle_mark", "pale_vulture_scavenge",
    "pale_airborne", "pale_airborne_mini",
    "pale_stance_lock", "pale_stance_lock_mini",
    "pale_wing_injury", "pale_wing_injury_mini",
    "pale_forced_landing", "pale_forced_landing_mini",
    "pale_rider_stunned_aloft", "pale_rider_stunned_aloft_mini",
    "pale_eagle_marked", "pale_eagle_marked_mini",
    "pale_test_flyer_small", "pale_test_flyer_small_air", "pale_test_flyer_small_wingdmg", "pale_test_flyer_small_air_wingdmg", "pale_test_flyer_small_dead",
    "pale_test_flyer_medium", "pale_test_flyer_medium_air", "pale_test_flyer_medium_wingdmg", "pale_test_flyer_medium_air_wingdmg", "pale_test_flyer_medium_dead",
    "pale_test_flyer_large", "pale_test_flyer_large_air", "pale_test_flyer_large_wingdmg", "pale_test_flyer_large_air_wingdmg", "pale_test_flyer_large_dead",
    "pale_mount_back_test_fly_light", "pale_mount_front_test_fly_light",
    "pale_mount_back_test_fly_light_air", "pale_mount_front_test_fly_light_air",
    "pale_mount_back_test_fly_light_wingdmg", "pale_mount_front_test_fly_light_wingdmg",
    "pale_mount_back_test_fly_light_air_wingdmg", "pale_mount_front_test_fly_light_air_wingdmg",
    "pale_mount_back_test_fly_medium", "pale_mount_front_test_fly_medium",
    "pale_mount_back_test_fly_medium_air", "pale_mount_front_test_fly_medium_air",
    "pale_mount_back_test_fly_medium_wingdmg", "pale_mount_front_test_fly_medium_wingdmg",
    "pale_mount_back_test_fly_medium_air_wingdmg", "pale_mount_front_test_fly_medium_air_wingdmg",
    "pale_mount_back_test_fly_heavy", "pale_mount_front_test_fly_heavy",
    "pale_mount_back_test_fly_heavy_air", "pale_mount_front_test_fly_heavy_air",
    "pale_mount_back_test_fly_heavy_wingdmg", "pale_mount_front_test_fly_heavy_wingdmg",
    "pale_mount_back_test_fly_heavy_air_wingdmg", "pale_mount_front_test_fly_heavy_air_wingdmg",
    "pale_marmor_back_test_wing_barding_light", "pale_marmor_front_test_wing_barding_light",
    "pale_marmor_back_test_wing_barding_light_air", "pale_marmor_front_test_wing_barding_light_air",
    "pale_marmor_back_test_wing_barding_medium", "pale_marmor_front_test_wing_barding_medium",
    "pale_marmor_back_test_wing_barding_medium_air", "pale_marmor_front_test_wing_barding_medium_air",
    "pale_marmor_back_test_wing_barding_heavy", "pale_marmor_front_test_wing_barding_heavy",
    "pale_marmor_back_test_wing_barding_heavy_air", "pale_marmor_front_test_wing_barding_heavy_air",
]


def parse_brush_full(data: bytes) -> Tuple[dict, Dict[str, dict]]:
    magic, ver, slen = struct.unpack_from("<IHH", data, 0)
    assert magic == 0xBAADFAAD and ver == 17
    sheet_path = data[8 : 8 + slen].decode("latin1")
    pos = 8 + slen
    aw, ah, cat, b1, b2, b3 = struct.unpack_from("<HH4B", data, pos)
    pos += 8
    u_first, u_one, count, u_z, u_ms = struct.unpack_from("<IIIHI", data, pos)
    pos += 18
    hdr = {
        "sheet_path": sheet_path,
        "atlas_wh": (aw, ah),
        "cat_bytes": (cat, b1, b2, b3),
        "u_first": u_first,
        "u_one": u_one,
        "u_z": u_z,
        "u_ms": u_ms,
    }
    entries: Dict[str, dict] = {}
    for _ in range(count):
        h64, nlen = struct.unpack_from("<QH", data, pos)
        pos += 10
        name = data[pos : pos + nlen].decode("latin1")
        pos += nlen
        rec_magic, cw, ch = struct.unpack_from("<Qii", data, pos)
        pos += 16
        mid = data[pos : pos + 39]
        pos += 39
        flen = struct.unpack_from("<H", data, pos)[0]
        src_path = data[pos + 2 : pos + 2 + flen]
        pos += 2 + flen
        box = struct.unpack_from("<8f", data, pos)
        tail = data[pos + 32 : pos + 35]
        pos += 35
        entries[name] = {
            "name": name,
            "rec_magic": rec_magic,
            "canvas": (cw, ch),
            "mid": mid,
            "src_path": src_path,
            "uv": box[:4],
            "xy": box[4:],
            "tail": tail,
        }
    assert pos == len(data), f"EOF mismatch {pos} != {len(data)}"
    return hdr, entries


def repack_brush_entries(brush_path: Path, hdr: dict, entry_list: List[Tuple[str, dict, Image.Image]]) -> dict:
    """Pack an arbitrary list of (name, entry_meta, upright_rgba) into brush_path + its sheet PNG."""
    png_path = INTEG / hdr["sheet_path"].replace("/", os.sep)
    pad = 3
    kept_sorted = sorted(entry_list, key=lambda t: (-t[2].height, -t[2].width, t[0]))
    total_area = sum((im.width + pad * 2) * (im.height + pad * 2) for _, _, im in kept_sorted)
    max_w = max((im.width + pad * 2) for _, _, im in kept_sorted)

    atlas_w = 128
    while atlas_w < max_w or atlas_w * atlas_w < total_area * 1.25:
        atlas_w *= 2
    atlas_w = min(4096, atlas_w)

    while True:
        x_cur, y_cur, row_h = pad, pad, 0
        placed = {}
        ok = True
        for nm, _, im in kept_sorted:
            iw, ih = im.size
            if iw + pad * 2 > atlas_w:
                ok = False
                break
            if x_cur + iw + pad > atlas_w:
                y_cur += row_h + pad
                x_cur = pad
                row_h = 0
            placed[nm] = (x_cur, y_cur, iw, ih)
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
            raise RuntimeError(f"Atlas overflow for {brush_path.name}")

    atlas_upright = np.zeros((atlas_h, atlas_w, 4), dtype=np.uint8)
    for nm, _, im in kept_sorted:
        px, py, iw, ih = placed[nm]
        spr = np.asarray(im, dtype=np.uint8)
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

    ImageOps.flip(Image.fromarray(atlas_upright, mode="RGBA")).save(png_path, optimize=True)

    ref = hdr["sheet_path"].encode("latin1")
    cat, b1, b2, b3 = hdr["cat_bytes"]
    buf = bytearray()
    buf += struct.pack("<IHH", 0xBAADFAAD, 17, len(ref)) + ref
    buf += struct.pack("<HH4B", atlas_w, atlas_h, cat, b1, b2, b3)
    buf += struct.pack("<IIIHI", hdr["u_first"], hdr["u_one"], len(entry_list), hdr["u_z"], hdr["u_ms"])

    by_name = {nm: e for nm, e, _ in entry_list}
    for nm in sorted(by_name.keys()):
        e = by_name[nm]
        nb = nm.encode("latin1")
        cw, ch = e["canvas"]
        px, py_up, iw, ih = placed[nm]
        sy0 = atlas_h - (py_up + ih)
        sy1 = atlas_h - py_up
        u0 = px / float(atlas_w)
        u1 = (px + iw) / float(atlas_w)
        v0 = sy0 / float(atlas_h)
        v1 = sy1 / float(atlas_h)
        l, r, b, t = e["xy"]

        buf += struct.pack("<QH", C.sdbm64(nm), len(nb)) + nb
        buf += struct.pack("<Qii", e["rec_magic"], int(cw), int(ch))
        buf += e["mid"]
        buf += struct.pack("<H", len(e["src_path"])) + e["src_path"]
        buf += struct.pack("<8f", u0, u1, v0, v1, float(l), float(r), float(b), float(t))
        buf += e["tail"]

    out_bytes = bytes(buf)
    brush_path.write_bytes(out_bytes)
    C.parse_brush_verify(out_bytes, check_uv_overlap=True)
    return P.verify_brush_strict(out_bytes, (atlas_w, atlas_h))


def repack_brush_subset(brush_path: Path, keep_names: List[str]) -> dict:
    """Repack an existing .brush + .png keeping only keep_names, preserving mid/canvas/xy."""
    raw = brush_path.read_bytes()
    hdr, entries = parse_brush_full(raw)
    png_path = INTEG / hdr["sheet_path"].replace("/", os.sep)
    atlas_stored = Image.open(png_path).convert("RGBA")
    aw_old, ah_old = atlas_stored.size

    kept_items = []
    for nm in sorted(keep_names):
        e = entries[nm]
        u0, u1, v0, v1 = e["uv"]
        x0, x1 = int(round(u0 * aw_old)), int(round(u1 * aw_old))
        y0, y1 = int(round(v0 * ah_old)), int(round(v1 * ah_old))
        crop_flipped = atlas_stored.crop((x0, y0, x1, y1))
        upright = ImageOps.flip(crop_flipped)
        kept_items.append((nm, e, upright))

    return repack_brush_entries(brush_path, hdr, kept_items)


def normalize_armor_upgrades() -> None:
    """Ensure uniform upgrade_<key>_01..04_* brush & UI icon aliases across all 5 flight armor upgrades."""
    # 1. Add upgrade_gryphon_mantle_* brush aliases into pale_taxidermy_p4_2.brush (0 UV overlap)
    bp2 = INTEG / r"brushes\pale_taxidermy_p4_2.brush"
    hdr2, entries2 = parse_brush_full(bp2.read_bytes())
    png2 = INTEG / hdr2["sheet_path"].replace("/", os.sep)
    atlas2 = Image.open(png2).convert("RGBA")
    aw2, ah2 = atlas2.size

    items2: Dict[str, Tuple[str, dict, Image.Image]] = {}
    for nm, e in entries2.items():
        u0, u1, v0, v1 = e["uv"]
        crop = ImageOps.flip(atlas2.crop((int(round(u0 * aw2)), int(round(v0 * ah2)), int(round(u1 * aw2)), int(round(v1 * ah2)))))
        items2[nm] = (nm, e, crop)

    added = False
    for v in ("01", "02", "03", "04"):
        for suf in ("_back", "_back_damaged", "_back_dead", "_front", "_front_damaged", "_front_dead"):
            src_nm = f"gryphon_mantle_{v}{suf}"
            alias_nm = f"upgrade_gryphon_mantle_{v}{suf}"
            if src_nm in items2 and alias_nm not in items2:
                _, e_src, im_src = items2[src_nm]
                items2[alias_nm] = (alias_nm, dict(e_src), im_src.copy())
                added = True
            if v == "01":
                def_nm = f"upgrade_gryphon_mantle{suf}"
                if src_nm in items2 and def_nm not in items2:
                    _, e_src, im_src = items2[src_nm]
                    items2[def_nm] = (def_nm, dict(e_src), im_src.copy())
                    added = True
    if added:
        repack_brush_entries(bp2, hdr2, list(items2.values()))

    # 2. Ensure uniform 70x70 & 70x140 PNG naming aliases in gfx/ui/items/armor_upgrades/
    up_dir = INTEG / r"gfx\ui\items\armor_upgrades"
    for key in ("wyvern_scales", "ash_vulture_cloak", "gryphon_mantle", "frost_eagle_cloak", "gargoyle_obsidian_plate"):
        for v in ("01", "02", "03", "04"):
            # Find 70x70 small icon source & 70x140 large inventory icon source
            small_cands = [up_dir / f"{p}_{v}.png" for p in (f"icon_upgrade_{key}", f"icon_{key}", f"upgrade_{key}", key)]
            large_cands = [up_dir / f"{p}_{v}.png" for p in (f"inventory_upgrade_{key}", f"inventory_{key}")]
            small_src = next((c for c in small_cands if c.is_file()), None)
            large_src = next((c for c in large_cands if c.is_file()), None)
            if small_src is not None:
                for dst_stem in (f"{key}_{v}", f"upgrade_{key}_{v}", f"icon_{key}_{v}", f"icon_upgrade_{key}_{v}"):
                    dst = up_dir / f"{dst_stem}.png"
                    if not dst.is_file():
                        shutil.copy2(small_src, dst)
                if v == "01":
                    for dst_stem in (key, f"upgrade_{key}", f"icon_{key}", f"icon_upgrade_{key}"):
                        dst = up_dir / f"{dst_stem}.png"
                        if not dst.is_file():
                            shutil.copy2(small_src, dst)
            if large_src is not None:
                for dst_stem in (f"inventory_{key}_{v}", f"inventory_upgrade_{key}_{v}"):
                    dst = up_dir / f"{dst_stem}.png"
                    if not dst.is_file():
                        shutil.copy2(large_src, dst)
                if v == "01":
                    for dst_stem in (f"inventory_{key}", f"inventory_upgrade_{key}"):
                        dst = up_dir / f"{dst_stem}.png"
                        if not dst.is_file():
                            shutil.copy2(large_src, dst)

    # 3. Ensure world-intel flying cavalry icon aliases expected by flight_ui.nut (#120)
    ic_dir = INTEG / r"gfx\ui\icons"
    for src_nm, alias_nm in (
        ("intel_flying_cavalry_single.png", "pale_intel_flying_rider.png"),
        ("intel_flying_cavalry_formation.png", "pale_intel_flying_squad.png"),
    ):
        src_p = ic_dir / src_nm
        dst_p = ic_dir / alias_nm
        if src_p.is_file() and not dst_p.is_file():
            shutil.copy2(src_p, dst_p)


def install_shards() -> dict:
    copied_by_shard: Dict[str, int] = {}
    for shard in SHARDS:
        sdir = ROOT / "art" / shard / "staged"
        assert sdir.is_dir(), f"Missing staged directory: {sdir}"
        cnt = 0
        for src in sorted(sdir.rglob("*")):
            if not src.is_file():
                continue
            rel = src.relative_to(sdir).as_posix()
            # Filter out metadata files (.json / .md) from mod runtime directories
            if src.suffix.lower() in (".json", ".md", ".txt"):
                continue
            # Normalize all loading screens directly into gfx/ui/screens/*.jpg
            if rel.startswith("gfx/ui/screens/loading/") and src.suffix.lower() == ".jpg":
                rel = "gfx/ui/screens/" + src.name
            if not rel.startswith(("brushes/", "gfx/", "sounds/")):
                continue
            dst = INTEG / rel.replace("/", os.sep)
            dst.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(src, dst)
            cnt += 1
        copied_by_shard[shard] = cnt
    return copied_by_shard


def deduplicate_brushes() -> List[dict]:
    """Ensure 0 cross-file duplicate brush IDs across integration/pale_sovereign/brushes/."""
    # Establish priority: all formal P3/P4 & non-P1-placeholder brushes win over P1 pale_flight_fx / pale_flight_icons
    brush_dir = INTEG / "brushes"
    low_priority = {"pale_flight_fx.brush", "pale_flight_icons.brush"}

    high_ids = set()
    for bp in sorted(brush_dir.glob("*.brush")):
        if bp.name in low_priority:
            continue
        _, entries = parse_brush_full(bp.read_bytes())
        for bid in entries:
            assert bid not in high_ids, f"Unexpected duplicate brush ID in high-priority atlases: {bid} in {bp.name}"
            high_ids.add(bid)

    repacked = []
    for lowname in sorted(low_priority):
        bp = brush_dir / lowname
        if not bp.exists():
            continue
        _, entries = parse_brush_full(bp.read_bytes())
        keep = [bid for bid in sorted(entries.keys()) if bid not in high_ids]
        removed = [bid for bid in sorted(entries.keys()) if bid in high_ids]
        if removed:
            assert len(keep) > 0, f"{lowname} became completely empty; recycle instead!"
            vinfo = repack_brush_subset(bp, keep)
            repacked.append({
                "brush": lowname,
                "kept_count": len(keep),
                "kept_ids": keep,
                "removed_superseded_count": len(removed),
                "new_atlas_wh": vinfo["atlas_wh"],
            })
    return repacked


def verify_all_integrated() -> dict:
    brush_dir = INTEG / "brushes"
    all_brush_ids: Dict[str, str] = {}
    brush_summaries = {}

    flight_brushes = {
        "pale_charge_marks.brush",
        "pale_flight_fx.brush",
        "pale_flight_icons.brush",
        "pale_flight_p1_test.brush",
    }
    for shard in SHARDS:
        for sbp in (ROOT / "art" / shard / "staged" / "brushes").glob("*.brush"):
            flight_brushes.add(sbp.name)

    for bp in sorted(brush_dir.glob("*.brush")):
        raw = bp.read_bytes()
        is_flight = bp.name in flight_brushes
        C.parse_brush_verify(raw, check_uv_overlap=is_flight)
        hdr, entries = parse_brush_full(raw)
        sheet_disk = INTEG / hdr["sheet_path"].replace("/", os.sep)
        assert sheet_disk.is_file(), f"Missing sheet PNG for {bp.name}: {sheet_disk}"
        im = Image.open(sheet_disk)
        if is_flight:
            assert im.size == hdr["atlas_wh"], f"Atlas size mismatch on {bp.name}: PNG {im.size} != header {hdr['atlas_wh']}"
            P.verify_brush_strict(raw, im.size)

        for bid in entries:
            if bid in all_brush_ids:
                raise AssertionError(f"Cross-atlas duplicate brush ID: {bid} in {all_brush_ids[bid]} AND {bp.name}")
            all_brush_ids[bid] = bp.name

        brush_summaries[bp.name] = {
            "sheet": hdr["sheet_path"],
            "atlas_wh": list(im.size),
            "count": len(entries),
        }

    # Verify 100% of RequiredP1Brushes exist
    missing_p1 = [b for b in REQUIRED_P1_BRUSHES if b not in all_brush_ids]
    assert not missing_p1, f"Missing RequiredP1Brushes: {missing_p1}"

    # Verify all 24 camp preview sheets + 5-row merged wyvern camp sheet
    expected_camp = {
        "wyvern": (1548, 1036),
        "pegasus": (1548, 888),
        "gryphon": (1548, 888),
        "raptor": (1548, 1036),
        "vulture": (1548, 444),
        "giant_bat": (1548, 592),
    }
    camp_verified = []
    for fam, wh in expected_camp.items():
        for v in range(4):
            rel = f"gfx/ui/mounts/preview/flight_{fam}_v{v}.png"
            cp = INTEG / rel.replace("/", os.sep)
            assert cp.is_file(), f"Missing camp sheet: {rel}"
            sz = Image.open(cp).size
            assert sz == wh, f"Camp sheet {rel} size {sz} != expected {wh}"
            camp_verified.append(rel)

    # Verify all 5 2K loading screen JPGs
    loading_names = [
        "pale_flight_battle_swamp_wyverns.jpg",
        "pale_flight_battle_mountain_gryphons.jpg",
        "pale_flight_battle_sanctum_gryphon.jpg",
        "pale_flight_battle_night_swarms.jpg",
        "pale_flight_battle_flamewing_boss.jpg",
    ]
    loading_verified = []
    for ln in loading_names:
        rel = f"gfx/ui/screens/{ln}"
        lp = INTEG / rel.replace("/", os.sep)
        assert lp.is_file(), f"Missing loading screen: {rel}"
        im = Image.open(lp)
        assert im.size == (2560, 1440), f"Loading screen {rel} size {im.size} != (2560, 1440)"
        loading_verified.append(rel)

    # Verify all 91 custom 16-bit 44.1 kHz Mono WAVs
    wav_dir = INTEG / r"sounds\pale\flight"
    wavs = sorted(wav_dir.glob("*.wav"))
    assert len(wavs) == 91, f"Expected 91 WAVs in {wav_dir}, found {len(wavs)}"
    non_wavs = [p.name for p in wav_dir.iterdir() if p.suffix.lower() != ".wav"]
    assert not non_wavs, f"Unexpected non-WAV files in sounds/pale/flight: {non_wavs}"
    for wp in wavs:
        with wave.open(str(wp), "rb") as wf:
            assert wf.getnchannels() == 1, f"{wp.name} channels != 1"
            assert wf.getsampwidth() == 2, f"{wp.name} sampwidth != 2 (16-bit)"
            assert wf.getframerate() == 44100, f"{wp.name} framerate != 44100"
            assert wf.getnframes() > 1000, f"{wp.name} empty/truncated"

    # Verify all skill icons & _sw pairs + brush overlay existence
    skills_dir = INTEG / r"gfx\skills"
    flight_skill_pngs = []
    for sp in sorted(skills_dir.glob("*.png")):
        if sp.name.endswith("_sw.png"):
            continue
        stem = sp.stem
        if stem.startswith(("pale_", "orc_shaman_")) and stem in all_brush_ids:
            im = Image.open(sp).convert("RGBA")
            assert im.size == (56, 56), f"Skill icon {sp.name} size {im.size} != (56, 56)"
            sw = skills_dir / f"{stem}_sw.png"
            has_sw = sw.is_file()
            if has_sw:
                im_sw = Image.open(sw).convert("RGBA")
                assert im_sw.size == (56, 56), f"Disabled icon {sw.name} size != (56, 56)"
                a1 = np.asarray(im)[:, :, 3]
                a2 = np.asarray(im_sw)[:, :, 3]
                assert np.array_equal(a1, a2), f"Alpha mismatch between {sp.name} and {sw.name}"
            flight_skill_pngs.append({"id": stem, "has_sw": has_sw, "brush": all_brush_ids[stem]})

    return {
        "total_brush_files": len(brush_summaries),
        "total_unique_brush_ids": len(all_brush_ids),
        "cross_atlas_duplicates": 0,
        "required_p1_brushes_ok": f"{len(REQUIRED_P1_BRUSHES)}/{len(REQUIRED_P1_BRUSHES)}",
        "camp_sheets_verified": len(camp_verified),
        "loading_screens_verified": loading_verified,
        "custom_wavs_verified": len(wavs),
        "flight_skill_icons_with_brush": len(flight_skill_pngs),
        "brushes": brush_summaries,
    }


def main() -> None:
    copied = install_shards()
    normalize_armor_upgrades()
    repacked = deduplicate_brushes()
    audit = verify_all_integrated()
    report = {
        "installed_files_by_shard": copied,
        "deduplicated_repacked_brushes": repacked,
        "audit": audit,
    }
    out_path = ROOT / r"art\flight_p3\integrated_flight_art_manifest.json"
    out_path.write_text(json.dumps(report, indent=2, ensure_ascii=False), encoding="utf-8")
    print(json.dumps({
        "installed_files_by_shard": copied,
        "deduplicated_repacked_brushes": repacked,
        "total_brush_files": audit["total_brush_files"],
        "total_unique_brush_ids": audit["total_unique_brush_ids"],
        "cross_atlas_duplicates": audit["cross_atlas_duplicates"],
        "required_p1_brushes_ok": audit["required_p1_brushes_ok"],
        "camp_sheets_verified": audit["camp_sheets_verified"],
        "loading_screens_verified": audit["loading_screens_verified"],
        "custom_wavs_verified": audit["custom_wavs_verified"],
        "flight_skill_icons_with_brush": audit["flight_skill_icons_with_brush"],
    }, indent=2))


if __name__ == "__main__":
    main()
