"""Private, isolated combat acceptance. Does not alter the public test cache."""
import argparse
import contextlib
import html
import re
import threading
import json
from pathlib import Path
import sys
import tempfile
from audit import ROOT, installed, digest
from backend import server, request, PORT, CANDIDATE_PORT
from mirror import refresh, built_packages
sys.path.insert(0, str(ROOT / "tools/cavalry_tests"))
import run_suite as suite

OUT = ROOT / "dist/private_plan_b_results"
DUELS = ("quick","slow","contact","pinned","pair","riposte","extra","relentless")
COOP = ("shred","surround","stagger")
PERK_CASES = ("no_fangs","fangs")
SERIES = {"tempo":DUELS, "coop":COOP, "perks":PERK_CASES,
          "windows":("reach_done","reach_live","wind_last","plain_last"),
          "wind":("wind_last","plain_last"),
          "wind_mail":("wind_last","plain_last"),
          "order":("order_wait80","order_wait90","order_rip80","order_rip70")}


HUD_CHECK = r"""
;(function(){
    var last = "";
    setInterval(function(){
        var hud = document.getElementById("bgp-noble-hud");
        if (!hud || !hud.offsetWidth || !hud.offsetHeight || !window.Screens || !Screens.TacticalScreen) return;
        var text = hud.textContent || hud.innerText || "";
        var metrics = text.indexOf("深度") >= 0 && text.indexOf("ms") >= 0;
        var label = ["纯 Plan A","Plan B 辅助","Plan B 主导","后台对照"].filter(function(s){return text.indexOf(s)>=0;})[0] || "offline";
        var marker = label + "/" + metrics;
        if (last === marker) return;
        last = marker;
        SQ.call(Screens.TacticalScreen.mSQHandle, "privateHudProbe", {proof:marker}, function(){});
    }, 300);
})();
"""


