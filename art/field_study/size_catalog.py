"""Resolve the official art-study mounts from installed V6 registration tables."""

from pathlib import Path
from collections import Counter
import json
import hashlib
import re
import zipfile

root = Path(__file__).resolve().parents[3]
source = root / "data/zz_local_integration.zip"
archive = zipfile.ZipFile(source)
work = root / "mod_src/dist/field_study"
work.mkdir(exist_ok=True, parents=True)


def read(name):
    return archive.read("pale_sovereign/" + name + ".nut").decode("utf-8-sig")


flight = read("flight")


def numbers(table):
    text = flight.split(table + " = {", 1)[1].split("}", 1)[0]
    return {k: int(v) for k, v in re.findall(r"(\w+)\s*=\s*(\d+)", text)}


override = numbers("MountSizeOverrides")
ground = numbers("GroundFamilySizes")
flying = {
    k: int(v)
    for k, v in re.findall(
        r'ID\s*=\s*"(\w+)",\s*Size\s*=\s*(\d+)',
        flight.split("FlyingFamilies = {", 1)[1].split("GroundFamilySizes", 1)[0],
    )
}
catalog = {}


def add(mid, name, family, size=None):
    # Order follows getMountSizeValue. No guessed fallback for unknown families.
    value = override.get(
        mid, size if size is not None else {**ground, **flying}[family]
    )
    kind = (
        "MountSizeOverrides"
        if mid in override
        else (
            "SizeClass"
            if size is not None
            else "GroundFamilySizes" if family in ground else "FlyingFamilies"
        )
    )
    catalog[mid] = dict(name=name, family=family, size=value, source=kind)


for path in [
    "mounts_content",
    "mount_modules/wyverns",
    "mount_modules/flying_pegasus_gryphons",
    "mount_modules/flying_bats_endgame",
    "mount_modules/flying_raptors_vultures",
]:
    for mid, body in re.findall(
        r'\.register(?:Flying)?Mount\("(\w+)",\s*\{(.*?)\}\s*[,)]', read(path), re.S
    ):
        name = re.search(r'Name\s*=\s*"([^"]+)"', body)[1]
        family = re.search(r'Family\s*=\s*"(\w+)"', body)[1]
        size = re.search(r"SizeClass\s*=\s*(\d+)", body)
        add(mid, name, family, int(size[1]) if size else None)
sp = read("mount_modules/goblin_giant_spider")
for mid in ("giant_spider", "undead_giant_spider"):
    assert f'"{mid}"' in sp
    add(
        mid,
        "暗洞巨蛛" if mid == "giant_spider" else "骸骨巨蛛",
        "spider",
        int(re.search(r"SizeClass\s*=\s*(\d+)", sp)[1]),
    )
assert len(catalog) == 66, len(catalog)
assert sum(1 for v in catalog.values() if v["family"] in flying) == 27
print("Confirmed sizes:", Counter(v["size"] for v in catalog.values()))
for mid in (
    "warhorse",
    "knight_warhorse",
    "royal_pegasus",
    "royal_gryphon",
    "wyvern_tamed",
    "cave_bat",
    "giant_spider",
):
    print(mid, catalog[mid])
archive.close()
result = {
    "source": source.name,
    "sha256": hashlib.sha256(source.read_bytes()).hexdigest(),
    "mounts": catalog,
}
(work / "sizes.json").write_text(
    json.dumps(result, ensure_ascii=False, indent=2), encoding="utf8"
)
