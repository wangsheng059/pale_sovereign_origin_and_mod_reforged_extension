"""Register the local goblin head and helmet brushes without resampling any texels."""
from pathlib import Path
import hashlib
import struct

# Area at alpha >= 100 across the three stock ordinary heads has median 1739.
# Pick the nearest whole display width at a common aspect ratio. Bosses aim for
# about 6% more linear size. Keep the head joint, not the top of a crown, fixed.
WIDTH = {0: 65, 1: 63, 2: 64, 8: 58, 9: 58, 10: 59, 11: 56}
HELMETS = {"thorn_crown": 0, "bat_crown": 1, "wolf_helm": 2,
           "goblin_cap": 8, "player_goblin_cap": 8}
BASE = "b64f68b103b4aecda68e415b482f4e15c5f046aac96614bd555f9abb85184032"


def profiles():
    result = {}
    for i in WIDTH:
        for suffix in ("", "_injured", "_dead"):
            result[f"bust_fh_face_{i}{suffix}"] = i
    for name, i in HELMETS.items():
        for suffix in ("", "_damaged", "_dead"):
            result[f"bust_fh_{name}{suffix}"] = i
    return result


def coordinates(name, i, xy):
    scale = WIDTH[i] / 79
    # Fallen heads and detached helmets are registered on their own ground plane.
    pivot_y = -12 if name.endswith("_dead") else 5
    x0, x1, y0, y1 = xy
    return (x0 * scale, x1 * scale, pivot_y + (y0 - pivot_y) * scale, pivot_y + (y1 - pivot_y) * scale)


def register(sprites):
    for name, i in profiles().items():
        item = sprites[name]
        item["xy"] = coordinates(name, i, item["xy"])


def remap(data):
    """Update only the world rectangle in the original version 17 metadata."""
    assert hashlib.sha256(data).hexdigest() == BASE
    raw = bytearray(data)
    magic, version, n = struct.unpack_from("<IHH", raw)
    assert (magic, version) == (0xBAADFAAD, 17)
    count, = struct.unpack_from("<I", raw, 8+n+16)
    pos = 8+n+26
    todo = profiles()
    for _ in range(count):
        length, = struct.unpack_from("<H", raw, pos+8)
        name = raw[pos+10:pos+10+length].decode("ascii")
        pos += 10 + length + 55
        length, = struct.unpack_from("<H", raw, pos)
        pos += 2 + length + 16
        if name in todo:
            rect = struct.unpack_from("<4f", raw, pos)
            struct.pack_into("<4f", raw, pos, *coordinates(name, todo.pop(name), rect))
        pos += 19
    assert not todo and pos == len(raw)
    return bytes(raw)


if __name__ == "__main__":
    target = Path(__file__).resolve().parents[2] / "integration/pale_sovereign/brushes/pale_fh_people.brush"
    target.write_bytes(remap(target.read_bytes()))
