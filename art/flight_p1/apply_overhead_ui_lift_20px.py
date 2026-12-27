r"""
Idempotent `+20.0 px` Global Tactical Overhead HP Bar / Armor Bar / `IconMini` Status Row Lift (#376)
(`mod_src/art/flight_p1/apply_overhead_ui_lift_20px.py`).

Strictly modifies/creates ONLY `.brush` files (ZERO `.nut` touches, ZERO PNG copies, ZERO `build.py audit` collisions):
  (A) Vanilla `brushes/ui.brush` Override (`mod_src/integration/pale_sovereign/brushes/ui.brush`):
      Reads fresh `brushes/ui.brush` from `data/data_001.dat` (`gfx/ui.png`, 625 records incl. multi-frame
      animated cursors) and preserves every byte verbatim except shifting float `y0 += 20.0, y1 += 20.0`
      on all 26 `entityoverlay_*` sprites and all 150 `*_mini` sprites (`176` sprites shifted).
  (B) External `output: null` Mod ZIPs (`data/*.zip` excluding `zz_local_*` / `z_tmp_*`):
      Scans all external mod `.brush` & `.nut` files for `*_mini` / `IconMini` sprites
      (`mod_reforged_assets-0.1.4.zip:brushes/rf_ui.brush` -> 60 `*_mini` sprites on `gfx/rf_ui.png`)
      and emits `mod_src/integration/pale_sovereign/brushes/pale_ext_<stem>_mini_lift.brush` containing
      only `"pale_lift_" + orig_name` sprites with freshly computed `sdbm64("pale_lift_" + orig_name)`
      and `y0 += 20.0, y1 += 20.0` (`0` PNG copy, `0` collision with `mod_reforged_assets`).
  (C) All `mod_src` Own `.brush` Files Containing `IconMini` / `*_mini` / `pale_mark_*` Sprites:
      Records original unshifted `(y0, y1)` baselines in `overhead_ui_lift_baseline.json` and deterministically
      sets `(y0, y1) = (y0_base + 20.0, y1_base + 20.0)` across all 9 `mod_src/integration/pale_sovereign/brushes/*.brush`
      files (`38` sprites: 16 `pale_*_mini` + 22 `pale_mark_*`; `0` `pale_fx_*` / `pale_hd_*` touched!)
      plus the 3 `mod_src/art/flight_*/staged_nb/brushes/pale_flight_*_icons.brush` mirrors.
"""

from __future__ import annotations

import hashlib
import json
import re
import shutil
import struct
import sys
import zipfile
from pathlib import Path
from typing import Dict, List, Set, Tuple

ROOT = Path(r"D:\Battle Brothers V1.5.2.3")
sys.path.insert(0, str(ROOT / r"mod_src\art\cavalry_p3"))

import p3_core as C  # noqa: E402

HERE = Path(__file__).resolve().parent
BASELINE_JSON = HERE / "overhead_ui_lift_baseline.json"
MOD_SRC = ROOT / "mod_src"
INTEG_BRUSHES = MOD_SRC / r"integration\pale_sovereign\brushes"
LIFT_PX = 20.0


