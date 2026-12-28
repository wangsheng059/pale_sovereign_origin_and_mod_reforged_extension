local mod = ::Hooks.register("z_tmp_cavalry_test_g24", "1.0.0", "Faction combat 24");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu", ">mod_reforged", ">mod_pale_sovereign", ">mod_conquest", ">mod_stronghold"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, C = ::Conquest, H = ::Stronghold;
    T.registerGroup(mod,"g24",{
        Title = "Faction tactical checks", Kind = "world", Scenario = "scenario.pale_sovereign", Seed = "CAVTESTG15", Affixes = false,
        OnWorld = function(world, done)
        {
            T.CombatLockEnd = true;
            local F = S.FH, M = S.Mounts;

            local dummy = clone ::Const.World.Spawn.Troops.BanditThug;
            dummy.Faction <- ::Const.Faction.Enemy;
            dummy.Variant <- 0;
            T.startFlatCombat(world,"FH_Check_24",[dummy],function(ts)
            {
                local ar = T.prepareFlatArena(14,9), x = ar.X+2, y = ar.Y+2;
                local enemy = ::Const.Faction.Enemy, pc = ::Const.Faction.Player, pets = ::Const.Faction.PlayerAnimals;
                local spawn = @(key,f,dx,dy) T.spawnUnit("scripts/entity/tactical/" + key,f,x+dx,y+dy,false);
                local owners = {}, bosses = {}, cIDs = ["court","north","south"], n=240;
                foreach (kind in cIDs)
                {
                    local h = F.hubs(kind)[0];
                    foreach (u in h.Roster)
                    {
                        if (!u.Boss) continue;
                        local who = u.Role;
                        T.caseRun(++n,"test_"+n+"_"+who,function(c)
                        {
                            local t = F.troop(h,u,enemy);
                            local a = T.spawnUnit(t.Script,enemy,x+n-241,y,false);
                            ::Tactical.Entities.setupEntity(a,t);
                            local kit = F.Kits[who], d = F.BossData[who], p = a.getBaseProperties();
                            c.eq(a.m.PaleApprovedMountID,t.FH_Profile.Mount,"mounted "+who);
                            local st = M.getState(a);
                            c.ok(st != null && st.Riding && st.Record.Champ,"fixed boss bloodline");
                            if (st != null) c.eq(st.Record.Armor,t.FH_Profile.Armor,"barding");
                            c.ok(a.m.IsMiniboss && a.getFlags().get("PaleLegendaryChampion") && !a.makeMiniboss(),"boss");
                            c.ok(!a.getSkills().hasSkill("racial.champion"),"no second champion");
                            local slots = ::Const.ItemSlot;
                            foreach (j,slot in [slots.Head,slots.Body])
                            {
                                local it=a.getItems().getItemAtSlot(slot);
                                c.ok(it != null && F.isCopy(it),"locked "+j);
                                if (it != null)
                                {
                                    c.ok(!::BBFusion.IsEligible(it),"protected stats");
                                    c.eq(it.getConditionMax(),kit.Values[2*j],"condition");
                                    c.eq(it.getStaminaModifier(),-kit.Values[2*j+1],"weight");
                                }
                            }
                            foreach (j,prop in ["Hitpoints","Stamina","Bravery","Initiative","MeleeSkill","RangedSkill","MeleeDefense","RangedDefense","ActionPoints"])
                                c.eq(p[prop],d.Stats[j],prop);
                            c.eq(S.soulSpeciesOfActor(a),[31,32,31,33,34,35,35][kit.Face],"soul");
                            local main=a.getItems().getItemAtSlot(slots.Mainhand);
                            c.ok(main!=null && F.isCopy(main) && !main.isDroppedAsLoot(),"not loot");
                            if (kit.Face==0 || kit.Face==2 || kit.Face==6)
                                c.ok(a.getItems().getItemAtSlot(slots.Offhand)==null,"offhand");
                            if (kit.Face==0 || kit.Face==3)
                            {
                                c.ok(F.switchBossWeapon(a,true),"switch");
                                c.ok((a.getItems().getItemAtSlot(slots.Offhand)==null)==(kit.Face==3),"hands");
                                c.ok(F.switchBossWeapon(a,false),"restore");
                            }
                            owners[who] <- h.UID;
                            bosses[who] <- a;
                        });
                    }
                }
                T.caseRun(248,"test_248_sapper_eagle",function(c)
                {
                    foreach (row in [["court","sapper",""],["south","eagle","golden_eagle"]])
                    {
                        local h=F.hubs(row[0])[0], u=F.unit(h,row[1],row[2]), t=F.troop(h,u,enemy);
                        local a = T.spawnUnit(t.Script,enemy,x+1,y+3,false);
                        ::Tactical.Entities.setupEntity(a,t);
                        c.eq(a.m.PaleApprovedMountID,row[2],"approved");
                        T.despawnUnit(a);
                    }
                });
                T.caseRun(249,"test_249_magic",function(c)
                {
                    local h=F.getHub("court"), a=bosses.goblin_arch_shaman_boss, king=bosses.goblin_king_boss, old=h.Balance.BatBrood;
                    local b=F.battleSession("magic",h,"location",enemy);
                    F.Active=b;
                    F.lockBats(h,b);
                    c.ok(F.canInvoke(a,"bat_tide"),"available");
                    c.ok(F.invoke(king,"court_mist",king.getTile()),"mist");
                    c.ok(king.getSkills().hasSkill("effects.pale_mist_aura"),"aura");
                    c.ok(F.invoke(a,"bat_tide",a.getTile()),"summon");
                    c.eq(b.BatUsed,2,"two");
                    foreach (r in b.BatActors)
                    {
                        local v=r.get();
                        c.ok(v.getActionPoints()==0 && S.Flight.isAirborne(v) && S.soulSpeciesOfActor(v)==0,"temp bat");
                        T.despawnUnit(v);
                    }
                    F.closeBats(b);
                    c.eq(h.Balance.BatBrood,old-8,"pay actual");
                    c.ok(F.reconcile(h),"cost accounted");
                    F.Active=null;
                });
                F.Active=null;
                foreach (a in bosses) T.despawnUnit(a);
                T.waitUntilIdle(function()
                {
                    ::Time.scheduleEvent(::TimeUnit.Real,150,function(end){ T.CombatLockEnd = false; done(ts); },null);
                });
            });
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
