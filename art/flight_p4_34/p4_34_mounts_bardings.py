"""
Phase P4-3 & P4-4 Flying Mounts, Merged Camp Preview Sheets, Wing Bardings & Goblin Riders (§6.2, §7.7.4, §8.1.4 D, E, F):
  1. 4 Flying Mounts (x4 v0..v3 = 16 appearances):
       - giant_bat (3): cave_bat, sky_hunter_bat, vampiric_bat_mount
         -> camp sheets flight_giant_bat_v0..v3.png (1548x592, 9x4 grid of 172x148 (80,74) in alphabetical ID order!)
       - wyvern T4 Legendary (1): nether_bone_wyvern (charred Flamewing skeleton fused with nether-iron & soul chains, largest undead airframe!)
         -> merged 5-mount camp sheets flight_wyvern_v0..v3.png (1548x888, 9x6 grid combining nether_bone_wyvern + P3's 4 wyverns in alphabetical ID order!)
       -> pale_mounts_bats_endgame.brush & pale_mounts_bats_endgame_wrecks.brush + 16 70x70 icons
  2. 3 Wing Bardings (x4 v0..v3) + wyvern_hide_saddle giant_bat Fit (x4 v0..v3):
       - bat_leather_harness, bone_bat_harness, nether_wyvern_barding, plus wyvern_hide_saddle_giant_bat
       -> pale_marmor_bats_endgame.brush + 12 70x70 icons + camp barding preview PNGs
  3. 2 Goblin Riders (x4 v0..v3):
       - goblin_bat_rider (4 wind-masks), goblin_sky_hunter (4 hunter shoulder/net-pouch trims)
       -> pale_goblin_flight.brush
"""

from __future__ import annotations

import math
from pathlib import Path
from typing import Dict, List, Sequence, Tuple

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

import p4_34_painter as P

SS = 3

MNT_W, MNT_H = 188, 160
MNT_OX, MNT_OY = 94, 84

CAMP_CELL_W, CAMP_CELL_H = 172, 148
CAMP_OX, CAMP_OY = 80, 74
CAMP_COLS = 9

# Exact alphabetical arr.sort() order from flight_ui.nut:2249
GIANT_BAT_SORTED_IDS = [
    "cave_bat",
    "sky_hunter_bat",
    "vampiric_bat_mount",
]

WYVERN_P3_SORTED_IDS = [
    "undead_wyvern",
    "undead_wyvern_young",
    "wyvern_tamed",
    "wyvern_young",
]

WYVERN_MERGED_5_SORTED_IDS = [
    "nether_bone_wyvern",
    "undead_wyvern",
    "undead_wyvern_young",
    "wyvern_tamed",
    "wyvern_young",
]

GOB_W, GOB_H = 144, 168
GOB_OX, GOB_OY = 72, 84


def _w2p(wx: float, wy: float, ox: int, oy: int) -> Tuple[float, float]:
    return ((ox + wx) * SS, (oy - wy) * SS)


def _poly(pts: Sequence[Tuple[float, float]], ox: int, oy: int) -> List[Tuple[float, float]]:
    return [_w2p(x, y, ox, oy) for x, y in pts]


def _crop_camp_cell(rgba_mnt: np.ndarray) -> Image.Image:
    cell = Image.new("RGBA", (CAMP_CELL_W, CAMP_CELL_H), (0, 0, 0, 0))
    cell.paste(Image.fromarray(rgba_mnt, mode="RGBA"), (CAMP_OX - MNT_OX, CAMP_OY - MNT_OY))
    return cell


# ---------------------------------------------------------------------------
# 1. Mount Palettes (§8.1.4 D)
# ---------------------------------------------------------------------------

CAVE_BAT_VARIANTS = [
    {"tag": "",    "fur": (66, 64, 68),   "mem": (76, 68, 76), "nose": (96, 74, 76),  "eye": (196, 148, 52), "stud": (0, 0, 0)},
    {"tag": "_v1", "fur": (84, 58, 44),   "mem": (74, 54, 48), "nose": (106, 72, 64), "eye": (204, 152, 48), "stud": (0, 0, 0)},
    {"tag": "_v2", "fur": (74, 62, 58),   "mem": (82, 64, 62), "nose": (148, 72, 64), "eye": (212, 136, 46), "stud": (0, 0, 0)},
    {"tag": "_v3", "fur": (82, 88, 76),   "mem": (70, 76, 68), "nose": (98, 92, 84),  "eye": (188, 168, 62), "stud": (0, 0, 0)},
]

SKY_HUNTER_BAT_VARIANTS = [
    {"tag": "",    "fur": (38, 38, 44),   "mem": (62, 56, 66), "collar": (56, 54, 58),   "eye": (222, 52, 48), "stud": (186, 190, 196)},
    {"tag": "_v1", "fur": (104, 56, 44),  "mem": (78, 48, 44), "collar": (184, 178, 166),"eye": (226, 58, 46), "stud": (156, 148, 136)},
    {"tag": "_v2", "fur": (86, 86, 90),   "mem": (68, 68, 74), "collar": (112, 108, 104),"eye": (218, 56, 52), "stud": (186, 132, 72)},
    {"tag": "_v3", "fur": (64, 46, 64),   "mem": (72, 48, 68), "collar": (78, 58, 74),   "eye": (228, 62, 58), "stud": (204, 194, 168)},
]

VAMPIRIC_BAT_MOUNT_VARIANTS = [
    {"tag": "",    "bone": (176, 162, 134), "mem": (94, 34, 38),  "glow": (216, 58, 54)},
    {"tag": "_v1", "bone": (146, 146, 144), "mem": (42, 40, 46),  "glow": (114, 212, 226)},
    {"tag": "_v2", "bone": (92, 76, 66),    "mem": (92, 42, 78),  "glow": (196, 82, 168)},
    {"tag": "_v3", "bone": (196, 196, 192), "mem": (128, 126, 124),"glow": (136, 224, 236)},
]

NETHER_BONE_WYVERN_VARIANTS = [
    {"tag": "",    "bone": (72, 68, 66),   "iron": (44, 48, 56),  "mem": (52, 54, 60), "glow": (96, 206, 224)},   # v0: Nether-iron + cold cyan fire
    {"tag": "_v1", "bone": (56, 48, 46),   "iron": (34, 32, 36),  "mem": (54, 36, 36), "glow": (214, 74, 44)},    # v1: Black-iron + dark crimson ember
    {"tag": "_v2", "bone": (124, 128, 132),"iron": (86, 92, 100), "mem": (68, 76, 84), "glow": (204, 232, 242)},  # v2: Grey-steel + ice-white fire
    {"tag": "_v3", "bone": (88, 82, 68),   "iron": (106, 82, 54), "mem": (52, 62, 52), "glow": (118, 196, 132)},  # v3: Ancient bronze + restrained necrotic-jade fire
]


# ---------------------------------------------------------------------------
# 2. Giant Bat Mount Layer Painter (`cave_bat`, `sky_hunter_bat`, `vampiric_bat_mount`)
# ---------------------------------------------------------------------------

