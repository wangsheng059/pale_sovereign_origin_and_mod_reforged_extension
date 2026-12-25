"""What recorded live enemies did against what the engine's enemy does on the same boards.

    cargo run --release --no-default-features --example enemy_replay -- enemy_bc_v6.1.bin 6 replay.tsv holdout_ebc_gen91.jsonl ...
    python compare_enemy_replay.py replay.tsv
"""
import sys
from collections import Counter, defaultdict

KINDS = ("skill", "move", "wait", "end")


def read(path):
    rows = []
    for line in open(path, encoding="utf8"):
        p = line.rstrip("\n").split("\t")
        r = dict(camp=p[0], round=int(p[2]), step=int(p[3]), ap=int(p[4]), waited=p[5] == "1", morale=int(p[12]),
                 role="shooter" if p[6] == "1" else "long weapon" if p[7] == "2" else "melee", near=int(p[9]), did=p[10],
                 walked=int(p[13]), near_after=int(p[14]), contact_after=int(p[15]) > 0)
        if r["did"] == "wait" and r["waited"]:
            r["did"] = "end"  # the wait was spent: the turn ends
        r["engine"] = [(k, int(apart), int(near), int(zoc) > 0) for k, apart, near, zoc in (t.split(",") for t in p[16:])]
        if r["morale"] > 0:  # fleeing is no choice
            rows.append(r)
    return rows


def table(name, rows, key, least=25):
    print(f"-- {name}  (live % / engine %)")
    groups = defaultdict(list)
    for r in rows:
        groups[key(r)].append(r)
    for g, v in sorted(groups.items(), key=lambda x: str(x[0])):
        if len(v) < least:
            continue
        live, engine = Counter(r["did"] for r in v), Counter(e[0] for r in v for e in r["engine"])
        n, m = len(v), sum(engine.values())
        same = sum(e[0] == r["did"] for r in v for e in r["engine"]) / m
        print(f"  {str(g):28}{n:6}  " + "  ".join(f"{k} {100 * live[k] / n:3.0f}/{100 * engine[k] / m:<3.0f}" for k in KINDS) + f"  same {100 * same:.0f}%")


if __name__ == "__main__":
    rows = read(sys.argv[1])
    first = [r for r in rows if r["step"] == 0 and not r["waited"]]
    table("all", rows, lambda r: "all")
    table("first step", first, lambda r: r["role"])
    table("first step by distance", first, lambda r: (r["role"], min(r["near"], 9)))
    table("later steps by action points", [r for r in rows if r["step"]], lambda r: f"{r['ap']:2}")
    table("after waiting", [r for r in rows if r["waited"] and not r["step"]], lambda r: r["role"])
    table("not in contact, by round", [r for r in first if r["near"] > 1], lambda r: (r["role"], min(r["round"], 4)))
    table("by camp", first, lambda r: r["camp"], 60)
    both = [(r, e) for r in rows if r["did"] == "move" for e in r["engine"] if e[0] == "move"]
    share = lambda f: f"{100 * sum(f(r, e) for r, e in both) / len(both):.0f}%"
    mean = lambda f: f"{sum(f(r, e) for r, e in both) / len(both):.2f}"
    print(f"both walk {len(both)} times: same tile {share(lambda r, e: e[1] == 0)}, one off {share(lambda r, e: e[1] <= 1)}, two off {share(lambda r, e: e[1] <= 2)}, "
          f"apart {mean(lambda r, e: e[1])}, live walks {mean(lambda r, e: r['walked'])} tiles")
    print(f"nearest foe after it: live {mean(lambda r, e: r['near_after'])} engine {mean(lambda r, e: e[2])}; "
          f"in contact: live {share(lambda r, e: r['contact_after'])} engine {share(lambda r, e: e[3])}")
