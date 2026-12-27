r"""
Unified #212/#213/#215/#217 visual tuning verification sheet
(`mod_src/art/flight_proof/build_visual_tuning_sheet.py` -> `visual_tuning_all_families_and_solos_proof.png`).

Composites ONLY packed staged `.brush` sprites (plus the integrated v4 `warhorse` as read-only scale reference)
and annotates each mounted pose with measured seat-contact metrics:
  gap = fraction of rider-bottom columns without any mount pixel within [-2, +3] px  (must be 0.00)
  W   = folded / `_air` sprite widths (px)
"""

from __future__ import annotations

import argparse
import sys
from pathlib import Path
from typing import List, Optional, Tuple

import numpy as np
from PIL import Image, ImageDraw

ROOT = Path(r"D:\Battle Brothers V1.5.2.3")
sys.path.insert(0, str(ROOT / r"mod_src\art\cavalry_p3"))
sys.path.insert(0, str(ROOT / r"mod_src\art\flight_proof"))

import p3_core as C  # noqa: E402
import flight_nb_core as NB  # noqa: E402
import build_wave2_contact_sheet as W2  # noqa: E402
import build_wave3a_contact_sheet as W3  # noqa: E402

HERE = Path(__file__).resolve().parent
ART = ROOT / r"mod_src\art"


def load(shard: str, brush: str):
    return W2.load_staged_brush(ART / shard / "staged_nb", brush)