def _paint_giant_bat_mount_layers(
    mid: str,
    pal: dict,
    airborne: bool,
    seed: int,
) -> Tuple[np.ndarray, np.ndarray, np.ndarray, np.ndarray]:
    """
    Paint (back_1x, saddle_1x, front_1x, tack_1x) for a giant_bat mount on MNT canvas (188x160, origin 94,84).
    Strictly keeps bat head/ears in X=[-64..-19], Y=[-24..+12] so goblin/human rider seated at [-2, 16..17]
    has 0.0% face overlap!
    """
    W, H = MNT_W * SS, MNT_H * SS
    ox, oy = MNT_OX, MNT_OY
    is_undead = (mid == "vampiric_bat_mount")
    is_hunter = (mid == "sky_hunter_bat")
    body_rgb = pal["bone"] if is_undead else pal["fur"]
    body_mat = "bone" if is_undead else "fur"

    # --- 1) BACK LAYER (far wing + furry/skeletal bat chest pedestal bust) ---
    back_hi = np.zeros((H, W, 4), dtype=np.uint8)
    bw_m = Image.new("L", (W, H), 0)
    bwd = ImageDraw.Draw(bw_m)
    if airborne:
        far_web = [(-12, -16), (-38, 13), (-76, 20), (-66, 6), (-68, -6), (-50, -16), (-34, -26), (-14, -28)]
        far_arm = [(-12, -10), (-38, 13), (-76, 20)]
        ff1, ff2 = [(-38, 13), (-68, -6)], [(-38, 13), (-50, -16)]
    else:
        far_web = [(-14, -14), (-28, 8), (-50, -8), (-42, -28), (-24, -34)]
        far_arm = [(-14, -10), (-28, 8), (-50, -8)]
        ff1, ff2 = [(-28, 8), (-42, -28)], [(-28, 8), (-30, -32)]
    bwd.polygon(_poly(far_web, ox, oy), fill=255)
    if is_undead:
        for hx_o, hy_o in [(-46, 2), (-56, -4)] if airborne else [(-36, -12)]:
            px, py = _w2p(hx_o, hy_o, ox, oy)
            bwd.ellipse([px - 3 * SS, py - 2.2 * SS, px + 3 * SS, py + 2.2 * SS], fill=0)
    back_hi = P.alpha_over(back_hi, P.shade_gouache_p434(np.asarray(bw_m, dtype=np.uint8), pal["mem"], material="membrane", seed=seed + 5, outline_px=2))

    bs_m = Image.new("L", (W, H), 0)
    bsd = ImageDraw.Draw(bs_m)
    P.draw_tapered_limb(bsd, _poly(far_arm, ox, oy), [3.8 * SS, 2.8 * SS, 1.4 * SS])
    P.draw_tapered_limb(bsd, _poly(ff1, ox, oy), [1.8 * SS, 0.9 * SS])
    P.draw_tapered_limb(bsd, _poly(ff2, ox, oy), [1.7 * SS, 0.9 * SS])
    back_hi = P.alpha_over(back_hi, P.shade_gouache_p434(np.asarray(bs_m, dtype=np.uint8), body_rgb, material=body_mat, seed=seed + 9, outline_px=2))

    # Bat chest & pedestal bust [-40..+40, -64..-3]
    ch_m = Image.new("L", (W, H), 0)
    ImageDraw.Draw(ch_m).polygon(_poly([(-40, -64), (-38, -24), (-26, -6), (-4, -3), (22, -7), (37, -24), (40, -64)], ox, oy), fill=255)
    ch_np = np.asarray(ch_m, dtype=np.uint8)
    chest = P.shade_gouache_p434(ch_np, body_rgb, material=body_mat, seed=seed + 13, outline_px=2)

    if is_undead:
        # Exposed sternum ribs + dry bone bindings on vampiric_bat_mount (§8.1.4 D)
        rm = Image.new("L", (W, H), 0)
        rd = ImageDraw.Draw(rm)
        for ri in range(4):
            ry = -14 - ri * 6.5
            P.draw_tapered_limb(rd, _poly([(-30, ry), (-18, ry - 2.5), (-8, ry)], ox, oy), [1.8 * SS, 2.2 * SS, 1.5 * SS])
        hollow = P.shade_gouache_p434(np.asarray(rm, dtype=np.uint8), (32, 24, 24), material="bone", seed=seed + 17, ink_outline=False)
        hollow[:, :, 3] = np.minimum(hollow[:, :, 3], ch_np)
        chest = P.alpha_over(chest, hollow)
    elif is_hunter and pal["tag"] == "_v1":
        # White neck/chest ruff on sky_hunter_bat v1 ("赤褐身白颈")
        wm = Image.new("L", (W, H), 0)
        ImageDraw.Draw(wm).polygon(_poly([(-34, -28), (-28, -8), (-10, -12), (-14, -32)], ox, oy), fill=255)
        ruff = P.shade_gouache_p434(np.asarray(wm, dtype=np.uint8), pal["collar"], material="fur", seed=seed + 18, outline_px=1)
        ruff[:, :, 3] = np.minimum(ruff[:, :, 3], ch_np)
        chest = P.alpha_over(chest, ruff)

    back_hi = P.alpha_over(back_hi, chest)

    # --- 2) SADDLE LAYER (light leather/bone riding pad nestled behind shoulders) ---
    sad_m = Image.new("L", (W, H), 0)
    ImageDraw.Draw(sad_m).polygon(_poly([(-13, -5), (1, -1), (15, -5), (13, -17), (-11, -16)], ox, oy), fill=255)
    sad_rgb = (68, 52, 38) if not is_undead else (74, 66, 58)
    sad_hi = P.shade_gouache_p434(np.asarray(sad_m, dtype=np.uint8), sad_rgb, material="hide", seed=seed + 23, outline_px=2)

    # --- 3) FRONT LAYER (forward-leaning 3/4 bat head + ears <= +11 px + near wing sweeping right X >= +10!) ---
    front_hi = np.zeros((H, W, 4), dtype=np.uint8)
    ay = -1.5 if airborne else 0.0

    # Near wing drawn cleanly to the right flank so wx <= +38 stays strictly below wy = -9 (0.0% goblin ear overlap!)
    fw_m = Image.new("L", (W, H), 0)
    fwd = ImageDraw.Draw(fw_m)
    if airborne:
        near_web = [(12, -20), (44, -6), (82, 20), (72, 7), (76, -6), (58, -17), (40, -26), (16, -28)]
        near_arm = [(14, -15), (44, -6), (82, 20)]
        nf1, nf2 = [(44, -6), (76, -6)], [(44, -6), (58, -17)]
    else:
        near_web = [(10, -18), (32, -10), (58, -18), (50, -34), (34, -42), (12, -36)]
        near_arm = [(12, -15), (32, -10), (58, -18)]
        nf1, nf2 = [(32, -10), (50, -34)], [(32, -10), (34, -42)]
    fwd.polygon(_poly(near_web, ox, oy), fill=255)
    if is_undead:
        for hx_o, hy_o in [(52, -4), (64, -8)] if airborne else [(40, -22)]:
            px, py = _w2p(hx_o, hy_o, ox, oy)
            fwd.ellipse([px - 3.2 * SS, py - 2.4 * SS, px + 3.2 * SS, py + 2.4 * SS], fill=0)
    front_hi = P.alpha_over(front_hi, P.shade_gouache_p434(np.asarray(fw_m, dtype=np.uint8), pal["mem"], material="membrane", seed=seed + 29, outline_px=2))

    fs_m = Image.new("L", (W, H), 0)
    fsd = ImageDraw.Draw(fs_m)
    P.draw_tapered_limb(fsd, _poly(near_arm, ox, oy), [3.6 * SS, 2.8 * SS, 1.5 * SS])
    P.draw_tapered_limb(fsd, _poly(nf1, ox, oy), [1.9 * SS, 1.0 * SS])
    P.draw_tapered_limb(fsd, _poly(nf2, ox, oy), [1.8 * SS, 1.0 * SS])
    front_hi = P.alpha_over(front_hi, P.shade_gouache_p434(np.asarray(fs_m, dtype=np.uint8), body_rgb, material=body_mat, seed=seed + 33, outline_px=2))

    # Forward-thrust 3/4 bat head & large ears (thrust forward-left to X <= -44 above Y = -9 so wide goblin ears at [-42..+37, -7..+45] are 100% clear!)
    ear_m = Image.new("L", (W, H), 0)
    ed = ImageDraw.Draw(ear_m)
    ed.polygon(_poly([(-55, -2 + ay), (-63, 10 + ay), (-50, 3 + ay)], ox, oy), fill=255)
    ed.polygon(_poly([(-48, -4 + ay), (-46, 8 + ay), (-44, -4 + ay)], ox, oy), fill=255)
    ear_rgb = pal["mem"] if is_undead else (98, 68, 68)
    front_hi = P.alpha_over(front_hi, P.shade_gouache_p434(np.asarray(ear_m, dtype=np.uint8), ear_rgb, material="membrane", seed=seed + 37, outline_px=2))

    hm = Image.new("L", (W, H), 0)
    hd = ImageDraw.Draw(hm)
    P.draw_tapered_limb(hd, _poly([(-22, -21), (-36, -17 + ay), (-49, -10 + ay)], ox, oy), [8.8 * SS, 7.6 * SS, 7.2 * SS])
    hd.polygon(_poly([(-45, -2 + ay), (-64, -4 + ay), (-69, -10 + ay), (-64, -18 + ay), (-45, -18 + ay)], ox, oy), fill=255)
    hd.polygon(_poly([(-65, -8 + ay), (-69, 0 + ay), (-61, -5 + ay)], ox, oy), fill=255)  # Leaf nose
    front_hi = P.alpha_over(front_hi, P.shade_gouache_p434(np.asarray(hm, dtype=np.uint8), body_rgb, material=body_mat, seed=seed + 41, outline_px=2))

    # Cave bat distinct nose-leaf tint / Sky-hunter forehead anti-slash strap + ear studs / Vampiric bone bindings
    det = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    dd = ImageDraw.Draw(det)
    if mid == "cave_bat":
        dd.polygon(_poly([(-65, -8 + ay), (-68.5, -0.5 + ay), (-61.5, -5 + ay)], ox, oy), fill=(*pal["nose"], 235))
    elif is_hunter:
        # Forehead anti-slash leather strap + ear-bone metal studs (§8.1.4 D!)
        sm_h = Image.new("L", (W, H), 0)
        P.draw_tapered_limb(ImageDraw.Draw(sm_h), _poly([(-60, -4 + ay), (-51, -3 + ay), (-45, -7 + ay)], ox, oy), [1.8 * SS, 2.0 * SS, 1.7 * SS])
        front_hi = P.alpha_over(front_hi, P.shade_gouache_p434(np.asarray(sm_h, dtype=np.uint8), (74, 52, 36), material="hide", seed=seed + 45, outline_px=1))
        sr, sg, sb = pal["stud"]
        for sx_e, sy_e in [(-46.0, 4.0 + ay), (-58.0, 5.0 + ay), (-53.0, -3.2 + ay)]:
            px, py = _w2p(sx_e, sy_e, ox, oy)
            dd.ellipse([px - 1.6 * SS, py - 1.6 * SS, px + 1.6 * SS, py + 1.6 * SS], fill=(sr, sg, sb, 255), outline=(22, 18, 16, 255))
    elif is_undead:
        bm_s = Image.new("L", (W, H), 0)
        P.draw_tapered_limb(ImageDraw.Draw(bm_s), _poly([(-44, -12 + ay), (-32, -17)], ox, oy), [1.7 * SS, 1.7 * SS])
        front_hi = P.alpha_over(front_hi, P.shade_gouache_p434(np.asarray(bm_s, dtype=np.uint8), (154, 142, 118), material="bone", seed=seed + 46, outline_px=1))

    # Fangs + 3/4 binocular twin eyes
    for fx in (-64.0, -59.0):
        dd.polygon(_poly([(fx - 0.9, -12.5 + ay), (fx - 0.2, -16.2 + ay), (fx + 0.9, -12.6 + ay)], ox, oy), fill=(226, 218, 198, 255))
    er, eg, eb = pal["glow"] if is_undead else pal["eye"]
    for ex_w, ey_w, rs in [(-61.5, -6.5 + ay, 1.5), (-53.0, -7.0 + ay, 2.0)]:
        px, py = _w2p(ex_w, ey_w, ox, oy)
        dd.ellipse([px - (rs + 0.6) * SS, py - (rs + 0.5) * SS, px + (rs + 0.6) * SS, py + (rs + 0.5) * SS], fill=(20, 16, 16, 255))
        dd.ellipse([px - rs * SS, py - rs * 0.8 * SS, px + rs * SS, py + rs * 0.8 * SS], fill=(er, eg, eb, 250))
    front_hi = P.alpha_over(front_hi, np.asarray(det, dtype=np.uint8))

    # --- 4) TACK LAYER (thin rawhide/bone rein cord back to rider hand) ---
    tk_m = Image.new("L", (W, H), 0)
    P.draw_tapered_limb(ImageDraw.Draw(tk_m), _poly([(-58, -12 + ay), (-30, -8), (-4, 5)], ox, oy), [1.3 * SS, 1.3 * SS, 1.2 * SS])
    tk_hi = P.shade_gouache_p434(np.asarray(tk_m, dtype=np.uint8), (88, 66, 46) if not is_undead else (126, 118, 102), material="hide", seed=seed + 51, outline_px=1)

    back_1x = P.apply_pedestal_arc_clip(P.downsample_clean_1x(back_hi, (MNT_W, MNT_H)), (ox, oy), arc_bottom_y=-54.0, arc_rx=43.0, arc_ry=14.5)
    saddle_1x = P.downsample_clean_1x(sad_hi, (MNT_W, MNT_H))
    front_1x = P.apply_pedestal_arc_clip(P.downsample_clean_1x(front_hi, (MNT_W, MNT_H)), (ox, oy), arc_bottom_y=-54.0, arc_rx=43.0, arc_ry=14.5)
    tack_1x = P.downsample_clean_1x(tk_hi, (MNT_W, MNT_H))
    return back_1x, saddle_1x, front_1x, tack_1x


