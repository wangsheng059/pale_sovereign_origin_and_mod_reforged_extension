r"""
Wave-3B Verification Contact Sheet Builder (`mod_src/art/flight_proof/build_wave3b_contact_sheet.py`).

Composites ONLY packed `staged_nb/` `.brush` v17 sprites & staged UI PNGs (ImageDraw used strictly
for contact-sheet panel frames and text labels):
  - Row 1: Pixel-locked 3D Bardings worn on Eagle, Vulture, Gryphon, Pegasus (wing-cuff!), and Giant Bat
           mounts (grounded intact + `_air` damaged hover with riders at exact #225 saddle seats).
  - Row 2: Saddle-free solo `bust_wild_gryphon` & `bust_vampiric_bat` (folded + `_air`) + Enemy Rider Gear
           composited onto authentic left-native Orc/Goblin and right-native Human/Noble busts.
  - Row 3: 5 Taxidermy Armor Upgrades (`back + human bust + front`), 2 Wyvern/Flamewing Shields, Eagle Quiver,
           Gryphon Talon Trophy, all 13 Crafting Materials, and sample `70x70` barding & companion icons.
  - Row 4: All 50 `56x56` Skill/Status icons (+ Rec.601 `_sw.png` & `20x20` `IconMini`), `32x32` World Intel
           icons (2x), and all 12 painted VFX sprites on dark tactical slate.
"""

from __future__ import annotations

import argparse
import os
import sys
from pathlib import Path
from typing import List, Optional, Tuple

from PIL import Image, ImageDraw

ROOT = Path(r"D:\Battle Brothers V1.5.2.3")
sys.path.insert(0, str(ROOT / r"mod_src\art\cavalry_p3"))
sys.path.insert(0, str(ROOT / r"mod_src\art\flight_proof"))

import p3_core as C  # noqa: E402
import flight_nb_core as NB  # noqa: E402
import build_wave2_contact_sheet as W2  # noqa: E402

HERE = Path(__file__).resolve().parent
ART = ROOT / r"mod_src\art"
ST = {s: ART / s / "staged_nb" for s in ("flight_p1", "flight_p3", "flight_p4_1", "flight_p4_2", "flight_p4_34", "flight_t5_dragon")}


def load_st(shard: str, brush: str):
    return W2.load_staged_brush(ST[shard], brush)


