r"""
Wave-4 Contact Sheet Builder (`mod_src/art/flight_proof/build_wave4_contact_sheet.py`).

Renders all 43/43 calibrated `640x256` (5:2 Progressive 4:4:4 JPG) Phase P5 narrative event banners
from `mod_src/art/flight_p5_banners/staged_nb/gfx/ui/events/pale/*.jpg` onto a single `5 cols x 9 rows`
proof sheet (`wave4_p5_banners_proof.png`) with §1.7.12 `MedY`, `p90-p10`, and `LapRMS` metrics.
"""

from __future__ import annotations

import argparse
import json
from pathlib import Path

from PIL import Image, ImageDraw

ROOT = Path(r"D:\Battle Brothers V1.5.2.3")
HERE = Path(__file__).resolve().parent
P5_STG = ROOT / r"mod_src\art\flight_p5_banners\staged_nb"


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--copy-dir", action="append", default=[])
    args = ap.parse_args()

    manifest = json.loads((HERE / "full_repaint_manifest.json").read_text(encoding="utf-8"))
    events_43 = manifest["p5_events_43"]
    audit = json.loads((P5_STG / "nb_repack_audit.json").read_text(encoding="utf-8"))
    metrics_map = audit["calibrated_metrics"]
    assert len(metrics_map) == 43, f"Expected 43 calibrated banners, got {len(metrics_map)}"

    cols, rows = 5, 9
    thumb_w, thumb_h = 600, 240
    pad_x, pad_y = 22, 46
    W = 36 + cols * (thumb_w + pad_x)
    H = 68 + rows * (thumb_h + pad_y)

    sheet = Image.new("RGB", (W, H), (22, 24, 24))
    d = ImageDraw.Draw(sheet)
    d.text(
        (24, 18),
        "WAVE 4 NANO BANANA VERIFICATION SHEET - ALL 43/43 P5 NARRATIVE EVENT BANNERS (640x256 Progressive 4:4:4 JPG, S1.7.12 Oil-Softness Calibrated: Span 80-112, LapRMS 35-45, 0 Collage)",
        fill=(244, 234, 206),
    )

    for idx, ev in enumerate(events_43):
        bf = ev["banner_file"]
        jp = P5_STG / "gfx/ui/events/pale" / bf
        assert jp.is_file(), f"Missing calibrated banner JPG: {jp}"
        im = Image.open(jp).convert("RGB")
        assert im.size == (640, 256), f"{bf} size {im.size} != (640, 256)"

        c = idx % cols
        r = idx // cols
        x0 = 24 + c * (thumb_w + pad_x)
        y0 = 56 + r * (thumb_h + pad_y)
        d.rectangle([x0 - 2, y0 - 2, x0 + thumb_w + 2, y0 + thumb_h + 26], fill=(36, 36, 34), outline=(104, 96, 82))
        sheet.paste(im.resize((thumb_w, thumb_h), Image.Resampling.LANCZOS), (x0, y0))
        m = metrics_map[bf]
        lbl = f"#{idx + 1:02d} {bf} | MedY={m['median_y']} Span={m['p90_p10']} Lap={m['lap_rms']}"
        d.text((x0 + 6, y0 + thumb_h + 6), lbl, fill=(224, 236, 206))

    out = HERE / "wave4_p5_banners_proof.png"
    sheet.save(out, optimize=True)
    for cdir in args.copy_dir:
        Path(cdir).mkdir(parents=True, exist_ok=True)
        sheet.save(Path(cdir) / out.name, optimize=True)
    print(f"Saved -> {out} ({out.stat().st_size} bytes)")


if __name__ == "__main__":
    main()