def stack_gap(stk: List[Tuple], rdef: dict) -> float:
    """Gap metric on the exact composited stack: rider body vs all non-rider mount layers."""
    W = H = 360
    cx, cy = 180, 230
    cm = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    cr = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    rider_sps = {id(e[1]) for e in rdef["body_layers"]}
    gear_sps = {id(e[1]) for e in rdef.get("gear_layers", [])}
    for item in stk[1:]:
        atl, sp, ox, oy, sc = item[:5]
        fl = bool(item[6]) if len(item) > 6 else False
        if id(sp) in gear_sps:
            continue
        tgt = cr if id(sp) in rider_sps else cm
        if sp is not None and tgt is cm and len(item) > 5 and item[5] != 1.0:
            continue  # skip ground shadow
        C.paste_bb_sprite(tgt, cx, cy, atl, sp, ox=ox, oy=oy, flip=fl, scale=sc)
    am = np.asarray(cm)[:, :, 3] > 96
    ar = np.asarray(cr)[:, :, 3] > 128
    xs = np.where(ar.any(0))[0]
    if len(xs) == 0:
        return 1.0
    x0, x1 = xs.min(), xs.max()
    xa, xb = int(x0 + 0.2 * (x1 - x0)), int(x0 + 0.8 * (x1 - x0))
    gaps = 0
    for x in range(xa, xb + 1):
        ys = np.where(ar[:, x])[0]
        if len(ys) and not am[max(0, ys.max() - 2):ys.max() + 4, x].any():
            gaps += 1
    return gaps / float(max(1, xb - xa + 1))


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--copy-dir", action="append", default=[])
    args = ap.parse_args()

    sock = NB.get_socket_pedestal()
    riders = W2.load_riders_with_gear()
    sh_atl, sh_sp = NB.find_vanilla_sprite("shield_orc_01")
    for k in ("orc_warrior", "orc_young"):
        riders[k]["gear_layers"] = [(sh_atl, sh_sp, 1, -10, 1.00, False)]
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

    T = {
        "peg": load("flight_p4_2", "pale_mounts_pegasus_gryphon.brush"),
        "bat": load("flight_p4_34", "pale_mounts_bats_endgame.brush"),
        "wy": load("flight_p3", "pale_mounts_wyvern.brush"),
        "t5": load("flight_t5_dragon", "pale_mounts_t5_dragon.brush"),
        "rv": load("flight_p4_1", "pale_mounts_raptor_vulture.brush"),
        "mw": load("flight_p3", "pale_marmor_wyvern.brush"),
        "mb": load("flight_p4_34", "pale_marmor_bats_endgame.brush"),
        "b3": load("flight_p3", "pale_wyvern_beasts.brush"),
        "b41": load("flight_p4_1", "pale_raptor_vulture_beasts.brush"),
        "b42": load("flight_p4_2", "pale_gryphon_beasts.brush"),
        "b434": load("flight_p4_34", "pale_dark_endgame_beasts.brush"),
    }
    v4_atl, v4_tbl = NB.load_mod_brush_table("pale_mounts.brush")

    W, H = 3000, 2600
    sheet = Image.new("RGBA", (W, H), (24, 26, 24, 255))
    d = ImageDraw.Draw(sheet)
    d.text((24, 12), "#212/#213/#215/#217 VISUAL TUNING - ALL 6 FLYING FAMILIES + T5 + SOLO STAIRCASE (1x; grounded | `_air` hover; gap = rider-bottom columns with no mount pixel, must be 0.00)", fill=(242, 232, 204, 255))

    def mounted(x, y, key, mid, ssc, rk, seat, label, bg, barding=None):
        atl, tbl = T[key]
        rdef = riders[rk]
        d.rectangle([x, y, x + 476, y + 330], fill=bg, outline=(108, 112, 98, 255))
        fg = (228, 238, 212, 255) if bg[0] < 120 else (42, 32, 22, 255)
        if barding:
            bid, bkey = barding
            b_atl, b_tbl = T[bkey]
            s0 = W3.barding_stack(sock, shadow, atl, tbl, mid, b_atl, b_tbl, bid, ssc, rdef, seat, False, False)
            s1 = W3.barding_stack(sock, shadow, atl, tbl, mid, b_atl, b_tbl, bid, ssc, rdef, seat, True, False)
        else:
            s0 = W2.make_mount_stack(sock, shadow, atl, tbl, mid, ssc, rdef, seat, False, True)
            s1 = W2.make_mount_stack(sock, shadow, atl, tbl, mid, ssc, rdef, seat, True, True)
        g0, g1 = stack_gap(s0, rdef), stack_gap(s1, rdef)
        wf = tbl[f"pale_mount_back_{mid}"]["xy"]
        wa = tbl[f"pale_mount_back_{mid}_air"]["xy"]
        d.text((x + 6, y + 4), f"{label} seat{tuple(seat)} W={int(wf[1]-wf[0])}/{int(wa[1]-wa[0])} gap={g0:.2f}/{g1:.2f}", fill=fg)
        W2.render_stack(sheet, x + 130, y + 215, 1.0, s0)
        W2.render_stack(sheet, x + 345, y + 228, 1.0, s1)
        return max(g0, g1)

    worst = 0.0
    LG, LP, DG = (58, 79, 40, 255), (212, 198, 166, 255), (44, 46, 52, 255)
    # Row 1: Pegasus x5 + v4 warhorse reference
    y = 40
    d.rectangle([20, y - 4, 520, y + 334], fill=LP)
    d.text((26, y), "REFERENCE: integrated v4 `warhorse` + Knight (1x)", fill=(42, 32, 22, 255))
    ref = [(sock["atlas"], sock["sp"], 0, 4, 1.26), (v4_atl, v4_tbl["pale_mount_back_warhorse"], 0, 0, 1.0), (v4_atl, v4_tbl["pale_mount_saddle_warhorse"], 0, 0, 1.0)]
    for ratl, rsp, rsc, rfl in riders["human_knight"]["body_layers"]:
        ref.append((ratl, rsp, -2, 27, rsc, 1.0, rfl))
    ref.append((v4_atl, v4_tbl["pale_mount_front_warhorse"], 0, 0, 1.0))
    for gatl, gsp, gox, goy, gsc, gfl in riders["human_knight"]["gear_layers"]:
        ref.append((gatl, gsp, -2 + gox, 27 + goy, gsc, 1.0, gfl))
    W2.render_stack(sheet, 270, y + 220, 1.0, ref)
    pegs = [("pegasus", 1.26, "human_knight", (-2, 26)), ("royal_pegasus", 1.27, "human_knight", (-2, 26)), ("sanctum_pegasus", 1.27, "human_knight", (-2, 26)),
            ("undead_pegasus", 1.26, "ascended_lich", (-3, 27)), ("bone_pegasus", 1.27, "ascended_lich", (-3, 28))]
    for i, (mid, ssc, rk, seat) in enumerate(pegs):
        worst = max(worst, mounted(530 + i * 492, y - 4, "peg", mid, ssc, rk, seat, mid, LG if i % 2 == 0 else LP))

    # Row 2: bats x3 + young wyverns x2 + T5
    y = 384
    rows2 = [("bat", "cave_bat", 1.22, "goblin_rider", (-8, 25), "cave_bat"), ("bat", "sky_hunter_bat", 1.24, "human_knight", (-9, 26), "sky_hunter_bat"),
             ("bat", "vampiric_bat_mount", 1.25, "ascended_lich", (-9, 29), "vampiric_bat_mount"),
             ("wy", "wyvern_young", 1.26, "orc_young", (-6, 34), "T2 wyvern_young"), ("wy", "undead_wyvern_young", 1.26, "ascended_lich", (-7, 32), "T2 undead_wyvern_young"),
             ("t5", "bone_dragon", 1.32, "ascended_lich", (-10, 33), "T5 bone_dragon")]
    for i, (key, mid, ssc, rk, seat, lbl) in enumerate(rows2):
        worst = max(worst, mounted(20 + i * 492, y, key, mid, ssc, rk, seat, lbl, LP if i % 2 == 0 else LG))

    # Row 3: adult wyverns with bardings
    y = 728
    rows3 = [("wy", "wyvern_tamed", 1.28, "orc_warrior", (-11, 34), "T3 wyvern_tamed", None),
             ("wy", "wyvern_tamed", 1.28, "orc_warrior", (-11, 34), "+ wyvern_hide_saddle", ("wyvern_hide_saddle", "mw")),
             ("wy", "wyvern_tamed", 1.28, "orc_warrior", (-11, 34), "+ crude_wyvern_barding", ("crude_wyvern_barding", "mw")),
             ("wy", "undead_wyvern", 1.28, "ascended_lich", (-11, 34), "T3 undead_wyvern + bone", ("bone_wyvern_barding", "mw")),
             ("bat", "nether_bone_wyvern", 1.30, "ascended_lich", (-11, 34), "T4 nether_bone_wyvern", None),
             ("bat", "nether_bone_wyvern", 1.30, "ascended_lich", (-11, 34), "T4 + nether_wyvern_barding", ("nether_wyvern_barding", "mb"))]
    for i, (key, mid, ssc, rk, seat, lbl, bard) in enumerate(rows3):
        worst = max(worst, mounted(20 + i * 492, y, key, mid, ssc, rk, seat, lbl, LG if i % 2 == 0 else LP, bard))

    # Row 4: eagles / vultures / gryphons
    y = 1072
    rows4 = [("rv", "tamed_eagle", 1.26, "human_knight", (-5, 26)), ("rv", "bone_eagle", 1.27, "ascended_lich", (-5, 31)),
             ("rv", "carrion_vulture", 1.24, "human_knight", (-4, 25)), ("rv", "ash_vulture", 1.25, "ascended_lich", (-4, 30)),
             ("peg", "tamed_gryphon", 1.29, "human_knight", (-7, 39)), ("peg", "dread_gryphon", 1.30, "ascended_lich", (-7, 42))]
    for i, (key, mid, ssc, rk, seat) in enumerate(rows4):
        worst = max(worst, mounted(20 + i * 492, y, key, mid, ssc, rk, seat, mid, LP if i % 2 == 0 else LG))

    # Row 5-6: solo staircase (folded | `_air`)
    y = 1420
    d.rectangle([20, y, W - 20, H - 20], fill=DG, outline=(96, 92, 82, 255))
    d.text((32, y + 6), "SOLO FLYER STAIRCASE (left-native): Small -> Medium -> Large -> Giant -> Colossal boss  | top: folded, bottom: `_air` hover", fill=(230, 226, 214, 255))
    solos = [("b434", "bust_rf_draugr_frost_raven", 1.02, "S3 frost raven"), ("b434", "bust_pale_barrow_crows", 1.20, "S3 barrow crows"),
             ("b434", "bust_vampiric_bat", 1.08, "S3 vampiric bat"), ("b434", "bust_bp_gargoyle", 1.18, "S5 gargoyle"),
             ("b41", "bust_bp_ash_vulture", 1.24, "S5 ash vulture"), ("b41", "bust_wild_eagle", 1.26, "S7 wild eagle"),
             ("b3", "bust_wild_wyvern_young", 1.26, "S7 wild young wyvern"), ("b42", "bust_wild_gryphon", 1.29, "S9 wild gryphon"),
             ("b3", "bust_wild_wyvern", 1.28, "S9 wild wyvern"), ("b434", "bust_bp_flamewing_wyvern_boss", 1.32, "S11 flamewing boss")]
    for i, (key, bid, ssc, lbl) in enumerate(solos):
        atl, tbl = T[key]
        sx = 40 + i * 294
        wf, wa = tbl[bid]["xy"], tbl[f"{bid}_air"]["xy"]
        d.text((sx, y + 30), f"{lbl}", fill=(230, 226, 214, 255))
        d.text((sx, y + 46), f"W={int(wf[1]-wf[0])}/{int(wa[1]-wa[0])}", fill=(200, 236, 190, 255))
        W2.render_stack(sheet, sx + 130, y + 290, 1.0, W2.make_solo_stack(beast_base, shadow, atl, tbl, bid, ssc, False))
        W2.render_stack(sheet, sx + 130, y + 640, 1.0, W2.make_solo_stack(beast_base, shadow, atl, tbl, f"{bid}_air", ssc, True))

    out = HERE / "visual_tuning_all_families_and_solos_proof.png"
    rgb = sheet.convert("RGB")
    rgb.save(out, optimize=True)
    for cdir in args.copy_dir:
        Path(cdir).mkdir(parents=True, exist_ok=True)
        rgb.save(Path(cdir) / out.name, optimize=True)
    print(f"Saved -> {out} ({out.stat().st_size} bytes) | worst seat gap = {worst:.3f}")


if __name__ == "__main__":
    main()
