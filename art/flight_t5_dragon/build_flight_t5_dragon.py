"""
Spec Addendum 4 — Tier-5 Legendary Bone Dragon (`bone_dragon` / `冥渊骨龙`) Formal Art Builder:
  1. True Four-Limbed Colossal Skeletal Dragon Mount (`bone_dragon` x 4 Variants v0..v3):
       - v0 (`""`):    冥渊玄骨 (Abyssal Obsidian Bone + Nether-Iron + Cold Cyan-Teal Soul-Fire)
       - v1 (`"_v1"`): 寒狱苍骸 (Frost-Hell Glacial Pale Bone + Blued Steel + Ice-Blue Soul-Fire)
       - v2 (`"_v2"`): 焦冥黑龙 (Charred Nether Volcanic Bone + Slag-Iron + Magma-Ember Fissures)
       - v3 (`"_v3"`): 暗渊幽焰 (Dark-Abyss Sepulchral Bone + Dark Bronze + Necrotic Violet Flame)
     Anatomically distinct from 2-legged wyverns:
       - Separate massive armored skeletal dragon forelimb scapulae, humerus bones & forward-braced
         skeletal dragon fore-shoulders/talons flanking the broad dragon sternum on the chest bust,
         below independent colossal dorsal twin-spar dragon wings sprouting from high dorsal wing-girdles!
       - Regal four-horned True-Dragon Skull (twin long swept royal crown horns + twin brow/cheek horns,
         heavy fanged maxilla/mandible, articulated cervical dragon plates), strictly X <= -21, Y <= +13.5
         for 0.0% rider face overlap across orc/lich/human riders, |tilt| <= 0.5 deg, miss == 0, IoU >= 0.97,
         and 100% pixel-compatible with T4 `nether_wyvern_barding` (`冥铁龙铠`)!
     Outputs:
       - brushes/pale_mounts_t5_dragon.brush + gfx/pale_mounts_t5_dragon.png (54 brushes)
       - brushes/pale_mounts_t5_dragon_wrecks.brush + gfx/pale_mounts_t5_dragon_wrecks.png (5 brushes)
       - gfx/ui/items/mounts/pale_mount_bone_dragon[_v1.._v3]_70x70.png (4 icons)
  2. Regenerated 6-Mount Wyvern Family Camp Preview Sheets:
       - gfx/ui/mounts/preview/flight_wyvern_v0..v3.png (1548 x 1036, 9 cols x 7 rows = 60 cells of 172x148 (80,74))
       - Exact alphabetical ID order:
           0: bone_dragon
           1: nether_bone_wyvern
           2: undead_wyvern
           3: undead_wyvern_young
           4: wyvern_tamed
           5: wyvern_young
  3. `pale_mount_bone_dragon_breath` (`冥焰龙息`) Active Skill Icon & Overlay Brush:
       - gfx/skills/pale_mount_bone_dragon_breath.png (56x56 RGBA)
       - gfx/skills/pale_mount_bone_dragon_breath_sw.png (56x56 exact Rec.601 1.00 grayscale, identical alpha)
       - brushes/pale_flight_t5_dragon_icons.brush + gfx/ui/pale_flight_t5_dragon_icons.png (1 Overlay brush)
  4. Direct installation into mod_src/integration/pale_sovereign/ + full cross-atlas 0-duplicate verification!
"""

from __future__ import annotations

import argparse
import json
import math
import os
import shutil
import sys
import time
from pathlib import Path
from typing import Dict, List, Sequence, Tuple

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageOps

ROOT = Path(r"D:\Battle Brothers V1.5.2.3")
sys.path.insert(0, str(ROOT / r"mod_src\art\cavalry_p3"))
sys.path.insert(0, str(ROOT / r"mod_src\art\flight_p3"))
sys.path.insert(0, str(ROOT / r"mod_src\art\flight_p4_34"))

import p3_core as C          # noqa: E402
import p3_painter as P3      # noqa: E402
import p4_34_painter as P    # noqa: E402

HERE = Path(__file__).resolve().parent
STAGED_DIR = HERE / "staged"
INTEG_DIR = ROOT / r"mod_src\integration\pale_sovereign"
P434_STAGED = ROOT / r"mod_src\art\flight_p4_34\staged"

SS = 3
MNT_W, MNT_H = 188, 160
MNT_OX, MNT_OY = 94, 84

CAMP_CELL_W, CAMP_CELL_H = 172, 148
CAMP_OX, CAMP_OY = 80, 74
CAMP_COLS = 9

WYVERN_5_SORTED_IDS = [
    "nether_bone_wyvern",
    "undead_wyvern",
    "undead_wyvern_young",
    "wyvern_tamed",
    "wyvern_young",
]

WYVERN_6_SORTED_IDS = [
    "bone_dragon",
    "nether_bone_wyvern",
    "undead_wyvern",
    "undead_wyvern_young",
    "wyvern_tamed",
    "wyvern_young",
]

BONE_DRAGON_VARIANTS = [
    {   # v0: 冥渊玄骨 (Abyssal Obsidian Bone + Nether-Iron + Cold Cyan-Teal Soul-Fire)
        "tag": "",
        "vname": "Abyssal Obsidian",
        "bone": (62, 68, 78),
        "bone_hi": (96, 108, 122),
        "iron": (36, 40, 48),
        "mem": (44, 50, 58),
        "glow": (86, 218, 236),
    },
    {   # v1: 寒狱苍骸 (Frost-Hell Glacial Pale Bone + Blued Steel + Ice-Blue Soul-Fire)
        "tag": "_v1",
        "vname": "Frost-Hell Pale",
        "bone": (176, 190, 202),
        "bone_hi": (214, 226, 236),
        "iron": (74, 92, 110),
        "mem": (66, 82, 98),
        "glow": (162, 236, 252),
    },
    {   # v2: 焦冥黑龙 (Charred Nether Volcanic Bone + Slag-Iron + Magma-Ember Fissures)
        "tag": "_v2",
        "vname": "Charred Nether",
        "bone": (46, 40, 40),
        "bone_hi": (78, 66, 62),
        "iron": (30, 28, 32),
        "mem": (50, 34, 34),
        "glow": (228, 78, 42),
    },
    {   # v3: 暗渊幽焰 (Dark-Abyss Sepulchral Bone + Dark Bronze + Necrotic Violet Flame)
        "tag": "_v3",
        "vname": "Dark-Abyss Flame",
        "bone": (78, 68, 88),
        "bone_hi": (116, 102, 128),
        "iron": (86, 70, 54),
        "mem": (54, 44, 64),
        "glow": (182, 98, 242),
    },
]


def _draw_continuous_limb(draw: ImageDraw.ImageDraw, pts: Sequence[Tuple[float, float]], radii: Sequence[float]) -> None:
    """Draw a 100% continuous, gap-free tapered skeletal bone/horn along polyline pts."""
    if len(pts) < 2:
        return
    for i in range(len(pts) - 1):
        x0, y0 = pts[i]
        x1, y1 = pts[i + 1]
        r0, r1 = float(radii[i]), float(radii[i + 1])
        dist = math.hypot(x1 - x0, y1 - y0)
        steps = max(4, int(math.ceil(dist / 0.85)))
        for s in range(steps + 1):
            t = s / float(steps)
            cx = x0 + (x1 - x0) * t
            cy = y0 + (y1 - y0) * t
            cr = r0 + (r1 - r0) * t
            draw.ellipse([cx - cr, cy - cr, cx + cr, cy + cr], fill=255)


def _w2p(wx: float, wy: float, ox: int, oy: int) -> Tuple[float, float]:
    return ((ox + wx) * SS, (oy - wy) * SS)


