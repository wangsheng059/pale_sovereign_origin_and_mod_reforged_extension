local mod = ::Hooks.register("z_tmp_cavalry_test_g121", "1.0.0", "Faction combat 121");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu", ">mod_reforged", ">mod_pale_sovereign", ">mod_conquest", ">mod_stronghold"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, C = ::Conquest, H = ::Stronghold;
    T.registerGroup(mod,"g121",{
        Title = "Faction tactical checks", Kind = "world", Scenario = "scenario.pale_sovereign", Seed = "CAVTESTG15", Affixes = true,
        OnWorld = function(world, done)
        {
            T.CombatLockEnd = true;
            local F = S.FH, M = S.Mounts;

            local dummy = clone ::Const.World.Spawn.Troops.BanditThug;
            dummy.Faction <- ::Const.Faction.Enemy;
            dummy.Variant <- 0;
            T.startFlatCombat(world,"FH_Check_121",[dummy],function(ts)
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
                T.caseRun(1211,"test_1211_ward",function(c)
                {
                    local a=plain(1,1), skills=a.getSkills();
                    local ward=::new("scripts/skills/effects/pale_ghost_ward_effect");
                    skills.add(ward);
                    ward.m.Charges=1;
                    skills.update();
                    local init=a.getCurrentProperties().Initiative, def=a.getCurrentProperties().MeleeDefense;
                    add(a,"ghost_mist_shield");
                    c.eq(a.getCurrentProperties().MeleeDefense,def+2,"mist");
                    c.eq(a.getCurrentProperties().Initiative,init+4,"mist speed");
                    ward.m.BlockingHit=true;
                    ward.onDamageReceived(null,0,0);
                    c.eq(a.getCurrentProperties().MeleeDefense,def,"lost");
                    c.eq(a.getCurrentProperties().Initiative,init,"lost speed");
                    ward.refreshWard();
                    c.eq(a.getCurrentProperties().MeleeDefense,def+2,"regained");
                    c.ok(!ward.refreshWard(),"not twice");
                    c.eq(a.getCurrentProperties().Initiative,init+4,"refresh once");
                    remove(a);
                });
                T.caseRun(1212,"test_1212_riders",function(c)
                {
                    local a=mount("golden_eagle","raptor_keen_eye"), st=M.getState(a);
                    local ms=a.getCurrentProperties().MeleeSkill, rs=a.getCurrentProperties().RangedSkill;
                    add(a,"old_saddle");
                    c.eq(a.getCurrentProperties().MeleeSkill,ms+2,"old saddle melee");
                    c.eq(a.getCurrentProperties().RangedSkill,rs+2,"old saddle ranged");
                    c.eq(M.getShotJolt(st,a),-8,"steady");
                    st.Turn.Moved=true;
                    c.eq(M.getShotJolt(st,a),-13,"eagle jolt");
                    local sh=add(a,"archer_shaky_wrist");
                    c.eq(a.getCurrentProperties().RangedSkill,rs-2,"wrist");
                    remove(a);
                    a=mount("pegasus",""); st=M.getState(a);
                    ms=a.getCurrentProperties().MeleeSkill; rs=a.getCurrentProperties().RangedSkill;
                    local cost=Fly.getHoverFatigue(a);
                    add(a,"vertigo");
                    c.eq(a.getCurrentProperties().MeleeSkill,ms-3,"vertigo melee");
                    c.eq(a.getCurrentProperties().RangedSkill,rs-3,"vertigo ranged");
                    c.eq(Fly.getHoverFatigue(a),cost+1,"extra cost");
                    Fly.landActor(a,"reset",null,0);
                    a.getSkills().update();
                    c.eq(a.getCurrentProperties().MeleeSkill,ms,"landed");
                    c.eq(a.getCurrentProperties().RangedSkill,rs,"landed ranged");
                    local m=a.getCurrentProperties().MeleeDamageMult;
                    add(a,"sb_blood_night_wing");
                    c.eq(a.getCurrentProperties().MeleeSkill,ms+2,"night wing");
                    c.approx(a.getCurrentProperties().MeleeDamageMult,m*1.04,0.0001,"night damage");
                    remove(a);
                });
                T.caseRun(1213,"test_1213_sand_reversal",function(c)
                {
                    local a=plain(3,4),tt=::Const.Tactical.TerrainType,skills=a.getSkills();
                    local plainAP=a.getActionPoints(), origin=a.getTile();
                    a.m.FatigueCosts=clone a.m.FatigueCosts;
                    a.m.FatigueCosts[tt.Sand]=10;
                    a.m.FatigueCosts[tt.RoughGround]=10;
                    a.m.FatigueCosts[tt.FlatGround]=10;
                    add(a,"skel_dune_marrow");
                    local original=a.getCurrentProperties().MovementFatigueCostMult, costs=a.getFatigueCosts();
                    c.eq(costs[tt.RoughGround],8,"rough");
                    c.eq(costs[tt.Sand],8,"sand");
                    c.eq(costs[tt.FlatGround],10,"ordinary");
                    local tile=::Tactical.getTileSquare(x+4,y+4), prior=tile.Type;
                    tile.Type=tt.Sand;
                    a.setFatigue(0);a.setActionPoints(9);
                    c.ok(a.onMovementStep(tile,0),"step");
                    c.eq(a.getFatigue(),8,"spent");
                    a.onMovementUndo(tile,0);
                    c.eq(a.getFatigue(),0,"undo");
                    c.eq(a.getCurrentProperties().MovementFatigueCostMult,original,"restored");
                    M.attach(a,M.newRecord("warhorse",{SkipTraits=true}));
                    a.m.FatigueCosts=clone a.m.FatigueCosts;
                    a.m.FatigueCosts[tt.Sand]=12;
                    local st=M.getState(a), before=st.MountFat;
                    a.setActionPoints(9);
                    local expected=a.getFatigueCosts()[tt.Sand];
                    c.ok(a.onMovementStep(tile,0),"ride");
                    c.eq(st.MountFat-before,expected,"spent mount");
                    a.onMovementUndo(tile,0);
                    c.eq(st.MountFat,before,"undo mount");
                    tile.Type=prior;
                    remove(a);
                });
                T.caseRun(1214,"test_1214_holy_and_fire",function(c)
                {
                    local a=plain(6,1), b=spawn("humans/pale_crusader_battle_monk",enemy,7,1);
                    T.equipLoadout(b,"scripts/items/weapons/arming_sword",null,null,null);
                    local attack=strike(b), item=b.getMainhandItem();
                    item.m.IsPaleCrusaderConsecrated <- true;
                    c.ok(S.isCrusaderActor(b) && S.isConsecratedItem(item),"both");
                    local md=a.getCurrentProperties().MeleeDefense;
                    foreach (key in ["zombie_holy_dread","ghost_sanctum_burn","sb_soul_burn"])
                    {
                        local trait=add(a,key), hit=M.makeHit(30,0.3), p=clone a.getCurrentProperties();
                        local before=p.DamageReceivedTotalMult;
                        hit.DamageType=::Const.Damage.DamageType.Burning;
                        trait.onBeforeDamageReceived(b,attack,hit,p);
                        c.approx(p.DamageReceivedTotalMult,before*(key=="sb_soul_burn"?1.08:1.10),0.001,key+" no triple");
                        if (key=="ghost_sanctum_burn") c.eq(p.MeleeDefense,md-2,"adjacent");
                        p=clone a.getCurrentProperties();
                        trait.onBeforeDamageReceived(null,null,hit,p);
                        c.approx(p.DamageReceivedTotalMult,before*(key=="zombie_holy_dread"?1.10:1.0),0.001,"fire only");
                    }
                    remove(a); remove(b);
                });
                T.waitUntilIdle(function()
                {
                    ::Time.scheduleEvent(::TimeUnit.Real,150,function(end){ T.CombatLockEnd = false; done(ts); },null);
                });
            });
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
