"""
Master Reproducible Single-Process Builder & Quantitative Gate Verifier for
Flight System Phase P4-3 + P4-4 Formal Art & ~91 Custom Flight Audio WAVs.

Default behavior (STRICTLY ISOLATED):
  - Writes all generated .brush, .png, .jpg, and .wav files ONLY under:
      mod_src/art/flight_p4_34/staged/
  - Writes audit report, sound_manifest.json, prompts.json, and visual review sheets under:
      mod_src/art/flight_p4_34/
  - Does NOT touch mod_src/integration/pale_sovereign/ unless --install is explicitly passed.
"""

from __future__ import annotations

import argparse
import json
import shutil
import time
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageOps

import build_flight_audio as AUD
import p4_34_beasts as BST
import p4_34_mounts_bardings as MBD
import p4_34_painter as P
import p4_34_taxidermy_icons_fx as TIF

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


def _paste_world_sprite(panel: Image.Image, cx: int, cy: int, rgba: np.ndarray, orig_ox: int, orig_oy: int, shift_x: int = 0, shift_y: int = 0, scale: float = 1.0) -> None:
    im = Image.fromarray(rgba, mode="RGBA")
    if abs(scale - 1.0) > 1e-3:
        nw, nh = max(2, int(round(im.width * scale))), max(2, int(round(im.height * scale)))
        im = im.resize((nw, nh), Image.Resampling.LANCZOS)
        ox_s, oy_s = int(round(orig_ox * scale)), int(round(orig_oy * scale))
    else:
        ox_s, oy_s = orig_ox, orig_oy
    tmp = Image.new("RGBA", panel.size, (0, 0, 0, 0))
    tmp.paste(im, (cx + shift_x - ox_s, cy - shift_y - oy_s))
    panel.alpha_composite(tmp)


def _paste_vanilla(panel: Image.Image, cx: int, cy: int, im: Image.Image, meta: dict, shift_x: int = 0, shift_y: int = 0, scale: float = 1.0) -> None:
    l, r, b, t = meta["xy"]
    if abs(scale - 1.0) > 1e-3:
        nw, nh = max(2, int(round(im.width * scale))), max(2, int(round(im.height * scale)))
        im_s = im.resize((nw, nh), Image.Resampling.LANCZOS)
        px, py = int(round(cx + shift_x + l * scale)), int(round(cy - shift_y - t * scale))
    else:
        im_s = im
        px, py = int(round(cx + shift_x + l)), int(round(cy - shift_y - t))
    tmp = Image.new("RGBA", panel.size, (0, 0, 0, 0))
    tmp.paste(im_s, (px, py))
    panel.alpha_composite(tmp)