def parse_brush_v17_exact(b: bytes) -> Tuple[bytes, str, Tuple[int, int], bytes, List[dict]]:
    """Parse any BB v17 `.brush` (single- or multi-frame) to exact EOF, keeping raw byte slices."""
    magic, ver = struct.unpack_from("<IH", b, 0)
    assert magic == 0xBAADFAAD and ver == 17, f"Bad brush header: {hex(magic)} v{ver}"
    pos = 6
    il = struct.unpack_from("<H", b, pos)[0]
    pos += 2
    img_rel = b[pos : pos + il].decode("ascii")
    pos += il
    hdr_tail = b[pos : pos + 26]
    aw, ah, b0, b1, b2, b3, i0, i1, count, h0, i2 = struct.unpack_from("<HHBBBBIIIHI", hdr_tail, 0)
    pos += 26
    header_bytes = b[:pos]

    records: List[dict] = []
    for _ in range(count):
        rec_start = pos
        hv, nl = struct.unpack_from("<QH", b, pos)
        pos += 10
        name = b[pos : pos + nl].decode("ascii")
        pos += nl
        assert hv == C.sdbm64(name), f"SDBM64 mismatch on {name}"
        meta_55 = b[pos : pos + 55]  # <Qii> (16B) + mid (39B)
        pos += 55
        num_frames = struct.unpack_from("<H", meta_55, 16 + 37)[0]
        assert num_frames >= 1, f"Bad num_frames={num_frames} on {name}"

        frames = []
        for _fi in range(num_frames):
            fl = struct.unpack_from("<H", b, pos)[0]
            pos += 2
            fname = b[pos : pos + fl].decode("ascii")
            pos += fl
            rel_uvxy = pos - rec_start
            vals = struct.unpack_from("<8f", b, pos)
            pos += 32
            frames.append({
                "fname": fname,
                "rel_uvxy": rel_uvxy,
                "uv": vals[:4],
                "xy": vals[4:],
            })
        tail3 = b[pos : pos + 3]
        pos += 3
        records.append({
            "name": name,
            "meta_55": meta_55,
            "num_frames": num_frames,
            "frames": frames,
            "tail3": tail3,
            "raw": bytearray(b[rec_start:pos]),
        })
    assert pos == len(b), f"Strict EOF failed for {img_rel}: {pos} != {len(b)}"
    return header_bytes, img_rel, (aw, ah), hdr_tail, records


def shift_record_raw_y(rec: dict, new_y_by_frame: List[Tuple[float, float]]) -> bytes:
    """Mutate ONLY float `y0, y1` inside `rec['raw']`, leaving every other byte untouched."""
    buf = bytearray(rec["raw"])
    assert len(new_y_by_frame) == len(rec["frames"])
    for fr, (ny0, ny1) in zip(rec["frames"], new_y_by_frame):
        # y0 is float #6 (+24 bytes), y1 is float #7 (+28 bytes) inside `<8f>`
        struct.pack_into("<2f", buf, fr["rel_uvxy"] + 24, float(ny0), float(ny1))
    return bytes(buf)


def build_renamed_lift_brush(img_rel: str, hdr_tail: bytes, lifted_records: List[dict], lift_px: float) -> bytes:
    """Build a valid v17 `.brush` containing ONLY `"pale_lift_" + rec["name"]` entries sorted cleanly."""
    aw, ah, b0, b1, b2, b3, i0, i1, _old_cnt, h0, i2 = struct.unpack_from("<HHBBBBIIIHI", hdr_tail, 0)
    ib = img_rel.encode("ascii")
    out = bytearray()
    out += struct.pack("<IH", 0xBAADFAAD, 17)
    out += struct.pack("<H", len(ib)) + ib
    out += struct.pack("<HHBBBBIIIHI", aw, ah, b0, b1, b2, b3, i0, i1, len(lifted_records), h0, i2)

    for rec in sorted(lifted_records, key=lambda r: "pale_lift_" + r["name"]):
        new_name = "pale_lift_" + rec["name"]
        nb = new_name.encode("ascii")
        out += struct.pack("<QH", C.sdbm64(new_name), len(nb)) + nb
        out += rec["meta_55"]
        for fr in rec["frames"]:
            fb = fr["fname"].encode("ascii")
            u0, u1, v0, v1 = fr["uv"]
            x0, x1, y0, y1 = fr["xy"]
            out += struct.pack("<H", len(fb)) + fb
            out += struct.pack("<8f", u0, u1, v0, v1, x0, x1, float(y0 + lift_px), float(y1 + lift_px))
        out += rec["tail3"]

    res = bytes(out)
    parse_brush_v17_exact(res)
    return res


