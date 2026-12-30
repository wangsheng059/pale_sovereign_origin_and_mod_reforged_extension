// Captured champions and saddling. Never save the campaign.
local mod = ::Hooks.register("z_tmp_cavalry_test_g199", "1.0.0", "Captured champions and saddling");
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
    local C=::AC_PH_Compat, P=M.Pets, Q=::AC.Acquire;
    local title="trait.hsc_tarnished_champion";
    local function properties()
    {
        return {SkillCostAdjustments=[],Hitpoints=100,HitpointsMult=1.0,Stamina=100,StaminaMult=1.0,Bravery=50,BraveryMult=1.0,
            MeleeSkill=70,MeleeSkillMult=1.0,RangedSkill=70,RangedSkillMult=1.0,MeleeDefense=10,MeleeDefenseMult=1.0,
            RangedDefense=10,RangedDefenseMult=1.0,Initiative=90,InitiativeMult=1.0,FatigueRecoveryRate=15,DamageDirectAdd=0.0};
    }
    T.registerGroup(mod,"g199",{
        Title="Captured champions, MSU restraint and saddling",Kind="tactical",Scenario="scenario.pale_sovereign",
        Seed="CAVTESTG3",ArenaW=14,ArenaH=12,Affixes=true,
        OnTactical=function(ts,ar,done)
        {
            T.enableTurbo50(ts);
            local c=T.newChecker(), job=0, step=null, TL=::Const.Companions.TypeList;
            local rows=[
                ["Direwolf","live","direwolf"],["Hyena","live","hyena"],["Spider","live","spider"],
                ["BGP_direwolf","raise","direwolf"],["BGP_hyena","raise","hyena"],
                ["BGP_direwolf","legacy","direwolf"],["BGP_skeleton_medium","legacy","direwolf"],
                ["Direwolf","legacy","direwolf"],["VampiricBat","lineage","vampiric_bat"],
                ["WildEagle","lineage","wild_eagle"],["BGP_wild_eagle","lineage","wild_eagle"],
                ["Direwolf","normal","direwolf"],["BGP_skeleton_medium","normal","skeleton_medium"]
            ];
            c.ok(!T.AffixesDisabled,"BBFusion random affixes on");
            c.eq(C.DefaultStatPenaltyPct,20,"living default");
            c.eq(NP.DefaultStatPenaltyPct,20,"undead default");
            c.eq(C.getPetStatPenaltyPct(),20,"current default");
            c.eq(NP.getPetStatPenaltyPct(),20,"shared default");
            local owner=T.spawnUnit(root+"player",player,ar.X+2,ar.Y+5);
            owner.setStartValuesEx(["bgp_necromancer_background"],false);
            step=function()
            {
                if(job==rows.len())
                {
                    T.despawnUnit(owner);T.finishCase(1990,"captured_champion_lifecycle",c);done();return;
                }
                local row=rows[job++], name=row[0], mode=row[1], who=row[2], label=name+"_"+mode;
                local want=mode!="normal", a=null, src=null, hero=null,it=null, tile=null;
                local cleanup=function()
                {
                    if (it!=null)it.setEntity(null);
                    foreach(u in [a,src,hero]) if(T.isOnField(u))T.despawnUnit(u);
                    if(tile!=null && tile.IsEmpty)T.clearTile(tile);
                    T.waitUntilIdle(step,120);
                };
                try
                {
                    local kind=TL[name], bound=C.isBoundPetType(kind), cls=::Const.Companions.Library[kind].Script;
                    if (mode=="live" || mode=="raise")
                    {
                        src=T.spawnUnit(root+"enemies/"+who,enemy,ar.X+5,ar.Y+6);
                        tile=src.getTile();src.makeMiniboss();
                        c.ok(C.isCapturedChampion(src),label+" original miniboss");
                        if(mode=="raise")
                        {
                            src.kill(owner,null,::Const.FatalityType.None,true);
                            hero=N.raise(owner,tile);
                            c.ok(hero!=null && C.isCapturedChampion(hero),label+" corpse lineage");
                        }
                        local target=mode=="raise"?hero:src;
                        local transfer=Q.inspect(owner,target,bound?"bind":"tame",kind);
                        it=Q.prepare(transfer,target);
                        c.ok(P.getPetMetaField(it,"ch","")=="1",label+" captured lineage on item");
                    }
                    else
                    {
                        it=::new("scripts/items/accessory/wardog_item");it.setType(kind);
                        P.ensurePetUID(it);
                        if (mode=="legacy") it.m.Quirks.push(C.getChampionQuirkScript(who));
                        if (mode=="lineage") P.setPetMetaField(it,"ch","1");
                    }
                    local saved=it.serializeCompanionName(), restored=::new("scripts/items/accessory/wardog_item");
                    restored.deserializeCompanionName(saved);it=restored;
                    c.eq(it.getType(),kind,label+" saved type");
                    c.eq(P.isChampionPet(it),want,label+" restored champion");
                    c.eq(C.hasTarnishedChampion(it),want,label+" recovered tarnished trait");
                    local notes=0;
                    foreach(r in ::AC.buildCompanionItemTooltip(it))
                        if("text" in r && typeof r.text=="string" && r.text.find("蒙尘冠军")!=null)++notes;
                    c.eq(notes,want?1:0,label+" one champion tooltip");
                    local map=P.getSaddleMapping(it), mount="-";
                    if (name in P.SaddleRules)
                    {
                        c.ok(map.IsChampion==want && map.MountID==(want?map.UpgradedMount:map.BaseMount),label+" tier follows lineage");
                        mount=map.MountID;
                        local rec=P.packPetItem(it,mount,map.Tier);
                        local disk=M.unpack(M.pack(rec));
                        c.eq(M.isChampRecord(disk),want,label+" mount bloodline");
                        it=P.unpackPetItem(disk);
                        c.ok(it!=null && C.hasTarnishedChampion(it)==want,label+" unsaddle");
                        if(want)
                        {
                            it.m.Level=7;
                            c.eq(P.getSaddleMapping(it).MountID,mount,label+" no second tier");
                            it.m.Level=1;
                        }
                    }
                    a=T.spawnUnit(cls,pet,ar.X+7,ar.Y+4);
                    a.m.IsControlledByPlayer=false;a.setItem(it);a.applyCompanionScaling();
                    local sc=a.getSkills();sc.update();C.syncTarnishedChampion(a,it);sc.update();
                    local trait=sc.getSkillByID(title);
                    local debuff=sc.getSkillByID(bound?"effects.bgp_bound_restraint":"effects.ac_tamed_restraint");
                    c.ok(debuff!=null && debuff.getPenaltyPct()==20,label+" restraint active");
                    c.ok(!sc.hasSkill(bound?"effects.ac_tamed_restraint":"effects.bgp_bound_restraint"),label+" no double restraint");
                    c.eq(trait!=null,want,label+" actual trait");
                    c.ok(!sc.hasSkill("racial.champion"),label+" no inherited full champion");
                    local prop=properties();
                    debuff.onUpdate(prop);
                    foreach(k in ["Stamina","Initiative","Bravery","MeleeSkill","RangedSkill","MeleeDefense","RangedDefense"])
                        c.approx(prop[k+"Mult"],0.80,0.001,label+" "+k+" restrained");
                    c.approx(prop.HitpointsMult,1.0,0.001,label+" no HP loss");
                    if(want)
                    {
                        trait.onUpdate(prop);
                        c.approx(prop.HitpointsMult,1.05,0.001,label+" health");
                        c.approx(prop.MeleeSkillMult,0.84,0.001,label+" multiplicative");
                        c.approx(prop.BraveryMult,bound?0.80:0.60,0.001,label+" resolve");
                        c.eq(prop.FatigueRecoveryRate,17,label+" fatigue recovery");
                        c.approx(prop.DamageDirectAdd,0.05,0.001,label+" penetration");
                        foreach(r in trait.getTooltip()) c.ok(r.id!=19,label+" no human duel");
                        if (bound && name=="BGP_skeleton_medium")
                        {
                            local pid=S.petID(it);S.petSet(it,"ChampionRacial",1);
                            C.syncTarnishedChampion(a,it);
                            c.ok(!sc.hasSkill(title) && !C.hasTarnishedChampion(it) && P.isChampionPet(it),label+" full champion takes precedence");
                            S.petSet(it,"ChampionRacial",0);
                        }
                    }
                    T.logPair(label,{champion=want?1:0,bound=bound?1:0,mount=mount,notes=notes,penalty=debuff.getPenaltyPct(),
                        hp=prop.HitpointsMult,melee=prop.MeleeSkillMult,resolve=prop.BraveryMult,pen=prop.DamageDirectAdd});
                }
                catch(err)
                {
                    ::logInfo("[CAV_TEST][CASE_ERROR] "+label+" "+err);c.ok(false,label+" "+err);
                }
                cleanup();
            };
            step();
        }
    });
},::Hooks.QueueBucket.VeryLate);
