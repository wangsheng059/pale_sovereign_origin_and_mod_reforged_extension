local mod = ::Hooks.register("z_tmp_cavalry_test_g161", "1.0.0", "Faction live map");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu", ">mod_reforged", ">mod_pale_sovereign", ">mod_conquest", ">mod_stronghold"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, C = ::Conquest, H = ::Stronghold;
    T.registerGroup(mod,"g161",{
        Title="Faction world 161", Kind="world", Scenario="scenario.pale_sovereign", Seed="CAVTESTG15", Affixes=true,
        OnWorld=function(world,done)
        {
            local F=S.FH, M=S.Mounts;
            T.CombatLockEnd=true;
            local h=F.hubs("north")[0], enemy=::Const.Faction.Enemy;
            local b=F.battleSession("siege-entry",h,"assault",enemy);
            local rows=[];
            foreach (u in h.Roster)
                if (F.present(h,u) && rows.len()<13) rows.push(F.troop(h,u,enemy));
            F.Active=b;
            local ready=F.prepareWaves(h,b,rows,4,0,0,14);
            T.startFlatCombat(world,"FH_Check_161",ready,function(ts)
            {
                T.caseRun(1610,"test_1610_assault_entry",function(c)
                {
                    c.ok(b.Started && b.Actors.len()>=5,"active");
                    c.ok("Objectives" in b && "banner" in b.Objectives && "roost" in b.Objectives,"real objectives");
                    foreach(a in ::Tactical.Entities.getInstancesOfFaction(::Const.Faction.Player))
                        c.ok(a.getSkills().hasSkill("actives.fh_sabotage"),"ready");
                    foreach(ptr in b.Actors)
                    {
                        local a=ptr.get();
                        if (a!=null && S.Flight.isFlyingRider(a)) c.ok(S.Flight.isAirborne(a),"flying defender");
                    }
                });
                ::Time.scheduleEvent(::TimeUnit.Real,1800,function(_)
                {
                    T.lightArena();
                    if ("Objectives" in b && "banner" in b.Objectives) ::Tactical.getCamera().setPos(b.Objectives.banner.Tile.Pos);
                    ::Time.scheduleEvent(::TimeUnit.Real,1400,function(_){T.logPair("screen_capture",{page="banner"});},null);
                    ::Time.scheduleEvent(::TimeUnit.Real,4000,function(_){F.Active=null;T.CombatLockEnd=false;done(ts);},null);
                },null);
            });
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
