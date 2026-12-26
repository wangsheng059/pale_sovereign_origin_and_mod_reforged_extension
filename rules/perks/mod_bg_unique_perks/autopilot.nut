local A = ::BGP.Autopilot <- {
    Actions = {},
    function add( id, targets, score )
    {
        this.Actions["actives." + id] <- { Targets = targets, Score = score };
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
page.addElement(::MSU.Class.BooleanSetting("bgpSmartFrontline", true, "远程评估等待与盾卫前顶", "战斗前期敌人无远程或远程弱于我方时原地等待，敌人进入 2 格内或同回合移动后即可攻击时再接敌，并优先由盾卫顶上举盾；本地 Plan B AI 后端在线时自动启用深层蒙特卡洛与神经网络推演。"));
page.addElement(::MSU.Class.BooleanSetting("bgpAutoEquippedNet", true, "自动投掷已手持投网", "开启智能前线时，即使关闭自动掏网，已直接装备在副手的投网仍会择机投向精锐或高威胁敌人。"));
page.addElement(::MSU.Class.BooleanSetting("bgpMicroRollout", true, "启用多步跨回合战局推演（离线）", "仅控制 AI 后端离线时的内置 Squirrel 跨回合衰减连续推演（γ=0.52，零延迟）；联机 Plan B 由后端在线状态与「远程评估等待与盾卫前顶」直接启用，不受此开关影响。"));
page.addElement(::MSU.Class.BooleanSetting("bgpShowPlanBHud", true, "显示 AI 实时运算面板", "开启自动战斗后在左下角弹出实时运算面板，展示胜势评估、搜索次数、Top-3 候选评分与战术决策流。"));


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
        PlanBCalls = 0,
        PlanBHits = 0,
        PlanBTimeouts = 0,
        PlanBStaleDrops = 0,
        PlanBRegimeSwitches = 0,
        PlanBAtomicOverrides = 0,
        PlanBAtomicFallbacks = 0,
        PlanBConsensusTop1 = 0,
        PlanBBaseMaterialized = 0,
        PlanBFollowUpHits = 0,
        PlanBFollowUpDrops = 0,
        PlanBMaxMs = 0.0,
        PlanBSamplesMs = [],
        StepSamplesMs = [],
        SlotSamplesMs = [],
        WholeStepSamplesMs = []
    },
    EnemyCasterSkills = [
        "actives.raise_undead", "actives.horror", "actives.miasma",
        "actives.insect_swarm", "actives.root", "actives.hex", "actives.sleep"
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
        this.Perf.PlanBCalls = 0;
        this.Perf.PlanBHits = 0;
        this.Perf.PlanBTimeouts = 0;
        this.Perf.PlanBStaleDrops = 0;
        this.Perf.PlanBRegimeSwitches = 0;
        this.Perf.PlanBAtomicOverrides = 0;
        this.Perf.PlanBAtomicFallbacks = 0;
        this.Perf.PlanBConsensusTop1 = 0;
        this.Perf.PlanBBaseMaterialized = 0;
        this.Perf.PlanBFollowUpHits = 0;
        this.Perf.PlanBFollowUpDrops = 0;
        this.Perf.PlanBMaxMs = 0.0;
        this.Perf.PlanBSamplesMs = [];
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
            StepStartTime = -1.0,
            PlanBActiveRegime = "R0_gen75_default",
            PlanBRegimeIdx = 0,
            PlanBMacroRounds = {},
            PlanBAtomicDone = {},
            PlanBAtomicCmd = null,
            PlanBFollowUp = null,
            PlanBParked = {},
            PlanBTurnTiles = {},
            PlanBLastExecAudit = null,
            PlanBRejectRetryKey = "",
            PlanBRejectRetryCount = 0,
            PlanBR1HadUndisc = false,
            PlanBSquadFocusID = -1,
            PlanBSquadLineAnchor = 0,
            PlanBSquadRound = -1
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
::include("mod_bg_unique_perks/autopilot/planb_templates_and_probe");
::include("mod_bg_unique_perks/autopilot/planb_actor_serializer");
::include("mod_bg_unique_perks/autopilot/planb_perks_serializer");
::include("mod_bg_unique_perks/autopilot/planb_mount_serializer");
::include("mod_bg_unique_perks/autopilot/planb_flight_serializer");
::include("mod_bg_unique_perks/autopilot/planb_board_serializer");
::include("mod_bg_unique_perks/autopilot/planb_gate_and_legal");
::include("mod_bg_unique_perks/autopilot/micro_rollout");
::include("mod_bg_unique_perks/autopilot/planb_client_and_hud");
::include("mod_bg_unique_perks/autopilot/frontline_planb_atomic_eval");
::include("mod_bg_unique_perks/autopilot/frontline_opening_and_rescue_eval");
::include("mod_bg_unique_perks/autopilot/frontline_stances_and_move_eval");
::include("mod_bg_unique_perks/autopilot/frontline_exec_modes");
