#!/usr/bin/env python3
"""Gen 81–82: Live Telemetry Isolation Filter & Importer (`import_live_telemetry.py`).

Scans async `.jsonl.gz` (or `.jsonl`) live telemetry dumps produced by `rollout_server.py --dump-telemetry-dir`,
deduplicates across sessions by `(map_md5, round, rootId, ap)`, and strictly rejects any battle state that matches
ANY protected evaluation map (`Holdout` splits, `Track D`, `Player 1` legacy snapshots, and ALL `Blind65..82` suites).

Leakage defense works at TWO layers:
  1. Exact `map_md5` match (both full-snapshot MD5 and sparse non-flat tile MD5).
  2. Fog-of-War bounding-box subset match: because live Squirrel JSON only serializes discovered non-flat tiles
     inside the combat bounding box (`<= 480` tiles), we verify every record's non-flat tile set against every
     protected snapshot's full terrain map (rejecting any record with `>= 4` non-flat tiles where `>= 85%` of
     coordinates match a protected snapshot's `(lvl, bad, blk, blos)` on identical `(w, h, night)`, or flat-map
     fallback when `< 4` non-flat tiles match an identical flat protected map + actor positions).
"""
from __future__ import annotations

import argparse
import gzip
import hashlib
import json
import pathlib
import sys
from typing import Any, Dict, Iterable, List, Optional, Set, Tuple

MOD_SRC = pathlib.Path(__file__).resolve().parents[2]
if str(MOD_SRC) not in sys.path:
    sys.path.insert(0, str(MOD_SRC))

def compute_live_map_md5(live_obj: Dict[str, Any]) -> str:
    """Compute a deterministic MD5 signature for a live public JSON map `(w, h, night, sorted non-flat tiles)`."""
    w = int(live_obj.get("w", 32))
    h = int(live_obj.get("h", 32))
    night = bool(live_obj.get("night", False))
    raw_tiles = live_obj.get("tiles", [])
    norm_tiles = []
    if isinstance(raw_tiles, list):
        for t in raw_tiles:
            if isinstance(t, (list, tuple)) and len(t) >= 6:
                x, y, lvl, bad, blk, blos = int(t[0]), int(t[1]), int(t[2]), int(t[3]), int(t[4]), int(t[5])
                if lvl != 0 or bad != 0 or blk != 0 or blos != 0:
                    norm_tiles.append((x, y, lvl, bad, blk, blos))
            elif isinstance(t, dict) and "x" in t and "y" in t:
                x, y = int(t["x"]), int(t["y"])
                lvl = int(t.get("lvl", 0))
                if lvl != 0:
                    norm_tiles.append((x, y, lvl, 0, 0, 0))
    norm_tiles.sort()
    blob = json.dumps({"w": w, "h": h, "n": night, "t": norm_tiles}, separators=(",", ":")).encode("utf-8")
    return hashlib.md5(blob).hexdigest()

DATA_DIR = MOD_SRC / "tools" / "headless_bb" / "data"
HOLDOUT_SEEDS = ("101", "202", "303", "404", "505")


def _snapshot_full_map_md5(snap: Dict[str, Any]) -> str:
    m = snap["map"]
    raw = json.dumps(
        {
            "w": int(m["width"]),
            "h": int(m["height"]),
            "n": bool(m.get("isNight", False)),
            "t": [[int(r[0]), int(r[1]), int(r[2]), int(r[4]), int(r[5]), int(r[6])] for r in m["tiles"]],
        },
        separators=(",", ":"),
    ).encode("utf-8")
    return hashlib.md5(raw).hexdigest()