def generate(modes, rounds, offline, drop=False, party="mixed", wait_trace=False, seed=37001, formation=0,
             affixes=False, extra_seeds=(), contacts=False):
    src = (ROOT / "tools/cavalry_tests/g17_plan_a_undead.nut").read_text("utf8")
    if party != "mixed":
        sys.path.insert(0, str(ROOT / "tools/ai_bench"))
        import v61_field as field
        src = field.player_source(["hunter"], 1, False, {"guardian":"champion","necro":"scourge"}.get(party))
        if party == "guardian":
            src = field.guardian_source(src, "rider")
        elif party == "necro":
            from client import once
            anchor = "local st = status(us), opp = status(them);"
            src = once(src, anchor, '''local body = T.spawnUnit("scripts/entity/tactical/enemies/bandit_thug", enemy, sx, sy+4);
            local corpseTile = body.getTile();
            body.kill(null, null, ::Const.FatalityType.None, true);
            c.ok(::BGP.Necro.getCorpse(corpseTile) != null, "real opening corpse");
            ''' + anchor)
        else:
            src = field.infantry_source(src)
            if party in (*DUELS,*COOP,*PERK_CASES,*SERIES):
                i = src.index("            local us=[], them=[];")
                j = src.index('            foreach (u in us)',i)
                fixture_file = "wait_windows.nut" if party in ("windows","wind","wind_mail") else "wait_duel.nut"
                body = Path(__file__).with_name(fixture_file).read_text("utf8")
                if party == "wind_mail":
                    # Keep the fully armored series intact. Change only the
                    # opponent's protection and HP in the additional matchup.
                    from client import once
                    body = once(body, '"scripts/items/armor/coat_of_scales","scripts/items/helmets/full_helm"',
                                '"scripts/items/armor/mail_shirt","scripts/items/helmets/nasal_helmet"')
                    body = once(body, "foe.getBaseProperties().Hitpoints = 155;",
                                "foe.getBaseProperties().Hitpoints = 90;")
                fixture = body.replace('"DUEL_CASE"', 'job.Form.ID') if party in SERIES else body.replace("DUEL_CASE",party)
                src = src[:i] + fixture + "\n" + src[j:]
            if party == "arsenal":
                from client import once
                src = once(src, 'bow="war_bow",crossbow="crossbow"', 'bow="javelin",crossbow="oriental/handgonne"')
                src = once(src, 'bow="ammo/quiver_of_arrows",crossbow="ammo/quiver_of_bolts"',
                           'crossbow="ammo/powder_bag"')
                src = once(src, 'if (ranged) perks.push("perk_bullseye");',
                           '''if (role=="crossbow") perks.push("perk_mastery_crossbow");
        if (role=="bow") perks.push("perk_mastery_throwing");''')
                src = once(src, 'c.eq(st.alive,7,"seven living mercenaries");', '''c.eq(st.alive,7,"seven living mercenaries");
            c.ok(us[4].getMainhandItem().isWeaponType(::Const.Items.WeaponType.Throwing), "thrower ready");
            c.ok(us[6].getMainhandItem().isWeaponType(::Const.Items.WeaponType.Firearm), "gunner ready");''')
    src = src.replace("g17", "gprivatepb").replace("g190", "gprivatepb")
    start = src.index("    foreach (i, form in formations)")
    end = src.index("    mod.hook", start)
    src = src[:start] + """    foreach (m in MODES)
        jobs.push({ Form=formations[0], Seed=37001, Mode=m, Stage="rider" });
    """.replace("MODES", json.dumps(modes)) + src[end:]
    src = src.replace("local function trial( job, advance )\n        {", '''local function trial( job, advance )
        {
            local option = ::Autopilot.msu.ModSettings.getSetting("bgpPrivatePlanMode");
            local activeMode = PF.Private.Modes[job.Mode];
            local originalMode = option.Value;
            local beforeActual = PF.Private.Executed, beforeRejected = PF.Private.Rejected;
            c.eq(option.Array.len(), 4, "four choices in MSU");
            option.Value = activeMode;
            c.eq(PF.privateMode(), job.Mode, "mode dispatch");
            PF.privateModeSync();
            local beforeCalls = PF.Private.Calls, beforeHits = PF.Private.Hits;
            local beforeStale = PF.Private.Stale;
            local priorShadow = PF.Private.ShadowHits, priorSent = PF.Private.ShadowSent;
            local pets = PF.Private.PetCalls, petExec = PF.Private.PetExec;
            ::logInfo("[PrivatePB] test begins " + job.Mode + " online=" + PF.Rollout.ServerOnline);
        ''')
    src = src.replace("current <= 6", "current <= LIMIT").replace("r <= 6", "r <= LIMIT").replace("stats.rounds == 6", "stats.rounds == LIMIT")
    src = src.replace("::Time.getRound() > 6", "::Time.getRound() > LIMIT").replace("LIMIT", str(rounds))
    src = src.replace('stats.pbCalls <- ("PlanB" in PF || "shouldQueryPlanB" in PF) ? 1 : 0;', '''
                option.Value = originalMode;
                stats.mode <- job.Mode;
                stats.applied <- PF.Private.Executed-beforeActual;
                stats.rejected <- PF.Private.Rejected-beforeRejected;
                stats.online <- PF.Rollout.ServerOnline?1:0;
                stats.pbCalls <- PF.Private.Calls-beforeCalls;
                stats.hits <- PF.Private.Hits-beforeHits;
                stats.exec <- PF.Private.Executed-beforeActual;
                stats.shadow <- PF.Private.ShadowHits-priorShadow;
                stats.sent <- PF.Private.ShadowSent-priorSent;
                stats.pets <- PF.Private.PetCalls-pets;
                stats.petExec <- PF.Private.PetExec-petExec;
                stats.timeouts <- PF.Perf.PlanBTimeouts;
                stats.stale <- PF.Private.Stale-beforeStale;''')
    src = src.replace('c.eq(stats.pbCalls, 0, "strictly Plan A");', '''
                if (job.Mode == 0 || job.Mode == 3 || OFFLINE) {
                    c.eq(stats.pbCalls,0,"no calls on the decision path");
                    c.eq(stats.pets,0,"no pet takeover");
                    c.eq(stats.applied,0,"no execution");
                    if (job.Mode==3 && !OFFLINE) c.ok(stats.shadow>0,"received background comparisons");
                    else c.eq(stats.sent,0,"no shadow traffic");
                } else {
                    c.ok(stats.pbCalls>0 && stats.hits>0,"real replies");
                    if (job.Mode==2) c.ok(stats.applied>0,"executed Plan B");
                }'''.replace("OFFLINE", "true" if offline else "false"))
    src = src.replace('    local jobs = [];', '''    local jobs = [];
    mod.hook("scripts/ui/screens/tactical/tactical_screen",function(q) {
        q.privateHudProbe <- function(data) { ::logInfo("[PrivatePB] panel=" + data.proof); };
    });''')
    src = src.replace('local before = actor.getActionPoints(), result = __original(_targetTile, _forFree);', '''
            if (own && id == M.ChargeID && _targetTile != null && _targetTile.IsOccupiedByActor) {
                local test = { Kind="pale_mounted_charge", SkillID=id,
                    TargetExtID=_targetTile.getEntity().getID(), DestX=_targetTile.SquareCoords.X, DestY=_targetTile.SquareCoords.Y };
                local actual = PF.privateRiderTarget(actor,test);
                test.TargetExtID = actor.getID();
                if (PF.privateRiderTarget(actor,test) != null) throw "accepted a mismatched charge target";
                ::logInfo("[PrivatePB] charge verification=" + (actual!=null) + " stale blocked");
            }
            local before = actor.getActionPoints(), result = __original(_targetTile, _forFree);''')
    if drop:
        from client import once
        src = once(src, 'if (job.Mode==2) c.ok(stats.applied>0,"executed Plan B");', '')
        # The number of actions before the socket closed is not evidence of
        # recovery. Count real actions after a reply and a confirmed disconnect.
        src = once(src, "    local jobs = [];", """    local lostActions = 0, offlineExec = -1;
    local jobs = [];""")
        src = once(src, "++s.actions;", """++s.actions;
                    if (!PF.Rollout.ServerOnline && (PF.Private.Hits > 0 || PF.Private.ShadowHits > 0)) {
                        if (offlineExec < 0) offlineExec = PF.Private.Executed;
                        ++lostActions;
                        ::logInfo("[PrivatePB] offlineAction " + ::Time.getRound() + " " + actor.getID() + " " + id);
                    }""")
        src = once(src, 'T.logPair("plan_a_"', '''stats.afterDisconnect <- lostActions;
                c.ok(!PF.Rollout.ServerOnline && stats.actions>0, "offline fallback after shutdown");
                c.ok(lostActions>0, "continued acting after losing a previously connected server");
                c.eq(offlineExec,PF.Private.Executed,"no stale takeover after returning to local play");
                T.logPair("plan_a_"''')
    if wait_trace:
        from client import once
        # An old agent can finish another think() after a round-capped
        # fixture ends. Do not let it use the restored user's mode between
        # tests. This override lives in the temporary observer package only.
        src = once(src, "    local jobs = [];", '''    local betweenTrials = false;
    local selectedMode = PF.privateMode;
    PF.privateMode = function() {
        if (betweenTrials || (bench.Active && ::Time.getRound() > LAST_OBSERVED_ROUND)) return 0;
        return selectedMode.call(this);
    };
    local jobs = [];'''.replace("LAST_OBSERVED_ROUND",str(rounds)))
        src = once(src, "local activeMode = PF.Private.Modes[job.Mode];", '''betweenTrials = false;
            local firstRequest = PF.PlanB.NextReqID;
            local activeMode = PF.Private.Modes[job.Mode];''')
        src = once(src, "option.Value = originalMode;", '''local lastRequest = PF.PlanB.NextReqID;
                ::logInfo("[PrivatePB] requestWindow " + firstRequest + " " + lastRequest);
                if (job.Mode == 0) c.eq(lastRequest,firstRequest,"Plan A issued no request IDs");
                betweenTrials = true;
                option.Value = originalMode;
                PF.privateModeSync();''')
        src = once(src, "Form=formations[0], Seed=37001", f"Form=formations[{formation}], Seed={seed}")
        if party in SERIES:
            tests = SERIES[party]
            src = once(src, f'jobs.push({{ Form=formations[0], Seed={seed}, Mode=m, Stage="rider" }});',
                       f'foreach (test in {json.dumps(tests)}) jobs.push({{Form={{ID=test}},Seed={seed},Mode=m,Stage="rider"}});')
        if extra_seeds:
            anchor = f"foreach (m in {json.dumps(modes)})"
            src = once(src,anchor,f"foreach (pairSeed in {json.dumps([seed,*extra_seeds])})\n    " + anchor)
            src = once(src,f"Seed={seed},","Seed=pairSeed,")
        hooks = Path(__file__).with_name("wait_trace.nut").read_text("utf8")
        if contacts:
            hooks += "\n" + Path(__file__).with_name("wait_contacts.nut").read_text("utf8")
            src = once(src, "local lastRequest = PF.PlanB.NextReqID;", """finishContacts(c);
                local lastRequest = PF.PlanB.NextReqID;""")
        src = once(src, "    local jobs = [];", hooks + "\n    local jobs = [];")
        src = once(src, "if (ourTarget) bench.Score.taken", '''waitLog(this, "damage", "" + loss);
            if (ourTarget && loss > 0 && this.isWaitActionSpent()) {
                local cause = "unknown";
                try { if (_skill != null && !::MSU.isNull(_skill)) cause = _skill.getID(); } catch (err) {}
                waitLog(this, "damageCause", cause);
            }
            if (!ourTarget && loss > 0 && _attacker != null && !::MSU.isNull(_attacker)
                && _skill != null && !::MSU.isNull(_skill) && _skill.isAttack()) {
                local key = ::Time.getRound() + ":" + _attacker.getID() + ":" + _skill.getID();
                waitLog(_attacker, "hit", "" + (key in waitCast ? waitCast[key] : 0));
            }
            if (ourTarget) bench.Score.taken''')
        src = once(src, 'local before = actor.getActionPoints(), result = __original(_targetTile, _forFree);',
                   '''local useID = 0;
            if (own && this.isAttack()) {
                useID = ++waitNext;
                waitCast[::Time.getRound() + ":" + actor.getID() + ":" + id] <- useID;
            }
            local before = actor.getActionPoints(), result = __original(_targetTile, _forFree);''')
        src = once(src, "local s = bench.Score;\n                if (::Time.getRound()", '''waitLog(actor, "skill", id + "/" + before + "/" + this.isAttack());
                if (useID != 0) waitLog(actor, "paid", "" + useID);
                local s = bench.Score;
                if (::Time.getRound()''')
        src = once(src, 'bench.Active = true;', '''bench.Active = true;
            ::logInfo("[PrivatePB] trial " + job.Mode + " " + job.Seed + " " + job.Form.ID);''')
        if party in ("perks",*PERK_CASES):
            src = once(src, "tsb.m.CurrentEntities.clear();", '''::BGP.ensureCommandLinks();
            us[0].getSkills().update();
            local link = us[0].getSkills().getSkillByID("effects.bgp_command_link");
            c.ok(link != null && link.hasAny(::BGP.FlawsCoward), "live craven recipient");
            c.eq(link.m.Flaws, probe == "fangs", "living commander eligibility");
            tsb.m.CurrentEntities.clear();''')
        src = once(src, 'T.logPair("plan_a_"', '''foreach (k, v in stats) ::logInfo("[PrivatePB] stat " + k + "=" + v);
                T.logPair("plan_a_"''')
        if rounds > 6:
            src = src.replace("checks < 1500", "checks < 4500")
    if affixes:
        src = src[:src.index('    T.registerGroup(mod, "gprivatepb"')] + '''    T.installBootstrap(mod, {
        Affixes = true, Seed = "CAVTESTG17", Scenario = "scenario.pale_sovereign",
        OnWorldReady = function(ws) {
            T.logGroupStart("gprivatepb","Real affixed backup weapon");
            T.CombatLockEnd = true;
            local dummy = clone ::Const.World.Spawn.Troops.BanditThug;
            dummy.Faction <- enemy;
            dummy.Variant <- 0;
            T.startFlatCombat(ws,"WaitEquipped",[dummy],function(ts) {
                runTrials(ts,function(finished) {
                    T.CombatLockEnd = false;
                    T.logGroupDone("gprivatepb");
                });
            });
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
'''
    return src.replace("six real rounds", "controlled rounds")


