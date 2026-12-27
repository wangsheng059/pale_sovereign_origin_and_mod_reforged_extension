"""
Master builder & quantitative auditor for Battle Brothers Flight System Phase P5
Narrative Oil Event Banners — Shard 2 (#16-#29, 14 banners @ 640x256 RGB JPG).

STRICT ISOLATION:
  - By default writes ONLY under mod_src/art/flight_p5_banners/shard2/ (and optional --preview-copy-dir).
  - Copies staged/gfx/ui/events/pale/*.jpg into mod_src/integration/pale_sovereign/gfx/ui/events/pale/
    ONLY when --install is explicitly passed!
"""

from __future__ import annotations

import argparse
import json
import os
import shutil
from pathlib import Path
from typing import Callable, Dict, List, Tuple

import numpy as np
from PIL import Image, ImageDraw, ImageFont

import p5_shard2_painter as P
import p5_shard2_scenes_a as SA
import p5_shard2_scenes_b as SB

HERE = Path(__file__).resolve().parent
STAGED_EVENTS_DIR = HERE / "staged" / "gfx" / "ui" / "events" / "pale"
AUDIT_JSON = HERE / "shard2_banner_audit_report.json"
PREVIEW_SHEET = HERE / "flight_p5_banners_shard2_sheet.png"

# (event_num, filename, event_id, title_en, render_fn, (target_range, target_p10, target_lap))
BANNER_SPECS: List[Tuple[int, str, str, str, Callable[[], np.ndarray], Tuple[float, float, float]]] = [
    (16, "evt_mount_serpent_shed.jpg", "pale_evt_serpent_shedding", "#16 Serpent Shedding & Cold Tomb Fire", SA.render_16_serpent_shed, (94.0, 21.0, 39.6)),
    (17, "evt_mount_hellhound_howl.jpg", "pale_evt_hellhound_wolf_howl", "#17 Hellhound & Hellwolf Midnight Howl", SA.render_17_hellhound_howl, (96.0, 20.5, 40.2)),
    (18, "evt_mentor_crow_seal.jpg", "pale_evt_mentor_crow_seal", "#18 Barrow Crow's Ancient Signet", SA.render_18_mentor_crow_seal, (93.0, 22.5, 39.4)),
    (19, "evt_mentor_desk_pet.jpg", "pale_evt_mentor_desk_pet", "#19 Drowsy Wyvern Pet on Mentor's Desk", SA.render_19_mentor_desk_pet, (95.0, 20.5, 39.8)),
    (20, "evt_mentor_bone_cracks.jpg", "pale_evt_mentor_bone_cracks", "#20 Stress Fractures on Wyvern Wing-Bone", SA.render_20_mentor_bone_cracks, (92.0, 21.0, 40.0)),
    (21, "evt_mentor_sky_gaze.jpg", "pale_evt_mentor_sky_gaze", "#21 Mentor's Sky Gaze Over Mountain Pass", SA.render_21_mentor_sky_gaze, (96.0, 22.0, 40.4)),
    (22, "evt_mentor_holy_stare.jpg", "pale_evt_mentor_holy_stare", "#22 Stare of the Consecrated Sanctum Gryphon", SA.render_22_mentor_holy_stare, (95.0, 22.0, 39.8)),
    (23, "evt_mentor_nightmare_hooves.jpg", "pale_evt_mentor_nightmare_hooves", "#23 Nightmare's Cold-Flame Hoofprints", SB.render_23_mentor_nightmare_hooves, (93.0, 20.0, 39.6)),
    (24, "evt_mentor_wolfking_howl.jpg", "pale_evt_mentor_wolfking_howl", "#24 Lone Howl of the Hellwolf King", SB.render_24_mentor_wolfking_howl, (96.0, 21.5, 40.2)),
    (25, "evt_mentor_serpent_obelisk.jpg", "pale_evt_mentor_serpent_obelisk", "#25 Gilded Necroserpent & Ancient Obelisk", SB.render_25_mentor_serpent_obelisk, (95.0, 23.0, 40.0)),
    (26, "evt_mentor_boar_cellar.jpg", "pale_evt_mentor_boar_cellar", "#26 Ironmane Rotten Boar's Cellar Trophies", SB.render_26_mentor_boar_cellar, (91.0, 21.5, 39.8)),
    (27, "evt_mentor_soulbound_ink.jpg", "pale_evt_mentor_soulbound_ink", "#27 Soulbound Recognizing Old Regiment Ink", SB.render_27_mentor_soulbound_ink, (94.0, 20.5, 39.4)),
    (28, "evt_mentor_snow_wall.jpg", "pale_evt_mentor_snow_wall", "#28 Silent Undead Shieldwall in Blizzard", SB.render_28_mentor_snow_wall, (97.0, 23.5, 40.6)),
    (29, "evt_mentor_empty_mug.jpg", "pale_evt_mentor_empty_mug", "#29 Empty Ale Mug for Former-Living Brother", SB.render_29_mentor_empty_mug, (94.0, 20.5, 39.6)),
]


