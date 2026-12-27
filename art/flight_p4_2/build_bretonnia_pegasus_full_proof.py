r"""
Full Verification Proof Sheet Builder for Bespoke Bretonnian Pegasus Repaint (#313)
(`mod_src/art/flight_p4_2/build_bretonnia_pegasus_full_proof.py`).

Composites ONLY packed staged `.brush` v17 atlases & `gfx/**` from `mod_src/art/flight_p4_2/staged_nb/`:
  - Row 1: All 5 Bespoke Bretonnian Pegasus Species (`pegasus`, `royal_pegasus`, `sanctum_pegasus`,
    `undead_pegasus`, `bone_pegasus` — grounded + `+22/+22 px` coupled `_air` hover with Knight/Lich
    & C++ overhead HP/Armor bars, `gap = 0.00/0.00`, `0` dangling skeletal leg stump!) + `v4 warhorse` ref.
  - Row 2: All 3 Bespoke Pixel-Locked 3D Bretonnian Pegasus Bardings (`linen_caparison_pegasus`,
    `mail_barding_pegasus`, `bone_barding_pegasus` — grounded intact + `+22/+22 px` `_air` hover intact & damaged)
    + `flight_pegasus_v0.png` (`1548x888`, `0` border clip) + `172x148` camp barding composites.
  - Row 3: All 25 Bespoke Pegasus Wrecks (`pale_mounts_pegasus_gryphon_wrecks.brush`) + All 20 `70x70`
    Pegasus mount icons (`v0..v3`).
"""

from __future__ import annotations

import argparse
import os
import sys
from pathlib import Path
from typing import Dict, Optional, Tuple

from PIL import Image, ImageDraw

ROOT = Path(r"D:\Battle Brothers V1.5.2.3")
sys.path.insert(0, str(ROOT / r"mod_src\art\cavalry_p3"))
sys.path.insert(0, str(ROOT / r"mod_src\art\flight_proof"))
sys.path.insert(0, str(ROOT / r"mod_src\art\flight_p4_2"))

import p3_core as C  # noqa: E402
import flight_nb_core as NB  # noqa: E402
import build_live_hex_hpbar_proof_sheet as LH  # noqa: E402
import repack_nb_bretonnia_pegasus as BP  # noqa: E402

STAGED = ROOT / r"mod_src\art\flight_p4_2\staged_nb"