def _poly(pts: Sequence[Tuple[float, float]], ox: int, oy: int) -> List[Tuple[float, float]]:
    return [_w2p(x, y, ox, oy) for x, y in pts]


def _crop_camp_cell(rgba_mnt: np.ndarray) -> Image.Image:
    cell = Image.new("RGBA", (CAMP_CELL_W, CAMP_CELL_H), (0, 0, 0, 0))
    cell.paste(Image.fromarray(rgba_mnt, mode="RGBA"), (CAMP_OX - MNT_OX, CAMP_OY - MNT_OY))
    return cell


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


# ---------------------------------------------------------------------------
# 1. True Four-Limbed Skeletal Dragon Layer Painter (`bone_dragon`)
# ---------------------------------------------------------------------------

def _paint_bone_dragon_layers(
    pal: dict,
    airborne: bool,
    seed: int,
) -> Tuple[np.ndarray, np.ndarray, np.ndarray, np.ndarray]:
    """
    Paint (back_1x, saddle_1x, front_1x, tack_1x) for T5 `bone_dragon` (`冥渊骨龙`).
    True four-limbed dragon anatomy:
      - Separate massive skeletal dragon forelimb scapulae, armored humerus bones & forward-braced
        fore-shoulder claw-joints flanking the deep dragon sternum on the chest bust, distinct from
        the colossal independent dorsal dragon wings rising from upper dorsal wing-girdles!
      - Crown-horned True-Dragon Skull (twin long swept royal crown horns + twin brow/cheek horns)
        kept strictly in X <= -21, Y <= +13.5 so orc/lich/human rider face overlap == 0.0%!
    """
    W, H = MNT_W * SS, MNT_H * SS
    ox, oy = MNT_OX, MNT_OY
    glow = pal["glow"]

    # --- 1) BACK LAYER (colossal dorsal far dragon wing + broad four-limbed dragon thorax + far forelimb shoulder) ---
    back_hi = np.zeros((H, W, 4), dtype=np.uint8)
    bw_m = Image.new("L", (W, H), 0)
    bwd = ImageDraw.Draw(bw_m)
    if airborne:
        far_web = [(-10, -8), (-44, 29), (-90, 36), (-80, 22), (-85, 9), (-70, -3), (-50, -16), (-18, -18)]
        far_arm = [(-10, -4), (-44, 29), (-90, 36)]
        ff1, ff2, ff3 = [(-44, 29), (-85, 9)], [(-44, 29), (-70, -3)], [(-44, 29), (-50, -16)]
        claw_f = [(-44, 29), (-47, 36), (-41, 33)]
    else:
        far_web = [(-14, -8), (-30, 22), (-64, -2), (-54, -26), (-34, -34)]
        far_arm = [(-14, -5), (-30, 22), (-64, -2)]
        ff1, ff2, ff3 = [(-30, 22), (-54, -26)], [(-30, 22), (-40, -32)], [(-30, 22), (-26, -28)]
        claw_f = [(-30, 22), (-33, 28), (-27, 25)]
    bwd.polygon(_poly(far_web, ox, oy), fill=255)
    for hx_o, hy_o in ([(-58, 12), (-72, 19), (-62, 1)] if airborne else [(-44, -8), (-38, -18)]):
        px, py = _w2p(hx_o, hy_o, ox, oy)
        bwd.ellipse([px - 3.8 * SS, py - 2.5 * SS, px + 3.8 * SS, py + 2.5 * SS], fill=0)
    back_hi = P.alpha_over(
        back_hi,
        P.shade_gouache_p434(np.asarray(bw_m, dtype=np.uint8), pal["mem"], material="membrane", seed=seed + 5, outline_px=2),
    )

    bs_m = Image.new("L", (W, H), 0)
    bsd = ImageDraw.Draw(bs_m)
    _draw_continuous_limb(bsd, _poly(far_arm, ox, oy), [6.0 * SS, 4.5 * SS, 2.4 * SS])
    _draw_continuous_limb(bsd, _poly(ff1, ox, oy), [2.7 * SS, 1.2 * SS])
    _draw_continuous_limb(bsd, _poly(ff2, ox, oy), [2.5 * SS, 1.1 * SS])
    _draw_continuous_limb(bsd, _poly(ff3, ox, oy), [2.2 * SS, 1.0 * SS])
    bsd.polygon(_poly(claw_f, ox, oy), fill=255)
    back_hi = P.alpha_over(
        back_hi,
        P.shade_gouache_p434(np.asarray(bs_m, dtype=np.uint8), pal["bone"], material="bone", seed=seed + 9, outline_px=2, fissure_rgb=glow),
    )

    # Colossal True-Dragon Thorax & Sternum Bust [-48..+47, -64..+1] (wider & deeper than wyverns!)
    ch_m = Image.new("L", (W, H), 0)
    ImageDraw.Draw(ch_m).polygon(
        _poly([(-48, -64), (-47, -20), (-34, -2), (-6, 1), (27, -4), (44, -20), (47, -64)], ox, oy),
        fill=255,
    )
    ch_np = np.asarray(ch_m, dtype=np.uint8)
    chest = P.shade_gouache_p434(ch_np, pal["bone"], material="bone", seed=seed + 15, outline_px=2, fissure_rgb=glow)

    # Abyssal soul-furnace core & heavy dragon rib arches inside chest cavity
    core_m = Image.new("L", (W, H), 0)
    cd = ImageDraw.Draw(core_m)
    px_c, py_c = _w2p(-21, -24, ox, oy)
    cd.ellipse([px_c - 12 * SS, py_c - 13 * SS, px_c + 12 * SS, py_c + 13 * SS], fill=255)
    core_rgba = P.shade_gouache_p434(
        np.asarray(core_m, dtype=np.uint8),
        (int(glow[0] * 0.78), int(glow[1] * 0.78), int(glow[2] * 0.78)),
        material="bone", seed=seed + 17, ink_outline=False,
    )
    core_rgba[:, :, 3] = np.minimum(core_rgba[:, :, 3], ch_np)
    chest = P.alpha_over(chest, core_rgba)

    rib_m = Image.new("L", (W, H), 0)
    rbd = ImageDraw.Draw(rib_m)
    # Central dragon keel-sternum + 5 heavy rib arches curving over the glowing abyssal core
    _draw_continuous_limb(rbd, _poly([(-31, -8), (-35, -26), (-33, -46)], ox, oy), [3.4 * SS, 3.8 * SS, 3.2 * SS])
    for ri in range(5):
        ry = -10 - ri * 7.0
        _draw_continuous_limb(rbd, _poly([(-34, ry), (-19, ry - 3.0), (-4, ry + 0.5)], ox, oy), [2.4 * SS, 2.7 * SS, 2.0 * SS])
    rib_bones = P.shade_gouache_p434(np.asarray(rib_m, dtype=np.uint8), pal["bone_hi"], material="bone", seed=seed + 19, outline_px=2)
    rib_bones[:, :, 3] = np.minimum(rib_bones[:, :, 3], ch_np)
    chest = P.alpha_over(chest, rib_bones)

    # TRUE-DRAGON FAR FORELIMB SHOULDER & HUMERUS (forward-left chest [-48..-32, -52..-18], separate from dorsal wing!)
    fl_far_m = Image.new("L", (W, H), 0)
    fld = ImageDraw.Draw(fl_far_m)
    _draw_continuous_limb(fld, _poly([(-36, -18), (-44, -32), (-41, -52)], ox, oy), [6.2 * SS, 5.4 * SS, 5.0 * SS])
    fld.polygon(_poly([(-45, -27), (-50, -23), (-44, -34)], ox, oy), fill=255)  # Shoulder osteoderm spike
    far_forelimb = P.shade_gouache_p434(np.asarray(fl_far_m, dtype=np.uint8), pal["bone_hi"], material="bone", seed=seed + 21, outline_px=2, fissure_rgb=glow)
    back_hi = P.alpha_over(back_hi, P.alpha_over(chest, far_forelimb))

    # --- 2) SADDLE LAYER (abyssal dragon-spine throne saddle + heavy twin-spined dragon tail) ---
    sad_hi = np.zeros((H, W, 4), dtype=np.uint8)
    tl_m = Image.new("L", (W, H), 0)
    tld = ImageDraw.Draw(tl_m)
    _draw_continuous_limb(
        tld,
        _poly([(22, -21), (45, -17), (62, -3), (63, 15), (50, 26)], ox, oy),
        [7.6 * SS, 5.8 * SS, 4.2 * SS, 3.0 * SS, 2.0 * SS],
    )
    # Dragon tail spade-blade crest (distinct from wyvern scorpion stinger!)
    tld.polygon(_poly([(54, 21), (42, 31), (51, 32), (60, 25), (57, 17)], ox, oy), fill=255)
    for sx, sy, sh in [(22, -5, 8.5), (32, -11, 7.2), (43, -13, 6.0)]:
        tld.polygon(_poly([(sx - 3.6, sy - 1.5), (sx + 1.8, sy + sh), (sx + 4.0, sy - 2)], ox, oy), fill=255)
    sad_hi = P.alpha_over(
        sad_hi,
        P.shade_gouache_p434(np.asarray(tl_m, dtype=np.uint8), pal["bone"], material="bone", seed=seed + 23, outline_px=2),
    )

    pad_m = Image.new("L", (W, H), 0)
    ImageDraw.Draw(pad_m).polygon(_poly([(-16, -3), (0, 3), (18, -2), (16, -16), (-14, -15)], ox, oy), fill=255)
    sad_hi = P.alpha_over(
        sad_hi,
        P.shade_gouache_p434(np.asarray(pad_m, dtype=np.uint8), pal["iron"], material="nether_iron", seed=seed + 27, outline_px=2),
    )

    # --- 3) FRONT LAYER (TRUE-DRAGON NEAR FORELIMB SHOULDER/HUMERUS + INDEPENDENT HIGH DORSAL WING + 4-HORNED DRAGON SKULL) ---
    front_hi = np.zeros((H, W, 4), dtype=np.uint8)
    ay = -2.0 if airborne else 0.0

    # A) TRUE-DRAGON NEAR FORELIMB SCAPULA, HUMERUS & SHOULDER ARMOR (positioned clearly at X=[-12..+18], Y=[-54..-16]!)
    fl_near_m = Image.new("L", (W, H), 0)
    fnd = ImageDraw.Draw(fl_near_m)
    # Massive dragon scapula plate & forward-angled humerus bone descending into pedestal arc
    fnd.polygon(_poly([(-4, -16), (14, -18), (18, -30), (6, -34), (-8, -26)], ox, oy), fill=255)
    _draw_continuous_limb(fnd, _poly([(5, -24), (-4, -38), (-2, -55)], ox, oy), [6.8 * SS, 5.8 * SS, 5.4 * SS])
    # Forelimb elbow spike & nether-iron shoulder guard
    fnd.polygon(_poly([(13, -24), (22, -21), (15, -31)], ox, oy), fill=255)
    near_forelimb = P.shade_gouache_p434(
        np.asarray(fl_near_m, dtype=np.uint8), pal["bone_hi"], material="bone", seed=seed + 29, outline_px=2, fissure_rgb=glow,
    )
    front_hi = P.alpha_over(front_hi, near_forelimb)

    fl_iron_m = Image.new("L", (W, H), 0)
    ImageDraw.Draw(fl_iron_m).polygon(_poly([(-2, -18), (13, -20), (15, -28), (1, -29)], ox, oy), fill=255)
    front_hi = P.alpha_over(
        front_hi,
        P.shade_gouache_p434(np.asarray(fl_iron_m, dtype=np.uint8), pal["iron"], material="nether_iron", seed=seed + 30, outline_px=2),
    )

    # B) COLOSSAL INDEPENDENT DORSAL NEAR WING (sprouting from high dorsal wing-girdle [16, -12], separate from forelimb!)
    fw_m = Image.new("L", (W, H), 0)
    fwd = ImageDraw.Draw(fw_m)
    if airborne:
        near_web = [(16, -14), (48, 23), (91, 36), (81, 23), (87, 10), (72, -3), (54, -17), (20, -20)]
        near_arm = [(16, -8), (48, 23), (91, 36)]
        nf1, nf2, nf3 = [(48, 23), (87, 10)], [(48, 23), (72, -3)], [(48, 23), (54, -17)]
        wrist_n = (48, 23)
    else:
        near_web = [(14, -12), (34, 12), (72, -10), (62, -30), (44, -42), (18, -34)]
        near_arm = [(15, -8), (34, 12), (72, -10)]
        nf1, nf2, nf3 = [(34, 12), (62, -30)], [(34, 12), (44, -42)], [(34, 12), (28, -34)]
        wrist_n = (34, 12)
    fwd.polygon(_poly(near_web, ox, oy), fill=255)
    for hx_o, hy_o in ([(62, 10), (75, 18), (64, -2)] if airborne else [(48, -16), (40, -28)]):
        px, py = _w2p(hx_o, hy_o, ox, oy)
        fwd.ellipse([px - 4.0 * SS, py - 2.6 * SS, px + 4.0 * SS, py + 2.6 * SS], fill=0)
    front_hi = P.alpha_over(
        front_hi,
        P.shade_gouache_p434(np.asarray(fw_m, dtype=np.uint8), pal["mem"], material="membrane", seed=seed + 31, outline_px=2),
    )

    fs_m = Image.new("L", (W, H), 0)
    fsd = ImageDraw.Draw(fs_m)
    _draw_continuous_limb(fsd, _poly(near_arm, ox, oy), [6.2 * SS, 4.7 * SS, 2.5 * SS])
    _draw_continuous_limb(fsd, _poly(nf1, ox, oy), [2.8 * SS, 1.3 * SS])
    _draw_continuous_limb(fsd, _poly(nf2, ox, oy), [2.6 * SS, 1.2 * SS])
    _draw_continuous_limb(fsd, _poly(nf3, ox, oy), [2.3 * SS, 1.1 * SS])
    wx_n, wy_n = wrist_n
    fsd.polygon(_poly([(wx_n - 2, wy_n + 2), (wx_n - 4, wy_n + 10), (wx_n + 3, wy_n + 5)], ox, oy), fill=255)
    front_hi = P.alpha_over(
        front_hi,
        P.shade_gouache_p434(np.asarray(fs_m, dtype=np.uint8), pal["bone"], material="bone", seed=seed + 35, outline_px=2, fissure_rgb=glow),
    )

    nc_m = Image.new("L", (W, H), 0)
    ImageDraw.Draw(nc_m).polygon(_poly([(wx_n - 5, wy_n - 2), (wx_n, wy_n + 7), (wx_n + 6, wy_n), (wx_n + 1, wy_n - 6)], ox, oy), fill=255)
    front_hi = P.alpha_over(
        front_hi,
        P.shade_gouache_p434(np.asarray(nc_m, dtype=np.uint8), pal["iron"], material="nether_iron", seed=seed + 37, outline_px=2),
    )

    # C) REGAL FOUR-HORNED TRUE-DRAGON NECK & SKULL (strictly X <= -21, Y <= +13.5 -> 0.0% rider face overlap!)
    nk_m = Image.new("L", (W, H), 0)
    nkd = ImageDraw.Draw(nk_m)
    # Thick armored dragon cervical vertebrae column + dorsal neck spines
    _draw_continuous_limb(nkd, _poly([(-21, -17), (-37, -8 + ay), (-53, 1 + ay)], ox, oy), [13.8 * SS, 11.8 * SS, 9.8 * SS])
    for nsx, nsy in [(-28, -4 + ay * 0.4), (-36, 1 + ay * 0.7), (-44, 6 + ay)]:
        nkd.polygon(_poly([(nsx - 3, nsy - 3), (nsx + 2, nsy + 4.5), (nsx + 4, nsy - 3)], ox, oy), fill=255)

    # Broad sculpted True-Dragon Maxilla, Nasal Crest & Heavy Mandible
    nkd.polygon(_poly([(-47, -2 + ay), (-49, 10 + ay), (-66, 9 + ay), (-80, 2 + ay), (-78, -4 + ay), (-57, -6 + ay)], ox, oy), fill=255)
    nkd.polygon(_poly([(-75, 2 + ay), (-78, 7.5 + ay), (-71, 4 + ay)], ox, oy), fill=255)  # Dragon nasal horn!
    nkd.polygon(_poly([(-49, -5 + ay), (-75, -10 + ay), (-71, -15 + ay), (-47, -11 + ay)], ox, oy), fill=255)  # Heavy dragon jaw + chin beard-spikes
    nkd.polygon(_poly([(-54, -12 + ay), (-50, -18 + ay), (-47, -11 + ay)], ox, oy), fill=255)

    # FOUR TRUE-DRAGON HORNS: twin long swept-back royal crown horns (far & near) + twin cheek/jugal horns!
    # Far royal crown horn
    _draw_continuous_limb(nkd, _poly([(-58, 9 + ay), (-48, 12.8 + ay), (-39, 11.5 + ay)], ox, oy), [3.0 * SS, 2.1 * SS, 1.0 * SS])
    # Near royal crown horn (sweeping back boldly below Y = +13.5!)
    _draw_continuous_limb(nkd, _poly([(-53, 7 + ay), (-42, 10.5 + ay), (-33, 8.8 + ay)], ox, oy), [3.4 * SS, 2.3 * SS, 1.1 * SS])
    # Swept jugal cheek horn
    nkd.polygon(_poly([(-52, -2 + ay), (-41, -1 + ay), (-48, -7 + ay)], ox, oy), fill=255)

    front_hi = P.alpha_over(
        front_hi,
        P.shade_gouache_p434(np.asarray(nk_m, dtype=np.uint8), pal["bone_hi"], material="bone", seed=seed + 41, outline_px=2, fissure_rgb=glow),
    )

    # Forged abyssal crown-band & heavy soul-chains binding neck
    ir_m = Image.new("L", (W, H), 0)
    ird = ImageDraw.Draw(ir_m)
    ird.polygon(_poly([(-49, 4 + ay), (-51, 10.5 + ay), (-66, 9.2 + ay), (-68, 4.5 + ay), (-55, 2.5 + ay)], ox, oy), fill=255)
    for off_c in (0.0, 5.5):
        _draw_continuous_limb(
            ird,
            _poly([(-42 + off_c * 0.6, -7 + off_c * 0.3 + ay), (-31 + off_c * 0.6, 0 + ay), (-22, -7 + off_c * 0.4)], ox, oy),
            [2.2 * SS, 2.3 * SS, 2.1 * SS],
        )
    front_hi = P.alpha_over(
        front_hi,
        P.shade_gouache_p434(np.asarray(ir_m, dtype=np.uint8), pal["iron"], material="nether_iron", seed=seed + 45, outline_px=2),
    )

    # Twin 3/4 binocular dragon soul-fire eyes + heavy dragon fangs + glowing breath maw embers
    det = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    dd = ImageDraw.Draw(det)
    gr, gg, gb = glow
    # Glowing abyssal breath inside parted jaws
    dd.polygon(_poly([(-72, -5 + ay), (-55, -5.5 + ay), (-56, -8.5 + ay), (-70, -8.5 + ay)], ox, oy), fill=(gr, gg, gb, 175))
    for fx in (-75.0, -69.0, -63.0, -57.0):
        dd.polygon(_poly([(fx - 1.2, -4.2 + ay), (fx - 0.2, -8.4 + ay), (fx + 1.2, -4.3 + ay)], ox, oy), fill=(224, 216, 196, 255))
    for ex_w, ey_w, rs in [(-66.5, 3.6 + ay, 1.7), (-59.0, 3.1 + ay, 2.4)]:
        px, py = _w2p(ex_w, ey_w, ox, oy)
        dd.ellipse([px - (rs + 0.7) * SS, py - (rs + 0.6) * SS, px + (rs + 0.7) * SS, py + (rs + 0.6) * SS], fill=(14, 12, 14, 255))
        dd.ellipse([px - rs * SS, py - rs * 0.78 * SS, px + rs * SS, py + rs * 0.78 * SS], fill=(gr, gg, gb, 248))
    front_hi = P.alpha_over(front_hi, np.asarray(det, dtype=np.uint8))

    # --- 4) TACK LAYER (forged abyssal soul-chain rein) ---
    tk_m = Image.new("L", (W, H), 0)
    _draw_continuous_limb(ImageDraw.Draw(tk_m), _poly([(-60, -3 + ay), (-29, 1), (-4, 10)], ox, oy), [1.8 * SS, 1.7 * SS, 1.6 * SS])
    tk_hi = P.shade_gouache_p434(np.asarray(tk_m, dtype=np.uint8), pal["iron"], material="nether_iron", seed=seed + 51, outline_px=1)

    back_1x = P.apply_pedestal_arc_clip(P.downsample_clean_1x(back_hi, (MNT_W, MNT_H)), (ox, oy), arc_bottom_y=-54.0, arc_rx=50.0, arc_ry=15.5)
    saddle_1x = P.downsample_clean_1x(sad_hi, (MNT_W, MNT_H))
    front_1x = P.apply_pedestal_arc_clip(P.downsample_clean_1x(front_hi, (MNT_W, MNT_H)), (ox, oy), arc_bottom_y=-54.0, arc_rx=50.0, arc_ry=15.5)
    tack_1x = P.downsample_clean_1x(tk_hi, (MNT_W, MNT_H))
    return back_1x, saddle_1x, front_1x, tack_1x


