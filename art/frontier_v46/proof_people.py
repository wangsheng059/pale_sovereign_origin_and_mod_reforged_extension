"""Offline brush coordinate audit and 1x/2x grass proof boards for pale_frontier_people.brush.

Decodes only production brushes (never modifies masters or packages) and compares
all 17 normal/phase people, 11 risen variants, corpses, injuries, clan marks,
shields and right-native weapons against vanilla entity_0/1/2/5/entity_icons baselines.
"""
from __future__ import annotations

import json
from pathlib import Path
import sys
from zipfile import ZipFile

import numpy as np
from PIL import Image, ImageDraw, ImageOps

import pack_people as PP
import tactical_proof as tp
from proof_units import save

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
V = ROOT / "integration/pale_sovereign"
OUT = tp.PROOF
SHEET = PP.SHEET


def opaque_bounds(atlas, entry, flip=False, scale=1.0, dx=0, dy=0):
    """Return opaque pixel bounds in Battle Brothers coordinates (X right, Y up)."""
    canvas = Image.new("RGBA", (320, 320))
    cx, cy = 160, 160
    tp.C.paste_bb_sprite(canvas, cx, cy, atlas, entry, ox=dx, oy=dy, flip=flip, scale=scale)
    arr = np.asarray(canvas)
    mask = arr[:, :, 3] >= 32
    if not mask.any():
        return None
    ys, xs = np.where(mask)
    x0 = int(xs.min()) - cx
    x1 = int(xs.max()) - cx + 1
    # BB Y grows upward, opposite to image Y.
    y1 = cy - int(ys.min())
    y0 = cy - (int(ys.max()) + 1)
    cx_mass = float(xs.mean() - cx)
    cy_mass = float(cy - ys.mean())
    crop = canvas.crop((int(xs.min()), int(ys.min()), int(xs.max()) + 1, int(ys.max()) + 1))
    arr_c = np.asarray(crop)
    m_c = arr_c[:, :, 3] >= 128
    if m_c.any() and tp.ndi.binary_erosion(m_c, iterations=1).any():
        st = tp.stats(crop)
    else:
        st = {"flat_frac": 0.0, "med": 0.0, "p90": 0.0, "texture": 0.0}
    return {
        "x0": x0, "x1": x1, "y0": y0, "y1": y1,
        "w": x1 - x0, "h": y1 - y0,
        "cx": round(cx_mass, 2), "cy": round(cy_mass, 2),
        "flat_frac": st["flat_frac"], "med": st["med"], "p90": st["p90"], "texture": st["texture"],
    }


def composite_bounds(layers):
    """Composite a sequence of (sheet, key, flip, scale, dx, dy) and return BB coords."""
    canvas = Image.new("RGBA", (360, 360))
    cx, cy = 180, 180
    for sheet, key, flip, scale, dx, dy in layers:
        tp.place(canvas, key, sheet, (cx, cy), dx=dx, dy=dy, scale=scale, flip=flip)
    arr = np.asarray(canvas)
    mask = arr[:, :, 3] >= 32
    if not mask.any():
        return None
    ys, xs = np.where(mask)
    x0 = int(xs.min()) - cx
    x1 = int(xs.max()) - cx + 1
    y1 = cy - int(ys.min())
    y0 = cy - (int(ys.max()) + 1)
    crop = canvas.crop((int(xs.min()), int(ys.min()), int(xs.max()) + 1, int(ys.max()) + 1))
    arr_c = np.asarray(crop)
    m_c = arr_c[:, :, 3] >= 128
    if m_c.any() and tp.ndi.binary_erosion(m_c, iterations=1).any():
        st = tp.stats(crop)
    else:
        st = {"flat_frac": 0.0, "med": 0.0, "p90": 0.0, "texture": 0.0}
    return {
        "x0": x0, "x1": x1, "y0": y0, "y1": y1,
        "w": x1 - x0, "h": y1 - y0,
        "cx": round(float(xs.mean() - cx), 2),
        "flat_frac": st["flat_frac"], "med": st["med"], "p90": st["p90"], "texture": st["texture"],
    }


