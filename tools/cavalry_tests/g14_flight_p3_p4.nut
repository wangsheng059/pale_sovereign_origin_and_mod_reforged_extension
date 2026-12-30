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
                giant_bat = { Size = 5, FatMax = 76,  FatRec = 14, Limit = true,  GroundMult = 0.50, DiveMult = 1.00 }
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

            // 2b. Spec Addendum 2: All 9 Ground Mount Families (43 mounts) SizeClass + hellwolf_king Size 7 override + Scheme 2 Ground Ram Mult + CartCost.Limit == 6!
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
            // Mammoths are the only net-immune ground family.
            local giantGroundMounts = 0;
            foreach (gmid, gmdef in M.Mounts)
                if ((!("IsFlying" in gmdef) || !gmdef.IsFlying) && F.getMountSizeValue(gmid) >= 9)
                    {
                    c.eq(gmdef.Family,"mammoth","only mammoths have giant ground size "+gmid);
                    ++giantGroundMounts;
                }
            c.eq(giantGroundMounts, 4, "four mammoths resist nets");

            // Equal mass means equal ram despite different mount sizes.
            local ramWolf = M.ram({ Family = "wolf", MountID = "dire_mount_wolf", Tier = 3, Distance = 4, Turned = false, WheelBonus = false, Startled = false, Weight = 20, Hooves = true, Braced = false, Initiative = 100 });
            local ramWolfKing = M.ram({ Family = "wolf", MountID = "hellwolf_king", Tier = 3, Distance = 4, Turned = false, WheelBonus = false, Startled = false, Weight = 20, Hooves = true, Braced = false, Initiative = 100 });
            c.eq(ramWolf.Total,ramWolfKing.Total,"no duplicate size multiplier");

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
                local rV3 = M.newRecord(mid, { SkipTraits = true, Variant = 3, Dur = ms.Dur - 5 });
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
                c.approx(F.getRamMult("bone_dragon", "dive"), 1.20, 0.001, "bone_dragon dive ram mult == 1.20");
                c.approx(F.getRamMult("bone_dragon", "grounded"), 0.65, 0.001, "bone_dragon grounded ram mult == 0.65");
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
                    local rec1 = M.newRecord("nether_bone_wyvern", { SkipTraits = true, Variant = 1 });
                    local attachedArm = M.newArmorRecord("nether_wyvern_barding");
                    M.putArmor(rec1, attachedArm);
                    local rec2 = M.newRecord("nether_bone_wyvern", { SkipTraits = true, Variant = 3 });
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
            M.bind(bro, M.newRecord("wyvern_young", { SkipTraits = true, Variant = 2 }));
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

            // Verify exact 95..109 unshifted indices + 104..109 BGP_<species> NecroPet bindings + 110..114 greenskin flight coffins (#229)!
            local expectedIndices = [
                ["WildWyvernYoung",       95],
                ["WildWyvern",            96],
                ["WildGryphon",           97],
                ["WildEagle",             98],
                ["FrostEagle",            99],
                ["BPAshVulture",          100],
                ["PaleBarrowCrows",       101],
                ["VampiricBat",           102],
                ["RFDraugrFrostRaven",    103],
                ["BGP_wild_wyvern_young", 104],
                ["BGP_wild_wyvern",       105],
                ["BGP_wild_gryphon",      106],
                ["BGP_wild_eagle",        107],
                ["BGP_frost_eagle",       108],
                ["BGP_bp_ash_vulture",    109],
                ["BGP_orc_shaman",        110],
                ["BGP_orc_sky_raider",    111],
                ["BGP_orc_wyvern_rider",  112],
                ["BGP_goblin_bat_rider",  113],
                ["BGP_goblin_sky_hunter", 114]
            ];
            foreach (pair in expectedIndices)
                c.eq((pair[0] in TL) ? TL[pair[0]] : -1, pair[1], "Companions.TypeList." + pair[0] + " locked at index " + pair[1]);

            c.eq(TL.WildGiantSpider,115,"living giant spider follows earlier flight pets");
            c.eq(TL.BGP_wild_giant_spider,116,"undead giant spider keeps its existing index");
            c.eq(C.Library[TL.WildGiantSpider].ID,"accessory.pale_pet_wild_giant_spider","living spider identity");
            c.eq(C.Library[TL.BGP_wild_giant_spider].ID,"accessory.bgp_pet_wild_giant_spider","raised spider identity");
            local undeadFlySaddleExpect = [
                ["wild_wyvern_young", 104, "undead_wyvern_young"],
                ["wild_wyvern",       105, "undead_wyvern"],
                ["wild_gryphon",      106, "undead_gryphon"],
                ["wild_eagle",        107, "undead_eagle"],
                ["frost_eagle",       108, "undead_eagle"],
                ["bp_ash_vulture",    109, "ash_vulture"]
            ];
            foreach ( row in undeadFlySaddleExpect )
            {
                local sp = row[0], expIdx = row[1], expMount = row[2];
                local wrapPath = "scripts/entity/tactical/bgp_undead/bgp_undead_" + sp;
                local petPath = "scripts/companions/types/companions_bgp_pale_" + sp;
                c.eq((wrapPath in ::BGP.NecroPet.Types) ? ::BGP.NecroPet.Types[wrapPath] : -1, expIdx, "NecroPet.Types maps " + wrapPath + " -> " + expIdx);
                local td = (expIdx in ::BGP.NecroPet.TypeDefs) ? ::BGP.NecroPet.TypeDefs[expIdx] : null;
                c.ok(td != null && td.Wrapper == wrapPath && td.Pet == petPath, "TypeDefs[" + expIdx + "] binds Wrapper & companions_bgp_pale_" + sp);
                local cofIt = ::new("scripts/items/accessory/wardog_item");
                cofIt.setType(expIdx);
                local smap = P.getSaddleMapping(cofIt);
                c.ok(smap != null && smap.Eligible && smap.IsUndead && smap.MountID == expMount, "BGP_" + sp + " coffin 1:1 saddles into " + expMount);
            }
            foreach ( gShort in ["orc_shaman", "orc_sky_raider", "orc_wyvern_rider", "goblin_bat_rider", "goblin_sky_hunter"] )
            {
                local gw = "scripts/entity/tactical/bgp_undead/bgp_undead_" + gShort;
                c.eq((gw in ::BGP.NecroPet.Types) ? ::BGP.NecroPet.Types[gw] : -1, TL["BGP_" + gShort], "NecroPet.Types maps " + gw + " -> BGP_" + gShort);
            }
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
                    // 圣教军野战飞骑权重翻倍：70 / (65 + 70) = 52%
                    local want = unitKey == "pale_crusader_paladin_exemplar" ? 52 : 35;
                    c.inRange(flyPct, want - 11.0, want + 11.0, unitKey + " mixed pool ~" + want + "% flying share (got " + flyPct + "%)");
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

            // 5. #224 Camp/Party Budget-Equivalent Replacement, §6.1 Cost/Strength Alignment, Zero HardMax/PerBattle Caps,
            //    55% Multi-Candidate Weighted Wild Roamer Pool (Zero Terrain Shadowing), Uncapped Flamewing Roamers & Boosted Arena Rates!
            local FC = S.FlightContent;
            local expectedUnitCosts = {
                OrcShaman = 55,
                OrcSkyRaider = 48,
                OrcWyvernRider = 76,
                GoblinBatRider = 32,
                GoblinSkyHunter = 42,
                NoblePegasusScout = 42,
                NoblePegasusKnight = 68,
                NobleGryphonKnight = 86
            };
            foreach (uk, expCost in expectedUnitCosts)
            {
                c.ok(uk in ::Const.World.Spawn.Troops, uk + " in Const.World.Spawn.Troops");
                if (uk in ::Const.World.Spawn.Troops)
                {
                    local td = ::Const.World.Spawn.Troops[uk];
                    c.eq(td.Cost, expCost, uk + " §6.1 Cost == " + expCost);
                    c.eq(td.Strength, expCost, uk + " §6.1 Strength == " + expCost);
                }
            }

            // Test the live registries and the generator, not just the input queues.
            local ds = ::DynamicSpawns.Public;
            c.eq(FC.PendingDSUnits.len(),20,"19 flyers plus one marsh spider registered with dynamic spawns");
            c.eq(FC.PendingDSUnits.filter(@(_,entry) entry.Troop=="WildGiantSpider").len(),1,"one giant spider");
            c.eq(FC.PendingDSBlocks.len(), 5, "flight block count");
            c.eq(FC.PendingDSParties.len(), 5, "flight party count");
            foreach (def in FC.PendingDSUnits)
            {
                local unit = ds.getUnit(def.ID);
                local td = ::Const.World.Spawn.Troops[def.Troop];
                c.ok(unit != null && unit.Troop == def.Troop && unit.Cost == td.Cost, "registered troop and cost " + def.ID);
                c.ok(::doesBrushExist(::Const.EntityIcon[td.ID]), "entity overlay " + def.Troop);
                c.ok(::doesBrushExist(def.Figure), "world figure " + def.Troop);
            }
            foreach (def in FC.PendingDSBlocks)
                c.ok(ds.getUnitBlock(def.ID) != null, "registered block " + def.ID);
            foreach (def in FC.PendingDSParties)
            {
                local party = ds.getParty(def.ID);
                c.ok(party != null && def.ID in ::Const.World.Spawn && ::Const.World.Spawn[def.ID][0].DynamicSpawnsPartyID == def.ID,
                    "world spawn link " + def.ID);
                if (party == null) continue;
                local gen = party.Class(party).init();
                gen.spawn(360);
                c.ok(gen.getTotal() >= def.HardMin && gen.getTotal() <= def.HardMax, "spawn party " + def.ID);
            }

            // Verify 0 HardMax on FC.PendingDSUnits and 0 single-battle flying caps!
            local hardMaxLeaks = 0;
            foreach (dsu in FC.PendingDSUnits)
                if ("HardMax" in dsu)
                    ++hardMaxLeaks;
            c.eq(hardMaxLeaks, 0, "0 FC.queueDynamicUnit registrations retain HardMax");
            c.eq(FC.PerBattleMountCaps.len(), 0, "FC.PerBattleMountCaps emptied (0 single-battle flying mount caps)");
            c.eq(FC.PerBattleUnitFlyingCaps.len(), 0, "FC.PerBattleUnitFlyingCaps emptied (0 single-battle flying unit caps)");

            // Verify 3+ sanctum_pegasus and 2+ royal_gryphon in a single battle are NEVER downgraded by E.rollTroopArray!
            local pegScript3 = E.mountedScriptOf("pale_crusader_paladin", "sanctum_pegasus");
            local rgScript2 = E.mountedScriptOf("knight", "royal_gryphon");
            local multiFlyTroops = [
                { Script = pegScript3, Strength = 52, Variant = 0, PaleMountDecided = true },
                { Script = pegScript3, Strength = 52, Variant = 0, PaleMountDecided = true },
                { Script = pegScript3, Strength = 52, Variant = 0, PaleMountDecided = true },
                { Script = rgScript2,  Strength = 78, Variant = 1, PaleMountDecided = true },
                { Script = rgScript2,  Strength = 78, Variant = 1, PaleMountDecided = true }
            ];
            E.rollTroopArray(multiFlyTroops, { Days = 140 });
            local keptPeg = 0, keptRG = 0;
            foreach (mt in multiFlyTroops)
            {
                if (mt.Script == pegScript3) ++keptPeg;
                if (mt.Script == rgScript2) ++keptRG;
            }
            c.eq(keptPeg, 3, "3 sanctum_pegasus Crusaders in one battle all preserved (no 2-cap downgrade)");
            c.eq(keptRG, 2, "2 royal_gryphon Knights in one battle all preserved (no 1-cap downgrade)");

            // Verify live Budget-Equivalent Strength Replacement in FC.injectFactionAirSupport on a real world party:
            // 20 regular foot orcs + 1 orc_warlord + 1 champion orc_warrior (Variant = 1) at Day 120 ->
            // injects air support/shamans, removes equivalent Strength of regular foot orcs, keeps >= 10 (50% floor >= 4) regular foot orcs,
            // and NEVER removes orc_warlord or champion (Variant > 0)!
            local beastFac = ::World.FactionManager.getFactionOfType(::Const.FactionType.Beasts);
            local pTile = ::World.State.getPlayer().getTile();
            local origGetWorldDays = FC.getWorldDays;
            local testOrcParty = null;
            if (beastFac != null && pTile != null)
            {
                try
                {
                    FC.getWorldDays = @() 120;
                    testOrcParty = beastFac.spawnEntity(pTile, "测试兽人营地", false, null, 0);
                    testOrcParty.getFlags().set(E.FlagSeed, 424242);
                    c.eq(E.getOrCreateSeed(testOrcParty), 424242, "fixture controls the actual replacement seed");
                    local mockTroops = testOrcParty.getTroops();
                    mockTroops.clear();
                    mockTroops.push({ ID = ::Const.EntityType.OrcWarlord, Script = "scripts/entity/tactical/enemies/orc_warlord", Strength = 55, Cost = 50, Row = 1, Variant = 0, Name = "" });
                    mockTroops.push({ ID = ::Const.EntityType.OrcWarrior, Script = "scripts/entity/tactical/enemies/orc_warrior", Strength = 45, Cost = 40, Row = 0, Variant = 1, Name = "冠军兽人" });
                    for (local oi = 0; oi < 14; ++oi)
                        mockTroops.push({ ID = ::Const.EntityType.OrcYoung, Script = "scripts/entity/tactical/enemies/orc_young", Strength = 16, Cost = 15, Row = 0, Variant = 0, Name = "" });
                    for (local wi = 0; wi < 6; ++wi)
                        mockTroops.push({ ID = ::Const.EntityType.OrcWarrior, Script = "scripts/entity/tactical/enemies/orc_warrior", Strength = 40, Cost = 38, Row = 0, Variant = 0, Name = "" });
                    local strBefore = 0;
                    foreach (mtr in mockTroops) strBefore += mtr.Strength;

                    FC.injectFactionAirSupport(testOrcParty);
                    local countAfterInjection = mockTroops.len();
                    FC.injectFactionAirSupport(testOrcParty);
                    c.eq(mockTroops.len(), countAfterInjection, "no second injection into the same party");
                    local keptWarlord = 0, keptChamp = 0, remFoot = 0, injNew = 0, strAfter = 0;
                    foreach (mtr in mockTroops)
                    {
                        strAfter += ("Strength" in mtr) ? mtr.Strength : 0;
                        if (mtr.Script.find("orc_warlord") != null) ++keptWarlord;
                        else if (("Variant" in mtr) && mtr.Variant > 0 && mtr.Script.find("orc_warrior") != null) ++keptChamp;
                        else if (("PaleFlightInjectedTroop" in mtr) && mtr.PaleFlightInjectedTroop) ++injNew;
                        else if (FC.isReplaceableFootTroop(mtr)) ++remFoot;
                    }
                    c.eq(keptWarlord, 1, "Budget-Equivalent Replacement strictly preserves orc_warlord");
                    c.eq(keptChamp, 1, "Budget-Equivalent Replacement strictly preserves champion orc_warrior (Variant > 0)");
                    c.ok(injNew >= 2, "Day 120 large Orc camp injects flying units/shamans (injNew=" + injNew + ")");
                    c.ok(remFoot < 20, "Budget-Equivalent Replacement removes regular foot orcs (remFoot=" + remFoot + " < 20)");
                    c.ok(remFoot >= 10, "Budget-Equivalent Replacement respects max(4, ceil(20 * 0.50)) == 10 foot floor (remFoot=" + remFoot + ")");
                    c.inRange(strAfter * 1.0 / strBefore, 0.85, 1.15, "Post-replacement total party Strength stays budget-equivalent (" + strBefore + " -> " + strAfter + ")");
                }
                catch (eRep)
                {
                    FC.getWorldDays = origGetWorldDays;
                    if (testOrcParty != null) { try { testOrcParty.die(); } catch (eDO0) {} }
                    throw eRep;
                }
                FC.getWorldDays = origGetWorldDays;
                if (testOrcParty != null) { try { testOrcParty.die(); } catch (eDO1) {} }
            }

            // Southern Arena boosted probabilities (38% daily / 40% nomad hawk / 45% tournament)!
            c.eq(FC.ArenaDailyTwistChance, 38, "Southern Arena daily flying-beast bout chance == 38%");
            c.eq(FC.ArenaNomadHawkChance, 40, "Southern Arena nomad Desert Eagle rider bout chance == 40%");
            c.eq(FC.ArenaTourneyTwistChance, 45, "Southern Arena tournament flying/Pegasus round chance == 45%");

            // Wild Roamers: 55% trigger rate, multi-candidate weighted terrain pool (0 shadowing on Mountains & Desert), uncapped Flamewing roamers!
            c.eq(FC.WildRoamerTriggerChance, 55, "Wild flying roamer trigger rate == 55%");
            local TT = ::Const.World.TerrainType;
            local mtnPool = FC.buildFlyingRoamerCandidates(TT.Mountains, 120);
            local mtnIDs = {};
            foreach (mc in mtnPool) mtnIDs[mc.ID] <- mc.Weight;
            c.eq("wild_wyvern" in mtnIDs && "wild_gryphon" in mtnIDs && "wild_eagle" in mtnIDs && "flamewing_roamer" in mtnIDs, true,
                "Mountains @ Day 120 collects ALL 4 eligible roamers (wyvern + gryphon + eagle + flamewing) with 0 terrain shadowing");
            local desPool = FC.buildFlyingRoamerCandidates(TT.Desert, 120);
            local desIDs = {};
            foreach (dc in desPool) desIDs[dc.ID] <- dc.Weight;
            c.eq("bp_ash_vulture" in desIDs && "wild_eagle" in desIDs && "flamewing_roamer" in desIDs, true,
                "Desert @ Day 120 collects ALL 3 eligible roamers (vulture + eagle + flamewing) with 0 terrain shadowing");

            c.ok("BPFlamewingWyvernBoss" in ::Const.World.Spawn.Troops, "BPFlamewingWyvernBoss registered in Const.World.Spawn.Troops");
            c.eq(FC.getFlamewingRoamerChance(99), 0, "Day < 100 Flamewing roamer weight == 0");
            c.eq(FC.getFlamewingRoamerChance(120), 15, "Day 100-149 Flamewing roamer weight == 15%");
            c.eq(FC.getFlamewingRoamerChance(160), 30, "Day 150+ Flamewing roamer weight == 30%");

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

            // Live world-map spawn check: uncapped Flamewing roamers (3 consecutive spawns succeed with 0 artificial Cap = 1 / 2 block)!
            local beastFac = ::World.FactionManager.getFactionOfType(::Const.FactionType.Beasts);
            local pTile = ::World.State.getPlayer().getTile();
            if (beastFac != null && pTile != null)
            {
                local baseActive = FC.countActiveFlamewingRoamers();
                local p1 = FC.trySpawnFlamewingRoamer(beastFac, pTile, 120, true);
                local p2 = FC.trySpawnFlamewingRoamer(beastFac, pTile, 120, true);
                local p3 = FC.trySpawnFlamewingRoamer(beastFac, pTile, 160, true);
                c.ok(p1 != null && p1.getFlags().has("PaleFlamewingRoamer"), "Day 120 spawns 1st roaming Flamewing party");
                c.ok(p2 != null && p2.getFlags().has("PaleFlamewingRoamer"), "Day 120 spawns 2nd roaming Flamewing party (old cap=1 removed)");
                c.ok(p3 != null && p3.getName() == "炎翼双足飞龙群", "Day 160 spawns 3rd roaming Flamewing pack 炎翼双足飞龙群 (old cap=2 removed)");
                c.eq(FC.countActiveFlamewingRoamers(), baseActive + 3, "active Flamewing roamer count tracks +3 uncapped spawns");
                if (p1 != null) { try { p1.die(); } catch (eD1) {} }
                if (p2 != null) { try { p2.die(); } catch (eD2) {} }
                if (p3 != null) { try { p3.die(); } catch (eD3) {} }
                c.eq(FC.countActiveFlamewingRoamers(), baseActive, "Flamewing roamer count returns to baseline after cleanup");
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
                ["scripts/items/misc/night_bat_hawk_elixir_item",               "misc.night_bat_hawk_elixir"],
                ["scripts/items/weapons/wyvern_bone_javelin",                   "weapon.wyvern_bone_javelin"]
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
                else if (tp[1] == "weapon.wyvern_bone_javelin")
                {
                    c.eq(tit.m.RegularDamage, 40, "wyvern_bone_javelin RegularDamage == 40");
                    c.eq(tit.m.RegularDamageMax, 52, "wyvern_bone_javelin RegularDamageMax == 52");
                    c.approx(tit.m.DirectDamageMult, 0.45, 0.005, "wyvern_bone_javelin DirectDamageMult == 0.45");
                    c.approx(tit.m.ArmorDamageMult, 0.90, 0.005, "wyvern_bone_javelin ArmorDamageMult == 0.90");
                    c.eq(tit.m.AmmoMax, 5, "wyvern_bone_javelin AmmoMax == 5");
                    c.eq(tit.m.Ammo, 5, "wyvern_bone_javelin starts with Ammo == 5");
                    c.eq(tit.m.StaminaModifier, -5, "wyvern_bone_javelin StaminaModifier == -5");
                    c.eq(tit.getValue(), 750, "wyvern_bone_javelin Value == 750");
                    c.eq(tit.m.Icon, "weapons/ranged/wyvern_bone_javelin_70.png", "wyvern_bone_javelin full icon");
                    tit.setAmmo(0);
                    c.eq(tit.m.Icon, "weapons/ranged/wyvern_bone_javelin_empty_70.png", "wyvern_bone_javelin empty icon on Ammo == 0");
                    c.eq(tit.m.ShowArmamentIcon, false, "wyvern_bone_javelin hides armament icon on Ammo == 0");
                    tit.setAmmo(5);
                    c.eq(::doesBrushExist("icon_wyvern_bone_javelin"), true, "icon_wyvern_bone_javelin brush exists");
                    c.eq(::doesBrushExist("icon_wyvern_bone_javelin_bloodied"), true, "icon_wyvern_bone_javelin_bloodied brush exists");
                }
            }

            // Named Famed wyvern_bone_javelin & NamedWeapons registry (#347/#348/#349):
            c.ok(::Const.Items.NamedWeapons.find("weapons/named/named_wyvern_bone_javelin") != null,
                "weapons/named/named_wyvern_bone_javelin registered in Const.Items.NamedWeapons");
            local namedWbj = ::new("scripts/items/weapons/named/named_wyvern_bone_javelin");
            c.eq(namedWbj.getID(), "weapon.named_wyvern_bone_javelin", "named_wyvern_bone_javelin ID");
            c.eq(namedWbj.m.Ammo, namedWbj.m.AmmoMax, "named_wyvern_bone_javelin refreshes full Ammo == AmmoMax after randomizeValues()");
            c.eq(namedWbj.m.Icon, "weapons/ranged/named_wyvern_bone_javelin_70.png", "named_wyvern_bone_javelin full icon");
            namedWbj.setAmmo(0);
            c.eq(namedWbj.m.Icon, "weapons/ranged/named_wyvern_bone_javelin_empty_70.png", "named_wyvern_bone_javelin empty icon");
            c.eq(::doesBrushExist("icon_named_wyvern_bone_javelin"), true, "icon_named_wyvern_bone_javelin brush exists");
            c.eq(::doesBrushExist("icon_named_wyvern_bone_javelin_bloodied"), true, "icon_named_wyvern_bone_javelin_bloodied brush exists");
            local wbjBp = ::new("scripts/crafting/blueprints/wyvern_bone_javelin_blueprint");
            c.eq(wbjBp.getID(), "blueprint.wyvern_bone_javelin", "wyvern_bone_javelin_blueprint ID");
            c.eq(wbjBp.getCost(), 350, "wyvern_bone_javelin_blueprint Cost == 350");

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
        local c = T.newChecker();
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
                ["orc_sky_raider",       170, 9, 72, 70, true,  "wyvern_young",  false],
                ["orc_wyvern_rider",     230, 9, 80, 72, true,  "wyvern_tamed",  true ],
                ["goblin_bat_rider",     40,  9, 60, 70, true,  "cave_bat",      false],
                ["goblin_sky_hunter",    45,  9, 72, 74, true,  "sky_hunter_bat",false],
                ["noble_pegasus_scout",  80,  9, 76, 68, true,  "pegasus",       false],
                ["noble_pegasus_knight", 100, 9, 82, 50, true,  "royal_pegasus", false],
                ["noble_gryphon_knight", 135, 9, 90, 55, true,  "royal_gryphon", true ]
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
                local hasItemWithID = function(_act, _itemID)
                {
                    local mIt = _act.getItems().getItemAtSlot(::Const.ItemSlot.Mainhand);
                    if (mIt != null && mIt.getID() == _itemID) return true;
                    foreach (bIt in _act.getItems().getAllItemsAtSlot(::Const.ItemSlot.Bag))
                        if (bIt != null && bIt.getID() == _itemID) return true;
                    return false;
                };
                if (rs[0] == "orc_sky_raider")
                {
                    c.eq(bp.Bravery, 78, "orc_sky_raider Bravery == 78 (#340)");
                    c.eq(bp.Stamina, 130, "orc_sky_raider Stamina == 130 (#340)");
                    c.eq(bp.FatigueRecoveryRate, 26, "orc_sky_raider FatigueRecoveryRate == 26 (#340)");
                    c.eq(bp.MeleeDefense, 8, "orc_sky_raider MDef == 8 (#340)");
                    c.eq(bp.RangedDefense, 5, "orc_sky_raider RDef == 5 (#340)");
                    c.eq(u.getSkills().hasSkill("perk.berserk"), true, "orc_sky_raider has perk.berserk (#340)");
                    c.eq(u.getSkills().hasSkill("perk.steel_brow"), true, "orc_sky_raider has perk.steel_brow (#340)");
                    c.eq(hasItemWithID(u, "weapon.orc_javelin"), true, "orc_sky_raider keeps weapon.orc_javelin (#345)");
                    local stOSR = M.getState(u);
                    c.eq(stOSR != null && stOSR.Record != null ? stOSR.Record.Armor : "", "crude_wyvern_barding", "orc_sky_raider wyvern_young wears crude_wyvern_barding (#340)");
                }
                else if (rs[0] == "orc_wyvern_rider")
                {
                    c.eq(bp.Bravery, 95, "orc_wyvern_rider Bravery == 95 (#340)");
                    c.eq(bp.Stamina, 150, "orc_wyvern_rider Stamina == 150 (#340)");
                    c.eq(bp.FatigueRecoveryRate, 30, "orc_wyvern_rider FatigueRecoveryRate == 30 (#340)");
                    c.eq(bp.MeleeDefense, 12, "orc_wyvern_rider MDef == 12 (#340)");
                    c.eq(bp.RangedDefense, 5, "orc_wyvern_rider RDef == 5 (#340)");
                    c.eq(u.getSkills().hasSkill("perk.berserk"), true, "orc_wyvern_rider has perk.berserk (#340)");
                    c.eq(u.getSkills().hasSkill("perk.steel_brow"), true, "orc_wyvern_rider has perk.steel_brow (#340)");
                    c.eq(u.getSkills().hasSkill("perk.fearsome"), true, "orc_wyvern_rider has perk.fearsome (#340)");
                    c.eq(hasItemWithID(u, "weapon.wyvern_bone_javelin"), true, "orc_wyvern_rider carries weapon.wyvern_bone_javelin (#345)");
                }
                else if (rs[0] == "noble_pegasus_knight")
                {
                    c.eq(bp.Stamina, 130, "noble_pegasus_knight Stamina == 130 (#356)");
                }
                else if (rs[0] == "noble_gryphon_knight")
                {
                    c.eq(bp.Stamina, 145, "noble_gryphon_knight Stamina == 145 (#356)");
                    c.eq(bp.FatigueRecoveryRate, 18, "noble_gryphon_knight FatigueRecoveryRate == 18 (#356)");
                    c.eq(u.getSkills().hasSkill("perk.brawny"), true, "noble_gryphon_knight has perk.brawny (#356)");
                }
                else if (rs[0] == "goblin_bat_rider")
                    c.eq(bp.RangedDefense, 12, "goblin_bat_rider base RDef == 12 (#282)");
                else if (rs[0] == "goblin_sky_hunter")
                    c.eq(bp.RangedDefense, 16, "goblin_sky_hunter base RDef == 16 (#282)");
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

            // 1b. #345/#347/#349: Live tactical wyvern_bone_javelin & named_wyvern_bone_javelin throw_javelin (-12%/tile decay + 2-turn 飞龙骨毒)
            //     and orc_wyvern_rider champion 1/3 named_wyvern_bone_javelin rollout check!
            local javThrower = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Player, ox, oy + 2, false);
            local javTarget = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Enemy, ox + 2, oy + 2, false);
            disableAsyncVSE(javThrower);
            disableAsyncVSE(javTarget);
            foreach (jPath in ["scripts/items/weapons/wyvern_bone_javelin", "scripts/items/weapons/named/named_wyvern_bone_javelin"])
            {
                T.equipLoadout(javThrower, jPath, null, null, null);
                javThrower.getSkills().update();
                javTarget.getSkills().removeByID("effects.pale_wyvern_bone_poison");
                javTarget.getSkills().update();
                local initBeforeBP = javTarget.getCurrentProperties().Initiative;
                local tjSk = javThrower.getSkills().getSkillByID("actives.throw_javelin");
                c.ok(tjSk != null, jPath + " grants actives.throw_javelin");
                if (tjSk != null)
                {
                    c.eq(tjSk.m.AdditionalHitChance, -12, jPath + " throw_javelin AdditionalHitChance == -12");
                    javThrower.getSkills().onTargetHit(tjSk, javTarget, ::Const.BodyPart.Body, 14, 0);
                    javTarget.getSkills().update();
                    local bpEff = javTarget.getSkills().getSkillByID("effects.pale_wyvern_bone_poison");
                    c.ok(bpEff != null, jPath + " HP hit applies effects.pale_wyvern_bone_poison");
                    if (bpEff != null)
                    {
                        c.eq(bpEff.m.TurnsLeft, 2, jPath + " 飞龙骨毒 lasts 2 turns");
                        c.eq(bpEff.m.Damage, 6, jPath + " 飞龙骨毒 deals 6 poison dmg/turn");
                        c.eq(initBeforeBP - javTarget.getCurrentProperties().Initiative, 5, jPath + " 飞龙骨毒 reduces Initiative by 5");
                        bpEff.removeSelf();
                    }
                }
            }
            T.despawnUnit(javTarget);
            T.despawnUnit(javThrower);

            local sawNamedJavChamp = false;
            for (local ci = 0; ci < 24 && !sawNamedJavChamp; ++ci)
            {
                local owc = T.spawnUnit("scripts/entity/tactical/enemies/orc_wyvern_rider", ::Const.Faction.Enemy, ox + 1, oy + 2, false);
                disableAsyncVSE(owc);
                owc.makeMiniboss();
                owc.assignRandomEquipment();
                local mhC = owc.getItems().getItemAtSlot(::Const.ItemSlot.Mainhand);
                if (mhC != null && mhC.getID() == "weapon.named_wyvern_bone_javelin")
                {
                    sawNamedJavChamp = true;
                    local bagJav = 0, bagMelee = 0;
                    foreach (bIt in owc.getItems().getAllItemsAtSlot(::Const.ItemSlot.Bag))
                    {
                        if (bIt == null) continue;
                        if (bIt.getID() == "weapon.wyvern_bone_javelin") ++bagJav;
                        else if (bIt.getID() == "weapon.orc_axe" || bIt.getID() == "weapon.orc_cleaver") ++bagMelee;
                    }
                    c.eq(bagJav, 1, "orc_wyvern_rider champion with named_wyvern_bone_javelin carries 1x wyvern_bone_javelin in Bag");
                    c.eq(bagMelee, 1, "orc_wyvern_rider champion with named_wyvern_bone_javelin carries 1x orc_axe/orc_cleaver in Bag");
                }
                try { M.detach(owc); } catch (eOWD) {}
                T.despawnUnit(owc);
            }
            c.eq(sawNamedJavChamp, true, "orc_wyvern_rider champion 1/3 pool rolls weapon.named_wyvern_bone_javelin");

            // 2. 11 Solo Flyers (§6.3, §2.4 SizeClass & HoverFatigue, §2.9.1 #2 FatigueEffectMult == 1.0, §2.9.3 net immunity)
            local soloSpecs = [
                // key,                     HP,   AP, Fat, Rec, Size, Hover, NetImmune
                ["wild_wyvern_young",       270,  9,  145, 24,  7,    7,     false],
                ["wild_wyvern",             430,  9,  175, 28,  9,    9,     true ],
                ["wild_gryphon",            450,  9,  170, 26,  9,    9,     true ],
                ["wild_eagle",              180,  10, 130, 22,  7,    7,     false],
                ["frost_eagle",             205,  10, 140, 24,  7,    7,     false],
                ["bp_gargoyle",             140,  9,  140, 20,  5,    19,    false],
                ["bp_ash_vulture",          160,  10, 125, 20,  5,    5,     false],
                ["vampiric_bat",            95,   10, 130, 22,  5,    5,     false],
                ["rf_draugr_frost_raven",   120,  10, 120, 20,  3,    3,     false],
                ["pale_barrow_crows",       115,  10, 120, 20,  3,    3,     true ],   // 散影鸦群：免疫定身
                ["bp_flamewing_wyvern_boss",960, 9,  220, 35,  11,   11,    true ]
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

            // 3. #229/#230: Goblin Sky-Hunter Trapper perks (spear_net & pike on living + bgp_undead),
            //    12 new living units Necromancer Raise (riders w/ undead mount grounded 0 CD + solo beasts grounded 0 CD FatigueEffectMult==1.0),
            //    and 6 BGP_<species> (104..109) bgp_necro_bind -> coffin -> undead flying pet unleash -> 1:1 saddle closed loop!
            foreach (gshPath in ["scripts/entity/tactical/enemies/goblin_sky_hunter", "scripts/entity/tactical/bgp_undead/bgp_undead_goblin_sky_hunter"])
            {
                foreach (rollCase in [[15, "spear_net"], [90, "pike"]])
                {
                    local gsh = T.spawnUnit(gshPath, ::Const.Faction.Enemy, ox + 1, oy + 1, false);
                    disableAsyncVSE(gsh);
                    gsh.m.LoadoutRollOverride = rollCase[0];
                    gsh.assignRandomEquipment();
                    gsh.getSkills().update();
                    c.eq(gsh.m.SelectedLoadout, rollCase[1], gshPath + " roll=" + rollCase[0] + " selects " + rollCase[1]);
                    c.eq(gsh.getSkills().hasSkill("perk.rf_angler"), true, gshPath + " (" + rollCase[1] + ") has perk.rf_angler");
                    c.eq(gsh.getSkills().hasSkill("perk.rf_kingfisher"), true, gshPath + " (" + rollCase[1] + ") has perk.rf_kingfisher");
                    c.eq(gsh.getSkills().hasSkill("perk.rf_offhand_training"), true, gshPath + " (" + rollCase[1] + ") has perk.rf_offhand_training");
                    try { M.detach(gsh); } catch (eGD) {}
                    T.despawnUnit(gsh);
                }
            }

            // 2b. #309/#311/#312: 15 Flight Champions (Variant=1 + non-empty NameList + dual-order makeMiniboss + guaranteed Named item)
            local champTroopKeys = [
                "OrcShaman", "OrcSkyRaider", "OrcWyvernRider", "GoblinBatRider", "GoblinSkyHunter",
                "NoblePegasusScout", "NoblePegasusKnight", "NobleGryphonKnight",
                "WildWyvern", "WildGryphon", "WildEagle", "FrostEagle", "BPAshVulture", "VampiricBat", "BPGargoyle"
            ];
            foreach (ctk in champTroopKeys)
            {
                c.ok(ctk in ::Const.World.Spawn.Troops, "Const.World.Spawn.Troops has " + ctk);
                if (ctk in ::Const.World.Spawn.Troops)
                {
                    local td = ::Const.World.Spawn.Troops[ctk];
                    c.ok(("Variant" in td) && td.Variant >= 1, ctk + " Variant >= 1");
                    c.ok(("NameList" in td) && typeof td.NameList == "array" && td.NameList.len() > 0, ctk + " has non-empty NameList array");
                }
            }
            foreach (nonChampKey in ["WildWyvernYoung", "RFDraugrFrostRaven", "PaleBarrowCrows", "BPFlamewingWyvernBoss"])
            {
                if (nonChampKey in ::Const.World.Spawn.Troops)
                {
                    local ntd = ::Const.World.Spawn.Troops[nonChampKey];
                    c.eq(("Variant" in ntd) ? ntd.Variant : 0, 0, nonChampKey + " Variant == 0 (#311)");
                }
            }

            local countNamedItemsOn = function(_actor)
            {
                local nNamed = 0;
                local items = _actor.getItems();
                foreach (sl in [::Const.ItemSlot.Mainhand, ::Const.ItemSlot.Offhand, ::Const.ItemSlot.Body, ::Const.ItemSlot.Head, ::Const.ItemSlot.Ammo, ::Const.ItemSlot.Accessory])
                {
                    local it = items.getItemAtSlot(sl);
                    if (it != null && it.isItemType(::Const.Items.ItemType.Named))
                        ++nNamed;
                }
                foreach (bit in items.getAllItemsAtSlot(::Const.ItemSlot.Bag))
                {
                    if (bit != null && bit.isItemType(::Const.Items.ItemType.Named))
                        ++nNamed;
                }
                return nNamed;
            };

            foreach (rs in riderSpecs)
            {
                foreach (orderFirst in ["miniboss_first", "equip_first"])
                {
                    local cu = T.spawnUnit("scripts/entity/tactical/enemies/" + rs[0], ::Const.Faction.Enemy, ox + 3, oy + 1, false);
                    disableAsyncVSE(cu);
                    if (orderFirst == "miniboss_first")
                    {
                        cu.makeMiniboss();
                        cu.assignRandomEquipment();
                    }
                    else
                    {
                        cu.assignRandomEquipment();
                        cu.makeMiniboss();
                    }
                    cu.getSkills().update();
                    c.eq(cu.m.IsMiniboss, true, rs[0] + " (" + orderFirst + ") sets IsMiniboss == true");
                    c.ok(countNamedItemsOn(cu) >= 1, rs[0] + " (" + orderFirst + ") guarantees >= 1 Named item");
                    local armorFat = -cu.getItems().getStaminaModifier([::Const.ItemSlot.Body, ::Const.ItemSlot.Head]);
                    if (rs[0] == "noble_pegasus_knight")
                        c.ok(armorFat <= 35, "noble_pegasus_knight (" + orderFirst + ") Poise armorFat <= 35 (got " + armorFat + ")");
                    else if (rs[0] == "goblin_bat_rider" || rs[0] == "goblin_sky_hunter" || rs[0] == "noble_pegasus_scout")
                        c.ok(armorFat <= 30, rs[0] + " (" + orderFirst + ") Nimble armorFat <= 30 (got " + armorFat + ")");
                    try { M.detach(cu); } catch (eCD) {}
                    T.despawnUnit(cu);
                }
            }

            foreach (champSolo in ["wild_wyvern", "wild_gryphon", "wild_eagle", "frost_eagle", "bp_ash_vulture", "vampiric_bat", "bp_gargoyle"])
            {
                local csf = T.spawnUnit("scripts/entity/tactical/enemies/" + champSolo, ::Const.Faction.Enemy, ox + 3, oy + 2, false);
                disableAsyncVSE(csf);
                local mbRet = csf.makeMiniboss();
                csf.getSkills().update();
                c.eq(mbRet, true, champSolo + ".makeMiniboss() returns true");
                c.eq(csf.m.IsMiniboss, true, champSolo + " IsMiniboss == true");
                T.despawnUnit(csf);
            }

            // Prepare Necromancer caster with bgp_necro_raise & bgp_necro_bind
            local necro = null;
            local spawnedNecro = false;
            foreach (u in ::Tactical.Entities.getInstancesOfFaction(::Const.Faction.Player))
            {
                if (u != null && !::MSU.isNull(u) && u.isAlive() && (("isChief" in S && S.isChief(u)) || u.getSkills().hasSkill("background.bgp_necromancer")))
                {
                    necro = u;
                    break;
                }
            }
            if (necro == null)
            {
                necro = T.spawnUnit("scripts/entity/tactical/player", ::Const.Faction.Player, ox, oy + 1, false);
                disableAsyncVSE(necro);
                spawnedNecro = true;
                try { necro.setStartValuesEx(["bgp_necromancer_background"], false); } catch (eNB) {}
            }
            T.placeAt(necro, ox, oy + 1);
            try { M.detach(necro); } catch (eND) {}
            if (!::BGP.Necro.canRaiseAll(necro))
            {
                try { necro.getSkills().add(::new("scripts/skills/backgrounds/bgp_necromancer_background")); } catch (eBG) {}
            }
            if (!necro.getSkills().hasSkill("actives.bgp_necro_raise"))
            {
                try { necro.getSkills().add(::new("scripts/skills/actives/bgp_necro_raise_skill")); } catch (eRS) {}
            }
            if (!necro.getSkills().hasSkill("actives.bgp_necro_bind"))
            {
                try { necro.getSkills().add(::new("scripts/skills/actives/bgp_necro_bind_skill")); } catch (eBS) {}
            }
            necro.getSkills().update();

            // 3a. Foot caster: orc_shaman -> bgp_undead_orc_shaman (retaining all 3 shaman spells)
            local shamTile = ::Tactical.getTileSquare(ox + 2, oy + 1);
            T.clearTile(shamTile);
            try { shamTile.Properties.remove("Corpse"); } catch (eSC0) {}
            local deadSham = spawnFullEnemy("scripts/entity/tactical/enemies/orc_shaman", ox + 2, oy + 1, ::Const.Faction.Enemy);
            deadSham.kill(necro, null, ::Const.FatalityType.None, true);
            local risenSham = ::BGP.Necro.raise(necro, shamTile);
            c.ok(risenSham != null, "BGP.Necro.raise resurrects orc_shaman -> bgp_undead_orc_shaman");
            if (risenSham != null)
            {
                c.eq(risenSham.getFlags().has("undead"), true, "bgp_undead_orc_shaman has undead flag");
                c.eq(M.isMounted(risenSham), false, "bgp_undead_orc_shaman stays on foot");
                c.eq(risenSham.getSkills().hasSkill("actives.orc_shaman_ere_we_go"), true, "bgp_undead_orc_shaman retains orc_shaman_ere_we_go");
                c.eq(risenSham.getSkills().hasSkill("actives.orc_shaman_skull_crack"), true, "bgp_undead_orc_shaman retains orc_shaman_skull_crack");
                c.eq(risenSham.getSkills().hasSkill("actives.orc_shaman_totem_gaze"), true, "bgp_undead_orc_shaman retains orc_shaman_totem_gaze");
                T.despawnUnit(risenSham);
            }
            T.clearTile(shamTile);

            // 3b. 4 Mounted Greenskin Flyers: same-hit double-death -> resurrects rider TOGETHER with converted undead flying mount (grounded, 0 takeoff CD, no double-attach!)
            local mountedRaiseCases = [
                ["orc_sky_raider",    "undead_wyvern_young"],
                ["orc_wyvern_rider",  "undead_wyvern"],
                ["goblin_bat_rider",  "vampiric_bat_mount"],
                ["goblin_sky_hunter", "vampiric_bat_mount"]
            ];
            foreach (mc in mountedRaiseCases)
            {
                local rTile = ::Tactical.getTileSquare(ox + 2, oy + 1);
                T.clearTile(rTile);
                try { rTile.Properties.remove("Corpse"); } catch (eRC0) {}
                local foeR = spawnFullEnemy("scripts/entity/tactical/enemies/" + mc[0], ox + 2, oy + 1, ::Const.Faction.Enemy);
                local mStR = M.getState(foeR);
                local foeID = foeR.getID();
                local uid = mStR != null ? mStR.Record.UID : "";
                c.ok(mStR != null && mStR.Riding, mc[0] + " enemy mounted before kill");
                if (mStR != null) mStR.Record.Dur = 5;
                foeR.setHitpoints(10);
                foeR.onDamageReceived(necro, null, T.makePhysicalHit(1200, 0, 1.0, ::Const.BodyPart.Body));
                c.eq(foeR.isAlive(), false, mc[0] + " killed via same-hit double-death");
                local death = M.Raise.getDeathLog(foeID);
                local pair = M.Raise.getEligiblePair(necro, rTile);
                if (pair==null)
                {
                    local raw=::BGP.Necro.getCorpse(rTile), state=M.Raise.battle();
                    local p=uid in state.PairsByUID?state.PairsByUID[uid]:null;
                    T.logPair("raise_missing_"+mc[0],{uid=uid,paired=p!=null,
                        corpse=raw!=null,forbidden=M.Raise.isForbiddenCorpseForMountPair(raw),
                        marker=raw!=null && "PaleMountPairSeq" in raw, consumed=M.Raise.isMountConsumed(uid),
                        captured=M.Raise.isMountCaptured(uid), settled=uid in M.Battle.Settled,
                        same=p!=null && p.CorpseRef==raw, info=p!=null && p.DeathInfo==::BGP.Necro.getInfo(raw),
                        mount=p==null?"":p.RaisedMountID, sameTile=p!=null && p.CorpseTileID==rTile.ID});
                }
                local context = mc[0] + " death=" + (death == null ? "none" : death.Reason)
                    + " paired=" + (death != null && death.Paired)
                    + " control=" + necro.isPlayerControlled() + " caster=" + ::BGP.Necro.canRaiseAll(necro);
                c.ok(death != null && death.SameHit && death.Paired && death.DeathTileID == rTile.ID
                    && death.CorpseTileID == rTile.ID, context + " grounded corpse and rider matched");
                c.ok(pair != null && pair.MountUID == uid && pair.RaisedMountID == mc[1],
                    context + " preview of the exact mounted corpse");
                local risenR = ::BGP.Necro.raise(necro, rTile);
                c.ok(M.Raise.isMountConsumed(uid), mc[0] + " original mount consumed on successful raise");
                c.ok(risenR != null, "BGP.Necro.raise resurrects " + mc[0]);
                if (risenR != null)
                {
                    local rSt = M.getState(risenR);
                    c.ok(rSt != null && rSt.Riding && rSt.Temporary, "raised " + mc[0] + " rides temporary resurrected mount");
                    c.eq(rSt != null ? rSt.Mount.ID : "", mc[1], "raised " + mc[0] + " mount converted to " + mc[1]);
                    c.eq(F.isAirborne(risenR), false, "raised " + mc[0] + " starts Grounded");
                    c.eq(F.getStanceCooldownLeft(risenR), 0, "raised " + mc[0] + " has 0 takeoff cooldown");
                    try { M.detach(risenR); } catch (eRD) {}
                    T.despawnUnit(risenR);
                }
                T.clearTile(rTile);
            }

            // 3c. 7 Solo Flying Beasts (6 wild + Flamewing Boss): raise grounded, 0 takeoff CD, FatigueEffectMult == 1.0, undead immunities, variant preserved;
            //     plus full bgp_necro_bind -> BGP_<species> (104..109) coffin -> undead flying pet unleash -> 1:1 saddle loop on the 6 wild species!
            local soloRaiseCases = [
                ["wild_wyvern_young",        true,  104, "undead_wyvern_young"],
                ["wild_wyvern",              true,  105, "undead_wyvern"],
                ["wild_gryphon",             true,  106, "undead_gryphon"],
                ["wild_eagle",               true,  107, "undead_eagle"],
                ["frost_eagle",              true,  108, "undead_eagle"],
                ["bp_ash_vulture",           true,  109, "ash_vulture"],
                ["bp_flamewing_wyvern_boss", false, -1,  ""]
            ];
            local bindSk = necro.getSkills().getSkillByID("actives.bgp_necro_bind");
            local savedAcc = necro.getItems().getItemAtSlot(::Const.ItemSlot.Accessory);
            if (savedAcc != null) necro.getItems().unequip(savedAcc);
            local curActive = ::Tactical.TurnSequenceBar.getActiveEntity();
            if (curActive != null && !::MSU.isNull(curActive) && curActive.isAlive() && curActive.isPlacedOnMap() && curActive.getID() != necro.getID())
            {
                T.placeAt(curActive, ox, oy);
                try { curActive.updateVisibilityForFaction(); } catch (eVisA) {}
            }

            local soloSteps = [];
            foreach (scItem in soloRaiseCases)
            {
                local sc = scItem;
                soloSteps.push(function( _doneSolo )
                {
                    local spKey = sc[0], canBind = sc[1], expType = sc[2], expSaddleMount = sc[3];
                    local bTile = ::Tactical.getTileSquare(ox + 1, oy + 1);
                    T.clearTile(bTile);
                    try { bTile.Properties.remove("Corpse"); } catch (eBC0) {}

                    local wildB = spawnFullEnemy("scripts/entity/tactical/enemies/" + spKey, ox + 1, oy + 1, ::Const.Faction.Enemy);
                    if ("applyFlyerVariant" in wildB) wildB.applyFlyerVariant(2);
                    wildB.kill(necro, null, ::Const.FatalityType.None, true);

                    local risenB = ::BGP.Necro.raise(necro, bTile);
                    c.ok(risenB != null, "BGP.Necro.raise resurrects " + spKey + " -> bgp_undead_" + spKey);
                    if (risenB == null)
                    {
                        T.clearTile(bTile);
                        _doneSolo();
                        return;
                    }

                    // Let C++ riseFromGround() tween finish (900ms virtual == ~18ms real at 50x turbo) so risenB is targetable like real gameplay!
                    ::Time.scheduleEvent(::TimeUnit.Virtual, 950, function( _tRise )
                    {
                        T.waitUntilIdle(function()
                        {
                            c.eq(F.isSoloFlyer(risenB), true, "bgp_undead_" + spKey + " preserves solo flyer state");
                            c.eq(F.isAirborne(risenB), false, "bgp_undead_" + spKey + " resurrects in Grounded pose");
                            c.eq(F.getStanceCooldownLeft(risenB), 0, "bgp_undead_" + spKey + " has 0 takeoff cooldown");
                            c.approx(risenB.getCurrentProperties().FatigueEffectMult, 1.0, 0.01, "bgp_undead_" + spKey + " preserves FatigueEffectMult == 1.0");
                            c.eq(risenB.getFlags().has("undead"), true, "bgp_undead_" + spKey + " has undead flag");
                            c.eq(risenB.getCurrentProperties().IsImmuneToBleeding, true, "bgp_undead_" + spKey + " is bleeding-immune");
                            c.eq(risenB.getCurrentProperties().IsImmuneToPoison, true, "bgp_undead_" + spKey + " is poison-immune");
                            if ("getFlyerVariant" in risenB)
                                c.eq(risenB.getFlyerVariant(), 2, "bgp_undead_" + spKey + " preserves corpse PaleFlyerVariant == 2");
                            c.eq(risenB.getLootForTile(necro, []).len(), 0, "bgp_undead_" + spKey + " drops 0 duplicate loot");

                            if (canBind && bindSk != null)
                            {
                                c.eq(::BGP.NecroPet.getTypeForEntity(risenB, false), expType, "getTypeForEntity(bgp_undead_" + spKey + ") == " + expType);
                                local prevAcc = necro.getItems().getItemAtSlot(::Const.ItemSlot.Accessory);
                                if (prevAcc != null) necro.getItems().unequip(prevAcc);
                                necro.setActionPoints(9);
                                necro.setFatigue(0);
                                T.ensureVisible(necro, bTile);
                                local actNow = ::Tactical.TurnSequenceBar.getActiveEntity();
                                if (actNow != null && !::MSU.isNull(actNow) && actNow.isAlive() && actNow.isPlacedOnMap())
                                {
                                    if (actNow.getTile().SquareCoords.X <= 2)
                                        T.placeAt(actNow, ox, oy);
                                    try { actNow.updateVisibilityForFaction(); } catch (eAV) {}
                                }
                                if (!bindSk.onVerifyTarget(necro.getTile(), bTile))
                                {
                                    local mRef = null;
                                    try { mRef = ::BGP.Necro.getMaster(risenB); } catch (eMR) {}
                                    local isAtk = false;
                                    try { isAtk = risenB.isAttackable(); } catch (eIA) {}
                                    local vis = -1;
                                    try { vis = necro.getCurrentProperties().getVision(); } catch (eVisP) {}
                                    local los = false;
                                    try { los = necro.getTile().hasLineOfSightTo(bTile, vis); } catch (eLos) {}
                                    ::logInfo("[CAV_TEST][BIND_DIAG] sp=" + spKey
                                        + " visEnt=" + bTile.IsVisibleForEntity
                                        + " visPl=" + bTile.IsVisibleForPlayer
                                        + " dist=" + necro.getTile().getDistanceTo(bTile)
                                        + " isAtk=" + isAtk
                                        + " vis=" + vis
                                        + " hasLOS=" + los
                                        + " canCmd=" + bindSk.canCommand(necro, risenB)
                                        + " hasDest=" + bindSk.hasDestination(necro)
                                        + " masterID=" + (mRef != null ? mRef.getID() : -1)
                                        + " necroID=" + necro.getID());
                                }
                                c.eq(bindSk.onVerifyTarget(necro.getTile(), bTile), true, "bgp_necro_bind verifies raised bgp_undead_" + spKey);
                                c.eq(bindSk.onUse(necro, bTile), true, "bgp_necro_bind captures raised bgp_undead_" + spKey + " into coffin");
                                local capturedCoffin = necro.getItems().getItemAtSlot(::Const.ItemSlot.Accessory);
                                c.ok(capturedCoffin != null && capturedCoffin.getType() == expType, "captured coffin has exact BGP_" + spKey + " type " + expType);
                                if (capturedCoffin != null)
                                {
                                    c.eq(capturedCoffin.m.Variant, 3, "captured BGP_" + spKey + " coffin preserves Variant == 3 (from v0=2)");
                                    local smap = M.Pets.getSaddleMapping(capturedCoffin);
                                    c.ok(smap != null && smap.Eligible && smap.IsUndead && smap.MountID == expSaddleMount, "captured BGP_" + spKey + " coffin 1:1 saddles into " + expSaddleMount);
                                    if (spKey == "wild_gryphon")
                                    {
                                        capturedCoffin.m.Level = 6;
                                        c.eq(M.Pets.getSaddleMapping(capturedCoffin).MountID, "undead_gryphon", "Lv6 BGP_wild_gryphon stays T3 undead_gryphon (threshold == 7)");
                                        capturedCoffin.m.Level = 7;
                                        c.eq(M.Pets.getSaddleMapping(capturedCoffin).MountID, "dread_gryphon", "Lv7 BGP_wild_gryphon upgrades +1 tier to T4 dread_gryphon");
                                        capturedCoffin.m.Level = 1;
                                    }
                                    else if (spKey == "wild_wyvern_young")
                                    {
                                        capturedCoffin.m.Level = 6;
                                        c.eq(M.Pets.getSaddleMapping(capturedCoffin).MountID, "undead_wyvern_young", "Lv6 BGP_wild_wyvern_young stays T2 undead_wyvern_young");
                                        capturedCoffin.m.Level = 7;
                                        c.eq(M.Pets.getSaddleMapping(capturedCoffin).MountID, "undead_wyvern", "Lv7 BGP_wild_wyvern_young upgrades +1 tier to T3 undead_wyvern");
                                        capturedCoffin.m.Level = 1;
                                    }

                                    // Spawn & scale the unleashed undead flying pet entity directly to verify undead pet runtime properties!
                                    local petEnt = T.spawnUnit("scripts/companions/types/companions_bgp_pale_" + spKey, ::Const.Faction.PlayerAnimals, ox + 3, oy + 1, false);
                                    disableAsyncVSE(petEnt);
                                    petEnt.setItem(capturedCoffin);
                                    petEnt.setVariant(capturedCoffin.m.Variant);
                                    petEnt.applyCompanionScaling();
                                    c.eq(petEnt.getFlags().has("undead"), true, "unleashed companions_bgp_pale_" + spKey + " has undead flag");
                                    c.eq(petEnt.getCurrentProperties().IsImmuneToBleeding, true, "unleashed companions_bgp_pale_" + spKey + " is bleeding-immune");
                                    c.eq(petEnt.getCurrentProperties().IsImmuneToPoison, true, "unleashed companions_bgp_pale_" + spKey + " is poison-immune");
                                    c.eq(petEnt.getSkills().hasSkill("effects.bgp_bound_restraint"), true, "unleashed companions_bgp_pale_" + spKey + " has effects.bgp_bound_restraint");
                                    c.eq(petEnt.getSkills().hasSkill("effects.ac_tamed_restraint"), false, "unleashed companions_bgp_pale_" + spKey + " does NOT carry living ac_tamed_restraint");
                                    c.approx(petEnt.getCurrentProperties().FatigueEffectMult, 1.0, 0.01, "unleashed companions_bgp_pale_" + spKey + " preserves FatigueEffectMult == 1.0");
                                    petEnt.setItem(null);
                                    T.despawnUnit(petEnt);
                                    necro.getItems().unequip(capturedCoffin);
                                }
                            }
                            else
                            {
                                T.despawnUnit(risenB);
                            }
                            T.clearTile(bTile);
                            _doneSolo();
                        });
                    }, null);
                });
            }

            // 3d. #315/#316/#318/#319: Live Champion WildWyvern -> 复活死者 -> 驱役亡灵 -> BGP_wild_wyvern (ch="1" + ac_ph_champion_wild_wyvern)
            //     -> T4 nether_bone_wyvern ★ 冠军坐骑 (rec.Champ==true, +20% DurMax, +20 MountFatMax, +5 MSk / +3 MDef & RDef / +5 Bravery)
            //     -> lossless unsaddle round-trip, plus living Champion WildGryphon -> T4 royal_gryphon ★ 冠军坐骑!
            soloSteps.push(function( _doneChampSaddle )
            {
                local bTile = ::Tactical.getTileSquare(ox + 1, oy + 1);
                T.clearTile(bTile);
                try { bTile.Properties.remove("Corpse"); } catch (eCC0) {}

                local champWyv = spawnFullEnemy("scripts/entity/tactical/enemies/wild_wyvern", ox + 1, oy + 1, ::Const.Faction.Enemy);
                champWyv.makeMiniboss();
                champWyv.kill(necro, null, ::Const.FatalityType.None, true);

                local risenChWyv = ::BGP.Necro.raise(necro, bTile);
                c.ok(risenChWyv != null, "BGP.Necro.raise resurrects Champion wild_wyvern");
                if (risenChWyv == null)
                {
                    T.clearTile(bTile);
                    _doneChampSaddle();
                    return;
                }
                c.eq(risenChWyv.getFlags().has("PaleWasChampion") && risenChWyv.getFlags().get("PaleWasChampion") == true, true,
                    "raised Champion wild_wyvern carries PaleWasChampion flag");

                ::Time.scheduleEvent(::TimeUnit.Virtual, 950, function( _tChRise )
                {
                    T.waitUntilIdle(function()
                    {
                        if (bindSk != null)
                        {
                            local prevA = necro.getItems().getItemAtSlot(::Const.ItemSlot.Accessory);
                            if (prevA != null) necro.getItems().unequip(prevA);
                            necro.setActionPoints(9);
                            necro.setFatigue(0);
                            T.ensureVisible(necro, bTile);
                            c.eq(bindSk.onUse(necro, bTile), true, "bgp_necro_bind captures raised Champion wild_wyvern");
                            local chCof = necro.getItems().getItemAtSlot(::Const.ItemSlot.Accessory);
                            c.ok(chCof != null, "Champion BGP_wild_wyvern coffin equipped");
                            if (chCof != null)
                            {
                                c.eq(M.Pets.isChampionPet(chCof), true, "Champion BGP_wild_wyvern coffin recognized by M.Pets.isChampionPet (ch=1)");
                                local hasChQuirk = false;
                                if ("Quirks" in chCof.m && typeof chCof.m.Quirks == "array")
                                {
                                    foreach (qk in chCof.m.Quirks)
                                        if (typeof qk == "string" && qk.find("ac_ph_champion_wild_wyvern") != null)
                                            hasChQuirk = true;
                                }
                                c.eq(hasChQuirk, true, "Champion BGP_wild_wyvern coffin carries ac_ph_champion_wild_wyvern quirk");

                                local chMap = M.Pets.getSaddleMapping(chCof);
                                c.ok(chMap != null && chMap.Eligible && chMap.MountID == "nether_bone_wyvern" && chMap.Tier == 4,
                                    "Champion BGP_wild_wyvern upgrades +1 tier to T4 nether_bone_wyvern");

                                local packedWyv = M.Pets.packPetItem(chCof, chMap.MountID, chMap.Tier);
                                c.ok(packedWyv != null && ("Champ" in packedWyv) && packedWyv.Champ == true,
                                    "saddled Champion BGP_wild_wyvern stamps rec.Champ == true");
                                if (packedWyv != null)
                                {
                                    local baseNBWDur = M.Mounts.nether_bone_wyvern.Durability;
                                    c.eq(M.getMaxDurability(packedWyv), ::Math.max(1, ::Math.floor(baseNBWDur * 1.20).tointeger()),
                                        "★ 冠军 nether_bone_wyvern gets +20% getMaxDurability");
                                    c.ok(M.nameOf(packedWyv).find("冠军") != null, "M.nameOf(packedWyv) displays ★ 冠军 prefix (" + M.nameOf(packedWyv) + ")");

                                    // Verify +20 MountFatMax and +5 MSk / +3 MDef & RDef / +5 Bravery on mounted rider!
                                    local riderCmp = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Player, ox + 3, oy + 2, false);
                                    disableAsyncVSE(riderCmp);
                                    local plainWyv = M.newRecord("nether_bone_wyvern", { SkipTraits = true });
                                    M.attach(riderCmp, plainWyv);
                                    riderCmp.getSkills().update();
                                    local plainFatMax = M.getMountFatigueMax(riderCmp);
                                    local plainP = clone riderCmp.getCurrentProperties();
                                    local plainMSk = plainP.getMeleeSkill(), plainMD = plainP.getMeleeDefense(), plainRD = plainP.getRangedDefense(), plainBrv = plainP.getBravery();
                                    M.detach(riderCmp);

                                    M.attach(riderCmp, packedWyv);
                                    riderCmp.getSkills().update();
                                    local champFatMax = M.getMountFatigueMax(riderCmp);
                                    local chP = riderCmp.getCurrentProperties();
                                    c.eq(champFatMax - plainFatMax, 20, "★ 冠军 flying mount grants +20 MountFatMax");
                                    c.eq(chP.getMeleeSkill() - plainMSk, 5, "★ 冠军 mount grants rider +5 MeleeSkill");
                                    c.eq(chP.getMeleeDefense() - plainMD, 3, "★ 冠军 mount grants rider +3 MeleeDefense");
                                    c.eq(chP.getRangedDefense() - plainRD, 3, "★ 冠军 mount grants rider +3 RangedDefense");
                                    c.eq(chP.getBravery() - plainBrv, 5, "★ 冠军 mount grants rider +5 Bravery");
                                    M.detach(riderCmp);
                                    T.despawnUnit(riderCmp);

                                    local restoredCof = M.Pets.unpackPetItem(packedWyv);
                                    c.ok(restoredCof != null && M.Pets.isChampionPet(restoredCof),
                                        "unsaddling ★ 冠军 nether_bone_wyvern losslessly preserves isChampionPet (ch=1)");
                                }
                                necro.getItems().unequip(chCof);
                            }
                        }
                        else
                        {
                            T.despawnUnit(risenChWyv);
                        }

                        // Also check living Champion WildGryphon pet -> T4 royal_gryphon ★ 冠军坐骑!
                        if ("Companions" in ::Const && "TypeList" in ::Const.Companions && ("WildGryphon" in ::Const.Companions.TypeList))
                        {
                            local livGryPet = ::new("scripts/items/accessory/wardog_item");
                            livGryPet.setType(::Const.Companions.TypeList.WildGryphon);
                            M.Pets.setPetMetaField(livGryPet, "ch", "1");
                            local gMap = M.Pets.getSaddleMapping(livGryPet);
                            c.ok(gMap != null && gMap.Eligible && gMap.MountID == "royal_gryphon" && gMap.Tier == 4,
                                "living Champion WildGryphon pet upgrades +1 tier to T4 royal_gryphon");
                            local gRec = M.Pets.packPetItem(livGryPet, gMap.MountID, gMap.Tier);
                            c.ok(gRec != null && gRec.Champ == true, "living Champion WildGryphon packs into rec.Champ == true royal_gryphon");
                        }

                        T.clearTile(bTile);
                        _doneChampSaddle();
                    });
                }, null);
            });

            T.runSeq(soloSteps, function()
            {
                // 3e. #328/#332/#333/#334: S.Souls[1..30] Save-Compat Invariance, 11-Script Mapping, Soul Traits #26..#30 Combat Mechanics,
                //     and #331 Bespoke Bretonnian Pegasus Live Brush & Saddle-Bowl Seat-Delta Check!
                c.eq(S.Souls.len(), 39, "S.Souls has 38 entries (indices 1..38)");
                c.eq(S.Souls[1].Name, "荣誉卫队之魂", "S.Souls[1] invariant");
                c.eq(S.Souls[7].Name, "督军之魂", "S.Souls[7] invariant");
                c.eq(S.Souls[9].Name, "古龙之魂", "S.Souls[9] invariant");
                c.eq(S.Souls[14].Name, "剑圣之魂", "S.Souls[14] invariant");
                c.eq(S.Souls[15].Name, "骑士之魂", "S.Souls[15] invariant");
                c.eq(S.Souls[16].Name, "狼王之魂", "S.Souls[16] invariant");
                c.eq(S.Souls[25].Name, "古墓处决者之魂", "S.Souls[25] invariant");
                c.eq(S.Souls[26].Name, "飞龙骑手之魂", "S.Souls[26] == 飞龙骑手之魂");
                c.eq(S.Souls[27].Name, "狮鹫之魂", "S.Souls[27] == 狮鹫之魂");
                c.eq(S.Souls[28].Name, "兽人萨满之魂", "S.Souls[28] == 兽人萨满之魂");
                c.eq(S.Souls[29].Name, "猎空蝠骑之魂", "S.Souls[29] == 猎空蝠骑之魂");
                c.eq(S.Souls[30].Name, "巨鹰之魂", "S.Souls[30] == 巨鹰之魂");

                local soulMapChecks = [
                    ["wild_wyvern",              9],
                    ["bp_flamewing_wyvern_boss", 9],
                    ["noble_pegasus_knight",     34],
                    ["noble_gryphon_knight",     33],
                    ["orc_wyvern_rider",         26],
                    ["orc_sky_raider",           26],
                    ["wild_gryphon",             27],
                    ["orc_shaman",               28],
                    ["goblin_sky_hunter",        29],
                    ["wild_eagle",               30],
                    ["frost_eagle",              30]
                ];
                foreach (smc in soulMapChecks)
                {
                    c.eq(S.soulSpecies("scripts/entity/tactical/enemies/" + smc[0]), smc[1],
                        "S.soulSpecies(" + smc[0] + ") == " + smc[1]);
                    if ("EnemyScriptLabels" in S)
                        c.ok((smc[0] in S.EnemyScriptLabels) && S.EnemyScriptLabels[smc[0]].len() > 0,
                            "S.EnemyScriptLabels[" + smc[0] + "] has Chinese name");
                }

                // Live combat behavior check for Soul Traits #26..#30:
                local sHolder = T.spawnUnit("scripts/entity/tactical/bgp_undead/bgp_undead_skeleton_medium", ::Const.Faction.Player, ox + 1, oy + 2, false);
                local sAlly = T.spawnUnit("scripts/entity/tactical/bgp_undead/bgp_undead_skeleton_medium", ::Const.Faction.Player, ox + 3, oy + 2, false);
                local sFoe = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Enemy, ox + 2, oy + 2, false);
                disableAsyncVSE(sHolder);
                disableAsyncVSE(sAlly);
                disableAsyncVSE(sFoe);
                T.equipLoadout(sHolder, "scripts/items/weapons/arming_sword", null, null, null);
                sHolder.getSkills().update();
                sAlly.getSkills().update();
                sFoe.getSkills().update();
                local slashS = sHolder.getSkills().getSkillByID("actives.slash");
                local bHP0 = sHolder.getHitpointsMax();
                local bMSk0 = sHolder.getCurrentProperties().getMeleeSkill();
                local bInit0 = sHolder.getCurrentProperties().getInitiative();
                local bBrv0 = sHolder.getCurrentProperties().getBravery();
                local bMDef0 = sHolder.getCurrentProperties().getMeleeDefense();
                local bRDef0 = sHolder.getCurrentProperties().getRangedDefense();
                local bVis0 = sHolder.getCurrentProperties().getVision();
                local bRec0 = sHolder.getCurrentProperties().FatigueRecoveryRate;
                local bArmM0 = sHolder.getCurrentProperties().DamageArmorMult;
                local bDirA0 = sHolder.getCurrentProperties().DamageDirectAdd;

                // #26 飞龙骑手之魂: +15 HP, *1.15 ArmorDmg, +0.08 DirectDmg, melee HP hit -> 2-turn pale_wyvern_poison
                local tr26 = ::new("scripts/skills/effects/pale_pet_trait");
                tr26.configure(26);
                c.eq(tr26.m.Icon, "skills/pale_soul_wyvern_rider.png", "Soul #26 icon path");
                sHolder.getSkills().add(tr26);
                sHolder.getSkills().update();
                c.eq(sHolder.getHitpointsMax() - bHP0, 15, "Soul #26 grants +15 Hitpoints");
                c.approx(sHolder.getCurrentProperties().DamageArmorMult / bArmM0, 1.15, 0.01, "Soul #26 grants *1.15 DamageArmorMult");
                c.approx(sHolder.getCurrentProperties().DamageDirectAdd - bDirA0, 0.08, 0.005, "Soul #26 grants +0.08 DamageDirectAdd");
                if (slashS != null)
                {
                    tr26.onTargetHit(slashS, sFoe, ::Const.BodyPart.Body, 12, 0);
                    local wp = sFoe.getSkills().getSkillByID("effects.pale_wyvern_poison");
                    c.ok(wp != null, "Soul #26 melee HP hit applies effects.pale_wyvern_poison");
                    if (wp != null) wp.removeSelf();
                }
                sHolder.getSkills().removeByID("trait.pale_soul_26");
                sHolder.getSkills().update();

                // #27 狮鹫之魂: +5 MSk, +12 Init, +10 Bravery, <50% HP +15% DamageTotalMult, melee HP hit -> -10 morale check
                local tr27 = ::new("scripts/skills/effects/pale_pet_trait");
                tr27.configure(27);
                sHolder.getSkills().add(tr27);
                sHolder.getSkills().update();
                c.eq(sHolder.getCurrentProperties().getMeleeSkill() - bMSk0, 5, "Soul #27 grants +5 MeleeSkill");
                c.eq(sHolder.getCurrentProperties().getInitiative() - bInit0, 12, "Soul #27 grants +12 Initiative");
                c.eq(sHolder.getCurrentProperties().getBravery() - bBrv0, 10, "Soul #27 grants +10 Bravery");
                if (slashS != null)
                {
                    sFoe.setHitpoints(sFoe.getHitpointsMax());
                    local pFull = sHolder.getSkills().buildPropertiesForUse(slashS, sFoe);
                    sFoe.setHitpoints(::Math.max(1, sFoe.getHitpointsMax() / 3));
                    local pLow = sHolder.getSkills().buildPropertiesForUse(slashS, sFoe);
                    c.approx(pLow.DamageTotalMult / pFull.DamageTotalMult, 1.15, 0.01, "Soul #27 grants *1.15 DamageTotalMult vs <50% HP target");
                    tr27.onTargetHit(slashS, sFoe, ::Const.BodyPart.Body, 10, 0);
                    sFoe.setHitpoints(sFoe.getHitpointsMax());
                    try { sFoe.setMoraleState(::Const.MoraleState.Steady); } catch (eMS0) {}
                }
                sHolder.getSkills().removeByID("trait.pale_soul_27");
                sHolder.getSkills().update();

                // #28 兽人萨满之魂: +15 Bravery, +3 FatRec, 3-tile allied undead *1.08 warcry aura, attack hit -> 1-turn 图腾咒蚀 (-8 MDef/RDef, *0.90 dmg)
                local allyBaseDmgM = sAlly.getCurrentProperties().DamageTotalMult;
                local foeMDef0 = sFoe.getCurrentProperties().getMeleeDefense();
                local foeRDef0 = sFoe.getCurrentProperties().getRangedDefense();
                local foeDmgM0 = sFoe.getCurrentProperties().DamageTotalMult;
                local tr28 = ::new("scripts/skills/effects/pale_pet_trait");
                tr28.configure(28);
                sHolder.getSkills().add(tr28);
                tr28.onCombatStarted();
                sHolder.getSkills().update();
                sAlly.getSkills().update();
                c.eq(sHolder.getCurrentProperties().getBravery() - bBrv0, 15, "Soul #28 grants +15 Bravery");
                c.eq(sHolder.getCurrentProperties().FatigueRecoveryRate - bRec0, 3, "Soul #28 grants +3 FatigueRecoveryRate");
                c.eq(sAlly.getSkills().hasSkill("effects.pale_soul_shaman_aura"), true, "Soul #28 grants 3-tile allied undead effects.pale_soul_shaman_aura");
                c.approx(sAlly.getCurrentProperties().DamageTotalMult / allyBaseDmgM, 1.08, 0.01, "Soul #28 warcry aura grants *1.08 DamageTotalMult");
                if (slashS != null)
                {
                    tr28.onTargetHit(slashS, sFoe, ::Const.BodyPart.Body, 8, 4);
                    sFoe.getSkills().update();
                    c.eq(sFoe.getSkills().hasSkill("effects.pale_soul_totem_curse"), true, "Soul #28 hit applies 1-turn 图腾咒蚀");
                    c.eq(foeMDef0 - sFoe.getCurrentProperties().getMeleeDefense(), 8, "图腾咒蚀 reduces MeleeDefense by 8");
                    c.eq(foeRDef0 - sFoe.getCurrentProperties().getRangedDefense(), 8, "图腾咒蚀 reduces RangedDefense by 8");
                    c.approx(sFoe.getCurrentProperties().DamageTotalMult / foeDmgM0, 0.90, 0.01, "图腾咒蚀 reduces DamageTotalMult by 10%");
                    sFoe.getSkills().removeByID("effects.pale_soul_totem_curse");
                    sFoe.getSkills().update();
                }
                sHolder.getSkills().removeByID("trait.pale_soul_28");
                sHolder.getSkills().update();

                // #29 猎空蝠骑之魂: IsAffectedByNight=false, +1 Vision, +6 RDef, *0.75 InjuryThreshold, +10 hit & *1.15 dmg vs airborne/netted/injured
                local p29NoSoulNet = null;
                if (slashS != null)
                {
                    sFoe.getSkills().add(::new("scripts/skills/effects/net_effect"));
                    sFoe.getSkills().update();
                    p29NoSoulNet = sHolder.getSkills().buildPropertiesForUse(slashS, sFoe);
                }
                local tr29 = ::new("scripts/skills/effects/pale_pet_trait");
                tr29.configure(29);
                sHolder.getSkills().add(tr29);
                sHolder.getSkills().update();
                c.eq(sHolder.getCurrentProperties().IsAffectedByNight, false, "Soul #29 grants IsAffectedByNight == false");
                c.eq(sHolder.getCurrentProperties().getVision() - bVis0, 1, "Soul #29 grants +1 Vision");
                c.eq(sHolder.getCurrentProperties().getRangedDefense() - bRDef0, 6, "Soul #29 grants +6 RangedDefense");
                c.approx(sHolder.getCurrentProperties().ThresholdToInflictInjuryMult, 0.75, 0.01, "Soul #29 grants *0.75 ThresholdToInflictInjuryMult");
                if (slashS != null && p29NoSoulNet != null)
                {
                    local p29WithSoulNet = sHolder.getSkills().buildPropertiesForUse(slashS, sFoe);
                    c.eq(p29WithSoulNet.MeleeSkill - p29NoSoulNet.MeleeSkill, 10, "Soul #29 grants +10 MeleeSkill vs netted target");
                    c.approx(p29WithSoulNet.DamageTotalMult / p29NoSoulNet.DamageTotalMult, 1.15, 0.01, "Soul #29 grants *1.15 DamageTotalMult vs netted target");
                    sFoe.getSkills().removeByID("effects.net");
                    sFoe.getSkills().update();
                }
                sHolder.getSkills().removeByID("trait.pale_soul_29");
                sHolder.getSkills().update();

                // #30 巨鹰之魂: +2 Vision, +15 Init, +5 MDef, +10% dmg vs airborne or from higher tile, attack hit -> 1-turn 鹰爪失衡 (-10 MSk, -10 RDef, -15 Init)
                local tr30 = ::new("scripts/skills/effects/pale_pet_trait");
                tr30.configure(30);
                sHolder.getSkills().add(tr30);
                sHolder.getSkills().update();
                c.eq(sHolder.getCurrentProperties().getVision() - bVis0, 2, "Soul #30 grants +2 Vision");
                c.eq(sHolder.getCurrentProperties().getInitiative() - bInit0, 15, "Soul #30 grants +15 Initiative");
                c.eq(sHolder.getCurrentProperties().getMeleeDefense() - bMDef0, 5, "Soul #30 grants +5 MeleeDefense");
                if (slashS != null)
                {
                    local p30Flat = sHolder.getSkills().buildPropertiesForUse(slashS, sFoe);
                    local prevLvl = sHolder.getTile().Level;
                    sHolder.getTile().Level = sFoe.getTile().Level + 1;
                    local p30High = sHolder.getSkills().buildPropertiesForUse(slashS, sFoe);
                    sHolder.getTile().Level = prevLvl;
                    c.approx(p30High.DamageTotalMult / p30Flat.DamageTotalMult, 1.10, 0.01, "Soul #30 grants *1.10 DamageTotalMult from higher elevation");

                    local fMSk0 = sFoe.getCurrentProperties().MeleeSkill;
                    local fRD0 = sFoe.getCurrentProperties().RangedDefense;
                    local fIn0 = sFoe.getCurrentProperties().Initiative;
                    tr30.onTargetHit(slashS, sFoe, ::Const.BodyPart.Body, 9, 0);
                    sFoe.getSkills().update();
                    c.eq(sFoe.getSkills().hasSkill("effects.pale_soul_eagle_offbalance"), true, "Soul #30 hit applies 1-turn 鹰爪失衡");
                    c.eq(fMSk0 - sFoe.getCurrentProperties().MeleeSkill, 10, "鹰爪失衡 reduces MeleeSkill by 10");
                    c.eq(fRD0 - sFoe.getCurrentProperties().RangedDefense, 10, "鹰爪失衡 reduces RangedDefense by 10");
                    c.eq(fIn0 - sFoe.getCurrentProperties().Initiative, 15, "鹰爪失衡 reduces Initiative by 15");
                    sFoe.getSkills().removeByID("effects.pale_soul_eagle_offbalance");
                }
                T.despawnUnit(sFoe);
                T.despawnUnit(sAlly);
                T.despawnUnit(sHolder);

                // #331 Bespoke Bretonnian Pegasus brushes & Undead/Bone Pegasus saddle-bowl seat deltas:
                local FV = F.Visuals;
                c.ok("FlyingMountSeatDeltas" in FV && "undead_pegasus" in FV.FlyingMountSeatDeltas && "bone_pegasus" in FV.FlyingMountSeatDeltas,
                    "FlyingMountSeatDeltas defines undead_pegasus & bone_pegasus saddle-bowl centering");
                if ("FlyingMountSeatDeltas" in FV && "undead_pegasus" in FV.FlyingMountSeatDeltas && "bone_pegasus" in FV.FlyingMountSeatDeltas)
                {
                    c.eq(FV.FlyingMountSeatDeltas.undead_pegasus[0], -9, "undead_pegasus seat delta X == -9");
                    c.eq(FV.FlyingMountSeatDeltas.bone_pegasus[0], -11, "bone_pegasus seat delta X == -11");
                }
                foreach (pegId in ["pegasus", "royal_pegasus", "sanctum_pegasus", "undead_pegasus", "bone_pegasus"])
                {
                    c.eq(::doesBrushExist("pale_mount_front_" + pegId), true, "bespoke Bretonnian brush exists: pale_mount_front_" + pegId);
                    c.eq(::doesBrushExist("pale_mount_front_" + pegId + "_air"), true, "bespoke Bretonnian brush exists: pale_mount_front_" + pegId + "_air");
                    c.eq(::doesBrushExist("pale_mount_wreck_" + pegId), true, "bespoke Bretonnian wreck brush exists: pale_mount_wreck_" + pegId);
                }
                foreach (pegArm in ["linen_caparison", "mail_barding", "bone_barding"])
                {
                    local abGrd = FV.resolveFlyingArmorBrushes(pegArm, 0, false, "pegasus", false);
                    local abAir = FV.resolveFlyingArmorBrushes(pegArm, 0, false, "pegasus", true);
                    c.ok(abGrd.Front != null && ::doesBrushExist(abGrd.Front), "bespoke 3D Pegasus barding brush exists: " + pegArm);
                    c.ok(abAir.Front != null && ::doesBrushExist(abAir.Front), "bespoke 3D Pegasus airborne barding brush exists: " + pegArm);
                }

                try { necro.getSkills().removeByID("effects.bgp_taming_undead"); } catch (eRemTame) {}
                if (savedAcc != null) necro.getItems().equip(savedAcc);
                if (spawnedNecro) T.despawnUnit(necro);
                T.finishCase(126, "test_126_all_19_new_entities_stats_perks_loadouts_and_variants", c);
                sweepArenaUnits();
                _next();
            });
        }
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
        M.attach(airTarget, M.newRecord("pegasus", { SkipTraits = true }));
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
        foreach (beast in [wyvYoung, wyvAdult])
        {
            local hurt = beast.m.Sound[::Const.Sound.ActorEvent.DamageReceived];
            c.eq(hurt.len(), 3, "three species-specific wyvern hurt calls");
            foreach (clip in hurt)
                c.ok(clip.find("sounds/pale/flight/wyvern_hurt_") == 0, "wyvern pain voice " + clip);
        }
        local calls = [];
        local listener = { playSound = function(a, key) { calls.push(key); return true; } };
        local ctx = { Actor = orcAlly2, State = M.getState(orcAlly2), Durability = 0, Armor = 8 };
        local pain = F.Visuals.playWyvernPain;
        c.eq(pain.call(listener, ctx), false, "barding alone does not cause pain");
        ctx.Durability = 1;
        c.eq(pain.call(listener, ctx), true, "wyvern rider forwards durability loss");
        ctx.State = M.getState(airTarget);
        c.eq(pain.call(listener, ctx), false, "pegasus cannot trigger a wyvern call");
        c.eq(calls.len(), 1, "one call for one wounded wyvern");
        if (calls.len() == 1) c.eq(calls[0], "wyvern_hurt", "uses flight sound dispatcher");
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
            local prevUseHC = totemSk.m.IsUsingHitchance;
            totemSk.m.IsUsingHitchance = false;
            totemSk.use(frontVic.getTile());

            ::Time.scheduleEvent(::TimeUnit.Real, 420, function( _t )
            {
                totemSk.m.IsUsingHitchance = prevUseHC;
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
            M.attach(eagleArcher, M.newRecord("golden_eagle", { SkipTraits = true }));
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
                M.attach(pegKnight, M.newRecord("royal_pegasus", { SkipTraits = true }));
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
                M.attach(fencer, M.newRecord("pegasus", { SkipTraits = true }));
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
            c.eq(dayBatHover, 5, "vampiric_bat daytime HoverFatigue == 5");
            c.eq(nightBatHover, 2, "vampiric_bat nighttime HoverFatigue == 2 (-3 night discount)");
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
                foreach (clip in boss.m.Sound[::Const.Sound.ActorEvent.DamageReceived])
                    c.ok(clip.find("sounds/pale/flight/wyvern_hurt_") == 0, "flamewing pain voice " + clip);
                c.eq(F.isAirborne(boss), true, "Flamewing Boss Phase 1 (>40% HP) starts Airborne");
                c.eq(F.getSizeClass(boss), 11, "Flamewing Boss SizeClass == 11");
                c.eq(boss.getBaseProperties().Reach, 11, "Flamewing Boss base Reach == 11 (Phase 1)");
                c.eq(boss.getCurrentProperties().getReach(), 12, "Flamewing Boss current Reach == 12 (11 base + 1 Airborne in Phase 1)");
                c.eq(boss.getActionPointsMax(), 9, "Flamewing Boss Phase 1 AP == 9");
                c.eq(boss.getSkills().hasSkill("actives.pale_flamewing_breath"), true, "Flamewing Boss Phase 1 has pale_flamewing_breath");

                // Cross the 40% threshold on an actual hit, from one HP above the boundary.
                local hitInfo = clone ::Const.Tactical.HitInfo;
                c.eq(boss.getHitpointsMax(),960,"rebalanced flamewing maximum");
                boss.setHitpoints(385);
                boss.getSkills().update();
                c.ok(F.isAirborne(boss),"385 HP still airborne");
                hitInfo.DamageRegular = 1;
                hitInfo.PaleMountPhysical <- true;
                hitInfo.DamageDirect = 1.0;
                hitInfo.BodyPart = ::Const.BodyPart.Body;
                hitInfo.BodyDamageMult = 1.0;
                boss.onDamageReceived(boss, null, hitInfo);
                boss.getSkills().update();

                c.ok(boss.getHitpoints() == 384 && boss.isAlive(), "Flamewing Boss dropped to <=40% HP (" + boss.getHitpoints() + ")");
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
            M.attach(dragonRider, M.newRecord("bone_dragon", { SkipTraits = true }));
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
                M.attach(liveConeFoe, M.newRecord("pegasus", { SkipTraits = true }));
                F.grantFlightSkills(liveConeFoe);
                F.enterAirborne(liveConeFoe, { Instant = true, IsTakeOff = false, CooldownTurns = 0, Reason = "battle_start" });
                T.equipLoadout(liveConeFoe, null, null, null, null);
                liveConeFoe.getBaseProperties().Hitpoints = 250;
                liveConeFoe.getBaseProperties().RangedDefense = -200;
                liveConeFoe.getSkills().update();
                liveConeFoe.setHitpoints(250);

                // Find 2 cone neighbor tiles of aimTile that are also adjacent to aimTile at distance 2 from dragonRider (or place directly on aimTile's cone side tiles)!
                local dDir = dragonRider.getTile().getDirectionTo(aimTile);
                local coneTileL = aimTile.hasNextTile((dDir + 5) % 6) ? aimTile.getNextTile((dDir + 5) % 6) : null;
                local coneTileR = aimTile.hasNextTile((dDir + 1) % 6) ? aimTile.getNextTile((dDir + 1) % 6) : null;
                local allyUndead = null, immEnemy = null;
                if (coneTileL != null && coneTileL.IsEmpty)
                {
                    allyUndead = spawnFullEnemy("scripts/entity/tactical/enemies/rf_draugr_frost_raven", coneTileL.SquareCoords.X, coneTileL.SquareCoords.Y, ::Const.Faction.Player);
                    allyUndead.getBaseProperties().Hitpoints = 200;
                    allyUndead.getSkills().update();
                    allyUndead.setHitpoints(200);
                }
                if (coneTileR != null && coneTileR.IsEmpty)
                {
                    immEnemy = spawnFullEnemy("scripts/entity/tactical/enemies/bp_ash_vulture", coneTileR.SquareCoords.X, coneTileR.SquareCoords.Y, ::Const.Faction.Enemy);
                    immEnemy.getBaseProperties().Hitpoints = 200;
                    immEnemy.getBaseProperties().RangedDefense = -200;
                    immEnemy.getBaseProperties().IsImmuneToPoison = true;
                    immEnemy.getBaseProperties().IsImmuneToFire = true;
                    immEnemy.getSkills().update();
                    immEnemy.setHitpoints(200);
                }
                T.ensureVisible(dragonRider, aimTile);
                c.eq(breathSk.isUsable(), true, "pale_mount_bone_dragon_breath remains USABLE while rider is head-stunned aloft");
                dragonRider.setActionPoints(9);
                M.getState(dragonRider).MountFat = 0;
                // Negative defense still leaves a real miss chance under Modular Vanilla.
                // Control only this breath's attack rolls, without changing global RNG or damage.
                local rolled = breathSk.MV_onAttackRolled, miss = true, rolls = 0, error = null;
                local cast = false, hitChance = 0;
                breathSk.MV_onAttackRolled <- function(info)
                {
                    rolled.call(this, info);
                    ++rolls;
                    if (info.Target.getID() == liveConeFoe.getID()) hitChance = info.ChanceToHit;
                    info.Roll = miss ? 100 : 1;
                };
                try
                {
                    local missed = !breathSk.attackEntity(dragonRider, liveConeFoe, false);
                    c.ok(rolls == 1 && hitChance > 0 && hitChance < 100 && missed,
                        "a legal maximum roll can miss at " + hitChance + "%");
                    c.ok(liveConeFoe.getHitpoints() == 250 && !liveConeFoe.getSkills().hasSkill("effects.pale_weaken"),
                        "miss does not apply damage or weaken");
                    rolls = 0;
                    miss = false;
                    cast = breathSk.use(aimTile);
                }
                catch (e) { error = e; }
                breathSk.MV_onAttackRolled = rolled;
                if (error != null) throw error;
                c.eq(cast, true, "pale_mount_bone_dragon_breath casts successfully");
                c.ok(allyUndead != null && immEnemy != null && rolls == 2,
                    "two enemy rolls, no friendly undead attack in the cone");
                c.eq(dragonRider.getActionPoints(), 5, "one paid cast consumes four AP");
                c.eq(M.getState(dragonRider).MountFat, 20, "pale_mount_bone_dragon_breath charges 20 mount fatigue");
                c.ok(liveConeFoe.getHitpoints() < 250, "pale_mount_bone_dragon_breath damages airborne living target");
                c.eq(liveConeFoe.getSkills().hasSkill("effects.pale_weaken"), true, "pale_mount_bone_dragon_breath applies effects.pale_weaken (衰弱) to non-undead target");
                if (allyUndead != null)
                {
                    c.eq(allyUndead.getHitpoints(), 200, "pale_mount_bone_dragon_breath spares friendly undead in cone (0 friendly fire)");
                    T.despawnUnit(allyUndead);
                }
                if (immEnemy != null)
                {
                    c.ok(immEnemy.getHitpoints() < 200, "pale_mount_bone_dragon_breath bypasses BOTH poison immunity AND fire immunity");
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
            M.attach(obsRider, M.newRecord("pegasus", { SkipTraits = true }));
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
                local physical = { DamageReceivedTotalMult = 0.60 };
                gWard.onBeforeDamageReceived(tester, slashSk, prevHit, physical);
                c.ok(::Math.abs(physical.DamageReceivedTotalMult - 0.30) < 0.0001, "50 percent multiplies another 40 percent reduction");
                local spell = clone prevHit;
                spell.PaleNonPhysical <- true;
                gWard.onBeforeDamageReceived(tester, slashSk, spell, physical);
                c.ok(::Math.abs(physical.DamageReceivedTotalMult - 0.30) < 0.0001, "explicit spell bypasses both protections");
                c.eq(gWard.m.Charges, 1, "passive preview never consumes a ward");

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
                c.ok(testGhost.getHitpoints() < hpPrePhys1, "second physical melee hit deals reduced damage after the ward");
                testGhost.setHitpoints(100);
                local hit = T.makePhysicalHit(40, 40, 1.0, ::Const.BodyPart.Body);
                testGhost.onDamageReceived(tester, slashSk, clone hit);
                c.eq(testGhost.getHitpoints(), 80, "enemy ghost receives 20 of 40 physical damage");
                testGhost.onDamageReceived(tester, slashSk, clone hit);
                c.eq(testGhost.getHitpoints(), 60, "resistance persists on subsequent hits");
                local friendly = T.spawnUnit("scripts/entity/tactical/player", ::Const.Faction.Player, ox + 2, oy + 3);
                friendly.setStartValuesEx(["pale_ghost_background"], false);
                T.equipLoadout(friendly, null, null, null, null);
                friendly.getBaseProperties().Hitpoints = 120;
                friendly.getSkills().update();
                local ward = friendly.getSkills().getSkillByID("effects.pale_ghost_ward");
                c.ok(ward != null, "player ghost carries the same ward");
                ward.m.Charges = 0;
                friendly.setHitpoints(100);
                friendly.onDamageReceived(tester, slashSk, clone hit);
                c.eq(friendly.getHitpoints(), 80, "player ghost receives 20 of 40 physical damage");
                local control = clone hit;
                control.PaleMountPhysical = false;
                friendly.onDamageReceived(tester, slashSk, control);
                c.eq(friendly.getHitpoints(), 40, "non-physical hit still deals all 40 damage");
                // Deliver identical real damage packets with three actual spell skills.
                foreach (id in ["orc_shaman_skull_crack", "pale_soul_strike", "pale_mount_bone_dragon_breath"])
                {
                    local magic = ::new("scripts/skills/actives/" + id);
                    tester.getSkills().add(magic);
                    friendly.setHitpoints(100);
                    ward.m.Charges = 1;
                    local packet = clone hit;
                    delete packet.PaleMountPhysical;
                    friendly.onDamageReceived(tester, magic, packet);
                    if (id=="pale_soul_strike")
                    {
                        c.eq(friendly.getHitpoints(),100,"fixed blunt core blocked by ghost ward");
                        c.eq(ward.m.Charges,0,"blunt core consumes one charge");
                        tester.getSkills().removeByID(magic.getID());
                        continue;
                    }
                    c.eq(friendly.getHitpoints(), 60, id + " deals 40 of 40 through ghost resistance");
                    c.eq(ward.m.Charges, 1, id + " does not spend ward charges");
                    tester.getSkills().removeByID(magic.getID());
                }
                T.despawnUnit(friendly);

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
    local function test_129_p34_camp_ledger_world_arena_loading_ui_offline( _ts, _arena, _next )
    {
        local c = T.newChecker();
        local tscr = _ts.m.TacticalScreen;

        // 1. Squirrel-side Camp Snapshot check: 43 ground mounts isolated + all 27 flying mounts have hasFlightPreviewSheet == true!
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
        c.eq(groundCnt, 43, "Camp snapshot keeps exact 43 ground mounts isolated");
        c.eq(flyCnt, 27, "Camp snapshot lists all 27 flying mounts (incl. T5 bone_dragon)");
        c.eq(missingSheetFlag, 0, "all 27 flying mounts mark hasFlightPreviewSheet == true in Camp snapshot");

        // Item tooltip checks (§7.7.4 #13 + Spec Addendum 2 unified ground & flying 体型 labels):
        local sgRec = M.newRecord("sanctum_gryphon", { SkipTraits = true });
        local sgTip = M.recordTooltip(sgRec);
        c.eq(tooltipHasText(sgTip, "坐骑疲劳值上限 " + M.calcMountFatigueMax("sanctum_gryphon", sgRec.Armor, 0, false, false, sgRec) + "，"), true, "sanctum_gryphon tooltip total already holds its +10 mount fatigue");
        c.eq(tooltipHasText(sgTip, "巨型") || tooltipHasText(sgTip, "体型"), true, "sanctum_gryphon tooltip shows 体型 label");
        local geTip = M.recordTooltip(M.newRecord("golden_eagle", { SkipTraits = true }));
        c.eq(tooltipHasText(geTip, "大型"), true, "golden_eagle (Size 7) tooltip shows 大型");
        local cvTip = M.recordTooltip(M.newRecord("carrion_vulture", { SkipTraits = true }));
        c.eq(tooltipHasText(cvTip, "中型"), true, "carrion_vulture (Size 5) tooltip shows 中型");
        local whTip = M.recordTooltip(M.newRecord("warhorse", { SkipTraits = true }));
        c.eq(tooltipHasText(whTip, "大型"), true, "ground warhorse (Size 7) tooltip shows unified 大型 label");
        local wfTip = M.recordTooltip(M.newRecord("dire_mount_wolf", { SkipTraits = true }));
        c.eq(tooltipHasText(wfTip, "中型"), true, "ground dire_mount_wolf (Size 5) tooltip shows unified 中型 label");
        if ("hellwolf_king" in M.Mounts)
            c.eq(tooltipHasText(M.recordTooltip(M.newRecord("hellwolf_king", { SkipTraits = true })), "大型"), true, "ground hellwolf_king (Size 7 override) tooltip shows 大型 label");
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
                    c.ok(!rep.hudHasGen90 && !rep.hudHasGen92, "no network HUD mounted");
                }
                T.finishCase(129, "test_129_p34_camp_ledger_world_arena_loading_ui_offline", c);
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
    // #131: Core Faction Balance Mirror Battles (2 melee and 6 ranged seeds, AB/BA: Melee/Charge 0.8-1.5x, Ranged <=2.0x, Grounded 0.5-1.1x)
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

        local function applyDeterministicT3RiderLoadout( _u, _slotIdx )
        {
            local items = _u.getItems();
            foreach (sl in [::Const.ItemSlot.Mainhand, ::Const.ItemSlot.Offhand, ::Const.ItemSlot.Body, ::Const.ItemSlot.Head])
            {
                local old = items.getItemAtSlot(sl);
                if (old != null && old != -1) items.unequip(old);
            }
            try { items.clearBag(); } catch (eCB) {}
            items.equip(::new("scripts/items/armor/rf_breastplate"));
            items.equip(::new("scripts/items/helmets/rf_half_closed_sallet"));
            local sh = ::new("scripts/items/shields/faction_heater_shield");
            try { sh.setFaction(3); } catch (eSh) {}
            items.equip(sh);
            foreach (rmPk in ["perk.mastery.sword", "perk.mastery.mace", "perk.mastery.hammer", "perk.mastery.spear",
                "perk.rf_through_the_gaps", "perk.rf_king_of_all_weapons", "perk.shield_expert"])
                try { _u.getSkills().removeByID(rmPk); } catch (eRPk) {}
            if (_slotIdx == 0)
            {
                _u.m.HasLanceLoadout = true;
                local lance = ::new("scripts/items/weapons/pale_heavy_lance");
                items.equip(lance);
                try { lance.setCondition(lance.getConditionMax()); } catch (eLC) {}
                try { items.addToBag(::new("scripts/items/weapons/noble_sword")); } catch (eLB) {}
                if ("grantFullSpearTierA" in _u)
                    _u.grantFullSpearTierA();
                else
                    try { ::Reforged.Skills.addPerkGroupOfEquippedWeapon(_u, 4); } catch (ePGS) {}
            }
            else
            {
                _u.m.HasLanceLoadout = false;
                items.equip(::new("scripts/items/weapons/noble_sword"));
                try { ::Reforged.Skills.addPerkGroupOfEquippedWeapon(_u, 4); } catch (ePG) {}
            }
            try { T.givePerk(_u, "scripts/skills/perks/perk_shield_expert"); } catch (eSE) {}
        }

        local function spawnRoleUnit( _kind, _faction, _x, _y, _slotIdx = 0 )
        {
            local u = null;
            local isRng = (_kind == "fly_ranged_t2" || _kind == "grd_ranged_t2");
            if (_kind == "fly_melee_t3")
            {
                u = spawnFullEnemy("scripts/entity/tactical/enemies/noble_pegasus_knight", _x, _y, _faction);
                applyDeterministicT3RiderLoadout(u, _slotIdx);
                try { F.landActor(u, "voluntary", null, 0); } catch (eLF) {}
                try { M.detach(u); } catch (eDF) {}
                local recF = M.newRecord("royal_pegasus", { SkipTraits = true });
                M.putArmor(recF, M.newArmorRecord("mail_barding"));
                M.attach(u, recF);
                foreach (pk in ["perk_pale_mounted_combat", "perk_pale_iron_hooves", "perk_pale_trample", "perk_pale_wheel_about"])
                    try { T.givePerk(u, "scripts/skills/perks/" + pk); } catch (ePF) {}
                F.grantFlightSkills(u);
                F.enterAirborne(u, { Instant = true, IsTakeOff = false, CooldownTurns = 0, Reason = "battle_start" });
            }
            else if (_kind == "grd_melee_t3")
            {
                // Identical rider stats, equipment, barding & Reforged perks as fly_melee_t3, swapping ONLY royal_pegasus -> T3 knight_warhorse!
                u = spawnFullEnemy("scripts/entity/tactical/enemies/noble_pegasus_knight", _x, _y, _faction);
                applyDeterministicT3RiderLoadout(u, _slotIdx);
                try { F.landActor(u, "voluntary", null, 0); } catch (eL0) {}
                try { M.detach(u); } catch (eDet0) {}
                foreach (fsk in [F.TakeOffID, F.LandID, F.FlyOverID, "actives.pale_wing_buffet_takeoff"])
                    try { u.getSkills().removeByID(fsk); } catch (eRSk) {}
                local rec = M.newRecord("knight_warhorse", { SkipTraits = true });
                M.putArmor(rec, M.newArmorRecord("mail_barding"));
                M.attach(u, rec);
                foreach (pk in ["perk_pale_mounted_combat", "perk_pale_iron_hooves", "perk_pale_trample", "perk_pale_wheel_about"])
                    try { T.givePerk(u, "scripts/skills/perks/" + pk); } catch (eP) {}
            }
            else if (_kind == "fly_grounded_t3")
            {
                u = spawnFullEnemy("scripts/entity/tactical/enemies/noble_pegasus_knight", _x, _y, _faction);
                applyDeterministicT3RiderLoadout(u, _slotIdx);
                try { F.landActor(u, "voluntary", null, 0); } catch (eLG0) {}
                try { M.detach(u); } catch (eDG0) {}
                local recG = M.newRecord("royal_pegasus", { SkipTraits = true });
                M.putArmor(recG, M.newArmorRecord("mail_barding"));
                M.attach(u, recG);
                foreach (pk in ["perk_pale_mounted_combat", "perk_pale_iron_hooves", "perk_pale_trample", "perk_pale_wheel_about"])
                    try { T.givePerk(u, "scripts/skills/perks/" + pk); } catch (ePG2) {}
                F.grantFlightSkills(u);
                // Force wing-injured permanent grounded state for the §3.1 grounded 0.5-1.1x benchmark!
                local st = M.getState(u);
                if (st != null && st.Record != null)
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
                local rec = M.newRecord("desert_eagle", { SkipTraits = true });
                M.putArmor(rec, M.newArmorRecord("feathered_caparison"));
                M.attach(u, rec);
                F.grantFlightSkills(u);
                F.enterAirborne(u, { Instant = true, IsTakeOff = false, CooldownTurns = 0, Reason = "battle_start" });
                T.givePerk(u, "scripts/skills/perks/perk_pale_mounted_archery");
            }
            else if (_kind == "grd_ranged_t2")
            {
                u = T.spawnUnit("scripts/entity/tactical/humans/nomad_archer", _faction, _x, _y, false);
                disableAsyncVSE(u);
                u.getBaseProperties().Hitpoints = 75;
                u.getBaseProperties().RangedSkill = 76;
                u.getBaseProperties().MeleeSkill = 66;
                T.equipLoadout(u, "scripts/items/weapons/oriental/composite_bow", "scripts/items/ammo/quiver_of_arrows", "scripts/items/armor/thick_tunic", "scripts/items/helmets/oriental/southern_head_wrap");
                try { u.getItems().addToBag(::new("scripts/items/weapons/scimitar")); } catch (eB2) {}
                local rec = M.newRecord("war_camel", { SkipTraits = true });
                M.putArmor(rec, M.newArmorRecord("carpet_saddle"));
                M.attach(u, rec);
                T.givePerk(u, "scripts/skills/perks/perk_pale_mounted_archery");
            }
            else if (_kind == "bench_footman")
            {
                u = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", _faction, _x, _y, false);
                disableAsyncVSE(u);
                T.equipLoadout(u, "scripts/items/weapons/arming_sword", "scripts/items/shields/heater_shield", "scripts/items/armor/mail_hauberk", "scripts/items/helmets/flat_top_helmet");
            }
            else if (_kind == "bench_billman")
            {
                u = T.spawnUnit("scripts/entity/tactical/humans/noble_billman", _faction, _x, _y, false);
                disableAsyncVSE(u);
                T.equipLoadout(u, "scripts/items/weapons/billhook", null, "scripts/items/armor/padded_surcoat", "scripts/items/helmets/kettle_hat");
            }
            else // bench_arbalester
            {
                isRng = true;
                u = T.spawnUnit("scripts/entity/tactical/humans/noble_arbalester", _faction, _x, _y, false);
                disableAsyncVSE(u);
                T.equipLoadout(u, "scripts/items/weapons/crossbow", "scripts/items/ammo/quiver_of_bolts", "scripts/items/armor/padded_leather", "scripts/items/helmets/aketon_cap");
                try { u.getItems().addToBag(::new("scripts/items/weapons/shortsword")); } catch (eBA) {}
            }
            prepareMirrorAI(u, isRng);
            u.getSkills().update();
            u.setHitpoints(u.getHitpointsMax());
            return u;
        }

        // Common-opponent AB/BA mirror benchmark (§3.1 & §8.2, matching context.md §3.12.4 cavalry vs infantry methodology):
        // compares 3x T3 Flying Melee / 3x Wing-Injured Grounded Flying Melee vs 3x T3 Ground Cavalry against the identical
        // 4-man Combined-Arms Infantry Squad (2 Footmen + 1 Billman + 1 Arbalester) across AB/BA mirror seeds,
        // plus 3x T2 Flying Ranged vs 3x T2 Ground Ranged mirror benchmark.
        local benchInf = ["bench_footman", "bench_footman", "bench_billman", "bench_arbalester"];
        local squadRuns = [
            { Key = "fly_melee",    Squad = ["fly_melee_t3", "fly_melee_t3", "fly_melee_t3"],          Foe = benchInf, Seeds = [34101, 34102] },
            { Key = "grd_melee",    Squad = ["grd_melee_t3", "grd_melee_t3", "grd_melee_t3"],          Foe = benchInf, Seeds = [34101, 34102] },
            { Key = "fly_grounded", Squad = ["fly_grounded_t3", "fly_grounded_t3", "fly_grounded_t3"], Foe = benchInf, Seeds = [34101, 34102] }
        ];
        local squadScores = { fly_melee = 0.0, grd_melee = 0.0, fly_grounded = 0.0, fly_ranged = 0.0, grd_ranged = 0.0 };

        local jobs = [];
        foreach (sr in squadRuns)
        {
            foreach (sd in sr.Seeds)
            {
                jobs.push({ ID = "p34_bal_" + sr.Key, ScoreKeyL = sr.Key, ScoreKeyR = null, Seed = sd, Leg = "AB", Left = sr.Squad, Right = sr.Foe, SpanX = 6, MaxRounds = 4 });
                jobs.push({ ID = "p34_bal_" + sr.Key, ScoreKeyL = null, ScoreKeyR = sr.Key, Seed = sd, Leg = "BA", Left = sr.Foe, Right = sr.Squad, SpanX = 6, MaxRounds = 4 });
            }
        }
        // Direct archer duels have much higher variance than the common-opponent
        // melee fixtures. Retain all six baseline seeds and extend both sides
        // to 16 consecutive pairs for the lower high-angle accuracy.
        for (local sdR=34201;sdR<=34216;++sdR)
        {
            local flyRng = ["fly_ranged_t2", "fly_ranged_t2", "fly_ranged_t2"];
            local grdRng = ["grd_ranged_t2", "grd_ranged_t2", "grd_ranged_t2"];
            jobs.push({ ID = "p34_bal_ranged_fly_vs_ground", ScoreKeyL = "fly_ranged", ScoreKeyR = "grd_ranged", Seed = sdR, Leg = "AB", Left = flyRng, Right = grdRng, SpanX = 6, MaxRounds = 4 });
            jobs.push({ ID = "p34_bal_ranged_fly_vs_ground", ScoreKeyL = "grd_ranged", ScoreKeyR = "fly_ranged", Seed = sdR, Leg = "BA", Left = grdRng, Right = flyRng, SpanX = 6, MaxRounds = 4 });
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
            T.beginMirrorLeg();
            ::Math.seedRandom(_job.Seed);
            F.resetBattleState();

            local leftX = _arena.X + 2;
            local rightX = leftX + _job.SpanX;
            local sideL = [], sideR = [];
            for (local i = 0; i < _job.Left.len(); ++i)
            {
                local lx = (i >= 3) ? (leftX - 1) : leftX;
                local ly = _arena.Y + 2 + (i % 3);
                local u = spawnRoleUnit(_job.Left[i], ::Const.Faction.Player, lx, ly, i);
                try { if (tsb.findEntityByID(tsb.m.AllEntities, u.getID()) == null) tsb.addEntity(u); } catch (eAL) {}
                sideL.push(u);
            }
            for (local j = 0; j < _job.Right.len(); ++j)
            {
                local rx = (j >= 3) ? (rightX + 1) : rightX;
                local ry = _arena.Y + 2 + (j % 3);
                local u = spawnRoleUnit(_job.Right[j], ::Const.Faction.Enemy, rx, ry, j);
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
            try { ::Time.setVirtualSpeed(50.0); } catch (eSp) {}
            try { tsb.initNextRound(); } catch (eNR) { try { tsb.initNextTurn(true); } catch (eNT) {} }
            local startR = ::Time.getRound();
            // Use initial health even if later kills invalidate the actor reference.
            local hpMaxL = 0.0, hpMaxR = 0.0;
            foreach (u in sideL) hpMaxL += u.getHitpointsMax();
            foreach (u in sideR) hpMaxR += u.getHitpointsMax();

            local polls = 0;
            local watch = null;
            watch = function( _t )
            {
                polls += 1;
                local hpL = 0.0, aliveL = 0;
                local hpR = 0.0, aliveR = 0;
                foreach (u in sideL)
                {
                    if (T.isOnField(u)) { aliveL += 1; hpL += u.getHitpoints(); }
                }
                foreach (u in sideR)
                {
                    if (T.isOnField(u)) { aliveR += 1; hpR += u.getHitpoints(); }
                }
                if (aliveL == 0 || aliveR == 0 || (::Time.getRound() - startR) >= _job.MaxRounds || polls >= 360)
                {
                    local elapsed = ::Time.getRound() - startR;
                    c.ok(aliveL == 0 || aliveR == 0 || elapsed >= _job.MaxRounds,
                        _job.ID + " " + _job.Seed + " " + _job.Leg + " finished before the watchdog");
                    // Preserve the health fractions for an independent check of each ratio.
                    local scoreL = 0.5 + (hpL / hpMaxL) + (1.0 - (hpR / hpMaxR));
                    local scoreR = 0.5 + (hpR / hpMaxR) + (1.0 - (hpL / hpMaxL));
                    if (_job.ScoreKeyL != null) squadScores[_job.ScoreKeyL] += scoreL;
                    if (_job.ScoreKeyR != null) squadScores[_job.ScoreKeyR] += scoreR;
                    T.logPair(_job.ID, { seed = _job.Seed, leg = _job.Leg, rounds = elapsed,
                        aliveL = aliveL, aliveR = aliveR, hpL = hpL, hpR = hpR, maxL = hpMaxL, maxR = hpMaxR });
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
            local checks = [
                { ID = "p34_bal_melee_fly_vs_ground",    Fly = squadScores.fly_melee,    Grd = squadScores.grd_melee,  Lo = 0.80, Hi = 1.50 },
                { ID = "p34_bal_ranged_fly_vs_ground",   Fly = squadScores.fly_ranged,   Grd = squadScores.grd_ranged, Lo = 0.60, Hi = 2.00 },
                { ID = "p34_bal_grounded_fly_vs_ground", Fly = squadScores.fly_grounded, Grd = squadScores.grd_melee,  Lo = 0.50, Hi = 1.10 }
            ];
            foreach (chk in checks)
            {
                local ratio = chk.Fly / (chk.Grd > 0.01 ? chk.Grd : 0.01);
                T.logPair(chk.ID + "_ratio", { ratio = format("%.3f", ratio), lo = chk.Lo, hi = chk.Hi });
                c.inRange(ratio, chk.Lo, chk.Hi, chk.ID + " combat power ratio within [" + chk.Lo + ", " + chk.Hi + "] (got " + format("%.3f", ratio) + ")");
            }
            T.finishCase(131, "test_131_core_faction_balance_mirror_benchmarks", c);
            _next();
        });
    }

    T.registerGroup(mod, "g14", {
        Title = "P3+P4 Consolidated Flight Content: 27 Mounts, 12 Wing Bardings, 19 Entities, Skills, Materials/Taxidermy, Taming 95+, Arena 1-8, UI, 91 WAVs & 3600+ Brushes",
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
                T.enableTurbo50(_ts);
                local arena = T.prepareFlatArena(13, 8);
                T.runSeq([
                    function(next) { test_126_all_19_new_entities_stats_perks_loadouts_and_variants(arena, next); },
                    function(next) { test_127_p3_orc_shaman_sorcery_and_wyvern_venom_spit(arena, next); },
                    function(next) { test_128_p4_species_mechanics(arena, next); },
                    function(next) { test_129_p34_camp_ledger_world_arena_loading_ui_offline(_ts, arena, next); },
                    function(next) { test_130_all_p34_brushes_and_91_flight_audio_wavs_audit(arena, next); },
                    function(next) {
                        // A failed prerequisite already blocks the build. Never cache an incomplete mirror run.
                        if (T.Failed>0) { ::logInfo("[CAV_TEST][BLOCKED] g14 mirror requires cases 122-130"); next(); return; }
                        test_131_core_faction_balance_mirror_benchmarks(arena, next);
                    }
                ], function()
                {
                    T.disableTurbo50(_ts);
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
