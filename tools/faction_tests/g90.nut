local mod = ::Hooks.register("z_tmp_cavalry_test_g90", "1.0.0", "Faction combat 90");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu", ">mod_reforged", ">mod_pale_sovereign", ">mod_conquest", ">mod_stronghold"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, C = ::Conquest, H = ::Stronghold;
    T.registerGroup(mod,"g90",{
        Title = "Faction tactical checks", Kind = "world", Scenario = "scenario.pale_sovereign", Seed = "CAVTESTG15", Affixes = true,
        OnWorld = function(world, done)
        {
            T.CombatLockEnd = true;
            local F = S.FH, M = S.Mounts;

            local dummy = clone ::Const.World.Spawn.Troops.BanditThug;
            dummy.Faction <- ::Const.Faction.Enemy;
            dummy.Variant <- 0;
            T.startFlatCombat(world,"FH_Check_90",[dummy],function(ts)
            {
                local ar = T.prepareFlatArena(14,9), x = ar.X+2, y = ar.Y+2;
                local enemy = ::Const.Faction.Enemy, pc = ::Const.Faction.Player, pets = ::Const.Faction.PlayerAnimals;
                local spawn = @(key,f,dx,dy) T.spawnUnit("scripts/entity/tactical/" + key,f,x+dx,y+dy,false);
                local N=S.ChampionNames, statuses={}, records={}, names={}, total=0;
                T.caseRun(900,"test_900_real_champions",function(c)
                {
                    foreach (kind in ["north","south","court","holy"])
                    {
                        local h=F.hubs(kind)[0], count=0, named=0;
                        foreach (u in h.Roster)
                        {
                            if (!u.Champion && !u.Boss) continue;
                            local t=F.troop(h,u,enemy), a=T.spawnUnit(t.Script,enemy,x+3,y+2,false);
                            ::Tactical.Entities.setupEntity(a,t);
                            local name=a.getNameOnly();
                            if (u.Boss)
                            {
                                local expected=u.Role in F.BossData?F.BossData[u.Role].Name:"";
                                c.ok(name!="" && (!expected.len() || name==expected) && !a.getFlags().has("PaleChampionName"),"boss "+u.Role);
                                ++count;
                            }
                            else
                            {
                                c.ok(N.valid(name,a.getType()),"personal "+u.Role+" "+name);
                                c.ok(a.m.IsMiniboss || a.getSkills().hasSkill("racial.champion"),"elite "+kind+" "+u.Role);
                                c.ok(!(name in names),"unique in formation");
                                c.ok(a.m.IsGeneratingKillName==false,"personal kill log");
                                c.eq(name,t.Name,"battle and world "+u.Role);
                                c.eq(name,F.troop(h,u,enemy).Name,"reentry "+u.Role);
                                names[name] <- true;
                                records[u.UID] <- name;
                                ++named;
                                T.logPair("name_fixed",{role=u.Role,source=kind,name=name});
                            }
                            T.despawnUnit(a);
                        }
                        c.eq(count,kind=="north"||kind=="south"?2:3,"fixed "+kind);
                        c.eq(named,kind=="north"||kind=="south"?4:kind=="court"?2:6,"champions "+kind);
                        total+=named;
                    }
                });
                T.caseRun(901,"test_901_same_species",function(c)
                {
                    local cases=[["court","sapper","goblin"],["south","eagle","south"],["holy","hunter_champ","witchhunter"],["north","gryphon","north"],["court","spider","spider"]];
                    foreach (entry in cases)
                    {
                        local h=F.hubs(entry[0])[0], ref={};
                        foreach (i in [0,1,2])
                        {
                            local u=F.unit(h,entry[1],"",true), t=F.troop(h,u,enemy);
                            local a=T.spawnUnit(t.Script,enemy,x+3,y+3,false);
                            ::Tactical.Entities.setupEntity(a,t);
                            local name=a.getNameOnly(),pool=N.Pools[entry[2]], first=false;
                            foreach (prefix in pool.Given) if (name.find(prefix)==0) first=true;
                            c.ok(first && a.m.IsMiniboss,"culture "+name+" "+entry[1]);
                            c.ok(!(name in ref),"siblings "+name);
                            c.eq(u.ChampionName,name,"stable");
                            ref[name] <- true;
                            T.logPair("name_race",{type=entry[1],name=name});
                            T.despawnUnit(a);
                        }
                    }
                    foreach (row in [["enemies/orc_wyvern_rider","orc"],["enemies/goblin_bat_rider","goblin"],["enemies/wild_gryphon","gryphon"],["enemies/vampiric_bat","bat"],["enemies/wild_eagle","bird"]])
                    {
                        local a=spawn(row[0],enemy,3,3), ordinary=a.getNameOnly();
                        c.ok(a.makeMiniboss(),"promote "+row[0]);
                        local personal=a.getNameOnly();
                        c.ok(N.valid(personal,a.getType()) && personal!=ordinary,"wild "+personal);
                        c.ok(a.getFlags().has("PaleChampionName"),"flag "+row[0]);
                        c.eq(N.culture(row[0]),row[1],"script");
                        T.logPair("name_air",{type=row[1],name=personal});
                        T.despawnUnit(a);
                    }
                });
                T.caseRun(902,"test_902_native",function(c)
                {
                    foreach (v in [0,1,2])
                    {
                        local t=clone ::Const.World.Spawn.Troops.PaleCrusaderWitchHunterChamp;
                        t.Variant <- v;
                        t.Faction <- enemy;
                        t.Name <- v==1?"猎巫人冠军":v==2?"安德烈·黑矢":"";
                        local a=T.spawnUnit(t.Script,enemy,x+3,y+3,false);
                        ::Tactical.Entities.setupEntity(a,t);
                        local n=a.getNameOnly();
                        c.ok(N.valid(n,a.getType()),"no generic label "+n);
                        c.eq(t.Name,n,"same world name");
                        if (v==2) c.eq(n,"安德烈·黑矢","original unique");
                        T.despawnUnit(a);
                    }
                    c.eq(total,16,"sixteen named guards");
                    foreach(k,pool in N.Pools) c.ok(pool.Given.len()*pool.Byname.len()>=100,"variety "+k);
                    c.eq(N.culture("black_pyramid_mummy"),"mummy","ancient southern");
                    c.eq(N.culture("rf_draugr_hero"),"barbarian","old north");
                    c.eq(N.culture("rf_skeleton_centurion"),"ancient","imperial");
                    c.eq(N.culture("rf_orc_warlord"),"orc","orc");
                    c.eq(N.culture("noble_gryphon_knight"),"north","rider");
                });
                T.waitUntilIdle(function()
                {
                    ::Time.scheduleEvent(::TimeUnit.Real,150,function(end){ T.CombatLockEnd = false; done(ts); },null);
                });
            });
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