def _paint_giant_bat_wreck(mid: str, pal: dict, seed: int) -> np.ndarray:
    cw, ch, ox, oy = 180, 128, 90, 64
    W, H = cw * SS, ch * SS
    is_und = (mid == "vampiric_bat_mount")
    body_rgb = pal["bone"] if is_und else pal["fur"]
    canvas = np.zeros((H, W, 4), dtype=np.uint8)

    wm = Image.new("L", (W, H), 0)
    wd = ImageDraw.Draw(wm)
    wd.polygon(_poly([(-12, 4), (-46, 24), (-62, 8), (-38, -8)], ox, oy), fill=255)
    wd.polygon(_poly([(4, -4), (44, 20), (62, 2), (38, -18)], ox, oy), fill=255)
    canvas = P.alpha_over(canvas, P.shade_gouache_p434(np.asarray(wm, dtype=np.uint8), pal["mem"], material="membrane", seed=seed + 5, outline_px=2))

    tm = Image.new("L", (W, H), 0)
    td = ImageDraw.Draw(tm)
    P.draw_tapered_limb(td, _poly([(-48, -10), (-26, -3), (4, 2), (28, -8)], ox, oy), [6.5 * SS, 10.5 * SS, 12.0 * SS, 8.0 * SS])
    td.polygon(_poly([(-44, -4), (-50, 5), (-40, 0)], ox, oy), fill=255)
    canvas = P.alpha_over(canvas, P.shade_gouache_p434(np.asarray(tm, dtype=np.uint8), body_rgb, material="bone" if is_und else "fur", seed=seed + 11, outline_px=2))
    return P.downsample_clean_1x(canvas, (cw, ch))


# ---------------------------------------------------------------------------
# 3. T4 Legendary Nether Bone Wyvern Mount (`nether_bone_wyvern` x4)
# ---------------------------------------------------------------------------

