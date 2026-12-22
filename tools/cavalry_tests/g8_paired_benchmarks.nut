// Cavalry Test Group G8: Section 12.2 Paired Balance Benchmark & Stress Scenarios.
// Emits structured [CAV_PAIR] metrics across paired side-swapped battles and controlled stress fixtures.
// Uses pure heuristic AI (no Plan B cavalry integration).

local mod = ::Hooks.register("z_tmp_cavalry_test_g8", "1.0.0", "Cavalry Test Group G8 Paired Benchmarks");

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

    local PairRunner = {
        Active = false,
        MaxRounds = 18,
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

    // Track paired battle telemetry cleanly on actor damage.
    mod.hook("scripts/entity/tactical/actor", function(q)
    {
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
                    if (::Time.getRound() <= 1)
                        PairRunner.Round1DmgA += dmg;
                }
                else
                {
                    PairRunner.TotalDmgB += dmg;
                    if (::Time.getRound() <= 1)
                        PairRunner.Round1DmgB += dmg;
                }
            }
            return ret;
        };
    });

    // Helper: configure a standardized unit archetype with matched baseline budget/perks.
    local function buildArchetype( _actor, _kind )
    {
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
            local rec = M.newRecord("knight_warhorse");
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
            T.setExactArmorWeight(_actor, 20);
            foreach (pk in ["perk_pale_mounted_archery", "perk_pale_wheel_about", "perk_mastery_bow", "perk_pathfinder"])
            {
                try { T.givePerk(_actor, "scripts/skills/perks/" + pk); } catch (eP) {}
            }
            local recA = M.newRecord("warhorse");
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
            local uID = ("unicorn" in M.Mounts) ? "unicorn" : "knight_warhorse";
            local recU = M.newRecord(uID);
            if ("blessed_barding" in M.Armors)
                M.putArmor(recU, M.newArmorRecord("blessed_barding"));
            else
                M.putArmor(recU, M.newArmorRecord("knight_barding"));
            M.attach(_actor, recU);
        }
        _actor.getSkills().update();
        _actor.setHitpoints(_actor.getHitpointsMax());
        _actor.setFatigue(0);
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

    // Run one paired matchup leg on flat plains and log structured [CAV_PAIR] metrics.
    local function runPairedLeg( _ws, _scenarioName, _legTag, _seed, _sideAKinds, _sideBKinds, _onDone )
    {
        ::Math.seedRandom(_seed);
        local dummySpec = clone ::Const.World.Spawn.Troops.BanditThug;
        dummySpec.Faction <- ::Const.Faction.Enemy;
        dummySpec.Variant <- 0;

        T.startFlatCombat(_ws, "CavPair_" + _scenarioName + "_" + _legTag, [dummySpec], function( _ts )
        {
            local arena = T.prepareFlatArena(14, 10);
            // Clear initial roster & enemy spawn from arena center.
            local existing = clone ::Tactical.Entities.getAllInstancesAsArray();
            foreach (u in existing)
            {
                if (u != null && !::MSU.isNull(u) && u.isPlacedOnMap())
                    T.despawnUnit(u);
            }

            local sideA = [], sideB = [];
            for (local i = 0; i < _sideAKinds.len(); ++i)
            {
                local ax = arena.X + 1 + (i >= 6 ? 1 : 0);
                local ay = arena.Y + 1 + (i % 6);
                local u = T.spawnUnit("scripts/entity/tactical/humans/footman", ::Const.Faction.Player, ax, ay);
                buildArchetype(u, _sideAKinds[i]);
                attachHeuristicAI(u, _sideAKinds[i] == "horse_archer");
                sideA.push(u);
            }
            for (local j = 0; j < _sideBKinds.len(); ++j)
            {
                local bx = arena.X + 11 - (j >= 6 ? 1 : 0);
                local by = arena.Y + 1 + (j % 6);
                local u = T.spawnUnit("scripts/entity/tactical/humans/footman", ::Const.Faction.Enemy, bx, by);
                buildArchetype(u, _sideBKinds[j]);
                if ("AI" in M && M.AI != null && u.getAIAgent() != null)
                    M.AI.ensureAgentBehavior(u.getAIAgent(), true);
                sideB.push(u);
            }
            T.revealArena(arena.X + 7, arena.Y + 5, 12);

            PairRunner.Active = true;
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
            T.CombatLockEnd = false;

            // Watch battle progress up to MaxRounds and capture Round-3 casualties & final outcome.
            local watchFn = null;
            watchFn = function( _tag )
            {
                local aliveA = 0, aliveB = 0;
                foreach (a in sideA)
                    if (a != null && !::MSU.isNull(a) && a.isAlive() && !a.isDying()) ++aliveA;
                foreach (b in sideB)
                    if (b != null && !::MSU.isNull(b) && b.isAlive() && !b.isDying()) ++aliveB;
                local r = ::Time.getRound();
                if (!PairRunner.R3Captured && r >= 3)
                {
                    PairRunner.R3Captured = true;
                    PairRunner.Round3LossA = PairRunner.StartA - aliveA;
                    PairRunner.Round3LossB = PairRunner.StartB - aliveB;
                }
                if (aliveA == 0 || aliveB == 0 || r >= PairRunner.MaxRounds || !T.CombatActive)
                {
                    PairRunner.Active = false;
                    if (!PairRunner.R3Captured)
                    {
                        PairRunner.Round3LossA = PairRunner.StartA - aliveA;
                        PairRunner.Round3LossB = PairRunner.StartB - aliveB;
                    }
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
                    T.finishCombatAndContinue(_ts);
                    return;
                }
                ::Time.scheduleEvent(::TimeUnit.Real, 250, watchFn, null);
            };
            ::Time.scheduleEvent(::TimeUnit.Real, 300, watchFn, null);
        }, _onDone);
    };

    // Controlled stress telemetry for Section 12.2 rows 4, 5 & 7 (combos + 10-battle economy ledger).
    local function runStressAndEconomyTelemetry( _ws )
    {
        // Row 4: Oathbringer + Fresh & Furious + Vigorous Assault / Champion Exemplar + 4 Horsemanship.
        local ramEx = M.ram({ Family = "horse", Tier = 3, Distance = 3, Turned = false, WheelBonus = false, Startled = false, Weight = 55, Hooves = true, Braced = false });
        T.logPair("pair_06_oathbringer_exemplar_stress", {
            exemplarRam3 = ramEx.Total,
            chargeMin2HAP = M.chargeCost({ Family = M.Families.horse, Record = M.newRecord("knight_warhorse") }, true).AP,
            freshSpendFixed = 1
        });

        // Row 5: Spectral Knight + Armor-Piercing Chill + Death Infusion & Light Cav + Pathfinder + Sinew Graft.
        local res100Pass = ::Math.min(15, M.floor(100 * 0.10).tointeger());
        local res100MainHooves = ::Math.min(30, M.floor(100 * 0.20).tointeger());
        T.logPair("pair_07_spectral_and_light_stress", {
            spectralPassCapPerFoe = res100Pass,
            spectralPass2Foes = res100Pass * 2,
            spectralMainHooves = res100MainHooves,
            lightRefund1APStep = M.lightRefund(1),
            lightRefund2APStep = M.lightRefund(2)
        });

        // Row 7: 10-battle sustained maintenance & Day 45/75/150/250 milestone budget projection.
        local horseCost = ("bone_warhorse" in M.Mounts) ? M.Mounts.bone_warhorse.Value : 600;
        local totalEmbalmCorpses = 0;
        local dur = 50;
        for (local b = 1; b <= 10; ++b)
        {
            dur = ::Math.max(10, dur - 18); // average 18 durability lost per battle
            local heal = M.floor(50 * 0.35).tointeger(); // 35% Queue embalm rate
            dur = ::Math.min(50, dur + heal);
            totalEmbalmCorpses += 1;
        }
        foreach (day in [45, 75, 150, 250])
        {
            local gateMult = day < 50 ? 0.0 : (day < 100 ? 0.5 : 1.0);
            T.logPair("pair_09_sustained_10_battles_budget", {
                day = day,
                enemyDayGate = gateMult,
                mountBaseValue = horseCost,
                tenBattleEmbalmCorpses = totalEmbalmCorpses,
                endDur = dur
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
            runStressAndEconomyTelemetry(_ws);

            local mix84 = concatArr(rep("plate_inf", 8), rep("heavy_cav", 4));
            local jobs = [
                { Name = "pair_01_6hcav_vs_6plate", Leg = "AB", Seed = 12201, A = rep("heavy_cav", 6), B = rep("plate_inf", 6) },
                { Name = "pair_01_6hcav_vs_6plate", Leg = "BA", Seed = 12201, A = rep("plate_inf", 6), B = rep("heavy_cav", 6) },
                { Name = "pair_02_6hcav_vs_6spearshield", Leg = "AB", Seed = 12202, A = rep("heavy_cav", 6), B = rep("spear_shield", 6) },
                { Name = "pair_02_6hcav_vs_6spearshield", Leg = "BA", Seed = 12202, A = rep("spear_shield", 6), B = rep("heavy_cav", 6) },
                { Name = "pair_03_12inf_vs_8inf4cav", Leg = "AB", Seed = 12203, A = rep("plate_inf", 12), B = mix84 },
                { Name = "pair_03_12inf_vs_8inf4cav", Leg = "BA", Seed = 12203, A = mix84, B = rep("plate_inf", 12) },
                { Name = "pair_04_12cav_vs_8inf4cav", Leg = "AB", Seed = 12204, A = rep("heavy_cav", 12), B = mix84 },
                { Name = "pair_04_12cav_vs_8inf4cav", Leg = "BA", Seed = 12204, A = mix84, B = rep("heavy_cav", 12) },
                { Name = "pair_05_horse_archers_vs_melee", Leg = "AB", Seed = 12205, A = rep("horse_archer", 6), B = rep("plate_inf", 6) },
                { Name = "pair_05_horse_archers_vs_melee", Leg = "BA", Seed = 12205, A = rep("plate_inf", 6), B = rep("horse_archer", 6) },
                { Name = "pair_08_grandmaster_vs_barrow_knights", Leg = "AB", Seed = 12208, A = ["grandmaster_unicorn"], B = rep("barrow_knight", 2) }
            ];

            local jIdx = { V = 0 };
            local runNextJob = null;
            runNextJob = function()
            {
                if (jIdx.V >= jobs.len())
                {
                    T.pass(0, "section_12_2_paired_suite", "completed=" + jobs.len());
                    T.logGroupDone("g8");
                    return;
                }
                local jb = jobs[jIdx.V];
                jIdx.V += 1;
                runPairedLeg(_ws, jb.Name, jb.Leg, jb.Seed, jb.A, jb.B, runNextJob);
            };
            runNextJob();
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
