local mod = ::Hooks.register("z_tmp_cavalry_test_g119", "1.0.0", "Faction combat 119");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu", ">mod_reforged", ">mod_pale_sovereign", ">mod_conquest", ">mod_stronghold"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, C = ::Conquest, H = ::Stronghold;
    T.registerGroup(mod,"g119",{
        Title = "Faction tactical checks", Kind = "world", Scenario = "scenario.pale_sovereign", Seed = "CAVTESTG15", Affixes = true,
        OnWorld = function(world, done)
        {
            T.CombatLockEnd = true;
            local F = S.FH, M = S.Mounts;

            local dummy = clone ::Const.World.Spawn.Troops.BanditThug;
            dummy.Faction <- ::Const.Faction.Enemy;
            dummy.Variant <- 0;
            T.startFlatCombat(world,"FH_Check_119",[dummy],function(ts)
            {
                local ar = T.prepareFlatArena(14,9), x = ar.X+2, y = ar.Y+2;
                local enemy = ::Const.Faction.Enemy, pc = ::Const.Faction.Player, pets = ::Const.Faction.PlayerAnimals;
                local spawn = @(key,f,dx,dy) T.spawnUnit("scripts/entity/tactical/" + key,f,x+dx,y+dy,false);
                local E=M.Enemies,seed=::World.Assets.getSeedString(), h=F.hubs("north")[0];
                T.caseRun(1191,"test_1191_champion_fraction",function(c)
                {
                    local n=0, m=0, ordinary=0, leaders=0;
                    for (local i=0;i<16000;++i)
                    {
                        if (E.rollBloodline(false,true,"warhorse")) ++n;
                        if (E.namedBloodline(seed,500+i/9,"伯爵·"+i,"knight",i%13+1)) ++m;
                        if (E.rollBloodline(false,false,"warhorse")) ++ordinary;
                        if (E.rollBloodline(true,false,"warhorse")) ++leaders;
                    }
                    T.logPair("lineage",{total=16000,roster=n,native=m,ordinary=ordinary,boss=leaders});
                    c.ok(n>=3740 && n<=4260,"roster 25%");
                    c.ok(m>=3740 && m<=4260,"native 25%");
                    c.eq(ordinary,0,"ordinary");
                    c.eq(leaders,16000,"fixed");
                    c.ok(!E.rollBloodline(true,true,"") && !E.rollBloodline(true,true,"wild_giant_spider"),"no fake mounts");
                });
                T.caseRun(1192,"test_1192_profiles",function(c)
                {
                    foreach(row in [["north","noble_citadel_marshal_boss","royal_gryphon","knight_warhorse"],
                        ["court","goblin_arch_shaman_boss","sky_hunter_bat","venomfang_spider"],
                        ["holy","grandmaster","sanctum_gryphon","unicorn"],["south","southern_vizier_general_boss","serpent_mount","war_camel"]])
                    {
                        local home=F.hubs(row[0])[0], u=F.unit(home,row[1],row[2]);
                        if (row[0]=="south") home.Balance.CamelSerpentPool=0;
                        local t=F.troop(home,u,enemy), d=F.resolveUnit(home,u,false,true);
                        t.FH_Profile=d;
                        local a=T.spawnUnit(t.Script,enemy,x,y,false);
                        ::Tactical.Entities.setupEntity(a,t);
                        local st=M.getState(a);
                        c.eq(d.Mount,row[3],"fallback "+row[0]);
                        c.ok(d.Bloodline && st!=null && st.Riding && st.Record.Mount==d.Mount && st.Record.Champ,"bloodline "+row[0]);
                        T.despawnUnit(a);
                    }
                    foreach(row in [["scout","pegasus"],["knight","knight_warhorse"]])
                    foreach (champion in [false,true])
                    foreach (lineage in [false,true])
                    {
                        local u=F.unit(h,row[0],row[1],champion);
                        u.Bloodline=champion && lineage;
                        local price=F.priceUnit(h,row[0],row[1],champion,u.Bloodline);
                        local normal=F.priceUnit(h,row[0],row[1],champion,false);
                        c.eq(price.PaidAmount,u.Bloodline?(3*normal.PaidAmount+1)/2:normal.PaidAmount,"lineage cost");
                        for (local j=0;j<2;++j)
                        {
                            local t=F.troop(h,u,enemy), a=T.spawnUnit(t.Script,enemy,x+1,y+1,false);
                            ::Tactical.Entities.setupEntity(a,t);
                            local st=M.getState(a);
                            c.ok(st!=null && st.Record.Champ==u.Bloodline,"allocation stable "+row[0]);
                            c.eq(t.FH_Profile.Bloodline,u.Bloodline,"troop quote");
                            E.syncBloodline(a);
                            c.eq(st.Record.Champ,u.Bloodline,"idempotent");
                            T.despawnUnit(a);
                        }
                    }
                });
                T.caseRun(1193,"test_1193_native_late_miniboss",function(c)
                {
                    foreach (id in ["goblin_bat_rider","goblin_sky_hunter","noble_pegasus_scout","noble_pegasus_knight","noble_gryphon_knight","orc_sky_raider","orc_wyvern_rider"])
                    {
                        local script="scripts/entity/tactical/enemies/"+id;
                        foreach(star in [true,false])
                        {
                            local a=T.spawnUnit(script,enemy,x+1,y+1,false);
                            a.attachFlightMountIfNeeded();
                            local t=clone ::Const.World.Spawn.Troops.BanditThug;
                            t.Faction <- enemy; t.Script <- script; t.Variant <- 1; t.PaleMountLineage <- star;
                            ::Tactical.Entities.setupEntity(a,t);
                            local st=M.getState(a);
                            c.ok(st!=null && st.Record.Champ==star,"native "+id+" "+star);
                            if (st!=null)
                            {
                                c.eq(st.Record.DurMax,M.getMaxDurability(st.Record,M.hasPerk(a,"Hooves")),"durability "+id);
                                c.eq(st.Record.Dur,st.Record.DurMax,"full "+id);
                            }
                            T.despawnUnit(a);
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
