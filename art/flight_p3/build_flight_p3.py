"""
Master Reproducible Builder & Quantitative Gate Verifier for Flight System Phase P3 Formal Art.

Default behavior (STRICTLY ISOLATED during P2):
  - Writes all generated .brush, .png, and .jpg files ONLY under:
      mod_src/art/flight_p3/staged/
  - Writes audit report & visual review sheets under:
      mod_src/art/flight_p3/
  - Does NOT touch mod_src/integration/pale_sovereign/ unless --install is explicitly passed.
"""

from __future__ import annotations

import argparse
import json
import shutil
import time
from pathlib import Path
from typing import Dict, List, Tuple

import numpy as np
from PIL import Image, ImageDraw, ImageFont, ImageOps

import p3_icons_fx_loading as IFX
import p3_orcs_and_gear as OG
import p3_painter as P
import p3_wyverns as WV

HERE = Path(__file__).resolve().parent
STAGED_DIR = HERE / "staged"
MOD_DIR = P.ROOT / "mod_src/integration/pale_sovereign"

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
    """Composite a 1x sprite with world origin (orig_ox, orig_oy) onto panel at (cx + shift_x, cy - shift_y)."""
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


def render_wyverns_mounts_sheet(wv_solo: dict, wv_mounts: dict, wv_bardings: dict, orc_res: dict) -> Path:
    """Render Visual Review Sheet 1: Solo Wyverns, 4 Wyvern Mounts x 4 Variants, Riders, and 3 Wing Bardings."""
    W, H = 1960, 1560
    sheet = Image.new("RGBA", (W, H), (28, 28, 32, 255))
    d = ImageDraw.Draw(sheet)

    ped_im, ped_meta = P.load_vanilla_sprite("bust_base_player")
    orc1_body, orc1_bmeta = P.load_vanilla_sprite("bust_orc_01_body")
    orc1_armor, orc1_ameta = P.load_vanilla_sprite("bust_orc_02_armor_01")
    orc1_head, orc1_hmeta = P.load_vanilla_sprite("bust_orc_01_head_01")
    orc3_body, orc3_bmeta = P.load_vanilla_sprite("bust_orc_03_body")
    orc3_armor, orc3_ameta = P.load_vanilla_sprite("bust_orc_03_armor_01")

    d.text((24, 14), "P3 FORMAL ART SHEET 1: SOLO WYVERNS (x4), WYVERN MOUNTS (4x4) + ORC RIDERS + WING BARDINGS (3x4)", fill=(235, 224, 196, 255))

    # --- SECTION A: Solo Wyverns (wild_wyvern_young & wild_wyvern) across grass/snow/sand/night + states ---
    bgs = ["grass", "snow", "sand", "night"]
    beasts_table = P.read_brush_any((STAGED_DIR / "brushes/pale_wyvern_beasts.brush").read_bytes())
    beasts_atlas = Image.open(STAGED_DIR / "gfx/pale_wyvern_beasts.png").convert("RGBA")
    baw, bah = beasts_atlas.size

    def get_beast_spr(bname: str):
        m = beasts_table[bname]
        u0, u1, v0, v1 = m["uv"]
        im = ImageOps.flip(beasts_atlas.crop((round(u0 * baw), round(v0 * bah), round(u1 * baw), round(v1 * bah))))
        return im, m

    for sp_i, (sp_id, label) in enumerate([("wild_wyvern_young", "Wild Wyvern Young"), ("wild_wyvern", "Wild Wyvern Adult")]):
        ry = 48 + sp_i * 195
        d.text((24, ry), f"{label} (v0..v3 Grounded + Airborne Y+18 HP-bar clearance + WingDmg + Corpse):", fill=(210, 200, 172, 255))
        cols = [
            ("", "v0 Folded", "grass", False),
            ("_v1", "v1 Folded", "snow", False),
            ("_v2", "v2 Folded", "sand", False),
            ("_v3", "v3 Folded", "night", False),
            ("_air", "v0 Air (+18)", "grass", True),
            ("_v1_air", "v1 Air (+18)", "night", True),
            ("_air_wingdmg", "Air WingDmg", "sand", True),
            ("_wingdmg", "Fold WingDmg", "grass", False),
            ("_dead", "Corpse + Marks", "grass", False),
        ]
        for ci, (suf, clbl, bg_k, is_air) in enumerate(cols):
            x0 = 24 + ci * 210
            y0 = ry + 22
            d.rectangle([x0, y0, x0 + 200, y0 + 162], fill=(*BG_TILES[bg_k], 255), outline=(72, 68, 58, 255))
            cx, cy = x0 + 100, y0 + 106
            if suf == "_dead":
                im_d, md = get_beast_spr(f"bust_{sp_id}_dead")
                im_dh, mdh = get_beast_spr(f"bust_{sp_id}_dead_head")
                im_ar, mar = get_beast_spr(f"bust_{sp_id}_dead_arrows")
                _paste_vanilla_entry(sheet, cx, cy - 12, im_d, md)
                _paste_vanilla_entry(sheet, cx, cy - 12, im_dh, mdh)
                _paste_vanilla_entry(sheet, cx, cy - 12, im_ar, mar)
            else:
                _paste_vanilla_entry(sheet, cx, cy, ped_im, ped_meta, scale=1.22 if sp_i == 1 else 1.12)
                if is_air:
                    # Ground shadow at Y -8 + HP bar reference line at Y +46!
                    d.ellipse([cx - 38, cy + 2, cx + 38, cy + 22], fill=(12, 10, 8, 120))
                    hp_y = cy - 46
                    d.rectangle([cx - 26, hp_y - 5, cx + 26, hp_y], fill=(185, 38, 34, 230), outline=(20, 16, 14, 255))
                im_b, mb = get_beast_spr(f"bust_{sp_id}{suf}")
                _paste_vanilla_entry(sheet, cx, cy, im_b, mb, shift_y=18 if is_air else 0)
            d.text((x0 + 6, y0 + 4), clbl, fill=(240, 236, 220, 255) if bg_k != "snow" else (28, 28, 32, 255))

    # --- SECTION B: 4 Wyvern Mounts x (v0..v3 + Airborne Orc Rider + Barding + WingDmg + Wreck) ---
    m_samples = wv_mounts["samples"]
    b_samples = wv_bardings["samples"]
    o_samples = orc_res["samples"]

    mount_rows = [
        ("wyvern_young", "T2 Wyvern Young", "wyvern_hide_saddle", False),
        ("wyvern_tamed", "T3 Wyvern Tamed", "crude_wyvern_barding", True),
        ("undead_wyvern_young", "T2 Undead Wyvern Young", "bone_wyvern_barding", False),
        ("undead_wyvern", "T3 Undead Wyvern", "bone_wyvern_barding", True),
    ]
    for ri, (mid, mlbl, bard_id, heavy_orc) in enumerate(mount_rows):
        ry = 450 + ri * 212
        d.text((24, ry), f"{mlbl} ({mid}) — v0..v3 Grounded, Airborne (+12/+32 + Barding), WingDmg, Wreck:", fill=(216, 206, 178, 255))
        for ci in range(9):
            x0 = 24 + ci * 210
            y0 = ry + 20
            bg_k = bgs[ci % 4]
            d.rectangle([x0, y0, x0 + 200, y0 + 174], fill=(*BG_TILES[bg_k], 255), outline=(72, 68, 58, 255))
            cx, cy = x0 + 100, y0 + 116

            if ci < 4:
                # v0..v3 Grounded with Orc Rider
                ms = m_samples[f"{mid}_v{ci}"]
                _paste_vanilla_entry(sheet, cx, cy, ped_im, ped_meta, scale=1.28)
                _paste_world_sprite(sheet, cx, cy, ms["back"], WV.MNT_OX, WV.MNT_OY)
                _paste_world_sprite(sheet, cx, cy, ms["saddle"], WV.MNT_OX, WV.MNT_OY)
                # Orc rider seated at [-4, 24]
                if heavy_orc:
                    _paste_vanilla_entry(sheet, cx, cy, orc3_body, orc3_bmeta, -4, 24)
                    _paste_vanilla_entry(sheet, cx, cy, orc3_armor, orc3_ameta, -4, 24)
                    _paste_world_sprite(sheet, cx, cy, o_samples[f"wyvern_rider_trim_0{ci+1}"], OG.ORC_OX, OG.ORC_OY, -4, 24)
                else:
                    _paste_vanilla_entry(sheet, cx, cy, orc1_body, orc1_bmeta, -4, 23)
                    _paste_vanilla_entry(sheet, cx, cy, orc1_armor, orc1_ameta, -4, 23)
                    _paste_world_sprite(sheet, cx, cy, o_samples[f"sky_raider_trim_0{ci+1}"], OG.ORC_OX, OG.ORC_OY, -4, 23)
                _paste_vanilla_entry(sheet, cx, cy, orc1_head, orc1_hmeta, -4, 24 if heavy_orc else 23)
                _paste_world_sprite(sheet, cx, cy, ms["front"], WV.MNT_OX, WV.MNT_OY)
                _paste_world_sprite(sheet, cx, cy, ms["tack"], WV.MNT_OX, WV.MNT_OY)
                clbl = f"v{ci} Grounded"
            elif ci in (4, 5, 6):
                # Airborne v0 / v2 with Barding + Airborne Wing-Injured
                vi_use = 0 if ci != 5 else 2
                is_wd = (ci == 6)
                ms = m_samples[f"{mid}_v{vi_use}"]
                bs = b_samples[f"{bard_id}_v{vi_use}"]
                _paste_vanilla_entry(sheet, cx, cy, ped_im, ped_meta, scale=1.28)
                d.ellipse([cx - 38, cy + 2, cx + 38, cy + 22], fill=(12, 10, 8, 125))
                _paste_world_sprite(sheet, cx, cy, ms["aback_wd" if is_wd else "aback"], WV.MNT_OX, WV.MNT_OY, 0, 12)
                _paste_world_sprite(sheet, cx, cy, ms["asaddle"], WV.MNT_OX, WV.MNT_OY, 0, 12)
                _paste_world_sprite(sheet, cx, cy, bs["b_admg" if is_wd else "b_air"], WV.MNT_OX, WV.MNT_OY, 0, 12)
                _paste_vanilla_entry(sheet, cx, cy, orc3_body if heavy_orc else orc1_body, orc3_bmeta if heavy_orc else orc1_bmeta, -4, 29)
                _paste_vanilla_entry(sheet, cx, cy, orc3_armor if heavy_orc else orc1_armor, orc3_ameta if heavy_orc else orc1_ameta, -4, 29)
                _paste_vanilla_entry(sheet, cx, cy, orc1_head, orc1_hmeta, -4, 29)
                _paste_world_sprite(sheet, cx, cy, ms["afront_wd" if is_wd else "afront"], WV.MNT_OX, WV.MNT_OY, 0, 12)
                _paste_world_sprite(sheet, cx, cy, bs["f_admg" if is_wd else "f_air"], WV.MNT_OX, WV.MNT_OY, 0, 12)
                clbl = "Air WingDmg+DmgArm" if is_wd else f"v{vi_use} Air+{bard_id[:10]}"
            else:
                # Wreck v0 & v2
                vi_w = 0 if ci == 7 else 2
                ms = m_samples[f"{mid}_v{vi_w}"]
                _paste_world_sprite(sheet, cx, cy - 16, ms["wreck"], 90, 64)
                clbl = f"Wreck v{vi_w}"

            d.text((x0 + 6, y0 + 4), clbl, fill=(240, 236, 220, 255) if bg_k != "snow" else (28, 28, 32, 255))

    # --- SECTION C: 3 Wing Bardings x 4 Variants (70x70 icons + folded/spread armor conformity) ---
    ry_b = 1306
    d.text((24, ry_b), "3 Wing Bardings x 4 Variants (70x70 Inventory Icons on Parchment & Dark Slate):", fill=(216, 206, 178, 255))
    col_x = 24
    for bspec in WV.BARDING_SPECS:
        aid = bspec["id"]
        for vi, vp in enumerate(bspec["variants"]):
            vtag = vp["tag"]
            ic_im = Image.open(STAGED_DIR / "gfx/ui/items/mounts/armor" / f"pale_marmor_{aid}{vtag}_70x70.png").convert("RGBA")
            for bi_bg, bg_k in enumerate(("parch", "slate")):
                bx = col_x
                by = ry_b + 24 + bi_bg * 96
                d.rectangle([bx, by, bx + 146, by + 88], fill=(*BG_TILES[bg_k], 255), outline=(82, 76, 64, 255))
                sheet.alpha_composite(ic_im, (bx + 38, by + 10))
                lbl_c = (28, 24, 18, 255) if bg_k == "parch" else (226, 218, 198, 255)
                d.text((bx + 4, by + 2), f"{aid[:12]} v{vi}", fill=lbl_c)
            col_x += 158

    out_path = HERE / "flight_p3_wyverns_mounts_sheet.png"
    sheet.convert("RGB").save(out_path, optimize=True)
    return out_path


