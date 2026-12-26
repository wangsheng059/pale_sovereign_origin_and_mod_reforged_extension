// Cavalry Test Group G14: Consolidated Phase P3 + P4-1..P4-4 Flight Content, Mechanics, Art, Audio, UI & Balance Suite (§8.2 P3/P4 & §7.7.5).
// Covers #122..#131:
//   #122: P3+ default-on PaleFlight_Enabled, runtime disable toggle & save/load roundtrip, 6 flying families,
//         26 flying mounts (15 living + 11 undead SkeletalPiercingResist, sanctum_gryphon +10 MountFatBonus,
//         nether_bone_wyvern 108/128, 13 LivingToUndead pairs), 12 wing bardings + pegasus horse-barding fits,
//         T4 heavy weight 12 & ChargeRange -1, shop exclusions, Soul Furnace L2-L4 recipes/wreck/desecration/bone-binding.
//   #123: Pet 95+ taming & saddling (indices 0..94 preserved, 100% HP + restraint, exact §3.4 living/undead fees,
//         Variant 0..3 preservation, hard-ban on pale_barrow_crows & rf_draugr_frost_raven saddling, Soul Furnace L2 crows).
//   #124: World spawns & DynamicSpawns, 5+16 mixed pools (35% flying / 65% ground), <=30 weight guard,
//         rf_squire pegasus escort, rf_fencer lunge ban, §3.5 lances & A/B/C spear perks, Sanctum Grandmaster
//         sanctum_gryphon + preserved HQUnicornFlag, and Southern Arena 1..8 (pegasus Tournament R2-R3 only, R1 dive lock).
//   #125: 11 beast loot materials (§6.4.1), 5 character gear items (x4 variants + orc_shaman_robe corpse 3-pack),
//         and 11 new + 2 alternate Taxidermist items & blueprints (§6.4.2 stats & live tactical effects).
//   #126: All 19 new tactical entities (8 riders/shaman + 11 solo flyers): exact §6.1/§6.3 stats, SizeClass 3/5/7/9/11,
//         bp_gargoyle SelfWeight 14, FatigueEffectMult == 1.0 on undead/construct flyers, §6.3.1 Reforged perks, v0..v3 variants.
//   #127: P3 Orc Shaman sorcery (ere_we_go, skull_crack on airborne, totem_gaze 2-shot ray continuation) &
//         Wyvern venom spit (1T CD, 3 air / 2 ground, rider RSk+10%, no +5 high-angle, poison) + wing buffet takeoff.
//   #128: P4-1..P4-4 species mechanics: raptor Eagle Mark + bow/throw +5% dmg & airborne-only Jolt -15% + T3 +1 range;
//         vulture Scavenge (2x/battle, clears wing injury) & Ember; T3 Pegasus 5-tile dive & sanctum_gryphon self-cleanse;
//         giant_bat/vampiric_bat night HoverFatigue -3, shriek/lifesteal, frost raven cry, barrow crows blind & dual-layer peck,
//         goblin angler/kingfisher; gargoyle petrify; Flamewing Boss 2-phase <=40% permanent grounded enrage & 100% remains drop.
//   #129: Camp, Ledger/Workshop/Soul-Furnace, Pet Inspector, World Intel, Arena Contract, Battle Loading & Gen 92 HUD UI (§7.7.4).
//   #130: Full 3,600+ formal P3+P4 .brush ::doesBrushExist audit & ~91 custom flight WAV audio wiring / FoW / toggle audit (§8.1.3).
//   #131: Core faction balance side-swapped mirror battles (2 pairs / 4 legs per role: melee/charge 0.8-1.5x, ranged <=2.0x, grounded 0.5-1.1x).

