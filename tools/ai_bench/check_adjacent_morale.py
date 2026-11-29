"""Verify the four adjacent-morale scoring branches in one isolated mirror battle."""
import json
import re
import sys
from pathlib import Path


bench_dir = Path(__file__).resolve().parents[3] / "claude_project" / "ai_bench_tools"
sys.path.insert(0, str(bench_dir))
import ai_mirror_bench as bench


FIXTURE = r'''
    local function fixtureArena() {
        local size = ::Tactical.getMapSize();
        for (local y = 5; y < size.Y - 5; ++y) {
            for (local x = 12; x < size.X - 8; ++x) {
                local center = ::Tactical.getTileSquare(x, y);
                if (!center.IsEmpty) continue;
                local tiles = [center];
                for (local d = 0; d < 6 && tiles.len() < 5; ++d) {
                    if (!center.hasNextTile(d)) continue;
                    local next = center.getNextTile(d);
                    if (next.IsEmpty && next.Level == center.Level) tiles.push(next);
                }
                if (tiles.len() == 5) return tiles;
            }
        }
        throw "no five empty level tiles";
    }

    local function fixtureStrike(actor, target) {
        local best = null, bestHit = 0;
        local attacks = actor.getSkills().getSkillsByFunction(@(s) s.isAttack()
            && !s.isHidden() && !s.isRanged() && s.getID().find("actives.") == 0);
        foreach (sk in attacks) {
            if (!sk.isUsable() || !sk.isAffordable() || !sk.isUsableOn(target.getTile())) continue;
            local hit = sk.getHitchance(target), dmg = sk.getExpectedDamage(target);
            local hpDmg = dmg.HitpointDamage + dmg.DirectDamage;
            if (hit >= 55 && hit > bestHit && hpDmg >= 1 && hpDmg < target.getHitpointsMax()) {
                best = sk;
                bestHit = hit;
            }
        }
        return best;
    }

    local function runMoraleFixture(pList, eList) {
        local F = ::BGP.Autopilot.Frontline;
        local savedObserver = F.observeAdjacentMorale, nav = ::Tactical.getNavigator();
        local moved = [], caller = null;
        local function place(u, dest) {
            moved.push({ Unit = u, Tile = u.getTile(), HP = u.getHitpoints(), Morale = u.getMoraleState() });
            nav.teleport(u, dest, null, null, false, 0.0);
            if (u.getTile().ID != dest.ID) throw "fixture teleport failed";
        }
        try {
            local arena = fixtureArena(), morale = ::Const.MoraleState;
            // Slots 12-14 are heavy crossbowmen in Noble20. A real ranged target has no shield.
            local target = eList[12], higher = eList[1], wavA = eList[2], wavB = eList[3];
            place(target, arena[1]);
            place(higher, arena[2]);
            place(wavA, arena[3]);
            place(wavB, arena[4]);
            higher.m.MoraleState = morale.Steady;
            wavA.m.MoraleState = morale.Wavering;
            wavB.m.MoraleState = morale.Wavering;
            target.m.MoraleState = morale.Breaking;
            target.setHitpoints(target.getHitpointsMax());
            if (target.getTile().getDistanceTo(wavA.getTile()) > 4
                || target.getTile().getDistanceTo(wavB.getTile()) > 4) throw "witnesses out of range";
            local candidates = [];
            foreach (a in pList)
                if (!a.isArmedWithRangedWeapon() && !a.getSkills().hasSkill("perk.berserk")
                    && ::Autopilot.isUnderAIControl(a)) candidates.push(a);
            candidates.sort(@(a, b) b.getCurrentProperties().getMeleeSkill() <=> a.getCurrentProperties().getMeleeSkill());
            local actor = null, strike = null;
            foreach (a in candidates) {
                place(a, arena[0]);
                strike = fixtureStrike(a, target);
                if (strike != null) { actor = a; break; }
                local old = moved.top();
                nav.teleport(a, old.Tile, null, null, false, 0.0);
                moved.pop();
            }
            if (strike == null) throw "no non-Berserk attacker with a suitable real melee skill";
            F.observeAdjacentMorale = function(a, t, sk, chain, mult) {
                if (caller != null && a.getID() == actor.getID() && t.getID() == target.getID()
                    && sk.getID() == strike.getID()) {
                    ++caller.Seen;
                    caller.Chain = chain;
                    caller.Mult = mult;
                }
            };
            foreach (kind in ["fleeing", "breaking"]) {
                target.m.MoraleState = kind == "fleeing" ? morale.Fleeing : morale.Breaking;
                foreach (lethal in [false, true]) {
                    target.setHitpoints(lethal ? 1 : target.getHitpointsMax());
                    local hit = strike.getHitchance(target), dmg = strike.getExpectedDamage(target);
                    local hpDmg = dmg.HitpointDamage + dmg.DirectDamage;
                    caller = { Seen = 0, Chain = false, Mult = -1.0 };
                    local score = F.scoreFocusTarget(100.0, actor, target, strike);
                    logM("P2FIX kind=" + kind + " lethal=" + (lethal ? 1 : 0)
                        + " actor=" + actor.getID() + " target=" + target.getID() + " skill=" + strike.getID()
                        + " hp=" + target.getHitpoints() + " hit=" + hit + " expected=" + hpDmg
                        + " input=100 seen=" + caller.Seen + " chain=" + (caller.Chain ? 1 : 0)
                        + " mult=" + caller.Mult + " final=" + score);
                    caller = null;
                }
            }
        } catch (err) {
            logM("P2FIX_FAIL " + err);
        }
        F.observeAdjacentMorale = savedObserver;
        for (local i = moved.len() - 1; i >= 0; --i) {
            local old = moved[i], u = old.Unit;
            u.m.MoraleState = old.Morale;
            u.setHitpoints(old.HP);
            nav.teleport(u, old.Tile, null, null, false, 0.0);
        }
    }
'''

