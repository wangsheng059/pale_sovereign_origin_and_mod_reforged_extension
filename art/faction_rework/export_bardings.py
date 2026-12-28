"""Repack every flight barding variant against the matching V6 mounted brush."""
from pathlib import Path
import shutil
import sys

from PIL import Image

from export_mounts import ART, MASTERS, OUT, compare
import repack_nb_wave3b_bardings as wave


def chroma(src):
    with Image.open(src) as image:
        red, green, blue = image.convert("RGB").getpixel((0, 0))
        return "green" if green > max(red, blue) else "magenta"


def export():
    scratch = OUT / "inputs/mod_src/art"
    wave.ART = scratch
    proof = scratch / "flight_proof"
    proof.mkdir(exist_ok=True)
    wave.HERE = proof
    shutil.copyfile(ART / "flight_proof/full_repaint_manifest.json", proof / "full_repaint_manifest.json")
    shards = sorted({j["shard"] for j in wave.BARDING_JOBS})
    for shard in shards:
        host = OUT / shard.removeprefix("flight_")
        armor = scratch / shard / "staged_nb"
        for source in (host / "brushes").glob("pale_mounts_*.brush"):
            if "wrecks" not in source.name:
                (armor / "brushes").mkdir(parents=True, exist_ok=True)
                shutil.copyfile(source, armor / "brushes" / source.name)
    wave.BP.MASTERS_DIR = scratch / "flight_p4_2/masters"
    wave.BP.ensure_skeletal_pegasus_femur_trimmed = lambda: None
    original = wave.NB.process_barding_set

    def from_masters(bid, bare, clad, cfg, *args, **kwargs):
        for inputs, key in [(bare, "bare_chroma"), (clad, "armored_chroma")]:
            for src in inputs.values():
                if src.read_bytes() != (MASTERS / src.name).read_bytes():
                    raise ValueError("Stale 3D source " + src.name)
            cfg[key] = chroma(inputs["folded"])
            assert cfg[key] == chroma(inputs["spread"])
        return original(bid, bare, clad, cfg, *args, **kwargs)

    wave.NB.process_barding_set = from_masters
    old = sys.argv
    try:
        sys.argv = [str(wave.__file__)]
        wave.main()
    finally:
        sys.argv = old
        wave.NB.process_barding_set = original
    for shard in shards:
        src = scratch / shard / "staged_nb"
        dest = OUT / shard.removeprefix("flight_")
        for path in src.rglob("*.*"):
            if path.is_file() and not path.name.startswith("pale_mounts_"):
                target = dest / path.relative_to(src)
                target.parent.mkdir(exist_ok=True, parents=True)
                shutil.copyfile(path, target)
        compare(dest)


if __name__ == "__main__":
    export()
