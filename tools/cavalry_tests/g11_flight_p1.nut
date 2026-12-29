// Cavalry Test Group G11: V4.0 Flight Engine Phase P1 Full Acceptance Suite (§8.2 P1 & §7.7.5).
// Covers #101..#111: default-off baseline, 39 ground mounts UI isolation & camp hover preview,
// stance transitions & 2T land lock, V4.0 HoverFatigue & 4-place Recover & forced landing,
// §2.2 layering matrix & tile-level ZoC & perks, §2.6 6-row crash falls & head-stun aloft & Alp sleep,
// 4-quadrant unified charge & safe repel & spectral dive & airborne wheel-about,
// anti-air Wingspan Exposure & nets/Kraken & Eagle Mark/Scavenge & Flaming Arrows,
// Fly-Over step backfilling & Pass-Under & cross-tree LOS/bush, Raise Dead completeness & Holy +25%,
// and UI strings, 87+ P1 brushes, 4-state visuals, and 1280x720 / 1920x1080 / 2560x1440 HUD DOM geometry.

local mod = ::Hooks.register("z_tmp_cavalry_test_g11", "1.0.0", "Cavalry Test Group G11");
if (!("CavTestFastUIRegistered" in ::getroottable()))
{
    ::CavTestFastUIRegistered <- true;
    ::Hooks.registerJS("ui/mods/z_tmp_cavalry_fast_ui.js");
}

// Hard Redline: explicitly nullify autosave & saveCampaign in every test script.
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});

mod.hook("scripts/ui/screens/tactical/tactical_screen", function(q)
{
    q.onCavTestFlightHudResult <- function( _report )
    {
        if ("CavTest" in ::getroottable())
            ::CavTest.LastFlightHudReport <- _report;
    };
});

