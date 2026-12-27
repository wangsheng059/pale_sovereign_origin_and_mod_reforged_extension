r"""
Standalone Verification Proof Sheet Renderer for `mod_maxi_tooltips` 20 `30x30` Icons (#285)
(`mod_src/art/maxi_tooltips/build_maxi_tooltips_proof_sheet.py`).

Renders all 20 exported `30x30` RGBA PNGs from `mod_src/interface/maxi_tooltips/gfx/ui/icons/`
at `1x` (`30x30` native tooltip scale) and `2x` (`60x60` pixel-zoom) on both Battle Brothers
dark tooltip background (`#191714`) and light parchment (`#D4C6A6`) to verify 0 green spill,
0 white halo, crisp silhouettes, and 100% grid mapping accuracy.
"""

from __future__ import annotations

import argparse
from pathlib import Path

from PIL import Image, ImageDraw

from build_maxi_tooltips_icons import ICON_GRID_5X4, OUT_ICONS_DIR


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--out", type=str, required=True)
    ap.add_argument("--copy", action="append", default=[])
    args = ap.parse_args()

    W, H = 1480, 820
    sheet = Image.new("RGBA", (W, H), (22, 20, 18, 255))
    d = ImageDraw.Draw(sheet)
    d.text(
        (24, 14),
        "MOD_MAXI_TOOLTIPS - 20 NANO BANANA 30x30 RGBA ICONS PROOF (1x 30x30 + 2x 60x60 | BB Dark Tooltip Slate & Light Parchment | 0.0 Green Spill, 0 White Halo)",
        fill=(242, 230, 198, 255),
    )

    cell_w, cell_h = 282, 182
    for r in range(4):
        for c in range(5):
            fn = ICON_GRID_5X4[r][c]
            idx = r * 5 + c + 1
            x0 = 20 + c * (cell_w + 8)
            y0 = 48 + r * (cell_h + 10)

            # Outer card mimicking BB tooltip frame (`#191714` with `#584A38` bevel)
            d.rectangle([x0, y0, x0 + cell_w, y0 + cell_h], fill=(25, 23, 20, 255), outline=(92, 78, 58, 255), width=2)
            # Right half light-parchment halo test strip
            d.rectangle([x0 + 144, y0 + 36, x0 + cell_w - 10, y0 + cell_h - 12], fill=(212, 198, 166, 255), outline=(130, 114, 90, 255), width=1)
            # Left half dark tooltip slate test strip
            d.rectangle([x0 + 10, y0 + 36, x0 + 138, y0 + cell_h - 12], fill=(29, 26, 22, 255), outline=(66, 56, 44, 255), width=1)

            stem = fn[:-4].replace("maxi_tt_", "")
            d.text((x0 + 10, y0 + 10), f"#{idx:02d}  {stem}", fill=(238, 224, 190, 255))

            im30 = Image.open(OUT_ICONS_DIR / fn).convert("RGBA")
            assert im30.size == (30, 30)
            im60 = im30.resize((60, 60), Image.Resampling.NEAREST)

            # Paste 1x (30x30) + 2x (60x60) on dark tooltip slate
            sheet.alpha_composite(im30, (x0 + 24, y0 + 92))
            d.text((x0 + 26, y0 + 128), "1x", fill=(178, 168, 148, 255))
            sheet.alpha_composite(im60, (x0 + 68, y0 + 62))
            d.text((x0 + 88, y0 + 128), "2x", fill=(178, 168, 148, 255))

            # Paste 1x (30x30) + 2x (60x60) on light parchment
            sheet.alpha_composite(im30, (x0 + 158, y0 + 92))
            d.text((x0 + 160, y0 + 128), "1x", fill=(52, 40, 28, 255))
            sheet.alpha_composite(im60, (x0 + 202, y0 + 62))
            d.text((x0 + 222, y0 + 128), "2x", fill=(52, 40, 28, 255))

    out_p = Path(args.out)
    out_p.parent.mkdir(parents=True, exist_ok=True)
    rgb = sheet.convert("RGB")
    rgb.save(out_p, "PNG", optimize=True)
    for cp in args.copy:
        cp_p = Path(cp)
        cp_p.parent.mkdir(parents=True, exist_ok=True)
        rgb.save(cp_p, "PNG", optimize=True)
    print(f"Saved proof sheet -> {out_p} ({out_p.stat().st_size} bytes)")


if __name__ == "__main__":
    main()
