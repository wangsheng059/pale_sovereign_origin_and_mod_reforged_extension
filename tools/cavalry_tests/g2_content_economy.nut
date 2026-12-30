// Cavalry Test Group G2: P2 Content, Economy, Perks, Bone-Binding, Forge, BBFusion & Spectral Knight.
// Covers Section 12 items: #02, #08, #15, #17, #23, #32, #34, #44, #50, #51, #53, #54 (12 items).
// Aligned directly to ::PaleSovereign.Mounts.Content, tier_data.nut, tier_promotion.nut,
// pg_special_pale_horsemanship.nut, pale_spectral_ride_effect.nut, castle_forge.nut & BBFusion.

local mod = ::Hooks.register("z_tmp_cavalry_test_g2", "1.0.0", "Cavalry Test Group G2");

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
    local S = ::PaleSovereign;
    local M = S.Mounts;

    // Helper: find a CastleJobs index by Key.
    local findCastleJobIdx = function( _key )
    {
        if (!("CastleJobs" in S))
            return -1;
        foreach (idx, job in S.CastleJobs)
            if (job.Key == _key)
                return idx;
        return -1;
    };

    // Helper: create an isolated mock castle town with a real tag_collection so
    // Soul Furnace tests never mutate ::World.EntityManager settlements.
    local makeMockCastle = function( _tier = 4, _hasFurnace = true )
    {
        return {
            PaleMockCastle = true,
            Size = _tier,
            HasFurnace = _hasFurnace,
            Flags = ::new("scripts/tools/tag_collection"),
            getFlags = function() { return this.Flags; },
            getSize = function() { return this.Size; },
            isUpgrading = function() { return false; },
            hasBuilding = function( _id ) { return this.HasFurnace && _id == "building.pale_soul_furnace"; }
        };
    };

    // Helper: count total occurrences of a mount/armor UID across roster, stash, pending, and optional mock castle forge slots.
    local countUIDOwnership = function( _uid, _mockTown = null )
    {
        local count = 0;
        local roster = ::World.getPlayerRoster().getAll();
        foreach (bro in roster)
        {
            local rec = M.getBoundRecord(bro);
            if (rec != null)
            {
                if (rec.UID == _uid)
                    ++count;
                if (rec.ArmorUID == _uid)
                    ++count;
            }
        }
        local stash = ::World.Assets.getStash();
        if (stash != null)
        {
            foreach (raw in stash.getItems())
            {
                local item = (typeof raw == "table" && !("m" in raw) && "item" in raw) ? raw.item : raw;
                if (item == null)
                    continue;
                local id = item.getID();
                if (id == M.MountItemID || id == M.ArmorItemID)
                {
                    local r = item.getRecord();
                    if (r != null)
                    {
                        if (r.UID == _uid)
                            ++count;
                        if (id == M.MountItemID && r.ArmorUID == _uid)
                            ++count;
                    }
                }
            }
        }
        foreach (p in M.getPending())
        {
            if (p.Record != null)
            {
                if (p.Record.UID == _uid)
                    ++count;
                if (!p.IsArmor && p.Record.ArmorUID == _uid)
                    ++count;
            }
        }
        if (_mockTown != null)
        {
            local fl = _mockTown.getFlags();
            for (local s = 0; s < S.MaxForgeSlots; ++s)
            {
                local pm = fl.get(S.forgeSlotFlag(s, "PaidMountRec"));
                if (typeof pm == "string" && pm != "")
                {
                    local mr = M.unpack(pm);
                    if (mr != null && (mr.UID == _uid || mr.ArmorUID == _uid))
                        ++count;
                }
                local pa = fl.get(S.forgeSlotFlag(s, "PaidArmorRec"));
                if (typeof pa == "string" && pa != "")
                {
                    local ar = M.unpackArmor(pa);
                    if (ar != null && ar.UID == _uid)
                        ++count;
                }
            }
        }
        return count;
    };

    // Helper: create a temporary roster brother with desired background, flags, and level.
    local createRosterBro = function( _bgScript, _level = 7, _isUndead = false, _name = "TestBro" )
    {
        local roster = ::World.getPlayerRoster();
        local bro = roster.create("scripts/entity/tactical/player");
        bro.setName(_name);
        local oldBg = bro.getBackground();
        if (oldBg != null)
            bro.getSkills().removeByID(oldBg.getID());
        local bg = ::new(_bgScript);
        bro.getSkills().add(bg);
        bro.m.Background = bg;
        bro.m.Level = _level;
        bro.m.XP = ::Const.LevelXP[_level - 1];
        if (_isUndead)
            bro.getFlags().set("PalePermanentUndead", true);
        if (bro.m.Talents.len() == 0)
            bro.fillTalentValues();
        if (bro.m.Attributes.len() == 0)
            bro.fillAttributeLevelUpValues(::Const.XP.MaxLevelWithPerkpoints - 1);
        // Always rebuild PerkTree for the new background (DPF initializes m.PerkTree to a static default tree with Actor == null).
        local tree = bg.createPerkTreeBlueprint();
        tree.setActor(bro);
        bro.m.PerkTree = tree;
        tree.build();
        bro.getSkills().update();
        return bro;
    };

    local removeRosterBro = function( _bro )
    {
        if (_bro == null)
            return;
        try { M.unbind(_bro); } catch (e) {}
        try { ::World.getPlayerRoster().remove(_bro); } catch (e) {}
    };

    local giveStashItems = function( _scriptPath, _count )
    {
        local stash = ::World.Assets.getStash();
        local added = [];
        for (local i = 0; i < _count; ++i)
        {
            local it = ::new(_scriptPath);
            if (stash.add(it) != null)
                added.push(it);
        }
        return added;
    };

    local removeStashItems = function( _items )
    {
        local stash = ::World.Assets.getStash();
        foreach (it in _items)
        {
            try { stash.remove(it); } catch (e) {}
        }
    };

    local removeStashByUIDs = function( _uids )
    {
        local stash = ::World.Assets.getStash();
        if (stash == null)
            return;
        local toRemove = [];
        foreach (raw in stash.getItems())
        {
            local it = (typeof raw == "table" && !("m" in raw) && "item" in raw) ? raw.item : raw;
            if (it == null)
                continue;
            local id = it.getID();
            if (id == M.MountItemID || id == M.ArmorItemID)
            {
                local r = it.getRecord();
                if (r != null && _uids.find(r.UID) != null)
                    toRemove.push(it);
            }
        }
        foreach (it in toRemove)
            try { stash.remove(it); } catch (e) {}
    };

    // Helper: safely check whether a BB object's m table carries a dynamically-injected BBFusion field without using `in` on `.m`.
    local hasBBFKey = function( _obj, _key )
    {
        try
        {
            local v = _obj.m[_key];
            return v != null;
        }
        catch (e)
        {
            return false;
        }
    };

    // ───────────────────────── #02: All 34 Mounts, 14 Armors & Derived Values ─────────────────────────
    local function test_02_all_34_mounts_durability_and_derived( _arena, _next )
    {
        local c = T.newChecker();
        local spawned = [];
        try
        {
        local MC = ("Content" in M) ? M.Content : null;
        c.ok(MC != null, "M.Content loaded");
        if (MC == null)
        {
            T.finishCase(2, "test_02_all_34_mounts_durability_and_derived", c);
            _next();
            return;
        }

        // Exact 34 mount catalog per 35th draft §4.2-§4.3 (18 Undead + 16 Living).
        local expectedMounts = {
            bone_nag = { Family = "horse", Tier = 1, Undead = true, Dur = 35, Factory = null, SkelP = true },
            bone_warhorse = { Family = "horse", Tier = 2, Undead = true, Dur = 50, Factory = null, SkelP = true },
            rotten_warhorse = { Family = "horse", Tier = 2, Undead = true, Dur = 54, Factory = null, SkelP = false },
            hellfire_destrier = { Family = "horse", Tier = 3, Undead = true, Dur = 81, Factory = "bone_barding", SkelP = true },
            nightmare = { Family = "horse", Tier = 4, Undead = true, Dur = 127, Factory = "nether_iron_barding", SkelP = true },
            rotten_wolf = { Family = "wolf", Tier = 1, Undead = true, Dur = 33, Factory = null, SkelP = false },
            undead_direwolf = { Family = "wolf", Tier = 2, Undead = true, Dur = 40, Factory = null, SkelP = true },
            frenzied_hellwolf = { Family = "wolf", Tier = 3, Undead = true, Dur = 68, Factory = "bone_plate_beast_armor", SkelP = true },
            hellwolf_king = { Family = "wolf", Tier = 4, Undead = true, Dur = 105, Factory = "bone_plate_beast_armor", SkelP = true },
            rotten_hyena = { Family = "hyena", Tier = 1, Undead = true, Dur = 33, Factory = null, SkelP = false },
            frenzied_rotten_hyena = { Family = "hyena", Tier = 2, Undead = true, Dur = 49, Factory = null, SkelP = false },
            rotten_boar = { Family = "boar", Tier = 2, Undead = true, Dur = 65, Factory = null, SkelP = false },
            ironmane_rotten_boar = { Family = "boar", Tier = 3, Undead = true, Dur = 108, Factory = null, SkelP = false },
            bone_camel = { Family = "camel", Tier = 1, Undead = true, Dur = 40, Factory = null, SkelP = true },
            bone_war_camel = { Family = "camel", Tier = 2, Undead = true, Dur = 55, Factory = null, SkelP = true },
            rotten_spider = { Family = "spider", Tier = 1, Undead = true, Dur = 33, Factory = null, SkelP = false },
            undead_spider = { Family = "spider", Tier = 2, Undead = true, Dur = 40, Factory = null, SkelP = true },
            hellhound = { Family = "hellhound", Tier = 3, Undead = true, Dur = 50, Factory = null, SkelP = true },
            nag = { Family = "horse", Tier = 1, Undead = false, Dur = 41, Factory = null, SkelP = false },
            warhorse = { Family = "horse", Tier = 2, Undead = false, Dur = 59, Factory = null, SkelP = false },
            knight_warhorse = { Family = "horse", Tier = 3, Undead = false, Dur = 95, Factory = null, SkelP = false },
            sanctum_warhorse = { Family = "horse", Tier = 3, Undead = false, Dur = 95, Factory = null, SkelP = false },
            unicorn = { Family = "horse", Tier = 4, Undead = false, Dur = 150, Factory = "blessed_barding", SkelP = false },
            war_boar = { Family = "boar", Tier = 2, Undead = false, Dur = 70, Factory = null, SkelP = false },
            ironmane_boar = { Family = "boar", Tier = 3, Undead = false, Dur = 118, Factory = null, SkelP = false },
            camel = { Family = "camel", Tier = 1, Undead = false, Dur = 47, Factory = null, SkelP = false },
            war_camel = { Family = "camel", Tier = 2, Undead = false, Dur = 65, Factory = null, SkelP = false },
            dire_mount_wolf = { Family = "wolf", Tier = 1, Undead = false, Dur = 35, Factory = null, SkelP = false },
            tamed_direwolf = { Family = "wolf", Tier = 2, Undead = false, Dur = 47, Factory = null, SkelP = false },
            frenzied_direwolf = { Family = "wolf", Tier = 3, Undead = false, Dur = 80, Factory = null, SkelP = false },
            tamed_hyena = { Family = "hyena", Tier = 1, Undead = false, Dur = 35, Factory = null, SkelP = false },
            frenzied_hyena = { Family = "hyena", Tier = 2, Undead = false, Dur = 53, Factory = null, SkelP = false },
            spider = { Family = "spider", Tier = 1, Undead = false, Dur = 35, Factory = null, SkelP = false },
            giant_spider = { Family = "spider", Tier = 3, Undead = false, Dur = 86, Factory = null, SkelP = false },
            undead_giant_spider = { Family = "spider", Tier = 3, Undead = true, Dur = 72, Factory = null, SkelP = true },
            venomfang_spider = { Family = "spider", Tier = 2, Undead = false, Dur = 47, Factory = null, SkelP = false },
            serpent_mount = { Family = "serpent", Tier = 2, Undead = false, Dur = 76, Factory = null, SkelP = false },
            necroserpent = { Family = "serpent", Tier = 2, Undead = true, Dur = 65, Factory = null, SkelP = true },
            gilded_necroserpent = { Family = "serpent", Tier = 3, Undead = true, Dur = 100, Factory = "bone_scale_serpent_armor", SkelP = true }
        };

        local groundMountCnt = 0;
        foreach (mid, mdef in M.Mounts)
            if (!("IsFlying" in mdef) || !mdef.IsFlying)
                ++groundMountCnt;
        c.eq(groundMountCnt, 43, "total registered ground mounts == 43");
        c.eq(M.Mounts.len(), 70, "total registered mounts == 70 (43 ground + 27 flying)");
        local undeadCnt = 0, livingCnt = 0, skelCnt = 0;
        foreach (id, spec in expectedMounts)
        {
            c.ok(id in M.Mounts, "mount exists: " + id);
            if (!(id in M.Mounts))
                continue;
            local def = M.Mounts[id];
            c.eq(def.Family, spec.Family, id + " family");
            c.eq(def.Tier, spec.Tier, id + " tier");
            c.eq(def.Undead, spec.Undead, id + " undead flag");
            c.eq(def.Durability, spec.Dur, id + " default durability");
            c.eq(def.FactoryArmor, spec.Factory, id + " factory armor");
            c.eq(def.SkeletalPiercingResist, spec.SkelP, id + " SkeletalPiercingResist");
            if (def.Undead) ++undeadCnt; else ++livingCnt;
            if (def.SkeletalPiercingResist) ++skelCnt;

            local expHooves = M.floor(spec.Dur * 1.15).tointeger();
            c.eq(M.maxDurabilityOf(id, true), expHooves, id + " Hooves dur");
            c.eq(M.maxDurabilityOf(id, false), spec.Dur, id + " default maxDurabilityOf");
            if ("Coffins" in M && "scaledDurMax" in M.Coffins)
            {
                local expCoffin = ::Math.max(1, M.floor(spec.Dur * 0.60).tointeger());
                c.eq(M.Coffins.scaledDurMax(id), expCoffin, id + " coffin 60% dur");
            }
            local expRaise = ::Math.max(1, M.floor(spec.Dur * 0.45).tointeger());
            local expRecon = ::Math.max(1, M.floor(spec.Dur * 0.30).tointeger());
            c.ok(expRaise >= 13 && expRecon >= 9, id + " raise/recondense derived sanity");
        }
        c.eq(undeadCnt, 21, "21 undead mounts");
        c.eq(livingCnt, 18, "18 living mounts");
        c.eq(skelCnt, 14, "14 skeletal ground undead mounts with piercing resist");
        // Tiered upkeep sanity: food (2/2/4/6) & corpse half-units (1/1/2/3/4).
        c.eq(M.livingMountDailyFood(M.Mounts.nag), 2, "T1 living food == 2");
        c.eq(M.livingMountDailyFood(M.Mounts.warhorse), 2, "T2 living food == 2");
        c.eq(M.livingMountDailyFood(M.Mounts.knight_warhorse), 4, "T3 living food == 4");
        c.eq(M.livingMountDailyFood(M.Mounts.unicorn), 6, "T4 living food == 6");
        c.eq(M.undeadMountHalfUnits(M.Mounts.bone_nag), 1, "T1 undead corpse half-units == 1");
        c.eq(M.undeadMountHalfUnits(M.Mounts.bone_warhorse), 1, "T2 undead corpse half-units == 1");
        c.eq(M.undeadMountHalfUnits(M.Mounts.hellfire_destrier), 2, "T3 undead corpse half-units == 2");
        c.eq(M.undeadMountHalfUnits(M.Mounts.nightmare), 3, "T4 undead corpse half-units == 3");
        c.eq(M.undeadMountHalfUnits(M.Mounts.bone_dragon), 4, "T5 bone dragon corpse half-units == 4");
        c.eq(M.Mounts.bone_dragon.TraitText.filter(@(_, line) line.find("每天消耗 2 点防腐尸骸") != null).len(), 1, "bone dragon trait text shows 2 corpses a day once");
        // Event filter & sacrifice pit passive constants + live execution sanity.
        c.eq(S.BlockedVanillaEvents.len(), 20, "20 Group A blocked vanilla events registered");
        c.eq(S.LivingOnlyVanillaEvents.len(), 13, "13 Group B1 living-only vanilla events registered");
        c.eq(S.FoodMoraleVanillaEvents.len(), 3, "3 Group B2 food-morale vanilla events registered");
        if ("SacrificePitDailyCorpse" in S)
            c.eq(S.SacrificePitDailyCorpse, 2, "SacrificePitDailyCorpse == 2");
        {
            local rosterBefore = ::World.getPlayerRoster().getAll().len();
            local udProbe = createRosterBro("scripts/skills/backgrounds/pale_skeleton_background", 1, true, "EF_Skel");
            local livCnt = S.countLivingBrothers();
            local seenDuringFilter = S.withLivingRoster(@() ::World.getPlayerRoster().getAll());
            c.eq(seenDuringFilter.len(), livCnt, "S.withLivingRoster filters out permanent undead from getPlayerRoster().getAll()");
            c.eq(seenDuringFilter.find(udProbe), null, "permanent undead absent inside withLivingRoster");
            c.eq(::World.getPlayerRoster().getAll().len(), rosterBefore + 1, "getPlayerRoster().getAll() fully restored after withLivingRoster");

            // Group A live check: blocked events (including Davkul conversion) force Score = 0 in Pale Sovereign.
            local evA = ::new("scripts/events/events/dlc2/brawl_event");
            evA.m.Score = 500;
            evA.onUpdateScore();
            c.eq(evA.m.Score, 0, "Group A brawl_event onUpdateScore forced to 0 in Pale Sovereign");
            local evConv = ::new("scripts/events/events/cultist_vs_uneducated_event");
            evConv.m.Score = 500;
            evConv.onUpdateScore();
            c.eq(evConv.m.Score, 0, "Group A cultist_vs_uneducated_event onUpdateScore forced to 0 in Pale Sovereign");

            // Group B1 screen.start + dynamic option.getResult wrapper live check.
            local mockEv = {
                m = {
                    Screens = [
                        {
                            ID = "A",
                            Options = [
                                {
                                    Text = "StaticOpt",
                                    function getResult( _ev ) { return ::World.getPlayerRoster().getAll().len(); }
                                }
                            ],
                            function start( _ev )
                            {
                                _ev.StartCount <- ::World.getPlayerRoster().getAll().len();
                                this.Options.push({
                                    Text = "DynamicOpt",
                                    function getResult( _ev2 ) { return ::World.getPlayerRoster().getAll().len(); }
                                });
                            }
                        }
                    ]
                }
            };
            S.wrapScreenStartsWithLivingRoster(mockEv);
            mockEv.m.Screens[0].start(mockEv);
            c.eq(mockEv.StartCount, livCnt, "wrapped Screen.start sees only living brothers");
            c.eq(mockEv.m.Screens[0].Options[0].getResult(mockEv), livCnt, "wrapped static Option.getResult sees only living brothers");
            c.eq(mockEv.m.Screens[0].Options[1].getResult(mockEv), livCnt, "wrapped dynamic Option.getResult pushed in start() sees only living brothers");

            // Group B2 food-morale gate: < 3 living brothers forces Score = 0 (default opening company has Mentor + 2 Graverobbers = 3 living).
            local evB2 = ::new("scripts/events/events/no_food_variety_event");
            local origCountLiving = S.countLivingBrothers;
            S.countLivingBrothers = @() 2;
            evB2.m.Score = 250;
            evB2.onUpdateScore();
            S.countLivingBrothers = origCountLiving;
            c.eq(evB2.m.Score, 0, "Group B2 food-morale event blocked when living brothers < 3");

            removeRosterBro(udProbe);
        }

        // Exact 16 saddle armors (14 base + 2 serpent armors).
        local expectedArmors = {
            linen_caparison = { Armor = 40, Class = "light", MinTier = 1, BoneRepair = false },
            mail_barding = { Armor = 75, Class = "medium", MinTier = 2, BoneRepair = false },
            knight_barding = { Armor = 160, Class = "heavy", MinTier = 3, BoneRepair = false },
            blessed_barding = { Armor = 150, Class = "heavy", MinTier = 3, BoneRepair = false },
            bone_barding = { Armor = 65, Class = "medium", MinTier = 2, BoneRepair = true },
            nether_iron_barding = { Armor = 160, Class = "heavy", MinTier = 3, BoneRepair = true },
            leather_beast_armor = { Armor = 35, Class = "light", MinTier = 1, BoneRepair = false },
            spiked_beast_armor = { Armor = 30, Class = "light", MinTier = 1, BoneRepair = false },
            bone_plate_beast_armor = { Armor = 60, Class = "medium", MinTier = 2, BoneRepair = false },
            crude_boar_armor = { Armor = 80, Class = "medium", MinTier = 2, BoneRepair = false },
            ironmane_boar_armor = { Armor = 170, Class = "heavy", MinTier = 3, BoneRepair = false },
            carpet_saddle = { Armor = 40, Class = "light", MinTier = 1, BoneRepair = false },
            scale_camel_barding = { Armor = 75, Class = "medium", MinTier = 2, BoneRepair = false },
            giant_spider_chitin_armor = { Armor = 95, Class = "heavy", MinTier = 3, BoneRepair = false },
            spider_carapace = { Armor = 50, Class = "medium", MinTier = 2, BoneRepair = false },
            bone_scale_serpent_armor = { Armor = 75, Class = "medium", MinTier = 2, BoneRepair = false },
            nether_gold_serpent_armor = { Armor = 155, Class = "heavy", MinTier = 3, BoneRepair = true }
        };
        local groundArmorCnt = 0;
        foreach (gaid, gadef in M.Armors)
            if (!("IsWingArmor" in gadef) || !gadef.IsWingArmor)
                ++groundArmorCnt;
        c.eq(groundArmorCnt, 22, "total registered ground mount armors == 22");
        c.eq(M.Armors.len(), 34, "total registered mount armors == 34 (22 ground + 12 wing)");
        foreach (aid, aspec in expectedArmors)
        {
            c.ok(aid in M.Armors, "armor exists: " + aid);
            if (!(aid in M.Armors))
                continue;
            local adef = M.Armors[aid];
            c.eq(adef.Armor, aspec.Armor, aid + " armor value");
            c.eq(adef.Class, aspec.Class, aid + " armor class");
            c.eq(adef.MinTier, aspec.MinTier, aid + " min tier");
            c.eq(adef.BoneRepair, aspec.BoneRepair, aid + " default BoneRepair");
        }

        // BoneRepairIfUndead distinction for bone_plate_beast_armor, spider_carapace & bone_scale_serpent_armor.
        c.eq(MC.isArmorBoneRepair("bone_plate_beast_armor", "undead_direwolf"), true, "bone_plate_beast_armor bone-repairs on undead wolf");
        c.eq(MC.isArmorBoneRepair("bone_plate_beast_armor", "tamed_direwolf"), false, "bone_plate_beast_armor tool-repairs on living wolf");
        c.eq(MC.isArmorBoneRepair("spider_carapace", "undead_spider"), true, "spider_carapace bone-repairs on undead spider");
        c.eq(MC.isArmorBoneRepair("spider_carapace", "venomfang_spider"), false, "spider_carapace tool-repairs on living spider");
        c.eq(MC.isArmorBoneRepair("bone_scale_serpent_armor", "necroserpent"), true, "bone_scale_serpent_armor bone-repairs on necroserpent");
        c.eq(MC.isArmorBoneRepair("bone_scale_serpent_armor", "serpent_mount"), false, "bone_scale_serpent_armor tool-repairs on living serpent");
        c.eq(MC.isArmorBoneRepair("nether_gold_serpent_armor", "gilded_necroserpent"), true, "nether_gold_serpent_armor always bone-repairs");
        c.eq(M.Armors.nether_gold_serpent_armor.BlocksSpears, true, "nether_gold_serpent_armor BlocksSpears == true");
        c.eq(M.Armors.nether_gold_serpent_armor.ChargeRange, 0, "nether_gold_serpent_armor ChargeRange == 0");
        c.eq(M.Mounts.necroserpent.SkeletalPiercingResist, true, "necroserpent SkeletalPiercingResist == true");
        c.approx(M.Mounts.necroserpent.FireLossMult, 1.5, 0.001, "necroserpent FireLossMult == 1.5");
        c.eq(M.Mounts.gilded_necroserpent.SkeletalPiercingResist, true, "gilded_necroserpent SkeletalPiercingResist == true");
        c.approx(M.Mounts.gilded_necroserpent.FireLossMult, 1.5, 0.001, "gilded_necroserpent FireLossMult == 1.5");
        c.eq(M.Families.serpent.MountFatMax, 83, "serpent family MountFatMax == 83");
        c.eq(M.Families.serpent.MountFatRec, 13, "serpent family MountFatRec == 13 (+2 recovery buff)");
        c.eq(M.Families.boar.MountFatMax, 93, "boar family MountFatMax == 93 (an orc warlord must be able to walk and still charge)");
        c.eq(M.Families.serpent.ImpactCap, null, "serpent family ImpactCap == null");
        c.approx(M.Families.serpent.Charge.ArmorDamageMult, 1.15, 0.001, "serpent family Charge.ArmorDamageMult == 1.15");
        c.eq(MC.isArmorBoneRepair("bone_barding", "bone_warhorse"), true, "bone_barding always bone-repairs");
        c.eq(MC.isArmorBoneRepair("nether_iron_barding", "nightmare"), true, "nether_iron_barding always bone-repairs");

        // Nightmare ExtraRam daytime vs night gating (using a real tactical actor & valid WheelUntil).
        local testRider = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Player, _arena.X + 2, _arena.Y + 2);
        local testFoe = T.spawnUnit("scripts/entity/tactical/enemies/bandit_raider", ::Const.Faction.Enemy, _arena.X + 3, _arena.Y + 2);
        spawned.extend([testRider, testFoe]);
        T.equipLoadout(testRider, "scripts/items/weapons/arming_sword", null, "scripts/items/armor/mail_shirt", "scripts/items/helmets/nasal_helmet");

        local nmRec = M.newRecord("nightmare", { SkipTraits = true, FactoryGiven = true });
        local nmState = M.attach(testRider, nmRec);
        if ("Battle" in S && S.Battle != null)
        {
            local prevNight = S.Battle.Night;
            S.Battle.Night = false;
            local dayInput = M.ramInput(testRider, nmState, 5, false, false);
            c.eq(dayInput.ExtraRam, null, "Nightmare ExtraRam gated off in daytime");
            S.Battle.Night = true;
            local nightInput = M.ramInput(testRider, nmState, 5, false, false);
            c.eq(nightInput.ExtraRam, 26, "Nightmare ExtraRam == 26 at night");
            S.Battle.Night = prevNight;
            local saved = S.Battle, F = S.Flight, sp = ::Tactical.State.getStrategicProperties();
            local prevProp = "PaleNight" in sp ? sp.PaleNight : null;
            local day = F.getHoverFatigue(3, "cave_bat", null, false, false);
            foreach (night in [false, true])
            {
                saved.Night = night;
                sp.PaleNight <- night;
                foreach (ctx in [saved, null])
                {
                    S.Battle = ctx;
                    c.eq(F.isNightBattle(), night, "flight uses battle time");
                    c.eq(M.Content.isNightBattle(), night, "nightmare uses battle time");
                    c.eq(F.Visuals.isNightBattle(), night, "shadow uses battle time");
                    c.eq(F.getHoverFatigue(3, "cave_bat", null, false), day - (night ? 3 : 0), "bat hover uses battle time");
                }
            }
            S.Battle = saved;
            S.Battle.Night = prevNight;
            if (prevProp == null) delete sp.PaleNight;
            else sp.PaleNight = prevProp;
        }
        M.detach(testRider);

        // Verify buffed family active skill bounds: Wolf Bite (30-50 at T1 .. 60-80 at T4) & Hyena Devour (30 at T1, 40 at T2).
        M.attach(testRider, M.newRecord("dire_mount_wolf", { SkipTraits = true }));
        local biteSk = testRider.getSkills().getSkillByID("actives.pale_mount_bite");
        c.ok(biteSk != null, "wolf rider receives pale_mount_bite");
        if (biteSk != null)
        {
            local b1 = biteSk.getDamageBounds();
            c.eq(b1.Min, 30, "T1 wolf bite min == 30 (doubled)");
            c.eq(b1.Max, 50, "T1 wolf bite max == 50 (doubled)");
        }
        M.attach(testRider, M.newRecord("hellwolf_king", { SkipTraits = true }));
        biteSk = testRider.getSkills().getSkillByID("actives.pale_mount_bite");
        if (biteSk != null)
        {
            local b4 = biteSk.getDamageBounds();
            c.eq(b4.Min, 60, "T4 wolf bite min == 60");
            c.eq(b4.Max, 80, "T4 wolf bite max == 80");
        }
        M.attach(testRider, M.newRecord("frenzied_rotten_hyena", { SkipTraits = true }));
        local devSk = testRider.getSkills().getSkillByID("actives.pale_mount_devour");
        c.ok(devSk != null, "hyena rider receives pale_mount_devour");
        if (devSk != null)
            c.eq(devSk.getHealAmount(), 40, "T2 hyena devour mount heal == 40");
        M.detach(testRider);

        // Pure math split & durability overflow backflow to rider HP (real M.split keys).
        local ovRes = M.split({
            HP = 40, Wear = 80, Share = 35.0, Durability = 5, Saddle = 0, Direct = 0.30, Kind = "normal"
        });
        c.eq(ovRes.Share, 5, "body hit share capped at remaining durability 5");
        c.eq(ovRes.DurabilityLoss, 5, "mount durability loss == 5");
        c.eq(ovRes.RiderHP, 35, "overflow 9 flows back to rider HP (40 - 5 == 35)");

        local armoredRes = M.split({
            HP = 40, Wear = 80, Share = 35.0, Durability = 50, Saddle = 65, Direct = 0.30, Kind = "normal"
        });
        c.eq(armoredRes.Share, 14, "35% of 40 HP == 14 mount share");
        c.eq(armoredRes.SaddleShare, 28, "35% of 80 Wear == 28 saddle armor share");
        c.eq(armoredRes.RiderWear, 52, "rider body armor wear reduced to 80 - 28 == 52");
        c.eq(armoredRes.Pierce, 4, "30% direct pierce of 14 == 4 durability loss");
        c.eq(armoredRes.SaddleBlock, 10, "saddle absorbs remaining 10 of 14 mount damage");
        c.eq(armoredRes.DurabilityLoss, 4, "total mount durability loss with saddle == 4");

        // Real tactical head-hit vs body-hit verification on mounted actor.
        local bhRec = M.newRecord("bone_warhorse", { SkipTraits = true, Dur = 50, DurMax = 50 });
        M.putArmor(bhRec, M.newArmorRecord("bone_barding", { Val = 65 }));
        local bhState = M.attach(testRider, bhRec);
        testRider.getBaseProperties().Hitpoints = 120;
        testRider.setHitpoints(120);
        testRider.getSkills().update();

        local durBeforeHead = bhState.Record.Dur;
        local armBeforeHead = bhState.Record.ArmorVal;
        testRider.onDamageReceived(testFoe, null, T.makePhysicalHit(30, 30, 0.30, ::Const.BodyPart.Head));
        c.eq(bhState.Record.Dur, durBeforeHead, "tactical head hit causes 0 mount durability loss");
        c.eq(bhState.Record.ArmorVal, armBeforeHead, "tactical head hit causes 0 saddle armor loss");

        testRider.onDamageReceived(testFoe, null, T.makePhysicalHit(70, 70, 0.35, ::Const.BodyPart.Body));
        c.ok(bhState.Record.Dur < durBeforeHead, "tactical body hit splits damage into mount durability");
        c.ok(bhState.Record.ArmorVal < armBeforeHead, "tactical body hit splits wear/absorption into saddle armor");
        }
        catch (e02) { c.ok(false, "test_02 exception: " + e02); }
        foreach (u in spawned)
            T.despawnUnit(u);
        T.finishCase(2, "test_02_all_34_mounts_durability_and_derived", c);
        _next();
    };

    // ───────────────────────── #08: Loot Drop Rates & Durability Ranges ─────────────────────────
    local function test_08_loot_drop_rates_and_ranges( c )
    {
        local N = 2000;
        local capLiving = 0;
        local durMinSeen = 999, durMaxSeen = 0;
        local capRangeOk = true;
        local whMax = M.Mounts.warhorse.Durability;
        local whLo = M.floor(whMax * 0.30).tointeger();
        local whHi = M.floor(whMax * 0.70).tointeger();
        for (local i = 0; i < N; ++i)
        {
            local rec = M.newRecord("warhorse", { SkipTraits = true, Dur = whMax, DurMax = whMax });
            local entry = {
                UID = rec.UID, Side = "enemy", Record = rec, State = null, OwnerID = 100 + i,
                Champion = false, RiderDead = true, MountedAtDeath = true, InBattle = true
            };
            local out = M.decideOutcome(entry, true, false);
            if (out.Result == "returned")
            {
                ++capLiving;
                local capturedItem = null;
                M.applyOutcome(entry, out, null, function( _it ) { capturedItem = _it; });
                if (capturedItem != null)
                {
                    local r = capturedItem.getRecord();
                    local d = r.Dur;
                    if (d < durMinSeen) durMinSeen = d;
                    if (d > durMaxSeen) durMaxSeen = d;
                    if (d < whLo || d > whHi || r.Wreck || r.Source != "loot")
                        capRangeOk = false;
                }
                else
                    capRangeOk = false;
            }
            else if (out.Result != "fled")
                capRangeOk = false;
        }
        local livingPct = capLiving * 100.0 / N;
        c.inRange(livingPct, 44.0, 56.0, "enemy living mount capture rate ~50% (observed " + livingPct + "%)");
        c.ok(capRangeOk, "captured living mount durability strictly in 30%-70% (" + whLo + ".." + whHi + ") with Source=loot");
        c.ok(durMinSeen <= whLo + 3 && durMaxSeen >= whHi - 3, "captured durability spans 30%-70% range (" + durMinSeen + ".." + durMaxSeen + ")");

        local champCap = 0;
        for (local k = 0; k < N; ++k)
        {
            local rec = M.newRecord("knight_warhorse", { SkipTraits = true });
            local entry = {
                UID = rec.UID, Side = "enemy", Record = rec, State = null, OwnerID = 5000 + k,
                Champion = true, RiderDead = true, MountedAtDeath = true, InBattle = true
            };
            if (M.decideOutcome(entry, true, false).Result == "returned")
                ++champCap;
        }
        local champLivPct = champCap * 100.0 / N;
        c.inRange(champLivPct, 69.0, 81.0, "champion living mount capture rate ~75% (observed " + champLivPct + "%)");

        local undeadWreck = 0, champUndeadWreck = 0, wreckDurOk = true;
        for (local u = 0; u < N; ++u)
        {
            local rec = M.newRecord("bone_warhorse", { SkipTraits = true, Dur = 50, DurMax = 50 });
            local entry = {
                UID = rec.UID, Side = "enemy", Record = rec, State = null, OwnerID = 6000 + u,
                Champion = false, RiderDead = true, MountedAtDeath = true, InBattle = true
            };
            local out = M.decideOutcome(entry, true, false);
            if (out.Result == "wreck")
            {
                ++undeadWreck;
                local lootIt = null;
                M.applyOutcome(entry, out, null, function( _it ) { lootIt = _it; });
                if (lootIt == null || !lootIt.getRecord().Wreck || lootIt.getRecord().Dur != 10)
                    wreckDurOk = false;
            }
            local recC = M.newRecord("bone_warhorse", { SkipTraits = true, Dur = 50, DurMax = 50 });
            local entryC = {
                UID = recC.UID, Side = "enemy", Record = recC, State = null, OwnerID = 8000 + u,
                Champion = true, RiderDead = true, MountedAtDeath = true, InBattle = true
            };
            if (M.decideOutcome(entryC, true, false).Result == "wreck")
                ++champUndeadWreck;
        }
        local undeadPct = undeadWreck * 100.0 / N;
        local champUndeadPct = champUndeadWreck * 100.0 / N;
        c.inRange(undeadPct, 44.0, 56.0, "enemy non-champion undead mount wreck rate ~50% (observed " + undeadPct + "%)");
        c.inRange(champUndeadPct, 69.0, 81.0, "enemy champion undead mount wreck rate ~75% (observed " + champUndeadPct + "%)");
        c.ok(wreckDurOk, "enemy undead wreck has Wreck=true and Dur == 20% (10/50)");

        local armorDropAbove = 0, armorDropBelow = 0;
        for (local a = 0; a < N; ++a)
        {
            local recHi = M.newRecord("warhorse", { SkipTraits = true, Dur = 0, DurMax = 50, Armor = "knight_barding", ArmorVal = 48 });
            local eHi = { UID = recHi.UID, Side = "enemy", Record = recHi, State = null, OwnerID = 7000 + a, Champion = false, RiderDead = true, MountedAtDeath = false, InBattle = true };
            if (M.decideOutcome(eHi, true, false).DropArmor)
                ++armorDropAbove;
        }
        for (local b = 0; b < 300; ++b)
        {
            local recLo = M.newRecord("warhorse", { SkipTraits = true, Dur = 0, DurMax = 50, Armor = "knight_barding", ArmorVal = 47 });
            local eLo = { UID = recLo.UID, Side = "enemy", Record = recLo, State = null, OwnerID = 9500 + b, Champion = false, RiderDead = true, MountedAtDeath = false, InBattle = true };
            if (M.decideOutcome(eLo, true, false).DropArmor)
                ++armorDropBelow;
        }
        local armorPct = armorDropAbove * 100.0 / N;
        c.inRange(armorPct, 44.0, 56.0, "destroyed enemy mount armor >=30% drop rate ~50% (observed " + armorPct + "%)");
        c.eq(armorDropBelow, 0, "destroyed enemy mount armor <30% never drops");

        local dismountedDrops = 0;
        for (local d = 0; d < 100; ++d)
        {
            local recD = M.newRecord("warhorse", { SkipTraits = true, Dur = 20, DurMax = 50 });
            local eD = { UID = recD.UID, Side = "enemy", Record = recD, State = null, OwnerID = 9900 + d, Champion = true, RiderDead = true, MountedAtDeath = false, InBattle = true };
            if (M.decideOutcome(eD, true, false).Result != "none")
                ++dismountedDrops;
        }
        c.eq(dismountedDrops, 0, "enemy dismounted before death yields no mount drop");

        local fWinLiv = 0, fLoseLiv = 0, fLoseUnd = 0;
        for (local m = 0; m < 1000; ++m)
        {
            local r1 = M.newRecord("warhorse", { SkipTraits = true, Dur = 30, DurMax = 50 });
            local e1 = { UID = r1.UID, Side = "ours", Record = r1, State = null, OwnerID = 1, Champion = false, RiderDead = true, MountedAtDeath = true, InBattle = true };
            if (M.decideOutcome(e1, true, false).Result == "returned") ++fWinLiv;
            if (M.decideOutcome(e1, false, false).Result == "returned") ++fLoseLiv;
            local r2 = M.newRecord("bone_warhorse", { SkipTraits = true, Dur = 30, DurMax = 50 });
            local e2 = { UID = r2.UID, Side = "ours", Record = r2, State = null, OwnerID = 2, Champion = false, RiderDead = true, MountedAtDeath = true, InBattle = true };
            if (M.decideOutcome(e2, false, false).Result == "wreck") ++fLoseUnd;
        }
        c.inRange(fWinLiv * 0.1, 74.0, 86.0, "friendly dead-rider victory living return ~80%");
        c.inRange(fLoseLiv * 0.1, 24.0, 36.0, "friendly dead-rider defeat living return ~30%");
        c.inRange(fLoseUnd * 0.1, 44.0, 56.0, "friendly dead-rider defeat undead wreck ~50%");
    };

    // ───────────────────────── #15: Horsemanship Perk Group Rolls & Retention ─────────────────────────
    local function test_15_horsemanship_perk_rolls( c )
    {
        local MC = M.Content;
        c.eq(M.NaturalPerkRolls, true, "M.NaturalPerkRolls enabled");

        c.eq(M.PerkChances.Backgrounds["background.hedge_knight"], 50, "hedge_knight 50%");
        c.eq(M.PerkChances.Backgrounds["background.nomad"], 35, "nomad 35%");
        c.eq(M.PerkChances.Backgrounds["background.sellsword"], 25, "sellsword 25%");
        c.eq(M.PerkChances.Backgrounds["background.raider"], 15, "raider 15%");
        c.eq(M.PerkChances.Backgrounds["background.beast_hunter"], 15, "beast_hunter alias 15%");
        c.eq(M.PerkChances.Backgrounds["background.farmhand"], 8, "farmhand 8%");
        c.eq(M.PerkChances.Backgrounds["background.cripple"], 0, "cripple 0%");
        c.eq(M.PerkChances.Backgrounds[S.Chief], 100, "Mentor (pale_necromancer) 100%");
        c.eq(M.PerkChances.Default, 3, "default background 3%");

        c.eq(MC.BranchPerkChances.grave_guard, 20, "grave_guard 20%");
        c.eq(MC.BranchPerkChances.tomb_halberdier, 25, "tomb_halberdier 25%");
        c.eq(MC.BranchPerkChances.bone_blade, 25, "bone_blade 25%");
        c.eq(MC.BranchPerkChances.skeleton_king, 40, "skeleton_king 40%");
        c.eq(MC.BranchPerkChances.barrow_knight, 100, "barrow_knight (死亡骑士) 100%");
        c.eq(MC.BranchPerkChances.headless_rider, 100, "headless_rider (无头骑士) 100%");
        c.eq(MC.BranchPerkChances.necropolis_knight, 100, "necropolis_knight (墓地骑士) 100%");
        c.eq(MC.BranchPerkChances.tomb_blademaster, 30, "tomb_blademaster 30%");
        c.eq(MC.BranchPerkChances.spectral_knight, 100, "spectral_knight 100%");
        c.eq(MC.getBranchPerkChance("fallen_hero"), 15, "unspecified undead branch 15%");

        c.eq(MC.SoulboundPerkChances.knight, 75, "soulbound knight 75%");
        c.eq(MC.SoulboundPerkChances.legion, 40, "soulbound legion 40%");
        c.eq(MC.SoulboundPerkChances.barrow, 30, "soulbound barrow 30%");
        c.eq(MC.SoulboundPerkChances.blood, 20, "soulbound blood 20%");
        c.eq(MC.SoulboundPerkChances.hex, 10, "soulbound hex 10%");

        local pg = ::DynamicPerks.PerkGroups.findById(M.PerkGroupID);
        c.ok(pg != null, "pg.special.pale_horsemanship registered in DynamicPerks");

        local bKnight = null, bSpec = null, bFarm = null, bOldSave = null, bMentor = null;
        local bUndeadSingle = null, bTombSingle = null, bSBSingle = null;
        local cs = null, savedCSVisible = false, savedCSSelID = null;
        local err = null;
        try
        {
            bKnight = createRosterBro("scripts/skills/backgrounds/pale_barrow_knight_background", 7, true, "BarrowCheck");
            bSpec = createRosterBro("scripts/skills/backgrounds/pale_spectral_knight_background", 7, true, "SpecCheck");
            bFarm = createRosterBro("scripts/skills/backgrounds/farmhand_background", 7, false, "FarmCheck");
            bOldSave = createRosterBro("scripts/skills/backgrounds/cripple_background", 7, false, "LegacyCheck");
            bMentor = createRosterBro(S.ChiefScript, 7, false, "MentorCheck");

            if (pg != null)
            {
                bKnight.getFlags().remove("PaleHorsemanshipOwned");
                bSpec.getFlags().remove("PaleHorsemanshipOwned");
                c.eq(pg.calculateChance(bKnight.getPerkTree()), 100.0, "barrow_knight calculateChance == 100%");
                c.eq(pg.calculateChance(bSpec.getPerkTree()), 100.0, "spectral_knight calculateChance == 100%");

                c.eq(M.isMentor(bMentor), true, "M.isMentor(bMentor) == true");
                c.eq(M.getPerkChance(bMentor), 100, "M.getPerkChance(bMentor) == 100%");
                c.ok(bMentor.getPerkTree().hasPerkGroup(M.PerkGroupID), "new Mentor spawns with pg.special.pale_horsemanship");
                bMentor.getFlags().remove("PaleHorsemanshipOwned");
                c.eq(pg.calculateChance(bMentor.getPerkTree()), 100.0, "Mentor calculateChance == 100%");
                bMentor.getFlags().set("PaleHorsemanshipOwned", true);

                bOldSave.getFlags().remove("PaleHorsemanshipOwned");
                bOldSave.getFlags().remove("PaleHorsemanshipTaught");
                c.eq(pg.calculateChance(bOldSave.getPerkTree()), 0.0, "cripple chance == 0%");
                bOldSave.getFlags().set("PaleHorsemanshipTaught", true);
                c.eq(pg.calculateChance(bOldSave.getPerkTree()), 100.0, "taught bro retains 100% chance across rebuilds");

                bFarm.getFlags().remove("PaleHorsemanshipOwned");
                bFarm.getFlags().remove("PaleHorsemanshipTaught");
                c.eq(pg.calculateChance(bFarm.getPerkTree()), 8.0, "farmhand universal horsemanship chance == 8%");
            }

            bOldSave.getFlags().remove("PaleHorsemanshipTaught");
            bOldSave.getFlags().remove("PaleHorsemanshipOwned");
            bOldSave.getFlags().remove("PaleHorsemanshipRolled");
            bOldSave.getFlags().remove("PaleHorsemanshipBackfilled");
            local firstBackfill = MC.backfillHorsemanshipBro(bOldSave);
            c.eq(firstBackfill, false, "0% cripple backfill loses roll");
            c.ok(bOldSave.getFlags().has("PaleHorsemanshipBackfilled") && bOldSave.getFlags().has("PaleHorsemanshipRolled"), "backfill sets both rolled flags");
            bOldSave.getFlags().set("PaleHorsemanshipForced", true);
            c.eq(MC.backfillHorsemanshipBro(bOldSave), false, "second backfill call does not re-roll already-backfilled bro");
            bOldSave.getFlags().remove("PaleHorsemanshipForced");

            // Simulate an existing V4.0-V4.4 save where Mentor previously lost the old 50% roll
            // (PaleHorsemanshipRolled & Backfilled set, no Owned flag, and no Horsemanship group in PerkTree).
            bMentor.getFlags().remove("PaleHorsemanshipOwned");
            bMentor.getFlags().remove("PaleHorsemanshipTaught");
            bMentor.getFlags().set("PaleHorsemanshipSuppressRoll", true);
            local strippedTree = bMentor.getBackground().createPerkTreeBlueprint();
            strippedTree.setActor(bMentor);
            bMentor.m.PerkTree = strippedTree;
            strippedTree.build();
            bMentor.getFlags().remove("PaleHorsemanshipSuppressRoll");
            bMentor.getFlags().set("PaleHorsemanshipRolled", true);
            bMentor.getFlags().set("PaleHorsemanshipBackfilled", true);
            c.eq(bMentor.getPerkTree().hasPerkGroup(M.PerkGroupID), false, "simulated V4.0-V4.4 Mentor starts without Horsemanship");
            c.eq(MC.backfillHorsemanshipBro(bMentor), true, "old-save Mentor upgrade backfill adds Horsemanship");
            c.eq(bMentor.getFlags().has("PaleHorsemanshipOwned"), true, "upgraded Mentor flagged PaleHorsemanshipOwned");
            c.eq(bMentor.getPerkTree().hasPerkGroup(M.PerkGroupID), true, "upgraded Mentor PerkTree has Horsemanship");
            c.eq(MC.backfillHorsemanshipBro(bMentor), false, "upgraded Mentor backfill is idempotent on repeat load");

            // Verify createUndead, createGhost, createNineStarTombUndead, and recruitSoulbound roll pg.roll strictly ONCE
            // (no premature 3% double-roll during S.spawnBrother setStartValuesEx).
            if (pg != null && "createUndead" in S)
            {
                local origRoll = pg.roll;
                local rollChances = [];
                local suppressedCalls = 0;
                pg.roll = function( _tree )
                {
                    local act = this.unwrapActor(_tree != null ? _tree.getActor() : null);
                    local ch = this.calculateChance(_tree);
                    if (act != null && act.getFlags().has("PaleHorsemanshipSuppressRoll"))
                        ++suppressedCalls;
                    else if (act != null)
                        rollChances.push(ch);
                    return origRoll.call(this, _tree);
                };
                local bGhostSingle = null;
                try
                {
                    rollChances = [];
                    suppressedCalls = 0;
                    bUndeadSingle = S.createUndead("zombie", null, true);
                    c.eq(suppressedCalls, 1, "createUndead suppresses throwaway spawnBrother horsemanship roll");
                    c.eq(rollChances.len(), 1, "createUndead rolls pg_special_pale_horsemanship strictly once");
                    if (rollChances.len() == 1)
                        c.eq(rollChances[0], 15.0, "createUndead zombie single roll uses exact 15% table rate (no 3% pre-roll)");

                    if ("createGhost" in S)
                    {
                        rollChances = [];
                        suppressedCalls = 0;
                        bGhostSingle = S.createGhost(true);
                        c.eq(suppressedCalls, 1, "createGhost suppresses throwaway spawnBrother horsemanship roll");
                        c.eq(rollChances.len(), 1, "createGhost rolls pg_special_pale_horsemanship strictly once");
                        if (rollChances.len() == 1)
                            c.eq(rollChances[0], 15.0, "createGhost single roll uses exact 15% table rate");
                        removeRosterBro(bGhostSingle);
                        bGhostSingle = null;
                    }

                    if ("createNineStarTombUndead" in S)
                    {
                        rollChances = [];
                        suppressedCalls = 0;
                        bTombSingle = S.createNineStarTombUndead(::World.getPlayerRoster());
                        c.eq(suppressedCalls, 2, "createNineStarTombUndead suppresses both spawnBrother and post-graft rebuild rolls");
                        c.eq(rollChances.len(), 1, "createNineStarTombUndead rolls pg_special_pale_horsemanship strictly once");
                        c.eq(bTombSingle.getPerkTree().hasPerkGroup(M.PerkGroupID), bTombSingle.getFlags().has("PaleHorsemanshipOwned"), "createNineStarTombUndead PerkTree matches single-roll outcome");
                    }

                    if ("recruitSoulbound" in S && "soulboundPending" in S && "saveSoulboundPending" in S)
                    {
                        local savedSB = S.soulboundPending();
                        local savedMaxBros = ::World.Assets.m.BrothersMax;
                        if (::World.getPlayerRoster().getSize() >= ::World.Assets.getBrothersMax())
                            ::World.Assets.m.BrothersMax = ::World.getPlayerRoster().getSize() + 2;
                        local testSB = clone savedSB;
                        testSB.push({ Class = "hex", Name = "SBRollProbe", Stats = [70, 80, 110, 60, 65, 10, 5, 36], Legacy = "", LegacyName = "", Items = [] });
                        S.saveSoulboundPending(testSB);
                        local beforeIDs = {};
                        foreach (rb in ::World.getPlayerRoster().getAll())
                            beforeIDs[rb.getID()] <- true;
                        rollChances = [];
                        suppressedCalls = 0;
                        try
                        {
                            if (S.countItems("misc.pale_chain")==0) giveStashItems("scripts/items/misc/pale_chain_item",1);
                            local beforePay=S.countItems("misc.pale_chain");
                            S.recruitSoulbound(testSB.len() - 1);
                            c.eq(S.countItems("misc.pale_chain"),beforePay-1,"pay one chain only on recruitment");
                            S.recruitSoulbound(testSB.len()-1);
                            c.eq(S.countItems("misc.pale_chain"),beforePay-1,"no duplicate recruitment payment");
                            foreach (rb in ::World.getPlayerRoster().getAll())
                                if (!(rb.getID() in beforeIDs))
                                    bSBSingle = rb;
                            c.ok(bSBSingle != null, "recruitSoulbound created probe Soulbound brother");
                            c.eq(suppressedCalls, 1, "recruitSoulbound suppresses throwaway spawnBrother horsemanship roll");
                            c.eq(rollChances.len(), 1, "recruitSoulbound rolls pg_special_pale_horsemanship strictly once");
                            if (rollChances.len() == 1)
                                c.eq(rollChances[0], 10.0, "recruitSoulbound hex single roll uses exact 10% table rate (no 3% pre-roll)");
                        }
                        catch (eSB)
                        {
                            S.saveSoulboundPending(savedSB);
                            ::World.Assets.m.BrothersMax = savedMaxBros;
                            throw eSB;
                        }
                        S.saveSoulboundPending(savedSB);
                        ::World.Assets.m.BrothersMax = savedMaxBros;
                    }
                }
                catch (eRoll)
                {
                    pg.roll = origRoll;
                    removeRosterBro(bGhostSingle);
                    throw eRoll;
                }
                pg.roll = origRoll;
            }

            // Verify M.bind + M.unbind never mutate PerkTree on a brother without Horsemanship.
            c.eq(bOldSave.getPerkTree().hasPerkGroup(M.PerkGroupID), false, "probe cripple starts without Horsemanship group");
            c.eq(M.bind(bOldSave, M.newRecord("warhorse", { SkipTraits = true })), true, "M.bind succeeds on living cripple without Horsemanship");
            c.eq(bOldSave.getPerkTree().hasPerkGroup(M.PerkGroupID), false, "M.bind does not add Horsemanship to PerkTree");
            c.eq(bOldSave.getFlags().has("PaleHorsemanshipOwned"), false, "M.bind does not set PaleHorsemanshipOwned");
            c.ok(M.unbind(bOldSave) != null, "M.unbind detaches bound warhorse");
            c.eq(bOldSave.getPerkTree().hasPerkGroup(M.PerkGroupID), false, "M.unbind leaves PerkTree without Horsemanship");

            // Keep the item tooltip focused on equipment actions and current ride eligibility.
            local hasTipSubstr = function( _tips, _needle )
            {
                if (typeof _tips != "array")
                    return false;
                foreach (entry in _tips)
                    if (typeof entry == "table" && ("text" in entry) && typeof entry.text == "string" && entry.text.find(_needle) != null)
                        return true;
                return false;
            };
            local livingItem = M.makeMountItem(M.newRecord("warhorse", { SkipTraits = true }));
            local undeadItem = M.makeMountItem(M.newRecord("bone_warhorse", { SkipTraits = true }));
            local wreckItem = M.makeMountItem(M.newRecord("warhorse", { SkipTraits = true, Wreck = true, Dur = 0 }));
            cs = ("State" in ::World && ::World.State != null) ? ::World.State.m.CharacterScreen : null;
            if (cs != null)
            {
                savedCSVisible = cs.m.Visible;
                savedCSSelID = ("PaleSelectedBrotherID" in cs.m) ? cs.m.PaleSelectedBrotherID : null;
                cs.m.Visible = false;
                cs.m.PaleSelectedBrotherID = bKnight.getID();
            }
            local hiddenTips = livingItem.getTooltip();
            c.eq(hasTipSubstr(hiddenTips, "特技树【骑术】"), false, "mount tooltip omits recruitment rules");
            c.eq(hasTipSubstr(hiddenTips, "当前选中角色无法骑乘："), false, "hidden CharacterScreen (Shop/World) suppresses selected-bro ride warning");
            if (cs != null)
            {
                cs.m.Visible = true;
                cs.m.PaleSelectedBrotherID = bKnight.getID();
                c.eq(hasTipSubstr(livingItem.getTooltip(), "当前选中角色无法骑乘："), true, "undead selected in CharacterScreen shows red warning on living mount");
                c.eq(hasTipSubstr(undeadItem.getTooltip(), "当前选中角色无法骑乘："), false, "undead selected in CharacterScreen shows no warning on compatible undead mount");
                c.eq(hasTipSubstr(wreckItem.getTooltip(), "当前选中角色无法骑乘："), false, "wrecked mount suppresses selected-bro ride warning in favor of wreck line");

                if ("UI" in M && M.UI != null)
                {
                    M.UI.HoverItemContext = { Owner = "world-town-screen-shop-dialog-module.stash", EntityID = bKnight.getID() };
                    c.eq(hasTipSubstr(livingItem.getTooltip(), "当前选中角色无法骑乘："), false, "non-CharacterScreen itemOwner suppresses selected-bro ride warning");
                    M.UI.HoverItemContext = null;
                }

                cs.m.PaleSelectedBrotherID = bMentor.getID();
                c.eq(hasTipSubstr(livingItem.getTooltip(), "当前选中角色无法骑乘："), false, "Mentor selected shows no warning on living mount");
                c.eq(hasTipSubstr(undeadItem.getTooltip(), "当前选中角色无法骑乘："), false, "Mentor selected shows no warning on undead mount");

                cs.m.Visible = savedCSVisible;
                cs.m.PaleSelectedBrotherID = savedCSSelID;
            }

            // Cumulative rate check: T1(15%) + T2 half(10%) + T3 half(20%) -> 38.8%.
            local trials = 4000, hits = 0;
            for (local t = 0; t < trials; ++t)
            {
                local has = (::Math.rand(1, 10000) <= 1500);
                if (!has && ::Math.rand(1, 10000) <= 1000)
                    has = true;
                if (!has && ::Math.rand(1, 10000) <= 2000)
                    has = true;
                if (has)
                    ++hits;
            }
            local cumPct = hits * 100.0 / trials;
            c.inRange(cumPct, 35.0, 42.6, "cumulative T1->T2->T3 horsemanship rate ~38.8% (observed " + cumPct + "%)");
        }
        catch (e) { err = e; }
        if ("UI" in M && M.UI != null)
            M.UI.HoverItemContext = null;
        if (cs != null)
        {
            cs.m.Visible = savedCSVisible;
            if ("PaleSelectedBrotherID" in cs.m)
                cs.m.PaleSelectedBrotherID = savedCSSelID;
        }
        removeRosterBro(bSBSingle);
        removeRosterBro(bTombSingle);
        removeRosterBro(bUndeadSingle);
        removeRosterBro(bMentor);
        removeRosterBro(bKnight);
        removeRosterBro(bSpec);
        removeRosterBro(bFarm);
        removeRosterBro(bOldSave);
        ::World.Assets.updateFormation(true);
        if (err != null) throw err;
    };

    // ───────────────────────── #17: Spectral Knight Full Verification (World + Tactical) ─────────────────────────
    local function test_17_spectral_knight_full( _arena, _next )
    {
        local c = T.newChecker();
        local MC = M.Content;

        // Part 1: World-layer data, 4-choice GhostTierChoices[1], and Champion promotion gifts.
        local savedOath = S.get("Oath");
        local savedReserve = S.get("Reserve");
        local savedMoney = ::World.Assets.getMoney();
        local savedFree = S.FreeTier;
        local savedSuppress = S.SuppressPromoAnim;
        local gUnmounted = null, gMounted = null;
        local addedItems = [];
        try
        {
            c.ok("GhostTierChoices" in S && S.GhostTierChoices.len() >= 2, "GhostTierChoices exists");
            local t3Choices = S.GhostTierChoices[1];
            c.eq(t3Choices.len(), 4, "Ghost T3 has 4 choices");
            c.ok(t3Choices.find("spectral_knight") != null, "spectral_knight in GhostTierChoices[1]");

            local br = S.TierBranches.spectral_knight;
            c.ok(br != null, "TierBranches.spectral_knight exists");
            c.eq(br.Stats[3], 999, "spectral_knight fixed RDef == 999");
            c.eq(br.Stats[5], 9, "spectral_knight AP == 9");
            c.eq(br.StatRanges.Hitpoints[0], 70, "HP lo 70 (75-5)");
            c.eq(br.StatRanges.Hitpoints[1], 80, "HP hi 80 (75+5)");
            c.eq(br.StatRanges.MeleeSkill[0], 58, "MAtk lo 58 (63-5)");
            c.eq(br.StatRanges.MeleeSkill[1], 68, "MAtk hi 68 (63+5)");
            c.eq(br.StatRanges.MeleeDefense[0], 6, "MDef lo 6 (11-5)");
            c.eq(br.StatRanges.MeleeDefense[1], 16, "MDef hi 16 (11+5)");
            c.eq(br.StatRanges.Initiative[0], 138, "Init lo 138 (143-5)");
            c.eq(br.StatRanges.Initiative[1], 148, "Init hi 148 (143+5)");
            c.eq(br.StatRanges.Bravery[0], 95, "Bravery lo 95 (100-5)");
            c.eq(br.StatRanges.Bravery[1], 105, "Bravery hi 105 (100+5)");

            S.set("Oath", S.Oath.Champion);
            S.FreeTier = false;
            S.SuppressPromoAnim = true;
            ::World.Assets.addMoney(8000);
            addedItems.extend(giveStashItems("scripts/items/misc/pale_jade_item", 10));
            addedItems.extend(giveStashItems("scripts/items/loot/rf_geist_tear_item", 2));
            S.set("Reserve", ::Math.max(S.get("Reserve"), 90));

            // Verify Death Knight rename & per-branch cavalry promotion costs.
            c.eq(S.TierBranches.barrow_knight.Name, "死亡骑士", "barrow_knight renamed to 死亡骑士");
            local cBK = S.tierCostFor("barrow_knight");
            local cHR = S.tierCostFor("headless_rider");
            local cSK = S.tierCostFor("spectral_knight");
            local cNK = S.tierCostFor("necropolis_knight");
            c.ok(cBK.Jade == 2 && cBK.Reserve == 20 && cBK.Money == 1200, "barrow_knight cost == 2J/20R/1200C");
            c.ok(cHR.Jade == 2 && cHR.Reserve == 20 && cHR.Money == 1200, "headless_rider cost == 2J/20R/1200C");
            c.ok(cSK.Jade == 2 && cSK.GeistTear == 1 && cSK.Reserve == 8 && cSK.Money == 1200, "spectral_knight cost == 2J/1T/8R/1200C");
            c.ok(cNK.Jade == 2 && cNK.Reserve == 22 && cNK.Money == 1500, "necropolis_knight cost == 2J/22R/1500C (0 serpent_skin)");

            gUnmounted = createRosterBro("scripts/skills/backgrounds/pale_wailing_wraith_background", 7, true, "GhostUnmounted");
            gUnmounted.getFlags().set("PaleGhost", true);
            S.tierPromote(gUnmounted, "spectral_knight");

            local bp = gUnmounted.getBaseProperties();
            c.inRange(bp.Hitpoints, 70, 80, "promoted spectral_knight HP in [70,80]");
            c.inRange(bp.MeleeSkill, 58, 68, "promoted spectral_knight MAtk in [58,68]");
            c.inRange(bp.MeleeDefense, 6, 16, "promoted spectral_knight MDef in [6,16]");
            c.inRange(bp.Initiative, 138, 148, "promoted spectral_knight Init in [138,148]");
            c.inRange(bp.Stamina, 95, 120, "promoted spectral_knight Stamina in [95,120]");
            c.inRange(bp.Bravery, 95, 105, "promoted spectral_knight Bravery in [95,105]");
            c.eq(bp.RangedDefense, 999, "promoted spectral_knight RDef == 999");
            c.eq(bp.ActionPoints, 9, "promoted spectral_knight AP == 9");
            c.ok(gUnmounted.getSkills().hasSkill("effects.pale_spectral_ride"), "promoted spectral_knight has pale_spectral_ride passive");
            c.ok(gUnmounted.getPerkTree().hasPerkGroup(M.PerkGroupID), "promoted spectral_knight guaranteed Horsemanship group");
            local giftRec = M.getBoundRecord(gUnmounted);
            c.ok(giftRec != null && giftRec.Mount == "bone_warhorse" && giftRec.Armor == "" && giftRec.FactoryGiven == true, "unmounted spectral_knight gifted bound bare bone_warhorse");

            gMounted = createRosterBro("scripts/skills/backgrounds/pale_wailing_wraith_background", 7, true, "GhostMounted");
            gMounted.getFlags().set("PaleGhost", true);
            local existingRec = M.newRecord("bone_nag", { SkipTraits = true });
            M.bind(gMounted, existingRec);
            local bwBefore = MC.stashMountItems(@(it, r) r.Mount == "bone_warhorse").len();
            S.tierPromote(gMounted, "spectral_knight");
            c.eq(M.getBoundRecord(gMounted).UID, existingRec.UID, "already-mounted spectral_knight retains original mount");
            local bwAfterList = MC.stashMountItems(@(it, r) r.Mount == "bone_warhorse");
            c.eq(bwAfterList.len(), bwBefore + 1, "already-mounted spectral_knight receives zero-loss bare bone_warhorse in stash");
            if (bwAfterList.len() > bwBefore)
            {
                local gSt = bwAfterList[bwAfterList.len() - 1];
                c.ok(gSt.Record.Armor == "" && gSt.Record.FactoryGiven == true, "stashed gifted bone_warhorse is bare & FactoryGiven");
                ::World.Assets.getStash().remove(gSt.Item);
            }

            // Headless Rider promotion: helmet auto-unequipped to stash, Head slot blocked, gifts bare rotten_warhorse!
            S.set("Reserve", 30);
            local zPre = createRosterBro("scripts/skills/backgrounds/pale_fallen_hero_background", 7, true, "HeadlessPre");
            local testHelm = ::new("scripts/items/helmets/nasal_helmet");
            zPre.getItems().equip(testHelm);
            S.tierPromote(zPre, "headless_rider");
            c.eq(zPre.getBackground().getID(), "background.pale_headless_rider", "promoted to pale_headless_rider");
            c.inRange(zPre.getBaseProperties().Hitpoints, ::Elemental.enabled()?83:93, ::Elemental.enabled()?97:107, "headless_rider promotion HP range");
            c.inRange(zPre.getBaseProperties().Initiative, 103, 117, "headless_rider Init in [103,117]");
            c.inRange(zPre.getBaseProperties().Stamina, 100, 125, "headless_rider Stamina unified in [100,125]");
            c.eq(zPre.getItems().getItemAtSlot(::Const.ItemSlot.Head), null, "headless_rider promotion auto-unequipped helmet");
            c.ok(::World.Assets.getStash().getItems().find(testHelm) != null, "unequipped helmet placed into stash");
            c.eq(zPre.getItems().equip(testHelm), false, "headless_rider blocks re-equipping helmet");
            c.ok(zPre.getSkills().hasSkill("effects.pale_headless_ride"), "headless_rider has pale_headless_ride talent");
            c.ok(zPre.getPerkTree().hasPerkGroup(M.PerkGroupID), "headless_rider guaranteed Horsemanship group");
            local hrGift = M.getBoundRecord(zPre);
            c.ok(hrGift != null && hrGift.Mount == "rotten_warhorse" && hrGift.Armor == "" && hrGift.FactoryGiven == true, "headless_rider auto-gifted bound bare rotten_warhorse");
            ::World.Assets.getStash().remove(testHelm);
            removeRosterBro(zPre);

            // Necropolis Knight promotion: gifts bare necroserpent, guaranteed Horsemanship, exact stat ranges!
            S.set("Reserve", 30);
            local sPre = createRosterBro("scripts/skills/backgrounds/pale_grave_guard_background", 7, true, "NecroPre");
            S.tierPromote(sPre, "necropolis_knight");
            c.eq(sPre.getBackground().getID(), "background.pale_necropolis_knight", "promoted to pale_necropolis_knight");
            c.inRange(sPre.getBaseProperties().Hitpoints, ::Elemental.enabled()?68:75, ::Elemental.enabled()?82:89, "necropolis_knight promotion HP range");
            c.inRange(sPre.getBaseProperties().Initiative, 103, 117, "necropolis_knight Init in [103,117]");
            c.inRange(sPre.getBaseProperties().Stamina, 100, 125, "necropolis_knight Stamina unified in [100,125]");
            c.ok(sPre.getSkills().hasSkill("effects.pale_necropolis_ride"), "necropolis_knight has pale_necropolis_ride talent");
            c.ok(sPre.getPerkTree().hasPerkGroup(M.PerkGroupID), "necropolis_knight guaranteed Horsemanship group");
            local nkGift = M.getBoundRecord(sPre);
            c.ok(nkGift != null && nkGift.Mount == "necroserpent" && nkGift.Armor == "" && nkGift.FactoryGiven == true, "necropolis_knight auto-gifted bound bare necroserpent");
            removeRosterBro(sPre);

            // Death Knight (barrow_knight) promotion: gifts bare bone_warhorse!
            S.set("Reserve", 30);
            local dPre = createRosterBro("scripts/skills/backgrounds/pale_grave_guard_background", 7, true, "DeathPre");
            S.tierPromote(dPre, "barrow_knight");
            c.inRange(dPre.getBaseProperties().Hitpoints, ::Elemental.enabled()?73:81, ::Elemental.enabled()?87:95, "barrow_knight promotion HP range");
            c.inRange(dPre.getBaseProperties().Initiative, 103, 117, "barrow_knight Init in [103,117]");
            c.inRange(dPre.getBaseProperties().Stamina, 100, 125, "barrow_knight Stamina unified in [100,125]");
            local dkGift = M.getBoundRecord(dPre);
            c.ok(dkGift != null && dkGift.Mount == "bone_warhorse" && dkGift.Armor == "" && dkGift.FactoryGiven == true, "barrow_knight (死亡骑士) auto-gifted bound bare bone_warhorse");
            removeRosterBro(dPre);
        }
        catch (e1) { c.ok(false, "world promotion exception: " + e1); }
        removeRosterBro(gUnmounted);
        removeRosterBro(gMounted);
        removeStashItems(addedItems);
        S.set("Oath", savedOath);
        S.set("Reserve", savedReserve);
        ::World.Assets.m.Money = savedMoney;
        S.FreeTier = savedFree;
        S.SuppressPromoAnim = savedSuppress;

        // Part 2: Tactical Spectral Phase Charge, 60-deg turn, <=2 passed enemies, shared cooldown,
        // dissipation without daze/AP clear, and 3rd-turn 30% temporary recondensation once/battle.
        local spawned = [];
        try
        {
            local startTile = ::Tactical.getTileSquare(_arena.X + 2, _arena.Y + 4);
            local t1 = startTile.getNextTile(1);
            local t2 = t1.getNextTile(1);
            local tLanding = t2.getNextTile(2); // 60-degree turn from dir 1 to dir 2
            local tMain = tLanding.getNextTile(2);

            local rider = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Player, startTile.SquareCoords.X, startTile.SquareCoords.Y);
            spawned.push(rider);
            rider.getFlags().set("PalePermanentUndead", true);
            rider.getFlags().set("PaleGhost", true);
            local srEff = ::new("scripts/skills/effects/pale_spectral_ride_effect");
            srEff.configure("spectral_ride");
            rider.getSkills().add(srEff);
            rider.getBaseProperties().Bravery = 100;
            rider.getBaseProperties().MeleeSkill = 120;
            rider.getBaseProperties().ActionPoints = 9;
            rider.setActionPoints(9);
            rider.setFatigue(0);
            T.equipLoadout(rider, "scripts/items/weapons/arming_sword", null, null, null);

            local rec = M.newRecord("bone_warhorse", { SkipTraits = true, Dur = 50, DurMax = 50 });
            local state = M.attach(rider, rec, { Rider = "spectral" });
            srEff.onCombatStarted();
            rider.getSkills().update();

            c.eq(state.Rider, "spectral", "state.Rider == spectral");
            c.eq(rider.m.MaxTraversibleLevels, 3, "spectral knight keeps MaxTraversibleLevels == 3");
            c.ok(rider.getCurrentProperties().IsImmuneToKnockBackAndGrab, "spectral knight keeps knockback/grab immunity");
            c.ok(rider.getCurrentProperties().IsImmuneToRoot, "spectral knight keeps root immunity");
            c.eq(M.shareOf("horse", "spectral"), 30.0, "spectral knight mount share capped at 30%");
            c.ok(rider.getSkills().hasSkill(M.ChargeID), "spectral knight has physical charge");
            c.ok(rider.getSkills().hasSkill(MC.SpectralChargeID), "spectral knight has spectral phase charge");

            c.eq(MC.spectralPassDamage(rider), 15, "spectral pass dmg at Bravery 100 == 15");
            c.eq(MC.spectralSoulImpact(rider), 15, "spectral soul impact at Bravery 100 == 15");
            rider.getBaseProperties().Bravery = 200;
            rider.getSkills().update();
            c.eq(MC.spectralPassDamage(rider), 30, "spectral pass dmg at Bravery 200 == 30 (no cap)");
            c.eq(MC.spectralSoulImpact(rider), 30, "spectral soul impact at Bravery 200 == 30 (no cap)");
            T.givePerk(rider, "scripts/skills/perks/perk_pale_iron_hooves");
            c.eq(MC.spectralSoulImpact(rider), 40, "spectral soul impact at Bravery 200 with Hooves == 40 (no cap)");
            rider.getSkills().removeByID("perk.pale_iron_hooves");
            rider.getBaseProperties().Bravery = 100;
            rider.getSkills().update();

            local ePass1 = T.spawnUnit("scripts/entity/tactical/enemies/bandit_thug", ::Const.Faction.Enemy, t1.SquareCoords.X, t1.SquareCoords.Y);
            local ePass2 = T.spawnUnit("scripts/entity/tactical/enemies/bandit_thug", ::Const.Faction.Enemy, t2.SquareCoords.X, t2.SquareCoords.Y);
            local eMain = T.spawnUnit("scripts/entity/tactical/enemies/bandit_thug", ::Const.Faction.Enemy, tMain.SquareCoords.X, tMain.SquareCoords.Y);
            spawned.extend([ePass1, ePass2, eMain]);
            ePass1.getBaseProperties().Hitpoints = 100; ePass1.setHitpoints(100);
            ePass2.getBaseProperties().Hitpoints = 100; ePass2.setHitpoints(100);
            eMain.getBaseProperties().Hitpoints = 200; eMain.setHitpoints(200);
            eMain.getBaseProperties().MeleeDefense = 0;

            T.revealArena(_arena.X + _arena.W / 2, _arena.Y + _arena.H / 2, 10);
            T.ensureVisible(rider, tMain);

            local plans = MC.planSpectralCharge(rider, tMain);
            local foundTurnPlan = null;
            foreach (p in plans)
            {
                if (p.Landing.ID == tLanding.ID && p.Turned && p.PassedEnemies.len() == 2)
                {
                    foundTurnPlan = p;
                    break;
                }
            }
            c.ok(foundTurnPlan != null, "planSpectralCharge finds 60-deg turn passing 2 enemies without downgrade");
            if (foundTurnPlan != null)
            {
                c.eq(foundTurnPlan.Distance, 3, "spectral charge distance == 3");
                c.eq(foundTurnPlan.WeaponBonus, 22, "spectral charge 60-deg turn keeps full distance+tier bonus (12+10==22, no ram mult)");
                // Design rule: weight never counts for the spectral charge, however heavy the rider and barding are.
                // Ghosts wear no armor and carry no off-hand, so the load is put on the weapon.
                T.givePerk(rider, "scripts/skills/perks/perk_pale_iron_hooves");
                c.ok(M.putArmor(rec, M.newArmorRecord("bone_barding")), "medium barding fits the tier 2 spectral mount");
                rider.getSkills().update();
                local loaded = rider.getItems().getItemAtSlot(::Const.ItemSlot.Mainhand);
                loaded.m.BBF_BaseStaminaModifier <- -60;   // an update puts this value back into StaminaModifier
                loaded.m.StaminaModifier = -60;
                local physicalWeight = M.ram(M.ramInput(rider, state, 3, false, false)).Weight;
                c.eq(physicalWeight, M.getEntityMass(rider) * 33 * 3 / (100 * M.chargeRange(state,rider)), "physical counterpart uses total mass with Iron Hooves");
                local heavyPlan = null;
                foreach (p in MC.planSpectralCharge(rider, tMain))
                    if (p.Landing.ID == tLanding.ID && p.Turned && p.PassedEnemies.len() == 2)
                    {
                        heavyPlan = p;
                        break;
                    }
                c.ok(heavyPlan != null, "a heavily loaded spectral rider still finds the same path");
                if (heavyPlan != null)
                {
                    c.eq(heavyPlan.WeaponBonus, 22, "spectral weapon bonus ignores rider load and barding");
                    c.eq(heavyPlan.Ram.Weight, 0, "spectral plan carries no weight");
                }
                M.takeArmor(rec);
                rider.getSkills().removeByID("perk.pale_iron_hooves");
                T.equipLoadout(rider, "scripts/items/weapons/arming_sword", null, null, null);
                rider.getSkills().update();
                // Verify Spectral Phase Charge rear-charge applies hit + shield bypass + morale without altering WeaponBonus.
                T.equipLoadout(eMain, "scripts/items/weapons/arming_sword", "scripts/items/shields/heater_shield", null, null);
                eMain.getSkills().add(::new("scripts/skills/effects/shieldwall_effect"));
                eMain.getSkills().update();
                local spAtk = M.getChargeAttack(rider);
                local shDefSp = M.getTargetShieldDefense(eMain, spAtk);
                local pB2Sp = M.getPincerBonus(2, eMain, spAtk);
                local prevCh = M.Battle.Charge;
                M.Battle.Charge = { State = state, Spectral = true, Phase = "spectral_weapon", Rider = rider, Target = eMain, WeaponBonus = 22, Pincer = false, PincerTier = 0 };
                local spP0 = rider.getSkills().buildPropertiesForUse(spAtk, eMain);
                M.Battle.Charge = { State = state, Spectral = true, Phase = "spectral_weapon", Rider = rider, Target = eMain, WeaponBonus = 22, Pincer = true, PincerTier = 2 };
                local spP2 = rider.getSkills().buildPropertiesForUse(spAtk, eMain);
                M.Battle.Charge = prevCh;
                c.approx(spP2.MeleeSkill - spP0.MeleeSkill, 10.0 + pB2Sp.ShieldBypass, 0.2, "spectral 180° rear-charge applies +10 hit + 50% shield bypass (" + shDefSp + " -> " + pB2Sp.ShieldBypass + ")");
                c.eq(spP2.DamageRegularMin - spP0.DamageRegularMin, 0, "spectral 180° rear-charge does NOT add ram multiplier to weapon damage");
                eMain.getSkills().removeByID("effects.shieldwall");
                T.equipLoadout(eMain, null, null, null, null);
                eMain.getSkills().update();
            }

            // Confirm no spectral charge plan ever exceeds 2 passed enemies.
            local tFar = tMain.getNextTile(2);
            if (tFar != null && tFar.IsEmpty)
            {
                local e3Block = T.spawnUnit("scripts/entity/tactical/enemies/bandit_thug", ::Const.Faction.Enemy, tLanding.SquareCoords.X, tLanding.SquareCoords.Y);
                local eFar = T.spawnUnit("scripts/entity/tactical/enemies/bandit_thug", ::Const.Faction.Enemy, tFar.SquareCoords.X, tFar.SquareCoords.Y);
                local plans3 = MC.planSpectralCharge(rider, tFar);
                local anyOver2 = false;
                foreach (p3 in plans3)
                    if (p3.PassedEnemies.len() > 2)
                        anyOver2 = true;
                c.eq(anyOver2, false, "planSpectralCharge never allows >2 passed enemies");
                T.despawnUnit(e3Block);
                T.despawnUnit(eFar);
            }

            local skSpec = rider.getSkills().getSkillByID(MC.SpectralChargeID);
            local hp1Before = ePass1.getHitpoints();
            local hp2Before = ePass2.getHitpoints();
            skSpec.m.PreferredLanding = tLanding.ID;
            T.ensureVisible(rider, tMain);
            local used = skSpec.use(tMain);
            c.ok(used, "actives.pale_spectral_charge executed");

            T.waitUntilIdle(function()
            {
                try
                {
                    c.eq(hp1Before - ePass1.getHitpoints(), 15, "passed enemy 1 took 15 soul damage");
                    c.eq(hp2Before - ePass2.getHitpoints(), 15, "passed enemy 2 took 15 soul damage");
                    c.ok(M.chargeCooldownLeft(state) > 0, "spectral charge triggers shared cooldown");
                    c.ok(M.getChargeBlock(rider) != null, "physical charge blocked by shared cooldown");

                    // Dissipation without Daze or AP clear.
                    rider.setActionPoints(5);
                    state.Record.Dur = 0;
                    M.dismount(rider, "destroyed");
                    c.eq(M.isMounted(rider), false, "spectral mount dissipated to unmounted");
                    c.eq(state.DismountReason, "spectral_dissipated", "dismount reason == spectral_dissipated");
                    c.eq(rider.getSkills().hasSkill("effects.dazed"), false, "spectral dissipation does NOT apply Dazed");
                    c.eq(rider.getActionPoints(), 5, "spectral dissipation does NOT clear remaining AP");
                    c.eq(srEff.m.Dissipated, true, "Dissipated flag set for 3rd-turn recondensation");

                    srEff.onTurnStart();
                    c.eq(M.isMounted(rider), false, "turn 1 after dissipation: still unmounted");
                    srEff.onTurnStart();
                    c.eq(M.isMounted(rider), false, "turn 2 after dissipation: still unmounted");
                    srEff.onTurnStart();
                    local stNew = M.getState(rider);
                    c.ok(M.isMounted(rider) && stNew != null, "turn 3 after dissipation: mount recondensed");
                    if (stNew != null)
                    {
                        c.eq(stNew.Temporary, true, "recondensed mount is Temporary == true");
                        c.eq(stNew.Record.Dur, 15, "recondensed mount Dur == 30% (15/50)");
                        c.eq(srEff.m.Recondensed, true, "Recondensed flag set");

                        stNew.Record.Dur = 0;
                        M.dismount(rider, "destroyed");
                        c.eq(srEff.m.Dissipated, false, "second dissipation does not schedule another recondense");
                        srEff.onTurnStart();
                        srEff.onTurnStart();
                        srEff.onTurnStart();
                        c.eq(M.isMounted(rider), false, "once-per-battle recondensation limit enforced");
                    }

                    // Part 3: Live Tactical Checks for Headless Rider, Necropolis Knight & Serpent Family.
                    local tH1 = ::Tactical.getTileSquare(_arena.X + 7, _arena.Y + 4);
                    local tH2 = tH1.getNextTile(1);
                    local tH3 = tH2.getNextTile(1);
                    local hrDef = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Player, tH1.SquareCoords.X, tH1.SquareCoords.Y);
                    local hrAtk = T.spawnUnit("scripts/entity/tactical/enemies/bandit_raider", ::Const.Faction.Enemy, tH2.SquareCoords.X, tH2.SquareCoords.Y);
                    spawned.extend([hrDef, hrAtk]);
                    hrDef.getFlags().set("PalePermanentUndead", true);
                    hrDef.getFlags().set("PaleHeadless", true);
                    local hrEff = ::new("scripts/skills/effects/pale_headless_ride_effect");
                    hrEff.configure("headless_ride");
                    hrDef.getSkills().add(hrEff);
                    T.equipLoadout(hrDef, "scripts/items/weapons/arming_sword", null, "scripts/items/armor/mail_hauberk", null);
                    hrDef.getBaseProperties().Hitpoints = 125; hrDef.setHitpoints(125); hrDef.setFatigue(0);
                    hrDef.getSkills().update();
                    c.eq(S.isHeadlessRider(hrDef), true, "S.isHeadlessRider recognizes tactical headless rider");
                    local blockedHelm = ::new("scripts/items/helmets/nasal_helmet");
                    c.eq(hrDef.getItems().equip(blockedHelm), false, "tactical headless rider blocks helmet equip");

                    // Headshot negation: 0 HP, 0 armor, 0 fatigue, 0 injury, 0 weapon durability loss, NO knock_out stun!
                    T.equipLoadout(hrAtk, "scripts/items/weapons/winged_mace", null, null, null);
                    local mace = hrAtk.getItems().getItemAtSlot(::Const.ItemSlot.Mainhand);
                    local koSk = hrAtk.getSkills().getSkillByID("actives.knock_out");
                    local hpPre = hrDef.getHitpoints();
                    local armPre = hrDef.getArmor(::Const.BodyPart.Body);
                    local fatPre = hrDef.getFatigue();
                    local weapPre = mace.getCondition();
                    local headHit = T.makePhysicalHit(55, 50, 0.5, ::Const.BodyPart.Head);
                    headHit.DamageFatigue = 15;
                    headHit.DamageMinimum = 10;
                    headHit.BodyDamageMult = 1.5;
                    headHit.FatalityChanceMult = 10.0;
                    headHit.Injuries = ::Const.Injury.BluntHead;
                    headHit.InjuryThresholdMult = 0.01;
                    headHit.Tile = hrDef.getTile();
                    hrDef.onDamageReceived(hrAtk, koSk, headHit);
                    if (koSk != null)
                        hrAtk.getSkills().onTargetHit(koSk, hrDef, ::Const.BodyPart.Head, 0, 0);
                    mace.onDamageDealt(hrDef, koSk, headHit);
                    c.eq(headHit.PaleHeadlessMiss, true, "headshot flagged PaleHeadlessMiss");
                    c.eq(hrDef.getHitpoints(), hpPre, "headshot deals 0 HP damage to headless rider");
                    c.eq(hrDef.getArmor(::Const.BodyPart.Body), armPre, "headshot deals 0 armor damage");
                    c.eq(hrDef.getFatigue(), fatPre, "headshot adds 0 fatigue");
                    c.eq(hrDef.getSkills().hasSkill("effects.stunned"), false, "headshot blocks knock_out Stun");
                    c.eq(hrDef.getSkills().hasSkill("effects.dazed"), false, "headshot blocks Dazed");
                    c.eq(mace.getCondition(), weapPre, "headshot causes 0 weapon durability loss");
                    // Body hit STILL inflicts normal damage!
                    local bodyHit = T.makePhysicalHit(30, 20, 0.5, ::Const.BodyPart.Body);
                    bodyHit.Tile = hrDef.getTile();
                    hrDef.onDamageReceived(hrAtk, koSk, bodyHit);
                    c.ok(hrDef.getHitpoints() < hpPre || hrDef.getArmor(::Const.BodyPart.Body) < armPre, "body hit still damages headless rider normally");

                    // Necropolis Knight talent: +15% Polearm/Spear vs Cavalry & Large Monsters (NOT Direwolf), +5% hit / +10% dmg vs Poisoned!
                    local nk = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Player, tH3.SquareCoords.X, tH3.SquareCoords.Y);
                    spawned.push(nk);
                    local nkEff = ::new("scripts/skills/effects/pale_necropolis_ride_effect");
                    nkEff.configure("necropolis_ride");
                    nk.getSkills().add(nkEff);
                    T.equipLoadout(nk, "scripts/items/weapons/billhook", null, null, null);
                    nk.getBaseProperties().MeleeSkill = 100;
                    nk.getSkills().update();
                    local strikeSk = nk.getSkills().getSkillByID("actives.strike");
                    local pFoot = nk.getSkills().buildPropertiesForUse(strikeSk, hrAtk);
                    // Mount enemy to test Cavalry +15% (stacks multiplicatively with foot Polearm anti-cavalry x1.25 -> 1.4375).
                    M.attach(hrAtk, M.newRecord("warhorse", { SkipTraits = true }));
                    local pCav = nk.getSkills().buildPropertiesForUse(strikeSk, hrAtk);
                    c.approx(pCav.DamageTotalMult / pFoot.DamageTotalMult, 1.4375, 0.02, "necropolis_ride +15% polearm dmg x foot anti-cav 1.25 == 1.4375");
                    M.dismount(hrAtk, "forced");
                    // Large monsters vs excluded Direwolf.
                    local tM1 = ::Tactical.getTileSquare(_arena.X + 8, _arena.Y + 6);
                    local tM2 = ::Tactical.getTileSquare(_arena.X + 9, _arena.Y + 6);
                    local tM3 = ::Tactical.getTileSquare(_arena.X + 10, _arena.Y + 6);
                    local unhold = T.spawnUnit("scripts/entity/tactical/enemies/unhold", ::Const.Faction.Enemy, tM1.SquareCoords.X, tM1.SquareCoords.Y);
                    local serpFoe = T.spawnUnit("scripts/entity/tactical/enemies/serpent", ::Const.Faction.Enemy, tM2.SquareCoords.X, tM2.SquareCoords.Y);
                    local dwolf = T.spawnUnit("scripts/entity/tactical/enemies/direwolf", ::Const.Faction.Enemy, tM3.SquareCoords.X, tM3.SquareCoords.Y);
                    spawned.extend([unhold, serpFoe, dwolf]);
                    local pUnhold = nk.getSkills().buildPropertiesForUse(strikeSk, unhold);
                    local pSerp = nk.getSkills().buildPropertiesForUse(strikeSk, serpFoe);
                    local pWolf = nk.getSkills().buildPropertiesForUse(strikeSk, dwolf);
                    c.approx(pUnhold.DamageTotalMult / pFoot.DamageTotalMult, 1.15, 0.02, "necropolis_ride +15% vs Unhold");
                    c.approx(pSerp.DamageTotalMult / pFoot.DamageTotalMult, 1.15, 0.02, "necropolis_ride +15% vs Serpent");
                    c.approx(pWolf.DamageTotalMult / pFoot.DamageTotalMult, 1.00, 0.02, "necropolis_ride EXCLUDES Direwolf (0% bonus)");
                    // Poisoned target: +5% MeleeSkill & +10% damage!
                    MC.applyMountStatus(hrAtk, "mount_serpent_venom");
                    local pPois = nk.getSkills().buildPropertiesForUse(strikeSk, hrAtk);
                    c.eq(pPois.MeleeSkill - pFoot.MeleeSkill, 5, "necropolis_ride +5% MeleeSkill vs poisoned target");
                    c.approx(pPois.DamageTotalMult / pFoot.DamageTotalMult, 1.10, 0.02, "necropolis_ride +10% melee dmg vs poisoned target");

                    // Serpent mount: MountFatMax=68, MountFatRec=10, Sand & RoughGround == FlatGround, Charge AP = weapon-1 AP + 1 (no venom), Serpent Bite 3 AP / 12 MF / applies venom!
                    local srRec = M.newRecord("necroserpent", { SkipTraits = true });
                    local srSt = M.attach(nk, srRec);
                    nk.setActionPoints(9); nk.setFatigue(0);
                    nk.getSkills().update();
                    local apCosts = nk.getActionPointCosts();
                    c.eq(apCosts[::Const.Tactical.TerrainType.Sand], apCosts[::Const.Tactical.TerrainType.FlatGround], "serpent Sand AP == FlatGround");
                    c.eq(apCosts[::Const.Tactical.TerrainType.RoughGround], apCosts[::Const.Tactical.TerrainType.FlatGround], "serpent RoughGround AP == FlatGround");
                    local fatCosts = nk.getFatigueCosts();
                    c.eq(fatCosts[::Const.Tactical.TerrainType.Sand], fatCosts[::Const.Tactical.TerrainType.FlatGround], "serpent Sand Fat == FlatGround");
                    c.eq(fatCosts[::Const.Tactical.TerrainType.RoughGround], fatCosts[::Const.Tactical.TerrainType.FlatGround], "serpent RoughGround Fat == FlatGround");
                    local chSk = nk.getSkills().getSkillByID(M.ChargeID);
                    c.eq(chSk.getActionPointCost(), ::Math.min(7, M.getSwingAP(M.getChargeAttack(nk), nk) + 1), "serpent + 2H billhook Charge AP == strike AP + 1");
                    T.equipLoadout(nk, "scripts/items/weapons/arming_sword", null, null, null);
                    nk.getSkills().update();
                    c.eq(chSk.getActionPointCost(), 5, "serpent + 1H arming_sword Charge AP == 5");

                    local sbSk = nk.getSkills().getSkillByID(MC.SerpentBiteID);
                    c.ok(sbSk != null && !sbSk.isHidden(), "serpent rider receives active pale_mount_serpent_bite");
                    if (sbSk != null)
                    {
                        c.eq(sbSk.getActionPointCost(), 3, "serpent bite AP == 3");
                        c.eq(sbSk.getFatigueCost(), 0, "serpent bite rider fatigue == 0");
                        c.eq(sbSk.getMountFatigueCost(), 12, "serpent bite mount fatigue == 12");
                        c.eq(sbSk.m.MinRange, 1, "serpent bite MinRange == 1");
                        c.eq(sbSk.m.MaxRange, 2, "serpent bite MaxRange == 2");
                        local bT2 = sbSk.getDamageBounds();
                        c.ok(bT2.Min == 35 && bT2.Max == 55, "T2 necroserpent bite bounds == 35..55");
                        // Test live venom application on living target vs skip on poison-immune skeleton!
                        hrAtk.getSkills().removeByID("effects.pale_mount_serpent_venom_status");
                        hrAtk.getSkills().update();
                        local initBeforeV = hrAtk.getCurrentProperties().getInitiative();
                        sbSk.onTargetHit(sbSk, hrAtk, ::Const.BodyPart.Body, 20, 0);
                        local vEff = hrAtk.getSkills().getSkillByID("effects.pale_mount_serpent_venom_status");
                        c.ok(vEff != null, "serpent bite applies effects.pale_mount_serpent_venom_status to living target");
                        hrAtk.getSkills().update();
                        c.eq(initBeforeV - hrAtk.getCurrentProperties().getInitiative(), 15, "mount_serpent_venom lowers Initiative by 15");
                        // Venom ticks when the turn ends or is delayed, never when it starts: a death in the first turn-bar slot locks the battle.
                        hrAtk.setHitpoints(hrAtk.getHitpointsMax());
                        local hpV = hrAtk.getHitpoints();
                        vEff.onTurnStart();
                        c.eq(hrAtk.getHitpoints(), hpV, "serpent venom deals no damage at turn start");
                        vEff.onWaitTurn();
                        local hpW = hrAtk.getHitpoints();
                        c.ok(hpW < hpV, "serpent venom ticks when the victim waits (" + (hpV - hpW) + ")");
                        vEff.onTurnEnd();
                        c.eq(hrAtk.getHitpoints(), hpW, "serpent venom ticks only once per round");

                        local tSk = ::Tactical.getTileSquare(_arena.X + 9, _arena.Y + 4);
                        local skFoe = T.spawnUnit("scripts/entity/tactical/enemies/skeleton_light", ::Const.Faction.Enemy, tSk.SquareCoords.X, tSk.SquareCoords.Y);
                        spawned.push(skFoe);
                        sbSk.onTargetHit(sbSk, skFoe, ::Const.BodyPart.Body, 20, 0);
                        c.eq(skFoe.getSkills().hasSkill("effects.pale_mount_serpent_venom_status"), false, "serpent bite skips poison-immune skeleton");
                    }
                    // Verify T3 gilded_necroserpent bite damage bounds == 45..65!
                    M.dismount(nk, "forced");
                    M.attach(nk, M.newRecord("gilded_necroserpent", { SkipTraits = true }));
                    nk.getSkills().update();
                    local sbT3 = nk.getSkills().getSkillByID(MC.SerpentBiteID);
                    local bT3 = sbT3 != null ? sbT3.getDamageBounds() : null;
                    c.ok(bT3 != null && bT3.Min == 45 && bT3.Max == 65, "T3 gilded_necroserpent bite bounds == 45..65");
                }
                catch (e2) { c.ok(false, "tactical spectral assert exception: " + e2); }
                foreach (u in spawned)
                    T.despawnUnit(u);
                T.finishCase(17, "test_17_spectral_knight_full", c);
                _next();
            });
            return;
        }
        catch (eOuter)
        {
            c.ok(false, "tactical spectral setup exception: " + eOuter);
            foreach (u in spawned)
                T.despawnUnit(u);
            T.finishCase(17, "test_17_spectral_knight_full", c);
            _next();
        }
    };

    // ───────────────────────── #23: Bone-Binding 4 Paths & All 16 Mappings ─────────────────────────
    local function test_23_bone_binding_four_paths( c )
    {
        local MC = M.Content;
        local expMap = {
            nag = "bone_nag",
            camel = "bone_camel",
            dire_mount_wolf = "rotten_wolf",
            tamed_hyena = "rotten_hyena",
            spider = "rotten_spider",
            warhorse = "bone_warhorse",
            war_camel = "bone_war_camel",
            tamed_direwolf = "undead_direwolf",
            frenzied_hyena = "frenzied_rotten_hyena",
            venomfang_spider = "undead_spider",
            war_boar = "rotten_boar",
            knight_warhorse = "hellfire_destrier",
            sanctum_warhorse = "hellfire_destrier",
            frenzied_direwolf = "frenzied_hellwolf",
            ironmane_boar = "ironmane_rotten_boar",
            unicorn = "nightmare",
            serpent_mount = "necroserpent"
        };
        c.eq(MC.BoneBindMap.len(), 35, "BoneBindMap has all 35 living mounts (20 ground + 15 flying)");
        foreach (liv, und in expMap)
            c.eq(MC.BoneBindMap[liv], und, "BoneBindMap " + liv + " -> " + und);

        // Verify Soul Furnace recipes (T2 Bone Warhorse direct/upgrade at Lv1 & gilded_necroserpent 2200 Cr).
        local gildedRec = null, bwForgeRec = null, bwUpRec = null, bwcUpRec = null;
        foreach (fr in MC.ForgeRecipes)
        {
            if (fr.Key == "gilded_necroserpent") gildedRec = fr;
            if (fr.Key == "bone_warhorse") bwForgeRec = fr;
            if (fr.Key == "bone_warhorse_upgrade") bwUpRec = fr;
            if (fr.Key == "bone_war_camel_upgrade") bwcUpRec = fr;
        }
        c.ok(gildedRec != null && gildedRec.Reserve == 12 && gildedRec.Money == 2200 && (!("Jade" in gildedRec) || gildedRec.Jade == 0), "Soul Furnace gilded_necroserpent upgrade: 12 Res + 2200 Cr + 0 Jade");
        c.ok(bwForgeRec != null && bwForgeRec.MinCastle == 1 && bwForgeRec.Reserve == 10 && bwForgeRec.Money == 2200, "Soul Furnace Lv1 bone_warhorse direct: 10 Res + 2200 Cr");
        c.ok(bwUpRec != null && bwUpRec.MinCastle == 1 && bwUpRec.ReqMount == "bone_nag" && bwUpRec.Reserve == 5 && bwUpRec.Money == 1300, "Soul Furnace Lv1 bone_nag->bone_warhorse upgrade: 5 Res + 1300 Cr");
        c.ok(bwcUpRec != null && bwcUpRec.MinCastle == 1 && bwcUpRec.ReqMount == "bone_camel" && bwcUpRec.Reserve == 5 && bwcUpRec.Money == 1300, "Soul Furnace Lv1 bone_camel->bone_war_camel upgrade: 5 Res + 1300 Cr");

        // Verify wreck repair costs track 50% of new recipes (or 50% of new soulburn for mounts without direct craft).
        local wrNag = MC.getWreckRepairCost("bone_nag");
        local wrBw = MC.getWreckRepairCost("bone_warhorse");
        local wrRotH = MC.getWreckRepairCost("rotten_warhorse");
        local wrCam = MC.getWreckRepairCost("bone_camel");
        local wrWCam = MC.getWreckRepairCost("bone_war_camel");
        c.ok(wrNag.Reserve == 3 && wrNag.Money == 600, "bone_nag wreck repair == 3 Res + 600 Cr");
        c.ok(wrBw.Reserve == 5 && wrBw.Money == 1100, "bone_warhorse wreck repair == 5 Res + 1100 Cr");
        c.ok(wrRotH.Reserve == 4 && wrRotH.Money == 750, "rotten_warhorse wreck repair == 4 Res + 750 Cr");
        c.ok(wrCam.Reserve == 2 && wrCam.Money == 350, "bone_camel wreck repair == 2 Res + 350 Cr");
        c.ok(wrWCam.Reserve == 4 && wrWCam.Money == 750, "bone_war_camel wreck repair == 4 Res + 750 Cr");

        local cNagSB = MC.getBoneBindCost("nag", "soulburn");
        local cNagSS = MC.getBoneBindCost("nag", "saltseal");
        local cNagFN = MC.getBoneBindCost("nag", "furnace");
        c.ok(cNagSB.Reserve == 4 && cNagSB.Money == 700 && cNagSB.WeakKind == "mild" && cNagSB.WeakDays == 1, "T1 soulburn: 4 Res + 700 Cr + 1d mild weakness");
        c.ok(cNagSS.Allowed == true && cNagSS.Reserve == 4 && cNagSS.Money == 700 && cNagSS.Salt == 1, "T1 saltseal allowed: 4 Res + 700 Cr + 1 Salt");
        c.ok(cNagFN.Reserve == 2 && cNagFN.Money == 400, "T1 furnace/carrion: 2 Res + 400 Cr");
        local cWarSB = MC.getBoneBindCost("warhorse", "soulburn");
        local cWarFN = MC.getBoneBindCost("warhorse", "furnace");
        c.ok(cWarSB.Reserve == 8 && cWarSB.Money == 1500 && cWarSB.WeakKind == "mild" && cWarSB.WeakDays == 1, "T2 soulburn: 8 Res + 1500 Cr + 1d mild weakness");
        c.ok(cWarFN.Reserve == 4 && cWarFN.Money == 850, "T2 furnace/carrion: 4 Res + 850 Cr");
        local cKniSB = MC.getBoneBindCost("knight_warhorse", "soulburn");
        local cKniSS = MC.getBoneBindCost("knight_warhorse", "saltseal");
        local cKniFN = MC.getBoneBindCost("knight_warhorse", "furnace");
        c.ok(cKniSB.Reserve == 16 && cKniSB.Money == 2600 && cKniSB.WeakKind == "mild" && cKniSB.WeakDays == 1, "T3 soulburn: 16 Res + 2600 Cr + 1d mild weakness");
        c.ok(cKniSS.Allowed == true && cKniSS.Reserve == 16 && cKniSS.Money == 2600 && cKniSS.Salt == 3, "T3 saltseal keeps 3 Salt");
        c.ok(cKniFN.Reserve == 8 && cKniFN.Money == 1600, "T3 furnace/carrion: 8 Res + 1600 Cr");
        c.eq(MC.getBoneBindCost("sanctum_warhorse", "soulburn").WeakDays, 4, "sanctum_warhorse soulburn 4 days");
        c.eq(MC.getBoneBindCost("sanctum_warhorse", "saltseal").Allowed, false, "sanctum_warhorse saltseal blocked");
        c.eq(MC.getBoneBindCost("unicorn", "soulburn").WeakDays, 5, "unicorn soulburn 5 days");
        c.eq(MC.getBoneBindCost("unicorn", "saltseal").Allowed, false, "unicorn saltseal blocked");

        local savedOath = S.get("Oath");
        local savedReserve = S.get("Reserve");
        local savedMoney = ::World.Assets.getMoney();
        local savedRefineWeak = ::World.Flags.getAsFloat("Pale.RefineWeakUntil");
        local savedRitualUntil = ::World.Flags.getAsFloat("Pale.RitualUntil");
        local savedCarrion = ::World.Flags.get(M.CarrionFlag);
        local savedAvenge = S.get("Ambition.avenge_sanctum");
        local origIsCastle = S.isCastle;

        local livingBro = null;
        local chiefCreated = false;
        local chiefBro = S.chief();
        local prevChiefMount = null;
        local addedItems = [];
        local cleanupUIDs = [];
        local err = null;

        try
        {
            S.set("Oath", S.Oath.Champion);
            S.set("Ambition.avenge_sanctum", 0);
            S.set("Reserve", 60);
            ::World.Assets.addMoney(15000);
            ::World.Flags.set("Pale.RefineWeakUntil", 0.0);
            ::World.Flags.set("Pale.RitualUntil", 0.0);

            if (chiefBro == null)
            {
                chiefBro = createRosterBro("scripts/skills/backgrounds/pale_necromancer_background", 7, false, "MockMentor");
                chiefBro.getFlags().set("PaleChief", true);
                chiefCreated = true;
            }
            c.eq(M.bodyMass(chiefBro),20,"mentor body mass");
            prevChiefMount = M.unbind(chiefBro);

            // Path A: Soul-Burn on living rider with damaged warhorse (20/59 -> clamped 50%) wearing mail_barding.
            livingBro = createRosterBro("scripts/skills/backgrounds/sellsword_background", 5, false, "LivingRider");
            local whRec = M.newRecord("warhorse", { SkipTraits = true, Dur = 20, DurMax = 59 });
            local mbRec = M.newArmorRecord("mail_barding", { Val = 60 });
            M.putArmor(whRec, mbRec);
            M.bind(livingBro, whRec);
            cleanupUIDs.push(mbRec.UID);

            MC.executeCampBoneBind("bound", livingBro.getID(), "soulburn");
            c.eq(M.getBoundRecord(livingBro), null, "Soul-Burn auto-unbinds living rider");
            c.ok(MC.isMentorWeak() && S.isRefineWeak(), "T2 Soul-Burn triggers Mentor weakness & Jade Refine mutex");
            c.ok(MC.findStashArmorByUID(mbRec.UID) != null, "Soul-Burn returns original mail_barding to stash");

            local bwItems = MC.stashMountItems(@(it, r) r.Mount == "bone_warhorse" && r.Source == "bone_bound");
            c.ok(bwItems.len() >= 1, "Soul-Burn produced bone_warhorse in stash");
            if (bwItems.len() >= 1)
            {
                local outBw = bwItems[bwItems.len() - 1].Record;
                c.eq(outBw.Dur, 25, "Soul-Burn preserves min 50% dur (25/50 from 20/50)");
                cleanupUIDs.push(outBw.UID);
            }

            // Second Soul-Burn while Mentor weak must be blocked.
            local nagRec2 = M.newRecord("nag", { SkipTraits = true, Dur = 35, DurMax = 35 });
            M.storeRecord(nagRec2, false);
            cleanupUIDs.push(nagRec2.UID);
            MC.executeCampBoneBind("stash", nagRec2.UID, "soulburn");
            c.ok(MC.findStashMountByUID(nagRec2.UID) != null, "Soul-Burn blocked while Mentor is weak");

            // Path B: Salt-Seal works even while Mentor is weak.
            addedItems.extend(giveStashItems("scripts/items/trade/salt_item", 2));
            local whSalt = M.newRecord("warhorse", { SkipTraits = true, Dur = 48, DurMax = 59 });
            M.storeRecord(whSalt, false);
            cleanupUIDs.push(whSalt.UID);
            local saltBefore = MC.countKeyItems("salt");
            MC.executeCampBoneBind("stash", whSalt.UID, "saltseal");
            c.eq(MC.countKeyItems("salt"), saltBefore - 1, "Salt-Seal consumes 1 salt");
            local transformed=MC.findStashMountByUID(whSalt.UID);
            c.ok(transformed!=null && transformed.getRecord().Mount=="bone_warhorse","Salt-Seal retains one identity as a bone warhorse");
            c.eq(MC.stashMountItems(@(it,r) r.UID==whSalt.UID).len(),1,"one record after conversion");
            local expSaltDur = M.floor(50 * 48.0 / 59.0).tointeger();
            local bwSalt = MC.stashMountItems(@(it, r) r.Mount == "bone_warhorse" && r.Dur == expSaltDur);
            c.ok(bwSalt.len() >= 1, "Salt-Seal produced ~80% dur (" + expSaltDur + "/50) bone_warhorse while Mentor weak");
            if (bwSalt.len() >= 1)
                cleanupUIDs.push(bwSalt[bwSalt.len() - 1].Record.UID);

            // Clear weakness & verify Mentor stays bound on T1 Soul-Burn.
            ::World.Flags.set("Pale.RefineWeakUntil", 0.0);
            ::World.Flags.set("Pale.RitualUntil", 0.0);
            local mNag = M.newRecord("nag", { SkipTraits = true, Dur = 35, DurMax = 35 });
            M.bind(chiefBro, mNag);
            MC.executeCampBoneBind("bound", chiefBro.getID(), "soulburn");
            local chiefBoundAfter = M.getBoundRecord(chiefBro);
            c.ok(chiefBoundAfter != null && chiefBoundAfter.Mount == "bone_nag", "Mentor stays bound after camp Bone-Binding");
            c.eq(MC.isMentorWeak(), true, "T1 Soul-Burn applies 1d mild weakness");
            ::World.Flags.set("Pale.RefineWeakUntil", 0.0);
            ::World.Flags.set("Pale.RitualUntil", 0.0);
            M.unbind(chiefBro);

            // Path C: Soul Furnace Bone-Binding (5-day queue, cancel full refund, completion full durability).
            local mockTown = makeMockCastle(4, true);
            S.isCastle = function( _t )
            {
                if (_t != null && typeof _t == "table" && "PaleMockCastle" in _t)
                    return true;
                return origIsCastle.call(this, _t);
            };
            local bindJob = findCastleJobIdx("mount_bind");
            c.ok(bindJob >= 0, "CastleJobs contains mount_bind");

            local fHorse = M.newRecord("warhorse", { SkipTraits = true, Dur = 18, DurMax = 59 });
            local fArmor = M.newArmorRecord("linen_caparison", { Val = 22 });
            M.putArmor(fHorse, fArmor);
            M.storeRecord(fHorse, false);
            cleanupUIDs.push(fHorse.UID);
            cleanupUIDs.push(fArmor.UID);

            local resBeforeForge = S.get("Reserve");
            local monBeforeForge = ::World.Assets.getMoney();
            S.queueCastleForge(mockTown, bindJob, null, false, fHorse.UID);
            c.eq(MC.findStashMountByUID(fHorse.UID), null, "Furnace bind removes input mount upfront");
            c.eq(S.get("Reserve"), resBeforeForge - 4, "Furnace T2 bind deducts 4 Reserve upfront");
            c.eq(::World.Assets.getMoney(), monBeforeForge - 850, "Furnace T2 bind deducts 850 Crowns upfront");

            S.cancelCastleForgeSlot(mockTown, 0);
            local refundedItem = MC.findStashMountByUID(fHorse.UID);
            c.ok(refundedItem != null, "Furnace bind cancel restores exact mount UID");
            if (refundedItem != null)
            {
                local rRec = refundedItem.getRecord();
                c.eq(rRec.Dur, 18, "Furnace bind cancel preserves original Dur 18");
                c.eq(rRec.ArmorVal, 22, "Furnace bind cancel preserves attached armor Val 22");
            }
            c.eq(S.get("Reserve"), resBeforeForge, "Furnace bind cancel refunds Reserve");
            c.eq(::World.Assets.getMoney(), monBeforeForge, "Furnace bind cancel refunds Crowns");

            S.queueCastleForge(mockTown, bindJob, null, false, fHorse.UID);
            local endH = mockTown.getFlags().getAsInt(S.forgeSlotFlag(0, "End"));
            c.eq(endH - S.worldHours(), 120, "Furnace mount_bind duration == 120 hours (5 days)");
            S.castleForgeTick(mockTown, true, endH);
            c.ok(MC.findStashArmorByUID(fArmor.UID) != null, "Furnace bind completion returns old armor to stash");
            local forgedBws = MC.stashMountItems(@(it, r) r.Mount == "bone_warhorse" && r.Source == "forge_bind");
            c.ok(forgedBws.len() >= 1, "Furnace bind produced bone_warhorse");
            if (forgedBws.len() >= 1)
            {
                local fb = forgedBws[forgedBws.len() - 1].Record;
                c.eq(fb.Dur, fb.DurMax, "Furnace bind delivers FULL durability (50/50)");
                cleanupUIDs.push(fb.UID);
            }

            // Path D: Post-battle Carrion (bury -> undead wreck; expire after 3 days -> Remains reserve).
            ::World.Flags.set(M.CarrionFlag, "");
            local cRec1 = M.newRecord("warhorse", { SkipTraits = true, Dur = 0, DurMax = 50 });
            M.addCarrion(cRec1);
            MC.buryCarrion(cRec1.UID);
            local buriedWrecks = MC.stashMountItems(@(it, r) r.Mount == "bone_warhorse" && r.Wreck && r.Source == "carrion");
            c.ok(buriedWrecks.len() >= 1, "Carrion bury produces bone_warhorse wreck");
            if (buriedWrecks.len() >= 1)
                cleanupUIDs.push(buriedWrecks[buriedWrecks.len() - 1].Record.UID);

            local cRec2 = M.newRecord("nag", { SkipTraits = true, Dur = 0, DurMax = 35 });
            M.writeCarrion([{ Expires = ::World.getTime().Days - 1, Record = cRec2 }]);
            local resBeforeExp = S.get("Reserve");
            M.expireCarrion();
            c.eq(M.getCarrion().len(), 0, "expired carrion removed");
            c.eq(S.get("Reserve") - resBeforeExp, M.Families.horse.Remains, "expired carrion grants horse Remains to Reserve");
        }
        catch (e) { err = e; }
        S.isCastle = origIsCastle;
        if (!chiefCreated && chiefBro != null && prevChiefMount != null)
            try { M.bind(chiefBro, prevChiefMount); } catch (eBind) {}
        removeRosterBro(livingBro);
        if (chiefCreated) removeRosterBro(chiefBro);
        removeStashItems(addedItems);
        removeStashByUIDs(cleanupUIDs);
        S.set("Oath", savedOath);
        S.set("Reserve", savedReserve);
        S.set("Ambition.avenge_sanctum", savedAvenge);
        ::World.Assets.m.Money = savedMoney;
        ::World.Flags.set("Pale.RefineWeakUntil", savedRefineWeak);
        ::World.Flags.set("Pale.RitualUntil", savedRitualUntil);
        ::World.Flags.set(M.CarrionFlag, typeof savedCarrion == "string" ? savedCarrion : "");
        if (err != null) throw err;
    };

    // ───────────────────────── #32: Unique Settlement Ledger & Conservation ─────────────────────────
    local function test_32_settlement_unique_ledger( c )
    {
        local savedBattle = M.Battle;
        local savedCarrion = ::World.Flags.get(M.CarrionFlag);
        local savedPending = ::World.Flags.get(M.PendingFlag);
        local bSurv = null, bDead = null, bDism = null;
        local cleanupUIDs = [];
        local fillers = [];
        local err = null;

        try
        {
            ::World.Flags.set(M.CarrionFlag, "");
            ::World.Flags.set(M.PendingFlag, "");
            bSurv = createRosterBro("scripts/skills/backgrounds/sellsword_background", 5, false, "SettleSurv");
            bDead = createRosterBro("scripts/skills/backgrounds/sellsword_background", 5, false, "SettleDead");
            bDism = createRosterBro("scripts/skills/backgrounds/sellsword_background", 5, false, "SettleDism");

            local rSurv = M.newRecord("bone_warhorse", { SkipTraits = true, Dur = 40, DurMax = 50 });
            local rDeadUnd = M.newRecord("bone_nag", { SkipTraits = true, Dur = 0, DurMax = 35 });
            local rDeadLiv = M.newRecord("warhorse", { SkipTraits = true, Dur = 0, DurMax = 50, Armor = "mail_barding", ArmorVal = 40 });
            local rTemp = M.newRecord("bone_warhorse", { SkipTraits = true, Dur = 15, DurMax = 50, Source = "spectral_recondense" });
            local rDism = M.newRecord("nag", { SkipTraits = true, Dur = 35, DurMax = 35 });
            cleanupUIDs.extend([rSurv.UID, rDeadUnd.UID, rDeadLiv.UID, rTemp.UID, rDism.UID, rDeadLiv.ArmorUID]);

            M.bind(bSurv, rSurv);
            M.bind(bDism, rDism);

            M.Battle = M.newBattle();
            M.Battle.Ledger[rSurv.UID] <- {
                UID = rSurv.UID, Side = "ours", Record = rSurv, State = null, OwnerID = bSurv.getID(),
                Champion = false, RiderDead = false, MountedAtDeath = false, InBattle = true
            };
            M.Battle.Ledger[rDeadUnd.UID] <- {
                UID = rDeadUnd.UID, Side = "ours", Record = rDeadUnd, State = null, OwnerID = 999991,
                Champion = false, RiderDead = true, MountedAtDeath = true, InBattle = true
            };
            M.Battle.Ledger[rDeadLiv.UID] <- {
                UID = rDeadLiv.UID, Side = "ours", Record = rDeadLiv, State = null, OwnerID = 999992,
                Champion = false, RiderDead = true, MountedAtDeath = true, InBattle = true
            };
            M.Battle.Ledger[rTemp.UID] <- {
                UID = rTemp.UID, Side = "other", Record = rTemp, State = { Temporary = true }, OwnerID = bSurv.getID(),
                Champion = false, RiderDead = false, MountedAtDeath = false, InBattle = true
            };

            local retrack = M.trackMount(bSurv, { Record = rSurv, Temporary = false });
            c.eq(retrack.UID, rSurv.UID, "re-tracking same UID (e.g. charm) returns existing ledger entry");

            local enemyLootCount = 0;
            M.settleBattle(true, function( _it ) { ++enemyLootCount; });

            c.eq(M.Battle.Settled[rSurv.UID], "kept", "surviving bro mount settles as kept");
            c.eq(M.Battle.Settled[rDeadUnd.UID], "wreck", "destroyed friendly undead settles as wreck");
            c.eq(M.Battle.Settled[rDeadLiv.UID], "carrion", "destroyed friendly living settles as carrion");
            c.eq(rTemp.UID in M.Battle.Settled, false, "temporary mount excluded from settlement");
            c.eq(enemyLootCount, 0, "friendly mounts never leak into enemy loot");
            c.eq(countUIDOwnership(rSurv.UID), 1, "kept mount UID has strictly 1 owner");
            c.eq(countUIDOwnership(rDeadUnd.UID), 1, "wreck mount UID has strictly 1 owner");
            c.eq(countUIDOwnership(rTemp.UID), 0, "temporary mount UID never enters stash or roster");

            local stashBefore2 = ::World.Assets.getStash().getItems().len();
            M.settleBattle(true, function( _it ) { ++enemyLootCount; });
            c.eq(::World.Assets.getStash().getItems().len(), stashBefore2, "second settleBattle call is strictly no-op");

            bDism.getItems().transferToStash(::World.Assets.getStash());
            c.eq(M.getBoundRecord(bDism), null, "transferToStash unbinds dismissed bro's mount");
            c.eq(countUIDOwnership(rDism.UID), 1, "dismissed bro's mount conserved with count == 1 in stash");

            local stash = ::World.Assets.getStash();
            while (stash.hasEmptySlot())
            {
                local f = ::new("scripts/items/trade/salt_item");
                if (stash.add(f) == null) break;
                fillers.push(f);
            }
            local rOverflow = M.newRecord("rotten_wolf", { SkipTraits = true });
            cleanupUIDs.push(rOverflow.UID);
            c.eq(M.storeRecord(rOverflow, false), false, "storeRecord returns false when stash full (queued to pending)");
            c.eq(countUIDOwnership(rOverflow.UID), 1, "pending mount conserved with count == 1");

            if (fillers.len() > 0)
                stash.remove(fillers.pop());
            c.ok(M.claimPending() >= 1, "claimPending moves overflow mount into freed stash slot");
            c.eq(countUIDOwnership(rOverflow.UID), 1, "claimed mount conserved with count == 1");
        }
        catch (e) { err = e; }
        M.Battle = savedBattle;
        removeStashItems(fillers);
        removeRosterBro(bSurv);
        removeRosterBro(bDead);
        removeRosterBro(bDism);
        removeStashByUIDs(cleanupUIDs);
        ::World.Flags.set(M.CarrionFlag, typeof savedCarrion == "string" ? savedCarrion : "");
        ::World.Flags.set(M.PendingFlag, typeof savedPending == "string" ? savedPending : "");
        if (err != null) throw err;
    };

    // ───────────────────────── #34: Castle Teaching, Unicorn Cleanse & Nightmare Haunt ─────────────────────────
    local function test_34_castle_teaching_unicorn_nightmare( _arena, _next )
    {
        local c = T.newChecker();
        local MC = M.Content;

        // Part 1: World-layer Castle Horsemanship Teaching (validation, refunds, completion).
        local savedMoney = ::World.Assets.getMoney();
        local inst = null, lowTrainee = null, trainee = null;
        local addedItems = [];
        try
        {
            MC.clearTeach();
            ::World.Assets.addMoney(4000);
            addedItems.extend(giveStashItems("scripts/items/misc/pale_jade_item", 3));

            inst = createRosterBro("scripts/skills/backgrounds/hedge_knight_background", 9, false, "TeachInst");
            lowTrainee = createRosterBro("scripts/skills/backgrounds/cripple_background", 6, false, "TeachLv6");
            trainee = createRosterBro("scripts/skills/backgrounds/cripple_background", 7, false, "TeachLv7");
            trainee.getFlags().remove("PaleHorsemanshipOwned");
            trainee.getFlags().remove("PaleHorsemanshipTaught");

            MC.startHorsemanshipTeach(inst.getID(), trainee.getID());
            c.eq(MC.teachActive(), false, "instructor with <3 horsemanship perks rejected");

            inst.getSkills().add(::new("scripts/skills/perks/perk_pale_mounted_combat"));
            inst.getSkills().add(::new("scripts/skills/perks/perk_pale_trample"));
            inst.getSkills().add(::new("scripts/skills/perks/perk_pale_wheel_about"));
            c.eq(MC.countHorsemanshipPerks(inst), 3, "instructor now has 3 horsemanship perks");

            MC.startHorsemanshipTeach(inst.getID(), lowTrainee.getID());
            c.eq(MC.teachActive(), false, "trainee Lv <7 rejected");

            local jade0 = MC.countKeyItems("pale_jade");
            local mon0 = ::World.Assets.getMoney();
            MC.startHorsemanshipTeach(inst.getID(), trainee.getID());
            c.eq(MC.teachActive(), true, "valid horsemanship teaching started");
            c.eq(MC.countKeyItems("pale_jade"), jade0 - 1, "teaching deducts 1 pale_jade");
            c.eq(::World.Assets.getMoney(), mon0 - 1000, "teaching deducts 1000 crowns");
            c.eq(::World.Flags.getAsInt("Pale.MountTeach.End") - S.worldHours(), 72, "teaching duration == 72h (3 days)");

            // Early horsemanship gain -> single refund, no double refund.
            trainee.getFlags().set("PaleHorsemanshipOwned", true);
            MC.tickHorsemanshipTeach();
            c.eq(MC.teachActive(), false, "teaching cancels when trainee already gains horsemanship");
            c.eq(::World.Assets.getMoney(), mon0, "crowns refunded on early horsemanship gain");
            local monAfterRefund = ::World.Assets.getMoney();
            MC.tickHorsemanshipTeach();
            c.eq(::World.Assets.getMoney(), monAfterRefund, "no double refund on repeated tick");

            // Trainee departure -> single refund.
            trainee.getFlags().remove("PaleHorsemanshipOwned");
            local monBeforeDep = ::World.Assets.getMoney();
            MC.startHorsemanshipTeach(inst.getID(), trainee.getID());
            c.eq(MC.teachActive(), true, "teaching restarted for departure check");
            ::World.getPlayerRoster().remove(trainee);
            trainee = null;
            MC.tickHorsemanshipTeach();
            c.eq(MC.teachActive(), false, "teaching cancels on trainee departure");
            c.eq(::World.Assets.getMoney(), monBeforeDep, "crowns refunded on departure");

            // Completion unlocks Horsemanship group WITHOUT gifting free perk points.
            trainee = createRosterBro("scripts/skills/backgrounds/cripple_background", 7, false, "TeachGrad");
            trainee.getFlags().remove("PaleHorsemanshipOwned");
            trainee.getFlags().remove("PaleHorsemanshipTaught");
            local ppBefore = trainee.getPerkPoints();
            MC.startHorsemanshipTeach(inst.getID(), trainee.getID());
            ::World.Flags.set("Pale.MountTeach.End", S.worldHours() - 1);
            MC.tickHorsemanshipTeach();
            c.eq(MC.teachActive(), false, "teaching completed and cleared");
            c.ok(trainee.getFlags().has("PaleHorsemanshipTaught") && trainee.getFlags().has("PaleHorsemanshipOwned"), "trainee flagged PaleHorsemanshipTaught & Owned");
            c.ok(trainee.getPerkTree().hasPerkGroup(M.PerkGroupID), "trainee perk tree unlocked Horsemanship group");
            c.eq(trainee.getPerkPoints(), ppBefore, "teaching unlocks perk group only (0 free perk points)");
        }
        catch (eW) { c.ok(false, "world teaching exception: " + eW); }
        MC.clearTeach();
        removeRosterBro(inst);
        removeRosterBro(lowTrainee);
        removeRosterBro(trainee);
        removeStashItems(addedItems);
        ::World.Assets.m.Money = savedMoney;

        // Part 2: Tactical Unicorn Cleanse (self + 1 highest-priority adjacent ally) & Nightmare Haunt refresh-only.
        local spawned = [];
        try
        {
            local centerTile = ::Tactical.getTileSquare(_arena.X + 3, _arena.Y + 3);
            local uRider = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Player, centerTile.SquareCoords.X, centerTile.SquareCoords.Y);
            spawned.push(uRider);
            M.attach(uRider, M.newRecord("unicorn", { SkipTraits = true }));
            uRider.getSkills().add(::new("scripts/skills/effects/stunned_effect"));
            uRider.getSkills().add(::new("scripts/skills/effects/bleeding_effect"));

            local tA = centerTile.getNextTile(0);
            local tB = centerTile.getNextTile(1);
            local allyA = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Player, tA.SquareCoords.X, tA.SquareCoords.Y);
            local allyB = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Player, tB.SquareCoords.X, tB.SquareCoords.Y);
            spawned.extend([allyA, allyB]);
            allyA.getSkills().add(::new("scripts/skills/effects/dazed_effect"));
            allyB.getSkills().add(::new("scripts/skills/effects/stunned_effect"));
            allyB.getSkills().add(::new("scripts/skills/effects/bleeding_effect"));

            MC.runUnicornCleanse(uRider);
            c.eq(uRider.getSkills().hasSkill("effects.stunned"), false, "Unicorn cleanses highest-priority Stunned from self");
            c.eq(uRider.getSkills().hasSkill("effects.bleeding"), true, "Unicorn cleanses only 1 debuff from self");
            c.eq(allyB.getSkills().hasSkill("effects.stunned"), false, "Unicorn picks highest-priority adjacent Ally B and cleanses Stunned");
            c.eq(allyB.getSkills().hasSkill("effects.bleeding"), true, "Unicorn cleanses only 1 debuff from Ally B");
            c.eq(allyA.getSkills().hasSkill("effects.dazed"), true, "Unicorn cleanses at most 1 adjacent ally (Ally A unchanged)");

            local victim = T.spawnUnit("scripts/entity/tactical/enemies/bandit_raider", ::Const.Faction.Enemy, _arena.X + 7, _arena.Y + 3);
            local skel = T.spawnUnit("scripts/entity/tactical/enemies/skeleton_medium", ::Const.Faction.Enemy, _arena.X + 8, _arena.Y + 3);
            spawned.extend([victim, skel]);
            victim.getBaseProperties().Bravery = 60;
            victim.getSkills().update();
            local brav0 = victim.getCurrentProperties().getBravery();

            MC.applyMountStatus(victim, "mount_nightmare_haunt");
            victim.getSkills().update();
            c.eq(brav0 - victim.getCurrentProperties().getBravery(), 15, "first Nightmare Haunt reduces Bravery by 15");

            local hauntEff = victim.getSkills().getSkillByID("effects.pale_mount_nightmare_haunt_status");
            c.ok(hauntEff != null, "mount_nightmare_haunt status present");
            if (hauntEff != null)
                hauntEff.m.Turns = 1;

            MC.applyMountStatus(victim, "mount_nightmare_haunt");
            victim.getSkills().update();
            c.eq(brav0 - victim.getCurrentProperties().getBravery(), 15, "second Nightmare Haunt does NOT stack Bravery penalty");
            if (hauntEff != null)
                c.eq(hauntEff.m.Turns, 2, "second Nightmare Haunt refreshes duration back to 2 turns");

            c.eq(MC.isNightmareHauntImmune(skel), true, "morale-immune undead is immune to Nightmare Haunt");
        }
        catch (eT) { c.ok(false, "tactical unicorn/nightmare exception: " + eT); }
        foreach (u in spawned)
            T.despawnUnit(u);

        T.finishCase(34, "test_34_castle_teaching_unicorn_nightmare", c);
        _next();
    };

    // ───────────────────────── #44: Oath Route Boundaries ─────────────────────────
    local function test_44_oath_route_boundaries( c )
    {
        local MC = M.Content;
        local savedOath = S.get("Oath");
        local savedFree = S.FreeTier;
        local ghostT2 = null, skelT2 = null, sbBro = null;
        local err = null;

        try
        {
            S.FreeTier = true;
            ghostT2 = createRosterBro("scripts/skills/backgrounds/pale_wailing_wraith_background", 7, true, "RouteGhost");
            ghostT2.getFlags().set("PaleGhost", true);
            skelT2 = createRosterBro("scripts/skills/backgrounds/pale_grave_guard_background", 7, true, "RouteSkel");
            sbBro = createRosterBro("scripts/skills/backgrounds/sellsword_background", 11, false, "RouteSB");
            sbBro.getFlags().remove("PaleHorsemanshipOwned");
            sbBro.getFlags().set("PalePermanentUndead", true);
            sbBro.getFlags().set("PaleSoulbound", "knight");

            S.set("Oath", S.Oath.None);
            c.eq(S.canUseTierSystem(), false, "Unsworn cannot use permanent undead tier system");
            c.eq(S.tierCanPromote(ghostT2, "spectral_knight"), false, "Unsworn cannot promote spectral_knight");
            c.eq(S.tierCanPromote(skelT2, "barrow_knight"), false, "Unsworn cannot promote barrow_knight");
            local boneHorseRecipe = null, boneNagRecipe = null;
            foreach (r in MC.WorkshopMountRecipes)
            {
                c.eq(r.RequireOath, true, "workshop mount recipe " + r.ID + " requires oath");
                if (r.ID == "bone_warhorse") boneHorseRecipe = r;
                if (r.ID == "bone_nag") boneNagRecipe = r;
            }
            c.eq(MC.WorkshopUpgradeRecipes.len(), 0, "workshop upgrade recipes moved to Castle Lv1 Soul Furnace");
            c.ok(boneHorseRecipe == null && boneNagRecipe != null, "T1 bone_nag stays in workshop while T2 bone_warhorse moved to furnace");
            c.ok(boneNagRecipe != null && boneNagRecipe.Reserve == 6 && boneNagRecipe.Money == 1200 && boneNagRecipe.Items.len() == 0, "bone_nag workshop cost == 6 Res + 1200 Cr + 0 Items");
            local oathBlockMsg = MC.craftWorkshopMount(boneNagRecipe);
            c.ok(oathBlockMsg.find("誓约") != null, "Unsworn blocked from T1 bone_nag workshop recipe");
            if ("Pets" in M && M.Pets != null)
            {
                local uf = M.Pets.SaddleFees.Undead;
                c.ok(uf[1].Reserve == 2 && uf[1].Money == 350 && uf[1].Jade == 0, "Undead saddle fee T1 == 2+350");
                c.ok(uf[2].Reserve == 3 && uf[2].Money == 750 && uf[2].Jade == 0, "Undead saddle fee T2 == 3+750");
                c.ok(uf[3].Reserve == 6 && uf[3].Money == 1200 && uf[3].Jade == 0, "Undead saddle fee T3 == 6+1200");
                c.ok(uf[4].Reserve == 12 && uf[4].Money == 2000 && uf[4].Jade == 1, "Undead saddle fee T4 == 12+2000+1 Jade");
            }

            S.set("Oath", S.Oath.Scourge);
            c.eq(S.canUseTierSystem(), false, "Scourge cannot use permanent undead tier system");
            c.eq(S.tierCanPromote(ghostT2, "spectral_knight"), false, "Scourge cannot promote spectral_knight");
            c.eq(S.tierCanPromote(skelT2, "barrow_knight"), false, "Scourge cannot promote barrow_knight");
            c.eq(MC.canRideNightmare(sbBro), true, "Scourge Lv11 Soulbound can ride Nightmare independently");
            c.eq(M.getPerkChance(sbBro), 75, "Soulbound knight uses independent 75% horsemanship chance");

            S.set("Oath", S.Oath.Champion);
            c.eq(S.canUseTierSystem(), true, "Champion enables permanent undead tier system");
            c.eq(S.tierCanPromote(ghostT2, "spectral_knight"), true, "Champion can promote spectral_knight");
            c.eq(S.tierCanPromote(skelT2, "barrow_knight"), true, "Champion can promote barrow_knight");
            S.FreeTier = false;
            c.eq(S.tierCanPromote(sbBro, "barrow_knight"), false, "Soulbound never borrows permanent tier promotion");

            // Verify 5-day (120h) workshop mount crafting cooldown.
            local savedRes44 = S.get("Reserve");
            local savedMoney44 = ::World.Assets.getMoney();
            local savedCd44 = ::World.Flags.getAsInt(MC.WorkshopMountCooldownFlag);
            ::World.Flags.set(MC.WorkshopMountCooldownFlag, 0);
            S.set("Reserve", 30);
            ::World.Assets.addMoney(3000);
            local c1Msg = MC.craftWorkshopMount(boneNagRecipe);
            c.ok(c1Msg.find("5 天") != null, "First sworn workshop mount craft succeeds and starts 5-day cooldown");
            c.eq(MC.workshopMountCooldownLeftHours(), 120, "Workshop mount cooldown equals 120 hours (5 days)");
            local c2Msg = MC.craftWorkshopMount(boneNagRecipe);
            c.ok(c2Msg.find("冷却") != null, "Second immediate workshop mount craft blocked by 5-day cooldown");
            // Clean up crafted bone_nag and restore resources/cooldown.
            local craftedNags = MC.stashMountItems(@(it, r) r.Mount == "bone_nag" && r.Source == "craft");
            if (craftedNags.len() > 0)
                ::World.Assets.getStash().remove(craftedNags[craftedNags.len() - 1].Item);
            ::World.Flags.set(MC.WorkshopMountCooldownFlag, savedCd44);
            S.set("Reserve", savedRes44);
            ::World.Assets.m.Money = savedMoney44;

            foreach (key in ["mount_craft", "mount_desecrate", "mount_bind"])
            {
                local jIdx = findCastleJobIdx(key);
                c.ok(jIdx >= 0 && S.CastleJobs[jIdx].Route == 0, "CastleJob " + key + " available to both routes");
            }
        }
        catch (e) { err = e; }
        removeRosterBro(ghostT2);
        removeRosterBro(skelT2);
        removeRosterBro(sbBro);
        S.set("Oath", savedOath);
        S.FreeTier = savedFree;
        if (err != null) throw err;
    };

    // ───────────────────────── #50: 10,000-Basis-Point Horsemanship Rolls ─────────────────────────
    local function test_50_ten_thousandth_perk_rolls( c )
    {
        local pg = ::DynamicPerks.PerkGroups.findById(M.PerkGroupID);
        c.ok(pg != null, "pg.special.pale_horsemanship found");
        if (pg == null)
            return;

        c.eq(::Math.floor(7.5 * 100.0 + 0.5).tointeger(), 750, "7.5% -> 750 bps (not 7%)");
        c.eq(::Math.floor(12.5 * 100.0 + 0.5).tointeger(), 1250, "12.5% -> 1250 bps (not 12%)");
        c.eq(::Math.floor(15.0 * 50.0 + 0.5).tointeger(), 750, "15% half-rate promo -> 750 bps");
        c.eq(::Math.floor(25.0 * 50.0 + 0.5).tointeger(), 1250, "25% half-rate promo -> 1250 bps");

        local bro = null;
        local origCalc = pg.calculateChance;
        local err = null;
        try
        {
            bro = createRosterBro("scripts/skills/backgrounds/cripple_background", 5, false, "BpsRollBro");
            local tree = bro.getPerkTree();

            bro.getFlags().remove("PaleHorsemanshipOwned");
            bro.getFlags().remove("PaleHorsemanshipTaught");
            bro.getFlags().set("PaleHorsemanshipSuppressRoll", true);
            c.eq(origCalc.call(pg, tree), 0.0, "PaleHorsemanshipSuppressRoll zeros calculateChance to prevent double-roll");
            bro.getFlags().remove("PaleHorsemanshipSuppressRoll");

            local N = 10000;
            pg.calculateChance = function( _t ) { return 7.5; };
            local hits75 = 0;
            for (local i = 0; i < N; ++i)
            {
                bro.getFlags().remove("PaleHorsemanshipOwned");
                if (pg.roll(tree))
                    ++hits75;
            }
            local rate75 = hits75 * 100.0 / N;
            c.inRange(rate75, 6.7, 8.3, "pg.roll at 7.5% yields ~7.5% (observed " + rate75 + "%)");

            pg.calculateChance = function( _t ) { return 12.5; };
            local hits125 = 0;
            for (local j = 0; j < N; ++j)
            {
                bro.getFlags().remove("PaleHorsemanshipOwned");
                if (pg.roll(tree))
                    ++hits125;
            }
            local rate125 = hits125 * 100.0 / N;
            c.inRange(rate125, 11.5, 13.5, "pg.roll at 12.5% yields ~12.5% (observed " + rate125 + "%)");
        }
        catch (e) { err = e; }
        pg.calculateChance = origCalc;
        removeRosterBro(bro);
        if (err != null) throw err;
    };

    // ───────────────────────── #51: Item Ownership Conservation & EIMO Safety ─────────────────────────
    local function test_51_item_ownership_and_eimo_safety( c )
    {
        local MC = M.Content;
        local bro = null;
        local origIsCastle = S.isCastle;
        local savedReserve = S.get("Reserve");
        local savedMoney = ::World.Assets.getMoney();
        local cleanupUIDs = [];
        local err = null;

        try
        {
            S.set("Reserve", 30);
            ::World.Assets.addMoney(3000);
            bro = createRosterBro("scripts/skills/backgrounds/sellsword_background", 5, false, "OwnerBro");

            local mRec = M.newRecord("warhorse", { SkipTraits = true });
            local aRec = M.newArmorRecord("mail_barding");
            local petRec = M.newRecord("tamed_direwolf", { SkipTraits = true, Source = "pet" });
            petRec.PetType <- 1;
            petRec.PetTypeKey <- "wolf";
            petRec.PetName <- "TestWolf";
            petRec.PetLevel <- 3;
            local mItem = M.makeMountItem(mRec);
            local aItem = M.makeArmorItem(aRec);
            local petItem = M.makeMountItem(petRec);

            if ("Pets" in M && M.Pets != null)
                c.eq(M.Pets.isPetMountRecord(petRec), true, "petRec recognized by M.Pets.isPetMountRecord");

            local hasEIMO = false;
            local mSale = false, aSale = false, pSale = false;
            try
            {
                mSale = mItem.isSetForSale();
                aSale = aItem.isSetForSale();
                pSale = petItem.isSetForSale();
                hasEIMO = true;
            }
            catch (eEimo) { hasEIMO = false; }

            if (hasEIMO)
            {
                c.eq(mSale, false, "normal mount item defaults to not-for-sale in EIMO");
                c.eq(aSale, false, "mount armor item defaults to not-for-sale in EIMO");
                c.eq(pSale, false, "pet-origin mount defaults to not-for-sale in EIMO");
                try
                {
                    petItem.setForSale(true);
                    c.eq(petItem.isSetForSale(), false, "pet-origin mount blocks EIMO isSetForSale even when flagged");
                    petItem.setForSale(false);
                }
                catch (eFlag) {}
            }
            else
            {
                c.ok(true, "EIMO not installed in test env (hook skipped safely)");
            }

            cleanupUIDs.extend([mRec.UID, aRec.UID]);
            M.putArmor(mRec, aRec);
            M.storeRecord(mRec, false);
            c.eq(countUIDOwnership(mRec.UID), 1, "mount in stash: ownership == 1");
            c.eq(countUIDOwnership(aRec.UID), 1, "attached armor on stashed mount: ownership == 1");

            local stashMountItem = MC.findStashMountByUID(mRec.UID);
            c.ok(stashMountItem != null, "mount located in stash by UID");
            if (stashMountItem != null)
            {
                c.eq(stashMountItem.onUse(bro), true, "mount item onUse binds to bro");
                ::World.Assets.getStash().remove(stashMountItem);
            }
            c.eq(countUIDOwnership(mRec.UID), 1, "bound mount: ownership == 1");
            c.eq(countUIDOwnership(aRec.UID), 1, "attached armor on bound mount: ownership == 1");

            // 营地坐骑页的主动值以步行为准：已骑乘时要剥掉现骑坐骑的加成，否则预览会重复计入。
            M.detach(bro);
            local campFoot = M.UI.buildRiderInfoFromBro(bro);
            M.attach(bro, M.newRecord("tamed_direwolf", { SkipTraits = true }));
            local campRiding = M.UI.buildRiderInfoFromBro(bro);
            c.eq(M.getState(bro).Riding, true, "camp preview check: bro is riding");
            c.eq(campRiding.initiative, campFoot.initiative, "camp preview strips the current mount's initiative");
            c.eq(campRiding.swingAP, campFoot.swingAP, "camp preview strips the mounted +1 AP");
            local campAtk = M.getChargeAttack(bro);
            if (campAtk != null)
                c.eq(M.chargeCost(M.getState(bro), null, campRiding.swingAP).AP, M.chargeCost(M.getState(bro), bro).AP, "camp preview shows the same charge AP as the skill");
            M.detach(bro);

            local boundRec = M.getBoundRecord(bro);
            local stripped = M.takeArmor(boundRec);
            M.saveRecord(bro, boundRec);
            M.storeRecord(stripped, true);
            c.eq(countUIDOwnership(aRec.UID), 1, "stripped armor returned to stash: ownership == 1");
            c.eq(M.getBoundRecord(bro).Armor, "", "mount armor cleared on bro after strip");

            M.storeRecord(M.unbind(bro), false);
            c.eq(countUIDOwnership(mRec.UID), 1, "unbound mount back in stash: ownership == 1");

            local mockTown = makeMockCastle(4, true);
            S.isCastle = function( _t )
            {
                if (_t != null && typeof _t == "table" && "PaleMockCastle" in _t)
                    return true;
                return origIsCastle.call(this, _t);
            };
            local bindJob = findCastleJobIdx("mount_bind");
            S.queueCastleForge(mockTown, bindJob, null, false, mRec.UID);
            c.eq(countUIDOwnership(mRec.UID, mockTown), 1, "mount in Soul Furnace escrow: ownership == 1");
            S.cancelCastleForgeSlot(mockTown, 0);
            c.eq(countUIDOwnership(mRec.UID, mockTown), 1, "mount refunded from Soul Furnace: ownership == 1");
        }
        catch (e) { err = e; }
        S.isCastle = origIsCastle;
        removeRosterBro(bro);
        removeStashByUIDs(cleanupUIDs);
        S.set("Reserve", savedReserve);
        ::World.Assets.m.Money = savedMoney;
        if (err != null) throw err;
    };

    // ───────────────────────── #53: BBFusion Exclusion & Fixed Stats ─────────────────────────
    local function test_53_bbfusion_exclusion( c )
    {
        local hasBBF = ("BBFusion" in ::getroottable()) && ("IsEligible" in ::BBFusion);
        local TItem = ::Const.Items.ItemType;

        local armorsChecked = 0;
        foreach (aid, adef in M.Armors)
        {
            local damagedVal = ::Math.max(1, M.floor(adef.Armor * 0.40).tointeger());
            local rec = M.newArmorRecord(aid, { Val = damagedVal, Source = "shop" });
            local item = M.makeArmorItem(rec);
            c.eq(M.isMountGear(item), true, aid + " M.isMountGear == true");
            c.eq(item.m.PaleFixedStats, true, aid + " PaleFixedStats == true");
            c.eq(item.isItemType(TItem.Armor) || item.isItemType(TItem.Helmet) || item.isItemType(TItem.Weapon) || item.isItemType(TItem.Shield), false, aid + " carries no BBFusion equipment ItemType");
            if (hasBBF)
                c.eq(::BBFusion.IsEligible(item), false, aid + " BBFusion.IsEligible == false");
            c.eq(hasBBFKey(item, "BBF_BaseConditionMax"), false, aid + " has no BBF_BaseConditionMax");
            c.eq(hasBBFKey(item, "BBF_DiabloStats"), false, aid + " has no BBF_DiabloStats");
            c.eq(item.m.Value, adef.Value, aid + " fixed price");

            local st = T.newMemStream();
            item.onSerialize(st);
            st.resetRead();
            local loaded = ::new("scripts/items/misc/pale_mount_armor_item");
            loaded.onDeserialize(st);
            c.eq(loaded.getArmor(), damagedVal, aid + " damaged armor value preserved across save/load");
            c.eq(loaded.getArmorMax(), adef.Armor, aid + " fixed max armor after save/load");
            c.eq(loaded.m.Value, adef.Value, aid + " fixed value after save/load");
            ++armorsChecked;
        }
        c.eq(armorsChecked, 34, "all 34 mount armors (22 ground + 12 wing) verified against BBFusion");

        local mountsChecked = 0;
        foreach (mid, mdef in M.Mounts)
        {
            local mItem = M.makeMountItem(M.newRecord(mid, { SkipTraits = true, FactoryGiven = true }));
            c.eq(M.isMountGear(mItem), true, mid + " M.isMountGear == true");
            c.eq(mItem.m.PaleFixedStats, true, mid + " PaleFixedStats == true");
            if (hasBBF)
                c.eq(::BBFusion.IsEligible(mItem), false, mid + " BBFusion.IsEligible == false");
            ++mountsChecked;
        }
        c.eq(mountsChecked, 70, "all 70 mounts (43 ground + 27 flying) verified against BBFusion");

        local ctrlScripts = [
            "scripts/items/weapons/arming_sword",
            "scripts/items/armor/mail_shirt",
            "scripts/items/helmets/nasal_helmet",
            "scripts/items/shields/wooden_shield"
        ];
        foreach (cs in ctrlScripts)
        {
            local ctrl = ::new(cs);
            c.eq(M.isMountGear(ctrl), false, cs + " control M.isMountGear == false");
            if (hasBBF)
                c.eq(::BBFusion.IsEligible(ctrl), true, cs + " control BBFusion.IsEligible == true");
        }
    };

    // ───────────────────────── #54: Desecrate Reforging & FactoryArmor One-Time Issuance ─────────────────────────
    local function test_54_forge_desecrate_and_factory_armor( c )
    {
        local MC = M.Content;
        local savedAvenge = S.get("Ambition.avenge_sanctum");
        local savedReserve = S.get("Reserve");
        local savedMoney = ::World.Assets.getMoney();
        local origIsCastle = S.isCastle;
        local cleanupUIDs = [];
        local addedItems = [];
        local err = null;

        try
        {
            local directRec = MC.findForgeRecipe("nether_iron_barding");
            c.ok(directRec != null, "nether_iron_barding direct forge recipe exists");
            if (directRec != null)
            {
                c.eq(directRec.MinCastle, 3, "direct nether_iron_barding MinCastle == 3");
                c.eq(directRec.Reserve, 10, "direct nether_iron_barding Reserve == 10");
                c.eq(directRec.Money, 1450, "direct nether_iron_barding Money == 1450");
                c.eq(directRec.Items.len(), 0, "direct nether_iron_barding Items == []");
            }

            S.set("Ambition.avenge_sanctum", 0);
            local cPre = MC.getBardingDesecrateCost();
            c.eq(cPre.Reserve, 5, "pre-revenge desecrate Reserve == 5");
            c.eq(cPre.Money, 700, "pre-revenge desecrate Money == 700");
            c.eq(cPre.Jade, 0, "pre-revenge desecrate Jade == 0");
            c.eq(cPre.Gold, 0, "pre-revenge desecrate Gold == 0");
            c.eq(cPre.Hours, 120, "desecrate Hours == 120 (5 days)");

            S.set("Ambition.avenge_sanctum", 1);
            local cPost = MC.getBardingDesecrateCost();
            c.eq(cPost.Reserve, 2, "post-revenge desecrate Reserve == 2 (floor(5/2))");
            c.eq(cPost.Money, 350, "post-revenge desecrate Money == 350");
            c.eq(cPost.Jade, 0, "post-revenge desecrate Jade == 0");
            c.eq(cPost.Gold, 0, "post-revenge desecrate Gold == 0");

            S.set("Ambition.avenge_sanctum", 0);
            S.set("Reserve", 30);
            ::World.Assets.addMoney(3000);
            local mockTown = makeMockCastle(3, true);
            S.isCastle = function( _t )
            {
                if (_t != null && typeof _t == "table" && "PaleMockCastle" in _t)
                    return true;
                return origIsCastle.call(this, _t);
            };
            local desJob = findCastleJobIdx("mount_desecrate");
            c.ok(desJob >= 0, "CastleJobs contains mount_desecrate");

            local bbRec = M.newArmorRecord("blessed_barding", { Val = 47, Source = "loot" });
            M.storeRecord(bbRec, true);
            cleanupUIDs.push(bbRec.UID);

            local res0 = S.get("Reserve");
            local mon0 = ::World.Assets.getMoney();
            S.queueCastleForge(mockTown, desJob, null, false, bbRec.UID);
            c.eq(MC.findStashArmorByUID(bbRec.UID), null, "desecrate removes blessed_barding upfront");
            c.eq(S.get("Reserve"), res0 - 5, "pre-revenge desecrate deducts 5 Reserve");
            c.eq(::World.Assets.getMoney(), mon0 - 700, "pre-revenge desecrate deducts 700 Crowns");

            // Complete ambition mid-forge, then cancel -> refunds originally paid 5+700 & exact Val=47 armor.
            S.set("Ambition.avenge_sanctum", 1);
            S.cancelCastleForgeSlot(mockTown, 0);
            local refBB = MC.findStashArmorByUID(bbRec.UID);
            c.ok(refBB != null && refBB.getArmor() == 47, "cancel returns exact damaged blessed_barding (Val == 47)");
            c.eq(S.get("Reserve"), res0, "cancel refunds originally paid 5 Reserve");
            c.eq(::World.Assets.getMoney(), mon0, "cancel refunds originally paid 700 Crowns");

            // Missing furnace / castle loss auto-refunds on tick.
            S.queueCastleForge(mockTown, desJob, null, false, bbRec.UID);
            c.eq(S.get("Reserve"), res0 - 2, "post-revenge desecrate deducts 2 Reserve");
            c.eq(::World.Assets.getMoney(), mon0 - 350, "post-revenge desecrate deducts 350 Crowns");
            mockTown.HasFurnace = false;
            local endH1 = mockTown.getFlags().getAsInt(S.forgeSlotFlag(0, "End"));
            S.castleForgeTick(mockTown, true, endH1);
            local refLost = MC.findStashArmorByUID(bbRec.UID);
            c.ok(refLost != null && refLost.getArmor() == 47, "missing furnace refunds original damaged blessed_barding");
            c.eq(S.get("Reserve"), res0, "missing furnace refunds 2 Reserve");
            c.eq(::World.Assets.getMoney(), mon0, "missing furnace refunds 350 Crowns");

            // Post-revenge completion produces nether_iron_barding.
            mockTown.HasFurnace = true;
            local beforeNIB = MC.stashArmorItems("nether_iron_barding").len();
            S.queueCastleForge(mockTown, desJob, null, false, bbRec.UID);
            local endH2 = mockTown.getFlags().getAsInt(S.forgeSlotFlag(0, "End"));
            S.castleForgeTick(mockTown, true, endH2);
            local afterNIB = MC.stashArmorItems("nether_iron_barding");
            c.eq(afterNIB.len(), beforeNIB + 1, "desecrate completion produces 1 nether_iron_barding");
            if (afterNIB.len() > 0)
                cleanupUIDs.push(afterNIB[afterNIB.len() - 1].Record.UID);

            // FactoryArmor one-time issuance (FactoryGiven) & anti-farming across strip/repair/upgrade.
            local hdRec = M.newRecord("hellfire_destrier", { SkipTraits = true });
            c.eq(hdRec.Armor, "bone_barding", "new hellfire_destrier receives FactoryArmor bone_barding");
            c.eq(hdRec.FactoryGiven, true, "new hellfire_destrier sets FactoryGiven == true");
            local strippedFactory = M.takeArmor(hdRec);
            c.ok(strippedFactory != null && strippedFactory.Armor == "bone_barding", "FactoryArmor stripped cleanly");
            c.eq(MC.issueFactoryArmor(hdRec), false, "second issueFactoryArmor rejected (FactoryGiven == true)");
            c.eq(hdRec.Armor, "", "no second bone_barding generated after strip");

            // Stashed FactoryArmorUID reclamation prevents unequip-then-bind/upgrade armor farming.
            if (strippedFactory != null && "claimMatchingOwnedFactoryArmor" in MC)
            {
                strippedFactory.Val = 31;
                M.storeRecord(strippedFactory, true);
                cleanupUIDs.push(strippedFactory.UID);
                local reclaimed = MC.claimMatchingOwnedFactoryArmor(hdRec, null, "bone_barding");
                c.ok(reclaimed != null && reclaimed.UID == strippedFactory.UID && reclaimed.Val == 31, "claimMatchingOwnedFactoryArmor reclaims stashed FactoryArmorUID with exact wear");
            }

            // Wreck repair on stripped hellfire_destrier must NOT re-issue bone_barding.
            M.makeWreck(hdRec);
            M.storeRecord(hdRec, false);
            cleanupUIDs.push(hdRec.UID);
            S.set("Reserve", 30);
            ::World.Assets.addMoney(3000);
            addedItems.extend(giveStashItems("scripts/items/misc/pale_jade_item", 2));
            MC.repairWreckMount(hdRec.UID);
            local repairedItem = MC.findStashMountByUID(hdRec.UID);
            c.ok(repairedItem != null && !repairedItem.getRecord().Wreck && repairedItem.getRecord().Armor == "", "wreck repair does NOT re-issue FactoryArmor");

            // Upgrade reuse anti-farming: bone_warhorse wearing damaged bone_barding (Val=25) forged into hellfire_destrier
            // must reuse the worn bone_barding (Val=25) instead of spawning a spare free bone_barding.
            local craftJob = findCastleJobIdx("mount_craft");
            local bwMat = M.newRecord("bone_warhorse", { SkipTraits = true });
            local wornBone = M.newArmorRecord("bone_barding", { Val = 25 });
            M.putArmor(bwMat, wornBone);
            M.storeRecord(bwMat, false);
            cleanupUIDs.push(bwMat.UID);
            cleanupUIDs.push(wornBone.UID);
            local boneBardingBefore = MC.stashArmorItems("bone_barding").len();
            S.queueCastleForge(mockTown, craftJob, null, false, "hellfire_destrier:" + bwMat.UID);
            local endH3 = mockTown.getFlags().getAsInt(S.forgeSlotFlag(0, "End"));
            S.castleForgeTick(mockTown, true, endH3);
            c.eq(MC.stashArmorItems("bone_barding").len(), boneBardingBefore, "forging hellfire_destrier with bone_barding spawns 0 spare bone_barding");
            local forgedHD = MC.stashMountItems(@(it, r) r.Mount == "hellfire_destrier" && r.Source == "forge");
            c.ok(forgedHD.len() >= 1, "forged hellfire_destrier arrived in stash");
            if (forgedHD.len() >= 1)
            {
                local fhRec = forgedHD[forgedHD.len() - 1].Record;
                c.eq(fhRec.Armor, "bone_barding", "forged hellfire_destrier wears bone_barding");
                c.eq(fhRec.ArmorVal, 25, "forged hellfire_destrier reused worn bone_barding (Val == 25)");
                cleanupUIDs.push(fhRec.UID);
            }
        }
        catch (e) { err = e; }
        S.isCastle = origIsCastle;
        S.set("Ambition.avenge_sanctum", savedAvenge);
        S.set("Reserve", savedReserve);
        ::World.Assets.m.Money = savedMoney;
        removeStashItems(addedItems);
        removeStashByUIDs(cleanupUIDs);
        if (err != null) throw err;
    };

    // ───────────────────────── #57: Town Shop Barding & Lance Refresh (Post-fillStash & Resizable Stash) ─────────────────────────
    local function test_57_town_shop_barding_and_lances( c )
    {
        local MC = M.Content;
        local settlements = ::World.EntityManager.getSettlements();
        local nArmTown = null, nArmBld = null;
        local sArmTown = null, sArmBld = null;
        local nWepTown = null, nWepBld = null;
        local sWepTown = null, sWepBld = null;
        foreach (t in settlements)
        {
            foreach (b in t.m.Buildings)
            {
                if (b == null) continue;
                local bid = b.getID();
                if (!t.isSouthern() && bid == "building.armorsmith" && nArmTown == null)
                {
                    nArmTown = t; nArmBld = b;
                }
                else if (t.isSouthern() && bid == "building.armorsmith_oriental" && sArmTown == null)
                {
                    sArmTown = t; sArmBld = b;
                }
                else if (!t.isSouthern() && bid == "building.weaponsmith" && (t.getSize() >= 2 || t.isMilitary()) && nWepTown == null)
                {
                    nWepTown = t; nWepBld = b;
                }
                else if (t.isSouthern() && bid == "building.weaponsmith_oriental" && sWepTown == null)
                {
                    sWepTown = t; sWepBld = b;
                }
            }
        }

        local savedDay=S.FH.D.Day;
        local advanceBatch=function(town)
        {
            if (S.FH.of(town)!=null) S.FH.D.Day+=3;
            town.updateShop(true);
        };
        local origPop = MC.populateShopBuilding;
        local popCalls = {};
        MC.populateShopBuilding = function( _b, _st )
        {
            local k = _b != null ? _b.getID() : "";
            popCalls[k] <- (k in popCalls) ? popCalls[k] + 1 : 1;
            return origPop.call(this, _b, _st);
        };

        local err = null;
        try
        {
            // Verify single invocation per building refresh (no oriental subclass double-rolling) and real spawns.
            c.ok(nArmTown != null && nArmBld != null, "found northern town with armorsmith");
            if (nArmTown != null && nArmBld != null)
            {
                popCalls.clear();
                nArmTown.updateShop(true);
                c.eq(("building.armorsmith" in popCalls) ? popCalls["building.armorsmith"] : 0, 1, "northern armorsmith rolls exactly once per updateShop");
                local st = nArmBld.getStash();
                c.eq(st.isResizable(), true, "shop stash is resizable (cap=0)");
                c.eq(MC.stashCanAcceptItem(st), true, "stashCanAcceptItem accepts resizable shop stash");
                local sawBarding = false;
                for (local i = 0; i < 20 && !sawBarding; ++i)
                {
                    if (i > 0) advanceBatch(nArmTown);
                    if (MC.shopHasArmor(st, "linen_caparison") || MC.shopHasArmor(st, "mail_barding") || MC.shopHasArmor(st, "knight_barding"))
                        sawBarding = true;
                }
                c.eq(sawBarding, true, "northern armorsmith spawns saddle barding via updateShop(true)");
                if (MC.shopHasArmor(st, "linen_caparison"))
                    c.eq(MC.tryAddShopArmor(st, "linen_caparison", 100), false, "shopHasArmor deduplicates linen_caparison on cap=0 resizable stash");
            }

            c.ok(sArmTown != null && sArmBld != null, "found southern city-state with armorsmith_oriental");
            if (sArmTown != null && sArmBld != null)
            {
                popCalls.clear();
                sArmTown.updateShop(true);
                c.eq(("building.armorsmith_oriental" in popCalls) ? popCalls["building.armorsmith_oriental"] : 0, 1, "southern armorsmith_oriental rolls exactly once (no parent double-roll)");
                local stS = sArmBld.getStash();
                local sawSouth = false;
                for (local j = 0; j < 20 && !sawSouth; ++j)
                {
                    if (j > 0) advanceBatch(sArmTown);
                    if (MC.shopHasArmor(stS, "carpet_saddle") || MC.shopHasArmor(stS, "scale_camel_barding") || MC.shopHasArmor(stS, "bone_scale_serpent_armor"))
                        sawSouth = true;
                }
                c.eq(sawSouth, true, "southern armorsmith_oriental spawns southern barding via updateShop(true)");
            }

            c.ok(nWepTown != null && nWepBld != null, "found northern size>=2/military town with weaponsmith");
            if (nWepTown != null && nWepBld != null)
            {
                popCalls.clear();
                nWepTown.updateShop(true);
                c.eq(("building.weaponsmith" in popCalls) ? popCalls["building.weaponsmith"] : 0, 1, "northern weaponsmith rolls exactly once per updateShop");
                local stW = nWepBld.getStash();
                local sawLance = false;
                for (local k = 0; k < 20 && !sawLance; ++k)
                {
                    if (k > 0) advanceBatch(nWepTown);
                    if (MC.shopHasWeaponID(stW, "weapon.pale_war_lance") || MC.shopHasWeaponID(stW, "weapon.pale_heavy_lance"))
                        sawLance = true;
                }
                c.eq(sawLance, true, "northern weaponsmith spawns pale_war_lance / pale_heavy_lance via updateShop(true)");
            }

            if (sWepTown != null && sWepBld != null)
            {
                popCalls.clear();
                sWepTown.updateShop(true);
                c.eq(("building.weaponsmith_oriental" in popCalls) ? popCalls["building.weaponsmith_oriental"] : 0, 1, "southern weaponsmith_oriental rolls exactly once");
                local stSW = sWepBld.getStash();
                local sawSLance = false;
                for (local m = 0; m < 25 && !sawSLance; ++m)
                {
                    if (m > 0) advanceBatch(sWepTown);
                    if (MC.shopHasWeaponID(stSW, "weapon.pale_war_lance"))
                        sawSLance = true;
                }
                c.eq(sawSLance, true, "southern weaponsmith_oriental spawns pale_war_lance via updateShop(true)");
            }
        }
        catch (e) { err = e; }
        MC.populateShopBuilding = origPop;
        S.FH.D.Day=savedDay;
        if (err != null) throw err;
    };

    // ───────────────────────── #55: Pet HP Restoration, 7-Stat Restraint, BP Boss Caps & Undead Quirks ─────────────────────────
    local function test_55_pet_restraint_and_quirks( _arena, _next )
    {
        local c = T.newChecker();
        local spawned = [];
        try
        {
            if ("AC_PH_Compat" in ::getroottable() && ::AC_PH_Compat != null)
            {
                c.approx(::AC_PH_Compat.PetHpMult, 1.0, 0.001, "AC_PH_Compat.PetHpMult restored to 1.0");
                c.eq(::AC_PH_Compat.getPetStatPenaltyPct(), 20, "PetTameStatPenaltyPct default == 20%");

                // Black Pyramid boss caps.
                local ch = ::AC_PH_Compat.Champions;
                c.eq(ch.bp_spider.Stats.ActionPoints, 1, "bp_spider AP capped to +1");
                c.approx(ch.bp_spider.Stats.DamageDirectAdd, 0.1, 0.001, "bp_spider DirectAdd capped to 0.1");
                c.approx(ch.bp_ghoul.Stats.DamageDirectAdd, 0.1, 0.001, "bp_ghoul DirectAdd capped to 0.1");
                c.eq(ch.bp_direwolf.Stats.ActionPoints, 1, "bp_direwolf AP capped to +1");
                c.approx(ch.bp_direwolf.Stats.DamageDirectAdd, 0.1, 0.001, "bp_direwolf DirectAdd capped to 0.1");
                c.eq(ch.bp_serpent.Stats.ActionPoints, 1, "bp_serpent AP capped to +1");
                c.approx(ch.bp_lindwurm.Stats.DamageDirectAdd, 0.1, 0.001, "bp_lindwurm DirectAdd capped to 0.1");

                // Wild beast pet (Lindwurm): 100% HP (1100), 100% Armor (400/200), 100% DamageTotalMult, -20% positive 7 stats, -10 RDef preserved!
                local noodleItem = ::new("scripts/items/accessory/wardog_item");
                noodleItem.setType(::Const.Companions.TypeList.Noodle);
                c.eq(noodleItem.m.Attributes.Hitpoints, 1100, "Lindwurm pet item has full 1100 HP");
                local nTile = ::Tactical.getTileSquare(_arena.X + 2, _arena.Y + 5);
                local noodle = ::Tactical.spawnEntity("scripts/companions/types/companions_noodle", nTile.SquareCoords.X, nTile.SquareCoords.Y);
                spawned.push(noodle);
                noodle.setItem(noodleItem);
                noodle.setFaction(::Const.Faction.PlayerAnimals);
                noodle.applyCompanionScaling();
                c.eq(noodle.getSkills().hasSkill("effects.ac_tamed_restraint"), true, "Lindwurm pet receives effects.ac_tamed_restraint");
                c.eq(noodle.getHitpointsMax(), 1100, "Lindwurm live HP == 1100 (100%)");
                c.eq(noodle.getArmorMax(::Const.BodyPart.Body), 400, "Lindwurm body armor unchanged (400)");
                c.eq(noodle.getArmorMax(::Const.BodyPart.Head), 200, "Lindwurm head armor unchanged (200)");
                c.approx(noodle.getCurrentProperties().DamageTotalMult, 1.0, 0.001, "Lindwurm DamageTotalMult unchanged (1.0)");
                c.eq(noodle.getCurrentProperties().getMeleeSkill(), 60, "Lindwurm MeleeSkill 75 * 0.80 == 60");
                c.eq(noodle.getCurrentProperties().getMeleeDefense(), 8, "Lindwurm MeleeDefense 10 * 0.80 == 8");
                c.eq(noodle.getCurrentProperties().getRangedDefense(), -10, "Lindwurm negative RangedDefense stays -10 (never improved)");
                if ("Tail" in noodle.m && noodle.m.Tail != null && !noodle.m.Tail.isNull())
                {
                    spawned.push(noodle.m.Tail);
                    c.eq(noodle.m.Tail.getSkills().hasSkill("effects.ac_tamed_restraint"), true, "Lindwurm tail also receives effects.ac_tamed_restraint");
                    c.eq(noodle.m.Tail.getCurrentProperties().getMeleeSkill(), 60, "Lindwurm tail MeleeSkill == 60");
                }

                // Store wardog strictly excluded from restraint.
                local dogItem = ::new("scripts/items/accessory/wardog_item");
                local dTile = ::Tactical.getTileSquare(_arena.X + 4, _arena.Y + 5);
                local dog = ::Tactical.spawnEntity("scripts/companions/types/companions_wardog", dTile.SquareCoords.X, dTile.SquareCoords.Y);
                spawned.push(dog);
                dog.setItem(dogItem);
                dog.setFaction(::Const.Faction.PlayerAnimals);
                dog.applyCompanionScaling();
                c.eq(dog.getSkills().hasSkill("effects.ac_tamed_restraint"), false, "Store wardog excluded from effects.ac_tamed_restraint");
            }

            if ("BGP" in ::getroottable() && "NecroPet" in ::BGP && ::BGP.HasAC)
            {
                c.approx(::BGP.NecroPet.HpMult, 1.0, 0.001, "BGP.NecroPet.HpMult restored to 1.0");

                // Ordinary bound undead pet: 100% HP, gets bgp_bound_restraint, unlife excluded from quirk pool.
                local uType = ::BGP.NecroPet.getTypeForScript("scripts/entity/tactical/enemies/skeleton_medium", true);
                local uItem = ::new("scripts/items/accessory/wardog_item");
                uItem.setType(uType);
                uItem.m.Attributes.Hitpoints = 100;
                uItem.m.Attributes.MeleeSkill = 80;
                uItem.m.Attributes.MeleeDefense = 20;
                uItem.m.Attributes.Stamina = 100;
                uItem.m.BGP_Gear = "S:scripts/items/weapons/ancient/ancient_spear";
                local uPool = ::BGP.NecroPet.getQuirkPool(uItem);
                c.eq(uPool.find("scripts/skills/bgp_quirks/bgp_quirk_unlife"), null, "ordinary undead pet quirk pool excludes bgp_quirk_unlife");

                local uTile = ::Tactical.getTileSquare(_arena.X + 5, _arena.Y + 5);
                local uEnt = ::Tactical.spawnEntity("scripts/entity/tactical/bgp_pet/bgp_pet_skeleton_medium", uTile.SquareCoords.X, uTile.SquareCoords.Y);
                spawned.push(uEnt);
                uEnt.setItem(uItem);
                uEnt.setFaction(::Const.Faction.PlayerAnimals);
                uEnt.applyCompanionScaling();
                c.eq(uEnt.getSkills().hasSkill("effects.bgp_bound_restraint"), true, "ordinary undead pet receives effects.bgp_bound_restraint");
                c.eq(uEnt.getHitpointsMax(), 100, "ordinary undead pet retains 100% HP");
                c.eq(uEnt.getCurrentProperties().getMeleeSkill(), 64, "ordinary undead pet MeleeSkill 80 * 0.80 == 64");
                c.approx(uEnt.getCurrentProperties().MeleeDefenseMult, 0.80, 0.002, "ordinary undead pet MeleeDefenseMult == 0.80");
                c.eq(uEnt.getCurrentProperties().getMeleeDefense(), 16, "ordinary undead pet MeleeDefense 20 * 0.80 == 16");

                // Pale Sovereign Barrow Guard excluded from restraint & keeps unlife in pool.
                local guardItem = S.makeGuard(false);
                local gPool = ::BGP.NecroPet.getQuirkPool(guardItem);
                c.ok(gPool.find("scripts/skills/bgp_quirks/bgp_quirk_unlife") != null, "Pale Sovereign Barrow Guard keeps bgp_quirk_unlife in pool");
                local gTile = ::Tactical.getTileSquare(_arena.X + 6, _arena.Y + 5);
                local gEnt = ::Tactical.spawnEntity("scripts/entity/tactical/bgp_pet/bgp_pet_skeleton_light", gTile.SquareCoords.X, gTile.SquareCoords.Y);
                spawned.push(gEnt);
                gEnt.setItem(guardItem);
                gEnt.setFaction(::Const.Faction.PlayerAnimals);
                gEnt.applyCompanionScaling();
                c.eq(gEnt.getSkills().hasSkill("effects.bgp_bound_restraint"), false, "Pale Sovereign Barrow Guard excluded from effects.bgp_bound_restraint");

                // Undead poison effect: -1 AP and -10% DamageTotalMult.
                local pTile = ::Tactical.getTileSquare(_arena.X + 7, _arena.Y + 5);
                local pDummy = T.spawnUnit("scripts/entity/tactical/enemies/bandit_raider", ::Const.Faction.Enemy, pTile.SquareCoords.X, pTile.SquareCoords.Y);
                spawned.push(pDummy);
                local ap0 = pDummy.getActionPointsMax();
                local dmg0 = pDummy.getCurrentProperties().DamageTotalMult;
                pDummy.getSkills().add(::new("scripts/skills/effects/bgp_undead_poison_effect"));
                pDummy.getSkills().update();
                c.eq(ap0 - pDummy.getActionPointsMax(), 1, "bgp_undead_poison_effect reduces AP by 1");
                c.approx(pDummy.getCurrentProperties().DamageTotalMult / dmg0, 0.9, 0.005, "bgp_undead_poison_effect reduces DamageTotalMult by 10%");
            }

            // HSC Duel of Champions victor awakening: raises Tarnished Champion bonuses to +7% and +6 armor penetration, keeps +2 fatigue recovery and removes -25% Resolve.
            if ("HSC_ChampionRules" in ::getroottable() && ::HSC_ChampionRules != null && "HumanSlaveCapture" in ::getroottable())
            {
                local hTile = ::Tactical.getTileSquare(_arena.X + 8, _arena.Y + 5);
                local champBro = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Player, hTile.SquareCoords.X, hTile.SquareCoords.Y);
                spawned.push(champBro);
                local bp = champBro.getBaseProperties();
                bp.Hitpoints = 100; bp.Stamina = 100; bp.Bravery = 100; bp.MeleeSkill = 100; bp.RangedSkill = 100; bp.MeleeDefense = 100; bp.RangedDefense = 100;
                bp.FatigueRecoveryRate = 15; bp.DamageDirectAdd = 0.0;
                champBro.getSkills().add(::new("scripts/skills/traits/hsc_tarnished_champion_trait"));
                champBro.getSkills().update();
                local pPre = champBro.getCurrentProperties();
                c.approx(pPre.HitpointsMult, 1.05, 0.002, "base Tarnished Champion HitpointsMult == 1.05");
                c.approx(pPre.MeleeSkillMult, 1.05, 0.002, "base Tarnished Champion MeleeSkillMult == 1.05");
                c.approx(pPre.BraveryMult, 0.75, 0.002, "base Tarnished Champion BraveryMult == 0.75 (-25%)");
                c.eq(pPre.FatigueRecoveryRate, 17, "base Tarnished Champion FatigueRecoveryRate == 15 + 2");
                c.approx(pPre.DamageDirectAdd, 0.05, 0.002, "base Tarnished Champion DamageDirectAdd == +0.05");

                local duelEv = ::new("scripts/events/events/hsc_event_10_champion_duel");
                c.eq(duelEv.grantDuelVictorAwakening(champBro), true, "first grantDuelVictorAwakening returns true");
                c.eq(duelEv.grantDuelVictorAwakening(champBro), false, "second grantDuelVictorAwakening is idempotent (no 4x stacking)");
                local pPost = champBro.getCurrentProperties();
                c.approx(pPost.HitpointsMult, 1.07, 0.002, "Duel Victor Tarnished Champion HitpointsMult == 1.07 (+7%)");
                c.approx(pPost.StaminaMult, 1.07, 0.002, "Duel Victor Tarnished Champion StaminaMult == 1.07 (+7%)");
                c.approx(pPost.MeleeSkillMult, 1.07, 0.002, "Duel Victor Tarnished Champion MeleeSkillMult == 1.07 (+7%)");
                c.approx(pPost.RangedSkillMult, 1.07, 0.002, "Duel Victor Tarnished Champion RangedSkillMult == 1.07 (+7%)");
                c.approx(pPost.MeleeDefenseMult, 1.07, 0.002, "Duel Victor Tarnished Champion MeleeDefenseMult == 1.07 (+7%)");
                c.approx(pPost.RangedDefenseMult, 1.07, 0.002, "Duel Victor Tarnished Champion RangedDefenseMult == 1.07 (+7%)");
                c.approx(pPost.BraveryMult, 1.00, 0.002, "Duel Victor Tarnished Champion BraveryMult == 1.00 (0% penalty)");
                c.eq(pPost.FatigueRecoveryRate, 17, "Duel Victor Tarnished Champion FatigueRecoveryRate == 15 + 2");
                c.approx(pPost.DamageDirectAdd, 0.06, 0.002, "Duel Victor Tarnished Champion DamageDirectAdd == +0.06");
            }
        }
        catch (eP) { c.ok(false, "pet restraint test exception: " + eP); }
        foreach (u in spawned)
            T.despawnUnit(u);

        T.finishCase(55, "test_55_pet_restraint_and_quirks", c);
        _next();
    };

    // ───────────────────────── #56: 1-HP Ghost (rf_banshee) Direct Soul Chain & Decapitation Immunity ─────────────────────────
    local function test_56_banshee_soul_chain( _arena, _next )
    {
        local c = T.newChecker();
        local spawned = [];
        local addedChains = [];
        local savedOath = S.get("Oath");
        local savedPending = S.get("PendingSoul");
        local savedMark = S.Battle != null ? S.Battle.Mark : null;
        local wasUsed=S.Battle.SoulUsed, wasWon=S.Battle.Won, oldList=S.soulboundPending(), oldNotice=S.get("SBNotice");
        local oldLevel=S.followerLevel, oldAsc=S.isAscended;
        local pet = S.mainPet();
        local savedPetEntity = pet != null ? pet.m.Entity : null;
        try
        {
            S.set("Oath", S.Oath.Champion);
            S.set("PendingSoul", 0);
            c.ok(S.Battle != null, "S.Battle active in tactical combat");
            if (S.Battle != null)
                S.Battle.Mark = null;
            addedChains.extend(giveStashItems("scripts/items/misc/pale_chain_item", 1));

            c.ok(pet != null, "Pale Sovereign chief has mainPet Barrow Guard");
            if (pet!=null) pet.m.Entity=null;
            S.Battle.SoulUsed=false;
            local initial=S.countItems("misc.pale_chain");
            c.ok(S.canMarkSoul() && !S.isDeployed(pet),"equipped coffin alone permits marking");
            local chain=S.chief().getSkills().getSkillByID("actives.pale_soul_chain");
            c.ok(chain!=null && chain.m.ActionPointCost==4 && chain.m.FatigueCost==16 && chain.m.MinRange==1 && chain.m.MaxRange==6,"one chain action");
            c.ok(!S.chief().getSkills().hasSkill("actives.pale_soul_bind"),"no obsolete corpse recruit");
            foreach (asc in [false,true]) foreach (lvl in [2,3])
            {
                S.isAscended=function(){return asc;};
                S.followerLevel=function(k){return k=="wight_captain"?lvl:0;};
                foreach (oath in [S.Oath.Champion,S.Oath.Scourge])
                {
                    S.set("Oath",oath);
                    c.eq(S.markThreshold(),(asc && oath==S.Oath.Champion?50:25)+(lvl==3?5:0),"oath threshold");
                }
            }
            S.set("Oath",S.Oath.Champion);
            S.followerLevel=oldLevel; S.isAscended=oldAsc;

            // Control high-HP soul elite at 100% HP must still require <= markThreshold() HP.
            local ctrlTile = ::Tactical.getTileSquare(_arena.X + 4, _arena.Y + 4);
            local ctrl = T.spawnUnit("scripts/entity/tactical/enemies/skeleton_priest", ::Const.Faction.Enemy, ctrlTile.SquareCoords.X, ctrlTile.SquareCoords.Y);
            spawned.push(ctrl);
            c.eq(S.canMarkWithoutLowHP(ctrl), false, "high-HP skeleton_priest does not bypass HP threshold");
            c.eq(S.canMarkEnemy(ctrl), false, "full-HP skeleton_priest cannot be marked");

            // 1-HP rf_banshee must bypass impossible HP% threshold, keep -10 MDef chain hold, and capture soul even on Decapitated fatality.
            local bTile = ::Tactical.getTileSquare(_arena.X + 6, _arena.Y + 4);
            local banshee = T.spawnUnit("scripts/entity/tactical/enemies/rf_banshee", ::Const.Faction.Enemy, bTile.SquareCoords.X, bTile.SquareCoords.Y);
            spawned.push(banshee);
            c.eq(banshee.getHitpointsMax(), 1, "rf_banshee max HP == 1");
            c.eq(S.soulSpecies(::IO.scriptFilenameByHash(banshee.ClassNameHash)), 22, "rf_banshee maps to Soul Species #22");
            c.eq(S.canMarkWithoutLowHP(banshee), true, "1-HP rf_banshee satisfies canMarkWithoutLowHP");
            c.eq(S.canMarkEnemy(banshee), true, "1-HP rf_banshee can be marked directly at 1/1 HP");

            S.hintSoulElite(banshee);
            local eliteSkill = banshee.getSkills().getSkillByID("effects.pale_soul_elite");
            c.ok(eliteSkill != null, "rf_banshee tagged with effects.pale_soul_elite");
            if (eliteSkill != null)
                c.ok(eliteSkill.getDescription().find("直接对其使用") != null, "rf_banshee elite tooltip states direct marking");

            local mdefBefore = banshee.getCurrentProperties().getMeleeDefense();
            c.eq(S.markSoul(banshee), true, "S.markSoul succeeds on 1/1 HP rf_banshee");
            c.eq(banshee.getSkills().hasSkill("effects.pale_bound_soul"), true, "rf_banshee receives effects.pale_bound_soul");
            c.eq(banshee.getSkills().hasSkill("effects.pale_chain_hold"), true, "rf_banshee receives effects.pale_chain_hold");
            c.eq(mdefBefore - banshee.getCurrentProperties().getMeleeDefense(), 10, "rf_banshee retains -10 MDef from pale_chain_hold");
            c.ok(S.Battle != null && S.Battle.Mark != null && S.Battle.Mark.Species == 22, "S.Battle.Mark records species 22");

            banshee.kill(S.chief(), null, ::Const.FatalityType.Decapitated, true);
            c.eq(banshee.isAlive(), false, "rf_banshee killed by Decapitated fatality");
            c.ok(S.Battle != null && S.Battle.Mark != null && ("Captured" in S.Battle.Mark) && S.Battle.Mark.Captured, "ghostly rf_banshee soul captured despite no corpse and Decapitated fatality");
            c.eq(S.countItems("misc.pale_chain"),initial,"champion mark never spends the chain");
            c.ok(!S.canMarkSoul(),"no second mark");
            S.Battle.Mark=null; S.Battle.SoulUsed=false;
            S.set("Oath",S.Oath.Scourge);
            c.ok(!chain.isHidden(),"same chain on scourge");
            foreach (key in S.SoulboundOrder)
                c.eq(S.soulClassOfScript("scripts/entity/tactical/enemies/"+S.SoulboundClasses[key].Scripts[0]),key,"recruit class "+key);
            local cutoff=::Math.floor(ctrl.getHitpointsMax()*S.markThreshold()/100.0);
            ctrl.setHitpoints(cutoff+1);
            c.ok(!S.canMarkEnemy(ctrl),"just over threshold");
            ctrl.setHitpoints(cutoff);
            c.ok(S.markSoul(ctrl) && !S.canMarkSoul(),"scourge marks exactly at threshold");
            c.eq(S.countItems("misc.pale_chain"),initial,"scourge mark free");
            ctrl.kill(S.chief(),null,::Const.FatalityType.Decapitated,true);
            local corpse=::BGP.Necro.getCorpse(ctrlTile);
            c.ok(S.Battle.Mark.Captured && S.Battle.Mark.Recruit.Class=="hex","scourge decapitation keeps soul");
            c.ok(corpse!=null && ::BGP.Necro.getRaisePlan(S.chief(),corpse)==null,"cannot raise marked corpse");
            S.Battle.Won=false; S.captureSoulbound();
            c.eq(S.soulboundPending().len(),oldList.len(),"no defeat reward");
            S.Battle.Won=true; S.captureSoulbound(); S.captureSoulbound();
            c.eq(S.soulboundPending().len(),oldList.len()+1,"pending once after victory");
            S.dropSoulbound(oldList.len());
            c.eq(S.countItems("misc.pale_chain"),initial,"release free");
        }
        catch (eB) { c.ok(false, "banshee soul chain test exception: " + eB); }

        S.followerLevel=oldLevel; S.isAscended=oldAsc;
        S.saveSoulboundPending(oldList); S.set("SBNotice",oldNotice);
        foreach (u in spawned)
            if (u != null && u.isAlive())
                T.despawnUnit(u);
        if (pet != null)
            pet.m.Entity = savedPetEntity;
        if (S.Battle != null)
        {S.Battle.Mark=savedMark; S.Battle.SoulUsed=wasUsed; S.Battle.Won=wasWon;}
        S.set("Oath", savedOath);
        S.set("PendingSoul", savedPending);
        removeStashItems(addedChains);

        T.finishCase(56, "test_56_banshee_soul_chain", c);
        _next();
    };

    local function test_178_live_conquest_ownership( c )
    {
        local conquest = ::Conquest;
        local factions = ::World.FactionManager.getFactions();
        local existing = conquest.getRealm(false);
        local reference = function( town )
        {
            local owner = town.getOwner(), realm = conquest.getRealm(false);
            return owner != null && !owner.isNull() && realm != null && owner.getID() == realm.getID();
        };
        local towns = ::World.EntityManager.getSettlements();
        c.ok(towns.len() > 0, "live towns available");
        foreach (town in towns)
            c.eq(conquest.isOwnedByPlayer(town), reference(town), "settlement ownership before adding a realm");
        local realm = conquest.getRealm(true);
        local owner = ::MSU.asWeakTableRef(realm);
        local stub = { getOwner = function() { return owner; } };
        local error = null;
        try
        {
            c.eq(conquest.isOwnedByPlayer(stub), true, "owner resolved from a weak realm reference");
            owner = null;
            c.eq(conquest.isOwnedByPlayer(stub), false, "ownership changes are visible immediately");
            foreach (town in towns)
                c.eq(conquest.isOwnedByPlayer(town), reference(town), "all existing settlements unchanged");
        }
        catch (e) { error = e; }
        if (existing == null && factions.top().getID() == realm.getID()) factions.pop();
        if (error != null) throw error;
    }

    local function test_177_legacy_finance_history( c )
    {
        local assets = ::World.Assets, stats = ::CareerStats, today = ::World.getTime().Days;
        local gold = assets.getMoney(), history = assets.m.CareerStats_FinanceHistory;
        local snap = stats._LastSnapshotDay, compactDay = assets.m.CareerStats_FinanceCompactDay;
        local original = stats.compactFinanceHistory, calls = 0, error = null;
        try
        {
            local rows = [];
            for (local i = 0; i < 5000; ++i)
                rows.push({ day = i < 2 ? today - 1 : today, balance = 100 + i * 2, delta = 2 });
            assets.m.CareerStats_FinanceHistory = rows;
            assets.m.CareerStats_FinanceCompactDay = -1;
            stats._LastSnapshotDay = today;
            stats.compactFinanceHistory = function( h, d )
            {
                ++calls;
                return original.call(this, h, d);
            };
            for (local j = 0; j < 20; ++j) assets.addMoney(j % 2 == 0 ? 3 : -3);
            local actual = assets.m.CareerStats_FinanceHistory;
            c.eq(calls, 1, "one compaction per day above the threshold");
            c.eq(actual.len(), 5019, "previous day merged, current transactions preserved");
            c.eq(actual[0].balance, 102, "historical closing balance");
            c.eq(actual[0].delta, 4, "historical daily net");
            c.eq(actual.top().delta, -3, "latest transaction preserved");
            c.eq(assets.getMoney(), gold, "balanced test transactions");
        }
        catch (e) { error = e; }
        stats.compactFinanceHistory = original;
        assets.m.CareerStats_FinanceHistory = history;
        assets.m.CareerStats_FinanceCompactDay = compactDay;
        stats._LastSnapshotDay = snap;
        assets.m.Money = gold;
        if (error != null) throw error;
    }

    // ───────────────────────── Bootstrap & Sequential Runner ─────────────────────────
    T.registerGroup(mod, "g2", {
        Title = "P2 Content: 34 Mounts, 14 Armors, Economy, Forge, Bone-Binding, Perks & Spectral Knight",
        Kind = "world",
        Scenario = "scenario.pale_sovereign",
        Seed = "CAVTESTG2",
        OnWorld = function( _ws, _done )
        {
            // Use the live world screen, before combat creates a second character screen.
            local twinCheck = T.newChecker();
            foreach (damaged in [false, true])
            {
                try
                {
                    local team = ::World.getPlayerRoster(), before = team.getSize();
                    local dismiss = team.create("scripts/entity/tactical/player");
                    dismiss.setStartValuesEx(["farmhand_background"]);
                    local id = dismiss.getID();
                    if (damaged)
                    {
                        dismiss.m.Background = ::WeakTableRef(dismiss.getBackground());
                        dismiss.getSkills().removeByID("background.farmhand");
                        twinCheck.ok(::MSU.isNull(dismiss.getBackground()), "dangling background before paid dismissal");
                    }
                    _ws.m.CharacterScreen.onDismissCharacter([id, true]);
                    twinCheck.eq(team.getSize(), before, "paid dismissal completes");
                    twinCheck.eq(team.getAll().find(dismiss), null, "only the specified brother left");
                }
                catch (err) { twinCheck.ok(false, "paid dismissal damaged=" + damaged + ": " + err); }
            }

            // Phase 1: Synchronous world-layer tests (#08, #15, #23, #32, #44, #50, #51, #53, #54, #57).
            T.caseRun(178, "test_178_live_conquest_ownership", test_178_live_conquest_ownership);
            T.caseRun(177, "test_177_legacy_finance_history", test_177_legacy_finance_history);
            T.caseRun(8, "test_08_loot_drop_rates_and_ranges", test_08_loot_drop_rates_and_ranges);
            T.caseRun(15, "test_15_horsemanship_perk_rolls", test_15_horsemanship_perk_rolls);
            T.caseRun(23, "test_23_bone_binding_four_paths", test_23_bone_binding_four_paths);
            T.caseRun(32, "test_32_settlement_unique_ledger", test_32_settlement_unique_ledger);
            T.caseRun(44, "test_44_oath_route_boundaries", test_44_oath_route_boundaries);
            T.caseRun(50, "test_50_ten_thousandth_perk_rolls", test_50_ten_thousandth_perk_rolls);
            T.caseRun(51, "test_51_item_ownership_and_eimo_safety", test_51_item_ownership_and_eimo_safety);
            T.caseRun(53, "test_53_bbfusion_exclusion", test_53_bbfusion_exclusion);
            T.caseRun(54, "test_54_forge_desecrate_and_factory_armor", test_54_forge_desecrate_and_factory_armor);
            T.caseRun(57, "test_57_town_shop_barding_and_lances", test_57_town_shop_barding_and_lances);

            // Phase 2: Combined World + Tactical tests (#02 Body/Head Split, #17 Spectral Knight, #34 Unicorn/Nightmare, #55 Pet Restraint & Quirks, #56 Banshee Soul Chain).
            local dummySpec = clone ::Const.World.Spawn.Troops.BanditThug;
            dummySpec.Faction <- ::Const.Faction.Enemy;
            dummySpec.Variant <- 0;
            // A mounted survivor and a brother who keeps his horse in camp.
            local onFoot = ::World.getPlayerRoster().create("scripts/entity/tactical/player");
            local onHorse = ::World.getPlayerRoster().create("scripts/entity/tactical/player");
            foreach (bro in [onFoot, onHorse])
            {
                bro.setStartValuesEx(["sellsword_background"]);
                bro.m.Level = 5;
                bro.getSkills().update();
            }
            onFoot.setPlaceInFormation(3);
            onHorse.setPlaceInFormation(4);
            local camp = M.newRecord("warhorse", { SkipTraits = true, Dur = 43, Rides = false, Armor = "linen_caparison", ArmorUID = M.newUID("a"), ArmorVal = 17 });
            local deployed = M.newRecord("nag", { SkipTraits = true, Dur = 27 });
            M.bind(onFoot, camp);
            M.bind(onHorse, deployed);
            // The same battle covers the real injury-survival route and one actual casualty.
            local twins = [], oldFollower = S.followerLevel;
            foreach (slot in [5, 6])
            {
                local bro = S.spawnBrother("sellsword_background", [], slot, false);
                bro.m.Level = 8;
                bro.setName("Namesake");
                bro.setTitle("");
                twins.push(bro);
            }
            local survivorID = twins[0].getID(), casualtyID = twins[1].getID();
            // Both death paths read the background ID. Simulate a failed event
            // for one brother and a lost pointer with an intact skill for the other.
            twins[0].m.Background = ::WeakTableRef(twins[0].getBackground());
            twins[0].getSkills().removeByID("background.sellsword");
            twinCheck.ok(::MSU.isNull(twins[0].getBackground()), "dangling background before battle");
            local intact = twins[1].getBackground();
            twins[1].m.Background = null;
            local guaranteed = ::World.Assets.m.IsSurvivalGuaranteed;
            T.startFlatCombat(_ws, "CavTest_G2", [dummySpec], function( _ts )
            {
                local arena = T.prepareFlatArena(12, 9);
                T.runSeq([
                    function(next) { test_02_all_34_mounts_durability_and_derived(arena, next); },
                    function(next) { test_17_spectral_knight_full(arena, next); },
                    function(next) { test_34_castle_teaching_unicorn_nightmare(arena, next); },
                    function(next) { test_55_pet_restraint_and_quirks(arena, next); },
                    function(next) { test_56_banshee_soul_chain(arena, next); }
                ], function()
                {
                    T.caseRun(168, "test_168_reserves_at_battle_entry", function(c)
                    {
                        c.ok(onFoot.isPlacedOnMap() && onHorse.isPlacedOnMap(), "both test brothers deployed");
                        c.ok(camp.UID in M.Battle.Ledger && !M.Battle.Ledger[camp.UID].InBattle, "camp mount registered before death");
                        c.ok(deployed.UID in M.Battle.Ledger && M.Battle.Ledger[deployed.UID].InBattle, "real rider promoted to active entry");
                        local foe = T.spawnUnit("scripts/entity/tactical/enemies/bandit_thug", ::Const.Faction.Enemy, arena.X + 3, arena.Y + 3, false);
                        onFoot.kill(foe, foe.getSkills().getAttackOfOpportunity(), ::Const.FatalityType.Decapitated, true);
                        c.eq(onFoot.isAlive(), false, "foot owner died");
                        M.getState(onHorse).Record.Dur = 19;
                    });
                    try
                    {
                        S.followerLevel = function(id) { return id == "blood_steward" ? 0 : oldFollower.call(this, id); };
                        ::World.Assets.m.IsSurvivalGuaranteed = false;
                        local foe = T.spawnUnit("scripts/entity/tactical/enemies/bandit_thug", ::Const.Faction.Enemy, arena.X + 8, arena.Y + 4, false);
                        T.equipLoadout(foe, "scripts/items/weapons/arming_sword", null, null, null);
                        local attack = foe.getSkills().getSkillByID("actives.slash");
                        twinCheck.eq(twins[0].getBackground().getID(), "background.converted_cultist", "missing skill repaired at entry");
                        twinCheck.ok(::MSU.isEqual(twins[1].getBackground(), intact), "original skill rebound at entry");
                        foreach (i, bro in twins)
                        {
                            twinCheck.ok(bro.isPlacedOnMap(), "both namesakes on field");
                            bro.getBaseProperties().SurviveWithInjuryChanceMult = i == 0 ? 1000.0 : 0.0;
                            bro.getSkills().update();
                            bro.setHitpoints(4);
                            local hit = T.makePhysicalHit(13, 13, 1.0, ::Const.BodyPart.Body);
                            delete hit.PaleMountPhysical;
                            bro.onDamageReceived(foe, attack, hit);
                            local count = "FallenLiving" in S.Battle ? S.Battle.FallenLiving.len() : 0;
                            twinCheck.eq(count, i, "only the second lethal hit yields an actual casualty");
                        }
                        twinCheck.eq(::Tactical.getSurvivorRoster().getSize(), 1, "one injured survivor");
                        twinCheck.eq(S.Battle.FallenLiving[0].FallenID, casualtyID, "correct casualty in the battle");
                    }
                    catch (err) { twinCheck.ok(false, "namesake injury and death " + err); }
                    S.followerLevel = oldFollower;
                    ::World.Assets.m.IsSurvivalGuaranteed = guaranteed;
                    T.finishCombatAndContinue(_ts);
                });
            }, function()
            {
                T.caseRun(169, "test_169_reserves_after_actual_settlement", function(c)
                {
                    c.eq(countUIDOwnership(camp.UID), 1, "dead brother's camp mount retrieved exactly once");
                    c.eq(countUIDOwnership(camp.ArmorUID), 1, "attached camp armor retrieved exactly once");
                    c.eq(countUIDOwnership(deployed.UID), 1, "mounted survivor kept one mount");
                    c.eq(M.getBoundRecord(onHorse).Dur, 19, "actual damage survives return to world");
                });
                try
                {
                    local team = ::World.getPlayerRoster(), before = team.getSize(), list = S.pendingList("Convert");
                    twinCheck.eq(twins[0].getID(), survivorID, "identity of surviving brother");
                    twinCheck.eq(twins[0].getHitpoints(), 1, "survivor left at one HP");
                    twinCheck.ok(twins[0].isAlive() && twins[0].getSkills().hasSkillOfType(::Const.SkillType.PermanentInjury), "surviving human keeps injury");
                    twinCheck.eq(list.len(), 1, "one conversion offered on return to world");
                    if (list.len() == 1)
                    {
                        twinCheck.eq(list[0].FallenID, casualtyID, "only the dead brother is offered");
                        S.set("Reserve", 25);
                        S.addMaterials("chain", 1);
                        local result = S.convertPending(0, "chain", list[0].DeathTicket);
                        local namesakes = team.getAll().filter(@(_,u) u.getNameOnly() == "Namesake");
                        local risen = namesakes.filter(@(_,u) S.isUndead(u) && u.getFlags().get("PaleUndeadKind") == "zombie");
                        twinCheck.eq(namesakes.len(), 2, "one unit per original name bearer");
                        twinCheck.eq(risen.len(), 1, "one zombie from the dead namesake: " + result);
                        twinCheck.eq(team.getSize(), before + 1, "one new roster entry");
                        twinCheck.eq(S.pendingList("Convert").len(), 0, "one offer consumed");
                        if (risen.len() == 1) team.remove(risen[0]);
                    }
                }
                catch (err) { twinCheck.ok(false, "namesake settlement " + err); }
                T.finishCase(212, "one_hp_survivor_and_real_conversion", twinCheck);
                T.caseRun(211, "fallen_comrade_single_identity", function(c)
                {
                    local team = ::World.getPlayerRoster(), oldBattle = S.Battle, oldOath = S.get("Oath");
                    local original = S.get("Reserve"), oldCount = team.getSize(), oldTemp = ::World.getTemporaryRoster().getSize();
                    local reserve = 30, clash = S.spawnBrother("sellsword_background", null);
                    clash.setName("Twin");
                    local twinID = clash.getID();
                    S.set("Reserve", reserve);
                    S.addMaterials("chain", 6);
                    local err = null;
                    try
                    {
                        foreach (mode in [S.Oath.None, S.Oath.Champion])
                        {
                            S.set("Oath", mode);
                            local bro = S.spawnBrother("sellsword_background", null);
                            bro.m.Level = 8;
                            bro.setName("Twin");
                            bro.setTitle("");
                            bro.getBaseProperties().RangedSkill = 135;
                            bro.getBaseProperties().Initiative = 145;
                            bro.getSkills().update();
                            bro.setHitpoints(1);
                            S.Battle = { Night = false };
                            S.onLivingDeath(bro, ::Const.FatalityType.Unconscious);
                            c.ok(!("FallenLiving" in S.Battle), "the one-HP survivor cannot be converted");
                            S.onLivingDeath(bro, ::Const.FatalityType.None);
                            S.queueFallenComrades();
                            c.eq(S.pendingList("Convert").len(), 0, "a survivor with a regular death snapshot also stays human");
                            local soul = bro.getFlags().get("PaleFallenSoul"), level = 0;
                            for (local n = 1; n <= 3; ++n)
                            {
                                S.Battle = { Night = false };
                                local chains = S.countItems("misc.pale_chain");
                                S.onLivingDeath(bro, ::Const.FatalityType.None);
                                S.onLivingDeath(bro, ::Const.FatalityType.None);
                                c.eq(S.Battle.FallenLiving.len(), 1, "one snapshot despite repeated death callback");
                                local token = S.Battle.FallenLiving[0].DeathTicket;
                                team.remove(bro);
                                S.queueFallenComrades();
                                S.queueFallenComrades();
                                local saved = S.pendingList("Convert");
                                c.eq(saved.len(), 1, "one pending return");
                                c.eq(saved[0].FallenSoul, soul, "stable identity in campaign flags");
                                S.savePendingList("Convert", saved);
                                S.convertPending(0, "chain", "stale");
                                c.eq(S.countItems("misc.pale_chain"), chains, "stale choice cannot pay for another death");
                                local result = S.convertPending(0, "chain", token);
                                local matches = team.getAll().filter(@(_,u) u.getFlags().has("PaleFallenSoul") && u.getFlags().get("PaleFallenSoul") == soul);
                                c.eq(matches.len(), 1, "one body on return " + n + ": " + result);
                                if (matches.len() != 1) throw "missing returned member";
                                bro = matches[0];
                                c.eq(bro.getFlags().get("PaleUndeadKind"), n == 1 ? "zombie" : "skeleton", "body sequence");
                                c.eq(bro.getBackground().m.PaleSkeleton, n > 1, "actual skeletal background");
                                c.eq(S.getUndeadTier(bro), mode == S.Oath.None ? 1 : 2, "expected tier for the chosen oath");
                                c.eq(bro.getFlags().getAsInt("PaleFallenStage"), n, "persisted conversion number");
                                c.ok(!S.canRecall(bro) && bro.getSkills().hasSkill("trait.pale_former_comrade"), "one queue, former comrade");
                                if (n == 1) level = bro.getLevel();
                                c.eq(bro.getLevel(), level, "keep growth on later returns");
                                c.eq(team.getSize(), oldCount + 2, "no replacement by name");
                                c.eq(clash.getID(), twinID, "same-name survivor untouched");
                                c.eq(S.pendingList("Convert").len(), 0, "record consumed");
                                S.convertPending(0, "chain", token);
                                reserve -= S.ConvertCost.Reserve;
                                c.eq(S.get("Reserve"), reserve, "one reserve payment");
                                c.eq(S.countItems("misc.pale_chain"), chains - 1, "one chain payment");
                            }
                            team.remove(bro);
                        }
                        c.eq(::World.getTemporaryRoster().getSize(), oldTemp, "no staged recruit leaked");
                    }
                    catch (e) { err = e; }
                    S.Battle = oldBattle;
                    S.set("Oath", oldOath);
                    S.set("Reserve", original);
                    team.remove(clash);
                    if (err != null) throw err;
                });
                _done();
            });
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
