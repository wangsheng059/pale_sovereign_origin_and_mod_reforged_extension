local mod = ::Hooks.register("z_tmp_cavalry_test_g22", "1.0.0", "Faction combat 22");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu", ">mod_reforged", ">mod_pale_sovereign", ">mod_conquest", ">mod_stronghold"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, C = ::Conquest, H = ::Stronghold;
    T.registerGroup(mod,"g22",{
        Title = "Faction tactical checks", Kind = "world", Scenario = "scenario.pale_sovereign", Seed = "CAVTESTG15", Affixes = false,
        OnWorld = function(world, done)
        {
            T.CombatLockEnd = true;
            local F = S.FH, M = S.Mounts;
            T.caseRun(220,"test_220_catalog",function(c)
            {
                local C = ::Const.Companions, ids = C.TypeList;
                c.ok("WildGiantSpider" in ids && "BGP_wild_giant_spider" in ids, "pet types");
                c.ok(ids.WildGiantSpider != ids.BGP_wild_giant_spider,"distinct");
                c.eq(C.Library[ids.WildGiantSpider].ID,"accessory.pale_pet_wild_giant_spider","living");
                c.eq(C.Library[ids.BGP_wild_giant_spider].ID,"accessory.bgp_pet_wild_giant_spider","undead");
                c.ok(ids.BGP_wild_giant_spider in ::BGP.NecroPet.OwnTypes,"necromancy");
                c.eq(::Const.World.Spawn.Troops.WildGiantSpider.Strength,58,"world strength");
                c.eq(S.Souls.len(),36,"35 souls");
                c.eq(S.SoulBodyGroup.len(),36,"35 body groups");
                foreach (mid in ["giant_spider","undead_giant_spider"])
                {
                    local r = M.newRecord(mid,{ SkipTraits = true,Variant = 2, Champ = true});
                    c.ok(r.Champ && r.Variant == 2,mid+" champ");
                    c.eq(M.Mounts[mid].Share,30,"share");
                    c.eq(M.Mounts[mid].Tier,3,"tier");
                    c.eq(M.Mounts[mid].WebMaxUses,3,"casts");
                }
            });
            local dummy = clone ::Const.World.Spawn.Troops.BanditThug;
            dummy.Faction <- ::Const.Faction.Enemy;
            dummy.Variant <- 0;
            T.startFlatCombat(world,"FH_Check_22",[dummy],function(ts)
            {
                local ar = T.prepareFlatArena(14,9), x = ar.X+2, y = ar.Y+2;
                local enemy = ::Const.Faction.Enemy, pc = ::Const.Faction.Player, pets = ::Const.Faction.PlayerAnimals;
                local spawn = @(key,f,dx,dy) T.spawnUnit("scripts/entity/tactical/" + key,f,x+dx,y+dy,false);
                T.caseRun(221,"test_221_spider",function(c)
                {
                    local a = spawn("enemies/wild_giant_spider",enemy,0,0);
                    local t = spawn("humans/noble_footman",pc,1,0);
                    c.eq(a.getBaseProperties().Hitpoints,310,"hp");
                    c.eq(a.getBaseProperties().Reach,7,"reach");
                    c.eq(a.getBaseProperties().Armor[::Const.BodyPart.Head],110,"head");
                    c.eq(a.getBaseProperties().Armor[::Const.BodyPart.Body],135,"body");
                    local web = a.getSkills().getSkillByID("actives.pale_giant_spider_web");
                    c.ok(web != null && web.getMaxUses() == 3 && web.getFatigueCost() == 18,"web");
                    c.eq(S.soulSpeciesOfActor(a),0,"ordinary spider");
                    a.getFlags().set("PaleWasChampion",true);
                    c.eq(S.soulSpeciesOfActor(a),31,"champion");
                    c.ok(S.giveSpiderPoison(t,true),"high poison");
                    c.ok(!S.giveSpiderPoison(t,false),"weak rejected");
                    c.eq(t.getSkills().getSkillByID("effects.spider_poison").getDamage(),8,"damage");
                    c.ok(web.onUse(a,t.getTile()),"ground hit");
                    c.eq(web.getUsesUsed(),1,"one paid");
                    c.eq(t.getSkills().getSkillByID("effects.spider_poison").getDamage(),8,"maintain strongest");
                    T.despawnUnit(t);
                    T.despawnUnit(a);
                });
                T.caseRun(222,"test_222_pets",function(c)
                {
                    foreach (p in ["scripts/companions/types/companions_pale_wild_giant_spider", "scripts/entity/tactical/bgp_undead/bgp_undead_wild_giant_spider","scripts/companions/types/companions_bgp_pale_wild_giant_spider"])
                    {
                        local a = T.spawnUnit(p,pets,x+1,y+3,false);
                        a.applyFlyerVariant(3);
                        c.eq(a.getFlyerVariant(),3,"appearance "+p);
                        c.ok(a.getSkills().hasSkill("actives.pale_giant_spider_web"),"web");
                        T.despawnUnit(a);
                    }
                });
                T.caseRun(223,"test_223_multisoul",function(c)
                {
                    local a = spawn("humans/noble_footman",pc,1,0);
                    local t = spawn("humans/noble_footman",enemy,2,0);
                    local values = [32,33,34,35];
                    foreach (n in values)
                    {
                        local e = ::new("scripts/skills/effects/pale_pet_trait");
                        e.configure(n);
                        a.getSkills().add(e);
                    }
                    local sk = a.getSkills().getSkillByID("trait.pale_soul_34");
                    c.eq(sk.stride(2),1,"2 steps");
                    c.eq(sk.stride(3),2,"cap");
                    local shaman = a.getSkills().getSkillByID("trait.pale_soul_32");
                    shaman.triggerSwarm(t);
                    c.ok(shaman.m.SwarmTriggeredThisBattle && t.getSkills().hasSkill("effects.pale_arch_swarm") && !a.getSkills().hasSkill("effects.pale_arch_swarm"),"swarm hostile");
                    local state = ::BGP.Autopilot.Frontline.capturePaleCombatState(a);
                    c.eq(state.soulIDs.len(),4,"multi");
                    foreach (i,n in values) c.eq(state.soulIDs[i],n,"soul "+i);
                    c.eq(state.soulStride,5,"actual path");
                    c.eq(state.soulSwarmUsed,1,"swarm once");
                    T.despawnUnit(t);
                    T.despawnUnit(a);
                });
                T.caseRun(224,"test_224_cores",function(c)
                {
                    local a = spawn("humans/noble_footman",pc,1,2);
                    foreach (id,d in F.BossData)
                    {
                        local w = F.legend(d.Weapon);
                        c.ok(w.isItemType(::Const.Items.ItemType.Legendary),id+" legendary");
                        c.ok(a.getItems().equip(w),"equip "+id);
                        c.ok(a.getSkills().hasSkill("effects.pale_fh_weapon"),"effect "+id);
                        a.getItems().unequip(w);
                    }
                    T.despawnUnit(a);
                });
                T.waitUntilIdle(function()
                {
                    ::Time.scheduleEvent(::TimeUnit.Real,150,function(end){ T.CombatLockEnd = false; done(ts); },null);
                });
            });
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
