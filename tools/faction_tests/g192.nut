// Resolve real bow attacks through the damage callbacks, not just kill(). Never save the campaign.
local mod = ::Hooks.register("z_tmp_cavalry_test_g192", "1.0.0", "Real ranged death callbacks");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu", ">mod_local_rules", ">mod_reforged", ">mod_pale_sovereign"], function()
{
    ::include("cavalry_tests/common");
    local T=::CavTest, S=::PaleSovereign, F=S.FH, M=S.Mounts, AI=M.AI;
    local N=::BGP.Necro, NP=::BGP.NecroPet, root="scripts/entity/tactical/";
    local player=::Const.Faction.Player, enemy=::Const.Faction.Enemy, pet=::Const.Faction.PlayerAnimals;
    local ids=::Const.AI.Behavior.ID, types=::Const.SkillType;
    local species=[
        "wild_tundra_mammoth","barbarian_tundra_mammoth","wild_rock_unhold","orc_rock_unhold","orc_bog_unhold",
        "orc_scar_snatcher","orc_bone_flayer","orc_ironscar_ravager","orc_feral_boar_reaver","orc_crimson_chanter",
        "wild_giant_spider","orc_shaman","goblin_sky_hunter","goblin_bat_rider","orc_sky_raider","orc_wyvern_rider",
        "wild_gryphon","wild_eagle","frost_eagle","wild_wyvern","wild_wyvern_young","bp_ash_vulture",
        "vampiric_bat","rf_draugr_frost_raven","pale_barrow_crows"
    ];

    local view={Target=-1,Arrows=0};
    mod.hook("scripts/entity/tactical/actor",function(q)
    {
        q.onDamageReceived=@(__original) function(_attacker,_skill,_hitInfo)
        {
            if (this.getID()==view.Target && _skill!=null && !::MSU.isNull(_skill) && _skill.isRanged()) ++view.Arrows;
            return __original(_attacker,_skill,_hitInfo);
        };
    });
    T.registerGroup(mod,"g192",{
        Title="Bow impacts on enemies, raised undead and released pets",Kind="tactical",Scenario="scenario.pale_sovereign",
        Seed="CAVTESTG3",ArenaW=14,ArenaH=10,Affixes=false,
        OnTactical=function(ts,ar,done)
        {
            T.enableTurbo50(ts);
            local jobs=[], c=T.newChecker();
            foreach (key in species)
            {
                jobs.push({Key=key,Mode="enemy"});
                if (!(root+"enemies/"+key in NP.DirectBind)) jobs.push({Key=key,Mode="raised"});
                jobs.push({Key=key,Mode="pet"});
            }
            // Fixed leaders and select humanoids cannot be bound. Exercise
            // their actual projectile callbacks too, including valid variants.
            local pathOf=function(key)
            {
                if (key=="barbarian_wolf_marauder") return "humans/"+key;
                return key.find("/")==null?"enemies/"+key:key;
            };
            local extra=["bp_flamewing_wyvern_boss","humans/boss/pale_crusader_boss_cardinal",
                "humans/boss/pale_crusader_boss_chief_witch_hunter","humans/boss/pale_crusader_boss_grandmaster",
                "humans/pale_crusader_paladin_exemplar"];
            foreach (key,row in F.Training)
                if (species.find(key)==null && extra.find(key)==null) extra.push(key);
            extra.sort();
            foreach (key in extra) jobs.push({Key=key,Mode="enemy",Kit=true});
            local eligible={};
            foreach (name,troop in ::Const.World.Spawn.Troops)
                if (typeof troop=="table" && "Script" in troop && troop.Script!=null && "Variant" in troop
                    && troop.Variant>0 && name.find("FH_")!=0) eligible[troop.Script] <- true;
            local variants=clone extra;
            variants.extend(species);
            foreach (key in variants)
                if (root+pathOf(key) in eligible) jobs.push({Key=key,Mode="champion",Kit=true});
            local index=0, step=null;
            step=function()
            {
                if(index==jobs.len())
                {
                    T.finishCase(1920,"real_bow_damage_and_death",c);
                    T.waitUntilIdle(function(){done();});
                    return;
                }
                local job=jobs[index++], key=job.Key, mode=job.Mode, label=mode+"_"+key;
                local owner=null, it=null, shooter=null, original=null, raised=null, u=null, skill=null, shots=0, rolls=0, retired=0, place=null;
                local frenzyShot=0, expired=false, saint=false;
                local clean=function()
                {
                    view.Target=-1;
                    if (it!=null) it.setEntity(null);
                    foreach (a in [u,raised,original,shooter,owner]) if (T.isOnField(a)) T.despawnUnit(a);
                    T.waitUntilIdle(step,80);
                };
                local fail=function(e)
                {
                    c.ok(false,label+" "+e);
                    ::logInfo("[CAV_TEST][UNIT] "+label+" "+e);
                    clean();
                };
                try
                {
                    owner=T.spawnUnit(root+"player",player,ar.X+2,ar.Y+4);
                    owner.setStartValuesEx(["bgp_necromancer_background"],false);
                    local acc=owner.getItems().getItemAtSlot(::Const.ItemSlot.Accessory);
                    if (acc!=null) owner.getItems().unequip(acc);
                    local side=enemy;
                    if ("Kit" in job)
                        side=::World.FactionManager.getFactionOfType(key.find("southern")==0?
                            ::Const.FactionType.OrientalCityState : ::Const.FactionType.NobleHouse).getID();
                    original=T.spawnUnit(root+pathOf(key),side,ar.X+5,ar.Y+4);
                    if (mode=="champion") original.makeMiniboss();
                    if (key=="skeleton_boss") { F.frontAttributes(original,key); F.frontEquipment(original,key); }
                    else original.assignRandomEquipment();
                    if (side!=enemy) original.setFaction(enemy);
                    original.onSpawned();
                    if ("Kit" in job)
                    {
                        original.getSkills().onCombatStarted();
                        original.getSkills().update();
                        if (mode=="champion" && !original.m.IsMiniboss) throw "missing champion";
                        if (key=="skeleton_boss" && !original.getFlags().has("FH_AscendedEmperor")) throw "missing ascension";
                    }
                    if (mode=="enemy" || mode=="champion") u=original;
                    else if (root+"enemies/"+key in NP.DirectBind) raised=original;
                    else
                    {
                        local tile=original.getTile();
                        original.kill(owner,null,::Const.FatalityType.None,true);
                        raised=N.raise(owner,tile);
                        if (raised==null) throw "raise failed";
                    }
                }
                catch(e) { fail("setup "+e); return; }
                ::Time.scheduleEvent(::TimeUnit.Virtual,2050,function(tag)
                {
                    try
                    {
                        if (mode=="raised") u=raised;
                        if (mode=="pet")
                        {
                            it=::new("scripts/items/accessory/wardog_item");
                            it.setType(NP.getTypeForEntity(raised,false));
                            NP.fillFromEntity(it,raised);
                            it.m.Wounds=0;
                            owner.getItems().equip(it);
                            owner.getSkills().update();
                            local release=owner.getSkills().getSkillByID("actives.unleash_companion");
                            local dest=::Tactical.getTileSquare(ar.X+3,ar.Y+4);
                            if (release==null || !release.onUse(owner,dest) || !dest.IsOccupiedByActor) throw "coffin release";
                            u=dest.getEntity();
                            if (T.isOnField(raised)) T.despawnUnit(raised);
                            raised=null;
                        }
                        shooter=T.spawnUnit(root+"enemies/bandit_marksman",mode=="enemy" || mode=="champion"?pet:enemy,ar.X+8,ar.Y+4);
                        T.equipLoadout(shooter,"scripts/items/weapons/war_bow","scripts/items/ammo/quiver_of_arrows",null,null);
                        local props=shooter.getBaseProperties();
                        props.RangedSkill=180; props.RangedDamageMult=45.0;
                        shooter.getSkills().update();
                        T.lightArena(); T.ensureVisible(shooter,u.getTile());
                        skill=shooter.getSkills().getSkillByID("actives.quick_shot");
                        if (skill==null || !skill.isRanged()) throw "no bow attack";
                        local rolled=skill.MV_onAttackRolled;
                        skill.MV_onAttackRolled <- function(info)
                        {
                            rolled.call(this,info);
                            ++rolls; info.Roll=1;
                        };
                        saint=u.getSkills().hasSkill("perk.pale_crusader_undying_saint");
                        u.setHitpoints(1);
                        place=u.getTile();
                        view.Target=u.getID();
                        view.Arrows=0;
                    }
                    catch(e) { fail("bow setup "+e);return; }
                    local fire=null;
                    fire=function()
                    {
                        try
                        {
                            if (!T.isOnField(u))
                            {
                                // A unit can already report IsDying while a failed death
                                // callback still occupies its hex or the tactical list.
                                local present=place.IsOccupiedByActor && place.getEntity()!=null && place.getEntity().getID()==view.Target;
                                foreach (list in ::Tactical.Entities.getAllInstances())
                                    foreach (instance in list)
                                        if (instance!=null && !::MSU.isNull(instance) && instance.getID()==view.Target) present=true;
                                if (present && ++retired<20) {T.waitUntilIdle(fire,20);return;}
                                if (present) throw "dead unit did not leave active board";
                                c.ok(rolls>0 && view.Arrows>0,label+" received bow hit before removal");
                                if (saint) c.ok(expired && shots>frenzyShot+1,label+" died only after protection expired");
                                T.logPair(label,{shots=shots,rolls=rolls,impacts=view.Arrows,removed=1,protectedShot=frenzyShot});
                                clean();
                                return;
                            }
                            if (u.getHitpoints()<=0) throw "alive at zero HP";
                            // The first lethal hit on a saint buys one turn. Test a
                            // protected shot and invoke its natural end-of-turn callback.
                            if (saint && shots>0)
                            {
                                local effects=u.getSkills(), ward=effects.getSkillByID("effects.pale_crusader_undying_frenzy");
                                if (ward!=null && !ward.isGarbage())
                                {
                                    if (expired) throw "undying saint triggered twice";
                                    c.ok(u.getHitpoints()==1 && !u.m.IsAbleToDie,label+" one-turn protection");
                                    if (frenzyShot==0) frenzyShot=shots;
                                    else
                                    {
                                        ward.onTurnEnd();effects.update();
                                        if (!u.m.IsAbleToDie || effects.hasSkill("effects.pale_crusader_undying_frenzy")
                                            || !effects.getSkillByID("perk.pale_crusader_undying_saint").m.IsSpent)
                                            throw "undying saint did not expire";
                                        expired=true;
                                    }
                                }
                            }
                            if (shots>=6) throw "still alive hp="+u.getHitpoints()+" rolls="+rolls+" impacts="+view.Arrows;
                            ++shots;
                            shooter.setActionPoints(shooter.getActionPointsMax());
                            shooter.setFatigue(0);
                            skill.use(u.getTile(),true);
                        }
                        catch(e) { fail("impact "+e); return; }
                        T.waitUntilIdle(fire,60);
                    };
                    fire();
                },null);
            };
            step();
        }
    });
},::Hooks.QueueBucket.VeryLate);
