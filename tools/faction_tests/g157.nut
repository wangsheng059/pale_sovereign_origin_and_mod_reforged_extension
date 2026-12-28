local mod = ::Hooks.register("z_tmp_cavalry_test_g157", "1.0.0", "Faction live map");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu", ">mod_reforged", ">mod_pale_sovereign", ">mod_conquest", ">mod_stronghold"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, C = ::Conquest, H = ::Stronghold;
    T.registerGroup(mod,"g157",{
        Title="Faction world 157", Kind="world", Scenario="scenario.pale_sovereign", Seed="CAVTESTG15", Affixes=true,
        OnWorld=function(world,done)
        {
            local F=S.FH, M=S.Mounts;
            T.CombatLockEnd=true;
            local dummy=clone ::Const.World.Spawn.Troops.BanditThug;
            dummy.Faction <- ::Const.Faction.Enemy;
            dummy.Variant <- 0;
            T.startFlatCombat(world,"FH_Check_157",[dummy],function(ts)
            {
                local ar=T.prepareFlatArena(14,9), E=M.Enemies, enemy=::Const.Faction.Enemy;
                T.caseRun(1570,"test_1570_air",function(c)
                {
                    foreach (id in ["goblin_bat_rider","goblin_sky_hunter","noble_pegasus_scout","noble_pegasus_knight","noble_gryphon_knight","orc_sky_raider","orc_wyvern_rider"])
                    {
                        local path="scripts/entity/tactical/enemies/"+id;
                        local a=T.spawnUnit(path,enemy,ar.X+3,ar.Y+2,false);
                        a.attachFlightMountIfNeeded();
                        local t=clone ::Const.World.Spawn.Troops.BanditThug;
                        t.Script <- path; t.Variant <- 1; t.Faction <- enemy; t.PaleMountLineage <- false;
                        ::Tactical.Entities.setupEntity(a,t);
                        local st=M.getState(a), tr=M.Traits, first=st.Record.Traits;
                        c.ok(S.Flight.isAirborne(a),id+" airborne");
                        c.ok(!st.Record.Champ && first!="",id+" champion traits");
                        foreach(i,k in tr.index(st.Record).Keys) c.ok(tr.Registry[k].Polarity<=(i==0?0:1),id+" positive");
                        E.syncBloodline(a); c.eq(first,st.Record.Traits,"stable");
                        local step=::new("scripts/skills/actives/rf_passing_step_skill");
                        a.getSkills().add(step);
                        c.ok(M.getSkillBlock(step)!=null && !step.isUsable() && step.getTooltip().top().id==902,"mounted block");
                        a.getFlags().set("FH_FirstRoundGround",true);
                        S.Flight.startEntryFlight(a);
                        c.ok(!S.Flight.isAirborne(a),"chains");
                        T.despawnUnit(a);
                    }
                });
                T.caseRun(1571,"test_1571_beasts",function(c)
                {
                    foreach(k in ["WildWyvernYoung","WildWyvern","WildGryphon","WildEagle","FrostEagle","BPAshVulture","PaleBarrowCrows","VampiricBat","RFDraugrFrostRaven"])
                    {
                        local t=clone ::Const.World.Spawn.Troops[k];
                        t.Faction <- enemy; t.Variant <- 0;
                        local a=T.spawnUnit(t.Script,enemy,ar.X+4,ar.Y+2,false);
                        ::Tactical.Entities.setupEntity(a,t);
                        a.getSkills().onCombatStarted();
                        c.ok(S.Flight.isAirborne(a),k+" airborne");
                        c.ok(!a.getSprite("body").isFlippedHorizontally(),k+" enemy facing");
                        T.despawnUnit(a);
                    }
                });
                T.caseRun(1572,"test_1572_profile",function(c)
                {
                    foreach(kind in ["north","south","court","holy"])
                    {
                        local hubs=F.hubs(kind);
                        if (!hubs.len()) continue;
                        local h=hubs[0];
                        foreach(u in h.Roster)
                        {
                            if (!S.Flight.isFlyingMount(u.Mount)) continue;
                            local t=F.troop(h,u,enemy);
                            if (t.FH_Profile.Mount=="") continue;
                            local a=T.spawnUnit(t.Script,enemy,ar.X+4,ar.Y+2,false);
                            ::Tactical.Entities.setupEntity(a,t);
                            a.getSkills().onCombatStarted();
                            c.ok(S.Flight.isAirborne(a),kind+" "+u.Mount);
                            local st=M.getState(a);
                            if(st!=null && st.Riding)
                            {
                                st.Record.Dur=1;
                                S.Flight.startEntryFlight(a);
                                c.ok(!S.Flight.isAirborne(a),"injury "+kind);
                            }
                            T.despawnUnit(a);
                            break;
                        }
                    }
                });
                T.waitUntilIdle(function()
                {
                    ::Time.scheduleEvent(::TimeUnit.Real,150,function(end){ T.CombatLockEnd=false; done(ts); },null);
                });
            });
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