def process_target_a_vanilla_ui_brush() -> dict:
    with zipfile.ZipFile(ROOT / "data/data_001.dat") as zf:
        raw_ui = zf.read("brushes/ui.brush")
    hdr_b, img_rel, wh, _, recs = parse_brush_v17_exact(raw_ui)
    assert img_rel == "gfx/ui.png"

    out = bytearray(hdr_b)
    cnt_overlay = 0
    cnt_mini = 0
    for rec in recs:
        nm = rec["name"]
        is_ov = nm.startswith("entityoverlay_")
        is_mn = nm.endswith("_mini")
        if is_ov or is_mn:
            new_ys = [(fr["xy"][2] + LIFT_PX, fr["xy"][3] + LIFT_PX) for fr in rec["frames"]]
            out += shift_record_raw_y(rec, new_ys)
            if is_ov:
                cnt_overlay += 1
            else:
                cnt_mini += 1
        else:
            out += bytes(rec["raw"])

    out_bytes = bytes(out)
    assert len(out_bytes) == len(raw_ui), f"ui.brush length changed: {len(out_bytes)} != {len(raw_ui)}"
    parse_brush_v17_exact(out_bytes)
    C.parse_brush_verify(out_bytes, check_uv_overlap=False)

    dst = INTEG_BRUSHES / "ui.brush"
    dst.write_bytes(out_bytes)
    return {
        "brush": "brushes/ui.brush",
        "sheet": img_rel,
        "atlas_wh": list(wh),
        "total_sprites": len(recs),
        "entityoverlay_lifted": cnt_overlay,
        "mini_lifted": cnt_mini,
        "bytes": len(out_bytes),
        "sha256_16": hashlib.sha256(out_bytes).hexdigest()[:16],
    }


def process_target_b_external_mod_zips() -> List[dict]:
    rx_icon_mini = re.compile(r'IconMini\s*=\s*"([^"]+)"')
    ext_mini_literals: Set[str] = set()
    zips = [
        zp for zp in sorted((ROOT / "data").glob("*.zip"))
        if not zp.name.startswith("zz_local_") and not zp.name.startswith("z_tmp_")
    ]
    for zp in zips:
        with zipfile.ZipFile(zp) as zf:
            for nm in zf.namelist():
                if nm.endswith(".nut"):
                    txt = zf.read(nm).decode("utf-8", errors="ignore")
                    for m in rx_icon_mini.finditer(txt):
                        if m.group(1) and m.group(1) != "TODO":
                            ext_mini_literals.add(m.group(1))

    written_ext: List[dict] = []
    for zp in zips:
        with zipfile.ZipFile(zp) as zf:
            for nm in sorted(zf.namelist()):
                if not (nm.startswith("brushes/") and nm.endswith(".brush")):
                    continue
                raw = zf.read(nm)
                _, img_rel, wh, hdr_tail, recs = parse_brush_v17_exact(raw)
                hits = [r for r in recs if r["name"].endswith("_mini") or r["name"] in ext_mini_literals]
                if not hits:
                    continue
                stem = Path(nm).stem
                out_name = f"pale_ext_{stem}_mini_lift.brush"
                lift_bytes = build_renamed_lift_brush(img_rel, hdr_tail, hits, LIFT_PX)
                C.parse_brush_verify(lift_bytes, check_uv_overlap=False)
                dst = INTEG_BRUSHES / out_name
                dst.write_bytes(lift_bytes)
                written_ext.append({
                    "source_zip": zp.name,
                    "source_brush": nm,
                    "output_brush": f"brushes/{out_name}",
                    "sheet": img_rel,
                    "atlas_wh": list(wh),
                    "lifted_sprites": len(hits),
                    "sample_ids": ["pale_lift_" + h["name"] for h in hits[:4]],
                    "sha256_16": hashlib.sha256(lift_bytes).hexdigest()[:16],
                })
    return written_ext


