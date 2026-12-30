local A = ::BGP.Autopilot <- {
    Actions = {},
    function add( id, targets, score )
    {
        this.Actions["actives." + id] <- { Targets = targets, Score = score };
    },
    // Use final spell costs, including the active background, mastery and AP penalties.
    function canSequence( actor, first, second )
    {
        if (first==null || second==null || ::MSU.isNull(first) || ::MSU.isNull(second)) return false;
        // The live getters already include AdditionalActionPointCost on each spell.
        local ap=first.getActionPointCost()+second.getActionPointCost();
        return ap<=actor.getActionPoints() && first.getFatigueCost()+second.getFatigueCost()<=actor.getFatigueMax()-actor.getFatigue();
    },
    // Reforged reduces health and armor damage separately on accuracy rolls.
    // The vanilla fallback keeps the rules module usable without Reforged.
    function defenseFactors( skills )
    {
        local result={HP=1.0,Wear=1.0};
        foreach (pid in ["perk.nimble","perk.rf_poise"])
        {
            local defense=skills.getSkillByID(pid);
            if (defense==null || ::MSU.isNull(defense) || defense.isGarbage()) continue;
            try
            {
                result.HP*=defense.getHitpointsDamage();
                result.Wear*=defense.getArmorDamage();
            }
            catch(e)
            {
                if (pid=="perk.nimble") result.HP*=defense.getChance();
            }
        }
        return result;
    },
    function zone( actor, tile )
    {
        return tile.getZoneOfControlCountOtherThan(actor.getAlliedFactions());
    },
    function nearest( tiles, tile )
    {
        local distance = 99;
        foreach (other in tiles) distance = ::Math.min(distance, tile.getDistanceTo(other));
        return distance;
    },
    function countNear( tiles, center, range = 1 )
    {
        local count = 0;
        foreach (tile in tiles) if (tile.getDistanceTo(center) <= range) ++count;
        return count;
    },
    function corpseValue( tile )
    {
        local info = ::BGP.Necro.getInfo(::BGP.Necro.getCorpse(tile));
        return info == null ? 0 : ::Math.minf(1.8, info.MaxHP / 140.0 + info.Armor / 600.0);
    },
    function isPaleShotCorpse( tile )
    {
        local corpse = ::BGP.Necro.getCorpse(tile);
        return corpse != null && ("PaleShot" in corpse) && corpse.PaleShot;
    },
    function raiseCorpseValue( tile, isScourge )
    {
        local corpse = ::BGP.Necro.getCorpse(tile);
        if (corpse == null) return 0.0;
        if (("PaleShot" in corpse) && corpse.PaleShot)
            return isScourge ? 2.35 : 1.85;
        local info = ::BGP.Necro.getInfo(corpse);
        if (info == null) return 0.0;
        // Ordinary corpses preserve calibrated spell-hierarchy scaling below Infusion (11.88) & Reforge (12.95).
        return isScourge
            ? ::Math.minf(1.30, 0.45 + (info.MaxHP * 0.25) / 50.0 + (info.Armor * 0.25) / 200.0)
            : ::Math.minf(1.35, 0.35 + (info.MaxHP * 0.25) / 55.0 + (info.Armor * 0.25) / 190.0);
    },
    function weaponChance( s, t )
    {
        return ::Math.maxf(0.05, s.getHitchance(t.getEntity()) * 0.01);
    }
};

::MSU.AI.addBehavior("BGP_Tactics", "BGP.Tactics", 42, 200);
::MSU.AI.addBehavior("BGP_Frontline", "BGP.Frontline", 43, 200);
local page = ::Autopilot.msu.ModSettings.addPage("背景与亡灵");
page.addElement(::MSU.Class.BooleanSetting("bgpAutoBind", false, "自动收服敌方亡灵", "有空位时用驱役亡灵收服合格的濒死敌人。我方仆从始终由你决定是否收回。"));
page.addElement(::MSU.Class.BooleanSetting("bgpSmartFrontline", true, "远程评估与盾卫前顶", "敌方远程火力较弱时守住阵形，进入接敌范围后让盾卫优先前顶。"));
page.addElement(::MSU.Class.BooleanSetting("bgpAutoEquippedNet", true, "自动投掷已手持投网", "开启智能前线时，即使关闭自动掏网，已直接装备在副手的投网仍会择机投向精锐或高威胁敌人。"));
page.addElement(::MSU.Class.BooleanSetting("bgpMicroRollout", true, "本地多步推演", "综合本次行动和后续回合的收益，后续行动按 0.52 衰减。"));


