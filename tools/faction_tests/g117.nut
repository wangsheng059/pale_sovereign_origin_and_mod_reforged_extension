local mod = ::Hooks.register("z_tmp_cavalry_test_g117", "1.0.0", "Faction combat 117");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu", ">mod_reforged", ">mod_pale_sovereign", ">mod_conquest", ">mod_stronghold"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, C = ::Conquest, H = ::Stronghold;
    T.registerGroup(mod,"g117",{
        Title = "Faction tactical checks", Kind = "world", Scenario = "scenario.pale_sovereign", Seed = "CAVTESTG15", Affixes = true,
        OnWorld = function(world, done)
        {
            T.CombatLockEnd = true;
            local F = S.FH, M = S.Mounts;

            local dummy = clone ::Const.World.Spawn.Troops.BanditThug;
            dummy.Faction <- ::Const.Faction.Enemy;
            dummy.Variant <- 0;
            T.startFlatCombat(world,"FH_Check_117",[dummy],function(ts)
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
                local pb=::BGP.Autopilot.Frontline;
                T.caseRun(1171,"test_1171_server_inputs",function(c)
                {
                    foreach(key,d in A.Registry)
                    {
                        local id=d.Pool=="living"?"warhorse":(d.Pool=="undead" || d.Pool=="acquired"?"bone_warhorse":(d.Pool=="flight"?"pegasus":""));
                        if (id=="") foreach (mid,m in M.Mounts) if (m.Family==d.Pool) { id=mid; break; }
                        local a=mount(id,key), st=M.getState(a), r=st.Record, out={};
                        pb.captureMount(M,a,st,out);
                        pb.captureCharge(M,a,st,out);
                        local pull=M.pullRule(st), fam=st.Family;
                        c.eq(out.pT,pull.Threshold,key+" pull threshold");
                        c.eq(out.pL,pull.Loss,key+" pull loss");
                        c.eq(out.fatM,::Math.max(out.fatB[2],out.fatB[0]-M.floor(out.load*out.fatB[1]).tointeger()),key+" weight slope");
                        c.eq(out.sh,M.shareOf(fam.ID,st.Rider,id,r),key+" share");
                        c.eq(out.jolt,A.jolt(r,fam,true),key+" jolt");
                        c.eq(out.fL,st.Mount.FireLossMult*(1.0+A.sumStat(r,"Fire")*0.01),key+" fire");
                        local mt=pb.serializeMountJson(a,a.getSkills(),a.getCurrentProperties(),null);
                        c.ok(mt.find("\"fatB\":[")!=null && mt.find("\"pL\":"+out.pL)!=null,key+" mount json");
                        if (Fly.isFlyingMount(id))
                        {
                            local fl=pb.serializeFlightJson(a,a.getSkills(),a.getCurrentProperties());
                            c.ok(fl.find("\"wingPct\":"+A.wingPct(r))!=null,key+" wing");
                            c.ok(fl.find("\"angleMod\":"+A.sumStat(r,"Angle"))!=null,key+" angle");
                            c.ok(fl.find("\"fallPct\":"+(100+A.sumStat(r,"Fall")))!=null,key+" fall");
                            c.ok(fl.find("\"hov\":"+Fly.getHoverFatigue(a))!=null,key+" hover");
                            c.ok(fl.find("\"tkoFat\":"+Fly.getTakeOffFatigue(a))!=null,key+" lift");
                            if (key=="pegasus_cloud_step") c.ok(fl.find("\"grm\":0.72")!=null,"landing");
                        }
                        remove(a);
                    }
                });
                T.caseRun(1172,"test_1172_trail_roar",function(c)
                {
                    local a=mount("hellhound","hound_ghost_trail,hound_soul_scorch"), st=M.getState(a);
                    local target=spawn("humans/noble_footman",enemy,3,2),tile=target.getTile();
                    local mid=null;
                    for(local i=0;i<6;++i) if(tile.hasNextTile(i) && tile.getNextTile(i).IsEmpty){mid=tile.getNextTile(i);break;}
                    local ctx={Rider=a,State=st,Tiles=[a.getTile(),mid,a.getTile()],Next=0,Stops=[2],ChargeMode="ground",Target=target};
                    target.setFatigue(0);
                    c.ok(target.isExertingZoneOfControl(),"enemy controls tile");
                    A.arrival(ctx,2);
                    c.eq(target.getFatigue(),3,"trail fatigue");
                    A.arrival(ctx,2);
                    c.eq(target.getFatigue(),3,"one trail pulse");
                    local old=st.Record.Dur;
                    A.impact(ctx,{DamageArmor=1.0,DamageRegular=1.0});
                    c.eq(target.getFatigue(),7,"impact fatigue");
                    A.finishCharge(ctx);
                    c.eq(st.Record.Dur,old-3,"payment");
                    remove(a);
                    a=mount("royal_gryphon","gryphon_king_aura");
                    Fly.landActor(a,"reset",null,0);
                    ctx={Rider=a,State=M.getState(a),Tiles=[mid,a.getTile()],Next=0,Stops=[1],ChargeMode="dive",Target=target};
                    c.ok(M.hostilesAt(a).len()>0,"adjacent enemy");
                    A.arrival(ctx,1);
                    c.ok("TraitRoar" in ctx && ctx.TraitRoar,"roar pulse");
                    remove(a);
                    a=mount("war_boar","boar_tusk_breaker");
                    local off=target.getItems().getItemAtSlot(::Const.ItemSlot.Offhand);
                    if (off!=null) target.getItems().unequip(off);
                    local shield=::new("scripts/items/shields/wooden_shield");
                    target.getItems().equip(shield);
                    local before=shield.getCondition(), hit={DamageArmor=1.0,DamageRegular=1.0};
                    A.impact({Rider=a,Target=target,State=M.getState(a),Ram={Total=50},ChargeMode="ground"},hit);
                    c.eq(shield.getCondition(),before-5,"tusks");
                    c.ok(hit.DamageArmor>1.09,"armor");
                    T.despawnUnit(target);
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
