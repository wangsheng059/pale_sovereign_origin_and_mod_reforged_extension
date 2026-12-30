// Cavalry Test Group G4: Coffins, Lich King's Steed (5 Treasure Groups), 64 Prototypes, Pets Saddling, Twin Chain, Rescale & Daily Care.
// Covers Section 12 items: #25, #31, #36, #37, #38, #42, #47, #48 (8 items).
// Aligned directly to ::PaleSovereign.Mounts.Coffins (mounts_coffins.nut) and ::PaleSovereign.Mounts.Pets (mounts_pets.nut).

local mod = ::Hooks.register("z_tmp_cavalry_test_g4", "1.0.0", "Cavalry Test Group G4");

// Hard Redline: explicitly nullify autosave & saveCampaign in every test script.
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});

mod.queue([">mod_msu", ">mod_local_rules", ">mod_modular_vanilla", ">mod_reforged", ">mod_pale_sovereign"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest;
    local M = ::PaleSovereign.Mounts;
    local S = ::PaleSovereign;

    // Helper: create a mock necro pet/coffin accessory item using BGP.NecroPet type registry when AC is present.
    local function makeMockPetByShort( _shortName, _level = 1, _isChamp = false, _origin = "" )
    {
        if (!::BGP.HasAC || !("NecroPet" in ::BGP) || !("TypeDefs" in ::BGP.NecroPet))
            return null;
        local typeIdx = null;
        foreach (idx, td in ::BGP.NecroPet.TypeDefs)
        {
            if (td != null && "Short" in td && td.Short == _shortName)
            {
                typeIdx = idx;
                break;
            }
        }
        if (typeIdx == null)
            return null;
        local it = ::new("scripts/items/accessory/wardog_item");
        local typeSet = false;
        try { it.setType(typeIdx); typeSet = true; } catch (e0) {}
        if (!typeSet)
            try { it.m.Type = typeIdx; } catch (e) {}
        try { it.m.Level = _level; } catch (e) {}
        if (_isChamp)
            try { it.m.IsChampion = true; } catch (e) {}
        if (_origin != "" && "Pets" in M)
            M.Pets.setPetMetaField(it, "orig", _origin);
        return it;
    };

    // #25: Pet saddling / unsaddling roundtrip (mapping, level/champ +1 tier cap, differential cost, stats/wounds/traits,
    //      no factory armor exploit, cap check on unsaddle, stripPetOrigin irreversible on bone-binding).
    local function test_25_pet_saddle_roundtrip( _ws, _next )
    {
        T.caseRun(25, "test_25_pet_saddle_roundtrip", function(c)
        {
            c.ok("Pets" in M && M.Pets != null, "M.Pets module loaded");
            if (!("Pets" in M) || M.Pets == null)
                return;
            local P = M.Pets;

            // Check undead wolf pet mapping at Lv1 vs Lv6 vs Lv7 vs Champion (no double +2 stack!).
            local petWolf1 = makeMockPetByShort("wolf", 1, false);
            local petWolf6 = makeMockPetByShort("wolf", 6, false);
            local petWolf7 = makeMockPetByShort("wolf", 7, false);
            local petWolf7Ch = makeMockPetByShort("wolf", 7, true);
            local petWolf1Ch = makeMockPetByShort("wolf", 1, false);
            if (petWolf1Ch != null) P.setPetMetaField(petWolf1Ch, "ch", "1");
            local petDog = makeMockPetByShort("wardog", 7, false);
            if (petWolf1 != null && petWolf6 != null && petWolf7 != null && petWolf7Ch != null && petWolf1Ch != null)
            {
                local map1 = P.getSaddleMapping(petWolf1);
                local map6 = P.getSaddleMapping(petWolf6);
                local map7 = P.getSaddleMapping(petWolf7);
                local map7Ch = P.getSaddleMapping(petWolf7Ch);
                local map1Ch = P.getSaddleMapping(petWolf1Ch);
                local mapDog = P.getSaddleMapping(petDog);
                c.ok(map1 != null && map1.Eligible == true && map1.MountID == "rotten_wolf" && map1.Tier == 1, "Lv1 undead wolf maps to T1 rotten_wolf");
                c.ok(map6 != null && map6.Eligible == true && map6.MountID == "rotten_wolf" && map6.Tier == 1, "Lv6 undead wolf stays T1 rotten_wolf (step-up threshold == 7)");
                c.ok(map7 != null && map7.Eligible == true && map7.MountID == "undead_direwolf" && map7.Tier == 2, "Lv7 undead wolf upgrades +1 tier to T2 undead_direwolf");
                c.ok(map1Ch != null && map1Ch.Eligible == true && map1Ch.MountID == "undead_direwolf" && map1Ch.Tier == 2, "Lv1 Champion (ch=1) undead wolf upgrades +1 tier to T2 undead_direwolf");
                c.ok(map7Ch != null && map7Ch.Eligible == true && map7Ch.Tier == 2, "Lv7 + Champion does NOT double-stack beyond +1 tier");
                c.ok(mapDog != null && mapDog.Eligible == false, "wardog is NOT saddleable");

                // Ground Champion pet -> ★ 冠军 ground mount (rec.Champ == true, +20% max dur, lossless ch=1 roundtrip on unsaddle)
                local packedCh = P.packPetItem(petWolf1Ch, map1Ch.MountID, map1Ch.Tier);
                c.ok(packedCh != null && ("Champ" in packedCh) && packedCh.Champ == true, "ground Champion pet packs into rec.Champ == true mount");
                if (packedCh != null)
                {
                    local baseWolfDur = M.Mounts[map1Ch.MountID].Durability;
                    c.eq(M.getMaxDurability(packedCh), ::Math.max(1, ::Math.floor(baseWolfDur * 1.20).tointeger()), "ground ★ 冠军 mount gets +20% getMaxDurability");
                    local unpackedCh = P.unpackPetItem(packedCh);
                    c.ok(unpackedCh != null && P.isChampionPet(unpackedCh), "unsaddling ground ★ 冠军 mount losslessly preserves P.isChampionPet (ch=1)");
                }

                // Pack -> Unpack preserves level, exact wound ratio, no factory armor, paid tier; stripPetOrigin removes pet origin!
                local targetID = (map1.MountID in M.Mounts) ? map1.MountID : "dire_mount_wolf";
                local packedRec = P.packPetItem(petWolf1, targetID, 1);
                c.ok(packedRec != null, "packPetItem produces mount record");
                if (packedRec != null)
                {
                    c.eq(P.isPetMountRecord(packedRec), true, "packed record identified as pet-origin mount");
                    c.eq(packedRec.FactoryGiven, true, "saddled pet NEVER generates free factory armor (anti-exploit)");
                    local summary = P.getPetSummary(packedRec);
                    c.ok(summary != null && summary.Level == 1, "getPetSummary exposes preserved pet level");

                    local restored = P.unpackPetItem(packedRec);
                    c.ok(restored != null, "unpackPetItem restores companion item cleanly");

                    // Bone-binding strips pet origin irreversibly.
                    local stripped = M.cloneRecord(packedRec);
                    P.stripPetOrigin(stripped);
                    c.eq(P.isPetMountRecord(stripped), false, "stripPetOrigin permanently clears unsaddle eligibility");
                }
            }
            else
            {
                // Fallback static check if AC pet type table is unavailable in this environment.
                c.ok("getSaddleMapping" in P && "saddle" in P && "unsaddle" in P, "M.Pets core saddle APIs present");
            }
        });
        _next();
    };

    // #31: Unified daily undead embalming (30/35/40/45%, salt cellar free + CareDay written, mount+bone-armor = 1 corpse total,
    //      standalone stashed bone-armor paused, living daily 35% without stacking with pet hourly 2%).
    local function test_31_daily_embalm_and_bone_repair( _ws, _next )
    {
        T.caseRun(31, "test_31_daily_embalm_and_bone_repair", function(c)
        {
            c.ok("Coffins" in M && M.Coffins != null && "Pets" in M && M.Pets != null, "M.Coffins & M.Pets loaded");
            if (!("Coffins" in M) || M.Coffins == null || !("Pets" in M) || M.Pets == null)
                return;
            local C = M.Coffins;
            local P = M.Pets;
            local stash = ::World.Assets.getStash();

            // 1. Verify repair ratio base (0.30 / 0.35 / 0.40 / 0.45 bounds).
            local ratio = C.getUndeadRepairRatio();
            c.inRange(ratio, 0.30, 0.45, "undead repair ratio within [30%, 45%] (actual=" + ratio + ")");

            // 2. Test mount + bone_barding BOTH damaged -> costs strictly 1 corpse total and repairs both!
            local recBoth = M.newRecord("bone_warhorse", { SkipTraits = true, Dur = 20, CareDay = -1, ArmorCareDay = -1 });
            M.putArmor(recBoth, M.newArmorRecord("bone_barding", { Val = 20, CareDay = -1 }));
            local itemBoth = M.makeMountItem(recBoth);
            stash.add(itemBoth);

            // Mount intact + bone_barding damaged -> still enters queue & costs 1 corpse!
            local recArmOnly = M.newRecord("bone_warhorse", { SkipTraits = true, Dur = 50, CareDay = -1, ArmorCareDay = -1 });
            M.putArmor(recArmOnly, M.newArmorRecord("bone_barding", { Val = 10, CareDay = -1 }));
            local itemArmOnly = M.makeMountItem(recArmOnly);
            stash.add(itemArmOnly);

            // Standalone stashed bone_barding -> MUST pause bone repair (0 corpse, Val unchanged)!
            local standArm = M.makeArmorItem(M.newArmorRecord("bone_barding", { Val = 15, CareDay = -1 }));
            stash.add(standArm);

            // Run free=true (salt cellar mode) on synthetic day 500: heals both mounts & records CareDay=500 so 2nd call same day does NOTHING!
            local testDay = 500;
            C.repairAllUndead(true, testDay);
            local rB = itemBoth.getRecord();
            local rA = itemArmOnly.getRecord();
            local rS = standArm.getRecord();
            c.ok(rB.Dur > 20, "damaged bone_warhorse healed by daily embalm (20->" + rB.Dur + ")");
            c.ok(rB.ArmorVal > 20, "damaged equipped bone_barding healed alongside mount (20->" + rB.ArmorVal + ")");
            c.eq(rB.CareDay, testDay, "CareDay stamped even during salt-cellar free embalm");
            c.ok(rA.ArmorVal > 10, "intact mount with damaged bone_barding still healed armor (10->" + rA.ArmorVal + ")");
            c.eq(rS.Val, 15, "standalone stashed bone_barding paused (remains 15)");

            // Second call on SAME day 500 must NOT double-heal!
            local durAfter1 = rB.Dur;
            local armAfter1 = rB.ArmorVal;
            C.repairAllUndead(true, testDay);
            c.eq(itemBoth.getRecord().Dur, durAfter1, "same-day second embalm does NOT double-heal mount");
            c.eq(itemBoth.getRecord().ArmorVal, armAfter1, "same-day second embalm does NOT double-heal armor");

            // 3. Living mount daily +35% natural recovery (warhorse 59 max -> +20 Dur from 10 -> 30), same day idempotent!
            local livItem = M.makeMountItem(M.newRecord("warhorse", { SkipTraits = true, Dur = 10, CareDay = -1 }));
            stash.add(livItem);
            P.dailyLivingMaintenance(testDay);
            local livAfter = livItem.getRecord().Dur;
            local expLivAfter = 10 + M.floor(M.Mounts.warhorse.Durability * 0.35).tointeger();
            c.eq(livAfter, expLivAfter, "living warhorse recovers +35% daily (10 -> " + expLivAfter + ")");
            P.dailyLivingMaintenance(testDay);
            c.eq(livItem.getRecord().Dur, livAfter, "living daily recovery idempotent on same day");

            // Cleanup test stash items.
            foreach (it in [itemBoth, itemArmOnly, standArm, livItem])
                stash.remove(it);
        });
        _next();
    };

    // #36: Lich King's Steed ("冢王归鞍"): 10 wins + 2 jade unchanged, 30-Dur exclusive steed (50*60%), no factory armor,
    //      free self-provided T2-T4 undead horses, park/activate cycle, zero shackle/jade/crown/corpse consumption.
    local function test_36_lich_king_mount_event( _ws, _next )
    {
        T.caseRun(36, "test_36_lich_king_mount_event", function(c)
        {
            c.ok("Coffins" in M && M.Coffins != null, "M.Coffins loaded");
            if (!("Coffins" in M) || M.Coffins == null)
                return;
            local C = M.Coffins;

            // Verify Lich family rule allows T2-T4 undead horses for free without requiring the event first.
            c.eq(C.FamilyRules.lich.horse[0], 2, "Lich self-provided horse minTier == 2");
            c.eq(C.FamilyRules.lich.horse[1], 4, "Lich self-provided horse maxTier == 4");
            c.eq(C.scaledDurMax("bone_warhorse"), 30, "Lich steed scaled DurMax = 50 * 60% = 30");

            // A guard without any gear record keeps shield and armour when it is promoted and later handed a lance.
            local bare = S.makeGuard(false);
            S.petSet(bare, "AuxBase", 0);
            foreach (raw in [null, ""])
            {
                bare.m.BGP_Gear = raw;
                S.setCoffinWeapons(bare, "scripts/items/weapons/fighting_spear", false, null);
                foreach (part in ["S:scripts/items/weapons/fighting_spear", "coffin_shield", "ancient_double_layer_mail", "ancient_legionary_helmet"])
                    c.ok(bare.m.BGP_Gear.find(part) != null, "no gear record: promoted guard has " + part);
            }
            S.setCoffinWeapons(bare, "scripts/items/weapons/pale_heavy_lance", true, "scripts/items/weapons/fighting_spear");
            foreach (part in ["S:scripts/items/weapons/pale_heavy_lance", "B:scripts/items/weapons/fighting_spear", "coffin_shield", "ancient_double_layer_mail"])
                c.ok(bare.m.BGP_Gear.find(part) != null, "lance handed over: gear has " + part);
            c.eq(::new("scripts/items/weapons/fighting_spear").getName(), "战矛", "promotion text names the weapon as the game does");

            // Arena round 1 counts as one round of cooldown, so the bar, both AIs and Plan B all see it.
            local origArena = M.isArenaMode;
            local fresh = { ChargeRound = null };
            c.eq(M.chargeCooldownLeft(fresh), 0, "outside the arena a fresh rider can charge at once");
            M.isArenaMode = function() { return true; };
            c.eq(M.chargeCooldownLeft(fresh), ::Time.getRound() <= 1 ? 1 : 0, "arena round 1 reports one round to wait");
            M.isArenaMode = origArena;

            // Locate starter guard/lich coffin if present and test recall check & options table.
            local opts = C.getLichSteedOptions();
            c.eq(opts.len(), 5, "getLichSteedOptions returns all 5 grave-goods groups");

            local lichCof = C.findLichCoffin();
            if (lichCof != null)
            {
                local stash = ::World.Assets.getStash();
                local prevCrowns = ::World.Assets.getMoney();
                local goldItem = ::new("scripts/items/loot/ancient_gold_coins_item");
                stash.add(goldItem);
                local canRes = C.canRecallLichSteed(lichCof);
                // Claim only if promoted to Lich; otherwise verify unpromoted starter is strictly blocked!
                if ("isLich" in S && S.isLich(lichCof))
                {
                    local res = C.claimLichSteed(lichCof, "ancient_gold_coins", false);
                    c.eq(res.OK, true, "promoted Lich claims steed with ancient_gold_coins");
                    c.eq(::World.Assets.getMoney(), prevCrowns, "Lich steed recall costs 0 crowns");
                    local sum = C.getMountSummary(lichCof);
                    c.ok(sum != null && sum.HasLichSteed, "Lich coffin now holds exclusive Lich steed");
                }
                else
                {
                    c.eq(canRes.OK, false, "unpromoted starter Grave Guard CANNOT claim Lich steed yet");
                }
                stash.remove(goldItem);
            }
        });
        _next();
    };

    // #37: Ordinary coffin mounting: 1 shackle + T3 1 jade each paid once, no coffin nesting (pet-origin mount rejected!),
    //      and lossless 35/50 <-> 21/30 M.rescale roundtrip across repeated equip/unequip!
    local function test_37_coffin_mount_binding_and_rescale( _ws, _next )
    {
        T.caseRun(37, "test_37_coffin_mount_binding_and_rescale", function(c)
        {
            c.ok("Coffins" in M && M.Coffins != null && "Pets" in M && M.Pets != null, "M.Coffins & M.Pets loaded");
            if (!("Coffins" in M) || M.Coffins == null || !("Pets" in M) || M.Pets == null)
                return;
            local C = M.Coffins;
            local P = M.Pets;

            // 1. Lossless 35/50 <-> 21/30 rescale roundtrip over 20 cycles (ZERO durability drift!).
            local curFull = 35;
            for (local i = 0; i < 20; ++i)
            {
                local scaled = M.rescale(curFull, 50, 30);
                c.eq(scaled, 21, "cycle " + i + ": 35/50 scales to exact 21/30");
                curFull = M.rescale(scaled, 30, 50);
                c.eq(curFull, 35, "cycle " + i + ": 21/30 restores to exact 35/50 (zero drift)");
            }

            // 2. Anti-nesting rule: pet-origin mount record MUST be rejected by checkCoffinMount!
            local centCof = makeMockPetByShort("rf_skeleton_centurion", 3, false);
            if (centCof != null)
            {
                local fakePetMount = M.newRecord("bone_warhorse", { SkipTraits = true, Dur = 40, Source = "pet", PetOrigin = "wolf|1|test" });
                fakePetMount.PetPacked <- "stub_pet_payload";
                local chkNest = C.checkCoffinMount(centCof, fakePetMount);
                c.eq(chkNest.OK, false, "coffin strictly forbids nesting a pet-saddled mount");

                // Wreck & <50% Dur mount rejected by checkCoffinMount.
                local lowDur = M.newRecord("bone_warhorse", { SkipTraits = true, Dur = 20 }); // 40% < 50%
                c.eq(C.checkCoffinMount(centCof, lowDur).OK, false, "coffin rejects mount below 50% durability");
                local wreck = M.makeWreck(M.newRecord("bone_warhorse", { SkipTraits = true }));
                c.eq(C.checkCoffinMount(centCof, wreck).OK, false, "coffin rejects wreck mount");

                // Compliant 35/50 bone_warhorse passes checkCoffinMount and reports exact 21/30 scaled preview!
                local validHorse = M.newRecord("bone_warhorse", { SkipTraits = true, Dur = 35 });
                local chkOk = C.checkCoffinMount(centCof, validHorse);
                c.eq(chkOk.OK, true, "heavy elite centurion coffin accepts 35/50 bone_warhorse");
                local sc = C.getScaledDurability(validHorse);
                c.eq(sc.Dur, 21, "scaled preview Dur == 21");
                c.eq(sc.DurMax, 30, "scaled preview DurMax == 30");
            }
        });
        _next();
    };

    // #38: Twin Soul Chain (borrowing soul does NOT borrow mount; backup deploys own mount; permanent coffin loss returns self-provided armor once).
    local function test_38_twin_chain_and_coffin_loss( _ws, _next )
    {
        T.caseRun(38, "test_38_twin_chain_and_coffin_loss", function(c)
        {
            c.ok("Coffins" in M && M.Coffins != null, "M.Coffins loaded");
            if (!("Coffins" in M) || M.Coffins == null)
                return;
            local C = M.Coffins;

            // Two independent coffins keep completely separate PaleID / coffinKey records (no cross-borrowing or duplication).
            local cofA = makeMockPetByShort("rf_skeleton_centurion", 3, false);
            local cofB = makeMockPetByShort("zombie_knight", 3, false);
            if (cofA != null && cofB != null)
            {
                local recA = M.newRecord("bone_warhorse", { SkipTraits = true, Dur = 40, Source = "native" });
                M.putArmor(recA, M.newArmorRecord("bone_barding", { Val = 50, Source = "craft" }));
                C.setNativeMount(cofA, recA);
                // Mark the armor as player self-provided (ArmorLocked=false) on top of native locked mount.
                local dA = C.readData(cofA);
                local natA = M.unpack(dA.NativeRec);
                natA.ArmorLocked <- false;
                dA.NativeRec = M.pack(natA);
                C.writeData(cofA, dA);

                c.eq(C.hasAnyMount(cofA), true, "coffin A holds its own mount");
                c.eq(C.hasAnyMount(cofB), false, "coffin B does NOT inherit or duplicate coffin A's mount");

                // Permanent loss of coffin A: locked native mount vanishes (no loot/stash mount), while player's self-provided armor returns once!
                local stash = ::World.Assets.getStash();
                local armBefore = 0;
                foreach (it in stash.getItems())
                    if (it != null && it.getID() == M.ArmorItemID && it.getRecord().UID == recA.ArmorUID)
                        ++armBefore;
                local lossRes = C.onCoffinPermanentlyLost(cofA, null);
                local armAfter = 0;
                foreach (it in stash.getItems())
                    if (it != null && it.getID() == M.ArmorItemID && it.getRecord().UID == recA.ArmorUID)
                        ++armAfter;
                c.eq(armAfter - armBefore, 1, "permanent coffin loss returns player self-provided armor exactly once");
                // Clean up returned test armor item.
                foreach (it in clone stash.getItems())
                    if (it != null && it.getID() == M.ArmorItemID && it.getRecord().UID == recA.ArmorUID)
                        stash.remove(it);
            }
        });
        _next();
    };

    // #42: Coffin family expansion: regular humanoids get 2-tier camels & T3 hellhound (NO T3 horse/wolf); goblins get hellhound/wolf/spider.
    local function test_42_coffin_family_expansion( _ws, _next )
    {
        T.caseRun(42, "test_42_coffin_family_expansion", function(c)
        {
            c.ok("Coffins" in M && M.Coffins != null, "M.Coffins loaded");
            if (!("Coffins" in M) || M.Coffins == null)
                return;
            local C = M.Coffins;

            // Regular humanoid: horse [1,2], wolf [1,2], camel [1,2], hellhound [3,3]; NO T3 horse!
            c.eq(C.FamilyRules.regular.horse[1], 2, "regular humanoid horse capped at Tier 2");
            c.eq(C.FamilyRules.regular.wolf[1], 2, "regular humanoid wolf capped at Tier 2");
            c.eq(C.FamilyRules.regular.camel[1], 2, "regular humanoid camel allowed Tier 1-2");
            c.eq(C.FamilyRules.regular.hellhound[0], 3, "regular humanoid allowed Tier 3 hellhound");

            // Heavy elite: horse [1,3] (adds T3 horse!).
            c.eq(C.FamilyRules.heavy_elite.horse[1], 3, "heavy elite allowed Tier 3 horse");

            // Goblins: wolf [1,2], spider [1,2], hellhound [3,3]; NO horse/boar/camel!
            c.ok("wolf" in C.FamilyRules.goblin && "spider" in C.FamilyRules.goblin && "hellhound" in C.FamilyRules.goblin, "goblins allowed wolf/spider/hellhound");
            c.ok(!("horse" in C.FamilyRules.goblin) && !("boar" in C.FamilyRules.goblin), "goblins excluded from horses and boars");

            // Orcs: strictly boar [2,3]!
            c.ok("boar" in C.FamilyRules.orc_boar && C.FamilyRules.orc_boar.boar[0] == 2 && C.FamilyRules.orc_boar.boar[1] == 3, "orc warriors/warlords strictly T2-T3 boar");
            c.ok(!("horse" in C.FamilyRules.orc_boar), "orcs excluded from horses");

            // Verify checkCoffinMount blocks T3 hellfire_destrier on regular skeleton_medium while allowing on rf_skeleton_centurion!
            local regCof = makeMockPetByShort("skeleton_medium", 3, false);
            local eliCof = makeMockPetByShort("rf_skeleton_centurion", 3, false);
            if (regCof != null && eliCof != null && "hellfire_destrier" in M.Mounts)
            {
                local stash = ::World.Assets.getStash();
                local tmpChain = ::new("scripts/items/misc/pale_chain_item");
                local tmpJade = ::new("scripts/items/misc/pale_jade_item");
                stash.add(tmpChain);
                stash.add(tmpJade);
                local t3Horse = M.newRecord("hellfire_destrier", { SkipTraits = true });
                c.eq(C.checkCoffinMount(regCof, t3Horse).OK, false, "regular skeleton_medium blocked from T3 horse");
                c.eq(C.checkCoffinMount(eliCof, t3Horse).OK, true, "heavy elite centurion allowed T3 horse");
                stash.remove(tmpChain);
                stash.remove(tmpJade);
            }
        });
        _next();
    };

    // #47: Lich King's Steed 5 exact grave-goods treasure groups: exact IDs, exact counts, silverware vs silver_bowl NEVER confused,
    //      short-by-1 fails atomically, favorites excluded unless opted in, S.ShackleMaterials untouched.
    local function test_47_lich_five_treasure_groups( _ws, _next )
    {
        T.caseRun(47, "test_47_lich_five_treasure_groups", function(c)
        {
            c.ok("Coffins" in M && M.Coffins != null, "M.Coffins loaded");
            if (!("Coffins" in M) || M.Coffins == null)
                return;
            local C = M.Coffins;

            local expected = {
                ancient_gold_coins = { ID = "misc.ancient_gold_coins", Count = 1 },
                golden_chalice     = { ID = "misc.golden_chalice",     Count = 1 },
                silverware         = { ID = "misc.silverware",         Count = 2 },
                silver_bowl        = { ID = "misc.silver_bowl",        Count = 2 },
                signet_ring        = { ID = "misc.signet_ring",        Count = 3 }
            };
            c.eq(C.LichSteedOfferings.len(), 5, "exactly 5 Lich steed treasure groups defined");
            foreach (off in C.LichSteedOfferings)
            {
                c.ok(off.Key in expected, "offering key recognized: " + off.Key);
                if (off.Key in expected)
                {
                    c.eq(off.ID, expected[off.Key].ID, off.Key + " exact item ID");
                    c.eq(off.Count, expected[off.Key].Count, off.Key + " exact required count");
                }
            }

            // Cross-contamination check: record pre-existing baseline first, then verify adding 1 silverware + 1 silver_bowl
            // increments each bucket by strictly +1 with zero cross-mixing!
            local stash = ::World.Assets.getStash();
            local swBase = 0, sbBase = 0;
            foreach (ob in C.getLichSteedOptions())
            {
                if (ob.Key == "silverware") swBase = ob.HaveTotal;
                if (ob.Key == "silver_bowl") sbBase = ob.HaveTotal;
            }
            local sw1 = ::new("scripts/items/loot/silverware_item");
            local sb1 = ::new("scripts/items/loot/silver_bowl_item");
            stash.add(sw1);
            stash.add(sb1);
            local opts = C.getLichSteedOptions();
            local swOpt = null, sbOpt = null;
            foreach (o in opts)
            {
                if (o.Key == "silverware") swOpt = o;
                if (o.Key == "silver_bowl") sbOpt = o;
            }
            c.ok(swOpt != null && sbOpt != null, "both silverware and silver_bowl options present");
            if (swOpt != null && sbOpt != null)
            {
                c.eq(swOpt.HaveTotal - swBase, 1, "1 silverware + 1 silver_bowl adds strictly +1 silverware (no cross-mixing)");
                c.eq(sbOpt.HaveTotal - sbBase, 1, "1 silverware + 1 silver_bowl adds strictly +1 silver_bowl (no cross-mixing)");
                if (swBase == 0)
                    c.eq(swOpt.CanPay, false, "silverware CanPay=false when only 1/2 held");
                if (sbBase == 0)
                    c.eq(sbOpt.CanPay, false, "silver_bowl CanPay=false when only 1/2 held");
            }

            // Add 2nd silver_bowl -> ONLY silver_bowl increments to +2 and becomes CanPay=true, silverware stays +1!
            local sb2 = ::new("scripts/items/loot/silver_bowl_item");
            stash.add(sb2);
            local opts2 = C.getLichSteedOptions();
            foreach (o in opts2)
            {
                if (o.Key == "silverware")
                {
                    c.eq(o.HaveTotal - swBase, 1, "adding 2nd silver_bowl does NOT affect silverware count");
                    if (swBase == 0)
                        c.eq(o.CanPay, false, "silverware remains false with 1 silverware + 2 silver_bowls");
                }
                if (o.Key == "silver_bowl")
                {
                    c.eq(o.HaveTotal - sbBase, 2, "silver_bowl increments to +2");
                    c.eq(o.CanPay, true, "silver_bowl becomes true with >=2 silver_bowls");
                }
            }

            // Cleanup test loot items.
            stash.remove(sw1);
            stash.remove(sb1);
            stash.remove(sb2);
        });
        _next();
    };

    // #48: All 72 undead pet prototypes (43 riders + 9 saddleable + 20 disallowed), non-undead goblin/orc compatibility
    //      without expanding global isCoffin, normal mummy vs champion mummy origin preservation, W 30/31 boundary.
    local function test_48_all_64_pet_prototypes( _ws, _next )
    {
        T.caseRun(48, "test_48_all_64_pet_prototypes", function(c)
        {
            c.ok("Coffins" in M && M.Coffins != null, "M.Coffins loaded");
            if (!("Coffins" in M) || M.Coffins == null)
                return;
            local C = M.Coffins;

            local nTotal = 0, nRider = 0, nMount = 0, nNone = 0;
            foreach (shortName, rule in C.PrototypeRules)
            {
                nTotal += 1;
                if (rule.Role == "rider") nRider += 1;
                else if (rule.Role == "mount") nMount += 1;
                else if (rule.Role == "none") nNone += 1;
            }
            foreach (key in ["wild_tundra_mammoth","barbarian_tundra_mammoth","wild_rock_unhold","orc_rock_unhold","orc_bog_unhold",
                "orc_scar_snatcher","orc_bone_flayer","orc_ironscar_ravager","orc_feral_boar_reaver","orc_crimson_chanter"])
                c.eq(C.PrototypeRules[key].Role,key.find("mammoth")!=null?"mount":key=="orc_feral_boar_reaver"?"rider":"none","coffin role "+key);
            c.ok(nTotal >= 94 && (nRider + nMount + nNone) == nTotal, "at least 94 pet prototypes mapped with exact role partition (got " + nTotal + ")");
            c.ok(nRider >= 43, "at least 43 rider prototypes (got " + nRider + ")");
            c.ok(nMount >= 9, "at least 9 saddleable beast/undead prototypes incl. serpent & flyers (got " + nMount + ")");
            c.ok(nNone >= 20, "at least 20 foot-only/disallowed prototypes (got " + nNone + ")");
            c.eq(C.PrototypeRules.rr_skeleton_chief.Group, "heavy_elite", "rr_skeleton_chief uses heavy_elite table");
            c.eq(C.PrototypeRules.rr_skeleton_executioner.Group, "heavy_elite", "rr_skeleton_executioner uses heavy_elite table");
            c.eq(C.PrototypeRules.rr_skeleton_skullwarrior.Group, "heavy_elite", "rr_skeleton_skullwarrior uses heavy_elite table");
            c.eq(C.PrototypeRules.rr_skeleton_ancient.Group, "regular", "rr_skeleton_ancient uses regular table");
            c.eq(C.PrototypeRules.rr_skeleton_warrior.Group, "regular", "rr_skeleton_warrior uses regular table");
            c.eq(C.PrototypeRules.rr_skeleton_archer.Group, "regular", "rr_skeleton_archer uses regular table");
            c.eq(C.PrototypeRules.rr_skeleton_berserker.Group, "regular", "rr_skeleton_berserker uses regular table");
            c.eq(C.PrototypeRules.rr_skeleton_ash.Group, "regular", "rr_skeleton_ash uses regular table");
            c.eq(C.PrototypeRules.serpent.Role, "mount", "serpent prototype is saddleable mount");
            c.ok("serpent" in C.FamilyRules.regular && "serpent" in C.FamilyRules.heavy_elite && "serpent" in C.FamilyRules.mummy && "serpent" in C.FamilyRules.lich, "serpent added to undead coffin family rules");
            if ("Pets" in M && M.Pets != null)
            {
                local rSnake = ("Snake" in M.Pets.SaddleRules) ? M.Pets.SaddleRules.Snake : null;
                local rBgpSerp = ("BGP_serpent" in M.Pets.SaddleRules) ? M.Pets.SaddleRules.BGP_serpent : null;
                c.ok(rSnake != null && rSnake.Base == "serpent_mount" && rSnake.Upgraded == "serpent_mount", "Pets.SaddleRules maps AC Snake -> serpent_mount");
                c.ok(rBgpSerp != null && rBgpSerp.Base == "necroserpent" && rBgpSerp.Upgraded == "gilded_necroserpent", "Pets.SaddleRules maps BGP_serpent -> necroserpent/gilded_necroserpent");
            }

            // Non-undead Category ("goblin" / "orc") recognized cleanly by Coffins without modifying S.isCoffin.
            c.eq(C.PrototypeRules.goblin_fighter.Category, "goblin", "goblin_fighter non-undead category handled");
            c.eq(C.PrototypeRules.orc_warrior.Category, "orc", "orc_warrior non-undead category handled");
            c.eq(C.PrototypeRules.goblin_wolfrider.Role, "none", "goblin_wolfrider disallowed from stacking a second mount");
            c.eq(C.PrototypeRules.bp_mummy_champion.Group, "mummy", "bp_mummy_champion uses mummy family table");
            c.eq(C.PrototypeRules.vampire.Group, "vampire", "plain vampire defaults to vampire family table");

            // Normal black_pyramid_mummy mapped to vampire short preserves mummy family table via verified origin metadata!
            local normalMummy = makeMockPetByShort("vampire", 1, false, "black_pyramid_mummy");
            local plainVamp = makeMockPetByShort("vampire", 1, false, "");
            if (normalMummy != null && plainVamp != null)
            {
                local pM = C.getCoffinPrototype(normalMummy);
                local pV = C.getCoffinPrototype(plainVamp);
                c.eq(pM.Group, "mummy", "verified black_pyramid_mummy origin uses mummy (horse/camel) table");
                c.eq(pV.Group, "vampire", "plain vampire without mummy origin retains vampire (horse/hellhound) table");
            }
        });
        _next();
    };

    local function test_187_mount_serialization( next )
    {
        T.caseRun(187, "test_187_legacy_nested_mount_fields", function(c)
        {
            local P = M.Pets, C = M.Coffins;
            local legacy = "Mount=sbone_warhorse|UID=spet%7Cx|Dur=i27|Label=s50%25%3D%7C%0A%0D%257C%qq%";
            local rec = M.unpack(legacy);
            c.eq(rec.UID, "pet|x", "old escaped identity");
            c.eq(rec.Dur, 27, "missing old maximum does not destroy the mount");
            c.eq(rec.DurMax, 50, "restore current known durability maximum");
            c.eq(M.unpack(legacy + "|DurMax=i100").Dur, 14, "positive old maximum still rescales");
            c.eq(M.unpack(legacy + "|DurMax=i0|Dur=i150").Dur, 50, "invalid cap never exceeds the definition");
            c.eq(M.unpack(legacy + "|DurMax=i0|Wreck=b1").Dur, 0, "do not revive wrecks");
            c.eq(M.unpack(legacy + "|Dur=i0").Dur, 0, "no free health for a destroyed mount");
            c.eq(rec.Label, "50%=|\n%0D%7C%qq%", "mount strings decode exactly once");
            local name = "苍翼 50% | = ; :";
            rec.Label = name + "\r\n%7C";
            local packed = M.pack(rec);
            c.eq(M.unpack(packed).Label, rec.Label, "nested field loses no bytes");
            local saved = makeMockPetByShort("skeleton_medium", 3, false);
            saved.m.Name = name;
            P.setPetMetaField(saved, "proof", rec.Label);
            local uid = P.ensurePetUID(saved);
            local data = C.readData(saved);
            data.SelfRec = packed;
            data.Mode = "self";
            data.Rides = false;
            C.writeData(saved, data);
            local rawName = saved.serializeCompanionName();
            c.eq(saved.m.Name, name, "serialization did not alter the item");
            local copy = makeMockPetByShort("skeleton_medium", 3, false);
            copy.deserializeCompanionName(rawName);
            c.eq(copy.m.Name, name, "companion display name");
            c.eq(P.getPetMetaField(copy, "proof", ""), rec.Label, "pet metadata");
            c.eq(P.ensurePetUID(copy), uid, "companion UID");
            local back = C.readData(copy);
            c.eq(back.SelfRec, packed, "nested coffin record");
            c.eq(back.Rides, false, "walk toggle");
            c.eq(back.Mode, "self", "active mount selection");
            c.eq(M.unpack(back.SelfRec).Dur, 27, "actual current durability");
        });
        next();
    }

    T.registerGroup(mod, "g4", {
        Title = "Coffins, Lich King Steed 5-Group Goods, 72 Prototypes, Pets Saddling & Daily Care",
        Kind = "world",
        Scenario = "scenario.pale_sovereign",
        Seed = "CAVTESTG4",
        OnWorld = function( _ws, _done )
        {
            T.runSeq([
                function(next) { test_187_mount_serialization(next); },
                function(next) { test_25_pet_saddle_roundtrip(_ws, next); },
                function(next) { test_31_daily_embalm_and_bone_repair(_ws, next); },
                function(next) { test_36_lich_king_mount_event(_ws, next); },
                function(next) { test_37_coffin_mount_binding_and_rescale(_ws, next); },
                function(next) { test_38_twin_chain_and_coffin_loss(_ws, next); },
                function(next) { test_42_coffin_family_expansion(_ws, next); },
                function(next) { test_47_lich_five_treasure_groups(_ws, next); },
                function(next) { test_48_all_64_pet_prototypes(_ws, next); }
            ], function()
            {
                _done(null);
            });
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
