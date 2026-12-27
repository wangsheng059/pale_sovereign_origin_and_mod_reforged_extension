r"""
Wave-2 Contact Sheet Renderer (`mod_src/art/flight_proof/build_wave2_contact_sheet.py`).

Composites ONLY authentic packed `.brush` v17 sprites, camp preview sheets, `70x70` / `58x58` icons,
and §1.7.12 calibrated 2K loading JPGs from `flight_p4_1/staged_nb/` & `flight_p4_2/staged_nb/`:
  - Row 1: All 8 P4-1 Raptor & Vulture Mounts (`tamed_eagle`, `desert_eagle`, `frost_eagle_mount`,
    `golden_eagle`, `undead_eagle`, `bone_eagle`, `carrion_vulture`, `ash_vulture`) + Knight/Lich
  - Row 2: All 5 P4-2 Giant Gryphon Mounts (`tamed_gryphon`, `royal_gryphon`, `sanctum_gryphon`,
    `undead_gryphon`, `dread_gryphon`) + Knight/Lich
  - Row 3: All 4 Ready P4-2 Pegasus Mounts (`pegasus`, `sanctum_pegasus`, `undead_pegasus`,
    `bone_pegasus`) on 1x Tactical Grass & 1.35x Light Parchment
  - Row 4: Left-Native Solo Flyers (`bust_wild_eagle`, `bust_frost_eagle`, `bust_bp_ash_vulture`,
    `bust_wild_gryphon`) + Camp Preview Sheets (`flight_raptor_v0`, `flight_vulture_v0`,
    `flight_gryphon_v0`) + 2K `pale_flight_battle_sanctum_gryphon.jpg`

Zero writes to `mod_src/integration/**`.
"""

from __future__ import annotations

import argparse
import json
import os
import sys
from pathlib import Path
from typing import Dict, List, Optional, Sequence, Tuple

from PIL import Image, ImageDraw

ROOT = Path(r"D:\Battle Brothers V1.5.2.3")
sys.path.insert(0, str(ROOT / r"mod_src\art\cavalry_p3"))
sys.path.insert(0, str(ROOT / r"mod_src\art\flight_proof"))

import p3_core as C  # noqa: E402
import flight_nb_core as NB  # noqa: E402

HERE = Path(__file__).resolve().parent
P41_STAGED = ROOT / r"mod_src\art\flight_p4_1\staged_nb"
P42_STAGED = ROOT / r"mod_src\art\flight_p4_2\staged_nb"


def load_staged_brush(staged_root: Path, brush_name: str) -> Tuple[Image.Image, Dict[str, dict]]:
    bp = staged_root / "brushes" / brush_name
    img_rel, _, tbl = C.parse_brush_verify(bp.read_bytes(), check_uv_overlap=True)
    atl = Image.open(staged_root / img_rel.replace("/", os.sep)).convert("RGBA")
    return atl, tbl


def load_riders_with_gear() -> Dict[str, dict]:
    riders = NB.get_authentic_riders()
    atli, bi = NB.load_vanilla_brush_table("data/data_001.dat", "brushes/entity_icons.brush")
    out = {}
    for k, v in riders.items():
        d = {"head_layers": list(v["head_layers"]), "body_layers": list(v["body_layers"]), "gear_layers": []}
        if k == "human_knight":
            d["gear_layers"] = [
                (atli, bi["shield_kite_01"], 1, -13, 1.00, False),
                (atli, bi["icon_spear_03"], -14, -11, 1.00, False),
            ]
        out[k] = d
    return out


def render_stack(canvas: Image.Image, cx: int, cy: int, zoom: float, layers: Sequence[Tuple]) -> None:
    for item in layers:
        atl, sp, ox, oy, sc = item[:5]
        am = item[5] if len(item) > 5 else 1.0
        fl = bool(item[6]) if len(item) > 6 else False
        C.paste_bb_sprite(canvas, cx, cy, atl, sp, ox=ox * zoom, oy=oy * zoom, flip=fl, scale=sc * zoom, alpha_mult=am)


