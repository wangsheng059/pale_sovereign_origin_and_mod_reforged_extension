local mod = ::Hooks.register("z_tmp_cavalry_test_g162", "1.0.0", "Faction live map");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu", ">mod_reforged", ">mod_pale_sovereign", ">mod_conquest", ">mod_stronghold"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, C = ::Conquest, H = ::Stronghold;
    T.registerGroup(mod,"g162",{
        Title="Faction world 162", Kind="world", Scenario="scenario.pale_sovereign", Seed="CAVTESTG15", Affixes=true,
        OnWorld=function(world,done)
        {
            local F=S.FH, M=S.Mounts;
            T.CombatLockEnd=true;
            local dummy=clone ::Const.World.Spawn.Troops.BanditThug;
            dummy.Faction <- ::Const.Faction.Enemy;
            dummy.Variant <- 0;
            T.startFlatCombat(world,"FH_Check_162",[dummy],function(ts)
            {
                local ar=T.prepareFlatArena(14,9), E=M.Enemies, enemy=::Const.Faction.Enemy;
                local h=F.hubs("north")[0], b=F.battleSession("props",h,"assault",enemy), tiles=[];
                F.Active=b;
                b.Objectives <- {};
                local user=T.spawnUnit("scripts/entity/tactical/enemies/bandit_raider",::Const.Faction.Player,ar.X+5,ar.Y+6,false);
                local sk=::new("scripts/skills/actives/fh_sabotage");
                user.getSkills().add(sk);
                T.caseRun(1620,"test_1620_props",function(c)
                {
                    foreach(name in ["fh_beacon_north","fh_beacon_south","fh_powder","fh_brood","fh_altar","fh_staff","fh_party_strays","fh_party_deserters","fh_fx_silk","fh_fx_wisps","fh_fx_blast","fh_sabotage"])
                        c.ok(::doesBrushExist(name),name);
                    foreach(i,key in ["banner","roost","powder","brood","altar","roost"])
                    {
                        local tile=::Tactical.getTileSquare(ar.X+2+i*2,ar.Y+3);
                        if(i==5) delete b.Objectives.roost;
                        c.ok(F.addObjective(b,key,tile,i==5?F.hubs("south")[0]:h),"build "+key);
                        local item=b.Objectives[key];
                        tiles.push(item);
                        c.ok(::doesBrushExist("fh_ruin_"+item.Art),"remains "+item.Art);
                    }
                });
                local shot=function(page)
                {
                    T.lightArena();
                    ::Tactical.getCamera().setPos(::Tactical.getTileSquare(ar.X+7,ar.Y+3).Pos);
                    ::Time.scheduleEvent(::TimeUnit.Real,1100,function(_){T.logPair("screen_capture",{page=page});},null);
                };
                ::Time.scheduleEvent(::TimeUnit.Real,1800,function(_){shot("intact");},null);
                ::Time.scheduleEvent(::TimeUnit.Real,5500,function(_){
                    T.caseRun(1621,"test_1621_ruins",function(c){
                        foreach(o in tiles)
                        {
                            o.Broken=true;
                            o.Tile.removeObject(); F.objectiveDebris(o);
                            c.ok(o.Tile.IsEmpty && F.objectiveAt(o.Tile)==null,"floor "+o.Key);
                        }
                    });
                    shot("ruins");
                    ::Time.scheduleEvent(::TimeUnit.Real,3600,function(_){F.Active=null;T.CombatLockEnd=false;done(ts);},null);
                },null);
            });
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