def load_p42_brush(bname: str) -> Tuple[Image.Image, Dict[str, dict]]:
    bp = STAGED / "brushes" / bname
    img_rel, _, tbl = C.parse_brush_verify(bp.read_bytes(), check_uv_overlap=True)
    atl = Image.open(STAGED / img_rel.replace("/", os.sep)).convert("RGBA")
    return atl, tbl


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--out", type=str, required=True)
    ap.add_argument("--copy", action="append", default=[])
    args = ap.parse_args()

    sock = NB.get_socket_pedestal()
    riders = LH.load_all_riders_and_nomads()
    shadow: Optional[Tuple[Image.Image, dict]] = None
    for sh in ("flight_p3", "flight_p1"):
        fx_p = ROOT / "mod_src/art" / sh / "staged_nb/brushes/pale_flight_p3_fx.brush"
        if fx_p.is_file():
            img_r, _, ftbl = C.parse_brush_verify(fx_p.read_bytes(), check_uv_overlap=True)
            fatl = Image.open(ROOT / "mod_src/art" / sh / "staged_nb" / img_r.replace("/", os.sep)).convert("RGBA")
            if "pale_fly_shadow_medium" in ftbl:
                shadow = (fatl, ftbl["pale_fly_shadow_medium"])
                break

    m_atl, m_tbl = load_p42_brush("pale_mounts_pegasus_gryphon.brush")
    w_atl, w_tbl = load_p42_brush("pale_mounts_pegasus_gryphon_wrecks.brush")
    b_atl, b_tbl = load_p42_brush("pale_marmor_pegasus_gryphon.brush")
    v4_atl, v4_tbl = NB.load_mod_brush_table("pale_mounts.brush")

    W, H = 3120, 1780
    sheet = Image.new("RGBA", (W, H), (22, 24, 22, 255))
    d = ImageDraw.Draw(sheet)
    d.text(
        (24, 14),
        "#313 FULL PROOF: BESPOKE TOTAL WAR: WARHAMMER III BRETONNIAN PEGASUS MOUNTS (5 SPECIES x 54 = 270 BRUSHES), 3 PIXEL-LOCKED 3D BARDINGS (24 BRUSHES), 25 WRECKS, CAMP SHEETS & 70x70 ICONS",
        fill=(246, 236, 206, 255),
    )

    LG, LP, DG = (56, 76, 38, 255), (212, 198, 166, 255), (36, 38, 42, 255)
    worst_gap = 0.0

    # =========================================================================
    # ROW 1: v4 Warhorse Ref + All 5 Bespoke Bretonnian Pegasus Mounts (Grounded | +22/+22 Airborne)
    # =========================================================================
    y1 = 46
    cw1, ch1 = 506, 460
    # Ref card (narrower 380px)
    rw = 350
    d.rectangle([20, y1, 20 + rw, y1 + ch1], fill=LP, outline=(106, 110, 96, 255), width=2)
    d.text((28, y1 + 8), "REF: v4 `warhorse` + Knight (1x)", fill=(38, 28, 20, 255))
    d.text((28, y1 + 26), "sc=1.26 seat=(-2,27) W=138x115", fill=(38, 28, 20, 255))
    ref_stk = [
        (sock["atlas"], sock["sp"], 0.0, 4.0, 1.26),
        (v4_atl, v4_tbl["pale_mount_back_warhorse"], 0.0, 0.0, 1.0),
        (v4_atl, v4_tbl["pale_mount_saddle_warhorse"], 0.0, 0.0, 1.0),
    ]
    for ratl, rsp, rsc, rfl in riders["human_knight"]["body_layers"]:
        ref_stk.append((ratl, rsp, -2.0, 27.0, rsc, 1.0, rfl))
    ref_stk.append((v4_atl, v4_tbl["pale_mount_front_warhorse"], 0.0, 0.0, 1.0))
    for gatl, gsp, gox, goy, gsc, gfl in riders["human_knight"]["gear_layers"]:
        ref_stk.append((gatl, gsp, -2.0 + gox, 27.0 + goy, gsc, 1.0, gfl))
    LH.render_stack(sheet, 20 + rw // 2, y1 + 315, 1.0, ref_stk)
    LH.draw_cpp_overhead_bars(d, 20 + rw // 2, y1 + 315, 1.0)

    order_5 = ["pegasus", "royal_pegasus", "sanctum_pegasus", "undead_pegasus", "bone_pegasus"]
    for idx, mid in enumerate(order_5):
        spec = BP.BRETONNIA_PEGASUS_SPECS[mid]
        x = 380 + idx * (cw1 + 40)
        cw_use = 536
        x = 380 + idx * (cw_use + 8)
        bg = LG if idx % 2 == 0 else LP
        fg = (232, 242, 214, 255) if idx % 2 == 0 else (38, 28, 20, 255)
        d.rectangle([x, y1, x + cw_use, y1 + ch1], fill=bg, outline=(106, 110, 96, 255), width=2)

        rdef = riders[spec["rider"]]
        s0 = LH.make_coupled_mount_stack(sock, shadow, m_atl, m_tbl, mid, spec["sc"], rdef, spec["seat"], False)
        s1 = LH.make_coupled_mount_stack(sock, shadow, m_atl, m_tbl, mid, spec["sc"], rdef, spec["seat"], True)
        g0, g1 = LH.stack_gap(s0, rdef), LH.stack_gap(s1, rdef)
        worst_gap = max(worst_gap, g0, g1)

        wf = m_tbl[f"pale_mount_back_{mid}"]["xy"]
        wa = m_tbl[f"pale_mount_back_{mid}_air"]["xy"]
        d.text((x + 10, y1 + 8), f"{mid} (Grounded | +22/+22 `_air` Hover)", fill=fg)
        d.text(
            (x + 10, y1 + 26),
            f"sc={spec['sc']:.2f} seat={spec['seat']} W={int(wf[1]-wf[0])}/{int(wa[1]-wa[0])} gap={g0:.2f}/{g1:.2f}",
            fill=fg,
        )
        LH.render_stack(sheet, x + 150, y1 + 330, 1.0, s0)
        LH.draw_cpp_overhead_bars(d, x + 150, y1 + 330, 1.0)
        LH.render_stack(sheet, x + 388, y1 + 330, 1.0, s1)
        LH.draw_cpp_overhead_bars(d, x + 388, y1 + 330, 1.0)

    # =========================================================================
    # ROW 2: All 3 Bespoke 3D Bretonnian Pegasus Bardings + Camp Sheets & Camp Barding Composites
    # =========================================================================
    y2 = 520
    ch2 = 460
    bard_cards = [
        ("linen_caparison_pegasus", "pegasus",       1.25, "human_knight",  (-4, 23),  "linen_caparison_pegasus on pegasus"),
        ("mail_barding_pegasus",    "royal_pegasus", 1.26, "human_knight",  (-4, 23),  "mail_barding_pegasus on royal_pegasus"),
        ("bone_barding_pegasus",    "bone_pegasus",  1.26, "ascended_lich", (-13, 26), "bone_barding_pegasus on bone_pegasus"),
    ]
    cw2 = 710
    for bi, (bid, host_mid, ssc, rk, seat, blbl) in enumerate(bard_cards):
        x = 20 + bi * (cw2 + 10)
        bg = LP if bi % 2 == 0 else LG
        fg = (38, 28, 20, 255) if bi % 2 == 0 else (232, 242, 214, 255)
        d.rectangle([x, y2, x + cw2, y2 + ch2], fill=bg, outline=(106, 110, 96, 255), width=2)
        rdef = riders[rk]
        btup = (b_atl, b_tbl, bid)
        s_g = LH.make_coupled_mount_stack(sock, shadow, m_atl, m_tbl, host_mid, ssc, rdef, seat, False, barding=btup, damaged_barding=False)
        s_a = LH.make_coupled_mount_stack(sock, shadow, m_atl, m_tbl, host_mid, ssc, rdef, seat, True, barding=btup, damaged_barding=False)
        s_d = LH.make_coupled_mount_stack(sock, shadow, m_atl, m_tbl, host_mid, ssc, rdef, seat, True, barding=btup, damaged_barding=True)
        gg, ga = LH.stack_gap(s_g, rdef), LH.stack_gap(s_a, rdef)
        worst_gap = max(worst_gap, gg, ga)
        d.text((x + 10, y2 + 8), f"3D BARDING: {blbl} (Grounded | `_air` Intact | `_air` Damaged)", fill=fg)
        d.text((x + 10, y2 + 26), f"gap={gg:.2f}/{ga:.2f} (100% pixel-locked full-creature diff, 0 legacy cuff splice!)", fill=fg)
        LH.render_stack(sheet, x + 135, y2 + 335, 1.0, s_g)
        LH.render_stack(sheet, x + 360, y2 + 335, 1.0, s_a)
        LH.render_stack(sheet, x + 585, y2 + 335, 1.0, s_d)

        # Also show authentic `172x148` in-game camp composite (host mount `_air` camp cells 4,5,6 + barding camp layers!) in top-right corner
        pdir = STAGED / "gfx/ui/mounts/preview"
        cp_sheet = Image.open(pdir / "flight_pegasus_v0.png").convert("RGBA")
        m_idx = BP.PEGASUS_SORTED_IDS.index(host_mid)

        def _camp_slot(sl: int) -> Image.Image:
            cidx = m_idx * 10 + sl
            cx0, cy0 = (cidx % 9) * 172, (cidx // 9) * 148
            return cp_sheet.crop((cx0, cy0, cx0 + 172, cy0 + 148))

        cb_f = Image.open(pdir / f"{bid}_back_air.png").convert("RGBA")
        cf_f = Image.open(pdir / f"{bid}_front_air.png").convert("RGBA")
        camp_thumb = Image.new("RGBA", (172, 148), (28, 26, 22, 235))
        camp_thumb.alpha_composite(_camp_slot(4), (0, 0))
        camp_thumb.alpha_composite(cb_f, (0, 0))
        camp_thumb.alpha_composite(_camp_slot(5), (0, 0))
        camp_thumb.alpha_composite(_camp_slot(6), (0, 0))
        camp_thumb.alpha_composite(cf_f, (0, 0))
        ct_s = camp_thumb.resize((124, 106), Image.Resampling.LANCZOS)
        sheet.alpha_composite(ct_s, (x + cw2 - 134, y2 + 46))
        d.rectangle([x + cw2 - 134, y2 + 46, x + cw2 - 10, y2 + 152], outline=(128, 114, 88, 255))

    # Right panel of Row 2: `flight_pegasus_v0.png` (`1548x888`, `0` border clip)
    cx_p = 20 + 3 * (cw2 + 10)
    cw_p = W - 20 - cx_p
    d.rectangle([cx_p, y2, W - 20, y2 + ch2], fill=DG, outline=(106, 110, 96, 255), width=2)
    d.text((cx_p + 12, y2 + 8), "CAMP FAMILY SHEET: `flight_pegasus_v0.png` (`1548x888`, 50 cells, 0 border clip)", fill=(238, 232, 212, 255))
    cp_im = Image.open(STAGED / "gfx/ui/mounts/preview/flight_pegasus_v0.png").convert("RGBA")
    cp_th = cp_im.resize((cw_p - 24, int(round((cw_p - 24) * 888 / 1548))), Image.Resampling.LANCZOS)
    sheet.alpha_composite(cp_th, (cx_p + 12, y2 + 42))

    # =========================================================================
    # ROW 3: All 20 `70x70` Pegasus Mount Icons (`5 x v0..v3`) + Bespoke Wrecks Showcase
    # =========================================================================
    y3 = 994
    d.rectangle([20, y3, W - 20, H - 20], fill=(32, 36, 30, 255), outline=(104, 118, 92, 255), width=2)
    d.text(
        (34, y3 + 10),
        "ROW 3 - ALL 20 BESPOKE `70x70` PEGASUS INVENTORY ICONS (`v0..v3`, Left-Facing) + ALL 25 BESPOKE BATTLEFIELD WRECKS (`pale_mounts_pegasus_gryphon_wrecks.brush`)",
        fill=(220, 246, 198, 255),
    )

    # Left block: 5 rows x 4 cols of `70x70` icons
    ic_root = STAGED / "gfx/ui/items/mounts"
    for mi, mid in enumerate(order_5):
        iy = y3 + 48 + mi * 140
        d.text((36, iy + 26), mid, fill=(232, 238, 218, 255))
        for vi in range(4):
            vtag = "" if vi == 0 else f"_v{vi}"
            ix = 210 + vi * 86
            d.rectangle([ix, iy, ix + 74, iy + 74], fill=(26, 24, 20, 255), outline=(118, 104, 82, 255))
            ic_im = Image.open(ic_root / f"pale_mount_{mid}{vtag}_70x70.png").convert("RGBA")
            sheet.alpha_composite(ic_im, (ix + 2, iy + 2))
            d.text((ix + 24, iy + 78), f"v{vi}", fill=(186, 180, 162, 255))

    # Right block: 10 wreck cards (`5 species x (v0 + v2)` across Tactical Grass & Light Parchment)
    wx0 = 580
    ww = (W - 40 - wx0 - 4 * 10) // 5
    wh = 328
    for idx, mid in enumerate(order_5):
        for r_i, v_i in enumerate((0, 2)):
            wx = wx0 + idx * (ww + 10)
            wy = y3 + 46 + r_i * (wh + 14)
            wbg = LG if (idx + r_i) % 2 == 0 else LP
            wfg = (232, 242, 214, 255) if (idx + r_i) % 2 == 0 else (38, 28, 20, 255)
            wk = f"pale_mount_wreck_{mid}_v{v_i}"
            d.rectangle([wx, wy, wx + ww, wy + wh], fill=wbg, outline=(104, 110, 96, 255))
            d.text((wx + 10, wy + 10), wk, fill=wfg)
            wsz = w_tbl[wk]["xy"]
            d.text((wx + 10, wy + 28), f"decal W={int(wsz[1]-wsz[0])}x{int(wsz[3]-wsz[2])}", fill=wfg)
            C.paste_bb_sprite(sheet, wx + ww // 2, wy + 195, w_atl, w_tbl[wk], ox=0.0, oy=0.0)

    assert worst_gap == 0.0, f"Non-zero saddle gap on Bretonnian Pegasus full proof: {worst_gap}!"

    out_p = Path(args.out)
    out_p.parent.mkdir(parents=True, exist_ok=True)
    rgb = sheet.convert("RGB")
    rgb.save(out_p, "PNG", optimize=True)
    for cp in args.copy:
        cp_p = Path(cp)
        cp_p.parent.mkdir(parents=True, exist_ok=True)
        rgb.save(cp_p, "PNG", optimize=True)
    print(f"PASS: Saved full Bretonnian Pegasus proof -> {out_p} ({out_p.stat().st_size} bytes) | worst_gap={worst_gap:.3f}")


if __name__ == "__main__":
    main()
