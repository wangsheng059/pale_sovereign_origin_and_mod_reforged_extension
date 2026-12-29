"""Read original V6 and vanilla brush metadata and unpack unmodified atlas files."""

from pathlib import Path
import sys, json, zipfile, re

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "mod_src/art/flight_p3"))
from p3_painter import read_brush_any

work = ROOT / "mod_src/dist/field_study"
work.mkdir(exist_ok=True, parents=True)
out = {}
sources = {}
for label, path in [
    ("base", "data_001.dat"),
    ("rf", "mod_reforged_assets-0.1.5.zip"),
    ("mod", "zz_local_integration.zip"),
]:
    sources[label] = path
    with zipfile.ZipFile(ROOT / "data" / path) as z:
        for brush in z.namelist():
            if not brush.startswith("brushes/") or not brush.endswith(".brush"):
                continue
            if label == "base" and not re.match("brushes/entity_", brush):
                continue
            if label == "mod" and not re.search(
                "pale_(?:mounts|noble_flight|orc_flight|goblin_flight|lances|fh_people|fh_spiders|rider_kit)",
                brush,
            ):
                continue
            meta = read_brush_any(z.read(brush))
            for k, b in meta.items():
                p = b["sheet"]
                if p in z.NameToInfo:
                    out[k] = dict(path=p, src=label, xy=b["xy"], uv=b["uv"])
(work / "map.json").write_text(json.dumps(out))
if len(sys.argv) > 1:
    for k in sys.argv[1:]:
        print(k, " ".join(n for n in out if re.search(k, n))[:730])
elif (work / "used.json").is_file():
    used = json.loads((work / "used.json").read_text())
    for label, path in sources.items():
        with zipfile.ZipFile(ROOT / "data" / path) as z:
            for p in {out[k]["path"] for k in used if k in out and out[k]["src"] == label}:
                (work / (label + "_" + Path(p).name)).write_bytes(z.read(p))