// Tactical ranged assessment, hold-line gating, and shieldbearer vanguard helpers for Autopilot.
local F = A.Frontline <- {
    State = null,
    // Gen 65 + Gen 70 feature switches & continuous risk parameters (synced 1:1 with locked `best_crown_params.json`)
    FeatureSwitches = {
        FoWParticles = false,
        FoWLocalRollout = false,
        OpeningSlotMatch = true,
        DualTargetRollout = true,
        AsymRiskScore = false,
        EliteVolleyFocus = true,
        AsymTau = 16.0,
        AsymMovePos = 3.5,
        AsymMoveNeg = 5.8,
        G70R1ShieldBait = true,
        G70RangedMoveThenShoot = true,
        G70Reach2PreSurround = true,
        G70FlatRetreatKite = true,
        G74SmartBreakFree = true,
        G75MentorSmartRecover = true,
        // Gen 76 Plan A experimental switches cleanly stop-lossed after Blind76 (-0.94); Plan A stays on verified Gen 75 anchor
        G76BFHeavyR12CounterWait = false,
        G76NecroDecapitate = false,
        // Gen 77 Plan A experimental switches cleanly stop-lossed after ONE-SHOT Blind77 (-1.50); Plan A stays on verified Gen 75 anchor
        G77LichTieredSW = false,
        G77PetLateCleanupHold = false,
        // Gen 78 Phase 2 false-positive unban: unlock actives.rf_shield_bash for undead/zombie shieldbearers & high-fat living tanks vs heavy 2H elites
        G78ShieldBashUnban = true,
        // Gen 82 Phase 0.2 promoted 3-end aligned living & tactical base policy.
        G82LivingTactics = true
    },
    Perf = {
        StepKey = "",
        StepNetMs = 0.0,
        MaxStepNetMs = 0.0,
        Over1MsCount = 0,
        Gate65Triggers = 0,
        RolloutCalls = 0,
        DualTriggers = 0,
        SlotMatches = 0,
        G70P1Triggers = 0,
        G70P2Triggers = 0,
        G70P5Triggers = 0,
        G70P6Triggers = 0,
        G74BFDefer = 0,
        G75MentorRec = 0,
        G76BFWait = 0,
        G76Decap = 0,
        G77LichSW = 0,
        G77PetHold = 0,
        G78ShieldBash = 0,
        StepSamplesMs = [],
        SlotSamplesMs = [],
        WholeStepSamplesMs = []
    },
    EnemyCasterSkills = [
        "actives.raise_undead", "actives.horror", "actives.miasma",
        "actives.insect_swarm", "actives.root", "actives.hex", "actives.sleep",
        "actives.orc_shaman_skull_crack", "actives.orc_shaman_totem_gaze", "actives.orc_scar_bone_shard",
        "actives.pale_dark_swarm", "actives.pale_bat_tide", "actives.pale_crusader_sanctify",
        "actives.pale_crusader_redemption", "actives.pale_conqueror_awaken_guard"
    ],

    function resetPerfStats()
    {
        this.Perf.StepKey = "";
        this.Perf.StepNetMs = 0.0;
        this.Perf.MaxStepNetMs = 0.0;
        this.Perf.Over1MsCount = 0;
        this.Perf.Gate65Triggers = 0;
        this.Perf.RolloutCalls = 0;
        this.Perf.DualTriggers = 0;
        this.Perf.SlotMatches = 0;
        this.Perf.G70P1Triggers = 0;
        this.Perf.G70P2Triggers = 0;
        this.Perf.G70P5Triggers = 0;
        this.Perf.G70P6Triggers = 0;
        this.Perf.G74BFDefer = 0;
        this.Perf.G75MentorRec = 0;
        this.Perf.G76BFWait = 0;
        this.Perf.G76Decap = 0;
        this.Perf.G78ShieldBash = 0;
        this.Perf.StepSamplesMs = [];
        this.Perf.SlotSamplesMs = [];
        this.Perf.WholeStepSamplesMs = [];
    },

    function syncStepTimer( _actor )
    {
        if (_actor == null || ::MSU.isNull(_actor) || !_actor.isPlacedOnMap())
            return;
        local k = ::Time.getRound() + ":" + _actor.getID() + ":" + _actor.getActionPoints() + ":" + _actor.getTile().ID;
        if (this.Perf.StepKey != k)
        {
            if (this.Perf.StepKey != "")
            {
                if (this.Perf.StepSamplesMs.len() < 4096)
                    this.Perf.StepSamplesMs.push(this.Perf.StepNetMs);
                if (this.Perf.StepNetMs > this.Perf.MaxStepNetMs)
                    this.Perf.MaxStepNetMs = this.Perf.StepNetMs;
                if (this.Perf.StepNetMs >= 1.0)
                    ++this.Perf.Over1MsCount;
            }
            this.Perf.StepKey = k;
            this.Perf.StepNetMs = 0.0;
        }
    },

    function addStepNetElapsed( _actor, _tStartF, _isSlot = false )
    {
        local dtMs = (::Time.getExactTime() - _tStartF) * 1000.0;
        if (dtMs < 0.0) dtMs = 0.0;
        this.syncStepTimer(_actor);
        this.Perf.StepNetMs += dtMs;
        if (_isSlot && this.Perf.SlotSamplesMs.len() < 1024)
            this.Perf.SlotSamplesMs.push(dtMs);
        return dtMs;
    },

    function isStepOverBudget65( _actor )
    {
        this.syncStepTimer(_actor);
        if (this.Perf.StepNetMs >= 0.65)
        {
            ++this.Perf.Gate65Triggers;
            return true;
        }
        return false;
    },

    function tanhApprox( _x )
    {
        if (_x >= 4.5) return 1.0;
        if (_x <= -4.5) return -1.0;
        local e2x = ::Math.exp(2.0 * _x);
        return (e2x - 1.0) / (e2x + 1.0);
    },

    // Pure O(1) 1-tile adjacent movement AP & Fatigue estimate (avoids navigator.findPath during candidate filtering).
    function stepMoveCostO1( _actor, _fromTile, _toTile )
    {
        local cp = _actor.getCurrentProperties();
        local apCosts = null;
        local fatCosts = null;
        try { apCosts = _actor.getActionPointCosts(); } catch (e) {}
        try { fatCosts = _actor.getFatigueCosts(); } catch (e) {}
        local lvlAP = 1, lvlFat = 4;
        try { lvlAP = _actor.getLevelActionPointCost(); } catch (e) {}
        try { lvlFat = _actor.getLevelFatigueCost(); } catch (e) {}
        local mvAdd = 0, mvMult = 1.0, mvFatAdd = 0, mvFatMult = 1.0;
        try { mvAdd = cp.MovementAPCostAdditional; mvMult = cp.MovementAPCostMult; } catch (e) {}
        try { mvFatAdd = cp.MovementFatigueCostAdditional; mvFatMult = cp.MovementFatigueCostMult; } catch (e) {}
        local rawAP = (apCosts != null && _toTile.Type < apCosts.len()) ? apCosts[_toTile.Type] : 2;
        local rawFat = (fatCosts != null && _toTile.Type < fatCosts.len()) ? fatCosts[_toTile.Type] : 4;
        local dLvl = ::Math.max(0, _toTile.Level - _fromTile.Level);
        local sAP = ::Math.max(1, ::Math.floor((rawAP + mvAdd) * mvMult).tointeger()) + dLvl * lvlAP;
        local sFat = ::Math.max(0, ::Math.floor((rawFat + mvFatAdd) * mvFatMult).tointeger()) + dLvl * lvlFat;
        return { AP = sAP, Fat = sFat };
    },

    function resetState()
    {
        local barTag = "";
        try { if (::Tactical.TurnSequenceBar != null) barTag = "" + ::Tactical.TurnSequenceBar; } catch (e) {}
        this.State = {
            TurnBarTag = barTag,
            Round = -1,
            FlatRetreatR1Latched = false,
            FlatRetreatR1Decided = false,
            LastMinDist = 99,
            LastSquadAvgX = -1.0,
            LastSquadAvgY = -1.0,
            LastEnemyAvgX = -1.0,
            LastEnemyAvgY = -1.0,
            StallRounds = 0,
            HillBaitRounds = 0,
            HillCampStall = false,
            LastOffenseRound = 0,
            LastCurseRound = -99,
            StallBroken = false,
            MeleeJoined = false,
            OpeningPlan = null,
            AssessCache = null,
            UnitProfileRound = -1,
            UnitProfileCache = {},
            EnemyFieldAvg = null,
            InitialEnemyRef = null,
            ObsEnemies = {},
            BeliefParticles = [],
            BeliefCacheKey = null,
            SlotPlanRound = -1,
            SlotPlan = null,
            StepStartTime = -1.0
        };
    },

    function battleState()
    {
        local round = ::Time.getRound();
        local barTag = "";
        try { if (::Tactical.TurnSequenceBar != null) barTag = "" + ::Tactical.TurnSequenceBar; } catch (e) {}
        if (this.State == null || round < this.State.Round || (round == 1 && this.State.Round > 1)
            || (barTag != "" && this.State.TurnBarTag != "" && barTag != this.State.TurnBarTag))
            this.resetState();
        if (barTag != "" && this.State.TurnBarTag == "")
            this.State.TurnBarTag = barTag;
        return this.State;
    },

    function invalidateAssessCache()
    {
        if (this.State != null)
            this.State.AssessCache = null;
    },

    function isLivePlacedActor( _a )
    {
        return _a != null && !::MSU.isNull(_a) && _a.isAlive() && !_a.isDying() && _a.isPlacedOnMap() && _a.getTile() != null;
    },

    function isAssessInfoValid( _info )
    {
        if (_info == null)
            return false;
        foreach (foe in _info.Enemies)
            if (!this.isLivePlacedActor(foe))
                return false;
        foreach (ally in _info.AllAllies)
            if (!this.isLivePlacedActor(ally))
                return false;
        return true;
    }
};

