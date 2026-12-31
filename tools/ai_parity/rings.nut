// Candidate-only AI parity diagnostics. No persistent campaign changes.
local mod = ::Hooks.register("z_tmp_cavalry_test_g63rings", "1.0.0", "AI parity: rings");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});

mod.queue([">mod_msu", ">mod_local_rules", ">mod_modular_vanilla", ">mod_reforged", ">mod_pale_sovereign"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, M = S.Mounts;

    T.registerGroup(mod, "g63rings", {
        Title = "AI parity: rings",
        Kind = "tactical",
        Scenario = "scenario.pale_sovereign",
        Seed = "AIVSIXTREE",
        Affixes = /*AFFIXES*/false,
        ArenaW = 12,
        ArenaH = 10,
        OnTactical = function( _ts, _arena, _done )
        {
            local c=T.newChecker(), mid=::Tactical.getTileSquare(_arena.X+5,_arena.Y+4);
            local player=::Const.Faction.Player, enemy=::Const.Faction.Enemy;
            local spawn=function(tile,side,wep)
            {
                local u=T.spawnUnit("scripts/entity/tactical/humans/barbarian_chosen",side,tile.SquareCoords.X,tile.SquareCoords.Y);
                T.equipLoadout(u,"scripts/items/weapons/"+wep,null,"scripts/items/armor/coat_of_plates","scripts/items/helmets/full_helm");
                u.getSkills().onCombatStarted();
                u.getSkills().update();
                u.setHitpoints(u.getHitpointsMax());
                u.setActionPoints(u.getActionPointsMax());
                u.setFatigue(0);
                return u;
            };
            foreach (wep in ["greataxe","two_handed_flail"])
            {
                local seenLoss=0;
                foreach (row in [[1,0],[2,0],[1,1],[2,1],[3,1],[3,2],[4,2],[2,1,1],[2,1,2],[2,1,3],[2,1,4],[2,1,5]])
                {
                    local a = spawn(mid,enemy,wep), ring=[], shift=row.len()==3 ? row[2] : 0;
                    local sid = wep=="greataxe" ? "actives.round_swing" : "actives.thresh";
                    local sk=a.getSkills().getSkillByID(sid);
                    local agent=a.getAIAgent(), beh=agent.getBehavior(::Const.AI.Behavior.ID.Thresh);
                    c.ok(sk!=null && beh!=null,"weapon attack and native behavior available");
                    if (sk==null || beh==null) { T.despawnUnit(a); break; }
                    for (local i=0; i<row[0]+row[1]; ++i)
                        ring.push(spawn(mid.getNextTile((i+shift)%6),i<row[0] ? player : enemy,"arming_sword"));
                    try {agent.onTurnStarted();} catch (err) {}
                    a.setActionPoints(a.getActionPointsMax());
                    local chosen=beh.getBestTarget(a,sk), ready=chosen!=null && chosen.Target!=null;
                    local aim=ready ? chosen.Target : ring[0].getTile();
                    local info={foes=row[0],friends=row[1],ready=ready,selected=-1,friendHP=0};
                    foreach (i,u in ring)
                    {
                        if (u.getTile().ID==aim.ID) info.selected=i;
                        if (i>=row[0]) info.friendHP+=u.getHitpoints()+u.getArmor(::Const.BodyPart.Body)+u.getArmor(::Const.BodyPart.Head);
                    }
                    // Raise accuracy only after the native target has been chosen.
                    a.getBaseProperties().MeleeSkill=250;
                    a.getSkills().update();
                    sk.onUse(a,aim);
                    local after=0;
                    foreach (i,u in ring) if (i>=row[0] && u.isAlive()) after+=u.getHitpoints()+u.getArmor(::Const.BodyPart.Body)+u.getArmor(::Const.BodyPart.Head);
                    info.friendLoss <- info.friendHP-after;
                    T.logPair(wep+"_"+row[0]+"_"+row[1]+"_"+shift,info);
                    c.eq(ready,row[0]>=2 && row[1]<=1,"native threshold and friendly limit");
                    if (ready) c.eq(info.selected,shift==5 ? 1 : 0,"native first opponent in direction order");
                    if (ready) seenLoss+=info.friendLoss;
                    foreach (u in ring) if (u.isAlive()) T.despawnUnit(u);
                    T.despawnUnit(a);
                }
                c.ok(seenLoss>0,"at least one hit on a friend when the planner accepts a mixed ring");
            }
            T.finishCase(652,"native_thresh_targets",c);
            _done();
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
