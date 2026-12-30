local mod = ::Hooks.register("z_tmp_cavalry_test_g98", "1.0.0", "Faction combat 98");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.hook("scripts/states/tactical_state",function(q)
{
    q.tactical_combat_result_screen_onLeavePressed = @(__original) function()
    {
        local ts=this;
        ::Time.scheduleEvent(::TimeUnit.Real,1800,function(_){ __original.call(ts); },null);
    };
});
mod.queue([">mod_msu", ">mod_reforged", ">mod_pale_sovereign", ">mod_conquest", ">mod_stronghold"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, C = ::Conquest, H = ::Stronghold;
    T.registerGroup(mod,"g98",{
        Title = "Faction tactical checks", Kind = "world", Scenario = "scenario.pale_sovereign", Seed = "CAVTESTG15", Affixes = true,
        OnWorld = function(world, done)
        {
            T.CombatLockEnd = true;
            local F = S.FH, M = S.Mounts;

            local dummy = clone ::Const.World.Spawn.Troops.BanditThug;
            dummy.Faction <- ::Const.Faction.Enemy;
            dummy.Variant <- 0;
            T.startFlatCombat(world,"FH_Check_98",[dummy],function(ts)
            {
                local ar = T.prepareFlatArena(14,9), x = ar.X+2, y = ar.Y+2;
                local enemy = ::Const.Faction.Enemy, pc = ::Const.Faction.Player, pets = ::Const.Faction.PlayerAnimals;
                local spawn = @(key,f,dx,dy) T.spawnUnit("scripts/entity/tactical/" + key,f,x+dx,y+dy,false);
                local A=::AC.Claims, Q=::AC.Acquire, N=::BGP.NecroPet, P=M.Pets;
                local owner=S.chief(), slot=::Const.ItemSlot.Accessory, stash=::World.Assets.getStash(), chiefPet=S.mainPet();
                T.placeAt(owner,x,y);
                local function train(a)
                {
                    a.setActionPoints(9);
                    a.setFatigue(0);
                    local s=a.getSkills();
                    if (!s.hasSkill("perk.bgp_necro_grandmaster")) s.add(::new("scripts/skills/perks/perk_bgp_necro_grandmaster"));
                    if (!s.hasSkill("actives.companions_tame")) s.add(::new("scripts/companions/player/companions_tame"));
                    s.update();
                    return s.getSkillByID("actives.companions_tame");
                }
                local function findNew(copy)
                {
                    foreach (it in stash.getItems()) if (it!=null && copy.find(it)==null) return it;
                    return null;
                }
                local function use(actor,sk,tile,pct)
                {
                    local old=::BGP.Tame.calcChancePct, r=false;
                    ::BGP.Tame.calcChancePct=function(a,t){ return pct; };
                    try { r=sk.onUse(actor,tile); }
                    catch (e) { ::BGP.Tame.calcChancePct=old;throw e; }
                    ::BGP.Tame.calcChancePct=old;
                    return r;
                }
                local sk=train(owner);
                T.caseRun(981,"test_981_living_champion_to_stash",function(c)
                {
                    local foe=spawn("enemies/direwolf",enemy,1,0), tile=foe.getTile(), id=foe.getID();
                    foe.makeMiniboss();
                    foe.setHitpoints(::Math.max(1,foe.getHitpointsMax()/4));
                    local prior=clone stash.getItems(), before=owner.getSkills().getSkillByID("actives.unleash_companion");
                    local used=before!=null?before.m.IsUsed:null;
                    c.ok(Q.destination(owner,"tame")=="stash" && sk.isStashMode() && !sk.isHidden(),"mentor keeps existing coffin");
                    c.ok(sk.onVerifyTarget(owner.getTile(),tile),"legal adjacent beast "+sk.m.acLastReject);
                    local p=sk.getTameChancePct(foe);
                    c.ok(p>0 && p<=100 && sk.getHitchance(foe)==::Math.round(p).tointeger(),"one chance for aim and roll");
                    c.ok(use(owner,sk,tile,0.0) && foe.isAlive() && A.canStart(id),"failed roll consumes action only");
                    c.ok(findNew(prior)==null && !owner.getSkills().hasSkill("effects.ac_taming_beast"),"no item or debuff on miss");
                    c.ok(use(owner,sk,tile,100.0),"real tame");
                    local pet=findNew(prior);
                    c.ok(pet!=null && !N.isOwnItem(pet) && S.mainPet()==chiefPet,"living animal in stash, not main coffin");
                    if (pet==null) return;
                    c.ok(!foe.isAlive() && !A.canStart(id) && A.Report.Tamed==1,"one transfer");
                    c.ok(!sk.onUse(owner,tile) && A.Report.Tamed==1,"no replay");
                    c.ok(used==null || before.m.IsUsed==used,"existing unleash unchanged");
                    c.ok(owner.getSkills().hasSkill("effects.ac_taming_beast") && !owner.getSkills().hasSkill("effects.bgp_taming_undead"),"only beast consequences");
                    c.ok(P.getPetMetaField(pet,"uid","")!="" && P.getPetMetaField(pet,"ch","")=="1","UID and champion retained");
                    local wounds=0;
                    foreach (q in pet.m.Quirks) if (::AC_PH_Compat.isPermanentInjuryScript(q)) ++wounds;
                    c.ok(wounds<=1 && pet.m.Wounds>0,"wounds and no double injury");
                    c.ok(pet.getTooltip().len()>2 && sk.getTooltip().len()>3,"tooltips");
                    c.ok(Q.count(pet.getType(),false)>=1,"actual cap includes stash");
                    T.logPair("acquire_living",{wounds=pet.m.Wounds,injuries=wounds,type=pet.getType(),dest="stash"});
                });
                T.caseRun(982,"test_982_direct_undead_and_blocked_inventory",function(c)
                {
                    local u=spawn("enemies/zombie_knight",enemy,1,1);
                    T.placeAt(owner,x,y+1);
                    if (!owner.getSkills().hasSkill("actives.bgp_necro_bind"))
                        owner.getSkills().add(::new("scripts/skills/actives/bgp_necro_bind_skill"));
                    local bind=owner.getSkills().getSkillByID("actives.bgp_necro_bind");
                    local horse=M.newRecord("bone_warhorse",{SkipTraits=true,Dur=35});
                    M.attach(u,horse);
                    local entry=M.Battle.Ledger[horse.UID];
                    u.setHitpoints(1);
                    T.ensureVisible(owner,u.getTile());
                    local id=u.getID(), tile=u.getTile(), before=clone stash.getItems(), fillers=[];
                    while (stash.hasEmptySlot() && fillers.len()<600)
                    {
                        local temp=::new("scripts/items/loot/ancient_gold_coins_item");
                        stash.add(temp);
                        fillers.push(temp);
                    }
                    c.ok(!stash.hasEmptySlot() && Q.destination(owner,"tame")=="" && Q.destination(owner,"bind")=="","full warehouse");
                    c.ok(!bind.onUse(owner,tile) && A.canStart(id) && u.isAlive() && M.isMounted(u) && !("RiderCaptured" in entry),"failed storage leaves enemy alone");
                    foreach (it in fillers) stash.remove(it);
                    u.getFlags().set("FH_NoCapture",true);
                    c.ok(!bind.canCommand(owner,u) && !bind.onUse(owner,tile),"blocked target");
                    u.getFlags().remove("FH_NoCapture");
                    c.ok(!sk.onVerifyTarget(owner.getTile(),tile) && !use(owner,sk,tile,100.0),"taming rejects undead");
                    c.ok(bind.onVerifyTarget(owner.getTile(),tile) && bind.onUse(owner,tile),"bind hostile undead rider");
                    local it=findNew(before);
                    c.ok(it!=null && N.isOwnItem(it) && S.mainPet()==chiefPet,"coffin delivered");
                    c.ok(it!=null && M.Raise.getCoffinMount(it)==null && entry.RiderCaptured && entry.MountedAtCapture,"horse stays in settlement");
                    c.ok(owner.getSkills().hasSkill("effects.bgp_taming_undead") && !owner.getSkills().hasSkill("effects.ac_taming_beast"),"one undead debuff");
                    c.eq(owner.getFlags().getAsInt("BGP_TamingUndeadDays"),3,"duration");
                    c.ok(A.Report.Tamed==1 && A.Report.Bound==1 && !u.isAlive() && !A.canStart(id),"one undead");
                });
                T.caseRun(983,"test_983_deny_nonhuman_handlers",function(c)
                {
                    local g=spawn("player",pc,5,2);
                    F.fitGoblin(g,"goblin_beast_scout");
                    local tool=train(g);
                    c.ok(tool.isHidden() && !Q.canTame(g),"goblin cannot tame");
                    local other=spawn("player",pc,6,0);
                    other.setStartValuesEx(["militia_background"],false);
                    local gear=other.getItems(), old=gear.getItemAtSlot(slot);
                    if (old!=null) gear.unequip(old);
                    local skill=train(other);
                    c.ok(!skill.isHidden() && Q.canTame(other),"living brother");
                    other.getFlags().set("PalePermanentUndead",true);
                    c.ok(skill.isHidden() && !Q.canTame(other),"permanent undead cannot tame");
                    other.getFlags().remove("PalePermanentUndead");
                    other.getFlags().set("PaleSoulbound",true);
                    c.ok(skill.isHidden() && !Q.canTame(other),"soulbound cannot tame");
                    other.getFlags().remove("PaleSoulbound");
                    local foe=spawn("enemies/direwolf",enemy,7,0), id=foe.getID(), tile=foe.getTile();
                    foe.setHitpoints(5);
                    local orig=Q.prepare;
                    Q.prepare=function(t,target)
                    {
                        local item=orig.call(this,t,target);
                        other.getItems().equip(::new("scripts/items/accessory/wardog_item"));
                        return item;
                    };
                    local captured=false;
                    try { captured=use(other,skill,tile,100.0); }
                    catch (err) { Q.prepare=orig; throw err; }
                    Q.prepare=orig;
                    local occupied=gear.getItemAtSlot(slot);
                    c.ok(!captured && occupied!=null && foe.isAlive() && A.canStart(id),"late inventory conflict releases claim");
                    if (occupied!=null) gear.unequip(occupied);
                    c.ok(use(other,skill,tile,100.0) && !foe.isAlive(),"retry");
                    c.ok(gear.getItemAtSlot(slot)!=null && gear.getItemAtSlot(slot)!=occupied && A.Report.Tamed==2 && A.Report.Bound==1,"accessory only");
                    local unleash=other.getSkills().getSkillByID("actives.unleash_companion");
                    c.ok(unleash!=null && unleash.m.IsUsed,"no release this battle");
                });
                T.waitUntilIdle(function()
                {
                    ::Time.scheduleEvent(::TimeUnit.Real,150,function(end){ T.CombatLockEnd = false; done(ts); },null);
                });
            });
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
