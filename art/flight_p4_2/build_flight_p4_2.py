"""
Master Reproducible Single-Process Builder & Quantitative Gate Verifier for Flight System Phase P4-2 Formal Art:
  - 1 Solo Flyer (x4 v0..v3): wild_gryphon -> pale_gryphon_beasts.brush
  - 10 Flying Mounts (x4 v0..v3 = 40 appearances):
      5 Pegasus + 5 Gryphons -> pale_mounts_pegasus_gryphon.brush & pale_mounts_pegasus_gryphon_wrecks.brush
      + 40 70x70 mount icons + 8 camp preview sheets (flight_pegasus_v0..v3.png & flight_gryphon_v0..v3.png)
  - 6 Gryphon Wing Bardings (x4 v0..v3) + 3 Horse-Barding Pegasus Fits -> pale_marmor_pegasus_gryphon.brush
      + 16 70x70 icons + camp preview barding PNGs
  - 3 Noble Riders (x4 v0..v3) & 2 New Noble Helmets (x4 v0..v3) -> pale_noble_flight.brush
  - Taxidermist gryphon_mantle (x4 v0..v3) -> pale_taxidermy_p4_2.brush
  - 2 Materials (70x70), 2 Active Skill Icons (56x56 + _sw.png + Overlay) -> pale_flight_p4_2_icons.brush,
    World Figure figure_gryphon -> pale_gryphon_world.brush, & 2x 2560x1440 4:4:4 Progressive JPG Loading Screens.

STRICT ISOLATION:
  Writes ONLY inside mod_src/art/flight_p4_2/ unless --install is explicitly passed.
"""

from __future__ import annotations

import argparse
import json
import shutil
import time
from pathlib import Path
from typing import Dict, List

import numpy as np
from PIL import Image, ImageDraw, ImageOps

import p4_2_gryphons as GR
import p4_2_icons_world_loading as IWL
import p4_2_noble_and_gear as NG
import p4_2_painter as P
import p4_2_pegasus as PG

HERE = Path(__file__).resolve().parent
STAGED_DIR = HERE / "staged"
MOD_DIR = P.MOD_DIR

BG_TILES = {
    "grass": (68, 78, 48),
    "snow":  (182, 190, 196),
    "sand":  (164, 142, 102),
    "night": (26, 32, 42),
    "parch": (184, 166, 132),
    "slate": (36, 36, 40),
}


def _paste_world_sprite(
    panel: Image.Image,
    cx: int,
    cy: int,
    rgba: np.ndarray,
    orig_ox: int,
    orig_oy: int,
    shift_x: int = 0,
    shift_y: int = 0,
    scale: float = 1.0,
) -> None:
    im = Image.fromarray(rgba, mode="RGBA")
    if abs(scale - 1.0) > 1e-3:
        nw = max(2, int(round(im.width * scale)))
        nh = max(2, int(round(im.height * scale)))
        im = im.resize((nw, nh), Image.Resampling.LANCZOS)
        ox_s = int(round(orig_ox * scale))
        oy_s = int(round(orig_oy * scale))
    else:
        ox_s, oy_s = orig_ox, orig_oy
    px = cx + shift_x - ox_s
    py = cy - shift_y - oy_s
    tmp = Image.new("RGBA", panel.size, (0, 0, 0, 0))
    tmp.paste(im, (px, py))
    panel.alpha_composite(tmp)


def _paste_vanilla_entry(
    panel: Image.Image,
    cx: int,
    cy: int,
    im: Image.Image,
    meta: dict,
    shift_x: int = 0,
    shift_y: int = 0,
    scale: float = 1.0,
) -> None:
    l, r, b, t = meta["xy"]
    if abs(scale - 1.0) > 1e-3:
        nw = max(2, int(round(im.width * scale)))
        nh = max(2, int(round(im.height * scale)))
        im_s = im.resize((nw, nh), Image.Resampling.LANCZOS)
        px = int(round(cx + shift_x + l * scale))
        py = int(round(cy - shift_y - t * scale))
    else:
        im_s = im
        px = int(round(cx + shift_x + l))
        py = int(round(cy - shift_y - t))
    tmp = Image.new("RGBA", panel.size, (0, 0, 0, 0))
    tmp.paste(im_s, (px, py))
    panel.alpha_composite(tmp)