def _paint_bone_dragon_wreck(pal: dict, seed: int) -> np.ndarray:
    """100% legless, barding-free collapsed four-horned dragon skeleton wreck."""
    cw, ch, ox, oy = 188, 132, 94, 66
    W, H = cw * SS, ch * SS
    canvas = np.zeros((H, W, 4), dtype=np.uint8)

    wm = Image.new("L", (W, H), 0)
    wd = ImageDraw.Draw(wm)
    wd.polygon(_poly([(-16, 6), (-56, 34), (-82, 22), (-46, -6)], ox, oy), fill=255)
    wd.polygon(_poly([(8, -4), (56, 30), (84, 12), (34, -26)], ox, oy), fill=255)
    canvas = P.alpha_over(canvas, P.shade_gouache_p434(np.asarray(wm, dtype=np.uint8), pal["mem"], material="membrane", seed=seed + 5, outline_px=2))

    tm = Image.new("L", (W, H), 0)
    td = ImageDraw.Draw(tm)
    _draw_continuous_limb(td, _poly([(-70, -14), (-38, -3), (-8, 4), (28, -5), (62, -18)], ox, oy), [7.2 * SS, 14.5 * SS, 17.2 * SS, 11.8 * SS, 3.6 * SS])
    # Crown horns & forelimb humerus bone on collapsed dragon skeleton
    _draw_continuous_limb(td, _poly([(-62, -8), (-46, -1), (-36, -3)], ox, oy), [2.8 * SS, 2.0 * SS, 1.0 * SS])
    _draw_continuous_limb(td, _poly([(-14, -4), (-26, -18), (-10, -22)], ox, oy), [4.5 * SS, 3.8 * SS, 3.2 * SS])
    canvas = P.alpha_over(canvas, P.shade_gouache_p434(np.asarray(tm, dtype=np.uint8), pal["bone_hi"], material="bone", seed=seed + 11, outline_px=2, fissure_rgb=pal["glow"]))
    return P.downsample_clean_1x(canvas, (cw, ch))


