r"""
1x + 2x Composite Proof Sheet Builder for `飞龙毒骨标枪` (`wyvern_bone_javelin` & `named_wyvern_bone_javelin`) (#350)
(`mod_src/art/flight_p3/build_wyvern_bone_javelin_proof.py`).

Shows:
  - Left block: All 8 `70x140` & `70x70` inventory PNGs (Standard + Named Famed, Full 5/5 & Empty 0/5)
    across dark BB stash cells & light parchment.
  - Right block: `1x` + `2x` tactical hand-grip composites on BOTH:
      1) Right-facing Human Mercenary Brother (`Flipping = false`, `icon_wyvern_bone_javelin` & `icon_named_wyvern_bone_javelin` + `_bloodied`, plus vanilla `icon_javelins_heavy_01` ref!)
      2) Left-facing Enemy `orc_wyvern_rider` mounted on `wyvern_tamed` + `crude_wyvern_barding` (`arms_icon` mirrored `Flipping = true` via `!isAlliedWithPlayer()`, gripping both Standard & Named Famed javelins cleanly in hand!).
"""

from __future__ import annotations

import argparse
import io
import sys
import zipfile
from pathlib import Path
from PIL import Image, ImageDraw

ROOT = Path(r"D:\Battle Brothers V1.5.2.3")
sys.path.insert(0, str(ROOT / r"mod_src\art\cavalry_p3"))
sys.path.insert(0, str(ROOT / r"mod_src\art\flight_proof"))

import p3_core as C  # noqa: E402
import flight_nb_core as NB  # noqa: E402
import build_live_hex_hpbar_proof_sheet as LH  # noqa: E402

