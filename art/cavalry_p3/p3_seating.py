"""Build the rider-facing v4 3/4 saddle, reins and interchangeable near arm inserts (46 brushes)."""
from pathlib import Path
import json
import re

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

import p3_core as C

ART = Path(C.ART_DIR)
MOD = Path(C.MOD_ROOT)
PREV = Path(C.PREVIEW_DIR)
ATLAS = MOD / "gfx/pale_mounts_tack_atlas.png"
BRUSH = MOD / "brushes/pale_mounts_tack.brush"
CELL = (172, 148)
ORIGIN = (80, 74)
SS = 8
HANDS = ["leather", "mail", "bone", "iron"]

# Coordinates in upright BB pixels (y increases down from sprite origin), calibrated to v4 3/4 masters!
# family: (seat_drop, (bit_x, bit_y), rein_sag, saddle_width)
RIG = {
    "horse":     (0,  (62, 10), 10, 1.05),
    "camel":     (-1, (62, -5), 12, 1.04),
    "wolf":      (7,  (50, 19), 7,  0.96),
    "hyena":     (6,  (48, 21), 7,  0.94),
    "boar":      (5,  (45, 28), 7,  1.00),
    "spider":    (6,  (43, 34), 6,  0.94),
    "hellhound": (6,  (52, 19), 7,  0.98),
    "serpent":   (0,  (51, -4), 12, 1.03),
}
BITS = {
    "bone_warhorse": (61, 11), "bone_nag": (61, 11), "hellfire_destrier": (61, 11),
    "nightmare": (62, 10), "spectral_warhorse": (62, 10),
    "unicorn": (62, 10), "sanctum_warhorse": (62, 10),
    "bone_camel": (60, -4), "bone_war_camel": (60, -4),
    "serpent_mount": (51, -3), "necroserpent": (51, -4), "gilded_necroserpent": (51, -4),
}

BASE_SOCKETS = {
    "horse": 1.26, "camel": 1.25, "serpent": 1.28, "boar": 1.24,
    "hellhound": 1.24, "wolf": 1.20, "spider": 1.20, "hyena": 1.18,
}
TIER_SCALES = {
    "nag": 0.952, "bone_nag": 0.952,
    "warhorse": 1.000, "bone_warhorse": 1.000, "spectral_warhorse": 1.000,
    "rotten_warhorse": 1.010, "unicorn": 1.016,
    "knight_warhorse": 1.032, "sanctum_warhorse": 1.032,
    "hellfire_destrier": 1.048, "nightmare": 1.048,
    "camel": 1.000, "bone_camel": 1.000, "war_camel": 1.032, "bone_war_camel": 1.032,
    "dire_mount_wolf": 0.983, "rotten_wolf": 0.983,
    "tamed_direwolf": 1.000, "undead_direwolf": 1.000,
    "frenzied_direwolf": 1.012, "frenzied_hellwolf": 1.012, "hellwolf_king": 1.017,
    "tamed_hyena": 0.983, "rotten_hyena": 0.983,
    "frenzied_hyena": 1.000, "frenzied_rotten_hyena": 1.008,
    "war_boar": 1.000, "rotten_boar": 1.000,
    "ironmane_boar": 1.032, "ironmane_rotten_boar": 1.032,
    "spider": 1.000, "rotten_spider": 1.000,
    "venomfang_spider": 1.033, "undead_spider": 1.033,
    "hellhound": 1.000,
    "serpent_mount": 0.976, "necroserpent": 1.000, "gilded_necroserpent": 1.024,
}


def cubic(a, b, c, d, count=48):
    t = np.linspace(0, 1, count)[:, None]
    return (1 - t) ** 3 * np.array(a) + 3 * t * (1 - t) ** 2 * np.array(b) + 3 * t * t * (1 - t) * np.array(c) + t ** 3 * np.array(d)