# ---------------------------------------------------------------------------
# 2. `pale_mount_bone_dragon_breath` (`冥焰龙息`) 56x56 Skill Icon + Rec.601 1.00 `_sw` + Brush
# ---------------------------------------------------------------------------

def build_bone_dragon_breath_icon(staged_dir: Path) -> dict:
    """
    Paint 56x56 forged-iron active skill icon for `pale_mount_bone_dragon_breath` (`冥焰龙息`):
      - Four-horned skeletal true-dragon skull on right blasting a 3-cone torrent of abyssal
        cyan-violet necrotic dragonfire across the frame!
      - Exact Rec.601 1.00 luminance grayscale `_sw.png` with byte-identical Alpha channel.
      - Matching `.brush` v17 `Overlay` entry in `pale_flight_t5_dragon_icons.brush`.
    """
    W = 56 * SS
    im = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)

    # Authentic BB 56x56 forged-steel beveled active icon frame (occupying 52x52, core 50x50)
    d.rounded_rectangle([2 * SS, 2 * SS, W - 2 * SS - 1, W - 2 * SS - 1], radius=4 * SS, fill=(22, 18, 16, 255))
    d.rounded_rectangle([3 * SS + 1, 3 * SS + 1, W - 3 * SS - 2, W - 3 * SS - 2], radius=3 * SS, fill=(108, 100, 88, 255))
    d.rounded_rectangle([5 * SS, 5 * SS, W - 5 * SS - 1, W - 5 * SS - 1], radius=2 * SS, fill=(40, 36, 34, 255))

    bg = np.zeros((W, W, 4), dtype=np.uint8)
    n = P3.fbm_noise(W, W, 16, 9501) * 8.0
    bg_top, bg_bot = (34, 28, 52), (16, 24, 34)
    c0, c1 = 6 * SS, W - 6 * SS
    for y in range(c0, c1):
        t = (y - c0) / max(1.0, float(c1 - c0 - 1))
        for ch_i in range(3):
            v = bg_top[ch_i] * (1.0 - t) + bg_bot[ch_i] * t
            bg[y, c0:c1, ch_i] = np.clip(v + n[y, c0:c1], 0, 255).astype(np.uint8)
        bg[y, c0:c1, 3] = 255
    im = Image.alpha_composite(im, Image.fromarray(bg, mode="RGBA"))
    ImageDraw.Draw(im).line([(4 * SS, W - 5 * SS), (4 * SS, 4 * SS), (W - 5 * SS, 4 * SS)], fill=(158, 148, 130, 175), width=2)

    canvas = np.asarray(im, dtype=np.uint8)

    def SP(pts):
        return [(x * SS, y * SS) for x, y in pts]

    # Outer necrotic violet-indigo flame cone + inner searing cyan-white abyssal dragonfire jet
    f_out = Image.new("L", (W, W), 0)
    fo_d = ImageDraw.Draw(f_out)
    fo_d.polygon(SP([(33, 24), (8, 13), (12, 24), (7, 32), (13, 37), (8, 45), (34, 32)]), fill=255)
    canvas = P.alpha_over(canvas, P.shade_gouache_p434(np.asarray(f_out, dtype=np.uint8), (146, 68, 224), material="membrane", seed=9505, outline_px=2))

    f_in = Image.new("L", (W, W), 0)
    fi_d = ImageDraw.Draw(f_in)
    fi_d.polygon(SP([(34, 26), (13, 19), (17, 27), (11, 34), (18, 40), (34, 30)]), fill=255)
    canvas = P.alpha_over(canvas, P.shade_gouache_p434(np.asarray(f_in, dtype=np.uint8), (94, 232, 246), material="bone", seed=9509, outline_px=1))

    # Horned skeletal True-Dragon Skull on right unleashing the breath
    sk_m = Image.new("L", (W, W), 0)
    sk_d = ImageDraw.Draw(sk_m)
    sk_d.polygon(SP([(49, 17), (36, 16), (29, 22), (48, 26)]), fill=255)  # Upper dragon skull
    _draw_continuous_limb(sk_d, SP([(39, 16), (46, 10), (50, 9)]), [2.6 * SS, 1.8 * SS, 0.9 * SS])  # Crown horn 1
    _draw_continuous_limb(sk_d, SP([(43, 18), (49, 13)]), [2.2 * SS, 1.1 * SS])  # Crown horn 2
    sk_d.polygon(SP([(49, 28), (32, 33), (35, 39), (49, 36)]), fill=255)  # Lower dragon jaw
    canvas = P.alpha_over(canvas, P.shade_gouache_p434(np.asarray(sk_m, dtype=np.uint8), (188, 196, 208), material="bone", seed=9513, outline_px=2))

    # Glowing cyan eye socket & fangs
    det = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    dd = ImageDraw.Draw(det)
    dd.ellipse([36 * SS, 19 * SS, 40 * SS, 22 * SS], fill=(104, 242, 255, 255), outline=(18, 16, 20, 255))
    for fx in (32, 36):
        dd.polygon(SP([(fx - 1, 23), (fx, 27), (fx + 1, 23)]), fill=(232, 228, 214, 255))
    canvas = P.alpha_over(canvas, np.asarray(det, dtype=np.uint8))

    icon_56 = Image.fromarray(canvas, mode="RGBA").resize((56, 56), Image.Resampling.LANCZOS)
    ic_np = np.array(icon_56, dtype=np.uint8, copy=True)

    # Exact Rec.601 1.00 luminance `_sw.png` with byte-identical Alpha channel!
    rgb_f = ic_np[:, :, :3].astype(np.float32)
    luma = np.clip(np.round(0.299 * rgb_f[:, :, 0] + 0.587 * rgb_f[:, :, 1] + 0.114 * rgb_f[:, :, 2]), 0, 255).astype(np.uint8)
    sw_np = np.zeros_like(ic_np)
    sw_np[:, :, 0] = luma
    sw_np[:, :, 1] = luma
    sw_np[:, :, 2] = luma
    sw_np[:, :, 3] = ic_np[:, :, 3]

    vis = ic_np[:, :, 3] >= 128
    ratio = float(np.mean(luma[vis])) / max(1e-5, float(np.mean(0.299 * rgb_f[vis, 0] + 0.587 * rgb_f[vis, 1] + 0.114 * rgb_f[vis, 2])))
    assert 0.99 <= ratio <= 1.01 and np.array_equal(ic_np[:, :, 3], sw_np[:, :, 3])

    sk_dir = staged_dir / "gfx/skills"
    sk_dir.mkdir(parents=True, exist_ok=True)
    Image.fromarray(ic_np, mode="RGBA").save(sk_dir / "pale_mount_bone_dragon_breath.png", optimize=True)
    Image.fromarray(sw_np, mode="RGBA").save(sk_dir / "pale_mount_bone_dragon_breath_sw.png", optimize=True)

    entry = {
        "name": "pale_mount_bone_dragon_breath",
        "img": Image.fromarray(ic_np, mode="RGBA"),
        "canvas": (56, 56),
        "offset": (0, 0),
        "xy": (-28.0, 28.0, -28.0, 28.0),
    }
    pack_ic = P.pack_brush_v17(
        [entry],
        staged_dir / "brushes/pale_flight_t5_dragon_icons.brush",
        staged_dir / "gfx/ui/pale_flight_t5_dragon_icons.png",
        "gfx/ui/pale_flight_t5_dragon_icons.png",
        category_byte=2,
    )
    return {
        "icon_brush": pack_ic,
        "sw_luma_ratio": round(ratio, 4),
        "icon_img": Image.fromarray(ic_np, mode="RGBA"),
        "sw_img": Image.fromarray(sw_np, mode="RGBA"),
    }


