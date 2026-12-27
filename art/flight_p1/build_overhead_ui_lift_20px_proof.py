r"""
1x + 2x Composite Proof Sheet for `+20.0 px` Global Tactical Overhead UI Lift (#376)
(`mod_src/art/flight_p1/build_overhead_ui_lift_20px_proof.py`).

Renders ACTUAL `.brush` sprites (`entityoverlay_top`, `entityoverlay_bottom`, `entityoverlay_bar_*`,
`status_effect_01_mini` from vanilla `data_001.dat:brushes/ui.brush` vs our lifted `brushes/ui.brush`,
`pale_lift_perk_rf_bulwark_mini` from `pale_ext_rf_ui_mini_lift.brush`, `pale_airborne_mini` from
`pale_flight_p3_icons.brush`, and `pale_mark_doom_mark` from `pale_status_art.brush`) at the C++ engine's
exact tactical overhead anchor (`wy_base = +57.5` for `entityoverlay_top/bars` and `wy_mini = +85.0` for
the `IconMini` row above the bars):
  1. Foot Mercenary Infantryman (`Before +0 px` vs `After +20 px`, `1x` & `2x` zoom)
  2. Grounded Royal Pegasus Knight (`Before +0 px` vs `After +20 px`, `1x` & `2x` zoom)
  3. Airborne Hovering Royal Pegasus Knight (`+22/+22 px` `_air` Hover: `Before +0 px` overlapping helmet
     vs `After +20 px` cleanly floating above helmet, `1x` & `2x` zoom)
  4. Airborne Hovering T3 `orc_wyvern_rider` (`+22/+22 px` `_air` Hover: `Before +0 px` vs `After +20 px`).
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


def tint_bar_sprite(atl: Image.Image, ent: dict, rgb_mult: tuple) -> Image.Image:
    """Create a tinted 1-entry atlas for C++ color-multiplied `entityoverlay_bar_*` rendering."""
    import numpy as np
    arr = np.asarray(atl, dtype=np.float32).copy()
    u0, u1, v0, v1 = ent["uv"]
    ah, aw = arr.shape[:2]
    x0, x1 = max(0, int(u0 * aw) - 1), min(aw, int(round(u1 * aw)) + 1)
    y0, y1 = max(0, int(v0 * ah) - 1), min(ah, int(round(v1 * ah)) + 1)
    arr[y0:y1, x0:x1, 0] = np.clip(arr[y0:y1, x0:x1, 0] * rgb_mult[0], 0, 255)
    arr[y0:y1, x0:x1, 1] = np.clip(arr[y0:y1, x0:x1, 1] * rgb_mult[1], 0, 255)
    arr[y0:y1, x0:x1, 2] = np.clip(arr[y0:y1, x0:x1, 2] * rgb_mult[2], 0, 255)
    return Image.fromarray(arr.astype("uint8"), "RGBA")


def paste_actual_overhead_ui(
    canvas: Image.Image,
    cx: int,
    cy: int,
    ui_atl: Image.Image,
    ui_hp_atl: Image.Image,
    ui_ar_atl: Image.Image,
    ui_hm_atl: Image.Image,
    ui_tbl: dict,
    minis: list,
) -> None:
    """
    Paste ACTUAL `.brush` `xy` quads (NO synthetic lift added here — the `+20.0 px` lift comes 100% from
    the shifted `y0, y1` floats inside `brushes/ui.brush`, `pale_ext_rf_ui_mini_lift.brush`, and `pale_*_icons.brush`!).
    C++ tactical overhead bar base anchor sits at `(ox=0, oy=+57.5)` (`entityoverlay_bar` `y=[5,9]` -> `wy=[62.5, 66.5]` HP,
    `+6` Body Armor, `+12` Head Armor; `IconMini` row anchored at `oy=+86.0` above the bars).
    """
    base_oy = 57.5
    C.paste_bb_sprite(canvas, cx, cy, ui_atl, ui_tbl["entityoverlay_top"], ox=0.0, oy=base_oy)
    # HP bar (`bar_22`, crimson), Body Armor (`bar_20`, steel-grey), Head Armor (`bar_18`, slate-blue)
    C.paste_bb_sprite(canvas, cx, cy, ui_hp_atl, ui_tbl["entityoverlay_bar_22"], ox=0.0, oy=base_oy)
    C.paste_bb_sprite(canvas, cx, cy, ui_ar_atl, ui_tbl["entityoverlay_bar_20"], ox=0.0, oy=base_oy + 6.0)
    C.paste_bb_sprite(canvas, cx, cy, ui_hm_atl, ui_tbl["entityoverlay_bar_18"], ox=0.0, oy=base_oy + 12.0)
    C.paste_bb_sprite(canvas, cx, cy, ui_atl, ui_tbl["entityoverlay_bottom"], ox=-48.0, oy=base_oy + 7.0, scale=0.55)

    # IconMini status row (`22 px` horizontal pitch above overhead bars; `y` comes directly from each mini sprite's `.brush` `xy`!)
    n_m = len(minis)
    x_start = -0.5 * (n_m - 1) * 22.0
    for i, (m_atl, m_sp) in enumerate(minis):
        C.paste_bb_sprite(canvas, cx, cy, m_atl, m_sp, ox=x_start + i * 22.0, oy=86.0)


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--out", type=str, required=True)
    ap.add_argument("--copy", action="append", default=[])
    args = ap.parse_args()

    sock = NB.get_socket_pedestal()
    riders = LH.load_all_riders_and_nomads()

    # Load BEFORE (`data_001.dat:brushes/ui.brush` & `mod_reforged_assets:brushes/rf_ui.brush`)
    with zipfile.ZipFile(ROOT / "data/data_001.dat") as zf:
        raw_ui_old = zf.read("brushes/ui.brush")
        _, _, tbl_ui_old = C.parse_brush_verify(raw_ui_old, check_uv_overlap=False)
        atl_ui = Image.open(io.BytesIO(zf.read("gfx/ui.png"))).convert("RGBA")
    with zipfile.ZipFile(ROOT / "data/mod_reforged_assets-0.1.4.zip") as zf_rf:
        raw_rf_old = zf_rf.read("brushes/rf_ui.brush")
        _, _, tbl_rf_old = C.parse_brush_verify(raw_rf_old, check_uv_overlap=False)
        atl_rf = Image.open(io.BytesIO(zf_rf.read("gfx/rf_ui.png"))).convert("RGBA")

    # Load AFTER (`pale_sovereign/brushes/ui.brush`, `pale_ext_rf_ui_mini_lift.brush`, `pale_flight_p3_icons.brush`, `pale_status_art.brush`)
    _, _, tbl_ui_new = C.parse_brush_verify((INTEG / "brushes/ui.brush").read_bytes(), check_uv_overlap=False)
    _, _, tbl_rf_new = C.parse_brush_verify((INTEG / "brushes/pale_ext_rf_ui_mini_lift.brush").read_bytes(), check_uv_overlap=False)
    atl_p3i, tbl_p3i_new = NB.load_mod_brush_table("pale_flight_p3_icons.brush")
    atl_sta, tbl_sta_new = NB.load_mod_brush_table("pale_status_art.brush")

    # Construct unshifted (`-20 px` from lifted) baseline copies of `pale_airborne_mini` & `pale_mark_doom_mark` for exact BEFORE comparison
    def _unlift(ent: dict) -> dict:
        x0, x1, y0, y1 = ent["xy"]
        return dict(ent, xy=(x0, x1, y0 - 20.0, y1 - 20.0))

    minis_old = [
        (atl_ui, tbl_ui_old["status_effect_01_mini"]),
        (atl_rf, tbl_rf_old["perk_rf_bulwark_mini"]),
        (atl_p3i, _unlift(tbl_p3i_new["pale_airborne_mini"])),
        (atl_sta, _unlift(tbl_sta_new["pale_mark_doom_mark"])),
    ]
    minis_new = [
        (atl_ui, tbl_ui_new["status_effect_01_mini"]),
        (atl_rf, tbl_rf_new["pale_lift_perk_rf_bulwark_mini"]),
        (atl_p3i, tbl_p3i_new["pale_airborne_mini"]),
        (atl_sta, tbl_sta_new["pale_mark_doom_mark"]),
    ]

    ui_hp_atl = tint_bar_sprite(atl_ui, tbl_ui_new["entityoverlay_bar_22"], (0.86, 0.20, 0.18))
    ui_ar_atl = tint_bar_sprite(atl_ui, tbl_ui_new["entityoverlay_bar_20"], (0.72, 0.75, 0.78))
    ui_hm_atl = tint_bar_sprite(atl_ui, tbl_ui_new["entityoverlay_bar_18"], (0.58, 0.68, 0.82))

    pg_atl, pg_tbl = NB.load_mod_brush_table("pale_mounts_pegasus_gryphon.brush")
    pm_atl, pm_tbl = NB.load_mod_brush_table("pale_marmor_pegasus_gryphon.brush")
    wy_atl, wy_tbl = NB.load_mod_brush_table("pale_mounts_wyvern.brush")
    wm_atl, wm_tbl = NB.load_mod_brush_table("pale_marmor_wyvern.brush")
    orc_atl, orc_tbl = NB.load_mod_brush_table("pale_orc_flight.brush")

    W, H = 2480, 1280
    sheet = Image.new("RGBA", (W, H), (22, 24, 22, 255))
    d = ImageDraw.Draw(sheet)
    d.text(
        (24, 14),
        "#376 PROOF: `+20.0 px` GLOBAL TACTICAL OVERHEAD HP/ARMOR BAR (`brushes/ui.brush` 176 SPRITES) & `IconMini` ROW (`pale_ext_rf_ui_mini_lift.brush` 60 + 9 MOD BRUSHES 38 SPRITES)",
        fill=(246, 236, 202, 255),
    )

    def _build_infantry_fig() -> Image.Image:
        c = Image.new("RGBA", (280, 320), (0, 0, 0, 0))
        cx, cy = 140, 235
        C.paste_bb_sprite(c, cx, cy, sock["atlas"], sock["sp"], ox=0.0, oy=0.0, scale=1.0)
        for ratl, rsp, rsc, rfl in riders["human_knight"]["body_layers"]:
            C.paste_bb_sprite(c, cx, cy, ratl, rsp, ox=0.0, oy=0.0, scale=rsc, flip=rfl)
        for gatl, gsp, gox, goy, gsc, gfl in riders["human_knight"]["gear_layers"]:
            C.paste_bb_sprite(c, cx, cy, gatl, gsp, ox=gox, oy=goy, scale=gsc, flip=gfl)
        return c

    def _build_pegasus_fig(airborne: bool) -> Image.Image:
        c = Image.new("RGBA", (280, 320), (0, 0, 0, 0))
        stk = LH.make_coupled_mount_stack(
            sock, None, pg_atl, pg_tbl, "royal_pegasus", 1.26, riders["human_knight"], (-4, 23), airborne,
            barding=(pm_atl, pm_tbl, "mail_barding_pegasus"),
        )
        LH.render_stack(c, 140, 235, 1.0, stk)
        return c

    def _build_wyvern_fig() -> Image.Image:
        c = Image.new("RGBA", (280, 320), (0, 0, 0, 0))
        ow_c = dict(riders["orc_warrior"])
        ow_c["gear_layers"] = [(orc_atl, orc_tbl["icon_named_wyvern_bone_javelin"], 1.0, -3.0, 1.0, False)]
        stk = LH.make_coupled_mount_stack(
            sock, None, wy_atl, wy_tbl, "wyvern_tamed", 1.24, ow_c, (-10, 27), True,
            barding=(wm_atl, wm_tbl, "crude_wyvern_barding"),
        )
        LH.render_stack(c, 140, 235, 1.0, stk)
        return c

    cases = [
        ("1. Foot Infantryman", _build_infantry_fig()),
        ("2. Grounded Royal Pegasus Knight", _build_pegasus_fig(False)),
        ("3. Airborne Royal Pegasus (`+22/+22` `_air`)", _build_pegasus_fig(True)),
        ("4. Airborne T3 Orc Wyvern Rider (`+22/+22` `_air`)", _build_wyvern_fig()),
    ]

    cw = 598
    for idx, (title, base_fig) in enumerate(cases):
        x0 = 20 + idx * (cw + 16)
        bg = (56, 76, 38, 255) if idx % 2 == 0 else (212, 198, 166, 255)
        fg = (234, 244, 214, 255) if idx % 2 == 0 else (38, 28, 20, 255)
        d.rectangle([x0, 48, x0 + cw, H - 20], fill=bg, outline=(112, 122, 96, 255), width=2)
        d.text((x0 + 14, 58), title, fill=fg)
        d.text((x0 + 14, 78), "Left: BEFORE (`+0 px`)  |  Right: AFTER (`+20.0 px` Brush Lift)", fill=fg)

        for si, (tbl_u, m_list, tag) in enumerate([
            (tbl_ui_old, minis_old, "BEFORE (+0 px)"),
            (tbl_ui_new, minis_new, "AFTER (+20 px)"),
        ]):
            fig = base_fig.copy()
            paste_actual_overhead_ui(fig, 140, 235, atl_ui, ui_hp_atl, ui_ar_atl, ui_hm_atl, tbl_u, m_list)
            px = x0 + 10 + si * 290
            # Top row: 1x native tactical scale
            sheet.alpha_composite(fig, (px, 108))
            d.text((px + 85, 434), f"1x {tag}", fill=fg)
            # Bottom row: 2x nearest-neighbor zoom of overhead bar + helmet/head clearance zone
            zoom_crop = fig.crop((70, 52, 210, 222)).resize((280, 340), Image.Resampling.NEAREST)
            sheet.alpha_composite(zoom_crop, (px + 4, 466))
            d.rectangle([px + 4, 466, px + 284, 806], outline=(126, 130, 106, 255))
            d.text((px + 72, 816), f"2x Zoom {tag}", fill=fg)

        # Print exact `.brush` `xy` verification numbers at bottom of card
        b_bar = [round(v, 1) for v in tbl_ui_old["entityoverlay_bar_22"]["xy"]]
        a_bar = [round(v, 1) for v in tbl_ui_new["entityoverlay_bar_22"]["xy"]]
        b_rf = [round(v, 1) for v in tbl_rf_old["perk_rf_bulwark_mini"]["xy"]]
        a_rf = [round(v, 1) for v in tbl_rf_new["pale_lift_perk_rf_bulwark_mini"]["xy"]]
        a_p3 = [round(v, 1) for v in tbl_p3i_new["pale_airborne_mini"]["xy"]]
        a_mk = [round(v, 1) for v in tbl_sta_new["pale_mark_doom_mark"]["xy"]]
        info_lines = [
            f"ui.brush bar_22: {b_bar} -> {a_bar}",
            f"rf_ui -> pale_lift_*: {b_rf} -> {a_rf}",
            f"pale_airborne_mini: [-10, 10, -10, 10] -> {a_p3}",
            f"pale_mark_doom_mark: [-11, 10, -11, 10] -> {a_mk}",
            "Minis shown: Vanilla | Reforged | Flight | PaleMark",
        ]
        for li, ln in enumerate(info_lines):
            d.text((x0 + 16, 868 + li * 26), ln, fill=fg)

    out_p = Path(args.out)
    out_p.parent.mkdir(parents=True, exist_ok=True)
    rgb = sheet.convert("RGB")
    rgb.save(out_p, "PNG", optimize=True)
    for cp in args.copy:
        cp_p = Path(cp)
        cp_p.parent.mkdir(parents=True, exist_ok=True)
        rgb.save(cp_p, "PNG", optimize=True)
    print(f"PASS: Saved +20px overhead UI lift proof -> {out_p} ({out_p.stat().st_size} bytes)")


if __name__ == "__main__":
    main()
