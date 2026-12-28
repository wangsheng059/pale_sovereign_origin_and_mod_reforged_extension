local mod = ::Hooks.register("z_tmp_cavalry_test_g122", "1.0.0", "Faction combat 122");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu", ">mod_reforged", ">mod_pale_sovereign", ">mod_conquest", ">mod_stronghold"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, C = ::Conquest, H = ::Stronghold;
    T.registerGroup(mod,"g122",{
        Title = "Faction tactical checks", Kind = "world", Scenario = "scenario.pale_sovereign", Seed = "CAVTESTG15", Affixes = true,
        OnWorld = function(world, done)
        {
            T.CombatLockEnd = true;
            local F = S.FH, M = S.Mounts;

            local dummy = clone ::Const.World.Spawn.Troops.BanditThug;
            dummy.Faction <- ::Const.Faction.Enemy;
            dummy.Variant <- 0;
            T.startFlatCombat(world,"FH_Check_122",[dummy],function(ts)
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
                local function add(a,key)
                {
                    local path="scripts/skills/traits/pale_"+(key.find("ghost_")==0?"":"undead_")+key+"_trait";
                    local sk=::new(path);
                    a.getSkills().add(sk);
                    a.getSkills().update();
                    return sk;
                }
                local function plain(dx,dy,faction=null)
                {
                    local a=spawn("humans/noble_footman",faction==null?pc:faction,dx,dy);
                    T.equipLoadout(a,"scripts/items/weapons/arming_sword",null,null,null);
                    T.setExactArmorWeight(a,0);
                    return a;
                }
                local function strike(a,ranged=false)
                {
                    local skills=a.getSkills().getSkillsByFunction(@(k) k.isActive() && k.isAttack() && k.isRanged()==ranged && k.getItem()!=null);
                    if (skills.len()==0) throw "No armed attack";
                    return skills[0];
                }
                local function verifyDamage(c,sk,a,t,skill,expect,reason)
                {
                    local p=clone a.getCurrentProperties(),before=p.DamageTotalMult;
                    sk.onAnySkillUsed(skill,t,p);
                    c.approx(p.DamageTotalMult,before*expect,0.001,reason);
                    return p;
                }
                T.caseRun(1221,"test_1221_intercept",function(c)
                {
                    local a=plain(1,1), t=mount("royal_gryphon","",2,1,enemy), sks=a.getSkills();
                    T.equipLoadout(a,"scripts/items/weapons/billhook",null,null,null);
                    local before=a.getCurrentProperties().MeleeSkill, atk=strike(a), edge=strike(t);
                    local pole=add(a,"skel_pole_hand");
                    c.eq(a.getCurrentProperties().MeleeSkill,before+2,"polearm");
                    verifyDamage(c,pole,a,t,atk,1.05,"pole vs rider");
                    local anti=add(a,"sb_legion_anti_cav");
                    verifyDamage(c,anti,a,t,atk,1.06,"legion");
                    local p=clone a.getCurrentProperties(),d=p.MeleeDefense;
                    anti.onBeingAttacked(t,edge,p);
                    c.eq(p.MeleeDefense,d+3,"brace");
                    local bane=add(a,"sb_barrow_giant_bane");
                    p=verifyDamage(c,bane,a,t,atk,1.06,"giant");
                    c.eq(p.MeleeSkill,a.getCurrentProperties().MeleeSkill+3,"giant melee");
                    local watch=add(a,"sky_watcher");
                    p=verifyDamage(c,watch,a,t,atk,1.05,"air");
                    c.approx((p.MeleeSkill-a.getCurrentProperties().MeleeSkill)*p.MeleeSkillMult*p.TotalAttackToHitMult,4,0.01,"sky");
                    local saddle=add(a,"old_saddle");
                    verifyDamage(c,saddle,a,t,atk,1.04,"on foot");
                    Fly.landActor(t,"reset",null,0);
                    verifyDamage(c,watch,a,t,atk,1.0,"landed");
                    remove(a);remove(t);
                });
                T.caseRun(1222,"test_1222_archer",function(c)
                {
                    local a=plain(3,1), t=mount("warhorse","",5,1,enemy);
                    T.equipLoadout(a,"scripts/items/weapons/crossbow","scripts/items/ammo/quiver_of_bolts",null,null);
                    local sk=strike(a,true);
                    local clip=add(a,"archer_wing_clipper"), p=verifyDamage(c,clip,a,t,sk,1.05,"clip");
                    c.eq(p.RangedSkill,a.getCurrentProperties().RangedSkill+3,"aim");
                    local heavy=add(a,"archer_heavy_draw"), stats=a.getCurrentProperties();
                    p=clone stats;
                    heavy.onAnySkillUsed(sk,t,p);
                    c.approx(p.DamageDirectAdd,stats.DamageDirectAdd+0.04,0.001,"direct");
                    c.approx(p.DamageArmorMult,stats.DamageArmorMult*1.06,0.001,"armor");
                    M.detach(t);
                    local gaze=add(a,"sb_hex_blight_gaze");
                    t.m.MoraleState=::Const.MoraleState.Steady;
                    verifyDamage(c,gaze,a,t,sk,1.0,"clean");
                    t.getSkills().add(::new("scripts/skills/effects/net_effect"));
                    verifyDamage(c,gaze,a,t,sk,1.05,"net");
                    remove(a);remove(t);
                });
                T.caseRun(1223,"test_1223_mass",function(c)
                {
                    local a=mount("warhorse","",5,3), t=plain(8,3,enemy), st=M.getState(a);
                    local oldA=M.getEntityMass(a),oldT=M.getEntityMass(t);
                    add(a,"skel_tight_rein");add(t,"zombie_bulwark_mass");
                    c.eq(M.getEntityMass(a),oldA+3,"rein");
                    c.eq(M.getEntityMass(t),oldT+4,"mass");
                    local rec=M.ramInput(a,st,4,false,false,0,t);
                    c.eq(rec.RideImpact,5,"attacker impact");
                    c.ok(rec.ResistImpact,"resist");
                    local actual=M.ram(rec).Total;
                    delete rec.ResistImpact;
                    rec.RideImpact=0;
                    c.eq(actual,M.ram(rec).Total*105/100*90/100,"integer order");
                    add(a,"sb_knight_old_steed");
                    local foe=M.ramInput(a,st,4,false,false,0,t);
                    c.eq(foe.RideImpact,11,"combined");
                    c.eq(M.getEntityMass(a),oldA+7,"combined mass");
                    c.ok(!("ResistImpact" in M.collisionTarget({},a)),"mounted knight");
                    M.detach(a);
                    c.ok(M.collisionTarget({},a).ResistImpact,"foot knight");
                    add(t,"zombie_crooked_neck");
                    c.eq(M.getEntityMass(t),oldT+7,"neck");
                    remove(a);remove(t);
                });
                T.caseRun(1224,"test_1224_ghost",function(c)
                {
                    local a=mount("bone_warhorse","",7,0), t=plain(8,0,enemy), sk=strike(t), mc=M.Content;
                    M.getState(a).Rider="spectral";
                    a.getBaseProperties().Bravery=170;
                    a.getSkills().update();
                    local raw=mc.spectralPassDamage(a);
                    local phase=add(a,"ghost_phase_ride");
                    c.ok(mc.spectralPassDamage(a)>raw && mc.spectralSoulImpact(a)>raw,"phase ride");
                    local p=clone a.getCurrentProperties(),md=p.MeleeDefense;
                    phase.onBeingAttacked(t,sk,p);
                    c.eq(p.MeleeDefense,md,"regular");
                    phase.m.Opportunity=t.getID();
                    phase.onBeingAttacked(t,sk,p);
                    c.eq(p.MeleeDefense,md+4,"phase opportunity");
                    phase.m.Opportunity=-1;
                    remove(a);remove(t);
                });
                T.waitUntilIdle(function()
                {
                    ::Time.scheduleEvent(::TimeUnit.Real,150,function(end){ T.CombatLockEnd = false; done(ts); },null);
                });
            });
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