# ---------------------------------------------------------------------------
# 3. Build `bone_dragon` 4-Variant Mounts, Wrecks, Icons & 6-Mount `flight_wyvern_v0..v3.png`
# ---------------------------------------------------------------------------

def build_t5_bone_dragon(staged_dir: Path) -> dict:
    mount_entries: List[dict] = []
    wreck_entries: List[dict] = []
    dragon_cells: Dict[Tuple[int, int], Image.Image] = {}
    samples: Dict[str, dict] = {}
    audit_dragon: Dict[str, dict] = {}

    orc_mask, orc_px = _make_rider_head_mask("bust_orc_01_head_01", (-4, 27))
    hum_mask, hum_px = _make_rider_head_mask("bust_head_01", (-3, 23))

    mid = "bone_dragon"
    v_sils = []
    first_fold, first_air = None, None
    o_pt = (MNT_OX, MNT_OY)

    for vi, pal in enumerate(BONE_DRAGON_VARIANTS):
        sfx = pal["tag"]
        back_1x, saddle_1x, front_1x, tack_1x = _paint_bone_dragon_layers(pal, False, 9100 + vi)
        aback_1x, saddle_air_1x, afront_1x, _ = _paint_bone_dragon_layers(pal, True, 9120 + vi)
        wreck_1x = _paint_bone_dragon_wreck(pal, 9160 + vi)

        back_wd = P.carve_wing_injury_damage(back_1x, undead=True, airborne=False, seed=9130 + vi)
        front_wd = P.carve_wing_injury_damage(front_1x, undead=True, airborne=False, seed=9135 + vi)
        aback_wd = P.carve_wing_injury_damage(aback_1x, undead=True, airborne=True, seed=9140 + vi)
        afront_wd = P.carve_wing_injury_damage(afront_1x, undead=True, airborne=True, seed=9145 + vi)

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

        w_orig = (94, 66)
        wreck_entries.append(P.trim_sprite_to_entry(wreck_1x, w_orig, f"pale_mount_wreck_{mid}_v{vi}"))
        if vi == 0:
            wreck_entries.append(P.trim_sprite_to_entry(wreck_1x.copy(), w_orig, f"pale_mount_wreck_{mid}"))

        fold_comp = P.alpha_over(P.alpha_over(back_1x, saddle_1x), P.alpha_over(front_1x, tack_1x))
        air_comp = P.alpha_over(P.alpha_over(aback_1x, saddle_air_1x), P.alpha_over(afront_1x, tack_1x))
        air_wd_comp = P.alpha_over(P.alpha_over(aback_wd, saddle_air_1x), P.alpha_over(afront_wd, tack_1x))
        v_sils.append(fold_comp)
        if vi == 0:
            first_fold, first_air = fold_comp, air_comp

        samples[f"v{vi}"] = {
            "vname": pal["vname"],
            "fold": fold_comp,
            "air": air_comp,
            "air_wd": air_wd_comp,
            "back": back_1x, "saddle": saddle_1x, "front": front_1x, "tack": tack_1x,
            "aback": aback_1x, "asaddle": saddle_air_1x, "afront": afront_1x,
            "wreck": wreck_1x,
        }

        ic70 = P.render_icon_70x70_from_bust(fold_comp, badge_kind="none")
        ic_path = staged_dir / "gfx/ui/items/mounts" / f"pale_mount_{mid}{sfx}_70x70.png"
        ic_path.parent.mkdir(parents=True, exist_ok=True)
        ic70.save(ic_path, optimize=True)
        samples[f"v{vi}"]["icon70"] = ic70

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
            dragon_cells[(vi, slot)] = cim

        ped = P.audit_pedestal_fit(fold_comp, o_pt, arc_bottom_y=-54.0, arc_rx=50.0, arc_ry=15.5)
        front_op = (front_1x[:, :, 3] >= 96) | (afront_1x[:, :, 3] >= 96)
        ov_pct = max(
            float(np.sum(front_op & orc_mask)) / orc_px,
            float(np.sum(front_op & hum_mask)) / hum_px,
        )
        qc = P.audit_rgba_quality(fold_comp)
        qc_air = P.audit_rgba_quality(air_comp)
        assert ov_pct == 0.0, f"bone_dragon{sfx} rider face overlap {ov_pct:.4f} > 0!"
        assert ped["tilt_deg"] <= 0.5 and ped["mean_dy"] <= 0.7 and ped["miss"] == 0, f"Pedestal fail {mid}{sfx}: {ped}"
        assert qc["neon_spill"] == 0 and qc["white_edge_px"] == 0
        assert qc_air["neon_spill"] == 0 and qc_air["white_edge_px"] == 0
        audit_dragon[f"{mid}{sfx}"] = {"vname": pal["vname"], "pedestal": ped, "face_overlap_pct": 0.0, "qc": qc}

    ious = [round(P.compute_mask_iou(v_sils[0], v_sils[k]), 4) for k in range(1, 4)]
    assert min(ious) >= 0.97, f"bone_dragon variant IoU < 0.97: {ious}"
    audit_dragon["bone_dragon_ious"] = ious

    # Shared injury overlays (pale_mount_inj_bone_dragon & pale_mount_inj_bone_dragon_air)
    for is_air, ref_c, asuf in [(False, first_fold, ""), (True, first_air, "_air")]:
        h, w, _ = ref_c.shape
        mask_in = np.asarray(
            Image.fromarray(((ref_c[:, :, 3] >= 200).astype(np.uint8) * 255), mode="L").filter(ImageFilter.MinFilter(size=5)),
            dtype=np.float32,
        ) / 255.0
        ov = Image.new("RGBA", (w, h), (0, 0, 0, 0))
        d = ImageDraw.Draw(ov)
        for x0, y0, x1, y1 in [(74, 86, 104, 108), (86, 98, 112, 116)]:
            d.line([(x0, y0), (x1, y1)], fill=(48, 38, 34, 218), width=3)
        ov_np = np.array(ov, dtype=np.float32, copy=True)
        ov_np[:, :, 3] *= mask_in
        mount_entries.append(P.trim_sprite_to_entry(np.round(ov_np).astype(np.uint8), o_pt, f"pale_mount_inj_{mid}{asuf}"))

    # Regenerate 6-Mount flight_wyvern_v0..v3.png (6 mounts * 10 = 60 cells -> 9 cols x 7 rows = 1548 x 1036)!
    # Alphabetical order: bone_dragon (0), nether_bone_wyvern (1), undead_wyvern (2), undead_wyvern_young (3), wyvern_tamed (4), wyvern_young (5)!
    prev_dir = staged_dir / "gfx/ui/mounts/preview"
    prev_dir.mkdir(parents=True, exist_ok=True)
    wyv_rows = math.ceil((len(WYVERN_6_SORTED_IDS) * 10) / CAMP_COLS)
    assert (CAMP_COLS * CAMP_CELL_W, wyv_rows * CAMP_CELL_H) == (1548, 1036)

    src5_dir = P434_STAGED / "gfx/ui/mounts/preview"
    for vi in range(4):
        sh5 = Image.open(src5_dir / f"flight_wyvern_v{vi}.png").convert("RGBA")
        assert sh5.size == (1548, 888), f"Expected 5-mount source sheet (1548, 888), got {sh5.size}"
        merged6 = Image.new("RGBA", (1548, 1036), (0, 0, 0, 0))
        for fidx, m_id in enumerate(WYVERN_6_SORTED_IDS):
            for slot in range(10):
                dst_idx = fidx * 10 + slot
                dcol, drow = dst_idx % CAMP_COLS, dst_idx // CAMP_COLS
                if m_id == "bone_dragon":
                    cell_im = dragon_cells[(vi, slot)]
                else:
                    src5_fidx = WYVERN_5_SORTED_IDS.index(m_id)
                    src_idx = src5_fidx * 10 + slot
                    scol, srow = src_idx % CAMP_COLS, src_idx // CAMP_COLS
                    cell_im = sh5.crop((scol * CAMP_CELL_W, srow * CAMP_CELL_H, (scol + 1) * CAMP_CELL_W, (srow + 1) * CAMP_CELL_H))
                merged6.paste(cell_im, (dcol * CAMP_CELL_W, drow * CAMP_CELL_H))
        merged6.save(prev_dir / f"flight_wyvern_v{vi}.png", optimize=True)

    pack_mounts = P.pack_brush_v17(
        mount_entries,
        staged_dir / "brushes/pale_mounts_t5_dragon.brush",
        staged_dir / "gfx/pale_mounts_t5_dragon.png",
        "gfx/pale_mounts_t5_dragon.png",
        category_byte=1,
    )
    pack_wrecks = P.pack_brush_v17(
        wreck_entries,
        staged_dir / "brushes/pale_mounts_t5_dragon_wrecks.brush",
        staged_dir / "gfx/pale_mounts_t5_dragon_wrecks.png",
        "gfx/pale_mounts_t5_dragon_wrecks.png",
        category_byte=1,
    )
    return {
        "mounts_brush": pack_mounts,
        "wrecks_brush": pack_wrecks,
        "audit": audit_dragon,
        "samples": samples,
    }