def draw_ruler_lines(board, origin_y, lines):
    """Overlay thin semi-transparent horizontal BB-coordinate guides on a proof board."""
    overlay = Image.new("RGBA", board.size, (0, 0, 0, 0))
    draw = ImageDraw.Draw(overlay)
    for bb_y, color in lines:
        py = int(round(origin_y - bb_y))
        if 0 <= py < board.height:
            draw.line([(0, py), (board.width - 1, py)], fill=color, width=1)
    return Image.alpha_composite(board, overlay)


def verify_catalog():
    """Verify brush integrity, disjoint names, and UI orientation files."""
    record = json.loads((HERE / "people.json").read_text(encoding="utf-8"))
    atlas, table = tp.parts(SHEET)
    assert set(table) == set(record["brushes"]), "Brush table mismatch against people.json"
    for other in ("pale_frontier_v46", "pale_frontier_mammoths", "pale_frontier_animals", "pale_mounts"):
        overlap = set(table) & set(tp.parts(other)[1])
        assert not overlap, f"Brush collision with {other}: {sorted(overlap)[:5]}"
    for rel, expected_wh in record["paths"].items():
        path = V / "gfx/ui" / rel
        assert path.is_file(), f"Missing UI image {path}"
        with Image.open(path) as img:
            assert list(img.size) == expected_wh and img.getbbox(), f"Invalid UI image {path}"
    return record, atlas, table


def place_person(board, pos, ident, *, raised=False, hurt=False, flip=False, socket=True):
    """Place one frontier figure from pale_frontier_people.brush at exact runtime coordinates."""
    key = PP.token(ident, raised)
    orc = ident.startswith("orc_")
    if socket:
        base = "bust_base_orcs" if orc else ("bust_base_undead" if ident.startswith("skeleton_") else "bust_base_wildmen_01")
        sheet = "entity_2" if orc else ("entity_5" if base == "bust_base_wildmen_01" else "entity_0")
        tp.place(board, base, sheet, pos)
    tp.place(board, key, SHEET, pos, flip=flip)
    if hurt:
        tp.place(board, key + "_injured", SHEET, pos, flip=flip)
    tp.place(board, key + "_head", SHEET, pos, flip=flip)
    if hurt:
        tp.place(board, key + "_head_injured", SHEET, pos, flip=flip)


def place_corpse(board, pos, ident, *, raised=False, decal="arrows", flip=False):
    """Place one fallen frontier corpse composite with optional projectile/guts decal."""
    key = PP.token(ident, raised)
    tp.place(board, key + "_dead", SHEET, pos, flip=flip)
    tp.place(board, key + "_kit_dead", SHEET, pos, flip=flip)
    tp.place(board, key + "_head_dead_bloodpool", SHEET, pos, flip=flip)
    tp.place(board, key + "_head_dead", SHEET, pos, flip=flip)
    if decal:
        tp.place(board, key + "_kit_dead_" + decal, SHEET, pos, flip=flip)