def tack(mid, family):
    drop, bit, sag, size = RIG[family]
    bx, by = BITS.get(mid, bit)
    spirit = mid == "spectral_warhorse"
    dark = (18, 20, 26) if spirit else (29, 19, 14)
    leather = (66, 74, 86) if spirit else (96, 57, 34)
    light = (154, 164, 178) if spirit else (168, 112, 69)
    if mid in ("nightmare", "hellhound", "hellwolf_king", "hellfire_destrier"):
        leather, light = (64, 53, 55), (118, 98, 92)
    if family == "camel":
        leather, light = (126, 53, 24), (199, 121, 66)
    if family == "serpent":
        leather, light = ((116, 46, 30), (198, 152, 76)) if mid == "gilded_necroserpent" else ((84, 52, 34), (156, 114, 72))
    out = Image.new("RGBA", (CELL[0] * SS, CELL[1] * SS))

    def point(x, y):
        return (round((x + ORIGIN[0]) * SS), round((y + ORIGIN[1]) * SS))

    def stroke(pts, width, col, dy=0, shadow=False):
        path = [point(x, y + dy) for x, y in pts]
        target = Image.new("RGBA", out.size) if shadow else out
        pen = ImageDraw.Draw(target)
        pen.line(path, fill=col, width=round(width * SS), joint="curve")
        r = width * SS / 2
        for x, y in (path[0], path[-1]):
            pen.ellipse((x - r, y - r, x + r, y + r), fill=col)
        if shadow:
            out.alpha_composite(target.filter(ImageFilter.GaussianBlur(SS * 1.15)))

    # Cantle to seat and pommel cradling the rider's rounded lower torso cleanly.
    edge = np.concatenate([
        cubic((-38, -2), (-39, 9), (-25, 12), (-10, 14)),
        cubic((-10, 14), (0, 16), (2, 3), (11, 4)),
        cubic((11, 4), (15, 4), (17, 7), (17, 9)),
    ]) * [size, 1] + [0, drop]
    stroke(edge[5:], 11, (19, 11, 7, 147), -1.1, True)
    stroke(edge[4:], 10, (20, 11, 7, 114), 2, True)
    if family not in ("horse", "camel", "serpent"):
        flap = [point(x, y) for x, y in edge]
        flap += [point(x, y + drop) for x, y in [(13, 18), (-6, 25), (-24, 23), (-37, 17)]]
        pen = ImageDraw.Draw(out)
        pen.polygon(flap, fill=tuple(int(v * 0.77) for v in leather), outline=dark, width=SS)
        stroke(edge[5:-6], 1.3, dark, 8)
        stroke(edge[8:-9], 0.8, leather, 7)
    stroke(edge, 8.8, dark)
    stroke(edge, 6.5, tuple(int(k * 0.7) for k in leather))
    stroke(edge, 4.9, leather, -0.75)
    stroke(edge[9:-18], 1.5, light, -1.65)
    stroke(edge[77:116], 0.9, tuple(min(220, k + 21) for k in light), -2.1)
    for n in (12, 49, 79, 121):
        x, y = edge[n]
        for r, c, dy in ((1.6, dark, 0), (0.93, (203, 157, 87), -0.22)):
            ImageDraw.Draw(out).ellipse((*point(x - r, y - r + dy), *point(x + r, y + r + dy)), fill=c)

    # Leather rein connecting rider hand/pommel naturally to the v4 3/4 cheek bit ring.
    rein = cubic((-8, 6 + drop), (11, 4 + drop), (bx - 24, by + sag), (bx, by))
    stroke(rein[:33], 4, (20, 12, 8, 128), 1.45, True)
    stroke(rein, 3.45, dark)
    stroke(rein, 1.84, leather)
    stroke(rein, 0.74, light, -0.46)
    pen = ImageDraw.Draw(out)
    for r, col in ((2.4, dark), (1.53, (155, 153, 130)), (0.75, dark)):
        pen.ellipse((*point(bx - r, by - r), *point(bx + r, by + r)), fill=col)
    return out.resize(CELL, Image.Resampling.LANCZOS)