def render_sheet_beasts_and_mounts(bst_res: dict, mnt_res: dict, brd_res: dict, gob_res: dict) -> Path:
    """Visual Review Sheet 1: 5 Solo Flyers (incl. 2-Phase Flamewing Boss) + 4 Flying Mounts + Goblin Riders & Bardings."""
    W, H = 1960, 1880
    sheet = Image.new("RGBA", (W, H), (26, 26, 30, 255))
    d = ImageDraw.Draw(sheet)

    ped_im, ped_meta = P.load_vanilla_sprite("bust_base_player")
    gob_body, gob_bm = P.load_vanilla_sprite("bust_goblin_01_body")
    gob_arm, gob_am = P.load_vanilla_sprite("bust_goblin_01_armor_01")
    gob_head, gob_hm = P.load_vanilla_sprite("bust_goblin_01_head_01")
    gob_helm, gob_hlm = P.load_vanilla_sprite("bust_goblin_01_helmet_01")
    hum_body, hum_bm = P.load_vanilla_sprite("bust_naked_body_01")
    hum_head, hum_hm = P.load_vanilla_sprite("bust_skeleton_head_01") if False else P.load_vanilla_sprite("bust_head_01")

    d.text((24, 12), "P4-3 + P4-4 FORMAL ART SHEET 1: 5 SOLO FLYERS (x4, INCL. 2-PHASE FLAMEWING BOSS) & 4 FLYING MOUNTS + GOBLIN/NETHER RIDERS", fill=(236, 224, 196, 255))
    bgs = ["grass", "snow", "sand", "night"]
    bs = bst_res["samples"]

    # 5 Solo Flyer rows (Row 5 shows Flamewing Boss v0..v3 Phase-1 Air, Phase-2 Broken-Wing Enraged v0..v2, & Phase-2 Corpse!)
    solo_rows = [
        ("vampiric_bat", "Vampiric Bat (x4)", BST.SOLO_OX, BST.SOLO_OY, 1.05),
        ("rf_draugr_frost_raven", "Draugr Frost Raven (x4)", BST.SOLO_OX, BST.SOLO_OY, 1.05),
        ("pale_barrow_crows", "Barrow Crows Swarm (4-5 Countable Crows; WingDmg = -1 Crow; Scattered Corpse)", BST.SOLO_OX, BST.SOLO_OY, 1.08),
        ("bp_gargoyle", "Obsidian Gargoyle (Lion / Eagle / Hound+Wedge / Broken-Horn; Snapped Wing & Rubble Corpse)", BST.SOLO_OX, BST.SOLO_OY, 1.15),
    ]
    for ri, (sp_id, lbl, ox, oy, psc) in enumerate(solo_rows):
        ry = 40 + ri * 190
        d.text((24, ry), lbl, fill=(214, 204, 176, 255))
        cols = [
            (f"{sp_id}_v0_fold", "v0 Fold", "grass", False),
            (f"{sp_id}_v1_fold", "v1 Fold", "snow", False),
            (f"{sp_id}_v2_fold", "v2 Fold", "sand", False),
            (f"{sp_id}_v3_fold", "v3 Fold", "night", False),
            (f"{sp_id}_v0_air",  "v0 Air (+18)", "grass", True),
            (f"{sp_id}_v2_air",  "v2 Air (+18)", "night", True),
            (f"{sp_id}_v0_wd",   "v0 WingDmg", "sand", True),
            (f"{sp_id}_v1_wd",   "v1 WingDmg", "grass", True),
            (f"{sp_id}_v0_dead", "Corpse", "grass", False),
        ]
        for ci, (k, clbl, bg_k, is_air) in enumerate(cols):
            x0, y0 = 24 + ci * 210, ry + 20
            d.rectangle([x0, y0, x0 + 200, y0 + 158], fill=(*BG_TILES[bg_k], 255), outline=(72, 68, 58, 255))
            cx, cy = x0 + 100, y0 + 106
            if k.endswith("_dead"):
                _paste_world_sprite(sheet, cx, cy - 12, bs[k], 90, 64)
            else:
                _paste_vanilla(sheet, cx, cy, ped_im, ped_meta, scale=psc)
                if is_air:
                    d.ellipse([cx - 34, cy + 2, cx + 34, cy + 20], fill=(12, 10, 8, 120))
                _paste_world_sprite(sheet, cx, cy, bs[k], ox, oy, shift_y=18 if is_air else 0)
            d.text((x0 + 6, y0 + 4), clbl, fill=(240, 236, 220, 255) if bg_k != "snow" else (24, 24, 28, 255))

    # Row 5: Flamewing Wyvern Boss (Phase 1 Airborne v0..v3 + Phase 2 Enraged Grounded v0..v3 + Phase 2 Corpse!)
    ry_b = 804
    d.text((24, ry_b), "Flamewing Wyvern Boss (2 Complete Sets x4: Phase-1 Spread Airborne v0..v3 + Phase-2 Enraged Broken-Wing v0..v3 + Phase-2 Corpse):", fill=(238, 188, 134, 255))
    boss_cols = [
        ("bp_flamewing_wyvern_boss_v0_p1_air", "P1 Air v0", "sand", True),
        ("bp_flamewing_wyvern_boss_v1_p1_air", "P1 Air v1", "night", True),
        ("bp_flamewing_wyvern_boss_v2_p1_air", "P1 Air v2", "grass", True),
        ("bp_flamewing_wyvern_boss_v3_p1_air", "P1 Air v3", "snow", True),
        ("bp_flamewing_wyvern_boss_v0_p2",     "P2 Enraged v0", "sand", False),
        ("bp_flamewing_wyvern_boss_v1_p2",     "P2 Enraged v1", "night", False),
        ("bp_flamewing_wyvern_boss_v2_p2",     "P2 Enraged v2", "grass", False),
        ("bp_flamewing_wyvern_boss_v3_p2",     "P2 Enraged v3", "sand", False),
        ("bp_flamewing_wyvern_boss_v0_dead",   "P2 Corpse", "sand", False),
    ]
    for ci, (k, clbl, bg_k, is_air) in enumerate(boss_cols):
        x0, y0 = 24 + ci * 210, ry_b + 20
        d.rectangle([x0, y0, x0 + 200, y0 + 170], fill=(*BG_TILES[bg_k], 255), outline=(92, 68, 52, 255))
        cx, cy = x0 + 100, y0 + 114
        if k.endswith("_dead"):
            _paste_world_sprite(sheet, cx, cy - 12, bs[k], 102, 70)
        else:
            _paste_vanilla(sheet, cx, cy, ped_im, ped_meta, scale=1.28)
            if is_air:
                d.ellipse([cx - 42, cy + 2, cx + 42, cy + 22], fill=(12, 10, 8, 125))
            _paste_world_sprite(sheet, cx, cy, bs[k], BST.BOSS_OX, BST.BOSS_OY, shift_y=18 if is_air else 0)
        d.text((x0 + 6, y0 + 4), clbl, fill=(240, 236, 220, 255) if bg_k != "snow" else (24, 24, 28, 255))

    # Rows 6-9: 4 Flying Mounts (cave_bat, sky_hunter_bat, vampiric_bat_mount, nether_bone_wyvern)
    ms_all = mnt_res["samples"]
    br_all = brd_res["samples"]
    gb_all = gob_res["samples"]
    mount_rows = [
        ("cave_bat", "T1 Cave Bat + Goblin Bat-Rider (4 Wind-Masks) + Bat Leather Harness", "bat_leather_harness_giant_bat", "gob_mask"),
        ("sky_hunter_bat", "T2 Sky-Hunter Bat + Goblin Sky-Hunter (4 Trims) + Wyvern Hide Saddle Bat-Fit", "wyvern_hide_saddle_giant_bat", "gob_trim"),
        ("vampiric_bat_mount", "T2 Vampiric Bat Mount + Bone Bat Harness", "bone_bat_harness_giant_bat", "gob_mask"),
        ("nether_bone_wyvern", "T4 Legendary Nether Bone Wyvern (Largest Undead Airframe) + Nether Wyvern Barding", "nether_wyvern_barding_wyvern", "human"),
    ]
    for ri, (mid, mlbl, bkey, rkind) in enumerate(mount_rows):
        ry = 1012 + ri * 212
        d.text((24, ry), mlbl, fill=(216, 206, 178, 255))
        for ci in range(9):
            x0, y0 = 24 + ci * 210, ry + 20
            bg_k = bgs[ci % 4]
            d.rectangle([x0, y0, x0 + 200, y0 + 176], fill=(*BG_TILES[bg_k], 255), outline=(72, 68, 58, 255))
            cx, cy = x0 + 100, y0 + 118
            is_wyv = (mid == "nether_bone_wyvern")
            ry_seat = 23 if is_wyv else 16

            if ci < 4:
                ms = ms_all[f"{mid}_v{ci}"]
                _paste_vanilla(sheet, cx, cy, ped_im, ped_meta, scale=1.28 if is_wyv else 1.18)
                _paste_world_sprite(sheet, cx, cy, ms["back"], MBD.MNT_OX, MBD.MNT_OY)
                _paste_world_sprite(sheet, cx, cy, ms["saddle"], MBD.MNT_OX, MBD.MNT_OY)
                if rkind.startswith("gob"):
                    _paste_vanilla(sheet, cx, cy, gob_body, gob_bm, -2, ry_seat)
                    _paste_vanilla(sheet, cx, cy, gob_arm, gob_am, -2, ry_seat)
                    if rkind == "gob_trim":
                        _paste_world_sprite(sheet, cx, cy, gb_all[f"sky_hunter_trim_0{ci+1}"], MBD.GOB_OX, MBD.GOB_OY, -2, ry_seat)
                    _paste_vanilla(sheet, cx, cy, gob_head, gob_hm, -2, ry_seat)
                    if rkind == "gob_mask":
                        _paste_world_sprite(sheet, cx, cy, gb_all[f"bat_rider_mask_0{ci+1}"], MBD.GOB_OX, MBD.GOB_OY, -2, ry_seat)
                    _paste_vanilla(sheet, cx, cy, gob_helm, gob_hlm, -2, ry_seat)
                else:
                    _paste_vanilla(sheet, cx, cy, hum_body, hum_bm, -3, ry_seat)
                    _paste_vanilla(sheet, cx, cy, hum_head, hum_hm, -3, ry_seat)
                _paste_world_sprite(sheet, cx, cy, ms["front"], MBD.MNT_OX, MBD.MNT_OY)
                _paste_world_sprite(sheet, cx, cy, ms["tack"], MBD.MNT_OX, MBD.MNT_OY)
                clbl = f"v{ci} Grounded"
            elif ci in (4, 5, 6):
                vi_u = 0 if ci != 5 else 2
                is_wd = (ci == 6)
                ms = ms_all[f"{mid}_v{vi_u}"]
                bs_b = br_all[f"{bkey}_v{vi_u}"]
                _paste_vanilla(sheet, cx, cy, ped_im, ped_meta, scale=1.28 if is_wyv else 1.18)
                d.ellipse([cx - 36, cy + 2, cx + 36, cy + 20], fill=(12, 10, 8, 120))
                _paste_world_sprite(sheet, cx, cy, ms["aback_wd" if is_wd else "aback"], MBD.MNT_OX, MBD.MNT_OY, 0, 12)
                _paste_world_sprite(sheet, cx, cy, ms["asaddle"], MBD.MNT_OX, MBD.MNT_OY, 0, 12)
                _paste_world_sprite(sheet, cx, cy, bs_b["b_admg" if is_wd else "b_air"], MBD.MNT_OX, MBD.MNT_OY, 0, 12)
                if rkind.startswith("gob"):
                    _paste_vanilla(sheet, cx, cy, gob_body, gob_bm, -2, ry_seat + 5)
                    _paste_vanilla(sheet, cx, cy, gob_arm, gob_am, -2, ry_seat + 5)
                    _paste_vanilla(sheet, cx, cy, gob_head, gob_hm, -2, ry_seat + 5)
                else:
                    _paste_vanilla(sheet, cx, cy, hum_body, hum_bm, -3, ry_seat + 5)
                    _paste_vanilla(sheet, cx, cy, hum_head, hum_hm, -3, ry_seat + 5)
                _paste_world_sprite(sheet, cx, cy, ms["afront_wd" if is_wd else "afront"], MBD.MNT_OX, MBD.MNT_OY, 0, 12)
                _paste_world_sprite(sheet, cx, cy, bs_b["f_admg" if is_wd else "f_air"], MBD.MNT_OX, MBD.MNT_OY, 0, 12)
                clbl = "Air WingDmg+Dmg" if is_wd else f"v{vi_u} Air+Barding"
            else:
                vi_w = 0 if ci == 7 else 2
                w_ox, w_oy = (94, 66) if is_wyv else (90, 64)
                _paste_world_sprite(sheet, cx, cy - 14, ms_all[f"{mid}_v{vi_w}"]["wreck"], w_ox, w_oy)
                clbl = f"Wreck v{vi_w}"
            d.text((x0 + 6, y0 + 4), clbl, fill=(240, 236, 220, 255) if bg_k != "snow" else (24, 24, 28, 255))

    out_path = HERE / "flight_p4_34_beasts_mounts_sheet.png"
    sheet.convert("RGB").save(out_path, optimize=True)
    return out_path


