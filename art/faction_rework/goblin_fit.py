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
    dead = name.endswith("_dead")
    pivot_y = -12 if dead else 5
    dx = dy = 0
    if not dead:
        # Align goblin faces & crowns vertically with vanilla bust_goblin_01_head_01 (top y=+39)
        # so the chin clears the chest armor collar instead of burying the torso.
        dy += 6.0
        # The king's jaw projects forward. Centre it over the collar and
        # seat the open crown on the brow without changing its eye clearance.
        if i == 0:
            if "thorn_crown" in name:
                dx, dy = -12, dy - 4
            else:
                dx, dy = -9, dy + 2
        elif "wolf_helm" in name:
            # Hollowed face arch sits cleanly over brow and ears with zero eye occlusion.
            dx, dy = -1, dy + 3.5
        elif "goblin_cap" in name:
            dx, dy = (-4 if "_player_" in name else 4), dy + 3.0
    x0, x1, y0, y1 = xy
    dy += pivot_y * (1 - scale)
    return (x0 * scale + dx, x1 * scale + dx, y0 * scale + dy, y1 * scale + dy)


def register(sprites):
    for name, i in profiles().items():
        item = sprites[name]
        item["xy"] = coordinates(name, i, item["xy"])
    # Keep the hem on the socket and shorten the king's collar, not its width.
    for name in ("bust_fh_silk_coat", "bust_fh_silk_coat_damaged"):
        coat = sprites[name]
        x0, x1, y0, y1 = coat["xy"]
        # The neck opening is between the gold clasps, ahead of the sleeve.
        coat["xy"] = (x0 + 5, x1 + 5, y0, y1 - 2)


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
    import subprocess
    target = Path(__file__).resolve().parents[2] / "integration/pale_sovereign/brushes/pale_fh_people.brush"
    original = subprocess.check_output(["git", "show", "1fe45c06:integration/pale_sovereign/brushes/pale_fh_people.brush"],
                                       cwd=target.parents[3])
    fitted = remap(original)
    current = target.read_bytes()
    if fitted != current:
        assert hashlib.sha256(current).hexdigest() in {BASE, "17ccfa7fa77cfb4157f5289e1edd44b7f79d859a8fdd080b95580673e83f14d5"}
        target.write_bytes(fitted)