def _paint_nether_bone_wyvern_layers(
    pal: dict,
    airborne: bool,
    seed: int,
) -> Tuple[np.ndarray, np.ndarray, np.ndarray, np.ndarray]:
    """
    Largest undead airframe (§8.1.2 & §8.1.4 D): charred massive Flamewing skeleton fused with
    heavy nether-iron plates on cranium & wing-wrist joints, soul-binding iron chains, and glowing rib seams!
    Strictly keeps head/neck in X=[-74..-21], Y=[-26..+13] so orc/lich/human rider face overlap == 0.0%!
    """
    W, H = MNT_W * SS, MNT_H * SS
    ox, oy = MNT_OX, MNT_OY
    sc = 1.18  # Wider & heavier than T3 undead_wyvern (1.12)!
    glow = pal["glow"]

    # --- 1) BACK LAYER (colossal tattered skeletal far wing + fused nether-iron wrist + ribcage pedestal bust) ---
    back_hi = np.zeros((H, W, 4), dtype=np.uint8)
    bw_m = Image.new("L", (W, H), 0)
    bwd = ImageDraw.Draw(bw_m)
    if airborne:
        far_web = [(-12, -14), (-42, 23), (-86, 30), (-76, 18), (-80, 6), (-64, -4), (-46, -16), (-18, -20)]
        far_arm = [(-12, -6), (-42, 23), (-86, 30)]
        ff1, ff2 = [(-42, 23), (-80, 6)], [(-42, 23), (-64, -4)]
        wrist_f = (-42, 23)
    else:
        far_web = [(-16, -12), (-28, 17), (-58, -4), (-48, -26), (-30, -32)]
        far_arm = [(-16, -8), (-28, 17), (-58, -4)]
        ff1, ff2 = [(-28, 17), (-48, -26)], [(-28, 17), (-34, -30)]
        wrist_f = (-28, 17)
    bwd.polygon(_poly(far_web, ox, oy), fill=255)
    for hx_o, hy_o in ([(-56, 8), (-68, 14)] if airborne else [(-40, -10)]):
        px, py = _w2p(hx_o, hy_o, ox, oy)
        bwd.ellipse([px - 3.6 * SS, py - 2.4 * SS, px + 3.6 * SS, py + 2.4 * SS], fill=0)
    back_hi = P.alpha_over(back_hi, P.shade_gouache_p434(np.asarray(bw_m, dtype=np.uint8), pal["mem"], material="membrane", seed=seed + 5, outline_px=2))

    bs_m = Image.new("L", (W, H), 0)
    bsd = ImageDraw.Draw(bs_m)
    P.draw_tapered_limb(bsd, _poly(far_arm, ox, oy), [5.4 * SS, 4.1 * SS, 2.2 * SS])
    P.draw_tapered_limb(bsd, _poly(ff1, ox, oy), [2.4 * SS, 1.1 * SS])
    P.draw_tapered_limb(bsd, _poly(ff2, ox, oy), [2.2 * SS, 1.0 * SS])
    back_hi = P.alpha_over(back_hi, P.shade_gouache_p434(np.asarray(bs_m, dtype=np.uint8), pal["bone"], material="bone", seed=seed + 9, outline_px=2, fissure_rgb=glow))

    # Fused nether-iron cuff on far wing wrist
    fc_m = Image.new("L", (W, H), 0)
    wx_f, wy_f = wrist_f
    ImageDraw.Draw(fc_m).polygon(_poly([(wx_f - 5, wy_f - 2), (wx_f + 2, wy_f + 6), (wx_f + 6, wy_f - 1), (wx_f - 1, wy_f - 6)], ox, oy), fill=255)
    back_hi = P.alpha_over(back_hi, P.shade_gouache_p434(np.asarray(fc_m, dtype=np.uint8), pal["iron"], material="nether_iron", seed=seed + 11, outline_px=2))

    # Massive charred Flamewing ribcage bust [-46..+45, -64..-1]
    ch_m = Image.new("L", (W, H), 0)
    ImageDraw.Draw(ch_m).polygon(_poly([(-46, -64), (-44, -22), (-32, -3), (-6, 0), (25, -5), (42, -22), (45, -64)], ox, oy), fill=255)
    ch_np = np.asarray(ch_m, dtype=np.uint8)
    chest = P.shade_gouache_p434(ch_np, pal["bone"], material="bone", seed=seed + 15, outline_px=2, fissure_rgb=glow)

    # Glowing soul-fire inside thoracic ribcage cavities!
    rib_m = Image.new("L", (W, H), 0)
    rbd = ImageDraw.Draw(rib_m)
    for ri in range(5):
        ry = -11 - ri * 6.8
        P.draw_tapered_limb(rbd, _poly([(-33 + ri, ry + 1), (-18, ry - 2.5), (-4 - ri, ry + 0.5)], ox, oy), [1.9 * SS, 2.4 * SS, 1.6 * SS])
    rib_glow = P.shade_gouache_p434(np.asarray(rib_m, dtype=np.uint8), (int(glow[0] * 0.65), int(glow[1] * 0.65), int(glow[2] * 0.65)), material="bone", seed=seed + 19, ink_outline=False)
    rib_glow[:, :, 3] = np.minimum(rib_glow[:, :, 3], ch_np)
    back_hi = P.alpha_over(back_hi, P.alpha_over(chest, rib_glow))

    # --- 2) SADDLE LAYER (nether-iron & dark hide saddle + heavy skeletal barbed tail) ---
    sad_hi = np.zeros((H, W, 4), dtype=np.uint8)
    tl_m = Image.new("L", (W, H), 0)
    tld = ImageDraw.Draw(tl_m)
    P.draw_tapered_limb(tld, _poly([(20, -22), (42, -18), (58, -5), (58, 12), (46, 22)], ox, oy), [6.8 * SS, 5.2 * SS, 3.8 * SS, 2.6 * SS, 1.8 * SS])
    tld.polygon(_poly([(48, 20), (37, 27), (46, 26), (52, 20)], ox, oy), fill=255)
    for sx, sy, sh in [(22, -7, 7.5), (31, -13, 6.2)]:
        tld.polygon(_poly([(sx - 3.5, sy - 1.5), (sx + 1.5, sy + sh), (sx + 3.8, sy - 2)], ox, oy), fill=255)
    sad_hi = P.alpha_over(sad_hi, P.shade_gouache_p434(np.asarray(tl_m, dtype=np.uint8), pal["bone"], material="bone", seed=seed + 23, outline_px=2))

    pad_m = Image.new("L", (W, H), 0)
    ImageDraw.Draw(pad_m).polygon(_poly([(-15, -4), (0, 2), (17, -3), (15, -16), (-13, -15)], ox, oy), fill=255)
    sad_hi = P.alpha_over(sad_hi, P.shade_gouache_p434(np.asarray(pad_m, dtype=np.uint8), pal["iron"], material="nether_iron", seed=seed + 27, outline_px=2))

    # --- 3) FRONT LAYER (near giant bone wing + fused nether-iron wing-cuff & cranium + soul chains) ---
    front_hi = np.zeros((H, W, 4), dtype=np.uint8)
    ay = -2.0 if airborne else 0.0

    fw_m = Image.new("L", (W, H), 0)
    fwd = ImageDraw.Draw(fw_m)
    if airborne:
        near_web = [(14, -20), (46, 17), (88, 30), (78, 19), (84, 8), (68, -4), (50, -18), (18, -24)]
        near_arm = [(14, -10), (46, 17), (88, 30)]
        nf1, nf2 = [(46, 17), (84, 8)], [(46, 17), (68, -4)]
        wrist_n = (46, 17)
    else:
        near_web = [(8, -18), (30, 6), (66, -12), (56, -30), (38, -42), (12, -36)]
        near_arm = [(10, -10), (30, 6), (66, -12)]
        nf1, nf2 = [(30, 6), (56, -30)], [(30, 6), (38, -42)]
        wrist_n = (30, 6)
    fwd.polygon(_poly(near_web, ox, oy), fill=255)
    for hx_o, hy_o in ([(58, 6), (72, 14)] if airborne else [(44, -18)]):
        px, py = _w2p(hx_o, hy_o, ox, oy)
        fwd.ellipse([px - 3.8 * SS, py - 2.5 * SS, px + 3.8 * SS, py + 2.5 * SS], fill=0)
    front_hi = P.alpha_over(front_hi, P.shade_gouache_p434(np.asarray(fw_m, dtype=np.uint8), pal["mem"], material="membrane", seed=seed + 31, outline_px=2))

    fs_m = Image.new("L", (W, H), 0)
    fsd = ImageDraw.Draw(fs_m)
    P.draw_tapered_limb(fsd, _poly(near_arm, ox, oy), [5.6 * SS, 4.3 * SS, 2.3 * SS])
    P.draw_tapered_limb(fsd, _poly(nf1, ox, oy), [2.5 * SS, 1.2 * SS])
    P.draw_tapered_limb(fsd, _poly(nf2, ox, oy), [2.3 * SS, 1.1 * SS])
    front_hi = P.alpha_over(front_hi, P.shade_gouache_p434(np.asarray(fs_m, dtype=np.uint8), pal["bone"], material="bone", seed=seed + 35, outline_px=2, fissure_rgb=glow))

    # Molten nether-iron clamp & spike fused onto near wing-wrist!
    nc_m = Image.new("L", (W, H), 0)
    wx_n, wy_n = wrist_n
    ImageDraw.Draw(nc_m).polygon(_poly([(wx_n - 5, wy_n - 2), (wx_n - 1, wy_n + 8), (wx_n + 6, wy_n + 1), (wx_n + 1, wy_n - 6)], ox, oy), fill=255)
    front_hi = P.alpha_over(front_hi, P.shade_gouache_p434(np.asarray(nc_m, dtype=np.uint8), pal["iron"], material="nether_iron", seed=seed + 37, outline_px=2))

    # Forward-thrust skeletal neck & horned Flamewing skull (strictly X <= -21, Y <= +13 for 0.0% rider face overlap!)
    nk_m = Image.new("L", (W, H), 0)
    nkd = ImageDraw.Draw(nk_m)
    P.draw_tapered_limb(nkd, _poly([(-21, -18), (-36, -9 + ay), (-51, 0 + ay)], ox, oy), [12.6 * SS, 10.8 * SS, 9.0 * SS])
    # Skull jaws & swept occipital horn (X <= -44, Y <= +13.5)
    nkd.polygon(_poly([(-46, -2 + ay), (-47, 10 + ay), (-64, 8 + ay), (-76, 1 + ay), (-74, -4 + ay), (-56, -5 + ay)], ox, oy), fill=255)
    nkd.polygon(_poly([(-54, 7 + ay), (-45, 13.5 + ay), (-47, 5 + ay)], ox, oy), fill=255)
    nkd.polygon(_poly([(-49, -5 + ay), (-72, -9 + ay), (-69, -13 + ay), (-47, -10 + ay)], ox, oy), fill=255)
    front_hi = P.alpha_over(front_hi, P.shade_gouache_p434(np.asarray(nk_m, dtype=np.uint8), pal["bone"], material="bone", seed=seed + 41, outline_px=2, fissure_rgb=glow))

    # Fused Nether-Iron skull-crest armor & soul-binding neck chains (§8.1.4 D: '颅顶与翼骨熔铸黑铁')
    ir_m = Image.new("L", (W, H), 0)
    ird = ImageDraw.Draw(ir_m)
    ird.polygon(_poly([(-46, 4 + ay), (-47, 11.5 + ay), (-65, 9.5 + ay), (-68, 4 + ay), (-54, 2 + ay)], ox, oy), fill=255)
    for off_c in (0.0, 5.5):
        P.draw_tapered_limb(ird, _poly([(-41 + off_c * 0.6, -7 + off_c * 0.3 + ay), (-31 + off_c * 0.6, 0 + ay), (-22, -7 + off_c * 0.4)], ox, oy), [2.1 * SS, 2.2 * SS, 2.0 * SS])
    front_hi = P.alpha_over(front_hi, P.shade_gouache_p434(np.asarray(ir_m, dtype=np.uint8), pal["iron"], material="nether_iron", seed=seed + 45, outline_px=2))

    # Twin 3/4 binocular soul-fire eyes + ivory fangs
    det = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    dd = ImageDraw.Draw(det)
    for fx in (-71.0, -64.5, -58.0):
        dd.polygon(_poly([(fx - 1.1, -4.2 + ay), (fx - 0.2, -7.8 + ay), (fx + 1.1, -4.3 + ay)], ox, oy), fill=(214, 206, 184, 255))
    gr, gg, gb = glow
    for ex_w, ey_w, rs in [(-64.5, 3.2 + ay, 1.6), (-57.5, 2.8 + ay, 2.2)]:
        px, py = _w2p(ex_w, ey_w, ox, oy)
        dd.ellipse([px - (rs + 0.6) * SS, py - (rs + 0.5) * SS, px + (rs + 0.6) * SS, py + (rs + 0.5) * SS], fill=(16, 14, 14, 255))
        dd.ellipse([px - rs * SS, py - rs * 0.75 * SS, px + rs * SS, py + rs * 0.75 * SS], fill=(gr, gg, gb, 238))
    front_hi = P.alpha_over(front_hi, np.asarray(det, dtype=np.uint8))

    # --- 4) TACK LAYER (forged nether-iron soul chain rein) ---
    tk_m = Image.new("L", (W, H), 0)
    P.draw_tapered_limb(ImageDraw.Draw(tk_m), _poly([(-58, -3 + ay), (-28, 1), (-4, 10)], ox, oy), [1.7 * SS, 1.6 * SS, 1.5 * SS])
    tk_hi = P.shade_gouache_p434(np.asarray(tk_m, dtype=np.uint8), pal["iron"], material="nether_iron", seed=seed + 51, outline_px=1)

    back_1x = P.apply_pedestal_arc_clip(P.downsample_clean_1x(back_hi, (MNT_W, MNT_H)), (ox, oy), arc_bottom_y=-54.0, arc_rx=49.0, arc_ry=15.5)
    saddle_1x = P.downsample_clean_1x(sad_hi, (MNT_W, MNT_H))
    front_1x = P.apply_pedestal_arc_clip(P.downsample_clean_1x(front_hi, (MNT_W, MNT_H)), (ox, oy), arc_bottom_y=-54.0, arc_rx=49.0, arc_ry=15.5)
    tack_1x = P.downsample_clean_1x(tk_hi, (MNT_W, MNT_H))
    return back_1x, saddle_1x, front_1x, tack_1x


def _paint_nether_wyvern_wreck(pal: dict, seed: int) -> np.ndarray:
    cw, ch, ox, oy = 188, 132, 94, 66
    W, H = cw * SS, ch * SS
    canvas = np.zeros((H, W, 4), dtype=np.uint8)

    wm = Image.new("L", (W, H), 0)
    wd = ImageDraw.Draw(wm)
    wd.polygon(_poly([(-16, 4), (-52, 32), (-78, 20), (-44, -6)], ox, oy), fill=255)
    wd.polygon(_poly([(6, -4), (52, 28), (80, 10), (32, -24)], ox, oy), fill=255)
    canvas = P.alpha_over(canvas, P.shade_gouache_p434(np.asarray(wm, dtype=np.uint8), pal["mem"], material="membrane", seed=seed + 5, outline_px=2))

    tm = Image.new("L", (W, H), 0)
    P.draw_tapered_limb(ImageDraw.Draw(tm), _poly([(-66, -14), (-36, -4), (-8, 2), (26, -6), (58, -18)], ox, oy), [6.5 * SS, 13.5 * SS, 16.0 * SS, 11.0 * SS, 3.2 * SS])
    canvas = P.alpha_over(canvas, P.shade_gouache_p434(np.asarray(tm, dtype=np.uint8), pal["bone"], material="bone", seed=seed + 11, outline_px=2, fissure_rgb=pal["glow"]))

    im = Image.new("L", (W, H), 0)
    P.draw_tapered_limb(ImageDraw.Draw(im), _poly([(-58, -8), (-44, -6), (-22, -16)], ox, oy), [3.2 * SS, 2.4 * SS, 2.0 * SS])
    canvas = P.alpha_over(canvas, P.shade_gouache_p434(np.asarray(im, dtype=np.uint8), pal["iron"], material="nether_iron", seed=seed + 17, outline_px=2))
    return P.downsample_clean_1x(canvas, (cw, ch))