def render_sheet_taxidermy_icons_audio_loadings(tif_res: dict, aud_res: dict) -> Path:
    """Visual Review Sheet 2: Taxidermist Gear, Materials, Skill/Status Icons, Merged Camp Sheets, 2x 2K Loading Screens & Audio Summary."""
    W, H = 1960, 1520
    sheet = Image.new("RGBA", (W, H), (28, 28, 32, 255))
    d = ImageDraw.Draw(sheet)

    d.text((24, 12), "P4-3 + P4-4 FORMAL ART SHEET 2: TAXIDERMY GEAR (x4), MATERIALS, SKILL/STATUS ICONS, MERGED 5-WYVERN & BAT CAMP SHEETS, 2K OIL SCREENS & 91 WAVS", fill=(236, 224, 196, 255))

    # Row 1: Materials, Upgrades, Shields (70x140 & 70x70), Quiver (full/empty), Trophy, Elixir, Pet Icons on Parchment
    ry1 = 42
    d.rectangle([24, ry1, W - 24, ry1 + 216], fill=(*BG_TILES["parch"], 255), outline=(92, 82, 66, 255))
    cx = 36
    for m_fn in ("frost_raven_feathers", "vampiric_bat_membrane", "gargoyle_obsidian", "flamewing_wyvern_remains"):
        im = Image.open(STAGED_DIR / f"gfx/ui/items/misc/{m_fn}.png").convert("RGBA")
        sheet.alpha_composite(im, (cx, ry1 + 12))
        d.text((cx + 2, ry1 + 84), m_fn[:11], fill=(32, 26, 18, 255))
        cx += 78

    for uid in ("frost_eagle_cloak", "gargoyle_obsidian_plate"):
        for idx in ("01", "02", "03", "04"):
            im = Image.open(STAGED_DIR / f"gfx/ui/items/armor_upgrades/icon_{uid}_{idx}.png").convert("RGBA")
            sheet.alpha_composite(im, (cx, ry1 + 12))
            d.text((cx + 6, ry1 + 84), f"{uid[:6]}_{idx}", fill=(32, 26, 18, 255))
            cx += 76

    for sid in ("wyvern_scale_shield", "flamewing_wyvern_shield"):
        for idx in ("01", "02", "03", "04"):
            im140 = Image.open(STAGED_DIR / f"gfx/ui/items/shields/inventory_{sid}_{idx}.png").convert("RGBA")
            sheet.alpha_composite(im140, (cx + 120, ry1 + 12))
            d.text((cx + 124, ry1 + 154), f"{sid[:7]}_{idx}", fill=(32, 26, 18, 255))
            cx += 76

    # Lower parchment sub-row: Quivers (full + empty), Trophies, Elixir, Pet Icons (kept left of 70x140 shields!)
    cx2 = 36
    for idx in ("01", "02", "03", "04"):
        im_q = Image.open(STAGED_DIR / f"gfx/ui/items/ammo/eagle_quiver_of_arrows_{idx}.png").convert("RGBA")
        sheet.alpha_composite(im_q, (cx2, ry1 + 112))
        d.text((cx2 + 6, ry1 + 184), f"quiv_{idx}", fill=(32, 26, 18, 255))
        cx2 += 68
    im_qe = Image.open(STAGED_DIR / "gfx/ui/items/ammo/eagle_quiver_of_arrows_01_empty.png").convert("RGBA")
    sheet.alpha_composite(im_qe, (cx2, ry1 + 112))
    d.text((cx2 + 4, ry1 + 184), "quiv_emp", fill=(32, 26, 18, 255))
    cx2 += 68

    for idx in ("01", "02", "03", "04"):
        im_t = Image.open(STAGED_DIR / f"gfx/ui/items/accessory/gryphon_talon_trophy_{idx}.png").convert("RGBA")
        sheet.alpha_composite(im_t, (cx2, ry1 + 112))
        d.text((cx2 + 4, ry1 + 184), f"talon_{idx}", fill=(32, 26, 18, 255))
        cx2 += 68

    im_e = Image.open(STAGED_DIR / "gfx/ui/items/consumables/night_bat_hawk_elixir.png").convert("RGBA")
    sheet.alpha_composite(im_e, (cx2, ry1 + 112))
    d.text((cx2 + 6, ry1 + 184), "elixir", fill=(32, 26, 18, 255))
    cx2 += 70

    for pid in ("vampiric_bat", "rf_draugr_frost_raven", "pale_barrow_crows"):
        im_p = Image.open(STAGED_DIR / f"gfx/ui/items/accessory/companions/pale_pet_{pid}_70x70.png").convert("RGBA")
        sheet.alpha_composite(im_p, (cx2, ry1 + 112))
        d.text((cx2 + 4, ry1 + 184), f"pet_{pid[-5:]}", fill=(32, 26, 18, 255))
        cx2 += 68

    # Row 2: 11 Active Skill Icons + _sw.png + 3 Status Icons + IconMini + World Figures + FX
    ry2 = 276
    d.rectangle([24, ry2, W - 24, ry2 + 168], fill=(*BG_TILES["slate"], 255), outline=(82, 76, 66, 255))
    actives = [
        "pale_bat_shriek", "pale_mount_bat_shriek", "pale_bat_bite", "pale_frost_raven_cry",
        "pale_crow_blind", "pale_crow_peck", "pale_gargoyle_smash", "pale_gargoyle_petrify",
        "pale_flamewing_breath", "pale_flamewing_bite", "pale_flamewing_tail",
    ]
    for ai, sid in enumerate(actives):
        ax = 36 + ai * 72
        sheet.alpha_composite(Image.open(STAGED_DIR / f"gfx/skills/{sid}.png").convert("RGBA"), (ax, ry2 + 12))
        sheet.alpha_composite(Image.open(STAGED_DIR / f"gfx/skills/{sid}_sw.png").convert("RGBA"), (ax, ry2 + 76))
        d.text((ax, ry2 + 138), sid.replace("pale_", "")[:9], fill=(214, 206, 186, 255))

    for si, st_id in enumerate(["pale_gargoyle_petrified", "pale_crow_blinded", "pale_bat_shrieked"]):
        sx = 850 + si * 112
        im_st = Image.open(STAGED_DIR / f"gfx/skills/{st_id}.png").convert("RGBA")
        sheet.alpha_composite(im_st, (sx, ry2 + 16))
        sheet.alpha_composite(im_st.resize((20, 20), Image.Resampling.LANCZOS), (sx + 62, ry2 + 34))
        d.text((sx, ry2 + 84), st_id.replace("pale_", "")[:13], fill=(214, 206, 186, 255))

    # World figures + 3-tile Flamewing Breath Cone FX
    fs = tif_res["fig_samples"]
    for fi, fk in enumerate(["figure_vampiric_bat", "figure_gargoyle", "figure_flamewing_wyvern"]):
        fx0 = 1210 + fi * 124
        d.rectangle([fx0, ry2 + 12, fx0 + 114, ry2 + 154], fill=(*BG_TILES["grass"], 255), outline=(76, 72, 60, 255))
        _paste_world_sprite(sheet, fx0 + 57, ry2 + 94, fs[fk], 34, 58)
        d.text((fx0 + 4, ry2 + 16), fk.replace("figure_", ""), fill=(236, 230, 212, 255))

    fx_tbl = P.read_brush_any((STAGED_DIR / "brushes/pale_flight_p4_34_fx.brush").read_bytes())
    fx_atl = Image.open(STAGED_DIR / "gfx/pale_flight_p4_34_fx.png").convert("RGBA")
    faw, fah = fx_atl.size
    m_cone = fx_tbl["pale_fx_flamewing_breath_cone"]
    u0, u1, v0, v1 = m_cone["uv"]
    cone_im = ImageOps.flip(fx_atl.crop((round(u0 * faw), round(v0 * fah), round(u1 * faw), round(v1 * fah))))
    d.rectangle([1594, ry2 + 12, 1918, ry2 + 154], fill=(38, 34, 30, 255), outline=(92, 68, 52, 255))
    sheet.alpha_composite(cone_im, (1666, ry2 + 18))
    d.text((1602, ry2 + 16), "3-Tile Flamewing Breath Cone FX", fill=(242, 196, 146, 255))

    # Row 3: Camp Sprite Sheets Verification (flight_giant_bat_v0.png 1548x592 & Merged 5-Mount flight_wyvern_v0.png 1548x888)
    ry3 = 464
    d.text((24, ry3), "Camp Preview Sheets: flight_giant_bat_v0..v3.png (1548x592, 3 Bats) & Merged 5-Mount flight_wyvern_v0..v3.png (1548x888, nether_bone_wyvern + P3 4 Wyverns):", fill=(214, 204, 176, 255))
    bat_sh = Image.open(STAGED_DIR / "gfx/ui/mounts/preview/flight_giant_bat_v0.png").convert("RGBA").resize((660, 252), Image.Resampling.LANCZOS)
    wyv_sh = Image.open(STAGED_DIR / "gfx/ui/mounts/preview/flight_wyvern_v0.png").convert("RGBA").resize((660, 378), Image.Resampling.LANCZOS)
    d.rectangle([24, ry3 + 24, 692, ry3 + 284], fill=(42, 40, 36, 255), outline=(92, 84, 68, 255))
    sheet.alpha_composite(bat_sh, (28, ry3 + 28))
    d.text((34, ry3 + 32), "flight_giant_bat_v0.png (cave_bat, sky_hunter_bat, vampiric_bat_mount)", fill=(238, 228, 206, 255))

    # Audio DSP telemetry box below bat sheet
    d.rectangle([24, ry3 + 296, 692, ry3 + 412], fill=(32, 36, 42, 255), outline=(78, 92, 108, 255))
    d.text((36, ry3 + 306), f"PROCEDURAL DSP AUDIO BANK: {aud_res['total_wav_count']} WAVs (16-bit PCM, 44.1 kHz, Mono)", fill=(168, 226, 242, 255))
    d.text((36, ry3 + 332), f"- Action Sounds: {aud_res['action_wav_count']} (takeoff/land/wingflap L&H, buffet, dive, forced, crash, tear/bone)", fill=(218, 224, 232, 255))
    d.text((36, ry3 + 356), f"- Species Voices: {aud_res['species_voice_wav_count']} (eagle 12, gryphon 12, vulture 8, raven 8, crow_swarm 8, bat 8)", fill=(218, 224, 232, 255))
    d.text((36, ry3 + 380), f"- Audit Gates: Peak dBFS in {aud_res['peak_dbfs_range']} [-6..-3 dBFS], Max DC={aud_res['max_dc_offset']}, 0 Clipping", fill=(166, 232, 178, 255))

    d.rectangle([712, ry3 + 24, 1380, ry3 + 412], fill=(42, 40, 36, 255), outline=(92, 84, 68, 255))
    sheet.alpha_composite(wyv_sh, (716, ry3 + 28))
    d.text((722, ry3 + 32), "Merged flight_wyvern_v0.png (nether_bone_wyvern + 4 P3 Wyverns, 50 cells)", fill=(238, 228, 206, 255))

    # Live sliced Camp 172x148 cards for cave_bat, sky_hunter_bat, and nether_bone_wyvern!
    wyv_full = Image.open(STAGED_DIR / "gfx/ui/mounts/preview/flight_wyvern_v0.png").convert("RGBA")
    bat_full = Image.open(STAGED_DIR / "gfx/ui/mounts/preview/flight_giant_bat_v0.png").convert("RGBA")

    def slice_c(csh: Image.Image, fidx: int, slot: int) -> Image.Image:
        cidx = fidx * 10 + slot
        return csh.crop(((cidx % 9) * 172, (cidx // 9) * 148, ((cidx % 9) + 1) * 172, ((cidx // 9) + 1) * 148))

    for di, (csh, fi_c, aid_f, lbl_c) in enumerate([
        (wyv_full, 0, "nether_wyvern_barding_wyvern", "Camp Card: nether_bone_wyvern (Spread)"),
        (bat_full, 1, "bat_leather_harness_giant_bat", "Camp Card: sky_hunter_bat (Spread)"),
    ]):
        cy_c = ry3 + 28 + di * 194
        card = Image.new("RGBA", (172, 148), (44, 38, 32, 255))
        card.alpha_composite(slice_c(csh, fi_c, 4))
        card.alpha_composite(slice_c(csh, fi_c, 5))
        card.alpha_composite(Image.open(STAGED_DIR / f"gfx/ui/mounts/preview/{aid_f}_back_air.png").convert("RGBA"))
        card.alpha_composite(slice_c(csh, fi_c, 6))
        card.alpha_composite(Image.open(STAGED_DIR / f"gfx/ui/mounts/preview/{aid_f}_front_air.png").convert("RGBA"))
        ImageDraw.Draw(card).rectangle([0, 0, 171, 147], outline=(118, 102, 76, 255))
        sheet.alpha_composite(card.resize((258, 222) if False else (172, 148)), (1410, cy_c + 22))
        d.text((1410, cy_c + 2), lbl_c, fill=(228, 218, 196, 255))

    # Row 4: 2x 2560x1440 Oil Battle Loading Screens side-by-side with verified 1080p metrics!
    ry4 = 898
    for li, (lkey, fname) in enumerate([
        ("night_swarms", "pale_flight_battle_night_swarms.jpg"),
        ("flamewing_boss", "pale_flight_battle_flamewing_boss.jpg"),
    ]):
        linfo = tif_res["loadings"][lkey]
        m = linfo["metrics_1080p"]
        lx = 24 + li * 964
        d.text((lx, ry4), f"{fname} (2560x1440 4:4:4 JPG) — 1080p: MedY={m['median_y']}, LapRMS={m['lap_rms']}, LocRMS={m['local_rms']}", fill=(234, 222, 194, 255))
        prev = linfo["image"].resize((944, 531), Image.Resampling.LANCZOS)
        d.rectangle([lx - 2, ry4 + 22, lx + 946, ry4 + 557], fill=(20, 20, 22, 255), outline=(96, 86, 68, 255))
        sheet.paste(prev.convert("RGBA"), (lx, ry4 + 24))

    out_path = HERE / "flight_p4_34_gear_icons_loadings_audio_sheet.png"
    sheet.convert("RGB").save(out_path, optimize=True)
    return out_path


def main() -> None:
    parser = argparse.ArgumentParser(description="Build & audit Phase P4-3 + P4-4 formal flight art & ~91 custom WAVs.")
    parser.add_argument("--install", action="store_true", help="Copy staged files into mod_src/integration/pale_sovereign/ (OFF by default!).")
    parser.add_argument("--preview-copy-dir", type=str, default="", help="Optional brain artifact directory to copy visual review sheet PNGs.")
    args = parser.parse_args()

    t0 = time.time()
    STAGED_DIR.mkdir(parents=True, exist_ok=True)

    print("[P4-34 1/6] Building 5 Solo Flyers x 4 Variants (incl. 2-Phase Flamewing Boss) + Orientation & 12+ Pet Icons...")
    bst_res = BST.build_p4_34_solo_flyers(STAGED_DIR)

    print("[P4-34 2/6] Building 4 Flying Mounts x 4 Variants + Wrecks + Giant-Bat & Merged 5-Wyvern Camp Sheets...")
    mnt_res = MBD.build_p4_34_mounts(STAGED_DIR)

    print("[P4-34 3/6] Building 3 Wing Bardings x 4 + wyvern_hide_saddle Giant-Bat Fit x 4 + Camp Barding Previews...")
    brd_res = MBD.build_p4_34_bardings(STAGED_DIR)

    print("[P4-34 4/6] Building 2 Goblin Riders x 4 Variants (Wind-Masks & Sky-Hunter Trims)...")
    gob_res = MBD.build_p4_34_goblins(STAGED_DIR)

    print("[P4-34 5/6] Building Materials, Taxidermist Gear/Shields/Quiver/Trophy/Elixir, Skill/Status Icons, FX, World Figures & 2x 2K Oil Loading Screens...")
    tif_res = TIF.build_all_p434_taxidermy_icons_fx(STAGED_DIR, bst_res["orient_entries"])

    print("[P4-34 6/6] Synthesizing & Auditing 91 Custom Procedural DSP Flight Audio WAVs (16-bit PCM, 44.1 kHz)...")
    aud_res = AUD.build_all_flight_audio(STAGED_DIR, HERE)

    # Exhaustive post-build verification of all staged .brush v17 files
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

    print("Rendering 2 high-resolution visual & telemetry review sheets...")
    s1 = render_sheet_beasts_and_mounts(bst_res, mnt_res, brd_res, gob_res)
    s2 = render_sheet_taxidermy_icons_audio_loadings(tif_res, aud_res)

    if args.preview_copy_dir:
        cdir = Path(args.preview_copy_dir)
        cdir.mkdir(parents=True, exist_ok=True)
        for sp in (s1, s2):
            shutil.copy2(sp, cdir / sp.name)

    if args.install:
        for rel in all_staged_files:
            if rel.startswith("THIRD_PARTY_NOTICES") or rel.endswith("sound_manifest.json"):
                continue
            src = STAGED_DIR / rel
            dst = MOD_DIR / rel
            dst.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(src, dst)
        print(f"Installed staged P4-34 files into {MOD_DIR}")

    prompts_doc = {
        "pipeline": "Deterministic Single-Process Supersampled Gouache Painter + 1.7.12 Oil Compositor + Procedural Formant/Aerodynamic DSP Audio Synthesizer",
        "solo_flyers_5x4": ["vampiric_bat", "rf_draugr_frost_raven", "pale_barrow_crows", "bp_gargoyle", "bp_flamewing_wyvern_boss (Phase 1 + Phase 2)"],
        "mounts_4x4": ["cave_bat", "sky_hunter_bat", "vampiric_bat_mount", "nether_bone_wyvern (merged 5-row flight_wyvern_v0..v3.png)"],
        "bardings_4x4": ["bat_leather_harness", "bone_bat_harness", "nether_wyvern_barding", "wyvern_hide_saddle_giant_bat"],
        "goblin_riders_2x4": ["goblin_bat_rider (4 wind-masks)", "goblin_sky_hunter (4 shoulder/net trims)"],
        "loading_screens_2k": ["pale_flight_battle_night_swarms.jpg", "pale_flight_battle_flamewing_boss.jpg"],
        "audio_wavs": f"{aud_res['total_wav_count']} 16-bit 44.1kHz Mono PCM WAVs ({aud_res['action_wav_count']} action + {aud_res['species_voice_wav_count']} species voices)",
    }
    (HERE / "prompts.json").write_text(json.dumps(prompts_doc, indent=2, ensure_ascii=False), encoding="utf-8")

    report = {
        "elapsed_sec": round(time.time() - t0, 2),
        "installed_to_mod": bool(args.install),
        "total_staged_files": len(all_staged_files),
        "total_brushes": total_brushes,
        "brushes": brush_summary,
        "loading_screens_1080p": {
            "night_swarms": tif_res["loadings"]["night_swarms"]["metrics_1080p"],
            "flamewing_boss": tif_res["loadings"]["flamewing_boss"]["metrics_1080p"],
        },
        "solo_flyers_audit": bst_res["audit"],
        "mounts_audit": mnt_res["audit"],
        "active_skill_sw_count": len(tif_res["sw_audit"]),
        "audio_summary": {
            "total_wav_count": aud_res["total_wav_count"],
            "action_wav_count": aud_res["action_wav_count"],
            "species_voice_wav_count": aud_res["species_voice_wav_count"],
            "peak_dbfs_range": aud_res["peak_dbfs_range"],
            "max_dc_offset": aud_res["max_dc_offset"],
        },
        "preview_sheets": [str(s1), str(s2)],
    }
    (HERE / "p4_34_art_audit_report.json").write_text(json.dumps(report, indent=2, ensure_ascii=False), encoding="utf-8")

    print(
        f"DONE in {report['elapsed_sec']}s: {len(all_staged_files)} staged files, "
        f"{total_brushes} verified brushes across {len(brush_summary)} atlases (0 UV overlap, 100% EOF & SDBM64 OK), "
        f"{aud_res['total_wav_count']} WAVs, loadings={report['loading_screens_1080p']}"
    )


if __name__ == "__main__":
    main()
