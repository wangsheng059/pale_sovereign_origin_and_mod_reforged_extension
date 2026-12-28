// Cavalry Test Group G13: V4.0 Flight Phase P2 Live Plan B (`plan_b_server.exe --standard-budget`, `flight1`) Verification (§7.6 & §8.2 P2).
// Covers #119..#121 against a live `plan_b_server.exe` sidecar on http://127.0.0.1:18765:
//   #119: Live Client (`enumerateLiveLegalActions`) vs Rust (`table2_rust_pre_prune`) 1:1 Legal Action Parity across 4 live flight boards
//         (1-tile & 2-tile `actives.pale_pass_under`, `actives.throw_net` / `bag:throw_net` vs normal airborne & SizeClass >= 9 giant exclusion,
//          cross-layer melee & `bag:disarm` block, cross-obstacle ranged LOS vs airborne + ground LOS blocked, ground-only fire bomb vs airborne acid/daze).
//   #120: 3 seeds x 3 enemy formations = 9 paired same-seed live battles (18 legs: Plan A vs Plan B at `--standard-budget` 500ms, BBFusion affixes off):
//         verifies `planBCalls == 0` on every Plan A leg, `planBCalls > 0 && planBHits > 0 && planBTimeouts == 0` on every Plan B leg,
//         `totalPlanBTimeouts == 0`, and `planBWins >= planAWins`!
//   #121: Non-flight pure-ground board regression & latency check (0 `PASS_UNDER_KIND` candidates, deterministic same-seed output, healthy standard-budget latency).

local mod = ::Hooks.register("z_tmp_cavalry_test_g13", "1.0.0", "Cavalry Test Group G13 Plan B Flight Live");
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

// Must hook TacticalScreen at top-level BEFORE root_state.onInitUI() instantiates TacticalScreen!
mod.hook("scripts/ui/screens/tactical/tactical_screen", function(q)
{
    q.onCavTestPlanBParityResult <- function( _report )
    {
        if ("CavTest" in ::getroottable())
            ::CavTest.LastPlanBParityReport <- _report;
    };
});