mod.queue([">mod_msu", ">mod_local_rules", ">mod_modular_vanilla", ">mod_reforged", ">mod_pale_sovereign"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest;
    local S = ::PaleSovereign;
    local M = S.Mounts;
    local F = S.Flight;
    local U = M.UI;

    // Shared state across G11 world -> tactical phases (cleaned up strictly on exit).
    local G11 = {
        AddedFamilies = [],
        AddedMounts = [],
        AddedArmors = [],
        AddedRaiseKeys = [],
        CampHoverTurns = { Light = -1, Medium = -1, Heavy = -1 },
        CampHoverCost = { Light = -1, Medium = -1, Heavy = -1 }
    };

    local dirScriptCache = {};
    local function scriptExists( _path )
    {
        local slash = -1;
        for (local i = _path.len() - 1; i >= 0; --i)
            if (_path[i] == '/') { slash = i; break; }
        local dir = slash > 0 ? _path.slice(0, slash) : _path;
        if (!(dir in dirScriptCache))
        {
            local set = {};
            local files = ::IO.enumerateFiles(dir);
            if (files != null)
                foreach (f in files)
                    set[f] <- true;
            dirScriptCache[dir] <- set;
        }
        return _path in dirScriptCache[dir];
    }

    local function setFlightSettingInMemory( _id, _val )
    {
        local setting = S.MSU.ModSettings.getSetting(_id);
        setting.setPersistence(false);
        setting.set(_val);
    }

    local function tooltipHasText( _arr, _needle )
    {
        if (typeof _arr != "array")
            return false;
        foreach (e in _arr)
        {
            if (typeof e != "table")
                continue;
            if (("text" in e) && typeof e.text == "string" && e.text.find(_needle) != null)
                return true;
            if (("children" in e) && typeof e.children == "array" && tooltipHasText(e.children, _needle))
                return true;
        }
        return false;
    }

    local function querySkillTooltip( _actor, _skillID )
    {
        local sk = _actor.getSkills().getSkillByID(_skillID);
        if (sk == null)
            return [];
        local tip = sk.getTooltip();
        _actor.getSkills().onQueryTooltip(sk, tip);
        return tip;
    }

    // Register test-only flying families, 3 required placeholder flying mounts + helper test mounts,
    // and 3 required placeholder wing bardings ONLY inside g11; cleanupFlightTestPlaceholders() removes all of them!
    local function installFlightTestPlaceholders()
    {
        local famDefs = [
            ["giant_bat", {
                Name = "巨蝠", Reach = 0, Share = 30, Initiative = 35, Light = "always", LimitWeight = true,
                MountFatMax = 76, MountFatRec = 14, IsFlying = true, SizeClass = 3,
                Charge = { AP = 5, Fatigue = 25, Ram = [0, 0, 6, 11, 16], Max = 4, Turn = "any", Forest = true, Swamp = true }
            }],
            ["vulture", {
                Name = "腐鹫", Reach = 1, Share = 35, Initiative = 25, Light = "armor", LimitWeight = false,
                MountFatMax = 82, MountFatRec = 14, IsFlying = true, SizeClass = 5,
                Charge = { AP = 5, Fatigue = 25, Ram = [0, 0, 6, 11, 16], Max = 4, Turn = "any", Forest = true, Swamp = true }
            }],
            ["raptor", {
                Name = "巨鹰", Reach = 1, Share = 35, Initiative = 40, Light = "always", LimitWeight = true,
                MountFatMax = 86, MountFatRec = 16, IsFlying = true, SizeClass = 7,
                Charge = { AP = 5, Fatigue = 25, Ram = [0, 0, 6, 11, 16], Max = 4, Turn = "any", Forest = true, Swamp = true }
            }],
            ["pegasus", {
                Name = "飞马", Reach = 2, Share = 40, Initiative = 30, Light = "armor", LimitWeight = false, IsHorse = true,
                MountFatMax = 96, MountFatRec = 15, IsFlying = true, SizeClass = 7,
                Charge = { AP = 5, Fatigue = 25, Ram = [0, 0, 6, 11, 16, 20], Max = 4, Turn = "last", TurnDowngrades = true, Stagger = true, Push = 1 }
            }],
            ["wyvern", {
                Name = "飞龙", Reach = 2, Share = 45, Initiative = 20, Light = "armor", LimitWeight = false,
                MountFatMax = 96, MountFatRec = 13, IsFlying = true, SizeClass = 9,
                Charge = { AP = 6, Fatigue = 29, Ram = [0, 0, 6, 11, 16], Max = 4, Turn = "last", TurnDowngrades = true, Forest = true, Swamp = true, ArmorDamageMult = 1.2 }
            }],
            ["gryphon", {
                Name = "狮鹫", Reach = 2, Share = 45, Initiative = 25, Light = "never", LimitWeight = false,
                MountFatMax = 108, MountFatRec = 12, IsFlying = true, SizeClass = 9,
                Charge = { AP = 6, Fatigue = 29, Ram = [0, 0, 6, 11, 16], Max = 4, Turn = "last", TurnDowngrades = true, Stagger = true, Push = 1 }
            }]
        ];
        foreach (pair in famDefs)
        {
            if (!(pair[0] in M.Families))
            {
                M.registerFamily(pair[0], pair[1]);
                G11.AddedFamilies.push(pair[0]);
            }
        }

        local allFlyFams = ["giant_bat", "vulture", "raptor", "pegasus", "wyvern", "gryphon"];
        local mountDefs = [
            // 3 canonical P1 test-only flying mounts matching pale_flight_p1_test.brush
            ["test_fly_light", {
                Name = "测试轻型巨蝠", Family = "giant_bat", Tier = 1, Undead = false, Durability = 60,
                Value = 400, Icon = "mounts/pale_mount_test_fly_light_70x70.png", IsFlying = true, SizeClass = 3
            }],
            ["test_fly_medium", {
                Name = "测试中型飞马", Family = "pegasus", Tier = 2, Undead = false, Durability = 85,
                Value = 900, Icon = "mounts/pale_mount_test_fly_medium_70x70.png", IsFlying = true, SizeClass = 7
            }],
            ["test_fly_heavy", {
                Name = "测试重型狮鹫", Family = "gryphon", Tier = 4, Undead = false, Durability = 130,
                Value = 2200, Icon = "mounts/pale_mount_test_fly_heavy_70x70.png", IsFlying = true, SizeClass = 9
            }],
            // Helper test-only records for raptor/vulture/undead/sanctum_gryphon/raise-dead formulas (reuse P1 test sprites via VisualMountID)
            ["test_fly_raptor", {
                Name = "测试三阶金雕", Family = "raptor", Tier = 3, Undead = false, Durability = 80,
                Value = 1200, Icon = "mounts/pale_mount_test_fly_light_70x70.png", IsFlying = true, SizeClass = 7
            }],
            ["test_fly_vulture", {
                Name = "测试食腐腐鹫", Family = "vulture", Tier = 2, Undead = false, Durability = 80,
                Value = 750, Icon = "mounts/pale_mount_test_fly_medium_70x70.png", IsFlying = true, SizeClass = 5
            }],
            ["test_fly_undead", {
                Name = "测试骸骨飞龙", Family = "wyvern", Tier = 3, Undead = true, Durability = 90,
                SkeletalPiercingResist = true, FireLossMult = ("UndeadFireMult" in M ? M.UndeadFireMult : 1.5),
                Value = 1400, Icon = "mounts/pale_mount_test_fly_heavy_70x70.png", IsFlying = true, SizeClass = 9
            }],
            ["sanctum_gryphon", {
                Name = "净世圣廷狮鹫", Family = "gryphon", Tier = 4, Undead = false, Consecrated = true, Durability = 140,
                MountFatBonus = 10,
                Value = 2800, Icon = "mounts/pale_mount_test_fly_heavy_70x70.png", IsFlying = true, SizeClass = 9
            }]
        ];
        foreach (pair in mountDefs)
        {
            if (!(pair[0] in M.Mounts))
            {
                M.registerMount(pair[0], pair[1]);
                G11.AddedMounts.push(pair[0]);
            }
        }

        // Wire test living->undead mapping for our 5 non-consecrated living test mounts so completeness loop covers 100% of M.Mounts!
        if ("Raise" in M && M.Raise != null)
        {
            foreach (liveID in ["test_fly_light", "test_fly_medium", "test_fly_heavy", "test_fly_raptor", "test_fly_vulture"])
            {
                if (!(liveID in M.Raise.LivingToUndead))
                {
                    M.Raise.LivingToUndead[liveID] <- "test_fly_undead";
                    G11.AddedRaiseKeys.push(liveID);
                }
            }
        }

        local armorDefs = [
            ["test_wing_barding_light", {
                Name = "测试轻型翼甲", Families = allFlyFams, Class = "light", Armor = 45, MinTier = 1,
                IsWingArmor = true, Value = 350, Icon = "mounts/armor/pale_marmor_test_wing_barding_light.png"
            }],
            ["test_wing_barding_medium", {
                Name = "测试中型翼甲", Families = allFlyFams, Class = "medium", Armor = 75, MinTier = 2,
                IsWingArmor = true, Value = 750, Icon = "mounts/armor/pale_marmor_test_wing_barding_medium.png"
            }],
            ["test_wing_barding_heavy", {
                Name = "测试重型翼铠", Families = ["pegasus", "wyvern", "gryphon"], Class = "heavy", Armor = 115, MinTier = 3,
                IsWingArmor = true, Value = 1400, Icon = "mounts/armor/pale_marmor_test_wing_barding_heavy.png"
            }]
        ];
        foreach (pair in armorDefs)
        {
            if (!(pair[0] in M.Armors))
            {
                M.registerArmor(pair[0], pair[1]);
                G11.AddedArmors.push(pair[0]);
            }
        }
    }

    local function cleanupFlightTestPlaceholders()
    {
        try
        {
            if ("World" in ::getroottable() && ::World != null && ::World.getPlayerRoster() != null)
            {
                foreach (bro in ::World.getPlayerRoster().getAll())
                {
                    local rec = M.getBoundRecord(bro);
                    if (rec != null && (G11.AddedMounts.find(rec.Mount) != null || G11.AddedArmors.find(rec.Armor) != null))
                    {
                        M.detach(bro);
                        bro.getFlags().remove(M.RecordFlag);
                    }
                }
            }
        }
        catch (e0) {}

        if ("Raise" in M && M.Raise != null)
        {
            foreach (rk in G11.AddedRaiseKeys)
                if (rk in M.Raise.LivingToUndead)
                    delete M.Raise.LivingToUndead[rk];
        }
        G11.AddedRaiseKeys.clear();

        foreach (aid in G11.AddedArmors)
            if (aid in M.Armors)
                delete M.Armors[aid];
        G11.AddedArmors.clear();

        foreach (mid in G11.AddedMounts)
            if (mid in M.Mounts)
                delete M.Mounts[mid];
        G11.AddedMounts.clear();

        foreach (fid in G11.AddedFamilies)
            if (fid in M.Families)
                delete M.Families[fid];
        G11.AddedFamilies.clear();

        F.ForceEnabled = null;
        F.resetBattleState();
    }

    local function spawnSoloPlaceholder( _key, _faction, _x, _y, _extraOpts = null )
    {
        local ent = T.spawnUnit("scripts/entity/tactical/enemies/direwolf", _faction, _x, _y, false);
        local spec = F.SoloFlyerSpecs[_key];
        local opts = {
            SoloKey = _key,
            SizeClass = spec.Size,
            SelfWeight = spec.SelfWeight,
            FamilyID = spec.Family,
            WingBuffet = spec.WingBuffet
        };
        if (_extraOpts != null)
            foreach (k, v in _extraOpts)
                opts[k] <- v;
        ent.m.PaleSoloFlyerKey <- _key;
        ent.m.PaleFlightBrush <- _key;
        if (ent.hasSprite("body") && ::doesBrushExist(_key))
            ent.getSprite("body").setBrush(_key);
        F.setupSoloFlyer(ent, opts);
        if (F.isEnabled())
            F.enterAirborne(ent, { Instant = true, IsTakeOff = false, CooldownTurns = 0, Reason = "battle_start" });
        else
            F.landActor(ent, "reset", null, 0);
        if ("Visuals" in F && F.Visuals != null && "refreshActor" in F.Visuals)
            F.Visuals.refreshActor(ent, true);
        return ent;
    }

    local function spawnMountedFlyer( _mountID, _armorID, _faction, _x, _y, _airborne = true, _dur = null )
    {
        local rider = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", _faction, _x, _y, false);
        T.equipLoadout(rider, "scripts/items/weapons/arming_sword", null, "scripts/items/armor/linen_tunic", null);
        T.setExactArmorWeight(rider, 10);
        local recOpts = { Source = "test" };
        if (_dur != null)
            recOpts.Dur <- _dur;
        recOpts.SkipTraits <- true;
        local rec = M.newRecord(_mountID, recOpts);
        if (_armorID != null && _armorID != "")
        {
            rec.Armor = _armorID;
            rec.ArmorVal = M.Armors[_armorID].Armor;
            rec.ArmorUID = "g11_arm_" + _armorID;
        }
        M.attach(rider, rec);
        F.grantFlightSkills(rider);
        F.ensureState(rider);
        if (F.isEnabled() && _airborne && !F.hasWingInjury(rider))
            F.enterAirborne(rider, { Instant = true, IsTakeOff = false, CooldownTurns = 0, Reason = "battle_start" });
        else
            F.landActor(rider, "reset", null, 0);
        if ("Visuals" in F && F.Visuals != null && "refreshActor" in F.Visuals)
            F.Visuals.refreshActor(rider, true);
        return rider;
    }

    // -------------------------------------------------------------------------
    // #101: Baseline PaleFlight_Enabled == true default (P3+), MSU settings & runtime disabled grounded fallback
    // -------------------------------------------------------------------------
    local function test_101_default_off_and_msu_settings( _ws )
    {
        T.caseRun(101, "test_101_default_off_and_msu_settings", function(c)
        {
            c.eq(S.MSU.ModSettings.hasSetting("PaleFlight_Enabled"), true, "MSU setting PaleFlight_Enabled registered");
            c.eq(S.MSU.ModSettings.hasSetting("PaleFlight_Bob"), true, "MSU setting PaleFlight_Bob registered");
            c.eq(S.MSU.ModSettings.hasSetting("PaleFlight_FX"), true, "MSU setting PaleFlight_FX registered");

            c.eq(S.MSU.ModSettings.getSetting("PaleFlight_Enabled").getValue(), true, "PaleFlight_Enabled defaults to true in P3+");
            c.eq(F.isEnabled(), true, "F.isEnabled() is true by default in P3+");
            c.eq(F.isBobEnabled(), true, "PaleFlight_Bob defaults to true");
            c.eq(F.isFXEnabled(), true, "PaleFlight_FX defaults to true");

            // Toggle off in memory (setPersistence(false)) to verify grounded fallback when disabled.
            setFlightSettingInMemory("PaleFlight_Enabled", false);
            c.eq(F.isEnabled(), false, "F.isEnabled() becomes false when toggled off in memory");
            local bro = ::World.getPlayerRoster().getAll()[0];
            local rec = M.newRecord("test_fly_medium", { SkipTraits = true, Source = "test" });
            M.attach(bro, rec);
            F.grantFlightSkills(bro);
            c.eq(F.isAirborne(bro), false, "flying mount stays strictly grounded when PaleFlight_Enabled == false");
            c.eq(F.enterAirborne(bro, { Instant = true }), false, "enterAirborne refuses when PaleFlight_Enabled == false");
            local takeOffSk = bro.getSkills().getSkillByID(F.TakeOffID);
            c.ok(takeOffSk != null && takeOffSk.isHidden(), "pale_take_off hidden when flight disabled");
            M.detach(bro);

            // Re-enable flight strictly in memory (setPersistence(false)) for the rest of G11.
            setFlightSettingInMemory("PaleFlight_Enabled", true);
            c.eq(F.isEnabled(), true, "F.isEnabled() becomes true after in-memory toggle");
        });
    }

    // -------------------------------------------------------------------------
    // #102: Camp UI 39 ground mounts untouched, live hover preview (bag & pet +10), strict-light >30 & item tooltips
    // -------------------------------------------------------------------------
    local function test_102_camp_ui_37_mounts_and_live_hover_preview( _ws )
    {
        T.caseRun(102, "test_102_camp_ui_37_mounts_and_live_hover_preview", function(c)
        {
            local snap = U.buildSnapshot();
            c.ok(snap != null && "mountCatalog" in snap, "U.buildSnapshot returns mountCatalog");

            // 1. Verify all 39 existing ground mounts retain exact sorted groundAtlasIndex 0..38 with flying == false.
            local groundIDs = [];
            local flyCount = 0;
            foreach (mid, entry in snap.mountCatalog)
            {
                if (entry.flying)
                    ++flyCount;
                else
                    groundIDs.push(mid);
            }
            groundIDs.sort();
            c.eq(groundIDs.len(), 39, "exactly 39 ground mounts remain isolated from flying mounts");
            c.ok(flyCount >= 3, "test flying mounts marked flying == true in catalog");
            foreach (idx, gid in groundIDs)
            {
                if ("groundAtlasIndex" in snap.mountCatalog[gid])
                    c.eq(snap.mountCatalog[gid].groundAtlasIndex, idx, "groundAtlasIndex preserved for " + gid);
            }

            // 2. Strict-light flying mount (test_fly_light, LimitWeight=true) blocks armor weight 31 > 30 with dynamic family name.
            local bro = ::World.getPlayerRoster().getAll()[0];
            local savedItems = [];
            local items = bro.getItems();
            foreach (slot in [::Const.ItemSlot.Mainhand, ::Const.ItemSlot.Offhand, ::Const.ItemSlot.Body, ::Const.ItemSlot.Head, ::Const.ItemSlot.Accessory])
            {
                local it = items.getItemAtSlot(slot);
                if (it != null && it != -1)
                {
                    items.unequip(it);
                    savedItems.push({ Slot = slot, Item = it });
                }
            }
            local savedBags = [];
            for (local bi = 0; bi < items.getUnlockedBagSlots(); ++bi)
            {
                local bit = items.getItemAtBagSlot(bi);
                if (bit != null && bit != -1)
                {
                    items.removeFromBag(bit);
                    savedBags.push(bit);
                }
            }

            try
            {
                T.equipLoadout(bro, "scripts/items/weapons/arming_sword", null, "scripts/items/armor/linen_tunic", null);
                T.setExactArmorWeight(bro, 31);
                local chkOver = M.checkRide(bro, "test_fly_light");
                c.eq(chkOver.OK, false, "strict-light flying mount rejects armor weight 31 > 30");
                c.ok(typeof chkOver.Reason == "string" && chkOver.Reason.find("巨蝠") != null, "overweight rejection mentions dynamic flying family name (got: " + chkOver.Reason + ")");

                T.setExactArmorWeight(bro, 10);
                c.eq(M.checkRide(bro, "test_fly_light").OK, true, "strict-light flying mount accepts armor weight 10 <= 30");

                // 3. Camp computeRidePreview across Light, Medium, Heavy (with heavy wing barding) — save openHoverTurns for Round-1 tactical check!
                local recL = M.newRecord("test_fly_light", { SkipTraits = true, Source = "test" });
                local recM = M.newRecord("test_fly_medium", { SkipTraits = true, Source = "test" });
                local recH = M.newRecord("test_fly_heavy", { SkipTraits = true, Source = "test" });
                local armL = M.newArmorRecord("test_wing_barding_light", { Source = "test" });
                local armM = M.newArmorRecord("test_wing_barding_medium", { Source = "test" });
                local armH = M.newArmorRecord("test_wing_barding_heavy", { Source = "test" });

                local rInfoBase = U.buildRiderInfoFromBro(bro);
                local prevL = U.computeRidePreview(rInfoBase, recL, armL, true);
                local prevM = U.computeRidePreview(rInfoBase, recM, armM, true);
                local prevH = U.computeRidePreview(rInfoBase, recH, armH, true);

                c.ok(prevL.flying && prevL.hoverFatigue != null && prevL.openHoverTurns > 0, "Light camp preview valid");
                c.ok(prevM.flying && prevM.hoverFatigue != null && prevM.openHoverTurns > 0, "Medium camp preview valid");
                c.ok(prevH.flying && prevH.hoverFatigue != null && prevH.openHoverTurns > 0 && prevH.maxDiveRam > 0, "Heavy camp preview valid");

                G11.CampHoverTurns.Light = prevL.openHoverTurns;
                G11.CampHoverTurns.Medium = prevM.openHoverTurns;
                G11.CampHoverTurns.Heavy = prevH.openHoverTurns;
                G11.CampHoverCost.Light = prevL.hoverFatigue;
                G11.CampHoverCost.Medium = prevM.hoverFatigue;
                G11.CampHoverCost.Heavy = prevH.hoverFatigue;

                // 4. Live reaction to bag items and accessory pet (+10 load weight) in camp preview!
                local heavyBagAxe = ::new("scripts/items/weapons/greataxe");
                heavyBagAxe.m.StaminaModifier = -40;
                items.addToBag(heavyBagAxe);
                local rInfoBag = U.buildRiderInfoFromBro(bro);
                local prevMWithBag = U.computeRidePreview(rInfoBag, recM, armM, true);
                c.ok(prevMWithBag.hoverFatigue > prevM.hoverFatigue, "bag item increases camp hoverFatigue (" + prevM.hoverFatigue + " -> " + prevMWithBag.hoverFatigue + ")");
                c.ok(prevMWithBag.openHoverTurns < prevM.openHoverTurns, "bag item lowers camp openHoverTurns (" + prevM.openHoverTurns + " -> " + prevMWithBag.openHoverTurns + ")");
                items.removeFromBag(heavyBagAxe);

                local dogPet = ::new("scripts/items/accessory/wardog_item");
                dogPet.m.StaminaModifier = -10;
                items.equip(dogPet);
                bro.getSkills().update();
                local rInfoPet = U.buildRiderInfoFromBro(bro);
                local prevMWithPet = U.computeRidePreview(rInfoPet, recM, armM, true);
                c.ok(M.getLoadWeight(bro) >= M.getWeight(bro) + 10, "accessory pet adds >=10 to M.getLoadWeight");
                c.ok(prevMWithPet.hoverFatigue > prevM.hoverFatigue, "accessory pet increases camp hoverFatigue");
                items.unequip(dogPet);

                // Also verify coffin / non-actor preview table path (bro == null) does not crash!
                local coffinPreviewInfo = clone rInfoBase;
                coffinPreviewInfo.isCoffin = true;
                local prevCoffin = U.computeRidePreview(coffinPreviewInfo, recH, armH, true);
                c.eq(prevCoffin.hoverFatigue, prevH.hoverFatigue, "coffin preview table produces identical hoverFatigue without actor crash");
                c.eq(prevCoffin.maxDiveRam, prevH.maxDiveRam, "coffin preview table produces identical maxDiveRam without actor crash");

                // 5. Stash Mount & Wing-Barding Item Tooltips (including 0-load empty hover & sanctum_gryphon +10 MountFatBonus).
                local tipRecM = M.recordTooltip(recM);
                c.ok(tooltipHasText(tipRecM, "会飞") && tooltipHasText(tipRecM, "空载滞空费"), "flying mount tooltip shows 会飞 & 空载滞空费");
                local recSanctum = M.newRecord("sanctum_gryphon", { SkipTraits = true, Source = "test" });
                local tipSanctum = M.recordTooltip(recSanctum);
                c.ok(tooltipHasText(tipSanctum, "坐骑疲劳值上限 " + M.calcMountFatigueMax("sanctum_gryphon", recSanctum.Armor, 0, false, false, recSanctum) + "，"), "sanctum_gryphon tooltip total already holds its +10 mount fatigue");
                local tipWingH = M.armorTooltip("test_wing_barding_heavy", 115);
                c.ok(tooltipHasText(tipWingH, "只有会飞的坐骑能披") && tooltipHasText(tipWingH, "鞍甲重量 12"), "heavy wing barding tooltip shows flying-only & weight 12");
            }
            catch (err102)
            {
                T.equipLoadout(bro, null, null, null, null);
                foreach (sv in savedItems)
                    items.equip(sv.Item);
                foreach (bit in savedBags)
                    items.addToBag(bit);
                bro.getSkills().update();
                throw err102;
            }

            // Restore bro's original items cleanly.
            T.equipLoadout(bro, null, null, null, null);
            foreach (sv in savedItems)
                items.equip(sv.Item);
            foreach (bit in savedBags)
                items.addToBag(bit);
            bro.getSkills().update();
        });
    }

    // -------------------------------------------------------------------------
    // #103: Stance transitions, 2T active land lock, Turn-1 dive vs Arena R1, 1-2 vs >=3 takeoff, Wing Buffet, Coffin & Resurrect
    // -------------------------------------------------------------------------
    local function test_103_stance_lifecycle_locks_and_takeoff( _arena, _next )
    {
        T.caseRun(103, "test_103_stance_lifecycle_locks_and_takeoff", function(c)
        {
            local ox = _arena.X + 2, oy = _arena.Y + 2;
            local rider = spawnMountedFlyer("test_fly_medium", "test_wing_barding_medium", ::Const.Faction.Player, ox, oy, true);
            rider.setActionPoints(9);

            // 1. Battle-start airborne: Turn-1 dive allowed (except Arena Round 1), active land unlocked (TakeOffRound == null).
            c.eq(F.isAirborne(rider), true, "flying rider starts battle airborne");
            c.eq(F.getLandLockTurnsLeft(rider), 0, "battle-start airborne has 0 active land lock");
            c.eq(F.canDiveChargeThisTurn(rider), true, "battle-start airborne can dive on Turn 1");

            local sp = ::Tactical.State.getStrategicProperties();
            local origArena = ("IsArenaMode" in sp) ? sp.IsArenaMode : false;
            local origGetRound = ::Time.getRound;
            sp.IsArenaMode <- true;
            ::Time.getRound = @() 1;
            c.eq(F.canDiveChargeThisTurn(rider), false, "Arena Round 1 blocks Turn-1 dive charge");
            sp.IsArenaMode = origArena;
            ::Time.getRound = origGetRound;

            // 2. Active pale_land: 2 AP, 0 fatigue, enters 2-turn shared stance cooldown.
            local landSk = rider.getSkills().getSkillByID(F.LandID);
            local takeOffSk = rider.getSkills().getSkillByID(F.TakeOffID);
            c.ok(landSk != null && landSk.isUsable(), "pale_land usable at battle start");
            c.eq(landSk.getActionPointCost(), 2, "pale_land costs 2 AP");
            c.eq(landSk.getFatigueCost(), 0, "pale_land costs 0 rider fatigue");
            local mFatBeforeLand = M.getState(rider).MountFat;
            c.eq(landSk.use(rider.getTile()), true, "pale_land succeeds");
            c.eq(F.isAirborne(rider), false, "rider is grounded after pale_land");
            c.eq(M.getState(rider).MountFat, mFatBeforeLand, "pale_land costs 0 mount fatigue");
            c.eq(F.getStanceCooldownLeft(rider), 2, "pale_land sets 2-turn shared stance cooldown");
            c.eq(takeOffSk.isUsable(), false, "pale_take_off blocked during 2T stance cooldown");

            // Advance cooldown -> active takeoff -> 2-turn active land lock & same-turn dive lock!
            local curRound = F.getRound();
            F.getState(rider).StanceCooldownUntil = curRound;
            rider.setActionPoints(9);
            c.eq(takeOffSk.isUsable(), true, "pale_take_off usable once stance CD expires");
            c.eq(takeOffSk.getActionPointCost(), 2, "pale_take_off costs 2 AP");
            local expTakeOffFat = F.getTakeOffFatigue(rider);
            c.eq(takeOffSk.use(rider.getTile()), true, "pale_take_off succeeds");
            c.eq(F.isAirborne(rider), true, "rider enters airborne after pale_take_off");
            c.eq(M.getState(rider).MountFat, mFatBeforeLand + expTakeOffFat, "pale_take_off deducts exact mount takeoff fatigue");
            c.eq(F.getLandLockTurnsLeft(rider), 2, "active takeoff locks pale_land for 2 turns");
            c.eq(landSk.isUsable(), false, "pale_land unusable on takeoff turn and next turn");
            c.eq(F.canDiveChargeThisTurn(rider), false, "dive charge blocked on active takeoff turn");

            // 3. Ground adjacent enemies: 1-2 allow takeoff (at most 1 AoO); >=3 block normal takeoff; Wing Buffet breaks out!
            F.landActor(rider, "reset", null, 0);
            F.getState(rider).StanceCooldownUntil = 0;
            M.getState(rider).MountFat = 0;
            rider.setActionPoints(9);
            local rTile = rider.getTile();
            local foes = [];
            for (local d = 0; d < 6 && foes.len() < 3; ++d)
            {
                if (!rTile.hasNextTile(d)) continue;
                local nt = rTile.getNextTile(d);
                if (!nt.IsEmpty) continue;
                local f = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Enemy, nt.SquareCoords.X, nt.SquareCoords.Y, false);
                T.equipLoadout(f, "scripts/items/weapons/wooden_stick", null, "scripts/items/armor/linen_tunic", null);
                f.getBaseProperties().MeleeSkill = 1; // minimize AoO damage variance while exercising AoO path
                f.getSkills().update();
                foes.push(f);
                if (foes.len() == 2)
                {
                    c.eq(F.getTakeOffBlock(rider), null, "2 adjacent ground enemies still allow pale_take_off");
                    c.eq(takeOffSk.use(rider.getTile()), true, "takeoff with 2 adjacent ground ZoC enemies succeeds");
                    F.landActor(rider, "reset", null, 0);
                    F.getState(rider).StanceCooldownUntil = 0;
                    rider.setActionPoints(9);
                }
            }
            c.eq(foes.len(), 3, "spawned 3 adjacent ground enemies");
            c.ok(F.getTakeOffBlock(rider) != null, "3 adjacent ground enemies block normal pale_take_off");
            c.eq(takeOffSk.isUsable(), false, "pale_take_off disabled when surrounded by >=3 ground enemies");

            // Swap rider out for Giant Solo Flyer (Size 9) at the exact surrounded tile and test pale_wing_buffet_takeoff!
            local surX = rTile.SquareCoords.X, surY = rTile.SquareCoords.Y;
            T.despawnUnit(rider);
            local giant = spawnSoloPlaceholder("pale_test_flyer_large", ::Const.Faction.Player, surX, surY);
            F.landActor(giant, "reset", null, 0);
            F.getState(giant).StanceCooldownUntil = 0;
            giant.setActionPoints(9);
            giant.setFatigue(0);
            c.eq(giant.getSkills().getSkillByID(F.TakeOffID).isUsable(), false, "giant normal takeoff also blocked by >=3 ground enemies");
            local wbSk = giant.getSkills().getSkillByID(F.WingBuffetID);
            c.ok(wbSk != null && wbSk.isUsable(), "pale_wing_buffet_takeoff usable despite >=3 ground enemies");
            c.eq(wbSk.getActionPointCost(), 4, "pale_wing_buffet_takeoff costs 4 AP");
            c.eq(wbSk.getFatigueCost(), 26, "pale_wing_buffet_takeoff costs 26 Fatigue");
            local foeHP0 = foes[0].getHitpoints();
            c.eq(wbSk.use(giant.getTile()), true, "pale_wing_buffet_takeoff executes breakout");
            c.eq(F.isAirborne(giant), true, "giant solo flyer is airborne after Wing Buffet");
            c.eq(foes[0].getHitpoints(), foeHP0, "Wing Buffet deals 0 damage");
            c.eq(foes[0].getSkills().hasSkill("effects.staggered"), true, "Wing Buffet staggers adjacent ground enemies");
            c.eq(wbSk.getCooldownLeft(), 3, "Wing Buffet enters 3-turn skill cooldown");

            // 4. Resurrected / Nine-Lives flyer forced grounded with 0 stance cooldown.
            local resInfo = ("Corpse" in ::Const.Tactical)
                ? clone ::Const.Tactical.Corpse
                : giant.generateCorpse(null, ::Const.FatalityType.None, null);
            resInfo.Faction = giant.getFaction();
            resInfo.Hitpoints = 0.5;
            resInfo.IsHeadAttached = true;
            giant.onResurrected(resInfo);
            c.eq(F.isAirborne(giant), false, "resurrected flyer is forced into grounded stance");
            c.eq(F.getStanceCooldownLeft(giant), 0, "resurrected flyer has 0 stance cooldown");

            // 5. Ground companion unleash blocked while owner is airborne; coffin flying mount persists BattleStates across leash/unleash.
            local petOwner = spawnMountedFlyer("test_fly_medium", null, ::Const.Faction.Player, ox + 5, oy + 2, true);
            petOwner.setActionPoints(9);
            local vanillaDog = ::new("scripts/items/accessory/wardog_item");
            petOwner.getItems().equip(vanillaDog);
            petOwner.getSkills().update();
            local vanillaUnleash = petOwner.getSkills().getSkillByID("actives.unleash_wardog");
            if (vanillaUnleash != null)
                c.eq(vanillaUnleash.isUsable(), false, "vanilla wardog unleash blocked while owner is airborne");
            petOwner.getItems().unequip(vanillaDog);

            if (::Hooks.hasMod("mod_AC"))
            {
                try
                {
                    local acUnleash = ::new("scripts/companions/onequip/companions_unleash");
                    petOwner.getSkills().add(acUnleash);
                    c.eq(acUnleash.canUnleashWhileAirborne(petOwner), false, "ground AC companions_unleash canUnleashWhileAirborne == false");
                    c.eq(acUnleash.isUsable(), false, "ground AC companions_unleash isUsable() == false while owner is airborne");
                    petOwner.getSkills().remove(acUnleash);
                }
                catch (eAC) { c.ok(false, "AC companions_unleash check threw: " + eAC); }
            }
            if ("Coffins" in M && M.Coffins != null && "attachCoffinMount" in M.Coffins)
            {
                local dummyCoffin = { m = { ID = "accessory.g11_test_coffin", Name = "G11Coffin", PaleCoffinMount = M.pack(M.newRecord("test_fly_medium", { SkipTraits = true })) }, getID = @() "accessory.g11_test_coffin" };
                local cUnit = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Player, ox + 6, oy + 2, false);
                M.Coffins.BattleStates <- ("BattleStates" in M.Coffins && M.Coffins.BattleStates != null) ? M.Coffins.BattleStates : {};
                local cKey = M.Coffins.getCoffinKey(dummyCoffin);
                if (cKey != "")
                {
                    M.attach(cUnit, M.newRecord("test_fly_medium", { SkipTraits = true }));
                    M.getState(cUnit).CoffinKey <- cKey;
                    M.Coffins.BattleStates[cKey] <- { Dur = 85, ArmorVal = 0 };
                    F.grantFlightSkills(cUnit);
                    F.enterAirborne(cUnit, { Instant = true, IsTakeOff = false, CooldownTurns = 0, Reason = "unleash" });
                    c.eq(F.isAirborne(cUnit), true, "unleashed flying coffin rider starts airborne");
                    c.eq(F.canDiveChargeThisTurn(cUnit), true, "unleashed flying coffin rider can dive on unleash turn");
                    F.landActor(cUnit, "active", null, 2);
                    M.getState(cUnit).MountFat = 37;
                    M.Coffins.syncBackFromEntity(cUnit, "leash");
                    c.ok("FlightState" in M.Coffins.BattleStates[cKey] && M.Coffins.BattleStates[cKey].FlightState.MountFat == 37, "coffin syncBack persists MountFat & StanceCooldownUntil");
                }
                T.despawnUnit(cUnit);
            }

            T.despawnUnit(petOwner);
            T.despawnUnit(giant);
            foreach (f in foes)
                T.despawnUnit(f);
        });
        _next();
    }

    // -------------------------------------------------------------------------
    // #104: V4.0 HoverFatigue, FlightFatTierGrowth, sanctum_gryphon +10, 20T solo flyer, 4-place Recover & Forced Landing
    // -------------------------------------------------------------------------
    local function test_104_v4_fatigue_recover_and_forced_landing( _arena, _next )
    {
        T.caseRun(104, "test_104_v4_fatigue_recover_and_forced_landing", function(c)
        {
            local ox = _arena.X + 1, oy = _arena.Y + 1;

            // 1. Zero-load rider HoverFatigue == solo beast of same Size + 4; live gear/bag/pet +10 reaction; giant_bat night -3.
            local zeroRider = spawnMountedFlyer("test_fly_light", null, ::Const.Faction.Player, ox, oy, true);
            T.equipLoadout(zeroRider, null, null, null, null);
            local soloSmall = spawnSoloPlaceholder("pale_test_flyer_small", ::Const.Faction.Enemy, ox + 3, oy);
            c.eq(M.getLoadWeight(zeroRider), 0, "zeroRider has 0 load weight");
            c.eq(F.getHoverFatigue(soloSmall, null, null, false, false), 3, "Size-3 solo flyer daytime hover == 3");
            c.eq(F.getHoverFatigue(zeroRider, null, null, false, false), 7, "zero-load human (selfW=4) Size-3 rider hover == 3 + 4 == 7");
            c.eq(F.getHoverFatigue(zeroRider, null, null, false, true), 4, "giant_bat night hover discount -3 -> 4");
            c.eq(F.getHoverFatigue(soloSmall, null, null, false, true), 0, "Size-3 giant_bat solo night hover 3 - 3 -> 0");

            // 1b. Spec Addendum 3 (#139): Per-Race F.getRiderSelfWeight (0 / 3 / 4 / 5 / 6) -> HoverFatigue, Full Fall (24 + 2*W) & UI Preview/Tooltip!
            local specGhost = T.spawnUnit("scripts/entity/tactical/enemies/ghost", ::Const.Faction.Player, ox + 5, oy, false);
            T.equipLoadout(specGhost, null, null, null, null);
            c.eq(M.getEntityMass(specGhost),0,"spirit has no mass");
            M.attach(specGhost, M.newRecord("test_fly_light", { SkipTraits = true }));
            c.eq(M.bodyMass(specGhost),0,"collision body specGhost");
            c.eq(F.getRiderSelfWeight(specGhost), 0, "pure spectral ghost rider self-weight == 0");
            c.eq(F.getHoverFatigue(specGhost, null, null, false, false), 3, "0-load spectral ghost on Size-3 bat HoverFatigue == 3 + 0 == 3");
            c.eq(F.calcFullFallDamage(specGhost), 30, "0-load spectral ghost on Size-3 bat Full fall == 24 + 3*2 == 30");
            M.detach(specGhost);
            T.despawnUnit(specGhost);

            local skelR = T.spawnUnit("scripts/entity/tactical/enemies/skeleton_light", ::Const.Faction.Player, ox + 5, oy, false);
            local gobR = T.spawnUnit("scripts/entity/tactical/enemies/goblin_fighter", ::Const.Faction.Player, ox + 6, oy, false);
            T.equipLoadout(skelR, null, null, null, null);
            T.equipLoadout(gobR, null, null, null, null);
            M.attach(skelR, M.newRecord("test_fly_light", { SkipTraits = true }));
            c.eq(M.bodyMass(skelR),12,"collision body skelR");
            c.eq(F.getRiderSelfWeight(skelR), 3, "pure skeleton rider self-weight == 3");
            c.eq(M.bodyMass(gobR),12,"collision body gobR");
            c.eq(F.getRiderSelfWeight(gobR), 3, "goblin rider self-weight == 3");
            c.eq(F.getHoverFatigue(skelR, null, null, false, false), 6, "0-load skeleton on Size-3 bat HoverFatigue == 3 + 3 == 6");
            c.eq(F.calcFullFallDamage(skelR), 36, "0-load skeleton on Size-3 bat Full fall == 24 + 6*2 == 36");
            // Use a real player actor (player.getImagePath accepts _ignoreLayers) to verify U.buildRiderInfoFromBro + computeRidePreview + recordTooltip!
            local uiRaceBro = T.spawnUnit("scripts/entity/tactical/player", ::Const.Faction.Player, ox + 4, oy + 1, false);
            T.equipLoadout(uiRaceBro, null, null, null, null);
            uiRaceBro.getFlags().add("skeleton");
            local skelPrev = U.computeRidePreview(U.buildRiderInfoFromBro(uiRaceBro), M.newRecord("test_fly_light", { SkipTraits = true }), null, true);
            c.eq(skelPrev.hoverFatigue, 6, "Camp computeRidePreview reflects skeleton riderSelfWeight == 3 -> hoverFatigue 6");
            c.eq(tooltipHasText(M.recordTooltip(M.newRecord("test_fly_light", { SkipTraits = true }), uiRaceBro), "给他骑：滞空费 " + ::MSU.Text.colorNegative("6")), true, "selected skeleton recordTooltip shows 滞空费 6");
            uiRaceBro.getFlags().remove("skeleton");
            uiRaceBro.getFlags().add("orc");
            local orcPrev = U.computeRidePreview(U.buildRiderInfoFromBro(uiRaceBro), M.newRecord("test_fly_medium", { SkipTraits = true }), null, true);
            c.eq(orcPrev.hoverFatigue, 12, "Camp computeRidePreview reflects orc riderSelfWeight == 5 -> hoverFatigue 12");
            c.eq(tooltipHasText(M.recordTooltip(M.newRecord("test_fly_medium", { SkipTraits = true }), uiRaceBro), "给他骑：滞空费 " + ::MSU.Text.colorNegative("12")), true, "selected orc recordTooltip shows 滞空费 12");
            T.despawnUnit(uiRaceBro);
            M.detach(skelR);
            T.despawnUnit(skelR);
            T.despawnUnit(gobR);

            local zomR = T.spawnUnit("scripts/entity/tactical/enemies/zombie", ::Const.Faction.Player, ox + 5, oy, false);
            local vampR = T.spawnUnit("scripts/entity/tactical/enemies/vampire", ::Const.Faction.Player, ox + 6, oy, false);
            T.equipLoadout(zomR, null, null, null, null);
            T.equipLoadout(vampR, null, null, null, null);
            c.eq(M.bodyMass(zeroRider),20,"collision body zeroRider");
            c.eq(F.getRiderSelfWeight(zeroRider), 4, "human rider self-weight == 4");
            c.eq(F.getRiderSelfWeight(zomR), 4, "regular flesh zombie rider self-weight == 4");
            c.eq(M.bodyMass(vampR),20,"collision body vampR");
            c.eq(F.getRiderSelfWeight(vampR), 4, "vampire rider self-weight == 4");
            zomR.getFlags().set("PaleUnit", "bloated_zombie");
            c.eq(M.bodyMass(zomR),50,"bloated body");
            c.eq(F.getRiderSelfWeight(zomR), 5, "heavy bloated_zombie rider self-weight == 5");
            zomR.getFlags().set("PaleUnit", "corpse_colossus");
            M.attach(zomR, M.newRecord("test_fly_medium", { SkipTraits = true }));
            c.eq(M.bodyMass(zomR),60,"colossus body");
            c.eq(F.getRiderSelfWeight(zomR), 6, "colossal corpse_colossus rider self-weight == 6");
            c.eq(F.getHoverFatigue(zomR, null, null, false, false), 13, "0-load corpse_colossus on Size-7 pegasus HoverFatigue == 7 + 6 == 13");
            c.eq(F.calcFullFallDamage(zomR), 50, "0-load corpse_colossus on Size-7 pegasus Full fall == 24 + 13*2 == 50");
            zomR.getFlags().set("PaleUnit","lich_king");
            c.eq(M.bodyMass(zomR),35,"promoted king");
            zomR.getFlags().set("PaleUnit","dread_corpse_lord");
            c.eq(M.bodyMass(zomR),50,"dread corpse lord");
            M.detach(zomR);
            T.despawnUnit(zomR);
            T.despawnUnit(vampR);

            local orcR = T.spawnUnit("scripts/entity/tactical/enemies/orc_young", ::Const.Faction.Player, ox + 5, oy, false);
            T.equipLoadout(orcR, null, null, null, null);
            M.attach(orcR, M.newRecord("test_fly_medium", { SkipTraits = true }));
            c.eq(M.bodyMass(orcR),35,"collision body orcR");
            c.eq(F.getRiderSelfWeight(orcR), 5, "orc rider self-weight == 5");
            c.eq(F.getHoverFatigue(orcR, null, null, false, false), 12, "0-load orc on Size-7 pegasus HoverFatigue == 7 + 5 == 12");
            c.eq(F.calcFullFallDamage(orcR), 48, "0-load orc on Size-7 pegasus Full fall == 24 + 12*2 == 48");
            M.detach(orcR);
            T.despawnUnit(orcR);

            // Swap heavy armor + bag item + pet (+10) in combat -> HoverFatigue updates immediately!
            T.equipLoadout(zeroRider, "scripts/items/weapons/arming_sword", null, "scripts/items/armor/linen_tunic", null);
            T.setExactArmorWeight(zeroRider, 20);
            local h20 = F.getHoverFatigue(zeroRider, null, null, false, false);
            local bagHammer = ::new("scripts/items/weapons/two_handed_hammer");
            bagHammer.m.StaminaModifier = -40;
            zeroRider.getItems().addToBag(bagHammer);
            local hBag = F.getHoverFatigue(zeroRider, null, null, false, false);
            c.ok(hBag > h20, "bag item immediately increases tactical HoverFatigue (" + h20 + " -> " + hBag + ")");
            local petAcc = ::new("scripts/items/accessory/wardog_item");
            petAcc.m.StaminaModifier = -10;
            zeroRider.getItems().equip(petAcc);
            zeroRider.getSkills().update();
            local hPet = F.getHoverFatigue(zeroRider, null, null, false, false);
            c.ok(hPet > hBag, "accessory pet (+10) immediately increases tactical HoverFatigue (" + hBag + " -> " + hPet + ")");

            // 2. FlightFatTierGrowth = [0, 0, 26, 61, 91] & sanctum_gryphon +10 MountFatBonus formula verification (§2.4: 163 vs 153 at load 92!).
            c.eq(F.FlightFatTierGrowth[2], 26, "FlightFatTierGrowth T2 == 26");
            c.eq(F.FlightFatTierGrowth[3], 61, "FlightFatTierGrowth T3 == 61");
            c.eq(F.FlightFatTierGrowth[4], 91, "FlightFatTierGrowth T4 == 91");
            local fatHeavy92 = M.calcMountFatigueMax("test_fly_heavy", "", 92, false);   // 108 + 91 - floor(92*0.5) = 199 - 46 = 153
            local fatSanctum92 = M.calcMountFatigueMax("sanctum_gryphon", "", 92, false); // 108 + 91 + 10 - 46 = 163
            c.eq(fatHeavy92, 153, "T4 living gryphon at load 92 has MountFatMax == 153");
            c.eq(fatSanctum92, 163, "sanctum_gryphon (+10 MountFatBonus) at load 92 has MountFatMax == 163");

            // 3. Solo flyer stationary 20 consecutive turns aloft NEVER forced-lands; undead solo flyer FatigueEffectMult == 1.0!
            local origGetRound = ::Time.getRound;
            local simRound = 10;
            ::Time.getRound = @() simRound;
            for (local t = 1; t <= 20; ++t)
            {
                simRound = 10 + t;
                soloSmall.onTurnStart();
                soloSmall.onTurnEnd();
            }
            c.eq(F.isAirborne(soloSmall), true, "solo flyer hovering stationary for 20 turns never forced-lands");

            local skelFlyer = T.spawnUnit("scripts/entity/tactical/enemies/skeleton_light", ::Const.Faction.Enemy, ox + 4, oy, false);
            F.setupSoloFlyer(skelFlyer, { SoloKey = "bp_ash_vulture", SizeClass = 5, SelfWeight = 0, FamilyID = "vulture" });
            F.enterAirborne(skelFlyer, { Instant = true, IsTakeOff = false, CooldownTurns = 0, Reason = "battle_start" });
            skelFlyer.getSkills().update();
            c.approx(skelFlyer.getCurrentProperties().FatigueEffectMult, 1.0, 0.001, "undead solo flyer has FatigueEffectMult == 1.0 aloft");

            // 4. Wait (onTurnStart + onTurnResumed) never double-charges HoverFatigue in the same round!
            simRound = 40;
            M.getState(zeroRider).MountFat = 0;
            zeroRider.onTurnStart();
            local fatAfterFirstStart = M.getState(zeroRider).MountFat;
            c.ok(fatAfterFirstStart > 0, "first onTurnStart charges HoverFatigue");
            zeroRider.onTurnStart();
            zeroRider.onTurnResumed();
            c.eq(M.getState(zeroRider).MountFat, fatAfterFirstStart, "second onTurnStart / onTurnResumed in same round does NOT double-charge upkeep");
            ::Time.getRound = origGetRound;

            // 5. All 4 Recover places in Airborne vs Grounded (§7.7.3 ⑩ & §2.4)!
            local recRider = spawnMountedFlyer("test_fly_medium", "test_wing_barding_medium", ::Const.Faction.Player, ox + 1, oy + 2, true);
            recRider.setActionPoints(9);
            recRider.setFatigue(40);
            M.getState(recRider).MountFat = 50;

            // Place 1: recover_skill tooltip & execution aloft (halves rider fatigue ONLY, 0 mount fatigue recovery; solo flyer blocked).
            local recSk = recRider.getSkills().getSkillByID("actives.recover");
            c.ok(recSk != null, "rider has actives.recover");
            local tipRecAir = querySkillTooltip(recRider, "actives.recover");
            c.ok(tooltipHasText(tipRecAir, "在空中只减自己的疲劳"), "Recover Place #1 (recover_skill tooltip) shows airborne rider-only note");
            // Place 2: pale_mounted_racial tooltip aloft.
            local tipRacialAir = querySkillTooltip(recRider, M.RacialID);
            c.ok(tooltipHasText(tipRacialAir, "坐骑在空中不恢复疲劳"), "Recover Place #2 (pale_mounted_racial tooltip) shows airborne no-recovery note");
            // Place 3 & 4: M.previewMountFatigue & Flight Bar snapshot preview for actives.recover aloft.
            c.eq(M.previewMountFatigue(recRider, { SkillID = "actives.recover", ActionPoints = 9, Fatigue = 0 }), 50, "Recover Place #3 (previewMountFatigue) keeps MountFat at 50 aloft");
            local barPreviewAir = U.Flight.buildFlightBarSnapshot(recRider, M.previewMountFatigue(recRider, { SkillID = "actives.recover" }));
            c.ok(barPreviewAir != null && barPreviewAir.stance == "airborne", "Recover Place #4 (Flight Bar preview) stays aligned with unhalved MountFat");

            c.eq(recSk.use(recRider.getTile()), true, "airborne rider uses Recover");
            c.ok(recRider.getFatigue() <= 20, "airborne Recover halves rider fatigue");
            c.eq(M.getState(recRider).MountFat, 50, "airborne Recover recovers 0 mount fatigue");

            // Same-turn comparison once grounded: all 4 places revert to halving mount fatigue!
            F.landActor(recRider, "reset", null, 0);
            recRider.setActionPoints(9);
            recRider.setFatigue(40);
            M.getState(recRider).MountFat = 50;
            c.ok(M.previewMountFatigue(recRider, { SkillID = "actives.recover", ActionPoints = 9, Fatigue = 0 }) < 50, "grounded previewMountFatigue previews halved MountFat");
            c.eq(recSk.use(recRider.getTile()), true, "grounded rider uses Recover");
            c.eq(M.getState(recRider).MountFat, 25, "grounded Recover halves mount fatigue (50 -> 25)");

            // Solo flyer cannot use Recover aloft.
            if (!soloSmall.getSkills().hasSkill("actives.recover"))
                soloSmall.getSkills().add(::new("scripts/skills/actives/recover_skill"));
            soloSmall.setActionPoints(9);
            c.eq(soloSmall.getSkills().getSkillByID("actives.recover").isUsable(), false, "solo flyer cannot use Recover aloft");
            c.ok(tooltipHasText(querySkillTooltip(soloSmall, "actives.recover"), "在空中不能用"), "solo flyer Recover tooltip shows 在空中不能用");

            // 6. Flight Bar hover turns == #102 Camp openHoverTurns at Round-1 0 fat AND == actual forced-landing turn across Light / Medium / Heavy!
            local configs = [
                { Key = "Light", Mount = "test_fly_light", Armor = "test_wing_barding_light" },
                { Key = "Medium", Mount = "test_fly_medium", Armor = "test_wing_barding_medium" },
                { Key = "Heavy", Mount = "test_fly_heavy", Armor = "test_wing_barding_heavy" }
            ];
            local simR = 100;
            ::Time.getRound = @() simR;
            foreach (idx, cfg in configs)
            {
                local testR = spawnMountedFlyer(cfg.Mount, cfg.Armor, ::Const.Faction.Player, ox + 2 + idx, oy + 3, true);
                M.getState(testR).MountFat = 0;
                local hoverCost = F.getHoverFatigue(testR, null, null, false, false);
                local barTurns = F.getHoverTurnsLeft(testR);
                c.eq(hoverCost, G11.CampHoverCost[cfg.Key], cfg.Key + " Round-1 HoverFatigue matches #102 Camp preview");
                c.eq(barTurns, G11.CampHoverTurns[cfg.Key], cfg.Key + " Round-1 Flight Bar hover turns match #102 Camp openHoverTurns");

                local hpBefore = testR.getHitpoints();
                local durBefore = M.getState(testR).Record.Dur;
                local survivedFullTurns = 0;
                for (local step = 1; step <= barTurns + 2; ++step)
                {
                    ++simR;
                    testR.setActionPoints(9);
                    testR.onTurnStart();
                    if (F.isAirborne(testR))
                        ++survivedFullTurns;
                    else
                        break;
                }
                c.eq(survivedFullTurns, barTurns, cfg.Key + " actual paid hover turns before forced landing == Flight Bar prediction (" + barTurns + ")");
                c.eq(F.isAirborne(testR), false, cfg.Key + " forced-landed cleanly upon mount exhaustion");
                c.eq(testR.getHitpoints(), hpBefore, cfg.Key + " forced landing is non-lethal (0 rider HP loss)");
                c.eq(M.getState(testR).Record.Dur, durBefore, cfg.Key + " forced landing deals 0 mount durability loss");
                c.eq(testR.getSkills().hasSkill(F.ForcedLandingID), true, cfg.Key + " applies pale_forced_landing debuff");
                c.eq(testR.getActionPoints(), 7, cfg.Key + " forced-landing turn deducts -2 AP immediately (9 -> 7)");
                testR.onTurnEnd();
                ++simR;
                testR.getSkills().update();
                c.eq(testR.getCurrentProperties().ActionPoints, 7, cfg.Key + " next turn still has -2 AP max (9 -> 7)");
                testR.onTurnEnd();
                c.eq(testR.getSkills().hasSkill(F.ForcedLandingID), false, cfg.Key + " pale_forced_landing expires after 2nd turn");
                T.despawnUnit(testR);
            }
            ::Time.getRound = origGetRound;

            T.despawnUnit(recRider);
            T.despawnUnit(skelFlyer);
            T.despawnUnit(soloSmall);
            T.despawnUnit(zeroRider);
        });
        _next();
    }

    // -------------------------------------------------------------------------
    // #105: §2.2 Full Layering Matrix, Scatter, Tile-Level ZoC (§2.9.5 ①), Surrounded, Bogged, Startle & Lone Wolf
    // -------------------------------------------------------------------------
    local function test_105_layering_zoc_aoe_and_perks( _arena, _next )
    {
        T.caseRun(105, "test_105_layering_zoc_aoe_and_perks", function(c)
        {
            local ox = _arena.X + 2, oy = _arena.Y + 2;
            local grdMelee = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Player, ox, oy, false);
            T.equipLoadout(grdMelee, "scripts/items/weapons/battle_whip", null, "scripts/items/armor/linen_tunic", null);
            grdMelee.setActionPoints(9);

            local airFoe = spawnMountedFlyer("test_fly_medium", null, ::Const.Faction.Enemy, ox + 1, oy, true);
            local grdFoe = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Enemy, ox, oy + 1, false);
            T.equipLoadout(grdFoe, "scripts/items/weapons/arming_sword", null, "scripts/items/armor/linen_tunic", null);
            grdFoe.getBaseProperties().Hitpoints = 400;
            grdFoe.getSkills().update();
            grdFoe.setHitpoints(400);
            T.ensureVisible(grdMelee, airFoe.getTile());
            T.ensureVisible(grdMelee, grdFoe.getTile());

            // 1. Ground whip / melee / greatsword AoE swing CANNOT target or splash airborne enemy.
            foreach (sk in grdMelee.getSkills().getAllSkillsOfType(::Const.SkillType.Active))
            {
                if (sk.isAttack() && !sk.isRanged())
                    c.eq(sk.onVerifyTarget(grdMelee.getTile(), airFoe.getTile()), false, "ground melee/whip " + sk.getID() + " blocked vs airborne");
            }
            T.equipLoadout(grdMelee, "scripts/items/weapons/greatsword", null, "scripts/items/armor/linen_tunic", null);
            local swingSk = grdMelee.getSkills().getSkillByID("actives.swing");
            if (swingSk != null)
            {
                local airHPPre = airFoe.getHitpoints();
                swingSk.useForFree(grdFoe.getTile());
                c.eq(airFoe.getHitpoints(), airHPPre, "ground greatsword AoE swing does NOT splash adjacent airborne unit");
            }

            // 2. Air-to-Air melee ignores Level = 3 ground difference AND cancels ground elevation hitchance bonus/malus!
            local airAlly = spawnMountedFlyer("test_fly_medium", null, ::Const.Faction.Player, ox + 2, oy, true);
            airAlly.setActionPoints(9);
            local slashAir = airAlly.getSkills().getSkillByID("actives.slash");
            local hitEqualLvl = slashAir.getHitchance(airFoe);
            airFoe.getTile().Level = 3;
            airAlly.getTile().Level = 0;
            c.eq(slashAir.onVerifyTarget(airAlly.getTile(), airFoe.getTile()), true, "air-to-air melee verifies across Level 0 vs Level 3");
            c.eq(slashAir.getHitchance(airFoe), hitEqualLvl, "air-to-air melee hitchance ignores ground Level 3 elevation difference");
            c.eq(slashAir.onVerifyTarget(airAlly.getTile(), grdFoe.getTile()), false, "airborne melee blocked vs ground enemy");
            airFoe.getTile().Level = 0;

            // 3. Handgonne cone layer filtering, Daze Bomb cross-layer without fall, Acid Flask single-tile air hit without ground splash,
            //    and Corpse Explosion / Fire Bomb / Mortar skipping airborne actors!
            local gunner = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Player, ox + 4, oy, false);
            T.equipLoadout(gunner, "scripts/items/weapons/oriental/handgonne", null, "scripts/items/armor/linen_tunic", null);
            gunner.getBaseProperties().RangedSkill = 999;
            gunner.getSkills().update();
            local hgSk = gunner.getSkills().getSkillByID("actives.fire_handgonne");
            if (hgSk != null)
            {
                // Place ground foe & airborne foe adjacent inside cone; aim at ground foe -> airborne foe untouched!
                T.placeAt(grdFoe, ox + 3, oy);
                T.placeAt(airFoe, ox + 3, oy + 1);
                local airHP0 = airFoe.getHitpoints();
                hgSk.useForFree(grdFoe.getTile());
                c.eq(airFoe.getHitpoints(), airHP0, "handgonne aimed at ground layer skips airborne unit in cone");
            }

            // Flashpot (throw_daze_bomb): dazes airborne without forcing landing!
            T.equipLoadout(gunner, "scripts/items/weapons/oriental/firelance", "scripts/items/tools/daze_bomb_item", "scripts/items/armor/linen_tunic", null);
            local dazeSk = gunner.getSkills().getSkillByID("actives.throw_daze_bomb");
            if (dazeSk != null)
            {
                c.eq(dazeSk.onVerifyTarget(gunner.getTile(), airFoe.getTile()), true, "throw_daze_bomb targets airborne unit");
                dazeSk.useForFree(airFoe.getTile());
                c.eq(F.isAirborne(airFoe), true, "throw_daze_bomb does NOT knock airborne unit to ground");
            }

            // Acid flask: hits airborne directly without splashing adjacent ground unit!
            T.equipLoadout(gunner, "scripts/items/weapons/arming_sword", "scripts/items/tools/acid_flask_item", "scripts/items/armor/linen_tunic", null);
            local acidSk = gunner.getSkills().getSkillByID("actives.throw_acid_flask");
            if (acidSk != null)
            {
                T.placeAt(grdFoe, airFoe.getTile().SquareCoords.X, airFoe.getTile().SquareCoords.Y - 1);
                c.eq(acidSk.onVerifyTarget(gunner.getTile(), airFoe.getTile()), true, "throw_acid_flask targets airborne unit");
                acidSk.useForFree(airFoe.getTile());
                c.eq(grdFoe.getSkills().hasSkill("effects.acid"), false, "acid flask thrown at airborne target does NOT splash adjacent ground neighbor");
            }

            // Ground-only fire bomb & Corpse Explosion: blocked / zero damage & zero stagger on overhead airborne unit!
            T.equipLoadout(gunner, "scripts/items/weapons/arming_sword", "scripts/items/tools/fire_bomb_item", "scripts/items/armor/linen_tunic", null);
            local fireBombSk = gunner.getSkills().getSkillByID("actives.throw_fire_bomb");
            if (fireBombSk != null)
                c.eq(fireBombSk.onVerifyTarget(gunner.getTile(), airFoe.getTile()), false, "ground-only throw_fire_bomb cannot target airborne occupied tile");

            if (scriptExists("scripts/skills/actives/bgp_corpse_explosion_skill"))
            {
                local ceSk = ::new("scripts/skills/actives/bgp_corpse_explosion_skill");
                gunner.getSkills().add(ceSk);
                local corpseVictim = T.spawnUnit("scripts/entity/tactical/enemies/bandit_thug", ::Const.Faction.Enemy, ox + 5, oy + 1, false);
                local cTile = corpseVictim.getTile();
                corpseVictim.kill(null, null, ::Const.FatalityType.None, true);
                if (cTile.IsCorpseSpawned)
                {
                    T.placeAt(airFoe, cTile.SquareCoords.X, cTile.SquareCoords.Y);
                    airFoe.getSkills().removeByID("effects.staggered");
                    local airHPCE = airFoe.getHitpoints();
                    ceSk.onUse(gunner, cTile);
                    c.eq(airFoe.getHitpoints(), airHPCE, "Corpse Explosion deals 0 damage to airborne unit hovering above exploding corpse");
                    c.eq(airFoe.getSkills().hasSkill("effects.staggered"), false, "Corpse Explosion does NOT stagger airborne unit");
                }
            }

            // Unregistered cross-tile active skill defaults to same_layer and logs once!
            local unregDummy = ::new("scripts/skills/actives/rotation");
            unregDummy.m.ID = "actives.g11_unregistered_cross_skill";
            c.eq(F.classifySkill(unregDummy), "same_layer", "unregistered cross-tile skill defaults to same_layer");
            c.eq("actives.g11_unregistered_cross_skill" in F.LoggedUnregisteredSkills, true, "unregistered cross-tile skill recorded in LoggedUnregisteredSkills once");

            // Knockback aloft: air-to-air knockback deals 0 cliff fall damage across 3-level drop; bandages/footwork/spearwall blocked aloft.
            airAlly.getSkills().add(::new("scripts/skills/perks/perk_footwork"));
            T.equipLoadout(airAlly, "scripts/items/weapons/fighting_spear", "scripts/items/shields/wooden_shield", "scripts/items/armor/linen_tunic", null);
            c.eq(airAlly.getSkills().getSkillByID("actives.spearwall").isUsable(), false, "spearwall disabled while airborne");
            c.eq(airAlly.getSkills().getSkillByID("actives.footwork").isUsable(), false, "footwork disabled while airborne");
            local cliffHit = clone ::Const.Tactical.HitInfo;
            cliffHit.DamageRegular = 20;
            cliffHit.DamageDirect = 1.0;
            cliffHit.BodyPart = ::Const.BodyPart.Body;
            local airAllyHPPre = airAlly.getHitpoints();
            airAlly.onDamageReceived(null, null, cliffHit);
            c.eq(airAlly.getHitpoints(), airAllyHPPre, "airborne unit takes 0 terrain elevation-drop damage (null attacker/skill)");

            // 4. Bidirectional getBlockedTiles & same-layer divertAttack scatter!
            T.placeAt(gunner, ox, oy + 3);
            T.placeAt(airFoe, ox + 1, oy + 3);
            T.placeAt(grdFoe, ox + 2, oy + 3);
            local blkToAir = ::Const.Tactical.Common.getBlockedTiles(gunner.getTile(), airFoe.getTile(), gunner.getFaction(), false);
            c.eq(blkToAir.len(), 0, "shooting an airborne target has 0 blocked tiles");
            local blkThroughAir = ::Const.Tactical.Common.getBlockedTiles(gunner.getTile(), grdFoe.getTile(), gunner.getFaction(), false);
            local airInBlocked = false;
            foreach (bt in blkThroughAir)
                if (bt.ID == airFoe.getTile().ID) airInBlocked = true;
            c.eq(airInBlocked, false, "overhead airborne unit never blocks ground-to-ground line of fire");

            // Same-layer divertAttack: missed shot aimed at airborne target does NOT hit adjacent grounded neighbor!
            T.equipLoadout(gunner, "scripts/items/weapons/hunting_bow", "scripts/items/ammo/quiver_of_arrows", "scripts/items/armor/linen_tunic", null);
            local qs = gunner.getSkills().getSkillByID("actives.quick_shot");
            local grdHPScatter = grdFoe.getHitpoints();
            local prevInDiv = F.InDivertAttack, prevDivAir = F.DivertTargetAirborne;
            F.InDivertAttack = true;
            F.DivertTargetAirborne = true;
            c.eq(qs.attackEntity(gunner, grdFoe, false), false, "missed shot at airborne target scattering onto grounded neighbor misses completely");
            F.InDivertAttack = prevInDiv;
            F.DivertTargetAirborne = prevDivAir;
            c.eq(grdFoe.getHitpoints(), grdHPScatter, "grounded neighbor takes 0 scatter damage from anti-air miss");

            // 5. Tile-level ZoC (§2.9.5 ①), SurroundedCount, Bogged, Camel Startle & Lone Wolf (§2.9.2)!
            local airArcher = spawnMountedFlyer("test_fly_medium", null, ::Const.Faction.Player, ox + 6, oy + 1, true);
            T.equipLoadout(airArcher, "scripts/items/weapons/hunting_bow", "scripts/items/ammo/quiver_of_arrows", "scripts/items/armor/linen_tunic", null);
            T.setExactArmorWeight(airArcher, 10);
            airArcher.setActionPoints(9);
            T.placeAt(grdFoe, ox + 7, oy + 1); // Ground melee enemy directly adjacent to airborne archer!
            T.equipLoadout(grdFoe, "scripts/items/weapons/arming_sword", null, "scripts/items/armor/linen_tunic", null);

            c.eq(airArcher.getTile().hasZoneOfControlOtherThan(airArcher.getAlliedFactions()), false, "ground melee enemy exerts 0 ZoC on adjacent airborne archer");
            c.eq(airArcher.getSkills().getSkillByID("actives.quick_shot").isUsable(), true, "airborne archer can fire bow despite adjacent ground melee enemy");
            c.eq(airArcher.getSurroundedCount(), 0, "ground melee enemies contribute 0 to airborne getSurroundedCount");
            c.eq(M.countAdjacentEnemies(airArcher), 0, "ground melee enemies contribute 0 to airborne M.countAdjacentEnemies (no bogging)");

            // Conversely, airborne archer/melee exerts 0 ground ZoC on adjacent ground archer!
            T.equipLoadout(airAlly, "scripts/items/weapons/arming_sword", null, "scripts/items/armor/linen_tunic", null);
            T.placeAt(airAlly, ox, oy + 4);
            T.placeAt(gunner, ox + 1, oy + 4);
            gunner.setActionPoints(9);
            c.eq(gunner.getTile().hasZoneOfControlOtherThan(gunner.getAlliedFactions()), false, "airborne melee unit exerts 0 ZoC on adjacent ground archer");
            c.eq(gunner.getSkills().getSkillByID("actives.quick_shot").isUsable(), true, "ground archer can shoot bow beneath adjacent enemy airborne melee unit");

            // Now place hostile AIRBORNE melee enemy adjacent to airborne archer -> ZoC DOES block bow!
            T.equipLoadout(airFoe, "scripts/items/weapons/arming_sword", null, "scripts/items/armor/linen_tunic", null);
            T.placeAt(airFoe, ox + 6, oy + 2);
            c.eq(airArcher.getTile().hasZoneOfControlOtherThan(airArcher.getAlliedFactions()), true, "hostile airborne melee enemy DOES exert ZoC on adjacent airborne archer");
            c.eq(airArcher.getSkills().getSkillByID("actives.quick_shot").isUsable(), false, "hostile airborne melee enemy blocks airborne archer bow shot");

            // Camel StartlesHorses: airborne pegasus ignores camel below; landing within 2 tiles activates startle!
            if ("war_camel" in M.Mounts)
            {
                local camelFoe = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Enemy, ox + 5, oy + 1, false);
                M.attach(camelFoe, M.newRecord("war_camel", { SkipTraits = true }));
                c.eq(M.isStartled(airArcher), false, "airborne pegasus rider is immune to camel StartlesHorses");
                F.landActor(airArcher, "reset", null, 0);
                c.eq(M.isStartled(airArcher), true, "landed pegasus rider within 2 tiles of camel IS startled");
                F.enterAirborne(airArcher, { Instant = true, IsTakeOff = false, CooldownTurns = 0, Reason = "test" });
                T.despawnUnit(camelFoe);
            }

            // §2.9.2 Same-layer Lone Wolf: adjacent ground ally does NOT disable airborne Lone Wolf; adjacent airborne ally DOES!
            T.despawnUnit(airFoe);
            T.placeAt(airArcher, ox + 7, oy + 4); // far from airAlly@(ox,oy+4), put ground ally adjacent at (ox+6,oy+4)
            T.placeAt(gunner, ox + 6, oy + 4);
            local baseMS = airArcher.getCurrentProperties().getMeleeSkill();
            airArcher.getSkills().add(::new("scripts/skills/perks/perk_lone_wolf"));
            airArcher.getSkills().add(::new("scripts/skills/effects/lone_wolf_effect"));
            airArcher.getSkills().update();
            local lwWithGrdAlly = airArcher.getCurrentProperties().getMeleeSkill();
            c.ok(lwWithGrdAlly > baseMS, "airborne Lone Wolf stays ACTIVE despite adjacent ground ally within 1 tile");
            T.placeAt(airAlly, ox + 7, oy + 3); // adjacent airborne ally!
            airArcher.getSkills().update();
            c.eq(airArcher.getCurrentProperties().getMeleeSkill(), baseMS, "adjacent airborne ally disables airborne Lone Wolf");

            T.despawnUnit(airArcher);
            T.despawnUnit(gunner);
            T.despawnUnit(airAlly);
            T.despawnUnit(grdFoe);
            T.despawnUnit(grdMelee);
        });
        _next();
    }

    // -------------------------------------------------------------------------
    // #106: §2.6 All 6 Crash-Fall Rows, Anti-Double-Dismount, Head-Stun Aloft Whitelist & Alp Sleep Half-Fall
    // -------------------------------------------------------------------------
    local setExactHP = function( _u, _hp )
    {
        _u.getBaseProperties().Hitpoints = _hp;
        _u.getSkills().update();
        _u.setHitpoints(_hp);
    };

    local function test_106_crash_falls_6_scenarios_and_stun_sleep( _arena, _next )
    {
        T.caseRun(106, "test_106_crash_falls_6_scenarios_and_stun_sleep", function(c)
        {
            local ox = _arena.X + 2, oy = _arena.Y + 2;

            // 1. Unified Full fall formula check: Full = 24 + W * 2 (Half = 12 + W), where W is base hover weight:
            //    - Flying Rider: W = MountSizeValue(7) + 4 + floor((Load(40) + Saddle(12)) * 0.15) = 11 + 7 = 18 -> Full = 24 + 36 = 60!
            //    - Gargoyle stone solo: W = Size(5) + SelfWeight(14) = 19 -> Full = 24 + 38 = 62!
            local plateRider = spawnMountedFlyer("test_fly_medium", "test_wing_barding_heavy", ::Const.Faction.Player, ox, oy, true);
            T.equipLoadout(plateRider, null, null, "scripts/items/armor/coat_of_plates", "scripts/items/helmets/full_helm");
            T.setExactArmorWeight(plateRider, 40); // LoadWeight = 40, SaddleWeight = 12 -> W = 18 -> Full = 60
            setExactHP(plateRider, 100);
            if ("getBaseHoverWeight" in F)
                c.eq(F.getBaseHoverWeight(plateRider), 18, "rider base hover weight W == 7 + 4 + floor((40+12)*0.15) == 18");
            c.eq(F.calcFullFallDamage(plateRider), 60, "rider Full fall damage == 24 + 18*2 == 60");

            local stoneSolo = spawnSoloPlaceholder("pale_test_flyer_medium", ::Const.Faction.Enemy, ox + 2, oy, { SoloKey = "bp_gargoyle", SizeClass = 5, SelfWeight = 14 });
            c.eq(M.bodyMass(stoneSolo),72,"gargoyle 30 + 3 * 14");
            c.eq(F.getRamMult("pale_test_flyer_small","dive"),1.0,"small flyer dive");
            local stoneHit = F.calcBeastRamDamage(stoneSolo,4,4,"dive",false,0,null,100);
            c.eq(stoneHit.Total,68,"gargoyle floor((16+10+16+15)*1.20)");
            if ("getBaseHoverWeight" in F)
                c.eq(F.getBaseHoverWeight(stoneSolo), 19, "stone solo flyer base hover weight W == 5 + 14 == 19");
            c.eq(F.calcFullFallDamage(stoneSolo), 62, "stone solo flyer (Size 5 + SelfWeight 14) Full fall == 24 + 19*2 == 62");
            T.despawnUnit(stoneSolo);

            // 2. Scenario 1 (Mount destroyed aloft): Rider takes 100% Full (60) direct HP damage bypassing 300+ Coat of Plates!
            local bodyArmorBefore = plateRider.getArmor(::Const.BodyPart.Body);
            M.dismount(plateRider, "destroyed");
            c.eq(F.isAirborne(plateRider), false, "mount destruction aloft forces rider grounded");
            c.eq(plateRider.getHitpoints(), 40, "mount destroyed aloft deals 100% Full (60) direct HP to rider (100 -> 40)");
            c.eq(plateRider.getArmor(::Const.BodyPart.Body), bodyArmorBefore, "fall damage completely bypasses rider body armor");
            T.despawnUnit(plateRider);

            // 3. Scenario 2 (Net/Web pull-down): 50%/50% split (12 + W = 30 rider HP / 30 mount Dur) bypassing rider armor & 115 wing barding!
            local netVictim = spawnMountedFlyer("test_fly_medium", "test_wing_barding_heavy", ::Const.Faction.Player, ox, oy, true, 80);
            T.equipLoadout(netVictim, null, null, "scripts/items/armor/coat_of_plates", null);
            T.setExactArmorWeight(netVictim, 40); // W = 18 -> Full = 60 -> 30 / 30
            setExactHP(netVictim, 100);
            local bardingBefore = M.getState(netVictim).Record.ArmorVal;
            local resNet = F.crashLand(netVictim, "net", null);
            c.eq(resNet.RiderLoss, 30, "net crash deals 12 + W (30) to rider HP");
            c.eq(resNet.MountLoss, 30, "net crash deals 12 + W (30) directly to mount durability");
            c.eq(M.getState(netVictim).Record.Dur, 50, "mount durability reduced 80 -> 50");
            c.eq(M.getState(netVictim).Record.ArmorVal, bardingBefore, "wing barding does NOT absorb crash-fall mount share");
            T.despawnUnit(netVictim);

            // 4. Anti-double-dismount guard: low-durability mount (Dur = 5, Saddle = 0 -> W = 17, Full = 58, Half = 29) destroyed by its net-fall share NEVER triggers a 2nd fall!
            local lowDurRider = spawnMountedFlyer("test_fly_medium", null, ::Const.Faction.Player, ox, oy, true, 5);
            T.equipLoadout(lowDurRider, null, null, "scripts/items/armor/coat_of_plates", null);
            T.setExactArmorWeight(lowDurRider, 40); // Saddle = 0 -> W = 7 + 4 + 6 = 17 -> Full = 58 -> rider share = 29 (NOT 29 + 58 = 87!)
            setExactHP(lowDurRider, 100);
            F.crashLand(lowDurRider, "net", null);
            c.eq(M.isMounted(lowDurRider), false, "Dur=5 mount destroyed by crash share dismounts rider");
            c.eq(lowDurRider.getHitpoints(), 71, "anti-double-dismount: rider takes 29 HP once (100 -> 71), NEVER a second 58 HP fall!");
            T.despawnUnit(lowDurRider);

            // 5. Scenario 3 vs 4: Head-hit stun aloft (pale_rider_stunned_aloft, 0 fall, whitelist skills + land usable!) vs Body-hit stun (50% Full = 25 -> 12/13)!
            local stunRider = spawnMountedFlyer("test_fly_raptor", null, ::Const.Faction.Player, ox + 1, oy + 1, true, 80);
            T.equipLoadout(stunRider, "scripts/items/weapons/arming_sword", null, "scripts/items/armor/linen_tunic", null);
            T.setExactArmorWeight(stunRider, 20); // Full = 40
            setExactHP(stunRider, 100);
            stunRider.setActionPoints(9);
            local dummyFoe = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Enemy, ox + 3, oy + 1, false);
            T.ensureVisible(stunRider, dummyFoe.getTile());

            F.LastHitBodyPart[stunRider.getID()] <- ::Const.BodyPart.Head;
            stunRider.getSkills().add(::new("scripts/skills/effects/stunned_effect"));
            if (stunRider.getID() in F.LastHitBodyPart)
                delete F.LastHitBodyPart[stunRider.getID()];

            c.eq(F.isAirborne(stunRider), true, "head-hit stun keeps flying rider airborne");
            c.eq(stunRider.getHitpoints(), 100, "head-hit stun deals 0 fall damage");
            c.eq(stunRider.getSkills().hasSkill(F.RiderStunnedAloftID), true, "head-hit stun swaps stunned_effect for pale_rider_stunned_aloft");
            c.eq(stunRider.getSkills().hasSkill("effects.stunned"), false, "vanilla stunned_effect removed while aloft");
            c.eq(stunRider.getActionPoints(), 9, "head-hit stun aloft preserves remaining AP for mount skills / landing");
            c.eq(stunRider.getSkills().getSkillByID("actives.slash").isUsable(), false, "rider weapon attack blocked during pale_rider_stunned_aloft");
            c.eq(stunRider.getSkills().getSkillByID(M.ChargeID).isUsable(), false, "rider charge blocked during pale_rider_stunned_aloft");
            c.eq(stunRider.getSkills().getSkillByID(F.FlyOverID).isUsable(), false, "fly_over movement blocked during pale_rider_stunned_aloft");
            c.eq(stunRider.isWaitActionSpent(), true, "Wait blocked during pale_rider_stunned_aloft");
            c.eq(stunRider.getActionPointCosts()[0], 99, "tile travel blocked (99 AP) during pale_rider_stunned_aloft");

            local eagleSk = stunRider.getSkills().getSkillByID(F.EagleMarkID);
            local landSk = stunRider.getSkills().getSkillByID(F.LandID);
            c.ok(eagleSk != null && eagleSk.isUsable(), "whitelisted mount skill pale_eagle_mark remains USABLE during rider head-stun");
            c.eq(eagleSk.use(dummyFoe.getTile()), true, "pale_eagle_mark casts successfully while rider is head-stunned aloft");
            c.ok(landSk != null && landSk.isUsable(), "pale_land remains USABLE during rider head-stun");
            c.eq(landSk.use(stunRider.getTile()), true, "pale_land succeeds during rider head-stun");
            c.eq(F.isAirborne(stunRider), false, "rider is grounded after landing from head-stun");
            c.eq(stunRider.getSkills().hasSkill("effects.stunned"), true, "landing converts pale_rider_stunned_aloft back to stunned_effect");
            c.eq(stunRider.getActionPoints(), 0, "landing while head-stunned zeroes remaining AP");
            T.despawnUnit(stunRider);

            // Body-hit stun aloft -> 50% Full crash fall (W = 7 + 4 + floor(20*0.15) = 14 -> Half = 12 + 14 = 26 -> 13 rider / 13 mount) + grounded + stunned!
            local bodyStunRider = spawnMountedFlyer("test_fly_medium", null, ::Const.Faction.Player, ox + 1, oy + 1, true, 80);
            T.equipLoadout(bodyStunRider, null, null, "scripts/items/armor/linen_tunic", null);
            T.setExactArmorWeight(bodyStunRider, 20); // LoadWeight = 20, Saddle = 0 -> W = 14 -> Half = 26 -> 13 / 13
            setExactHP(bodyStunRider, 100);
            F.LastHitBodyPart[bodyStunRider.getID()] <- ::Const.BodyPart.Body;
            bodyStunRider.getSkills().add(::new("scripts/skills/effects/stunned_effect"));
            if (bodyStunRider.getID() in F.LastHitBodyPart)
                delete F.LastHitBodyPart[bodyStunRider.getID()];
            c.eq(F.isAirborne(bodyStunRider), false, "body-hit stun crashes rider to ground");
            c.eq(bodyStunRider.getHitpoints(), 87, "body-hit stun deals floor(Half*0.5) == 13 to rider HP (100 -> 87)");
            c.eq(M.getState(bodyStunRider).Record.Dur, 67, "body-hit stun deals Half - 13 == 13 to mount durability (80 -> 67)");
            c.eq(bodyStunRider.getSkills().hasSkill("effects.stunned"), true, "body-hit stun keeps stunned_effect on ground");
            T.despawnUnit(bodyStunRider);

            // 6. Scenario 5 (Alp sleep aloft): 50% Full crash fall (W = 14 -> Half = 26 -> 13 / 13) AND does NOT wake from fall damage!
            local sleepRider = spawnMountedFlyer("test_fly_medium", null, ::Const.Faction.Player, ox + 1, oy + 1, true, 80);
            T.equipLoadout(sleepRider, null, null, "scripts/items/armor/linen_tunic", null);
            T.setExactArmorWeight(sleepRider, 20); // LoadWeight = 20, Saddle = 0 -> W = 14 -> Half = 26 -> 13 / 13
            setExactHP(sleepRider, 100);
            sleepRider.getSkills().add(::new("scripts/skills/effects/sleeping_effect"));
            c.eq(F.isAirborne(sleepRider), false, "Alp sleep forces airborne rider to crash-land");
            c.eq(sleepRider.getHitpoints(), 87, "Alp sleep crash deals floor(Half*0.5) == 13 to rider HP (100 -> 87)");
            c.eq(M.getState(sleepRider).Record.Dur, 67, "Alp sleep crash deals Half - 13 == 13 to mount durability (80 -> 67)");
            c.eq(sleepRider.getSkills().hasSkill("effects.sleeping"), true, "sleeping_effect is NOT woken by its own crash-fall damage!");

            T.despawnUnit(sleepRider);
            T.despawnUnit(dummyFoe);
        });
        _next();
    }

    // -------------------------------------------------------------------------
    // #107: Unified 4-Quadrant Charge, Ram-Only Mults, Dive Brace 1.60x / Spearwall 2.00x, Safe Repel, Spectral Dive & Wheel About
    // -------------------------------------------------------------------------
    local function test_107_unified_4quadrant_charge_spectral_and_wheel( _arena, _next )
    {
        local ox = _arena.X + 1, oy = _arena.Y + 2;
        local c = T.newChecker();

        // 1. Formula & Range checks across quadrants:
        //    - Grounded -> Airborne strictly 0 plans
        //    - Grounded flyer -> Grounded: range 3 (2 with heavy wing barding), dist [0,0,2,5], ram-only mult 0.50x..0.75x
        //    - Airborne -> Airborne: 1.00x ram mult, allowed on takeoff turn
        //    - Airborne -> Grounded Dive: blocked on takeoff turn, T4 heavy barding 4 -> 3, Wing Injury -1 (min 2), ram-only mult 1.00x..1.20x + pincer
        local line = T.findStraightLine(_arena, 5);
        c.ok(line != null, "found 5-step straight hex line in arena");
        if (line == null)
        {
            T.finishCase(107, "test_107_unified_4quadrant_charge_spectral_and_wheel", c);
            _next();
            return;
        }

        local flyer = spawnMountedFlyer("test_fly_heavy", null, ::Const.Faction.Player, line.Tiles[0].SquareCoords.X, line.Tiles[0].SquareCoords.Y, false);
        local airTarget = spawnMountedFlyer("test_fly_medium", null, ::Const.Faction.Enemy, line.Tiles[3].SquareCoords.X, line.Tiles[3].SquareCoords.Y, true);
        local grdTarget = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Enemy, line.Tiles[4].SquareCoords.X, line.Tiles[4].SquareCoords.Y, false);
        T.equipLoadout(grdTarget, "scripts/items/weapons/wooden_stick", null, "scripts/items/armor/linen_tunic", null);
        grdTarget.getBaseProperties().Hitpoints = 400;
        grdTarget.getSkills().update();
        grdTarget.setHitpoints(400);
        T.ensureVisible(flyer, airTarget.getTile());
        T.ensureVisible(flyer, grdTarget.getTile());

        // Q1: Grounded -> Airborne forbidden!
        c.eq(M.planCharge(flyer, airTarget.getTile()).len(), 0, "Quadrant 1 (Grounded -> Airborne) strictly forbidden");
        c.eq(F.getChargeTargetBlock(flyer, airTarget), "目标在空中，落地后冲不到", "Quadrant 1 target block string exact");

        // Q2: Grounded flyer -> Grounded: range 3 without heavy barding, 2 with heavy barding; passes beneath airborne midpoint!
        c.eq(M.chargeRange(M.getState(flyer), flyer), 3, "grounded flying mount range capped at 3");
        // airTarget is at Tiles[3] (airborne!), grdTarget moved to Tiles[4]? Wait: dist 0->4 is 4 (landing at 3 occupied by airTarget -> landing cannot be occupied; put airTarget at Tiles[1] midpoint and grdTarget at Tiles[3]!).
        T.placeAt(airTarget, line.Tiles[1].SquareCoords.X, line.Tiles[1].SquareCoords.Y);
        T.placeAt(grdTarget, line.Tiles[3].SquareCoords.X, line.Tiles[3].SquareCoords.Y);
        local gPlans = M.planCharge(flyer, grdTarget.getTile());
        c.ok(gPlans.len() >= 1 && gPlans[0].ChargeMode == "ground", "Quadrant 2 (Grounded -> Grounded) plans charge passing beneath airborne midpoint at Tiles[1]");
        // Equip heavy wing barding -> grounded range drops 3 -> 2!
        M.getState(flyer).Record.Armor = "test_wing_barding_heavy";
        M.getState(flyer).Record.ArmorVal = 115;
        c.eq(M.chargeRange(M.getState(flyer), flyer), 2, "heavy wing barding reduces grounded flyer charge range 3 -> 2");

        // Enter Airborne -> Heavy barding reduces air range 4 -> 3; Wing Injury reduces further 3 -> 2 (min 2)!
        F.enterAirborne(flyer, { Instant = true, IsTakeOff = false, CooldownTurns = 0, Reason = "test" });
        c.eq(M.chargeRange(M.getState(flyer), flyer), 3, "heavy wing barding reduces airborne charge range 4 -> 3");
        M.getState(flyer).Record.Dur = 20; // <= 35% of 130 -> Wing Injury!
        F.refreshWingInjury(flyer, true);
        c.eq(F.hasWingInjury(flyer), true, "Dur 20/130 triggers Wing Injury");
        c.eq(M.chargeRange(M.getState(flyer), flyer), 2, "heavy barding (-1) + Wing Injury (-1) clamps airborne range to min 2");
        M.getState(flyer).Record.Dur = 130;
        M.getState(flyer).Record.Armor = "";
        M.getState(flyer).Record.ArmorVal = 0;
        F.refreshWingInjury(flyer, true);
        c.eq(M.chargeRange(M.getState(flyer), flyer), 4, "healthy unarmored gryphon airborne charge range == 4");

        // Ram-only multipliers across all 6 families + Pincer 1.50x preservation + Dive Spearwall 2.00x / Brace 1.60x split!
        local ramIn = { Family = "gryphon", Tier = 4, Distance = 4, Range = 4, Weight = 20, SaddleWeight = 0, Heavy = true, Hooves = false, Initiative = 100, Turned = false, Startled = false, WheelBonus = false, Braced = false, PincerTier = 0, ChargeMode = "ground" };
        local rGround = M.ram(clone ramIn);
        ramIn.ChargeMode = "air";
        local rAir = M.ram(clone ramIn);
        ramIn.ChargeMode = "dive";
        local rDive = M.ram(clone ramIn);
        ramIn.PincerTier = 2;
        local rDivePincer2 = M.ram(clone ramIn);
        c.ok(rGround.BaseTotal < rAir.BaseTotal && rAir.BaseTotal < rDive.BaseTotal, "gryphon ram scales grounded (0.65x=" + rGround.BaseTotal + ") < air (1.00x=" + rAir.BaseTotal + ") < dive (1.20x=" + rDive.BaseTotal + ")");
        c.eq(rDivePincer2.Total, M.floor(rDive.BaseTotal * 1.50).tointeger(), "180° pincer (1.50x) multiplies cleanly on top of dive ram BaseTotal");

        local spNormBrace = M.split({ HP = 40, Wear = 0, RawHP = 40, RawWear = 0, Share = 45, Durability = 130, Saddle = 0, Direct = 1.0, Kind = "brace", LossMult = 1.0 });
        local spDiveBrace = M.split({ HP = 40, Wear = 0, RawHP = 40, RawWear = 0, Share = 45, Durability = 130, Saddle = 0, Direct = 1.0, Kind = "dive_brace", LossMult = 1.0 });
        local spDiveSpear = M.split({ HP = 40, Wear = 0, RawHP = 40, RawWear = 0, Share = 45, Durability = 130, Saddle = 0, Direct = 1.0, Kind = "dive_spearwall", LossMult = 1.0 });
        c.eq(spNormBrace.MountDamage, M.floor(18 * 1.35).tointeger(), "ground brace mount mult == 1.35x (24)");
        c.eq(spDiveBrace.MountDamage, M.floor(18 * 1.60).tointeger(), "dive landing brace mount mult == 1.60x (28)");
        c.eq(spDiveSpear.MountDamage, M.floor(18 * 2.00).tointeger(), "dive landing spearwall mount mult == 2.00x (36)");

        // Takeoff turn blocks Q4 Dive while allowing Q3 Air-to-Air! (Vacate Tiles[3] first before placing airTarget onto Tiles[3]!)
        F.getState(flyer).TakeOffRound = F.getRound();
        T.placeAt(grdTarget, line.Tiles[4].SquareCoords.X, line.Tiles[4].SquareCoords.Y);
        T.placeAt(airTarget, line.Tiles[3].SquareCoords.X, line.Tiles[3].SquareCoords.Y);
        c.eq(M.planCharge(flyer, grdTarget.getTile()).len(), 0, "takeoff turn blocks air-to-ground dive");
        c.ok(M.planCharge(flyer, airTarget.getTile()).len() >= 1, "takeoff turn STILL ALLOWS air-to-air charge!");
        F.getState(flyer).TakeOffRound = null;

        // Spectral Dive: 0 transit hits on ground enemies under path!
        local specRider = spawnMountedFlyer("test_fly_medium", null, ::Const.Faction.Player, line.Tiles[0].SquareCoords.X, line.Tiles[0].SquareCoords.Y, false);
        T.despawnUnit(flyer);
        M.getState(specRider).Rider = "spectral";
        F.enterAirborne(specRider, { Instant = true, IsTakeOff = false, CooldownTurns = 0, Reason = "test" });
        T.despawnUnit(airTarget);
        local transitGrdFoe = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Enemy, line.Tiles[1].SquareCoords.X, line.Tiles[1].SquareCoords.Y, false);
        T.placeAt(grdTarget, line.Tiles[3].SquareCoords.X, line.Tiles[3].SquareCoords.Y);
        local specPlans = F.planAirborneSpectralCharge(specRider, grdTarget.getTile());
        c.ok(specPlans.len() >= 1 && specPlans[0].ChargeMode == "dive", "airborne spectral dive plan generated over ground enemy");
        if (specPlans.len() >= 1)
        {
            c.eq(specPlans[0].PassedEnemies.len(), 0, "spectral dive PassedEnemies is strictly empty (0 transit hits on ground units)");
            c.eq(specPlans[0].PassDamage, 0, "spectral dive PassDamage == 0");
        }
        T.despawnUnit(transitGrdFoe);
        T.despawnUnit(specRider);

        // Live async execution sequence:
        //   (A) Airborne Wheel About vaulting over Impassable obstacle tile + granting +1 charge range buff
        //   (B) Dive over Impassable obstacle onto enemy -> mandatory landing + 2T stance lock
        //   (C) Dive into guaranteed-hit Spearwall with Impassable midpoints -> safe repelCharge back to valid canHoverAt origin!
        //   (D) Solo flyer pale_beast_charge dive -> mandatory landing!
        local liveFlyer = spawnMountedFlyer("test_fly_heavy", null, ::Const.Faction.Player, line.Tiles[0].SquareCoords.X, line.Tiles[0].SquareCoords.Y, true);
        T.givePerk(liveFlyer, "scripts/skills/perks/perk_pale_wheel_about");
        liveFlyer.setActionPoints(9);
        liveFlyer.getBaseProperties().MeleeSkill = 999;
        liveFlyer.getSkills().update();

        local function wallCharge(key,hold,stepDone,dive = true)
        {
            local solo = key == "wild_gryphon";
            T.despawnUnit(liveFlyer);
            T.despawnUnit(grdTarget);
            local start = line.Tiles[0].SquareCoords, end = line.Tiles[3].SquareCoords;
            liveFlyer = solo ? T.spawnUnit("scripts/entity/tactical/enemies/wild_gryphon",::Const.Faction.Player,start.X,start.Y,false)
                : spawnMountedFlyer(key,null,::Const.Faction.Player,start.X,start.Y,true);
            if (solo)
            {
                liveFlyer.getSkills().onCombatStarted();
                F.enterAirborne(liveFlyer,{Instant = true, IsTakeOff = false, CooldownTurns = 0, Reason = "battle_start"});
                c.ok(liveFlyer.getSprite("body").getBrush().Name.find("bust_wild_gryphon") == 0,"real gryphon art loaded");
            }
            if (!dive) F.landActor(liveFlyer,"reset",null,0);
            if (!solo) F.Visuals.refreshActor(liveFlyer,true);
            local brush = liveFlyer.getSprite(solo ? "body" : "pale_mount_back").getBrush().Name;
            ::logInfo("[WallArt] " + key + " " + (dive ? "dive" : "ground") + " " + brush);
            c.ok(brush.len() > 0 && brush.find("test_fly") == null,key + " uses production art");
            liveFlyer.getBaseProperties().Hitpoints = 300;
            liveFlyer.getSkills().update();
            liveFlyer.setHitpoints(300);
            liveFlyer.setActionPoints(9);
            liveFlyer.setFatigue(0);
            grdTarget = T.spawnUnit("scripts/entity/tactical/humans/noble_footman",::Const.Faction.Enemy,end.X,end.Y,false);
            grdTarget.getBaseProperties().Hitpoints = 500;
            grdTarget.getSkills().update();
            grdTarget.setHitpoints(500);
            T.equipLoadout(grdTarget, "scripts/items/weapons/fighting_spear", "scripts/items/shields/wooden_shield", "scripts/items/armor/linen_tunic", null);
            T.givePerk(grdTarget, "scripts/skills/perks/perk_mastery_spear");
            grdTarget.getBaseProperties().MeleeSkill = 999;
            grdTarget.setActionPoints(9);
            grdTarget.setFatigue(0);
            grdTarget.getSkills().update();
            local swSk = grdTarget.getSkills().getSkillByID("actives.spearwall");
            if (swSk != null)
                swSk.use(grdTarget.getTile());
            else
                grdTarget.getSkills().add(::new("scripts/skills/effects/spearwall_effect"));
            grdTarget.setActionPoints(9);
            grdTarget.setFatigue(0);
            grdTarget.setZoneOfControl(grdTarget.getTile(), true);
            T.ensureVisible(grdTarget, line.Tiles[2]);
            T.ensureVisible(grdTarget, line.Tiles[0]);

            // Position the TurnSequenceBar active entity at a nearby cleared spectator tile (dist 3..5 from Tiles[2],
            // >=3 from all charge tiles so zero ZoC interference) so C++ updateVisibility during teleport keeps
            // Tiles[2].IsVisibleForEntity == true just like a real acting charger's turn.
            local activeEnt = ::Tactical.TurnSequenceBar.getActiveEntity();
            local origActX = -1, origActY = -1;
            if (activeEnt != null && !::MSU.isNull(activeEnt) && activeEnt.isPlacedOnMap())
            {
                origActX = activeEnt.getTile().SquareCoords.X;
                origActY = activeEnt.getTile().SquareCoords.Y;
                local specTile = null;
                for (local sx = _arena.X - 2; sx < _arena.X + _arena.W + 2 && specTile == null; ++sx)
                {
                    for (local sy = _arena.Y - 2; sy < _arena.Y + _arena.H + 2 && specTile == null; ++sy)
                    {
                        if (!::Tactical.isValidTileSquare(sx, sy))
                            continue;
                        local cand = ::Tactical.getTileSquare(sx, sy);
                        if (cand == null || !cand.IsEmpty)
                            continue;
                        local d2 = cand.getDistanceTo(line.Tiles[2]);
                        if (d2 < 3 || d2 > 5)
                            continue;
                        if (cand.getDistanceTo(line.Tiles[0]) >= 3 && cand.getDistanceTo(line.Tiles[1]) >= 3 && cand.getDistanceTo(line.Tiles[3]) >= 3)
                            specTile = cand;
                    }
                }
                if (specTile != null)
                {
                    T.placeAt(activeEnt, specTile.SquareCoords.X, specTile.SquareCoords.Y);
                    activeEnt.updateVisibilityForFaction();
                }
            }

            // Make ALL step-1 neighbors around Tiles[0] Impassable + PreferredLanding = Tiles[2] so landing is Tiles[2],
            // every intermediate tile back toward Tiles[0] is Impassable, and only Tiles[0] is canHoverAt!
            local modStepC = [];
            for (local dC = 0; dive && dC < 6; ++dC)
            {
                if (!line.Tiles[0].hasNextTile(dC)) continue;
                local ntC = line.Tiles[0].getNextTile(dC);
                if (ntC.IsEmpty && ntC.ID != line.Tiles[2].ID)
                {
                    ntC.Type = ::Const.Tactical.TerrainType.Impassable;
                    modStepC.push(ntC);
                }
            }
            local chargeSk = liveFlyer.getSkills().getSkillByID(solo ? F.BeastChargeID : M.ChargeID);
            local before = grdTarget.getHitpoints();
            c.eq(F.resistsWallRepel(liveFlyer,"dive"),hold,key + " dive pushback eligibility");
            c.eq(F.resistsWallRepel(liveFlyer,"ground"),hold,key + " ground pushback eligibility");
            c.eq(F.resistsWallRepel(liveFlyer,"air"),false,key + " air is not a dive");
            chargeSk.m.PreferredLanding = line.Tiles[2].ID;
            local wallPlan = chargeSk.getPlan(line.Tiles[3]);
            c.ok(wallPlan != null && wallPlan.IgnorePushback == hold,key + " wall forecast");
            if (dive && wallPlan != null) c.approx(wallPlan.SpearwallMult,2.0,0.001,key + " double wall damage retained");
            local origRand = ::Math.rand;
            local beforeArmor = liveFlyer.getArmor(::Const.BodyPart.Body) + liveFlyer.getArmor(::Const.BodyPart.Head);
            // Pin only combat d100 rolls. Cosmetic choices may reroll until they change.
            ::Math.rand = function(...) {
                if (vargv.len() == 2 && vargv[0] == 1 && vargv[1] == 100) return 35;
                local args = [::Math];
                args.extend(vargv);
                return origRand.acall(args);
            };
            local launched = false;
            try { launched = chargeSk.use(line.Tiles[3]); }
            catch (eSW)
            {
                chargeSk.m.PreferredLanding = null;
                foreach (mtC in modStepC)
                    mtC.Type = ::Const.Tactical.TerrainType.FlatGround;
                ::Math.rand = origRand;
                if (origActX >= 0)
                    T.placeAt(activeEnt, origActX, origActY);
                throw eSW;
            }
            local receipt = M.Battle.Charge;
            c.eq(launched, true, key + " charges into a real spearwall");
            T.waitUntilIdle(function()
            {
                chargeSk.m.PreferredLanding = null;
                ::Math.rand = origRand;
                if (origActX >= 0)
                {
                    T.placeAt(activeEnt, origActX, origActY);
                    activeEnt.updateVisibilityForFaction();
                    T.lightArena();
                }
                c.eq(liveFlyer.getTile().ID, line.Tiles[hold ? 2 : 0].ID,key + " landing after wall hit");
                if (hold) c.ok(grdTarget.getHitpoints() < before,key + " continues into impact");
                if (!solo && receipt != null)
                {
                    c.eq(receipt.Repelled,!hold,key + " repel receipt");
                    c.eq(receipt.Ram != null,hold,key + " ram receipt");
                }
                local armorLoss = beforeArmor - liveFlyer.getArmor(::Const.BodyPart.Body) - liveFlyer.getArmor(::Const.BodyPart.Head);
                c.ok(liveFlyer.getHitpoints() < 300 || armorLoss > 0, key + " takes wall damage");
                c.eq(F.canHoverAt(liveFlyer.getTile(), liveFlyer), true, "repelled flyer never ends on an Impassable tile");
                c.eq(F.isAirborne(liveFlyer), false, "repelled dive still enforces mandatory landing + 2T stance CD");
                foreach (mtC in modStepC)
                    mtC.Type = ::Const.Tactical.TerrainType.FlatGround;
                grdTarget.getSkills().removeByID("effects.spearwall");
                ::logInfo("[WallResult] " + key + (dive ? " dive" : " ground") + " landed=" + (liveFlyer.getTile().ID == line.Tiles[2].ID) + " armorLoss=" + armorLoss + " HP " + liveFlyer.getHitpoints() + ", target " + before + "->" + grdTarget.getHitpoints());
                stepDone();
            });
        };

        T.runSeq([
            // Step A: Airborne Wheel About over an Impassable wall/rock midpoint tile!
            function(stepDone)
            {
                local mid1 = line.Tiles[1];
                local dst2 = line.Tiles[2];
                mid1.Type = ::Const.Tactical.TerrainType.Impassable;
                local wheelSk = liveFlyer.getSkills().getSkillByID(M.WheelID);
                c.ok(wheelSk != null && wheelSk.onVerifyTarget(line.Tiles[0], dst2), "airborne pale_wheel_about verifies 2-tile vault over Impassable midpoint");
                c.eq(wheelSk.use(dst2), true, "airborne pale_wheel_about executes over Impassable midpoint");
                T.waitUntilIdle(function()
                {
                    mid1.Type = ::Const.Tactical.TerrainType.FlatGround;
                    c.eq(liveFlyer.getTile().ID, dst2.ID, "airborne pale_wheel_about lands on tile 2");
                    c.eq(F.isAirborne(liveFlyer), true, "airborne pale_wheel_about keeps flyer airborne");
                    c.eq(M.hasWheelBonus(M.getState(liveFlyer)), true, "airborne pale_wheel_about grants +1 next charge range bonus");
                    stepDone();
                });
            },
            // Step B: Live Dive over Impassable wall midpoint -> hits target, mandatory landing + 2T stance CD!
            function(stepDone)
            {
                T.placeAt(liveFlyer, line.Tiles[0].SquareCoords.X, line.Tiles[0].SquareCoords.Y);
                T.placeAt(grdTarget, line.Tiles[4].SquareCoords.X, line.Tiles[4].SquareCoords.Y);
                T.equipLoadout(grdTarget, "scripts/items/weapons/wooden_stick", null, null, null);
                grdTarget.setHitpoints(400);
                // Surround Tiles[0] with Impassable obstacles + DeepWater on Tiles[2] so even Turn=="any" MUST fly over Impassable walls!
                local modStepB = [];
                for (local dB = 0; dB < 6; ++dB)
                {
                    if (!line.Tiles[0].hasNextTile(dB)) continue;
                    local ntB = line.Tiles[0].getNextTile(dB);
                    if (ntB.IsEmpty) { ntB.Type = ::Const.Tactical.TerrainType.Impassable; modStepB.push(ntB); }
                }
                line.Tiles[2].Type = ::Const.Tactical.TerrainType.DeepWater;
                modStepB.push(line.Tiles[2]);
                liveFlyer.setActionPoints(9);
                M.getState(liveFlyer).MountFat = 0;
                M.getState(liveFlyer).ChargeRound = -99;
                M.getState(liveFlyer).Turn.Charged = false;
                M.getState(liveFlyer).Turn.Wheeled = false;
                local chargeSk = liveFlyer.getSkills().getSkillByID(M.ChargeID);
                chargeSk.m.PreferredLanding = line.Tiles[3].ID;
                local expDiveAP = M.Families.gryphon.Charge.AP + 1;
                c.eq(chargeSk.getActionPointCost(), expDiveAP, "gryphon airborne dive costs base(" + M.Families.gryphon.Charge.AP + ") + 1 == " + expDiveAP + " AP");
                c.eq(chargeSk.onVerifyTarget(line.Tiles[0], line.Tiles[4]), true, "dive verifies over Impassable + DeepWater midpoints");
                local hpPre = grdTarget.getHitpoints();
                local quoted = chargeSk.getPlan(line.Tiles[4]);
                c.eq(chargeSk.use(line.Tiles[4]), true, "live dive charge launches");
                local launched = M.Battle.Charge;
                T.waitUntilIdle(function()
                {
                    chargeSk.m.PreferredLanding = null;
                    foreach (mt in modStepB)
                        mt.Type = ::Const.Tactical.TerrainType.FlatGround;
                    c.eq(liveFlyer.getTile().ID, line.Tiles[3].ID, "dive lands adjacent to ground target");
                    c.ok(launched != null && launched.Ram != null && quoted != null, "live dive retained the ram receipt");
                    if (launched != null && launched.Ram != null && quoted != null)
                    {
                        c.eq(launched.Stops.len(), 1, "no intermediate stop during airborne traversal");
                        c.eq(launched.ChargeMode, "dive", "dive mode persists through touchdown");
                        foreach (key in ["Distance", "Weight", "Tier", "Speed", "Total"])
                            c.eq(launched.Ram[key], quoted.Ram[key], "live dive matches preview " + key);
                    }
                    c.ok(grdTarget.getHitpoints() < hpPre, "dive deals ram + weapon damage to ground target");
                    c.eq(F.isAirborne(liveFlyer), false, "dive enforces mandatory landing on completion");
                    c.eq(F.getStanceCooldownLeft(liveFlyer), 2, "dive sets 2-turn stance cooldown");
                    stepDone();
                });
            },
            // Step C: All four hit the same wall. Only the smaller pegasus retreats over the obstacle.
            function(next) { wallCharge("royal_pegasus",false,next); },
            function(next) { wallCharge("royal_gryphon",true,next); },
            function(next) { wallCharge("bone_dragon",true,next); },
            function(next) { wallCharge("wild_gryphon",true,next); },
            function(next) { wallCharge("royal_gryphon",true,next,false); },
            function(next) { wallCharge("bone_dragon",true,next,false); },
            function(next) { wallCharge("wild_gryphon",true,next,false); },
            // Step D: Solo flyer pale_beast_charge dive -> mandatory landing!
            function(stepDone)
            {
                T.despawnUnit(liveFlyer);
                local beast = spawnSoloPlaceholder("pale_test_flyer_medium", ::Const.Faction.Player, line.Tiles[0].SquareCoords.X, line.Tiles[0].SquareCoords.Y);
                beast.setActionPoints(9);
                beast.setFatigue(0);
                T.placeAt(grdTarget, line.Tiles[3].SquareCoords.X, line.Tiles[3].SquareCoords.Y);
                T.equipLoadout(grdTarget, "scripts/items/weapons/wooden_stick", null, "scripts/items/armor/linen_tunic", null);
                local bCharge = beast.getSkills().getSkillByID(F.BeastChargeID);
                c.ok(bCharge != null && bCharge.isUsable(), "solo flyer pale_beast_charge usable aloft");
                c.eq(bCharge.getActionPointCost(), 7, "airborne pale_beast_charge costs 7 AP");
                local hpPreB = grdTarget.getHitpoints();
                c.eq(bCharge.use(line.Tiles[3]), true, "pale_beast_charge dive launches");
                T.waitUntilIdle(function()
                {
                    c.ok(grdTarget.getHitpoints() < hpPreB, "pale_beast_charge deals pounce + claw damage");
                    c.eq(F.isAirborne(beast), false, "pale_beast_charge dive lands solo flyer");
                    T.despawnUnit(beast);
                    T.despawnUnit(grdTarget);
                    stepDone();
                });
            }
        ], function()
        {
            T.finishCase(107, "test_107_unified_4quadrant_charge_spectral_and_wheel", c);
            _next();
        });
    }

    // -------------------------------------------------------------------------
    // #108: Anti-Air (-20 RDef, High-angle penalty, Raptor, Wingspan Exposure Floor, Wing Injury, Eagle Mark, Scavenge, Nets/Kraken & Flaming Arrows)
    // -------------------------------------------------------------------------
    local function test_108_antiair_wingspan_nets_eagle_vulture_and_fire( _arena, _next )
    {
        T.caseRun(108, "test_108_antiair_wingspan_nets_eagle_vulture_and_fire", function(c)
        {
            local ox = _arena.X + 1, oy = _arena.Y + 1;

            // 1. Stance RDef strictly -20 aloft (vs -10 grounded mounted, NEVER -30!), Raptor -15% aloft Jolt / +5% dmg / T3 +1 range, High-angle penalty!
            local raptorRider = spawnMountedFlyer("test_fly_raptor", null, ::Const.Faction.Player, ox, oy, false);
            T.equipLoadout(raptorRider, "scripts/items/weapons/hunting_bow", "scripts/items/ammo/quiver_of_arrows", "scripts/items/armor/linen_tunic", null);
            raptorRider.getBaseProperties().RangedDefense = 30;
            raptorRider.getBaseProperties().RangedSkill = 80;
            raptorRider.getSkills().update();
            local rdefGroundMounted = raptorRider.getCurrentProperties().getRangedDefense(); // 30 - 10 = 20
            local qs = raptorRider.getSkills().getSkillByID("actives.quick_shot");
            local rangeGrounded = qs.getMaxRange();
            // Simulate moved this turn so Jolt applies (-20% grounded vs -15% airborne via M.getShotJolt).
            M.getState(raptorRider).Turn.Moved = true;
            local joltMovedGround = M.getShotJolt(M.getState(raptorRider));

            F.enterAirborne(raptorRider, { Instant = true, IsTakeOff = false, CooldownTurns = 0, Reason = "test" });
            raptorRider.getSkills().update();
            local rdefAirMounted = raptorRider.getCurrentProperties().getRangedDefense();
            c.eq(rdefGroundMounted - rdefAirMounted, 10, "airborne RDef is strictly -20 total (only -10 below grounded -10, never -30!)");
            c.eq(qs.getMaxRange(), rangeGrounded + 1, "Tier-3 raptor rider gains +1 bow range while airborne");
            c.ok(M.getShotJolt(M.getState(raptorRider)) > joltMovedGround && M.getShotJolt(M.getState(raptorRider)) == -15, "raptor airborne Jolt is -15% (vs grounded " + joltMovedGround + "%)");

            local grdDummy = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Enemy, ox + 3, oy, false);
            T.equipLoadout(grdDummy, "scripts/items/weapons/wooden_stick", null, "scripts/items/armor/linen_tunic", null);
            T.ensureVisible(raptorRider, grdDummy.getTile());
            // Check buildPropertiesForUse (used by BB getHitchance / attackEntity): quick_shot adds its own distance/skill modifiers,
            // so compare air-to-ground vs air-to-air at identical distance for the mounted high-angle penalty, and compare Raptor vs non-Raptor for +5% dmg!
            local pAirToGrd = raptorRider.getSkills().buildPropertiesForUse(qs, grdDummy);
            local airDummy = spawnMountedFlyer("test_fly_medium", null, ::Const.Faction.Enemy, ox + 3, oy + 1, true);
            T.placeAt(airDummy, ox + 3, oy);
            T.placeAt(grdDummy, ox + 3, oy + 1);
            local pAirToAir = raptorRider.getSkills().buildPropertiesForUse(qs, airDummy);
            T.placeAt(airDummy, ox + 3, oy + 1);
            T.placeAt(grdDummy, ox + 3, oy);
            c.approx((pAirToGrd.RangedSkill-pAirToAir.RangedSkill)*pAirToGrd.RangedSkillMult*pAirToGrd.TotalAttackToHitMult,-5.0,0.01,"raptor ranged air-to-ground");
            c.eq(F.highAngleHit(raptorRider,airDummy,qs),0,"air-to-air is unchanged");
            local nonRaptorRider = spawnMountedFlyer("test_fly_medium", null, ::Const.Faction.Player, ox, oy + 1, true);
            T.equipLoadout(nonRaptorRider, "scripts/items/weapons/hunting_bow", "scripts/items/ammo/quiver_of_arrows", "scripts/items/armor/linen_tunic", null);
            local qsNonRaptor = nonRaptorRider.getSkills().getSkillByID("actives.quick_shot");
            local pNonRaptor = nonRaptorRider.getSkills().buildPropertiesForUse(qsNonRaptor, grdDummy);
            local pFlat = nonRaptorRider.getSkills().buildPropertiesForUse(qsNonRaptor,airDummy);
            c.approx((pNonRaptor.RangedSkill-pFlat.RangedSkill)*pNonRaptor.RangedSkillMult*pNonRaptor.TotalAttackToHitMult,-10.0,0.01,"normal ranged air-to-ground");
            c.approx(pAirToGrd.DamageRegularMult, pNonRaptor.DamageRegularMult * 1.05, 0.005, "raptor rider bow shot gets +5% DamageRegularMult");
            T.despawnUnit(nonRaptorRider);
            T.despawnUnit(airDummy);

            // 2. Eagle Mark (-10 RDef, retargets single mark, clears on land) & Vulture Scavenge (15% heal x2, clears Wing Injury)!
            local rdefDummy0 = grdDummy.getCurrentProperties().getRangedDefense();
            local markSk = raptorRider.getSkills().getSkillByID(F.EagleMarkID);
            raptorRider.setActionPoints(9);
            c.eq(markSk.use(grdDummy.getTile()), true, "raptor casts pale_eagle_mark on grdDummy");
            c.eq(grdDummy.getCurrentProperties().getRangedDefense(), rdefDummy0 - 10, "pale_eagle_marked lowers target RDef by 10");
            local grdDummy2 = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Enemy, ox + 3, oy + 1, false);
            T.ensureVisible(raptorRider, grdDummy2.getTile());
            c.eq(markSk.use(grdDummy2.getTile()), true, "raptor retargets pale_eagle_mark to grdDummy2");
            c.eq(grdDummy.getSkills().hasSkill(F.EagleMarkedID), false, "retargeting Eagle Mark removes mark from previous target");
            c.eq(grdDummy2.getSkills().hasSkill(F.EagleMarkedID), true, "new target receives pale_eagle_marked");
            F.landActor(raptorRider, "reset", null, 0);
            c.eq(F.highAngleHit(raptorRider,grdDummy2,qs),0,"grounded shot has no high-angle modifier");
            c.eq(grdDummy2.getSkills().hasSkill(F.EagleMarkedID), false, "landing immediately clears caster's Eagle Mark");
            T.despawnUnit(grdDummy2);
            T.despawnUnit(raptorRider);

            // Vulture Scavenge: hidden while airborne; grounded-only, heals 15% DurMax (80 * 15% = 12), clears Wing Injury (20 -> 44 > 28), max 2 uses/battle!
            local vulRider = spawnMountedFlyer("test_fly_vulture", null, ::Const.Faction.Player, ox, oy + 2, true, 80);
            vulRider.setActionPoints(9);
            local scavSk = vulRider.getSkills().getSkillByID(F.ScavengeID);
            c.ok(scavSk != null && scavSk.isHidden(), "pale_vulture_scavenge hidden while airborne");
            M.getState(vulRider).Record.Dur = 20;
            F.refreshWingInjury(vulRider, true);
            c.eq(F.hasWingInjury(vulRider), true, "vulture rider at 20/80 Dur has Wing Injury");
            F.landActor(vulRider, "reset", null, 0);
            for (local useIdx = 1; useIdx <= 2; ++useIdx)
            {
                local fodder = T.spawnUnit("scripts/entity/tactical/enemies/bandit_thug", ::Const.Faction.Enemy, ox + 1, oy + 2, false);
                local fTile = fodder.getTile();
                fodder.kill(null, null, ::Const.FatalityType.None, true);
                vulRider.setActionPoints(9);
                vulRider.setFatigue(0);
                c.eq(scavSk.use(fTile), true, "vulture Scavenge use #" + useIdx + " consumes corpse");
                c.eq(fTile.IsCorpseSpawned, false, "corpse removed after Scavenge #" + useIdx);
            }
            c.eq(M.getState(vulRider).Record.Dur, 44, "2x Scavenge heals 2 * floor(80*0.15)=24 mount durability (20 -> 44)");
            c.eq(F.hasWingInjury(vulRider), false, "Scavenge healing above 35% clears Wing Injury!");
            local fodder3 = T.spawnUnit("scripts/entity/tactical/enemies/bandit_thug", ::Const.Faction.Enemy, ox + 1, oy + 2, false);
            fodder3.kill(null, null, ::Const.FatalityType.None, true);
            c.eq(scavSk.isUsable(), false, "Scavenge disabled after 2 uses in the same battle");
            T.clearTile(::Tactical.getTileSquare(ox + 1, oy + 2));
            T.despawnUnit(vulRider);

            // 3. Wingspan Exposure floor: max(floor(rawHP*Share*1.25), floor(projBase*Share*0.75)) bypasses 500-armor plate rider,
            //    while respecting wing barding & skeletal -66% piercing resistance!
            local tankFlyer = spawnMountedFlyer("test_fly_heavy", null, ::Const.Faction.Player, ox + 2, oy + 2, true, 130);
            T.equipLoadout(tankFlyer, null, null, "scripts/items/armor/coat_of_plates", "scripts/items/helmets/full_helm");
            tankFlyer.getItems().getItemAtSlot(::Const.ItemSlot.Body).setArmor(500);
            tankFlyer.getBaseProperties().Hitpoints = 100;
            tankFlyer.getSkills().update();
            tankFlyer.setHitpoints(100);
            local archerFoe = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Enemy, ox + 5, oy + 2, false);
            T.equipLoadout(archerFoe, "scripts/items/weapons/hunting_bow", "scripts/items/ammo/quiver_of_arrows", "scripts/items/armor/linen_tunic", null);
            local enemyBow = archerFoe.getSkills().getSkillByID("actives.quick_shot");

            // Hit with 60 base projectile damage and 0% direct damage so 500-armor plate rider takes 0 HP damage!
            // Real §3.2 gryphon Share = 35 -> floor(60 * 0.35 * 0.75) = floor(15.75) = 15 mount durability loss (130 -> 115)!
            local gryphonShare = M.Families.gryphon.Share;
            local expWingLoss = M.floor(60 * (gryphonShare / 100.0) * 0.75).tointeger();
            local arrowHit = clone ::Const.Tactical.HitInfo;
            arrowHit.DamageRegular = 60;
            arrowHit.DamageArmor = 30;
            arrowHit.DamageDirect = 0.0;
            arrowHit.BodyPart = ::Const.BodyPart.Body;
            arrowHit.BodyDamageMult = 1.0;
            arrowHit.FatalityChanceMult = 0.0;
            arrowHit.DamageType <- ::Const.Damage.DamageType.Piercing;
            arrowHit.MV_PropertiesForUse <- archerFoe.getSkills().buildPropertiesForUse(enemyBow, tankFlyer);
            tankFlyer.onDamageReceived(archerFoe, enemyBow, arrowHit);
            c.eq(tankFlyer.getHitpoints(), 100, "500-armor plate rider took 0 HP damage from arrow");
            c.eq(M.getState(tankFlyer).Record.Dur, 130 - expWingLoss, "Wingspan Exposure dealt floor(60*" + (gryphonShare / 100.0) + "*0.75)=" + expWingLoss + " mount damage despite 0 rider HP damage!");

            // Use the real per-mount override, including a hit with no armor wear or HP loss.
            foreach (spec in [["bone_dragon", 40, 30], ["wyvern_young", 28, 21], ["pegasus", 25, 18], ["nag", 35, 0]])
            {
                local testRider = spawnMountedFlyer(spec[0], null, ::Const.Faction.Player, ox + 4, oy + 3, spec[0] != "nag");
                local rec = M.getState(testRider).Record, before = rec.Dur;
                local absorbed = {
                    DamageInflictedHitpoints = 0, DamageInflictedArmor = 0, DamageArmor = 0, DamageDirect = 0.0,
                    BodyPart = ::Const.BodyPart.Body, BodyDamageMult = 1.0, DamageRegular = 100,
                    PaleMountPhysical = true, PaleProjBaseDmg = 100, MV_PropertiesForBeingHit = null,
                    DamageType = ::Const.Damage.DamageType.Blunt
                };
                M.applySplit(testRider, enemyBow, absorbed);
                c.eq(before - rec.Dur, spec[2], spec[0] + " exposed wing damage on a fully absorbed shot");
                c.ok(tooltipHasText(M.recordTooltip(rec), "坐骑分担身体伤害 " + spec[1] + "%"), spec[0] + " item tooltip matches species share");
                local follow = clone absorbed;
                follow.DamageInflictedHitpoints = 60;
                follow.DamageRegular = 60;
                M.applySplit(testRider, null, follow);
                c.eq(follow.DamageInflictedHitpoints, 60 - M.floor(60.0 * spec[1] * 0.01), spec[0] + " next hit has no projectile floor");
                T.despawnUnit(testRider);
            }

            // Same arrow against skeletal undead wyvern (test_fly_undead, wyvern Share=32, SkeletalPiercingResist -> 0.33x):
            // unreduced floor(60 * 0.32 * 0.75) = 14 -> floor(14 * 0.33) = 4 -> Dur 86/90!
            local wyvShare = M.Families.wyvern.Share;
            local rawWyvLoss = M.floor(60 * (wyvShare / 100.0) * 0.75).tointeger();
            local skelMountRider = spawnMountedFlyer("test_fly_undead", null, ::Const.Faction.Player, ox + 2, oy + 3, true, 90);
            T.equipLoadout(skelMountRider, null, null, "scripts/items/armor/coat_of_plates", "scripts/items/helmets/full_helm");
            skelMountRider.getItems().getItemAtSlot(::Const.ItemSlot.Body).setArmor(500);
            local arrowHit2 = clone arrowHit;
            arrowHit2.MV_PropertiesForUse <- archerFoe.getSkills().buildPropertiesForUse(enemyBow, skelMountRider);
            skelMountRider.onDamageReceived(archerFoe, enemyBow, arrowHit2);
            c.ok(M.getState(skelMountRider).Record.Dur > 90 - rawWyvLoss && M.getState(skelMountRider).Record.Dur < 90,
                "SkeletalPiercingResist reduces Wingspan Exposure arrow loss below unreduced " + rawWyvLoss + " (got Dur=" + M.getState(skelMountRider).Record.Dur + "/90)");

            // 4. Throw Net / Spider Web ranged roll + Size >= 9 giant immunity (both solo flyers AND riders on Size >= 9 mounts, Airborne & Grounded!)
            //    + Size <= 7 rider nettable + Kraken tentacle override!
            T.equipLoadout(archerFoe, "scripts/items/weapons/arming_sword", "scripts/items/tools/throwing_net", "scripts/items/armor/linen_tunic", null);
            archerFoe.getBaseProperties().RangedSkill = 200; // cap 95% hit
            archerFoe.getSkills().update();
            local netSk = archerFoe.getSkills().getSkillByID("actives.throw_net");

            local giantSolo = spawnSoloPlaceholder("pale_test_flyer_large", ::Const.Faction.Player, ox + 4, oy + 2);
            c.eq(F.isGiantNetImmune(giantSolo), true, "Size-9 giant solo flyer has Size >= 9 giant net immunity");
            c.eq(netSk.onVerifyTarget(archerFoe.getTile(), giantSolo.getTile()), false, "throw_net cannot target Size-9 giant solo flyer");

            // tankFlyer rides test_fly_heavy (SizeClass = 9 gryphon): immune to throw_net & pale_mount_web in BOTH Airborne AND Grounded stances!
            T.placeAt(tankFlyer, ox + 4, oy + 3);
            T.ensureVisible(archerFoe, tankFlyer.getTile());
            c.eq(F.isGiantNetImmune(tankFlyer), true, "rider on Size-9 gryphon IS giant-net-immune while Airborne");
            c.eq(netSk.onVerifyTarget(archerFoe.getTile(), tankFlyer.getTile()), false, "throw_net CANNOT target Airborne rider on Size-9 gryphon");
            c.eq(tooltipHasText(netSk.getHitFactors(tankFlyer.getTile()), "体型过大，网不住"), true, "throw_net hit factors on Airborne Size-9 gryphon rider show 体型过大，网不住");

            F.landActor(tankFlyer, "reset", null, 0);
            c.eq(F.isGiantNetImmune(tankFlyer), true, "rider on Size-9 gryphon stays giant-net-immune when Grounded");
            c.eq(netSk.onVerifyTarget(archerFoe.getTile(), tankFlyer.getTile()), false, "throw_net CANNOT target Grounded rider on Size-9 gryphon");
            c.eq(tooltipHasText(netSk.getHitFactors(tankFlyer.getTile()), "体型过大，网不住"), true, "throw_net hit factors on Grounded Size-9 gryphon rider show 体型过大，网不住");
            if (scriptExists("scripts/skills/actives/pale_mount_web"))
            {
                local webTestSk = ::new("scripts/skills/actives/pale_mount_web");
                archerFoe.getSkills().add(webTestSk);
                c.eq(webTestSk.onVerifyTarget(archerFoe.getTile(), tankFlyer.getTile()), false, "pale_mount_web CANNOT target Grounded rider on Size-9 gryphon");
                F.enterAirborne(tankFlyer, { Instant = true, IsTakeOff = false, CooldownTurns = 0, Reason = "test" });
                c.eq(webTestSk.onVerifyTarget(archerFoe.getTile(), tankFlyer.getTile()), false, "pale_mount_web CANNOT target Airborne rider on Size-9 gryphon");
                archerFoe.getSkills().remove(webTestSk);
            }
            else
            {
                F.enterAirborne(tankFlyer, { Instant = true, IsTakeOff = false, CooldownTurns = 0, Reason = "test" });
                c.ok(false, "pale_mount_web script missing");
            }

            // Size <= 7 flying mount rider (test_fly_medium, SizeClass = 7 pegasus) remains nettable in BOTH Airborne & Grounded stances!
            local medNetRider = spawnMountedFlyer("test_fly_medium", null, ::Const.Faction.Player, ox + 5, oy + 3, true);
            T.ensureVisible(archerFoe, medNetRider.getTile());
            c.eq(F.isGiantNetImmune(medNetRider), false, "rider on Size-7 pegasus is NOT giant-net-immune");
            c.eq(netSk.onVerifyTarget(archerFoe.getTile(), medNetRider.getTile()), true, "throw_net CAN target Airborne rider on Size-7 pegasus");

            // A web that misses an airborne target is still spent: one use, the 2-round cooldown and the spider's fatigue.
            local webber = spawnMountedFlyer("venomfang_spider", null, ::Const.Faction.Enemy, ox + 6, oy + 3, false);
            local webSk = webber.getSkills().getSkillByID("actives.pale_mount_web");
            c.ok(webSk != null, "venomfang spider rider has pale_mount_web");
            if (webSk != null)
            {
                local realHitchance = F.getNetHitchance, webState = M.getState(webber), webFat = webState.MountFat;
                F.getNetHitchance = @( _attacker, _target, _skill = null ) 0;
                local webErr = null;
                try { webSk.onUse(webber, medNetRider.getTile()); }
                catch (e) { webErr = e; }
                F.getNetHitchance = realHitchance;
                c.eq(webErr, null, "missed web raises no script error");
                c.eq(F.isAirborne(medNetRider), true, "missed web leaves the flyer in the air");
                c.eq(webSk.getUsesUsed(), 1, "missed web spends one use");
                c.eq(webSk.getCooldownLeft(), 2, "missed web starts the 2-round cooldown");
                c.eq(webState.MountFat - webFat, webSk.getMountFatigueCost(), "missed web costs the spider its fatigue");
            }
            T.despawnUnit(webber);
            F.landActor(medNetRider, "reset", null, 0);
            c.eq(netSk.onVerifyTarget(archerFoe.getTile(), medNetRider.getTile()), true, "throw_net CAN target Grounded rider on Size-7 pegasus");
            T.despawnUnit(medNetRider);

            // Kraken tentacle grab (kraken_ensnare_skill) overrides Size-9 giant immunity and pulls giant flyer down with full fall damage!
            if (scriptExists("scripts/skills/actives/kraken_ensnare_skill"))
            {
                local krakenSk = ::new("scripts/skills/actives/kraken_ensnare_skill");
                archerFoe.getSkills().add(krakenSk);
                giantSolo.getBaseProperties().Hitpoints = 200;
                giantSolo.getSkills().update();
                giantSolo.setHitpoints(200);
                c.eq(F.classifySkill(krakenSk), "kraken_grab", "kraken_ensnare_skill classified as kraken_grab");
                krakenSk.onUse(archerFoe, giantSolo.getTile());
                c.eq(F.isAirborne(giantSolo), false, "Kraken tentacle pulls Size-9 giant solo flyer out of the sky");
                c.ok(giantSolo.getHitpoints() <= 200 - F.calcFullFallDamage(giantSolo), "Kraken pull-down inflicts 100% Full fall damage on giant solo flyer");
            }

            // 5. Flaming Arrows & Ground Fire: undead mount FireLossMult == 1.5, FireAI burns == 1.0 aloft, immune to ground fire at onTurnEnd aloft & burned on landing!
            c.approx(M.Mounts["test_fly_undead"].FireLossMult, 1.5, 0.01, "undead flying mount has FireLossMult == 1.5");
            if ("FireAI" in S && S.FireAI != null && scriptExists("scripts/skills/perks/perk_rf_flaming_arrows"))
            {
                T.equipLoadout(archerFoe, "scripts/items/weapons/hunting_bow", "scripts/items/ammo/quiver_of_arrows", "scripts/items/armor/linen_tunic", null);
                T.givePerk(archerFoe, "scripts/skills/perks/perk_rf_flaming_arrows");
                local faSk = archerFoe.getSkills().getSkillByID("actives.rf_flaming_arrows");
                c.ok(faSk != null, "hunting_bow + perk_rf_flaming_arrows grants actives.rf_flaming_arrows");
                if (faSk != null)
                {
                    local estAir = S.FireAI.estimate(faSk, skelMountRider);
                    F.landActor(skelMountRider, "reset", null, 0);
                    local estGrd = S.FireAI.estimate(faSk, skelMountRider);
                    c.ok(estGrd.Extra > estAir.Extra, "FireAI estimate vs airborne omits ground-fire stay ticks (air Extra=" + estAir.Extra + " < grounded Extra=" + estGrd.Extra + ")");
                    F.enterAirborne(skelMountRider, { Instant = true, IsTakeOff = false, CooldownTurns = 0, Reason = "test" });
                }
            }

            local fireCalled = { Count = 0 };
            local fTile = skelMountRider.getTile();
            fTile.Properties.Effect = {
                Type = "fire",
                Timeout = F.getRound() + 3,
                Callback = function( _t, _entity ) { fireCalled.Count += 1; }
            };
            skelMountRider.onTurnEnd();
            c.eq(fireCalled.Count, 0, "airborne unit hovering above burning tile ignores ground fire onTurnEnd");
            F.landActor(skelMountRider, "active", null, 2);
            c.eq(fireCalled.Count, 1, "landing onto burning tile immediately triggers ground fire callback");
            fTile.Properties.Effect = null;

            T.despawnUnit(giantSolo);
            T.despawnUnit(skelMountRider);
            T.despawnUnit(archerFoe);
            T.despawnUnit(tankFlyer);
            T.despawnUnit(grdDummy);
        });
        _next();
    }

    // -------------------------------------------------------------------------
    // #109: Airborne Movement, Light -1 AP Refund, Fly-Over Step Backfilling (Vigorous Assault / Iron Juggernaut), Pass-Under & Cross-Tree LOS/Bush
    // -------------------------------------------------------------------------
    local function test_109_movement_flyover_backfill_passunder_and_vision( _arena, _next )
    {
        local c = T.newChecker();
        local line = T.findStraightLine(_arena, 4);
        c.ok(line != null, "found 4-step straight line for Fly-Over & Pass-Under");
        if (line == null)
        {
            T.finishCase(109, "test_109_movement_flyover_backfill_passunder_and_vision", c);
            _next();
            return;
        }

        // 1. Light flying rider -1 AP on first 2 steps/turn (no array/integer crash, no double refund!) & no stopping on Impassable!
        local lightFlyer = spawnMountedFlyer("test_fly_light", null, ::Const.Faction.Player, line.Tiles[0].SquareCoords.X, line.Tiles[0].SquareCoords.Y, true);
        lightFlyer.setActionPoints(9);
        M.getState(lightFlyer).MountFat = 0;

        // Add Vigorous Assault & Iron Juggernaut to verify F.FlyPath 3-step teleport backfilling (§2.9.5 ②)!
        if (scriptExists("scripts/skills/perks/perk_rf_vigorous_assault"))
            T.givePerk(lightFlyer, "scripts/skills/perks/perk_rf_vigorous_assault");
        if (scriptExists("scripts/skills/perks/perk_bgp_iron_juggernaut"))
            T.givePerk(lightFlyer, "scripts/skills/perks/perk_bgp_iron_juggernaut");

        local stepSpy = { Started = 0, Steps = 0 };
        local spySkill = ::new("scripts/skills/effects/pale_airborne_effect");
        spySkill.m.ID = "effects.g11_step_spy";
        spySkill.onUpdate <- function( _p ) {};
        spySkill.onMovementStarted <- function( _t, _n ) { stepSpy.Started += _n; };
        spySkill.onMovementStep <- function( _t, _lvl ) { stepSpy.Steps += 1; };
        lightFlyer.getSkills().add(spySkill);

        // Put Impassable wall on Tiles[1] and DeepWater + Level 3 cliff on Tiles[2]; destination Tiles[3] is empty flat ground!
        line.Tiles[1].Type = ::Const.Tactical.TerrainType.Impassable;
        line.Tiles[2].Type = ::Const.Tactical.TerrainType.DeepWater;
        line.Tiles[2].Level = 3;

        local flyOverSk = lightFlyer.getSkills().getSkillByID(F.FlyOverID);
        c.eq(flyOverSk.onVerifyTarget(line.Tiles[0], line.Tiles[1]), false, "pale_fly_over refuses Impassable destination tile");
        local cost3 = F.getFlyOverCost(lightFlyer, 3);
        c.eq(cost3.AP, 4, "3-tile Fly-Over for light rider costs 3*2 - 2 (first 2 steps -1 AP) == 4 AP");
        c.eq(cost3.MountFatigue, 9, "3-tile Fly-Over costs 3*3 == 9 MountFatigue");
        c.eq(cost3.RiderFatigue, 0, "3-tile Fly-Over costs 0 RiderFatigue for flying rider");
        c.eq(flyOverSk.onVerifyTarget(line.Tiles[0], line.Tiles[3]), true, "pale_fly_over verifies 3-tile flight over Impassable + DeepWater + Level 3");
        c.eq(flyOverSk.use(line.Tiles[3]), true, "pale_fly_over executes");

        T.runSeq([
            function(stepDone)
            {
                line.Tiles[1].Type = ::Const.Tactical.TerrainType.FlatGround;
                line.Tiles[2].Type = ::Const.Tactical.TerrainType.FlatGround;
                line.Tiles[2].Level = 0;

                c.eq(lightFlyer.getTile().ID, line.Tiles[3].ID, "lightFlyer arrived at Tiles[3]");
                c.eq(lightFlyer.getActionPoints(), 5, "lightFlyer paid exactly 4 AP (9 -> 5) with zero double refund!");
                c.eq(M.getState(lightFlyer).MountFat, 9, "lightFlyer paid exactly 9 MountFatigue with zero backfilled extra fatigue!");
                c.eq(stepSpy.Started, 3, "F.FlyPath backfilled onMovementStart(_tile, 3)");
                c.eq(stepSpy.Steps, 3, "F.FlyPath backfilled 3 individual onMovementStep calls for Vigorous Assault / Iron Juggernaut");

                // Subsequent 1-tile Fly-Over in same turn has 0 refund steps remaining -> costs full 2 AP!
                local costNext1 = F.getFlyOverCost(lightFlyer, 1);
                c.eq(costNext1.AP, 2, "4th airborne step in same turn gets 0 light-cav AP refund (costs full 2 AP)");

                // 2. Pass-Under 1 & 2 consecutive airborne units (and 3 blocked)!
                T.placeAt(lightFlyer, line.Tiles[1].SquareCoords.X, line.Tiles[1].SquareCoords.Y);
                local air2 = spawnMountedFlyer("test_fly_medium", null, ::Const.Faction.Enemy, line.Tiles[2].SquareCoords.X, line.Tiles[2].SquareCoords.Y, true);
                local walker = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Player, line.Tiles[0].SquareCoords.X, line.Tiles[0].SquareCoords.Y, false);
                walker.setActionPoints(9);
                walker.setFatigue(0);
                F.grantFlightSkills(walker);

                local passSk = walker.getSkills().getSkillByID(F.PassUnderID);
                c.ok(passSk != null && !passSk.isHidden() && passSk.isUsable(), "pale_pass_under visible & usable adjacent to 2 airborne units");
                local plan2 = F.getPassUnderPlan(walker, line.Tiles[1]);
                c.ok(plan2.Valid && plan2.PassedActors.len() == 2 && plan2.DestTile.ID == line.Tiles[3].ID, "getPassUnderPlan traces beneath 2 consecutive airborne units to Tiles[3]");

                // Put a 3rd consecutive airborne unit at Tiles[3] -> blocked (>2 airborne units)!
                local air3 = spawnMountedFlyer("test_fly_medium", null, ::Const.Faction.Enemy, line.Tiles[3].SquareCoords.X, line.Tiles[3].SquareCoords.Y, true);
                c.eq(F.getPassUnderPlan(walker, line.Tiles[1]).Valid, false, "getPassUnderPlan rejects 3 consecutive airborne units");
                T.despawnUnit(air3);

                c.eq(passSk.use(line.Tiles[1]), true, "pale_pass_under executes beneath 2 airborne units");
                T.waitUntilIdle(function()
                {
                    c.eq(walker.getTile().ID, line.Tiles[3].ID, "walker arrived on opposite side at Tiles[3] after passing under 2 flyers");

                    // 3. Vision +3 (night net +1; giant_bat ignores night), cross-tree/Level=3 LOS surviving updateVisibilityForFaction(), & bush IsHidingEntity toggle/restore!
                    local baseVis = air2.getBaseProperties().Vision;
                    c.eq(air2.getCurrentProperties().getVision(), baseVis + 3, "airborne unit gains +3 Vision");
                    air2.getSkills().add(::new("scripts/skills/special/night_effect"));
                    air2.getSkills().update();
                    local nightVisNormal = air2.getCurrentProperties().getVision();
                    c.ok(nightVisNormal > baseVis - 2, "normal flyer in night battle has +3 offset against night vision malus");
                    lightFlyer.getSkills().add(::new("scripts/skills/special/night_effect"));
                    lightFlyer.getSkills().update();
                    c.eq(lightFlyer.getCurrentProperties().IsAffectedByNight, false, "giant_bat flyer ignores night vision & ranged penalty");
                    air2.getSkills().removeByID("special.night");
                    lightFlyer.getSkills().removeByID("special.night");

                    // Cross-hill (Level 3) LOS check surviving updateVisibilityForFaction()
                    line.Tiles[2].Level = 3;
                    T.placeAt(walker, line.Tiles[1].SquareCoords.X, line.Tiles[1].SquareCoords.Y); // walker at Level 0
                    T.placeAt(air2, line.Tiles[3].SquareCoords.X, line.Tiles[3].SquareCoords.Y);   // airborne enemy behind Level 3 hill!
                    walker.updateVisibilityForFaction();
                    c.eq(walker.getTile().hasLineOfSightTo(air2.getTile(), walker.getCurrentProperties().getVision()), true, "TacticalTile.hasLineOfSightTo is true across Level-3 hill to airborne unit");
                    c.eq(air2.getTile().IsVisibleForPlayer, true, "airborne enemy behind Level-3 hill remains visible after updateVisibilityForFaction()");
                    line.Tiles[2].Level = 0;

                    // Bush IsHidingEntity suppression while hovering & full restore upon landing!
                    local bushTile = line.Tiles[0];
                    bushTile.IsHidingEntity = true;
                    T.placeAt(air2, bushTile.SquareCoords.X, bushTile.SquareCoords.Y);
                    F.syncTileOccupationAndBush(air2);
                    c.eq(bushTile.IsHidingEntity, false, "airborne unit suppresses bush IsHidingEntity while hovering above it");
                    F.landActor(air2, "reset", null, 0);
                    c.eq(bushTile.IsHidingEntity, true, "landing immediately restores bush IsHidingEntity");
                    bushTile.IsHidingEntity = false;

                    T.despawnUnit(walker);
                    T.despawnUnit(air2);
                    T.despawnUnit(lightFlyer);
                    stepDone();
                });
            }
        ], function()
        {
            T.finishCase(109, "test_109_movement_flyover_backfill_passunder_and_vision", c);
            _next();
        });
    }

    // -------------------------------------------------------------------------
    // #110: Raise Dead LivingToUndead Completeness Guard, min(origDurMax, undeadDurMax)*45% Cap & Crusader/Holy +25%
    // -------------------------------------------------------------------------
    local function test_110_raise_dead_completeness_and_holy_undead_flyers( _arena, _next )
    {
        T.caseRun(110, "test_110_raise_dead_completeness_and_holy_undead_flyers", function(c)
        {
            local R = M.Raise;
            c.ok(R != null && "LivingToUndead" in R, "M.Raise.LivingToUndead exists");

            // 1. Canonical 13 living flying mount IDs (§2.9.5 ③) + programmatic loop over EVERY non-consecrated living flying mount in M.Mounts!
            local canonical13 = [
                "cave_bat", "sky_hunter_bat", "desert_eagle", "tamed_eagle", "frost_eagle_mount", "golden_eagle",
                "carrion_vulture", "pegasus", "royal_pegasus", "wyvern_young", "wyvern_tamed", "tamed_gryphon", "royal_gryphon"
            ];
            foreach (cid in canonical13)
                c.eq(cid in R.LivingToUndead, true, "canonical living flying mount '" + cid + "' mapped in M.Raise.LivingToUndead");

            local checkedLivingFlyers = 0;
            foreach (mid, def in M.Mounts)
            {
                if (!F.isFlyingMount(mid) || def.Undead)
                    continue;
                if (def.Consecrated)
                {
                    c.eq(mid in R.LivingToUndead, false, "consecrated flying mount '" + mid + "' strictly excluded from LivingToUndead");
                }
                else
                {
                    ++checkedLivingFlyers;
                    c.eq(mid in R.LivingToUndead, true, "non-consecrated living flying mount '" + mid + "' has LivingToUndead entry");
                }
            }
            c.ok(checkedLivingFlyers >= 5, "completeness loop audited all registered non-consecrated living flying mounts");

            // 2. Live paired Raise Dead: test_fly_heavy (DurMax 130) -> test_fly_undead (DurMax 90):
            //    cappedMax = min(130, 90) = 90 -> Dur = floor(90 * 0.45) = 40, forced grounded, 0 stance CD!
            local ox = _arena.X + 2, oy = _arena.Y + 2;
            local necro = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Player, ox, oy, false);
            local raised = T.spawnUnit("scripts/entity/tactical/enemies/zombie", ::Const.Faction.Player, ox + 1, oy, false);
            local pair = {
                OrigMountID = "test_fly_heavy",
                RaisedMountID = "test_fly_undead",
                MountUID = "g11-orig-1",
                MountVariant = 0,
                SpectralVariant = 0,
                Armor = "",
                ArmorVal = 0,
                ArmorVariant = 0,
                Seq = 1
            };
            local entry = { RiderID = raised.getID(), OrigMountID = "test_fly_heavy", RaisedMountID = "test_fly_undead", Armor = "", ArmorVal = 0 };
            c.eq(R.attachRaisedTempMount(raised, pair, entry), true, "attachRaisedTempMount succeeds for flying pair");
            local rState = M.getState(raised);
            c.ok(rState != null && rState.Riding && rState.Mount.ID == "test_fly_undead", "raised zombie rides undead flying mount");
            c.eq(rState.Record.DurMax, 90, "raised flying mount DurMax capped at min(130, 90) == 90");
            c.eq(rState.Record.Dur, 40, "raised flying mount Dur == floor(90 * 0.45) == 40");
            c.eq(F.isAirborne(raised), false, "raised undead flying rider starts grounded");
            c.eq(F.getStanceCooldownLeft(raised), 0, "raised undead flying rider has 0 stance cooldown");

            // 3. Crusader (racial.pale_crusader_bane_undead) & consecrated weapon (+25% = 1.25x) vs undead flying mount in BOTH airborne & grounded stances!
            local livingOnUndeadFlyer = spawnMountedFlyer("test_fly_undead", null, ::Const.Faction.Enemy, ox + 2, oy, true, 90);
            local crusader = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Player, ox + 2, oy + 1, false);
            T.equipLoadout(crusader, "scripts/items/weapons/arming_sword", null, "scripts/items/armor/linen_tunic", null);
            if (scriptExists("scripts/skills/racial/pale_crusader_bane_undead_racial"))
                crusader.getSkills().add(::new("scripts/skills/racial/pale_crusader_bane_undead_racial"));
            else
                crusader.getItems().getItemAtSlot(::Const.ItemSlot.Mainhand).m.PaleConsecrated <- true;

            local slash = crusader.getSkills().getSkillByID("actives.slash");
            local hitHoly = clone ::Const.Tactical.HitInfo;
            hitHoly.MV_PropertiesForUse <- crusader.getCurrentProperties();
            c.approx(M.getHolyMountMult(livingOnUndeadFlyer, M.getState(livingOnUndeadFlyer), slash, hitHoly), 1.25, 0.001, "Holy/Crusader deals 1.25x (+25%) vs airborne undead flying mount");
            F.landActor(livingOnUndeadFlyer, "reset", null, 0);
            c.approx(M.getHolyMountMult(livingOnUndeadFlyer, M.getState(livingOnUndeadFlyer), slash, hitHoly), 1.25, 0.001, "Holy/Crusader deals 1.25x (+25%) vs grounded undead flying mount");

            T.despawnUnit(crusader);
            T.despawnUnit(livingOnUndeadFlyer);
            T.despawnUnit(raised);
            T.despawnUnit(necro);
        });
        _next();
    }

    // -------------------------------------------------------------------------
    // #111: §7.7.5 UI Strings, Charge Preview Alerts, HitFactors, 87+ Brushes, 4-State Visuals & 720p/1080p/1440p DOM Geometry
    // -------------------------------------------------------------------------
    local function test_111_ui_strings_brushes_visuals_and_multires_hud( _arena, _next )
    {
        local c = T.newChecker();

        // 1. All 87+ P1 brushes exist & 4-state tactical visuals + layered hover offsets + world_state.onSerialize roundtrip!
        local FV = F.Visuals;
        local brushAudit = FV.probeAllFlightBrushes();
        c.eq(brushAudit.Missing.len(), 0, "all " + brushAudit.Total + " required P1 flight brushes exist (missing: " + (brushAudit.Missing.len() > 0 ? brushAudit.Missing[0] : "none") + ")");

        local ox = _arena.X + 2, oy = _arena.Y + 2;
        local visRider = spawnMountedFlyer("test_fly_heavy", "test_wing_barding_heavy", ::Const.Faction.Player, ox, oy, true, 130);
        FV.refreshActor(visRider, true);
        c.eq(visRider.getSprite("pale_mount_back").getBrush().Name, "pale_mount_back_test_fly_heavy_air", "airborne healthy mount back brush");
        c.eq(visRider.getSprite("pale_mount_armor_front").getBrush().Name, "pale_marmor_front_test_wing_barding_heavy_air", "airborne wing barding front brush");
        c.eq(visRider.getSprite(FV.ShadowSpriteID).Visible, true, "airborne rider ground shadow sprite visible");
        c.eq(visRider.getSpriteOffset(FV.ShadowSpriteID).Y, -8, "airborne ground shadow Y offset == -8");
        local lifted = visRider.getSpriteOffset("pale_mount_back").Y;
        c.ok(lifted>=13 && lifted<=30, "common hover lift stays within the headroom envelope");
        c.ok(visRider.getSpriteOffset("body").Y <= FV.RiderHoverCapY && visRider.getSpriteOffset("body").Y >= lifted, "airborne rider body Y coupled lift <= " + FV.RiderHoverCapY + " (got " + visRider.getSpriteOffset("body").Y + ")");

        // Airborne + Wing Injury -> _air_wingdmg
        M.getState(visRider).Record.Dur = 30;
        F.refreshWingInjury(visRider, true);
        FV.refreshActor(visRider, true);
        c.eq(visRider.getSprite("pale_mount_back").getBrush().Name, "pale_mount_back_test_fly_heavy_air_wingdmg", "airborne wing-injured mount brush");

        // Grounded + Wing Injury -> _wingdmg, shadow hidden, mount Y == 0
        F.landActor(visRider, "reset", null, 0);
        FV.refreshActor(visRider, true);
        c.eq(visRider.getSprite("pale_mount_back").getBrush().Name, "pale_mount_back_test_fly_heavy_wingdmg", "grounded wing-injured mount brush");
        c.eq(visRider.getSprite("pale_mount_armor_front").getBrush().Name, "pale_marmor_front_test_wing_barding_heavy", "grounded wing barding brush");
        c.eq(visRider.getSprite(FV.ShadowSpriteID).Visible, false, "grounded shadow hidden");

        // Grounded healthy -> base brush
        M.getState(visRider).Record.Dur = 130;
        F.refreshWingInjury(visRider, true);
        FV.refreshActor(visRider, true);
        c.eq(visRider.getSprite("pale_mount_back").getBrush().Name, "pale_mount_back_test_fly_heavy", "grounded healthy mount brush");

        // Solo flyer 4 states + +SoloHoverLiftY Y lift
        local visSolo = spawnSoloPlaceholder("pale_test_flyer_medium", ::Const.Faction.Enemy, ox + 4, oy);
        FV.refreshActor(visSolo, true);
        c.eq(visSolo.getSprite("body").getBrush().Name, "pale_test_flyer_medium_air", "solo flyer airborne brush");
        c.eq(visSolo.getSpriteOffset("body").Y, 34, "solo flyer airborne body Y lift == +" + FV.SoloHoverLiftY);
        visSolo.setHitpoints(::Math.max(1, (visSolo.getHitpointsMax() * 0.20).tointeger()));
        F.refreshWingInjury(visSolo, true);
        FV.refreshActor(visSolo, true);
        c.eq(visSolo.getSprite("body").getBrush().Name, "pale_test_flyer_medium_air_wingdmg", "solo flyer airborne wingdmg brush");
        F.landActor(visSolo, "reset", null, 0);
        FV.refreshActor(visSolo, true);
        c.eq(visSolo.getSprite("body").getBrush().Name, "pale_test_flyer_medium_wingdmg", "solo flyer grounded wingdmg brush");
        c.eq(visSolo.getSpriteOffset("body").Y, 0, "solo flyer grounded body Y == 0");

        // 2. UI Tooltip Strings, Charge Preview Alerts, HitFactors & M.riderLine!
        F.enterAirborne(visRider, { Instant = false, IsTakeOff = true, CooldownTurns = 2, Reason = "takeoff" });
        visRider.getSkills().add(::new("scripts/skills/perks/perk_footwork"));
        c.ok(tooltipHasText(querySkillTooltip(visRider, F.LandID), "刚起飞") || tooltipHasText(querySkillTooltip(visRider, F.LandID), "才能"), "locked pale_land tooltip explains 2-turn post-takeoff lock");
        c.ok(tooltipHasText(querySkillTooltip(visRider, "actives.footwork"), "在空中不能用"), "disabled airborne skill tooltip shows 在空中不能用");
        c.ok(tooltipHasText(querySkillTooltip(visRider, "actives.slash"), "只能打空中的目标"), "airborne melee weapon tooltip shows 现在在空中：只能打空中的目标");

        // Fly-Over obstacle tile tooltip: "能飞过，不能停"
        local obsTile = ::Tactical.getTileSquare(ox + 1, oy);
        obsTile.Type = ::Const.Tactical.TerrainType.Impassable;
        local prevSel = ::Tactical.State.m.SelectedSkillID;
        ::Tactical.State.m.SelectedSkillID = F.FlyOverID;
        local tileTip = [];
        visRider.getSkills().getSkillByID(F.FlyOverID).onQueryTileTooltip(obsTile, tileTip);
        ::Tactical.State.m.SelectedSkillID = prevSel;
        c.ok(tooltipHasText(tileTip, "能飞过，不能停"), "Fly-Over obstacle tile tooltip shows 能飞过，不能停");

        // Blocked dive preview on takeoff turn -> "本回合刚起飞，下回合才能俯冲"
        T.placeAt(visSolo, ox + 3, oy); // visSolo is grounded at (ox+3, oy), obsTile is Impassable at (ox+1, oy)
        T.ensureVisible(visRider, visSolo.getTile());
        local prevBlockedDive = U.buildChargePreview(visRider, visSolo.getTile());
        c.ok(prevBlockedDive != null && !prevBlockedDive.valid && prevBlockedDive.blockReason == "本回合刚起飞，下回合才能俯冲", "blocked takeoff-turn dive preview shows exact blockReason");

        // Unlock dive & equip spearwall on grounded target -> Charge Preview shows "俯冲", "飞越", "落点有矛墙，俯冲承伤 ×2.00"!
        F.getState(visRider).TakeOffRound = null;
        local grdSpear = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Enemy, ox + 3, oy + 1, false);
        T.equipLoadout(grdSpear, "scripts/items/weapons/fighting_spear", "scripts/items/shields/wooden_shield", "scripts/items/armor/linen_tunic", null);
        grdSpear.getSkills().add(::new("scripts/skills/effects/spearwall_effect"));
        local lineP = T.findStraightLine(_arena, 4);
        local liveDivePreview = null;
        if (lineP != null)
        {
            T.placeAt(visRider, lineP.Tiles[0].SquareCoords.X, lineP.Tiles[0].SquareCoords.Y);
            local waterTilesP = [];
            for (local dP = 0; dP < 6; ++dP)
            {
                if (!lineP.Tiles[0].hasNextTile(dP)) continue;
                local ntP = lineP.Tiles[0].getNextTile(dP);
                if (ntP.IsEmpty && ntP.ID != lineP.Tiles[2].ID)
                {
                    ntP.Type = ::Const.Tactical.TerrainType.DeepWater;
                    waterTilesP.push(ntP);
                }
            }
            T.placeAt(grdSpear, lineP.Tiles[3].SquareCoords.X, lineP.Tiles[3].SquareCoords.Y);
            T.ensureVisible(visRider, grdSpear.getTile());
            local chgPrevSk = visRider.getSkills().getSkillByID(M.ChargeID);
            chgPrevSk.m.PreferredLanding = lineP.Tiles[2].ID;
            liveDivePreview = U.buildChargePreview(visRider, grdSpear.getTile());
            c.ok(liveDivePreview != null && liveDivePreview.valid && liveDivePreview.skillName == "俯冲", "dive preview skillName == 俯冲");
            local alertDump = "";
            if (liveDivePreview != null && liveDivePreview.valid)
            {
                foreach (al in liveDivePreview.active.flightAlerts)
                    alertDump += al.text + " | ";
                U.markPlan(visRider, chgPrevSk.getPlan(grdSpear.getTile()), true);
            }
            chgPrevSk.m.PreferredLanding = null;
            c.ok(alertDump.find("飞越") != null && alertDump.find("深水") != null, "dive preview alerts summarize flown-over obstacle (" + alertDump + ")");
            c.ok(alertDump.find("×2.00") != null, "dive preview alerts warn of ×2.00 landing spearwall (" + alertDump + ")");
            foreach (wtP in waterTilesP)
                wtP.Type = ::Const.Tactical.TerrainType.FlatGround;
        }
        obsTile.Type = ::Const.Tactical.TerrainType.FlatGround;

        // HitFactors: airborne RDef -20, Wingspan Exposure +25%, Net Hitchance %, Giant Net Immune, Cross-layer melee block!
        local bowBro = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Player, ox, oy + 3, false);
        T.equipLoadout(bowBro, "scripts/items/weapons/hunting_bow", "scripts/items/ammo/quiver_of_arrows", "scripts/items/armor/linen_tunic", null);
        local enemyFlyer = spawnMountedFlyer("test_fly_medium", null, ::Const.Faction.Enemy, ox + 2, oy + 3, true);
        T.ensureVisible(bowBro, enemyFlyer.getTile());
        local hfBow = bowBro.getSkills().getSkillByID("actives.quick_shot").getHitFactors(enemyFlyer.getTile());
        c.ok(tooltipHasText(hfBow, "目标在空中：远程防御 −20") && tooltipHasText(hfBow, "展翼暴露：坐骑承伤 +25%"), "bow hit factors vs airborne rider show -20 RDef & +25% Wingspan Exposure");

        T.equipLoadout(bowBro, "scripts/items/weapons/arming_sword", "scripts/items/tools/throwing_net", "scripts/items/armor/linen_tunic", null);
        local hfMeleeCross = bowBro.getSkills().getSkillByID("actives.slash").getHitFactors(enemyFlyer.getTile());
        c.ok(tooltipHasText(hfMeleeCross, "目标在空中，近战够不到"), "ground melee hit factors vs airborne show 目标在空中，近战够不到");
        local hfNetAir = bowBro.getSkills().getSkillByID("actives.throw_net").getHitFactors(enemyFlyer.getTile());
        c.ok(tooltipHasText(hfNetAir, "对空投网命中率"), "throw_net hit factors vs airborne show 对空投网命中率 %");

        // M.riderLine: enemy low hover turns -> "快飞不动了"; own rider -> "还能滞空"
        M.getState(enemyFlyer).MountFat = M.getState(enemyFlyer).MountFatMax - 2;
        local enemyLine = M.riderLine(enemyFlyer);
        c.ok(enemyLine != null && enemyLine.find("快飞不动了") != null, "low-stamina airborne enemy riderLine shows 快飞不动了 (got: " + enemyLine + ")");
        local ownLine = M.riderLine(visRider);
        c.ok(ownLine != null && ownLine.find("还能滞空") != null, "own airborne riderLine shows 还能滞空 (got: " + ownLine + ")");

        // Flight skill & effect tooltips must not duplicate hover-turn / stance-lock / cost lines between native skill and flight_ui hooks.
        local countTipLines = function( _tip, _needles )
        {
            local n = 0;
            if (typeof _tip != "array") return 0;
            foreach (row in _tip)
            {
                if (typeof row != "table" || !("text" in row) || typeof row.text != "string") continue;
                foreach (k in _needles)
                {
                    if (row.text.find(k) != null) { ++n; break; }
                }
            }
            return n;
        };
        local toSk = visRider.getSkills().getSkillByID(F.TakeOffID);
        local toTip = toSk != null ? toSk.getTooltip() : [];
        c.eq(countTipLines(toTip, ["可滞空", "能滞空"]), 1, "pale_take_off tooltip states hover turns exactly once");
        c.eq(countTipLines(toTip, ["主动落地"]), 1, "pale_take_off tooltip states 2-turn land lock exactly once");
        c.eq(countTipLines(toTip, ["俯冲"]), 1, "pale_take_off tooltip states no-dive-this-turn exactly once");
        local landSk = visRider.getSkills().getSkillByID(F.LandID);
        local landTip = landSk != null ? landSk.getTooltip() : [];
        c.eq(countTipLines(landTip, ["姿态冷却", "不能再起飞", "姿态切换冷却"]), 1, "pale_land tooltip states 2-turn cooldown once");
        local foSk = visRider.getSkills().getSkillByID(F.FlyOverID);
        local foTip = foSk != null ? foSk.getTooltip() : [];
        c.eq(countTipLines(foTip, ["每格消耗", "每格坐骑疲劳", "每格疲劳"]), 1, "pale_fly_over tooltip states per-tile cost once");
        local puSk = bowBro.getSkills().getSkillByID(F.PassUnderID);
        local puTip = puSk != null ? puSk.getTooltip() : [];
        c.eq(countTipLines(puTip, ["行动点与疲劳"]), 1, "pale_pass_under tooltip states AP/fatigue calculation once");
        local airSoloSk = visSolo.getSkills().getSkillByID(F.AirborneID);
        local airSoloTip = airSoloSk != null ? airSoloSk.getTooltip() : [];
        c.eq(countTipLines(airSoloTip, ["不会因疲劳迫降", "不会力竭"]), 1, "solo flyer pale_airborne tooltip states no-exhaustion once");

        // 3. Live Coherent UI JS DOM Geometry Probe at 1280x720, 1920x1080, and 2560x1440!
        T.LastFlightHudReport <- null;
        local mbData = M.mountBarData(visRider);
        c.ok(mbData != null && ("flight" in mbData) && mbData.flight != null && mbData.flight.active == true, "M.mountBarData embeds active flight snapshot");

        local jsHandle = (::Tactical.State != null && ::Tactical.State.m.TacticalScreen != null) ? ::Tactical.State.m.TacticalScreen.m.JSHandle : null;
        c.ok(jsHandle != null, "TacticalScreen JSHandle available");
        local statsData = (::Tactical.TurnSequenceBar != null)
            ? ::Tactical.TurnSequenceBar.convertEntityToUIData(visRider)
            : { id = visRider.getID(), paleMount = mbData };
        if (typeof statsData == "table")
            statsData.paleMount <- mbData;
        if (jsHandle != null)
            jsHandle.asyncCall("cavTestProbeFlightHud", { statsData = statsData, mountBar = mbData, chargePreview = liveDivePreview });

        local polls = { N = 0 };
        local waitHud = null;
        waitHud = function( _tag )
        {
            if (T.LastFlightHudReport == null && polls.N < 40)
            {
                polls.N += 1;
                ::Time.scheduleEvent(::TimeUnit.Real, 50, waitHud, null);
                return;
            }
            local rep = T.LastFlightHudReport;
            c.ok(rep != null, "received cavTestProbeFlightHud callback from Coherent UI JS");
            if (rep != null)
            {
                c.eq(rep.ok, true, "JS multi-res Flight HUD geometry probe passed (error=" + rep.error + ")");
                c.eq(rep.badImages, 0, "0 broken/empty img src paths in Flight Bar / Mount Bar / Charge HUD (checked=" + rep.checkedImages + ")");
                c.eq(rep.resolutions.len(), 3, "probed all 3 target resolutions (1280x720, 1920x1080, 2560x1440)");
                foreach (r in rep.resolutions)
                {
                    c.eq(r.visible, true, r.label + " Flight Bar visible (h=" + r.flightH + ")");
                    c.eq(r.overlapStatus, false, r.label + " zero overlap with status effects row");
                    c.eq(r.overlapMountBar, false, r.label + " zero overlap with mount durability/fatigue bar");
                    c.eq(r.overlapSkills, false, r.label + " zero overlap with active skills bar");
                    c.eq(r.hudOverlapSkills, false, r.label + " zero overlap between Charge Preview HUD and active skills bar");
                }
            }

            T.despawnUnit(enemyFlyer);
            T.despawnUnit(bowBro);
            T.despawnUnit(grdSpear);
            T.despawnUnit(visSolo);
            T.despawnUnit(visRider);

            T.finishCase(111, "test_111_ui_strings_brushes_visuals_and_multires_hud", c);
            _next();
        };
        ::Time.scheduleEvent(::TimeUnit.Real, 60, waitHud, null);
    }

    local function test_174_delayed_bombs( _arena, _next )
    {
        T.caseRun(174, "test_174_delayed_bomb_layers", function(c)
        {
            local ox = _arena.X + 4, oy = _arena.Y + 3;
            local air = spawnMountedFlyer("royal_gryphon", null, ::Const.Faction.Enemy, ox, oy, true);
            local ground = T.spawnUnit("scripts/entity/tactical/enemies/bandit_thug", ::Const.Faction.Enemy, ox + 1, oy, false);
            local user = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Player, ox + 4, oy, false);
            T.ensureVisible(user, ground.getTile());
            T.ensureVisible(user, air.getTile());
            T.lightArena();
            foreach (u in [air, ground]) setExactHP(u, 300);
            local tile = air.getTile();
            foreach (row in [
                ["throw_acid_flask", "onApplyAcid", "applyAcid"],
                ["throw_holy_water", "onApplyEffect", "applyEffect"],
                ["rf_throw_grave_chill_bomb_skill", "onApply", "isActorValid"]
            ])
            {
                local sk = ::new("scripts/skills/actives/" + row[0]);
                user.getSkills().add(sk);
                local nAir = 0, nGround = 0;
                // Count actual recipients without applying a dozen persistent effects.
                sk[row[2]] <- function( u )
                {
                    if (F.isAirborne(u)) ++nAir;
                    else ++nGround;
                    return false;
                };
                ::Math.seedRandom(3652);
                foreach (target in [air, ground])
                {
                    nAir = 0;
                    nGround = 0;
                    for (local i = 0; i < 12; ++i)
                        sk[row[1]].call(sk, { Skill = sk, User = user, TargetTile = target.getTile() });
                    c.eq(nAir, target == air ? 12 : 0, row[0] + " intended air hits only");
                    c.eq(nGround, target == ground ? 12 : 0, row[0] + " intended ground hits only");
                }
            }
            foreach (row in [["acid_flask", "flask_single_air"], ["holy_water", "flask_single_air"], ["daze_bomb", "cross_layer_daze"], ["fire_bomb", "ground_only"], ["smoke_bomb", "ground_only"]])
            {
                local sling = ::new("scripts/skills/actives/rf_sling_" + row[0] + "_skill");
                c.eq(F.classifySkill(sling), row[1], "sling variant obeys " + row[1]);
            }

            local mortar = ::new("scripts/skills/actives/fire_mortar_skill");
            user.getSkills().add(mortar);
            mortar.m.AffectedTiles = [tile, ground.getTile()];
            local airHP = air.getHitpoints(), groundHP = ground.getHitpoints();
            mortar.onImpact(mortar);
            c.eq(air.getHitpoints(), airHP, "mortar misses airborne target");
            c.eq(air.getSkills().hasSkill("effects.shellshocked"), false, "mortar skipped airborne morale and shell shock");
            c.ok(ground.getHitpoints() < groundHP, "ground target damaged by mortar");
            c.eq(mortar.m.AffectedTiles.len(), 0, "impact cleanup complete");

            local fire = ::new("scripts/skills/actives/throw_fire_bomb_skill");
            user.getSkills().add(fire);
            local ah = air.getHitpoints(), gh = ground.getHitpoints();
            fire.onApply({ Skill = fire, User = user, TargetTile = ground.getTile() });
            c.eq(air.getHitpoints(), ah, "no direct ground flame damage to hovering rider");
            c.ok(ground.getHitpoints() < gh, "ground target still burns");
            c.ok(S.groundEffectKind(tile.Properties.Effect) == "fire", "ground beneath flyer caught fire");
            F.landActor(air, "active", null, 2);
            c.ok(air.getHitpoints() < ah, "landing on the burning tile triggers the fire");
            local hpAfterLanding = air.getHitpoints();
            F.landActor(air, "reset", null, 0);
            c.eq(air.getHitpoints(), hpAfterLanding, "resetting an already grounded actor does not repeat fire damage");
            c.eq(F.HiddenOccupiedTiles.len(), 0, "no hidden tile after callbacks");
            local center = ground.getTile();
            ::Tactical.Entities.removeTileEffect(center);
            for (local d = 0; d < 6; ++d)
                if (center.hasNextTile(d) && center.getNextTile(d).Properties.Effect != null)
                    ::Tactical.Entities.removeTileEffect(center.getNextTile(d));
            local mist = ::new("scripts/skills/actives/miasma_skill");
            user.getSkills().add(mist);
            mist.onUse(user, user.getTile());
            local gas = user.getTile().Properties.Effect;
            c.eq(S.groundEffectKind(gas), "miasma", "localized miasma is recognized");
            c.eq(gas.Applicable(user), false, "friendly gas spares living allies");
            c.eq(gas.Applicable(ground), true, "friendly gas still affects living enemies");
            local originalCallback = gas.Callback, calls = 0;
            gas.Callback = function( t, a ) { ++calls; };
            F.triggerLandingTileEffects(user);
            gas.Callback = originalCallback;
            c.eq(calls, 0, "immune landing skips the tile callback");
            center = user.getTile();
            ::Tactical.Entities.removeTileEffect(center);
            for (local d = 0; d < 6; ++d)
                if (center.hasNextTile(d) && center.getNextTile(d).Properties.Effect != null)
                    ::Tactical.Entities.removeTileEffect(center.getNextTile(d));
            foreach (u in [air, ground, user]) T.despawnUnit(u);
        });
        _next();
    }

    local function test_183_flight_companions( arena, next )
    {
        T.caseRun(183, "test_183_flight_accessories_release_and_recall", function(c)
        {
            local x = arena.X + 4, y = arena.Y + 3;
            local owner = spawnMountedFlyer("royal_gryphon", null, ::Const.Faction.Player, x, y, true);
            local foe = T.spawnUnit("scripts/entity/tactical/enemies/bandit_thug", ::Const.Faction.Enemy, x + 4, y, false);
            local tile = owner.getTile().getNextTile(2), inv = owner.getItems(), skills = owner.getSkills();
            local C = M.Coffins, ui = M.UI.Flight;
            local skel = ::BGP.NecroPet.Types["scripts/entity/tactical/bgp_undead/bgp_undead_skeleton_medium"];
            local types = [];
            for (local i = 95; i <= 109; ++i) types.push(i);
            types.push(skel);
            foreach (kind in types)
            {
                local tag = "Pet " + kind + " ";
                local it = ::new("scripts/items/accessory/wardog_item");
                it.setType(kind);
                if (kind == skel)
                {
                    local data = C.readData(it);
                    data.SelfRec = M.pack(M.newRecord("undead_gryphon", { SkipTraits = true }));
                    data.NativeRec = M.pack(M.newRecord("warhorse", { SkipTraits = true }));
                    data.Mode = "native";
                    data.Rides = true;
                    C.writeData(it, data);
                    c.eq(F.isFlyingCompanionItem(it), false, "spare flyer is not deployed");
                    data.Mode = "self";
                    data.Rides = false;
                    C.writeData(it, data);
                    c.eq(ui.isFlyingCompanionItem(it), false, "walking rider cannot be air dropped");
                    data.Rides = true;
                    C.writeData(it, data);
                }
                else it.m.Wounds = 50;
                inv.equip(it);
                owner.setActionPoints(9);
                owner.setFatigue(0);
                local unleash = skills.getSkillByID("actives.unleash_companion");
                local leash = skills.getSkillByID("actives.leash_companion");
                T.ensureVisible(owner, tile);
                c.ok(ui.isFlyingCompanionItem(it) && unleash.isUsable(), tag + "visible and usable aloft");
                c.ok(unleash.onVerifyTarget(owner.getTile(), tile), tag + "legal destination");
                c.ok(unleash.onUse(owner, tile), tag + "release");
                local pet = tile.getEntity(), id = pet.getID();
                c.eq(F.isAirborne(pet), true, tag + "no false wing injury at 50% HP");
                c.eq(M.isMounted(pet), kind == skel, tag + "actual mount selection");
                if (kind != skel)
                {
                    c.eq(pet.getHitpoints(), ::Math.floor(pet.getHitpointsMax() / 2.0).tointeger(), tag + "wounds applied once");
                    // Crows, vampiric bats and frost ravens are already undead before binding.
                    local undead = kind >= ::Const.Companions.TypeList.PaleBarrowCrows;
                    c.eq(pet.getSkills().hasSkill("effects.bgp_bound_restraint"), undead, tag + "bound restraint");
                    c.eq(pet.getSkills().hasSkill("effects.ac_tamed_restraint"), !undead, tag + "tamed restraint");
                }
                if (kind == 98 || kind == 107 || kind == skel)
                {
                    F.landActor(owner, "active", null, 2);
                    c.ok(leash.onVerifyTarget(owner.getTile(), tile), tag + "ground to air leash");
                    F.enterAirborne(owner, { Instant = true });
                    F.applyEagleMark(pet, foe);
                    if (kind != skel)
                    {
                        pet.setHitpoints(::Math.floor(pet.getHitpointsMax() * 0.30));
                        F.refreshWingInjury(pet, true);
                    }
                    else M.getState(pet).MountFat = 37;
                }
                else if (kind == 109)
                {
                    F.landActor(pet, "active", null, 2);
                    F.ensureState(pet).ScavengeUses = 1;
                    c.ok(leash.onVerifyTarget(owner.getTile(), tile), "air to ground leash");
                }
                pet.setFatigue(32);
                local hp = pet.getHitpoints();
                c.ok(leash.onUse(owner, tile), tag + "leash");
                c.ok(!(id in F.Aloft), tag + "removed from airborne index");
                c.ok(!foe.getSkills().hasSkill(F.EagleMarkedID), tag + "no stale eagle mark");
                if (kind == 98 || kind == 107 || kind == 109 || kind == skel)
                {
                    // Check the callback independently of AC's once-per-combat use limit.
                    c.ok(unleash.isUsed(), tag + "use limit still applies");
                    c.ok(unleash.onUse(owner, tile), tag + "re-entry callback");
                    local back = tile.getEntity();
                    c.eq(back.getHitpoints(), hp, tag + "no percentage round-trip drift");
                    c.eq(back.getFatigue(), 32, tag + "actor fatigue survives");
                    if (kind == skel)
                        c.eq(M.getState(back).MountFat, 37, tag + "separate mount fatigue survives");
                    else
                    {
                        c.eq(F.isAirborne(back), false, tag + "grounded on re-entry");
                        if (kind == 109)
                        {
                            c.eq(F.getStanceCooldownLeft(back), 2, "cooldown survives recall");
                            c.eq(F.getState(back).ScavengeUses, 1, "scavenge count survives recall");
                        }
                        else c.ok(F.hasWingInjury(back), tag + "injured wings survive recall");
                    }
                    leash.onUse(owner, tile);
                }
                inv.unequip(it);
                skills.update();
            }
            T.despawnUnit(foe);
            T.despawnUnit(owner);
        });
        next();
    }

    local function test_185_undead_flight_guard( arena, next )
    {
        T.caseRun(185, "test_185_undead_flyer_guard_revival", function(c)
        {
            local x = arena.X + 4, y = arena.Y + 3, champ = ::BGP.Champion;
            local owner = T.spawnUnit("scripts/entity/tactical/player", ::Const.Faction.Player, x, y, false);
            owner.setStartValuesEx(["bgp_necromancer_background"], false);
            local sc = owner.getSkills(), inv = owner.getItems(), tile = owner.getTile().getNextTile(2);
            sc.add(::new("scripts/skills/perks/perk_bgp_necro_undying_champion"));
            if (!sc.hasSkill("background.bgp_necromancer"))
                sc.add(::new("scripts/skills/backgrounds/bgp_necromancer_background"));
            c.eq(M.bodyMass(owner),20,"necromancer body mass");
            local old = inv.getItemAtSlot(::Const.ItemSlot.Accessory);
            if (old != null) inv.unequip(old);
            local it = ::new("scripts/items/accessory/wardog_item");
            it.setType(::Const.Companions.TypeList.BGP_wild_eagle);
            inv.equip(it);
            T.ensureVisible(owner, tile);
            sc.getSkillByID("actives.unleash_companion").onUse(owner, tile);
            local pet = tile.getEntity(), oid = owner.getID(), pid = pet.getID();
            c.ok(champ.shouldKeepPet(pet), "pet belongs to a living Undying Champion");
            pet.kill(null, null, ::Const.FatalityType.None, true);
            c.ok(inv.getItemAtSlot(::Const.ItemSlot.Accessory) == it && it.m.BGP_GuardDown, "kept actual accessory");
            c.ok(oid in champ.PendingRevives, "waiting for next round");
            c.eq(champ.tryAutoRevive(owner), false, "cannot auto-revive in the death round");
            local getRound = ::Time.getRound, now = getRound(), fault = null;
            ::Time.getRound = function() { return now + 1; };
            try { c.ok(champ.tryAutoRevive(owner), "actual auto-revive succeeds"); } catch (e) { fault = e; }
            ::Time.getRound = getRound;
            if (fault != null) throw fault;
            local revived = tile.getEntity();
            c.ok(revived.getID() != pid && champ.isGuard(revived), "new actor keeps the guard role");
            c.ok(!it.m.BGP_GuardDown && !(oid in champ.PendingRevives), "pending guard cleared");
            c.ok(F.isFlyer(revived) && !F.isAirborne(revived), "revived guard starts on foot");
            c.ok(!(revived.getID() in F.Aloft), "no airborne index for revived guard");
            c.eq(revived.getSkills().hasSkill(F.WingInjuryID), F.calcShouldHaveWingInjury(revived), "wing status reflects revived HP");
            T.despawnUnit(revived);
            T.despawnUnit(owner);
        });
        next();
    }

    local function test_179_visible_flight_effects( _arena, _next )
    {
        T.caseRun(179, "test_179_visible_flight_effects", function(c)
        {
            local x = _arena.X + 3, y = _arena.Y + 3;
            local actor = spawnMountedFlyer("royal_gryphon", null, ::Const.Faction.Player, x, y);
            local a = actor.getTile(), path = [];
            T.revealArena(x, y, 7);
            T.lightArena();
            foreach (dx in [1, 2, 3]) path.push(::Tactical.getTileSquare(x + dx, y));
            foreach (tile in [a, path[0], path[1], path[2]]) T.ensureVisible(actor, tile);
            local z = path[2], saved = [], original = F.isFXEnabled, error = null;
            local calls = 0, flights = [], marks = [], dust = 0, sparks = 0, scorch = 0;
            local watch = function( key )
            {
                local old = ::Tactical[key];
                saved.push([key, old]);
                ::Tactical[key] = function(...)
                {
                    ++calls;
                    if (key == "spawnParticleEffect")
                    {
                        if (vargv[1].find("pale_fx_dive_trail") != null) marks.push(vargv[3]);
                        if (vargv[1].find("pale_cfx_ember") != null && vargv[3] > 0) ++sparks;
                        if (vargv[1].find("dust_01") != null || vargv[1].find("dust_light_01") != null) ++dust;
                    }
                    if (key == "spawnSpriteEffect" && vargv[0] == "pale_fx_flamewing_ground_scorch") ++scorch;
                    vargv.insert(0, this);
                    local ret = old.acall(vargv);
                    if (key == "spawnProjectileEffect") flights.push(ret);
                    return ret;
                };
            };
            try
            {
                foreach (key in ["spawnParticleEffect", "spawnSpriteEffect", "spawnProjectileEffect"]) watch(key);
                F.isFXEnabled = function() { return false; };
                local plan = { ChargeMode = "dive", Path = path, Landing = z, Distance = path.len() };
                foreach (key in ["flamewing_breath", "bone_dragon_breath", "wyvern_spit", "vulture_ember",
                    "bat_shriek", "frost_raven_cry", "crows_blind", "eagle_mark", "gargoyle_petrify", "wing_buffet_takeoff"])
                    S.playFlightSkillFX(key, a, z, { Tiles = path, TargetLayerAir = false });
                F.Visuals.spawnStanceFX(actor, true);
                F.fire("dive_start", { Actor = actor, Plan = plan });
                M.spawnChargeDust({ Tiles = path, ChargeMode = "air" });
                c.eq(calls, 0, "FX setting also suppresses airborne projectiles, stance and charge trails");
                F.isFXEnabled = function() { return true; };
                S.playFlightSkillFX("flamewing_breath", a, z, { Tiles = path, TargetLayerAir = true });
                c.eq(scorch, 0, "no air-to-air ground decals");
                c.eq(flights.len(), 3, "one real jet per visible cone tile");
                c.ok(flights[0] > 0 && flights[2] > flights[0], "engine reports a longer flight to a distant target");
                c.eq(sparks, 3, "delayed bursts on all three tiles");
                F.fire("dive_start", { Actor = actor, Plan = plan });
                c.eq(marks.len(), 3, "dive crosses three hexes");
                c.ok(marks[0] < marks[1] && marks[1] < marks[2], "light trails advance along the path");
                c.eq(dust, 0, "no ground dust at altitude");
                F.Visuals.spawnStanceFX(actor, true, true);
                c.ok(dust > 0, "ground impact kicks up dust");
                local hidden = { IsVisibleForPlayer = false };
                local n = flights.len();
                S.playFlightSkillFX("wyvern_spit", hidden, z);
                S.playFlightSkillFX("vulture_ember", a, hidden);
                c.eq(flights.len(), n, "projectiles do not reveal hidden endpoints");
            }
            catch (e) { error = e; }
            F.isFXEnabled = original;
            foreach (pair in saved) ::Tactical[pair[0]] = pair[1];
            T.despawnUnit(actor);
            if (error != null) throw error;
        });
        _next();
    }

    local function test_180_fire_skills( _arena, _next )
    {
        T.caseRun(180, "test_180_terrain_fire_and_air_targets", function(c)
        {
            local x = _arena.X + 3, y = _arena.Y + 3;
            local air = spawnMountedFlyer("royal_gryphon", null, ::Const.Faction.Enemy, x, y);
            local ground = T.spawnUnit("scripts/entity/tactical/enemies/bandit_thug", ::Const.Faction.Enemy, x + 1, y, false);
            local user = spawnMountedFlyer("ash_vulture", null, ::Const.Faction.Player, x + 3, y);
            foreach (u in [ground, air]) setExactHP(u, 350);
            local a = air.getTile(), g = ground.getTile(), empty = ::Tactical.getTileSquare(x, y + 1);
            local fire = ::new("scripts/skills/actives/pale_flamewing_breath");
            user.getSkills().add(fire);
            local seen = [];
            fire.attackEntity <- function( u, victim, allow = true ) { seen.push(victim.getID()); return true; };
            fire.getAffectedTiles <- function( o, t ) { return [g, a, empty]; };
            local saveFX = F.isFXEnabled, err = null;
            F.isFXEnabled = function() { return false; };
            try
            {
                local ah = air.getHitpoints(), gh = ground.getHitpoints();
                c.ok(fire.onUse(user, g), "cast on the ground");
                c.eq(seen.len(), 1, "no splash on a flyer");
                c.eq(seen[0], ground.getID(), "ground target attacked");
                c.eq(air.getHitpoints(), ah, "native immediate fire spares flyers");
                c.ok(ground.getHitpoints() < gh, "native fire affects a ground occupant");
                foreach (tile in [g, a, empty])
                {
                    c.eq(S.groundEffectKind(tile.Properties.Effect), "fire", "ground under the cone burns with FX off");
                    if (tile.Properties.Effect != null) ::Tactical.Entities.removeTileEffect(tile);
                }
                seen.clear();
                fire.onUse(user, a);
                c.eq(seen.len(), 1, "one air target");
                c.eq(seen[0], air.getID(), "air target attacked");
                foreach (tile in [g, a, empty]) c.eq(tile.Properties.Effect, null, "air cone leaves no ground fire");
                foreach (name in ["pale_vulture_ember", "pale_mount_vulture_ember"])
                {
                    local ember = user.getSkills().getSkillByID("actives." + name);
                    if (ember == null)
                    {
                        ember = ::new("scripts/skills/actives/" + name);
                        user.getSkills().add(ember);
                    }
                    local hit = false;
                    ember.attackEntity <- function( u, victim, allow = true ) { return hit; };
                    c.eq(ember.onUse(user, g), false, name + " misses");
                    c.eq(g.Properties.Effect, null, name + " miss leaves no fire");
                    hit = true;
                    c.ok(ember.onUse(user, a), name + " hits in the air");
                    c.eq(a.Properties.Effect, null, name + " air hit leaves no fire");
                    c.ok(ember.onUse(user, g), name + " hits on the ground");
                    c.eq(S.groundEffectKind(g.Properties.Effect), "fire", name + " ground hit ignites");
                    if (g.Properties.Effect != null) ::Tactical.Entities.removeTileEffect(g);
                }
            }
            catch (e) { err = e; }
            F.isFXEnabled = saveFX;
            foreach (u in [ground, air, user]) T.despawnUnit(u);
            if (err != null) throw err;
        });
        _next();
    }

    local function test_171_same_layer_neighbors( _arena, _next )
    {
        T.caseRun(171, "test_171_same_layer_neighbors", function(c)
        {
            local ox = _arena.X + 2, oy = _arena.Y + 2;
            local bro = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Player, ox, oy, false);
            local ally = spawnMountedFlyer("pegasus", null, ::Const.Faction.Player, ox + 1, oy, true);
            foreach (actor in [bro, ally])
                T.equipLoadout(actor, "scripts/items/weapons/fighting_spear", "scripts/items/shields/wooden_shield", "scripts/items/armor/linen_tunic", null);
            local ensure = function( path )
            {
                local obj = ::new(path), id = obj.getID(), sc = bro.getSkills();
                if (!sc.hasSkill(id)) sc.add(obj);
                return sc.getSkillByID(id);
            };
            local use = ensure("scripts/skills/actives/rf_cover_ally_skill");
            local str = ensure("scripts/skills/perks/perk_rf_strength_in_numbers");
            local ph = ensure("scripts/skills/perks/perk_rf_phalanx");
            T.ensureVisible(bro, ally.getTile());
            T.revealArena(ox, oy, 8);
            T.lightArena();
            bro.setActionPoints(9);
            foreach (air in [true, false])
            {
                if (!air) F.landActor(ally, "reset", null, 0);
                bro.getSkills().update();
                ally.getSkills().update();
                c.eq(str.getSkillBonus(), air ? 0 : str.m.SkillBonus, "strength counts actual same-layer neighbor");
                c.eq(str.getResolveBonus(), air ? 0 : str.m.ResolveBonus, "resolve counts actual same-layer neighbor");
                c.eq(ph.getAllyCount(), air ? 0 : 1, "phalanx ignores cross-layer spear and shield");
                c.eq(use.isUsable(), !air, "cover enabled only with same-layer allies");
                c.eq(use.onVerifyTarget(bro.getTile(), ally.getTile()), !air, "cover target legality");
            }
            c.eq(use.onUse(bro, ally.getTile()), true, "grounded cover is applied");
            c.ok(bro.getSkills().hasSkill("effects.rf_covering_ally") && ally.getSkills().hasSkill("effects.rf_covered_by_ally"), "paired cover established");
            F.enterAirborne(ally, { Instant = true, IsTakeOff = false, CooldownTurns = 0, Reason = "battle_start" });
            c.eq(F.isAirborne(ally), true, "recipient took off");
            c.eq(bro.getSkills().hasSkill("effects.rf_covering_ally"), false, "provider malus removed on layer change");
            c.eq(ally.getSkills().hasSkill("effects.rf_covered_by_ally"), false, "recipient bonus removed on layer change");
            c.eq(ally.getSkills().hasSkill("actives.rf_move_under_cover"), false, "granted move removed");
            T.despawnUnit(bro);
            T.despawnUnit(ally);
        });
        _next();
    }

    local function test_173_aloft_knock_out( _arena, _next )
    {
        T.caseRun(173, "test_173_aloft_knock_out", function(c)
        {
            local ox = _arena.X + 3, oy = _arena.Y + 3;
            local att = spawnMountedFlyer("pegasus", null, ::Const.Faction.Enemy, ox, oy, true);
            T.equipLoadout(att, "scripts/items/weapons/bludgeon", null, "scripts/items/armor/linen_tunic", null);
            att.getBaseProperties().MeleeSkill = 500;
            local atk = att.getSkills().getSkillByID("actives.knock_out");
            atk.m.StunChance = 100;
            T.revealArena(ox, oy, 8);
            foreach (part in [::Const.BodyPart.Head, ::Const.BodyPart.Body])
            {
                local head = part == ::Const.BodyPart.Head;
                att.getBaseProperties().HitChance[::Const.BodyPart.Head] = head ? 100 : 0;
                att.getBaseProperties().HitChance[::Const.BodyPart.Body] = head ? 0 : 100;
                att.setActionPoints(9);
                att.setFatigue(0);
                att.getSkills().update();
                local victim = spawnMountedFlyer("royal_gryphon", null, ::Const.Faction.Player, ox + 1, oy, true);
                setExactHP(victim, 250);
                victim.setActionPoints(9);
                local received = victim.onDamageReceived, actual = -1;
                victim.onDamageReceived <- function( _user, _skill, _hit )
                {
                    if (_skill != null) actual = _hit.BodyPart;
                    return received.call(this, _user, _skill, _hit);
                };
                T.ensureVisible(victim, att.getTile());
                T.ensureVisible(att, victim.getTile());
                T.lightArena();
                ::Math.seedRandom(4242);
                c.eq(atk.use(victim.getTile()), true, "real mace skill hit");
                c.eq(actual, part, "observed weapon impact on requested body part");
                c.eq(F.isAirborne(victim), head, "only the head hit keeps the rider aloft");
                c.eq(victim.getSkills().hasSkill(F.RiderStunnedAloftID), head, "head hit leaves only the rider stunned");
                c.eq(victim.getSkills().hasSkill("effects.stunned"), !head, "body hit applies full stun");
                c.eq(victim.getActionPoints(), head ? 9 : 0, "head stun preserves remaining AP");
                c.eq(victim.getID() in F.LastHitBodyPart, false, "body part does not leak into subsequent actions");
                T.despawnUnit(victim);
            }
            T.despawnUnit(att);
        });
        _next();
    }

    local function test_167_mounted_dive_effects( arena, _next )
    {
        T.caseRun(167, "test_167_mounted_dive_effects", function(c)
        {
            local foe = T.spawnUnit("scripts/entity/tactical/enemies/bandit_thug", ::Const.Faction.Enemy, arena.X + 4, arena.Y + 3, false);
            local undead = T.spawnUnit("scripts/entity/tactical/enemies/zombie", ::Const.Faction.Enemy, arena.X + 2, arena.Y + 3, false);
            local old = M.Battle.Charge;
            foreach (mid in ["bone_dragon", "nether_bone_wyvern", "sanctum_gryphon", "sanctum_pegasus", "frost_eagle_mount", "vampiric_bat_mount"])
            {
                // A diving rider is already on the ground by the weapon phase.
                local rider = spawnMountedFlyer(mid, null, ::Const.Faction.Player, arena.X + 3, arena.Y + 3, false);
                local skills = rider.getSkills(), atk = M.getChargeAttack(rider);
                local charge = { Rider = rider, State = M.getState(rider), Target = mid == "sanctum_pegasus" ? undead : foe,
                    Phase = "weapon", ChargeMode = "ground", Ram = { Total = 10 }, PincerTier = 0,
                    Repelled = false, Trample = 0, Blocked = false, WeaponHit = true };
                local hp = rider.getHitpointsMax() - 18;
                rider.setHitpoints(hp);
                M.Battle.Charge = charge;
                local oldR = undead.getCurrentProperties().RangedSkill, oldM = undead.getCurrentProperties().MeleeSkill;
                local ground = skills.buildPropertiesForUse(atk, charge.Target);
                foreach (mode in ["ground", "air", "dive"])
                {
                    charge.ChargeMode = mode;
                    local props = skills.buildPropertiesForUse(atk, charge.Target);
                    local dive = mode == "dive";
                    local mult = !dive ? 1.0 : mid == "bone_dragon" ? 1.20 : mid == "nether_bone_wyvern" || mid == "sanctum_gryphon" ? 1.15 : 1.0;
                    local label = mid + "/" + mode;
                    c.approx(props.DamageArmorMult, ground.DamageArmorMult * mult, 0.001, label + " weapon armor damage");
                    c.approx(props.DamageTotalMult, ground.DamageTotalMult * (dive && mid == "sanctum_pegasus" ? 1.10 : 1.0), 0.001, label + " undead damage");
                    M.emit("charge.hit", { Charge = charge });
                    M.emit("charge.end", { Charge = charge });
                    undead.getSkills().update();
                    c.eq(rider.getHitpoints() - hp, dive && mid == "vampiric_bat_mount" ? 10 : 0, label + " heal");
                    if (mid == "nether_bone_wyvern")
                        c.eq(foe.getSkills().hasSkill("effects.pale_wyvern_poison"), dive, label + " poison");
                    if (mid == "frost_eagle_mount")
                        c.eq(foe.getSkills().hasSkill("effects.pale_frost_unbalance"), dive, label + " frost");
                    if (mid == "sanctum_gryphon")
                    {
                        c.eq(undead.getCurrentProperties().MeleeSkill - oldM, dive ? -10 : 0, label + " melee penalty");
                        c.eq(undead.getCurrentProperties().RangedSkill - oldR, dive ? -10 : 0, label + " ranged penalty");
                        if (dive)
                        {
                            M.emit("charge.end", { Charge = charge });
                            M.Content.applyMountStatus(undead, "mount_holy_charge");
                            undead.getSkills().update();
                            c.eq(undead.getCurrentProperties().MeleeSkill - oldM, -10, "holy dive and unicorn share one slot");
                        }
                    }
                }
                M.Battle.Charge = old;
                T.despawnUnit(rider);
            }
            T.despawnUnit(foe);
            T.despawnUnit(undead);
            foreach (row in [["crude_wyvern_barding", 1.0, 0.85], ["bone_wyvern_barding", 0.8, 0.8], ["nether_wyvern_barding", 0.75, 0.75]])
            {
                c.approx(M.spearReactionMult(M.Armors[row[0]], false), row[1], 0.001, row[0] + " ground guard");
                c.approx(M.spearReactionMult(M.Armors[row[0]], true), row[2], 0.001, row[0] + " dive guard");
            }
        });
        _next();
    }

    T.registerGroup(mod, "g11", {
        Title = "P1 Flight Engine: Stances, V4.0 Hover Fatigue, Layering, Crash Falls, 4-Quadrant Charge, Anti-Air, FlyOver/PassUnder, Raise/Holy & UI",
        Kind = "world",
        Scenario = "scenario.pale_sovereign",
        Seed = "CAVTESTG11",
        OnWorld = function( _ws, _done )
        {
            T.addCleanupHook(cleanupFlightTestPlaceholders);
            installFlightTestPlaceholders();
            test_101_default_off_and_msu_settings(_ws);
            test_102_camp_ui_37_mounts_and_live_hover_preview(_ws);

            local dummySpec = clone ::Const.World.Spawn.Troops.BanditThug;
            dummySpec.Faction <- ::Const.Faction.Enemy;
            dummySpec.Variant <- 0;
            T.startFlatCombat(_ws, "CavTest_G11", [dummySpec], function( _ts )
            {
                local arena = T.prepareFlatArena(12, 8);
                T.runSeq([
                    function(next) { test_103_stance_lifecycle_locks_and_takeoff(arena, next); },
                    function(next) { test_104_v4_fatigue_recover_and_forced_landing(arena, next); },
                    function(next) { test_105_layering_zoc_aoe_and_perks(arena, next); },
                    function(next) { test_171_same_layer_neighbors(arena, next); },
                    function(next) { test_106_crash_falls_6_scenarios_and_stun_sleep(arena, next); },
                    function(next) { test_173_aloft_knock_out(arena, next); },
                    function(next) { test_174_delayed_bombs(arena, next); },
                    function(next) { test_180_fire_skills(arena, next); },
                    function(next) { test_179_visible_flight_effects(arena, next); },
                    function(next) { test_183_flight_companions(arena, next); },
                    function(next) { test_185_undead_flight_guard(arena, next); },
                    function(next) { test_107_unified_4quadrant_charge_spectral_and_wheel(arena, next); },
                    function(next) { test_167_mounted_dive_effects(arena, next); },
                    function(next) { test_108_antiair_wingspan_nets_eagle_vulture_and_fire(arena, next); },
                    function(next) { test_109_movement_flyover_backfill_passunder_and_vision(arena, next); },
                    function(next) { test_110_raise_dead_completeness_and_holy_undead_flyers(arena, next); },
                    function(next) { test_111_ui_strings_brushes_visuals_and_multires_hud(arena, next); }
                ], function()
                {
                    cleanupFlightTestPlaceholders();
                    _done(_ts);
                });
            });
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