def process_target_c_mod_src_brushes() -> dict:
    # Load or record unshifted baseline `(y0, y1)` for every own `*_mini` and `pale_mark_*` sprite
    baseline: Dict[str, Dict[str, List[List[float]]]] = {}
    if BASELINE_JSON.is_file():
        baseline = json.loads(BASELINE_JSON.read_text(encoding="utf-8"))

    target_brushes = sorted(
        bp for bp in INTEG_BRUSHES.glob("*.brush")
        if bp.name != "ui.brush" and not bp.name.startswith("pale_ext_")
    )

    # Also collect all explicit IconMini literals in mod_src (excluding vanilla `status_effect_*_mini` & external `rf_*_mini`)
    rx_icon_mini = re.compile(r'IconMini\s*=\s*"([^"]+)"')
    own_mini_literals: Set[str] = set()
    for np_f in sorted(MOD_SRC.rglob("*.nut")):
        if "dist" in np_f.parts:
            continue
        txt = np_f.read_text(encoding="utf-8", errors="ignore")
        for m in rx_icon_mini.finditer(txt):
            val = m.group(1)
            if val and not val.startswith("status_effect_") and not val.startswith("rf_") and not val.startswith("perk_rf_"):
                own_mini_literals.add(val)

    modified_brushes: Dict[str, dict] = {}
    total_own_lifted = 0

    for bp in target_brushes:
        raw = bp.read_bytes()
        hdr_b, img_rel, wh, _, recs = parse_brush_v17_exact(raw)
        hits = [
            r for r in recs
            if r["name"].endswith("_mini")
            or r["name"].startswith("pale_mark_")
            or r["name"] in own_mini_literals
        ]
        if not hits:
            continue

        bkey = bp.name
        b_map = baseline.setdefault(bkey, {})
        out = bytearray(hdr_b)
        lifted_names: List[str] = []

        for rec in recs:
            nm = rec["name"]
            if nm.endswith("_mini") or nm.startswith("pale_mark_") or nm in own_mini_literals:
                # Safety guard: NEVER touch tile VFX sprites (`pale_fx_*` / `pale_hd_*`)
                assert not nm.startswith("pale_fx_") and not nm.startswith("pale_hd_"), f"Forbidden VFX brush: {nm}"
                if nm not in b_map:
                    # Verify current values are truly unshifted (`|cy| <= 3.0`) before saving baseline!
                    for fr in rec["frames"]:
                        cy = 0.5 * (fr["xy"][2] + fr["xy"][3])
                        assert abs(cy) <= 3.0, f"Refusing to record already-shifted sprite {nm} (cy={cy}) as baseline!"
                    b_map[nm] = [[float(fr["xy"][2]), float(fr["xy"][3])] for fr in rec["frames"]]

                base_ys = b_map[nm]
                new_ys = [(by0 + LIFT_PX, by1 + LIFT_PX) for by0, by1 in base_ys]
                out += shift_record_raw_y(rec, new_ys)
                lifted_names.append(nm)
                total_own_lifted += 1
            else:
                out += bytes(rec["raw"])

        out_bytes = bytes(out)
        assert len(out_bytes) == len(raw)
        parse_brush_v17_exact(out_bytes)
        C.parse_brush_verify(out_bytes, check_uv_overlap=False)
        bp.write_bytes(out_bytes)

        # Keep staged_nb mirror byte-for-byte synced if present
        for stg_bp in sorted((MOD_SRC / "art").glob(f"flight_*/staged_nb/brushes/{bp.name}")):
            shutil.copy2(bp, stg_bp)

        modified_brushes[bp.name] = {
            "sheet": img_rel,
            "lifted_count": len(lifted_names),
            "sprites": lifted_names,
            "sha256_16": hashlib.sha256(out_bytes).hexdigest()[:16],
        }

    BASELINE_JSON.write_text(json.dumps(baseline, indent=2, sort_keys=True), encoding="utf-8")
    return {"brushes_modified": len(modified_brushes), "total_sprites_lifted": total_own_lifted, "details": modified_brushes}


def main() -> None:
    res_a = process_target_a_vanilla_ui_brush()
    res_b = process_target_b_external_mod_zips()
    res_c = process_target_c_mod_src_brushes()

    report = {
        "status": "OVERHEAD_UI_LIFT_20PX_ALL_PASS",
        "lift_px": LIFT_PX,
        "target_a_vanilla_ui": res_a,
        "target_b_external_mods": res_b,
        "target_c_mod_src_own": res_c,
    }
    (HERE / "overhead_ui_lift_20px_audit.json").write_text(json.dumps(report, indent=2), encoding="utf-8")
    print(json.dumps(report, indent=2))


if __name__ == "__main__":
    main()