mod.queue([">mod_msu", ">mod_local_rules", ">mod_modular_vanilla", ">mod_reforged", ">mod_pale_sovereign"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest;
    local S = ::PaleSovereign;
    local M = S.Mounts;
    local F = S.Flight;
    local AI = M.AI;
    local PF = ::BGP.Autopilot.Frontline;

    local G13 = {
        AddedFamilies = [],
        AddedMounts = [],
        AddedArmors = [],
        AddedRaiseKeys = [],
        AnchorIDs = {},
        AnchorPlayer = null,
        AnchorEnemy = null,
        BenchActive = false,
        ForcePlanA = false,
        OrigGetRound = null,
        LegStartRawRound = 1,
        LegDamageP = 0,
        LegDamageE = 0
    };

    mod.hook("scripts/entity/tactical/actor", function(q)
    {
        if ("VSE_removeSpriteIfExists" in q)
        {
            q.VSE_removeSpriteIfExists = @(__original) function( _sprite, _delay = true, _setDirty = false )
            {
                if (::MSU.isNull(this) || !this.isPlacedOnMap())
                    return;
                return __original(_sprite, false, _setDirty);
            };
        }

        q.onDamageReceived = @(__original) function( _attacker, _skill, _hitInfo )
        {
            if (!G13.BenchActive)
                return __original(_attacker, _skill, _hitInfo);
            local preHP = this.getHitpoints();
            local preArm = this.getArmor(::Const.BodyPart.Body) + this.getArmor(::Const.BodyPart.Head);
            local ret = __original(_attacker, _skill, _hitInfo);
            local dmg = ::Math.max(0, preHP - ::Math.max(0, this.getHitpoints()))
                + ::Math.max(0, preArm - (this.getArmor(::Const.BodyPart.Body) + this.getArmor(::Const.BodyPart.Head)));
            if (_attacker != null && !::MSU.isNull(_attacker))
            {
                if (_attacker.isAlliedWith(::Const.Faction.Player))
                    G13.LegDamageP += dmg;
                else
                    G13.LegDamageE += dmg;
            }
            return ret;
        };
    });

    mod.hook("scripts/entity/tactical/tactical_entity_manager", function(q)
    {
        q.checkCombatFinished = @(__original) function( _forceFinish = false )
        {
            if (T.CombatActive && T.CombatLockEnd)
            {
                this.m.IsCombatFinished = false;
                return false;
            }
            return __original(_forceFinish);
        };
        if ("isCombatFinished" in q)
        {
            q.isCombatFinished = @(__original) function()
            {
                if (T.CombatActive && T.CombatLockEnd)
                    return false;
                return __original();
            };
        }
    });

    mod.hook("scripts/states/tactical_state", function(q)
    {
        q.onUpdate = @(__original) function()
        {
            if (G13.ForcePlanA)
                PF.Rollout.ServerOnline = false;
            __original();
            if (G13.ForcePlanA)
                PF.Rollout.ServerOnline = false;
            if (G13.BenchActive)
            {
                try { ::Time.setVirtualSpeed(60.0); } catch (eSpd) {}
            }
        };
    });

    local function disableAsyncVSE( _actor )
    {
        if (_actor == null)
            return;
        _actor.VSE_removeSpriteIfExists <- function( _sprite, _delay = true, _setDirty = false )
        {
            if (::MSU.isNull(this) || !this.isPlacedOnMap())
                return;
            if (this.hasSprite(_sprite))
            {
                this.removeSprite(_sprite);
                if (_setDirty)
                    this.setDirty(true);
            }
            if ("VSE_SpriteIDs" in this)
            {
                local idx = this.VSE_SpriteIDs.find(_sprite);
                if (idx != null)
                    this.VSE_SpriteIDs.remove(idx);
            }
        };
    }

    local function setFlightSettingInMemory( _id, _val )
    {
        local setting = S.MSU.ModSettings.getSetting(_id);
        setting.setPersistence(false);
        setting.set(_val);
    }

    local function installFlightTestPlaceholders()
    {
        local famDefs = [
            ["giant_bat", {
                Name = "巨蝠", Reach = 0, Share = 30, Initiative = 35, Light = "always", LimitWeight = true,
                MountFatMax = 76, MountFatRec = 14, IsFlying = true, SizeClass = 3,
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
                G13.AddedFamilies.push(pair[0]);
            }
        }

        local allFlyFams = ["giant_bat", "raptor", "pegasus", "wyvern", "gryphon"];
        local mountDefs = [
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
            ["test_fly_raptor", {
                Name = "测试三阶金雕", Family = "raptor", Tier = 3, Undead = false, Durability = 80,
                Value = 1200, Icon = "mounts/pale_mount_test_fly_light_70x70.png", IsFlying = true, SizeClass = 7
            }],
            ["test_fly_undead", {
                Name = "测试骸骨飞龙", Family = "wyvern", Tier = 3, Undead = true, Durability = 90,
                SkeletalPiercingResist = true, FireLossMult = ("UndeadFireMult" in M ? M.UndeadFireMult : 1.5),
                Value = 1400, Icon = "mounts/pale_mount_test_fly_heavy_70x70.png", IsFlying = true, SizeClass = 9
            }]
        ];
        foreach (pair in mountDefs)
        {
            if (!(pair[0] in M.Mounts))
            {
                M.registerMount(pair[0], pair[1]);
                G13.AddedMounts.push(pair[0]);
            }
        }

        if ("Raise" in M && M.Raise != null)
        {
            foreach (liveID in ["test_fly_light", "test_fly_medium", "test_fly_heavy", "test_fly_raptor"])
            {
                if (!(liveID in M.Raise.LivingToUndead))
                {
                    M.Raise.LivingToUndead[liveID] <- "test_fly_undead";
                    G13.AddedRaiseKeys.push(liveID);
                }
            }
        }

        local armorDefs = [
            ["test_wing_barding_light", {
                Name = "测试轻型翼甲", Families = allFlyFams, Class = "light", Armor = 45, MinTier = 1,
                IsWingArmor = true, Value = 350, Icon = "mounts/armor/pale_marmor_test_wing_barding_light.png"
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
                G13.AddedArmors.push(pair[0]);
            }
        }
    }

    local function cleanupFlightTestPlaceholders()
    {
        G13.BenchActive = false;
        G13.ForcePlanA = false;
        if (G13.OrigGetRound != null)
        {
            ::Time.getRound = G13.OrigGetRound;
            G13.OrigGetRound = null;
        }
        try { ::Time.setVirtualSpeed(1.0); } catch (eSpd) {}

        if ("Raise" in M && M.Raise != null)
        {
            foreach (rk in G13.AddedRaiseKeys)
                if (rk in M.Raise.LivingToUndead)
                    delete M.Raise.LivingToUndead[rk];
        }
        G13.AddedRaiseKeys.clear();

        foreach (aid in G13.AddedArmors)
            if (aid in M.Armors)
                delete M.Armors[aid];
        G13.AddedArmors.clear();

        foreach (mid in G13.AddedMounts)
            if (mid in M.Mounts)
                delete M.Mounts[mid];
        G13.AddedMounts.clear();

        foreach (fid in G13.AddedFamilies)
            if (fid in M.Families)
                delete M.Families[fid];
        G13.AddedFamilies.clear();

        F.ForceEnabled = null;
        setFlightSettingInMemory("PaleFlight_Enabled", true);
        F.resetBattleState();
    }

    local function attachEnemyAI( _unit, _isRanged = false )
    {
        disableAsyncVSE(_unit);
        local agent = _unit.getAIAgent();
        if (agent == null || agent.ClassName == "player_agent")
        {
            agent = ::new(_isRanged ? "scripts/ai/tactical/agents/military_ranged_agent" : "scripts/ai/tactical/agents/military_melee_agent");
            agent.removeBehavior(::Const.AI.Behavior.ID.Retreat);
            AI.ensureAgentBehavior(agent, false);
            agent.finalizeBehaviors();
            agent.setActor(_unit);
            _unit.setAIAgent(agent);
        }
        else
        {
            agent.removeBehavior(::Const.AI.Behavior.ID.Retreat);
            AI.ensureAgentBehavior(agent, true);
        }
        _unit.setActionPoints(_unit.getActionPointsMax());
        _unit.setFatigue(0);
        _unit.getSkills().update();
        try { agent.onTurnStarted(); } catch (eTS) {}
    }

    local function spawnEnemySoloFlyer( _key, _x, _y, _airborne = true )
    {
        local ent = T.spawnUnit("scripts/entity/tactical/enemies/direwolf", ::Const.Faction.Enemy, _x, _y, false);
        disableAsyncVSE(ent);
        local spec = F.SoloFlyerSpecs[_key];
        local opts = {
            SoloKey = _key,
            SizeClass = spec.Size,
            SelfWeight = spec.SelfWeight,
            FamilyID = spec.Family,
            WingBuffet = spec.WingBuffet
        };
        ent.m.PaleSoloFlyerKey <- _key;
        ent.m.PaleFlightBrush <- _key;
        if (ent.hasSprite("body") && ::doesBrushExist(_key))
            ent.getSprite("body").setBrush(_key);
        local bp = ent.getBaseProperties();
        if (spec.Size >= 9)
        {
            bp.Hitpoints = 185;
            bp.MeleeSkill = 76;
            bp.MeleeDefense = 14;
            bp.Stamina = 140;
        }
        else if (spec.Size >= 5)
        {
            bp.Hitpoints = 130;
            bp.MeleeSkill = 72;
            bp.MeleeDefense = 15;
            bp.Stamina = 130;
        }
        else
        {
            bp.Hitpoints = 95;
            bp.MeleeSkill = 70;
            bp.MeleeDefense = 18;
            bp.Stamina = 120;
        }
        F.setupSoloFlyer(ent, opts);
        ent.getSkills().update();
        ent.setHitpoints(ent.getHitpointsMax());
        if (_airborne)
            F.enterAirborne(ent, { Instant = true, IsTakeOff = false, CooldownTurns = 0, Reason = "battle_start" });
        else
            F.landActor(ent, "reset", null, 0);
        if ("Visuals" in F && F.Visuals != null && "refreshActor" in F.Visuals)
            F.Visuals.refreshActor(ent, true);
        attachEnemyAI(ent, false);
        return ent;
    }

    local function spawnRealP34Enemy( _script, _x, _y, _forceMountID = null, _forceArmorID = null )
    {
        local nobleFac = ::World.FactionManager.getFactionOfType(::Const.FactionType.NobleHouse).getID();
        local u = T.spawnUnit(_script, nobleFac, _x, _y, false);
        disableAsyncVSE(u);
        try { u.assignRandomEquipment(); } catch (eEq) {}
        u.setFaction(::Const.Faction.Enemy);
        try { u.onSpawned(); } catch (eSp) {}
        try { u.getSkills().onCombatStarted(); } catch (eCS) {}
        disableAsyncVSE(u);
        if (_forceMountID != null)
        {
            try { M.detach(u); } catch (eDet) {}
            local rec = M.newRecord(_forceMountID, { SkipTraits = true, Source = "test" });
            if (_forceArmorID != null && _forceArmorID != "" && (_forceArmorID in M.Armors))
                M.putArmor(rec, M.newArmorRecord(_forceArmorID));
            M.attach(u, rec);
            F.grantFlightSkills(u);
            F.enterAirborne(u, { Instant = true, IsTakeOff = false, CooldownTurns = 0, Reason = "battle_start" });
        }
        if ("Visuals" in F && F.Visuals != null && "refreshActor" in F.Visuals)
            F.Visuals.refreshActor(u, true);
        u.setHitpoints(u.getHitpointsMax());
        u.setFatigue(0);
        attachEnemyAI(u, false);
        return u;
    }

    local function spawnEnemyArchetype( _kind, _x, _y )
    {
        if (_kind == "p3_orc_shaman")
            return spawnRealP34Enemy("scripts/entity/tactical/enemies/orc_shaman", _x, _y);
        if (_kind == "p3_orc_sky_raider")
            return spawnRealP34Enemy("scripts/entity/tactical/enemies/orc_sky_raider", _x, _y);
        if (_kind == "p3_orc_wyvern_rider")
            return spawnRealP34Enemy("scripts/entity/tactical/enemies/orc_wyvern_rider", _x, _y);
        if (_kind == "p3_wild_wyvern_young")
            return spawnRealP34Enemy("scripts/entity/tactical/enemies/wild_wyvern_young", _x, _y);
        if (_kind == "p3_orc_young")
            return spawnRealP34Enemy("scripts/entity/tactical/enemies/orc_young", _x, _y);
        if (_kind == "p4_noble_pegasus_scout")
            return spawnRealP34Enemy("scripts/entity/tactical/enemies/noble_pegasus_scout", _x, _y);
        if (_kind == "p4_noble_pegasus_knight")
            return spawnRealP34Enemy("scripts/entity/tactical/enemies/noble_pegasus_knight", _x, _y);
        if (_kind == "p4_noble_gryphon_knight")
            return spawnRealP34Enemy("scripts/entity/tactical/enemies/noble_gryphon_knight", _x, _y);
        if (_kind == "p4_crusader_pegasus_paladin")
            return spawnRealP34Enemy("scripts/entity/tactical/humans/pale_crusader_paladin", _x, _y, "sanctum_pegasus", "mail_barding");
        if (_kind == "p4_crusader_pegasus_oath")
            return spawnRealP34Enemy("scripts/entity/tactical/humans/pale_crusader_oathbringer", _x, _y, "sanctum_pegasus", "linen_caparison");
        if (_kind == "p4_crusader_paladin_foot")
        {
            local cp = spawnRealP34Enemy("scripts/entity/tactical/humans/pale_crusader_paladin", _x, _y);
            try { M.detach(cp); } catch (eCP) {}
            return cp;
        }
        if (_kind == "p4_crusader_battle_monk")
        {
            local bm = spawnRealP34Enemy("scripts/entity/tactical/humans/pale_crusader_battle_monk", _x, _y);
            try { M.detach(bm); } catch (eBM) {}
            return bm;
        }
        if (_kind == "p4_crusader_witch_hunter")
        {
            local wh = spawnRealP34Enemy("scripts/entity/tactical/humans/pale_crusader_witch_hunter", _x, _y);
            try { M.detach(wh); } catch (eWH) {}
            return wh;
        }

        if (_kind == "solo_small")
            return spawnEnemySoloFlyer("pale_test_flyer_small", _x, _y, true);
        if (_kind == "solo_med")
            return spawnEnemySoloFlyer("pale_test_flyer_medium", _x, _y, true);
        if (_kind == "solo_large")
            return spawnEnemySoloFlyer("pale_test_flyer_large", _x, _y, true);

        local u = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Enemy, _x, _y, false);
        disableAsyncVSE(u);
        local bp = u.getBaseProperties();
        bp.Hitpoints = 88;
        bp.Stamina = 115;
        bp.Bravery = 70;
        bp.Initiative = 110;
        bp.MeleeSkill = 76;
        bp.RangedSkill = 74;
        bp.MeleeDefense = 16;
        bp.RangedDefense = 10;
        bp.ActionPoints = 9;

        if (_kind == "light_fly_skirmisher")
        {
            T.equipLoadout(u, "scripts/items/weapons/arming_sword", "scripts/items/shields/buckler_shield", "scripts/items/armor/mail_shirt", "scripts/items/helmets/nasal_helmet");
            T.setExactArmorWeight(u, 18);
            foreach (pk in ["perk_nimble", "perk_pale_mounted_combat", "perk_pale_wheel_about"])
                try { T.givePerk(u, "scripts/skills/perks/" + pk); } catch (eP) {}
            local rec = M.newRecord("test_fly_light", { SkipTraits = true, Source = "test" });
            M.putArmor(rec, M.newArmorRecord("test_wing_barding_light"));
            M.attach(u, rec);
            F.grantFlightSkills(u);
            F.enterAirborne(u, { Instant = true, IsTakeOff = false, CooldownTurns = 0, Reason = "battle_start" });
            attachEnemyAI(u, false);
        }
        else if (_kind == "light_fly_archer")
        {
            T.equipLoadout(u, "scripts/items/weapons/hunting_bow", "scripts/items/ammo/quiver_of_arrows", "scripts/items/armor/padded_leather", "scripts/items/helmets/aketon_cap");
            try { u.getItems().addToBag(::new("scripts/items/weapons/shortsword")); } catch (eB) {}
            T.setExactArmorWeight(u, 12);
            foreach (pk in ["perk_nimble", "perk_mastery_bow", "perk_pale_mounted_archery", "perk_pale_wheel_about"])
                try { T.givePerk(u, "scripts/skills/perks/" + pk); } catch (eP) {}
            local rec = M.newRecord("test_fly_raptor", { SkipTraits = true, Source = "test" });
            M.attach(u, rec);
            F.grantFlightSkills(u);
            F.enterAirborne(u, { Instant = true, IsTakeOff = false, CooldownTurns = 0, Reason = "battle_start" });
            attachEnemyAI(u, true);
        }
        else if (_kind == "heavy_fly_knight")
        {
            bp.Hitpoints = 100;
            bp.MeleeSkill = 82;
            bp.MeleeDefense = 20;
            T.equipLoadout(u, "scripts/items/weapons/winged_mace", "scripts/items/shields/heater_shield", "scripts/items/armor/coat_of_scales", "scripts/items/helmets/full_helm");
            foreach (pk in ["perk_battle_forged", "perk_pale_mounted_combat", "perk_pale_iron_hooves", "perk_pale_trample"])
                try { T.givePerk(u, "scripts/skills/perks/" + pk); } catch (eP) {}
            local rec = M.newRecord("test_fly_heavy", { SkipTraits = true, Source = "test" });
            M.putArmor(rec, M.newArmorRecord("test_wing_barding_heavy"));
            M.attach(u, rec);
            F.grantFlightSkills(u);
            F.enterAirborne(u, { Instant = true, IsTakeOff = false, CooldownTurns = 0, Reason = "battle_start" });
            attachEnemyAI(u, false);
        }
        else if (_kind == "heavy_fly_lancer")
        {
            bp.Hitpoints = 98;
            bp.MeleeSkill = 82;
            bp.MeleeDefense = 18;
            T.equipLoadout(u, "scripts/items/weapons/pale_heavy_lance", "scripts/items/shields/heater_shield", "scripts/items/armor/coat_of_scales", "scripts/items/helmets/full_helm");
            try { u.getItems().addToBag(::new("scripts/items/weapons/arming_sword")); } catch (eB2) {}
            foreach (pk in ["perk_battle_forged", "perk_pale_mounted_combat", "perk_pale_iron_hooves", "perk_pale_trample"])
                try { T.givePerk(u, "scripts/skills/perks/" + pk); } catch (eP) {}
            local rec = M.newRecord("test_fly_heavy", { SkipTraits = true, Source = "test" });
            M.putArmor(rec, M.newArmorRecord("test_wing_barding_heavy"));
            M.attach(u, rec);
            F.grantFlightSkills(u);
            F.enterAirborne(u, { Instant = true, IsTakeOff = false, CooldownTurns = 0, Reason = "battle_start" });
            attachEnemyAI(u, false);
        }
        else if (_kind == "enemy_inf_shield")
        {
            T.equipLoadout(u, "scripts/items/weapons/arming_sword", "scripts/items/shields/heater_shield", "scripts/items/armor/mail_hauberk", "scripts/items/helmets/nasal_helmet_with_mail");
            foreach (pk in ["perk_battle_forged", "perk_shield_expert", "perk_underdog"])
                try { T.givePerk(u, "scripts/skills/perks/" + pk); } catch (eP) {}
            attachEnemyAI(u, false);
        }
        else
        {
            T.equipLoadout(u, "scripts/items/weapons/billhook", null, "scripts/items/armor/mail_hauberk", "scripts/items/helmets/nasal_helmet");
            foreach (pk in ["perk_nimble", "perk_mastery_polearm"])
                try { T.givePerk(u, "scripts/skills/perks/" + pk); } catch (eP) {}
            attachEnemyAI(u, false);
        }
        if ("Visuals" in F && F.Visuals != null && "refreshActor" in F.Visuals)
            F.Visuals.refreshActor(u, true);
        u.setHitpoints(u.getHitpointsMax());
        u.setFatigue(0);
        return u;
    }

    local function spawnPlayerWalkingBro( _role, _x, _y )
    {
        local bro = T.spawnUnit("scripts/entity/tactical/player", ::Const.Faction.Player, _x, _y, false);
        disableAsyncVSE(bro);
        try { bro.setStartValuesEx(["sellsword_background"], false); } catch (eBg) {}
        bro.m.Level = 9;
        local bp = bro.getBaseProperties();
        bp.Hitpoints = 104;
        bp.Stamina = 132;
        bp.Bravery = 76;
        bp.Initiative = 112;
        bp.MeleeSkill = 88;
        bp.RangedSkill = 90;
        bp.MeleeDefense = 28;
        bp.RangedDefense = 16;
        bp.ActionPoints = 9;

        local items = bro.getItems();
        for (local bi = 0; bi < items.getUnlockedBagSlots(); ++bi)
        {
            local oldB = items.getItemAtBagSlot(bi);
            if (oldB != null && oldB != -1)
                items.removeFromBag(oldB);
        }

        if (_role == "spear_tank")
        {
            T.equipLoadout(bro, "scripts/items/weapons/fighting_spear", "scripts/items/shields/heater_shield", "scripts/items/armor/coat_of_scales", "scripts/items/helmets/closed_flat_top_helmet");
            items.addToBag(::new("scripts/items/tools/throwing_net"));
            foreach (pk in ["perk_battle_forged", "perk_brawny", "perk_mastery_spear", "perk_shield_expert", "perk_underdog", "perk_rotation", "perk_quick_hands", "perk_recover"])
                try { T.givePerk(bro, "scripts/skills/perks/" + pk); } catch (eP) {}
        }
        else if (_role == "sword_tank")
        {
            T.equipLoadout(bro, "scripts/items/weapons/noble_sword", "scripts/items/shields/heater_shield", "scripts/items/armor/coat_of_scales", "scripts/items/helmets/closed_flat_top_helmet");
            foreach (pk in ["perk_battle_forged", "perk_brawny", "perk_mastery_sword", "perk_shield_expert", "perk_underdog", "perk_indomitable", "perk_rotation", "perk_recover"])
                try { T.givePerk(bro, "scripts/skills/perks/" + pk); } catch (eP) {}
        }
        else if (_role == "greatsword_2h")
        {
            T.equipLoadout(bro, "scripts/items/weapons/greatsword", null, "scripts/items/armor/coat_of_plates", "scripts/items/helmets/full_helm");
            foreach (pk in ["perk_battle_forged", "perk_brawny", "perk_mastery_sword", "perk_reach_advantage", "perk_berserk", "perk_killing_frenzy", "perk_underdog"])
                try { T.givePerk(bro, "scripts/skills/perks/" + pk); } catch (eP) {}
        }
        else if (_role == "billhook_netter")
        {
            T.equipLoadout(bro, "scripts/items/weapons/billhook", null, "scripts/items/armor/mail_hauberk", "scripts/items/helmets/nasal_helmet_with_mail");
            items.addToBag(::new("scripts/items/tools/reinforced_throwing_net"));
            items.addToBag(::new("scripts/items/weapons/battle_whip"));
            foreach (pk in ["perk_nimble", "perk_quick_hands", "perk_mastery_polearm", "perk_mastery_cleaver", "perk_pathfinder", "perk_berserk", "perk_bags_and_belts"])
                try { T.givePerk(bro, "scripts/skills/perks/" + pk); } catch (eP) {}
        }
        else if (_role == "xbow_netter")
        {
            T.equipLoadout(bro, "scripts/items/weapons/heavy_crossbow", "scripts/items/ammo/quiver_of_bolts", "scripts/items/armor/padded_leather", "scripts/items/helmets/aketon_cap");
            items.addToBag(::new("scripts/items/tools/throwing_net"));
            items.addToBag(::new("scripts/items/weapons/arming_sword"));
            foreach (pk in ["perk_nimble", "perk_mastery_crossbow", "perk_quick_hands", "perk_berserk", "perk_bullseye", "perk_killing_frenzy"])
                try { T.givePerk(bro, "scripts/skills/perks/" + pk); } catch (eP) {}
        }
        else
        {
            T.equipLoadout(bro, "scripts/items/weapons/war_bow", "scripts/items/ammo/quiver_of_arrows", "scripts/items/armor/padded_leather", "scripts/items/helmets/aketon_cap");
            items.addToBag(::new("scripts/items/weapons/shortsword"));
            foreach (pk in ["perk_nimble", "perk_mastery_bow", "perk_quick_hands", "perk_berserk", "perk_bullseye", "perk_killing_frenzy"])
                try { T.givePerk(bro, "scripts/skills/perks/" + pk); } catch (eP) {}
        }

        bro.getSkills().update();
        bro.setHitpoints(bro.getHitpointsMax());
        bro.setFatigue(0);
        bro.setActionPoints(9);
        bro.m.IsControlledByPlayer = true;
        bro.enableAIControl();
        try { bro.getAIAgent().onTurnStarted(); } catch (eTS) {}
        return bro;
    }

    local function callPlanBParityProbe( _tscr, _payload, _cb )
    {
        T.LastPlanBParityReport <- null;
        local llParts = [];
        if ("liveLegal" in _payload && _payload.liveLegal != null)
        {
            foreach (la in _payload.liveLegal)
            {
                if (la == null || !("skill_id" in la) || la.skill_id == null)
                    continue;
                local sid = "" + la.skill_id;
                local tid = ("target_id" in la && la.target_id != null) ? la.target_id.tointeger() : -1;
                local tx = ("tile_x" in la && la.tile_x != null) ? la.tile_x.tointeger() : -1;
                local ty = ("tile_y" in la && la.tile_y != null) ? la.tile_y.tointeger() : -1;
                llParts.push("{\"skill_id\":\"" + sid + "\",\"target_id\":" + tid + ",\"tile_x\":" + tx + ",\"tile_y\":" + ty + "}");
            }
        }
        local llJson = "[";
        foreach (idx, p in llParts)
            llJson += (idx > 0 ? "," : "") + p;
        llJson += "]";
        local reqRaw = ("jsonStr" in _payload && _payload.jsonStr != null && _payload.jsonStr != "") ? _payload.jsonStr : "{}";
        local actorId = ("actorId" in _payload) ? _payload.actorId.tointeger() : -1;
        local normAirId = ("normalAirId" in _payload) ? _payload.normalAirId.tointeger() : -99;
        local giantAirId = ("giantAirId" in _payload) ? _payload.giantAirId.tointeger() : -99;
        local groundId = ("groundId" in _payload) ? _payload.groundId.tointeger() : -99;
        local normAirX = ("normalAirX" in _payload) ? _payload.normalAirX.tointeger() : -99;
        local normAirY = ("normalAirY" in _payload) ? _payload.normalAirY.tointeger() : -99;
        local giantAirX = ("giantAirX" in _payload) ? _payload.giantAirX.tointeger() : -99;
        local giantAirY = ("giantAirY" in _payload) ? _payload.giantAirY.tointeger() : -99;
        local expPX = ("expectedPassX" in _payload) ? _payload.expectedPassX.tointeger() : -99;
        local expPY = ("expectedPassY" in _payload) ? _payload.expectedPassY.tointeger() : -99;
        local fixedSim = ("fixedSimCheck" in _payload && _payload.fixedSimCheck) ? "true" : "false";
        local flatJson = "{\"actorId\":" + actorId
            + ",\"normalAirId\":" + normAirId
            + ",\"giantAirId\":" + giantAirId
            + ",\"groundId\":" + groundId
            + ",\"normalAirX\":" + normAirX
            + ",\"normalAirY\":" + normAirY
            + ",\"giantAirX\":" + giantAirX
            + ",\"giantAirY\":" + giantAirY
            + ",\"expectedPassX\":" + expPX
            + ",\"expectedPassY\":" + expPY
            + ",\"fixedSimCheck\":" + fixedSim
            + ",\"liveLegal\":" + llJson
            + ",\"req\":" + reqRaw + "}";
        ::Time.scheduleEvent(::TimeUnit.Real, 15, function( _p )
        {
            try
            {
                if (_tscr != null && _tscr.m.JSHandle != null)
                    _tscr.m.JSHandle.asyncCall("cavTestProbePlanBParity", _p);
            }
            catch (eCall)
            {
                ::logError("[CAV_TEST] cavTestProbePlanBParity asyncCall error: " + eCall);
            }
        }, flatJson);
        local tries = 0;
        local poll = null;
        poll = function( _tag )
        {
            if (T.LastPlanBParityReport != null || tries >= 160)
            {
                _cb(T.LastPlanBParityReport);
                return;
            }
            tries += 1;
            ::Time.scheduleEvent(::TimeUnit.Real, 40, poll, null);
        };
        ::Time.scheduleEvent(::TimeUnit.Real, 50, poll, null);
    }

    // -------------------------------------------------------------------------
    // #119: Live Client (`enumerateLiveLegalActions`) vs Rust (`plan_b_server.exe` `table2_rust_pre_prune`) 1:1 Legal Action Parity
    // -------------------------------------------------------------------------
    local function test_119_planb_live_legal_action_parity_with_rust_flight1( _ts, _arena, _parkedInitial, _next )
    {
        local c = T.newChecker();
        local tscr = _ts.m.TacticalScreen;
        local tsb = ::Tactical.TurnSequenceBar;
        tsb.m.IsOnAI = false;

        // Keep 1 active human-controlled brother parked at far corner (sz.X - 1, sz.Y - 2) during #119/#121 so TurnSequenceBar stays paused;
        // tactical_entity_manager.checkCombatFinished hook keeps IsCombatFinished == false across all board transitions!
        local sz = ::Tactical.getMapSize();
        local activeKeep = tsb.getActiveEntity();
        if (activeKeep == null || ::MSU.isNull(activeKeep) || !activeKeep.isAlive() || !activeKeep.isAlliedWith(::Const.Faction.Player))
        {
            foreach (u in _parkedInitial)
            {
                if (u != null && !::MSU.isNull(u) && u.isAlive() && u.isPlacedOnMap() && u.isAlliedWith(::Const.Faction.Player))
                {
                    activeKeep = u;
                    break;
                }
            }
        }
        G13.AnchorIDs = {};
        G13.AnchorPlayer = activeKeep;
        G13.AnchorEnemy = null;
        if (activeKeep != null)
        {
            activeKeep.m.IsControlledByPlayer = true;
            local pAnchorTile = ::Tactical.getTileSquare(sz.X - 1, sz.Y - 2);
            if (pAnchorTile != null)
            {
                T.clearTile(pAnchorTile);
                ::Tactical.getNavigator().teleport(activeKeep, pAnchorTile, null, null, false, 0.0);
            }
        }
        foreach (u in _parkedInitial)
        {
            if (u != null && !::MSU.isNull(u) && u.isAlive() && u.isPlacedOnMap() && (activeKeep == null || u.getID() != activeKeep.getID()))
            {
                try { tsb.removeEntity(u); } catch (eR) {}
                T.despawnUnit(u);
            }
        }

        local ox = _arena.X + 2, oy = _arena.Y + 2;

        // Ensure sidecar status is online + flight1 + standard budget.
        tscr.bgpRolloutSetStatus({ online = true, audit_4table = true, wide_budget = false, client_timeout_ms = 1500, cap_flight1 = true, caps_csv = "flight1" });
        PF.resetState();

        // Board A: Walking netter/swordsman adjacent to Airborne normal flyer (Size 3) + Airborne Giant (Size 9, net-immune) + Grounded enemy behind normal flyer!
        local broA = spawnPlayerWalkingBro("spear_tank", ox, oy);
        for (local bi = 0; bi < broA.getItems().getUnlockedBagSlots(); ++bi)
        {
            local bIt = broA.getItems().getItemAtBagSlot(bi);
            if (bIt != null && bIt != -1)
                broA.getItems().removeFromBag(bIt);
        }
        T.equipLoadout(broA, "scripts/items/weapons/arming_sword", "scripts/items/tools/reinforced_throwing_net", "scripts/items/armor/mail_hauberk", "scripts/items/helmets/nasal_helmet");
        broA.setActionPoints(9);
        broA.setFatigue(0);

        local lineA = T.findStraightLine(_arena, 4);
        c.ok(lineA != null, "found 5-tile straight line for Plan B parity boards");
        if (lineA == null)
        {
            T.finishCase(119, "test_119_planb_live_legal_action_parity_with_rust_flight1", c);
            _next();
            return;
        }
        T.placeAt(broA, lineA.Tiles[0].SquareCoords.X, lineA.Tiles[0].SquareCoords.Y);
        local airNormA = spawnEnemyArchetype("light_fly_skirmisher", lineA.Tiles[1].SquareCoords.X, lineA.Tiles[1].SquareCoords.Y); // Size 3 nettable airborne
        // Find an adjacent tile to Tiles[0] that is NOT Tiles[1] for the Giant (Size 9) airborne solo flyer!
        local giantSpot = null;
        for (local d = 0; d < 6; ++d)
        {
            if (!lineA.Tiles[0].hasNextTile(d))
                continue;
            local nt = lineA.Tiles[0].getNextTile(d);
            if (nt.ID != lineA.Tiles[1].ID && nt.IsEmpty)
            {
                giantSpot = nt;
                break;
            }
        }
        local airGiantA = spawnEnemySoloFlyer("pale_test_flyer_large", giantSpot.SquareCoords.X, giantSpot.SquareCoords.Y, true); // Size 9 giant net-immune!
        local grdBackA = spawnEnemyArchetype("enemy_inf_shield", lineA.Tiles[3].SquareCoords.X, lineA.Tiles[3].SquareCoords.Y); // Grounded behind Tiles[2] empty landing!
        T.revealArena(_arena.X + 6, _arena.Y + 4, 12);
        T.lightArena();

        local liveLegalA = PF.enumerateLiveLegalActions(broA);
        local massKey = "{\"id\":" + airGiantA.getID() + ",\"mass\":";
        airGiantA.getFlags().set("PaleEntityMass",0);
        local massZero = PF.serializePublicLiveJsonStr(broA, broA.getAIAgent(), false, 9101);
        airGiantA.getFlags().remove("PaleEntityMass");
        c.ok(massZero.find(massKey + "0,") != null,"public board preserves explicit zero");

        local jsonA = PF.serializePublicLiveJsonStr(broA, broA.getAIAgent(), false, 9101);
        c.ok(jsonA != null && jsonA.len() > 64, "Board A serialized public live JSON");
        c.ok(jsonA.find(massKey + ::PaleSovereign.Mounts.getEntityMass(airGiantA) + ",") != null,"public board carries current mass");

        local mounts = ::PaleSovereign.Mounts;
        local worn = mounts.getWeight(grdBackA);
        local expected = mounts.effectiveBodyMass(grdBackA) + mounts.getLoadWeight(grdBackA) + worn * 35 / 100;
        c.ok(worn > 2 && grdBackA.getSkills().hasSkill("perk.battle_forged"), "live armored defender has Battle Forged");
        c.ok(jsonA.find("{\"id\":" + grdBackA.getID() + ",\"mass\":" + expected + ",") != null,
            "public board already includes the worn armor bonus once");

        callPlanBParityProbe(tscr, {
            label = "BoardA_PassUnder_Net_GiantBlock_CrossLayerMelee",
            actorId = broA.getID(),
            normalAirId = airNormA.getID(),
            giantAirId = airGiantA.getID(),
            groundId = grdBackA.getID(),
            normalAirX = lineA.Tiles[1].SquareCoords.X,
            normalAirY = lineA.Tiles[1].SquareCoords.Y,
            giantAirX = giantSpot.SquareCoords.X,
            giantAirY = giantSpot.SquareCoords.Y,
            jsonStr = jsonA,
            liveLegal = liveLegalA
        }, function(repA)
        {
            c.ok(repA != null && repA.ok == true, "Board A /plan_b_decide returned ok == true (" + (repA != null ? repA.error : "timeout") + ")");
            if (repA != null && repA.ok)
            {
                c.eq(repA.hasFlight1Cap, true, "live plan_b_server.exe /health advertises caps: ['flight1']");
                c.eq(repA.wideBudget, false, "live plan_b_server.exe running in --standard-budget mode (500ms)");
                c.eq(repA.extraInRustCount, 0, "Board A: 0 phantom/illegal Rust actions outside client liveLegal (sample=" + repA.extraInRustSample + ")");
                c.eq(repA.missingFlightInRustCount, 0, "Board A: 1:1 flight action parity (pass_under, throw_net, melee) with Rust (missing=" + repA.missingFlightSample + ")");
                c.ok(repA.rustPassUnderCount >= 1, "Board A: Rust & client both emit actives.pale_pass_under (" + repA.rustPassUnderCount + ")");
                c.eq(repA.rustNetTargetsNormal, true, "Board A: Rust & client both emit actives.throw_net on nettable airborne flyer");
                c.eq(repA.rustNetTargetsGiant, false, "Board A: Rust & client both exclude SizeClass >= 9 giant solo flyer from throw_net");
                c.eq(repA.rustMeleeTargetsAir, 0, "Board A: Rust emits 0 ground melee attacks against adjacent airborne flyers");
            }

            // Board A2: Grounded SizeClass >= 9 Giant Flying Mount Rider (net-immune even when Grounded!) + Enemy Ghost (effects.pale_ghost_ward gWard == 1)!
            T.despawnUnit(airGiantA);
            local grdGiantRiderA2 = spawnEnemyArchetype("heavy_fly_knight", giantSpot.SquareCoords.X, giantSpot.SquareCoords.Y);
            F.landActor(grdGiantRiderA2, "reset", null, 0);
            grdGiantRiderA2.getSkills().update();
            local ghostSpot = null;
            for (local gd = 0; gd < 6; ++gd)
            {
                if (!lineA.Tiles[0].hasNextTile(gd)) continue;
                local gnt = lineA.Tiles[0].getNextTile(gd);
                if (gnt.IsEmpty && gnt.ID != lineA.Tiles[1].ID && gnt.ID != giantSpot.ID) { ghostSpot = gnt; break; }
            }
            local enemyGhostA2 = null;
            if (ghostSpot != null)
            {
                enemyGhostA2 = T.spawnUnit("scripts/entity/tactical/enemies/ghost", ::Const.Faction.Enemy, ghostSpot.SquareCoords.X, ghostSpot.SquareCoords.Y, false);
                disableAsyncVSE(enemyGhostA2);
                try { enemyGhostA2.onSpawned(); } catch (eGS) {}
                enemyGhostA2.getSkills().update();
                T.ensureVisible(broA, enemyGhostA2.getTile());
            }
            T.revealArena(_arena.X + 6, _arena.Y + 4, 12);
            T.lightArena();

            local liveLegalA2 = PF.enumerateLiveLegalActions(broA);
            local jsonA2 = PF.serializePublicLiveJsonStr(broA, broA.getAIAgent(), false, 9109);
            c.ok(enemyGhostA2 != null && enemyGhostA2.getSkills().hasSkill("effects.pale_ghost_ward"),
                "Board A2: actual enemy ghost spawned with physical ward");
            c.ok(jsonA2.find("\"gPhys\":1") != null, "Board A2: passive physical resistance exported independently");
            if (enemyGhostA2 != null)
                c.ok(jsonA2.find("\"gWard\":1") != null, "Board A2: Plan B board serializer exports gWard == 1 on enemy ghost");

            callPlanBParityProbe(tscr, {
                label = "BoardA2_GroundedGiantMountRiderNetBlock_And_GhostWard",
                actorId = broA.getID(),
                normalAirId = airNormA.getID(),
                giantAirId = grdGiantRiderA2.getID(),
                groundId = grdBackA.getID(),
                normalAirX = lineA.Tiles[1].SquareCoords.X,
                normalAirY = lineA.Tiles[1].SquareCoords.Y,
                giantAirX = giantSpot.SquareCoords.X,
                giantAirY = giantSpot.SquareCoords.Y,
                jsonStr = jsonA2,
                liveLegal = liveLegalA2
            }, function(repA2)
            {
                c.ok(repA2 != null && repA2.ok == true, "Board A2 /plan_b_decide returned ok == true (" + (repA2 != null ? repA2.error : "timeout") + ")");
                if (repA2 != null && repA2.ok)
                {
                    c.eq(repA2.extraInRustCount, 0, "Board A2: 0 phantom/illegal Rust actions with Grounded Size-9 rider & Ghost Ward (sample=" + repA2.extraInRustSample + ")");
                    c.eq(repA2.missingFlightInRustCount, 0, "Board A2: 1:1 throw_net / melee parity with Grounded Size-9 rider & Ghost Ward (missing=" + repA2.missingFlightSample + ")");
                    c.eq(repA2.rustNetTargetsGiant, false, "Board A2: both client & Rust exclude Grounded SizeClass >= 9 gryphon rider from throw_net");
                }
                if (enemyGhostA2 != null)
                    T.despawnUnit(enemyGhostA2);
                try { M.detach(grdGiantRiderA2); } catch (eDG2) {}
                T.despawnUnit(grdGiantRiderA2);

            // Board B: 2-tile consecutive airborne pass-under (`Tiles[1]` & `Tiles[2]` both airborne -> lands at `Tiles[3]`) + Spearman anti-dive Spearwall!
            T.equipLoadout(broA, "scripts/items/weapons/fighting_spear", "scripts/items/shields/heater_shield", "scripts/items/armor/coat_of_scales", "scripts/items/helmets/closed_flat_top_helmet");
            broA.setActionPoints(9);
            broA.setFatigue(0);
            local airSecondB = spawnEnemySoloFlyer("pale_test_flyer_medium", lineA.Tiles[2].SquareCoords.X, lineA.Tiles[2].SquareCoords.Y, true);
            T.placeAt(grdBackA, lineA.Tiles[4].SquareCoords.X, lineA.Tiles[4].SquareCoords.Y); // Tiles[3] is now empty landing tile!
            T.revealArena(_arena.X + 6, _arena.Y + 4, 12);
            T.lightArena();

            local liveLegalB = PF.enumerateLiveLegalActions(broA);
            local jsonB = PF.serializePublicLiveJsonStr(broA, broA.getAIAgent(), false, 9102);

            callPlanBParityProbe(tscr, {
                label = "BoardB_TwoTilePassUnder_Spearwall",
                actorId = broA.getID(),
                expectedPassX = lineA.Tiles[3].SquareCoords.X,
                expectedPassY = lineA.Tiles[3].SquareCoords.Y,
                jsonStr = jsonB,
                liveLegal = liveLegalB
            }, function(repB)
            {
                c.ok(repB != null && repB.ok == true, "Board B /plan_b_decide returned ok == true");
                if (repB != null && repB.ok)
                {
                    c.eq(repB.extraInRustCount, 0, "Board B: 0 phantom/illegal Rust actions (sample=" + repB.extraInRustSample + ")");
                    c.eq(repB.missingFlightInRustCount, 0, "Board B: 1:1 2-tile pass_under parity between client and Rust (missing=" + repB.missingFlightSample + ")");
                    c.eq(repB.hasExpectedPassTile, true, "Board B: both client and Rust emit 2-tile actives.pale_pass_under to Tiles[3]");
                }

                // Board C: Direct-fire crossbow LOS (`actives.shoot_bolt`) vs Airborne (unblocked!) while Ground target behind Level-3 hill is LOS-blocked!
                T.despawnUnit(airSecondB);
                try { broA.cancelAIControl(); } catch (eCBA) {}
                T.despawnUnit(broA);
                local archerC = spawnPlayerWalkingBro("xbow_netter", lineA.Tiles[0].SquareCoords.X, lineA.Tiles[0].SquareCoords.Y);
                for (local biC = 0; biC < archerC.getItems().getUnlockedBagSlots(); ++biC)
                {
                    local bItC = archerC.getItems().getItemAtBagSlot(biC);
                    if (bItC != null && bItC != -1)
                        archerC.getItems().removeFromBag(bItC);
                }
                archerC.getSkills().update();
                archerC.setActionPoints(9);
                archerC.setFatigue(0);
                // Place LOS-blocking tree_lush on Level-3 Tiles[1] (blocks ground shoot_bolt LOS between Tiles[0] and Tiles[2], while Airborne at Tiles[3] remains shootable)!
                T.placeAt(grdBackA, lineA.Tiles[2].SquareCoords.X, lineA.Tiles[2].SquareCoords.Y);
                T.placeAt(airNormA, lineA.Tiles[3].SquareCoords.X, lineA.Tiles[3].SquareCoords.Y);
                lineA.Tiles[1].Level = 3;
                T.clearTile(lineA.Tiles[1]);
                ::Tactical.spawnEntity("scripts/entity/tactical/objects/tree_lush", lineA.Tiles[1].Coords.X, lineA.Tiles[1].Coords.Y);
                archerC.updateVisibilityForFaction();
                T.revealArena(_arena.X + 6, _arena.Y + 4, 12);
                // Light ONLY tiles that actually have LOS from archerC (matching C++ IsVisibleForEntity on archerC's turn without artificially lighting LOS-blocked Tiles[2])!
                local aVis = archerC.getCurrentProperties().getVision();
                local aOrigin = archerC.getTile();
                for (local lx = _arena.X - T.Margin; lx < _arena.X + _arena.W + T.Margin; ++lx)
                {
                    for (local ly = _arena.Y - T.Margin; ly < _arena.Y + _arena.H + T.Margin; ++ly)
                    {
                        local lt = ::Tactical.getTileSquare(lx, ly);
                        if (lt != null && (lt.ID == aOrigin.ID || aOrigin.hasLineOfSightTo(lt, aVis)))
                        {
                            try { lt.addVisibilityForCurrentEntity(); } catch (eLV) {}
                        }
                    }
                }

                local liveLegalC = PF.enumerateLiveLegalActions(archerC);
                local jsonC = PF.serializePublicLiveJsonStr(archerC, archerC.getAIAgent(), false, 9103);

                callPlanBParityProbe(tscr, {
                    label = "BoardC_CrossObstacleRangedLOS",
                    actorId = archerC.getID(),
                    normalAirId = airNormA.getID(),
                    groundId = grdBackA.getID(),
                    jsonStr = jsonC,
                    liveLegal = liveLegalC
                }, function(repC)
                {
                    T.clearTile(lineA.Tiles[1]);
                    lineA.Tiles[1].Level = 0;
                    c.ok(repC != null && repC.ok == true, "Board C /plan_b_decide returned ok == true");
                    if (repC != null && repC.ok)
                    {
                        c.eq(repC.extraInRustCount, 0, "Board C: 0 phantom/illegal Rust ranged shots (sample=" + repC.extraInRustSample + ")");
                        c.eq(repC.missingFlightInRustCount, 0, "Board C: 1:1 ranged shot parity across Level-3 hill (missing=" + repC.missingFlightSample + ")");
                        c.eq(repC.rustRangedTargetsAir, true, "Board C: archer shoots Airborne target over Level-3 hill");
                        c.eq(repC.rustRangedTargetsGround, false, "Board C: ground target behind Level-3 hill remains LOS-blocked in both client & Rust");
                    }

                    // Board D: Bag actions (`bag:throw_net`, `bag:disarm`, `bag:throw_fire_bomb`, `bag:throw_daze_bomb`) vs Airborne normal, Airborne giant, & Ground!
                    try { archerC.cancelAIControl(); } catch (eCAC) {}
                    T.despawnUnit(archerC);
                    local tacBroD = spawnPlayerWalkingBro("billhook_netter", lineA.Tiles[0].SquareCoords.X, lineA.Tiles[0].SquareCoords.Y);
                    tacBroD.setActionPoints(9);
                    tacBroD.setFatigue(0);
                    tacBroD.getItems().addToBag(::new("scripts/items/tools/fire_bomb_item"));
                    tacBroD.getItems().addToBag(::new("scripts/items/tools/daze_bomb_item"));
                    tacBroD.getSkills().update();
                    T.placeAt(airNormA, lineA.Tiles[1].SquareCoords.X, lineA.Tiles[1].SquareCoords.Y);
                    local airGiantD = spawnEnemySoloFlyer("pale_test_flyer_large", giantSpot.SquareCoords.X, giantSpot.SquareCoords.Y, true);
                    // Put grounded enemy at distance 2 so billhook + whip disarm + bombs all reach it!
                    T.placeAt(grdBackA, lineA.Tiles[2].SquareCoords.X, lineA.Tiles[2].SquareCoords.Y);
                    T.revealArena(_arena.X + 6, _arena.Y + 4, 12);
                    T.lightArena();

                    local liveLegalD = PF.enumerateLiveLegalActions(tacBroD);
                    local jsonD = PF.serializePublicLiveJsonStr(tacBroD, tacBroD.getAIAgent(), false, 9104);

                    callPlanBParityProbe(tscr, {
                        label = "BoardD_BagNet_BagDisarm_BagBombs",
                        actorId = tacBroD.getID(),
                        normalAirId = airNormA.getID(),
                        giantAirId = airGiantD.getID(),
                        groundId = grdBackA.getID(),
                        airTileX = lineA.Tiles[1].SquareCoords.X,
                        airTileY = lineA.Tiles[1].SquareCoords.Y,
                        jsonStr = jsonD,
                        liveLegal = liveLegalD
                    }, function(repD)
                    {
                        c.ok(repD != null && repD.ok == true, "Board D /plan_b_decide returned ok == true");
                        if (repD != null && repD.ok)
                        {
                            c.eq(repD.extraInRustCount, 0, "Board D: 0 phantom/illegal bag:* actions in Rust (sample=" + repD.extraInRustSample + ")");
                            c.eq(repD.missingFlightInRustCount, 0, "Board D: 1:1 bag:throw_net / bag:disarm / melee parity (missing=" + repD.missingFlightSample + ")");
                            c.eq(repD.rustBagNetTargetsNormal, true, "Board D: bag:throw_net targets nettable airborne rider");
                            c.eq(repD.rustBagNetTargetsGiant, false, "Board D: bag:throw_net excludes SizeClass >= 9 giant flyer");
                            c.eq(repD.rustBagDisarmTargetsAir, false, "Board D: bag:disarm strictly excluded on cross-layer airborne rider");
                        }

                        try { tacBroD.cancelAIControl(); } catch (eCD) {}
                        T.despawnUnit(tacBroD);
                        T.despawnUnit(airGiantD);
                        try { M.detach(airNormA); } catch (eDA) {}
                        T.despawnUnit(airNormA);
                        T.despawnUnit(grdBackA);
                        F.resetBattleState();

                        T.finishCase(119, "test_119_planb_live_legal_action_parity_with_rust_flight1", c);
                        _next();
                    });
                });
            });
            });
        });
    }

    // -------------------------------------------------------------------------
    // #120: Paired Same-Seed Live Benchmark — 3 Seeds x 3 Enemy Formations (9 Pairs / 18 Legs, --standard-budget 500ms)
    // -------------------------------------------------------------------------
    local function test_120_planb_vs_plana_live_benchmark( _ts, _arena, _next )
    {
        local c = T.newChecker();
        local tscr = _ts.m.TacticalScreen;
        local tsb = ::Tactical.TurnSequenceBar;

        try
        {
            if (::Tactical.CameraDirector != null && !("_g13FastPatched" in ::Tactical.CameraDirector))
            {
                ::Tactical.CameraDirector._g13FastPatched <- true;
                ::Tactical.CameraDirector.addMoveToTileEvent <- function( ... ) {};
                ::Tactical.CameraDirector.addJumpToTileEvent <- function( ... ) {};
                ::Tactical.CameraDirector.addMoveSlowlyToTileEvent <- function( ... ) {};
                ::Tactical.CameraDirector.addDelay <- function( ... ) {};
            }
        }
        catch (eCam) {}

        if (G13.OrigGetRound == null)
            G13.OrigGetRound = ::Time.getRound;

        local playerRoles = ["spear_tank", "sword_tank", "greatsword_2h", "billhook_netter", "xbow_netter", "warbow_archer"];
        local seedsPerFormation = 3;
        local formations = [
            {
                ID = "p34_bench_orcs_wyverns",
                Enemies = ["p3_orc_shaman", "p3_orc_sky_raider", "p3_orc_wyvern_rider", "p3_wild_wyvern_young", "p3_orc_young"],
                Seeds = [33101, 33102, 33103]
            },
            {
                ID = "p34_bench_nobles_flight",
                Enemies = ["p4_noble_pegasus_scout", "p4_noble_pegasus_knight", "p4_noble_gryphon_knight", "enemy_inf_shield", "enemy_inf_pole"],
                Seeds = [33201, 33202, 33203]
            },
            {
                ID = "p34_bench_crusaders_flight",
                Enemies = ["p4_crusader_pegasus_paladin", "p4_crusader_pegasus_oath", "p4_crusader_paladin_foot", "p4_crusader_battle_monk", "p4_crusader_witch_hunter"],
                Seeds = [33301, 33302, 33303]
            }
        ];
        local expectedPairs = formations.len() * seedsPerFormation;
        local expectedLegs = expectedPairs * 2;

        local jobs = [];
        foreach (fm in formations)
        {
            foreach (sd in fm.Seeds)
            {
                jobs.push({ Formation = fm.ID, Enemies = fm.Enemies, Seed = sd, Mode = "PlanA" });
                jobs.push({ Formation = fm.ID, Enemies = fm.Enemies, Seed = sd, Mode = "PlanB" });
            }
        }

        local stats = {
            FinishedLegs = 0,
            PlanAWins = 0,
            PlanBWins = 0,
            PlanADraws = 0,
            PlanBDraws = 0,
            PlanASurvivors = 0,
            PlanBSurvivors = 0,
            TotalPlanBCalls = 0,
            TotalPlanBHits = 0,
            TotalPlanBTimeouts = 0,
            PlanAContaminatedLegs = 0,
            PlanBOfflineLegs = 0,
            StalledLegs = 0,
            ByFormation = {}
        };
        foreach (fm in formations)
            stats.ByFormation[fm.ID] <- { AWins = 0, BWins = 0, ASurv = 0, BSurv = 0 };

        if (!("_g13SetStatusWrapped" in tscr) && ("bgpRolloutSetStatus" in tscr))
        {
            tscr._g13SetStatusWrapped <- true;
            local origSetSt = tscr.bgpRolloutSetStatus;
            tscr.bgpRolloutSetStatus = function( _data )
            {
                if (G13.ForcePlanA)
                {
                    PF.Rollout.ServerOnline = false;
                    return;
                }
                return origSetSt.call(this, _data);
            };
        }

        local maxRoundsPerLeg = 6;

        local function runBenchLeg( _job, _onLegDone )
        {
            // Keep G13.AnchorIDs untouched at (sz.X - 1, sz.Y - 2..1); park only previous leg's non-anchor units to (sz.X - 2..5, sz.Y - 3..5) before clearing arena tiles.
            local sz = ::Tactical.getMapSize();
            local prevAlive = [];
            local pSlot = 0;
            foreach (u in clone ::Tactical.Entities.getAllInstancesAsArray())
            {
                if (u == null || ::MSU.isNull(u) || !u.isPlacedOnMap() || !u.isAlive())
                    continue;
                if (u.getID() in G13.AnchorIDs)
                    continue;
                local px = ::Math.max(0, sz.X - 2 - (pSlot % 4));
                local py = ::Math.max(0, sz.Y - 3 - (pSlot / 4));
                pSlot += 1;
                local corner = ::Tactical.getTileSquare(px, py);
                if (corner != null && corner.IsEmpty)
                    ::Tactical.getNavigator().teleport(u, corner, null, null, false, 0.0);
                prevAlive.push(u);
            }
            if (G13.AnchorEnemy != null && !::MSU.isNull(G13.AnchorEnemy) && G13.AnchorEnemy.isPlacedOnMap())
            {
                try { G13.AnchorEnemy.getTile().clearVisibilityForFaction(::Const.Faction.Player); } catch (eCVE) {}
            }

            // Reset arena rectangle + margin to clean flat terrain (0 corpses, 0 fire/miasma, 0 elevation drift).
            for (local x = _arena.X - T.Margin; x < _arena.X + _arena.W + T.Margin; ++x)
            {
                for (local y = _arena.Y - T.Margin; y < _arena.Y + _arena.H + T.Margin; ++y)
                {
                    local tile = ::Tactical.getTileSquare(x, y);
                    if (tile == null)
                        continue;
                    if (!tile.IsOccupiedByActor)
                        T.clearTile(tile);
                    tile.Level = 0;
                    tile.Type = ::Const.Tactical.TerrainType.FlatGround;
                    tile.IsBadTerrain = false;
                    tile.Properties.Effect = null;
                    try { tile.Properties.remove("Corpse"); } catch (eC) {}
                }
            }

            F.resetBattleState();
            if (M.Battle != null)
            {
                M.Battle.Charge = null;
                M.Battle.HasRiders = false;
            }

            local isPlanB = (_job.Mode == "PlanB");
            G13.ForcePlanA = !isPlanB;
            if (isPlanB)
            {
                tscr.bgpRolloutSetStatus({
                    online = true,
                    audit_4table = true,
                    wide_budget = false,
                    client_timeout_ms = 1500,
                    cap_flight1 = true,
                    caps_csv = "flight1"
                });
            }
            else
            {
                PF.Rollout.ServerOnline = false;
            }
            PF.PlanB.InFlightKey = "";
            PF.PlanB.DoneRound = -1;
            PF.PlanB.DoneKeys = {};
            PF.resetPerfStats();

            T.beginMirrorLeg();
            ::Math.seedRandom(_job.Seed);
            G13.LegStartRawRound = G13.OrigGetRound() + 1;
            ::Time.getRound = @() ::Math.max(1, G13.OrigGetRound() - G13.LegStartRawRound + 1);

            local sideP = [], sideE = [];
            for (local i = 0; i < playerRoles.len(); ++i)
            {
                local ax = _arena.X + (i >= 4 ? 1 : 2);
                local ay = _arena.Y + 1 + (i % 4) + (i >= 4 ? 1 : 0);
                local bro = spawnPlayerWalkingBro(playerRoles[i], ax, ay);
                try { if (tsb.findEntityByID(tsb.m.AllEntities, bro.getID()) == null) tsb.addEntity(bro); } catch (eAP) {}
                sideP.push(bro);
            }
            for (local j = 0; j < _job.Enemies.len(); ++j)
            {
                local bx = _arena.X + 10 + (j >= 4 ? 1 : 0);
                local by = _arena.Y + 1 + (j % 4) + (j >= 4 ? 1 : 0);
                local foe = spawnEnemyArchetype(_job.Enemies[j], bx, by);
                try { if (tsb.findEntityByID(tsb.m.AllEntities, foe.getID()) == null) tsb.addEntity(foe); } catch (eAE) {}
                sideE.push(foe);
            }

            // Despawn previous leg's units AFTER new sideP & sideE are on the map and strictly BEFORE tsb.initNextRound()
            // so onRemovedFromMap can never nullify TurnSequenceBar's newly activated Round-1 entity!
            local oldIds = {};
            foreach (aid, _ in G13.AnchorIDs)
                oldIds[aid] <- true;
            T.Leftovers = [];
            foreach (oldU in prevAlive)
            {
                oldIds[oldU.getID()] <- true;
                try { if ("_autopilot" in oldU.m) oldU.cancelAIControl(); } catch (eCA) {}
                try { M.detach(oldU); } catch (eDet) {}
                try { tsb.removeEntity(oldU); } catch (eRem) {}
                try { if (oldU.isPlacedOnMap()) oldU.removeFromMap(); } catch (eRM) {}
            }
            ::Tactical.Entities.m.IsCombatFinished = false;
            tsb.m.IsLocked = false;
            foreach (arrName in ["AllEntities", "CurrentEntities", "NextRound"])
            {
                if (arrName in tsb.m && tsb.m[arrName] != null)
                {
                    for (local k = tsb.m[arrName].len() - 1; k >= 0; --k)
                    {
                        local item = tsb.m[arrName][k];
                        local ent = (typeof item == "table" && ("entity" in item)) ? item.entity : item;
                        if (ent == null || ::MSU.isNull(ent) || (ent.getID() in oldIds))
                            tsb.m[arrName].remove(k);
                    }
                }
            }

            tsb.m.IsOnAI = true;
            tsb.m.IsSkippingRound = false;
            tsb.m.IsWaitingRound = false;
            G13.LegDamageP = 0;
            G13.LegDamageE = 0;
            G13.BenchActive = true;
            T.revealArena(_arena.X + 6, _arena.Y + 4, 12);

            try { tsb.initNextRound(); }
            catch (eNR) { try { tsb.initNextTurn(true); } catch (eNT) {} }
            G13.LegStartRawRound = G13.OrigGetRound();
            PF.resetState();

            local polls = 0;
            local lastRoundSeen = ::Time.getRound();
            local lastActId = -1;
            local lastActAP = -1;
            local lastPbCalls = PF.Perf.PlanBCalls;
            local idlePolls = 0;
            local maxPolls = isPlanB ? 2400 : 1600;
            local watchFn = null;
            watchFn = function( _tag )
            {
                polls += 1;
                local aliveP = 0, aliveE = 0;
                foreach (p in sideP)
                    if (T.isOnField(p)) ++aliveP;
                foreach (e in sideE)
                    if (T.isOnField(e)) ++aliveE;
                local curR = ::Time.getRound();
                local actEnt = tsb.getActiveEntity();
                local curActId = (actEnt != null && !::MSU.isNull(actEnt)) ? actEnt.getID() : -1;
                local curActAP = (actEnt != null && !::MSU.isNull(actEnt) && actEnt.isAlive()) ? actEnt.getActionPoints() : -1;
                local curPbCalls = PF.Perf.PlanBCalls;
                if (curR != lastRoundSeen || curActId != lastActId || curActAP != lastActAP || curPbCalls != lastPbCalls)
                {
                    lastRoundSeen = curR;
                    lastActId = curActId;
                    lastActAP = curActAP;
                    lastPbCalls = curPbCalls;
                    idlePolls = 0;
                }
                else
                {
                    idlePolls += 1;
                }
                local roundStalled = (idlePolls >= 160);

                if (aliveP == 0 || aliveE == 0 || curR > maxRoundsPerLeg || polls >= maxPolls || roundStalled)
                {
                    G13.BenchActive = false;
                    tsb.m.IsOnAI = false;
                    if ((roundStalled || polls >= maxPolls) && aliveP > 0 && aliveE > 0 && curR <= maxRoundsPerLeg)
                        stats.StalledLegs += 1;

                    local playerWon = (aliveE == 0 && aliveP > 0) || (aliveP > aliveE);
                    local isDraw = (aliveP == aliveE && aliveE > 0);
                    local calls = PF.Perf.PlanBCalls;
                    local hits = PF.Perf.PlanBHits;
                    local touts = PF.Perf.PlanBTimeouts;

                    if (isPlanB)
                    {
                        if (playerWon) { stats.PlanBWins += 1; stats.ByFormation[_job.Formation].BWins += 1; }
                        else if (isDraw) stats.PlanBDraws += 1;
                        stats.PlanBSurvivors += aliveP;
                        stats.ByFormation[_job.Formation].BSurv += aliveP;
                        stats.TotalPlanBCalls += calls;
                        stats.TotalPlanBHits += hits;
                        stats.TotalPlanBTimeouts += touts;
                        if (calls <= 0 || hits <= 0)
                            stats.PlanBOfflineLegs += 1;
                    }
                    else
                    {
                        if (playerWon) { stats.PlanAWins += 1; stats.ByFormation[_job.Formation].AWins += 1; }
                        else if (isDraw) stats.PlanADraws += 1;
                        stats.PlanASurvivors += aliveP;
                        stats.ByFormation[_job.Formation].ASurv += aliveP;
                        if (calls != 0)
                            stats.PlanAContaminatedLegs += 1;
                    }

                    ++stats.FinishedLegs;
                    T.logPair(_job.Formation, {
                        mode = _job.Mode,
                        seed = _job.Seed,
                        won = playerWon ? 1 : 0,
                        draw = isDraw ? 1 : 0,
                        rounds = ::Math.min(curR, maxRoundsPerLeg),
                        aliveP = aliveP,
                        aliveE = aliveE,
                        dmgP = G13.LegDamageP,
                        dmgE = G13.LegDamageE,
                        pbCalls = calls,
                        pbHits = hits,
                        pbTimeouts = touts
                    });

                    PF.PlanB.InFlightKey = "";
                    T.waitUntilIdle(function()
                    {
                        ::Time.scheduleEvent(::TimeUnit.Real, 220, function( _t )
                        {
                            _onLegDone();
                        }, null);
                    });
                    return;
                }
                ::Time.scheduleEvent(::TimeUnit.Real, 150, watchFn, null);
            };
            ::Time.scheduleEvent(::TimeUnit.Real, 180, watchFn, null);
        }

        local legSteps = [];
        foreach (jb in jobs)
        {
            local jobCopy = jb;
            legSteps.push(function(stepNext) { runBenchLeg(jobCopy, stepNext); });
        }

        T.runSeq(legSteps, function()
        {
            G13.BenchActive = false;
            G13.ForcePlanA = false;
            if (G13.OrigGetRound != null)
            {
                ::Time.getRound = G13.OrigGetRound;
                G13.OrigGetRound = null;
            }
            try { ::Time.setVirtualSpeed(1.0); } catch (eSpd) {}

            T.logPair("p34_planb_pair_summary", {
                pairs = expectedPairs,
                legs = stats.FinishedLegs,
                planAWins = stats.PlanAWins,
                planBWins = stats.PlanBWins,
                planASurvivors = stats.PlanASurvivors,
                planBSurvivors = stats.PlanBSurvivors,
                orcsA = stats.ByFormation["p34_bench_orcs_wyverns"].AWins,
                orcsB = stats.ByFormation["p34_bench_orcs_wyverns"].BWins,
                noblesA = stats.ByFormation["p34_bench_nobles_flight"].AWins,
                noblesB = stats.ByFormation["p34_bench_nobles_flight"].BWins,
                crusadersA = stats.ByFormation["p34_bench_crusaders_flight"].AWins,
                crusadersB = stats.ByFormation["p34_bench_crusaders_flight"].BWins,
                pbCalls = stats.TotalPlanBCalls,
                pbHits = stats.TotalPlanBHits,
                pbTimeouts = stats.TotalPlanBTimeouts
            });

            c.eq(stats.FinishedLegs, expectedLegs, "executed all " + expectedLegs + " legs (" + seedsPerFormation + " seeds x 3 P3/P4 formations [Orcs/Nobles/Crusaders] x PlanA/PlanB)");
            c.eq(stats.StalledLegs, 0, "0 stalled/deadlocked benchmark legs across all " + expectedLegs + " battles");
            c.eq(stats.PlanAContaminatedLegs, 0, "0 Plan B calls leaked during all " + expectedPairs + " Plan A baseline battles");
            c.eq(stats.PlanBOfflineLegs, 0, "all " + expectedPairs + " Plan B battles executed live HTTP decisions against plan_b_server.exe (totalCalls=" + stats.TotalPlanBCalls + ")");
            c.eq(stats.TotalPlanBTimeouts, 0, "0 Plan B HTTP timeouts across all " + expectedPairs + " live Plan B battles (--standard-budget 500ms)");
            c.ok(stats.PlanBWins >= stats.PlanAWins,
                "Plan B total wins (" + stats.PlanBWins + "/" + expectedPairs + ", surv=" + stats.PlanBSurvivors + ") >= Plan A total wins (" + stats.PlanAWins + "/" + expectedPairs + ", surv=" + stats.PlanASurvivors + ")");
            c.note("PlanB=" + stats.PlanBWins + "/" + expectedPairs + " PlanA=" + stats.PlanAWins + "/" + expectedPairs + " calls=" + stats.TotalPlanBCalls + " timeouts=" + stats.TotalPlanBTimeouts);
            // Leave final leg's living units on map (just like g8_paired_benchmarks.nut) so TurnSequenceBar activeEntity stays valid into finishCombatAndContinue!
            tsb.m.IsOnAI = false;

            T.finishCase(120, "test_120_planb_vs_plana_live_benchmark", c);
            _next();
        });
    }

    // -------------------------------------------------------------------------
    // #121: Non-Flight Pure-Ground Board Regression & Latency Check (§7.6 Acceptance #3)
    // -------------------------------------------------------------------------
    local function test_121_non_flight_board_regression_and_latency( _ts, _arena, _prevCarry, _next )
    {
        local c = T.newChecker();
        local tscr = _ts.m.TacticalScreen;
        local tsb = ::Tactical.TurnSequenceBar;
        tsb.m.IsOnAI = false;

        F.resetBattleState();
        c.eq(F.anyAirborne(), false, "zero flyers on pure-ground board");
        local grdLine = T.findStraightLine(_arena, 2);
        local kTile = grdLine != null ? grdLine.Tiles[0] : ::Tactical.getTileSquare(_arena.X + 3, _arena.Y + 3);
        local f1Tile = grdLine != null ? grdLine.Tiles[1] : ::Tactical.getTileSquare(_arena.X + 4, _arena.Y + 3);
        local keeperBro = spawnPlayerWalkingBro("sword_tank", kTile.SquareCoords.X, kTile.SquareCoords.Y);
        T.equipLoadout(keeperBro, "scripts/items/weapons/arming_sword", "scripts/items/shields/heater_shield", "scripts/items/armor/coat_of_plates", "scripts/items/helmets/full_helm");
        local grdFoe1 = spawnEnemyArchetype("enemy_inf_pole", f1Tile.SquareCoords.X, f1Tile.SquareCoords.Y);
        T.equipLoadout(grdFoe1, "scripts/items/weapons/arming_sword", null, null, null);
        grdFoe1.setHitpoints(10); // Unambiguous 1-swing actives.slash lethal kill (no competing 2-tile cleave tie under multi-threaded Rayon MCTS!)
        local grdFoe2 = spawnEnemyArchetype("enemy_inf_pole", _arena.X + 10, _arena.Y + 6);
        keeperBro.setActionPoints(9);
        keeperBro.setFatigue(0);
        T.revealArena(_arena.X + 5, _arena.Y + 3, 8);
        T.lightArena();

        local liveLegalNF = PF.enumerateLiveLegalActions(keeperBro);
        local jsonNF = PF.serializePublicLiveJsonStr(keeperBro, keeperBro.getAIAgent(), false, 9201);

        callPlanBParityProbe(tscr, {
            label = "NonFlight_PureGround_Determinism_1",
            actorId = keeperBro.getID(),
            fixedSimCheck = true,
            jsonStr = jsonNF,
            liveLegal = liveLegalNF
        }, function(rep1)
        {
            callPlanBParityProbe(tscr, {
                label = "NonFlight_PureGround_Determinism_2",
                actorId = keeperBro.getID(),
                fixedSimCheck = true,
                jsonStr = jsonNF,
                liveLegal = liveLegalNF
            }, function(rep2)
            {
                c.ok(rep1 != null && rep1.ok == true && rep2 != null && rep2.ok == true, "non-flight ground board queries succeeded");
                if (rep1 != null && rep1.ok && rep2 != null && rep2.ok)
                {
                    c.eq(rep1.rustPassUnderCount, 0, "non-flight board emits 0 PASS_UNDER_KIND candidates");
                    c.eq(rep1.extraInRustCount, 0, "non-flight board has 0 illegal/phantom Rust candidates");
                    c.eq(rep1.chosenSignature, rep2.chosenSignature, "non-flight fixed-seed fixed-sims decision is 100% deterministic (" + rep1.chosenSignature + ")");
                    c.ok(rep1.elapsedMs <= 600.0, "non-flight decision latency healthy (" + rep1.elapsedMs + " ms <= 600 ms)");
                }
                try { keeperBro.cancelAIControl(); } catch (eCK) {}
                T.despawnUnit(keeperBro);
                T.despawnUnit(grdFoe1);
                T.despawnUnit(grdFoe2);
                // Active human-controlled starting brother at (1, 1) remains on map so #120 Leg 1 parks & despawns him AFTER spawning Leg 1's active units!
                T.finishCase(121, "test_121_non_flight_board_regression_and_latency", c);
                _next();
            });
        });
    }

    T.installBootstrap(mod, {
        Scenario = "scenario.pale_sovereign",
        Seed = "CAVTESTG13",
        OnWorldReady = function( _ws )
        {
            T.logGroupStart("g13", "P2 Plan B Flight Live: 1:1 Client-Rust Legal Parity, 9-Pair (18-Battle) Same-Seed Benchmark & Non-Flight Regression");
            installFlightTestPlaceholders();
            setFlightSettingInMemory("PaleFlight_Enabled", true);

            local dummySpec = clone ::Const.World.Spawn.Troops.BanditThug;
            dummySpec.Faction <- ::Const.Faction.Enemy;
            dummySpec.Variant <- 0;

            T.startFlatCombat(_ws, "CavPlanBFlight_G13", [dummySpec], function( _ts )
            {
                T.CombatLockEnd = true;
                local arena = T.prepareFlatArena(14, 9);
                local initialUnits = clone ::Tactical.Entities.getAllInstancesAsArray();

                test_119_planb_live_legal_action_parity_with_rust_flight1(_ts, arena, initialUnits, function()
                {
                    local refreshedInitial = clone ::Tactical.Entities.getAllInstancesAsArray();
                    test_121_non_flight_board_regression_and_latency(_ts, arena, refreshedInitial, function()
                    {
                        test_120_planb_vs_plana_live_benchmark(_ts, arena, function()
                        {
                            if (G13.AnchorEnemy != null && !::MSU.isNull(G13.AnchorEnemy))
                            {
                                try { delete G13.AnchorEnemy.isAttackable; } catch (eD1) {}
                                try { delete G13.AnchorEnemy.isNonCombatant; } catch (eD2) {}
                                try { delete G13.AnchorEnemy.isHiddenToPlayer; } catch (eD2b) {}
                            }
                            if (G13.AnchorPlayer != null && !::MSU.isNull(G13.AnchorPlayer))
                            {
                                try { delete G13.AnchorPlayer.isAttackable; } catch (eD3) {}
                                try { delete G13.AnchorPlayer.isNonCombatant; } catch (eD4) {}
                            }
                            cleanupFlightTestPlaceholders();
                            T.logGroupDone("g13");
                            T.waitUntilIdle(function()
                            {
                                ::Time.scheduleEvent(::TimeUnit.Real, 120, function( _tEnd )
                                {
                                    T.CombatLockEnd = false;
                                    T.finishCombatAndContinue(_ts);
                                }, null);
                            });
                        });
                    });
                });
            });
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
