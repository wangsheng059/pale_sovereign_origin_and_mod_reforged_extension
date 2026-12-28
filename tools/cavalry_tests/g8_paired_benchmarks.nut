// Cavalry Test Group G8: Section 12.2 Paired Balance Benchmark & Stress Scenarios.
// Emits structured [CAV_PAIR] metrics across paired side-swapped battles and controlled stress fixtures.
// Uses pure heuristic AI (no Plan B cavalry integration).

local mod = ::Hooks.register("z_tmp_cavalry_test_g8", "1.0.0", "Cavalry Test Group G8 Paired Benchmarks");

if (!("CavTestFastUIRegistered" in ::getroottable()))
{
    ::CavTestFastUIRegistered <- true;
    ::Hooks.registerJS("ui/mods/z_tmp_cavalry_fast_ui.js");
}

// Suppress campaign saves in the diagnostic process only.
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

    local PairRunner = {
        Active = false,
        StartRound = 1,
        MaxRounds = 8,
        Round1DmgA = 0,
        Round1DmgB = 0,
        Round3LossA = 0,
        Round3LossB = 0,
        TotalDmgA = 0,
        TotalDmgB = 0,
        MaxSingleHit = 0,
        HeadHits = 0,
        BodyHits = 0,
        StartA = 0,
        StartB = 0,
        CurScenario = "",
        CurLeg = "",
        CurSeed = 0,
        R3Captured = false
    };

    // Track paired battle telemetry cleanly on actor damage & make Player-side test units run pure heuristic AI autonomously.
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

        q.isPlayerControlled = @(__original) function()
        {
            if (PairRunner.Active)
                return false;
            return __original();
        };

        q.onDamageReceived = @(__original) function( _attacker, _skill, _hitInfo )
        {
            if (!PairRunner.Active)
                return __original(_attacker, _skill, _hitInfo);
            local preHP = this.getHitpoints();
            local preArm = this.getArmor(::Const.BodyPart.Body) + this.getArmor(::Const.BodyPart.Head);
            local ret = __original(_attacker, _skill, _hitInfo);
            local dmg = ::Math.max(0, preHP - ::Math.max(0, this.getHitpoints()))
                + ::Math.max(0, preArm - (this.getArmor(::Const.BodyPart.Body) + this.getArmor(::Const.BodyPart.Head)));
            if (dmg > PairRunner.MaxSingleHit)
                PairRunner.MaxSingleHit = dmg;
            if (_hitInfo != null)
            {
                if (_hitInfo.BodyPart == ::Const.BodyPart.Head)
                    PairRunner.HeadHits += 1;
                else
                    PairRunner.BodyHits += 1;
            }
            if (_attacker != null && !::MSU.isNull(_attacker))
            {
                local atkA = _attacker.isAlliedWith(::Const.Faction.Player);
                if (atkA)
                {
                    PairRunner.TotalDmgA += dmg;
                    if (::Time.getRound() <= PairRunner.StartRound)
                        PairRunner.Round1DmgA += dmg;
                }
                else
                {
                    PairRunner.TotalDmgB += dmg;
                    if (::Time.getRound() <= PairRunner.StartRound)
                        PairRunner.Round1DmgB += dmg;
                }
            }
            return ret;
        };
    });

    // An elimination ends the leg, not the tactical scene. Keep the result screen
    // out of the next leg until the last pair has produced both receipts.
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
            __original();
            if (PairRunner.Active)
            {
                try { ::Time.setVirtualSpeed(60.0); } catch (eSpd) {}
            }
        };
    });

    mod.hook("scripts/ui/screens/tactical/modules/turn_sequence_bar/turn_sequence_bar", function(q)
    {
        q.isHumanControlled = @(__original) function( _entity = null )
        {
            if (PairRunner.Active)
                return false;
            return __original(_entity);
        };
        q.canAuto = @(__original) function( _entity = null )
        {
            if (PairRunner.Active)
                return false;
            return __original(_entity);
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
    };

    // Helper: configure a standardized unit archetype with matched baseline budget/perks.
    local function buildArchetype( _actor, _kind, _checks )
    {
        disableAsyncVSE(_actor);
        local bp = _actor.getBaseProperties();
        bp.Hitpoints = 95;
        bp.Stamina = 115;
        bp.Bravery = 65;
        bp.Initiative = 105;
        bp.MeleeSkill = 82;
        bp.RangedSkill = 80;
        bp.MeleeDefense = 22;
        bp.RangedDefense = 12;
        bp.ActionPoints = 9;

        if (_kind == "heavy_cav")
        {
            T.equipLoadout(_actor, "scripts/items/weapons/arming_sword", "scripts/items/shields/heater_shield", "scripts/items/armor/coat_of_plates", "scripts/items/helmets/full_helm");
            foreach (pk in ["perk_pale_mounted_combat", "perk_pale_trample", "perk_pale_wheel_about", "perk_pale_iron_hooves"])
                T.givePerk(_actor, "scripts/skills/perks/" + pk);
            local rec = M.newRecord("knight_warhorse", { SkipTraits = true });
            M.putArmor(rec, M.newArmorRecord("knight_barding"));
            M.attach(_actor, rec);
        }
        else if (_kind == "plate_inf")
        {
            T.equipLoadout(_actor, "scripts/items/weapons/greatsword", null, "scripts/items/armor/coat_of_plates", "scripts/items/helmets/full_helm");
            foreach (pk in ["perk_battle_forged", "perk_brawny", "perk_killing_frenzy", "perk_underdog"])
            {
                try { T.givePerk(_actor, "scripts/skills/perks/" + pk); } catch (eP) {}
            }
        }
        else if (_kind == "spear_shield")
        {
            T.equipLoadout(_actor, "scripts/items/weapons/fighting_spear", "scripts/items/shields/heater_shield", "scripts/items/armor/coat_of_plates", "scripts/items/helmets/full_helm");
            foreach (pk in ["perk_battle_forged", "perk_mastery_spear", "perk_shield_expert", "perk_underdog"])
            {
                try { T.givePerk(_actor, "scripts/skills/perks/" + pk); } catch (eP) {}
            }
        }
        else if (_kind == "horse_archer")
        {
            T.equipLoadout(_actor, "scripts/items/weapons/hunting_bow", null, "scripts/items/armor/mail_shirt", "scripts/items/helmets/aketon_cap");
            try { _actor.getItems().equip(::new("scripts/items/ammo/quiver_of_arrows")); } catch (eAm) {}
            try { _actor.getItems().addToBag(::new("scripts/items/weapons/shortsword")); } catch (eBg) {}
            T.setExactArmorWeight(_actor, 20);
            foreach (pk in ["perk_pale_mounted_archery", "perk_pale_wheel_about", "perk_mastery_bow", "perk_pathfinder"])
            {
                try { T.givePerk(_actor, "scripts/skills/perks/" + pk); } catch (eP) {}
            }
            local recA = M.newRecord("warhorse", { SkipTraits = true });
            M.putArmor(recA, M.newArmorRecord("linen_caparison"));
            M.attach(_actor, recA);
        }
        else if (_kind == "barrow_knight")
        {
            bp.Hitpoints = 105;
            bp.MeleeSkill = 86;
            bp.MeleeDefense = 26;
            _actor.getFlags().set("PalePermanentUndead", true);
            _actor.getFlags().set("undead", true);
            T.equipLoadout(_actor, "scripts/items/weapons/greatsword", null, "scripts/items/armor/coat_of_plates", "scripts/items/helmets/full_helm");
            try { T.givePerk(_actor, "scripts/skills/perks/perk_battle_forged"); } catch (eB) {}
        }
        else if (_kind == "grandmaster_unicorn")
        {
            bp.Hitpoints = 260;
            bp.MeleeSkill = 115;
            bp.MeleeDefense = 44;
            bp.RangedDefense = 24;
            T.equipLoadout(_actor, "scripts/items/weapons/two_handed_flanged_mace", null, "scripts/items/armor/coat_of_plates", "scripts/items/helmets/full_helm");
            T.setExactArmorWeight(_actor, 55);
            foreach (pk in ["perk_pale_mounted_combat", "perk_pale_trample", "perk_pale_wheel_about", "perk_pale_iron_hooves"])
                T.givePerk(_actor, "scripts/skills/perks/" + pk);
            local recU = M.newRecord("unicorn", { SkipTraits = true });
            if ("blessed_barding" in M.Armors)
                M.putArmor(recU, M.newArmorRecord("blessed_barding"));
            else
                M.putArmor(recU, M.newArmorRecord("knight_barding"));
            M.attach(_actor, recU);
        }
        _actor.getSkills().update();
        _actor.setHitpoints(_actor.getHitpointsMax());
        _actor.setFatigue(0);
        local mounts = { heavy_cav = "knight_warhorse", horse_archer = "warhorse", grandmaster_unicorn = "unicorn" };
        local state = M.getState(_actor);
        _checks.ok(_kind in mounts ? M.isMounted(_actor) && state.Mount.ID == mounts[_kind] : !M.isMounted(_actor),
            _kind + " has the specified mount or infantry status");
        _checks.ok(_actor.getItems().getItemAtSlot(::Const.ItemSlot.Mainhand) != null, _kind + " has a weapon");
    };

    // Attach heuristic military AI to Player-faction paired units so both sides fight autonomously without Plan B.
    local function attachHeuristicAI( _actor, _isRanged = false )
    {
        local agent = ::new(_isRanged ? "scripts/ai/tactical/agents/military_ranged_agent" : "scripts/ai/tactical/agents/military_melee_agent");
        agent.removeBehavior(::Const.AI.Behavior.ID.Retreat);
        if ("AI" in M && M.AI != null)
            M.AI.ensureAgentBehavior(agent, false);
        agent.finalizeBehaviors();
        agent.setActor(_actor);
        _actor.setAIAgent(agent);
        agent.onTurnStarted();
    };

    // Run one paired matchup leg inside an ALREADY-OPEN TacticalScene arena (zero world<->tactical reload overhead!).
    local function runPairedLegInArena( _arena, _prevUnits, _scenarioName, _legTag, _seed, _sideAKinds, _sideBKinds, _onDone, _checks )
    {
        T.beginMirrorLeg();
        ::Math.seedRandom(_seed);
        try { ::Time.setVirtualSpeed(60.0); } catch (eSpd) {}
        try
        {
            if (::Tactical.CameraDirector != null && !("_g8FastPatched" in ::Tactical.CameraDirector))
            {
                ::Tactical.CameraDirector._g8FastPatched <- true;
                ::Tactical.CameraDirector.addMoveToTileEvent <- function( ... ) {};
                ::Tactical.CameraDirector.addJumpToTileEvent <- function( ... ) {};
                ::Tactical.CameraDirector.addMoveSlowlyToTileEvent <- function( ... ) {};
                ::Tactical.CameraDirector.addDelay <- function( ... ) {};
            }
        }
        catch (eCam) {}
        local tsb = ::Tactical.TurnSequenceBar;

        // Move any surviving previous units out to map border (0..2, 0..8) before clearing arena tiles,
        // keeping at least 1 Faction.Player unit alive until the new Side A is spawned!
        local prevAlive = [];
        local pSlot = 0;
        foreach (u in _prevUnits)
        {
            if (u == null || ::MSU.isNull(u) || !u.isPlacedOnMap() || !u.isAlive())
                continue;
            local px = pSlot % 3;
            local py = pSlot / 3;
            pSlot += 1;
            local corner = ::Tactical.getTileSquare(px, py);
            if (corner != null && corner.IsEmpty)
                ::Tactical.getNavigator().teleport(u, corner, null, null, false, 0.0);
            prevAlive.push(u);
        }

        // Reset arena ground tiles cleanly (wrecks, corpses, fire, elevation).
        for (local x = _arena.X; x < _arena.X + _arena.W; ++x)
        {
            for (local y = _arena.Y; y < _arena.Y + _arena.H; ++y)
            {
                local tile = ::Tactical.getTileSquare(x, y);
                if (tile == null)
                    continue;
                if (!tile.IsOccupiedByActor)
                    T.clearTile(tile);
                tile.Level = 0;
                tile.Type = ::Const.Tactical.TerrainType.FlatGround;
                tile.IsBadTerrain = false;
                try { tile.Properties.remove("Corpse"); } catch (eC) {}
            }
        }

        PairRunner.Active = true;
        T.CombatLockEnd = true;

        local sideA = [], sideB = [];
        for (local i = 0; i < _sideAKinds.len(); ++i)
        {
            local ax = _arena.X + 1 + (i >= 6 ? 1 : 0);
            local ay = _arena.Y + 1 + (i % 6);
            local u = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Player, ax, ay);
            u.m.IsControlledByPlayer = false;
            buildArchetype(u, _sideAKinds[i], _checks);
            attachHeuristicAI(u, _sideAKinds[i] == "horse_archer");
            try
            {
                if (tsb.findEntityByID(tsb.m.AllEntities, u.getID()) == null)
                    tsb.addEntity(u);
            }
            catch (eAddA) {}
            sideA.push(u);
        }
        for (local j = 0; j < _sideBKinds.len(); ++j)
        {
            local bx = _arena.X + 11 - (j >= 6 ? 1 : 0);
            local by = _arena.Y + 1 + (j % 6);
            local u = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Enemy, bx, by);
            buildArchetype(u, _sideBKinds[j], _checks);
            attachHeuristicAI(u, _sideBKinds[j] == "horse_archer");
            try
            {
                if (tsb.findEntityByID(tsb.m.AllEntities, u.getID()) == null)
                    tsb.addEntity(u);
            }
            catch (eAddB) {}
            sideB.push(u);
        }

        // Now that new Side A (Faction.Player) & Side B (Faction.Enemy) are on the map, safely despawn previous units!
        foreach (oldU in prevAlive)
        {
            try { M.detach(oldU); } catch (eDet) {}
            try { tsb.removeEntity(oldU); } catch (eRem) {}
            T.despawnUnit(oldU);
        }

        T.revealArena(_arena.X + 7, _arena.Y + 5, 12);
        ::Tactical.Entities.m.IsCombatFinished = false;
        tsb.m.IsLocked = false;
        tsb.m.IsSkippingRound = false;
        tsb.m.IsWaitingRound = false;
        tsb.initNextRound();

        PairRunner.StartRound = ::Time.getRound();
        PairRunner.Round1DmgA = 0;
        PairRunner.Round1DmgB = 0;
        PairRunner.Round3LossA = 0;
        PairRunner.Round3LossB = 0;
        PairRunner.TotalDmgA = 0;
        PairRunner.TotalDmgB = 0;
        PairRunner.MaxSingleHit = 0;
        PairRunner.HeadHits = 0;
        PairRunner.BodyHits = 0;
        PairRunner.StartA = sideA.len();
        PairRunner.StartB = sideB.len();
        PairRunner.CurScenario = _scenarioName;
        PairRunner.CurLeg = _legTag;
        PairRunner.CurSeed = _seed;
        PairRunner.R3Captured = false;

        local allLegUnits = [];
        allLegUnits.extend(sideA);
        allLegUnits.extend(sideB);

        local watchFn = null;
        local lastTurn = "", idle = 0;
        watchFn = function( _tag )
        {
            local aliveA = 0, aliveB = 0;
            foreach (a in sideA)
                if (T.isOnField(a)) ++aliveA;
            foreach (b in sideB)
                if (T.isOnField(b)) ++aliveB;
            local r = ::Time.getRound() - PairRunner.StartRound + 1;
            if (!PairRunner.R3Captured && r >= 3)
            {
                PairRunner.R3Captured = true;
                PairRunner.Round3LossA = PairRunner.StartA - aliveA;
                PairRunner.Round3LossB = PairRunner.StartB - aliveB;
            }
            local current = tsb.getActiveEntity();
            local turn = r + "/" + (T.isOnField(current) ? current.getID() + "/" + current.getActionPoints() : "-");
            idle = turn == lastTurn ? idle + 1 : 0;
            lastTurn = turn;
            if (idle >= 150 && aliveA > 0 && aliveB > 0 && r < PairRunner.MaxRounds)
            {
                PairRunner.Active = false;
                _checks.ok(false, "no new actor, AP or round in " + _scenarioName + "/" + _legTag + " at " + turn);
                T.finishCase(0, "section_12_2_paired_suite", _checks);
                T.logGroupDone("g8");
                return;
            }
            if (aliveA == 0 || aliveB == 0 || r >= PairRunner.MaxRounds || !T.CombatActive)
            {
                PairRunner.Active = false;
                if (!PairRunner.R3Captured)
                {
                    PairRunner.Round3LossA = PairRunner.StartA - aliveA;
                    PairRunner.Round3LossB = PairRunner.StartB - aliveB;
                }
                local label = _scenarioName + "/" + _legTag;
                _checks.ok(aliveA == 0 || aliveB == 0 || r >= PairRunner.MaxRounds, label + " completed");
                _checks.ok(PairRunner.TotalDmgA + PairRunner.TotalDmgB > 0, label + " saw combat damage");
                local winner = aliveA > aliveB ? "A" : (aliveB > aliveA ? "B" : "DRAW");
                T.logPair(_scenarioName, {
                    leg = _legTag,
                    seed = _seed,
                    winner = winner,
                    rounds = r,
                    startA = PairRunner.StartA,
                    startB = PairRunner.StartB,
                    aliveA = aliveA,
                    aliveB = aliveB,
                    r1DmgA = PairRunner.Round1DmgA,
                    r1DmgB = PairRunner.Round1DmgB,
                    r3LossA = PairRunner.Round3LossA,
                    r3LossB = PairRunner.Round3LossB,
                    totDmgA = PairRunner.TotalDmgA,
                    totDmgB = PairRunner.TotalDmgB,
                    maxHit = PairRunner.MaxSingleHit,
                    headHits = PairRunner.HeadHits,
                    bodyHits = PairRunner.BodyHits
                });
                T.waitUntilIdle(function()
                {
                    _onDone(allLegUnits);
                });
                return;
            }
            ::Time.scheduleEvent(::TimeUnit.Real, 200, watchFn, null);
        };
        ::Time.scheduleEvent(::TimeUnit.Real, 250, watchFn, null);
    };

    // These are engine rule snapshots, not simulated battles or economy measurements.
    // Daily upkeep, real repair transactions and the battle clock are covered by G4 and G16.
    local function logRuleSnapshots()
    {
        local ramEx = M.ram({ Family = "horse", Tier = 3, Distance = 3, Turned = false, WheelBonus = false, Startled = false, AttackerMass = 130, Hooves = true, Braced = false });
        T.logPair("pair_06_oathbringer_exemplar_stress", {
            kind = "rules",
            exemplarRam3 = ramEx.Total,
            chargeMin2HAP = M.chargeCost({ Family = M.Families.horse, Record = M.newRecord("knight_warhorse", { SkipTraits = true }) }, null, 6).AP
        });
        T.logPair("pair_07_spectral_and_light_stress", {
            kind = "rules",
            lightRefund1APStep = M.lightRefund(1),
            lightRefund2APStep = M.lightRefund(2)
        });
        foreach (day in [45, 75, 150, 250])
        {
            local horse = M.Mounts.bone_warhorse;
            T.logPair("pair_09_sustained_10_battles_budget", {
                kind = "rules",
                day = day,
                enemyDayGate = M.Enemies.getDayMultiplier(day),
                mountBaseValue = horse.Value,
                dailyHalfUnits = M.undeadMountHalfUnits(horse),
                repairRatio = M.Coffins.getUndeadRepairRatio()
            });
        }
    };

    local function rep( _val, _n )
    {
        local out = [];
        for (local i = 0; i < _n; ++i)
            out.push(_val);
        return out;
    };

    local function concatArr( _a, _b )
    {
        local out = clone _a;
        foreach (x in _b)
            out.push(x);
        return out;
    };

    T.installBootstrap(mod, {
        Scenario = "scenario.pale_sovereign",
        Seed = "CAVTESTG8",
        OnWorldReady = function( _ws )
        {
            T.logGroupStart("g8", "Section 12.2 Paired Balance Benchmarks & Stress Scenarios");
            logRuleSnapshots();

            local mix84 = concatArr(rep("plate_inf", 8), rep("heavy_cav", 4));
            local scenarios = [
                { Name = "pair_01_6hcav_vs_6plate", Seed = 12201, A = rep("heavy_cav", 6), B = rep("plate_inf", 6) },
                { Name = "pair_02_6hcav_vs_6spearshield", Seed = 12202, A = rep("heavy_cav", 6), B = rep("spear_shield", 6) },
                { Name = "pair_03_12inf_vs_8inf4cav", Seed = 12203, A = rep("plate_inf", 12), B = mix84 },
                { Name = "pair_04_12cav_vs_8inf4cav", Seed = 12204, A = rep("heavy_cav", 12), B = mix84 },
                { Name = "pair_05_horse_archers_vs_melee", Seed = 12205, A = rep("horse_archer", 6), B = rep("plate_inf", 6) },
                { Name = "pair_08_grandmaster_vs_barrow_knights", Seed = 12208, A = ["grandmaster_unicorn"], B = rep("barrow_knight", 2) }
            ];
            local jobs = [];
            foreach (row in scenarios)
            {
                jobs.push({ Name = row.Name, Seed = row.Seed, Leg = "AB", A = row.A, B = row.B });
                jobs.push({ Name = row.Name, Seed = row.Seed, Leg = "BA", A = row.B, B = row.A });
            }

            local dummySpec = clone ::Const.World.Spawn.Troops.BanditThug;
            dummySpec.Faction <- ::Const.Faction.Enemy;
            dummySpec.Variant <- 0;

            T.startFlatCombat(_ws, "CavPair_AllLegs", [dummySpec], function( _ts )
            {
                local arena = T.prepareFlatArena(14, 10);
                local initialUnits = clone ::Tactical.Entities.getAllInstancesAsArray();
                local jIdx = { V = 0 }, checks = T.newChecker();
                local runNextJob = null;
                runNextJob = function( _prevUnits )
                {
                    if (jIdx.V >= jobs.len())
                    {
                        PairRunner.Active = false;
                        checks.note("completed=" + jobs.len());
                        T.finishCase(0, "section_12_2_paired_suite", checks);
                        T.logGroupDone("g8");
                        T.finishCombatAndContinue(_ts);
                        return;
                    }
                    local jb = jobs[jIdx.V];
                    jIdx.V += 1;
                    runPairedLegInArena(arena, _prevUnits, jb.Name, jb.Leg, jb.Seed, jb.A, jb.B, runNextJob, checks);
                };
                runNextJob(initialUnits);
            });
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
