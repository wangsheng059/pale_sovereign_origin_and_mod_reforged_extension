"""Append deterministic V4.1 flight boards to the original G13 snapshots."""
import argparse
from copy import deepcopy
import json
from pathlib import Path

BASE = Path(__file__).resolve().parents[3] / "claude_project/g93_enemy_ai/bench/planb_p2/flight.jsonl"


def extra_cases(template):
    actors = {a["id"]: a for a in template["actors"]}

    def unit(kind, uid, x, y, side):
        a = deepcopy(actors[kind])
        a.update(id=uid, x=x, y=y, side=side, fac=1 if side == 0 else 3)
        return a

    def rider(breed, family, tier, size, y=13, side=1, **flags):
        a = unit(201, 201, 10, y, side)
        a["mt"].update(id=breed, fam=family, tier=tier, sz=size, dur=120,
                       durM=120, fatM=160, cR=4, cT=1, lt=int(size < 7))
        a["fl"].update(sz=size, bw=size, ffmax=160, hov=size+4, **flags)
        return a

    def board(name, flyer, *others, **changes):
        root = unit(101, 101, 10, 10, 0)
        root.pop("skTgtOk", None)
        group = [root, flyer, *others]
        return dict(w=32, h=32, round=3, rootId=101, actors=group, tiles=changes.pop("tiles", []),
                    tq=[x["id"] for x in group], fixture=name, **changes)

    def guard():
        return unit(203, 203, 11, 10, 1)

    # The first four cases also exercise a single policy step in flight_replay.
    archer = rider("cave_bat", "giant_bat", 1, 3, 20, side=0, tko=3)
    archer.update(isRng=True, isBow=True, isLoad=True, ammo=8, pMaxR=6, pMinR=2,
                  skSlots=[["actives.quick_shot", 4, 15, 2, 6, 0, 9, 100, 80, 30, 0]])
    yield board("air_archer", archer, guard())
    yield board("stunned_spit", rider("wyvern_young", "wyvern", 3, 7, rsa=1, spitV=1), guard())
    yield board("wyvern_spit", rider("wyvern_young", "wyvern", 3, 7, spitV=1), guard())
    vulture = rider("vulture", "vulture", 2, 5, air=0, canScav=1, scavL=2, wng=1)
    vulture["mt"].update(dur=34)
    yield board("scavenge", vulture, guard(), corpses=[[10, 14, 90, 40, 0]])
    yield board("guarded_corpse", vulture, guard(), corpses=[[10, 14, 90, 40, 1]])
    yield board("solo_anti_kite", dict(unit(202, 202, 10, 14, 1),
                fl=dict(actors[202]["fl"], noMel=2)), guard())
    yield board("bone_dragon_dive", rider("bone_dragon", "wyvern", 5, 11, dvm=1.4, grm=0.8),
                guard(), unit(203, 103, 11, 11, 0))
    yield board("bone_dragon_takeoff", rider("bone_dragon", "wyvern", 5, 11, 11,
                air=0, canWBuf=1, bdb=1), unit(203, 102, 9, 11, 0))
    yield board("air_duel", rider("sanctum_gryphon", "gryphon", 4, 9, 15),
                unit(202, 102, 10, 12, 0), guard(), night=True)
    yield board("net_threat", rider("golden_eagle", "raptor", 3, 7, 17, tko=3),
                unit(203, 102, 9, 12, 0), guard())
    yield board("wing_injury", rider("royal_pegasus", "pegasus", 3, 7, 14, wng=1, ffat=145),
                guard(), tiles=[[10, 12, 2, 0, 0, 0, 0]])
    for size in (32, 33, 64):
        group = [guard()]
        for i in range(size - 3):
            side = i % 2
            col = (i // 2) % 8
            row = i // 16
            group.append(unit(202 if i % 8 in (0, 3) else 203, 300+i, 6+col,
                              14+row if side else 8-row, side))
        yield board(f"mixed_{size}", rider("cave_bat", "giant_bat", 1, 3), *group)


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--source", type=Path, default=BASE)
    ap.add_argument("--output", type=Path, required=True)
    args = ap.parse_args()
    if args.source.resolve() == args.output.resolve():
        ap.error("choose a separate output")
    rows = [json.loads(line) for line in args.source.read_text(encoding="utf-8").splitlines()]
    if len(rows) != 9:
        ap.error("expected the nine G13 flight snapshots")
    for i, row in enumerate(extra_cases(rows[0])):
        row["crn_seed"] = 440100 + i
        rows.append(row)
    args.output.write_text("".join(json.dumps(r, separators=(",", ":")) + "\n" for r in rows),
                           encoding="utf-8")


if __name__ == "__main__":
    main()
