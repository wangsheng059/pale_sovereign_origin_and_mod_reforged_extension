"""Compose the local client with the currently installed Plan A scripts."""
import re
from zipfile import ZipFile
from audit import HERE, PROFILE, ROOT

AUTO = "mod_bg_unique_perks/autopilot"
BOOT = "scripts/!mods_preload/mod_local_rules.nut"
BRIDGE = "ui/mods/bgp_rollout/rollout_bridge.js"


def once(code, old, new):
    if code.count(old) != 1:
        raise ValueError("Private client needs review at " + old[:90])
    return code.replace(old, new)


def restore_handlers(text, patch):
    # The two dispatchers were removed in 62efaddd. Keep any later edits outside their hunks.
    lines = text.splitlines()
    chunks = re.split(r"(?m)^@@ .*?@@.*\n", patch)[1:]
    if not chunks:
        raise ValueError("Missing handler patch")
    for chunk in reversed(chunks):
        part = chunk.splitlines()
        before = [s[1:] for s in part if not s.startswith("+")]
        after = [s[1:] for s in part if not s.startswith("-")]
        offsets = [i for i, s in enumerate(lines) if s.rstrip() == before[0]
                   and [v.rstrip() for v in lines[i:i+len(before)]] == before]
        if len(offsets) != 1:
            raise ValueError("Plan A dispatcher changed. Review the private patch before launch.")
        pos = offsets[0]
        lines[pos:pos+len(before)] = after
    return "\n".join(lines) + "\n"


def include(name):
    return f'::include("{AUTO}/{name}");'


def assemble(path):
    with ZipFile(path) as z:
        def load(key):
            return z.read(key).decode("utf-8-sig").replace("\r\n", "\n")

        changes = {}
        for key in (AUTO + "/frontline_exec_modes.nut", "scripts/ai/bgp_autopilot_frontline.nut"):
            patch = (HERE / (key.split("/")[-1][:-4] + ".patch")).read_text("utf8")
            changes[key] = restore_handlers(load(key), patch)
        changes[BOOT] = once(load(BOOT), '::BGP.HooksMod.require("mod_reforged"',
                             f'::Hooks.registerJS("{BRIDGE}");\n::BGP.HooksMod.require("mod_reforged"')
        main = load(AUTO + ".nut")
    parts = {f.removeprefix("rules/perks/"): (ROOT / f).read_text("utf-8-sig")
             for f in PROFILE["excluded_module_files"] if f.startswith("rules/perks/")}
    key = AUTO + "/planb_templates_and_probe.nut"
    code = parts[key]
    parts[key] = code[:code.index("F.installSafeCharacterPropertiesClone <-")] + code[code.index("F.clonePropsForAttackProbe <-"):]
    counts = "Calls Hits Timeouts StaleDrops RegimeSwitches AtomicOverrides AtomicFallbacks ConsensusTop1 BaseMaterialized FollowUpHits FollowUpDrops MaxMs SamplesMs".split()
    for prefix, end, anchor in (("", ",", "RolloutCalls = 0,"), ("this.Perf.", ";", "this.Perf.RolloutCalls = 0;")):
        metrics = [prefix + "PlanB" + n + " = " + ("[]" if n == "SamplesMs" else "0") + end for n in counts]
        main = once(main, anchor, anchor + "\n        " + "\n        ".join(metrics))
    anchor = "StepStartTime = -1.0"
    main = once(main, anchor, anchor + ''',
            PlanBActiveRegime = "R0_gen75_default", PlanBRegimeIdx = 0,
            PlanBMacroRounds = {}, PlanBAtomicDone = {}, PlanBAtomicCmd = null,
            PlanBFollowUp = null, PlanBParked = {}, PlanBTurnTiles = {},
            PlanBLastExecAudit = null, PlanBRejectRetryKey = "", PlanBRejectRetryCount = 0,
            PlanBR1HadUndisc = false, PlanBSquadFocusID = -1, PlanBSquadLineAnchor = 0, PlanBSquadRound = -1''')
    order = ["planb_" + name for name in ("templates_and_probe", "actor_serializer", "perks_serializer",
             "mount_serializer", "flight_serializer", "frontier_serializer", "board_serializer",
             "gate_and_legal", "client_and_hud")] + ["frontline_planb_atomic_eval"]
    anchor = include("micro_rollout")
    main = once(main, anchor, "\n".join([anchor] + [include(n) for n in order]))
    key = AUTO + "/frontline_planb_atomic_eval.nut"
    for suffix in ("hold_pass", "stow_offhand", "recover", "skill_target"):
        parts[key] = parts[key].replace('"planb_' + suffix + '"', '"local_' + suffix + '"')
    changes[AUTO + ".nut"] = main
    return changes, parts