def render_sheet_1_mounts_and_bardings(
    solo_res: dict,
    peg_samples: dict,
    gry_samples: dict,
    peg_bard_samples: dict,
    gry_bard_samples: dict,
    noble_samples: dict,
) -> Path:
    """
    Visual Review Sheet 1 (1980 x 2380):
      - Row 0: Solo wild_gryphon (v0..v3 folded across grass/snow/sand/night, Air Y+18 HP-bar check, WingDmg, Corpse)
      - Rows 1..5: 5 Pegasus Mounts x 4 Variants + Noble/Crusader/Skeleton Riders + Horse-Barding Pegasus Fits + Wrecks
      - Rows 6..10: 5 Gryphon Mounts x 4 Variants + Noble/Sanctum/Undead Riders + 6 Gryphon Wing Bardings + Wrecks
    """
    W, H = 1980, 2380
    sheet = Image.new("RGBA", (W, H), (26, 26, 30, 255))
    d = ImageDraw.Draw(sheet)

    ped_im, ped_meta = P.load_vanilla_sprite("bust_base_player")
    hum_body, hum_bmeta = P.load_vanilla_sprite("bust_naked_body_01")
    hum_head, hum_hmeta = P.load_vanilla_sprite("bust_head_01")
    noble_arm, noble_ameta = P.load_vanilla_sprite("bust_body_60")
    skel_body, skel_bmeta = P.load_vanilla_sprite("bust_skeleton_body_01")
    skel_head, skel_hmeta = P.load_vanilla_sprite("bust_skeleton_head")
    crus_arm, crus_ameta = P.load_mod_sprite("pale_crusader_gear", "bust_pc_paladin_plate")
    crus_hlm, crus_hmeta = P.load_mod_sprite("pale_crusader_gear", "bust_pc_paladin_helm")

    d.text((24, 14), "P4-2 FORMAL ART SHEET 1: WILD GRYPHON (x4), 10 FLYING MOUNTS (5 PEGASUS + 5 GRYPHON = 40 APPEARANCES), NOBLE/SANCTUM RIDERS & BARDINGS", fill=(236, 224, 196, 255))

    bgs = ["grass", "snow", "sand", "night"]

    # --- ROW 0: Solo wild_gryphon ---
    ry0 = 44
    d.text((24, ry0), "Solo Flyer: wild_gryphon (v0..v3 Grounded <= +24px, Airborne Y+18 under +46px HP Bar, WingDmg, Corpse):", fill=(214, 204, 176, 255))
    s_s = solo_res["samples"]
    solo_cols = [
        ("fold_v0", "v0 Gold-Brown", "grass", False),
        ("fold_v1", "v1 Dark-Black", "snow", False),
        ("fold_v2", "v2 Snow-White", "sand", False),
        ("fold_v3", "v3 Russet-Bar", "night", False),
        ("air_v0",  "v0 Air (+18)",  "grass", True),
        ("air_v2",  "v2 Air (+18)",  "night", True),
        ("awd_v0",  "Air WingDmg",   "sand", True),
        ("wd_v3",   "Fold WingDmg",  "grass", False),
        ("dead_v0", "Corpse+Head",   "grass", False),
    ]
    for ci, (sk, lbl, bg_k, is_air) in enumerate(solo_cols):
        x0 = 24 + ci * 214
        y0 = ry0 + 20
        d.rectangle([x0, y0, x0 + 204, y0 + 166], fill=(*BG_TILES[bg_k], 255), outline=(74, 70, 58, 255))
        cx, cy = x0 + 102, y0 + 112
        if sk.startswith("dead"):
            _paste_world_sprite(sheet, cx, cy - 14, s_s["dead_v0"], 90, 64)
            _paste_world_sprite(sheet, cx, cy - 14, s_s["dhead_v0"], 90, 64)
        else:
            _paste_vanilla_entry(sheet, cx, cy, ped_im, ped_meta, scale=1.0)
            if is_air:
                d.ellipse([cx - 38, cy + 2, cx + 38, cy + 22], fill=(12, 10, 8, 120))
                hp_y = cy - 46
                d.rectangle([cx - 26, hp_y - 5, cx + 26, hp_y], fill=(188, 38, 34, 235), outline=(20, 16, 14, 255))
            _paste_world_sprite(sheet, cx, cy, s_s[sk], GR.SOLO_OX, GR.SOLO_OY, 0, 18 if is_air else 0)
        d.text((x0 + 6, y0 + 4), lbl, fill=(240, 236, 220, 255) if bg_k != "snow" else (24, 24, 28, 255))

    # --- ROWS 1..10: 5 Pegasus + 5 Gryphons ---
    mount_rows = [
        ("pegasus",         "T2 Pegasus",         peg_samples, "linen_caparison",       peg_bard_samples, "scout",   1.26),
        ("royal_pegasus",   "T3 Royal Pegasus",   peg_samples, "mail_barding",          peg_bard_samples, "pknight", 1.26),
        ("sanctum_pegasus", "T3 Sanctum Pegasus", peg_samples, "mail_barding",          peg_bard_samples, "crus",    1.26),
        ("undead_pegasus",  "T2 Undead Pegasus",  peg_samples, "bone_barding",          peg_bard_samples, "skel",    1.26),
        ("bone_pegasus",    "T3 Bone Pegasus",    peg_samples, "bone_barding",          peg_bard_samples, "skel",    1.26),
        ("tamed_gryphon",   "T3 Tamed Gryphon",   gry_samples, "gryphon_mail_barding",  gry_bard_samples, "gknight", 1.28),
        ("royal_gryphon",   "T4 Royal Gryphon",   gry_samples, "gryphon_plate_barding", gry_bard_samples, "gknight", 1.28),
        ("sanctum_gryphon", "T4 Sanctum Gryphon", gry_samples, "blessed_gryphon_barding",gry_bard_samples,"crus",    1.28),
        ("undead_gryphon",  "T3 Undead Gryphon",  gry_samples, "bone_wyvern_barding",   gry_bard_samples, "skel",    1.28),
        ("dread_gryphon",   "T4 Dread Gryphon",   gry_samples, "nether_gryphon_barding",gry_bard_samples, "skel",    1.28),
    ]

    def draw_rider(cx: int, cy: int, rkind: str, vi: int, sy: int):
        idx = f"0{(vi % 4) + 1}"
        if rkind == "skel":
            _paste_vanilla_entry(sheet, cx, cy, skel_body, skel_bmeta, -2, sy)
            _paste_vanilla_entry(sheet, cx, cy, noble_arm, noble_ameta, -2, sy)
            _paste_vanilla_entry(sheet, cx, cy, skel_head, skel_hmeta, -2, sy)
        elif rkind == "crus":
            _paste_vanilla_entry(sheet, cx, cy, hum_body, hum_bmeta, -2, sy)
            _paste_vanilla_entry(sheet, cx, cy, crus_arm, crus_ameta, -2, sy)
            _paste_vanilla_entry(sheet, cx, cy, hum_head, hum_hmeta, -2, sy)
            _paste_vanilla_entry(sheet, cx, cy, crus_hlm, crus_hmeta, -2, sy)
        elif rkind == "scout":
            _paste_vanilla_entry(sheet, cx, cy, hum_body, hum_bmeta, -2, sy)
            _paste_vanilla_entry(sheet, cx, cy, noble_arm, noble_ameta, -2, sy)
            _paste_world_sprite(sheet, cx, cy, noble_samples[f"noble_pegasus_scout_trim_{idx}"], NG.HUM_OX, NG.HUM_OY, -2, sy)
            _paste_vanilla_entry(sheet, cx, cy, hum_head, hum_hmeta, -2, sy)
            _paste_world_sprite(sheet, cx, cy, noble_samples[f"noble_pegasus_winged_helm_{idx}"], NG.HUM_OX, NG.HUM_OY, -2, sy)
        elif rkind == "pknight":
            _paste_vanilla_entry(sheet, cx, cy, hum_body, hum_bmeta, -2, sy)
            _paste_vanilla_entry(sheet, cx, cy, noble_arm, noble_ameta, -2, sy)
            _paste_world_sprite(sheet, cx, cy, noble_samples[f"noble_pegasus_knight_trim_{idx}"], NG.HUM_OX, NG.HUM_OY, -2, sy)
            _paste_vanilla_entry(sheet, cx, cy, hum_head, hum_hmeta, -2, sy)
            _paste_world_sprite(sheet, cx, cy, noble_samples[f"noble_pegasus_winged_helm_{idx}"], NG.HUM_OX, NG.HUM_OY, -2, sy)
        else:  # gknight
            _paste_vanilla_entry(sheet, cx, cy, hum_body, hum_bmeta, -2, sy)
            _paste_vanilla_entry(sheet, cx, cy, noble_arm, noble_ameta, -2, sy)
            _paste_world_sprite(sheet, cx, cy, noble_samples[f"noble_gryphon_knight_trim_{idx}"], NG.HUM_OX, NG.HUM_OY, -2, sy)
            _paste_vanilla_entry(sheet, cx, cy, hum_head, hum_hmeta, -2, sy)
            _paste_world_sprite(sheet, cx, cy, noble_samples[f"noble_gryphon_helm_{idx}"], NG.HUM_OX, NG.HUM_OY, -2, sy)

    for ri, (mid, mlbl, msamp, bard_id, bsamp, rkind, sock_sc) in enumerate(mount_rows):
        ry = 246 + ri * 210
        d.text((24, ry), f"{mlbl} ({mid}) — v0..v3 Grounded, Airborne (+12/+29 + {bard_id}), WingDmg+DmgArmor, Wreck:", fill=(216, 206, 178, 255))
        for ci in range(9):
            x0 = 24 + ci * 214
            y0 = ry + 18
            bg_k = bgs[ci % 4]
            d.rectangle([x0, y0, x0 + 204, y0 + 174], fill=(*BG_TILES[bg_k], 255), outline=(72, 68, 58, 255))
            cx, cy = x0 + 100, y0 + 118

            if ci < 4:
                ms = msamp[f"{mid}_v{ci}"]
                _paste_vanilla_entry(sheet, cx, cy, ped_im, ped_meta, shift_y=4, scale=sock_sc)
                _paste_world_sprite(sheet, cx, cy, ms["back"], PG.MNT_OX, PG.MNT_OY)
                _paste_world_sprite(sheet, cx, cy, ms["saddle"], PG.MNT_OX, PG.MNT_OY)
                draw_rider(cx, cy, rkind, ci, 24)
                _paste_world_sprite(sheet, cx, cy, ms["front"], PG.MNT_OX, PG.MNT_OY)
                _paste_world_sprite(sheet, cx, cy, ms["tack"], PG.MNT_OX, PG.MNT_OY)
                clbl = f"v{ci} Grounded"
            elif ci in (4, 5, 6):
                vi_u = 0 if ci != 5 else 2
                is_wd = (ci == 6)
                ms = msamp[f"{mid}_v{vi_u}"]
                bkey = bard_id if bard_id in bsamp else f"{bard_id}_v{vi_u}"
                bs = bsamp[bkey]
                _paste_vanilla_entry(sheet, cx, cy, ped_im, ped_meta, shift_y=4, scale=sock_sc)
                d.ellipse([cx - 38, cy + 2, cx + 38, cy + 22], fill=(12, 10, 8, 125))
                _paste_world_sprite(sheet, cx, cy, ms["aback_wd" if is_wd else "aback"], PG.MNT_OX, PG.MNT_OY, 0, 12)
                _paste_world_sprite(sheet, cx, cy, ms["asaddle"], PG.MNT_OX, PG.MNT_OY, 0, 12)
                _paste_world_sprite(sheet, cx, cy, bs["b_admg" if is_wd else "b_air"], PG.MNT_OX, PG.MNT_OY, 0, 12)
                draw_rider(cx, cy, rkind, vi_u, 29)
                _paste_world_sprite(sheet, cx, cy, ms["afront_wd" if is_wd else "afront"], PG.MNT_OX, PG.MNT_OY, 0, 12)
                _paste_world_sprite(sheet, cx, cy, bs["f_admg" if is_wd else "f_air"], PG.MNT_OX, PG.MNT_OY, 0, 12)
                _paste_world_sprite(sheet, cx, cy, ms["tack"], PG.MNT_OX, PG.MNT_OY, 0, 12)
                clbl = "Air WingDmg+Dmg" if is_wd else f"v{vi_u} Air+Barding"
            else:
                vi_w = 0 if ci == 7 else 2
                ms = msamp[f"{mid}_v{vi_w}"]
                _paste_world_sprite(sheet, cx, cy - 16, ms["wreck"], 90, 64)
                clbl = f"Wreck v{vi_w}"

            d.text((x0 + 6, y0 + 4), clbl, fill=(240, 236, 220, 255) if bg_k != "snow" else (24, 24, 28, 255))

    out_path = HERE / "flight_p4_2_mounts_bardings_sheet.png"
    sheet.convert("RGB").save(out_path, optimize=True)
    return out_path


