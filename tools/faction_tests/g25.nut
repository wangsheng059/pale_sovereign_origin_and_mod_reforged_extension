local mod = ::Hooks.register("z_tmp_cavalry_test_g25", "1.0.0", "Faction combat 25");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu", ">mod_reforged", ">mod_pale_sovereign", ">mod_conquest", ">mod_stronghold"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, C = ::Conquest, H = ::Stronghold;
    T.registerGroup(mod,"g25",{
        Title = "Faction tactical checks", Kind = "world", Scenario = "scenario.pale_sovereign", Seed = "CAVTESTG15", Affixes = false,
        OnWorld = function(world, done)
        {
            T.CombatLockEnd = true;
            local F = S.FH, M = S.Mounts;

            local dummy = clone ::Const.World.Spawn.Troops.BanditThug;
            dummy.Faction <- ::Const.Faction.Enemy;
            dummy.Variant <- 0;
            T.startFlatCombat(world,"FH_Check_25",[dummy],function(ts)
            {
                local ar = T.prepareFlatArena(14,9), x = ar.X+2, y = ar.Y+2;
                local enemy = ::Const.Faction.Enemy, pc = ::Const.Faction.Player, pets = ::Const.Faction.PlayerAnimals;
                local spawn = @(key,f,dx,dy) T.spawnUnit("scripts/entity/tactical/" + key,f,x+dx,y+dy,false);
                local h=F.getHub("court"), budget=F.waveBudget(18,10,2,42,8), all=F.battleList(h);
                T.caseRun(251,"test_251_limits",function(c)
                {
                    c.eq(budget.First,18,"room");
                    c.ok(budget.PlanA,"waves");
                    c.eq(F.waveBudget(30,10,8,42,8).First,12,"soft zero");
                    c.eq(F.waveBudget(30,10,8,42,8,3).First,3,"physical limits");
                    c.eq(F.waveBudget(48,1,1,42,8,0).First,0,"refuse no tile");
                    c.eq(F.waveBudget(10,0,0,3).First,3,"tiny enemy");
                    c.ok(!F.waveBudget(12,2,1,25).PlanA,"normal");
                    local t=F.site(h);
                    t.onBeforeCombatStarted();
                    t.onBeforeCombatStarted();
                    c.eq(t.getTroops().len(),42,"no free refill");
                });
                T.caseRun(252,"test_252_late_arrival",function(c)
                {
                    local b=F.battleSession("wave",h,"location",enemy), entries=[];
                    foreach (idx in [3,0,1,2,34]) entries.push(F.troop(h,all[idx],enemy));
                    F.Active=b;
                    local present=F.prepareWaves(h,b,entries,1,0,0,1);
                    c.eq(present.len(),1,"vanguard");
                    c.eq(b.PendingWaves.len(),4,"pending");
                    local a=T.spawnUnit(present[0].Script,enemy,x,y,false);
                    ::Tactical.Entities.setupEntity(a,present[0]);
                    local n=F.beginWave(b,2);
                    c.eq(n,4,"arrivals");
                    c.eq(b.Waiting.len(),0,"out");
                    c.eq(b.Actors.len(),5,"battle participants");
                    local king=b.Actors[all[0].UID].get();
                    c.eq(king.m.PaleApprovedMountID,"giant_spider","late locked");
                    c.eq(S.soulSpeciesOfActor(king),31,"late soul");
                    local shaman=b.Actors[all[1].UID].get();
                    shaman.setHitpoints(47);
                    king.getItems().getItemAtSlot(::Const.ItemSlot.Head).setCondition(60);
                    M.getState(king).Record.Dur=33;
                    local r={ Valid=true, Outcome="retreat", Entered=[], Absent=[], Dead=[], Retreated=[], Downgraded=[] };
                    F.settleRoster(b,r);
                    c.eq(r.Entered.len(),5,"entered");
                    c.eq(r.Retreated.len(),5,"retreat");
                    c.ok(all[0].Head<510 && all[0].Head>400 && all[1].HP<500 && all[0].Durability<500,"wear");
                    c.eq(all[4].HP,1000,"outside");
                    c.ok(F.reconcile(h),"reconcile");
                    F.Active=null;
                    foreach (ref in b.Actors) if (!ref.isNull()) T.despawnUnit(ref.get());
                });
                F.Active=null;
                T.caseRun(253,"test_253_finite_defer",function(c)
                {
                    local b=F.battleSession("blocked",h,"location",enemy), entries=[];
                    foreach (idx in [4,1,2]) entries.push(F.troop(h,all[idx],enemy));
                    F.Active=b;
                    local present=F.prepareWaves(h,b,entries,1,0,0,1);
                    local edge=F.edgeSlots;
                    F.edgeSlots=function(expand){return [];};
                    for (local i=2;i<=4;i++) F.beginWave(b,i);
                    F.edgeSlots=edge;
                    c.eq(b.PendingWaves.len(),0,"no lock");
                    c.eq(b.Deferred.len(),2,"returned");
                    local r={Valid=true, Outcome="victory", Entered=[], Absent=[], Dead=[], Retreated=[], Downgraded=[]};
                    F.settleRoster(b,r);
                    c.ok(!r.Valid && r.Outcome=="partial","no capture");
                    c.eq(r.Absent.len(),3,"untouched");
                    F.Active=null;
                });
                F.Active=null;
                T.caseRun(254,"test_254_substitutions",function(c)
                {
                    foreach (kind in ["north","court","south"])
                    {
                        local home=F.hubs(kind)[0];
                        foreach (u in home.Roster)
                            if (u.Boss)
                            {
                                local foot=F.resolveUnit(home,u,false,false), ground=F.resolveUnit(home,u,false,true);
                                c.eq(foot.Mount,"","foot "+u.Role);
                                if (kind=="north") c.ok(!ground.Boss && ground.Role=="paladin" || ground.Mount=="knight_warhorse","north");
                                if (kind=="south") c.ok(ground.Mount=="serpent_mount" || !ground.Boss && ground.Role=="assassin","south");
                                if (u.Role=="goblin_arch_shaman_boss") c.eq(ground.Mount,"venomfang_spider","shaman fallback");
                            }
                    }
                });
                T.waitUntilIdle(function()
                {
                    ::Time.scheduleEvent(::TimeUnit.Real,150,function(end){ T.CombatLockEnd = false; done(ts); },null);
                });
            });
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