def make_mount_stack(
    sock: dict,
    shadow_pair: Optional[Tuple[Image.Image, dict]],
    atl: Image.Image,
    tbl: Dict[str, dict],
    mid: str,
    s_scale: float,
    rdef: dict,
    rseat: Tuple[int, int],
    air: bool,
    with_rider: bool,
) -> List[Tuple]:
    suf = "_air" if air else ""
    hover = air and with_rider
    lift_m = 12.0 if hover else 0.0
    rx, ry = float(rseat[0]), float(rseat[1])
    lift_r = min(32.0, ry + 5.0) if hover else ry
    stk: List[Tuple] = [(sock["atlas"], sock["sp"], 0.0, 4.0, s_scale)]
    if hover and shadow_pair is not None:
        stk.append((shadow_pair[0], shadow_pair[1], 0.0, -8.0, 0.80, 0.70))
    stk.append((atl, tbl[f"pale_mount_back_{mid}{suf}"], 0.0, lift_m, 1.0))
    ks = f"pale_mount_saddle_{mid}{suf}"
    if ks in tbl:
        stk.append((atl, tbl[ks], 0.0, lift_m, 1.0))
    if with_rider:
        for ratl, rsp, rsc, rfl in rdef["body_layers"]:
            stk.append((ratl, rsp, rx, lift_r, rsc, 1.0, rfl))
    stk.append((atl, tbl[f"pale_mount_front_{mid}{suf}"], 0.0, lift_m, 1.0))
    if with_rider:
        for gatl, gsp, gox, goy, gsc, gfl in rdef["gear_layers"]:
            stk.append((gatl, gsp, rx + gox, lift_r + goy, gsc, 1.0, gfl))
    return stk


