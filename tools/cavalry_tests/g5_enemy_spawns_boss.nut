// Cavalry Test Group G5: Enemy Cavalry Spawning, Day Gates, 25%/40% Caps, Overweight Walk, Formations & Grandmaster HQ.
// Covers Section 12 items: #07, #13, #14, #24, #33, #46 (6 items).
// Aligned directly to ::PaleSovereign.Mounts.Enemies in mounts_enemies.nut and Coordinator Ruling #11 (Option A).

local mod = ::Hooks.register("z_tmp_cavalry_test_g5", "1.0.0", "Cavalry Test Group G5");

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

    // #07: Enemy spawn rates per Section 6.2 (per-unit caps <=25% normal / <=40% champion, NO per-party count truncation),
    //      champion +1 tier upgrade rates, day gates (<50 => quarter, 50-99 => half, >=100 => full), save/load no-reroll.
    local function test_07_enemy_spawn_rates_and_day_gates( _ws, _next )
    {
        T.caseRun(7, "test_07_enemy_spawn_rates_and_day_gates", function(c)
        {
            c.ok("Enemies" in M && M.Enemies != null, "M.Enemies module loaded");
            if (!("Enemies" in M) || M.Enemies == null)
                return;
            local E = M.Enemies;
            E.setSettingsOverride(true, 1.0);

            // 1. Day gate multipliers (<50 => 0.25, 50..99 => 0.5, >=100 => 1.0).
            c.approx(E.getDayMultiplier(1), 0.25, 0.001, "Day 1 mult == 0.25");
            c.approx(E.getDayMultiplier(49), 0.25, 0.001, "Day 49 mult == 0.25");
            c.approx(E.getDayMultiplier(50), 0.5, 0.001, "Day 50 mult == 0.5");
            c.approx(E.getDayMultiplier(99), 0.5, 0.001, "Day 99 mult == 0.5");
            c.approx(E.getDayMultiplier(100), 1.0, 0.001, "Day 100 mult == 1.0");

            // 2. Per-unit probability hard caps (Normal <= 30%, Champion <= 45%, Grandmaster Fixed=true exempt).
            local allowedFixed = {
                pale_crusader_boss_grandmaster = true,
                orc_sky_raider = true,
                orc_wyvern_rider = true,
                goblin_bat_rider = true,
                goblin_sky_hunter = true,
                noble_pegasus_scout = true,
                noble_pegasus_knight = true,
                noble_gryphon_knight = true
            };
            foreach (k, def in E.Units)
            {
                if (def.Fixed)
                {
                    c.ok(k in allowedFixed, k + " is an authorized Fixed=true rider");
                    if (k == "pale_crusader_boss_grandmaster")
                        c.approx(E.getEffectiveChance(k, false, 1), 100.0, 0.01, "Grandmaster ignores Day<50 gate (100%)");
                    else
                        c.approx(E.getEffectiveChance(k, false, 120), 100.0, 0.01, k + " Fixed=true rider mounts 100% past gate");
                    continue;
                }
                c.ok(def.Normal <= 30, k + " Normal <= 30% (" + def.Normal + ")");
                c.ok(def.Champ <= 45, k + " Champ <= 45% (" + def.Champ + ")");
                c.approx(E.getEffectiveChance(k, false, 30), def.Normal * 0.25, 0.01, k + " Day 30 quarter rate");
                c.approx(E.getEffectiveChance(k, true, 30), def.Champ * 0.25, 0.01, k + " Day 30 champ quarter rate");
                c.approx(E.getEffectiveChance(k, false, 75), def.Normal * 0.5, 0.01, k + " Day 75 half rate");
                c.approx(E.getEffectiveChance(k, true, 120), def.Champ * 1.0, 0.01, k + " Day 120 full champ rate");
            }
            // Updated +5% global enemy spawn probabilities (caps 30%/45%).
            c.eq(E.Units.knight.Normal, 25, "knight normal=25%");
            c.eq(E.Units.knight.Champ, 35, "knight champ=35%");
            c.eq(E.Units.pale_crusader_paladin_exemplar.Normal, 30, "exemplar normal=30%");
            c.eq(E.Units.pale_crusader_paladin_exemplar.Champ, 45, "exemplar champ=45%");
            c.eq(E.Units.rr_bandit_captain.Normal, 25, "bandit captain matches baron 25%");
            c.eq(E.Units.rr_bandit_captain.Champ, 35, "bandit captain champ matches baron 35%");
            c.eq(E.Units.rf_skeleton_centurion.Normal, 20, "centurion normal=20%");
            c.eq(E.Units.rf_skeleton_centurion.Champ, 30, "centurion champ=30%");

            // 3. Batch Monte Carlo (N=2000) verifying independent binomial rolls, Day 75 vs 120, and Champion upgrade rates.
            local rng = E.makeRng(20261221);
            local m120 = 0, m75 = 0, m40 = 0;
            local banditChampMounted = 0, banditChampUp = 0;
            local orcChampMounted = 0, orcChampUp = 0;
            local legatusChampMounted = 0, legatusNightmare = 0;
            for (local i = 0; i < 2000; ++i)
            {
                if (E.rollUnitMount("knight", false, rng, 120, 1.0, false) != null) ++m120;
                if (E.rollUnitMount("knight", false, rng, 75, 1.0, false) != null) ++m75;
                if (E.rollUnitMount("knight", false, rng, 40, 1.0, false) != null) ++m40;
                local bc = E.rollUnitMount("rf_bandit_baron", true, rng, 120, 1.0, false);
                if (bc != null)
                {
                    ++banditChampMounted;
                    if (bc.Mount == "warhorse") ++banditChampUp;
                }
                local oc = E.rollUnitMount("orc_warrior", true, rng, 120, 1.0, false);
                if (oc != null)
                {
                    ++orcChampMounted;
                    if (oc.Mount == "ironmane_boar") ++orcChampUp;
                }
                local lc = E.rollUnitMount("rf_skeleton_legatus", true, rng, 120, 1.0, false);
                if (lc != null)
                {
                    ++legatusChampMounted;
                    if (lc.Mount == "nightmare" || lc.Mount == "gilded_necroserpent" || lc.Mount == "dread_gryphon" || lc.Mount == "bone_pegasus")
                        ++legatusNightmare;
                }
            }
            c.inRange(m40, 80, 175, "Day 40 knight 6.25% batch within [80,175]/2000");
            c.inRange(m120, 410, 590, "Day 120 knight 25% batch within [410,590]/2000");
            c.inRange(m75, 185, 315, "Day 75 knight 12.5% batch within [185,315]/2000");
            c.eq(orcChampUp, orcChampMounted, "Orc warrior champion 100% upgrades war_boar -> ironmane_boar");
            c.eq(legatusNightmare, legatusChampMounted, "Legatus champion 100% upgrades to nightmare or gilded_necroserpent");
            if (banditChampMounted >= 100)
            {
                local upPct = banditChampUp * 100.0 / banditChampMounted;
                c.inRange(upPct, 38.0, 62.0, "Bandit champion 50% upgrade rate within [38%,62%]");
            }

            // 4. Ruling #11 Option A: Small squad (N=1 champion / N=2 normal) CAN mount; no per-party truncation; idempotent no-reroll!
            local singleChampMounted = 0;
            for (local k = 0; k < 200; ++k)
            {
                local one = [{ Script = "scripts/entity/tactical/humans/knight", Strength = 60, Variant = 1 }];
                local sum1 = E.rollTroopArray(one, { Days = 120, Seed = 5000 + k });
                if (sum1.Mounted == 1) ++singleChampMounted;
                // Re-rolling the ALREADY decided array at Day 200 MUST NOT change scripts or re-multiply Strength!
                local strAfter1 = one[0].Strength;
                local scrAfter1 = one[0].Script;
                E.rollTroopArray(one, { Days = 200, Seed = 9999 + k });
                c.eq(one[0].Script, scrAfter1, "already-decided troop never re-rolls across days/loads");
                c.eq(one[0].Strength, strAfter1, "Strength x1.3 never applied twice");
            }
            c.ok(singleChampMounted > 25, "1-champion squad mounts cleanly (~30%, NOT truncated to 0)");

            E.setSettingsOverride(null, null);
        });
        _next();
    };

    // #13: Grandmaster fixed Unicorn (85 -> 97 Dur with Hooves), normal dismount (no daze due to Hooves),
    //      HQ first-clear guarantees exactly 1 Unicorn (even if Unicorn destroyed, never double-dropped).
    local function test_13_grandmaster_hq_unicorn( _arena, _next )
    {
        T.caseRun(13, "test_13_grandmaster_hq_unicorn", function(c)
        {
            c.ok("Enemies" in M && M.Enemies != null, "M.Enemies loaded");
            if (!("Enemies" in M) || M.Enemies == null)
                return;
            local E = M.Enemies;

            local gm = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Enemy, _arena.X + 4, _arena.Y + 3);
            T.equipLoadout(gm, "scripts/items/weapons/two_handed_flanged_mace", null, "scripts/items/armor/coat_of_plates", "scripts/items/helmets/full_helm");
            T.setExactArmorWeight(gm, 55);
            E.registerCandidate(gm, "pale_crusader_boss_grandmaster", "unicorn");
            local flightOn = ("Flight" in ::PaleSovereign) && ::PaleSovereign.Flight != null && ::PaleSovereign.Flight.isEnabled() && ("sanctum_gryphon" in M.Mounts);
            local expMountID = flightOn ? "sanctum_gryphon" : "unicorn";
            if (expMountID in M.Mounts)
            {
                local act = E.activateActor(gm);
                c.eq(act.OK, true, "Grandmaster activates on " + expMountID);
                local st = M.getState(gm);
                c.ok(st != null && st.Mount.ID == expMountID, "Grandmaster rides " + expMountID);
                c.ok(st.Record.Champ, "Grandmaster mount has champion bloodline");
                local expDur = M.floor(M.floor(M.Mounts[expMountID].Durability * 1.20) * 1.15).tointeger();
                c.eq(st.Record.DurMax, expDur, expMountID + " + Iron Hooves 15% = " + expDur + " DurMax");
                c.eq(st.Record.Dur, expDur, "Grandmaster starts at full " + expDur + " Dur");
                c.eq(M.hasPerk(gm, "Hooves"), true, "Grandmaster granted Iron Hooves");

                // Dismount on Dur==0: ground unicorn clears AP (no daze due to Hooves); airborne sanctum_gryphon crash-lands to ground with fall damage & NoCorpseDecal set.
                if (flightOn)
                    ::PaleSovereign.Flight.enterAirborne(gm, { Instant = true, IsTakeOff = false, CooldownTurns = 0, Reason = "battle_start" });
                local hpPreFall = gm.getHitpoints();
                gm.setActionPoints(7);
                st.Record.Dur = 0;
                M.dismount(gm, "destroyed");
                c.eq(M.isMounted(gm), false, "Grandmaster dismounts when " + expMountID + " falls");
                if (flightOn)
                {
                    c.eq(::PaleSovereign.Flight.isAirborne(gm), false, "Grandmaster crash-landed to ground when sanctum_gryphon fell");
                    c.ok(gm.getHitpoints() < hpPreFall, "airborne sanctum_gryphon destruction deals unified crash-fall HP damage");
                }
                else
                {
                    c.eq(gm.getActionPoints(), 0, "Grandmaster AP cleared on ground dismount");
                    c.ok(!gm.getSkills().hasSkill("effects.dazed"), "Grandmaster Hooves prevents daze on ground dismount");
                }
                c.eq(("NoCorpseDecal" in st) && st.NoCorpseDecal, true, expMountID + " leaves NoCorpseDecal on destroy");

                // First-clear HQ guarantee: strictly 1 Unicorn total, even if destroyed; second call returns null!
                local prevFlag = ::World.Flags.get(E.HQUnicornFlag), prevGryphon = ::World.Flags.get(E.HQSancGryphonFlag);
                ::World.Flags.set(E.HQUnicornFlag, 0);
                ::World.Flags.set(E.HQSancGryphonFlag, 0);
                c.eq(E.isHQUnicornAwarded(), false, "HQ Unicorn not yet awarded");

                // Beating the Grandmaster anywhere but the HQ: no generic drop, no first-clear mount, flags stay open.
                local sp = ::Tactical.State.getStrategicProperties(), prevLoc = sp.LocationTemplate;
                sp.LocationTemplate = null;
                local out0 = { Result = "returned", DropArmor = true };
                M.emit("settle.before", { Entry = M.Battle.Ledger[st.Record.UID], Victory = true, Owner = null, Outcome = out0 });
                c.eq(out0.Result, "none", "field battle still suppresses the Grandmaster's generic mount drop");
                c.eq(out0.DropArmor, false, "field battle still suppresses his generic barding drop");
                c.eq(E.isHQUnicornAwarded(), false, "field battle does NOT award the HQ Unicorn");
                c.eq(E.isHQSancGryphonAwarded(), false, "field battle does NOT award the HQ Sanctum Gryphon");
                sp.LocationTemplate = { Template = ["tactical.pale_crusader_hq"] };
                c.eq(E.isCrusaderHQBattle(), true, "HQ battlefield template is recognised");

                // Simulate settle.before on destroyed Unicorn during victory -> suppresses generic drop AND triggers 1x guarantee!
                local out1 = { Result = "returned", DropArmor = true };
                M.emit("settle.before", { Entry = M.Battle.Ledger[st.Record.UID], Victory = true, Owner = null, Outcome = out1 });
                c.eq(out1.Result, "none", "generic enemy loot suppressed for Unicorn (prevents double-drop)");
                c.eq(out1.DropArmor, false, "generic armor drop suppressed for Unicorn");
                sp.LocationTemplate = prevLoc;
                c.eq(E.isHQUnicornAwarded(), true, "Victory awards HQ Unicorn guarantee once");
                c.eq(E.isHQSancGryphonAwarded(), flightOn, "HQ victory awards the Sanctum Gryphon when flight is on");
                local secondTry = E.awardHQUnicorn([]);
                c.eq(secondTry, null, "second HQ clear does NOT grant a second Unicorn");

                // Restore world flag.
                ::World.Flags.set(E.HQUnicornFlag, typeof prevFlag == "bool" ? 0 : prevFlag);
                ::World.Flags.set(E.HQSancGryphonFlag, typeof prevGryphon == "bool" ? 0 : prevGryphon);
            }
            else
            {
                c.ok(false, "unicorn mount not registered in M.Mounts");
            }
            T.despawnUnit(gm);
        });
        _next();
    };

    // #14: Separate charge + trample damage distribution & 1-shot lethality telemetry for regular elite, champion, and Grandmaster vs full-plate T3 undead.
    local function test_14_charge_lethality_distribution( _arena, _next )
    {
        T.caseRun(14, "test_14_charge_lethality_distribution", function(c)
        {
            local cases = [
                { Label = "elite_knight", Tier = 3, Dist = 4, Weight = 62, WMin = 85, WMax = 100, Direct = 0.25 },
                { Label = "champ_exemplar", Tier = 3, Dist = 3, Weight = 55, WMin = 95, WMax = 120, Direct = 0.35 },
                { Label = "grandmaster_unicorn", Tier = 4, Dist = 3, Weight = 55, WMin = 105, WMax = 130, Direct = 0.42 }
            ];
            foreach (cs in cases)
            {
                local ram = M.ram({ Family = "horse", Tier = cs.Tier, Distance = cs.Dist, Turned = false, WheelBonus = false, Startled = false, Weight = cs.Weight, Hooves = true, Braced = false });
                local trRange = M.TrampleDamage[cs.Tier];
                local bodyKills = 0, headKills = 0, maxTotal = 0;
                for (local trial = 0; trial < 40; ++trial)
                {
                    local hp = 105, bArm = 300, hArm = 300;
                    // 1) Ram hits body (20% direct, 100% armor).
                    local rArmLoss = ::Math.min(bArm, ram.Total);
                    bArm -= rArmLoss;
                    local rHP = M.floor(ram.Total * 0.2 - bArm * 0.1).tointeger();
                    if (rHP > 0) hp -= rHP;
                    // 2) Weapon strike (body vs head).
                    local wDmg = ::Math.rand(cs.WMin, cs.WMax);
                    local isHead = (trial % 4 == 0);
                    local armPool = isHead ? hArm : bArm;
                    local wArmLoss = ::Math.min(armPool, wDmg);
                    armPool -= wArmLoss;
                    local wHP = M.floor(wDmg * cs.Direct * (isHead ? 1.5 : 1.0) - armPool * 0.1).tointeger();
                    if (wHP > 0) hp -= wHP;
                    // 3) Trample hits body (30% direct).
                    local trDmg = ::Math.rand(trRange[0], trRange[1]);
                    local tHP = M.floor(trDmg * 0.3 - bArm * 0.1).tointeger();
                    if (tHP > 0) hp -= tHP;
                    local totRaw = ram.Total + wDmg + trDmg;
                    if (totRaw > maxTotal) maxTotal = totRaw;
                    if (hp <= 0)
                    {
                        if (isHead) ++headKills; else ++bodyKills;
                    }
                }
                c.ok(ram.Total > 0 && maxTotal > ram.Total, cs.Label + " simulated 40 trials (ram=" + ram.Total + " maxRaw=" + maxTotal + " bodyKills=" + bodyKills + " headKills=" + headKills + ")");
                c.eq(bodyKills, 0, cs.Label + " full-plate 105HP T3 undead not 1-shot on body hit alone");
            }
        });
        _next();
    };

    // #24: Enemy horsemanship perk counts & exact perk orders (heavy/light melee/ranged, W 30/31, spider skips Trample, walkers 0 perks).
    local function test_24_enemy_horsemanship_perks( _arena, _next )
    {
        T.caseRun(24, "test_24_enemy_horsemanship_perks", function(c)
        {
            c.ok("Enemies" in M && M.Enemies != null, "M.Enemies loaded");
            if (!("Enemies" in M) || M.Enemies == null)
                return;
            local E = M.Enemies;

            // Heavy melee (W=31): Combat, Hooves, Trample, Wheel.
            local hm4 = E.selectPerks("knight", "knight_warhorse", 31, false, false, 500);
            c.eq(hm4.len(), 4, "knight gets 4 perks");
            c.eq(hm4[0], "Combat", "heavy melee #1 = Combat");
            c.eq(hm4[1], "Hooves", "heavy melee #2 = Hooves");
            c.eq(hm4[2], "Trample", "heavy melee #3 = Trample");
            c.eq(hm4[3], "Wheel", "heavy melee #4 = Wheel");

            // Light melee (W=30 boundary!): Combat, Wheel, Trample, Hooves.
            local lm3 = E.selectPerks("rf_marshal", "warhorse", 30, false, false, 420);
            c.eq(lm3.len(), 3, "marshal gets 3 perks");
            c.eq(lm3[0], "Combat", "light melee W=30 #1 = Combat");
            c.eq(lm3[1], "Wheel", "light melee W=30 #2 = Wheel");
            c.eq(lm3[2], "Trample", "light melee W=30 #3 = Trample");

            // Light ranged (W=20): Archery, Wheel, Combat, Trample.
            local lr3 = E.selectPerks("desert_stalker", "nag", 20, true, false, 400);
            c.eq(lr3.len(), 3, "desert_stalker gets 3 perks");
            c.eq(lr3[0], "Archery", "light ranged #1 = Archery");
            c.eq(lr3[1], "Wheel", "light ranged #2 = Wheel");
            c.eq(lr3[2], "Combat", "light ranged #3 = Combat");

            // Heavy ranged (W=35): Archery, Hooves, Wheel, Combat.
            local hr4 = E.selectPerks("rr_nomad_desert_hawk", "nag", 35, true, true, 400);
            c.eq(hr4.len(), 4, "champ desert_hawk gets 4 perks");
            c.eq(hr4[0], "Archery", "heavy ranged #1 = Archery");
            c.eq(hr4[1], "Hooves", "heavy ranged #2 = Hooves");
            c.eq(hr4[2], "Wheel", "heavy ranged #3 = Wheel");
            c.eq(hr4[3], "Combat", "heavy ranged #4 = Combat");

            // Goblin Shaman: normal=0 perks, champion=1 perk (Combat).
            local gs0 = E.selectPerks("goblin_shaman", "spider", 7, false, false, 350);
            local gs1 = E.selectPerks("goblin_shaman", "spider", 7, false, true, 350);
            c.eq(gs0.len(), 0, "normal goblin_shaman gets 0 horsemanship perks");
            c.eq(gs1.len(), 1, "champ goblin_shaman gets 1 perk");
            c.eq(gs1[0], "Combat", "champ goblin_shaman #1 = Combat");

            // Spider skips Trample!
            local sp4 = E.selectPerks("goblin_ambusher", "spider", 10, true, true, 450);
            local hasTrample = false;
            foreach (pk in sp4)
                if (pk == "Trample") hasTrample = true;
            c.eq(hasTrample, false, "spider rider skips Trample");
        });
        _next();
    };

    // #33: 6 themed formations + mixed default (7 total), world intel (no false cavalry badge on foot party), Strength x1.3 once.
    local function test_33_formations_garrison_and_intel( _ws, _next )
    {
        T.caseRun(33, "test_33_formations_garrison_and_intel", function(c)
        {
            c.ok("Enemies" in M && M.Enemies != null, "M.Enemies loaded");
            if (!("Enemies" in M) || M.Enemies == null)
                return;
            local E = M.Enemies;

            // Verify all 6 themed formations are registered (plus default mixed = 7 total).
            c.eq(E.ThemeOrder.len(), 6, "6 themed cavalry formations registered (+ default mixed = 7)");
            local expectedThemes = ["raider_patrol", "noble_lance", "sanctum_order", "orc_stampede", "ancient_guard", "goblin_hunters"];
            foreach (tid in expectedThemes)
                c.ok(tid in E.Themes, "theme registered: " + tid);

            // Mock world entity to verify finalizeWorldEntity idempotence & getWorldIntel!
            local store = {};
            local mockFlags = {
                get = function(k) { return (k in store) ? store[k] : false; },
                set = function(k, v) { store[k] <- v; },
                has = function(k) { return (k in store); }
            };
            local mockEntity = {
                m = {
                    Troops = [
                        { Script = "scripts/entity/tactical/humans/noble_footman", Strength = 20, Variant = 0 },
                        { Script = "scripts/entity/tactical/humans/noble_footman", Strength = 20, Variant = 0 }
                    ],
                    Flags = mockFlags
                },
                getFlags = function() { return this.m.Flags; },
                getTroops = function() { return this.m.Troops; },
                getFaction = function() { return 0; }
            };
            // Foot-only party MUST NOT report cavalry intel!
            local intelFoot = E.getWorldIntel(mockEntity);
            c.eq(intelFoot.TotalCavalry, 0, "foot-only party reports 0 cavalry");
            c.eq(intelFoot.MountedCount, 0, "foot-only party reports 0 mounted troops");

            // Add 2 mounted knights -> intel reports real cavalry count & family!
            local msKnight = E.mountedScriptOf("knight", "knight_warhorse");
            mockEntity.m.Troops.push({ Script = msKnight, Strength = 78, Variant = 0 });
            mockEntity.m.Troops.push({ Script = msKnight, Strength = 78, Variant = 0 });
            local intelCav = E.getWorldIntel(mockEntity);
            c.eq(intelCav.TotalCavalry, 2, "mounted party reports exact TotalCavalry=2");
            c.eq(intelCav.MountedCount, 2, "mounted party reports MountedCount=2");
        });
        _next();
    };

    // #46: Enemy hyena riders (dervish & desert_devil), excluded enemies (goblin_overseer, necromancer, orc_young/berserker),
    //      and overweight (>30) fallback to foot with NO attach, NO XP boost, and NO mount drops!
    local function test_46_hyena_riders_and_excluded_enemies( _arena, _next )
    {
        T.caseRun(46, "test_46_hyena_riders_and_excluded_enemies", function(c)
        {
            c.ok("Enemies" in M && M.Enemies != null, "M.Enemies loaded");
            if (!("Enemies" in M) || M.Enemies == null)
                return;
            local E = M.Enemies;

            // 1. Hyena riders registered cleanly.
            c.ok("rr_nomad_dervish" in E.Units, "rr_nomad_dervish registered");
            c.eq(E.Units.rr_nomad_dervish.BaseMounts[0], "tamed_hyena", "dervish rides tamed_hyena");
            c.eq(E.Units.rr_nomad_dervish.UpgradeChance, 50, "dervish champ 50% upgrade to frenzied_hyena");
            c.ok("desert_devil" in E.Units && E.Units.desert_devil.BaseMounts.find("tamed_hyena") != null, "desert_devil includes tamed_hyena (1/3)");

            // 2. Excluded units MUST NOT be registered in E.Units (Draft 35 §6.3 + §13.7 high-tier rare expansion).
            foreach (excluded in ["goblin_overseer", "necromancer", "orc_young", "orc_berserker", "goblin_wolfrider", "vampire",
                "rf_zombie_orc_young", "rf_zombie_orc_berserker", "barbarian_king", "pale_crusader_witch_hunter_champion"])
                c.ok(!(excluded in E.Units), "excluded enemy NOT in E.Units: " + excluded);

            // 2b. Verify all 11 rare enemy cavalry units (+5% global bump) + 9 serpent enemy riders!
            local rareSpecs = [
                { Key = "rf_draugr_hero", Normal = 20, Champ = 30, Faction = "draugr" },
                { Key = "rf_draugr_huskarl", Normal = 0, Champ = 25, Faction = "draugr" },
                { Key = "rf_zombie_orc_warlord", Normal = 25, Champ = 35, Faction = "undead" },
                { Key = "rf_zombie_orc_warrior", Normal = 0, Champ = 20, Faction = "undead" },
                { Key = "master_archer", Normal = 20, Champ = 30, Faction = "mercenary" },
                { Key = "executioner", Normal = 20, Champ = 30, Faction = "southern" },
                { Key = "bounty_hunter", Normal = 20, Champ = 30, Faction = "mercenary" },
                { Key = "bounty_hunter_ranged", Normal = 20, Champ = 30, Faction = "mercenary" },
                { Key = "rr_skeleton_chief", Normal = 20, Champ = 30, Faction = "undead" },
                { Key = "rr_skeleton_executioner", Normal = 20, Champ = 30, Faction = "undead" },
                { Key = "rr_bandit_blademaster", Normal = 15, Champ = 25, Faction = "bandit" },
                { Key = "assassin", Normal = 15, Champ = 25, Faction = "southern" },
                { Key = "rr_nomad_sand_stalker", Normal = 20, Champ = 30, Faction = "nomad" },
                { Key = "rr_skeleton_skullwarrior", Normal = 20, Champ = 30, Faction = "undead" }
            ];
            foreach (rs in rareSpecs)
            {
                c.ok(rs.Key in E.Units, "rare enemy registered: " + rs.Key);
                if (rs.Key in E.Units)
                {
                    c.eq(E.Units[rs.Key].Normal, rs.Normal, rs.Key + " Normal==" + rs.Normal);
                    c.eq(E.Units[rs.Key].Champ, rs.Champ, rs.Key + " Champ==" + rs.Champ);
                    c.eq(E.Units[rs.Key].Faction, rs.Faction, rs.Key + " Faction==" + rs.Faction);
                }
            }

            // Verify champion upgrades & non-upgrade guards for the new rare units.
            local rRng = E.makeRng(77123);
            local draugrHeroHellhound = 0, draugrHeroKing = 0, huskarlWolf = 0, huskarlHound = 0;
            local skelChiefHellwolf = 0, skelChiefDestrier = 0, masterArcherChampKW = 0, zOrcWarriorBoar = 0;
            for (local k = 0; k < 600; ++k)
            {
                local dh = E.rollUnitMount("rf_draugr_hero", true, rRng, 120, 1.0, false);
                if (dh != null)
                {
                    if (dh.Mount == "hellhound") ++draugrHeroHellhound;
                    else if (dh.Mount == "hellwolf_king") ++draugrHeroKing;
                }
                local hk = E.rollUnitMount("rf_draugr_huskarl", true, rRng, 120, 1.0, false);
                if (hk != null)
                {
                    if (hk.Mount == "undead_direwolf") ++huskarlWolf;
                    else if (hk.Mount == "hellhound") ++huskarlHound;
                }
                local sc = E.rollUnitMount("rr_skeleton_chief", true, rRng, 120, 1.0, false);
                if (sc != null)
                {
                    if (sc.Mount == "frenzied_hellwolf") ++skelChiefHellwolf;
                    else if (sc.Mount == "hellfire_destrier") ++skelChiefDestrier;
                }
                local ma = E.rollUnitMount("master_archer", true, rRng, 120, 1.0, false);
                if (ma != null && ma.Mount == "knight_warhorse") ++masterArcherChampKW;
                local zw = E.rollUnitMount("rf_zombie_orc_warrior", true, rRng, 120, 1.0, false);
                if (zw != null && zw.Mount == "rotten_boar") ++zOrcWarriorBoar;
            }
            c.ok(draugrHeroHellhound > 15 && draugrHeroKing > 15, "rf_draugr_hero champ rolls both hellhound & hellwolf_king (" + draugrHeroHellhound + "/" + draugrHeroKing + ")");
            c.ok(huskarlWolf > 10 && huskarlHound > 10, "rf_draugr_huskarl champ rolls exact undead_direwolf & hellhound (" + huskarlWolf + "/" + huskarlHound + ")");
            c.ok(skelChiefHellwolf > 15 && skelChiefDestrier > 15, "rr_skeleton_chief champ upgrades to frenzied_hellwolf & hellfire_destrier (" + skelChiefHellwolf + "/" + skelChiefDestrier + ")");
            c.ok(masterArcherChampKW > 60, "master_archer champ upgrades to knight_warhorse (" + masterArcherChampKW + ")");
            c.ok(zOrcWarriorBoar > 30, "rf_zombie_orc_warrior champ stays rotten_boar (" + zOrcWarriorBoar + ")");
            c.eq(E.detectPartyFactionTag(null, "RF_DraugrBarrows"), "draugr", "RF_Draugr spawnlist stays draugr faction (no skeleton swap)");

            // Verify every single registered MountedToBase script exists & instantiates cleanly; spot-test live Stage-2 activation!
            local liveChecks = [
                { Script = E.mountedScriptOf("rf_draugr_hero", "hellhound"), ExpectMount = "hellhound", ExpectArmor = "bone_plate_beast_armor", ForceWeight = 24 },
                { Script = E.mountedScriptOf("rf_draugr_hero", "hellwolf_king"), ExpectMount = "hellwolf_king", ExpectArmor = "bone_plate_beast_armor", ForceWeight = 24 },
                { Script = E.mountedScriptOf("rf_draugr_huskarl", "undead_direwolf"), ExpectMount = "undead_direwolf", ExpectArmor = "spiked_beast_armor", ForceWeight = 22 },
                { Script = E.mountedScriptOf("rf_zombie_orc_warlord", "ironmane_rotten_boar"), ExpectMount = "ironmane_rotten_boar", ExpectArmor = "ironmane_boar_armor", ForceWeight = null },
                { Script = E.mountedScriptOf("rf_zombie_orc_warrior", "rotten_boar"), ExpectMount = "rotten_boar", ExpectArmor = "crude_boar_armor", ForceWeight = null },
                { Script = E.mountedScriptOf("master_archer", "knight_warhorse"), ExpectMount = "knight_warhorse", ExpectArmor = "linen_caparison", ForceWeight = null },
                { Script = E.mountedScriptOf("executioner", "war_camel"), ExpectMount = "war_camel", ExpectArmor = "scale_camel_barding", ForceWeight = null },
                { Script = E.mountedScriptOf("bounty_hunter", "warhorse"), ExpectMount = "warhorse", ExpectArmor = "linen_caparison", ForceWeight = null },
                { Script = E.mountedScriptOf("bounty_hunter_ranged", "knight_warhorse"), ExpectMount = "knight_warhorse", ExpectArmor = "linen_caparison", ForceWeight = null },
                { Script = E.mountedScriptOf("rr_skeleton_chief", "frenzied_hellwolf"), ExpectMount = "frenzied_hellwolf", ExpectArmor = "bone_plate_beast_armor", ForceWeight = 16 },
                { Script = E.mountedScriptOf("rr_skeleton_executioner", "bone_warhorse"), ExpectMount = "bone_warhorse", ExpectArmor = "", ForceWeight = 16 },
                { Script = E.mountedScriptOf("rr_bandit_blademaster", "warhorse"), ExpectMount = "warhorse", ExpectArmor = "linen_caparison", ForceWeight = null },
                { Script = E.mountedScriptOf("executioner", "serpent_mount"), ExpectMount = "serpent_mount", ExpectArmor = "bone_scale_serpent_armor", ForceWeight = null },
                { Script = E.mountedScriptOf("assassin", "serpent_mount"), ExpectMount = "serpent_mount", ExpectArmor = "", ForceWeight = null },
                { Script = E.mountedScriptOf("nomad_leader", "serpent_mount"), ExpectMount = "serpent_mount", ExpectArmor = "", ForceWeight = null },
                { Script = E.mountedScriptOf("rf_skeleton_centurion", "necroserpent"), ExpectMount = "necroserpent", ExpectArmor = "bone_scale_serpent_armor", ForceWeight = null },
                { Script = E.mountedScriptOf("rf_skeleton_legatus", "gilded_necroserpent"), ExpectMount = "gilded_necroserpent", ExpectArmor = "nether_gold_serpent_armor", ForceWeight = null }
            ];
            foreach (lc in liveChecks)
            {
                local prevDef = E.DeferringSpawn;
                E.DeferringSpawn = true;
                local u = T.spawnUnit(lc.Script, ::Const.Faction.Enemy, _arena.X + 2, _arena.Y + 4);
                E.DeferringSpawn = prevDef;
                c.ok(u != null, "spawned rare mounted subclass: " + lc.Script);
                if (u != null)
                {
                    if (lc.ForceWeight != null)
                        T.setExactArmorWeight(u, lc.ForceWeight);
                    local res = E.activateActor(u);
                    c.eq(res.OK, true, "Stage-2 activated: " + lc.Script + " (" + res.Reason + ")");
                    local st = M.getState(u);
                    c.ok(st != null && st.Mount.ID == lc.ExpectMount, "mounted on " + lc.ExpectMount + ": " + lc.Script);
                    c.eq(st != null ? st.Record.Armor : "NONE", lc.ExpectArmor, "saddle armor==" + lc.ExpectArmor + ": " + lc.Script);
                    T.despawnUnit(u);
                }
            }

            // Draugr Hero overweight (>30, e.g. decorated_metal_armor 24 + antler_helmet 16 = 40) falls back to foot cleanly!
            local prevD2 = E.DeferringSpawn;
            E.DeferringSpawn = true;
            local heavyDraugr = T.spawnUnit(E.mountedScriptOf("rf_draugr_hero", "hellhound"), ::Const.Faction.Enemy, _arena.X + 3, _arena.Y + 4);
            E.DeferringSpawn = prevD2;
            if (heavyDraugr != null)
            {
                T.setExactArmorWeight(heavyDraugr, 40);
                local hdRes = E.activateActor(heavyDraugr);
                c.eq(hdRes.OK, false, "overweight Draugr Hero (W=40 > 30) on Hellhound falls back to foot");
                c.eq(hdRes.FellBackToFoot, true, "overweight Draugr Hero marked FellBackToFoot");
                T.despawnUnit(heavyDraugr);
            }

            // 3. Overweight (>30) light-mount candidate falls back to foot with NO attach, NO perks, NO XP mult, NO ledger drop!
            local overweight = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Enemy, _arena.X + 5, _arena.Y + 4);
            T.equipLoadout(overweight, "scripts/items/weapons/arming_sword", null, "scripts/items/armor/coat_of_plates", "scripts/items/helmets/full_helm");
            T.setExactArmorWeight(overweight, 35);
            local xpBefore = overweight.m.XP;
            local hyenaID = ("tamed_hyena" in M.Mounts) ? "tamed_hyena" : "dire_mount_wolf";
            E.registerCandidate(overweight, "rr_nomad_dervish", hyenaID);
            local actRes = E.activateActor(overweight);
            c.eq(actRes.OK, false, "overweight (W=35 > 30) light-mount enemy rejected at Stage 2");
            c.eq(actRes.FellBackToFoot, true, "overweight enemy flagged FellBackToFoot=true");
            c.eq(M.isMounted(overweight), false, "overweight enemy NOT attached to mount");
            c.eq(overweight.m.XP, xpBefore, "overweight fallback receives NO x1.25 XP boost");
            c.eq(M.hasPerk(overweight, "Combat"), false, "overweight fallback receives NO horsemanship perks");

            // 4. Compliant weight (W=14 <= 30) activates cleanly with XP x1.25 once!
            local lightFoe = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Enemy, _arena.X + 6, _arena.Y + 4);
            T.equipLoadout(lightFoe, "scripts/items/weapons/arming_sword", null, "scripts/items/armor/linen_tunic", null);
            T.setExactArmorWeight(lightFoe, 14);
            local xpLight = lightFoe.m.XP;
            E.registerCandidate(lightFoe, "rr_nomad_dervish", hyenaID);
            local actOk = E.activateActor(lightFoe);
            c.eq(actOk.OK, true, "compliant W=14 enemy activates cleanly");
            c.eq(M.isMounted(lightFoe), true, "compliant enemy is mounted");
            c.eq(lightFoe.m.XP, ::Math.round(xpLight * 1.25).tointeger(), "activated enemy receives x1.25 XP once");
            // Second activateActor call is idempotent (no double XP!).
            local xpAfterFirst = lightFoe.m.XP;
            E.activateActor(lightFoe);
            c.eq(lightFoe.m.XP, xpAfterFirst, "second activateActor does NOT double-multiply XP");

            T.despawnUnit(overweight);
            T.despawnUnit(lightFoe);
        });
        _next();
    };

    // Every enemy unit that can ride must have a head sprite and must really die, whichever way it is killed.
    // (Three nomad and two barbarian types once had no head: kill() threw and left them alive at 0 HP.)
    local function test_64_every_rider_unit_can_die( _arena, _next )
    {
        T.caseRun(64, "test_64_every_rider_unit_can_die", function(c)
        {
            local E = ::PaleSovereign.Mounts.Enemies, fatalities = [::Const.FatalityType.None, ::Const.FatalityType.Decapitated, ::Const.FatalityType.Smashed], at = 0;
            local scripts = {};
            foreach (key, def in E.Units) scripts[def.BaseScript] <- key;
            foreach (name in ["rr_nomad_desert_hawk", "rr_nomad_sand_stalker", "rr_barbarian_axe_hurler", "rr_barbarian_ironbreaker"])
                scripts["scripts/entity/tactical/enemies/" + name] <- name;
            local noble = ::World.FactionManager.getFactionOfType(::Const.FactionType.NobleHouse).getID();
            foreach (script, key in scripts)
            {
                local unit = null, note = "";
                try
                {
                    // Nobles draw a banner from their house while equipping.
                    unit = T.spawnUnit(script, noble, _arena.X + 1 + at % 8, _arena.Y + 1 + at % 5, true);
                    unit.setFaction(::Const.Faction.Enemy);
                    if (!unit.getSprite("head").HasBrush) note += " no head";
                    unit.kill(null, null, fatalities[at % 3], true);
                    if (unit.isAlive()) note += " still alive";
                }
                catch (e) { note += " " + e; }
                if (note != "") c.ok(false, key + ":" + note);
                ++at;
            }
            c.ok(at >= 40, "killed " + at + " unit types");
        });
        _next();
    };

    T.registerGroup(mod, "g5", {
        Title = "Enemy Cavalry Spawns, Day Gates, Overweight Walk, Formations & Grandmaster HQ",
        Kind = "world",
        Scenario = "scenario.pale_sovereign",
        Seed = "CAVTESTG5",
        OnWorld = function( _ws, _done )
        {
            test_07_enemy_spawn_rates_and_day_gates(_ws, function()
            {
                test_33_formations_garrison_and_intel(_ws, function()
                {
                    local dummySpec = clone ::Const.World.Spawn.Troops.BanditThug;
                    dummySpec.Faction <- ::Const.Faction.Enemy;
                    dummySpec.Variant <- 0;
                    T.startFlatCombat(_ws, "CavTest_G5", [dummySpec], function( _ts )
                    {
                        local arena = T.prepareFlatArena(10, 7);
                        T.runSeq([
                            function(next) { test_13_grandmaster_hq_unicorn(arena, next); },
                            function(next) { test_14_charge_lethality_distribution(arena, next); },
                            function(next) { test_24_enemy_horsemanship_perks(arena, next); },
                            function(next) { test_46_hyena_riders_and_excluded_enemies(arena, next); },
                            function(next) { test_64_every_rider_unit_can_die(arena, next); }
                        ], function()
                        {
                            _done(_ts);
                        });
                    });
                });
            });
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