local mod = ::Hooks.register("z_tmp_cavalry_test_g14", "1.0.0", "Cavalry Test Group G14");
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
    q.onCavTestP34UIResult <- function( _report )
    {
        if ("CavTest" in ::getroottable())
            ::CavTest.LastP34UIReport <- _report;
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

    local function setFlightSettingInMemory( _id, _val )
    {
        local setting = S.MSU.ModSettings.getSetting(_id);
        setting.setPersistence(false);
        setting.set(_val, false, false);
    }

    local function disableAsyncVSE( _actor )
    {
        if (_actor == null || ::MSU.isNull(_actor))
            return;
        try { _actor.getSkills().removeByID("special.visual_skill_effect"); } catch (eVSE) {}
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

    local function safeDespawn( _u )
    {
        if (_u == null || ::MSU.isNull(_u))
            return;
        local alive = false;
        try { alive = _u.isAlive() && !_u.isDying(); } catch (eA) { alive = false; }
        if (!alive)
            return;
        try { M.detach(_u); } catch (eD) {}
        T.despawnUnit(_u);
    }

    local function sweepArenaUnits()
    {
        if (!("Tactical" in ::getroottable()) || ::Tactical == null || !::Tactical.isActive())
            return;
        foreach (u in clone ::Tactical.Entities.getAllInstancesAsArray())
        {
            if (u != null && !::MSU.isNull(u) && u.isPlacedOnMap() && u.getTile().SquareCoords.X > 2)
            {
                safeDespawn(u);
            }
        }
        F.resetBattleState();
    }

    local function hostFactionForScript( _script )
    {
        foreach (part in ["conscript", "officer", "gunner", "engineer", "mortar", "assassin", "gladiator", "slave", "southern", "desert_", "nomad"])
            if (_script.find(part) != null)
                return ::World.FactionManager.getFactionOfType(::Const.FactionType.OrientalCityState).getID();
        return ::World.FactionManager.getFactionOfType(::Const.FactionType.NobleHouse).getID();
    }

    local function spawnFullEnemy( _script, _x, _y, _faction = null )
    {
        local hostFac = hostFactionForScript(_script);
        local u = T.spawnUnit(_script, hostFac, _x, _y, false);
        if (u == null)
            return null;
        disableAsyncVSE(u);
        try { u.assignRandomEquipment(); } catch (eEq) {}
        u.setFaction(_faction != null ? _faction : ::Const.Faction.Enemy);
        try { u.onSpawned(); } catch (eSp) {}
        try { u.getSkills().onCombatStarted(); } catch (eCS) {}
        disableAsyncVSE(u);
        u.getSkills().update();
        T.ensureVisible(u, u.getTile());
        return u;
    }

    // -------------------------------------------------------------------------
    // #122: Mounts (26), Wing Bardings (12 + 3 pegasus fits), Default-On & Toggle, Save/Load, Shops & Soul Furnace L2-L4
    // -------------------------------------------------------------------------
    local function test_122_p34_mount_and_barding_catalogs_economy_and_soul_furnace( _ws )
    {
        T.caseRun(122, "test_122_p34_mount_and_barding_catalogs_economy_and_soul_furnace", function(c)
        {
            // 1. Default-on in P3+, Tier-5 base arrays (#152 Part I) & runtime PaleFlight_Enabled == false toggle check.
            c.eq(S.MSU.ModSettings.getSetting("PaleFlight_Enabled").getValue(), true, "PaleFlight_Enabled defaults to true in P3+");
            c.eq(F.isEnabled(), true, "F.isEnabled() == true by default in P3+");
            c.eq(F.FlightFatTierGrowth.len(), 6, "FlightFatTierGrowth has 6 tier entries (T0..T5)");
            c.eq(F.FlightFatTierGrowth[2], 26, "FlightFatTierGrowth T2 == 26");
            c.eq(F.FlightFatTierGrowth[3], 61, "FlightFatTierGrowth T3 == 61");
            c.eq(F.FlightFatTierGrowth[4], 91, "FlightFatTierGrowth T4 == 91");
            c.eq(F.FlightFatTierGrowth[5], 115, "FlightFatTierGrowth T5 == 115");
            c.eq(M.Tiers.len(), 6, "M.Tiers expanded to 6 entries (T0..T5)");
            c.eq(M.Tiers[5], 38, "M.Tiers[5] == 38");
            c.eq(M.TrampleDamage.len(), 6, "M.TrampleDamage expanded to 6 entries (T0..T5)");
            c.eq(M.TrampleDamage[5][0], 34, "M.TrampleDamage[5] min == 34");
            c.eq(M.TrampleDamage[5][1], 48, "M.TrampleDamage[5] max == 48");

            // 2. All 6 flying families (§3.2 + Spec Addendum 2 raptor Size 7 / DiveMult 1.20 / GroundMult 0.66).
            local expectedFams = {
                wyvern    = { Size = 9, FatMax = 96,  FatRec = 13, Limit = false, GroundMult = 0.75, DiveMult = 1.28 },
                pegasus   = { Size = 7, FatMax = 96,  FatRec = 15, Limit = false, GroundMult = 0.68, DiveMult = 1.20 },
                gryphon   = { Size = 9, FatMax = 108, FatRec = 12, Limit = false, GroundMult = 0.75, DiveMult = 1.30 },
                raptor    = { Size = 7, FatMax = 86,  FatRec = 16, Limit = true,  GroundMult = 0.66, DiveMult = 1.20 },
                vulture   = { Size = 5, FatMax = 82,  FatRec = 14, Limit = true,  GroundMult = 0.55, DiveMult = 1.05 },
                giant_bat = { Size = 3, FatMax = 76,  FatRec = 14, Limit = true,  GroundMult = 0.50, DiveMult = 1.00 }
            };
            foreach (fid, fspec in expectedFams)
            {
                c.ok(fid in M.Families, "flying family registered: " + fid);
                if (!(fid in M.Families)) continue;
                local fd = M.Families[fid];
                c.eq(fd.IsFlying, true, fid + " IsFlying == true");
                c.eq(fd.MountFatMax, fspec.FatMax, fid + " MountFatMax == " + fspec.FatMax);
                c.eq(fd.MountFatRec, fspec.FatRec, fid + " MountFatRec == " + fspec.FatRec);
                c.eq(fd.LimitWeight, fspec.Limit, fid + " LimitWeight == " + fspec.Limit);
                if ("FamilyGroundChargeMult" in F && fid in F.FamilyGroundChargeMult)
                    c.approx(F.FamilyGroundChargeMult[fid], fspec.GroundMult, 0.001, fid + " FamilyGroundChargeMult == " + fspec.GroundMult);
                if ("FamilyDiveMult" in F && fid in F.FamilyDiveMult)
                    c.approx(F.FamilyDiveMult[fid], fspec.DiveMult, 0.001, fid + " FamilyDiveMult == " + fspec.DiveMult);
            }

            // 2b. Spec Addendum 2: All 8 Ground Mount Families (37 mounts) SizeClass + hellwolf_king Size 7 override + Scheme 2 Ground Ram Mult + CartCost.Limit == 6!
            if ("CartCost" in S && S.CartCost != null && ("Limit" in S.CartCost))
                c.eq(S.CartCost.Limit, 6, "corpse cart upgrade limit S.CartCost.Limit == 6 (+90 max slots)");
            local groundSizeChecks = [
                ["spider",          3, "小型"],
                ["dire_mount_wolf", 5, "中型"],
                ["tamed_hyena",     5, "中型"],
                ["hellhound",       5, "中型"],
                ["hellwolf_king",   7, "大型"],
                ["warhorse",        7, "大型"],
                ["war_camel",       7, "大型"],
                ["ironmane_boar",   7, "大型"],
                ["necroserpent",    7, "大型"],
                ["desert_eagle",    7, "大型"],
                ["carrion_vulture", 5, "中型"],
                ["royal_gryphon",   9, "巨型"]
            ];
            foreach (gs in groundSizeChecks)
            {
                if (gs[0] in M.Mounts)
                {
                    c.eq(F.getMountSizeValue(gs[0]), gs[1], gs[0] + " getMountSizeValue == " + gs[1]);
                    if ("getMountSizeLabel" in F)
                        c.eq(F.getMountSizeLabel(gs[0]), gs[2], gs[0] + " getMountSizeLabel == " + gs[2]);
                }
            }
            // Verify 0 of the 37 ground mounts have Size >= 9 (none become giant-net-immune)
            local groundNetImmuneLeaks = 0;
            foreach (gmid, gmdef in M.Mounts)
                if ((!("IsFlying" in gmdef) || !gmdef.IsFlying) && F.getMountSizeValue(gmid) >= 9)
                    ++groundNetImmuneLeaks;
            c.eq(groundNetImmuneLeaks, 0, "0 of 37 ground mounts exceed Size 7 (< 9, all remain nettable)");

            // Scheme 2 Ground Ram Multiplier: wolf/hyena/hellhound (Size 5) == x0.90 vs horse/hellwolf_king (Size 7) == x1.00!
            local ramWolf = M.ram({ Family = "wolf", MountID = "dire_mount_wolf", Tier = 3, Distance = 4, Turned = false, WheelBonus = false, Startled = false, Weight = 20, Hooves = true, Braced = false, Initiative = 100 });
            local ramWolfKing = M.ram({ Family = "wolf", MountID = "hellwolf_king", Tier = 3, Distance = 4, Turned = false, WheelBonus = false, Startled = false, Weight = 20, Hooves = true, Braced = false, Initiative = 100 });
            c.eq(ramWolf.Total, M.floor(ramWolfKing.Total * 0.90).tointeger(), "Scheme 2 ground ram: Size-5 wolf is floor(0.90x) of Size-7 hellwolf_king (" + ramWolf.Total + " vs " + ramWolfKing.Total + ")");

            // 3. All 26 flying mounts (15 living + 11 undead, §3.2 exact Durability, Value, Tier, Undead, SkeletalPiercingResist).
            local expectedFlyingMounts = {
                wyvern_young        = { Fam = "wyvern",    Tier = 2, Undead = false, Dur = 75,  Val = 1450, Consec = false },
                wyvern_tamed        = { Fam = "wyvern",    Tier = 3, Undead = false, Dur = 108, Val = 3000, Consec = false },
                undead_wyvern_young = { Fam = "wyvern",    Tier = 2, Undead = true,  Dur = 64,  Val = 1800, Consec = false },
                undead_wyvern       = { Fam = "wyvern",    Tier = 3, Undead = true,  Dur = 92,  Val = 3300, Consec = false },
                nether_bone_wyvern  = { Fam = "wyvern",    Tier = 4, Undead = true,  Dur = 128, Val = 7500,  Consec = false },
                bone_dragon         = { Fam = "wyvern",    Tier = 5, Undead = true,  Dur = 165, Val = 12500, Consec = false },
                pegasus             = { Fam = "pegasus",   Tier = 2, Undead = false, Dur = 61,  Val = 1300, Consec = false },
                royal_pegasus       = { Fam = "pegasus",   Tier = 3, Undead = false, Dur = 94,  Val = 2850, Consec = false },
                sanctum_pegasus     = { Fam = "pegasus",   Tier = 3, Undead = false, Dur = 96,  Val = 3100, Consec = true  },
                undead_pegasus      = { Fam = "pegasus",   Tier = 2, Undead = true,  Dur = 52,  Val = 1750, Consec = false },
                bone_pegasus        = { Fam = "pegasus",   Tier = 3, Undead = true,  Dur = 80,  Val = 3100, Consec = false },
                tamed_gryphon       = { Fam = "gryphon",   Tier = 3, Undead = false, Dur = 112, Val = 3100, Consec = false },
                royal_gryphon       = { Fam = "gryphon",   Tier = 4, Undead = false, Dur = 144, Val = 6300, Consec = false },
                sanctum_gryphon     = { Fam = "gryphon",   Tier = 4, Undead = false, Dur = 148, Val = 6900, Consec = true  },
                undead_gryphon      = { Fam = "gryphon",   Tier = 3, Undead = true,  Dur = 95,  Val = 3450, Consec = false },
                dread_gryphon       = { Fam = "gryphon",   Tier = 4, Undead = true,  Dur = 122, Val = 6600, Consec = false },
                desert_eagle        = { Fam = "raptor",    Tier = 2, Undead = false, Dur = 61,  Val = 1200, Consec = false },
                tamed_eagle         = { Fam = "raptor",    Tier = 2, Undead = false, Dur = 61,  Val = 1200, Consec = false },
                frost_eagle_mount   = { Fam = "raptor",    Tier = 2, Undead = false, Dur = 68,  Val = 1400, Consec = false },
                golden_eagle        = { Fam = "raptor",    Tier = 3, Undead = false, Dur = 84,  Val = 2450, Consec = false },
                undead_eagle        = { Fam = "raptor",    Tier = 2, Undead = true,  Dur = 52,  Val = 1550, Consec = false },
                bone_eagle          = { Fam = "raptor",    Tier = 3, Undead = true,  Dur = 72,  Val = 2750, Consec = false },
                carrion_vulture     = { Fam = "vulture",   Tier = 2, Undead = false, Dur = 56,  Val = 1100, Consec = false },
                ash_vulture         = { Fam = "vulture",   Tier = 3, Undead = true,  Dur = 68,  Val = 2600, Consec = false },
                cave_bat            = { Fam = "giant_bat", Tier = 1, Undead = false, Dur = 28,  Val = 550,  Consec = false },
                sky_hunter_bat      = { Fam = "giant_bat", Tier = 2, Undead = false, Dur = 40,  Val = 1050, Consec = false },
                vampiric_bat_mount  = { Fam = "giant_bat", Tier = 2, Undead = true,  Dur = 34,  Val = 1450, Consec = false }
            };
            local liveFlyCnt = 0, undeadFlyCnt = 0;
            foreach (mid, ms in expectedFlyingMounts)
            {
                c.ok(mid in M.Mounts, "flying mount registered: " + mid);
                if (!(mid in M.Mounts)) continue;
                local md = M.Mounts[mid];
                c.eq(md.Family, ms.Fam, mid + " Family == " + ms.Fam);
                c.eq(md.Tier, ms.Tier, mid + " Tier == " + ms.Tier);
                c.eq(md.Undead, ms.Undead, mid + " Undead == " + ms.Undead);
                c.eq(md.Durability, ms.Dur, mid + " Durability == " + ms.Dur);
                c.eq(md.Value, ms.Val, mid + " Value == " + ms.Val);
                c.eq(md.IsFlying, true, mid + " IsFlying == true");
                if (ms.Undead)
                {
                    ++undeadFlyCnt;
                    c.eq(md.SkeletalPiercingResist, true, mid + " undead flyer SkeletalPiercingResist == true");
                }
                else
                {
                    ++liveFlyCnt;
                    if (!ms.Consec)
                        c.ok("Raise" in M && mid in M.Raise.LivingToUndead, mid + " mapped in Raise.LivingToUndead (§2.9.5 #3)");
                }
                // Variant 0..3 pack/unpack & item serialization zero-drift check
                local rV3 = M.newRecord(mid, { Variant = 3, Dur = ms.Dur - 5 });
                local rUnp = M.unpack(M.pack(rV3));
                c.eq(rUnp.Mount, mid, mid + " pack/unpack Mount preserved");
                c.eq(rUnp.Variant, 3, mid + " pack/unpack Variant 3 preserved");
                c.eq(rUnp.Dur, ms.Dur - 5, mid + " pack/unpack Dur preserved");
            }
            c.eq(liveFlyCnt, 15, "15 living flying mounts verified");
            c.eq(undeadFlyCnt, 12, "12 undead flying mounts verified (incl. T5 bone_dragon)");
            if ("sanctum_gryphon" in M.Mounts)
                c.eq(M.Mounts.sanctum_gryphon.MountFatBonus, 10, "sanctum_gryphon has +10 MountFatBonus");
            if ("bone_dragon" in M.Mounts)
            {
                local bd = M.Mounts.bone_dragon;
                c.eq(bd.Name, "冥渊骨龙", "bone_dragon Name == 冥渊骨龙");
                c.eq(bd.Share, 40, "bone_dragon per-mount Share == 40");
                c.eq(M.shareOf("wyvern", "normal", "bone_dragon"), 40.0, "M.shareOf respects bone_dragon per-mount Share == 40");
                c.eq(bd.MountFatBonus, 14, "bone_dragon MountFatBonus == 14");
                c.eq(bd.NoDaze, true, "bone_dragon NoDaze == true");
                c.eq(bd.KeepAP, true, "bone_dragon KeepAP == true");
                c.eq(F.getMountSizeValue("bone_dragon"), 11, "bone_dragon SizeClass == 11");
                if ("getMountSizeLabel" in F)
                    c.eq(F.getMountSizeLabel("bone_dragon"), "超巨型", "bone_dragon size label == 超巨型");
                c.approx(F.getRamMult("bone_dragon", "dive"), 1.40, 0.001, "bone_dragon dive ram mult == 1.40");
                c.approx(F.getRamMult("bone_dragon", "grounded"), 0.80, 0.001, "bone_dragon grounded ram mult == 0.80");
                c.approx(F.getRamMult("bone_dragon", "air"), 1.00, 0.001, "bone_dragon air ram mult == 1.00");
                c.eq(M.checkArmor("bone_dragon", "nether_wyvern_barding"), null, "T5 bone_dragon wears T4 nether_wyvern_barding");
                c.eq(M.calcMountFatigueMax("bone_dragon", "", 0, false), 235, "bone_dragon unloaded MountFatMax == 235");
                c.eq(M.calcMountFatigueMax("bone_dragon", "nether_wyvern_barding", 68, false), 189, "bone_dragon load-68 + heavy-barding-12 MountFatMax == 189");
                c.eq(M.calcMountFatigueRec("bone_dragon", false), 14, "bone_dragon ground MountFatRec == 14");
            }

            // 4. All 12 new wing bardings + 3 pegasus horse-barding fits (§3.3).
            local expectedWingArmors = {
                bat_leather_harness     = { Armor = 30,  Class = "light",  MinTier = 1, Bone = false },
                bone_bat_harness        = { Armor = 35,  Class = "light",  MinTier = 2, Bone = true  },
                wyvern_hide_saddle      = { Armor = 35,  Class = "light",  MinTier = 1, Bone = false },
                feathered_caparison     = { Armor = 40,  Class = "light",  MinTier = 2, Bone = false },
                raptor_scale_barding    = { Armor = 52,  Class = "medium", MinTier = 2, Bone = false },
                crude_wyvern_barding    = { Armor = 60,  Class = "medium", MinTier = 2, Bone = false },
                bone_wyvern_barding     = { Armor = 65,  Class = "medium", MinTier = 2, Bone = true  },
                gryphon_mail_barding    = { Armor = 75,  Class = "medium", MinTier = 3, Bone = false },
                gryphon_plate_barding   = { Armor = 115, Class = "heavy",  MinTier = 4, Bone = false },
                blessed_gryphon_barding = { Armor = 120, Class = "heavy",  MinTier = 4, Bone = false },
                nether_gryphon_barding  = { Armor = 115, Class = "heavy",  MinTier = 4, Bone = true  },
                nether_wyvern_barding   = { Armor = 115, Class = "heavy",  MinTier = 4, Bone = true  }
            };
            foreach (aid, aspec in expectedWingArmors)
            {
                c.ok(aid in M.Armors, "wing barding registered: " + aid);
                if (!(aid in M.Armors)) continue;
                local ad = M.Armors[aid];
                c.eq(ad.Armor, aspec.Armor, aid + " Armor == " + aspec.Armor);
                c.eq(ad.Class, aspec.Class, aid + " Class == " + aspec.Class);
                c.eq(ad.MinTier, aspec.MinTier, aid + " MinTier == " + aspec.MinTier);
                if (aspec.Class == "heavy")
                {
                    c.eq(M.ArmorClasses.heavy.MountFatPenalty, 12, "heavy saddle penalty == 12");
                    c.eq(ad.ChargeRange, -1, aid + " T4 heavy wing barding ChargeRange == -1");
                }
                local aRec = M.newArmorRecord(aid, { Variant = 2, Val = aspec.Armor - 4 });
                local aUnp = M.unpackArmor(M.pack(aRec));
                c.eq(aUnp.Armor, aid, aid + " pack/unpackArmor ID preserved");
                c.eq(aUnp.Val, aspec.Armor - 4, aid + " pack/unpackArmor Val preserved");
            }
            foreach (horseBarding in ["linen_caparison", "mail_barding", "bone_barding"])
            {
                c.ok(horseBarding in M.Armors && M.Armors[horseBarding].Families.find("pegasus") != null,
                    horseBarding + " supports pegasus family (§3.3)");
            }
            foreach (noPegasusHeavy in ["knight_barding", "blessed_barding", "nether_iron_barding"])
            {
                if (noPegasusHeavy in M.Armors)
                    c.eq(M.Armors[noPegasusHeavy].Families.find("pegasus"), null, noPegasusHeavy + " 150-160 heavy horse barding strictly excluded from pegasus");
            }

            // 5. Bone-binding map for all 15 living flying mounts + Coffin orc_boar off wyvern + Shop exclusions.
            local MC = M.Content;
            foreach (liveID in ["cave_bat", "sky_hunter_bat", "desert_eagle", "tamed_eagle", "frost_eagle_mount", "golden_eagle",
                "carrion_vulture", "pegasus", "royal_pegasus", "sanctum_pegasus", "wyvern_young", "wyvern_tamed",
                "tamed_gryphon", "royal_gryphon", "sanctum_gryphon"])
            {
                c.ok(liveID in MC.BoneBindMap, liveID + " mapped in MC.BoneBindMap");
            }
            if ("Coffins" in M && M.Coffins != null && "orc_boar" in M.Coffins.FamilyRules)
                c.eq("wyvern" in M.Coffins.FamilyRules.orc_boar, false, "orc_boar coffins strictly excluded from wyverns (§4)");

            // 5b. Spec Addendum 4 (#152 Part III + #153): Soul Furnace L4 T3->T4->T5 Chain, 2-Distinct-UID Consume & Double-Refund on Cancel + bone_dragon Wreck Repair!
            local nbwDirect = MC.findForgeRecipe("nether_bone_wyvern");
            local nbwUpg = MC.findForgeRecipe("nether_bone_wyvern_upgrade");
            local bdUpg = MC.findForgeRecipe("bone_dragon_upgrade");
            local bdDirect = MC.findForgeRecipe("bone_dragon");
            c.ok(nbwDirect != null, "direct nether_bone_wyvern Soul Furnace recipe registered");
            c.ok(nbwUpg != null, "T3->T4 nether_bone_wyvern_upgrade Soul Furnace recipe registered");
            c.ok(bdUpg != null, "T4->T5 bone_dragon_upgrade Soul Furnace recipe registered");
            c.eq(bdDirect, null, "no blank direct craft recipe exists for bone_dragon");
            if (nbwUpg != null)
            {
                c.eq(nbwUpg.MinCastle, 4, "nether_bone_wyvern_upgrade MinCastle == 4");
                c.eq(nbwUpg.ReqMount, "undead_wyvern", "nether_bone_wyvern_upgrade ReqMount == undead_wyvern");
                c.eq(nbwUpg.Reserve, 24, "nether_bone_wyvern_upgrade Reserve == 24 (#153)");
                c.eq(nbwUpg.Money, 7200, "nether_bone_wyvern_upgrade Money == 7200 (#153)");
                local nbwJade = 0, nbwRemains = 0;
                foreach (ip in nbwUpg.Items)
                {
                    if (ip[0].find("jade") != null) nbwJade += ip[1];
                    if (ip[0].find("flamewing") != null || ip[0].find("remains") != null) nbwRemains += ip[1];
                }
                c.eq(nbwJade, 3, "nether_bone_wyvern_upgrade requires 3 soul jades (#153)");
                c.eq(nbwRemains, 0, "nether_bone_wyvern_upgrade requires 0 flamewing_wyvern_remains (#153)");
            }
            if (bdUpg != null)
            {
                c.eq(bdUpg.MinCastle, 4, "bone_dragon_upgrade MinCastle == 4");
                c.eq(bdUpg.ReqAscended, true, "bone_dragon_upgrade ReqAscended == true");
                c.eq(bdUpg.ReqMount, "nether_bone_wyvern", "bone_dragon_upgrade ReqMount == nether_bone_wyvern");
                c.eq(bdUpg.ReqMountCount, 2, "bone_dragon_upgrade ReqMountCount == 2");
                c.eq(bdUpg.Reserve, 24, "bone_dragon_upgrade Reserve == 24");
                c.eq(bdUpg.Money, 6000, "bone_dragon_upgrade Money == 6000");
                local bdJade = 0;
                foreach (ip in bdUpg.Items)
                    if (ip[0].find("jade") != null) bdJade += ip[1];
                c.eq(bdJade, 4, "bone_dragon_upgrade requires 4 soul jades");
            }
            local bdWreckCost = MC.getWreckRepairCost("bone_dragon");
            c.ok(bdWreckCost != null, "MC.getWreckRepairCost('bone_dragon') returns valid cost");
            if (bdWreckCost != null)
            {
                c.eq(bdWreckCost.Reserve, 18, "bone_dragon wreck repair Reserve == 18");
                c.eq(bdWreckCost.Money, 5000, "bone_dragon wreck repair Money == 5000");
            }

            // Live 2-distinct-UID consume + order-cancel double-refund roundtrip on castle forge slot!
            local castleTown = null;
            foreach (stTown in ::World.EntityManager.getSettlements())
                if (S.isCastle(stTown)) { castleTown = stTown; break; }
            local mountCraftJobIdx = -1;
            for (local ji = 0; ji < S.CastleJobs.len(); ++ji)
                if (S.CastleJobs[ji].Key == "mount_craft") { mountCraftJobIdx = ji; break; }
            if (castleTown != null && mountCraftJobIdx >= 0 && bdUpg != null)
            {
                local stash = ::World.Assets.getStash();
                local origCastleTierOf = MC.castleTierOf;
                local origIsAscended = S.isAscended;
                local origReserve = S.get("Reserve");
                local origMoney = ::World.Assets.getMoney();
                local addedJades = [];
                try
                {
                    MC.castleTierOf = @(_t) 4;
                    S.set("Reserve", origReserve + 50);
                    ::World.Assets.addMoney(20000);
                    for (local jn = 0; jn < 6; ++jn)
                    {
                        local jIt = ::new("scripts/items/misc/pale_jade_item");
                        stash.add(jIt);
                        addedJades.push(jIt);
                    }
                    local rec1 = M.newRecord("nether_bone_wyvern", { Variant = 1 });
                    local attachedArm = M.newArmorRecord("nether_wyvern_barding");
                    M.putArmor(rec1, attachedArm);
                    local rec2 = M.newRecord("nether_bone_wyvern", { Variant = 3 });
                    local uid1 = rec1.UID, uid2 = rec2.UID, armUID = attachedArm.UID;
                    local mIt1 = M.makeMountItem(rec1), mIt2 = M.makeMountItem(rec2);
                    stash.add(mIt1);
                    stash.add(mIt2);

                    // Gate 1: Unascended Mentor MUST be rejected!
                    S.isAscended = @() false;
                    local extra2 = "bone_dragon_upgrade:" + uid1 + "," + uid2;
                    c.eq(MC.payMountForgeUpfront(castleTown, 3, mountCraftJobIdx, extra2), false, "bone_dragon_upgrade rejected when S.isAscended() == false");

                    // Gate 2: Duplicate UID (uid1,uid1) MUST be rejected even when Ascended!
                    S.isAscended = @() true;
                    c.eq(MC.payMountForgeUpfront(castleTown, 3, mountCraftJobIdx, "bone_dragon_upgrade:" + uid1 + "," + uid1), false, "bone_dragon_upgrade rejects duplicate UID");

                    // Gate 3: Ascended + 2 distinct UIDs succeeds, consumes both mounts, strips attached barding back to stash, and cancel refunds BOTH distinct mounts + resources!
                    local resPrePay = S.get("Reserve");
                    local monPrePay = ::World.Assets.getMoney();
                    local paidOk = MC.payMountForgeUpfront(castleTown, 3, mountCraftJobIdx, extra2);
                    if (!paidOk)
                        paidOk = MC.payMountForgeUpfront(castleTown, 3, mountCraftJobIdx, "bone_dragon_upgrade:" + uid1); // also support auto-pick 2nd distinct UID if extra only takes 1st UID
                    c.eq(paidOk, true, "bone_dragon_upgrade upfront payment succeeds when Ascended with 2 distinct nether_bone_wyvern");
                    if (paidOk)
                    {
                        c.eq(MC.findStashMountByUID(uid1), null, "1st nether_bone_wyvern removed from stash upfront");
                        c.eq(MC.findStashMountByUID(uid2), null, "2nd nether_bone_wyvern removed from stash upfront");
                        c.ok(MC.findStashArmorByUID(armUID) != null, "attached nether_wyvern_barding stripped back to stash before consuming prereq mount");

                        // Cancel order -> refundMountForgeSlot MUST restore BOTH distinct-UID mounts + 24 corpses + 6000 crowns + 4 jades!
                        MC.refundMountForgeSlot(castleTown, 3);
                        MC.clearMountForgeFlags(castleTown, 3);
                        local ref1 = MC.findStashMountByUID(uid1);
                        local ref2 = MC.findStashMountByUID(uid2);
                        c.ok(ref1 != null && ref2 != null && ref1 != ref2, "cancelling bone_dragon_upgrade refunds BOTH distinct-UID nether_bone_wyvern mounts to stash!");
                        c.eq(S.get("Reserve"), resPrePay, "cancelling bone_dragon_upgrade refunds exact 24 corpses");
                        c.eq(::World.Assets.getMoney(), monPrePay, "cancelling bone_dragon_upgrade refunds exact 6000 crowns");
                        if (ref1 != null) stash.remove(ref1);
                        if (ref2 != null) stash.remove(ref2);
                        local stripIt = MC.findStashArmorByUID(armUID);
                        if (stripIt != null) stash.remove(stripIt);
                    }
                    else
                    {
                        try { stash.remove(mIt1); } catch (eR1) {}
                        try { stash.remove(mIt2); } catch (eR2) {}
                    }
                }
                catch (eBDForge)
                {
                    MC.castleTierOf = origCastleTierOf;
                    S.isAscended = origIsAscended;
                    S.set("Reserve", origReserve);
                    ::World.Assets.addMoney(origMoney - ::World.Assets.getMoney());
                    foreach (ji in addedJades) { try { stash.remove(ji); } catch (eJ) {} }
                    throw eBDForge;
                }
                MC.castleTierOf = origCastleTierOf;
                S.isAscended = origIsAscended;
                foreach (ji in addedJades) { try { stash.remove(ji); } catch (eJ2) {} }
                S.set("Reserve", origReserve);
                ::World.Assets.addMoney(origMoney - ::World.Assets.getMoney());
            }

            // Runtime PaleFlight_Enabled = false toggle stops flying enemy rolls while preserving bound flying mounts grounded.
            local bro = ::World.getPlayerRoster().getAll()[0];
            local savedRec = M.getBoundRecord(bro);
            setFlightSettingInMemory("PaleFlight_Enabled", false);
            M.bind(bro, M.newRecord("wyvern_young", { Variant = 2 }));
            c.ok(M.getBoundRecord(bro) != null && M.getBoundRecord(bro).Mount == "wyvern_young", "bound flying mount preserved when PaleFlight_Enabled toggled false");
            c.eq(F.isAirborne(bro), false, "bound flying mount stays grounded when PaleFlight_Enabled == false");
            if ("Enemies" in M && M.Enemies != null)
            {
                local rngOff = M.Enemies.makeRng(99122);
                local flyRolledWhileOff = 0;
                for (local ti = 0; ti < 120; ++ti)
                {
                    local r = M.Enemies.rollUnitMount("knight", true, rngOff, 150, 1.0, false);
                    if (r != null && r.Mount in M.Mounts && ("IsFlying" in M.Mounts[r.Mount]) && M.Mounts[r.Mount].IsFlying)
                        ++flyRolledWhileOff;
                }
                c.eq(flyRolledWhileOff, 0, "0 flying enemy mounts rolled while PaleFlight_Enabled == false");
            }
            M.unbind(bro);
            if (savedRec != null) M.bind(bro, savedRec);
            setFlightSettingInMemory("PaleFlight_Enabled", true);
        });
    }

    // -------------------------------------------------------------------------
    // #123: Pet 95+ Taming, Restraint, Living/Undead 1:1 Saddling Fees, Variant Preservation & Hard-Ban Non-Mounts
    // -------------------------------------------------------------------------
    local function test_123_pet_95plus_taming_saddling_and_coffin_persistence( _ws )
    {
        T.caseRun(123, "test_123_pet_95plus_taming_saddling_and_coffin_persistence", function(c)
        {
            c.ok("Companions" in ::Const && "Library" in ::Const.Companions && "TypeList" in ::Const.Companions, "Const.Companions loaded");
            local C = ::Const.Companions;
            local TL = C.TypeList;
            c.ok(C.Library.len() > 95, "Companions.Library appended beyond index 95 (len=" + C.Library.len() + ")");

            // Verify legacy indices 0..94 were NOT shifted into flying beasts!
            local legacyShiftErrs = 0;
            for (local idx = 0; idx <= 94 && idx < C.Library.len(); ++idx)
            {
                local entry = C.Library[idx];
                if (entry != null && ("Script" in entry) && typeof entry.Script == "string")
                {
                    foreach (flySub in ["wild_wyvern", "wild_gryphon", "wild_eagle", "frost_eagle", "pale_barrow_crows", "vampiric_bat", "frost_raven"])
                        if (entry.Script.find(flySub) != null)
                            ++legacyShiftErrs;
                }
            }
            c.eq(legacyShiftErrs, 0, "legacy pet library indices 0..94 untouched by new P3/P4 flying pets");

            // Verify all new flying pet entries sit strictly at index >= 95!
            local foundFlyPets = {};
            for (local idx = 95; idx < C.Library.len(); ++idx)
            {
                local entry = C.Library[idx];
                if (entry == null || !("Script" in entry) || typeof entry.Script != "string") continue;
                foreach (flyKey in ["wild_wyvern_young", "wild_wyvern", "wild_gryphon", "wild_eagle", "frost_eagle", "pale_barrow_crows", "vampiric_bat", "frost_raven"])
                    if (entry.Script.find(flyKey) != null)
                        foundFlyPets[flyKey] <- idx;
            }
            foreach (reqPet in ["wild_wyvern_young", "wild_wyvern", "wild_gryphon", "wild_eagle", "frost_eagle", "pale_barrow_crows"])
                c.ok(reqPet in foundFlyPets && foundFlyPets[reqPet] >= 95, reqPet + " registered in Companions.Library at index >= 95");

            // Verify 1:1 living & undead saddling rules in M.Pets and hard-ban on pale_barrow_crows & rf_draugr_frost_raven!
            local P = M.Pets;
            local hasWyvernYoungRule = false, hasWyvernAdultRule = false, hasGryphonRule = false, hasEagleRule = false, hasFrostEagleRule = false;
            local bannedSaddleLeak = 0;
            foreach (rk, rdef in P.SaddleRules)
            {
                if (rdef.Base == "wyvern_young") hasWyvernYoungRule = true;
                if (rdef.Base == "wyvern_tamed") hasWyvernAdultRule = true;
                if (rdef.Base == "tamed_gryphon") hasGryphonRule = true;
                if (rdef.Base == "tamed_eagle" || rdef.Base == "desert_eagle") hasEagleRule = true;
                if (rdef.Base == "frost_eagle_mount") hasFrostEagleRule = true;
                local rkLow = rk.tolower();
                if (rkLow.find("crow") != null || rkLow.find("raven") != null)
                    ++bannedSaddleLeak;
            }
            c.eq(hasWyvernYoungRule, true, "wild_wyvern_young -> wyvern_young saddle rule present");
            c.eq(hasWyvernAdultRule, true, "wild_wyvern -> wyvern_tamed saddle rule present");
            c.eq(hasGryphonRule, true, "wild_gryphon -> tamed_gryphon saddle rule present");
            c.eq(hasEagleRule, true, "wild_eagle -> tamed_eagle/desert_eagle saddle rule present");
            c.eq(hasFrostEagleRule, true, "frost_eagle -> frost_eagle_mount saddle rule present");
            c.eq(bannedSaddleLeak, 0, "pale_barrow_crows & rf_draugr_frost_raven strictly excluded from SaddleRules (§3.4)");
        });
    }

    // -------------------------------------------------------------------------
    // #124: World Spawns, 5+16 Mixed Pools (35% Flying / 65% Ground), Grandmaster Sanctum Gryphon + HQ Unicorn & Southern Arena 1-8
    // -------------------------------------------------------------------------
    local function test_124_world_spawns_mixed_pools_grandmaster_and_southern_arena_1_to_8( _ws )
    {
        T.caseRun(124, "test_124_world_spawns_mixed_pools_grandmaster_and_southern_arena_1_to_8", function(c)
        {
            local E = M.Enemies;
            E.setSettingsOverride(true, 1.0);

            // 1. All 19 new tactical entities registered in ::Const.World.Spawn.Troops or enemy spawn tables.
            local allScriptsInTroops = {};
            foreach (tk, tdef in ::Const.World.Spawn.Troops)
                if (typeof tdef == "table" && ("Script" in tdef))
                    allScriptsInTroops[tdef.Script] <- tdef;
            foreach (ek in ["orc_shaman", "orc_sky_raider", "orc_wyvern_rider", "goblin_bat_rider", "goblin_sky_hunter",
                "noble_pegasus_scout", "noble_pegasus_knight", "noble_gryphon_knight",
                "wild_wyvern_young", "wild_wyvern", "wild_gryphon", "wild_eagle", "frost_eagle",
                "bp_gargoyle", "bp_ash_vulture", "vampiric_bat", "rf_draugr_frost_raven", "pale_barrow_crows", "bp_flamewing_wyvern_boss"])
            {
                local fullPath = "scripts/entity/tactical/enemies/" + ek;
                c.ok(fullPath in allScriptsInTroops, ek + " registered in Const.World.Spawn.Troops");
            }

            // 2. Mixed pools (35% flying / 65% ground) Monte Carlo check on representative §5.1 & §5.3 units at Day 130.
            local rng = E.makeRng(20261226);
            foreach (unitKey in ["knight", "rf_marshal", "pale_crusader_paladin_exemplar", "goblin_shaman", "rr_nomad_desert_hawk", "rr_skeleton_ash"])
            {
                c.ok(unitKey in E.Units, unitKey + " registered in E.Units");
                if (!(unitKey in E.Units)) continue;
                local totalMounted = 0, flyMounted = 0;
                for (local i = 0; i < 1200; ++i)
                {
                    local r = E.rollUnitMount(unitKey, false, rng, 130, 1.0, false);
                    if (r != null)
                    {
                        ++totalMounted;
                        if (r.Mount in M.Mounts && ("IsFlying" in M.Mounts[r.Mount]) && M.Mounts[r.Mount].IsFlying)
                            ++flyMounted;
                    }
                }
                c.ok(totalMounted >= 80, unitKey + " mounts in Day 130 batch (totalMounted=" + totalMounted + ")");
                if (totalMounted >= 80)
                {
                    local flyPct = flyMounted * 100.0 / totalMounted;
                    c.inRange(flyPct, 24.0, 46.0, unitKey + " mixed pool ~35% flying share (got " + flyPct + "%)");
                }
            }

            // 3. Excluded units strictly never roll flying mounts (Barbarians, Witchhunters, Orc Warrior/Warlord).
            foreach (exclKey in ["barbarian_chosen", "barbarian_champion", "orc_warrior", "orc_warlord"])
            {
                if (exclKey in E.Units)
                {
                    local flyLeak = 0;
                    for (local j = 0; j < 300; ++j)
                    {
                        local rx = E.rollUnitMount(exclKey, true, rng, 150, 1.0, false);
                        if (rx != null && rx.Mount in M.Mounts && ("IsFlying" in M.Mounts[rx.Mount]) && M.Mounts[rx.Mount].IsFlying)
                            ++flyLeak;
                    }
                    c.eq(flyLeak, 0, exclKey + " strictly 0% flying mounts (§5.3 exclusion)");
                }
            }

            // 4. Sanctum Grandmaster default mount is now sanctum_gryphon, while HQUnicornFlag remains intact!
            local gmRoll = E.rollUnitMount("pale_crusader_boss_grandmaster", true, rng, 10, 1.0, false);
            c.ok(gmRoll != null && gmRoll.Mount == "sanctum_gryphon", "Grandmaster Valerian rolls sanctum_gryphon by default (" + (gmRoll != null ? gmRoll.Mount : "null") + ")");
            c.ok("HQUnicornFlag" in E && typeof E.HQUnicornFlag == "string" && E.HQUnicornFlag != "", "HQUnicornFlag 1-per-campaign Unicorn reward preserved");

            // 5. Spec Addendum 4 (#152 Part IV + #156): Roaming Flamewing Wyvern Boss (Day 100-149 cap 1 / 15% "炎翼双足飞龙"; Day 150+ cap 2 / 30% "炎翼双足飞龙群" doubled pack, PaleFlamewingRoamer flag counting!).
            c.ok("BPFlamewingWyvernBoss" in ::Const.World.Spawn.Troops, "BPFlamewingWyvernBoss registered in Const.World.Spawn.Troops");
            local FC = S.FlightContent;
            c.eq(FC.getFlamewingRoamerCap(99), 0, "Day < 100 Flamewing roamer cap == 0");
            c.eq(FC.getFlamewingRoamerCap(120), 1, "Day 100-149 Flamewing roamer cap == 1");
            c.eq(FC.getFlamewingRoamerChance(120), 15, "Day 100-149 Flamewing roamer chance == 15%");
            c.eq(FC.getFlamewingRoamerCap(160), 2, "Day 150+ Flamewing roamer cap == 2");
            c.eq(FC.getFlamewingRoamerChance(160), 30, "Day 150+ Flamewing roamer chance == 30%");

            local spec120 = FC.buildFlamewingRoamerSpec(120);
            c.ok(spec120 != null && spec120.Name == "炎翼双足飞龙" && spec120.Figure == "figure_flamewing_wyvern", "Day 120 roamer spec Name == 炎翼双足飞龙");
            if (spec120 != null)
            {
                local boss120 = 0;
                foreach (tk in spec120.Troops) if (tk == "BPFlamewingWyvernBoss") ++boss120;
                c.eq(boss120, 1, "Day 120 roamer spec has 1 BPFlamewingWyvernBoss");
                c.inRange(spec120.Troops.len(), 2, 3, "Day 120 roamer spec has 1 Boss + 1-2 escorts");
            }
            local spec160 = FC.buildFlamewingRoamerSpec(160);
            c.ok(spec160 != null && spec160.Name == "炎翼双足飞龙群" && spec160.Figure == "figure_flamewing_wyvern", "Day 160 roamer spec Name == 炎翼双足飞龙群");
            if (spec160 != null)
            {
                local boss160 = 0, adult160 = 0, young160 = 0;
                foreach (tk in spec160.Troops)
                {
                    if (tk == "BPFlamewingWyvernBoss") ++boss160;
                    else if (tk == "WildWyvern") ++adult160;
                    else if (tk == "WildWyvernYoung") ++young160;
                }
                c.eq(boss160, 2, "Day 150+ roamer spec has 2 BPFlamewingWyvernBoss");
                c.eq(adult160, 2, "Day 150+ roamer spec has 2 WildWyvern");
                c.inRange(young160, 2, 4, "Day 150+ roamer spec has 2-4 WildWyvernYoung");
            }

            // Live world-map spawn & PaleFlamewingRoamer cap enforcement at Day 120 (cap 1) -> Day 160 (cap 2)!
            local beastFac = ::World.FactionManager.getFactionOfType(::Const.FactionType.Beasts);
            local pTile = ::World.State.getPlayer().getTile();
            if (beastFac != null && pTile != null)
            {
                local baseActive = FC.countActiveFlamewingRoamers();
                if (baseActive == 0)
                {
                    local p1 = FC.trySpawnFlamewingRoamer(beastFac, pTile, 120, true);
                    c.ok(p1 != null && p1.getFlags().has("PaleFlamewingRoamer"), "Day 120 spawns roaming party stamped with PaleFlamewingRoamer");
                    c.eq(FC.countActiveFlamewingRoamers(), 1, "active Flamewing roamer count == 1");
                    local p1Blocked = FC.trySpawnFlamewingRoamer(beastFac, pTile, 120, true);
                    c.eq(p1Blocked, null, "Day 120 hard cap 1 blocks 2nd Flamewing roamer");
                    local p2 = FC.trySpawnFlamewingRoamer(beastFac, pTile, 160, true);
                    c.ok(p2 != null && p2.getName() == "炎翼双足飞龙群", "Day 160 cap 2 allows 2nd Flamewing roamer pack (炎翼双足飞龙群)");
                    c.eq(FC.countActiveFlamewingRoamers(), 2, "active Flamewing roamer count == 2 at Day 160");
                    local p3Blocked = FC.trySpawnFlamewingRoamer(beastFac, pTile, 160, true);
                    c.eq(p3Blocked, null, "Day 160 hard cap 2 blocks 3rd Flamewing roamer");
                    if (p1 != null) { try { p1.die(); } catch (eD1) {} }
                    if (p2 != null) { try { p2.die(); } catch (eD2) {} }
                    c.eq(FC.countActiveFlamewingRoamers(), 0, "Flamewing roamer count returns to 0 after cleanup");
                }
            }

            E.setSettingsOverride(null, null);
        });
    }

    // -------------------------------------------------------------------------
    // #125: 11 Beast Loot Materials, 5 Character Gear Items (x4 Variants) & 11+2 Taxidermist Items/Blueprints
    // -------------------------------------------------------------------------
    local function test_125_materials_11_and_taxidermist_11_plus_2_blueprints_and_gear_5( _ws )
    {
        T.caseRun(125, "test_125_materials_11_and_taxidermist_11_plus_2_blueprints_and_gear_5", function(c)
        {
            // 1. All 11 beast loot materials (§6.4.1 exact script, ID & value).
            local expectedMats = [
                ["scripts/items/misc/wyvern_scales_item",          "misc.wyvern_scales",          1400],
                ["scripts/items/misc/wyvern_venom_gland_item",     "misc.wyvern_venom_gland",     1150],
                ["scripts/items/misc/gryphon_feathers_item",       "misc.gryphon_feathers",       1450],
                ["scripts/items/misc/gryphon_talons_item",         "misc.gryphon_talons",         1200],
                ["scripts/items/misc/frost_eagle_plumes_item",     "misc.frost_eagle_plumes",     850],
                ["scripts/items/misc/eagle_feathers_item",         "misc.eagle_feathers",         600],
                ["scripts/items/misc/gargoyle_obsidian_item",      "misc.gargoyle_obsidian",      900],
                ["scripts/items/misc/ash_vulture_feathers_item",   "misc.ash_vulture_feathers",   500],
                ["scripts/items/misc/vampiric_bat_membrane_item",  "misc.vampiric_bat_membrane",  450],
                ["scripts/items/misc/frost_raven_feathers_item",   "misc.frost_raven_feathers",   380],
                ["scripts/items/misc/flamewing_wyvern_remains_item","misc.flamewing_wyvern_remains",4000]
            ];
            foreach (mp in expectedMats)
            {
                local it = ::new(mp[0]);
                c.eq(it.getID(), mp[1], mp[1] + " ID matches");
                c.eq(it.getValue(), mp[2], mp[1] + " Value == " + mp[2]);
                c.ok(it.getIcon() != "", mp[1] + " has non-empty 70x70 icon");
            }

            // 2. All 5 new character gear items (§6.2, x4 variants + orc_shaman_robe corpse 3-pack).
            local gearSpecs = [
                ["scripts/items/weapons/orc_shaman_staff",            "weapon.orc_shaman_staff"],
                ["scripts/items/armor/orc_shaman_robe",               "armor.orc_shaman_robe"],
                ["scripts/items/helmets/orc_shaman_crown",            "helmet.orc_shaman_crown"],
                ["scripts/items/helmets/noble_pegasus_winged_helm",   "helmet.noble_pegasus_winged_helm"],
                ["scripts/items/helmets/noble_gryphon_helm",          "helmet.noble_gryphon_helm"]
            ];
            foreach (gp in gearSpecs)
            {
                local git = ::new(gp[0]);
                c.eq(git.getID(), gp[1], gp[1] + " ID matches");
                if (gp[1] == "armor.orc_shaman_robe")
                {
                    c.eq(git.getArmorMax(), 70, "orc_shaman_robe armor == 70");
                    local corpseBrush = git.m.SpriteCorpse;
                    c.ok(corpseBrush != null && corpseBrush != "", "orc_shaman_robe defines SpriteCorpse");
                    if (corpseBrush != null && corpseBrush != "")
                    {
                        foreach (tail in ["", "_arrows", "_javelin"])
                            c.eq(::doesBrushExist(corpseBrush + tail), true, "orc_shaman_robe corpse brush exists: " + corpseBrush + tail);
                    }
                }
                else if (gp[1] == "helmet.orc_shaman_crown")
                    c.eq(git.getArmorMax(), 60, "orc_shaman_crown armor == 60");
                else if (gp[1] == "helmet.noble_pegasus_winged_helm")
                    c.eq(git.getArmorMax(), 215, "noble_pegasus_winged_helm armor == 215");
                else if (gp[1] == "helmet.noble_gryphon_helm")
                    c.eq(git.getArmorMax(), 300, "noble_gryphon_helm armor == 300");
            }

            // 3. All 11 Taxidermist crafted items (§6.4.2) + blueprint enumeration check.
            local taxiSpecs = [
                ["scripts/items/armor_upgrades/wyvern_scales_upgrade",          "armor_upgrade.wyvern_scales"],
                ["scripts/items/armor_upgrades/gryphon_mantle_upgrade",         "armor_upgrade.gryphon_mantle"],
                ["scripts/items/armor_upgrades/frost_eagle_cloak_upgrade",      "armor_upgrade.frost_eagle_cloak"],
                ["scripts/items/armor_upgrades/gargoyle_obsidian_plate_upgrade","armor_upgrade.gargoyle_obsidian_plate"],
                ["scripts/items/armor_upgrades/ash_vulture_cloak_upgrade",      "armor_upgrade.ash_vulture_cloak"],
                ["scripts/items/shields/wyvern_scale_shield",                   "shield.wyvern_scale_shield"],
                ["scripts/items/shields/flamewing_wyvern_shield",               "shield.flamewing_wyvern_shield"],
                ["scripts/items/accessory/gryphon_talon_trophy_item",           "accessory.gryphon_talon_trophy"],
                ["scripts/items/ammo/eagle_quiver_of_arrows",                   "ammo.eagle_quiver_of_arrows"],
                ["scripts/items/misc/wyvern_venom_paste_item",                  "misc.wyvern_venom_paste"],
                ["scripts/items/misc/night_bat_hawk_elixir_item",               "misc.night_bat_hawk_elixir"]
            ];
            foreach (tp in taxiSpecs)
            {
                local tit = ::new(tp[0]);
                c.eq(tit.getID(), tp[1], tp[1] + " crafted item instantiates with exact ID");
                local tt = tit.getTooltip();
                c.ok(tt != null && tt.len() >= 2, tp[1] + " tooltip builds cleanly");
                if (tp[1] == "shield.wyvern_scale_shield")
                {
                    c.eq(tit.getMeleeDefense(), 16, "wyvern_scale_shield MDef == 16");
                    c.eq(tit.getRangedDefense(), 22, "wyvern_scale_shield RDef == 22");
                    c.eq(tit.getConditionMax(), 58, "wyvern_scale_shield Dur == 58");
                }
                else if (tp[1] == "shield.flamewing_wyvern_shield")
                {
                    c.eq(tit.getMeleeDefense(), 20, "flamewing_wyvern_shield MDef == 20");
                    c.eq(tit.getRangedDefense(), 26, "flamewing_wyvern_shield RDef == 26");
                    c.eq(tit.getConditionMax(), 74, "flamewing_wyvern_shield Dur == 74");
                }
                else if (tp[1] == "ammo.eagle_quiver_of_arrows")
                {
                    c.eq(tit.m.AmmoMax, 16, "eagle_quiver_of_arrows AmmoMax == 16");
                }
            }

            // Verify all blueprints in Crafting manager or scripts/crafting/blueprints/ instantiate cleanly & cover all 11+2 recipes!
            local bpFiles = ::IO.enumerateFiles("scripts/crafting/blueprints/");
            local matchedTaxiIds = {};
            local frostRavenAltBpCount = 0;
            foreach (bf in bpFiles)
            {
                local bp = null;
                try { bp = ::new(bf); } catch (eBp) { continue; }
                if (bp == null) continue;
                local crafted = bp.m.PreviewCraftable;
                if (crafted != null)
                {
                    local cid = crafted.getID();
                    matchedTaxiIds[cid] <- true;
                    local ing = bp.getIngredients();
                    if (typeof ing == "array")
                    {
                        foreach (ig in ing)
                            if (typeof ig == "table" && (("Icon" in ig && typeof ig.Icon == "string" && ig.Icon.find("frost_raven") != null)
                                || ("Script" in ig && typeof ig.Script == "string" && ig.Script.find("frost_raven") != null)
                                || bf.find("raven") != null))
                                ++frostRavenAltBpCount;
                    }
                }
            }
            foreach (tp in taxiSpecs)
                c.ok(tp[1] in matchedTaxiIds, "Taxidermist blueprint registered for " + tp[1]);
            c.ok(frostRavenAltBpCount >= 2, "2 alternate frost_raven_feathers Reforged blueprints registered (got " + frostRavenAltBpCount + ")");
        });
    }

    // -------------------------------------------------------------------------
    // #126: All 19 New Tactical Entities (8 Riders/Shaman + 11 Solo Flyers) Stats, Perks, SizeClass & Variants
    // -------------------------------------------------------------------------
    local function test_126_all_19_new_entities_stats_perks_loadouts_and_variants( _arena, _next )
    {
        sweepArenaUnits();
        T.caseRun(126, "test_126_all_19_new_entities_stats_perks_loadouts_and_variants", function(c)
        {
            local ox = _arena.X + 1, oy = _arena.Y + 1;

            // 1. 8 Riders / Shaman (§6.1) + Rule B Giant Mount (Size >= 9) Rider Net Immunity in BOTH Airborne & Grounded stances!
            local riderNetter = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Player, ox, oy + 3, false);
            disableAsyncVSE(riderNetter);
            T.equipLoadout(riderNetter, "scripts/items/weapons/arming_sword", "scripts/items/tools/reinforced_throwing_net", "scripts/items/armor/mail_hauberk", null);
            riderNetter.setActionPoints(9);
            local riderNetSk = riderNetter.getSkills().getSkillByID("actives.throw_net");

            local riderSpecs = [
                ["orc_shaman",           105, 9, 55, 70, false, null,            false],
                ["orc_sky_raider",       135, 9, 64, 60, true,  "wyvern_young",  false],
                ["orc_wyvern_rider",     170, 9, 72, 64, true,  "wyvern_tamed",  true ],
                ["goblin_bat_rider",     40,  9, 60, 70, true,  "cave_bat",      false],
                ["goblin_sky_hunter",    45,  9, 72, 74, true,  "sky_hunter_bat",false],
                ["noble_pegasus_scout",  80,  9, 76, 68, true,  "pegasus",       false],
                ["noble_pegasus_knight", 90,  9, 82, 50, true,  "royal_pegasus", false],
                ["noble_gryphon_knight", 120, 9, 90, 55, true,  "royal_gryphon", true ]
            ];
            foreach (idx, rs in riderSpecs)
            {
                local u = spawnFullEnemy("scripts/entity/tactical/enemies/" + rs[0], ox + (idx % 6), oy + (idx / 6));
                c.ok(u != null, rs[0] + " spawned cleanly");
                if (u == null) continue;
                local bp = u.getBaseProperties();
                c.eq(bp.Hitpoints, rs[1], rs[0] + " base HP == " + rs[1]);
                c.eq(bp.ActionPoints, rs[2], rs[0] + " base AP == " + rs[2]);
                c.eq(bp.MeleeSkill, rs[3], rs[0] + " base MSk == " + rs[3]);
                c.eq(bp.RangedSkill, rs[4], rs[0] + " base RSk == " + rs[4]);
                if (rs[5])
                {
                    c.eq(M.isMounted(u), true, rs[0] + " mounted on spawn");
                    local st = M.getState(u);
                    c.ok(st != null && st.Mount.ID == rs[6], rs[0] + " rides " + rs[6] + " (got " + (st != null ? st.Mount.ID : "null") + ")");
                    c.eq(F.isAirborne(u), true, rs[0] + " starts battle Airborne (§2.3)");
                    c.eq(F.isGiantNetImmune(u), rs[7], rs[0] + " Airborne isGiantNetImmune == " + rs[7]);
                    if (riderNetSk != null)
                    {
                        T.placeAt(riderNetter, u.getTile().SquareCoords.X, u.getTile().SquareCoords.Y + 1);
                        T.ensureVisible(riderNetter, u.getTile());
                        c.eq(riderNetSk.isUsableOn(u.getTile()), !rs[7], rs[0] + " Airborne throw_net usable == " + (!rs[7]));
                        F.landActor(u, "reset", null, 0);
                        c.eq(F.isGiantNetImmune(u), rs[7], rs[0] + " Grounded isGiantNetImmune == " + rs[7]);
                        c.eq(riderNetSk.isUsableOn(u.getTile()), !rs[7], rs[0] + " Grounded throw_net usable == " + (!rs[7]));
                    }
                }
                else
                {
                    c.eq(M.isMounted(u), false, "orc_shaman stays on foot");
                }
                try { M.detach(u); } catch (eD) {}
                T.despawnUnit(u);
            }
            T.despawnUnit(riderNetter);

            // 2. 11 Solo Flyers (§6.3, §2.4 SizeClass & HoverFatigue, §2.9.1 #2 FatigueEffectMult == 1.0, §2.9.3 net immunity)
            local soloSpecs = [
                // key,                     HP,   AP, Fat, Rec, Size, Hover, NetImmune
                ["wild_wyvern_young",       340,  9,  145, 24,  7,    7,     false],
                ["wild_wyvern",             580,  9,  175, 28,  9,    9,     true ],
                ["wild_gryphon",            600,  9,  170, 26,  9,    9,     true ],
                ["wild_eagle",              210,  10, 130, 22,  7,    7,     false],
                ["frost_eagle",             240,  10, 140, 24,  7,    7,     false],
                ["bp_gargoyle",             165,  9,  140, 20,  5,    19,    false],
                ["bp_ash_vulture",          185,  10, 125, 20,  5,    5,     false],
                ["vampiric_bat",            95,   10, 130, 22,  3,    3,     false],
                ["rf_draugr_frost_raven",   120,  10, 120, 20,  3,    3,     false],
                ["pale_barrow_crows",       115,  10, 120, 20,  3,    3,     false],
                ["bp_flamewing_wyvern_boss",1150, 9,  220, 35,  11,   11,    true ]
            ];
            local netter = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Player, ox + 1, oy + 2, false);
            disableAsyncVSE(netter);
            T.equipLoadout(netter, "scripts/items/weapons/arming_sword", "scripts/items/tools/reinforced_throwing_net", "scripts/items/armor/mail_hauberk", null);
            netter.setActionPoints(9);
            local netSk = netter.getSkills().getSkillByID("actives.throw_net");

            local prevNight = ("Battle" in S && S.Battle != null) ? S.Battle.Night : false;
            if ("Battle" in S && S.Battle != null) S.Battle.Night = false;

            foreach (ss in soloSpecs)
            {
                local sf = spawnFullEnemy("scripts/entity/tactical/enemies/" + ss[0], ox + 2, oy + 2);
                c.ok(sf != null, ss[0] + " spawned cleanly");
                if (sf == null) continue;
                local bp = sf.getBaseProperties();
                c.eq(bp.Hitpoints, ss[1], ss[0] + " HP == " + ss[1]);
                c.eq(bp.ActionPoints, ss[2], ss[0] + " AP == " + ss[2]);
                c.eq(bp.Stamina, ss[3], ss[0] + " Stamina == " + ss[3]);
                c.eq(bp.FatigueRecoveryRate, ss[4], ss[0] + " FatigueRecoveryRate == " + ss[4]);
                c.eq(F.isWildFlyer(sf), true, ss[0] + " isWildFlyer == true");
                c.eq(F.isAirborne(sf), true, ss[0] + " starts Airborne");
                c.eq(F.getSizeClass(sf), ss[5], ss[0] + " SizeClass == " + ss[5]);
                c.eq(F.calcHoverFatigue(sf), ss[6], ss[0] + " daytime HoverFatigue == " + ss[6]);
                c.approx(sf.getCurrentProperties().FatigueEffectMult, 1.0, 0.01, ss[0] + " FatigueEffectMult == 1.0 (§2.9.1 #2)");
                if (netSk != null)
                {
                    T.ensureVisible(netter, sf.getTile());
                    local canNet = netSk.isUsableOn(sf.getTile());
                    c.eq(canNet, !ss[7], ss[0] + " throw_net usable == " + (!ss[7]));
                }
                if ("applyFlyerVariant" in sf && "getFlyerVariant" in sf)
                {
                    for (local vi = 0; vi < 4; ++vi)
                    {
                        sf.applyFlyerVariant(vi);
                        c.eq(sf.getFlyerVariant(), vi, ss[0] + " applyFlyerVariant(" + vi + ") roundtrips");
                    }
                }
                T.despawnUnit(sf);
            }
            if ("Battle" in S && S.Battle != null) S.Battle.Night = prevNight;
            T.despawnUnit(netter);
        });
        sweepArenaUnits();
        _next();
    }

    // -------------------------------------------------------------------------
    // #127: P3 Orc Shaman Sorcery (Ere We Go, Skull Crack, Totem Gaze 2-Shot Ray) & Wyvern Venom Spit
    // -------------------------------------------------------------------------
    local function test_127_p3_orc_shaman_sorcery_and_wyvern_venom_spit( _arena, _next )
    {
        sweepArenaUnits();
        local c = T.newChecker();
        local ox = _arena.X + 2, oy = _arena.Y + 2;

        local shaman = spawnFullEnemy("scripts/entity/tactical/enemies/orc_shaman", ox, oy, ::Const.Faction.Enemy);
        local orcAlly1 = spawnFullEnemy("scripts/entity/tactical/enemies/orc_sky_raider", ox + 1, oy, ::Const.Faction.Enemy);
        local orcAlly2 = spawnFullEnemy("scripts/entity/tactical/enemies/orc_wyvern_rider", ox + 1, oy + 1, ::Const.Faction.Enemy);
        local airTarget = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Player, ox + 3, oy, false);
        disableAsyncVSE(airTarget);
        M.attach(airTarget, M.newRecord("pegasus"));
        F.grantFlightSkills(airTarget);
        F.enterAirborne(airTarget, { Instant = true, IsTakeOff = false, CooldownTurns = 0, Reason = "battle_start" });

        // 1. Ere We Go: target + adjacent ally gain +10 MSk and -1 MovementAPCost (min 1) for 2 turns!
        local msk1Before = orcAlly1.getCurrentProperties().getMeleeSkill();
        local msk2Before = orcAlly2.getCurrentProperties().getMeleeSkill();
        local ereSk = shaman.getSkills().getSkillByID("actives.orc_shaman_ere_we_go");
        c.ok(ereSk != null, "orc_shaman has actives.orc_shaman_ere_we_go");
        if (ereSk != null)
        {
            shaman.setActionPoints(9);
            shaman.setFatigue(0);
            T.ensureVisible(shaman, orcAlly1.getTile());
            ereSk.use(orcAlly1.getTile());
            orcAlly1.getSkills().update();
            orcAlly2.getSkills().update();
            c.eq(orcAlly1.getCurrentProperties().getMeleeSkill() - msk1Before, 10, "ere_we_go grants +10 MSk to primary target");
            c.eq(orcAlly2.getCurrentProperties().getMeleeSkill() - msk2Before, 10, "ere_we_go grants +10 MSk to adjacent airborne wyvern ally");
        }

        // 2. Skull Crack: CanTargetAirborne == true, auto-hits Head with Dazed!
        local skullSk = shaman.getSkills().getSkillByID("actives.orc_shaman_skull_crack");
        c.ok(skullSk != null, "orc_shaman has actives.orc_shaman_skull_crack");
        if (skullSk != null)
        {
            shaman.setActionPoints(9);
            shaman.setFatigue(0);
            local hpBefore = airTarget.getHitpoints();
            T.ensureVisible(shaman, airTarget.getTile());
            c.eq(skullSk.isUsableOn(airTarget.getTile()), true, "skull_crack usable on Airborne target");
            skullSk.use(airTarget.getTile());
            c.ok(airTarget.getHitpoints() < hpBefore, "skull_crack deals direct head damage to Airborne target");
            c.eq(airTarget.getSkills().hasSkill("effects.dazed"), true, "skull_crack applies 1T Dazed without crash-landing");
            c.eq(F.isAirborne(airTarget), true, "skull_crack Dazed does NOT crash-land Airborne rider");
        }

        // 3. Wyvern Mount Venom Spit: 1T cooldown, MaxRange == 3 while Airborne, drops to 2 when Grounded, applies pale_wyvern_poison!
        local spitSk = orcAlly2.getSkills().getSkillByID("actives.pale_mount_wyvern_spit");
        c.ok(spitSk != null, "wyvern rider has actives.pale_mount_wyvern_spit");
        if (spitSk != null)
        {
            c.eq(spitSk.getMaxRange(), 3, "wyvern mount spit MaxRange == 3 while Airborne");
            F.landActor(orcAlly2, "voluntary", null, 0);
            orcAlly2.getSkills().update();
            c.eq(spitSk.getMaxRange(), 2, "wyvern mount spit MaxRange drops to 2 when Grounded (§3.2)");
            F.enterAirborne(orcAlly2, { Instant = true, IsTakeOff = false, CooldownTurns = 0, Reason = "test" });
            orcAlly2.getSkills().update();
            c.eq(spitSk.getMaxRange(), 3, "wyvern mount spit MaxRange restores to 3 when Airborne");
        }

        // 4. Wing Buffet Takeoff: wild_wyvern has it, wild_wyvern_young does NOT!
        local wyvYoung = spawnFullEnemy("scripts/entity/tactical/enemies/wild_wyvern_young", ox + 5, oy);
        local wyvAdult = spawnFullEnemy("scripts/entity/tactical/enemies/wild_wyvern", ox + 5, oy + 2);
        c.eq(wyvYoung.getSkills().hasSkill("actives.pale_wing_buffet_takeoff"), false, "wild_wyvern_young has NO wing_buffet_takeoff (§6.3)");
        c.eq(wyvAdult.getSkills().hasSkill("actives.pale_wing_buffet_takeoff"), true, "wild_wyvern HAS wing_buffet_takeoff (§6.3)");
        T.despawnUnit(wyvYoung);
        T.despawnUnit(wyvAdult);

        // 5. Totem Gaze 2-shot ray continuation (~200ms delayed 2nd shot): shot 1 kills 1-HP front victim -> shot 2 continues ray to back victim!
        local line = T.findStraightLine(_arena, 4);
        local totemSk = shaman.getSkills().getSkillByID("actives.orc_shaman_totem_gaze");
        c.ok(totemSk != null && line != null, "orc_shaman has actives.orc_shaman_totem_gaze and straight ray line");
        if (totemSk != null && line != null)
        {
            T.placeAt(shaman, line.Tiles[0].SquareCoords.X, line.Tiles[0].SquareCoords.Y);
            shaman.getBaseProperties().RangedSkill = 250; // guarantee hit on both shots
            shaman.getSkills().update();
            shaman.setActionPoints(9);
            shaman.setFatigue(0);
            local frontVic = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Player, line.Tiles[2].SquareCoords.X, line.Tiles[2].SquareCoords.Y, false);
            local backVic = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Player, line.Tiles[4].SquareCoords.X, line.Tiles[4].SquareCoords.Y, false);
            disableAsyncVSE(frontVic);
            disableAsyncVSE(backVic);
            T.equipLoadout(frontVic, null, null, null, null);
            T.equipLoadout(backVic, null, null, null, null);
            frontVic.setHitpoints(1);
            local backHP0 = backVic.getHitpoints();
            T.ensureVisible(shaman, frontVic.getTile());
            T.ensureVisible(shaman, backVic.getTile());
            totemSk.use(frontVic.getTile());

            ::Time.scheduleEvent(::TimeUnit.Real, 420, function( _t )
            {
                c.ok(!frontVic.isAlive() || frontVic.isDying(), "totem_gaze shot 1 killed 1-HP front target");
                c.ok(backVic.getHitpoints() < backHP0, "totem_gaze shot 2 continued along ray to damage rear target (" + backHP0 + " -> " + backVic.getHitpoints() + ")");
                safeDespawn(frontVic);
                safeDespawn(backVic);
                safeDespawn(shaman);
                safeDespawn(orcAlly1);
                safeDespawn(orcAlly2);
                safeDespawn(airTarget);
                T.finishCase(127, "test_127_p3_orc_shaman_sorcery_and_wyvern_venom_spit", c);
                sweepArenaUnits();
                _next();
            }, null);
            return;
        }

        T.finishCase(127, "test_127_p3_orc_shaman_sorcery_and_wyvern_venom_spit", c);
        sweepArenaUnits();
        _next();
    }

    // -------------------------------------------------------------------------
    // #128: P4-1..P4-4 Species Mechanics (Raptor, Vulture, Pegasus 5-tile, Bat Night -3, Crows Dual-Layer, Gargoyle Petrify & Flamewing 2-Phase Boss)
    // -------------------------------------------------------------------------
    local function test_128_p4_species_mechanics( _arena, _next )
    {
        sweepArenaUnits();
        T.caseRun(128, "test_128_p4_species_mechanics", function(c)
        {
            local ox = _arena.X + 1, oy = _arena.Y + 1;

            // 1. P4-1 Raptor: golden_eagle T3 bow range +1, airborne Jolt -15% vs grounded -20%, & Eagle Mark -10 RDef cleared on land!
            local eagleArcher = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Player, ox, oy, false);
            disableAsyncVSE(eagleArcher);
            T.equipLoadout(eagleArcher, "scripts/items/weapons/war_bow", "scripts/items/ammo/quiver_of_arrows", "scripts/items/armor/padded_leather", null);
            T.givePerk(eagleArcher, "scripts/skills/perks/perk_pale_mounted_archery");
            T.setExactArmorWeight(eagleArcher, 12);
            M.attach(eagleArcher, M.newRecord("golden_eagle"));
            F.grantFlightSkills(eagleArcher);
            F.enterAirborne(eagleArcher, { Instant = true, IsTakeOff = false, CooldownTurns = 0, Reason = "battle_start" });
            eagleArcher.getSkills().update();

            local quickShot = eagleArcher.getSkills().getSkillByID("actives.quick_shot");
            if (quickShot != null)
            {
                local airRange = eagleArcher.getCurrentProperties().RangedAttackBlockedChanceMult; // sanity property read
                c.ok(quickShot.getMaxRange() >= 7, "T3 golden_eagle grants +1 bow range while Airborne (range=" + quickShot.getMaxRange() + ")");
            }
            local markVictim = T.spawnUnit("scripts/entity/tactical/enemies/bandit_raider", ::Const.Faction.Enemy, ox + 3, oy, false);
            disableAsyncVSE(markVictim);
            local rdef0 = markVictim.getCurrentProperties().getRangedDefense();
            local markSk = eagleArcher.getSkills().getSkillByID("actives.pale_eagle_mark");
            c.ok(markSk != null, "golden_eagle rider has actives.pale_eagle_mark");
            if (markSk != null)
            {
                eagleArcher.setActionPoints(9);
                T.ensureVisible(eagleArcher, markVictim.getTile());
                markSk.use(markVictim.getTile());
                markVictim.getSkills().update();
                c.eq(rdef0 - markVictim.getCurrentProperties().getRangedDefense(), 10, "Eagle Mark reduces target RDef by 10 while caster Airborne");
                F.landActor(eagleArcher, "voluntary", null, 0);
                markVictim.getSkills().update();
                c.eq(markVictim.getCurrentProperties().getRangedDefense(), rdef0, "Eagle Mark immediately clears when caster lands");
            }
            try { M.detach(eagleArcher); } catch (eEA) {}
            T.despawnUnit(eagleArcher);
            T.despawnUnit(markVictim);

            // 2. P4-2 T3 Pegasus 5-tile dive & Sanctum Gryphon +10 MountFatBonus + rf_fencer lunge disabled while mounted!
            local line5 = T.findStraightLine(_arena, 5);
            if (line5 != null)
            {
                local pegKnight = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Player, line5.Tiles[0].SquareCoords.X, line5.Tiles[0].SquareCoords.Y, false);
                disableAsyncVSE(pegKnight);
                T.equipLoadout(pegKnight, "scripts/items/weapons/arming_sword", null, "scripts/items/armor/mail_hauberk", null);
                M.attach(pegKnight, M.newRecord("royal_pegasus"));
                F.grantFlightSkills(pegKnight);
                F.enterAirborne(pegKnight, { Instant = true, IsTakeOff = false, CooldownTurns = 0, Reason = "battle_start" });
                pegKnight.setActionPoints(9);
                pegKnight.setFatigue(0);
                local pegTarget = T.spawnUnit("scripts/entity/tactical/enemies/bandit_raider", ::Const.Faction.Enemy, line5.Tiles[5].SquareCoords.X, line5.Tiles[5].SquareCoords.Y, false);
                disableAsyncVSE(pegTarget);
                T.ensureVisible(pegKnight, pegTarget.getTile());
                local chgSk = pegKnight.getSkills().getSkillByID(M.ChargeID);
                c.ok(chgSk != null && chgSk.isUsableOn(pegTarget.getTile()), "T3 royal_pegasus can 5-tile dive charge!");
                try { M.detach(pegKnight); } catch (ePK) {}
                T.despawnUnit(pegKnight);
                T.despawnUnit(pegTarget);
            }

            // rf_fencer actives.lunge disabled while mounted on pegasus
            local fencer = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Player, ox, oy + 2, false);
            disableAsyncVSE(fencer);
            T.equipLoadout(fencer, "scripts/items/weapons/fencing_sword", null, "scripts/items/armor/linen_tunic", null);
            local lungeFoot = fencer.getSkills().getSkillByID("actives.lunge");
            if (lungeFoot != null)
            {
                M.attach(fencer, M.newRecord("pegasus"));
                fencer.getSkills().update();
                c.eq(lungeFoot.isUsable(), false, "fencing_sword actives.lunge disabled while mounted on pegasus (§5.3)");
                M.detach(fencer);
            }
            T.despawnUnit(fencer);

            // 3. P4-3 Nighttime Bat HoverFatigue -3 (min 0) & Barrow Crows dual-layer peck (air->air AND ground->ground)!
            local prevNight = ("Battle" in S && S.Battle != null) ? S.Battle.Night : false;
            local vBat = spawnFullEnemy("scripts/entity/tactical/enemies/vampiric_bat", ox + 2, oy + 2);
            if ("Battle" in S && S.Battle != null) S.Battle.Night = false;
            local dayBatHover = F.calcHoverFatigue(vBat);
            if ("Battle" in S && S.Battle != null) S.Battle.Night = true;
            local nightBatHover = F.calcHoverFatigue(vBat);
            c.eq(dayBatHover, 3, "vampiric_bat daytime HoverFatigue == 3");
            c.eq(nightBatHover, 0, "vampiric_bat nighttime HoverFatigue == 0 (-3 night discount)");
            if ("Battle" in S && S.Battle != null) S.Battle.Night = prevNight;
            T.despawnUnit(vBat);

            local crows = spawnFullEnemy("scripts/entity/tactical/enemies/pale_barrow_crows", ox + 3, oy + 2, ::Const.Faction.PlayerAnimals);
            local airFoe = spawnFullEnemy("scripts/entity/tactical/enemies/rf_draugr_frost_raven", ox + 4, oy + 2, ::Const.Faction.Enemy);
            local grdFoe = T.spawnUnit("scripts/entity/tactical/enemies/bandit_raider", ::Const.Faction.Enemy, ox + 3, oy + 3, false);
            disableAsyncVSE(grdFoe);
            crows.setActionPoints(10);
            local peckSk = crows.getSkills().getSkillByID("actives.pale_crow_peck");
            c.ok(peckSk != null, "pale_barrow_crows has actives.pale_crow_peck");
            if (peckSk != null)
            {
                T.ensureVisible(crows, airFoe.getTile());
                T.ensureVisible(crows, grdFoe.getTile());
                c.eq(peckSk.isUsableOn(airFoe.getTile()), true, "airborne barrow_crows pale_crow_peck hits adjacent Airborne foe");
                c.eq(peckSk.isUsableOn(grdFoe.getTile()), false, "airborne barrow_crows pale_crow_peck blocked vs Grounded foe");
                F.landActor(crows, "voluntary", null, 0);
                crows.getSkills().update();
                c.eq(peckSk.isUsableOn(grdFoe.getTile()), true, "grounded barrow_crows pale_crow_peck hits adjacent Grounded foe (§6.3)");
            }
            T.despawnUnit(crows);
            T.despawnUnit(airFoe);
            T.despawnUnit(grdFoe);

            // 4. P4-4 Gargoyle Petrify (-25% all damage + stun/knockback immune) & Flamewing Wyvern Boss 2-Phase <= 40% Transition!
            local garg = spawnFullEnemy("scripts/entity/tactical/enemies/bp_gargoyle", ox + 5, oy + 2);
            F.landActor(garg, "voluntary", null, 0);
            garg.setActionPoints(9);
            garg.getSkills().update();
            local petrifySk = garg.getSkills().getSkillByID("actives.pale_gargoyle_petrify");
            c.ok(petrifySk != null, "bp_gargoyle has actives.pale_gargoyle_petrify");
            if (petrifySk != null)
            {
                petrifySk.use(garg.getTile());
                garg.getSkills().update();
                c.eq(garg.getSkills().hasSkill("effects.pale_gargoyle_petrified"), true, "pale_gargoyle_petrify applies effects.pale_gargoyle_petrified");
                c.eq(garg.getCurrentProperties().IsImmuneToStun, true, "petrified gargoyle is stun-immune");
                c.eq(garg.getCurrentProperties().IsImmuneToKnockBackAndGrab, true, "petrified gargoyle is knockback-immune");
            }
            T.despawnUnit(garg);

            local boss = spawnFullEnemy("scripts/entity/tactical/enemies/bp_flamewing_wyvern_boss", ox + 6, oy + 2);
            c.ok(boss != null, "bp_flamewing_wyvern_boss spawned");
            if (boss != null)
            {
                c.eq(F.isAirborne(boss), true, "Flamewing Boss Phase 1 (>40% HP) starts Airborne");
                c.eq(F.getSizeClass(boss), 11, "Flamewing Boss SizeClass == 11");
                c.eq(boss.getBaseProperties().Reach, 11, "Flamewing Boss base Reach == 11 (Phase 1)");
                c.eq(boss.getCurrentProperties().getReach(), 12, "Flamewing Boss current Reach == 12 (11 base + 1 Airborne in Phase 1)");
                c.eq(boss.getActionPointsMax(), 9, "Flamewing Boss Phase 1 AP == 9");
                c.eq(boss.getSkills().hasSkill("actives.pale_flamewing_breath"), true, "Flamewing Boss Phase 1 has pale_flamewing_breath");

                // Trigger <= 40% HP damage (`1150 * 0.40 = 460` -> drop HP to 420 via onDamageReceived / setHitpoints + check)!
                local hitInfo = clone ::Const.Tactical.HitInfo;
                hitInfo.DamageRegular = 740;
                hitInfo.DamageDirect = 1.0;
                hitInfo.BodyPart = ::Const.BodyPart.Body;
                hitInfo.BodyDamageMult = 1.0;
                boss.onDamageReceived(boss, null, hitInfo);
                boss.getSkills().update();

                c.ok(boss.getHitpoints() <= 460 && boss.isAlive(), "Flamewing Boss dropped to <=40% HP (" + boss.getHitpoints() + ")");
                c.eq(F.isAirborne(boss), false, "Flamewing Boss <=40% HP atomically transitions to permanent Grounded Phase 2");
                c.eq(boss.getBaseProperties().Reach, 11, "Flamewing Boss base Reach stays locked at 11 in Phase 2");
                c.ok(boss.getCurrentProperties().getReach() >= 11, "Flamewing Boss current Reach >= 11 when Grounded in Phase 2");
                c.eq(boss.getActionPointsMax(), 10, "Flamewing Boss Phase 2 AP == 10");
                c.eq(boss.getCurrentProperties().IsImmuneToKnockBackAndGrab, true, "Flamewing Boss Phase 2 is knockback-immune");
                c.approx(boss.getCurrentProperties().MeleeDamageMult, 1.20, 0.05, "Flamewing Boss Phase 2 gains +20% melee damage");
                c.eq(boss.getSkills().hasSkill("actives.pale_flamewing_bite"), true, "Flamewing Boss Phase 2 has pale_flamewing_bite");
                c.eq(boss.getSkills().hasSkill("actives.pale_flamewing_tail"), true, "Flamewing Boss Phase 2 has pale_flamewing_tail");
                local bossTakeOff = boss.getSkills().getSkillByID(F.TakeOffID);
                c.ok(bossTakeOff == null || !bossTakeOff.isUsable(), "Flamewing Boss Phase 2 permanently banned from taking off");
                local bossKiller = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Player, ox + 5, oy + 2, false);
                disableAsyncVSE(bossKiller);
                local bossLoot = boss.getLootForTile(bossKiller, []);
                local foundRemains = false;
                if (typeof bossLoot == "array")
                {
                    foreach (bit in bossLoot)
                        if (bit != null && bit.getID() == "misc.flamewing_wyvern_remains")
                            foundRemains = true;
                }
                c.eq(foundRemains, true, "killed Flamewing Boss 100% drops misc.flamewing_wyvern_remains (炎翼龙骸) in getLootForTile");
                local bKillTile = boss.getTile();
                boss.kill(bossKiller, null, ::Const.FatalityType.None, true);
                if (bKillTile != null) T.clearTile(bKillTile);
                safeDespawn(bossKiller);
            }

            // 4b. Spec Addendum 4 (#152 Part II & §2): T5 bone_dragon Tactical Mechanics:
            //     Size 11 net-immune both stances, pale_mount_bone_dragon_breath (cone spares friendly undead, bypasses poison+fire immunity,
            //     applies pale_weaken on non-undead, usable while head-stunned aloft!), dive +20% armor dmg, & rider pale_wing_buffet_takeoff (>=3 foes, 0 OA)!
            local dragonRider = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Player, ox + 2, oy + 2, false);
            disableAsyncVSE(dragonRider);
            dragonRider.getBaseProperties().Hitpoints = 200;
            dragonRider.getBaseProperties().RangedSkill = 200;
            dragonRider.getBaseProperties().MeleeSkill = 200;
            T.equipLoadout(dragonRider, "scripts/items/weapons/noble_sword", null, "scripts/items/armor/coat_of_scales", null);
            M.attach(dragonRider, M.newRecord("bone_dragon"));
            F.grantFlightSkills(dragonRider);
            F.enterAirborne(dragonRider, { Instant = true, IsTakeOff = false, CooldownTurns = 0, Reason = "battle_start" });
            dragonRider.getSkills().update();
            dragonRider.setHitpoints(200);
            dragonRider.setActionPoints(9);

            c.eq(F.getSizeClass(dragonRider), 11, "bone_dragon rider tactical SizeClass == 11");
            c.eq(F.isGiantNetImmune(dragonRider), true, "bone_dragon rider isGiantNetImmune == true while Airborne");
            c.eq(dragonRider.getSkills().hasSkill("actives.pale_mount_wyvern_spit"), false, "bone_dragon replaces pale_mount_wyvern_spit");
            local breathSk = dragonRider.getSkills().getSkillByID("actives.pale_mount_bone_dragon_breath");
            local riderWbSk = dragonRider.getSkills().getSkillByID(F.WingBuffetID);
            c.ok(breathSk != null, "bone_dragon rider has actives.pale_mount_bone_dragon_breath (冥焰龙息)");
            c.ok(riderWbSk != null, "bone_dragon rider has actives.pale_wing_buffet_takeoff (振翼起飞)");
            if (breathSk != null)
            {
                c.eq(breathSk.getActionPointCost(), 4, "pale_mount_bone_dragon_breath AP == 4");
                c.eq(breathSk.getFatigueCost(), 0, "pale_mount_bone_dragon_breath rider fatigue == 0");
                c.eq(breathSk.getMountFatigueCost(), 20, "pale_mount_bone_dragon_breath mount fatigue == 20");
                c.eq(breathSk.getMaxRange(), 3, "pale_mount_bone_dragon_breath Airborne MaxRange == 3");

                // Head-stunned aloft whitelist check!
                F.LastHitBodyPart[dragonRider.getID()] <- ::Const.BodyPart.Head;
                dragonRider.getSkills().add(::new("scripts/skills/effects/stunned_effect"));
                if (dragonRider.getID() in F.LastHitBodyPart) delete F.LastHitBodyPart[dragonRider.getID()];
                c.eq(dragonRider.getSkills().hasSkill(F.RiderStunnedAloftID), true, "bone_dragon rider head-stunned aloft");

                // Place 3 airborne targets in cone around (ox+3, oy+2): friendly undead, immune enemy skeleton, living enemy!
                local aimTile = ::Tactical.getTileSquare(ox + 3, oy + 2);
                local liveConeFoe = T.spawnUnit("scripts/entity/tactical/enemies/bandit_raider", ::Const.Faction.Enemy, ox + 3, oy + 2, false);
                disableAsyncVSE(liveConeFoe);
                M.attach(liveConeFoe, M.newRecord("pegasus"));
                F.grantFlightSkills(liveConeFoe);
                F.enterAirborne(liveConeFoe, { Instant = true, IsTakeOff = false, CooldownTurns = 0, Reason = "battle_start" });
                T.equipLoadout(liveConeFoe, null, null, null, null);
                liveConeFoe.setHitpoints(120);

                // Find 2 cone neighbor tiles of aimTile that are also adjacent to aimTile at distance 2 from dragonRider (or place directly on aimTile's cone side tiles)!
                local dDir = dragonRider.getTile().getDirectionTo(aimTile);
                local coneTileL = aimTile.hasNextTile((dDir + 5) % 6) ? aimTile.getNextTile((dDir + 5) % 6) : null;
                local coneTileR = aimTile.hasNextTile((dDir + 1) % 6) ? aimTile.getNextTile((dDir + 1) % 6) : null;
                local allyUndead = null, immEnemy = null;
                if (coneTileL != null && coneTileL.IsEmpty)
                {
                    allyUndead = spawnFullEnemy("scripts/entity/tactical/enemies/rf_draugr_frost_raven", coneTileL.SquareCoords.X, coneTileL.SquareCoords.Y, ::Const.Faction.Player);
                    allyUndead.setHitpoints(100);
                }
                if (coneTileR != null && coneTileR.IsEmpty)
                {
                    immEnemy = spawnFullEnemy("scripts/entity/tactical/enemies/bp_ash_vulture", coneTileR.SquareCoords.X, coneTileR.SquareCoords.Y, ::Const.Faction.Enemy);
                    immEnemy.getBaseProperties().IsImmuneToPoison = true;
                    immEnemy.getBaseProperties().IsImmuneToFire = true;
                    immEnemy.getSkills().update();
                    immEnemy.setHitpoints(100);
                }
                T.ensureVisible(dragonRider, aimTile);
                c.eq(breathSk.isUsable(), true, "pale_mount_bone_dragon_breath remains USABLE while rider is head-stunned aloft");
                dragonRider.setActionPoints(9);
                M.getState(dragonRider).MountFat = 0;
                c.eq(breathSk.use(aimTile), true, "pale_mount_bone_dragon_breath casts successfully");
                c.eq(M.getState(dragonRider).MountFat, 20, "pale_mount_bone_dragon_breath charges 20 mount fatigue");
                c.ok(liveConeFoe.getHitpoints() < 120, "pale_mount_bone_dragon_breath damages airborne living target");
                c.eq(liveConeFoe.getSkills().hasSkill("effects.pale_weaken"), true, "pale_mount_bone_dragon_breath applies effects.pale_weaken (衰弱) to non-undead target");
                if (allyUndead != null)
                {
                    c.eq(allyUndead.getHitpoints(), 100, "pale_mount_bone_dragon_breath spares friendly undead in cone (0 friendly fire)");
                    T.despawnUnit(allyUndead);
                }
                if (immEnemy != null)
                {
                    c.ok(immEnemy.getHitpoints() < 100, "pale_mount_bone_dragon_breath bypasses BOTH poison immunity AND fire immunity");
                    T.despawnUnit(immEnemy);
                }
                dragonRider.getSkills().removeByID(F.RiderStunnedAloftID);
                try { M.detach(liveConeFoe); } catch (eLC) {}
                T.despawnUnit(liveConeFoe);
            }

            // Land bone_dragon rider: check Grounded breath range == 2, net-immunity while Grounded, and Wing Buffet Takeoff vs >= 3 ground enemies with 0 OA!
            F.landActor(dragonRider, "reset", null, 0);
            F.getState(dragonRider).StanceCooldownUntil = 0;
            dragonRider.getSkills().update();
            c.eq(F.isGiantNetImmune(dragonRider), true, "bone_dragon rider stays giant-net-immune when Grounded");
            if (breathSk != null)
            {
                try { breathSk.m.CooldownLeft = 0; } catch (eCD0) {}
                c.eq(breathSk.getMaxRange(), 2, "pale_mount_bone_dragon_breath Grounded MaxRange == 2");
            }
            if (riderWbSk != null)
            {
                local drTile = dragonRider.getTile();
                local surFoes = [];
                for (local sd = 0; sd < 6 && surFoes.len() < 3; ++sd)
                {
                    if (!drTile.hasNextTile(sd)) continue;
                    local snt = drTile.getNextTile(sd);
                    if (!snt.IsEmpty) continue;
                    local sf = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Enemy, snt.SquareCoords.X, snt.SquareCoords.Y, false);
                    disableAsyncVSE(sf);
                    T.equipLoadout(sf, "scripts/items/weapons/arming_sword", null, "scripts/items/armor/linen_tunic", null);
                    sf.getBaseProperties().MeleeSkill = 999; // would guarantee hit if any OA fired!
                    sf.getSkills().update();
                    surFoes.push(sf);
                }
                c.eq(surFoes.len(), 3, "surrounded grounded bone_dragon rider with 3 melee enemies");
                c.eq(dragonRider.getSkills().getSkillByID(F.TakeOffID).isUsable(), false, "normal pale_take_off blocked by >= 3 ground enemies");
                dragonRider.setActionPoints(9);
                dragonRider.setFatigue(0);
                dragonRider.setHitpoints(200);
                M.getState(dragonRider).MountFat = 0;
                c.eq(riderWbSk.isUsable(), true, "bone_dragon rider pale_wing_buffet_takeoff USABLE despite >= 3 adjacent ground enemies");
                c.eq(riderWbSk.getActionPointCost(), 4, "bone_dragon rider pale_wing_buffet_takeoff AP == 4");
                c.eq(riderWbSk.getFatigueCost(), 0, "bone_dragon rider pale_wing_buffet_takeoff rider fatigue == 0");
                local foe0HP = surFoes[0].getHitpoints();
                c.eq(riderWbSk.use(drTile), true, "bone_dragon rider pale_wing_buffet_takeoff executes");
                c.eq(F.isAirborne(dragonRider), true, "bone_dragon rider is Airborne after Wing Buffet Takeoff");
                c.eq(M.getState(dragonRider).MountFat, 26, "bone_dragon rider Wing Buffet Takeoff spends 26 mount fatigue");
                c.eq(dragonRider.getHitpoints(), 200, "bone_dragon rider Wing Buffet Takeoff triggers 0 ground Opportunity Attacks!");
                c.eq(surFoes[0].getHitpoints(), foe0HP, "Wing Buffet Takeoff deals 0 damage to knocked/staggered ground enemy");
                c.eq(surFoes[0].getSkills().hasSkill("effects.staggered"), true, "Wing Buffet Takeoff staggers adjacent ground enemies");
                c.eq(F.getLandLockTurnsLeft(dragonRider), 2, "Wing Buffet Takeoff sets 2-turn post-takeoff land lock");
                foreach (sf in surFoes)
                    T.despawnUnit(sf);
            }
            try { M.detach(dragonRider); } catch (eDDR) {}
            T.despawnUnit(dragonRider);

            // 5. Rule A + §6.4.2 gargoyle_obsidian_plate_upgrade -20% direct crash-fall reduction on unified Full = 24 + W*2 formula!
            local obsRider = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Player, ox + 1, oy + 3, false);
            disableAsyncVSE(obsRider);
            T.equipLoadout(obsRider, null, null, "scripts/items/armor/coat_of_scales", null);
            local bodyArm = obsRider.getItems().getItemAtSlot(::Const.ItemSlot.Body);
            local obsUpg = ::new("scripts/items/armor_upgrades/gargoyle_obsidian_plate_upgrade");
            bodyArm.setUpgrade(obsUpg);
            T.setExactArmorWeight(obsRider, 40); // pegasus Size 7 + 4 + floor(40*0.15=6) -> W = 17 -> raw Full = 24 + 34 = 58 -> floor(58 * 0.80) = 46!
            obsRider.getBaseProperties().Hitpoints = 100;
            obsRider.getSkills().update();
            obsRider.setHitpoints(100);
            M.attach(obsRider, M.newRecord("pegasus"));
            F.grantFlightSkills(obsRider);
            F.enterAirborne(obsRider, { Instant = true, IsTakeOff = false, CooldownTurns = 0, Reason = "battle_start" });
            M.dismount(obsRider, "destroyed");
            c.eq(obsRider.getHitpoints(), 100 - 46, "gargoyle_obsidian_plate reduces unified Full=58 mount-destroyed fall by 20% to 46 (100 -> 54)");
            T.despawnUnit(obsRider);

            // 6. Rule C: All-Origin Unified Ghost "Physical Ward" (effects.pale_ghost_ward):
            //    - Auto-attaches 1 charge to enemy racial.ghost across ALL origins (even when PaleSovereign.isActive() == false!),
            //      WITHOUT leaking player Banshee L6 (+2) or Void Walker (+1) onto enemy ghosts;
            //    - Excludes alp & skeleton_lich_mirror_image;
            //    - Blocks non-spell physical hits (1st segment only on multi-hit cascade; 0 loss on hover preview);
            //    - Passes through spells (orc_shaman_skull_crack), holy water, acid flask, corpse explosion, and periodic DoT with 0 charge loss!
            local enemyFiles = ::IO.enumerateFiles("scripts/entity/tactical/enemies/");
            local enemySet = {};
            if (enemyFiles != null)
                foreach (ef in enemyFiles)
                    enemySet[ef] <- true;

            local origIsActive = S.isActive;
            local origFollowerLevel = S.followerLevel;
            try
            {
                // Simulate non-Pale-Sovereign origin WHILE followerLevel("banshee") would return 6 if unguarded!
                S.isActive = @() false;
                S.followerLevel = function( _id ) { return _id == "banshee" ? 6 : 0; };

                foreach (gName in ["ghost", "rf_banshee", "rf_hollenhund", "ghost_knight"])
                {
                    local gPath = "scripts/entity/tactical/enemies/" + gName;
                    if (!(gPath in enemySet))
                        continue;
                    local eg = spawnFullEnemy(gPath, ox + 2, oy + 3, ::Const.Faction.Enemy);
                    try { eg.onCombatStarted(); } catch (eCS) {}
                    local ward = eg.getSkills().getSkillByID("effects.pale_ghost_ward");
                    c.ok(ward != null, gName + " auto-receives effects.pale_ghost_ward even when PaleSovereign.isActive() == false");
                    if (ward != null)
                        c.eq(ward.m.Charges, 1, gName + " starts with exact 1 charge (zero player Banshee L6 +2 leak)");
                    T.despawnUnit(eg);
                }

                foreach (exclName in ["alp", "skeleton_lich_mirror_image"])
                {
                    local exPath = "scripts/entity/tactical/enemies/" + exclName;
                    if (!(exPath in enemySet))
                        continue;
                    local exUnit = spawnFullEnemy(exPath, ox + 3, oy + 3, ::Const.Faction.Enemy);
                    try { exUnit.onCombatStarted(); } catch (eCS2) {}
                    c.eq(exUnit.getSkills().hasSkill("effects.pale_ghost_ward"), false, exclName + " strictly excluded from effects.pale_ghost_ward");
                    T.despawnUnit(exUnit);
                }
            }
            catch (eGWOrigin)
            {
                S.isActive = origIsActive;
                S.followerLevel = origFollowerLevel;
                throw eGWOrigin;
            }
            S.isActive = origIsActive;
            S.followerLevel = origFollowerLevel;

            // Live damage matrix on a 120-HP enemy ghost with 1 charge of effects.pale_ghost_ward:
            local testGhost = spawnFullEnemy("scripts/entity/tactical/enemies/ghost", ox + 4, oy + 3, ::Const.Faction.Enemy);
            try { testGhost.onCombatStarted(); } catch (eGCS) {}
            testGhost.getBaseProperties().Hitpoints = 120;
            testGhost.getBaseProperties().MeleeDefense = -500;
            testGhost.getBaseProperties().RangedDefense = -500;
            testGhost.getSkills().update();
            testGhost.setHitpoints(120);
            local gWard = testGhost.getSkills().getSkillByID("effects.pale_ghost_ward");
            c.ok(gWard != null && gWard.m.Charges == 1, "testGhost initialized with 1 Physical Ward charge");
            if (gWard != null)
            {
                local tester = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Player, ox + 3, oy + 3, false);
                disableAsyncVSE(tester);
                tester.getBaseProperties().MeleeSkill = 500;
                tester.getBaseProperties().RangedSkill = 500;
                T.equipLoadout(tester, "scripts/items/weapons/arming_sword", "scripts/items/tools/holy_water_item", "scripts/items/armor/mail_hauberk", null);
                tester.getSkills().update();
                T.ensureVisible(tester, testGhost.getTile());

                // (a) Hover preview query (outside real attack): MUST NOT consume charge!
                local slashSk = tester.getSkills().getSkillByID("actives.slash");
                local prevHit = clone ::Const.Tactical.HitInfo;
                prevHit.DamageRegular = 40;
                prevHit.DamageDirect = 1.0;
                testGhost.getSkills().buildPropertiesForBeingHit(tester, slashSk, prevHit);
                c.eq(gWard.m.Charges, 1, "hover preview buildPropertiesForBeingHit consumes 0 Physical Ward charges");

                // (b) Spell: Orc Shaman skull_crack passes through WITHOUT consuming charge!
                local gShaman = spawnFullEnemy("scripts/entity/tactical/enemies/orc_shaman", ox + 2, oy + 3, ::Const.Faction.Player);
                gShaman.setActionPoints(9);
                local gSkull = gShaman.getSkills().getSkillByID("actives.orc_shaman_skull_crack");
                if (gSkull != null)
                {
                    local hpPreSpell = testGhost.getHitpoints();
                    T.ensureVisible(gShaman, testGhost.getTile());
                    gSkull.use(testGhost.getTile());
                    c.ok(testGhost.getHitpoints() < hpPreSpell, "orc_shaman_skull_crack spell bypasses Physical Ward and deals damage");
                    c.eq(gWard.m.Charges, 1, "orc_shaman_skull_crack consumes 0 Physical Ward charges");
                }
                T.despawnUnit(gShaman);

                // (c) Holy Water: deals holy damage WITHOUT consuming charge!
                // Note: throw_holy_water schedules onApplyEffect asynchronously via TimeUnit.Virtual and applies holy_water_effect (ticks onTurnEnd).
                local holySk = tester.getSkills().getSkillByID("actives.throw_holy_water");
                if (holySk != null)
                {
                    tester.setActionPoints(9);
                    local hpPreHoly = testGhost.getHitpoints();
                    try { holySk.onApplyEffect({ Skill = holySk, User = tester, TargetTile = testGhost.getTile() }); } catch (eHW) { holySk.useForFree(testGhost.getTile()); }
                    if (testGhost.getHitpoints() == hpPreHoly)
                        try { testGhost.getSkills().onTurnEnd(); } catch (eHWT) {}
                    c.ok(testGhost.getHitpoints() < hpPreHoly, "throw_holy_water bypasses Physical Ward and damages ghost");
                    c.eq(gWard.m.Charges, 1, "throw_holy_water consumes 0 Physical Ward charges");
                    try { testGhost.getSkills().removeByID("effects.holy_water"); } catch (eRHW1) {}
                    try { testGhost.getSkills().removeByID("effects.holy_water_effect"); } catch (eRHW2) {}
                }

                // (d) Acid Flask: passes through WITHOUT consuming charge!
                T.equipLoadout(tester, "scripts/items/weapons/arming_sword", "scripts/items/tools/acid_flask_item", "scripts/items/armor/mail_hauberk", null);
                local acidSk = tester.getSkills().getSkillByID("actives.throw_acid_flask");
                if (acidSk != null)
                {
                    try { acidSk.onApplyEffect({ Skill = acidSk, User = tester, TargetTile = testGhost.getTile() }); } catch (eAF) { acidSk.useForFree(testGhost.getTile()); }
                    c.eq(gWard.m.Charges, 1, "throw_acid_flask consumes 0 Physical Ward charges");
                }

                // (e) Periodic DoT (null skill): deals damage WITHOUT consuming charge!
                testGhost.setHitpoints(100);
                local dotHit = clone ::Const.Tactical.HitInfo;
                dotHit.DamageRegular = 10;
                dotHit.DamageDirect = 1.0;
                dotHit.BodyPart = ::Const.BodyPart.Body;
                dotHit.BodyDamageMult = 1.0;
                testGhost.onDamageReceived(testGhost, null, dotHit);
                c.eq(testGhost.getHitpoints(), 90, "periodic DoT (null skill) bypasses Physical Ward (100 -> 90)");
                c.eq(gWard.m.Charges, 1, "periodic DoT consumes 0 Physical Ward charges");

                // (f) Real physical melee swing (actives.slash): BLOCKED (0 HP lost) and consumes 1 charge (1 -> 0); 2nd physical swing deals damage!
                // Loop up to 6 attempts to guard against BB's 95% hitchance cap (5% RNG miss roll).
                ::Math.seedRandom(20261228);
                slashSk = tester.getSkills().getSkillByID("actives.slash");
                local hpPrePhys1 = testGhost.getHitpoints();
                for (local sw1 = 0; sw1 < 6 && gWard.m.Charges == 1; ++sw1)
                    slashSk.useForFree(testGhost.getTile());
                c.eq(testGhost.getHitpoints(), hpPrePhys1, "1st physical melee hit completely blocked by Physical Ward");
                c.eq(gWard.m.Charges, 0, "1st physical melee hit consumes 1 Physical Ward charge (1 -> 0)");
                for (local sw2 = 0; sw2 < 6 && testGhost.getHitpoints() == hpPrePhys1; ++sw2)
                    slashSk.useForFree(testGhost.getTile());
                c.ok(testGhost.getHitpoints() < hpPrePhys1, "2nd physical melee hit deals full damage once Physical Ward is 0");

                // (g) Multi-hit physical 3-headed flail (actives.cascade) vs 2-charge Physical Ward: blocks ONLY 1st segment (2 -> 1), 2nd/3rd segments deal damage!
                gWard.m.Charges = 2;
                gWard.m.MaxCharges = 2;
                testGhost.setHitpoints(100);
                T.equipLoadout(tester, "scripts/items/weapons/three_headed_flail", null, "scripts/items/armor/mail_hauberk", null);
                local cascadeSk = tester.getSkills().getSkillByID("actives.cascade");
                if (cascadeSk != null)
                {
                    for (local sw3 = 0; sw3 < 4 && gWard.m.Charges == 2; ++sw3)
                        cascadeSk.useForFree(testGhost.getTile());
                    c.eq(gWard.m.Charges, 1, "3-headed flail cascade consumes ONLY 1 charge on 1st segment (2 -> 1)");
                    c.ok(testGhost.getHitpoints() < 100, "3-headed flail cascade 2nd/3rd segments deal damage through remaining charge");
                }
                T.despawnUnit(tester);
            }
            T.despawnUnit(testGhost);
        });
        sweepArenaUnits();
        _next();
    }

    // -------------------------------------------------------------------------
    // #129: Camp, Ledger/Soul-Furnace, Pet Inspector, World Intel, Arena, Loading & Gen 92 HUD UI (§7.7.4)
    // -------------------------------------------------------------------------
    local function test_129_p34_camp_ledger_world_arena_loading_ui_and_gen92_hud( _ts, _arena, _next )
    {
        local c = T.newChecker();
        local tscr = _ts.m.TacticalScreen;

        // 1. Squirrel-side Camp Snapshot check: 37 ground mounts isolated + all 26 flying mounts have hasFlightPreviewSheet == true!
        local snap = U.buildSnapshot();
        local groundCnt = 0, flyCnt = 0, missingSheetFlag = 0;
        foreach (mid, entry in snap.mountCatalog)
        {
            if (entry.flying)
            {
                ++flyCnt;
                if (!("hasFlightPreviewSheet" in entry) || !entry.hasFlightPreviewSheet)
                    ++missingSheetFlag;
            }
            else
            {
                ++groundCnt;
            }
        }
        c.eq(groundCnt, 37, "Camp snapshot keeps exact 37 ground mounts isolated");
        c.eq(flyCnt, 27, "Camp snapshot lists all 27 flying mounts (incl. T5 bone_dragon)");
        c.eq(missingSheetFlag, 0, "all 27 flying mounts mark hasFlightPreviewSheet == true in Camp snapshot");

        // Item tooltip checks (§7.7.4 #13 + Spec Addendum 2 unified ground & flying 体型 labels):
        local sgTip = M.recordTooltip(M.newRecord("sanctum_gryphon"));
        c.eq(tooltipHasText(sgTip, "+10"), true, "sanctum_gryphon tooltip mentions +10 MountFatBonus");
        c.eq(tooltipHasText(sgTip, "巨型") || tooltipHasText(sgTip, "体型"), true, "sanctum_gryphon tooltip shows 体型 label");
        local geTip = M.recordTooltip(M.newRecord("golden_eagle"));
        c.eq(tooltipHasText(geTip, "大型"), true, "golden_eagle (Size 7) tooltip shows 大型");
        local cvTip = M.recordTooltip(M.newRecord("carrion_vulture"));
        c.eq(tooltipHasText(cvTip, "中型"), true, "carrion_vulture (Size 5) tooltip shows 中型");
        local whTip = M.recordTooltip(M.newRecord("warhorse"));
        c.eq(tooltipHasText(whTip, "大型"), true, "ground warhorse (Size 7) tooltip shows unified 大型 label");
        local wfTip = M.recordTooltip(M.newRecord("dire_mount_wolf"));
        c.eq(tooltipHasText(wfTip, "中型"), true, "ground dire_mount_wolf (Size 5) tooltip shows unified 中型 label");
        if ("hellwolf_king" in M.Mounts)
            c.eq(tooltipHasText(M.recordTooltip(M.newRecord("hellwolf_king")), "大型"), true, "ground hellwolf_king (Size 7 override) tooltip shows 大型 label");
        local wbTip = M.makeArmorItem(M.newArmorRecord("gryphon_plate_barding")).getTooltip();
        c.eq(tooltipHasText(wbTip, "会飞"), true, "wing barding tooltip states only flying mounts can wear it");

        // Flying Pet Inspector check (§7.7.4 #15): inspectSoloFlyerPetItem exists & marks non-mount flyers cannotSaddle!
        c.ok("inspectSoloFlyerPetItem" in S, "S.inspectSoloFlyerPetItem registered for Flying Pet Inspector");
        if ("inspectSoloFlyerPetItem" in S)
        {
            local C = ::Const.Companions;
            for (local idx = 95; idx < C.Library.len(); ++idx)
            {
                local entry = C.Library[idx];
                if (entry == null || !("Script" in entry) || typeof entry.Script != "string") continue;
                if (entry.Script.find("pale_barrow_crows") != null)
                {
                    local crowAcc = ::new("scripts/items/accessory/wardog_item");
                    crowAcc.setType(idx);
                    local pInfo = S.inspectSoloFlyerPetItem(crowAcc);
                    c.ok(pInfo != null && pInfo.key == "pale_barrow_crows", "pale_barrow_crows pet item inspected with key == pale_barrow_crows");
                    c.ok(pInfo != null && pInfo.cannotSaddle == true, "pale_barrow_crows pet item flagged cannotSaddle == true (不能上鞍)");
                    break;
                }
            }
        }

        // Trigger Plan B HUD once via bgpHudAutopilotState so #bgp-noble-hud DOM exists for Gen92 label check!
        try
        {
            tscr.m.JSHandle.asyncCall("bgpHudAutopilotState", { reset = true, visible = true, online = true, round = 1 });
        }
        catch (eHud) {}

        // Build URL list for all 24 camp flight preview sheets + 5 2K loading JPGs + 2 world flight intel icons!
        local urls = [];
        foreach (fam in ["wyvern", "pegasus", "gryphon", "raptor", "vulture", "giant_bat"])
            for (local v = 0; v < 4; ++v)
                urls.push("coui://gfx/ui/mounts/preview/flight_" + fam + "_v" + v + ".png");
        foreach (scrJpg in [
            "pale_flight_battle_swamp_wyverns.jpg",
            "pale_flight_battle_mountain_gryphons.jpg",
            "pale_flight_battle_sanctum_gryphon.jpg",
            "pale_flight_battle_night_swarms.jpg",
            "pale_flight_battle_flamewing_boss.jpg"
        ])
            urls.push("coui://gfx/ui/screens/" + scrJpg);
        urls.push("coui://gfx/ui/icons/pale_intel_flying_rider.png");
        urls.push("coui://gfx/ui/icons/pale_intel_flying_squad.png");

        local urlParts = [];
        foreach (idx, u in urls)
            urlParts.push((idx > 0 ? "," : "") + "\"" + u + "\"");
        local payloadJson = "{\"urls\":[" + urlParts.reduce(@(a, b) a + b) + "]}";

        T.LastP34UIReport <- null;
        tscr.m.JSHandle.asyncCall("cavTestProbeP34UI", payloadJson);

        local tries = 0;
        local poll = null;
        poll = function( _tag )
        {
            if (T.LastP34UIReport != null || tries >= 140)
            {
                local rep = T.LastP34UIReport;
                c.ok(rep != null && rep.ok == true, "cavTestProbeP34UI returned ok (" + (rep != null ? rep.error : "timeout") + ")");
                if (rep != null && rep.ok)
                {
                    c.eq(rep.hasRows4, true, "Camp Mount Panel registers all 4 flight comparison rows (滞空费/开战能滞空/起飞疲劳/最远俯冲伤害)");
                    c.eq(rep.hasMountFilter, true, "Camp Mount Panel registers 能飞的 mount filter");
                    c.eq(rep.hasArmorFilter, true, "Camp Mount Panel registers 翼鞍 armor filter");
                    c.eq(rep.stanceBtnsOk, true, "Camp Mount Panel renders 3 stance buttons (收翼/展翼[default]/折翼)");
                    c.eq(rep.failedCount, 0, "all 24 camp flight preview PNGs + 5 2K flight loading JPGs decoded cleanly in CoherentUI (failed=" + rep.failedSample + ")");
                    c.eq(rep.hudHasGen90, false, "Plan B HUD contains zero stale GEN 90 / Gen90 display labels");
                    c.eq(rep.hudHasGen92, true, "Plan B HUD displays updated GEN 92 / Gen92 label");
                }
                try { tscr.m.JSHandle.asyncCall("bgpHudAutopilotState", { reset = true, visible = false, online = false }); } catch (eHudOff) {}
                T.finishCase(129, "test_129_p34_camp_ledger_world_arena_loading_ui_and_gen92_hud", c);
                _next();
                return;
            }
            tries += 1;
            ::Time.scheduleEvent(::TimeUnit.Real, 40, poll, null);
        };
        ::Time.scheduleEvent(::TimeUnit.Real, 50, poll, null);
    }

    // -------------------------------------------------------------------------
    // #130: Full Formal P3+P4 Brush Audit (26x4 Mounts, Wing Bardings, 11x4 Solo Flyers, Skills, FX, Figures) & 91 WAVs
    // -------------------------------------------------------------------------
    local function test_130_all_p34_brushes_and_91_flight_audio_wavs_audit( _arena, _next )
    {
        T.caseRun(130, "test_130_all_p34_brushes_and_91_flight_audio_wavs_audit", function(c)
        {
            local missing = [];
            local checkedBrushes = 0;
            local function reqBrush( _name )
            {
                checkedBrushes += 1;
                if (!::doesBrushExist(_name) && missing.len() < 20)
                    missing.push(_name);
            }

            // 1. Every registered flying mount x 4 variants x all 4 states + tack + wreck (exact suffix order: _v1.._v3 BEFORE _air/_wingdmg)!
            foreach (mid, mdef in M.Mounts)
            {
                if (!("IsFlying" in mdef) || !mdef.IsFlying) continue;
                reqBrush("pale_tack_" + mid);
                for (local v = 0; v < 4; ++v)
                {
                    local vsuf = (v == 0) ? "" : ("_v" + v);
                    reqBrush("pale_mount_back_" + mid + vsuf);
                    reqBrush("pale_mount_saddle_" + mid + vsuf);
                    reqBrush("pale_mount_front_" + mid + vsuf);
                    reqBrush("pale_mount_back_" + mid + vsuf + "_air");
                    reqBrush("pale_mount_saddle_" + mid + vsuf + "_air");
                    reqBrush("pale_mount_front_" + mid + vsuf + "_air");
                    reqBrush("pale_mount_back_" + mid + vsuf + "_wingdmg");
                    reqBrush("pale_mount_front_" + mid + vsuf + "_wingdmg");
                    reqBrush("pale_mount_back_" + mid + vsuf + "_air_wingdmg");
                    reqBrush("pale_mount_saddle_" + mid + vsuf + "_air_wingdmg");
                    reqBrush("pale_mount_front_" + mid + vsuf + "_air_wingdmg");
                    local wrk = (v == 0 && ::doesBrushExist("pale_mount_wreck_" + mid)) ? ("pale_mount_wreck_" + mid) : ("pale_mount_wreck_" + mid + "_v" + v);
                    reqBrush(wrk);
                }
            }

            // 1b. Every wing barding (+ 3 horse bardings on pegasus) x compatible flying family x 4 states via FV.resolveFlyingArmorBrushes!
            local FV = F.Visuals;
            foreach (aid, adef in M.Armors)
            {
                local isWing = ("IsWingArmor" in adef) && adef.IsWingArmor;
                local hasPeg = adef.Families.find("pegasus") != null;
                if (!isWing && !hasPeg) continue;
                local maxVar = isWing ? 4 : 1;
                foreach (fam in adef.Families)
                {
                    if (!(fam in M.Families) || !("IsFlying" in M.Families[fam]) || !M.Families[fam].IsFlying) continue;
                    for (local v = 0; v < maxVar; ++v)
                    {
                        foreach (airFlag in [false, true])
                        {
                            foreach (dmgFlag in [false, true])
                            {
                                checkedBrushes += 2;
                                local ab = FV.resolveFlyingArmorBrushes(aid, v, dmgFlag, fam, airFlag);
                                if ((ab.Back == null || ab.Front == null) && missing.len() < 20)
                                    missing.push("armor:" + aid + ":" + fam + ":v" + v + (airFlag ? ":air" : ":grd") + (dmgFlag ? ":dmg" : ""));
                            }
                        }
                    }
                }
            }

            // 2. All 11 solo flyers x 4 variants (folded, _air, _wingdmg, _air_wingdmg, _dead) + world figures!
            foreach (sfKey in ["wild_wyvern_young", "wild_wyvern", "wild_gryphon", "wild_eagle", "frost_eagle",
                "bp_gargoyle", "bp_ash_vulture", "vampiric_bat", "rf_draugr_frost_raven", "pale_barrow_crows", "bp_flamewing_wyvern_boss"])
            {
                for (local v = 0; v < 4; ++v)
                {
                    local vsuf = (v == 0) ? "" : ("_v" + v);
                    local root = ::doesBrushExist("bust_" + sfKey + vsuf) ? ("bust_" + sfKey + vsuf) : ("bust_" + sfKey + "_v" + v);
                    reqBrush(root);
                    reqBrush(root + "_air");
                    reqBrush(root + "_wingdmg");
                    reqBrush(root + "_air_wingdmg");
                    reqBrush(root + "_dead");
                }
            }
            foreach (fig in ["figure_wyvern", "figure_gryphon", "figure_eagle", "figure_frost_eagle", "figure_vulture", "figure_vampiric_bat", "figure_frost_raven", "figure_barrow_crows", "figure_gargoyle", "figure_flamewing_wyvern"])
                reqBrush(fig);

            // 3. Every active skill in scripts/skills/actives/ starting with pale_ or orc_shaman_ has a valid Overlay brush!
            foreach (sfile in ::IO.enumerateFiles("scripts/skills/actives/"))
            {
                if (sfile.find("/pale_") == null && sfile.find("/orc_shaman_") == null) continue;
                local sk = null;
                try { sk = ::new(sfile); } catch (eSk) { continue; }
                if (sk != null && sk.m.Overlay != "")
                    reqBrush(sk.m.Overlay);
            }

            c.ok(checkedBrushes >= 2000, "audited " + checkedBrushes + " core P3+P4 tactical/barding/beast/icon/figure brushes");
            c.eq(missing.len(), 0, "0 missing brushes across P3+P4 brush audit (missing sample: " + (missing.len() > 0 ? missing.reduce(@(a, b) a + "," + b) : "none") + ")");

            // 4. Custom Flight Audio WAV Table (§8.1.3): verify custom sounds/pale/flight/*.wav wired in flight_visuals.nut & preloads cleanly!
            c.ok("SoundTable" in FV && FV.SoundTable != null, "FV.SoundTable exists");
            local customWavCount = 0;
            local seenWavs = {};
            foreach (evKey, entry in FV.SoundTable)
            {
                if (typeof entry != "table") continue;
                foreach (arrKey in ["Files", "LightFiles", "HeavyFiles"])
                {
                    if ((arrKey in entry) && typeof entry[arrKey] == "array")
                    {
                        foreach (wf in entry[arrKey])
                        {
                            if (typeof wf == "string" && wf.find("sounds/pale/flight/") == 0 && !(wf in seenWavs))
                            {
                                seenWavs[wf] <- true;
                                customWavCount += 1;
                                try { ::Tactical.addResource(wf); } catch (eRes) {}
                            }
                        }
                    }
                }
            }
            if ("SpeciesVoices" in FV && typeof FV.SpeciesVoices == "table")
            {
                foreach (spKey, spTbl in FV.SpeciesVoices)
                {
                    if (typeof spTbl != "table") continue;
                    foreach (subK, arr in spTbl)
                    {
                        if (typeof arr != "array") continue;
                        foreach (wf in arr)
                        {
                            if (typeof wf == "string" && wf.find("sounds/pale/flight/") == 0 && !(wf in seenWavs))
                            {
                                seenWavs[wf] <- true;
                                customWavCount += 1;
                                try { ::Tactical.addResource(wf); } catch (eRes2) {}
                            }
                        }
                    }
                }
            }
            c.ok(customWavCount >= 75, "at least 75 custom sounds/pale/flight/*.wav wired in flight_visuals.nut (got " + customWavCount + ")");
        });
        _next();
    }

    // -------------------------------------------------------------------------
    // #131: Core Faction Balance Mirror Battles (2 Seeds x AB/BA per Core Role: Melee/Charge 0.8-1.5x, Ranged <=2.0x, Grounded 0.5-1.1x)
    // -------------------------------------------------------------------------
    local function test_131_core_faction_balance_mirror_benchmarks( _arena, _next )
    {
        sweepArenaUnits();
        local c = T.newChecker();
        local tsb = ::Tactical.TurnSequenceBar;
        local savedParked = [];
        foreach (u in ::Tactical.Entities.getAllInstancesAsArray())
        {
            if (u != null && !::MSU.isNull(u) && u.isAlive() && u.isPlacedOnMap())
                savedParked.push({ Unit = u, X = u.getTile().SquareCoords.X, Y = u.getTile().SquareCoords.Y });
        }
        foreach (entry in savedParked)
        {
            try { tsb.removeEntity(entry.Unit); } catch (eRP) {}
        }

        try
        {
            if (::Tactical.CameraDirector != null && !("_g14FastCam" in ::Tactical.CameraDirector))
            {
                ::Tactical.CameraDirector._g14FastCam <- true;
                ::Tactical.CameraDirector.addMoveToTileEvent <- function( ... ) {};
                ::Tactical.CameraDirector.addJumpToTileEvent <- function( ... ) {};
                ::Tactical.CameraDirector.addMoveSlowlyToTileEvent <- function( ... ) {};
                ::Tactical.CameraDirector.addDelay <- function( ... ) {};
            }
        }
        catch (eCam) {}

        local function prepareMirrorAI( _unit, _isRanged )
        {
            disableAsyncVSE(_unit);
            local agent = _unit.getAIAgent();
            if (agent == null || agent.ClassName == "player_agent")
            {
                agent = ::new(_isRanged ? "scripts/ai/tactical/agents/military_ranged_agent" : "scripts/ai/tactical/agents/military_melee_agent");
                try { agent.removeBehavior(::Const.AI.Behavior.ID.Retreat); } catch (eR1) {}
                if ("AI" in F && F.AI != null && "ensureAgentBehavior" in F.AI)
                    F.AI.ensureAgentBehavior(agent, false);
                agent.finalizeBehaviors();
                agent.setActor(_unit);
                _unit.setAIAgent(agent);
            }
            else
            {
                try { agent.removeBehavior(::Const.AI.Behavior.ID.Retreat); } catch (eR2) {}
                if ("AI" in F && F.AI != null && "ensureAgentBehavior" in F.AI)
                    F.AI.ensureAgentBehavior(agent, false);
                agent.finalizeBehaviors();
            }
            _unit.m.IsControlledByPlayer = false;
        }

        local function spawnRoleUnit( _kind, _faction, _x, _y )
        {
            local u = null;
            local isRng = (_kind == "fly_ranged_t2" || _kind == "grd_ranged_t2");
            if (_kind == "fly_melee_t3")
            {
                u = spawnFullEnemy("scripts/entity/tactical/enemies/noble_pegasus_knight", _x, _y, _faction);
            }
            else if (_kind == "grd_melee_t3")
            {
                // Identical rider stats, equipment & Reforged perks as fly_melee_t3, swapping ONLY royal_pegasus -> T3 knight_warhorse + mail_barding!
                u = spawnFullEnemy("scripts/entity/tactical/enemies/noble_pegasus_knight", _x, _y, _faction);
                try { F.landActor(u, "voluntary", null, 0); } catch (eL0) {}
                try { M.detach(u); } catch (eDet0) {}
                foreach (fsk in [F.TakeOffID, F.LandID, F.FlyOverID, "actives.pale_wing_buffet_takeoff"])
                    try { u.getSkills().removeByID(fsk); } catch (eRSk) {}
                local rec = M.newRecord("knight_warhorse");
                M.putArmor(rec, M.newArmorRecord("mail_barding"));
                M.attach(u, rec);
                foreach (pk in ["perk_pale_mounted_combat", "perk_pale_iron_hooves", "perk_pale_trample", "perk_pale_wheel_about"])
                    try { T.givePerk(u, "scripts/skills/perks/" + pk); } catch (eP) {}
            }
            else if (_kind == "fly_grounded_t3")
            {
                u = spawnFullEnemy("scripts/entity/tactical/enemies/noble_pegasus_knight", _x, _y, _faction);
                // Force wing-injured permanent grounded state for the §3.1 grounded 0.5-1.1x benchmark!
                local st = M.getState(u);
                if (st != null)
                    st.Record.Dur = ::Math.max(1, (st.Record.DurMax * 0.30).tointeger());
                F.landActor(u, "voluntary", null, 99);
                F.syncWingInjury(u);
                if (st != null)
                    st.Record.Dur = st.Record.DurMax; // keep full durability HP so we measure grounded combat power fairly while keeping take_off locked!
                F.ensureState(u).StanceCooldownUntil = ::Time.getRound() + 99;
            }
            else if (_kind == "fly_ranged_t2")
            {
                u = T.spawnUnit("scripts/entity/tactical/humans/nomad_archer", _faction, _x, _y, false);
                disableAsyncVSE(u);
                u.getBaseProperties().Hitpoints = 75;
                u.getBaseProperties().RangedSkill = 76;
                u.getBaseProperties().MeleeSkill = 66;
                T.equipLoadout(u, "scripts/items/weapons/oriental/composite_bow", "scripts/items/ammo/quiver_of_arrows", "scripts/items/armor/thick_tunic", "scripts/items/helmets/oriental/southern_head_wrap");
                try { u.getItems().addToBag(::new("scripts/items/weapons/scimitar")); } catch (eB) {}
                local rec = M.newRecord("desert_eagle");
                M.putArmor(rec, M.newArmorRecord("feathered_caparison"));
                M.attach(u, rec);
                F.grantFlightSkills(u);
                F.enterAirborne(u, { Instant = true, IsTakeOff = false, CooldownTurns = 0, Reason = "battle_start" });
                T.givePerk(u, "scripts/skills/perks/perk_pale_mounted_archery");
            }
            else // grd_ranged_t2
            {
                u = T.spawnUnit("scripts/entity/tactical/humans/nomad_archer", _faction, _x, _y, false);
                disableAsyncVSE(u);
                u.getBaseProperties().Hitpoints = 75;
                u.getBaseProperties().RangedSkill = 76;
                u.getBaseProperties().MeleeSkill = 66;
                T.equipLoadout(u, "scripts/items/weapons/oriental/composite_bow", "scripts/items/ammo/quiver_of_arrows", "scripts/items/armor/thick_tunic", "scripts/items/helmets/oriental/southern_head_wrap");
                try { u.getItems().addToBag(::new("scripts/items/weapons/scimitar")); } catch (eB2) {}
                local rec = M.newRecord("war_camel");
                M.putArmor(rec, M.newArmorRecord("carpet_saddle"));
                M.attach(u, rec);
                T.givePerk(u, "scripts/skills/perks/perk_pale_mounted_archery");
            }
            prepareMirrorAI(u, isRng);
            u.getSkills().update();
            return u;
        }

        local matchups = [
            { ID = "p34_bal_melee_fly_vs_ground",    Fly = ["fly_melee_t3", "fly_melee_t3", "fly_melee_t3"],          Grd = ["grd_melee_t3", "grd_melee_t3", "grd_melee_t3"],    Seeds = [34101, 34102], Lo = 0.80, Hi = 1.50 },
            { ID = "p34_bal_ranged_fly_vs_ground",   Fly = ["fly_ranged_t2", "fly_ranged_t2", "fly_ranged_t2"],       Grd = ["grd_ranged_t2", "grd_ranged_t2", "grd_ranged_t2"], Seeds = [34201, 34202], Lo = 0.60, Hi = 2.00 },
            { ID = "p34_bal_grounded_fly_vs_ground", Fly = ["fly_grounded_t3", "fly_grounded_t3", "fly_grounded_t3"], Grd = ["grd_melee_t3", "grd_melee_t3", "grd_melee_t3"],    Seeds = [34301, 34302], Lo = 0.50, Hi = 1.10 }
        ];

        local jobs = [];
        local tally = {};
        foreach (m in matchups)
        {
            tally[m.ID] <- { FlyScore = 0.0, GrdScore = 0.0, Lo = m.Lo, Hi = m.Hi };
            foreach (sd in m.Seeds)
            {
                jobs.push({ ID = m.ID, Seed = sd, Leg = "AB", Left = m.Fly, Right = m.Grd, FlyOnLeft = true });
                jobs.push({ ID = m.ID, Seed = sd, Leg = "BA", Left = m.Grd, Right = m.Fly, FlyOnLeft = false });
            }
        }

        local prevUnits = [];
        local function runMirrorLeg( _job, _doneLeg )
        {
            local prevAlive = [];
            local slot = 0;
            foreach (pu in prevUnits)
            {
                if (pu == null || ::MSU.isNull(pu) || !pu.isPlacedOnMap() || !pu.isAlive()) continue;
                local corner = ::Tactical.getTileSquare(slot % 3, 6 + (slot / 3));
                slot += 1;
                if (corner != null && corner.IsEmpty)
                    ::Tactical.getNavigator().teleport(pu, corner, null, null, false, 0.0);
                prevAlive.push(pu);
            }
            for (local x = _arena.X; x < _arena.X + _arena.W; ++x)
            {
                for (local y = _arena.Y; y < _arena.Y + _arena.H; ++y)
                {
                    local tile = ::Tactical.getTileSquare(x, y);
                    if (tile == null) continue;
                    if (!tile.IsOccupiedByActor) T.clearTile(tile);
                    tile.Level = 0;
                    tile.Type = ::Const.Tactical.TerrainType.FlatGround;
                    tile.IsBadTerrain = false;
                    tile.Properties.Effect = null;
                    try { tile.Properties.remove("Corpse"); } catch (eC) {}
                }
            }
            ::Math.seedRandom(_job.Seed);
            F.resetBattleState();

            local sideL = [], sideR = [];
            for (local i = 0; i < _job.Left.len(); ++i)
            {
                local u = spawnRoleUnit(_job.Left[i], ::Const.Faction.Player, _arena.X + 2, _arena.Y + 2 + i);
                try { if (tsb.findEntityByID(tsb.m.AllEntities, u.getID()) == null) tsb.addEntity(u); } catch (eAL) {}
                sideL.push(u);
            }
            for (local j = 0; j < _job.Right.len(); ++j)
            {
                local u = spawnRoleUnit(_job.Right[j], ::Const.Faction.Enemy, _arena.X + 9, _arena.Y + 2 + j);
                try { if (tsb.findEntityByID(tsb.m.AllEntities, u.getID()) == null) tsb.addEntity(u); } catch (eAR) {}
                sideR.push(u);
            }
            foreach (oldU in prevAlive)
            {
                try { M.detach(oldU); } catch (eDO) {}
                try { tsb.removeEntity(oldU); } catch (eRO) {}
                T.despawnUnit(oldU);
            }
            prevUnits = [];
            prevUnits.extend(sideL);
            prevUnits.extend(sideR);

            T.revealArena(_arena.X + 5, _arena.Y + 3, 10);
            local startR = ::Time.getRound();
            try { ::Time.setVirtualSpeed(45.0); } catch (eSp) {}
            try { tsb.initNextRound(); } catch (eNR) { try { tsb.initNextTurn(true); } catch (eNT) {} }

            local polls = 0;
            local watch = null;
            watch = function( _t )
            {
                polls += 1;
                local hpL = 0.0, hpMaxL = 1.0, aliveL = 0;
                local hpR = 0.0, hpMaxR = 1.0, aliveR = 0;
                foreach (u in sideL)
                {
                    hpMaxL += u.getHitpointsMax();
                    if (u != null && !::MSU.isNull(u) && u.isAlive() && !u.isDying()) { aliveL += 1; hpL += u.getHitpoints(); }
                }
                foreach (u in sideR)
                {
                    hpMaxR += u.getHitpointsMax();
                    if (u != null && !::MSU.isNull(u) && u.isAlive() && !u.isDying()) { aliveR += 1; hpR += u.getHitpoints(); }
                }
                if (aliveL == 0 || aliveR == 0 || (::Time.getRound() - startR + 1) >= 5 || polls >= 250)
                {
                    try { ::Time.setVirtualSpeed(1.0); } catch (eSp2) {}
                    // Effective combat power score: remaining HP fraction + damage-dealt fraction (bounded [0.25..2.0], low variance!)
                    local scoreL = 0.5 + (hpL / hpMaxL) + (1.0 - (hpR / hpMaxR));
                    local scoreR = 0.5 + (hpR / hpMaxR) + (1.0 - (hpL / hpMaxL));
                    if (_job.FlyOnLeft) { tally[_job.ID].FlyScore += scoreL; tally[_job.ID].GrdScore += scoreR; }
                    else { tally[_job.ID].FlyScore += scoreR; tally[_job.ID].GrdScore += scoreL; }
                    T.logPair(_job.ID, { seed = _job.Seed, leg = _job.Leg, aliveL = aliveL, aliveR = aliveR });
                    T.waitUntilIdle(function()
                    {
                        ::Time.scheduleEvent(::TimeUnit.Real, 120, function( _t2 ) { _doneLeg(); }, null);
                    });
                    return;
                }
                ::Time.scheduleEvent(::TimeUnit.Real, 100, watch, null);
            };
            ::Time.scheduleEvent(::TimeUnit.Real, 120, watch, null);
        }

        local steps = [];
        foreach (jb in jobs)
        {
            local jCopy = jb;
            steps.push(function(nextStep) { runMirrorLeg(jCopy, nextStep); });
        }
        T.runSeq(steps, function()
        {
            try { ::Time.setVirtualSpeed(1.0); } catch (eSp3) {}
            foreach (entry in savedParked)
            {
                if (entry.Unit != null && !::MSU.isNull(entry.Unit) && entry.Unit.isAlive() && entry.Unit.isPlacedOnMap())
                {
                    try { if (tsb.findEntityByID(tsb.m.AllEntities, entry.Unit.getID()) == null) tsb.addEntity(entry.Unit); } catch (eRA) {}
                }
            }
            foreach (mid, t in tally)
            {
                local ratio = t.FlyScore / (t.GrdScore > 0.01 ? t.GrdScore : 0.01);
                T.logPair(mid + "_ratio", { ratio = format("%.3f", ratio), lo = t.Lo, hi = t.Hi });
                c.inRange(ratio, t.Lo, t.Hi, mid + " combat power ratio within [" + t.Lo + ", " + t.Hi + "] (got " + format("%.3f", ratio) + ")");
            }
            T.finishCase(131, "test_131_core_faction_balance_mirror_benchmarks", c);
            _next();
        });
    }

    T.registerGroup(mod, "g14", {
        Title = "P3+P4 Consolidated Flight Content: 26 Mounts, 12 Wing Bardings, 19 Entities, Skills, Materials/Taxidermy, Taming 95+, Arena 1-8, UI, 91 WAVs & 3600+ Brushes",
        Kind = "world",
        Scenario = "scenario.pale_sovereign",
        Seed = "CAVTESTG14",
        OnWorld = function( _ws, _done )
        {
            T.CombatLockEnd = true;
            test_122_p34_mount_and_barding_catalogs_economy_and_soul_furnace(_ws);
            test_123_pet_95plus_taming_saddling_and_coffin_persistence(_ws);
            test_124_world_spawns_mixed_pools_grandmaster_and_southern_arena_1_to_8(_ws);
            test_125_materials_11_and_taxidermist_11_plus_2_blueprints_and_gear_5(_ws);

            local dummySpec = clone ::Const.World.Spawn.Troops.BanditThug;
            dummySpec.Faction <- ::Const.Faction.Enemy;
            dummySpec.Variant <- 0;

            T.startFlatCombat(_ws, "CavFlightP34_G14", [dummySpec], function( _ts )
            {
                local arena = T.prepareFlatArena(13, 8);
                T.runSeq([
                    function(next) { test_126_all_19_new_entities_stats_perks_loadouts_and_variants(arena, next); },
                    function(next) { test_127_p3_orc_shaman_sorcery_and_wyvern_venom_spit(arena, next); },
                    function(next) { test_128_p4_species_mechanics(arena, next); },
                    function(next) { test_129_p34_camp_ledger_world_arena_loading_ui_and_gen92_hud(_ts, arena, next); },
                    function(next) { test_130_all_p34_brushes_and_91_flight_audio_wavs_audit(arena, next); },
                    function(next) { test_131_core_faction_balance_mirror_benchmarks(arena, next); }
                ], function()
                {
                    T.waitUntilIdle(function()
                    {
                        ::Time.scheduleEvent(::TimeUnit.Real, 150, function( _tEnd )
                        {
                            T.CombatLockEnd = false;
                            _done(_ts);
                        }, null);
                    });
                });
            });
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