// Load modular Autopilot tactical sub-systems in deterministic dependency order.
::include("mod_bg_unique_perks/autopilot/necro_and_perk_actions");
::include("mod_bg_unique_perks/autopilot/unit_and_weapon_profile");
::include("mod_bg_unique_perks/autopilot/battle_assessment");
::include("mod_bg_unique_perks/autopilot/tile_risk_and_spearwall_eval");
::include("mod_bg_unique_perks/autopilot/wait_and_hold");
::include("mod_bg_unique_perks/autopilot/opening_terrain");
::include("mod_bg_unique_perks/autopilot/frontline_movement");
::include("mod_bg_unique_perks/autopilot/nets_weapons_and_focus");
::include("mod_bg_unique_perks/autopilot/backline_and_pets");
::include("mod_bg_unique_perks/autopilot/aoe_and_skill_ev");
::include("mod_bg_unique_perks/autopilot/hooks_movement_and_stance");
::include("mod_bg_unique_perks/autopilot/hooks_attacks_and_support");
::include("mod_bg_unique_perks/autopilot/micro_rollout");
::include("mod_bg_unique_perks/autopilot/frontline_opening_and_rescue_eval");
::include("mod_bg_unique_perks/autopilot/frontline_stances_and_move_eval");
::include("mod_bg_unique_perks/autopilot/frontline_exec_modes");
