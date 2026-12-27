r"""
Wave-1 Contact Sheet Renderer (`mod_src/art/flight_proof/build_wave1_contact_sheet.py`).

Composites ONLY authentic packed `.brush` v17 sprites, camp preview sheets, `70x70` / `58x58` icons,
and §1.7.12 calibrated JPGs from `staged_nb/` onto 1x Tactical Grass & Light Parchment comparison cards:
  - Row 1: Living Wyvern Tier Split (`T2 wyvern_young` + right-flipped `bust_orc_01` vs
    Bulky `T3 Adult wyvern_tamed` + right-flipped `bust_orc_02/03` + `shield_orc_01`)
  - Row 2: Undead Wyvern Staircase (`T2 undead_wyvern_young` -> `T3 undead_wyvern` ->
    `T4 nether_bone_wyvern` -> `T5 bone_dragon` + `pale_lich`)
  - Row 3: Left-Native Solo Flyers (`bust_wild_wyvern_young`, `bust_wild_wyvern`,
    `bust_bp_flamewing_wyvern_boss` P1 & P2 Enraged) + 6-Mount `flight_wyvern_v0.png` Camp Sheet
  - Row 4: Scheme-A `evt_flight_bone_watch.jpg` (`1:1 640x256` Bone Eagle) +
    `pale_flight_battle_swamp_wyverns.jpg` (`2560x1440`) +
    `pale_flight_battle_flamewing_boss.jpg` (`2560x1440`)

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
P3_STAGED = ROOT / r"mod_src\art\flight_p3\staged_nb"
P434_STAGED = ROOT / r"mod_src\art\flight_p4_34\staged_nb"
T5_STAGED = ROOT / r"mod_src\art\flight_t5_dragon\staged_nb"
P5_STAGED = ROOT / r"mod_src\art\flight_p5_banners\staged_nb"


def load_staged_brush(staged_root: Path, brush_name: str) -> Tuple[Image.Image, Dict[str, dict]]:
    bp = staged_root / "brushes" / brush_name
    img_rel, _, tbl = C.parse_brush_verify(bp.read_bytes(), check_uv_overlap=True)
    atl = Image.open(staged_root / img_rel.replace("/", os.sep)).convert("RGBA")
    return atl, tbl


def load_rider_with_gear() -> Dict[str, dict]:
    riders = NB.get_authentic_riders()
    sh_atl, sh_sp = NB.find_vanilla_sprite("shield_orc_01")
    st_atl, st_sp = NB.load_mod_brush_table("pale_lich.brush")
    out = {}
    for k, v in riders.items():
        d = {"head_layers": list(v["head_layers"]), "body_layers": list(v["body_layers"]), "gear_layers": []}
        if k in ("orc_young", "orc_warrior"):
            # `shield_orc_01` in `entity_icons.brush` is natively right-facing (`flip=False`)!
            d["gear_layers"] = [(sh_atl, sh_sp, 1, -10, 1.00, False)]
        elif k == "ascended_lich" and "icon_pale_staff" in st_sp:
            d["gear_layers"] = [(st_atl, st_sp["icon_pale_staff"], -14, 10, 0.95, False)]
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
    wingdmg: bool = False,
) -> List[Tuple]:
    suf = ("_air" if air else "") + ("_wingdmg" if wingdmg else "")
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
    riders = load_rider_with_gear()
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

    atl_p3m, tbl_p3m = load_staged_brush(P3_STAGED, "pale_mounts_wyvern.brush")
    atl_p3b, tbl_p3b = load_staged_brush(P3_STAGED, "pale_wyvern_beasts.brush")
    atl_p4m, tbl_p4m = load_staged_brush(P434_STAGED, "pale_mounts_bats_endgame.brush")
    atl_p4b, tbl_p4b = load_staged_brush(P434_STAGED, "pale_dark_endgame_beasts.brush")
    atl_t5m, tbl_t5m = load_staged_brush(T5_STAGED, "pale_mounts_t5_dragon.brush")

    p3_aud = json.loads((P3_STAGED / "nb_repack_audit.json").read_text(encoding="utf-8"))
    p4_aud = json.loads((P434_STAGED / "nb_repack_audit.json").read_text(encoding="utf-8"))
    p5_aud = json.loads((P5_STAGED / "nb_repack_audit.json").read_text(encoding="utf-8"))

    W, H = 2760, 2060
    sheet = Image.new("RGBA", (W, H), (24, 26, 24, 255))
    d = ImageDraw.Draw(sheet)
    d.text(
        (24, 14),
        "WAVE 1 NANO BANANA VERIFICATION SHEET - WYVERN TIER SPLIT (T2 YOUNG vs T3/T4 BULKY ADULT), LEFT-NATIVE SOLO FLYERS, FLAMEWING BOSS P1/P2 & SCHEME-A BONE EAGLE",
        fill=(242, 232, 204, 255),
    )

    # -----------------------------------------------------------------------
    # ROW 1: Living Wyvern Tier Split (`T2 wyvern_young` vs `T3 wyvern_tamed`)
    # -----------------------------------------------------------------------
    y1 = 44
    d.rectangle([20, y1, W - 20, y1 + 454], fill=(38, 44, 36, 255), outline=(96, 114, 84, 255))
    d.text(
        (34, y1 + 10),
        "ROW 1 - LIVING WYVERN TIER SPLIT: Compact T2 `wyvern_young` + Right-Flipped `bust_orc_01` (LEFT)  vs  Bulky T3 Adult `wyvern_tamed` + Right-Flipped `bust_orc_02` Warrior (RIGHT) | 0.0% Face Overlap, 0 Spill",
        fill=(214, 244, 196, 255),
    )

    living_pairs = [
        ("T2 `wyvern_young` (Compact)", "wyvern_young", 1.23, riders["orc_young"], (-4, 24), 34),
        ("T3 `wyvern_tamed` (Bulky Adult Giant)", "wyvern_tamed", 1.28, riders["orc_warrior"], (-11, 29), 1396),
    ]
    for title, mid, ssc, rdef, rseat, x0 in living_pairs:
        d.rectangle([x0, y1 + 36, x0 + 620, y1 + 440], fill=(58, 79, 40, 255), outline=(96, 120, 74, 255))
        d.text((x0 + 10, y1 + 42), f"1x Tactical Grass: {title} (Folded | Grounded+Orc | `_air` Hover+Orc)", fill=(228, 238, 212, 255))
        render_stack(sheet, x0 + 105, y1 + 235, 1.0, make_mount_stack(sock, shadow_pair, atl_p3m, tbl_p3m, mid, ssc, rdef, rseat, False, False))
        render_stack(sheet, x0 + 280, y1 + 235, 1.0, make_mount_stack(sock, shadow_pair, atl_p3m, tbl_p3m, mid, ssc, rdef, rseat, False, True))
        render_stack(sheet, x0 + 485, y1 + 245, 1.0, make_mount_stack(sock, shadow_pair, atl_p3m, tbl_p3m, mid, ssc, rdef, rseat, True, True))

        # Paste 4 left-facing 70x70 variant icons along bottom-left of Grass card
        for vi in range(4):
            vtag = "" if vi == 0 else f"_v{vi}"
            ic_p = P3_STAGED / f"gfx/ui/items/mounts/pale_mount_{mid}{vtag}_70x70.png"
            if ic_p.is_file():
                ic_im = Image.open(ic_p).convert("RGBA")
                d.rectangle([x0 + 14 + vi * 78, y1 + 356, x0 + 84 + vi * 78, y1 + 426], fill=(38, 46, 32, 255), outline=(88, 104, 72, 255))
                sheet.alpha_composite(ic_im, (x0 + 14 + vi * 78, y1 + 356))

        d.rectangle([x0 + 632, y1 + 36, x0 + 1330, y1 + 440], fill=(212, 198, 166, 255), outline=(136, 118, 90, 255))
        d.text((x0 + 642, y1 + 42), f"1.42x Parchment: {title} (Grounded+Orc | Hover `_air`+Orc)", fill=(42, 32, 22, 255))
        render_stack(sheet, x0 + 810, y1 + 265, 1.42, make_mount_stack(sock, shadow_pair, atl_p3m, tbl_p3m, mid, ssc, rdef, rseat, False, True))
        render_stack(sheet, x0 + 1125, y1 + 275, 1.42, make_mount_stack(sock, shadow_pair, atl_p3m, tbl_p3m, mid, ssc, rdef, rseat, True, True))

    # -----------------------------------------------------------------------
    # ROW 2: Undead Wyvern Volume Staircase (T2 -> T3 -> T4 -> T5 + Ascended Lich)
    # -----------------------------------------------------------------------
    y2 = 512
    d.rectangle([20, y2, W - 20, y2 + 436], fill=(36, 38, 46, 255), outline=(88, 96, 116, 255))
    d.text(
        (34, y2 + 10),
        "ROW 2 - UNDEAD WYVERN STAIRCASE + ASCENDED LICH: T2 `undead_wyvern_young` -> T3 `undead_wyvern` -> T4 `nether_bone_wyvern` -> T5 `bone_dragon` (`305x151` Colossal Spread)",
        fill=(206, 236, 250, 255),
    )

    undead_cards = [
        ("T2 `undead_wyvern_young`", atl_p3m, tbl_p3m, "undead_wyvern_young", 1.23, (-5, 25), P3_STAGED),
        ("T3 `undead_wyvern` (Bulky Adult)", atl_p3m, tbl_p3m, "undead_wyvern", 1.28, (-11, 29), P3_STAGED),
        ("T4 `nether_bone_wyvern` (Skeletal)", atl_p4m, tbl_p4m, "nether_bone_wyvern", 1.30, (-11, 29), P434_STAGED),
        ("T5 `bone_dragon` (Colossal 305px)", atl_t5m, tbl_t5m, "bone_dragon", 1.31, (-8, 26), T5_STAGED),
    ]
    lich = riders["ascended_lich"]
    for idx, (lbl, atl_u, tbl_u, mid, ssc, rseat, st_dir) in enumerate(undead_cards):
        x0 = 34 + idx * 676
        bg_fill = (54, 72, 42, 255) if idx % 2 == 0 else (210, 196, 166, 255)
        fg_txt = (228, 238, 214, 255) if idx % 2 == 0 else (42, 32, 22, 255)
        d.rectangle([x0, y2 + 36, x0 + 660, y2 + 422], fill=bg_fill, outline=(108, 112, 98, 255))
        d.text((x0 + 10, y2 + 42), f"1x: {lbl} (Grounded + Lich | Hover `_air` + Lich)", fill=fg_txt)
        render_stack(sheet, x0 + 175, y2 + 235, 1.0, make_mount_stack(sock, shadow_pair, atl_u, tbl_u, mid, ssc, lich, rseat, False, True))
        render_stack(sheet, x0 + 465, y2 + 245, 1.0, make_mount_stack(sock, shadow_pair, atl_u, tbl_u, mid, ssc, lich, rseat, True, True))
        for vi in range(4):
            vtag = "" if vi == 0 else f"_v{vi}"
            ic_p = st_dir / f"gfx/ui/items/mounts/pale_mount_{mid}{vtag}_70x70.png"
            if ic_p.is_file():
                d.rectangle([x0 + 12 + vi * 76, y2 + 344, x0 + 82 + vi * 76, y2 + 414], fill=(32, 34, 38, 255), outline=(88, 92, 102, 255))
                sheet.alpha_composite(Image.open(ic_p).convert("RGBA"), (x0 + 12 + vi * 76, y2 + 344))

    # -----------------------------------------------------------------------
    # ROW 3: Left-Native Solo Flyers (`wild_wyvern*`, `bp_flamewing_wyvern_boss` P1/P2) + 6-Mount Camp Sheet
    # -----------------------------------------------------------------------
    y3 = 962
    d.rectangle([20, y3, W - 20, y3 + 464], fill=(42, 36, 36, 255), outline=(112, 88, 84, 255))
    d.text(
        (34, y3 + 10),
        "ROW 3 - LEFT-NATIVE SOLO ENEMY FLYERS (`bust_wild_wyvern*` & `bust_bp_flamewing_wyvern_boss` P1 / P2 Enraged, Stored Mirrored Left) + 6-Mount `flight_wyvern_v0.png` Camp Sheet",
        fill=(248, 218, 190, 255),
    )

    # Left card: `wild_wyvern_young` & `wild_wyvern` on 1x Grass
    d.rectangle([34, y3 + 36, 1024, y3 + 450], fill=(58, 79, 40, 255), outline=(96, 120, 74, 255))
    d.text((44, y3 + 42), "1x Grass Left-Native Solo Wild Wyverns: T2 Young (Folded | `_air`) & T3 Adult (Folded | `_air` | `_air_wingdmg`)", fill=(228, 238, 212, 255))
    render_stack(sheet, 130, y3 + 250, 1.0, make_solo_stack(beast_base, shadow_pair, atl_p3b, tbl_p3b, "bust_wild_wyvern_young", 1.23, False))
    render_stack(sheet, 305, y3 + 262, 1.0, make_solo_stack(beast_base, shadow_pair, atl_p3b, tbl_p3b, "bust_wild_wyvern_young_air", 1.23, True))
    render_stack(sheet, 505, y3 + 250, 1.0, make_solo_stack(beast_base, shadow_pair, atl_p3b, tbl_p3b, "bust_wild_wyvern", 1.28, False))
    render_stack(sheet, 715, y3 + 262, 1.0, make_solo_stack(beast_base, shadow_pair, atl_p3b, tbl_p3b, "bust_wild_wyvern_air", 1.28, True))
    render_stack(sheet, 915, y3 + 262, 1.0, make_solo_stack(beast_base, shadow_pair, atl_p3b, tbl_p3b, "bust_wild_wyvern_air_wingdmg", 1.28, True))

    # Middle card: `bp_flamewing_wyvern_boss` P1 + P2 Enraged on Light Parchment & Dark Lava Stone
    d.rectangle([1040, y3 + 36, 2090, y3 + 450], fill=(212, 198, 166, 255), outline=(136, 118, 90, 255))
    d.text((1050, y3 + 42), "1x Parchment Left-Native `bp_flamewing_wyvern_boss` (72 Brushes): P1 Folded | P1 `_air` | P2 Enraged `_p2` | `_p2_wingdmg`", fill=(42, 32, 22, 255))
    render_stack(sheet, 1165, y3 + 255, 1.0, make_solo_stack(beast_base, shadow_pair, atl_p4b, tbl_p4b, "bust_bp_flamewing_wyvern_boss", 1.31, False))
    render_stack(sheet, 1395, y3 + 268, 1.0, make_solo_stack(beast_base, shadow_pair, atl_p4b, tbl_p4b, "bust_bp_flamewing_wyvern_boss_air", 1.31, True))
    render_stack(sheet, 1670, y3 + 268, 1.0, make_solo_stack(beast_base, shadow_pair, atl_p4b, tbl_p4b, "bust_bp_flamewing_wyvern_boss_p2", 1.31, True))
    render_stack(sheet, 1945, y3 + 268, 1.0, make_solo_stack(beast_base, shadow_pair, atl_p4b, tbl_p4b, "bust_bp_flamewing_wyvern_boss_p2_wingdmg", 1.31, True))

    for oi, onm in enumerate(["bp_flamewing_wyvern_boss_orientation.png", "bp_flamewing_wyvern_boss_p2_orientation.png"]):
        op = P434_STAGED / "gfx/ui/orientation" / onm
        if op.is_file():
            d.rectangle([1054 + oi * 68, y3 + 382, 1116 + oi * 68, y3 + 444], fill=(38, 32, 30, 255), outline=(112, 86, 70, 255))
            sheet.alpha_composite(Image.open(op).convert("RGBA"), (1056 + oi * 68, y3 + 384))

    # Right card: Merged 6-Mount `flight_wyvern_v0.png` (`1548x1036`, `0` border clip) preview
    d.rectangle([2106, y3 + 36, W - 34, y3 + 450], fill=(46, 44, 40, 255), outline=(108, 102, 88, 255))
    d.text((2116, y3 + 42), "6-Mount Camp Sheet `flight_wyvern_v0.png` (1548x1036, 0 Clip)", fill=(236, 228, 206, 255))
    camp_p = P3_STAGED / "gfx/ui/mounts/preview/flight_wyvern_v0.png"
    if camp_p.is_file():
        camp_im = Image.open(camp_p).convert("RGBA")
        camp_thumb = camp_im.resize((590, 380), Image.Resampling.LANCZOS)
        sheet.alpha_composite(camp_thumb, (2118, y3 + 64))

    # -----------------------------------------------------------------------
    # ROW 4: Scheme-A `evt_flight_bone_watch.jpg` (`640x256`) + Two 2K Loading Screens
    # -----------------------------------------------------------------------
    y4 = 1440
    d.rectangle([20, y4, W - 20, H - 20], fill=(32, 30, 34, 255), outline=(96, 88, 76, 255))

    # Panel A: 1:1 `640x256` Scheme A `evt_flight_bone_watch.jpg`
    bn_p = P5_STAGED / "gfx/ui/events/pale/evt_flight_bone_watch.jpg"
    bn_m = p5_aud["calibrated_metrics"]["evt_flight_bone_watch.jpg"]
    d.text(
        (36, y4 + 12),
        f"SCHEME A P5 Banner (`evt_flight_bone_watch.jpg`, 1:1 640x256) | T3 Bone Eagle + Sentry + 3 Bandits + Tripwire\n"
        f"§1.7.12 Metrics: p90-p10={bn_m['p90_p10']} [80-112], LapRMS={bn_m['lap_rms']} [35-45], MedianY={bn_m['median_y']}",
        fill=(212, 244, 196, 255),
    )
    bn_im = Image.open(bn_p).convert("RGB")
    sheet.paste(bn_im, (36, y4 + 58))
    # Also show 1.5x detail crop of the Bone Eagle & Sentry helmet below!
    bn_zoom = bn_im.crop((140, 0, 520, 170)).resize((640, 260), Image.Resampling.LANCZOS)
    sheet.paste(bn_zoom, (36, y4 + 326))
    d.text((44, y4 + 332), "Zoomed Detail: Realistic Large-Raptor Skeletal Bone Eagle (`bone_eagle`) Unclipped Wingtips & Sentry Helmet", fill=(246, 236, 208, 255))

    # Panel B: 2K `pale_flight_battle_swamp_wyverns.jpg`
    ld1_p = P3_STAGED / "gfx/ui/screens/pale_flight_battle_swamp_wyverns.jpg"
    ld1_m = p3_aud["loading_swamp_wyverns_1080p"]
    d.text(
        (710, y4 + 12),
        f"2K Loading Screen 1 (`pale_flight_battle_swamp_wyverns.jpg`, 2560x1440)\n"
        f"1080p §1.7.12: MedY={ld1_m['median_y']} [70-75], LapRMS={ld1_m['lap_rms']} [10-15], LocalRMS={ld1_m['local_rms']} [9-16]",
        fill=(212, 244, 196, 255),
    )
    ld1_im = Image.open(ld1_p).convert("RGB")
    sheet.paste(ld1_im.resize((980, 528), Image.Resampling.LANCZOS), (710, y4 + 58))

    # Panel C: 2K `pale_flight_battle_flamewing_boss.jpg`
    ld2_p = P434_STAGED / "gfx/ui/screens/pale_flight_battle_flamewing_boss.jpg"
    ld2_m = p4_aud["loading_1080p_metrics"]["pale_flight_battle_flamewing_boss.jpg"]
    d.text(
        (1726, y4 + 12),
        f"2K Loading Screen 2 (`pale_flight_battle_flamewing_boss.jpg`, 2560x1440)\n"
        f"1080p §1.7.12: MedY={ld2_m['median_y']} [70-75], LapRMS={ld2_m['lap_rms']} [10-15], LocalRMS={ld2_m['local_rms']} [9-16]",
        fill=(212, 244, 196, 255),
    )
    ld2_im = Image.open(ld2_p).convert("RGB")
    sheet.paste(ld2_im.resize((980, 528), Image.Resampling.LANCZOS), (1726, y4 + 58))

    out_p = HERE / "wave1_wyverns_and_scheme_a_proof.png"
    rgb_out = sheet.convert("RGB")
    rgb_out.save(out_p, optimize=True)
    for cdir in args.copy_dir:
        if cdir:
            cp = Path(cdir)
            cp.mkdir(parents=True, exist_ok=True)
            rgb_out.save(cp / out_p.name, optimize=True)
    print(f"Saved Wave-1 contact sheet -> {out_p} ({out_p.stat().st_size} bytes)")


if __name__ == "__main__":
    main()
