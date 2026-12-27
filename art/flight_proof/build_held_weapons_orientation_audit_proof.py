r"""
Engine-Accurate True-Flipping Held Weapon & Shield Orientation Proof Sheet (#353)
(`mod_src/art/flight_proof/build_held_weapons_orientation_audit_proof.py`).

Simulates Battle Brothers' exact C++ `actor.onFactionChanged` + `V.syncLeftNativeGreenskinFacing`
per-layer `Flipping` flags (`arms_icon.Flip = !isAlliedWithPlayer()`, `shield_icon.Flip = !isAlliedWithPlayer()`,
`human.Flip = !isAlliedWithPlayer()`, `greenskin.Flip = isAlliedWithPlayer()`, `mount.Flip = !isAlliedWithPlayer()`)
across EVERY custom held weapon (`icon_*`) & shield (`shield_*`) in V4.0 Cavalry & Flight:
  1. `icon_orc_shaman_staff_01` (+ `_bloodied`): Allied Right-Facing Brother, Allied Raised `bgp_undead_orc_shaman`
     (`orc Flip=true, arms Flip=false`), and Enemy `orc_shaman` (`orc Flip=false, arms Flip=true`).
  2. `icon_wyvern_bone_javelin` & `icon_named_wyvern_bone_javelin` (+ `_bloodied`): Allied Right-Facing Brother
     (`arms Flip=false`) & Enemy Left-Facing `orc_wyvern_rider` on `wyvern_tamed` (`mount Flip=true, orc Flip=false, arms Flip=true`).
  3. All 4 custom Lance families (`icon_pale_war_lance`, `icon_pale_heavy_lance` / `named`, `icon_pale_crusader_lance` / `named`,
     `icon_pale_nether_lance`): Allied Right-Facing Mounted Knight (`Flip=false`) vs Enemy Left-Facing Noble Pegasus/Gryphon Knight (`Flip=true`).
  4. Both Dragon/Wyvern Shields (`shield_wyvern_scale_shield_01`, `shield_flamewing_wyvern_shield_01`):
     Allied Right-Facing (`shield Flip=false`) vs Enemy Left-Facing (`shield Flip=true`).
"""

from __future__ import annotations

import argparse
import sys
from pathlib import Path
from PIL import Image, ImageDraw

ROOT = Path(r"D:\Battle Brothers V1.5.2.3")
sys.path.insert(0, str(ROOT / r"mod_src\art\cavalry_p3"))
sys.path.insert(0, str(ROOT / r"mod_src\art\flight_proof"))

import p3_core as C  # noqa: E402
import flight_nb_core as NB  # noqa: E402
import build_live_hex_hpbar_proof_sheet as LH  # noqa: E402


def draw_true_engine_foot_unit(
    canvas: Image.Image,
    cx: int,
    cy: int,
    sock: dict,
    is_allied: bool,
    is_orc_shaman: bool,
    orc_atl: Image.Image,
    orc_tbl: dict,
    riders: dict,
    weapon_tup=None,
    shield_tup=None,
) -> None:
    """Apply exact in-engine per-layer `setHorizontalFlipping` rules without post-flipping the composite!"""
    C.paste_bb_sprite(canvas, cx, cy, sock["atlas"], sock["sp"], ox=0.0, oy=0.0, scale=1.0, flip=False)
    arms_flip = not is_allied  # C++ actor.onFactionChanged: `!isAlliedWithPlayer()`

    if is_orc_shaman:
        # Left-native greenskin layers: `V.syncLeftNativeGreenskinFacing` sets `flip = isAlliedWithPlayer()`!
        orc_flip = is_allied
        C.paste_bb_sprite(canvas, cx, cy, orc_atl, orc_tbl["bust_orc_shaman_robe_01"], flip=orc_flip)
        C.paste_bb_sprite(canvas, cx, cy, orc_atl, orc_tbl["bust_orc_shaman_head_01"], flip=orc_flip)
        C.paste_bb_sprite(canvas, cx, cy, orc_atl, orc_tbl["bust_orc_shaman_crown_01"], flip=orc_flip)
    else:
        # Right-native human layers: `flip = !isAlliedWithPlayer()`
        hum_flip = not is_allied
        for ratl, rsp, rsc, _ in riders["human_knight"]["body_layers"]:
            C.paste_bb_sprite(canvas, cx, cy, ratl, rsp, ox=0.0, oy=0.0, scale=rsc, flip=hum_flip)

    if shield_tup is not None:
        satl, ssp = shield_tup
        C.paste_bb_sprite(canvas, cx, cy, satl, ssp, ox=0.0, oy=0.0, scale=1.0, flip=arms_flip)
    if weapon_tup is not None:
        watl, wsp = weapon_tup
        C.paste_bb_sprite(canvas, cx, cy, watl, wsp, ox=0.0, oy=0.0, scale=1.0, flip=arms_flip)


