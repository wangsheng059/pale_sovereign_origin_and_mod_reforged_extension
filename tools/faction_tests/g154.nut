local mod = ::Hooks.register("z_tmp_cavalry_test_g154", "1.0.0", "Faction live map");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu", ">mod_reforged", ">mod_pale_sovereign", ">mod_conquest", ">mod_stronghold"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, C = ::Conquest, H = ::Stronghold;
    T.registerGroup(mod,"g154",{
        Title="Faction world 154", Kind="world", Scenario="scenario.pale_sovereign", Seed="CAVTESTG15", Affixes=true,
        OnWorld=function(world,done)
        {
            local F=S.FH, M=S.Mounts;
            T.CombatLockEnd=true;
            local dummy=clone ::Const.World.Spawn.Troops.BanditThug;
            dummy.Faction <- ::Const.Faction.Enemy;
            dummy.Variant <- 0;
            T.startFlatCombat(world,"FH_Check_154",[dummy],function(ts)
            {
                local ar=T.prepareFlatArena(14,9), E=M.Enemies, enemy=::Const.Faction.Enemy;
                local idx=0, pets=::Const.Faction.PlayerAnimals;
                local spawn=function(key,f)
                {
                    local i=idx++;
                    return T.spawnUnit("scripts/"+key,f,ar.X+1+(i%12),ar.Y+1+(i/12),false);
                };
                T.caseRun(1540,"test_1540_pets",function(c)
                {
                    foreach(pair in [["WildWyvern","pale_wild_wyvern"],["BGP_wild_wyvern","bgp_pale_wild_wyvern"],["Hollenhund","rf_hollenhund"]])
                    {
                        local it=::new("scripts/items/accessory/wardog_item");
                        it.setType(::Const.Companions.TypeList[pair[0]]);
                        it.m.Quirks=["scripts/skills/perks/perk_steel_brow"];
                        local a=spawn("companions/types/companions_"+pair[1],pets), sk=a.getSkills();
                        a.setItem(it);
                        sk.add(::new("scripts/skills/perks/perk_rf_command"));
                        sk.add(::new("scripts/skills/traits/huge_trait"));
                        S.applyBriefEffect(a,"fh_king_bane");
                        a.applyCompanionScaling();
                        local ids="";
                        foreach(s in sk.m.Skills) if(!s.isGarbage()) ids+=s.getID()+",";
                        T.logPair("release",{key=pair[0],ids=ids});
                        c.ok(!sk.hasSkill("effects.pale_fh_king_bane") && !sk.hasSkill("trait.huge") && !sk.hasSkill("actives.rf_command"),"clean");
                        c.ok(sk.hasSkill("perk.steel_brow"),"learned");
                        if(pair[0]!="Hollenhund")
                        {
                            c.ok(sk.hasSkill("actives.pale_wyvern_bite") && sk.hasSkill("racial.pale_wyvern_scales"),"native");
                            c.ok(sk.hasSkill(pair[0]=="WildWyvern"?"effects.ac_tamed_restraint":"effects.bgp_bound_restraint"),"constraint");
                        }
                        else c.ok(ids.find("ethereal_bite")!=null,"hound attack");
                    }
                });
                T.caseRun(1541,"test_1541_shaman",function(c)
                {
                    local path="entity/tactical/bgp_undead/bgp_undead_orc_shaman";
                    local a=spawn(path,pets), it=::new("scripts/items/accessory/wardog_item");
                    it.setType(::BGP.NecroPet.Types["scripts/"+path]);
                    a.assignRandomEquipment();
                    ::BGP.NecroPet.fillFromEntity(it,a);
                    local b=spawn("entity/tactical/bgp_pet/bgp_pet_orc_shaman",pets);
                    b.setItem(it); b.applyCompanionScaling();
                    local ids="";
                    foreach(s in b.getSkills().m.Skills) if(!s.isGarbage()) ids+=s.getID()+",";
                    T.logPair("shaman",{ids=ids});
                    foreach(id in ["racial.orc_shaman","actives.orc_shaman_ere_we_go","actives.orc_shaman_skull_crack","actives.orc_shaman_totem_gaze"])
                        c.ok(b.getSkills().hasSkill(id),id);
                    c.ok(!b.getSkills().hasSkill("actives.footwork") && !b.getSkills().hasSkill("perk.footwork"),"no enemy kit");
                });
                T.caseRun(1542,"test_1542_burn",function(c)
                {
                    local boss=spawn("entity/tactical/enemies/bp_flamewing_wyvern_boss",enemy);
                    local t=spawn("entity/tactical/enemies/frost_eagle",pets);
                    local hp=t.getHitpoints();
                    boss.getSkills().getSkillByID("racial.pale_flamewing_boss").onTurnStart();
                    local expectedBurn=("Elemental" in ::getroottable() && ::Elemental.enabled())?7:6;
                    c.eq(hp-t.getHitpoints(),expectedBurn,"burn");
                    boss.triggerEnragedPhase2();
                    c.ok(boss.getSkills().hasSkill("effects.pale_flamewing_phase2"),"phase2");
                    local tt="";
                    foreach(k,v in ::Const.Tactical.TerrainSubtype) tt+=k+"_"+v+",";
                    T.logPair("subtype",{tags=tt});
                });
                T.caseRun(1543,"test_1543_undead_pet_injuries",function(c)
                {
                    local TL=::Const.Companions.TypeList, N=::BGP.NecroPet, C=::AC_PH_Compat;
                    local badUndead=["injury.missing_nose","injury.traumatized","injury.weakened_heart","injury.collapsed_lung_part"];
                    local checkPool=function(key,expectedGrp,extraBad)
                    {
                        local t=TL[key], it=::new("scripts/items/accessory/wardog_item");
                        it.setType(t);
                        c.ok(N.usesUndeadInjuryPool(t),key+" uses undead pool");
                        c.eq(N.getAnatomyGroup(N.getUndeadInjuryShort(t)),expectedGrp,key+" group");
                        local list=N.getValidPermanentInjuries(it);
                        c.ok(list.len()>0,key+" non-empty pool");
                        local ids=[];
                        foreach(p in list)
                        {
                            ids.push(p[0]);
                            foreach(b in badUndead) c.ok(p[0]!=b,key+" excludes "+b);
                            foreach(eb in extraBad) c.ok(p[0]!=eb,key+" excludes "+eb);
                        }
                        local rolled=C.grantRandomPermanentInjury(it);
                        c.ok(rolled!=null && ids.find(rolled.ID)!=null,key+" rolled valid permanent injury");
                    };
                    checkPool("VampiricBat","quadruped",["injury.missing_finger"]);
                    checkPool("RFDraugrFrostRaven","winged",["injury.missing_finger","injury.missing_ear"]);
                    checkPool("PaleBarrowCrows","winged",["injury.missing_finger","injury.missing_ear"]);
                    checkPool("Hollenhund","quadruped",["injury.missing_finger"]);
                    foreach(k in ["BGP_wild_wyvern_young","BGP_wild_wyvern","BGP_wild_gryphon","BGP_wild_eagle","BGP_frost_eagle","BGP_bp_ash_vulture"])
                        checkPool(k,"winged",["injury.missing_finger","injury.missing_ear"]);
                    checkPool("BGP_wild_giant_spider","spider",["injury.missing_finger","injury.missing_ear"]);
                    foreach(k in ["BGP_orc_shaman","BGP_orc_sky_raider","BGP_orc_wyvern_rider","BGP_goblin_bat_rider","BGP_goblin_sky_hunter"])
                        checkPool(k,"corpse",[]);
                    c.ok(!N.usesUndeadInjuryPool(TL.WildWyvern),"living WildWyvern stays living pool");
                    c.ok(!N.usesUndeadInjuryPool(TL.WildGiantSpider),"living WildGiantSpider stays living pool");

                    foreach(pair in [["VampiricBat","pale_vampiric_bat"],["RFDraugrFrostRaven","pale_rf_draugr_frost_raven"],["PaleBarrowCrows","pale_pale_barrow_crows"]])
                    {
                        local it=::new("scripts/items/accessory/wardog_item");
                        it.setType(TL[pair[0]]);
                        local inj=C.grantRandomPermanentInjury(it);
                        c.ok(inj!=null,pair[0]+" granted permanent injury");
                        local a=spawn("companions/types/companions_"+pair[1],pets);
                        a.setItem(it);
                        a.applyCompanionScaling();
                        local sk=a.getSkills(), rec=sk.getSkillByID("special.rf_undead_injury_receiver");
                        c.ok(a.getFlags().has("undead"),pair[0]+" undead flag");
                        c.ok(sk.hasSkill("effects.bgp_bound_restraint"),pair[0]+" bound restraint");
                        c.ok(a.getBaseProperties().IsAffectedByInjuries && a.getBaseProperties().IsAffectedByFreshInjuries,pair[0]+" base injury flags");
                        c.ok(a.getCurrentProperties().IsAffectedByInjuries && a.getCurrentProperties().IsAffectedByFreshInjuries,pair[0]+" current injury flags");
                        c.ok(rec!=null && rec.m.ThresholdToReceiveInjuryMult==1.0,pair[0]+" rf_undead_injury_receiver");
                        c.ok(a.m.ExcludedInjuries.len()>0,pair[0]+" ExcludedInjuries populated");
                        if (inj!=null) c.ok(sk.hasSkill(inj.ID),pair[0]+" permanent injury skill active");
                    }
                    local eagleIt=::new("scripts/items/accessory/wardog_item");
                    eagleIt.setType(TL.WildEagle);
                    local eagle=spawn("companions/types/companions_pale_wild_eagle",pets);
                    eagle.setItem(eagleIt);
                    eagle.applyCompanionScaling();
                    c.ok(!eagle.getFlags().has("undead") && !eagle.getSkills().hasSkill("special.rf_undead_injury_receiver"),"living eagle unaffected");
                });
                T.waitUntilIdle(function()
                {
                    ::Time.scheduleEvent(::TimeUnit.Real,150,function(end){ T.CombatLockEnd=false; done(ts); },null);
                });
            });
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