def hand_cells():
    master = Image.open(ART / "masters/rein_hands.png").convert("RGBA")
    w, h = master.width // 2, master.height // 2
    for compact in (False, True):
        for i, name in enumerate(HANDS):
            x, y = (i % 2) * w, (i // 2) * h
            cell = master.crop((x, y, x + w, y + h))
            cell = cell.crop(cell.getchannel("A").point(lambda a: 255 if a > 64 else 0).getbbox())
            size = (30, 15) if compact else (37, 18)
            hand = cell.resize(size, Image.Resampling.LANCZOS)
            hand.putalpha(hand.getchannel("A").point(lambda a: 255 if a > 241 else a))
            out = Image.new("RGBA", CELL)
            xy = (ORIGIN[0] - (36 if compact else 38), ORIGIN[1] - 7)
            shade = Image.new("RGBA", size, (20, 11, 7, 0))
            shade.putalpha(hand.getchannel("A").point(lambda a: int(0.62 * a)))
            out.alpha_composite(shade, (xy[0], xy[1] + 2))
            out = out.filter(ImageFilter.GaussianBlur(1.1))
            out.alpha_composite(hand, xy)
            yield "pale_rein_" + name + ("_short" if compact else ""), out


def sprite(im):
    a = im.getchannel("A")
    box = a.point(lambda v: 255 if v > 5 else 0).getbbox()
    x, y, r, b = box
    assert min(x, y, CELL[0] - r, CELL[1] - b) > 0, box
    data = np.asarray(im.crop(box)).copy()
    data[data[:, :, 3] < 6, 3] = 0
    diff = C.rgb_pre_diffuse(data.astype(np.float32), alpha_thresh=138, iterations=5)
    edge = data[:, :, 3] < 98
    data[edge, :3] = diff[edge, :3]
    semi = (data[:, :, 3] > 0) & (data[:, :, 3] < 220)
    luma = 0.299 * data[:, :, 0].astype(np.float32) + 0.587 * data[:, :, 1].astype(np.float32) + 0.114 * data[:, :, 2].astype(np.float32)
    hi = semi & (luma > 174.0)
    if np.any(hi):
        sc = (170.0 / np.maximum(luma[hi], 1.0))[:, None]
        data[hi, :3] = np.clip(np.round(data[hi, :3].astype(np.float32) * sc), 0, 255).astype(np.uint8)
    assert C.check_edge_metrics("tack", data, "none")["whiteEdgePx"] == 0
    return dict(rgba=data, xy=(x - 80, r - 80, 74 - b, 74 - y), canvas=(160, 152), is_decal=False, spill_mode="none")


def build(unicorn_horn_sprite=None):
    manifest = json.loads((PREV / "manifest.json").read_text(encoding="utf8"))
    roster = manifest["ridingLayers"]["ids"]
    catalog = (MOD / "pale_sovereign/mounts_content.nut").read_text(encoding="utf8")
    families = dict(re.findall(r'M.registerMount\("(\w+)",\s*\{[^}]*?Family\s*=\s*"(\w+)"', catalog))
    families["spectral_warhorse"] = "horse"
    assert set(families) == set(roster) and len(roster) == 38
    cells = {mid: tack(mid, families[mid]) for mid in roster}
    if unicorn_horn_sprite is not None:
        # Composite the protruding golden spiral horn onto pale_tack_unicorn so it cleanly pierces
        # above forehead chanfron armors (blessed_barding / knight_barding) in battle and Camp UI.
        hx0, _, _, hy1 = unicorn_horn_sprite["xy"]
        horn_im = Image.fromarray(unicorn_horn_sprite["rgba"], "RGBA")
        px = int(round(ORIGIN[0] + hx0))
        py = int(round(ORIGIN[1] - hy1))
        cells["unicorn"].alpha_composite(horn_im, (px, py))
    sprites = {f"pale_tack_{mid}": sprite(cells[mid]) for mid in roster}
    sprites.update({name: sprite(cell) for name, cell in hand_cells()})
    assert len(sprites) == 46
    C.pack_atlas_and_write_brush(sprites, str(ATLAS), str(BRUSH), "gfx/" + ATLAS.name)
    _, _, parsed = C.parse_brush_verify(BRUSH.read_bytes())
    atlas = Image.open(ATLAS).convert("RGBA")
    sheet = Image.new("RGBA", (9 * CELL[0], 6 * CELL[1]))
    for i, (name, spr) in enumerate(sprites.items()):
        assert C.crop_from_gl_atlas(atlas, parsed[name]).tobytes() == spr["rgba"].tobytes()
        C.paste_bb_sprite(sheet, (i % 9) * CELL[0] + 80, (i // 9) * CELL[1] + 74, atlas, parsed[name])
    sheet.save(PREV / "riding_tack.png", optimize=True)
    manifest["version"] = max(8, manifest.get("version", 8))
    manifest["tack"] = {"columns": 9, "rows": 6, "brushes": list(sprites)}
    manifest["files"] = sorted(set(manifest["files"] + ["riding_tack.png"]))
    manifest["stackOrder"] = ["back", "saddle", "armor_back", "rider", "front", "armor_front", "injury", "tack", "rein_hand"]
    (PREV / "manifest.json").write_text(json.dumps(manifest, indent=2), encoding="utf8")
    review(roster, [families[mid] for mid in roster])
    print("Verified 38 v4 saddle/rein fits (+ unicorn protruding horn) + 8 hand inserts:", atlas.size)


def review(roster, family_ids):
    """Render actual packed v4 3/4 brushes in draw order across all 15 equipment/mirror/damage showcases."""
    import io
    import zipfile
    from PIL import ImageFont
    imgs = {}

    def add(data, image, native=False):
        brushes = C.parse_brush_verify(data, check_uv_overlap=not native)[2]
        for k, sp in brushes.items():
            imgs[k] = (image, sp)

    for key in ("pale_mounts", "pale_mounts_armors", "pale_mounts_tack", "pale_mounts_spectral", "pale_lich", "pale_knights_ext"):
        add((MOD / "brushes" / (key + ".brush")).read_bytes(), Image.open(MOD / "gfx" / (key + "_atlas.png")).convert("RGBA"))
    with zipfile.ZipFile(C.DATA_001) as z:
        for key in ("entity_0", "entity_1", "entity_icons"):
            add(z.read("brushes/" + key + ".brush"), Image.open(io.BytesIO(z.read("gfx/" + key + ".png"))).convert("RGBA"), True)

    families = dict(zip(roster, family_ids))

    def scene(target, pos, mid, barding, weapon, shield, glove, zoom, damage=False, mirror=False, rider="human"):
        family = families[mid]
        drop = RIG[family][0]
        y = dict(horse=27, camel=28, serpent=28, wolf=17, boar=21).get(family, 20)
        rx = -8 if family == "serpent" else -2
        sx = -6 if family == "serpent" else -1
        ax = -6 if family == "serpent" else -1
        body = 0.94
        ts = TIER_SCALES.get(mid, 1.0)
        sock_sc = min(1.32, BASE_SOCKETS[family] * ts)
        m_sc = ts * (sock_sc / (BASE_SOCKETS[family] * ts))

        def place(key, ox=0, oy=0, scale=1.0):
            if key:
                C.paste_bb_sprite(target, *pos, *imgs[key], ox=(-ox if mirror else ox) * zoom, oy=oy * zoom, scale=zoom * scale, flip=mirror)

        def armor(part):
            if barding:
                place("pale_marmor_" + part + "_" + barding + ("_damaged" if damage else ""), scale=m_sc)

        place("bust_base_player", 0, 4, sock_sc)
        place("pale_mount_back_" + mid, scale=m_sc)
        place("pale_mount_saddle_" + mid, scale=m_sc)
        armor("back")
        if rider == "lich":
            for part in ("body", "armor", "head", "helmet"):
                place("pale_lich_" + part, rx, 32 if family != "serpent" else 35)
        elif rider == "ghost":
            for part in ("body", "head"):
                place("pale_ghost_spectral_knight_" + part + "_02", rx - 1, 26 if family != "serpent" else 29)
        elif rider == "necropolis":
            place("pale_necropolis_knight_body", rx, y, body)
            place("pale_necropolis_knight_head", rx, y)
        elif rider == "bone":
            place("bust_skeleton_body_01", rx, y, body)
            place("bust_skeleton_head", rx, y)
        else:
            place("bust_naked_body_01", rx, y, body)
            place("bust_body_03" if glove == "leather" else "bust_body_22", rx, y, body)
            place("bust_head_01", rx, y)
            place("bust_helmet_01", rx, y)
        place("pale_mount_front_" + mid, scale=m_sc)
        armor("front")
        if damage and rider != "ghost":
            place("pale_mount_inj_" + mid, scale=m_sc)
        place("pale_tack_" + mid, scale=m_sc)
        if glove:
            place("pale_rein_" + glove, 0, -round(drop * m_sc), scale=m_sc)
        # Match live handheld anchors retaining native weapon orientation.
        if shield:
            place(shield, sx + (-3 if family == "camel" else 2), y - 4 - (9 if family in ("horse", "camel", "serpent") else 5))
            place(weapon, ax - 13, y - 2 - (9 if "spear" in weapon else 5))
        elif "bow" in weapon:
            place(weapon, ax - 14, y - 8)
        elif "longaxe" in weapon:
            place(weapon, ax - 9, y - 14)
        else:
            place(weapon, ax - 6, y - 7)

    rows = [
        ("01   Open hand slot", "warhorse", "", "", "", "mail"),
        ("02   Sword + round shield", "knight_warhorse", "knight_barding", "icon_sword_03", "shield_round_03", "mail_short"),
        ("03   Spear + kite shield", "sanctum_warhorse", "blessed_barding", "icon_spear_03", "shield_kite_01", ""),
        ("04   Two-handed axe", "war_camel", "scale_camel_barding", "icon_longaxe_01", "", ""),
        ("05   Bone hand", "bone_warhorse", "bone_barding", "", "", "bone", "bone"),
        ("06   Iron gauntlet", "hellfire_destrier", "nether_iron_barding", "", "", "iron", "lich"),
        ("07   Bow", "dire_mount_wolf", "leather_beast_armor_wolf", "icon_hunting_bow", "", ""),
        ("08   Crossbow", "tamed_hyena", "spiked_beast_armor_hyena", "icon_crossbow_01", "", ""),
        ("09   Mace", "ironmane_boar", "ironmane_boar_armor", "icon_mace_01", "", "mail"),
        ("10   Leather sleeve", "venomfang_spider", "spider_carapace", "", "", "leather"),
        ("11   Shield", "hellhound", "bone_plate_beast_armor_hellhound", "", "shield_round_03", "mail_short"),
        ("12   Spectral rider", "spectral_warhorse", "", "icon_named_longaxe_01", "", "", "ghost"),
        ("13   Desert serpent", "serpent_mount", "bone_scale_serpent_armor", "icon_spear_03", "shield_round_03", "leather_short"),
        ("14   Necroserpent", "necroserpent", "nether_gold_serpent_armor", "icon_longaxe_01", "", "bone", "necropolis"),
        ("15   Gilded serpent", "gilded_necroserpent", "nether_gold_serpent_armor", "icon_named_longaxe_01", "", "bone", "necropolis"),
    ]
    page = Image.new("RGBA", (1800, 5 * 377 + 52), (31, 26, 21, 255))
    d = ImageDraw.Draw(page)
    font = ImageFont.truetype("C:/Windows/Fonts/georgiab.ttf", 17)
    d.text((24, 14), "CAVALRY v4 (3/4 DUAL-EYE)   /   Saddle fit, weapon clearance and mirrored damage states", font=font, fill="#ecd4a3")
    for i, (name, mid, armor, weapon, shield, hand, *r) in enumerate(rows):
        x, y = i % 3 * 596 + 10, i // 3 * 377 + 52
        d.text((x + 7, y), name, font=font, fill="#d9c5a0")
        for j in (0, 1):
            xx = x + j * 293
            d.rectangle((xx, y + 27, xx + 289, y + 367), fill="#485336" if j == 0 else "#caba9e")
            scene(page, (xx + (122 if not j else 167), y + 198), mid, armor, weapon, shield, hand, 1.82, bool(j), bool(j), r[0] if r else "human")
    page.save(ART / "riding_equipment.png")


if __name__ == "__main__":
    build()
