local mod = ::Hooks.register("z_tmp_cavalry_test_g106", "1.0.0", "Faction combat 106");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu", ">mod_reforged", ">mod_pale_sovereign", ">mod_conquest", ">mod_stronghold"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, C = ::Conquest, H = ::Stronghold;
    T.registerGroup(mod,"g106",{
        Title = "Faction tactical checks", Kind = "world", Scenario = "scenario.pale_sovereign", Seed = "CAVTESTG15", Affixes = true,
        OnWorld = function(world, done)
        {
            T.CombatLockEnd = true;
            local F = S.FH, M = S.Mounts;

            local dummy = clone ::Const.World.Spawn.Troops.BanditThug;
            dummy.Faction <- ::Const.Faction.Enemy;
            dummy.Variant <- 0;
            T.startFlatCombat(world,"FH_Check_106",[dummy],function(ts)
            {
                local ar = T.prepareFlatArena(14,9), x = ar.X+2, y = ar.Y+2;
                local enemy = ::Const.Faction.Enemy, pc = ::Const.Faction.Player, pets = ::Const.Faction.PlayerAnimals;
                local spawn = @(key,f,dx,dy) T.spawnUnit("scripts/entity/tactical/" + key,f,x+dx,y+dy,false);
                local A=M.Traits,Fly=S.Flight;
                local function mount(id,keys,dx=2,dy=2,faction=null,armor="")
                {
                    local a=spawn("humans/noble_footman",faction==null?pc:faction,dx,dy);
                    T.equipLoadout(a,"scripts/items/weapons/arming_sword",null,null,null);
                    T.setExactArmorWeight(a,0);
                    local r=M.newRecord(id,{Traits=keys,Source="test"});
                    if (armor!="") M.putArmor(r,M.newArmorRecord(armor));
                    local st=M.attach(a,r);
                    if (Fly.isFlyingMount(id))
                    {
                        Fly.grantFlightSkills(a);
                        Fly.ensureState(a);
                        Fly.enterAirborne(a,{Instant=true,IsTakeOff=false,CooldownTurns=0,Reason="battle_start"});
                    }
                    a.getSkills().update();
                    return a;
                }
                local function remove(a)
                {
                    M.detach(a);
                    T.despawnUnit(a);
                }
                T.caseRun(1061,"test_1061_record_skill_stats",function(c)
                {
                    local count=0;
                    foreach (key,d in A.Registry)
                    {
                        local id=d.Pool=="living"?"warhorse":(d.Pool=="undead" || d.Pool=="acquired"?"bone_warhorse":(d.Pool=="flight"?"pegasus":""));
                        if (id=="") foreach (mid,m in M.Mounts) if (m.Family==d.Pool) { id=mid; break; }
                        local a=mount(id,key), st=M.getState(a), rec=st.Record, def=M.Mounts[id], top=M.getMaxDurability(rec);
                        c.eq(rec.Traits,key,key+" eligible on "+id);
                        c.eq(st.Record.DurMax,top,key+" durability");
                        c.ok(M.riderLine(a).find(A.name(rec,key))!=null,key+" line");
                        local check=function(rows)
                        {
                            foreach(row in rows) if ("text" in row && row.text!=null && row.text.find(A.name(rec,key))!=null) return true;
                            return false;
                        };
                        c.ok(check(M.recordTooltip(rec)),key+" shared tooltip");
                        c.ok(check(M.makeMountItem(M.cloneRecord(rec)).getTooltip()),key+" item tooltip");
                        c.ok(check(a.getSkills().getSkillByID(M.RacialID).getTooltip()),key+" riding tooltip");
                        if (def.Family in A.Flying)
                        {
                            c.ok(Fly.isAirborne(a),key+" airborne");
                            c.eq(Fly.getWingInjuryThreshold(a),top*(key=="fly_broad_wings"?30:key=="fly_brittle_wings"?40:35)/100,key+" cutoff");
                        }
                        if (d.Pool=="acquired" || d.Pool=="living" || d.Pool=="undead")
                            c.eq(M.getEntityMass(a)-M.getEntityMass(a,null,true),M.sizeMass(Fly.getMountSizeValue(id))+A.sumStat(rec,"Mass"),key+" mass");
                        remove(a);
                        ++count;
                    }
                    c.eq(count,75,"all exercised");
                });
                T.caseRun(1062,"test_1062_movement_and_charge",function(c)
                {
                    local a=mount("warhorse","horse_draft_blood,living_longwind"),st=M.getState(a), r=st.Record;
                    c.eq(M.calcMountFatigueMax(r.Mount,"",100,false,false,r)-M.calcMountFatigueMax(r.Mount,"",100),11,"100 load");
                    c.eq(st.MountFatRec,M.calcMountFatigueRec(r.Mount)+1,"wind recovery");
                    local total=0;
                    for(local n=0;n<10;++n)
                    {
                        local f={};
                        total+=A.step(a,st,a.getTile(),5,f);
                        st.StepRemainder <- f.Next;
                    }
                    c.eq(total,46,"fractional costs");
                    local baseCost=M.chargeCost(st,a);
                    r.Traits="horse_hot_charge,living_fiery";
                    st.Turn.Moved=true;
                    c.eq(M.getShotJolt(st),-28,"fiery horse moving");
                    c.eq(M.pullRule(st).Threshold,58,"fiery vulnerability");
                    local input=M.ramInput(a,st,4,false,false), raw=M.ram(input);
                    input.TraitRecord=null;
                    c.eq(raw.Total,M.ram(input).Total*115/100,"charge bonuses");
                    r.Traits="living_old_wound";
                    c.eq(M.chargeCost(st,a).MountFatigue,baseCost.MountFatigue+2,"wound");
                    remove(a);
                    a=mount("camel","camel_steady_gait");
                    st=M.getState(a);
                    c.eq(M.pullRule(st).Loss,8,"camel pull");
                    c.eq(M.getShotJolt(st),-8,"camel jolt");
                    remove(a);
                    a=mount("dire_mount_wolf","wolf_rabid_fangs");
                    st=M.getState(a);
                    c.eq(M.shareOf("wolf","normal",st.Record.Mount,st.Record),st.Family.Share+3,"split");
                    remove(a);
                });
                T.caseRun(1063,"test_1063_flight",function(c)
                {
                    local a=mount("cave_bat","bat_silent_wings,fly_broad_wings"),st=M.getState(a);
                    c.eq(Fly.getHoverFatigue(a,null,null,false,true),Fly.getBaseHoverWeight(a)-5,"night bat");
                    st.Record.Traits="fly_brittle_wings";
                    c.eq(Fly.calcFullFallDamage(a),(24+2*Fly.getBaseHoverWeight(a))*112/100,"brittle");
                    remove(a);
                    a=mount("pegasus","pegasus_cloud_step,fly_tailwind");
                    st=M.getState(a);
                    c.eq(Fly.getTakeOffFatigue(a),6+M.floor(M.getLoadWeight(a)*0.10).tointeger(),"takeoff");
                    local input=M.ramInput(a,st,3,false,false);
                    input.ChargeMode="ground";
                    local hit=M.ram(input);
                    c.eq(hit.BaseImpact,(hit.Distance+hit.Tier+hit.Weight+hit.Speed)*72/100,"cloud step");
                    remove(a);
                });
                T.waitUntilIdle(function()
                {
                    ::Time.scheduleEvent(::TimeUnit.Real,150,function(end){ T.CombatLockEnd = false; done(ts); },null);
                });
            });
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
