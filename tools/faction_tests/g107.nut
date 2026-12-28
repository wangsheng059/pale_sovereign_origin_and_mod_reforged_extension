local mod = ::Hooks.register("z_tmp_cavalry_test_g107", "1.0.0", "Faction combat 107");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu", ">mod_reforged", ">mod_pale_sovereign", ">mod_conquest", ">mod_stronghold"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, C = ::Conquest, H = ::Stronghold;
    T.registerGroup(mod,"g107",{
        Title = "Faction tactical checks", Kind = "world", Scenario = "scenario.pale_sovereign", Seed = "CAVTESTG15", Affixes = true,
        OnWorld = function(world, done)
        {
            T.CombatLockEnd = true;
            local F = S.FH, M = S.Mounts;

            local dummy = clone ::Const.World.Spawn.Troops.BanditThug;
            dummy.Faction <- ::Const.Faction.Enemy;
            dummy.Variant <- 0;
            T.startFlatCombat(world,"FH_Check_107",[dummy],function(ts)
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
                T.caseRun(1071,"test_1071_web_venom",function(c)
                {
                    local a=mount("spider","spider_sticky_silk"), target=spawn("enemies/direwolf",enemy,3,2);
                    local web=a.getSkills().getSkillByID("actives.pale_mount_web");
                    T.ensureVisible(a,target.getTile());
                    c.ok(web!=null && web.onUse(a,target.getTile()),"cast on wolf");
                    c.eq(M.getState(a).MountFat,13,"sticky toll");
                    local bf=target.getSkills().getSkillByID("actives.break_free");
                    target.getSkills().update();
                    c.ok(bf!=null && bf.getFatigueCost()==20,"break free "+(bf==null?-1:bf.getFatigueCost()));
                    T.despawnUnit(target);
                    remove(a);
                    a=mount("necroserpent","serpent_full_gland");
                    target=spawn("humans/noble_footman",enemy,3,2);
                    T.equipLoadout(target,null,null,null,null);
                    target.getSkills().update();
                    local init=target.getCurrentProperties().Initiative;
                    local bite=a.getSkills().getSkillByID(M.Content.SerpentBiteID);
                    c.ok(bite!=null,"fang");
                    bite.onTargetHit(bite,target,::Const.BodyPart.Body,1,0);
                    local venom=target.getSkills().getSkillByID("effects.pale_mount_serpent_venom_status");
                    target.getSkills().update();
                    c.ok(venom!=null && venom.m.StrongVenom,"potent");
                    c.eq(init-target.getCurrentProperties().Initiative,19,"venom initiative");
                    local hp=target.getHitpoints();
                    venom.applyVenom();
                    c.eq(hp-target.getHitpoints(),12,"venom regular");
                    venom.applyVenom();
                    c.eq(hp-target.getHitpoints(),12,"once per round");
                    T.despawnUnit(target);
                    remove(a);
                });
                T.caseRun(1072,"test_1072_mount_skill_costs",function(c)
                {
                    foreach (row in [["bone_dragon","wyvern_boiler_gland","actives.pale_mount_bone_dragon_breath",17],
                        ["wyvern_tamed","wyvern_boiler_gland","actives.pale_mount_wyvern_spit",11],
                        ["spider","spider_dry_gland","actives.pale_mount_web",19]])
                    {
                        local a=mount(row[0],row[1]);
                        local skill=a.getSkills().getSkillByID(row[2]);
                        c.ok(skill!=null,row[2]);
                        if (skill!=null) c.eq(skill.getMountFatigueCost(),row[3],row[1]+" cost");
                        remove(a);
                    }
                    local dog=mount("hellhound","hound_soul_scorch"), st=M.getState(dog), dur=st.Record.Dur;
                    local target=spawn("humans/noble_footman",enemy,3,2);
                    local charge={Rider=dog,State=st,Target=target};
                    target.setFatigue(0);
                    A.impact(charge,M.makeHit(14,0.2));
                    c.eq(target.getFatigue(),4,"scorch");
                    A.finishCharge(charge);
                    c.eq(st.Record.Dur,dur-3,"self wear");
                    remove(dog);
                    T.despawnUnit(target);
                });
                T.caseRun(1073,"test_1073_aura",function(c)
                {
                    local t=spawn("humans/noble_footman",enemy,3,2);
                    t.getSkills().update();
                    local old=t.getCurrentProperties().Bravery;
                    local a=mount("bone_warhorse","undead_miasma");
                    c.eq(t.getCurrentProperties().Bravery,old-2,"adjacency");
                    t.getSkills().update();
                    c.eq(t.getCurrentProperties().Bravery,old-2,"no stack");
                    M.detach(a);
                    c.eq(t.getCurrentProperties().Bravery,old,"recovered");
                    T.despawnUnit(a);
                    T.despawnUnit(t);
                    local w=mount("dire_mount_wolf","wolf_pack_bond");
                    c.ok(!A.withPack(w),"single");
                    local friend=mount("hellhound","",3,2);
                    c.ok(A.withPack(w),"with hound");
                    remove(friend);
                    remove(w);
                });
                T.caseRun(1074,"test_1074_losses",function(c)
                {
                    local h=clone ::Const.Tactical.HitInfo;
                    h.DamageType=::Const.Damage.DamageType.Cutting;
                    foreach(row in [["boar_thick_hide",92],["serpent_old_scales",94],["wyvern_old_scales",95],["boar_tusk_breaker",92],["horse_spear_shy",108]])
                    {
                        local v=A.damageMult({Traits=row[0]},true,false,h,"brace");
                        c.eq(::Math.round(100*v),row[1],row[0]);
                    }
                    local a=mount("spider","spider_dry_shell");
                    local r=A.active(a), dur=r.Dur;
                    local fire=M.makeHit(20,1.0);
                    fire.PaleMountPhysical=false;
                    fire.DamageType=::Const.Damage.DamageType.Burning;
                    a.onDamageReceived(a,null,fire);
                    c.ok(dur-r.Dur>=8,"fire weak actual "+(dur-r.Dur));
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
