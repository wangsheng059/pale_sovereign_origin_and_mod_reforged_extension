// Candidate-only AI parity diagnostics. No persistent campaign changes.
local mod = ::Hooks.register("z_tmp_cavalry_test_g63paths", "1.0.0", "AI parity: paths");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});

mod.queue([">mod_msu", ">mod_local_rules", ">mod_modular_vanilla", ">mod_reforged", ">mod_pale_sovereign"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, M = S.Mounts;

    T.registerGroup(mod, "g63paths", {
        Title = "AI parity: paths",
        Kind = "tactical",
        Scenario = "scenario.pale_sovereign",
        Seed = "AIVSIXTREE",
        Affixes = /*AFFIXES*/false,
        ArenaW = 12,
        ArenaH = 10,
        OnTactical = function( _ts, _arena, _done )
        {
            local c = T.newChecker(), nav = ::Tactical.getNavigator();
            local x = _arena.X + 4, y = _arena.Y + 3;
            local kind = "scripts/entity/tactical/enemies/bandit_thug";
            local spawn = function(xx, yy, side) {
                local u = T.spawnUnit(kind, side, xx, yy);
                T.equipLoadout(u, "scripts/items/weapons/shortsword", null, "scripts/items/armor/linen_tunic", null);
                return u;
            };
            foreach (team in [::Const.Faction.Enemy, ::Const.Faction.Player])
            {
                local foe = team == ::Const.Faction.Player ? ::Const.Faction.Enemy : ::Const.Faction.Player;
                local a = spawn(x, y, team), start = a.getTile();
                local mid = ::Tactical.getTileSquare(x, y + 1), dest = ::Tactical.getTileSquare(x, y + 2);
                local tag = "nav" + team + "_";
                local function sample(name, endTile)
                {
                    local settings = M.AI.buildNavSettings(a);
                    local found = nav.findPath(start, endTile, settings, 0);
                    local cost = found ? nav.getCostForPath(a, settings, 20, 90) : null;
                    local ok = cost != null && cost.IsComplete && cost.End != null && cost.End.ID == endTile.ID;
                    T.logPair(tag + name, {found=found, complete=ok, ap=ok?cost.ActionPointsRequired:-1,
                        fat=ok?cost.FatigueRequired:-1, steps=ok?cost.Tiles:-1,
                        start=a.isEngagedInMelee(), zones=mid.getZoneOfControlCountOtherThan(a.getAlliedFactions())});
                    return ok ? cost.ActionPointsRequired : -1;
                }
                local straight = sample("free", dest);
                c.ok(straight > 0, "reachable straight lane");
                local ally = spawn(x, y + 1, team);
                c.eq(sample("friend", dest), straight, "unengaged ally may be crossed");
                local other = spawn(x, y + 2, team);
                c.eq(sample("two_friends", ::Tactical.getTileSquare(x, y + 3)), 8, "no consecutive occupied tiles");
                T.despawnUnit(other);
                local guard = null;
                for (local i = 0; i < 6; ++i)
                {
                    local p = mid.getNextTile(i);
                    if (p.getDistanceTo(start) == 2 && p.getDistanceTo(dest) == 1)
                    {
                        guard = spawn(p.SquareCoords.X, p.SquareCoords.Y, foe);
                        break;
                    }
                }
                c.ok(guard != null && ally.isEngagedInMelee() && !a.isEngagedInMelee(), "only the intermediate ally is pinned");
                c.eq(sample("friend_zoc", dest), straight, "pinned ally is transit only");
                T.despawnUnit(ally);
                c.eq(sample("empty_zoc", dest), 6, "open threatened tile interrupts a straight route");
                T.despawnUnit(guard);
                local block = spawn(x, y + 1, foe);
                c.ok(sample("enemy", dest) > straight, "no transit through a hostile occupant");
                T.despawnUnit(block);
                foreach (side in [team, foe])
                {
                    local flier = spawn(x, y + 1, side);
                    M.attach(flier, M.newRecord("vampiric_bat_mount", {SkipTraits=true, Traits=""}), {Unit="", IsEnemyMount=true});
                    if (!S.Flight.isAirborne(flier))
                        S.Flight.enterAirborne(flier, {Instant=true, IsTakeOff=false, CooldownTurns=0, Reason="test"});
                    c.ok(S.Flight.isAirborne(flier), "airborne intermediate occupant");
                    local paid = sample(side == team ? "friend_air" : "enemy_air", dest);
                    c.eq(paid, side == team ? straight : 6, "ordinary walking under a friend or around an enemy");
                    T.despawnUnit(flier);
                }
                T.despawnUnit(a);
            }
            T.finishCase(648, "navigator_paths", c);
            _done();
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
