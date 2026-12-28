local mod = ::Hooks.register("z_tmp_cavalry_test_g91", "1.0.0", "Faction combat 91");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu", ">mod_reforged", ">mod_pale_sovereign", ">mod_conquest", ">mod_stronghold"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, C = ::Conquest, H = ::Stronghold;
    T.registerGroup(mod,"g91",{
        Title = "Faction tactical checks", Kind = "world", Scenario = "scenario.pale_sovereign", Seed = "CAVTESTG15", Affixes = true,
        OnWorld = function(world, done)
        {
            T.CombatLockEnd = true;
            local F = S.FH, M = S.Mounts;

            local dummy = clone ::Const.World.Spawn.Troops.BanditThug;
            dummy.Faction <- ::Const.Faction.Enemy;
            dummy.Variant <- 0;
            T.startFlatCombat(world,"FH_Check_91",[dummy],function(ts)
            {
                local ar = T.prepareFlatArena(14,9), x = ar.X+2, y = ar.Y+2;
                local enemy = ::Const.Faction.Enemy, pc = ::Const.Faction.Player, pets = ::Const.Faction.PlayerAnimals;
                local spawn = @(key,f,dx,dy) T.spawnUnit("scripts/entity/tactical/" + key,f,x+dx,y+dy,false);
                local N=::BGP.Necro, R=M.Raise, necro=S.chief(), count=0;
                if (necro==null) necro=spawn("player",pc,0,4);
                local opp=spawn("humans/noble_footman",enemy,0,0);
                local spell=::new("scripts/skills/actives/raise_undead");
                opp.getSkills().add(spell);
                foreach (kind in ["court","north","south"])
                {
                    local home=F.hubs(kind)[0];
                    foreach (u in home.Roster)
                    {
                        if (!u.Boss) continue;
                        ++count;
                        T.caseRun(910+count,"test_"+(910+count)+"_ban_"+u.Role,function(c)
                        {
                            local t=F.troop(home,u,enemy), a=T.spawnUnit(t.Script,enemy,x+count,y+2,false);
                            ::Tactical.Entities.setupEntity(a,t);
                            local st=M.getState(a),tile=a.getTile(),role=u.Role,species=S.soulSpeciesOfActor(a), label=a.getName();
                            c.ok(a.getFlags().has("PaleNoResurrection") && a.getFlags().has("PaleLegendaryChampion"),"fixed");
                            c.ok(species>=31 && species<=35,"retains living soul mark eligibility");
                            c.ok(!::HumanSlaveCapture.isCapturable(a,necro) && !::AC.Acquire.eligible(necro,a,"bind"),"sealed acquisition");
                            if (st!=null && st.Riding)
                            {
                                local snap=clone st;
                                snap.Destroyed=true; snap.Record=clone st.Record;
                                snap.Record.Dur=0; snap.PendingDismount="destroyed";
                                c.eq(R.isSameHitDoubleDeath(a,snap,true,::Const.FatalityType.None).Reason,"sealed","no joint revival");
                            }
                            a.kill(null,null,::Const.FatalityType.None,true);
                            local corpse=N.getCorpse(tile);
                            c.ok(corpse!=null && !corpse.IsResurrectable && corpse.Type=="" && N.blocksResurrection(corpse),"sealed "+role);
                            c.ok(!spell.onVerifyTarget(opp.getTile(),tile),"enemy necromancer");
                            c.ok(N.getRaisePlan(necro,corpse)==null && N.getRaisePlan(opp,corpse)==null,"no summon plan");
                            c.ok(!R.previewRaise(necro,tile).Valid && !R.previewRaise(necro,tile,true).Valid,"UI");
                            c.ok(!N.isPendingResurrection(corpse) && !N.isValidResurrectCorpse(corpse,true),"forced and outbreak");
                            c.ok(!("PaleMountPairUID" in corpse) && R.getEligiblePair(necro,tile)==null,"no deferred pair");
                            c.ok(S.soulClassOfCorpse(corpse)==null,"no soulbound class");
                            c.ok(::LocalBlackPyramid.usableCorpse(tile)==null,"infection");
                            c.ok(N.raise(necro,tile)==null,"player command denied");
                            c.ok(::Tactical.Entities.onResurrect(corpse,true)==null,"forced call");
                            c.ok(::Tactical.Entities.resurrect(corpse,1)==null,"delayed");
                            c.ok(!tile.IsOccupiedByActor && N.getCorpse(tile)==corpse,"remains unmoved");
                            T.logPair("sealed",{name=role,soul=species});
                        });
                    }
                }
                T.caseRun(918,"test_918_ordinary_champion",function(c)
                {
                    c.eq(count,7,"seven");
                    local a=spawn("humans/noble_footman",enemy,1,4), tile=a.getTile();
                    a.makeMiniboss();
                    a.assignRandomEquipment();
                    a.kill(null,null,::Const.FatalityType.None,true);
                    local corpse=N.getCorpse(tile);
                    c.ok(corpse!=null && !N.blocksResurrection(corpse),"ordinary");
                    c.ok(N.getRaisePlan(necro,corpse)!=null,"raise champion");
                    local raised=N.raise(necro,tile);
                    c.ok(raised!=null && !::MSU.isNull(raised) && raised.isAlive(),"raised");
                    if (raised!=null && !::MSU.isNull(raised)) T.despawnUnit(raised);
                });
                T.waitUntilIdle(function()
                {
                    ::Time.scheduleEvent(::TimeUnit.Real,150,function(end){ T.CombatLockEnd = false; done(ts); },null);
                });
            });
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