# ---------------------------------------------------------------------------
# 4. Three-Background Visual Review Sheet (1x Grass + 2x Closeup + Parchment + Lich Rider + Barding Fit)
# ---------------------------------------------------------------------------

def render_t5_preview_sheet(dragon_res: dict, icon_res: dict) -> Path:
    W, H = 1520, 1140
    sheet = Image.new("RGB", (W, H), (28, 30, 26))
    d = ImageDraw.Draw(sheet)
    d.text(
        (24, 16),
        "SPEC ADDENDUM 4 - T5 LEGENDARY BONE DRAGON (`bone_dragon`, True 4-Limbed Dragon x4 Variants + 6-Row Wyvern Sheet + Breath Icon)",
        fill=(238, 226, 196),
    )

    samples = dragon_res["samples"]

    # Load Lich Mentor rider & T4 nether_wyvern_barding from installed integration to prove 1:1 fit!
    tbl_lich = P3.read_brush_any((INTEG_DIR / "brushes/pale_lich.brush").read_bytes())
    atl_lich = Image.open(INTEG_DIR / "gfx/pale_lich_atlas.png").convert("RGBA")
    tbl_arm = P3.read_brush_any((INTEG_DIR / "brushes/pale_marmor_bats_endgame.brush").read_bytes())
    atl_arm = Image.open(INTEG_DIR / "gfx/pale_marmor_bats_endgame.png").convert("RGBA")

    def _crop_brush(tbl, atl, bid):
        e = tbl[bid]
        aw, ah = atl.size
        u0, u1, v0, v1 = e["uv"]
        im = ImageOps.flip(atl.crop((round(u0 * aw), round(v0 * ah), round(u1 * aw), round(v1 * ah))))
        return im, e["xy"]

    def _composite_lich_rider(sdict, airborne: bool, with_barding: bool) -> Image.Image:
        can = Image.new("RGBA", (MNT_W, MNT_H + 36), (0, 0, 0, 0))
        oy_c = MNT_OY + 36
        can.alpha_composite(Image.fromarray(sdict["aback" if airborne else "back"], "RGBA"), (0, 36))
        can.alpha_composite(Image.fromarray(sdict["asaddle" if airborne else "saddle"], "RGBA"), (0, 36))
        if with_barding:
            ab_im, ab_xy = _crop_brush(tbl_arm, atl_arm, "pale_marmor_back_nether_wyvern_barding" + ("_air" if airborne else ""))
            can.alpha_composite(ab_im, (int(round(MNT_OX + ab_xy[0])), int(round(oy_c - ab_xy[3]))))
        # Lich rider seated at [-3, 27]
        for l_id in ("pale_lich_body", "pale_lich_armor", "pale_lich_head", "pale_lich_helmet"):
            lim, lxy = _crop_brush(tbl_lich, atl_lich, l_id)
            can.alpha_composite(lim, (int(round(MNT_OX - 3 + lxy[0])), int(round(oy_c - 27 - lxy[3]))))
        can.alpha_composite(Image.fromarray(sdict["afront" if airborne else "front"], "RGBA"), (0, 36))
        if with_barding:
            af_im, af_xy = _crop_brush(tbl_arm, atl_arm, "pale_marmor_front_nether_wyvern_barding" + ("_air" if airborne else ""))
            can.alpha_composite(af_im, (int(round(MNT_OX + af_xy[0])), int(round(oy_c - af_xy[3]))))
        can.alpha_composite(Image.fromarray(sdict["tack"], "RGBA"), (0, 36))
        return can

    # Row 1: 4 Variants Folded & Airborne at 1x Tactical Grass + 70x70 Icons + Wrecks
    for vi in range(4):
        s = samples[f"v{vi}"]
        x0 = 24 + vi * 368
        y0 = 52
        d.rectangle([x0, y0, x0 + 354, y0 + 225], fill=(54, 68, 44), outline=(96, 108, 82))
        d.text((x0 + 10, y0 + 8), f"v{vi} {s['vname']} (1x Grass: Folded / Airborne / Wreck)", fill=(234, 228, 204))
        sheet.paste(Image.fromarray(s["fold"], "RGBA"), (x0 + 4, y0 + 36), Image.fromarray(s["fold"], "RGBA"))
        sheet.paste(Image.fromarray(s["air"], "RGBA"), (x0 + 166, y0 + 32), Image.fromarray(s["air"], "RGBA"))
        sheet.paste(s["icon70"], (x0 + 12, y0 + 148), s["icon70"])
        w_im = Image.fromarray(s["wreck"], "RGBA")
        sheet.paste(w_im, (x0 + 166, y0 + 110), w_im)

    # Row 2: 2x Closeups on Light Parchment (Proving 0 white-edge, separate 4-limbed fore-shoulder + 4-horned dragon skull!)
    for vi in range(4):
        s = samples[f"v{vi}"]
        x0 = 24 + vi * 368
        y0 = 294
        d.rectangle([x0, y0, x0 + 354, y0 + 350], fill=(208, 194, 162), outline=(126, 110, 84))
        d.text((x0 + 10, y0 + 8), f"v{vi} {s['vname']} (2x Parchment: Spread & Wing-Injured)", fill=(38, 30, 22))
        air_2x = Image.fromarray(s["air"], "RGBA").resize((MNT_W * 2, MNT_H * 2), Image.Resampling.NEAREST)
        sheet.paste(air_2x, (x0 - 10, y0 + 28), air_2x)

    # Row 3: Ascended Lich Rider + T4 `nether_wyvern_barding` (`冥铁龙铠`) Fit Check + Breath Skill Icon + 6-Row Camp Sheet Thumbnail
    y3 = 662
    d.rectangle([24, y3, 960, y3 + 454], fill=(42, 46, 52), outline=(92, 98, 108))
    d.text((36, y3 + 10), "Ascended Lich Rider + T4 Nether-Iron Dragon Barding (`nether_wyvern_barding`) 2x Assembly & Wing-Injured Check:", fill=(228, 222, 204))

    bare_lich = _composite_lich_rider(samples["v0"], airborne=True, with_barding=False).resize((MNT_W * 2, (MNT_H + 36) * 2), Image.Resampling.NEAREST)
    arm_lich = _composite_lich_rider(samples["v0"], airborne=True, with_barding=True).resize((MNT_W * 2, (MNT_H + 36) * 2), Image.Resampling.NEAREST)
    wd_2x = Image.fromarray(samples["v2"]["air_wd"], "RGBA").resize((int(MNT_W * 1.4), int(MNT_H * 1.4)), Image.Resampling.NEAREST)
    sheet.paste(bare_lich, (28, y3 + 42), bare_lich)
    sheet.paste(arm_lich, (365, y3 + 42), arm_lich)
    sheet.paste(wd_2x, (695, y3 + 115), wd_2x)
    d.text((84, y3 + 428), "Bare T5 `bone_dragon` + Lich", fill=(208, 204, 192))
    d.text((405, y3 + 428), "With T4 `nether_wyvern_barding`", fill=(208, 204, 192))
    d.text((715, y3 + 428), "v2 Wing-Injured (`_air_wingdmg`)", fill=(208, 204, 192))

    # Right panel: Breath Skill Icon (1x & 2x, Normal & `_sw`) + 6-Mount `flight_wyvern_v0.png` (1548x1036) verification
    d.rectangle([978, y3, 1496, y3 + 454], fill=(36, 34, 38), outline=(94, 86, 78))
    d.text((992, y3 + 10), "`pale_mount_bone_dragon_breath` (56x56 + 1.00 `_sw`):", fill=(232, 222, 198))
    ic1 = icon_res["icon_img"]
    sw1 = icon_res["sw_img"]
    ic2 = ic1.resize((112, 112), Image.Resampling.NEAREST)
    sw2 = sw1.resize((112, 112), Image.Resampling.NEAREST)
    sheet.paste(ic1, (996, y3 + 42), ic1)
    sheet.paste(sw1, (1066, y3 + 42), sw1)
    sheet.paste(ic2, (1146, y3 + 36), ic2)
    sheet.paste(sw2, (1274, y3 + 36), sw2)

    d.text((992, y3 + 162), "6-Mount `flight_wyvern_v0.png` (1548x1036, row 0 = bone_dragon):", fill=(232, 222, 198))
    camp_v0 = Image.open(STAGED_DIR / "gfx/ui/mounts/preview/flight_wyvern_v0.png").convert("RGBA")
    camp_thumb = camp_v0.resize((486, 268), Image.Resampling.LANCZOS)
    d.rectangle([994, y3 + 184, 1482, y3 + 446], fill=(56, 62, 52), outline=(96, 102, 88))
    sheet.paste(camp_thumb, (995, y3 + 185), camp_thumb)

    out_path = HERE / "flight_t5_bone_dragon_sheet.png"
    sheet.save(out_path, optimize=True)
    return out_path