def make_solo_stack(
    beast_sock: Tuple[Image.Image, dict],
    shadow_pair: Optional[Tuple[Image.Image, dict]],
    atl: Image.Image,
    tbl: Dict[str, dict],
    brush_id: str,
    s_scale: float,
    hover: bool,
) -> List[Tuple]:
    lift = 18.0 if hover else 0.0
    stk: List[Tuple] = [(beast_sock[0], beast_sock[1], 0.0, 4.0, s_scale)]
    if hover and shadow_pair is not None:
        stk.append((shadow_pair[0], shadow_pair[1], 0.0, -8.0, 0.85, 0.72))
    stk.append((atl, tbl[brush_id], 0.0, lift, 1.0, 1.0, False))
    return stk


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--copy-dir", action="append", default=[], help="Additional output dirs to copy PNG.")
    args = parser.parse_args()

    sock = NB.get_socket_pedestal()
    riders = load_riders_with_gear()
    shadow_pair: Optional[Tuple[Image.Image, dict]] = None
    for bf_p in sorted((NB.MOD_ROOT / "brushes").glob("pale_flight*.brush")):
        try:
            s_atl, s_tbl = NB.load_mod_brush_table(bf_p.name)
            for cand_k in ("pale_fly_shadow_med", "pale_fly_shadow_medium", "pale_fly_shadow"):
                if cand_k in s_tbl:
                    shadow_pair = (s_atl, s_tbl[cand_k])
                    break
            if shadow_pair is not None:
                break
        except Exception:
            continue
    try:
        beast_base = NB.find_vanilla_sprite("bust_base_beasts")
    except KeyError:
        beast_base = (sock["atlas"], sock["sp"])

    atl_41m, tbl_41m = load_staged_brush(P41_STAGED, "pale_mounts_raptor_vulture.brush")
    atl_41b, tbl_41b = load_staged_brush(P41_STAGED, "pale_raptor_vulture_beasts.brush")
    atl_42m, tbl_42m = load_staged_brush(P42_STAGED, "pale_mounts_pegasus_gryphon.brush")
    atl_42b, tbl_42b = load_staged_brush(P42_STAGED, "pale_gryphon_beasts.brush")

    p42_aud = json.loads((P42_STAGED / "nb_repack_audit.json").read_text(encoding="utf-8"))

    W, H = 2960, 2140
    sheet = Image.new("RGBA", (W, H), (24, 26, 24, 255))
    d = ImageDraw.Draw(sheet)
    d.text(
        (24, 14),
        "WAVE 2 NANO BANANA VERIFICATION SHEET - 6 EAGLES + 2 VULTURES (432 BRUSHES), 5 GRYPHONS + 4 PEGASUS V4 FUSIONS (486 BRUSHES) & 4 LEFT-NATIVE SOLO FLYERS (140 BRUSHES)",
        fill=(242, 232, 204, 255),
    )

    # -----------------------------------------------------------------------
    # ROW 1: 8 Raptor & Vulture Mounts (6 Eagles + 2 Vultures)
    # -----------------------------------------------------------------------
    y1 = 44
    d.rectangle([20, y1, W - 20, y1 + 470], fill=(38, 44, 36, 255), outline=(96, 114, 84, 255))
    d.text(
        (34, y1 + 10),
        "ROW 1 - P4-1 RAPTORS & VULTURES (`pale_mounts_raptor_vulture.brush` = 432 Brushes): 6 Giant Eagles + 2 Vultures (Grounded + Rider | Hover `_air` + Rider | 0.0% Face Overlap)",
        fill=(214, 244, 196, 255),
    )

    birds_8 = [
        ("tamed_eagle", 1.22, "human_knight", (-3, 19)),
        ("desert_eagle", 1.22, "human_knight", (-3, 19)),
        ("frost_eagle_mount", 1.23, "human_knight", (-3, 19)),
        ("golden_eagle", 1.24, "human_knight", (-3, 20)),
        ("undead_eagle", 1.22, "ascended_lich", (-3, 24)),
        ("bone_eagle", 1.23, "ascended_lich", (-3, 24)),
        ("carrion_vulture", 1.22, "human_knight", (-3, 19)),
        ("ash_vulture", 1.23, "ascended_lich", (-3, 24)),
    ]
    for idx, (mid, ssc, rk, rseat) in enumerate(birds_8):
        x0 = 32 + idx * 362
        bg = (58, 79, 40, 255) if idx % 2 == 0 else (212, 198, 166, 255)
        fg = (228, 238, 212, 255) if idx % 2 == 0 else (42, 32, 22, 255)
        d.rectangle([x0, y1 + 36, x0 + 352, y1 + 456], fill=bg, outline=(102, 112, 92, 255))
        d.text((x0 + 8, y1 + 42), mid, fill=fg)
        render_stack(sheet, x0 + 95, y1 + 215, 0.94, make_mount_stack(sock, shadow_pair, atl_41m, tbl_41m, mid, ssc, riders[rk], rseat, False, True))
        render_stack(sheet, x0 + 245, y1 + 240, 0.90, make_mount_stack(sock, shadow_pair, atl_41m, tbl_41m, mid, ssc, riders[rk], rseat, True, True))
        for vi in range(4):
            vtag = "" if vi == 0 else f"_v{vi}"
            ic_p = P41_STAGED / f"gfx/ui/items/mounts/pale_mount_{mid}{vtag}_70x70.png"
            if ic_p.is_file():
                d.rectangle([x0 + 12 + vi * 82, y1 + 372, x0 + 82 + vi * 82, y1 + 442], fill=(32, 36, 30, 255), outline=(88, 96, 80, 255))
                sheet.alpha_composite(Image.open(ic_p).convert("RGBA"), (x0 + 12 + vi * 82, y1 + 372))

    # -----------------------------------------------------------------------
    # ROW 2: 5 Giant Gryphon Mounts
    # -----------------------------------------------------------------------
    y2 = 528
    d.rectangle([20, y2, W - 20, y2 + 476], fill=(36, 40, 48, 255), outline=(88, 98, 118, 255))
    d.text(
        (34, y2 + 10),
        "ROW 2 - P4-2 GIANT GRYPHON MOUNTS (270 Brushes): `tamed_gryphon`, `royal_gryphon`, `sanctum_gryphon`, `undead_gryphon`, `dread_gryphon` + `flight_gryphon_v0..v3.png` Camp Sheets",
        fill=(208, 238, 252, 255),
    )

    gryphons_5 = [
        ("tamed_gryphon", 1.28, "human_knight", (-4, 24)),
        ("royal_gryphon", 1.29, "human_knight", (-4, 24)),
        ("sanctum_gryphon", 1.29, "human_knight", (-4, 24)),
        ("undead_gryphon", 1.28, "ascended_lich", (-4, 27)),
        ("dread_gryphon", 1.30, "ascended_lich", (-4, 27)),
    ]
    for idx, (mid, ssc, rk, rseat) in enumerate(gryphons_5):
        x0 = 32 + idx * 580
        bg = (212, 198, 166, 255) if idx % 2 == 0 else (58, 79, 40, 255)
        fg = (42, 32, 22, 255) if idx % 2 == 0 else (228, 238, 212, 255)
        d.rectangle([x0, y2 + 36, x0 + 566, y2 + 462], fill=bg, outline=(108, 112, 98, 255))
        d.text((x0 + 10, y2 + 42), f"1x `{mid}` (Grounded + Rider | Hover `_air` + Rider)", fill=fg)
        render_stack(sheet, x0 + 165, y2 + 240, 1.0, make_mount_stack(sock, shadow_pair, atl_42m, tbl_42m, mid, ssc, riders[rk], rseat, False, True))
        render_stack(sheet, x0 + 415, y2 + 252, 1.0, make_mount_stack(sock, shadow_pair, atl_42m, tbl_42m, mid, ssc, riders[rk], rseat, True, True))
        for vi in range(4):
            vtag = "" if vi == 0 else f"_v{vi}"
            ic_p = P42_STAGED / f"gfx/ui/items/mounts/pale_mount_{mid}{vtag}_70x70.png"
            if ic_p.is_file():
                d.rectangle([x0 + 14 + vi * 78, y2 + 380, x0 + 84 + vi * 78, y2 + 450], fill=(32, 34, 38, 255), outline=(88, 92, 102, 255))
                sheet.alpha_composite(Image.open(ic_p).convert("RGBA"), (x0 + 14 + vi * 78, y2 + 380))

    # -----------------------------------------------------------------------
    # ROW 3: 4 Ready Pegasus Mounts (`pegasus`, `sanctum_pegasus`, `undead_pegasus`, `bone_pegasus`)
    # -----------------------------------------------------------------------
    y3 = 1018
    d.rectangle([20, y3, W - 20, y3 + 480], fill=(42, 38, 34, 255), outline=(112, 98, 82, 255))
    d.text(
        (34, y3 + 10),
        "ROW 3 - P4-2 PEGASUS MOUNTS (216 Brushes Ready; Pixel-Locked `cavalry_p3` v4 Horse Torsos + Shoulder Wings): `pegasus`, `sanctum_pegasus`, `undead_pegasus`, `bone_pegasus`",
        fill=(248, 228, 196, 255),
    )

    pegasus_4 = [
        ("pegasus", 1.26, "human_knight", (-2, 26)),
        ("sanctum_pegasus", 1.27, "human_knight", (-2, 26)),
        ("undead_pegasus", 1.26, "ascended_lich", (-3, 27)),
        ("bone_pegasus", 1.27, "ascended_lich", (-3, 28)),
    ]
    for idx, (mid, ssc, rk, rseat) in enumerate(pegasus_4):
        x0 = 32 + idx * 726
        bg = (58, 79, 40, 255) if idx % 2 == 0 else (212, 198, 166, 255)
        fg = (228, 238, 212, 255) if idx % 2 == 0 else (42, 32, 22, 255)
        d.rectangle([x0, y3 + 36, x0 + 712, y3 + 466], fill=bg, outline=(108, 112, 98, 255))
        d.text((x0 + 10, y3 + 42), f"1x `{mid}` (Folded Bare | Grounded + Rider | Hover `_air` + Rider)", fill=fg)
        render_stack(sheet, x0 + 125, y3 + 245, 1.0, make_mount_stack(sock, shadow_pair, atl_42m, tbl_42m, mid, ssc, riders[rk], rseat, False, False))
        render_stack(sheet, x0 + 330, y3 + 245, 1.0, make_mount_stack(sock, shadow_pair, atl_42m, tbl_42m, mid, ssc, riders[rk], rseat, False, True))
        render_stack(sheet, x0 + 565, y3 + 258, 1.0, make_mount_stack(sock, shadow_pair, atl_42m, tbl_42m, mid, ssc, riders[rk], rseat, True, True))
        for vi in range(4):
            vtag = "" if vi == 0 else f"_v{vi}"
            ic_p = P42_STAGED / f"gfx/ui/items/mounts/pale_mount_{mid}{vtag}_70x70.png"
            if ic_p.is_file():
                d.rectangle([x0 + 14 + vi * 78, y3 + 384, x0 + 84 + vi * 78, y3 + 454], fill=(32, 34, 38, 255), outline=(88, 92, 102, 255))
                sheet.alpha_composite(Image.open(ic_p).convert("RGBA"), (x0 + 14 + vi * 78, y3 + 384))

    # -----------------------------------------------------------------------
    # ROW 4: Left-Native Solo Flyers + 3 Family Camp Sheets + 2K Sanctum Gryphon Loading Screen
    # -----------------------------------------------------------------------
    y4 = 1512
    d.rectangle([20, y4, W - 20, H - 20], fill=(32, 32, 36, 255), outline=(96, 92, 82, 255))

    # Left panel: 4 Left-Native Solo Enemy Flyers (`wild_eagle`, `frost_eagle`, `bp_ash_vulture`, `wild_gryphon`)
    d.rectangle([32, y4 + 14, 1210, H - 34], fill=(58, 79, 40, 255), outline=(96, 120, 74, 255))
    d.text((44, y4 + 22), "LEFT-NATIVE SOLO FLYERS (140 Brushes): `wild_eagle`, `frost_eagle`, `bp_ash_vulture`, `wild_gryphon` (Folded & `_air`)", fill=(228, 238, 212, 255))
    solos = [
        (atl_41b, tbl_41b, "bust_wild_eagle", 1.22, P41_STAGED, "wild_eagle_orientation.png"),
        (atl_41b, tbl_41b, "bust_frost_eagle", 1.23, P41_STAGED, "frost_eagle_orientation.png"),
        (atl_41b, tbl_41b, "bust_bp_ash_vulture", 1.23, P41_STAGED, "bp_ash_vulture_orientation.png"),
        (atl_42b, tbl_42b, "bust_wild_gryphon", 1.28, P42_STAGED, "wild_gryphon_orientation.png"),
    ]
    for si, (satl, stbl, bid, ssc, sdir, onm) in enumerate(solos):
        sx = 48 + si * 288
        render_stack(sheet, sx + 90, y4 + 220, 0.92, make_solo_stack(beast_base, shadow_pair, satl, stbl, bid, ssc, False))
        render_stack(sheet, sx + 185, y4 + 410, 0.88, make_solo_stack(beast_base, shadow_pair, satl, stbl, f"{bid}_air", ssc, True))
        op = sdir / "gfx/ui/orientation" / onm
        if op.is_file():
            d.rectangle([sx + 8, y4 + 516, sx + 70, y4 + 578], fill=(32, 36, 30, 255), outline=(92, 106, 78, 255))
            sheet.alpha_composite(Image.open(op).convert("RGBA"), (sx + 10, y4 + 518))

    # Middle panel: 3 Family Camp Preview Sheets (`flight_raptor_v0`, `flight_vulture_v0`, `flight_gryphon_v0`)
    d.rectangle([1226, y4 + 14, 2006, H - 34], fill=(44, 42, 38, 255), outline=(108, 102, 88, 255))
    d.text((1238, y4 + 22), "Camp Sheets (`0` Border Clip): Raptor (60), Vulture (20), Gryphon (50)", fill=(238, 230, 208, 255))
    for ci, (cp, cw, ch, cy_off) in enumerate([
        (P41_STAGED / "gfx/ui/mounts/preview/flight_raptor_v0.png", 365, 255, 52),
        (P41_STAGED / "gfx/ui/mounts/preview/flight_vulture_v0.png", 365, 115, 322),
        (P42_STAGED / "gfx/ui/mounts/preview/flight_gryphon_v0.png", 380, 255, 52),
    ]):
        if cp.is_file():
            cim = Image.open(cp).convert("RGBA").resize((cw, ch), Image.Resampling.LANCZOS)
            cx_off = 1238 if ci < 2 else 1614
            sheet.alpha_composite(cim, (cx_off, y4 + cy_off))

    # Right panel: 2K `pale_flight_battle_sanctum_gryphon.jpg`
    ld_p = P42_STAGED / "gfx/ui/screens/pale_flight_battle_sanctum_gryphon.jpg"
    if ld_p.is_file():
        ld_m = p42_aud["loading_1080p_metrics"]["pale_flight_battle_sanctum_gryphon.jpg"]
        d.text(
            (2024, y4 + 22),
            f"2K `pale_flight_battle_sanctum_gryphon.jpg` (2560x1440)\n"
            f"1080p: MedY={ld_m['median_y']} [70-75], LapRMS={ld_m['lap_rms']} [10-15], LocalRMS={ld_m['local_rms']}",
            fill=(212, 244, 196, 255),
        )
        ld_im = Image.open(ld_p).convert("RGB").resize((900, 506), Image.Resampling.LANCZOS)
        sheet.paste(ld_im, (2024, y4 + 74))

    out_p = HERE / "wave2_raptors_gryphons_pegasus_proof.png"
    rgb_out = sheet.convert("RGB")
    rgb_out.save(out_p, optimize=True)
    for cdir in args.copy_dir:
        if cdir:
            cp = Path(cdir)
            cp.mkdir(parents=True, exist_ok=True)
            rgb_out.save(cp / out_p.name, optimize=True)
    print(f"Saved Wave-2 contact sheet -> {out_p} ({out_p.stat().st_size} bytes)")


if __name__ == "__main__":
    main()
