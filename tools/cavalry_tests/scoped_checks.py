"""Generate separate, fail-closed subgroups without editing or weakening the full scenarios."""
from contextlib import contextmanager
from pathlib import Path
import re
from tempfile import TemporaryDirectory

from quick_checks import replace_once

GEAR = {2101, 2107, 2108, 2109, 2112, 2120, 2122}
DAMAGE = {2102, 2103, 2104, 2109, 2111, 2115, 2116, 2117}
UNITS = {2103, 2105, 2106, 2110, 2113, 2114, 2118, 2119, 2123}
SLICES = {
    "g6local": ("g6", "Rider decisions without whole roster"),
    "g12local": ("g12", "Flight decisions without multi-round battles"),
    "g21gear": ("g21", "Equipment with and without random affixes"),
    "g21damage": ("g21", "Resistance and mixed damage"),
    "g21units": ("g21", "Frontier actors, mounts and passives"),
    "g21local": ("g21", "Combat rules without autonomous battle"),
}
PAGES = {
    "fr180north": "front northCamp northCaptives northReturnPrompt northTrade northHire northJobs northCraft northBarber tribal",
    "fr180court": "front news order prompt scoutGuide remoteGuide purgeOrder audience",
    "fr180sites": "front news sites facilities units allies history prompt",
    "fr180jobs": "front units jobs local signetTarget",
}


def pages(source):
    return re.findall(r'\["([a-zA-Z0-9_-]+)",', source.split("local pages=[", 1)[1].split("];", 1)[0])


def panel_source(source, group):
    original = source.split("local pages=[", 1)[1].split("];", 1)[0]
    selected = set(PAGES[group].split())
    # Only alter the declarative page list. The UI control path and metrics stay intact.
    rows = re.findall(r'\["([a-zA-Z0-9_-]+)",([^\[\]\n]+)\]', original)
    if [name for name, _ in rows] != pages(source):
        raise ValueError("Cannot safely scope the g180 page list")
    subset = ",\n".join('                ["' + key + '",' + rest + ']' for key, rest in rows if key in selected)
    result = replace_once(source, original, "\n" + subset + "\n            ")
    if pages(result) != PAGES[group].split():
        raise ValueError("Missing or reordered page in " + group)
    return result


def combat_source(source, group):
    selected = {"g21gear": GEAR, "g21units": UNITS, "g21damage": DAMAGE,
                "g21local": set(range(2101, 2125)) - {2121}}[group]
    anchor = "local cPlanA=T.newChecker();"
    if source.count(anchor) != 1 or source.count('T.logGroupDone("g21");') != 1:
        raise ValueError("Unexpected g21 control flow")
    # The normal 2124 completion is asynchronous; keep its own closing brace.
    start = source.index(anchor)
    finish = source.index("});", source.index('T.logGroupDone("g21");')) + 3
    result = source[:start] + 'T.CombatLockEnd=false;\n                    T.logGroupDone("g21");' + source[finish:]
    if 2124 not in selected:
        start = result.index("local c2124=T.newChecker();")
        finish = result.index("});", result.index('T.logGroupDone("g21");')) + 3
        tier = result[result.index("T.setRandomAffixes(true);", start):result.index('T.CombatLockEnd=false;', start)]
        result = result[:start] + (tier if 2112 in selected else "") + 'T.CombatLockEnd=false;\n                T.logGroupDone("g21");' + result[finish:]
    lines = []
    for line in result.splitlines(keepends=True):
        case = re.match(r"\s*T\.caseRun\((\d+),", line)
        if case and int(case[1]) not in selected:
            if not line.strip().endswith(");clear();"):
                raise ValueError("Cannot scope a multiline g21 case")
            continue
        lines.append(line)
    result = "".join(lines)
    seen = {int(n) for n in re.findall(r"^\s*T\.(?:caseRun|finishCase)\((\d+),", result, re.M)}
    if seen != selected or "Affixes=true" not in result or "T.setRandomAffixes(false);" not in result:
        raise ValueError(f"Incomplete or unsafe {group} definition: {sorted(seen)}")
    return result


def source(tests, group, configs):
    parent, _ = SLICES[group]
    text = (tests / configs[parent]["file"]).read_text(encoding="utf8")
    if parent == "g6":
        text = replace_once(text, "checkEnemyRoster(_arena, c);", "// Whole roster belongs to g6.")
    elif parent == "g12":
        # Remove the async helper and its call together, including its #117 receipt.
        begin, end = "    local function test_117_", "    local function test_118_"
        if text.count(begin) != 1 or text.count(end) != 1:
            raise ValueError("Unexpected g12 layout")
        text = text[:text.index(begin)] + text[text.index(end):]
        text = replace_once(text, "test_117_flight_turns_zero_deadlock(arena, next);", "next();")
    else:
        text = combat_source(text, group)
    text = replace_once(text, '"z_tmp_cavalry_test_' + parent + '"', '"z_tmp_cavalry_test_' + group + '"')
    return text.replace('"' + parent + '"', '"' + group + '"')


@contextmanager
def prepare(suite, tests, groups):
    """Use the normal harness, but register separate immutable identities for partial receipts."""
    ids = [gid for gid in dict.fromkeys(groups) if gid in SLICES]
    if not ids:
        yield
        return
    if any(gid in suite.GROUPS for gid in ids):
        raise ValueError("Scoped test ID collision")
    tac, worlds, separate = suite.TACTICAL_BATCH_ORDER, suite.WORLD_GROUP_ORDER, suite.STANDALONE_GROUPS
    suite.TACTICAL_BATCH_ORDER, suite.WORLD_GROUP_ORDER = tac.copy(), worlds.copy()
    with TemporaryDirectory(prefix="bb-scope-") as temp:
        try:
            for gid in ids:
                parent, title = SLICES[gid]
                path = Path(temp) / (gid + ".nut")
                path.write_text(source(tests, gid, suite.GROUPS), encoding="utf8")
                suite.GROUPS[gid] = dict(file=str(path), title=title)
                if parent in suite.GROUP_SEEDS:
                    suite.GROUP_SEEDS[gid] = suite.GROUP_SEEDS[parent]
                if parent in separate:
                    order = list(suite.STANDALONE_GROUPS)
                    order.insert(order.index(parent), gid)
                    suite.STANDALONE_GROUPS = tuple(order)
                else:
                    order = suite.TACTICAL_BATCH_ORDER if parent in tac else suite.WORLD_GROUP_ORDER
                    order.insert(order.index(parent), gid)
            yield
        finally:
            for gid in ids:
                suite.GROUPS.pop(gid, None)
                suite.GROUP_SEEDS.pop(gid, None)
            suite.TACTICAL_BATCH_ORDER, suite.WORLD_GROUP_ORDER, suite.STANDALONE_GROUPS = tac, worlds, separate