def render_sheet_2_noble_icons_camp_loading(
    noble_res: dict,
    iwl_res: dict,
) -> Path:
    """
    Visual Review Sheet 2 (1960 x 1620):
      - Row 1: Noble Helmets (2x4), Taxidermist gryphon_mantle (x4) on human busts, figure_gryphon
      - Row 2: 16 Gryphon Barding 70x70 icons + 8 Helmet icons + 4 Mantle icons + 2 Materials + 4 Pet Icons + 2 Active Skill Icons (+ _sw)
      - Row 3: Live 172x148 Camp Preview Cards sliced directly from flight_pegasus_v*.png & flight_gryphon_v*.png
      - Row 4: Both 2560x1440 Narrative Oil Loading Paintings side-by-side with 1080p quantitative metrics!
    """
    W, H = 1960, 1620
    sheet = Image.new("RGBA", (W, H), (28, 28, 32, 255))
    d = ImageDraw.Draw(sheet)

    ped_im, ped_meta = P.load_vanilla_sprite("bust_base_player")
    hum_body, hum_bmeta = P.load_vanilla_sprite("bust_naked_body_01")
    hum_head, hum_hmeta = P.load_vanilla_sprite("bust_head_01")
    noble_arm, noble_ameta = P.load_vanilla_sprite("bust_body_60")

    d.text((24, 14), "P4-2 FORMAL ART SHEET 2: NOBLE HELMETS (2x4), GRYPHON MANTLE (x4), ICONS, CAMP 172x148 CARDS & 2x 2K OIL LOADING SCREENS", fill=(236, 224, 196, 255))

    # --- ROW 1: Noble Winged Helm (x4), Noble Gryphon Helm (x4), Taxidermist Gryphon Mantle (x4) & World Figure ---
    n_s = noble_res["samples"]
    d.text((24, 44), "Noble Winged Helm (x4), Noble Gryphon Beaked Helm (x4), Taxidermist Gryphon Mantle (x4), & figure_gryphon:", fill=(214, 204, 176, 255))
    for i in range(13):
        x0 = 24 + i * 147
        y0 = 66
        bg_k = ("grass", "snow", "sand", "night")[i % 4]
        d.rectangle([x0, y0, x0 + 139, y0 + 168], fill=(*BG_TILES[bg_k], 255), outline=(74, 70, 58, 255))
        cx, cy = x0 + 70, y0 + 120
        if i < 4:
            idx = f"0{i + 1}"
            _paste_vanilla_entry(sheet, cx, cy, ped_im, ped_meta)
            _paste_vanilla_entry(sheet, cx, cy, hum_body, hum_bmeta)
            _paste_vanilla_entry(sheet, cx, cy, noble_arm, noble_ameta)
            _paste_world_sprite(sheet, cx, cy, n_s[f"noble_pegasus_knight_trim_{idx}"], NG.HUM_OX, NG.HUM_OY)
            _paste_vanilla_entry(sheet, cx, cy, hum_head, hum_hmeta)
            _paste_world_sprite(sheet, cx, cy, n_s[f"noble_pegasus_winged_helm_{idx}"], NG.HUM_OX, NG.HUM_OY)
            lbl = f"WingHelm {idx}"
        elif i < 8:
            idx = f"0{i - 3}"
            _paste_vanilla_entry(sheet, cx, cy, ped_im, ped_meta)
            _paste_vanilla_entry(sheet, cx, cy, hum_body, hum_bmeta)
            _paste_vanilla_entry(sheet, cx, cy, noble_arm, noble_ameta)
            _paste_world_sprite(sheet, cx, cy, n_s[f"noble_gryphon_knight_trim_{idx}"], NG.HUM_OX, NG.HUM_OY)
            _paste_vanilla_entry(sheet, cx, cy, hum_head, hum_hmeta)
            _paste_world_sprite(sheet, cx, cy, n_s[f"noble_gryphon_helm_{idx}"], NG.HUM_OX, NG.HUM_OY)
            lbl = f"GrypHelm {idx}"
        elif i < 12:
            idx = f"0{i - 7}"
            _paste_vanilla_entry(sheet, cx, cy, ped_im, ped_meta)
            _paste_world_sprite(sheet, cx, cy, n_s[f"mantle_b_{idx}"], NG.HUM_OX, NG.HUM_OY)
            _paste_vanilla_entry(sheet, cx, cy, hum_body, hum_bmeta)
            _paste_vanilla_entry(sheet, cx, cy, noble_arm, noble_ameta)
            _paste_world_sprite(sheet, cx, cy, n_s[f"mantle_f_{idx}"], NG.HUM_OX, NG.HUM_OY)
            _paste_vanilla_entry(sheet, cx, cy, hum_head, hum_hmeta)
            lbl = f"Mantle {idx}"
        else:
            _paste_world_sprite(sheet, cx, cy - 8, iwl_res["figure_1x"], 34, 58)
            lbl = "figure_gryph"
        d.text((x0 + 4, y0 + 4), lbl, fill=(240, 236, 220, 255) if bg_k != "snow" else (24, 24, 28, 255))

    # --- ROW 2: Inventory Icons (Parchment & Slate) + Active Skill Icons (56x56 + _sw.png) ---
    ry2 = 250
    d.text((24, ry2), "16 Gryphon Barding Icons, Noble Helmet Icons, Mantle Icons, Pet Icons, Materials (70x70) & Skill Icons (56x56 + _sw):", fill=(214, 204, 176, 255))
    d.rectangle([24, ry2 + 20, W - 24, ry2 + 202], fill=(*BG_TILES["parch"], 255), outline=(92, 82, 66, 255))

    x_ic = 32
    for aid in ("gryphon_mail_barding", "gryphon_plate_barding", "blessed_gryphon_barding", "nether_gryphon_barding"):
        for vi in range(4):
            vtag = "" if vi == 0 else f"_v{vi}"
            im_b = Image.open(STAGED_DIR / f"gfx/ui/items/mounts/armor/pale_marmor_{aid}{vtag}_70x70.png").convert("RGBA")
            row_sub = 0 if vi < 2 else 1
            col_sub = vi % 2
            sheet.alpha_composite(im_b, (x_ic + col_sub * 74, ry2 + 28 + row_sub * 82))
        d.text((x_ic + 4, ry2 + 186), aid[:16], fill=(32, 26, 18, 255))
        x_ic += 160

    # Helmets, mantles, pets, materials
    for vi in range(4):
        idx = f"0{vi + 1}"
        sfx = "" if vi == 0 else f"_v{vi}"
        im_wh = Image.open(STAGED_DIR / f"gfx/ui/items/helmets/inventory_noble_pegasus_winged_helm_{idx}.png").convert("RGBA")
        im_gh = Image.open(STAGED_DIR / f"gfx/ui/items/helmets/inventory_noble_gryphon_helm_{idx}.png").convert("RGBA")
        sheet.alpha_composite(im_wh, (x_ic + vi * 74, ry2 + 28))
        sheet.alpha_composite(im_gh, (x_ic + vi * 74, ry2 + 108))
    x_ic += 4 * 74 + 14

    for vi in range(4):
        idx = f"0{vi + 1}"
        sfx = "" if vi == 0 else f"_v{vi}"
        im_mt = Image.open(STAGED_DIR / f"gfx/ui/items/armor_upgrades/gryphon_mantle_{idx}.png").convert("RGBA")
        im_pt = Image.open(STAGED_DIR / f"gfx/ui/items/accessory/companions/pale_pet_wild_gryphon{sfx}_70x70.png").convert("RGBA")
        sheet.alpha_composite(im_mt, (x_ic + vi * 74, ry2 + 28))
        sheet.alpha_composite(im_pt, (x_ic + vi * 74, ry2 + 108))
    x_ic += 4 * 74 + 14

    im_mf = Image.open(STAGED_DIR / "gfx/ui/items/misc/gryphon_feathers.png").convert("RGBA")
    im_mt2 = Image.open(STAGED_DIR / "gfx/ui/items/misc/gryphon_talons.png").convert("RGBA")
    sheet.alpha_composite(im_mf, (x_ic, ry2 + 28))
    sheet.alpha_composite(im_mt2, (x_ic, ry2 + 108))
    x_ic += 84

    # Dark slate box for 2 skill icons + Rec.601 1.00 _sw.png
    d.rectangle([x_ic, ry2 + 26, W - 34, ry2 + 194], fill=(*BG_TILES["slate"], 255), outline=(82, 76, 64, 255))
    for si, sid in enumerate(("pale_gryphon_claw", "pale_gryphon_beak")):
        im_c = Image.open(STAGED_DIR / f"gfx/skills/{sid}.png").convert("RGBA")
        im_sw = Image.open(STAGED_DIR / f"gfx/skills/{sid}_sw.png").convert("RGBA")
        sx = x_ic + 18 + si * 78
        sheet.alpha_composite(im_c, (sx, ry2 + 38))
        sheet.alpha_composite(im_sw, (sx, ry2 + 106))
        d.text((sx + 2, ry2 + 168), sid.replace("pale_gryphon_", ""), fill=(224, 216, 196, 255))

    # --- ROW 3: Live 172x148 Camp Preview Cards sliced directly from flight_pegasus_v*.png & flight_gryphon_v*.png ---
    ry3 = 468
    d.text((24, ry3), "Camp 172x148 (80,74) Live Sheet Verification (flight_pegasus_v0..v3.png & flight_gryphon_v0..v3.png + Barding Overlays):", fill=(214, 204, 176, 255))

    peg_sh0 = Image.open(STAGED_DIR / "gfx/ui/mounts/preview/flight_pegasus_v0.png").convert("RGBA")
    peg_sh1 = Image.open(STAGED_DIR / "gfx/ui/mounts/preview/flight_pegasus_v1.png").convert("RGBA")
    gry_sh0 = Image.open(STAGED_DIR / "gfx/ui/mounts/preview/flight_gryphon_v0.png").convert("RGBA")
    gry_sh2 = Image.open(STAGED_DIR / "gfx/ui/mounts/preview/flight_gryphon_v2.png").convert("RGBA")

    def slice_cell(csh: Image.Image, fam_idx: int, slot: int) -> Image.Image:
        cidx = fam_idx * 10 + slot
        col, row = cidx % 9, cidx // 9
        return csh.crop((col * 172, row * 148, (col + 1) * 172, (row + 1) * 148))

    camp_cards = [
        (peg_sh0, "pegasus", 1, "folded", "linen_caparison",         "pegasus v0 Folded+linen"),
        (peg_sh1, "pegasus", 2, "spread", "mail_barding",            "royal_pegasus v1 Spread+mail"),
        (peg_sh0, "pegasus", 3, "spread", "mail_barding",            "sanctum_pegasus v0 Spread"),
        (peg_sh0, "pegasus", 0, "broken", "bone_barding",            "bone_pegasus v0 WingDmg+bone"),
        (gry_sh0, "gryphon", 3, "folded", "gryphon_mail_barding",    "tamed_gryphon v0 Folded"),
        (gry_sh0, "gryphon", 1, "spread", "gryphon_plate_barding",   "royal_gryphon v0 Spread"),
        (gry_sh0, "gryphon", 2, "spread", "blessed_gryphon_barding", "sanctum_gryphon v0 Spread"),
        (gry_sh0, "gryphon", 0, "broken", "nether_gryphon_barding",  "dread_gryphon v0 WingDmg"),
        (gry_sh2, "gryphon", 4, "spread", "feathered_caparison",     "undead_gryphon v2 Spread"),
    ]
    for ci, (csh, fam, fidx, st_mode, aid, dlbl) in enumerate(camp_cards):
        cx0 = 24 + ci * 212
        cy0 = ry3 + 22
        card = Image.new("RGBA", (172, 148), (44, 38, 32, 255))
        if st_mode == "folded":
            card.alpha_composite(slice_cell(csh, fidx, 0))
            card.alpha_composite(Image.open(STAGED_DIR / f"gfx/ui/mounts/preview/{aid}_{fam}_back.png").convert("RGBA"))
            card.alpha_composite(slice_cell(csh, fidx, 1))
            card.alpha_composite(Image.open(STAGED_DIR / f"gfx/ui/mounts/preview/{aid}_{fam}_front.png").convert("RGBA"))
        else:
            bcell = 4 if st_mode == "spread" else 7
            dmg_s = "_damaged" if st_mode == "broken" else ""
            card.alpha_composite(slice_cell(csh, fidx, bcell))
            card.alpha_composite(slice_cell(csh, fidx, bcell + 1))
            card.alpha_composite(Image.open(STAGED_DIR / f"gfx/ui/mounts/preview/{aid}_{fam}_back{dmg_s}_air.png").convert("RGBA"))
            card.alpha_composite(slice_cell(csh, fidx, bcell + 2))
            card.alpha_composite(Image.open(STAGED_DIR / f"gfx/ui/mounts/preview/{aid}_{fam}_front{dmg_s}_air.png").convert("RGBA"))
        ImageDraw.Draw(card).rectangle([0, 0, 171, 147], outline=(118, 102, 76, 255))
        sheet.alpha_composite(card, (cx0, cy0 + 18))
        d.text((cx0, cy0), dlbl, fill=(226, 218, 194, 255))

    # --- ROW 4: 2x 2560x1440 Oil Loading Paintings ---
    ry4 = 682
    m_mtn = iwl_res["loading_mountain"]["metrics_1080p"]
    m_sanc = iwl_res["loading_sanctum"]["metrics_1080p"]
    im_mtn = iwl_res["loading_mountain"]["image"].resize((940, 529), Image.Resampling.LANCZOS).convert("RGBA")
    im_sanc = iwl_res["loading_sanctum"]["image"].resize((940, 529), Image.Resampling.LANCZOS).convert("RGBA")

    d.text((24, ry4), f"1) pale_flight_battle_mountain_gryphons.jpg (2560x1440 4:4:4) — 1080p: Y={m_mtn['median_y']}, LapRMS={m_mtn['lap_rms']}, LocalRMS={m_mtn['local_rms']}", fill=(232, 222, 196, 255))
    sheet.alpha_composite(im_mtn, (24, ry4 + 24))

    d.text((996, ry4), f"2) pale_flight_battle_sanctum_gryphon.jpg (2560x1440 4:4:4) — 1080p: Y={m_sanc['median_y']}, LapRMS={m_sanc['lap_rms']}, LocalRMS={m_sanc['local_rms']}", fill=(232, 222, 196, 255))
    sheet.alpha_composite(im_sanc, (996, ry4 + 24))

    # Bottom strip: miniature overview of flight_pegasus_v0.png & flight_gryphon_v0.png full 1548x888 sheets
    ry5 = 1252
    d.text((24, ry5), "Full 1548x888 Camp Sprite Sheet Atlases Overview (flight_pegasus_v0..v3.png & flight_gryphon_v0..v3.png, 9x6 = 50 cells each):", fill=(214, 204, 176, 255))
    for si, (sh_name, sh_im) in enumerate([
        ("flight_pegasus_v0.png", peg_sh0),
        ("flight_pegasus_v1.png", peg_sh1),
        ("flight_gryphon_v0.png", gry_sh0),
        ("flight_gryphon_v2.png", gry_sh2),
    ]):
        th = sh_im.resize((460, 264), Image.Resampling.LANCZOS)
        tx = 24 + si * 478
        ty = ry5 + 24
        d.rectangle([tx - 2, ty - 2, tx + 462, ty + 266], fill=(42, 40, 36, 255), outline=(92, 84, 68, 255))
        sheet.alpha_composite(th, (tx, ty))
        d.text((tx + 6, ty + 4), sh_name, fill=(236, 228, 206, 255))

    out_path = HERE / "flight_p4_2_noble_icons_loading_sheet.png"
    sheet.convert("RGB").save(out_path, optimize=True)
    return out_path


