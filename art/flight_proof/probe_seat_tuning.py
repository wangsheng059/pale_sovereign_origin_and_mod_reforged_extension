r"""
Seat / scale tuning probe for the #212 visual tuning pass (`mod_src/art/flight_proof/probe_seat_tuning.py`).

For each candidate pedestal geometry it reports:
  - pedestal audit (tilt / dy / rim_std / miss) on the full warped sprite,
  - sprite size (folded & spread),
  - BB position of the master saddle-seat point (old vs new geometry) -> proposed rider seat,
  - seat-contact metrics with the authentic rider at the proposed seat (grounded + airborne hover):
      gap_cols   = fraction of rider-bottom columns with NO mount pixel within [-2, +3] px (target 0),
      tuck_depth = median contiguous rows (rider bottom upwards) overlapped by mount pixels (target >= 8).
Read-only: writes nothing except stdout.
"""

from __future__ import annotations

import json
import sys
from pathlib import Path

import numpy as np
from PIL import Image

ROOT = Path(r"D:\Battle Brothers V1.5.2.3")
sys.path.insert(0, str(ROOT / r"mod_src\art\flight_proof"))
sys.path.insert(0, str(ROOT / r"mod_src\art\cavalry_p3"))
import flight_nb_core as NB  # noqa: E402
import p3_core as C  # noqa: E402

ART = ROOT / r"mod_src\art"


def bb_of(pt1024, raw_w, wf, cup):
    dx = 0.5 * (raw_w - 1024.0)
    xm, ym = dx + pt1024[0], pt1024[1]
    return (cup["cx_s"] + (xm - wf["cx_m"]) * wf["scale_m"], cup["y_bot0"] - (ym - wf["Y_bot0_m"]) * wf["scale_m"])


def seat_metrics(mount_sp, rdef, seat, lift_m=0.0):
    W = H = 340
    cx, cy = 170, 210
    cm = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    atl, br = NB.pack_brush_v17_in_memory({"m": mount_sp})
    _, _, pm = C.parse_brush_verify(br, check_uv_overlap=False)
    C.paste_bb_sprite(cm, cx, cy, atl, pm["m"], ox=0.0, oy=lift_m)
    cr = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    for ratl, rsp, rsc, rfl in rdef["body_layers"][:1]:
        C.paste_bb_sprite(cr, cx, cy, ratl, rsp, ox=float(seat[0]), oy=float(seat[1]), flip=rfl, scale=rsc)
    am = np.asarray(cm)[:, :, 3] > 96
    ar = np.asarray(cr)[:, :, 3] > 128
    xs = np.where(ar.any(0))[0]
    x0, x1 = xs.min(), xs.max()
    xa, xb = int(x0 + 0.2 * (x1 - x0)), int(x0 + 0.8 * (x1 - x0))
    gaps, tucks = 0, []
    for x in range(xa, xb + 1):
        ys = np.where(ar[:, x])[0]
        if len(ys) == 0:
            continue
        yb = ys.max()
        if not am[max(0, yb - 2):yb + 4, x].any():
            gaps += 1
        t = 0
        y = yb
        while y >= 0 and ar[y, x] and am[y, x]:
            t += 1
            y -= 1
        tucks.append(t)
    n = max(1, xb - xa + 1)
    return round(gaps / n, 3), float(np.median(tucks)) if tucks else 0.0


def run_case(label, folded, spread, chroma, sc, geom_f, geom_s, saddle_f, saddle_s, rider, old):
    sock = NB.get_socket_pedestal()
    riders = NB.get_authentic_riders()
    cup = C.compute_cup_params(sock, socket_scale=sc, socket_oy=4.0, inset_x=4.85, h_rim=11.9)
    out = {"label": label}
    seats = []
    sprites = {}
    for st, path, g, sad in (("f", folded, geom_f, saddle_f), ("s", spread, geom_s, saddle_s)):
        raw, spm = NB.key_nb_master(path, chroma)
        geom = NB.resolve_pedestal_geom(raw, g)
        w, wf = NB.warp_mount_to_socket(raw, cup, geom, spm)
        sp = C.master_to_bb_sprite(w, (wf["cx_m"], wf["Y_bot0_m"]), (cup["cx_s"], cup["y_bot0"]), wf["scale_m"], canvas_wh=(320, 240), spill_mode=spm)
        sprites[st] = sp
        atl, br = NB.pack_brush_v17_in_memory({"s": sp})
        _, _, pm = C.parse_brush_verify(br, check_uv_overlap=True)
        try:
            p = C.audit_pedestal_fit(label, {"s": atl}, pm, ["s"], sock, cup, verbose=False, allow_overhang=True)
            ped = f"t={p['tilt_deg']:+.2f} dy={p['dy_ends']:.2f} rim={p['rim_std']:.2f}" + ("" if abs(p["tilt_deg"]) <= 0.5 and p["dy_ends"] <= 0.7 else " TIGHT")
        except AssertionError as e:
            ped = "FAIL " + str(e)[-44:]
        bx, by = bb_of(sad, raw.shape[1], wf, cup)
        out[st] = {"ped": ped, "size": f"{sp['rgba'].shape[1]}x{sp['rgba'].shape[0]}", "saddle_bb": (round(bx, 1), round(by, 1))}
    # Proposed seat = old seat + saddle displacement (folded stance drives the shared seat)
    if old is not None:
        dxs = out["f"]["saddle_bb"][0] - old["saddle_bb"][0]
        dys = out["f"]["saddle_bb"][1] - old["saddle_bb"][1]
        seat = (int(round(old["seat"][0] + dxs)), int(round(old["seat"][1] + dys)))
    else:
        seat = None
    out["seat"] = seat
    if seat is not None:
        g0 = seat_metrics(sprites["f"], riders[rider], seat, 0.0)
        g1 = seat_metrics(sprites["s"], riders[rider], (seat[0], min(36, seat[1] + 5) - 12), 0.0)
        out["contact_grounded"] = g0
        out["contact_hover"] = g1
    print(json.dumps(out))
    return out


if __name__ == "__main__":
    cases = json.loads(Path(sys.argv[1]).read_text(encoding="utf-8"))
    for c in cases:
        old = None
        if c.get("old"):
            o = c["old"]
            r = run_case(c["label"] + "_OLD", ART / c["folded"], ART / c["spread"], c["chroma"], o["sc"], o["geom_f"], o["geom_s"], c["saddle_f"], c["saddle_s"], c["rider"], None)
            old = {"saddle_bb": r["f"]["saddle_bb"], "seat": o["seat"]}
        for n in c["new"]:
            run_case(f"{c['label']}_{n['tag']}", ART / c["folded"], ART / c["spread"], c["chroma"], n["sc"], n["geom_f"], n["geom_s"], c["saddle_f"], c["saddle_s"], c["rider"], old)
