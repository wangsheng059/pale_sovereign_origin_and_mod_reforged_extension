r"""
Wave-3A Contact Sheet Renderer (`mod_src/art/flight_proof/build_wave3a_contact_sheet.py`).

Composites ONLY packed staged `.brush` v17 sprites, camp sheets and calibrated JPGs (zero procedural art):
  - Row 1: Pegasus family complete (`pegasus`, `royal_pegasus`, `sanctum_pegasus`, clamped `undead_pegasus` /
    `bone_pegasus`) + `flight_pegasus_v0.png`
  - Row 2: Giant Bats (`cave_bat` + Goblin, `sky_hunter_bat` + Knight, `vampiric_bat_mount` + Lich) + `flight_giant_bat_v0.png`
  - Row 3: Pixel-locked wyvern bardings worn on their mounts (intact grounded | damaged `_air` hover)
  - Row 4: Left-native solos (`rf_draugr_frost_raven`, `pale_barrow_crows`, `bp_gargoyle`, `vampiric_bat`),
    10 world `figure_*` tokens (2x) and the two new 2K loading screens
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
import build_wave2_contact_sheet as W2  # noqa: E402

HERE = Path(__file__).resolve().parent
ART = ROOT / r"mod_src\art"
ST = {s: ART / s / "staged_nb" for s in ("flight_p3", "flight_p4_1", "flight_p4_2", "flight_p4_34")}


def load(shard: str, brush: str):
    return W2.load_staged_brush(ST[shard], brush)


def barding_stack(sock, shadow, m_atl, m_tbl, mid, b_atl, b_tbl, bid, ssc, rdef, rseat, air, damaged):
    suf = "_air" if air else ""
    bsuf = ("_damaged" if damaged else "") + suf
    lift_m = 12.0 if air else 0.0
    rx, ry = float(rseat[0]), float(rseat[1])
    lift_r = min(32.0, ry + 5.0) if air else ry
    stk: List[Tuple] = [(sock["atlas"], sock["sp"], 0.0, 4.0, ssc)]
    if air and shadow is not None:
        stk.append((shadow[0], shadow[1], 0.0, -8.0, 0.80, 0.70))
    stk.append((m_atl, m_tbl[f"pale_mount_back_{mid}{suf}"], 0.0, lift_m, 1.0))
    stk.append((b_atl, b_tbl[f"pale_marmor_back_{bid}_wyvern{bsuf}"], 0.0, lift_m, 1.0))
    if f"pale_mount_saddle_{mid}{suf}" in m_tbl:
        stk.append((m_atl, m_tbl[f"pale_mount_saddle_{mid}{suf}"], 0.0, lift_m, 1.0))
    for ratl, rsp, rsc, rfl in rdef["body_layers"]:
        stk.append((ratl, rsp, rx, lift_r, rsc, 1.0, rfl))
    stk.append((m_atl, m_tbl[f"pale_mount_front_{mid}{suf}"], 0.0, lift_m, 1.0))
    stk.append((b_atl, b_tbl[f"pale_marmor_front_{bid}_wyvern{bsuf}"], 0.0, lift_m, 1.0))
    for gatl, gsp, gox, goy, gsc, gfl in rdef["gear_layers"]:
        stk.append((gatl, gsp, rx + gox, lift_r + goy, gsc, 1.0, gfl))
    return stk


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--copy-dir", action="append", default=[])
    args = ap.parse_args()

    sock = NB.get_socket_pedestal()
    riders = W2.load_riders_with_gear()
    sh_atl, sh_sp = NB.find_vanilla_sprite("shield_orc_01")
    riders["orc_warrior"]["gear_layers"] = [(sh_atl, sh_sp, 1, -10, 1.00, False)]
    shadow: Optional[Tuple[Image.Image, dict]] = None
    for bf_p in sorted((NB.MOD_ROOT / "brushes").glob("pale_flight*.brush")):
        try:
            s_atl, s_tbl = NB.load_mod_brush_table(bf_p.name)
            for ck in ("pale_fly_shadow_med", "pale_fly_shadow_medium", "pale_fly_shadow"):
                if ck in s_tbl:
                    shadow = (s_atl, s_tbl[ck])
                    break
            if shadow:
                break
        except Exception:
            continue
    try:
        beast_base = NB.find_vanilla_sprite("bust_base_beasts")
    except KeyError:
        beast_base = (sock["atlas"], sock["sp"])

    pg_atl, pg_tbl = load("flight_p4_2", "pale_mounts_pegasus_gryphon.brush")
    bt_atl, bt_tbl = load("flight_p4_34", "pale_mounts_bats_endgame.brush")
    be_atl, be_tbl = load("flight_p4_34", "pale_dark_endgame_beasts.brush")
    wy_atl, wy_tbl = load("flight_p3", "pale_mounts_wyvern.brush")
    mw_atl, mw_tbl = load("flight_p3", "pale_marmor_wyvern.brush")
    mb_atl, mb_tbl = load("flight_p4_34", "pale_marmor_bats_endgame.brush")

    W, H = 2960, 2220
    sheet = Image.new("RGBA", (W, H), (24, 26, 24, 255))
    d = ImageDraw.Draw(sheet)
    d.text((24, 14), "WAVE 3A NANO BANANA VERIFICATION SHEET - PEGASUS FAMILY, GIANT BATS, PIXEL-LOCKED WYVERN BARDINGS, ENDGAME SOLOS, WORLD FIGURES & 2K LOADING", fill=(242, 232, 204, 255))

    # Row 1: Pegasus family
    y1 = 44
    d.rectangle([20, y1, W - 20, y1 + 420], fill=(42, 38, 34, 255), outline=(112, 98, 82, 255))
    d.text((34, y1 + 10), "ROW 1 - PEGASUS FAMILY COMPLETE (5 x 54 brushes): grounded + rider | `_air` hover + rider  (undead / bone clamped toward living-pegasus scale per #201)", fill=(248, 228, 196, 255))
    pegs = [("pegasus", 1.26, "human_knight", (-2, 26)), ("royal_pegasus", 1.27, "human_knight", (-2, 26)), ("sanctum_pegasus", 1.27, "human_knight", (-2, 26)),
            ("undead_pegasus", 1.26, "ascended_lich", (-3, 27)), ("bone_pegasus", 1.27, "ascended_lich", (-3, 28))]
    for i, (mid, ssc, rk, seat) in enumerate(pegs):
        x0 = 32 + i * 480
        bg = (58, 79, 40, 255) if i % 2 == 0 else (212, 198, 166, 255)
        d.rectangle([x0, y1 + 34, x0 + 470, y1 + 408], fill=bg, outline=(108, 112, 98, 255))
        d.text((x0 + 8, y1 + 40), mid, fill=(228, 238, 212, 255) if i % 2 == 0 else (42, 32, 22, 255))
        W2.render_stack(sheet, x0 + 120, y1 + 240, 1.0, W2.make_mount_stack(sock, shadow, pg_atl, pg_tbl, mid, ssc, riders[rk], seat, False, True))
        W2.render_stack(sheet, x0 + 330, y1 + 252, 1.0, W2.make_mount_stack(sock, shadow, pg_atl, pg_tbl, mid, ssc, riders[rk], seat, True, True))
    cp = ST["flight_p4_2"] / "gfx/ui/mounts/preview/flight_pegasus_v0.png"
    if cp.is_file():
        sheet.alpha_composite(Image.open(cp).convert("RGBA").resize((500, 287), Image.Resampling.LANCZOS), (2440, y1 + 90))
        d.text((2440, y1 + 60), "flight_pegasus_v0.png (0 clip)", fill=(238, 230, 208, 255))

    # Row 2: Giant bats
    y2 = 478
    d.rectangle([20, y2, W - 20, y2 + 420], fill=(36, 34, 40, 255), outline=(96, 88, 110, 255))
    d.text((34, y2 + 10), "ROW 2 - GIANT BATS (3 x 54 brushes): `cave_bat` + Goblin, `sky_hunter_bat` + Knight, `vampiric_bat_mount` + Lich (grounded | `_air` hover)", fill=(226, 214, 248, 255))
    bats = [("cave_bat", 1.20, "goblin_rider", (-6, 18)), ("sky_hunter_bat", 1.20, "human_knight", (-6, 19)), ("vampiric_bat_mount", 1.20, "ascended_lich", (-6, 22))]
    for i, (mid, ssc, rk, seat) in enumerate(bats):
        x0 = 32 + i * 720
        bg = (212, 198, 166, 255) if i % 2 == 0 else (58, 79, 40, 255)
        d.rectangle([x0, y2 + 34, x0 + 708, y2 + 408], fill=bg, outline=(108, 112, 98, 255))
        d.text((x0 + 8, y2 + 40), mid, fill=(42, 32, 22, 255) if i % 2 == 0 else (228, 238, 212, 255))
        W2.render_stack(sheet, x0 + 110, y2 + 240, 1.0, W2.make_mount_stack(sock, shadow, bt_atl, bt_tbl, mid, ssc, riders[rk], seat, False, False))
        W2.render_stack(sheet, x0 + 320, y2 + 240, 1.0, W2.make_mount_stack(sock, shadow, bt_atl, bt_tbl, mid, ssc, riders[rk], seat, False, True))
        W2.render_stack(sheet, x0 + 555, y2 + 252, 1.0, W2.make_mount_stack(sock, shadow, bt_atl, bt_tbl, mid, ssc, riders[rk], seat, True, True))
    cp = ST["flight_p4_34"] / "gfx/ui/mounts/preview/flight_giant_bat_v0.png"
    if cp.is_file():
        sheet.alpha_composite(Image.open(cp).convert("RGBA").resize((560, 216), Image.Resampling.LANCZOS), (2200, y2 + 100))
        d.text((2200, y2 + 70), "flight_giant_bat_v0.png (0 clip)", fill=(238, 230, 208, 255))

    # Row 3: Bardings
    y3 = 912
    d.rectangle([20, y3, W - 20, y3 + 430], fill=(38, 44, 36, 255), outline=(96, 114, 84, 255))
    d.text((34, y3 + 10), "ROW 3 - PIXEL-LOCKED WYVERN BARDINGS (diff-extracted from armored edits on the shared bare warp): intact grounded | damaged `_air` hover", fill=(214, 244, 196, 255))
    bards = [("wyvern_hide_saddle", wy_atl, wy_tbl, "wyvern_tamed", mw_atl, mw_tbl, 1.28, "orc_warrior"),
             ("crude_wyvern_barding", wy_atl, wy_tbl, "wyvern_tamed", mw_atl, mw_tbl, 1.28, "orc_warrior"),
             ("bone_wyvern_barding", wy_atl, wy_tbl, "undead_wyvern", mw_atl, mw_tbl, 1.28, "ascended_lich")]
    nb_atl, nb_tbl = load("flight_p4_34", "pale_mounts_bats_endgame.brush")
    bards.append(("nether_wyvern_barding", nb_atl, nb_tbl, "nether_bone_wyvern", mb_atl, mb_tbl, 1.30, "ascended_lich"))
    for i, (bid, m_atl, m_tbl, mid, b_atl, b_tbl, ssc, rk) in enumerate(bards):
        x0 = 32 + i * 724
        bg = (58, 79, 40, 255) if i % 2 == 0 else (212, 198, 166, 255)
        d.rectangle([x0, y3 + 34, x0 + 712, y3 + 418], fill=bg, outline=(108, 112, 98, 255))
        d.text((x0 + 8, y3 + 40), f"{bid} on {mid}", fill=(228, 238, 212, 255) if i % 2 == 0 else (42, 32, 22, 255))
        W2.render_stack(sheet, x0 + 175, y3 + 250, 1.0, barding_stack(sock, shadow, m_atl, m_tbl, mid, b_atl, b_tbl, bid, ssc, riders[rk], (-11, 29), False, False))
        W2.render_stack(sheet, x0 + 520, y3 + 262, 1.0, barding_stack(sock, shadow, m_atl, m_tbl, mid, b_atl, b_tbl, bid, ssc, riders[rk], (-11, 29), True, True))

    # Row 4: solos + world figures + loading
    y4 = 1356
    d.rectangle([20, y4, W - 20, H - 20], fill=(32, 32, 36, 255), outline=(96, 92, 82, 255))
    d.rectangle([32, y4 + 14, 1300, y4 + 470], fill=(58, 79, 40, 255), outline=(96, 120, 74, 255))
    d.text((44, y4 + 22), "LEFT-NATIVE ENDGAME SOLOS (4 x 35): frost raven | barrow crows (free-float swarm) | gargoyle | vampiric bat  (folded top, `_air` bottom)", fill=(228, 238, 212, 255))
    solos = [("bust_rf_draugr_frost_raven", 1.24), ("bust_pale_barrow_crows", 1.20), ("bust_bp_gargoyle", 1.26), ("bust_vampiric_bat", 1.20)]
    for i, (bid, ssc) in enumerate(solos):
        sx = 60 + i * 312
        W2.render_stack(sheet, sx + 140, y4 + 190, 0.86, W2.make_solo_stack(beast_base, shadow, be_atl, be_tbl, bid, ssc, False))
        W2.render_stack(sheet, sx + 150, y4 + 400, 0.80, W2.make_solo_stack(beast_base, shadow, be_atl, be_tbl, f"{bid}_air", ssc, True))

    d.rectangle([1316, y4 + 14, W - 34, y4 + 300], fill=(150, 140, 112, 255), outline=(108, 102, 88, 255))
    d.text((1328, y4 + 22), "WORLD FIGURES (10 tokens, 2x zoom, fitted to existing figure xy boxes)", fill=(36, 30, 22, 255))
    fig_brushes = [("flight_p3", "pale_wyvern_world.brush"), ("flight_p4_1", "pale_raptor_vulture_world.brush"), ("flight_p4_2", "pale_gryphon_world.brush"), ("flight_p4_34", "pale_dark_endgame_world.brush")]
    fx = 1380
    for shard, bn in fig_brushes:
        f_atl, f_tbl = load(shard, bn)
        for fid in sorted(f_tbl):
            C.paste_bb_sprite(sheet, fx, y4 + 210, f_atl, f_tbl[fid], scale=2.0)
            d.text((fx - 50, y4 + 270), fid.replace("figure_", ""), fill=(36, 30, 22, 255))
            fx += 156

    for j, (shard, fn) in enumerate([("flight_p4_2", "pale_flight_battle_mountain_gryphons.jpg"), ("flight_p4_34", "pale_flight_battle_night_swarms.jpg")]):
        p = ST[shard] / "gfx/ui/screens" / fn
        if p.is_file():
            sheet.paste(Image.open(p).convert("RGB").resize((640, 360), Image.Resampling.LANCZOS), (1316 + j * 806, y4 + 316))
            aud = json.loads((ST[shard] / "nb_repack_audit.json").read_text(encoding="utf-8"))
            m = aud.get("loading_1080p_metrics", {}).get(fn, {})
            d.text((1316 + j * 806, y4 + 682), f"{fn} | MedY={m.get('median_y')} LapRMS={m.get('lap_rms')} LocalRMS={m.get('local_rms')}", fill=(212, 244, 196, 255))

    out = HERE / "wave3a_bats_bardings_world_proof.png"
    rgb = sheet.convert("RGB")
    rgb.save(out, optimize=True)
    for cdir in args.copy_dir:
        Path(cdir).mkdir(parents=True, exist_ok=True)
        rgb.save(Path(cdir) / out.name, optimize=True)
    print(f"Saved -> {out} ({out.stat().st_size} bytes)")


if __name__ == "__main__":
    main()
