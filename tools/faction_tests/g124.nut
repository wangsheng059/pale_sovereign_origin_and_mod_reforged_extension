local mod = ::Hooks.register("z_tmp_cavalry_test_g124", "1.0.0", "Faction combat 124");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu", ">mod_reforged", ">mod_pale_sovereign", ">mod_conquest", ">mod_stronghold"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, C = ::Conquest, H = ::Stronghold;
    T.registerGroup(mod,"g124",{
        Title = "Faction tactical checks", Kind = "world", Scenario = "scenario.pale_sovereign", Seed = "CAVTESTG15", Affixes = true,
        OnWorld = function(world, done)
        {
            T.CombatLockEnd = true;
            local F = S.FH, M = S.Mounts;

            local dummy = clone ::Const.World.Spawn.Troops.BanditThug;
            dummy.Faction <- ::Const.Faction.Enemy;
            dummy.Variant <- 0;
            T.startFlatCombat(world,"FH_Check_124",[dummy],function(ts)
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
                local function panel(actor,key)
                {
                    local p=clone actor.getBaseProperties(), tr=add(actor,key);
                    tr.onUpdate(p);
                    return p;
                }
                T.caseRun(1241,"test_1241_legacy_bonuses",function(c){
                    local a=plain(3,2), orig=a.getBaseProperties(),sk=a.getSkills();
                    local expected={
                        sleepless={FatigueRecoveryRate=2},
                        soulfire={Initiative=6},
                        dim_soulfire={Initiative=-6,Vision=-1},
                        forgotten_drill={MeleeSkill=-3,RangedSkill=-3},
                        salted={Hitpoints=7},
                        deathgrip={IsImmuneToKnockBackAndGrab=true},
                        thick_hide={ThresholdToReceiveInjuryMult=1.15},
                        zombie_dead_weight={MeleeDamageMult=1.03,Stamina=3},
                        zombie_iron_sinew={MeleeDefense=2,FatigueRecoveryRate=1},
                        putrid={Hitpoints=-7},
                        stiff_corpse={Initiative=-9,MeleeDefense=-2},
                        broken_fingers={MeleeDamageMult=0.94},
                        maggot_ridden={HitpointsMult=0.94},
                        zombie_leaden_gait={MovementFatigueCostMult=1.2,Initiative=-6},
                        zombie_seeping_ichor={Hitpoints=-4},
                        dense_bone={DamageReceivedTotalMult=0.94},
                        old_drill={MeleeSkill=2,RangedSkill=2,MeleeDefense=2,RangedDefense=2},
                        refined_joints={Stamina=6,FatigueRecoveryRate=1},
                        brittle={Initiative=-6,MeleeDefense=-2},
                        frail_bone={Hitpoints=-6},
                        rusted_pins={Stamina=-6,FatigueRecoveryRate=-1},
                        skel_warped_hip={MeleeDefense=-2,RangedDefense=-2},
                        tall_frame={MeleeDamageMult=1.06,Hitpoints=5,MeleeDefense=-3,RangedDefense=-3},
                        skel_frost_marrow={Stamina=4},
                        skel_duelist_wrist={MeleeSkill=2,Initiative=5,MeleeDamageMult=1.03},
                        skel_heavy_frame={MovementFatigueCostMult=1.18,Initiative=-6},
                        archer_slit_aim={RangedSkill=3},
                        archer_hollow_watch={Vision=1},
                        archer_damp_string={RangedDamageMult=0.94},
                        ghost_ethereal={MeleeDefense=3,Initiative=6},
                        ghost_wailing={Bravery=9,Threat=3},
                        ghost_condensed={Hitpoints=6,DamageReceivedTotalMult=0.94},
                        ghost_silent_glide={FatigueRecoveryRate=2,MovementFatigueCostMult=0.7},
                        ghost_ice_shroud={MeleeDefense=2},
                        ghost_flaw_gaze={MeleeSkill=3},
                        ghost_dread_flute={Bravery=6},
                        ghost_shackle_breaker={IsImmuneToKnockBackAndGrab=true,IsImmuneToRoot=false,Initiative=5,MovementFatigueCostMult=0.85},
                        ghost_frayed={Hitpoints=-5,MeleeDefense=-2},
                        ghost_faint_echo={Bravery=-12,MeleeDamageMult=0.94},
                        ghost_stagnant={Initiative=-9,Stamina=-6},
                        ghost_beacon_mist={MeleeDefense=-2},
                        ghost_storm_rift={Hitpoints=-4,MeleeDefense=-2,Initiative=-6},
                        sb_imperial_aegis={MeleeDefense=2,IsImmuneToStun=false,IsImmuneToKnockBackAndGrab=true},
                        sb_rusted_caparison={DamageReceivedArmorMult=0.92,DamageReceivedDirectMult=0.92},
                        sb_barrow_frostbite={Hitpoints=7,MeleeDamageMult=1.05},
                        sb_cursed_scripture={Bravery=7,RangedDefense=3,Threat=3},
                        sb_crimson_aristocrat={Initiative=6,MeleeDefense=2},
                        sb_chain_backlash={Stamina=-6,FatigueRecoveryRate=-1},
                        sb_cracked_shackle={Hitpoints=-6,DamageReceivedTotalMult=1.05},
                        gem_eyes={Initiative=6,RangedDefense=3,Vision=2}
                    };
                    foreach (key,fields in expected)
                    {
                        a.setHitpoints(10);
                        local p=panel(a,key);
                        foreach (field,n in fields)
                        {
                            if (typeof n=="bool") c.eq(p[field],n,key+" "+field);
                            else
                            {
                                local answer=field.find("Mult")==null ? orig[field]+n : orig[field]*n;
                                c.approx(p[field],answer,0.001,key+" "+field);
                            }
                        }
                        sk.removeByID("trait.pale_"+key);
                    }
                    remove(a);
                });
                T.caseRun(1242,"test_1242_day_and_formation",function(c){
                    local a=plain(2,3);
                    local orig=a.getBaseProperties(), night=S.Battle.Night;
                    S.Battle.Night=true;
                    local dusk=panel(a,"ghost_nightmist");
                    c.eq(dusk.MeleeDefense,orig.MeleeDefense+4,"night");
                    c.eq(dusk.MeleeSkill,orig.MeleeSkill+4,"night hit");
                    c.approx(dusk.DamageTotalMult,orig.DamageTotalMult*1.05,0.001,"night damage");
                    S.Battle.Night=false;
                    local noon=panel(a,"ghost_sun_shy");
                    c.eq(noon.MeleeDefense,orig.MeleeDefense-3,"sun");
                    c.eq(noon.Initiative,orig.Initiative-9,"sun ini");
                    S.Battle.Night=night;
                    local shield=::new("scripts/items/shields/wooden_shield");
                    a.getItems().equip(shield);
                    local lock=panel(a,"skel_shield_lock");
                    c.eq(lock.MeleeDefense,orig.MeleeDefense+2,"lock m");
                    c.eq(lock.RangedDefense,orig.RangedDefense+2,"lock r");
                    local tile=a.getTile(),friends=[];
                    for (local i=0;i<3;++i)
                    {
                        local t=tile.getNextTile(i);
                        if(!t.IsEmpty) T.clearTile(t);
                        local f=plain(t.SquareCoords.X-x,t.SquareCoords.Y-y);
                        f.getFlags().set("undead",true);
                        friends.push(f);
                    }
                    local block=panel(a,"legion_discipline");
                    c.eq(block.MeleeDefense,orig.MeleeDefense+4,"formation cap");
                    foreach (f in friends) remove(f);
                    local chief=S.chief();
                    T.placeAt(chief,x+3,y+3);
                    local comrade=panel(a,"former_comrade");
                    c.eq(comrade.MeleeDefense,orig.MeleeDefense+2,"comrade def");
                    c.eq(comrade.Bravery,orig.Bravery+3,"comrade resolve");
                    local link=panel(a,"sb_chain_resonator");
                    c.eq(link.MeleeSkill,orig.MeleeSkill+3,"link");
                    c.eq(link.MeleeDefense,orig.MeleeDefense+2,"link def");
                    c.eq(link.Bravery,orig.Bravery+6,"link resolve");
                    remove(a);
                });
                T.caseRun(1243,"test_1243_legacy_resist",function(c){
                    local a=plain(5,1), b=plain(6,1,enemy), edge=strike(b);
                    local dt=::Const.Damage.DamageType,tags=[
                        ["hollow_skull",true,dt.Blunt,0.85,1.0],["loose_skull",true,dt.Cutting,1.09,1.0],
                        ["thick_hide",true,dt.Blunt,1.0,0.85],["sb_imperial_aegis",true,dt.Piercing,1.0,0.8],
                        ["cracked_ribs",false,dt.Blunt,1.06,1.0],["frail_bone",false,dt.Blunt,1.06,1.0],
                        ["zombie_charred_crust",false,dt.Burning,0.80,1.0],["zombie_charred_crust",false,dt.Cutting,0.94,1.0],
                        ["zombie_seeping_ichor",false,dt.Piercing,1.06,1.0],["ghost_beacon_mist",false,dt.Cutting,1.06,1.0],
                        ["zombie_crooked_neck",true,dt.Blunt,1.0,0.8]
                    ];
                    foreach(row in tags)
                    {
                        local sk=add(a,row[0]), hit=M.makeHit(20,0.2),p=clone a.getBaseProperties();
                        hit.DamageType=row[2];hit.BodyDamageMult=1.5;
                        hit.BodyPart=row[1]?::Const.BodyPart.Head : ::Const.BodyPart.Body;
                        sk.onBeforeDamageReceived(b,edge,hit,p);
                        c.approx(p.DamageReceivedTotalMult,row[3],0.001,row[0]);
                        c.approx(hit.BodyDamageMult,1.0+row[4]*0.5,0.001,row[0]+" head");
                        a.getSkills().removeByID(sk.getID());
                    }
                    local backlash=add(a,"toxic_flesh");
                    b.setFatigue(0);
                    backlash.onBeforeDamageReceived(b,edge,M.makeHit(20,0.2),clone a.getBaseProperties());
                    backlash.onDamageReceived(b,4,0);
                    c.eq(b.getFatigue(),3,"toxic");
                    remove(a);remove(b);
                });
                T.caseRun(1244,"test_1244_legacy_offense",function(c){
                    local a=plain(2,0), b=plain(3,0,enemy), attack=strike(a);
                    a.setHitpoints(5);b.setHitpoints(10);
                    local t=add(a,"gnawing");
                    t.onTargetHit(attack,b,::Const.BodyPart.Body,1,0);
                    c.eq(a.getHitpoints(),8,"bite");
                    verifyDamage(c,add(a,"grudge"),a,b,attack,1.08,"wounded");
                    local slaughter=add(a,"zombie_slaughter_instinct"), p=verifyDamage(c,slaughter,a,b,attack,1.06,"slaughter");
                    c.eq(p.MeleeSkill,a.getCurrentProperties().MeleeSkill+3,"slaughter aim");
                    foreach(row in [["skel_armor_breaker",1.09,0.03,1.0],["zombie_iron_sinew",1.06,0.0,1.0],["ghost_cold_edge",1.0,0.06,1.03]])
                    {
                        local sk=add(a,row[0]), ref=a.getCurrentProperties();
                        p=verifyDamage(c,sk,a,b,attack,row[3],row[0]);
                        c.approx(p.DamageArmorMult,ref.DamageArmorMult*row[1],0.001,row[0]);
                        c.approx(p.DamageDirectAdd,ref.DamageDirectAdd+row[2],0.001,row[0]);
                    }
                    b.setFatigue(0);
                    add(a,"skel_frost_marrow").onTargetHit(attack,b,::Const.BodyPart.Body,1,0);
                    c.eq(b.getFatigue(),4,"frost");
                    add(a,"ghost_ice_shroud").onMissed(b,strike(b));
                    c.eq(b.getFatigue(),8,"ice");
                    b.m.MoraleState=::Const.MoraleState.Wavering;
                    verifyDamage(c,add(a,"ghost_flaw_gaze"),a,b,attack,1.09,"wavering");
                    local blood=add(a,"sb_crimson_aristocrat");
                    b.getSkills().add(::new("scripts/skills/effects/bleeding_effect"));
                    p=verifyDamage(c,blood,a,b,attack,1.06,"blood");
                    c.eq(p.MeleeSkill,a.getCurrentProperties().MeleeSkill+3,"blood hit");
                    a.setFatigue(12);
                    add(a,"sb_barrow_frostbite").onTargetKilled(b,attack);
                    c.eq(a.getFatigue(),7,"kill fatigue");
                    remove(a);remove(b);
                });
                T.caseRun(1245,"test_1245_legacy_archery",function(c){
                    local a=plain(1,1), b=plain(8,1,enemy);
                    T.equipLoadout(a,"scripts/items/weapons/crossbow","scripts/items/ammo/quiver_of_bolts",null,null);
                    local shot=strike(a,true);
                    local slit=add(a,"archer_slit_aim");
                    local p=clone a.getCurrentProperties(),before=p.DamageDirectAdd;
                    slit.onAnySkillUsed(shot,b,p);
                    c.approx(p.DamageDirectAdd,before+0.05,0.001,"slit");
                    p=verifyDamage(c,add(a,"archer_hollow_watch"),a,b,shot,1.06,"watch");
                    c.eq(p.RangedSkill,a.getCurrentProperties().RangedSkill+3,"watch aim");
                    foreach(row in [["archer_swift_nock",0.88],["archer_fractured_clavicle",1.12]])
                    {
                        local sk=add(a,row[0]);
                        shot.m.FatigueCostMult=1.0;
                        sk.onAfterUpdate(p);
                        c.approx(shot.m.FatigueCostMult,row[1],0.001,row[0]);
                        a.getSkills().removeByID(sk.getID());
                    }
                    local v=add(a,"archer_venom_bodkin");
                    v.onTargetHit(shot,b,::Const.BodyPart.Body,5,0);
                    c.ok(!b.getSkills().hasSkill("effects.bgp_undead_poison"),"threshold");
                    b.getSkills().add(::new("scripts/skills/effects/bgp_undead_poison_effect"));
                    verifyDamage(c,v,a,b,shot,1.06,"venom");
                    remove(a);remove(b);
                });
                T.waitUntilIdle(function()
                {
                    ::Time.scheduleEvent(::TimeUnit.Real,150,function(end){ T.CombatLockEnd = false; done(ts); },null);
                });
            });
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
