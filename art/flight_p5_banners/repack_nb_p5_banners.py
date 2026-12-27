r"""
Staged Pure-Post-Processing Repacker for Phase P5 — All 43 Narrative Event Banners (`640x256` 5:2 JPG).
Zero `PIL.ImageDraw` procedural drawing; zero sprite-on-blurred-bg pasting; zero writes to `mod_src/integration/**`.

Reads `16:9` Nano Banana oil painting masters from `mod_src/art/flight_p5_banners/masters/master_<banner_stem>.png`
(or `.jpg`), applies targeted per-banner vertical crop window (`vertical_top_frac`), downsamples Lanczos to
`640x256`, and calibrates via §1.7.12 black-point-anchored curve + edge-preserving bilateral filter
(`p90-p10` in `[80, 112]`, `LapRMS` in `[35, 45]`, Progressive 4:4:4 JPG q=92).
"""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

ROOT = Path(r"D:\Battle Brothers V1.5.2.3")
sys.path.insert(0, str(ROOT / r"mod_src\art\flight_proof"))

import flight_nb_core as NB  # noqa: E402

HERE = Path(__file__).resolve().parent
MASTERS_DIR = HERE / "masters"
MANIFEST_PATH = ROOT / r"mod_src\art\flight_proof\full_repaint_manifest.json"

# Optional per-banner targeted vertical crop window (`y0 = vertical_top_frac * src_h`)
# Scheme A `evt_flight_bone_watch.jpg`: Bone Eagle's raised left/right wings reach near y ~ 5% while tripwire stakes end at y ~ 76% -> 0.045 keeps 100% unclipped!
BANNER_VERTICAL_TOP_FRACS = {
    "evt_flight_bone_watch.jpg": 0.045,
}


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out-dir", type=str, default=str(HERE / "staged_nb"))
    args = parser.parse_args()

    out_root = Path(args.out_dir).resolve()
    assert "integration" not in out_root.as_posix().lower()
    MASTERS_DIR.mkdir(parents=True, exist_ok=True)
    out_dir = out_root / "gfx/ui/events/pale"
    out_dir.mkdir(parents=True, exist_ok=True)

    manifest = json.loads(MANIFEST_PATH.read_text(encoding="utf-8"))
    events_43 = manifest["p5_events_43"]

    calibrated = {}
    pending = []
    for ev in events_43:
        bf = ev["banner_file"]
        stem = Path(bf).stem
        candidates = [
            MASTERS_DIR / f"master_{stem}.png",
            MASTERS_DIR / f"master_{stem}.jpg",
            MASTERS_DIR / f"{stem}.png",
            MASTERS_DIR / bf,
        ]
        src = next((c for c in candidates if c.is_file()), None)
        if src is None:
            pending.append(bf)
            continue
        vfrac = BANNER_VERTICAL_TOP_FRACS.get(bf)
        m = NB.calibrate_event_banner_jpg(src, out_dir / bf, vertical_top_frac=vfrac)
        calibrated[bf] = m

    report = {
        "shard": "flight_p5_banners",
        "calibrated_count": len(calibrated),
        "pending_count": len(pending),
        "calibrated_metrics": calibrated,
        "pending_banners": pending,
    }
    (out_root / "nb_repack_audit.json").write_text(json.dumps(report, indent=2, ensure_ascii=False), encoding="utf-8")
    print(json.dumps({"calibrated_count": len(calibrated), "pending_count": len(pending)}, indent=2))


if __name__ == "__main__":
    main()
