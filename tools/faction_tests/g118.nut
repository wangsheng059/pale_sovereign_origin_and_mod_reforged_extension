local mod = ::Hooks.register("z_tmp_cavalry_test_g118", "1.0.0", "Faction combat 118");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu", ">mod_reforged", ">mod_pale_sovereign", ">mod_conquest", ">mod_stronghold"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, C = ::Conquest, H = ::Stronghold;
    T.registerGroup(mod,"g118",{
        Title = "Faction tactical checks", Kind = "world", Scenario = "scenario.pale_sovereign", Seed = "CAVTESTG15", Affixes = true,
        OnWorld = function(world, done)
        {
            T.CombatLockEnd = true;
            local F = S.FH, M = S.Mounts;

            local dummy = clone ::Const.World.Spawn.Troops.BanditThug;
            dummy.Faction <- ::Const.Faction.Enemy;
            dummy.Variant <- 0;
            T.startFlatCombat(world,"FH_Check_118",[dummy],function(ts)
            {
                local ar = T.prepareFlatArena(14,9), x = ar.X+2, y = ar.Y+2;
                local enemy = ::Const.Faction.Enemy, pc = ::Const.Faction.Player, pets = ::Const.Faction.PlayerAnimals;
                local spawn = @(key,f,dx,dy) T.spawnUnit("scripts/entity/tactical/" + key,f,x+dx,y+dy,false);
                local n=0;
                foreach (kind in ["court","north","south","holy"])
                {
                    local h=F.hubs(kind)[0];
                    foreach(u in h.Roster)
                    {
                        if(!u.Boss) continue;
                        ++n;
                        T.caseRun(11800+n,"test_"+(11800+n)+"_bloodline",function(c){
                            local t=F.troop(h,u,enemy), d=t.FH_Profile;
                            local a=T.spawnUnit(t.Script,enemy,x+2,y+2,false);
                            ::Tactical.Entities.setupEntity(a,t);
                            local st=M.getState(a), ride=M.isMounted(a);
                            c.eq(ride,d.Mount!="","matches "+d.Role);
                            if (ride)
                            {
                                local r=st.Record, key=r.Mount, champion=r.Champ, max=r.DurMax;
                                local curr=a.getCurrentProperties(), before=[curr.MeleeSkill,curr.MeleeDefense,curr.RangedDefense,curr.Bravery];
                                local cap=st.MountFatMax, recovery=st.MountFatRec;
                                local info={},rac=a.getSkills().getSkillByID(M.RacialID);
                                ::BGP.Autopilot.Frontline.captureMount(M,a,st,info);
                                local tagged=0;
                                foreach(row in rac.getTooltip()) if ("text" in row && row.text.find("冠军血统")!=null) ++tagged;
                                r.Champ=false;
                                a.getSkills().update();
                                local p=a.getCurrentProperties();
                                local delta=[before[0]-p.MeleeSkill,before[1]-p.MeleeDefense,before[2]-p.RangedDefense,before[3]-p.Bravery];
                                local extra=cap-st.MountFatMax, recBonus=recovery-st.MountFatRec;
                                r.Champ=champion;
                                a.getSkills().update();
                                T.logPair("boss_bloodline",{role=d.Role,mount=key,star=champion?1:0,dur=max,cap=cap,delta=extra,rec=recBonus,melee=delta[0],md=delta[1],rd=delta[2],resolve=delta[3],tag=tagged});
                                {
                                    c.ok(r.Champ && u.Bloodline,"bloodline");
                                    c.eq(max,M.getMaxDurability(r,M.hasPerk(a,"Hooves")),"correct durability");
                                    c.eq(extra,20,"stamina");
                                    c.eq(recBonus,2,"recovery");
                                    foreach(i,v in [5,3,3,5]) { c.eq(delta[i],v,"benefit "+i); c.eq(info.mountBlood[i],v,"ai "+i); }
                                    c.eq(tagged,1,"single label");
                                    F.approveActor(a,d);
                                    c.eq(M.getState(a).Record.UID,r.UID,"stable");
                                    c.eq(a.getCurrentProperties().MeleeSkill,before[0],"exactly once");
                                }
                            }
                            T.despawnUnit(a);
                        });
                    }
                }
                T.caseRun(11820,"test_11820_all",function(c){ c.eq(n,10,"fixed field and foot roster"); });
                T.waitUntilIdle(function()
                {
                    ::Time.scheduleEvent(::TimeUnit.Real,150,function(end){ T.CombatLockEnd = false; done(ts); },null);
                });
            });
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
