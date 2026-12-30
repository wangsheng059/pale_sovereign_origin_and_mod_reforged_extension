"""Evidence independent of group totals. Full worlds and quick worlds have distinct contracts."""
from collections import Counter

FULL_SEEDS = ("CAVTESTG15", *(f"VFRONT{i}" for i in range(1001, 1030)))
MAP_CASES = frozenset(range(1930, 1930 + len(FULL_SEEDS)))


def world_errors(pairs):
    """Require the exact ordered seed/index list and the actual switch-sensitive site/road census."""
    if not isinstance(pairs, list) or any(not isinstance(row, dict) for row in pairs):
        return ["invalid world receipts"]
    rows = [r for r in pairs if r.get("scenario") == "frontier_map"]
    if len(rows) != len(FULL_SEEDS):
        return [f"expected {len(FULL_SEEDS)} world receipts, got {len(rows)}"]
    errors = []
    for index, (row, seed) in enumerate(zip(rows, FULL_SEEDS)):
        if row.get("seed") != seed or str(row.get("index")) != str(index):
            errors.append(f"map #{index} expected {seed}, got {row.get('seed')} at {row.get('index')}")
        expected = 0 if index == 29 else 5
        if str(row.get("count")) != str(expected):
            errors.append(f"{seed}: expected {expected} active sites")
        roads = str(row.get("roads", ""))
        if not roads.isdecimal() or len(roads) > 6 or (int(roads) == 0) != (index in (27, 29)):
            errors.append(f"{seed}: wrong road receipt for switch profile")
    return errors


def flight_errors(pairs):
    expected = Counter(("flight_ai_" + name, str(21201 + i), "live")
                       for i, name in enumerate(("light", "heavy", "solo")))
    actual = Counter((p.get("scenario"), p.get("seed"), p["leg"]) for p in pairs if "leg" in p)
    return [] if actual == expected else ["missing flight action checks"]