def _snapshot_sparse_tiles(snap: Dict[str, Any]) -> Tuple[int, int, bool, Dict[Tuple[int, int], Tuple[int, int, int, int]], str]:
    m = snap["map"]
    w = int(m["width"])
    h = int(m["height"])
    night = bool(m.get("isNight", False))
    tmap: Dict[Tuple[int, int], Tuple[int, int, int, int]] = {}
    norm = []
    for r in m.get("tiles", []):
        x, y, lvl, bad, blk, blos = int(r[0]), int(r[1]), int(r[2]), int(r[4]), int(r[5]), int(r[6])
        if lvl != 0 or bad != 0 or blk != 0 or blos != 0:
            tmap[(x, y)] = (lvl, bad, blk, blos)
            norm.append((x, y, lvl, bad, blk, blos))
    norm.sort()
    sparse_md5 = hashlib.md5(
        json.dumps({"w": w, "h": h, "n": night, "t": norm}, separators=(",", ":")).encode("utf-8")
    ).hexdigest()
    return w, h, night, tmap, sparse_md5


def _extract_live_sparse_tiles(live_obj: Dict[str, Any]) -> Tuple[int, int, bool, Dict[Tuple[int, int], Tuple[int, int, int, int]]]:
    w = int(live_obj.get("w", 32))
    h = int(live_obj.get("h", 32))
    night = bool(live_obj.get("night", False))
    tmap: Dict[Tuple[int, int], Tuple[int, int, int, int]] = {}
    for t in live_obj.get("tiles", []):
        if isinstance(t, (list, tuple)) and len(t) >= 6:
            x, y, lvl, bad, blk, blos = int(t[0]), int(t[1]), int(t[2]), int(t[3]), int(t[4]), int(t[5])
            if lvl != 0 or bad != 0 or blk != 0 or blos != 0:
                tmap[(x, y)] = (lvl, bad, blk, blos)
    return w, h, night, tmap


