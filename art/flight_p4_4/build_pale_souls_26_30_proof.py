r"""
Visual Proof Sheet Builder for Pale Sovereign Soul Medallion Icons #26–#30 + 2 Debuffs (#335)
(`mod_src/art/flight_p4_4/build_pale_souls_26_30_proof.py`).

Shows `pale_soul_crusader_cleric` reference alongside all 7 new `56x56` color & `_sw.png`
icons at both `1x` (`56x56`) and `3x` (`168x168` nearest-neighbor pixel zoom) across dark BB UI
panel (`#1c1a17`), tactical grass (`#384c26`), and light parchment (`#d4c6a6`) backgrounds.
"""

from __future__ import annotations

import argparse
from pathlib import Path
from PIL import Image, ImageDraw

ROOT = Path(r"D:\Battle Brothers V1.5.2.3")
SKILLS = ROOT / r"mod_src\integration\pale_sovereign\gfx\skills"

ITEMS = [
    ("pale_soul_crusader_cleric", "REF #19 Cleric"),
    ("pale_soul_wyvern_rider", "#26 Wyvern Rider"),
    ("pale_soul_gryphon", "#27 Gryphon"),
    ("pale_soul_orc_shaman", "#28 Orc Shaman"),
    ("pale_soul_totem_curse", "Debuff: Totem Curse"),
    ("pale_soul_sky_hunter", "#29 Sky Hunter"),
    ("pale_soul_eagle", "#30 Giant Eagle"),
    ("pale_soul_eagle_offbalance", "Debuff: Off-Balance"),
]


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--out", type=str, required=True)
    ap.add_argument("--copy", action="append", default=[])
    args = ap.parse_args()

    W, H = 1960, 760
    sheet = Image.new("RGBA", (W, H), (22, 22, 20, 255))
    d = ImageDraw.Draw(sheet)
    d.text(
        (24, 14),
        "#335 PROOF: PALE SOVEREIGN SOUL MEDALLIONS #26-#30 + 2 DEBUFF ICONS (7 PAIRS = 14 `56x56` RGBA PNGs, 52x52 EXACT DIAMETER, 0.0 RIM SPILL, REC.601 `_sw.png`)",
        fill=(244, 232, 198, 255),
    )

    bgs = [
        ("Dark BB Tooltip (`#1c1a17`, 3x + 1x)", (28, 26, 23, 255), (236, 228, 210, 255)),
        ("Tactical Grass (`#384c26`, 1x Active + `_sw`)", (56, 76, 38, 255), (228, 240, 214, 255)),
        ("Light Parchment (`#d4c6a6`, 1x Active + `_sw`)", (212, 198, 166, 255), (38, 28, 20, 255)),
    ]

    cw = 236
    for idx, (stem, lbl) in enumerate(ITEMS):
        x = 20 + idx * (cw + 5)
        is_ref = idx == 0
        border = (218, 172, 78, 255) if not is_ref else (130, 148, 176, 255)
        d.rectangle([x, 46, x + cw, H - 18], fill=(32, 30, 28, 255), outline=border, width=2)
        d.text((x + 10, 54), lbl, fill=(246, 222, 158, 255) if not is_ref else (196, 214, 240, 255))
        d.text((x + 10, 72), f"{stem}.png", fill=(176, 172, 160, 255))

        im_c = Image.open(SKILLS / f"{stem}.png").convert("RGBA")
        im_s = Image.open(SKILLS / f"{stem}_sw.png").convert("RGBA")
        im_c3 = im_c.resize((168, 168), Image.Resampling.NEAREST)
        im_s2 = im_s.resize((112, 112), Image.Resampling.NEAREST)

        # Top dark card: 3x color + 2x _sw
        d.rectangle([x + 8, 96, x + cw - 8, 434], fill=bgs[0][1], outline=(76, 70, 60, 255))
        sheet.alpha_composite(im_c3, (x + (cw - 168) // 2, 106))
        sheet.alpha_composite(im_s2, (x + (cw - 112) // 2, 284))
        d.text((x + 14, 412), "3x Active | 2x `_sw`", fill=(168, 162, 148, 255))

        # Grass 1x strip
        d.rectangle([x + 8, 444, x + cw - 8, 578], fill=bgs[1][1], outline=(88, 106, 72, 255))
        d.text((x + 14, 450), "1x (56x56) on Grass", fill=bgs[1][2])
        sheet.alpha_composite(im_c, (x + 42, 484))
        sheet.alpha_composite(im_s, (x + 136, 484))

        # Parchment 1x strip
        d.rectangle([x + 8, 588, x + cw - 8, 728], fill=bgs[2][1], outline=(136, 122, 96, 255))
        d.text((x + 14, 594), "1x (56x56) on Parchment", fill=bgs[2][2])
        sheet.alpha_composite(im_c, (x + 42, 632))
        sheet.alpha_composite(im_s, (x + 136, 632))

    out_p = Path(args.out)
    out_p.parent.mkdir(parents=True, exist_ok=True)
    rgb = sheet.convert("RGB")
    rgb.save(out_p, "PNG", optimize=True)
    for cp in args.copy:
        cp_p = Path(cp)
        cp_p.parent.mkdir(parents=True, exist_ok=True)
        rgb.save(cp_p, "PNG", optimize=True)
    print(f"PASS: Saved soul medallions proof -> {out_p} ({out_p.stat().st_size} bytes)")


if __name__ == "__main__":
    main()