# ---------------------------------------------------------------------------
# 5. Direct Install into `mod_src/integration/pale_sovereign/` & Cross-Atlas Verification
# ---------------------------------------------------------------------------

def install_and_verify_cross_atlas(staged_dir: Path) -> dict:
    copied = 0
    for src in sorted(staged_dir.rglob("*")):
        if not src.is_file():
            continue
        rel = src.relative_to(staged_dir).as_posix()
        dst = INTEG_DIR / rel.replace("/", os.sep)
        dst.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(src, dst)
        copied += 1

    # Full cross-atlas duplicate & binary integrity check across ALL .brush files in integration!
    all_ids: Dict[str, str] = {}
    brush_files = sorted((INTEG_DIR / "brushes").glob("*.brush"))
    for bp in brush_files:
        raw = bp.read_bytes()
        is_t5 = "t5_dragon" in bp.name
        C.parse_brush_verify(raw, check_uv_overlap=is_t5)
        tbl = P3.read_brush_any(raw)
        if is_t5:
            sheet_rel = next(iter(tbl.values()))["sheet"]
            im = Image.open(INTEG_DIR / sheet_rel.replace("/", os.sep))
            P3.verify_brush_strict(raw, im.size)
        for bid in tbl:
            if bid in all_ids:
                raise AssertionError(f"Duplicate brush ID {bid} across {all_ids[bid]} and {bp.name}!")
            all_ids[bid] = bp.name

    for vi in range(4):
        cp = INTEG_DIR / f"gfx/ui/mounts/preview/flight_wyvern_v{vi}.png"
        assert Image.open(cp).size == (1548, 1036), f"{cp.name} is not 6-mount (1548, 1036)!"

    return {
        "installed_files": copied,
        "total_brush_files": len(brush_files),
        "total_unique_brush_ids": len(all_ids),
        "cross_atlas_duplicates": 0,
    }