# ---------------------------------------------------------------------------
# 4. Build All 4 Mounts + Merged Camp Preview Sheets (`flight_giant_bat` & 5-Row `flight_wyvern`)
# ---------------------------------------------------------------------------

def _make_rider_head_mask(head_brush: str, seat_xy: Tuple[int, int]) -> Tuple[np.ndarray, int]:
    him, hmeta = P.load_vanilla_sprite(head_brush)
    hnp = np.asarray(him, dtype=np.uint8)
    mask = np.zeros((MNT_H, MNT_W), dtype=bool)
    hl, hr, hb, ht = hmeta["xy"]
    hx0 = int(round(MNT_OX + seat_xy[0] + hl))
    hy0 = int(round(MNT_OY - (seat_xy[1] + ht)))
    for py in range(hnp.shape[0]):
        for px in range(hnp.shape[1]):
            ty, tx = hy0 + py, hx0 + px
            if 0 <= ty < MNT_H and 0 <= tx < MNT_W and hnp[py, px, 3] >= 128:
                mask[ty, tx] = True
    return mask, max(1, int(np.sum(mask)))


def build_p4_34_mounts(staged_dir: Path) -> dict:
    mount_entries: List[dict] = []
    wreck_entries: List[dict] = []
    audit_mounts: Dict[str, dict] = {}
    bat_cells: Dict[Tuple[int, str, int], Image.Image] = {}
    nether_cells: Dict[Tuple[int, int], Image.Image] = {}
    samples: Dict[str, dict] = {}

    gob_mask, gob_px = _make_rider_head_mask("bust_goblin_01_head_01", (-2, 16))
    orc_mask, orc_px = _make_rider_head_mask("bust_orc_01_head_01", (-4, 27))
    hum_bat_mask, hum_bat_px = _make_rider_head_mask("bust_head_01", (-2, 17))
    hum_wyv_mask, hum_wyv_px = _make_rider_head_mask("bust_head_01", (-3, 23))

    all_specs = [
        ("cave_bat",           "giant_bat", False, CAVE_BAT_VARIANTS,          7100),
        ("sky_hunter_bat",     "giant_bat", False, SKY_HUNTER_BAT_VARIANTS,    7200),
        ("vampiric_bat_mount", "giant_bat", True,  VAMPIRIC_BAT_MOUNT_VARIANTS,7300),
        ("nether_bone_wyvern", "wyvern",    True,  NETHER_BONE_WYVERN_VARIANTS,7500),
    ]

    for mid, fam, is_undead, vlist, seed0 in all_specs:
        v_sils = []
        first_fold, first_air = None, None
        arc_rx = 49.0 if fam == "wyvern" else 43.0
        arc_ry = 15.5 if fam == "wyvern" else 14.5

        for vi, pal in enumerate(vlist):
            sfx = pal["tag"]
            if fam == "giant_bat":
                back_1x, saddle_1x, front_1x, tack_1x = _paint_giant_bat_mount_layers(mid, pal, False, seed0 + vi)
                aback_1x, saddle_air_1x, afront_1x, _ = _paint_giant_bat_mount_layers(mid, pal, True, seed0 + 20 + vi)
                wreck_1x = _paint_giant_bat_wreck(mid, pal, seed0 + 60 + vi)
                w_orig = (90, 64)
            else:
                back_1x, saddle_1x, front_1x, tack_1x = _paint_nether_bone_wyvern_layers(pal, False, seed0 + vi)
                aback_1x, saddle_air_1x, afront_1x, _ = _paint_nether_bone_wyvern_layers(pal, True, seed0 + 20 + vi)
                wreck_1x = _paint_nether_wyvern_wreck(pal, seed0 + 60 + vi)
                w_orig = (94, 66)

            back_wd = P.carve_wing_injury_damage(back_1x, undead=is_undead, airborne=False, seed=seed0 + 30 + vi)
            front_wd = P.carve_wing_injury_damage(front_1x, undead=is_undead, airborne=False, seed=seed0 + 35 + vi)
            aback_wd = P.carve_wing_injury_damage(aback_1x, undead=is_undead, airborne=True, seed=seed0 + 40 + vi)
            afront_wd = P.carve_wing_injury_damage(afront_1x, undead=is_undead, airborne=True, seed=seed0 + 45 + vi)

            o_pt = (MNT_OX, MNT_OY)
            mount_entries.extend([
                P.trim_sprite_to_entry(back_1x, o_pt, f"pale_mount_back_{mid}{sfx}"),
                P.trim_sprite_to_entry(saddle_1x, o_pt, f"pale_mount_saddle_{mid}{sfx}"),
                P.trim_sprite_to_entry(front_1x, o_pt, f"pale_mount_front_{mid}{sfx}"),
                P.trim_sprite_to_entry(tack_1x, o_pt, f"pale_tack_{mid}{sfx}"),
                P.trim_sprite_to_entry(back_wd, o_pt, f"pale_mount_back_{mid}{sfx}_wingdmg"),
                P.trim_sprite_to_entry(saddle_1x.copy(), o_pt, f"pale_mount_saddle_{mid}{sfx}_wingdmg"),
                P.trim_sprite_to_entry(front_wd, o_pt, f"pale_mount_front_{mid}{sfx}_wingdmg"),
                P.trim_sprite_to_entry(aback_1x, o_pt, f"pale_mount_back_{mid}{sfx}_air"),
                P.trim_sprite_to_entry(saddle_air_1x, o_pt, f"pale_mount_saddle_{mid}{sfx}_air"),
                P.trim_sprite_to_entry(afront_1x, o_pt, f"pale_mount_front_{mid}{sfx}_air"),
                P.trim_sprite_to_entry(aback_wd, o_pt, f"pale_mount_back_{mid}{sfx}_air_wingdmg"),
                P.trim_sprite_to_entry(saddle_air_1x.copy(), o_pt, f"pale_mount_saddle_{mid}{sfx}_air_wingdmg"),
                P.trim_sprite_to_entry(afront_wd, o_pt, f"pale_mount_front_{mid}{sfx}_air_wingdmg"),
            ])

            wreck_entries.append(P.trim_sprite_to_entry(wreck_1x, w_orig, f"pale_mount_wreck_{mid}_v{vi}"))
            if vi == 0:
                wreck_entries.append(P.trim_sprite_to_entry(wreck_1x.copy(), w_orig, f"pale_mount_wreck_{mid}"))

            fold_comp = P.alpha_over(P.alpha_over(back_1x, saddle_1x), P.alpha_over(front_1x, tack_1x))
            air_comp = P.alpha_over(P.alpha_over(aback_1x, saddle_air_1x), P.alpha_over(afront_1x, tack_1x))
            v_sils.append(fold_comp)
            if vi == 0:
                first_fold, first_air = fold_comp, air_comp

            samples[f"{mid}_v{vi}"] = {
                "back": back_1x, "saddle": saddle_1x, "front": front_1x, "tack": tack_1x,
                "aback": aback_1x, "asaddle": saddle_air_1x, "afront": afront_1x,
                "aback_wd": aback_wd, "afront_wd": afront_wd, "wreck": wreck_1x,
            }

            ic70 = P.render_icon_70x70_from_bust(fold_comp, badge_kind="none")
            ic_path = staged_dir / "gfx/ui/items/mounts" / f"pale_mount_{mid}{sfx}_70x70.png"
            ic_path.parent.mkdir(parents=True, exist_ok=True)
            ic70.save(ic_path, optimize=True)

            cells_10 = [
                _crop_camp_cell(P.alpha_over(back_1x, saddle_1x)),
                _crop_camp_cell(P.alpha_over(front_1x, tack_1x)),
                _crop_camp_cell(P.alpha_over(back_wd, saddle_1x)),
                _crop_camp_cell(P.alpha_over(front_wd, tack_1x)),
                _crop_camp_cell(aback_1x),
                _crop_camp_cell(saddle_air_1x),
                _crop_camp_cell(P.alpha_over(afront_1x, tack_1x)),
                _crop_camp_cell(aback_wd),
                _crop_camp_cell(saddle_air_1x),
                _crop_camp_cell(P.alpha_over(afront_wd, tack_1x)),
            ]
            for slot, cim in enumerate(cells_10):
                if fam == "giant_bat":
                    bat_cells[(vi, mid, slot)] = cim
                else:
                    nether_cells[(vi, slot)] = cim

            # Strict quantitative pedestal + 0.0% rider face overlap + 0 spill/white-edge check
            ped = P.audit_pedestal_fit(fold_comp, (MNT_OX, MNT_OY), arc_bottom_y=-54.0, arc_rx=arc_rx, arc_ry=arc_ry)
            front_op = (front_1x[:, :, 3] >= 96) | (afront_1x[:, :, 3] >= 96)
            if fam == "giant_bat":
                ov_pct = max(
                    float(np.sum(front_op & gob_mask)) / gob_px,
                    float(np.sum(front_op & hum_bat_mask)) / hum_bat_px,
                )
            else:
                ov_pct = max(
                    float(np.sum(front_op & orc_mask)) / orc_px,
                    float(np.sum(front_op & hum_wyv_mask)) / hum_wyv_px,
                )
            qc = P.audit_rgba_quality(fold_comp)
            assert ov_pct == 0.0, f"{mid}{sfx} rider face overlap {ov_pct:.4f} > 0!"
            assert ped["tilt_deg"] <= 0.5 and ped["mean_dy"] <= 0.7 and ped["miss"] == 0, f"Mount pedestal fail {mid}{sfx}: {ped}"
            assert qc["neon_spill"] == 0 and qc["white_edge_px"] == 0
            audit_mounts[f"{mid}{sfx}"] = {"pedestal": ped, "face_overlap_pct": 0.0}

        ious = [round(P.compute_mask_iou(v_sils[0], v_sils[k]), 4) for k in range(1, 4)]
        assert min(ious) >= 0.97, f"Mount {mid} IoU < 0.97: {ious}"
        audit_mounts[f"{mid}_ious"] = ious

        # Shared mount injury overlays
        for is_air, ref_c, asuf in [(False, first_fold, ""), (True, first_air, "_air")]:
            h, w, _ = ref_c.shape
            mask_in = np.asarray(Image.fromarray(((ref_c[:, :, 3] >= 200).astype(np.uint8) * 255), mode="L").filter(ImageFilter.MinFilter(size=5)), dtype=np.float32) / 255.0
            ov = Image.new("RGBA", (w, h), (0, 0, 0, 0))
            d = ImageDraw.Draw(ov)
            c_in = (52, 42, 34, 215) if is_undead else (126, 20, 18, 225)
            for x0, y0, x1, y1 in [(76, 86, 102, 106), (86, 98, 110, 116)]:
                d.line([(x0, y0), (x1, y1)], fill=c_in, width=3)
            ov_np = np.asarray(ov, dtype=np.float32)
            ov_np[:, :, 3] *= mask_in
            mount_entries.append(P.trim_sprite_to_entry(np.round(ov_np).astype(np.uint8), (MNT_OX, MNT_OY), f"pale_mount_inj_{mid}{asuf}"))

    # 1) Write flight_giant_bat_v0..v3.png (3 mounts * 10 = 30 cells -> 9 cols x 4 rows = 1548 x 592)
    prev_dir = staged_dir / "gfx/ui/mounts/preview"
    prev_dir.mkdir(parents=True, exist_ok=True)
    bat_rows = math.ceil((len(GIANT_BAT_SORTED_IDS) * 10) / CAMP_COLS)
    for vi in range(4):
        sh = Image.new("RGBA", (CAMP_COLS * CAMP_CELL_W, bat_rows * CAMP_CELL_H), (0, 0, 0, 0))
        for fidx, mid in enumerate(GIANT_BAT_SORTED_IDS):
            for slot in range(10):
                cidx = fidx * 10 + slot
                sh.paste(bat_cells[(vi, mid, slot)], ((cidx % CAMP_COLS) * CAMP_CELL_W, (cidx // CAMP_COLS) * CAMP_CELL_H))
        sh.save(prev_dir / f"flight_giant_bat_v{vi}.png", optimize=True)

    # 2) Write Merged 5-Mount flight_wyvern_v0..v3.png (5 mounts * 10 = 50 cells -> 9 cols x 6 rows = 1548 x 888)
    # Combining nether_bone_wyvern (famIdx 0) + P3's 4 wyverns (undead_wyvern, undead_wyvern_young, wyvern_tamed, wyvern_young)!
    p3_prev_dir = P.ROOT / "mod_src/art/flight_p3/staged/gfx/ui/mounts/preview"
    wyv_rows = math.ceil((len(WYVERN_MERGED_5_SORTED_IDS) * 10) / CAMP_COLS)
    assert (CAMP_COLS * CAMP_CELL_W, wyv_rows * CAMP_CELL_H) == (1548, 888)
    for vi in range(4):
        p3_sh = Image.open(p3_prev_dir / f"flight_wyvern_v{vi}.png").convert("RGBA")
        merged = Image.new("RGBA", (1548, 888), (0, 0, 0, 0))
        for fidx, mid in enumerate(WYVERN_MERGED_5_SORTED_IDS):
            for slot in range(10):
                dst_idx = fidx * 10 + slot
                dcol, drow = dst_idx % CAMP_COLS, dst_idx // CAMP_COLS
                if mid == "nether_bone_wyvern":
                    cell_im = nether_cells[(vi, slot)]
                else:
                    p3_fidx = WYVERN_P3_SORTED_IDS.index(mid)
                    src_idx = p3_fidx * 10 + slot
                    scol, srow = src_idx % CAMP_COLS, src_idx // CAMP_COLS
                    cell_im = p3_sh.crop((scol * CAMP_CELL_W, srow * CAMP_CELL_H, (scol + 1) * CAMP_CELL_W, (srow + 1) * CAMP_CELL_H))
                merged.paste(cell_im, (dcol * CAMP_CELL_W, drow * CAMP_CELL_H))
        merged.save(prev_dir / f"flight_wyvern_v{vi}.png", optimize=True)

    pack_mounts = P.pack_brush_v17(
        mount_entries,
        staged_dir / "brushes/pale_mounts_bats_endgame.brush",
        staged_dir / "gfx/pale_mounts_bats_endgame.png",
        "gfx/pale_mounts_bats_endgame.png",
        category_byte=1,
    )
    pack_wrecks = P.pack_brush_v17(
        wreck_entries,
        staged_dir / "brushes/pale_mounts_bats_endgame_wrecks.brush",
        staged_dir / "gfx/pale_mounts_bats_endgame_wrecks.png",
        "gfx/pale_mounts_bats_endgame_wrecks.png",
        category_byte=1,
    )
    return {
        "mounts_brush": pack_mounts,
        "wrecks_brush": pack_wrecks,
        "audit": audit_mounts,
        "samples": samples,
    }


# ---------------------------------------------------------------------------
# 5. Wing Bardings (`bat_leather_harness`, `bone_bat_harness`, `nether_wyvern_barding` + `wyvern_hide_saddle` Bat Fit)
# ---------------------------------------------------------------------------

BARDING_P434_SPECS = [
    {
        "id": "bat_leather_harness",
        "family": "giant_bat",
        "emit_base": True,
        "kind": "bat_cord",
        "variants": [
            {"tag": "",    "cord": (40, 36, 38),  "acc": (118, 86, 54),  "metal": (122, 116, 108), "detail": "wood_stirrup"},
            {"tag": "_v1", "cord": (92, 62, 42),  "acc": (188, 178, 152),"metal": (164, 154, 132), "detail": "bone_buckle"},
            {"tag": "_v2", "cord": (84, 86, 88),  "acc": (74, 108, 62),  "metal": (132, 136, 138), "detail": "poison_pouch"},
            {"tag": "_v3", "cord": (108, 52, 40), "acc": (58, 72, 68),   "metal": (148, 116, 76),  "detail": "feather_tuft"},
        ],
    },
    {
        "id": "bone_bat_harness",
        "family": "giant_bat",
        "emit_base": True,
        "kind": "bat_bone",
        "variants": [
            {"tag": "",    "cord": (38, 36, 40),  "acc": (196, 188, 166),"metal": (116, 114, 112), "detail": "pale_shards"},
            {"tag": "_v1", "cord": (82, 58, 42),  "acc": (76, 66, 58),   "metal": (124, 112, 98),  "detail": "charred_shards"},
            {"tag": "_v2", "cord": (118, 42, 38), "acc": (176, 160, 118),"metal": (138, 118, 84),  "detail": "yellow_shards"},
            {"tag": "_v3", "cord": (66, 78, 86),  "acc": (172, 192, 204),"metal": (144, 152, 160), "detail": "frost_shards"},
        ],
    },
    {
        "id": "wyvern_hide_saddle",
        "family": "giant_bat",
        "emit_base": False,  # Base & _wyvern already exist in P3; emit _giant_bat fit x4!
        "kind": "bat_hide",
        "variants": [
            {"tag": "",    "cord": (68, 92, 56),  "acc": (126, 106, 74), "metal": (128, 118, 102), "detail": "green_scale"},
            {"tag": "_v1", "cord": (108, 76, 50), "acc": (154, 134, 104),"metal": (118, 104, 88),  "detail": "brown_fur"},
            {"tag": "_v2", "cord": (54, 52, 50),  "acc": (92, 74, 56),   "metal": (148, 148, 152), "detail": "black_studs"},
            {"tag": "_v3", "cord": (104, 106, 104),"acc": (176, 164, 136),"metal": (168, 156, 128),"detail": "grey_bone"},
        ],
    },
    {
        "id": "nether_wyvern_barding",
        "family": "wyvern",
        "emit_base": True,
        "kind": "nether_wyvern",
        "variants": [
            {"tag": "",    "cord": (44, 48, 56),  "acc": (96, 104, 116), "metal": (96, 214, 232),  "detail": "heavy_chains"},
            {"tag": "_v1", "cord": (38, 36, 40),  "acc": (178, 168, 144),"metal": (214, 78, 46),   "detail": "skull_chest"},
            {"tag": "_v2", "cord": (62, 68, 78),  "acc": (148, 164, 178),"metal": (182, 232, 246), "detail": "rune_plates"},
            {"tag": "_v3", "cord": (48, 40, 38),  "acc": (116, 84, 54),  "metal": (222, 112, 42),  "detail": "molten_cracks"},
        ],
    },
]


def _paint_barding_pair(spec: dict, vpal: dict, airborne: bool, damaged: bool, seed: int) -> Tuple[np.ndarray, np.ndarray]:
    W, H = MNT_W * SS, MNT_H * SS
    ox, oy = MNT_OX, MNT_OY
    kind = spec["kind"]
    b_hi = np.zeros((H, W, 4), dtype=np.uint8)
    f_hi = np.zeros((H, W, 4), dtype=np.uint8)

    if kind in ("bat_cord", "bat_bone", "bat_hide"):
        # Lightweight harness tightly conforming to giant_bat silhouette (never bulky!)
        bm = Image.new("L", (W, H), 0)
        bd = ImageDraw.Draw(bm)
        if kind == "bat_hide":
            bd.polygon(_poly([(-14, -5), (14, -5), (27, -21), (19, -38), (-5, -30)], ox, oy), fill=255)
        else:
            # Fine webbed leather cord netting + light stirrup loop (§8.1.4 E: '细皮绳网、轻木脚蹬，不能显厚')
            P.draw_tapered_limb(bd, _poly([(-12, -5), (14, -6), (26, -22)], ox, oy), [2.2 * SS, 2.4 * SS, 2.0 * SS])
            P.draw_tapered_limb(bd, _poly([(2, -6), (12, -24), (22, -34)], ox, oy), [2.0 * SS, 2.0 * SS, 1.8 * SS])
            P.draw_tapered_limb(bd, _poly([(-4, -14), (18, -18)], ox, oy), [1.8 * SS, 1.8 * SS])
        b_mat = "scales" if vpal["detail"] == "green_scale" else "hide"
        b_hi = P.alpha_over(b_hi, P.shade_gouache_p434(np.asarray(bm, dtype=np.uint8), vpal["cord"], material=b_mat, seed=seed + 5, outline_px=2))

        # Stirrup / bone shards / poison pouch on back flank
        ba_m = Image.new("L", (W, H), 0)
        bad = ImageDraw.Draw(ba_m)
        bad.polygon(_poly([(-3, -24), (3, -24), (5, -32), (-5, -32)], ox, oy), fill=255)  # Light stirrup
        if kind == "bat_bone":
            for bx, by in [(8, -14), (16, -22), (22, -28)]:
                bad.polygon(_poly([(bx - 2.5, by + 2), (bx + 2.5, by + 1), (bx, by - 4.5)], ox, oy), fill=255)
        elif vpal["detail"] == "poison_pouch":
            px, py = _w2p(14, -20, ox, oy)
            bad.ellipse([px - 4 * SS, py - 4.5 * SS, px + 4 * SS, py + 4.5 * SS], fill=255)
        b_hi = P.alpha_over(b_hi, P.shade_gouache_p434(np.asarray(ba_m, dtype=np.uint8), vpal["acc"], material="bone" if kind == "bat_bone" else "hide", seed=seed + 9, outline_px=2))

        # Front bat chest harness cords / bone splinters / wing-shoulder strap
        fm = Image.new("L", (W, H), 0)
        fd = ImageDraw.Draw(fm)
        if kind == "bat_hide":
            fd.polygon(_poly([(-33, -24), (-27, -10), (-13, -12), (-9, -28), (-22, -40)], ox, oy), fill=255)
        else:
            P.draw_tapered_limb(fd, _poly([(-33, -18), (-20, -22), (10, -16)], ox, oy), [2.1 * SS, 2.3 * SS, 1.9 * SS])
            P.draw_tapered_limb(fd, _poly([(-31, -32), (-20, -22), (-16, -40)], ox, oy), [2.0 * SS, 2.1 * SS, 1.9 * SS])
            w_end = (24, 4) if airborne else (18, -4)
            P.draw_tapered_limb(fd, _poly([(6, -15), w_end], ox, oy), [2.0 * SS, 1.8 * SS])
        f_hi = P.alpha_over(f_hi, P.shade_gouache_p434(np.asarray(fm, dtype=np.uint8), vpal["cord"], material=b_mat, seed=seed + 15, outline_px=2))

        fa_m = Image.new("L", (W, H), 0)
        fad = ImageDraw.Draw(fa_m)
        if kind == "bat_bone":
            for bx, by in [(-28, -19), (-21, -24), (-25, -33), (12, -12)]:
                fad.polygon(_poly([(bx - 2.6, by + 2.2), (bx + 2.6, by + 1.5), (bx - 0.5, by - 5.0)], ox, oy), fill=255)
        else:
            px, py = _w2p(-21, -22, ox, oy)
            fad.ellipse([px - 2.8 * SS, py - 2.8 * SS, px + 2.8 * SS, py + 2.8 * SS], fill=255)
        f_hi = P.alpha_over(f_hi, P.shade_gouache_p434(np.asarray(fa_m, dtype=np.uint8), vpal["acc"], material="bone" if kind == "bat_bone" else "iron", seed=seed + 19, outline_px=1))

    else:
        # T4 `nether_wyvern_barding`: heavy forged nether-iron skull-gorget, chest plate, wing-bone iron cuffs & soul chains!
        fiss = vpal["metal"] if vpal["detail"] in ("rune_plates", "molten_cracks") else None
        bm = Image.new("L", (W, H), 0)
        bd = ImageDraw.Draw(bm)
        bd.polygon(_poly([(-16, -3), (19, -2), (38, -22), (26, -46), (-8, -36)], ox, oy), fill=255)
        if airborne:
            bd.polygon(_poly([(-16, -2), (-32, 12), (-24, 19), (-9, 3)], ox, oy), fill=255)
        else:
            bd.polygon(_poly([(-16, -4), (-29, 10), (-36, -6), (-18, -15)], ox, oy), fill=255)
        b_hi = P.alpha_over(b_hi, P.shade_gouache_p434(np.asarray(bm, dtype=np.uint8), vpal["cord"], material="nether_iron", seed=seed + 5, outline_px=2, fissure_rgb=fiss))

        bc_m = Image.new("L", (W, H), 0)
        P.draw_tapered_limb(ImageDraw.Draw(bc_m), _poly([(-4, -32), (23, -42), (34, -24)], ox, oy), [2.2 * SS, 2.4 * SS, 2.0 * SS])
        b_hi = P.alpha_over(b_hi, P.shade_gouache_p434(np.asarray(bc_m, dtype=np.uint8), vpal["acc"], material="iron", seed=seed + 9, outline_px=1))

        # Front heavy nether-iron breastplate + skull-neck plates + wing-bone iron clamp + soul chains
        fm = Image.new("L", (W, H), 0)
        fd = ImageDraw.Draw(fm)
        fd.polygon(_poly([(-41, -26), (-35, -3), (-16, -6), (-9, -29), (-25, -48), (-39, -42)], ox, oy), fill=255)
        # Connected cranium/neck iron plates (kept <= +12 px for 0% rider face overlap!)
        fd.polygon(_poly([(-46, 3), (-48, 11), (-65, 9), (-60, 1), (-38, -5)], ox, oy), fill=255)
        if airborne:
            fd.polygon(_poly([(5, -10), (28, 11), (36, 3), (18, -19)], ox, oy), fill=255)
        else:
            fd.polygon(_poly([(4, -10), (22, 9), (32, -9), (13, -25)], ox, oy), fill=255)
        f_hi = P.alpha_over(f_hi, P.shade_gouache_p434(np.asarray(fm, dtype=np.uint8), vpal["cord"], material="nether_iron", seed=seed + 15, outline_px=2, fissure_rgb=fiss))

        # Hanging soul chains / carved bone skull emblem on breastplate
        fa_m = Image.new("L", (W, H), 0)
        fad = ImageDraw.Draw(fa_m)
        if vpal["detail"] == "skull_chest":
            px, py = _w2p(-26, -24, ox, oy)
            fad.ellipse([px - 6.5 * SS, py - 6.0 * SS, px + 6.5 * SS, py + 6.0 * SS], fill=255)
        else:
            P.draw_tapered_limb(fad, _poly([(-38, -16), (-22, -24), (16, -14)], ox, oy), [2.1 * SS, 2.4 * SS, 2.0 * SS])
            P.draw_tapered_limb(fad, _poly([(-36, -30), (-22, -36), (-12, -28)], ox, oy), [1.9 * SS, 2.1 * SS, 1.9 * SS])
        f_hi = P.alpha_over(f_hi, P.shade_gouache_p434(np.asarray(fa_m, dtype=np.uint8), vpal["acc"], material="bone" if vpal["detail"] == "skull_chest" else "iron", seed=seed + 21, outline_px=2))

    b_1x = P.downsample_clean_1x(b_hi, (MNT_W, MNT_H))
    f_1x = P.downsample_clean_1x(f_hi, (MNT_W, MNT_H))
    if damaged:
        b_1x = P.carve_wing_injury_damage(b_1x, undead=True, airborne=airborne, seed=seed + 41)
        f_1x = P.carve_wing_injury_damage(f_1x, undead=True, airborne=airborne, seed=seed + 43)
    return b_1x, f_1x


def build_p4_34_bardings(staged_dir: Path) -> dict:
    entries: List[dict] = []
    samples: Dict[str, dict] = {}
    o_pt = (MNT_OX, MNT_OY)

    for bi, bspec in enumerate(BARDING_P434_SPECS):
        aid = bspec["id"]
        fam = bspec["family"]
        for vi, vpal in enumerate(bspec["variants"]):
            vtag = vpal["tag"]
            seed_b = 8100 + bi * 100

            b_fold, f_fold = _paint_barding_pair(bspec, vpal, False, False, seed_b)
            b_fdmg, f_fdmg = _paint_barding_pair(bspec, vpal, False, True, seed_b)
            b_air, f_air = _paint_barding_pair(bspec, vpal, True, False, seed_b)
            b_admg, f_admg = _paint_barding_pair(bspec, vpal, True, True, seed_b)

            stems = [f"{aid}_{fam}{vtag}"]
            if bspec["emit_base"]:
                stems.append(f"{aid}{vtag}")
            for stem in stems:
                entries.extend([
                    P.trim_sprite_to_entry(b_fold.copy(), o_pt, f"pale_marmor_back_{stem}"),
                    P.trim_sprite_to_entry(f_fold.copy(), o_pt, f"pale_marmor_front_{stem}"),
                    P.trim_sprite_to_entry(b_fdmg.copy(), o_pt, f"pale_marmor_back_{stem}_damaged"),
                    P.trim_sprite_to_entry(f_fdmg.copy(), o_pt, f"pale_marmor_front_{stem}_damaged"),
                    P.trim_sprite_to_entry(b_air.copy(), o_pt, f"pale_marmor_back_{stem}_air"),
                    P.trim_sprite_to_entry(f_air.copy(), o_pt, f"pale_marmor_front_{stem}_air"),
                    P.trim_sprite_to_entry(b_admg.copy(), o_pt, f"pale_marmor_back_{stem}_damaged_air"),
                    P.trim_sprite_to_entry(f_admg.copy(), o_pt, f"pale_marmor_front_{stem}_damaged_air"),
                ])

            # 12 (3x4) 70x70 icons for the 3 new bardings (skip overwriting P3's wyvern_hide_saddle icon)
            if bspec["emit_base"]:
                ic70 = P.render_icon_70x70_from_bust(P.alpha_over(b_fold, f_fold), badge_kind="none")
                ic_dir = staged_dir / "gfx/ui/items/mounts/armor"
                ic_dir.mkdir(parents=True, exist_ok=True)
                ic70.save(ic_dir / f"pale_marmor_{aid}{vtag}.png", optimize=True)
                ic70.save(ic_dir / f"pale_marmor_{aid}{vtag}_70x70.png", optimize=True)

            # Camp barding preview PNGs (172x148 aligned at (80, 74))
            prev_dir = staged_dir / "gfx/ui/mounts/preview"
            prev_dir.mkdir(parents=True, exist_ok=True)
            for side, suf, arr_l in [
                ("back", "", b_fold), ("front", "", f_fold),
                ("back", "_damaged", b_fdmg), ("front", "_damaged", f_fdmg),
                ("back", "_air", b_air), ("front", "_air", f_air),
                ("back", "_damaged_air", b_admg), ("front", "_damaged_air", f_admg),
            ]:
                cim = _crop_camp_cell(arr_l)
                if vi == 0:
                    cim.save(prev_dir / f"{aid}_{fam}_{side}{suf}.png", optimize=True)
                cim.save(prev_dir / f"{aid}_{fam}_{side}{suf}_v{vi}.png", optimize=True)

            samples[f"{aid}_{fam}_v{vi}"] = {
                "b_fold": b_fold, "f_fold": f_fold,
                "b_air": b_air, "f_air": f_air,
                "b_admg": b_admg, "f_admg": f_admg,
            }

    pack_info = P.pack_brush_v17(
        entries,
        staged_dir / "brushes/pale_marmor_bats_endgame.brush",
        staged_dir / "gfx/pale_marmor_bats_endgame.png",
        "gfx/pale_marmor_bats_endgame.png",
        category_byte=1,
    )
    return {"brush_info": pack_info, "samples": samples}


# ---------------------------------------------------------------------------
# 6. 2 Goblin Riders (`goblin_bat_rider` 4 Wind-Masks & `goblin_sky_hunter` 4 Trims)
# ---------------------------------------------------------------------------

def _paint_goblin_wind_mask(vi: int, seed: int) -> np.ndarray:
    """
    Paint 4 distinct Goblin Bat-Rider wind-masks (§8.1.4 F) aligned to `bust_goblin_01_head_01`
    (`xy=[-42..+40, -25..+39]` -> lower face & nose sit in X=[-22..+12], Y=[-12..+10]):
      v0: black bat-leather wind-mask; v1: carved bone-jaw mask; v2: moss-cloth wrap; v3: red cloth-strip mask.
    """
    W, H = GOB_W * SS, GOB_H * SS
    canvas = np.zeros((H, W, 4), dtype=np.uint8)
    mm = Image.new("L", (W, H), 0)
    md = ImageDraw.Draw(mm)

    # Lower-face wind wrap covering goblin mouth/nose below eyes (eyes at Y~+11..+16 stay 100% visible!)
    md.polygon(_poly([(-22, 9), (12, 8), (16, -4), (-2, -13), (-19, -9)], GOB_OX, GOB_OY), fill=255)
    # Tie tail streaming right-back
    P.draw_tapered_limb(md, _poly([(13, 4), (24, 2), (29, -4)], GOB_OX, GOB_OY), [2.4 * SS, 2.0 * SS, 1.2 * SS])

    specs = [
        ((40, 38, 42),   "hide"),  # v0: black leather mask
        ((196, 184, 154),"bone"),  # v1: bone-plate mask
        ((72, 92, 58),   "hide"),  # v2: moss-cloth mask
        ((146, 42, 36),  "hide"),  # v3: red cloth-strip mask
    ]
    rgb_m, mat_m = specs[vi]
    if vi == 1:
        # Carved fang slits on bone-plate mask
        for fx in (-14, -7, 0):
            md.line(_poly([(fx, 5), (fx, -6)], GOB_OX, GOB_OY), fill=110, width=SS)
    canvas = P.alpha_over(canvas, P.shade_gouache_p434(np.asarray(mm, dtype=np.uint8), rgb_m, material=mat_m, seed=seed + 5, outline_px=2))
    return P.downsample_clean_1x(canvas, (GOB_W, GOB_H))


def _paint_goblin_sky_hunter_trim(vi: int, seed: int) -> np.ndarray:
    """
    Paint 4 distinct Goblin Sky-Hunter adornments (§8.1.4 F) aligned to `bust_goblin_01_body` (`[-33..+35, -46..+20]`):
      v0: cave-rat pelt shoulder mantle; v1: bat-ear leather hood collar; v2: bone-spike pauldron; v3: diagonal net-pouch + bronze bells.
    """
    W, H = GOB_W * SS, GOB_H * SS
    canvas = np.zeros((H, W, 4), dtype=np.uint8)
    tm = Image.new("L", (W, H), 0)
    td = ImageDraw.Draw(tm)

    if vi == 0:  # Rat-fur shoulder mantle
        td.polygon(_poly([(-26, 8), (28, 10), (34, -8), (-24, -6)], GOB_OX, GOB_OY), fill=255)
        canvas = P.alpha_over(canvas, P.shade_gouache_p434(np.asarray(tm, dtype=np.uint8), (94, 82, 70), material="fur", seed=seed + 3, outline_px=2))
    elif vi == 1:  # Bat-ear leather hood-trim & collar
        td.polygon(_poly([(-20, 34), (-28, 49), (-14, 38)], GOB_OX, GOB_OY), fill=255)
        td.polygon(_poly([(8, 34), (18, 49), (16, 36)], GOB_OX, GOB_OY), fill=255)
        P.draw_tapered_limb(td, _poly([(-22, 6), (-2, 1), (22, 7)], GOB_OX, GOB_OY), [3.0 * SS, 3.4 * SS, 3.0 * SS])
        canvas = P.alpha_over(canvas, P.shade_gouache_p434(np.asarray(tm, dtype=np.uint8), (74, 54, 46), material="hide", seed=seed + 7, outline_px=2))
    elif vi == 2:  # Spiked bone-splint shoulder guard
        td.polygon(_poly([(4, 12), (31, 13), (34, -6), (8, -7)], GOB_OX, GOB_OY), fill=255)
        for sx, sy in [(11, 12), (19, 13), (27, 12)]:
            td.polygon(_poly([(sx - 2.5, sy), (sx + 1, sy + 9), (sx + 3, sy)], GOB_OX, GOB_OY), fill=255)
        canvas = P.alpha_over(canvas, P.shade_gouache_p434(np.asarray(tm, dtype=np.uint8), (194, 182, 152), material="bone", seed=seed + 11, outline_px=2))
    else:  # Diagonal coiled net-pouch sling + twin bronze alarm bells!
        P.draw_tapered_limb(td, _poly([(-24, 9), (-2, -8), (20, -24)], GOB_OX, GOB_OY), [3.2 * SS, 3.6 * SS, 3.4 * SS])
        td.ellipse([_w2p(10, -12, GOB_OX, GOB_OY)[0], _w2p(10, -12, GOB_OX, GOB_OY)[1], _w2p(28, -28, GOB_OX, GOB_OY)[0], _w2p(28, -28, GOB_OX, GOB_OY)[1]], fill=255)
        canvas = P.alpha_over(canvas, P.shade_gouache_p434(np.asarray(tm, dtype=np.uint8), (108, 92, 66), material="hide", seed=seed + 15, outline_px=2))
        bm = Image.new("L", (W, H), 0)
        bd = ImageDraw.Draw(bm)
        for bx, by in [(-8, -4), (2, -12)]:
            px, py = _w2p(bx, by, GOB_OX, GOB_OY)
            bd.ellipse([px - 2.6 * SS, py - 2.6 * SS, px + 2.6 * SS, py + 2.6 * SS], fill=255)
        canvas = P.alpha_over(canvas, P.shade_gouache_p434(np.asarray(bm, dtype=np.uint8), (186, 138, 66), material="iron", seed=seed + 19, outline_px=1))

    return P.downsample_clean_1x(canvas, (GOB_W, GOB_H))


def build_p4_34_goblins(staged_dir: Path) -> dict:
    entries: List[dict] = []
    samples: Dict[str, np.ndarray] = {}
    o_pt = (GOB_OX, GOB_OY)

    for vi in range(4):
        idx = f"0{vi + 1}"
        mask_1x = _paint_goblin_wind_mask(vi, seed=8600 + vi * 15)
        trim_1x = _paint_goblin_sky_hunter_trim(vi, seed=8700 + vi * 15)
        entries.extend([
            P.trim_sprite_to_entry(mask_1x, o_pt, f"bust_goblin_bat_rider_mask_{idx}"),
            P.trim_sprite_to_entry(mask_1x.copy(), o_pt, f"bust_goblin_bat_rider_trim_{idx}"),
            P.trim_sprite_to_entry(trim_1x, o_pt, f"bust_goblin_sky_hunter_trim_{idx}"),
        ])
        samples[f"bat_rider_mask_{idx}"] = mask_1x
        samples[f"sky_hunter_trim_{idx}"] = trim_1x

    pack_info = P.pack_brush_v17(
        entries,
        staged_dir / "brushes/pale_goblin_flight.brush",
        staged_dir / "gfx/pale_goblin_flight.png",
        "gfx/pale_goblin_flight.png",
        category_byte=1,
    )
    return {"brush_info": pack_info, "samples": samples}