def audit_coordinates(record, atlas, table):
    """Measure vanilla baselines and every frontier people/gear sprite in BB coordinates."""
    van = {}
    van["human_body_head"] = composite_bounds([
        ("entity_0", "bust_naked_body_01", False, 1.0, 0, 0),
        ("entity_5", "bust_body_96", False, 1.0, 0, 0),
        ("entity_0", "bust_head_01", False, 1.0, 0, 0),
    ])
    van["human_head_01"] = opaque_bounds(*tp.parts("entity_0")[:1], tp.parts("entity_0")[1]["bust_head_01"])
    van["skeleton_heavy"] = composite_bounds([
        ("entity_1", "bust_skeleton_body_03", False, 1.0, 0, 0),
        ("entity_1", "bust_skeleton_head_03", False, 1.0, 0, 0),
    ])
    for idx in (1, 2, 3, 4):
        van[f"orc_0{idx}"] = composite_bounds([
            ("entity_2", f"bust_orc_0{idx}_body", False, 1.0, 0, 0),
            ("entity_2", f"bust_orc_0{idx}_head_01", False, 1.0, 0, 0),
        ])
    icons_atlas, icons_tbl = tp.parts("entity_icons")
    for k in ("icon_orc_weapon_03", "icon_orc_weapon_04", "shield_orc_01", "shield_orc_02"):
        van[k] = opaque_bounds(icons_atlas, icons_tbl[k])

    people_rows = {}
    warnings = []
    for ident in PP.PEOPLE:
        for raised in (False, True):
            if raised and ident not in PP.RAISED:
                continue
            key = PP.token(ident, raised)
            body_b = opaque_bounds(atlas, table[key])
            head_b = opaque_bounds(atlas, table[key + "_head"])
            full_b = composite_bounds([(SHEET, key, False, 1.0, 0, 0), (SHEET, key + "_head", False, 1.0, 0, 0)])
            inj_b = opaque_bounds(atlas, table[key + "_injured"])
            hinj_b = opaque_bounds(atlas, table[key + "_head_injured"])
            corpse_b = composite_bounds([
                (SHEET, key + "_dead", False, 1.0, 0, 0),
                (SHEET, key + "_kit_dead", False, 1.0, 0, 0),
                (SHEET, key + "_head_dead", False, 1.0, 0, 0),
            ])
            assert body_b and head_b and full_b and inj_b and hinj_b and corpse_b, f"Empty layer on {key}"
            meta = record["metrics"][key]
            row = {
                "ident": ident, "raised": raised, "orc_left_native": ident.startswith("orc_"),
                "full": full_b, "body": body_b, "head": head_b, "corpse": corpse_b,
                "eye_y": meta["eye_y"], "bottom_target": meta["bottom"],
                "source_flat": meta["source_flat"], "head_top": head_b["y1"], "head_chin": head_b["y0"],
            }
            # Check key art guidelines: bottom arc flat_frac, texture, and vertical envelope.
            if meta["source_flat"] > 0.28:
                warnings.append(f"{key}: source_flat={meta['source_flat']} > 0.28")
            if full_b["texture"] > 55.0:
                warnings.append(f"{key}: 1x texture={full_b['texture']} > 55")
            if not ident.startswith("orc_") and not ident.startswith("skeleton_"):
                # Compare northern human head-top against vanilla bust_head_01 (+47..+48) & helmeted (+55).
                if head_b["y1"] > 62 or head_b["y1"] < 44:
                    warnings.append(f"{key}: human head_top={head_b['y1']} outside [44,62]")
            elif ident.startswith("orc_"):
                # Compare orc head-top against vanilla orc_01..04 (+43..+72).
                if head_b["y1"] > 66 or head_b["y1"] < 40:
                    warnings.append(f"{key}: orc head_top={head_b['y1']} outside [40,66]")
            people_rows[key] = row

    gear_rows = {}
    for key in sorted(table):
        if key.startswith(("icon_fh_", "shield_fh_", "fh_clan_")) or key.endswith("_wreck"):
            b = opaque_bounds(atlas, table[key])
            assert b is not None, f"Empty gear brush {key}"
            entry_xy = list(table[key]["xy"])
            row = {"xy": entry_xy, **b}
            if key.startswith(("icon_fh_", "shield_fh_")):
                row["right_native_ok"] = (entry_xy[0] >= 0 and b["cx"] > 0)
                if not row["right_native_ok"]:
                    warnings.append(f"{key}: violated right-native rule xy={entry_xy} cx={b['cx']}")
            gear_rows[key] = row

    report = {
        "sheet": SHEET,
        "sprite_count": len(table),
        "vanilla_baselines": van,
        "people": people_rows,
        "gear": gear_rows,
        "warnings": warnings,
    }
    OUT.mkdir(parents=True, exist_ok=True)
    (OUT / "people_coords_report.json").write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    return report