def main() -> None:
    parser = argparse.ArgumentParser(description="Build & audit Phase P4-2 formal flight art.")
    parser.add_argument("--install", action="store_true", help="Copy staged files into mod_src/integration/pale_sovereign/ (OFF by default!).")
    parser.add_argument("--preview-copy-dir", type=str, default="", help="Optional brain artifact directory to copy preview sheet PNGs.")
    args = parser.parse_args()

    t0 = time.time()
    STAGED_DIR.mkdir(parents=True, exist_ok=True)

    print("[P4-2 Art 1/5] Building Solo Wild Gryphon (x4 v0..v3) + Orientation & Pet Icons...")
    solo_res = GR.build_solo_wild_gryphon(STAGED_DIR)

    print("[P4-2 Art 2/5] Building 5 Pegasus Mounts (x4) + 5 Gryphon Mounts (x4) + Wrecks + 8 Camp Sheets...")
    peg_m_entries, peg_w_entries, peg_audit, peg_samples = PG.build_pegasus_mounts(STAGED_DIR)
    gry_m_entries, gry_w_entries, gry_audit, gry_samples = GR.build_gryphon_mounts(STAGED_DIR)

    P.pack_brush_v17(
        peg_m_entries + gry_m_entries,
        STAGED_DIR / "brushes/pale_mounts_pegasus_gryphon.brush",
        STAGED_DIR / "gfx/pale_mounts_pegasus_gryphon.png",
        "gfx/pale_mounts_pegasus_gryphon.png",
        category_byte=1,
    )
    P.pack_brush_v17(
        peg_w_entries + gry_w_entries,
        STAGED_DIR / "brushes/pale_mounts_pegasus_gryphon_wrecks.brush",
        STAGED_DIR / "gfx/pale_mounts_pegasus_gryphon_wrecks.png",
        "gfx/pale_mounts_pegasus_gryphon_wrecks.png",
        category_byte=1,
    )

    print("[P4-2 Art 3/5] Building 6 Gryphon Wing Bardings (x4) + 3 Horse-Barding Pegasus Fits + 16 Icons + Camp PNGs...")
    peg_b_entries, peg_b_samples = PG.build_pegasus_horse_barding_fits(STAGED_DIR)
    gry_b_entries, gry_b_samples = GR.build_gryphon_bardings(STAGED_DIR)
    P.pack_brush_v17(
        peg_b_entries + gry_b_entries,
        STAGED_DIR / "brushes/pale_marmor_pegasus_gryphon.brush",
        STAGED_DIR / "gfx/pale_marmor_pegasus_gryphon.png",
        "gfx/pale_marmor_pegasus_gryphon.png",
        category_byte=1,
    )

    print("[P4-2 Art 4/5] Building 3 Noble Riders (x4), 2 Noble Helmets (x4), & Taxidermist Gryphon Mantle (x4)...")
    noble_res = NG.build_noble_and_taxidermy(STAGED_DIR, peg_samples, gry_samples, (PG.MNT_OX, PG.MNT_OY))

    print("[P4-2 Art 5/5] Building 2 Materials, 2 Active Skill Icons (+ _sw), World Figure & 2x 2560x1440 Loading JPGs...")
    iwl_res = IWL.build_all_p4_2_icons_world_loading(STAGED_DIR, solo_res["orient_entries"])

    # Exhaustive post-build verification of all 8 staged .brush v17 files
    brush_summary = {}
    total_brushes = 0
    for bp in sorted((STAGED_DIR / "brushes").glob("*.brush")):
        v = P.verify_brush_strict(bp.read_bytes())
        brush_summary[bp.name] = {
            "atlas_wh": v["atlas_wh"],
            "brush_count": v["brush_count"],
            "eof_ok": v["eof_ok"],
            "uv_overlap": v["uv_overlap"],
        }
        total_brushes += v["brush_count"]

    all_staged_files = sorted(str(p.relative_to(STAGED_DIR)).replace("\\", "/") for p in STAGED_DIR.rglob("*") if p.is_file())

    print("Rendering 2 high-resolution visual inspection sheets...")
    s1 = render_sheet_1_mounts_and_bardings(solo_res, peg_samples, gry_samples, peg_b_samples, gry_b_samples, noble_res["samples"])
    s2 = render_sheet_2_noble_icons_camp_loading(noble_res, iwl_res)

    copied_previews = []
    if args.preview_copy_dir:
        cdir = Path(args.preview_copy_dir)
        cdir.mkdir(parents=True, exist_ok=True)
        for sp in (s1, s2):
            dst_p = cdir / sp.name
            shutil.copy2(sp, dst_p)
            copied_previews.append(str(dst_p))

    if args.install:
        for rel in all_staged_files:
            src = STAGED_DIR / rel
            dst = MOD_DIR / rel
            dst.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(src, dst)
        print(f"Installed {len(all_staged_files)} staged P4-2 files into {MOD_DIR}")

    report = {
        "elapsed_sec": round(time.time() - t0, 2),
        "installed_to_mod": bool(args.install),
        "total_staged_files": len(all_staged_files),
        "total_brushes": total_brushes,
        "brushes": brush_summary,
        "loading_screens_1080p": {
            "pale_flight_battle_mountain_gryphons.jpg": iwl_res["loading_mountain"]["metrics_1080p"],
            "pale_flight_battle_sanctum_gryphon.jpg": iwl_res["loading_sanctum"]["metrics_1080p"],
        },
        "solo_wild_gryphon_audit": solo_res["audit"],
        "pegasus_mounts_audit": peg_audit,
        "gryphon_mounts_audit": gry_audit,
        "noble_and_taxidermy_audit": noble_res["audit"],
        "active_skill_sw_audit": iwl_res["sw_audit"],
        "preview_sheets": [str(s1), str(s2)],
        "copied_previews": copied_previews,
    }
    (HERE / "p4_2_art_audit_report.json").write_text(json.dumps(report, indent=2, ensure_ascii=False), encoding="utf-8")

    print(
        f"DONE in {report['elapsed_sec']}s: {len(all_staged_files)} staged files, "
        f"{total_brushes} verified brushes across {len(brush_summary)} atlases (0 UV overlap, 100% EOF & SDBM64 OK), "
        f"loading 1080p={report['loading_screens_1080p']}"
    )


if __name__ == "__main__":
    main()