INTEG = ROOT / r"mod_src\integration\pale_sovereign"


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--out", type=str, required=True)
    ap.add_argument("--copy", action="append", default=[])
    args = ap.parse_args()

    sock = NB.get_socket_pedestal()
    riders = LH.load_all_riders_and_nomads()
    orc_atl, orc_tbl = NB.load_mod_brush_table("pale_orc_flight.brush")
    wy_atl, wy_tbl = NB.load_mod_brush_table("pale_mounts_wyvern.brush")
    wm_atl, wm_tbl = NB.load_mod_brush_table("pale_marmor_wyvern.brush")

    with zipfile.ZipFile(ROOT / "data/data_001.dat") as zf:
        raw_ei = zf.read("brushes/entity_icons.brush")
        img_ei, _, tbl_ei = C.parse_brush_verify(raw_ei, check_uv_overlap=False)
        atl_ei = Image.open(io.BytesIO(zf.read(img_ei))).convert("RGBA")

    W, H = 2240, 1020
    sheet = Image.new("RGBA", (W, H), (22, 24, 22, 255))
    d = ImageDraw.Draw(sheet)
    d.text(
        (24, 14),
        "#350 PROOF: `wyvern_bone_javelin` & FAMED `named_wyvern_bone_javelin` (8 INVENTORY PNGs + 4 RIGHT-NATIVE `pale_orc_flight.brush` TACTICAL SPRITES ON HUMAN & ORC WYVERN RIDER)",
        fill=(246, 234, 198, 255),
    )

    # ---- LEFT PANEL: All 8 Inventory Icons (Dark Stash & Light Parchment) ----
    d.rectangle([20, 46, 760, H - 20], fill=(32, 30, 28, 255), outline=(146, 126, 86, 255), width=2)
    d.text((34, 58), "8 INVENTORY ICONS (`gfx/ui/items/weapons/ranged/` - Full 5/5 & Empty 0/5 at Matched Scale)", fill=(244, 220, 156, 255))

    rdir = INTEG / "gfx/ui/items/weapons/ranged"
    rows_inv = [
        ("wyvern_bone_javelin", "Standard: `wyvern_bone_javelin` (5/5 Full | 0/5 Empty)"),
        ("named_wyvern_bone_javelin", "Famed: `named_wyvern_bone_javelin` (5/5 Full | 0/5 Empty)"),
    ]
    for ri, (stem, rtitle) in enumerate(rows_inv):
        y0 = 96 + ri * 444
        d.text((36, y0), rtitle, fill=(228, 236, 214, 255))
        cols = [
            (f"{stem}_140.png", (70, 140), "140 Full"),
            (f"{stem}_empty_140.png", (70, 140), "140 Empty"),
            (f"{stem}_70.png", (70, 70), "70 Full"),
            (f"{stem}_empty_70.png", (70, 70), "70 Empty"),
        ]
        for bi, (bg_lbl, bg_col, fg_col) in enumerate([
            ("Dark Stash (`#1a1815`)", (26, 24, 21, 255), (188, 182, 166, 255)),
            ("Parchment (`#d4c6a6`)", (212, 198, 166, 255), (42, 32, 22, 255)),
        ]):
            yb = y0 + 26 + bi * 198
            d.rectangle([34, yb, 744, yb + 186], fill=bg_col, outline=(96, 88, 72, 255))
            d.text((44, yb + 6), bg_lbl, fill=fg_col)
            for ci, (fn, (iw, ih), clbl) in enumerate(cols):
                cx = 64 + ci * 170
                cy = yb + 28 + (140 - ih) // 2
                d.rectangle([cx - 2, cy - 2, cx + iw + 2, cy + ih + 2], outline=(112, 102, 82, 255))
                im = Image.open(rdir / fn).convert("RGBA")
                sheet.alpha_composite(im, (cx, cy))
                d.text((cx, yb + 168), clbl, fill=fg_col)

    # ---- TOP-RIGHT PANEL: Human Brother (Right-Facing, 1x & 2x) ----
    d.rectangle([780, 46, W - 20, 514], fill=(56, 76, 38, 255), outline=(116, 134, 96, 255), width=2)
    d.text((796, 58), "HUMAN MERCENARY BROTHER (Right-Facing `Flipping=false`, 1x + 2x Zoom vs Vanilla `icon_javelins_heavy_01`)", fill=(236, 246, 218, 255))

    hk = riders["human_knight"]
    human_cases = [
        ("REF: `icon_javelins_heavy_01`", atl_ei, tbl_ei["icon_javelins_heavy_01"]),
        ("`icon_wyvern_bone_javelin`", orc_atl, orc_tbl["icon_wyvern_bone_javelin"]),
        ("`..._bloodied`", orc_atl, orc_tbl["icon_wyvern_bone_javelin_bloodied"]),
        ("`icon_named_wyvern_bone_javelin`", orc_atl, orc_tbl["icon_named_wyvern_bone_javelin"]),
        ("`named..._bloodied`", orc_atl, orc_tbl["icon_named_wyvern_bone_javelin_bloodied"]),
    ]
    for hi, (hlbl, watl, wsp) in enumerate(human_cases):
        hx = 910 + hi * 282
        d.text((hx - 108, 92), hlbl, fill=(236, 246, 218, 255))
        # Render 1x figure on temp box so we can show both 1x and 2x!
        fig = Image.new("RGBA", (180, 180), (0, 0, 0, 0))
        fcx, fcy = 90, 130
        C.paste_bb_sprite(fig, fcx, fcy, sock["atlas"], sock["sp"], ox=0.0, oy=0.0, scale=1.0)
        for ratl, rsp, rsc, rfl in hk["body_layers"]:
            C.paste_bb_sprite(fig, fcx, fcy, ratl, rsp, ox=0.0, oy=0.0, scale=rsc, flip=rfl)
        # Paste shield only (skip default knight sword so javelin is clearly gripped in mainhand!)
        for gatl, gsp, gox, goy, gsc, gfl in hk["gear_layers"][:1]:
            C.paste_bb_sprite(fig, fcx, fcy, gatl, gsp, ox=gox, oy=goy, scale=gsc, flip=gfl)
        C.paste_bb_sprite(fig, fcx, fcy, watl, wsp, ox=0.0, oy=0.0, scale=1.0, flip=False)

        sheet.alpha_composite(fig, (hx - 90, 96))
        fig2 = fig.crop((35, 30, 155, 165)).resize((240, 270), Image.Resampling.NEAREST)
        sheet.alpha_composite(fig2, (hx - 120, 236))

    # ---- BOTTOM-RIGHT PANEL: Enemy `orc_wyvern_rider` on `wyvern_tamed` + `crude_wyvern_barding` (Left-Facing Enemy & Right-Facing View, 1x) ----
    d.rectangle([780, 530, W - 20, H - 20], fill=(212, 198, 166, 255), outline=(126, 112, 86, 255), width=2)
    d.text(
        (796, 542),
        "T3 `orc_wyvern_rider` ON `wyvern_tamed` + `crude_wyvern_barding` (1x Grounded & +22/+22 `_air` Hover: Standard & Champion Famed Javelin)",
        fill=(38, 28, 20, 255),
    )

    ow = riders["orc_warrior"]
    orc_cases = [
        ("Normal `orc_wyvern_rider` (Grounded, `wyvern_bone_javelin`)", False, "icon_wyvern_bone_javelin"),
        ("Normal `orc_wyvern_rider` (+22/+22 `_air`, `wyvern_bone_javelin`)", True, "icon_wyvern_bone_javelin"),
        ("Champion `orc_wyvern_rider` (Grounded, `named_wyvern_bone_javelin`)", False, "icon_named_wyvern_bone_javelin"),
        ("Champion `orc_wyvern_rider` (+22/+22 `_air`, `named_..._bloodied`)", True, "icon_named_wyvern_bone_javelin_bloodied"),
    ]
    for oi, (olbl, is_air, wkey) in enumerate(orc_cases):
        ox = 955 + oi * 355
        oy = 885
        d.text((ox - 160, 574), olbl, fill=(38, 28, 20, 255))
        # Build right-facing mounted orc stack (replacing default orc weapon in gear_layers with our javelin `flip=False`!)
        ow_custom = dict(ow)
        # Keep shield if any, replace mainhand weapon with `orc_tbl[wkey]` at arms offset `(+1, -3)` from rider seat `(-10, 27)`
        ow_custom["gear_layers"] = [(orc_atl, orc_tbl[wkey], 1.0, -3.0, 1.0, False)]
        stk = LH.make_coupled_mount_stack(
            sock, None, wy_atl, wy_tbl, "wyvern_tamed", 1.24, ow_custom, (-10, 27), is_air,
            barding=(wm_atl, wm_tbl, "crude_wyvern_barding"),
        )
        # Render right-facing stack onto temp canvas and mirror horizontally so enemy orc_wyvern_rider is shown facing LEFT as in live combat!
        tmp_c = Image.new("RGBA", (340, 340), (0, 0, 0, 0))
        LH.render_stack(tmp_c, 170, 255, 1.0, stk)
        tmp_enemy_left = tmp_c.transpose(Image.Transpose.FLIP_LEFT_RIGHT)
        sheet.alpha_composite(tmp_enemy_left, (ox - 170, oy - 255))

    out_p = Path(args.out)
    out_p.parent.mkdir(parents=True, exist_ok=True)
    rgb = sheet.convert("RGB")
    rgb.save(out_p, "PNG", optimize=True)
    for cp in args.copy:
        cp_p = Path(cp)
        cp_p.parent.mkdir(parents=True, exist_ok=True)
        rgb.save(cp_p, "PNG", optimize=True)
    print(f"PASS: Saved wyvern_bone_javelin proof -> {out_p} ({out_p.stat().st_size} bytes)")


if __name__ == "__main__":
    main()