original_build = bench.build_nut
original_parse = bench.parse_rows


def build(*args, **kwargs):
    source = original_build(*args, **kwargs)
    define = "    local function performMirrorSetup()"
    invoke = '            + " minGap=" + minGap);'
    assert source.count(define) == source.count(invoke) == 1
    return source.replace(define, FIXTURE + "\n" + define).replace(
        invoke, invoke + "\n        runMoraleFixture(pList, eList);"
    )


def parse(raw, *args, **kwargs):
    rows, errors, audits = original_parse(raw, *args, **kwargs)
    failures = re.findall(r"\[AI_MIRROR\] P2FIX_FAIL ([^<]+)", raw)
    facts = [dict(re.findall(r"(\w+)=([^\s]+)", line))
             for line in re.findall(r"\[AI_MIRROR\] P2FIX ([^<]+)", raw)]
    print("Score fixture", json.dumps(facts), flush=True)
    if errors or failures:
        raise RuntimeError(f"Fixture failed: {errors or failures}")
    if len(rows) != 1 or len(facts) != 4:
        raise RuntimeError(f"Expected one isolated battle and four evaluations, got {len(rows)}, {len(facts)}")
    if {(f["kind"], f["lethal"]) for f in facts} != {
        (k, l) for k in ("fleeing", "breaking") for l in ("0", "1")
    } or len({(f["actor"], f["target"], f["skill"]) for f in facts}) != 1:
        raise RuntimeError("Fixture inputs were not matched across the four cases")
    for f in facts:
        lethal = f["lethal"] == "1"
        if int(f["seen"]) != 1 or int(f["chain"]) != int(lethal) or float(f["hit"]) < 55:
            raise RuntimeError(f"Unexpected score observation: {f}")
        expected_mult = 1.25 if lethal else (0.18 if f["kind"] == "fleeing" else 0.62)
        if (float(f["expected"]) >= float(f["hp"])) != lethal or abs(float(f["mult"]) - expected_mult) > 1e-5:
            raise RuntimeError(f"Expected-damage or multiplier check failed: {f}")
    rows[0]["scoreFixture"] = facts
    return rows, errors, audits


if __name__ == "__main__":
    bench.build_nut = build
    bench.parse_rows = parse
    sys.argv = [__file__, "--tag", "adjacent_morale_check", "--camps", "Noble20",
                "--modes", "NEW", "--seeds", "101", "--batch-size", "3", "--max-rounds", "2",
                "--speed", "60", "--morale-audit"]
    bench.main()