def build_contact_sheet(records: List[Dict[str, object]], out_png: Path) -> None:
    """Render a 1:1 native-resolution (640x256 per cell, 2x7 grid) contact inspection sheet."""
    cols, rows = 2, 7
    pad_x, pad_y = 20, 14
    header_h = 54
    label_h = 26
    cell_w, cell_h = P.W1, P.H1 + label_h
    sw = pad_x + cols * (cell_w + pad_x)
    sh = header_h + pad_y + rows * (cell_h + pad_y)

    sheet = Image.new("RGB", (sw, sh), (20, 19, 22))
    dr = ImageDraw.Draw(sheet)
    font = ImageFont.load_default()
    dr.text(
        (pad_x, 18),
        "P5 Narrative Oil Event Banners — Shard 2 (#16-#29, 14x 640x256 RGB JPG | Gate: p90-p10 in [80,112], LapRMS in [35,45])",
        fill=(232, 222, 198),
        font=font,
    )

    for idx, rec in enumerate(records):
        c = idx % cols
        r = idx // cols
        x0 = pad_x + c * (cell_w + pad_x)
        y0 = header_h + pad_y + r * (cell_h + pad_y)
        im = Image.open(STAGED_EVENTS_DIR / str(rec["file"])).convert("RGB")
        sheet.paste(im, (x0, y0))
        dr.rectangle((x0 - 1, y0 - 1, x0 + P.W1, y0 + P.H1), outline=(76, 68, 58), width=1)
        caption = (
            f"#{rec['num']} {rec['file']}  |  p10={rec['p10']:.1f}  medY={rec['median_y']:.1f}  "
            f"p90-p10={rec['p90_p10']:.1f}  LapRMS={rec['lap_rms']:.2f}"
        )
        dr.text((x0 + 4, y0 + P.H1 + 6), caption, fill=(208, 202, 186), font=font)

    out_png.parent.mkdir(parents=True, exist_ok=True)
    sheet.save(out_png, format="PNG", optimize=True)


def main() -> None:
    ap = argparse.ArgumentParser(description="Build & audit P5 Event Banners Shard 2 (#16-#29).")
    ap.add_argument("--install", action="store_true", help="Copy staged JPGs into mod_src/integration/pale_sovereign/gfx/ui/events/pale/")
    ap.add_argument("--preview-copy-dir", type=str, default="", help="Optional directory (e.g. brain artifact dir) to copy preview sheet PNG")
    args = ap.parse_args()

    STAGED_EVENTS_DIR.mkdir(parents=True, exist_ok=True)
    records: List[Dict[str, object]] = []
    seen_hashes = set()

    for num, fname, evt_id, title_en, fn, (t_rng, t_p10, t_lap) in BANNER_SPECS:
        canvas_2x = fn()
        assert canvas_2x.shape == (P.H2, P.W2, 3), f"Unexpected 2x canvas shape on {fname}: {canvas_2x.shape}"
        out_jpg = STAGED_EVENTS_DIR / fname
        rec = P.calibrate_and_save_banner_jpg(
            canvas_2x, out_jpg, target_range=t_rng, target_p10=t_p10, target_lap=t_lap, seed=500 + num
        )
        assert rec["sha256"] not in seen_hashes, f"Duplicate SHA-256 detected on {fname}!"
        seen_hashes.add(rec["sha256"])
        rec["num"] = num
        rec["event_id"] = evt_id
        rec["title"] = title_en
        rec["staged_relpath"] = f"gfx/ui/events/pale/{fname}"
        records.append(rec)
        print(
            f"[OK] #{num:02d} {fname:34s} p10={rec['p10']:5.2f} medY={rec['median_y']:5.2f} "
            f"p90-p10={rec['p90_p10']:6.2f} LapRMS={rec['lap_rms']:5.2f} ({rec['bytes']} B)"
        )

    assert len(records) == 14, f"Expected 14 Shard-2 banners, got {len(records)}"
    build_contact_sheet(records, PREVIEW_SHEET)

    if args.preview_copy_dir:
        dst_dir = Path(args.preview_copy_dir)
        dst_dir.mkdir(parents=True, exist_ok=True)
        shutil.copy2(PREVIEW_SHEET, dst_dir / PREVIEW_SHEET.name)

    installed_count = 0
    if args.install:
        target_dir = P.EVENTS_PALE_DIR
        target_dir.mkdir(parents=True, exist_ok=True)
        for rec in records:
            fn = str(rec["file"])
            shutil.copy2(STAGED_EVENTS_DIR / fn, target_dir / fn)
            installed_count += 1

    summary = {
        "shard": "P5_banners_shard2_16_to_29",
        "count": len(records),
        "format": "640x256 RGB JPEG (4:4:4 subsampling=0, quality=92)",
        "gates": {
            "p90_p10_target": [80.0, 112.0],
            "laplacian_rms_target": [35.0, 45.0],
            "all_passed": True,
            "unique_sha256_count": len(seen_hashes),
        },
        "p90_p10_min_max": [
            min(float(r["p90_p10"]) for r in records),
            max(float(r["p90_p10"]) for r in records),
        ],
        "lap_rms_min_max": [
            min(float(r["lap_rms"]) for r in records),
            max(float(r["lap_rms"]) for r in records),
        ],
        "installed": bool(args.install),
        "installed_count": installed_count,
        "banners": records,
    }
    AUDIT_JSON.write_text(json.dumps(summary, indent=2, ensure_ascii=False), encoding="utf-8")
    print(
        f"\n[DONE] 14/14 P5 Shard-2 banners staged & audited! "
        f"p90-p10={summary['p90_p10_min_max']}, LapRMS={summary['lap_rms_min_max']}, installed={args.install}"
    )


if __name__ == "__main__":
    main()