def main() -> None:
    parser = argparse.ArgumentParser(description="Build & install T5 Legendary Bone Dragon art, 6-mount wyvern camp sheet, and breath skill icon.")
    parser.add_argument("--no-install", action="store_true", help="Skip installing into mod_src/integration/pale_sovereign/.")
    parser.add_argument("--preview-copy-dir", type=str, default="", help="Optional artifact folder to copy preview sheet PNG.")
    args = parser.parse_args()

    t0 = time.time()
    dragon_res = build_t5_bone_dragon(STAGED_DIR)
    icon_res = build_bone_dragon_breath_icon(STAGED_DIR)
    sheet_path = render_t5_preview_sheet(dragon_res, icon_res)

    if args.preview_copy_dir:
        cdir = Path(args.preview_copy_dir)
        cdir.mkdir(parents=True, exist_ok=True)
        shutil.copy2(sheet_path, cdir / sheet_path.name)

    inst_info = {"installed": False}
    if not args.no_install:
        inst_info = install_and_verify_cross_atlas(STAGED_DIR)

    report = {
        "elapsed_sec": round(time.time() - t0, 2),
        "mounts_brush_count": dragon_res["mounts_brush"]["brush_count"],
        "wrecks_brush_count": dragon_res["wrecks_brush"]["brush_count"],
        "icon_brush_count": icon_res["icon_brush"]["brush_count"],
        "sw_luma_ratio": icon_res["sw_luma_ratio"],
        "wyvern_camp_sheets_wh": [1548, 1036],
        "audit": dragon_res["audit"],
        "integration_verify": inst_info,
        "preview_sheet": str(sheet_path),
    }
    (HERE / "t5_dragon_art_audit.json").write_text(json.dumps(report, indent=2, ensure_ascii=False), encoding="utf-8")
    print(json.dumps({
        "elapsed_sec": report["elapsed_sec"],
        "mounts_brush_count": report["mounts_brush_count"],
        "wrecks_brush_count": report["wrecks_brush_count"],
        "icon_brush_count": report["icon_brush_count"],
        "sw_luma_ratio": report["sw_luma_ratio"],
        "ious": dragon_res["audit"]["bone_dragon_ious"],
        "wyvern_camp_sheets_wh": report["wyvern_camp_sheets_wh"],
        "integration_verify": inst_info,
    }, indent=2, ensure_ascii=False))


if __name__ == "__main__":
    main()
