"""Map faction goblin head names to the vanilla goblin blood pool without copying textures."""
import struct
import zipfile

from build_corpse_marks import GAME, MOD, read_brush, sdbm64


def main():
    with zipfile.ZipFile(GAME / "data" / "data_001.dat") as z:
        table = z.read("brushes/entity_2.brush")
    pool = read_brush(table)["bust_goblin_01_head_01_dead_bloodpool"]
    names = [f"bust_fh_face_{i}_dead_bloodpool" for i in (0, 1, 2, 8, 9, 10, 11)]
    header = 8 + struct.unpack_from("<H", table, 6)[0] + 8
    out = table[:header] + struct.pack("<IIIHI", 1, 1, len(names), 0, 1000)
    for name in names:
        filename = f"corpse_marks/{name}.png".encode()
        out += struct.pack("<QH", sdbm64(name), len(name)) + name.encode()
        out += struct.pack("<Qii", 0xBF795EF4D3FE85C5, *pool["canvas"])
        out += pool["mid"] + struct.pack("<H", len(filename)) + filename
        out += struct.pack("<8f", *pool["uv"], *pool["xy"]) + bytes(3)
    assert read_brush(out) == dict.fromkeys(names, pool)
    (MOD / "brushes" / "pale_fh_face_pools.brush").write_bytes(out)


if __name__ == "__main__":
    main()