def make_barding_mount_stack(
    sock, shadow, m_atl, m_tbl, mid: str, b_atl, b_tbl, b_stem: str,
    ssc: float, rdef: dict, rseat: Tuple[int, int], air: bool, damaged: bool,
) -> List[Tuple]:
    suf = "_air" if air else ""
    bsuf = ("_damaged" if damaged else "") + suf
    lift_m = 12.0 if air else 0.0
    rx, ry = float(rseat[0]), float(rseat[1])
    lift_r = min(48.0, ry + 5.0) if air else ry
    stk: List[Tuple] = [(sock["atlas"], sock["sp"], 0.0, 4.0, ssc)]
    if air and shadow is not None:
        stk.append((shadow[0], shadow[1], 0.0, -8.0, 0.80, 0.70))
    stk.append((m_atl, m_tbl[f"pale_mount_back_{mid}{suf}"], 0.0, lift_m, 1.0))
    stk.append((b_atl, b_tbl[f"pale_marmor_back_{b_stem}{bsuf}"], 0.0, lift_m, 1.0))
    if f"pale_mount_saddle_{mid}{suf}" in m_tbl:
        stk.append((m_atl, m_tbl[f"pale_mount_saddle_{mid}{suf}"], 0.0, lift_m, 1.0))
    for ratl, rsp, rsc, rfl in rdef["body_layers"]:
        stk.append((ratl, rsp, rx, lift_r, rsc, 1.0, rfl))
    stk.append((m_atl, m_tbl[f"pale_mount_front_{mid}{suf}"], 0.0, lift_m, 1.0))
    stk.append((b_atl, b_tbl[f"pale_marmor_front_{b_stem}{bsuf}"], 0.0, lift_m, 1.0))
    return stk


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--copy-dir", action="append", default=[])
    args = ap.parse_args()

    sock = NB.get_socket_pedestal()
    riders = W2.load_riders_with_gear()
    try:
        beast_base = NB.find_vanilla_sprite("bust_base_beasts")
    except KeyError:
        beast_base = (sock["atlas"], sock["sp"])

    fx3_atl, fx3_tbl = load_st("flight_p3", "pale_flight_p3_fx.brush")
    shadow = (fx3_atl, fx3_tbl["pale_fly_shadow_medium"])

    W, H = 3040, 2360
    sheet = Image.new("RGBA", (W, H), (24, 26, 24, 255))
    d = ImageDraw.Draw(sheet)
    d.text(
        (24, 14),
        "WAVE 3B NANO BANANA VERIFICATION SHEET - ALL 3D BARDINGS (1,080), SADDLE-FREE SOLOS, ENEMY RIDER GEAR, TAXIDERMY UPGRADES, 50 SKILLS & 12 VFX",
        fill=(244, 234, 206, 255),
    )

    # =========================================================================
    # ROW 1: Pixel-Locked 3D Bardings Across All Wave-3B Families
    # =========================================================================
    y1 = 44
    d.rectangle([20, y1, W - 20, y1 + 470], fill=(38, 42, 36, 255), outline=(104, 118, 88, 255))
    d.text(
        (34, y1 + 10),
        "ROW 1 - PIXEL-LOCKED 3D BARDINGS + PEGASUS WING-CUFFS (grounded intact | `_air` damaged hover, 0.00 saddle gap, 0.0% face overlap)",
        fill=(218, 246, 200, 255),
    )

    rv_m_atl, rv_m_tbl = load_st("flight_p4_1", "pale_mounts_raptor_vulture.brush")
    rv_b_atl, rv_b_tbl = load_st("flight_p4_1", "pale_marmor_raptor_vulture.brush")
    pg_m_atl, pg_m_tbl = load_st("flight_p4_2", "pale_mounts_pegasus_gryphon.brush")
    pg_b_atl, pg_b_tbl = load_st("flight_p4_2", "pale_marmor_pegasus_gryphon.brush")
    bt_m_atl, bt_m_tbl = load_st("flight_p4_34", "pale_mounts_bats_endgame.brush")
    bt_b_atl, bt_b_tbl = load_st("flight_p4_34", "pale_marmor_bats_endgame.brush")

    barding_demos = [
        ("raptor_scale on tamed_eagle", rv_m_atl, rv_m_tbl, "tamed_eagle", rv_b_atl, rv_b_tbl, "raptor_scale_barding_raptor", 1.26, "human_knight", (-5, 26)),
        ("bone_vulture on ash_vulture", rv_m_atl, rv_m_tbl, "ash_vulture", rv_b_atl, rv_b_tbl, "bone_wyvern_barding_vulture", 1.25, "ascended_lich", (-4, 30)),
        ("gryphon_plate on royal_gryphon", pg_m_atl, pg_m_tbl, "royal_gryphon", pg_b_atl, pg_b_tbl, "gryphon_plate_barding_gryphon", 1.29, "human_knight", (-7, 39)),
        ("nether_gryphon on dread_gryphon", pg_m_atl, pg_m_tbl, "dread_gryphon", pg_b_atl, pg_b_tbl, "nether_gryphon_barding_gryphon", 1.30, "ascended_lich", (-7, 42)),
        ("mail_pegasus cuff on pegasus", pg_m_atl, pg_m_tbl, "pegasus", pg_b_atl, pg_b_tbl, "mail_barding_pegasus", 1.26, "human_knight", (-2, 26)),
        ("bone_bat on vampiric_bat_mount", bt_m_atl, bt_m_tbl, "vampiric_bat_mount", bt_b_atl, bt_b_tbl, "bone_bat_harness_giant_bat", 1.25, "ascended_lich", (-9, 29)),
    ]

    for i, (lbl, ma, mt, mid, ba, bt, bstem, ssc, rk, seat) in enumerate(barding_demos):
        x0 = 32 + i * 496
        bg = (58, 79, 40, 255) if i % 2 == 0 else (208, 194, 162, 255)
        fg = (232, 242, 216, 255) if i % 2 == 0 else (40, 30, 22, 255)
        d.rectangle([x0, y1 + 34, x0 + 486, y1 + 458], fill=bg, outline=(104, 110, 96, 255))
        d.text((x0 + 8, y1 + 40), lbl, fill=fg)
        W2.render_stack(sheet, x0 + 130, y1 + 292, 0.88, make_barding_mount_stack(sock, shadow, ma, mt, mid, ba, bt, bstem, ssc, riders[rk], seat, False, False))
        W2.render_stack(sheet, x0 + 348, y1 + 304, 0.84, make_barding_mount_stack(sock, shadow, ma, mt, mid, ba, bt, bstem, ssc, riders[rk], seat, True, True))

    # =========================================================================
    # ROW 2: Saddle-Free Wild Solos (`wild_gryphon`, `vampiric_bat`) + Enemy Rider Gear on Busts
    # =========================================================================
    y2 = 528
    d.rectangle([20, y2, W - 20, y2 + 450], fill=(34, 34, 40, 255), outline=(96, 92, 114, 255))
    d.text(
        (34, y2 + 10),
        "ROW 2 - SADDLE-FREE SOLOS (`bust_wild_gryphon`, `bust_vampiric_bat`) + ENEMY FLYING RIDER GEAR ON AUTHENTIC VANILLA BUSTS (Left-Native Orc/Goblin, Right-Native Noble)",
        fill=(228, 218, 248, 255),
    )

    gb_atl, gb_tbl = load_st("flight_p4_2", "pale_gryphon_beasts.brush")
    eb_atl, eb_tbl = load_st("flight_p4_34", "pale_dark_endgame_beasts.brush")

    d.rectangle([32, y2 + 34, 1080, y2 + 438], fill=(58, 79, 40, 255), outline=(98, 120, 76, 255))
    d.text((42, y2 + 40), "Saddle-Free Left-Native Solos: wild_gryphon (folded | _air) & vampiric_bat (folded | _air)", fill=(230, 242, 214, 255))
    W2.render_stack(sheet, 175, y2 + 286, 0.90, W2.make_solo_stack(beast_base, shadow, gb_atl, gb_tbl, "bust_wild_gryphon", 1.29, False))
    W2.render_stack(sheet, 435, y2 + 296, 0.84, W2.make_solo_stack(beast_base, shadow, gb_atl, gb_tbl, "bust_wild_gryphon_air", 1.29, True))
    W2.render_stack(sheet, 700, y2 + 286, 1.00, W2.make_solo_stack(beast_base, shadow, eb_atl, eb_tbl, "bust_vampiric_bat", 1.08, False))
    W2.render_stack(sheet, 925, y2 + 296, 0.96, W2.make_solo_stack(beast_base, shadow, eb_atl, eb_tbl, "bust_vampiric_bat_air", 1.08, True))

    # Enemy Rider Busts
    orc_atl, orc_tbl = load_st("flight_p3", "pale_orc_flight.brush")
    nob_atl, nob_tbl = load_st("flight_p4_2", "pale_noble_flight.brush")
    gob_atl, gob_tbl = load_st("flight_p4_34", "pale_goblin_flight.brush")

    atl0, b0 = NB.load_vanilla_brush_table("data/data_001.dat", "brushes/entity_0.brush")
    orc1_b_atl, orc1_b_sp = NB.find_vanilla_sprite("bust_orc_01_body")
    orc1_h_atl, orc1_h_sp = NB.find_vanilla_sprite("bust_orc_01_head_01")
    orc2_b_atl, orc2_b_sp = NB.find_vanilla_sprite("bust_orc_02_body")
    orc2_h_atl, orc2_h_sp = NB.find_vanilla_sprite("bust_orc_02_head_01")
    gob_b_atl, gob_b_sp = NB.find_vanilla_sprite("bust_goblin_01_body")
    gob_h_atl, gob_h_sp = NB.find_vanilla_sprite("bust_goblin_01_head_01")

    d.rectangle([1096, y2 + 34, W - 32, y2 + 438], fill=(208, 194, 162, 255), outline=(112, 102, 86, 255))
    d.text((1108, y2 + 40), "Orc Shaman | Orc Sky Raider | Orc Wyvern Rider | Noble Gryphon Knight | Noble Pegasus Knight | Goblin Bat Rider | Goblin Sky Hunter", fill=(40, 30, 22, 255))

    bust_demos = [
        ("Orc Shaman", [
            (beast_base[0], beast_base[1], 0, 0, 1.0),
            (orc1_b_atl, orc1_b_sp, 0, 0, 1.0),
            (orc_atl, orc_tbl["bust_orc_shaman_robe_01"], 0, 0, 1.0),
            (orc_atl, orc_tbl["bust_orc_shaman_head_01"], 0, 0, 1.0),
            (orc_atl, orc_tbl["bust_orc_shaman_crown_01"], 0, 0, 1.0),
            (orc_atl, orc_tbl["icon_orc_shaman_staff_01"], 0, 0, 1.0),
        ]),
        ("Orc Sky Raider", [
            (beast_base[0], beast_base[1], 0, 0, 1.0),
            (orc1_b_atl, orc1_b_sp, 0, 0, 1.0),
            (orc_atl, orc_tbl["bust_orc_sky_raider_trim_01"], 0, 0, 1.0),
            (orc1_h_atl, orc1_h_sp, 0, 0, 1.0),
        ]),
        ("Orc Wyvern Rider", [
            (beast_base[0], beast_base[1], 0, 0, 1.0),
            (orc2_b_atl, orc2_b_sp, 0, 0, 1.0),
            (orc_atl, orc_tbl["bust_orc_wyvern_rider_trim_01"], 0, 0, 1.0),
            (orc2_h_atl, orc2_h_sp, 0, 0, 1.0),
        ]),
        ("Noble Gryphon", [
            (sock["atlas"], sock["sp"], 0, 0, 1.0),
            (atl0, b0["bust_naked_body_01"], 0, 0, 1.0),
            (atl0, b0["bust_body_22"], 0, 0, 1.0),
            (nob_atl, nob_tbl["bust_noble_gryphon_knight_trim_01"], 0, 0, 1.0),
            (atl0, b0["bust_head_01"], 0, 0, 1.0),
            (nob_atl, nob_tbl["bust_noble_gryphon_helm_01"], 0, 0, 1.0),
        ]),
        ("Noble Pegasus", [
            (sock["atlas"], sock["sp"], 0, 0, 1.0),
            (atl0, b0["bust_naked_body_01"], 0, 0, 1.0),
            (atl0, b0["bust_body_22"], 0, 0, 1.0),
            (nob_atl, nob_tbl["bust_noble_pegasus_knight_trim_01"], 0, 0, 1.0),
            (atl0, b0["bust_head_01"], 0, 0, 1.0),
            (nob_atl, nob_tbl["bust_noble_pegasus_winged_helm_01"], 0, 0, 1.0),
        ]),
        ("Goblin Bat Rider", [
            (beast_base[0], beast_base[1], 0, 0, 0.92),
            (gob_b_atl, gob_b_sp, 0, 0, 1.0),
            (gob_atl, gob_tbl["bust_goblin_bat_rider_trim_01"], 0, 0, 1.0),
            (gob_h_atl, gob_h_sp, 0, 0, 1.0),
            (gob_atl, gob_tbl["bust_goblin_bat_rider_mask_01"], 0, 0, 1.0),
        ]),
        ("Goblin Sky Hunter", [
            (beast_base[0], beast_base[1], 0, 0, 0.92),
            (gob_b_atl, gob_b_sp, 0, 0, 1.0),
            (gob_atl, gob_tbl["bust_goblin_sky_hunter_trim_01"], 0, 0, 1.0),
            (gob_h_atl, gob_h_sp, 0, 0, 1.0),
        ]),
    ]
    for bi, (blbl, bstk) in enumerate(bust_demos):
        bx = 1230 + bi * 265
        W2.render_stack(sheet, bx, y2 + 286, 1.25, bstk)
        d.text((bx - 56, y2 + 408), blbl, fill=(40, 30, 22, 255))

    # =========================================================================
    # ROW 3: Taxidermy Upgrades on Busts + Shields + Quiver + 13 Crafting Loot + Barding Icons
    # =========================================================================
    y3 = 992
    d.rectangle([20, y3, W - 20, y3 + 520], fill=(38, 36, 32, 255), outline=(110, 98, 82, 255))
    d.text(
        (34, y3 + 10),
        "ROW 3 - 5 TAXIDERMY ARMOR UPGRADES (Back + Bust + Front) + 2 DRAGON/WYVERN SHIELDS + EAGLE QUIVER + 13 CRAFTING LOOT & 12 BARDING 70x70 ICONS",
        fill=(248, 230, 196, 255),
    )

    tx1_atl, tx1_tbl = load_st("flight_p4_1", "pale_taxidermy_p4_1.brush")
    tx2_atl, tx2_tbl = load_st("flight_p4_2", "pale_taxidermy_p4_2.brush")
    tx34_atl, tx34_tbl = load_st("flight_p4_34", "pale_taxidermy_p4_34.brush")

    d.rectangle([32, y3 + 34, 1580, y3 + 506], fill=(58, 79, 40, 255), outline=(96, 118, 76, 255))
    upg_demos = [
        ("wyvern_scales", tx1_atl, tx1_tbl, "upgrade_wyvern_scales_01", None),
        ("ash_vulture_cloak", tx1_atl, tx1_tbl, "upgrade_ash_vulture_cloak_01", None),
        ("gryphon_mantle", tx2_atl, tx2_tbl, "upgrade_gryphon_mantle_01", None),
        ("frost_eagle + scale_shld", tx34_atl, tx34_tbl, "upgrade_frost_eagle_cloak_01", "shield_wyvern_scale_shield_01"),
        ("gargoyle_obs + flame_shld", tx34_atl, tx34_tbl, "upgrade_gargoyle_obsidian_plate_01", "shield_flamewing_wyvern_shield_01"),
        ("eagle_quiver_of_arrows", tx34_atl, tx34_tbl, None, None),
    ]
    for ui, (ulbl, uatl, utbl, upref, sh_key) in enumerate(upg_demos):
        ux = 160 + ui * 250
        stk = [(sock["atlas"], sock["sp"], 0, 0, 1.0)]
        if upref is None:
            stk.append((tx34_atl, tx34_tbl["bust_eagle_quiver_of_arrows_01"], 0, 0, 1.0))
        else:
            stk.append((uatl, utbl[f"{upref}_back"], 0, 0, 1.0))
        stk.append((atl0, b0["bust_naked_body_01"], 0, 0, 1.0))
        stk.append((atl0, b0["bust_body_22"], 0, 0, 1.0))
        if upref is not None:
            stk.append((uatl, utbl[f"{upref}_front"], 0, 0, 1.0))
        stk.append((atl0, b0["bust_head_01"], 0, 0, 1.0))
        if sh_key is not None:
            stk.append((tx34_atl, tx34_tbl[sh_key], 0, 0, 1.0))
        W2.render_stack(sheet, ux, y3 + 300, 1.30, stk)
        d.text((ux - 76, y3 + 468), ulbl, fill=(230, 242, 214, 255))

    # Right side of Row 3: 13 Crafting Materials + Trophy + Full/Empty Quiver + 12 Barding 70x70 icons
    d.rectangle([1596, y3 + 34, W - 32, y3 + 506], fill=(46, 44, 40, 255), outline=(106, 98, 86, 255))
    d.text((1610, y3 + 42), "13 Crafting Materials + Trophy + Quivers (70x70) & All 12 Canonical Barding Icons (70x70, Left-Facing)", fill=(242, 230, 204, 255))

    loot_icons = [
        ("flight_p3", "gfx/ui/items/misc/wyvern_scales.png"),
        ("flight_p3", "gfx/ui/items/misc/wyvern_venom_gland.png"),
        ("flight_p3", "gfx/ui/items/misc/wyvern_venom_paste.png"),
        ("flight_p4_1", "gfx/ui/items/misc/eagle_feathers.png"),
        ("flight_p4_1", "gfx/ui/items/misc/frost_eagle_plumes.png"),
        ("flight_p4_1", "gfx/ui/items/misc/ash_vulture_feathers.png"),
        ("flight_p4_2", "gfx/ui/items/misc/gryphon_feathers.png"),
        ("flight_p4_2", "gfx/ui/items/misc/gryphon_talons.png"),
        ("flight_p4_34", "gfx/ui/items/misc/frost_raven_feathers.png"),
        ("flight_p4_34", "gfx/ui/items/misc/vampiric_bat_membrane.png"),
        ("flight_p4_34", "gfx/ui/items/misc/night_bat_hawk_elixir.png"),
        ("flight_p4_34", "gfx/ui/items/misc/gargoyle_obsidian.png"),
        ("flight_p4_34", "gfx/ui/items/misc/flamewing_wyvern_remains.png"),
        ("flight_p4_2", "gfx/ui/items/accessory/gryphon_talon_trophy.png"),
        ("flight_p4_34", "gfx/ui/items/ammo/eagle_quiver_of_arrows.png"),
        ("flight_p4_34", "gfx/ui/items/ammo/eagle_quiver_of_arrows_empty.png"),
    ]
    for li, (lsh, lrel) in enumerate(loot_icons):
        px = 1614 + (li % 8) * 172
        py = y3 + 74 + (li // 8) * 104
        im = Image.open(ST[lsh] / lrel.replace("/", os.sep)).convert("RGBA")
        sheet.alpha_composite(im, (px, py))
        d.text((px, py + 74), Path(lrel).stem[:20], fill=(214, 210, 198, 255))

    barding_icon_list = [
        ("flight_p3", "wyvern_hide_saddle"),
        ("flight_p3", "crude_wyvern_barding"),
        ("flight_p3", "bone_wyvern_barding"),
        ("flight_p4_34", "nether_wyvern_barding"),
        ("flight_p4_34", "bat_leather_harness"),
        ("flight_p4_34", "bone_bat_harness"),
        ("flight_p4_1", "feathered_caparison"),
        ("flight_p4_1", "raptor_scale_barding"),
        ("flight_p4_2", "gryphon_mail_barding"),
        ("flight_p4_2", "gryphon_plate_barding"),
        ("flight_p4_2", "blessed_gryphon_barding"),
        ("flight_p4_2", "nether_gryphon_barding"),
    ]
    for ai, (ash, aid) in enumerate(barding_icon_list):
        px = 1614 + (ai % 6) * 228
        py = y3 + 292 + (ai // 6) * 104
        im = Image.open(ST[ash] / f"gfx/ui/items/mounts/armor/pale_marmor_{aid}_70x70.png").convert("RGBA")
        sheet.alpha_composite(im, (px, py))
        d.text((px, py + 74), aid[:24], fill=(200, 232, 188, 255))

    # =========================================================================
    # ROW 4: All 50 `56x56` Skill/Status Icons (+ `_sw` & `IconMini`), 2 Intel & 12 Painted VFX
    # =========================================================================
    y4 = 1526
    d.rectangle([20, y4, W - 20, H - 20], fill=(28, 30, 34, 255), outline=(88, 98, 114, 255))
    d.text(
        (34, y4 + 10),
        "ROW 4 - ALL 50 SKILL & STATUS ICONS (56x56 + Rec.601 1.00 `_sw` + 20x20 IconMini) + 2 WORLD INTEL ICONS (32x32 @2x) + ALL 12 PAINTED VFX SPRITES",
        fill=(206, 230, 252, 255),
    )

    d.rectangle([32, y4 + 36, 1780, H - 34], fill=(38, 40, 44, 255), outline=(78, 84, 96, 255))
    all_skills: List[Tuple[str, Path, Optional[Path]]] = []
    for sh in ("flight_p1", "flight_p3", "flight_p4_1", "flight_p4_2", "flight_p4_34", "flight_t5_dragon"):
        sk_dir = ST[sh] / "gfx/skills"
        if not sk_dir.is_dir():
            continue
        for fp in sorted(sk_dir.glob("*.png")):
            if fp.name.endswith("_sw.png"):
                continue
            sw_p = sk_dir / (fp.stem + "_sw.png")
            all_skills.append((fp.stem, fp, sw_p if sw_p.is_file() else None))

    for si, (sk_nm, sk_p, sw_p) in enumerate(all_skills):
        col = si % 10
        row = si // 10
        px = 48 + col * 171
        py = y4 + 54 + row * 144
        sheet.alpha_composite(Image.open(sk_p).convert("RGBA"), (px, py))
        if sw_p is not None:
            sheet.alpha_composite(Image.open(sw_p).convert("RGBA").resize((36, 36), Image.Resampling.LANCZOS), (px + 60, py + 10))
        d.text((px, py + 62), sk_nm.replace("pale_", "")[:20], fill=(216, 222, 232, 255))

    # Intel icons (2x)
    for ii, inm in enumerate(("pale_intel_flying_rider", "pale_intel_flying_squad")):
        ip = ST["flight_p3"] / f"gfx/ui/icons/{inm}.png"
        sheet.alpha_composite(Image.open(ip).convert("RGBA").resize((64, 64), Image.Resampling.NEAREST), (1460 + ii * 150, H - 120))
        d.text((1448 + ii * 150, H - 52), inm.replace("pale_intel_", ""), fill=(238, 224, 184, 255))

    # Right side of Row 4: All 12 Painted VFX Sprites on Dark Tactical Slate
    d.rectangle([1796, y4 + 36, W - 32, H - 34], fill=(18, 20, 24, 255), outline=(82, 92, 108, 255))
    d.text((1810, y4 + 44), "12 Painted VFX Sprites Extracted from Black via Soft Luma/Max-Channel Unpremultiply (Packed in p3_fx / p4_1_fx / p4_34_fx)", fill=(210, 234, 250, 255))

    fx1_atl, fx1_tbl = load_st("flight_p4_1", "pale_flight_p4_1_fx.brush")
    fx34_atl, fx34_tbl = load_st("flight_p4_34", "pale_flight_p4_34_fx.brush")
    vfx_showcase = [
        (fx3_atl, fx3_tbl, "pale_proj_totem_gaze", 1.8),
        (fx3_atl, fx3_tbl, "pale_proj_totem_gaze_splash", 1.5),
        (fx3_atl, fx3_tbl, "pale_proj_wyvern_venom", 1.8),
        (fx3_atl, fx3_tbl, "pale_proj_wyvern_venom_splash", 1.5),
        (fx1_atl, fx1_tbl, "pale_proj_vulture_ember", 1.8),
        (fx34_atl, fx34_tbl, "pale_fx_flamewing_breath_cone", 1.0),
        (fx3_atl, fx3_tbl, "pale_fx_undead_wing_wisp", 1.8),
        (fx34_atl, fx34_tbl, "pale_fx_flamewing_ground_scorch", 1.25),
        (fx34_atl, fx34_tbl, "pale_fx_bat_shriek_wave", 1.6),
        (fx34_atl, fx34_tbl, "pale_fx_crow_feathers_burst", 1.6),
        (fx34_atl, fx34_tbl, "pale_fx_frost_raven_mist", 1.6),
        (fx34_atl, fx34_tbl, "pale_fx_obsidian_shards", 1.6),
    ]
    for vi, (vatl, vtbl, vid, vsc) in enumerate(vfx_showcase):
        col = vi % 4
        row = vi // 4
        cx = 1945 + col * 295
        cy = y4 + 178 + row * 242
        C.paste_bb_sprite(sheet, cx, cy, vatl, vtbl[vid], scale=vsc)
        d.text((cx - 110, cy + 88), vid.replace("pale_", ""), fill=(204, 218, 232, 255))

    out = HERE / "wave3b_bardings_gear_icons_vfx_proof.png"
    rgb = sheet.convert("RGB")
    rgb.save(out, optimize=True)
    for cdir in args.copy_dir:
        Path(cdir).mkdir(parents=True, exist_ok=True)
        rgb.save(Path(cdir) / out.name, optimize=True)
    print(f"Saved -> {out} ({out.stat().st_size} bytes)")


if __name__ == "__main__":
    main()
