r"""
Standalone Preview Strip Builder for Part 1 of Bespoke Bretonnian Pegasus Repaint (#300)
(`mod_src/art/flight_p4_2/build_bretonnia_pegasus_part1_preview.py`).

Composites all 5 archived Part-1 Bretonnian Pegasus folded mounts (`pegasus`, `royal_pegasus`,
`sanctum_pegasus`, `undead_pegasus`, `bone_pegasus` — bare + mounted with Knight / Ascended Lich
at `0.00` saddle gap, alongside `v4 warhorse` scale reference) + both bespoke fallen battlefield
wrecks (`living` & `undead`) + `70x70` inventory icons.
"""

from __future__ import annotations

import argparse
import sys
from pathlib import Path

from PIL import Image, ImageDraw

ROOT = Path(r"D:\Battle Brothers V1.5.2.3")
sys.path.insert(0, str(ROOT / r"mod_src\art\cavalry_p3"))
sys.path.insert(0, str(ROOT / r"mod_src\art\flight_proof"))
sys.path.insert(0, str(ROOT / r"mod_src\art\flight_p4_2"))

import p3_core as C  # noqa: E402
import flight_nb_core as NB  # noqa: E402
import repack_nb_bretonnia_pegasus as BP  # noqa: E402
import build_live_hex_hpbar_proof_sheet as LH  # noqa: E402


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--out", type=str, required=True)
    ap.add_argument("--copy", action="append", default=[])
    args = ap.parse_args()

    p1 = BP.run_part1_verification()
    sprites = p1["sprites"]
    wrecks = p1["wrecks"]
    icons = p1["icons"]
    metrics = p1["metrics"]
    sock = p1["sock"]
    riders = LH.load_all_riders_and_nomads()

    atl_m, br_m = NB.pack_brush_v17_in_memory(sprites)
    _, _, tbl_m = C.parse_brush_verify(br_m, check_uv_overlap=True)
    atl_w, br_w = NB.pack_brush_v17_in_memory(wrecks)
    _, _, tbl_w = C.parse_brush_verify(br_w, check_uv_overlap=True)
    v4_atl, v4_tbl = NB.load_mod_brush_table("pale_mounts.brush")

    W, H = 2640, 1060
    sheet = Image.new("RGBA", (W, H), (22, 24, 22, 255))
    d = ImageDraw.Draw(sheet)
    d.text(
        (24, 14),
        "#300 PART-1 PREVIEW: BESPOKE TOTAL WAR: WARHAMMER III BRETONNIAN PEGASUS MOUNTS (5 FOLDED MOUNTS + 2 BESPOKE FALLEN WRECKS | 1x BB SCALE | 0.00 SADDLE GAP | 0.0 GREEN SPILL)",
        fill=(246, 236, 206, 255),
    )

    LG, LP = (56, 76, 38, 255), (212, 198, 166, 255)
    cw, ch = 426, 560
    y0 = 46

    # Card 0: Reference v4 warhorse
    d.rectangle([20, y0, 20 + cw, y0 + ch], fill=LP, outline=(106, 110, 96, 255), width=2)
    d.text((30, y0 + 8), "REF: v4 `warhorse` + Knight (1x)", fill=(38, 28, 20, 255))
    d.text((30, y0 + 26), "sc=1.26 seat=(-2,27) W=138x115", fill=(38, 28, 20, 255))
    ref_bare = [
        (sock["atlas"], sock["sp"], 0.0, 4.0, 1.26),
        (v4_atl, v4_tbl["pale_mount_back_warhorse"], 0.0, 0.0, 1.0),
        (v4_atl, v4_tbl["pale_mount_saddle_warhorse"], 0.0, 0.0, 1.0),
        (v4_atl, v4_tbl["pale_mount_front_warhorse"], 0.0, 0.0, 1.0),
    ]
    ref_mnt = list(ref_bare[:3])
    for ratl, rsp, rsc, rfl in riders["human_knight"]["body_layers"]:
        ref_mnt.append((ratl, rsp, -2.0, 27.0, rsc, 1.0, rfl))
    ref_mnt.append(ref_bare[3])
    for gatl, gsp, gox, goy, gsc, gfl in riders["human_knight"]["gear_layers"]:
        ref_mnt.append((gatl, gsp, -2.0 + gox, 27.0 + goy, gsc, 1.0, gfl))
    LH.render_stack(sheet, 20 + cw // 2, y0 + 215, 1.0, ref_bare)
    LH.render_stack(sheet, 20 + cw // 2, y0 + 445, 1.0, ref_mnt)

    order_5 = ["pegasus", "royal_pegasus", "sanctum_pegasus", "undead_pegasus", "bone_pegasus"]
    for idx, mid in enumerate(order_5):
        spec = BP.BRETONNIA_PEGASUS_SPECS[mid]
        mt = metrics[mid]
        x = 20 + (idx + 1) * (cw + 8)
        bg = LG if idx % 2 == 0 else LP
        fg = (232, 242, 214, 255) if idx % 2 == 0 else (38, 28, 20, 255)
        d.rectangle([x, y0, x + cw, y0 + ch], fill=bg, outline=(106, 110, 96, 255), width=2)
        d.text((x + 10, y0 + 8), f"{mid} (Bretonnian bespoke)", fill=fg)
        d.text(
            (x + 10, y0 + 26),
            f"sc={mt['sc']:.2f} seat={tuple(mt['seat'])} W={mt['folded_wh'][0]}x{mt['folded_wh'][1]} gap={mt['saddle_gap']:.2f}",
            fill=fg,
        )
        d.text(
            (x + 10, y0 + 44),
            f"ped: tilt={mt['tilt_deg']:+.2f} deg dy={mt['dy_ends']:.2f}px face_ov={mt['face_overlap_pct']:.1f}%",
            fill=fg,
        )

        # 70x70 icon in top-right of card
        ic = icons[f"pale_mount_{mid}_70x70.png"]
        d.rectangle([x + cw - 82, y0 + 64, x + cw - 10, y0 + 136], fill=(28, 26, 22, 255), outline=(120, 108, 86, 255))
        sheet.alpha_composite(ic, (x + cw - 81, y0 + 65))

        # Top: Bare folded Bretonnian Pegasus on socket (`1x`)
        bare_stk = [
            (sock["atlas"], sock["sp"], 0.0, 4.0, spec["sc"]),
            (atl_m, tbl_m[f"pale_mount_back_{mid}"], 0.0, 0.0, 1.0),
            (atl_m, tbl_m[f"pale_mount_saddle_{mid}"], 0.0, 0.0, 1.0),
            (atl_m, tbl_m[f"pale_mount_front_{mid}"], 0.0, 0.0, 1.0),
        ]
        LH.render_stack(sheet, x + cw // 2 - 14, y0 + 215, 1.0, bare_stk)

        # Bottom: Mounted with Knight / Ascended Lich (`1x`) + C++ overhead HP/Armor bar check
        rx, ry = float(spec["seat"][0]), float(spec["seat"][1])
        rdef = riders[spec["rider"]]
        mnt_stk = list(bare_stk[:3])
        for ratl, rsp, rsc, rfl in rdef["body_layers"]:
            mnt_stk.append((ratl, rsp, rx, ry, rsc, 1.0, rfl))
        mnt_stk.append(bare_stk[3])
        for gatl, gsp, gox, goy, gsc, gfl in rdef["gear_layers"]:
            mnt_stk.append((gatl, gsp, rx + gox, ry + goy, gsc, 1.0, gfl))
        LH.render_stack(sheet, x + cw // 2 - 14, y0 + 445, 1.0, mnt_stk)
        LH.draw_cpp_overhead_bars(d, x + cw // 2 - 14, y0 + 445, 1.0)

    # Bottom strip: Bespoke Battlefield Wrecks (`living` v0..v3 & `undead` v0..v3 on Tactical Grass & Light Parchment)
    yw = 622
    d.rectangle([20, yw, W - 20, H - 20], fill=(34, 38, 32, 255), outline=(104, 116, 92, 255), width=2)
    d.text(
        (34, yw + 10),
        "PART-1 BESPOKE FALLEN PEGASUS WRECKS (`master_pegasus_wreck_living.png` & `master_pegasus_wreck_undead.png` -> `pale_mounts_pegasus_gryphon_wrecks.brush`, 1x BB Scale, v0..v3 Variants)",
        fill=(220, 244, 198, 255),
    )
    wreck_cards = [
        ("pale_mount_wreck_pegasus_v0",      "Living Wreck v0 (Classic White)", LG),
        ("pale_mount_wreck_pegasus_v1",      "Living Wreck v1 (Warm Cream)",    LP),
        ("pale_mount_wreck_pegasus_v2",      "Living Wreck v2 (Dappled Grey)",  LG),
        ("pale_mount_wreck_royal_pegasus_v0","Royal Wreck v0",                  LP),
        ("pale_mount_wreck_undead_pegasus_v0","Undead Wreck v0 (Ashen Bone)",   LG),
        ("pale_mount_wreck_bone_pegasus_v1", "Bone Wreck v1 (Glacial Frost)",   LP),
        ("pale_mount_wreck_bone_pegasus_v2", "Bone Wreck v2 (Charred Nether)",  LG),
        ("pale_mount_wreck_bone_pegasus_v3", "Bone Wreck v3 (Sepulchral)",      LP),
    ]
    ww = (W - 60 - 7 * 10) // 8
    for wi, (wk, wlbl, wbg) in enumerate(wreck_cards):
        wx = 30 + wi * (ww + 10)
        wfg = (232, 242, 214, 255) if wbg == LG else (38, 28, 20, 255)
        d.rectangle([wx, yw + 42, wx + ww, H - 34], fill=wbg, outline=(104, 110, 96, 255))
        d.text((wx + 8, yw + 48), wlbl, fill=wfg)
        d.text((wx + 8, yw + 66), wk, fill=wfg)
        C.paste_bb_sprite(sheet, wx + ww // 2, yw + 225, atl_w, tbl_w[wk], ox=0.0, oy=0.0)

    out_p = Path(args.out)
    out_p.parent.mkdir(parents=True, exist_ok=True)
    rgb = sheet.convert("RGB")
    rgb.save(out_p, "PNG", optimize=True)
    for cp in args.copy:
        cp_p = Path(cp)
        cp_p.parent.mkdir(parents=True, exist_ok=True)
        rgb.save(cp_p, "PNG", optimize=True)
    print(f"Saved Part-1 Bretonnian Pegasus preview -> {out_p} ({out_p.stat().st_size} bytes)")


if __name__ == "__main__":
    main()