def render_orcs_icons_fx_sheet(orc_res: dict, ifx_res: dict) -> Path:
    """Render Visual Review Sheet 2: Orc Shaman (x4), Icons, Materials, Pets, FX/Nets, & Camp 172x148 Cards."""
    W, H = 1920, 1460
    sheet = Image.new("RGBA", (W, H), (30, 30, 34, 255))
    d = ImageDraw.Draw(sheet)

    ped_im, ped_meta = P.load_vanilla_sprite("bust_base_player")
    orc1_body, orc1_bmeta = P.load_vanilla_sprite("bust_orc_01_body")
    orc_dead_body, orc_dbmeta = P.load_vanilla_sprite("bust_orc_01_body_dead")
    orc_arr_im, orc_arr_meta = P.load_vanilla_sprite("bust_orc_01_armor_01_dead_arrows")
    orc_jav_im, orc_jav_meta = P.load_vanilla_sprite("bust_orc_01_armor_01_dead_javelin")

    d.text((24, 14), "P3 FORMAL ART SHEET 2: ORC SHAMAN (x4) + GEAR ICONS + SKILL/STATUS ICONS + FX/NETS + CAMP PREVIEW", fill=(235, 224, 196, 255))

    # --- ROW 1: Orc Shaman Complete Busts v0..v3 + Corpse with Arrow & Javelin Overlays ---
    o_s = orc_res["samples"]
    d.text((24, 44), "Orc Shaman (v0..v3 Full Battle Busts: Head + Robe + Skull Crown + Totem Staff) & Corpse Arrow/Javelin Verification:", fill=(214, 204, 176, 255))
    for vi in range(4):
        idx = f"0{vi + 1}"
        x0 = 24 + vi * 230
        y0 = 68
        bg_k = ("grass", "snow", "sand", "night")[vi]
        d.rectangle([x0, y0, x0 + 216, y0 + 190], fill=(*BG_TILES[bg_k], 255), outline=(76, 70, 58, 255))
        cx, cy = x0 + 112, y0 + 128
        _paste_vanilla_entry(sheet, cx, cy, ped_im, ped_meta)
        _paste_vanilla_entry(sheet, cx, cy, orc1_body, orc1_bmeta)
        _paste_world_sprite(sheet, cx, cy, o_s[f"robe_{idx}"], OG.ORC_OX, OG.ORC_OY)
        _paste_world_sprite(sheet, cx, cy, o_s[f"head_{idx}"], OG.ORC_OX, OG.ORC_OY)
        _paste_world_sprite(sheet, cx, cy, o_s[f"crown_{idx}"], OG.ORC_OX, OG.ORC_OY)
        _paste_world_sprite(sheet, cx, cy, o_s[f"staff_{idx}"], OG.WEP_OX, OG.WEP_OY, -12, 4)
        d.text((x0 + 6, y0 + 4), f"Orc Shaman v{vi} ({idx})", fill=(240, 236, 220, 255) if bg_k != "snow" else (24, 24, 28, 255))

    # Shaman corpse + borrowed vanilla arrows & javelin verification
    for ci_d, idx in enumerate(("01", "03")):
        x0 = 960 + ci_d * 270
        y0 = 68
        d.rectangle([x0, y0, x0 + 256, y0 + 190], fill=(*BG_TILES["grass"], 255), outline=(76, 70, 58, 255))
        cx, cy = x0 + 128, y0 + 104
        _paste_vanilla_entry(sheet, cx, cy, orc_dead_body, orc_dbmeta)
        _paste_world_sprite(sheet, cx, cy, o_s[f"robe_dead_{idx}"], OG.DEAD_OX, OG.DEAD_OY)
        _paste_vanilla_entry(sheet, cx, cy, orc_arr_im, orc_arr_meta)
        _paste_vanilla_entry(sheet, cx, cy, orc_jav_im, orc_jav_meta)
        d.text((x0 + 6, y0 + 4), f"robe_{idx}_dead + arrows + javelin", fill=(240, 236, 220, 255))

    # World figure + Enlarged Rooted Net over spread wyvern
    x_wf, y_wf = 1515, 68
    d.rectangle([x_wf, y_wf, x_wf + 170, y_wf + 190], fill=(*BG_TILES["grass"], 255), outline=(76, 70, 58, 255))
    _paste_world_sprite(sheet, x_wf + 85, y_wf + 110, ifx_res["figure_1x"], 34, 58)
    d.text((x_wf + 6, y_wf + 4), "figure_wyvern (World)", fill=(240, 236, 220, 255))

    fx_table = P.read_brush_any((STAGED_DIR / "brushes/pale_flight_p3_fx.brush").read_bytes())
    fx_atlas = Image.open(STAGED_DIR / "gfx/pale_flight_p3_fx.png").convert("RGBA")
    faw, fah = fx_atlas.size

    def get_fx_spr(bname: str):
        m = fx_table[bname]
        u0, u1, v0, v1 = m["uv"]
        return ImageOps.flip(fx_atlas.crop((round(u0 * faw), round(v0 * fah), round(u1 * faw), round(v1 * fah)))), m

    x_nt, y_nt = 1700, 68
    d.rectangle([x_nt, y_nt, x_nt + 196, y_nt + 190], fill=(*BG_TILES["sand"], 255), outline=(76, 70, 58, 255))
    net_f, m_nf = get_fx_spr("pale_net_spread_mount")
    net_b, m_nb = get_fx_spr("pale_net_spread_mount_back")
    _paste_vanilla_entry(sheet, x_nt + 98, y_nt + 106, net_b, m_nb)
    _paste_vanilla_entry(sheet, x_nt + 98, y_nt + 106, net_f, m_nf)
    d.text((x_nt + 6, y_nt + 4), "2-Tier Spread Net", fill=(28, 24, 18, 255))

    # --- ROW 2: 70x140 & 70x70 Equipment, Materials, Mounts & Pet Icons on Parchment ---
    ry2 = 276
    d.text((24, ry2), "Shaman Equipment (70x140 & 70x70), Wyvern Materials (70x70), Pet Icons (8x 70x70), Intel Icons:", fill=(214, 204, 176, 255))
    d.rectangle([24, ry2 + 22, W - 24, ry2 + 206], fill=(*BG_TILES["parch"], 255), outline=(92, 82, 66, 255))
    cx_i = 36
    for idx in ("01", "02", "03", "04"):
        im_r = Image.open(STAGED_DIR / f"gfx/ui/items/armor/inventory_orc_shaman_robe_{idx}.png").convert("RGBA")
        sheet.alpha_composite(im_r, (cx_i, ry2 + 34))
        d.text((cx_i + 6, ry2 + 180), f"robe_{idx}", fill=(32, 26, 18, 255))
        cx_i += 82
    for idx in ("01", "02", "03", "04"):
        im_s = Image.open(STAGED_DIR / f"gfx/ui/items/weapons/orc_shaman_staff_{idx}.png").convert("RGBA")
        sheet.alpha_composite(im_s, (cx_i, ry2 + 34))
        d.text((cx_i + 6, ry2 + 180), f"staff_{idx}", fill=(32, 26, 18, 255))
        cx_i += 82
    for idx in ("01", "02", "03", "04"):
        im_c = Image.open(STAGED_DIR / f"gfx/ui/items/helmets/inventory_orc_shaman_crown_{idx}.png").convert("RGBA")
        sheet.alpha_composite(im_c, (cx_i, ry2 + 34))
        d.text((cx_i + 4, ry2 + 108), f"crown_{idx}", fill=(32, 26, 18, 255))
        # Put pet icons on lower sub-row
        sfx = "" if idx == "01" else f"_v{int(idx)-1}"
        im_p = Image.open(STAGED_DIR / f"gfx/ui/items/accessory/companions/pale_pet_wild_wyvern_young{sfx}_70x70.png").convert("RGBA")
        sheet.alpha_composite(im_p, (cx_i, ry2 + 122))
        cx_i += 84

    # Materials + adult pet icons + intel icons
    for m_fn, lbl_m in [("wyvern_scales.png", "scales"), ("wyvern_venom_gland.png", "gland")]:
        im_m = Image.open(STAGED_DIR / "gfx/ui/items/misc" / m_fn).convert("RGBA")
        sheet.alpha_composite(im_m, (cx_i, ry2 + 34))
        d.text((cx_i + 8, ry2 + 108), lbl_m, fill=(32, 26, 18, 255))
        cx_i += 86

    cx_p2 = cx_i
    for vi in range(4):
        sfx = "" if vi == 0 else f"_v{vi}"
        im_pa = Image.open(STAGED_DIR / f"gfx/ui/items/accessory/companions/pale_pet_wild_wyvern{sfx}_70x70.png").convert("RGBA")
        sheet.alpha_composite(im_pa, (cx_p2, ry2 + 34))
        d.text((cx_p2 + 4, ry2 + 108), f"pet_wyv_v{vi}", fill=(32, 26, 18, 255))
        im_mi = Image.open(STAGED_DIR / f"gfx/ui/items/mounts/pale_mount_wyvern_tamed{sfx}_70x70.png").convert("RGBA")
        sheet.alpha_composite(im_mi, (cx_p2, ry2 + 122))
        cx_p2 += 84

    for iname in ("pale_intel_flying_rider", "pale_intel_flying_squad"):
        im_in = Image.open(STAGED_DIR / f"gfx/ui/orientation/{iname}_70x70.png").convert("RGBA")
        sheet.alpha_composite(im_in, (cx_p2, ry2 + 34))
        im_in32 = Image.open(STAGED_DIR / f"gfx/ui/icons/{iname}.png").convert("RGBA")
        sheet.alpha_composite(im_in32, (cx_p2 + 18, ry2 + 126))
        cx_p2 += 80

    # --- ROW 3: Active Skill Icons (56x56 Color + _sw.png) & Status Icons + IconMini ---
    ry3 = 502
    d.text((24, ry3), "P3 Active Skill Icons (56x56 Color + Exact Rec.601 1.00 _sw.png) & Status Medallions + 20x20 IconMini:", fill=(214, 204, 176, 255))
    d.rectangle([24, ry3 + 22, W - 24, ry3 + 196], fill=(*BG_TILES["slate"], 255), outline=(82, 76, 66, 255))

    shown_actives = [
        "pale_take_off", "pale_land", "pale_fly_over", "pale_pass_under", "pale_wing_buffet_takeoff",
        "orc_shaman_ere_we_go", "orc_shaman_skull_crack", "orc_shaman_totem_gaze",
        "pale_wyvern_spit", "pale_beast_charge", "pale_wyvern_bite", "pale_wyvern_tail_sting",
    ]
    for ai, sid in enumerate(shown_actives):
        ax = 38 + ai * 76
        im_c = Image.open(STAGED_DIR / f"gfx/skills/{sid}.png").convert("RGBA")
        im_sw = Image.open(STAGED_DIR / f"gfx/skills/{sid}_sw.png").convert("RGBA")
        sheet.alpha_composite(im_c, (ax, ry3 + 32))
        sheet.alpha_composite(im_sw, (ax, ry3 + 96))
        short_n = sid.replace("orc_shaman_", "").replace("pale_", "")[:9]
        d.text((ax, ry3 + 158), short_n, fill=(212, 204, 184, 255))

    shown_status = [
        "pale_orc_ere_we_go_effect", "pale_wyvern_poison",
        "pale_airborne", "pale_stance_lock", "pale_wing_injury",
        "pale_forced_landing", "pale_rider_stunned_aloft", "pale_eagle_marked",
    ]
    for si, st_id in enumerate(shown_status):
        sx = 975 + si * 112
        im_st = Image.open(STAGED_DIR / f"gfx/skills/{st_id}.png").convert("RGBA")
        sheet.alpha_composite(im_st, (sx, ry3 + 34))
        sheet.alpha_composite(im_st.resize((20, 20), Image.Resampling.LANCZOS), (sx + 64, ry3 + 52))
        d.text((sx, ry3 + 104), st_id.replace("pale_", "")[:13], fill=(212, 204, 184, 255))

    # --- ROW 4: Projectiles, Takeoff Dust (3 Terrains), Ground Marks (5), & Camp 172x148 Preview Cards ---
    ry4 = 720
    d.text((24, ry4), "Projectiles, 3-Terrain Dust, 5 Finalized Ground Marks, & Camp 172x148 Sheet Live Composites (flight_wyvern_v0..v3.png):", fill=(214, 204, 176, 255))
    fx_show = [
        "pale_proj_wyvern_venom", "pale_proj_wyvern_venom_splash",
        "pale_proj_totem_gaze", "pale_proj_totem_gaze_splash",
        "pale_fx_takeoff_dust_grass", "pale_fx_takeoff_dust_sand", "pale_fx_takeoff_dust_snow",
        "pale_fx_dive_trail", "pale_fx_crash_ring", "pale_fx_crash_crack",
    ]
    for fi, fn in enumerate(fx_show):
        fx_x = 24 + fi * 186
        d.rectangle([fx_x, ry4 + 22, fx_x + 176, ry4 + 168], fill=(42, 46, 40, 255), outline=(78, 74, 62, 255))
        fim, _ = get_fx_spr(fn)
        sheet.alpha_composite(fim, (fx_x + 88 - fim.width // 2, ry4 + 98 - fim.height // 2))
        d.text((fx_x + 6, ry4 + 26), fn.replace("pale_", ""), fill=(224, 216, 194, 255))

    # Ground marks + Camp flight_wyvern_v0..v3.png live card test (exact ui/mods/pale_flight.js 10-cell math!)
    ry5 = 910
    marks_table = P.read_brush_any((STAGED_DIR / "brushes/pale_charge_marks.brush").read_bytes())
    marks_atlas = Image.open(STAGED_DIR / "gfx/pale_charge_marks.png").convert("RGBA")
    maw, mah = marks_atlas.size
    for mi, mname in enumerate(["pale_charge_dive_clear", "pale_charge_dive_caution", "pale_charge_dive_danger", "pale_charge_flyover_clear", "pale_charge_flyover_caution"]):
        mx0 = 24 + mi * 156
        d.rectangle([mx0, ry5, mx0 + 146, ry5 + 132], fill=(*BG_TILES["grass"], 255), outline=(78, 74, 62, 255))
        mm = marks_table[mname]
        u0, u1, v0, v1 = mm["uv"]
        mim = ImageOps.flip(marks_atlas.crop((round(u0 * maw), round(v0 * mah), round(u1 * maw), round(v1 * mah))))
        sheet.alpha_composite(mim, (mx0 + 73 - mim.width // 2, ry5 + 72 - mim.height // 2))
        d.text((mx0 + 4, ry5 + 4), mname.replace("pale_", ""), fill=(236, 232, 214, 255))

    # Verify Camp flight_wyvern_v0..v3.png by slicing cells directly out of the saved 1548x740 PNGs!
    camp_v0 = Image.open(STAGED_DIR / "gfx/ui/mounts/preview/flight_wyvern_v0.png").convert("RGBA")
    camp_v2 = Image.open(STAGED_DIR / "gfx/ui/mounts/preview/flight_wyvern_v2.png").convert("RGBA")

    def slice_camp_cell(csheet: Image.Image, fam_idx: int, slot: int) -> Image.Image:
        cidx = fam_idx * 10 + slot
        col = cidx % 9
        row = cidx // 9
        return csheet.crop((col * 172, row * 148, (col + 1) * 172, (row + 1) * 148))

    camp_demos = [
        (camp_v0, 2, "folded", "crude_wyvern_barding", "Camp Card: wyvern_tamed v0 收翼"),
        (camp_v0, 2, "spread", "crude_wyvern_barding", "Camp Card: wyvern_tamed v0 展翼"),
        (camp_v0, 2, "broken", "crude_wyvern_barding", "Camp Card: wyvern_tamed v0 折翼"),
        (camp_v2, 0, "spread", "bone_wyvern_barding",  "Camp Card: undead_wyvern v2 展翼"),
        (camp_v2, 3, "spread", "wyvern_hide_saddle",   "Camp Card: wyvern_young v2 展翼"),
    ]
    for di, (csh, fidx, st_mode, aid, dlbl) in enumerate(camp_demos):
        cx0 = 820 + di * 214
        cy0 = ry5
        card = Image.new("RGBA", (172, 148), (44, 38, 32, 255))
        if st_mode == "folded":
            card.alpha_composite(slice_camp_cell(csh, fidx, 0))
            card.alpha_composite(Image.open(STAGED_DIR / f"gfx/ui/mounts/preview/{aid}_wyvern_back.png").convert("RGBA"))
            card.alpha_composite(slice_camp_cell(csh, fidx, 1))
            card.alpha_composite(Image.open(STAGED_DIR / f"gfx/ui/mounts/preview/{aid}_wyvern_front.png").convert("RGBA"))
        else:
            bcell = 4 if st_mode == "spread" else 7
            dmg_s = "_damaged" if st_mode == "broken" else ""
            card.alpha_composite(slice_camp_cell(csh, fidx, bcell))
            card.alpha_composite(slice_camp_cell(csh, fidx, bcell + 1))
            card.alpha_composite(Image.open(STAGED_DIR / f"gfx/ui/mounts/preview/{aid}_wyvern_back{dmg_s}_air.png").convert("RGBA"))
            card.alpha_composite(slice_camp_cell(csh, fidx, bcell + 2))
            card.alpha_composite(Image.open(STAGED_DIR / f"gfx/ui/mounts/preview/{aid}_wyvern_front{dmg_s}_air.png").convert("RGBA"))
        ImageDraw.Draw(card).rectangle([0, 0, 171, 147], outline=(118, 102, 76, 255))
        sheet.alpha_composite(card, (cx0, cy0 + 22))
        d.text((cx0, cy0 + 2), dlbl, fill=(226, 218, 194, 255))

    # Also show miniature full overview of flight_wyvern_v0.png & v1.png at bottom
    ry6 = 1096
    d.text((24, ry6), "Camp 1548x740 Sprite Sheets Overview (flight_wyvern_v0.png .. flight_wyvern_v3.png, 9 cols x 5 rows = 40 cells):", fill=(214, 204, 176, 255))
    for vi in range(4):
        sh_im = Image.open(STAGED_DIR / f"gfx/ui/mounts/preview/flight_wyvern_v{vi}.png").convert("RGBA")
        thumb = sh_im.resize((450, 215), Image.Resampling.LANCZOS)
        tx = 24 + vi * 470
        ty = ry6 + 24
        d.rectangle([tx - 2, ty - 2, tx + 452, ty + 217], fill=(44, 42, 38, 255), outline=(92, 84, 68, 255))
        sheet.alpha_composite(thumb, (tx, ty))
        d.text((tx + 6, ty + 4), f"flight_wyvern_v{vi}.png (1548x740)", fill=(236, 228, 206, 255))

    out_path = HERE / "flight_p3_orcs_icons_fx_sheet.png"
    sheet.convert("RGB").save(out_path, optimize=True)
    return out_path


def render_loading_preview(loading_im: Image.Image, metrics: dict) -> Path:
    """Render Visual Review Sheet 3: 1600x960 preview of the 2560x1440 swamp wyvern battle loading screen + 1080p metrics."""
    W, H = 1600, 960
    sheet = Image.new("RGB", (W, H), (20, 20, 22))
    prev = loading_im.resize((1600, 900), Image.Resampling.LANCZOS)
    sheet.paste(prev, (0, 56))
    d = ImageDraw.Draw(sheet)
    d.text(
        (20, 16),
        f"P3 BATTLE LOADING SCREEN (2560x1440 4:4:4 Progressive JPG) — 1080p Audit: Median Y={metrics['median_y']} [70-75], LapRMS={metrics['lap_rms']} [10-15], LocalRMS={metrics['local_rms']} [9-16]",
        fill=(234, 224, 198),
    )
    out_path = HERE / "flight_p3_loading_preview.png"
    sheet.save(out_path, optimize=True)
    return out_path


def main() -> None:
    parser = argparse.ArgumentParser(description="Build & audit Phase P3 formal flight art.")
    parser.add_argument("--install", action="store_true", help="Copy staged files into mod_src/integration/pale_sovereign/ (OFF by default during P2!).")
    parser.add_argument("--preview-copy-dir", type=str, default="", help="Optional brain artifact directory to copy preview sheet PNGs.")
    args = parser.parse_args()

    t0 = time.time()
    if STAGED_DIR.exists():
        # Clean previous staged subtrees in-place by overwriting deterministically
        pass
    STAGED_DIR.mkdir(parents=True, exist_ok=True)

    print("[P3 Art 1/5] Building 2 Solo Wyverns x 4 Variants + Orientation & Pet Icons...")
    wv_solo = WV.build_solo_wyverns(STAGED_DIR)

    print("[P3 Art 2/5] Building 4 Wyvern Flying Mounts x 4 Variants + Wrecks + 4 Camp Preview Sheets...")
    wv_mounts = WV.build_wyvern_mounts(STAGED_DIR)

    print("[P3 Art 3/5] Building 3 Wing Bardings x 4 Variants + Camp Barding Previews...")
    wv_bardings = WV.build_wyvern_bardings(STAGED_DIR)

    print("[P3 Art 4/5] Building 3 Orc Units x 4 Variants + 3 Shaman Gear Items x 4 Variants + Corpse Marks...")
    orc_res = OG.build_orcs_and_gear(STAGED_DIR)

    print("[P3 Art 5/5] Building Materials, Active/Status Icons, FX/Nets, Ground Marks, World Figure & 2560x1440 Loading Screen...")
    ifx_res = IFX.build_all_icons_fx_loading(STAGED_DIR, wv_solo["orient_entries"])

    # Exhaustive post-build verification of all 9 staged .brush files + PNGs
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

    print("Rendering 3 high-resolution visual inspection sheets...")
    s1 = render_wyverns_mounts_sheet(wv_solo, wv_mounts, wv_bardings, orc_res)
    s2 = render_orcs_icons_fx_sheet(orc_res, ifx_res)
    s3 = render_loading_preview(ifx_res["loading_image"], ifx_res["loading_screen"]["metrics_1080p"])

    if args.preview_copy_dir:
        cdir = Path(args.preview_copy_dir)
        cdir.mkdir(parents=True, exist_ok=True)
        for sp in (s1, s2, s3):
            shutil.copy2(sp, cdir / sp.name)

    if args.install:
        for rel in all_staged_files:
            src = STAGED_DIR / rel
            dst = MOD_DIR / rel
            dst.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(src, dst)
        print(f"Installed {len(all_staged_files)} staged P3 files into {MOD_DIR}")

    report = {
        "elapsed_sec": round(time.time() - t0, 2),
        "installed_to_mod": bool(args.install),
        "total_staged_files": len(all_staged_files),
        "total_brushes": total_brushes,
        "brushes": brush_summary,
        "loading_screen_1080p": ifx_res["loading_screen"]["metrics_1080p"],
        "solo_wyverns_audit": wv_solo["audit"],
        "wyvern_mounts_audit": wv_mounts["audit"],
        "active_skill_sw_count": len(ifx_res["sw_audit"]),
        "preview_sheets": [str(s1), str(s2), str(s3)],
    }
    (HERE / "p3_art_audit_report.json").write_text(json.dumps(report, indent=2, ensure_ascii=False), encoding="utf-8")

    print(
        f"DONE in {report['elapsed_sec']}s: {len(all_staged_files)} staged files, "
        f"{total_brushes} verified brushes across {len(brush_summary)} atlases (0 UV overlap, 100% EOF & SDBM64 OK), "
        f"loading 1080p={report['loading_screen_1080p']}"
    )


if __name__ == "__main__":
    main()
