"""Corpse overlays for the mod's own body armors: arrows and javelins stuck in the dead.

`human.onDeath` draws `SpriteCorpse + "_arrows"` or `"_javelin"` without asking whether the brush exists, and a missing one
stops the whole function: no loot, no corpse on the tile. The game's own overlays fit, since every armor here shares its canvas.

Writes gfx/pale_corpse_marks.png and brushes/pale_corpse_marks.brush. `--preview <png>` also draws every armor with both.
"""
import io, pathlib, struct, sys, zipfile
from PIL import Image

HERE = pathlib.Path(__file__).resolve().parent
MOD = HERE.parents[1] / "integration" / "pale_sovereign"
GAME = HERE.parents[2]
sys.path.insert(0, str(HERE.parent / "cavalry_p3"))
from p3_core import sdbm64  # noqa: E402

# armor corpse -> the game's body whose overlays it borrows
BORROW = {
    "bust_pc_monk_robe_dead": "01", "bust_pc_battle_monk_coat_dead": "05", "bust_pc_witch_coat_dead": "09",
    "bust_pc_inquisitor_coat_dead": "01", "bust_pc_oath_hauberk_dead": "05", "bust_pc_paladin_plate_dead": "09",
    "bust_pc_exemplar_plate_dead": "01", "bust_pc_priest_vestment_dead": "05", "bust_pc_cardinal_plate_dead": "09",
    "bust_pc_cardinal_vestment_dead": "01", "bust_pc_eternal_plate_dead": "05", "bust_pc_judgement_coat_dead": "09",
    "pale_gilded_bones_dead": "01",
    "bust_fh_scale_buried_king_dead": "01",
    "bust_fh_scale_black_thread_dead": "05",
    "bust_fh_scale_fallen_realm_dead": "09",
}
KINDS = ("arrows", "javelin")


def read_brush(data):
    pos = 6 + 2 + struct.unpack_from("<H", data, 6)[0]
    count = struct.unpack_from("<III", data, pos + 8)[2]
    pos += 8 + 12 + 6
    out = {}
    for _ in range(count):
        n = struct.unpack_from("<H", data, pos + 8)[0]
        name = data[pos + 10:pos + 10 + n].decode("latin1")
        pos += 10 + n + 8
        canvas = struct.unpack_from("<ii", data, pos)
        mid = data[pos + 8:pos + 47]
        pos += 47 + 2 + struct.unpack_from("<H", data, pos + 47)[0]
        box = struct.unpack_from("<8f", data, pos)
        pos += 32 + 3
        out[name] = {"canvas": canvas, "mid": mid, "uv": box[:4], "xy": box[4:]}
    assert pos == len(data)
    return out


def cut(atlas, uv):
    """Atlases are stored bottom up, and `v` counts from that stored top."""
    w, h = atlas.size  # the size in a brush file's header can differ
    return atlas.crop((round(uv[0] * w), round(uv[2] * h), round(uv[1] * w), round(uv[3] * h)))


def main():
    with zipfile.ZipFile(GAME / "data" / "data_001.dat") as z:
        own = read_brush(z.read("brushes/entity_0.brush"))
        atlas = Image.open(io.BytesIO(z.read("gfx/entity_0.png"))).convert("RGBA")
    parts = {(body, kind): own[f"bust_body_{body}_dead_{kind}"] for body in sorted(set(BORROW.values())) for kind in KINDS}
    pad, x, width, height = 4, 4, 512, 128
    sheet, place = Image.new("RGBA", (width, height)), {}
    for key, entry in parts.items():
        piece = cut(atlas, entry["uv"])
        assert x + piece.width + pad <= width and piece.height + 2 * pad <= height
        sheet.paste(piece, (x, pad))
        place[key] = (x, pad, x + piece.width, pad + piece.height)
        x += piece.width + pad
    sheet.save(MOD / "gfx" / "pale_corpse_marks.png", optimize=True)

    names = sorted(f"{corpse}_{kind}" for corpse in BORROW for kind in KINDS)
    ref = b"gfx/pale_corpse_marks.png"
    out = struct.pack("<IHH", 0xBAADFAAD, 17, len(ref)) + ref + struct.pack("<HH4B", width, height, 1, 0, 1, 1)
    out += struct.pack("<IIIHI", 1, 1, len(names), 0, 1000)
    for name in names:
        corpse, kind = name.rsplit("_", 1)
        entry, (x0, y0, x1, y1) = parts[BORROW[corpse], kind], place[BORROW[corpse], kind]
        file = f"corpse_marks/{name}.png".encode()
        out += struct.pack("<QH", sdbm64(name), len(name)) + name.encode() + struct.pack("<Qii", 0xBF795EF4D3FE85C5, *entry["canvas"])
        out += entry["mid"] + struct.pack("<H", len(file)) + file
        out += struct.pack("<8f", x0 / width, x1 / width, y0 / height, y1 / height, *entry["xy"]) + b"\0\0\0"
    (MOD / "brushes" / "pale_corpse_marks.brush").write_bytes(out)
    assert set(read_brush(out)) == set(names)
    print(len(names), "brushes,", x, "px used")

    if "--preview" in sys.argv:
        view = Image.new("RGBA", (13 * 150, 3 * 160), (92, 88, 74, 255))
        for col, corpse in enumerate(BORROW):
            for file in ("pale_crusader_gear", "pale_crusader_boss_gear", "pale_field_art", "pale_fallen_hero_scales"):
                brushes = read_brush((MOD / "brushes" / f"{file}.brush").read_bytes())
                if corpse not in brushes: continue
                body = brushes[corpse]
                art = cut(Image.open(MOD / "gfx" / f"{file}.png").convert("RGBA"), body["uv"]).transpose(Image.FLIP_TOP_BOTTOM)
            for row, kind in enumerate((None,) + KINDS):
                cx, cy = col * 150 + 75, row * 160 + 80
                for piece, xy in ((art, body["xy"]),) + (((sheet.crop(place[BORROW[corpse], kind]).transpose(Image.FLIP_TOP_BOTTOM), parts[BORROW[corpse], kind]["xy"]),) if kind else ()):
                    view.alpha_composite(piece, (round(cx + xy[0]), round(cy - xy[3])))
        view.convert("RGB").save(sys.argv[sys.argv.index("--preview") + 1])


if __name__ == "__main__":
    main()