class ProtectedMapIndex:
    """Index of all forbidden benchmark maps (Holdout, Track D, Player 1, Blind65..82)."""

    def __init__(self) -> None:
        self.exact_md5s: Set[str] = set()
        self.by_dims: Dict[Tuple[int, int, bool], List[Tuple[str, Dict[Tuple[int, int], Tuple[int, int, int, int]], Set[Tuple[int, int]]]]] = {}
        self.n_protected_snapshots: int = 0
        self.n_files_scanned: int = 0

    def add_snapshot(self, label: str, snap: Dict[str, Any]) -> None:
        self.n_protected_snapshots += 1
        self.exact_md5s.add(_snapshot_full_map_md5(snap))
        w, h, night, tmap, sparse_md5 = _snapshot_sparse_tiles(snap)
        self.exact_md5s.add(sparse_md5)
        actor_coords = {
            (int(a["x"]), int(a["y"]))
            for a in snap.get("actors", [])
            if "x" in a and "y" in a
        }
        self.by_dims.setdefault((w, h, night), []).append((label, tmap, actor_coords))

    @classmethod
    def from_data_dir(cls, data_dir: pathlib.Path = DATA_DIR) -> "ProtectedMapIndex":
        idx = cls()
        # 1. ALL Blind suites, ALL Dev suites, ALL Track D, ALL legacy Player 1 snapshots (100% protected)
        full_protect_globs = (
            "snapshots_blind_*.json",
            "snapshots_dev_*.json",
            "snapshots_track_d*.json",
            "snapshots_player1_*.json",
        )
        seen_files: Set[pathlib.Path] = set()
        for pat in full_protect_globs:
            for pf in sorted(data_dir.glob(pat)):
                rp = pf.resolve()
                if rp in seen_files:
                    continue
                seen_files.add(rp)
                idx.n_files_scanned += 1
                snaps = json.loads(pf.read_text("utf-8")).get("snapshots", {})
                for k, sn in snaps.items():
                    idx.add_snapshot(f"{pf.name}::{k}", sn)

        # 2. Holdout splits (`_s101_.._s505_`) of Train/Holdout snapshot bundles
        split_bundles = (
            "snapshots_multi_v1.json",
            "snapshots_multi_v2.json",
            "snapshots_multi_v3.json",
            "snapshots_living_track_b_v1.json",
            "snapshots_early_v1.json",
        )
        for fname in split_bundles:
            pf = data_dir / fname
            if not pf.exists():
                continue
            rp = pf.resolve()
            if rp in seen_files:
                continue
            seen_files.add(rp)
            idx.n_files_scanned += 1
            snaps = json.loads(pf.read_text("utf-8")).get("snapshots", {})
            for k, sn in snaps.items():
                if any(f"_s{s}_" in k for s in HOLDOUT_SEEDS):
                    idx.add_snapshot(f"{fname}::{k}", sn)
        return idx

    def find_leak_reason(self, live_obj: Dict[str, Any], map_md5: Optional[str] = None) -> Optional[str]:
        """Return non-None match label if `live_obj` overlaps any protected map; None if strictly clean."""
        md5_val = map_md5 or compute_live_map_md5(live_obj)
        if md5_val in self.exact_md5s:
            return f"exact_md5:{md5_val}"

        w, h, night, live_tmap = _extract_live_sparse_tiles(live_obj)
        candidates = self.by_dims.get((w, h, night), [])
        if not candidates:
            return None

        n_live = len(live_tmap)
        if n_live >= 4:
            # Strict subset / high-overlap check on discovered bbox non-flat tiles
            for label, ref_tmap, _ in candidates:
                if len(ref_tmap) < n_live // 2:
                    continue
                matched = 0
                for xy, val in live_tmap.items():
                    if ref_tmap.get(xy) == val:
                        matched += 1
                # Account for minor tile destruction/corpse/fog edge diffs while keeping false-positive rate ~0
                if matched >= max(4, int(n_live * 0.85)):
                    return f"sparse_tile_match:{label}({matched}/{n_live})"
        else:
            # Nearly-flat map fallback: check actor coordinate overlap on same-dim flat protected maps
            live_coords = {
                (int(a["x"]), int(a["y"]))
                for a in live_obj.get("actors", [])
                if "x" in a and "y" in a
            }
            if len(live_coords) >= 6:
                for label, ref_tmap, ref_coords in candidates:
                    if len(ref_tmap) <= 12:
                        ov = len(live_coords & ref_coords)
                        if ov >= max(6, int(len(live_coords) * 0.70)):
                            return f"flat_actor_match:{label}({ov}/{len(live_coords)})"
        return None


def iter_telemetry_records(telemetry_dir: pathlib.Path) -> Iterable[Dict[str, Any]]:
    if not telemetry_dir.exists():
        return
    files = sorted(list(telemetry_dir.glob("*.jsonl.gz")) + list(telemetry_dir.glob("*.jsonl")))
    for fp in files:
        if fp.suffix == ".gz":
            with gzip.open(fp, "rt", encoding="utf-8") as f:
                for line in f:
                    line = line.strip()
                    if line:
                        try:
                            yield json.loads(line)
                        except Exception:
                            continue
        else:
            with open(fp, "r", encoding="utf-8") as f:
                for line in f:
                    line = line.strip()
                    if line:
                        try:
                            yield json.loads(line)
                        except Exception:
                            continue