def build_orc_ruler(report):
    """Row 0: vanilla orc_01..04 + 7 Scar + 3 Warlord bosses (left-native). Row 1: flipped right-facing."""
    orcs = [k for k in PP.PEOPLE if k.startswith("orc_")]
    cols = 4 + len(orcs)  # 14 columns
    cw, ch = 128, 176
    board = tp.grass(cols * cw, ch * 2)
    van = report["vanilla_baselines"]
    for row in (0, 1):
        oy = row * ch + 98
        flip = bool(row == 1)
        for i, idx in enumerate((1, 2, 3, 4)):
            pos = (cw // 2 + i * cw, oy)
            tp.place(board, "bust_base_orcs", "entity_2", pos)
            tp.place(board, f"bust_orc_0{idx}_body", "entity_2", pos, flip=flip)
            tp.place(board, f"bust_orc_0{idx}_head_01", "entity_2", pos, flip=flip)
        for j, ident in enumerate(orcs):
            pos = (cw // 2 + (4 + j) * cw, oy)
            place_person(board, pos, ident, flip=flip)
        board = draw_ruler_lines(board, oy, [
            (0, (255, 255, 255, 90)),
            (-55, (255, 220, 80, 140)),
            (van["orc_01"]["y1"], (120, 235, 140, 140)),
            (van["orc_03"]["y1"], (100, 190, 255, 140)),
        ])
    save("people_ruler_orc", board)


def build_human_ruler(report):
    """Vanilla human & skeleton baselines vs 5 Northern humans + 2 Conqueror phases (right & enemy-left)."""
    humans = [k for k in PP.PEOPLE if not k.startswith("orc_")]
    cols = 2 + len(humans)  # 9 columns
    cw, ch = 132, 176
    board = tp.grass(cols * cw, ch * 2)
    van = report["vanilla_baselines"]
    for row in (0, 1):
        oy = row * ch + 98
        flip = bool(row == 1)
        # Col 0: vanilla human barbarian-armored
        p0 = (cw // 2, oy)
        tp.place(board, "bust_base_wildmen_01", "entity_5", p0)
        tp.place(board, "bust_naked_body_01", "entity_0", p0, flip=flip)
        tp.place(board, "bust_body_96", "entity_5", p0, flip=flip)
        tp.place(board, "bust_head_01", "entity_0", p0, flip=flip)
        # Col 1: vanilla skeleton heavy
        p1 = (cw // 2 + cw, oy)
        tp.place(board, "bust_base_undead", "entity_0", p1)
        tp.place(board, "bust_skeleton_body_03", "entity_1", p1, flip=flip)
        tp.place(board, "bust_skeleton_head_03", "entity_1", p1, flip=flip)
        for j, ident in enumerate(humans):
            place_person(board, (cw // 2 + (2 + j) * cw, oy), ident, flip=flip)
        board = draw_ruler_lines(board, oy, [
            (0, (255, 255, 255, 90)),
            (-54, (255, 220, 80, 140)),
            (van["human_head_01"]["y0"], (255, 130, 120, 120)),
            (van["human_head_01"]["y1"], (120, 235, 140, 150)),
        ])
    save("people_ruler_human", board)


def build_risen_and_hurt():
    """Row 0: 11 risen figures. Row 1: 11 risen figures with injured overlays. Row 2: 11 normal injured."""
    cw, ch = 128, 174
    board = tp.grass(len(PP.RAISED) * cw, ch * 3)
    for i, ident in enumerate(PP.RAISED):
        x = cw // 2 + i * cw
        place_person(board, (x, 96), ident, raised=True, hurt=False)
        place_person(board, (x, ch + 96), ident, raised=True, hurt=True)
        place_person(board, (x, 2 * ch + 96), ident, raised=False, hurt=True)
    save("people_risen_and_hurt", board)


def build_corpses():
    """All 17 normal + 11 risen fallen corpses with arrows/javelin/guts decals."""
    items = [(ident, False) for ident in PP.PEOPLE] + [(ident, True) for ident in PP.RAISED]
    cols = 7
    rows = (len(items) + cols - 1) // cols
    cw, ch = 152, 118
    board = tp.grass(cols * cw, rows * ch)
    decals = ("", "arrows", "javelin", "guts")
    for idx, (ident, raised) in enumerate(items):
        r, c = divmod(idx, cols)
        place_corpse(board, (cw // 2 + c * cw, ch // 2 + r * ch), ident, raised=raised, decal=decals[idx % 4])
    save("people_corpses", board)


def build_gear_and_mounts():
    """Row 0: right-native weapons unobstructed vs vanilla. Row 1: shields + wrecks + clan marks. Row 2: V4.6 mounted."""
    cw, ch = 178, 192
    cols = 8
    board = tp.grass(cols * cw, ch * 3)
    # Row 0: vanilla weapon benchmarks (cols 0-1) + all 6 icon_fh_* unobstructed (cols 2-7)
    oy0 = 100
    for idx, wref in enumerate(("icon_cleaver_01", "icon_orc_weapon_04")):
        pos = (cw // 2 + idx * cw, oy0)
        tp.place(board, "bust_base_player", "entity_0", pos)
        tp.place(board, "bust_naked_body_01", "entity_0", pos)
        tp.place(board, "bust_head_01", "entity_0", pos)
        tp.place(board, wref, "entity_icons", pos)
    for i, (wkey, _, _, _) in enumerate(PP.HANDS):
        pos = (cw // 2 + (i + 2) * cw, oy0)
        tp.place(board, "bust_base_orcs", "entity_2", pos)
        ident = ("orc_scar_snatcher", "orc_bone_flayer", "orc_bone_flayer", "orc_ironscar_ravager",
                 "orc_feral_boar_reaver", "orc_crimson_chanter")[i]
        place_person(board, pos, ident, flip=True, socket=False)
        tp.place(board, "icon_fh_" + wkey, SHEET, pos)

    # Row 1: vanilla shield_orc_01 (col 0), 3 intact+damaged clan shields (cols 1-3, 4-6), 3 wrecks (col 7)
    oy1 = ch + 100
    pos0 = (cw // 2, oy1)
    tp.place(board, "bust_base_orcs", "entity_2", pos0)
    tp.place(board, "bust_orc_03_body", "entity_2", pos0, flip=True)
    tp.place(board, "bust_orc_03_head_01", "entity_2", pos0, flip=True)
    tp.place(board, "shield_orc_01", "entity_icons", pos0)
    for i, clan in enumerate(PP.CLANS):
        for dmg in (0, 1):
            col = 1 + i + 3 * dmg
            pos = (cw // 2 + col * cw, oy1)
            tp.place(board, "bust_base_orcs", "entity_2", pos)
            if clan == "skullsplitter":
                place_person(board, pos, "orc_bone_flayer_shield", flip=True, socket=False)
            else:
                tp.place(board, "bust_orc_03_body", "entity_2", pos, flip=True)
                tp.place(board, f"fh_clan_{clan}_{'worn' if dmg else 'plate'}", SHEET, pos, flip=True)
                tp.place(board, "bust_orc_03_head_01", "entity_2", pos, flip=True)
            tp.place(board, f"shield_fh_{clan}{'_damaged' if dmg else ''}", SHEET, pos)
    for idx, clan in enumerate(PP.CLANS):
        tp.place(board, f"fh_{clan}_wreck", SHEET, (cw // 2 + 7 * cw, ch + 44 + idx * 54))

    # Row 2: 2 clan marks on left-native vanilla orcs (cols 0-1) + 6 mounted V4.6 composites (cols 2-7)
    oy2 = 2 * ch + 106
    for i, (clan, suffix) in enumerate((("bloodfang", "paint"), ("mirefang", "paint"))):
        pos = (cw // 2 + i * cw, oy2)
        tp.place(board, "bust_base_orcs", "entity_2", pos)
        tp.place(board, "bust_orc_02_body", "entity_2", pos)
        tp.place(board, f"fh_clan_{clan}_{suffix}", SHEET, pos)
        tp.place(board, "bust_orc_02_head_01", "entity_2", pos)
    mounted_specs = [
        ("pale_frontier_mammoths", "war_mammoth", "", "pale_frontier_mammoths", "mammoth_iron_spiked_barding",
         "barbarian_khan_boss", -13, 36, 0.94, 1.32, 0),
        ("pale_mounts", "tamed_direwolf", "", None, None,
         "barbarian_wolf_marauder", -5, 17, 0.94, 1.20, 0),
        ("pale_mounts_raptor_vulture", "frost_eagle_mount", "", None, None,
         "barbarian_frost_eagle_rider", -6, 20, 0.94, 1.18, 0),
        ("pale_mounts_raptor_vulture", "frost_eagle_mount", "_air", None, None,
         "barbarian_frost_eagle_rider", -6, 20, 0.94, 1.18, 22),
        ("pale_mounts", "war_boar", "", "pale_frontier_mammoths", "bone_spike_boar_saddle",
         "orc_feral_boar_reaver", -6, 21, 0.90, 1.24, 0),
        ("pale_mounts", "nightmare", "", "pale_frontier_mammoths", "blackstone_imperial_barding",
         "skeleton_boss_eternal", -6, 29, 0.94, 1.26, 0),
    ]
    for j, (msheet, mid, mair, bsheet, bid, rider, rx, ry, rscale, sscale, lift) in enumerate(mounted_specs):
        pos = (cw // 2 + (2 + j) * cw, oy2)
        mpos = (pos[0], pos[1] - lift)
        tp.place(board, "bust_base_player", "entity_0", pos, 0, 4, sscale)
        tp.place(board, f"pale_mount_back_{mid}{mair}", msheet, mpos)
        tp.place(board, f"pale_mount_saddle_{mid}{mair}", msheet, mpos)
        if bid:
            tp.place(board, f"pale_marmor_back_{bid}", bsheet, mpos)
        rflip = rider.startswith("orc_")
        rpos = (mpos[0] + rx, mpos[1] - ry)
        tp.place(board, PP.token(rider, False), SHEET, rpos, scale=rscale, flip=rflip)
        tp.place(board, PP.token(rider, False) + "_head", SHEET, rpos, scale=1.0, flip=rflip)
        tp.place(board, f"pale_mount_front_{mid}{mair}", msheet, mpos)
        if bid:
            tp.place(board, f"pale_marmor_front_{bid}", bsheet, mpos)
    save("people_gear_and_mounts", board)


def main():
    record, atlas, table = verify_catalog()
    report = audit_coordinates(record, atlas, table)
    build_orc_ruler(report)
    build_human_ruler(report)
    build_risen_and_hurt()
    build_corpses()
    build_gear_and_mounts()
    van = report["vanilla_baselines"]
    print(f"Verified {SHEET}: {report['sprite_count']} brushes, {len(report['people'])} figures, {len(report['gear'])} gear sprites.")
    print(f"Vanilla refs: human_head_01 y=[{van['human_head_01']['y0']},{van['human_head_01']['y1']}], "
          f"orc_01 y=[{van['orc_01']['y0']},{van['orc_01']['y1']}], "
          f"orc_03 y=[{van['orc_03']['y0']},{van['orc_03']['y1']}], "
          f"orc_04 y=[{van['orc_04']['y0']},{van['orc_04']['y1']}], "
          f"skeleton_heavy y=[{van['skeleton_heavy']['y0']},{van['skeleton_heavy']['y1']}]")
    bad_gear = [k for k, v in report["gear"].items() if "right_native_ok" in v and not v["right_native_ok"]]
    print(f"Right-native weapon/shield check: {sum(1 for v in report['gear'].values() if 'right_native_ok' in v)} checked, {len(bad_gear)} violations.")
    if report["warnings"]:
        print("WARNINGS:")
        for w in report["warnings"]:
            print("  -", w)
    else:
        print("WARNINGS: 0 (all coordinate, flat_frac, texture, and right-native checks passed).")


if __name__ == "__main__":
    main()