def draw_true_engine_mounted_unit(
    canvas: Image.Image,
    cx: int,
    cy: int,
    sock: dict,
    is_allied: bool,
    mount_tup: tuple,
    barding_tup: tuple,
    rider_def: dict,
    is_greenskin_rider: bool,
    seat_right: tuple,
    weapon_tup=None,
    shield_tup=None,
    airborne: bool = False,
) -> None:
    """
    Simulate exact per-sprite `setHorizontalFlipping` + `mounts_visuals.nut` `flipX = isFlipped ? -1 : 1`
    seat X mirroring (`mount_flip = !is_allied`, `arms_flip = !is_allied`, `rider_flip = is_allied` if greenskin else `!is_allied`)!
    """
    m_atl, m_tbl, mid, sc = mount_tup
    mount_flip = not is_allied
    arms_flip = not is_allied
    rider_flip = is_allied if is_greenskin_rider else (not is_allied)
    flip_sign = -1.0 if not is_allied else 1.0

    lift = 22.0 if airborne else 0.0
    air_s = "_air" if airborne else ""
    rx = float(seat_right[0]) * flip_sign
    ry = float(seat_right[1]) + lift

    C.paste_bb_sprite(canvas, cx, cy, sock["atlas"], sock["sp"], ox=0.0, oy=4.0, scale=sc, flip=False)
    C.paste_bb_sprite(canvas, cx, cy, m_atl, m_tbl[f"pale_mount_back_{mid}{air_s}"], ox=0.0, oy=lift, flip=mount_flip)
    if barding_tup is not None:
        batl, btbl, bid = barding_tup
        C.paste_bb_sprite(canvas, cx, cy, batl, btbl[f"pale_marmor_back_{bid}{air_s}"], ox=0.0, oy=lift, flip=mount_flip)
    sb_k = f"pale_mount_saddle_{mid}{air_s}"
    if sb_k in m_tbl:
        C.paste_bb_sprite(canvas, cx, cy, m_atl, m_tbl[sb_k], ox=0.0, oy=lift, flip=mount_flip)

    for ratl, rsp, rsc, _ in rider_def["body_layers"]:
        C.paste_bb_sprite(canvas, cx, cy, ratl, rsp, ox=rx, oy=ry, scale=rsc, flip=rider_flip)

    C.paste_bb_sprite(canvas, cx, cy, m_atl, m_tbl[f"pale_mount_front_{mid}{air_s}"], ox=0.0, oy=lift, flip=mount_flip)
    if barding_tup is not None:
        batl, btbl, bid = barding_tup
        C.paste_bb_sprite(canvas, cx, cy, batl, btbl[f"pale_marmor_front_{bid}{air_s}"], ox=0.0, oy=lift, flip=mount_flip)

    if shield_tup is not None:
        satl, ssp = shield_tup
        C.paste_bb_sprite(canvas, cx, cy, satl, ssp, ox=rx + 1.0 * flip_sign, oy=ry - 4.0, flip=arms_flip)
    if weapon_tup is not None:
        watl, wsp = weapon_tup
        C.paste_bb_sprite(canvas, cx, cy, watl, wsp, ox=rx + 1.0 * flip_sign, oy=ry - 2.0, flip=arms_flip)


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--out", type=str, required=True)
    ap.add_argument("--copy", action="append", default=[])
    args = ap.parse_args()

    sock = NB.get_socket_pedestal()
    riders = LH.load_all_riders_and_nomads()
    orc_atl, orc_tbl = NB.load_mod_brush_table("pale_orc_flight.brush")
    lan_atl, lan_tbl = NB.load_mod_brush_table("pale_lances.brush")
    tx_atl, tx_tbl = NB.load_mod_brush_table("pale_taxidermy_p4_34.brush")
    wy_atl, wy_tbl = NB.load_mod_brush_table("pale_mounts_wyvern.brush")
    wm_atl, wm_tbl = NB.load_mod_brush_table("pale_marmor_wyvern.brush")
    pg_atl, pg_tbl = NB.load_mod_brush_table("pale_mounts_pegasus_gryphon.brush")
    pm_atl, pm_tbl = NB.load_mod_brush_table("pale_marmor_pegasus_gryphon.brush")
    vatl, vtbl = NB.load_vanilla_brush_table("data/data_001.dat", "brushes/entity_icons.brush")

    W, H = 2560, 1460
    sheet = Image.new("RGBA", (W, H), (22, 24, 22, 255))
    d = ImageDraw.Draw(sheet)
    d.text(
        (24, 14),
        "#353 ENGINE-ACCURATE HELD WEAPON & SHIELD ORIENTATION AUDIT PROOF (100% RIGHT-NATIVE `icon_*` & `shield_*`: ALLIED `Flip=false -> ↗` vs ENEMY `Flip=true -> ↖`)",
        fill=(246, 236, 202, 255),
    )

    LG, LP = (56, 76, 38, 255), (212, 198, 166, 255)

    # =========================================================================
    # ROW 1: Fixed `icon_orc_shaman_staff_01..04` (+ `_bloodied`) & `wyvern_bone_javelin` / `named`
    # =========================================================================
    d.rectangle([20, 46, 1265, 496], fill=LG, outline=(118, 136, 96, 255), width=2)
    d.text((34, 56), "1. FIXED `icon_orc_shaman_staff_01` (`xy=[8..62, -58..32]`, Right-Native `↗`)", fill=(236, 248, 214, 255))
    shaman_cases = [
        ("Allied Brother (`Flip=F -> ↗`)", True, False, "icon_orc_shaman_staff_01"),
        ("Allied Raised Shaman (`orc=T, arms=F -> ↗`)", True, True, "icon_orc_shaman_staff_01"),
        ("Enemy `orc_shaman` (`orc=F, arms=T -> ↖`)", False, True, "icon_orc_shaman_staff_01"),
        ("Enemy `orc_shaman` (`_bloodied`, `↖`)", False, True, "icon_orc_shaman_staff_01_bloodied"),
    ]
    for i, (lbl, is_al, is_sh, skey) in enumerate(shaman_cases):
        cx = 175 + i * 302
        d.text((cx - 135, 92), lbl, fill=(226, 240, 206, 255))
        # Render 1x and 1.6x
        box = Image.new("RGBA", (200, 200), (0, 0, 0, 0))
        draw_true_engine_foot_unit(box, 100, 140, sock, is_al, is_sh, orc_atl, orc_tbl, riders, weapon_tup=(orc_atl, orc_tbl[skey]))
        sheet.alpha_composite(box, (cx - 100, 100))
        z = box.crop((20, 25, 180, 185)).resize((224, 224), Image.Resampling.NEAREST)
        sheet.alpha_composite(z, (cx - 112, 265))

    d.rectangle([1285, 46, W - 20, 496], fill=LP, outline=(126, 114, 88, 255), width=2)
    d.text((1300, 56), "2. `icon_wyvern_bone_javelin` & `icon_named_wyvern_bone_javelin` (Allied Brother `↗` vs Enemy `orc_wyvern_rider` `↖`)", fill=(38, 28, 20, 255))
    # 2 foot allied/enemy + 2 mounted enemy orc_wyvern_rider (true per-layer flipping, NO post-flip!)
    draw_true_engine_foot_unit(
        sheet, 1420, 310, sock, True, False, orc_atl, orc_tbl, riders,
        weapon_tup=(orc_atl, orc_tbl["icon_wyvern_bone_javelin"]), shield_tup=(tx_atl, tx_tbl["shield_wyvern_scale_shield_01"]),
    )
    d.text((1315, 92), "Allied Brother (`Flip=F -> ↗`)\n`wyvern_bone_javelin` + Scale Shield", fill=(38, 28, 20, 255))

    draw_true_engine_foot_unit(
        sheet, 1690, 310, sock, True, False, orc_atl, orc_tbl, riders,
        weapon_tup=(orc_atl, orc_tbl["icon_named_wyvern_bone_javelin"]), shield_tup=(tx_atl, tx_tbl["shield_flamewing_wyvern_shield_01"]),
    )
    d.text((1580, 92), "Allied Brother (`Flip=F -> ↗`)\n`named_..._javelin` + Flamewing Shield", fill=(38, 28, 20, 255))

    draw_true_engine_mounted_unit(
        sheet, 2015, 365, sock, False, (wy_atl, wy_tbl, "wyvern_tamed", 1.24), (wm_atl, wm_tbl, "crude_wyvern_barding"),
        riders["orc_warrior"], True, (-10, 27), weapon_tup=(orc_atl, orc_tbl["icon_wyvern_bone_javelin"]), airborne=False,
    )
    d.text((1865, 92), "Enemy `orc_wyvern_rider` (Grounded)\n`mount=T, orc=F, arms=T -> ↖`", fill=(38, 28, 20, 255))

    draw_true_engine_mounted_unit(
        sheet, 2355, 365, sock, False, (wy_atl, wy_tbl, "wyvern_tamed", 1.24), (wm_atl, wm_tbl, "crude_wyvern_barding"),
        riders["orc_warrior"], True, (-10, 27), weapon_tup=(orc_atl, orc_tbl["icon_named_wyvern_bone_javelin"]), airborne=True,
    )
    d.text((2205, 92), "Champion `orc_wyvern_rider` (`_air`)\n`mount=T, orc=F, arms=T -> ↖`", fill=(38, 28, 20, 255))

    # =========================================================================
    # ROW 2: All Custom Lances (`pale_lances.brush`) on Bespoke Pegasus & Gryphon (Allied `↗` vs Enemy `↖`)
    # =========================================================================
    d.rectangle([20, 512, W - 20, 982], fill=(40, 46, 38, 255), outline=(112, 126, 96, 255), width=2)
    d.text(
        (34, 522),
        "3. ALL CUSTOM CAVALRY & FLIGHT LANCES (`pale_lances.brush` — Allied Mounted `Flip=false -> ↗` vs Enemy Noble Pegasus / Gryphon Knights `Flip=true -> ↖`)",
        fill=(238, 244, 218, 255),
    )
    lance_cases = [
        ("Allied `royal_pegasus` + `icon_pale_war_lance` (`↗`)", True, "royal_pegasus", 1.26, (-4, 23), "mail_barding_pegasus", "icon_pale_war_lance", "shield_heater_01", False),
        ("Enemy `noble_pegasus_knight` + `icon_pale_heavy_lance` (`↖`)", False, "royal_pegasus", 1.26, (-4, 23), "mail_barding_pegasus", "icon_pale_heavy_lance", "shield_heater_01", True),
        ("Allied `sanctum_pegasus` + `icon_named_pale_crusader_lance` (`↗`)", True, "sanctum_pegasus", 1.26, (-4, 23), "linen_caparison_pegasus", "icon_named_pale_crusader_lance", "shield_kite_01", True),
        ("Enemy `noble_gryphon_knight` + `icon_named_pale_heavy_lance` (`↖`)", False, "royal_gryphon", 1.20, (-7, 23), "gryphon_plate_barding_gryphon", "icon_named_pale_heavy_lance", "shield_kite_01", True),
        ("Allied `bone_pegasus` Lich + `icon_pale_nether_lance` (`↗`)", True, "bone_pegasus", 1.26, (-13, 26), "bone_barding_pegasus", "icon_pale_nether_lance", None, True),
    ]
    for li, (llbl, is_al, mid, sc, seat, bid, lkey, sh_k, is_air) in enumerate(lance_cases):
        lx = 275 + li * 495
        d.text((lx - 220, 554), llbl, fill=(228, 236, 212, 255))
        rk = "ascended_lich" if mid == "bone_pegasus" else "human_knight"
        sh_t = (vatl, vtbl[sh_k]) if sh_k else None
        draw_true_engine_mounted_unit(
            sheet, lx, 860, sock, is_al, (pg_atl, pg_tbl, mid, sc), (pm_atl, pm_tbl, bid),
            riders[rk], False, seat, weapon_tup=(lan_atl, lan_tbl[lkey]), shield_tup=sh_t, airborne=is_air,
        )

    # =========================================================================
    # ROW 3: Custom Dragon Shields & Eagle Quiver (`pale_taxidermy_p4_34.brush` — Allied `↗` vs Enemy `↖`)
    # =========================================================================
    d.rectangle([20, 998, W - 20, H - 20], fill=LP, outline=(126, 114, 88, 255), width=2)
    d.text(
        (34, 1008),
        "4. CUSTOM WYVERN & FLAMEWING SHIELDS (`pale_taxidermy_p4_34.brush` — Allied `shield_icon.Flip=false -> ↗` vs Enemy `shield_icon.Flip=true -> ↖`)",
        fill=(38, 28, 20, 255),
    )
    shield_cases = [
        ("REF Vanilla `shield_kite_01` (Allied `↗`)", True, vatl, vtbl["shield_kite_01"], lan_atl, lan_tbl["icon_pale_war_lance"]),
        ("REF Vanilla `shield_kite_01` (Enemy `↖`)", False, vatl, vtbl["shield_kite_01"], lan_atl, lan_tbl["icon_pale_war_lance"]),
        ("`shield_wyvern_scale_shield_01` (Allied `↗`)", True, tx_atl, tx_tbl["shield_wyvern_scale_shield_01"], orc_atl, orc_tbl["icon_wyvern_bone_javelin"]),
        ("`shield_wyvern_scale_shield_01` (Enemy `↖`)", False, tx_atl, tx_tbl["shield_wyvern_scale_shield_01"], orc_atl, orc_tbl["icon_wyvern_bone_javelin"]),
        ("`shield_flamewing_wyvern_shield_01` (Allied `↗`)", True, tx_atl, tx_tbl["shield_flamewing_wyvern_shield_01"], orc_atl, orc_tbl["icon_named_wyvern_bone_javelin"]),
        ("`shield_flamewing_wyvern_shield_01` (Enemy `↖`)", False, tx_atl, tx_tbl["shield_flamewing_wyvern_shield_01"], orc_atl, orc_tbl["icon_named_wyvern_bone_javelin"]),
    ]
    for si, (slbl, is_al, satl, ssp, watl, wsp) in enumerate(shield_cases):
        sx = 225 + si * 412
        d.text((sx - 185, 1044), slbl, fill=(38, 28, 20, 255))
        box = Image.new("RGBA", (220, 220), (0, 0, 0, 0))
        draw_true_engine_foot_unit(box, 110, 155, sock, is_al, False, orc_atl, orc_tbl, riders, weapon_tup=(watl, wsp), shield_tup=(satl, ssp))
        z = box.crop((15, 25, 205, 205)).resize((285, 270), Image.Resampling.NEAREST)
        sheet.alpha_composite(z, (sx - 142, 1085))

    out_p = Path(args.out)
    out_p.parent.mkdir(parents=True, exist_ok=True)
    rgb = sheet.convert("RGB")
    rgb.save(out_p, "PNG", optimize=True)
    for cp in args.copy:
        cp_p = Path(cp)
        cp_p.parent.mkdir(parents=True, exist_ok=True)
        rgb.save(cp_p, "PNG", optimize=True)
    print(f"PASS: Saved held weapons orientation audit proof -> {out_p} ({out_p.stat().st_size} bytes)")


if __name__ == "__main__":
    main()