def filter_live_telemetry(
    telemetry_dir: pathlib.Path,
    protected_idx: ProtectedMapIndex,
    *,
    min_visible_enemies: int = 2,
    skip_macro: bool = True,
) -> Tuple[List[Dict[str, Any]], Dict[str, Any]]:
    """Load, deduplicate, and strictly isolate live telemetry records against `protected_idx`."""
    seen: Set[Tuple[str, int, int, int]] = set()
    kept: List[Dict[str, Any]] = []
    stats = {
        "total_read": 0,
        "dedup_skipped": 0,
        "macro_skipped": 0,
        "low_contact_skipped": 0,
        "leak_rejected": 0,
        "kept": 0,
        "unique_clean_maps": 0,
        "leak_samples": [],
    }
    clean_maps: Set[str] = set()

    for rec in iter_telemetry_records(telemetry_dir):
        stats["total_read"] += 1
        live = rec.get("live")
        if not isinstance(live, dict) or not isinstance(live.get("actors"), list):
            continue
        if skip_macro and bool(rec.get("mode_macro", False)):
            stats["macro_skipped"] += 1
            continue
        map_md5 = str(rec.get("map_md5") or compute_live_map_md5(live))
        rnd = int(rec.get("round", live.get("round", 0)) or 0)
        root_id = int(rec.get("rootId", live.get("rootId", -1)))
        ap = int(rec.get("ap", -1))
        dkey = (map_md5, rnd, root_id, ap)
        if dkey in seen:
            stats["dedup_skipped"] += 1
            continue
        seen.add(dkey)

        leak_reason = protected_idx.find_leak_reason(live, map_md5=map_md5)
        if leak_reason is not None:
            stats["leak_rejected"] += 1
            if len(stats["leak_samples"]) < 10:
                stats["leak_samples"].append(leak_reason)
            continue

        n_vis_e = sum(1 for a in live["actors"] if int(a.get("side", 0)) == 1)
        if n_vis_e < min_visible_enemies:
            stats["low_contact_skipped"] += 1
            continue

        clean_maps.add(map_md5)
        kept.append({
            "map_md5": map_md5,
            "round": rnd,
            "rootId": root_id,
            "ap": ap,
            "live": live,
        })

    stats["kept"] = len(kept)
    stats["unique_clean_maps"] = len(clean_maps)
    return kept, stats


def main() -> None:
    ap = argparse.ArgumentParser(description="Filter and import live Plan B telemetry with strict Holdout/TrackD/Blind MD5 isolation.")
    ap.add_argument("--telemetry-dir", default=str(DATA_DIR / "live_telemetry"))
    ap.add_argument("--out-json", default=str(DATA_DIR / "live_telemetry_clean.json"))
    ap.add_argument("--min-vis-enemies", type=int, default=2)
    ap.add_argument("--include-macro", action="store_true")
    args = ap.parse_args()

    t_dir = pathlib.Path(args.telemetry_dir)
    pidx = ProtectedMapIndex.from_data_dir(DATA_DIR)
    print(
        f"[TelemetryIsolation] Protected index built: {pidx.n_protected_snapshots} snapshots across "
        f"{pidx.n_files_scanned} files ({len(pidx.exact_md5s)} exact MD5s).",
        flush=True,
    )
    kept, stats = filter_live_telemetry(
        t_dir,
        pidx,
        min_visible_enemies=args.min_vis_enemies,
        skip_macro=not args.include_macro,
    )
    print(f"[TelemetryIsolation] Filter summary: {json.dumps(stats, ensure_ascii=False)}", flush=True)
    if args.out_json:
        out_p = pathlib.Path(args.out_json)
        out_p.parent.mkdir(parents=True, exist_ok=True)
        src_manifest = []
        if t_dir.exists():
            for fp in sorted(list(t_dir.glob("*.jsonl.gz")) + list(t_dir.glob("*.jsonl"))):
                src_manifest.append({
                    "file": fp.name,
                    "bytes": fp.stat().st_size,
                    "sha256": hashlib.sha256(fp.read_bytes()).hexdigest(),
                })
        out_p.write_text(
            json.dumps(
                {
                    "version": "live_telemetry_clean_v2_gen83",
                    "protected_snapshots_checked": pidx.n_protected_snapshots,
                    "protected_files_scanned": pidx.n_files_scanned,
                    "source_manifest": src_manifest,
                    "stats": stats,
                    "records": kept,
                },
                separators=(",", ":"),
            ),
            encoding="utf-8",
        )
        print(f"[TelemetryIsolation] Saved {len(kept)} clean records -> {out_p}", flush=True)


if __name__ == "__main__":
    main()