def stop_during_battle(status, stopped, done, port):
    while not done.wait(.25):
        try:
            health = request("/health", port=port)
            if health["pid"] != status["pid"]:
                return
            if health["requests_served"] >= 4:
                stopped.append(health)
                request("/shutdown", "POST", port=port)
                return
        except (OSError, ValueError):
            return


@contextlib.contextmanager
def running_server(pid):
    from backend import valid
    status = request("/health")
    if not valid(status) or status["pid"] != pid:
        raise RuntimeError("Expected running installation not found")
    yield status


def run(args):
    OUT.mkdir(exist_ok=True)
    port = CANDIDATE_PORT if args.candidate else PORT
    fingerprint = digest(args.candidate) if args.candidate else None
    game = refresh(test=True, candidate=args.candidate is not None or args.offline, built=args.built,
                   wait_trace=args.wait_trace, reference=args.reference)
    built = built_packages()[1] if args.built else None
    suite.use_game(game, ROOT / "tools/cavalry_tests")
    fast_ui = suite.build_fast_ui_js
    suite.build_fast_ui_js = lambda: fast_ui() + HUD_CHECK
    suite.EXPECTED_OFFICIAL_ZIP_COUNT = len(installed()[0]) + 1
    with tempfile.TemporaryDirectory(dir=OUT) as tmp:
        path = Path(tmp) / "gprivatepb.nut"
        path.write_text(generate(args.modes, args.rounds, args.offline, args.drop, args.party,
                                 args.wait_trace, args.seed, args.formation, args.affixes, args.extra_seeds,
                                 args.contacts), encoding="utf8")
        suite.GROUPS["gprivatepb"] = {"file": str(path), "title": "Private AI"}
        capture = OUT / args.name if args.wait_trace and args.candidate else None
        service = (running_server(args.running_pid) if args.running_pid is not None else
                   contextlib.nullcontext() if args.offline else server(require_new=True, candidate=args.candidate, audit=capture))
        with service as status:
            if status:
                print("Provider",status["ep"], flush=True)
            stopped, done = [], threading.Event()
            if args.drop:
                worker = threading.Thread(target=stop_during_battle, args=(status, stopped, done, port))
                worker.start()
            finish = suite.finish_game
            def collect(*a, **kw):
                raw = finish(*a, **kw)
                rows = re.findall(r"\[PrivatePB\][^<\r\n]*", raw)
                (OUT / (args.name+".log")).write_text(html.unescape("\n".join(rows)), encoding="utf8")
                return raw
            suite.finish_game = collect
            try:
                size = len(args.modes) * len(SERIES.get(args.party,(args.party,)))
                size *= 1 + len(args.extra_seeds)
                result = suite.run_live_once("gprivatepb", 240 + size*max(180,args.rounds*30), 150)
                if not result["rc"] and len(result["pairs"]) != size:
                    raise RuntimeError(f"Incomplete trial set: {len(result['pairs'])} of {size}")
            finally:
                suite.finish_game = finish
                done.set()
                if args.drop:
                    worker.join()
            if args.drop:
                if not stopped:
                    raise RuntimeError("Server never reached the shutdown threshold")
                result["shutdown"] = stopped[0]
            elif status:
                result["backend"] = request("/health", port=port)
                if result["backend"]["pid"] != status["pid"]:
                    raise RuntimeError("Server changed during verification")
            if args.candidate:
                if digest(args.candidate) != fingerprint:
                    raise RuntimeError("Candidate binary changed during verification")
                result["candidate"] = {"sha256": fingerprint, "port": port, "pid": status["pid"]}
            if built:
                if built_packages()[1] != built:
                    raise RuntimeError("Public candidate changed during private combat")
                result["publicCandidate"] = built
            result["fixture"] = dict(seed=args.seed, formation=args.formation, party=args.party,
                                     rounds=args.rounds, reference=args.reference, modes=args.modes, affixes=args.affixes,
                                     extraSeeds=args.extra_seeds)
            if args.contacts:
                result["fixture"]["contacts"] = True
            (OUT / (args.name+".json")).write_text(json.dumps(result, ensure_ascii=False, indent=2), encoding="utf8")
            sys.exit(result["rc"])


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("name")
    parser.add_argument("--modes", nargs="+", type=int, default=[0,1,2,3], choices=range(4))
    parser.add_argument("--rounds", type=int, default=3, choices=range(2,21))
    parser.add_argument("--reference", action="store_true", help="Use the original a0e34737 dispatch patch in a test mirror")
    parser.add_argument("--offline", action="store_true")
    parser.add_argument("--running-pid", type=int, help="Check an existing installed server without starting or stopping it")
    parser.add_argument("--built", action="store_true", help="Use committed public candidate packages before install")
    parser.add_argument("--candidate", type=Path, help="Test a release executable on a separate loopback port")
    parser.add_argument("--drop", action="store_true")
    parser.add_argument("--wait-trace", action="store_true")
    parser.add_argument("--contacts", action="store_true", help="Audit player contact lists and mounted wait reasons")
    parser.add_argument("--seed", type=int, default=37001)
    parser.add_argument("--extra-seeds",type=int,nargs="+",default=[],help="Additional paired seeds in one protected launch")
    parser.add_argument("--formation", type=int, choices=range(3), default=0)
    parser.add_argument("--party", choices=("mixed","guardian","infantry","arsenal","necro",*SERIES,*DUELS,*COOP,*PERK_CASES), default="mixed")
    parser.add_argument("--affixes",action="store_true",help="Affixed isolated weapon verification only")
    args = parser.parse_args()
    if args.contacts and not (args.wait_trace and args.built and args.candidate):
        parser.error("--contacts requires --wait-trace --built --candidate")
    if args.affixes and (not args.wait_trace or args.party != "pinned"):
        parser.error("--affixes requires --party pinned --wait-trace")
    if args.party in SERIES and not args.wait_trace:
        parser.error("Multiple fixtures require --wait-trace")
    if args.extra_seeds and (not args.wait_trace or args.drop or
            len(set([args.seed,*args.extra_seeds])) != len(args.extra_seeds)+1):
        parser.error("Additional unique seeds require --wait-trace and no forced disconnect")
    if args.reference and (not args.wait_trace or not args.candidate or args.built):
        parser.error("--reference requires --wait-trace and an isolated candidate without --built")
    if args.rounds > 6 and not args.wait_trace:
        parser.error("Extended fights require --wait-trace")
    if (args.formation and args.party != "mixed") or ((args.seed != 37001 or args.formation) and not args.wait_trace):
        parser.error("Custom formations need mixed parties, seed/formation require --wait-trace")
    if args.offline:
        try:
            request("/health", port=CANDIDATE_PORT)
        except ConnectionRefusedError:
            pass
        else:
            parser.error("Offline check requires a free candidate port")
    if args.running_pid is not None and (args.candidate or args.drop or args.offline or args.running_pid <= 0):
        parser.error("--running-pid requires an online installation and forbids shutdown tests")
    if args.built and not (args.candidate or args.offline):
        parser.error("--built requires --candidate or --offline")
    if args.candidate and (args.offline or not args.candidate.is_file()):
        parser.error("--candidate requires an existing binary and an online test")
    if args.drop and (args.offline or args.modes not in ([1],[2],[3]) or args.party in SERIES):
        parser.error("--drop requires one online assisted, primary or shadow test on a dedicated server")
    if args.drop and args.modes != [2] and not args.candidate:
        parser.error("Assisted and shadow disconnects require an isolated --candidate")
    if not re.fullmatch("[a-zA-Z0-9_-]+", args.name):
        parser.error("Invalid result name")
    run(args)
