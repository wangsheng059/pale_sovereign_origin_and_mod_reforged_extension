// Standalone Squirrel unit test for Gen 91 Step 0.1:
// 1) All 5 target Squirrel modules load cleanly in the Squirrel 3.2 VM with zero syntax errors;
// 2) Static + runtime checks for Spearwall 4-part synergy (Kill-Zone Sanctuary, Funnel Prey,
//    Pre-Spearwall Yield Wait, localized engaged_allies_pre) & Tank Contested High Ground;
// 3) Mode 3 relaxed engaged shooter check + walk-plus-strike threat range + wait_yield_spearwall;
// 4) P3_PAL_01 req_seq=37 (step_ranged_free_melee reachability/charge/reach-2) and req_seq=8
//    (step_post_unaffordable alignment after tactical_navigator detour) runtime execution tests.
// Run with sq.exe from mod_src (or mod_src/tools).

::MSU <- {
    isNull = @(x) x == null,
    isKindOf = @(obj, name) obj != null && ("__kind" in obj) && obj.__kind == name
};
::Hooks <- {
    QueueBucket = { VeryLate = 1, Last = 2 },
    hasMod = @(id) false
};
::Const <- {
    Faction = { Player = 1, PlayerAnimals = 3 },
    ItemSlot = { Accessory = 8, Ammo = 4, Bag = 3, Mainhand = 1, Offhand = 2 },
    SkillType = { Active = 1, Passive = 2, TemporaryInjury = 4 },
    SkillOrder = { OffensiveTargeted = 50, VeryLast = 100 },
    BodyPart = { Body = 0, Head = 1 },
    Items = {
        ItemType = { MeleeWeapon = 1, Weapon = 2, TwoHanded = 4, Ammo = 8, Shield = 16, RangedWeapon = 32 },
        WeaponType = { Axe = 1, Cleaver = 2, Dagger = 3, Flail = 4, Hammer = 5, Mace = 6, Spear = 7, Sword = 8, Bow = 9, Crossbow = 10, Firearm = 11, Musical = 12 },
        AmmoType = { Arrows = 1, Bolts = 2, Powder = 3 }
    },
    MoraleState = { Fleeing = 0, Breaking = 1, Wavering = 2, Steady = 3, Confident = 4, Ignore = 5 },
    Movement = { AutoEndTurnBelowAP = 2 },
    AI = { Behavior = { ID = { BGP_Frontline = 99 }, Score = { Zero = 0 }, ZoneOfControlAPPenalty = 0 } }
};
::Math <- {
    abs = @(n) n < 0 ? -n : n,
    min = @(a, b) a < b ? a : b,
    max = @(a, b) a > b ? a : b,
    maxf = @(a, b) a > b ? a : b,
    minf = @(a, b) a < b ? a : b,
    floor = floor,
    ceil = @(n) ::ceil(n),
    round = @(n) floor(n + 0.5)
};
local mockRound = 2;
::Time <- { getRound = @() mockRound, getRealTimeF = @() 0.0, getExactTime = @() 0.0 };
::inherit <- @(path, obj) obj;
::Autopilot <- {
    isUnderAIControl = @(u) true,
    conf = @(k) true
};
::BGP <- {
    HooksMod = {
        hook = function(path, fn) {},
        queue = function(deps, fn, bucket = 0) {}
    },
    Autopilot = {
        Frontline = {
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
                G70R1ShieldBait = false,
                G70RangedMoveThenShoot = true,
                G70Reach2PreSurround = true,
                G70FlatRetreatKite = false,
                G74SmartBreakFree = true,
                G75MentorSmartRecover = true,
                G76BFHeavyR12CounterWait = false,
                G76NecroDecapitate = false,
                G77LichTieredSW = false,
                G77PetLateCleanupHold = false,
                G78ShieldBashUnban = true,
                G82LivingTactics = true
            },
            EnemyCasterSkills = [
                "actives.raise_undead", "actives.horror", "actives.miasma",
                "actives.insect_swarm", "actives.root", "actives.hex", "actives.sleep"
            ],
            State = {
                MeleeJoined = false,
                UnitProfileRound = -1,
                UnitProfileCache = {},
                PlanBActiveRegime = "R0_gen75_default",
                PlanBAtomicCmd = null,
                PlanBAtomicDone = {},
                PlanBMacroRounds = {},
                PlanBFollowUp = null,
                PlanBParked = {},
                PlanBLastExecAudit = null,
                PlanBRejectRetryKey = "",
                PlanBRejectRetryCount = 0,
                SlotPlanRound = -1,
                SlotPlan = null,
                SlotPlanKey = ""
            },
            function battleState() { return this.State; },
            function addStepNetElapsed(...) {},
            function isLivePlacedActor( _a ) {
                return _a != null && !::MSU.isNull(_a) && _a.isAlive() && !_a.isDying() && _a.isPlacedOnMap() && _a.getTile() != null;
            }
        }
    },
    hasShield = function(u) {
        if (u == null) return false;
        try { return ("hasShFlag" in u) ? u.hasShFlag : false; } catch (e) { return false; }
    }
};

// Detect whether cwd is mod_src/ or mod_src/tools/
local rootPrefix = "";
try {
    local probeF = ::file("rules/perks/scripts/ai/bgp_autopilot_frontline.nut", "r");
    probeF.close();
} catch (eProbe) {
    rootPrefix = "../";
}

// Fast file text reader avoiding quadratic char concat or recursive self-capture in Squirrel 3.2
local function readFileText(relPath) {
    local f = ::file(rootPrefix + relPath, "r");
    local n = f.len();
    local b = f.readblob(n);
    f.close();
    local chunks = [];
    local piece = "";
    b.seek(0);
    for (local i = 0; i < n; ++i)
    {
        piece += b.readn('b').tochar();
        if (piece.len() >= 128)
        {
            chunks.push(piece);
            piece = "";
        }
    }
    if (piece.len() > 0) chunks.push(piece);
    while (chunks.len() > 1)
    {
        local nextC = [];
        for (local i = 0; i < chunks.len(); i += 2)
            nextC.push(i + 1 < chunks.len() ? (chunks[i] + chunks[i + 1]) : chunks[i]);
        chunks = nextC;
    }
    return chunks.len() > 0 ? chunks[0] : "";
}

local function readFileContainsAll(relPath, needles) {
    local txt = readFileText(relPath);
    foreach (nd in needles)
    {
        if (txt.find(nd) == null)
            throw "Missing required text in " + relPath + ": " + nd;
    }
    return txt;
}

// Concatenate a primary module with optional split sibling modules before checking needles.
local function readFamilyContainsAll(relPaths, needles) {
    if (relPaths.len() == 0)
        throw "Empty module family path list";
    local txt = readFileText(relPaths[0]);
    for (local i = 1; i < relPaths.len(); ++i)
    {
        try {
            txt += "\n" + readFileText(relPaths[i]);
        } catch (eSib) {}
    }
    foreach (nd in needles)
    {
        if (txt.find(nd) == null)
            throw "Missing required text in " + relPaths[0] + ": " + nd;
    }
    return txt;
}

// --- Part 1: Static source contract assertions across all 5 files ---
readFamilyContainsAll([
    "rules/perks/mod_bg_unique_perks/autopilot/battle_assessment.nut",
    "rules/perks/mod_bg_unique_perks/autopilot/unit_and_weapon_profile.nut",
    "rules/perks/mod_bg_unique_perks/autopilot/tile_risk_and_spearwall_eval.nut"
], [
    "function isAlliedSpearwallKillZoneTile",
    "function isSpearwallFunnelPrey",
    "function hasPreSpearwallYieldAlly",
    "function isPreSpearwallForwardScreenTile",
    "function evaluateSpearwallPotential",
    "localEngagedAllies"
]);

readFileContainsAll("rules/perks/mod_bg_unique_perks/autopilot/wait_and_hold.nut", [
    "mode3HealthyEngaged",
    "function canEnemyMeleeThreatenTile",
    "walkSteps",
    "wait_yield_spearwall",
    "hasPreSpearwallYieldAlly",
    "function isContestedForwardHighGroundForTank",
    "EmptyHillTrap",
    "hcUsUp",
    "hcFoeDown",
    "function canShieldDislodgeAndSeizeHighGround"
]);

readFileContainsAll("rules/perks/mod_bg_unique_perks/autopilot/frontline_movement.nut", [
    "isAlliedSpearwallKillZoneTile",
    "isPreSpearwallForwardScreenTile",
    "isZoCPinOnlySpearwallFunnelPrey",
    "isContestedForwardHighGroundForTank",
    "evaluateTileSpearwallAndTankSynergy",
    "uphill.EmptyHillTrap"
]);

readFileContainsAll("rules/perks/mod_bg_unique_perks/autopilot/hooks_movement_and_stance.nut", [
    "isAlliedSpearwallKillZoneTile",
    "isPreSpearwallForwardScreenTile",
    "isZoCPinOnlySpearwallFunnelPrey",
    "isContestedForwardHighGroundForTank",
    "evaluateTileSpearwallAndTankSynergy",
    "LocalEngagedAllies",
    "bestSurr",
    "descentPen",
    "canShieldDislodgeAndSeizeHighGround",
    "killFirstVeto"
]);

readFamilyContainsAll([
    "rules/perks/scripts/ai/bgp_autopilot_frontline.nut",
    "rules/perks/mod_bg_unique_perks/autopilot/frontline_planb_atomic_eval.nut",
    "rules/perks/mod_bg_unique_perks/autopilot/frontline_opening_and_rescue_eval.nut",
    "rules/perks/mod_bg_unique_perks/autopilot/frontline_stances_and_move_eval.nut",
    "rules/perks/mod_bg_unique_perks/autopilot/frontline_exec_modes.nut"
], [
    "ezSA == 0 && dmSA == 3",
    "actives.rf_swordmaster_charge",
    "actives.line_breaker",
    "getIdealRange() >= 2",
    "navPinSA.findPath(eftSA, nbSA, navStEf, 0)",
    "step_ranged_free_melee",
    "step_post_unaffordable",
    "coveredZoCMv",
    "move_covered_zoc_unusable",
    "ranged_anti_wander_guard"
]);

// --- Part 2: Load all target Squirrel modules into live VM (verifies zero syntax errors) ---
::Tactical <- {
    State = { isAutoRetreat = @() false, m = { TacticalScreen = null } },
    Entities = { getAllInstances = @() [[], []], getInstancesOfFaction = @(fac) [], isEnemyRetreating = @() false },
    TurnSequenceBar = {
        m = { CurrentEntities = [] },
        canEntityWait = @(e) !e.isWaitActionSpent(),
        entityWaitTurn = function(e) { e.waitSpent = true; }
    },
    getNavigator = @() null,
    getEntityByID = @(id) null,
    isValidTileSquare = @(x, y) false,
    getTileSquare = @(x, y) null,
    getMapSize = @() { X = 24, Y = 24 }
};

dofile(rootPrefix + "rules/perks/mod_bg_unique_perks/autopilot/battle_assessment.nut");
dofile(rootPrefix + "rules/perks/mod_bg_unique_perks/autopilot/wait_and_hold.nut");
dofile(rootPrefix + "rules/perks/mod_bg_unique_perks/autopilot/opening_terrain.nut");
dofile(rootPrefix + "rules/perks/mod_bg_unique_perks/autopilot/aoe_and_skill_ev.nut");
dofile(rootPrefix + "rules/perks/mod_bg_unique_perks/autopilot/nets_weapons_and_focus.nut");
dofile(rootPrefix + "rules/perks/mod_bg_unique_perks/autopilot/frontline_movement.nut");
dofile(rootPrefix + "rules/perks/mod_bg_unique_perks/autopilot/hooks_movement_and_stance.nut");
dofile(rootPrefix + "rules/perks/mod_bg_unique_perks/autopilot/micro_rollout.nut");
dofile(rootPrefix + "rules/perks/scripts/ai/bgp_autopilot_frontline.nut");

local F = ::BGP.Autopilot.Frontline;
// Save original functions before earlier test sections override them for isolated stubs
local origEvaluateTacticalWait = F.evaluateTacticalWait;
local origIsBadOpeningProtrusion = F.isBadOpeningProtrusionOrDescent;
local origShouldActorHold = F.shouldActorHold;
local origHasRangedShotAvailable = F.hasRangedShotAvailable;
local origIsRangedBaitPhase1Active = F.isRangedBaitPhase1Active;
local origAssessBattle = F.assessBattle;
local origCanMeaningfullyWait = F.canMeaningfullyWait;
local origIsUnreachableFleeingTarget = F.isUnreachableFleeingTarget;
assert(typeof F.isAlliedSpearwallKillZoneTile == "function");
assert(typeof F.isSpearwallFunnelPrey == "function");
assert(typeof F.hasPreSpearwallYieldAlly == "function");
assert(typeof F.isPreSpearwallForwardScreenTile == "function");
assert(typeof F.evaluateSpearwallPotential == "function");
assert(typeof F.isContestedForwardHighGroundForTank == "function");
assert(typeof F.canEnemyMeleeThreatenTile == "function");
assert(typeof F.evaluateTacticalWait == "function");
assert(typeof F.canShieldDislodgeAndSeizeHighGround == "function");

// --- Part 3: Hex grid & mock helpers for runtime behavioral tests ---
local hexDistXY = null;
hexDistXY = function(x1, y1, x2, y2) {
    local r1 = y1 - ((x1 - (x1 & 1)) / 2);
    local r2 = y2 - ((x2 - (x2 & 1)) / 2);
    local dq = x2 - x1;
    local dr = r2 - r1;
    local ds = -dq - dr;
    local a = ::Math.abs(dq);
    local b = ::Math.abs(dr);
    local c = ::Math.abs(ds);
    return a > b ? (a > c ? a : c) : (b > c ? b : c);
};

local tilesByKey = {};
local allTiles = [];
local getMockTile = null;
getMockTile = function(x, y) {
    if (x < 0 || y < 0 || x >= 24 || y >= 24) return null;
    local key = x + "," + y;
    if (key in tilesByKey) return tilesByKey[key];
    local t = {
        ID = y * 24 + x,
        Level = 0,
        Type = 0,
        SquareCoords = { X = x, Y = y },
        Properties = { Effect = null, IsMarkedForImpact = false },
        IsEmpty = true,
        IsOccupiedByActor = false,
        IsBadTerrain = false,
        IsDiscovered = true,
        IsVisibleForPlayer = true,
        OccActor = null,
        ZocBySide = { [1] = 0, [2] = 0 },
        getEntity = function() { return this.OccActor; },
        getDistanceTo = function(other) {
            return hexDistXY(this.SquareCoords.X, this.SquareCoords.Y, other.SquareCoords.X, other.SquareCoords.Y);
        },
        getZoneOfControlCountOtherThan = function(alliedFacs) {
            local allyFac = (alliedFacs != null && alliedFacs.len() > 0) ? alliedFacs[0] : 1;
            local oppFac = (allyFac == 1) ? 2 : 1;
            return (oppFac in this.ZocBySide) ? this.ZocBySide[oppFac] : 0;
        },
        hasLineOfSightTo = @(other, vis) true,
        _dirOffset = function(dir) {
            local evenX = ((this.SquareCoords.X & 1) == 0);
            if (dir == 0) return [0, 1];
            if (dir == 1) return evenX ? [1, 0] : [1, 1];
            if (dir == 2) return evenX ? [1, -1] : [1, 0];
            if (dir == 3) return [0, -1];
            if (dir == 4) return evenX ? [-1, -1] : [-1, 0];
            if (dir == 5) return evenX ? [-1, 0] : [-1, 1];
            return null;
        },
        hasNextTile = function(dir) {
            if (dir < 0 || dir >= 6) return false;
            local off = this._dirOffset(dir);
            local nx = this.SquareCoords.X + off[0];
            local ny = this.SquareCoords.Y + off[1];
            return nx >= 0 && ny >= 0 && nx < 24 && ny < 24;
        },
        getNextTile = function(dir) {
            local off = this._dirOffset(dir);
            return getMockTile(this.SquareCoords.X + off[0], this.SquareCoords.Y + off[1]);
        },
        getDirectionTo = function(other) {
            local bestDir = 0;
            local bestD = 9999;
            for (local dir = 0; dir < 6; ++dir)
            {
                if (!this.hasNextTile(dir)) continue;
                local nt = this.getNextTile(dir);
                if (nt.ID == other.ID) return dir;
                local dd = nt.getDistanceTo(other);
                if (dd < bestD)
                {
                    bestD = dd;
                    bestDir = dir;
                }
            }
            return bestDir;
        },
        getNeighbors = function() {
            local res = [];
            for (local dir = 0; dir < 6; ++dir)
            {
                if (this.hasNextTile(dir))
                    res.push(this.getNextTile(dir));
            }
            return res;
        }
    };
    tilesByKey[key] <- t;
    allTiles.push(t);
    return t;
}

local function resetGrid() {
    foreach (t in allTiles) {
        t.Level = 0;
        t.Type = 0;
        t.IsEmpty = true;
        t.IsOccupiedByActor = false;
        t.OccActor = null;
        t.ZocBySide = { [1] = 0, [2] = 0 };
        t.Properties = { Effect = null, IsMarkedForImpact = false };
    }
}

local function makeSkill(sid, apCost = 4, fatCost = 10, maxR = 1, isRng = false, isAtk = true) {
    return {
        m = {
            IsActive = true,
            IsAttack = isAtk,
            IsTargeted = (maxR > 0),
            IsRanged = isRng,
            IsWeaponSkill = isAtk,
            IsAOE = false,
            FatigueCost = fatCost,
            FatigueCostMult = 1.0
        },
        sid = sid,
        apCost = apCost,
        fatCost = fatCost,
        maxR = maxR,
        minR = 1,
        getID = function() { return this.sid; },
        getActionPointCost = function() { return this.apCost; },
        getFatigueCost = function() { return this.fatCost; },
        getMinRange = function() { return this.minR; },
        getMaxRange = function() { return this.maxR; },
        isAttack = function() { return this.m.IsAttack; },
        isRanged = function() { return this.m.IsRanged; },
        isHidden = @() false,
        isUsable = @() true,
        isAffordable = @() true,
        isUsableOn = @(t, o = null) true,
        getHitchance = @(tgt) 75,
        getExpectedDamage = @(tgt) { HitpointDamage = 35, DirectDamage = 10 }
    };
}

local function makeActor(id, fac, x, y) {
    local t = getMockTile(x, y);
    local skMap = {};
    local skList = [];
    local skContainer = {
        skMap = skMap,
        m = { Skills = skList },
        hasSkill = function(sid) { return (sid in this.skMap) && this.skMap[sid] != null; },
        getSkillByID = function(sid) { return (sid in this.skMap) ? this.skMap[sid] : null; },
        getAllSkillsOfType = @(tp) this.m.Skills,
        addMock = function(sid, obj = true) {
            this.skMap[sid] <- obj;
            if (typeof obj == "table") this.m.Skills.push(obj);
        }
    };
    local props = {
        IsStunned = false,
        IsRooted = false,
        IsImmuneToFire = false,
        IsImmuneToKnockBackAndGrab = false,
        FatigueEffectMult = 1.0,
        FatigueOnSkillUse = 0,
        SkillCostAdjustments = [],
        MovementAPCostAdditional = 0,
        MovementAPCostMult = 1.0,
        MovementFatigueCostAdditional = 0,
        MovementFatigueCostMult = 1.0,
        DamageRegularMin = 40,
        DamageRegularMax = 60,
        MeleeSkill = 75,
        RangedSkill = 55,
        MeleeDefense = 15,
        RangedDefense = 10,
        Vision = 7,
        ActionPoints = 9,
        AdditionalActionPointCost = 0,
        FatigueRecoveryRate = 15,
        getMeleeSkill = function() { return this.MeleeSkill; },
        getRangedSkill = function() { return this.RangedSkill; },
        getMeleeDefense = function() { return this.MeleeDefense; },
        getRangedDefense = function() { return this.RangedDefense; },
        getVision = function() { return this.Vision; },
        getRegularDamageAverage = function() { return (this.DamageRegularMin + this.DamageRegularMax) * 0.5; }
    };
    local flags = {
        undead = false,
        beast = false,
        has = function(k) { return (k in this) ? (this[k] != false && this[k] != null) : false; },
        set = function(k, v) { this[k] <- v; },
        getAsInt = function(k) { return (k in this) ? this[k].tointeger() : 0; }
    };
    local items = {
        mainhand = null,
        getItemAtSlot = function(slot) { return slot == ::Const.ItemSlot.Mainhand ? this.mainhand : null; },
        getAllItemsAtSlot = @(slot) []
    };
    local act = {
        m = {},
        ClassName = "human",
        id = id,
        fac = fac,
        tile = t,
        ap = 9,
        apMax = 9,
        fat = 0,
        fatMax = 100,
        hp = 100,
        hpMax = 100,
        bArm = 150,
        hArm = 150,
        initVal = 90,
        mor = 3,
        idealR = 1,
        rangedFlag = false,
        hasShFlag = false,
        waitSpent = false,
        turnDoneFlag = false,
        disarmedFlag = false,
        props = props,
        sks = skContainer,
        flags = flags,
        items = items,
        getID = function() { return this.id; },
        getFaction = function() { return this.fac; },
        getAlliedFactions = function() { return [this.fac]; },
        isAlliedWith = function(other) { return other != null && other.getFaction() == this.fac; },
        isAlive = @() true,
        isDying = @() false,
        isPlacedOnMap = @() true,
        isNonCombatant = @() false,
        isHiddenToPlayer = @() false,
        isDisarmed = function() { return this.disarmedFlag; },
        isArmedWithRangedWeapon = function() { return this.rangedFlag; },
        isWaitActionSpent = function() { return this.waitSpent; },
        isTurnDone = function() { return this.turnDoneFlag; },
        getTile = function() { return this.tile; },
        getActionPoints = function() { return this.ap; },
        getActionPointsMax = function() { return this.apMax; },
        getFatigue = function() { return this.fat; },
        getFatigueMax = function() { return this.fatMax; },
        getHitpoints = function() { return this.hp; },
        getHitpointsMax = function() { return this.hpMax; },
        getHitpointsPct = function() { return this.hp.tofloat() / this.hpMax.tofloat(); },
        getArmor = function(bp) { return bp == ::Const.BodyPart.Body ? this.bArm : this.hArm; },
        getArmorMax = @(bp) 150,
        getInitiative = function() { return this.initVal; },
        getMoraleState = function() { return this.mor; },
        getIdealRange = function() { return this.idealR; },
        getSkills = function() { return this.sks; },
        getFlags = function() { return this.flags; },
        getItems = function() { return this.items; },
        getCurrentProperties = function() { return this.props; },
        getMainhandItem = function() { return this.items.mainhand; },
        getActionPointCosts = @() [2, 2, 2, 2, 3, 3, 4],
        getFatigueCosts = @() [4, 4, 4, 4, 6, 6, 14],
        getLevelActionPointCost = @() 1,
        getLevelFatigueCost = @() 4,
        getMaxTraversibleLevels = @() 1,
        hasZoneOfControl = function() { return !this.rangedFlag && !this.props.IsStunned && this.mor != 0; }
    };
    t.IsEmpty = false;
    t.IsOccupiedByActor = true;
    t.OccActor = act;
    foreach (nb in t.getNeighbors()) {
        local cur = (fac in nb.ZocBySide) ? nb.ZocBySide[fac] : 0;
        nb.ZocBySide[fac] <- cur + 1;
    }
    return act;
}

// --- Part 4: Runtime behavioral checks for Spearwall 4-part synergy & Wait ---
resetGrid();
local bro = makeActor(101, 1, 6, 6);
local spw = makeActor(102, 1, 7, 6);
spw.hasShFlag = true;
spw.fatMax = 90;
spw.sks.addMock("actives.spearwall", makeSkill("actives.spearwall", 4, 30, 0, false, false));
spw.sks.addMock("effects.spearwall", true);
local foe = makeActor(201, 2, 10, 6);
local infoSpw = {
    Brothers = [bro, spw],
    AllAllies = [bro, spw],
    Enemies = [foe],
    ActiveEnemies = 1,
    EngagedBrothers = 0,
    EnemyMiasmaPriests = 0,
    OpeningPlan = null,
    HoldingHighGroundDef = false,
    SquadMinLvl = 0,
    FrontlineMinDist = 3,
    NoEnemyRanged = true,
    IsCrushing = false,
    IsFavorable = false,
    HasUndiscovered = false,
    HillCampStall = false,
    StallBroken = false,
    LightMeleeVolleyRush = false,
    EnemyProjectileRanged = 0.0,
    PlayerRanged = 0.0
};
F.shouldWoundedRetreat <- @(a, b) false;
F.allInRangeMeleeBlockedByRiposte <- @(a, b) false;
F.isFlatRetreatKiteR1Active <- @(i) false;
F.hasRangedCoverAt <- @(t, a, e, m = 9) false;
F.nearestLiveBacklineThreatDist <- @(a, e) 99;
F.isRangedBaitPhase1Active <- @(i, e) false;
// 4a. Active Spearwall Kill-Zone Sanctuary: (8,6) is adjacent to spw=(7,6) and closer to foe=(10,6)
assert(F.isAlliedSpearwallKillZoneTile(bro, getMockTile(8, 6), infoSpw));
assert(!F.isAlliedSpearwallKillZoneTile(bro, getMockTile(6, 5), infoSpw));
assert(F.isSpearwallFunnelPrey(bro, foe, infoSpw));

// 4b. Pre-Spearwall Initiative Yield Wait (unacted Spearwall ally -> Wait + forward screen guard)
mockRound = 1;
delete spw.sks.skMap["effects.spearwall"];
assert(F.hasPreSpearwallYieldAlly(bro, infoSpw));
assert(F.isPreSpearwallForwardScreenTile(bro, getMockTile(8, 6), infoSpw));
::Tactical.TurnSequenceBar.m.CurrentEntities = [bro, foe, spw];
local waitRes = F.evaluateTacticalWait(bro, infoSpw, null);
assert(waitRes != null && waitRes.Reason == "wait_yield_spearwall");

// 4c. Localized engaged_allies_pre: distant center brawl (>3 hexes) leaves flank Spearwall LocalEngagedAllies == 0
resetGrid();
local cTank = makeActor(101, 1, 5, 5);
local cFoe = makeActor(201, 2, 6, 5);
local fSpw = makeActor(102, 1, 5, 11); // dist 6 from center brawl
fSpw.hasShFlag = true;
local fNear = makeActor(103, 1, 4, 11);
local fFoe = makeActor(202, 2, 8, 11); // dist 3 from fSpw
local potFlank = F.evaluateSpearwallPotential(fSpw, {
    Brothers = [cTank, fSpw, fNear],
    AllAllies = [cTank, fSpw, fNear],
    Enemies = [cFoe, fFoe]
});
assert(potFlank.LocalEngagedAllies == 0);
assert(potFlank.UnscreenedTotal >= 1);

// 4d. Walk-plus-strike melee threat reach (canEnemyMeleeThreatenTile)
resetGrid();
local thrFoe = makeActor(201, 2, 10, 6);
thrFoe.ap = 9; // (9 - 4)/2 + 1 = 3 hexes walk+strike reach
assert(F.canEnemyMeleeThreatenTile(thrFoe, getMockTile(7, 6)));
assert(!F.canEnemyMeleeThreatenTile(thrFoe, getMockTile(6, 6)));
thrFoe.ap = 6; // (6 - 4)/2 + 1 = 2 hexes
assert(!F.canEnemyMeleeThreatenTile(thrFoe, getMockTile(7, 6)));

// --- Part 5: Runtime verification of P3_PAL_01 req_seq=37 & req_seq=8 fixes in bgp_autopilot_frontline.nut ---
resetGrid();
mockRound = 3;
local navResult = { pathOk = true, complete = true, endTile = null, tiles = 1, apReq = 2, fatReq = 4, perFoePath = {}, last = null };
local testNav = {
    createSettings = @() {
        ActionPointCosts = null, FatigueCosts = null, FatigueCostFactor = 1.0,
        ActionPointCostPerLevel = 1, FatigueCostPerLevel = 4, MaxLevelDifference = 1,
        AllowZoneOfControlPassing = false, ZoneOfControlCost = 0, AlliedFactions = [], Faction = 1
    },
    findPath = function(src, dst, settings, flags) {
        if (src != null && (src.ID in navResult.perFoePath)) {
            local rule = navResult.perFoePath[src.ID];
            navResult.last = {
                pathOk = rule.pathOk,
                complete = rule.complete,
                endTile = rule.complete ? dst : null,
                tiles = rule.tiles,
                apReq = rule.apReq,
                fatReq = rule.fatReq
            };
            return rule.pathOk;
        }
        navResult.last = {
            pathOk = navResult.pathOk,
            complete = navResult.complete,
            endTile = navResult.complete ? dst : null,
            tiles = navResult.tiles,
            apReq = navResult.apReq,
            fatReq = navResult.fatReq
        };
        return navResult.pathOk;
    },
    getCostForPath = function(actor, settings, ap, fat) {
        local st = navResult.last != null ? navResult.last : navResult;
        local comp = st.complete && st.apReq <= ap && st.fatReq <= fat;
        return {
            IsComplete = comp,
            End = comp ? st.endTile : null,
            Tiles = st.tiles,
            ActionPointsRequired = st.apReq,
            FatigueRequired = st.fatReq
        };
    }
};
::Tactical.getNavigator = @() testNav;
::Tactical.getTileSquare = @(x, y) getMockTile(x, y);
::Tactical.getMapSize = @() { X = 24, Y = 24 };
::Tactical.isValidTileSquare = @(x, y) x >= 0 && y >= 0 && x < 24 && y < 24;

// 5a. P3_PAL_01 req_seq=37: Xbow (11,15) -> (11,14) with Level=1 behind blockers, unengaged foe at dmSA == 3
local xbow = makeActor(141678, 1, 11, 15);
xbow.rangedFlag = true;
local boltSk = makeSkill("actives.shoot_bolt", 3, 4, 6, true, true);
xbow.sks.addMock("actives.shoot_bolt", boltSk);
local h14 = getMockTile(11, 14); h14.Level = 1;
local h15 = getMockTile(11, 15); h15.Level = 1;
local h12_15 = getMockTile(12, 15); h12_15.Level = 1;
local al143504 = makeActor(143504, 1, 12, 14);
local al141677 = makeActor(141677, 1, 12, 13);
local e143294 = makeActor(143294, 2, 14, 14); // dmSA((11,14), (14,14)) == 3, ezSA == 0!
local e143296 = makeActor(143296, 2, 16, 15); // Bolt target

// When navigator confirms e143294 CANNOT reach any open neighbor (12,15) of (11,14): ACCEPTED!
navResult.perFoePath[e143294.tile.ID] <- { pathOk = false, complete = false, tiles = 0, apReq = 99, fatReq = 99 };
local stPB = F.battleState();
stPB.PlanBAtomicCmd = null;
stPB.PlanBAtomicDone = {};
stPB.PlanBMacroRounds = {};
stPB.PlanBFollowUp = null;
F.assessBattle <- @(a, b) {
    Enemies = [e143294, e143296],
    Brothers = [xbow, al143504, al141677],
    AllAllies = [xbow, al143504, al141677],
    HoldingHighGroundDef = false,
    SquadMinLvl = 0,
    EngagedBrothers = 1,
    EnemyMiasmaPriests = 0,
    OpeningPlan = null,
    HasUndiscovered = false,
    FogDiscovered = 0
};
F.planBStateSig = @(a) "sig37";
F.applyRoleAndBagParity <- function(a, b, c) {};
F.shouldActorHold <- @(a, b) { Hold = true, Info = F.assessBattle(a, b) };
F.canMeaningfullyWait <- @(a) true;
F.evaluateTacticalWait <- function(...) { return null; };
local lastAudit = null;
F.Perf <- { PlanBAtomicOverrides = 0, PlanBAtomicFallbacks = 0, PlanBFollowUpDrops = 0 };
F.recordPlanBExecAudit = function(s, status, c, sid, id, x, y, reason, delta = null) {
    lastAudit = { status = status, reason = reason };
};

local front = ::bgp_autopilot_frontline;
front.getAgent <- @() { adjustCameraToTarget = @(t) null, declareAction = @() null };
F.Rollout.ServerOnline = true;

stPB.PlanBAtomicCmd = { Kind = "step_and_attack", SkillID = "actives.shoot_bolt", TargetExtID = 143296, DestX = 11, DestY = 14, Round = 3, ActorID = 141678 };
assert(front._onEvaluateInner(xbow) == 5800.0);
assert(front.m.Mode == "planb_step_attack");
assert(front.m.TargetTile.ID == h14.ID);

// When e143294 CAN reach open neighbor (12,15): VETOED as step_ranged_free_melee!
navResult.perFoePath[e143294.tile.ID] = { pathOk = true, complete = true, tiles = 2, apReq = 4, fatReq = 8 };
front.m.Mode = null;
stPB.PlanBAtomicCmd = { Kind = "step_and_attack", SkillID = "actives.shoot_bolt", TargetExtID = 143296, DestX = 11, DestY = 14, Round = 3, ActorID = 141678 };
front._onEvaluateInner(xbow);
assert(lastAudit != null && lastAudit.status == "rejected" && lastAudit.reason == "step_ranged_free_melee");

// When e143294 has actives.charge (or actives.rf_swordmaster_charge / actives.line_breaker / reach>=2) even if path fails: VETOED!
navResult.perFoePath[e143294.tile.ID] = { pathOk = false, complete = false, tiles = 0, apReq = 99, fatReq = 99 };
e143294.sks.addMock("actives.charge", true);
lastAudit = null;
stPB.PlanBAtomicCmd = { Kind = "step_and_attack", SkillID = "actives.shoot_bolt", TargetExtID = 143296, DestX = 11, DestY = 14, Round = 3, ActorID = 141678 };
front._onEvaluateInner(xbow);
assert(lastAudit != null && lastAudit.status == "rejected" && lastAudit.reason == "step_ranged_free_melee");

delete e143294.sks.skMap["actives.charge"];
e143294.idealR = 2; // Reach-2 Polearm at dmSA == 3 -> VETOED!
lastAudit = null;
stPB.PlanBAtomicCmd = { Kind = "step_and_attack", SkillID = "actives.shoot_bolt", TargetExtID = 143296, DestX = 11, DestY = 14, Round = 3, ActorID = 141678 };
front._onEvaluateInner(xbow);
assert(lastAudit != null && lastAudit.status == "rejected" && lastAudit.reason == "step_ranged_free_melee");

// 5b. P3_PAL_01 req_seq=8: actor 141676 (orc_cleaver, VA=true) 4-step detour = 8 AP leaves 1 AP < 2 AP -> step_post_unaffordable
resetGrid();
mockRound = 1;
local cleaverBro = makeActor(141676, 1, 13, 11);
local clvSk = makeSkill("actives.cleave", 4, 10, 1, false, true);
cleaverBro.sks.addMock("actives.cleave", clvSk);
cleaverBro.sks.addMock("perk.rf_vigorous_assault", {
    m = { BonusEveryXTiles = 2, NumTilesMoved = 0 },
    isSkillValid = @(sk) true
});
local tgtPal = makeActor(143299, 2, 15, 13);
navResult.perFoePath = {};
navResult.pathOk = true;
navResult.complete = true;
navResult.tiles = 4;
navResult.apReq = 8;
navResult.fatReq = 16;
F.assessBattle <- @(a, b) {
    Enemies = [tgtPal],
    Brothers = [cleaverBro],
    AllAllies = [cleaverBro],
    HoldingHighGroundDef = false,
    SquadMinLvl = 0,
    EngagedBrothers = 1,
    EnemyMiasmaPriests = 0,
    OpeningPlan = null,
    HasUndiscovered = false,
    FogDiscovered = 0
};
lastAudit = null;
front.m.Mode = null;
stPB.PlanBAtomicCmd = { Kind = "step_and_attack", SkillID = "actives.cleave", TargetExtID = 143299, DestX = 14, DestY = 14, Round = 1, ActorID = 141676 };
front._onEvaluateInner(cleaverBro);
assert(lastAudit != null && lastAudit.status == "rejected" && (lastAudit.reason == "step_post_ap" || lastAudit.reason == "step_post_ap_and_fatigue" || lastAudit.reason == "step_post_unaffordable"));

// --- Part 6: Wave-2 Uphill EmptyHillTrap, findSafeApproachFallbackTile & 4-tier uphill exemptions ---
resetGrid();
mockRound = 2;
local broUp = makeActor(501, 1, 5, 6);
broUp.ap = 5;
broUp.props.MeleeSkill = 75;
broUp.props.MeleeDefense = 15;
broUp.sks.addMock("actives.slash", makeSkill("actives.slash", 4, 10, 1, false, true));
local destL0 = getMockTile(6, 6);
destL0.Level = 0;
local crestL1 = getMockTile(7, 6);
crestL1.Level = 1;
local foeL0 = makeActor(601, 2, 8, 6);
local infoUp = {
    Brothers = [broUp],
    AllAllies = [broUp],
    Enemies = [foeL0],
    ActiveEnemies = 4,
    EngagedBrothers = 0,
    EnemyMiasmaPriests = 0,
    OpeningPlan = null,
    HoldingHighGroundDef = false,
    SquadMinLvl = 0,
    FrontlineMinDist = 3,
    NoEnemyRanged = true,
    IsCrushing = false,
    IsFavorable = false,
    HasUndiscovered = false,
    HillCampStall = false,
    StallBroken = false,
    LightMeleeVolleyRush = false,
    EnemyProjectileRanged = 0.0,
    PlayerRanged = 0.0
};

// 6a. EmptyHillTrap true when parking at L0 next to empty L1 crest within 2 hexes of unengaged melee foe
assert(F.isUphillMeleeTrap(destL0, broUp, infoUp).EmptyHillTrap == true);

// Engaged foe -> EmptyHillTrap false
local pinAllyUp = makeActor(502, 1, 9, 6);
infoUp.Brothers.push(pinAllyUp);
infoUp.AllAllies.push(pinAllyUp);
assert(F.isUphillMeleeTrap(destL0, broUp, infoUp).EmptyHillTrap == false);

// Unengaged foe far (>2 hexes from crestL1) -> EmptyHillTrap false
resetGrid();
broUp = makeActor(501, 1, 5, 6);
broUp.ap = 5;
broUp.sks.addMock("actives.slash", makeSkill("actives.slash", 4, 10, 1, false, true));
destL0 = getMockTile(6, 6); destL0.Level = 0;
crestL1 = getMockTile(7, 6); crestL1.Level = 1;
local farFoe = makeActor(602, 2, 12, 6);
infoUp.Brothers = [broUp];
infoUp.AllAllies = [broUp];
infoUp.Enemies = [farFoe];
assert(F.isUphillMeleeTrap(destL0, broUp, infoUp).EmptyHillTrap == false);

// 6b. findSafeApproachFallbackTile skips EmptyHillTrap when 0-attack AP remains (apLeft=3 < slash AP=4)
// Place foe at (9,6): dist(destL0, foe)=3 (beyond dist-2 first-strike), yet dist(crestL1, foe)=2 -> EmptyHillTrap!
resetGrid();
broUp = makeActor(501, 1, 5, 6);
broUp.ap = 5;
broUp.sks.addMock("actives.slash", makeSkill("actives.slash", 4, 10, 1, false, true));
destL0 = getMockTile(6, 6); destL0.Level = 0;
crestL1 = getMockTile(7, 6); crestL1.Level = 1;
foeL0 = makeActor(601, 2, 9, 6);
infoUp.Brothers = [broUp];
infoUp.AllAllies = [broUp];
infoUp.Enemies = [foeL0];
F.isBadOpeningProtrusionOrDescent <- @(a, d, t, i) false;
F.isSuicidalDiveV2 <- @(a, d, i, apA, effA) false;
F.isUnreachableFleeingTarget <- @(a, f, i = null) false;
F.estimateTileAggroRisk <- @(a, d, i, idx) { ExpectedDmg = 0.0 };
local approachNav = {
    createSettings = testNav.createSettings,
    lastDst = null,
    findPath = function(src, dst, settings, flags) {
        this.lastDst = dst;
        return dst != null && dst.ID == destL0.ID;
    },
    getCostForPath = function(actor, settings, ap, fat) {
        local ok = (this.lastDst != null && this.lastDst.ID == destL0.ID && 2 <= ap && 4 <= fat);
        return { IsComplete = ok, End = ok ? this.lastDst : null, Tiles = 1, ActionPointsRequired = 2, FatigueRequired = 4 };
    }
};
::Tactical.getNavigator = @() approachNav;
local mockBehUp = { hasNegativeTileEffect = @(d, a) false };
assert(F.findSafeApproachFallbackTile(mockBehUp, broUp, infoUp) == null);
crestL1.Level = 0; // Flatten crest -> EmptyHillTrap becomes false -> destL0 is accepted
local pickedApp = F.findSafeApproachFallbackTile(mockBehUp, broUp, infoUp);
assert(pickedApp != null && pickedApp.ID == destL0.ID);
::Tactical.getNavigator = @() testNav;

// 6c. isUphillMeleeTrap 4-tier exemptions (Step 1A)
resetGrid();
broUp = makeActor(501, 1, 5, 6);
broUp.props.MeleeSkill = 75;
broUp.props.MeleeDefense = 15;
broUp.sks.addMock("actives.slash", makeSkill("actives.slash", 4, 10, 1, false, true));
destL0 = getMockTile(6, 6); destL0.Level = 0;
crestL1 = getMockTile(7, 6); crestL1.Level = 1;
local nobleFootman = makeActor(610, 2, 7, 6);
nobleFootman.hp = 100; nobleFootman.hpMax = 100;
nobleFootman.props.MeleeSkill = 75;
nobleFootman.props.MeleeDefense = 15;
infoUp.Brothers = [broUp];
infoUp.AllAllies = [broUp];
infoUp.Enemies = [nobleFootman];
assert(F.isUphillMeleeTrap(destL0, broUp, infoUp).IsTrap == true);

// Clearly outclassed Thug (MSk=50, MDef=5) vs bro (MSk=88, MDef=38) -> IsTrap == false
broUp.props.MeleeSkill = 88;
broUp.props.MeleeDefense = 38;
nobleFootman.props.MeleeSkill = 50;
nobleFootman.props.MeleeDefense = 5;
assert(F.isUphillMeleeTrap(destL0, broUp, infoUp).IsTrap == false);

// Reset to peer stats, verify wounded foe (HP=22) -> IsTrap == false
broUp.props.MeleeSkill = 75;
broUp.props.MeleeDefense = 15;
nobleFootman.props.MeleeSkill = 75;
nobleFootman.props.MeleeDefense = 15;
nobleFootman.hp = 22;
assert(F.isUphillMeleeTrap(destL0, broUp, infoUp).IsTrap == false);

// Full HP disarmed or wavering peer foe -> IsTrap == false
nobleFootman.hp = 100;
nobleFootman.disarmedFlag = true;
assert(F.isUphillMeleeTrap(destL0, broUp, infoUp).IsTrap == false);
nobleFootman.disarmedFlag = false;
nobleFootman.mor = ::Const.MoraleState.Wavering;
assert(F.isUphillMeleeTrap(destL0, broUp, infoUp).IsTrap == false);

// Full HP steady ranged archer on L1 -> IsTrap == false
nobleFootman.mor = ::Const.MoraleState.Steady;
nobleFootman.rangedFlag = true;
assert(F.isUphillMeleeTrap(destL0, broUp, infoUp).IsTrap == false);

// --- Part 7: Wave-2 bgp_autopilot_frontline.nut (freeMoveSA, coveredZoCMv, ranged_anti_wander_guard) ---
resetGrid();
mockRound = 3;
navResult.perFoePath = {};
navResult.pathOk = true;
navResult.complete = true;
navResult.tiles = 1;
navResult.apReq = 2;
navResult.fatReq = 4;

// 7a. step_and_attack: effects.rf_covered_by_ally does NOT bypass ZoC for navigator walking
local covBro = makeActor(701, 1, 10, 10);
local slSk = makeSkill("actives.slash", 4, 10, 1, false, true);
covBro.sks.addMock("actives.slash", slSk);
covBro.sks.addMock("effects.rf_covered_by_ally", true);
local mcSk = makeSkill("actives.rf_move_under_cover", 3, 12, 1, false, false);
covBro.sks.addMock("actives.rf_move_under_cover", mcSk);
local pinFoe = makeActor(702, 2, 11, 10); // adjacent -> inZoC == true
local tgtSA = makeActor(703, 2, 11, 11);
local saDest = getMockTile(10, 11);
F.assessBattle <- @(a, b) {
    Enemies = [pinFoe, tgtSA],
    Brothers = [covBro],
    AllAllies = [covBro],
    HoldingHighGroundDef = false,
    SquadMinLvl = 0,
    EngagedBrothers = 1,
    EnemyMiasmaPriests = 0,
    OpeningPlan = null,
    HasUndiscovered = false,
    FogDiscovered = 0
};
F.shouldActorHold <- @(a, b) { Hold = true, Info = F.assessBattle(a, b) };
F.isFireTileEffect <- @(e) false;
F.isMiasmaTileEffect <- @(e) false;
F.planBFireExit <- @(a, m, d) false;
F.hasRangedShotAvailable <- @(a, e) true;

// Stop cleanly at PlanB rejection handler in Part 7 so unloaded Plan-A heuristics do not run after veto
local origRejectHandler = F.handlePlanBCommandRejected;
F.handlePlanBCommandRejected <- function(actor, agent, state, action, reason) {
    lastAudit = { status = "rejected", reason = reason };
    throw reason;
};
local expectReject7 = function(ent, cmdObj, expectedReason) {
    lastAudit = null;
    front.m.Mode = null;
    stPB.PlanBAtomicCmd = cmdObj;
    local caught = null;
    try { front._onEvaluateInner(ent); } catch (eRej7) { caught = eRej7; }
    assert(caught == expectedReason);
    assert(lastAudit != null && lastAudit.status == "rejected" && lastAudit.reason == expectedReason);
};

expectReject7(covBro, { Kind = "step_and_attack", SkillID = "actives.slash", TargetExtID = 703, DestX = 10, DestY = 11, Round = 3, ActorID = 701 }, "step_origin_zoc");

// With racial.pale_ghost, step_and_attack out of ZoC is still allowed
covBro.sks.addMock("racial.pale_ghost", true);
front.m.Mode = null;
stPB.PlanBAtomicCmd = { Kind = "step_and_attack", SkillID = "actives.slash", TargetExtID = 703, DestX = 10, DestY = 11, Round = 3, ActorID = 701 };
assert(front._onEvaluateInner(covBro) == 5800.0);
assert(front.m.Mode == "planb_step_attack");
delete covBro.sks.skMap["racial.pale_ghost"];

// 7b. coveredZoCMv executes 1-hex move_cover via actives.rf_move_under_cover (5800.0 planb_skill_target)
local covDest1 = getMockTile(9, 10);
front.m.Mode = null;
front.m.Skill = null;
stPB.PlanBAtomicCmd = { Kind = "move_cover", SkillID = "", TargetExtID = -1, DestX = 9, DestY = 10, Round = 3, ActorID = 701 };
assert(front._onEvaluateInner(covBro) == 5800.0);
assert(front.m.Mode == "planb_skill_target" && front.m.Skill == mcSk && front.m.TargetTile.ID == covDest1.ID);

// Dist == 2 under coveredZoCMv must reject as move_covered_zoc_unusable
expectReject7(covBro, { Kind = "move_cover", SkillID = "", TargetExtID = -1, DestX = 8, DestY = 10, Round = 3, ActorID = 701 }, "move_covered_zoc_unusable");

// Missing actives.rf_move_under_cover under coveredZoCMv at dist == 1 -> reject move_covered_zoc_unusable
delete covBro.sks.skMap["actives.rf_move_under_cover"];
expectReject7(covBro, { Kind = "move_retreat", SkillID = "", TargetExtID = -1, DestX = 9, DestY = 10, Round = 3, ActorID = 701 }, "move_covered_zoc_unusable");

// 7c. ranged_anti_wander_guard records explicit rejectReason (both hasShotCur and starvesRel cases)
resetGrid();
mockRound = 3;
local rngGuard = makeActor(801, 1, 5, 5);
rngGuard.rangedFlag = true;
local xbowLoaded = true;
rngGuard.items.mainhand = {
    isLoaded = @() xbowLoaded,
    isItemType = @(t) t == ::Const.Items.ItemType.RangedWeapon,
    getAmmo = @() 10,
    getAmmoMax = @() 10
};
local rngFoe = makeActor(802, 2, 10, 5); // dist = 5 >= 3, unpinned > 3
F.assessBattle <- @(a, b) {
    Enemies = [rngFoe],
    Brothers = [rngGuard],
    AllAllies = [rngGuard],
    HoldingHighGroundDef = false,
    SquadMinLvl = 0,
    EngagedBrothers = 0,
    EnemyMiasmaPriests = 0,
    OpeningPlan = null,
    HasUndiscovered = false,
    FogDiscovered = 0
};
F.shouldActorHold <- @(a, b) { Hold = true, Info = F.assessBattle(a, b) };
expectReject7(rngGuard, { Kind = "move_retreat", SkillID = "", TargetExtID = -1, DestX = 4, DestY = 5, Round = 3, ActorID = 801 }, "ranged_anti_wander_guard");

// Unloaded xbow where 1-step move (2 AP) starves reload_bolt (4 AP) from 5 AP -> ranged_anti_wander_guard
xbowLoaded = false;
rngGuard.ap = 5;
rngGuard.sks.addMock("actives.reload_bolt", makeSkill("actives.reload_bolt", 4, 10, 0, false, false));
F.hasRangedShotAvailable <- @(a, e) false;
expectReject7(rngGuard, { Kind = "move_cover", SkillID = "", TargetExtID = -1, DestX = 4, DestY = 5, Round = 3, ActorID = 801 }, "ranged_anti_wander_guard");
F.handlePlanBCommandRejected <- origRejectHandler;

// --- Part 8: Tier 5 Shieldbearer Knock-Back Dislodge & High-Ground Seizure (with Kill First > Push) ---
resetGrid();
mockRound = 2;
local sb8 = makeActor(901, 1, 5, 6);
sb8.hasShFlag = true;
sb8.ap = 9;
sb8.fat = 0;
sb8.fatMax = 100;
sb8.props.MeleeSkill = 75;
sb8.props.MeleeDefense = 15;
local sbSlash8 = makeSkill("actives.slash", 4, 10, 1, false, true);
sbSlash8.getExpectedDamage = @(tgt) { HitpointDamage = 20, DirectDamage = 10 };
sb8.sks.addMock("actives.slash", sbSlash8);
local sbKb8 = makeSkill("actives.knock_back", 4, 15, 1, false, false);
sb8.sks.addMock("actives.knock_back", sbKb8);

local dest8 = getMockTile(6, 6); dest8.Level = 0;
local hill8 = getMockTile(7, 6); hill8.Level = 1;
local dirPush8 = dest8.getDirectionTo(hill8);
local back8 = hill8.getNextTile(dirPush8);
back8.Level = 0;

local foe8 = makeActor(951, 2, 7, 6);
foe8.hp = 100;
foe8.hpMax = 100;
foe8.bArm = 150;
foe8.props.MeleeSkill = 75;
foe8.props.MeleeDefense = 15;
foe8.initVal = 40;

local info8 = {
    Brothers = [sb8],
    AllAllies = [sb8],
    Enemies = [foe8],
    ActiveEnemies = 4,
    EngagedBrothers = 0,
    EnemyMiasmaPriests = 0,
    OpeningPlan = null,
    HoldingHighGroundDef = false,
    SquadMinLvl = 0,
    FrontlineMinDist = 2,
    NoEnemyRanged = true,
    IsCrushing = false,
    IsFavorable = false,
    HasUndiscovered = false,
    HillCampStall = false,
    StallBroken = false,
    LightMeleeVolleyRush = false,
    EnemyProjectileRanged = 0.0,
    PlayerRanged = 0.0
};

// 8a. 9-AP Shieldbearer 1 flat hex from armored L1 foe with empty L0 tile behind foe -> SelfClimb dislodge!
local dis8a = F.canShieldDislodgeAndSeizeHighGround(sb8, dest8, hill8, foe8, info8);
assert(dis8a.CanDislodge == true && dis8a.SelfClimb == true);
assert(F.isUphillMeleeTrap(dest8, sb8, info8).IsTrap == false);

// 8b. L1 -> L1 plateau behind foe -> CanDislodge == false, IsTrap == true
back8.Level = 1;
local dis8b = F.canShieldDislodgeAndSeizeHighGround(sb8, dest8, hill8, foe8, info8);
assert(dis8b.CanDislodge == false);
assert(F.isUphillMeleeTrap(dest8, sb8, info8).IsTrap == true);

// 8c. Killable 18-HP L1 foe -> CanDislodge == false (Kill First > Push!), while IsTrap == false (Tier 2 kill!)
back8.Level = 0;
foe8.hp = 18;
local dis8c = F.canShieldDislodgeAndSeizeHighGround(sb8, dest8, hill8, foe8, info8);
assert(dis8c.CanDislodge == false);
assert(F.isUphillMeleeTrap(dest8, sb8, info8).IsTrap == false);

// 8d. 5-AP Shieldbearer (cannot self-climb) with fast unacted melee ally (Ini=95) vs slow enemy (Ini=40)
resetGrid();
mockRound = 2;
local dest8d = getMockTile(6, 6); dest8d.Level = 0;
local hill8d = getMockTile(7, 6); hill8d.Level = 1;
local dirPush8d = dest8d.getDirectionTo(hill8d);
local back8d = hill8d.getNextTile(dirPush8d); back8d.Level = 0;

local sb8d = makeActor(902, 1, 6, 6);
sb8d.hasShFlag = true;
sb8d.ap = 5; // standing at dest8d: apAtDest=5, kbAp=4 -> 1 AP left (cannot self-climb)
sb8d.fat = 0;
sb8d.fatMax = 100;
sb8d.props.MeleeSkill = 75;
sb8d.props.MeleeDefense = 15;
local sbSlash8d = makeSkill("actives.slash", 4, 10, 1, false, true);
sbSlash8d.getExpectedDamage = @(tgt) { HitpointDamage = 20, DirectDamage = 10 };
sb8d.sks.addMock("actives.slash", sbSlash8d);
sb8d.sks.addMock("actives.knock_back", makeSkill("actives.knock_back", 4, 15, 1, false, false));

local foe8d = makeActor(952, 2, 7, 6);
foe8d.hp = 100;
foe8d.hpMax = 100;
foe8d.bArm = 150;
foe8d.props.MeleeSkill = 75;
foe8d.props.MeleeDefense = 15;
foe8d.initVal = 40;

local ally8d = makeActor(903, 1, 6, 7); // dist 1 from hill8d=(7,6), dist >= 2 from back8d=(8,7)
ally8d.ap = 9;
ally8d.initVal = 95;
ally8d.turnDoneFlag = false;

local info8d = {
    Brothers = [sb8d, ally8d],
    AllAllies = [sb8d, ally8d],
    Enemies = [foe8d],
    ActiveEnemies = 4,
    EngagedBrothers = 1,
    EnemyMiasmaPriests = 0,
    OpeningPlan = null,
    HoldingHighGroundDef = false,
    SquadMinLvl = 0,
    FrontlineMinDist = 1,
    NoEnemyRanged = true,
    IsCrushing = false,
    IsFavorable = false,
    HasUndiscovered = false,
    HillCampStall = false,
    StallBroken = false,
    LightMeleeVolleyRush = false,
    EnemyProjectileRanged = 0.0,
    PlayerRanged = 0.0
};

local dis8dFast = F.canShieldDislodgeAndSeizeHighGround(sb8d, dest8d, hill8d, foe8d, info8d);
assert(dis8dFast.CanDislodge == true && dis8dFast.SelfClimb == false && dis8dFast.AllySeize == true);
assert(F.isUphillMeleeTrap(dest8d, sb8d, info8d).IsTrap == false);

// Flip initiatives: ally Ini=30 < foe Ini=95 -> AllySeize == false!
ally8d.initVal = 30;
foe8d.initVal = 95;
local dis8dSlow = F.canShieldDislodgeAndSeizeHighGround(sb8d, dest8d, hill8d, foe8d, info8d);
assert(dis8dSlow.SelfClimb == false && dis8dSlow.AllySeize == false && dis8dSlow.CanDislodge == false);
assert(F.isUphillMeleeTrap(dest8d, sb8d, info8d).IsTrap == true);

// --- Part 9: Gen 91 Step 2 Squirrel Client Autopilot Parity Tests ---
(function() {
// Restore real module functions overridden in earlier isolated test sections
F.evaluateTacticalWait <- origEvaluateTacticalWait;
F.isBadOpeningProtrusionOrDescent <- origIsBadOpeningProtrusion;
F.shouldActorHold <- origShouldActorHold;
F.hasRangedShotAvailable <- origHasRangedShotAvailable;
F.isRangedBaitPhase1Active <- origIsRangedBaitPhase1Active;
F.assessBattle <- origAssessBattle;
F.canMeaningfullyWait <- origCanMeaningfullyWait;
F.isUnreachableFleeingTarget <- origIsUnreachableFleeingTarget;
F.Rollout.ServerOnline = false;
stPB.PlanBAtomicCmd = null;
stPB.PlanBFollowUp = null;

// 9a. Kite-Shield Footman MDef calibration (MDef=25 / MDef=22+Arm220), 0-ZoC R1-R2 contested HG,
//     isShieldAntiLagR1, and 3-hex / 7-AP hill reach in findTacticalTerrainTile / findSafeApproachFallbackTile / findShieldInterceptTile
resetGrid();
mockRound = 1;
local footman = makeActor(1001, 1, 5, 6);
footman.hasShFlag = true;
footman.ap = 9;
footman.hp = 100; footman.hpMax = 100;
footman.bArm = 110; footman.hArm = 110; // totArm = 220
footman.props.MeleeDefense = 25;
footman.initVal = 70;
local sl9a = makeSkill("actives.slash", 4, 10, 1, false, true);
sl9a.isUsableOn = @(t, o = null) o != null && t != null && o.getDistanceTo(t) <= 1;
footman.sks.addMock("actives.shieldwall", makeSkill("actives.shieldwall", 4, 20, 0, false, false));
footman.sks.addMock("actives.slash", sl9a);

local striker9 = makeActor(1002, 1, 4, 6);
striker9.initVal = 95; // out-initiatives footman by +25 (> +10)
local ally9b = makeActor(1003, 1, 5, 7);

local hill3Hex = getMockTile(8, 6); hill3Hex.Level = 1; // dist 3 from footman (5,6), dZoc == 0
local flat3Hex = getMockTile(8, 7); flat3Hex.Level = 0; // dist 3 from footman (5,6), flat
local foe9a = makeActor(2001, 2, 10, 6); // dist 5 from footman, dist 2 from hill3Hex (strictly closer: 2 < 5)
local info9a = {
    Brothers = [footman, striker9, ally9b],
    AllAllies = [footman, striker9, ally9b],
    Enemies = [foe9a],
    ActiveEnemies = 4,
    EngagedBrothers = 0,
    EnemyMiasmaPriests = 0,
    OpeningPlan = null,
    HoldingHighGroundDef = false,
    SquadMinLvl = 0,
    FrontlineMinDist = 5,
    NoEnemyRanged = true,
    HoldLine = false,
    IsCrushing = false,
    IsFavorable = false,
    IsPressure = false,
    HasUndiscovered = false,
    FogDiscovered = 0,
    HillCampStall = false,
    StallBroken = false,
    LightMeleeVolleyRush = false,
    EnemyProjectileRanged = 0.0,
    PlayerRanged = 0.0
};

// Pure-EV policy (Gen 91 hotfix): no hard MDef=22 / Arm=220 wall on dZoc==0 R1-R2 contested HG; R3 dZoc==0 still fails
assert(F.isContestedForwardHighGroundForTank(footman, hill3Hex, footman.getTile(), info9a) == true);
footman.props.MeleeDefense = 22;
assert(F.isContestedForwardHighGroundForTank(footman, hill3Hex, footman.getTile(), info9a) == true);
footman.bArm = 90; // totArm = 200: still allowed without hard arm wall
assert(F.isContestedForwardHighGroundForTank(footman, hill3Hex, footman.getTile(), info9a) == true);
footman.bArm = 110;
footman.props.MeleeDefense = 25;
mockRound = 3;
assert(F.isContestedForwardHighGroundForTank(footman, hill3Hex, footman.getTile(), info9a) == false);
mockRound = 1;

// isShieldAntiLagR1: true at dist 5, and also true at dist 7 with forward L1 hill within 3 hexes
assert(F.isShieldAntiLagR1(footman, info9a) == true);
resetGrid();
footman = makeActor(1001, 1, 5, 6);
footman.hasShFlag = true; footman.ap = 9; footman.props.MeleeDefense = 25; footman.initVal = 70;
local sl9a = makeSkill("actives.slash", 4, 10, 1, false, true);
sl9a.isUsableOn = @(t, o = null) o != null && t != null && o.getDistanceTo(t) <= 1;
footman.sks.addMock("actives.shieldwall", makeSkill("actives.shieldwall", 4, 20, 0, false, false));
footman.sks.addMock("actives.slash", sl9a);
striker9 = makeActor(1002, 1, 4, 6); striker9.initVal = 95;
ally9b = makeActor(1003, 1, 5, 7);
hill3Hex = getMockTile(8, 6); hill3Hex.Level = 1;
local foeFar9 = makeActor(2002, 2, 12, 6); // dist 7 from footman, dist 4 from hill3Hex (< 7)
info9a.Brothers = [footman, striker9, ally9b];
info9a.AllAllies = [footman, striker9, ally9b];
info9a.Enemies = [foeFar9];
assert(F.isShieldAntiLagR1(footman, info9a) == true);
hill3Hex.Level = 0; // no L1 hill, dist 7 > 5, EngagedBrothers == 0 -> false
assert(F.isShieldAntiLagR1(footman, info9a) == false);
info9a.EngagedBrothers = 1; // EngagedBrothers >= 1 -> true
assert(F.isShieldAntiLagR1(footman, info9a) == true);
info9a.EngagedBrothers = 0;

// 3-hex / 7-AP hill climb in findTacticalTerrainTile & findSafeApproachFallbackTile
resetGrid();
mockRound = 1;
footman = makeActor(1001, 1, 5, 6);
footman.hasShFlag = true; footman.ap = 9; footman.props.MeleeDefense = 25;
local sl9a = makeSkill("actives.slash", 4, 10, 1, false, true);
sl9a.isUsableOn = @(t, o = null) o != null && t != null && o.getDistanceTo(t) <= 1;
footman.sks.addMock("actives.shieldwall", makeSkill("actives.shieldwall", 4, 20, 0, false, false));
footman.sks.addMock("actives.slash", sl9a);
striker9 = makeActor(1002, 1, 4, 6);
ally9b = makeActor(1003, 1, 5, 7);
hill3Hex = getMockTile(8, 6); hill3Hex.Level = 1;
flat3Hex = getMockTile(8, 7); flat3Hex.Level = 0;
foe9a = makeActor(2001, 2, 10, 6); // dist 2 from hill3Hex
info9a.Brothers = [footman, striker9, ally9b];
info9a.AllAllies = [footman, striker9, ally9b];
info9a.Enemies = [foe9a];
local nav7AP = {
    createSettings = testNav.createSettings,
    lastDst = null,
    findPath = function(src, dst, settings, flags) {
        this.lastDst = dst;
        return dst != null && (dst.ID == hill3Hex.ID || dst.ID == flat3Hex.ID);
    },
    getCostForPath = function(actor, settings, ap, fat) {
        local d = this.lastDst;
        if (d == null) return { IsComplete = false, End = null, Tiles = 0, ActionPointsRequired = 99, FatigueRequired = 99 };
        local reqAP = 7; // 3-hex path costing 7 AP
        local ok = (d.ID == hill3Hex.ID || d.ID == flat3Hex.ID) && reqAP <= ap && 16 <= fat;
        return { IsComplete = ok, End = ok ? d : null, Tiles = 3, ActionPointsRequired = reqAP, FatigueRequired = 16 };
    }
};
::Tactical.getNavigator = @() nav7AP;
local mockBeh9 = { hasNegativeTileEffect = @(d, a) false };
local terrRes9 = F.findTacticalTerrainTile(mockBeh9, footman, info9a);
assert(terrRes9 != null && terrRes9.Tile.ID == hill3Hex.ID);
local apprRes9 = F.findSafeApproachFallbackTile(mockBeh9, footman, info9a);
assert(apprRes9 != null && apprRes9.ID == hill3Hex.ID);
// Flatten hill3Hex -> neither tile is uphill/contested, so 7-AP flat tile is rejected (capped at 6 AP / maxRange 2)!
hill3Hex.Level = 0;
assert(F.findTacticalTerrainTile(mockBeh9, footman, info9a) == null);
assert(F.findSafeApproachFallbackTile(mockBeh9, footman, info9a) == null);

// findShieldInterceptTile: 3-hex / 7-AP contested HG intercept even in largeBattle (>= 12 enemies)
resetGrid();
mockRound = 2;
footman = makeActor(1001, 1, 5, 6);
footman.hasShFlag = true; footman.ap = 9; footman.props.MeleeDefense = 25;
local sl9a = makeSkill("actives.slash", 4, 10, 1, false, true);
sl9a.isUsableOn = @(t, o = null) o != null && t != null && o.getDistanceTo(t) <= 1;
footman.sks.addMock("actives.shieldwall", makeSkill("actives.shieldwall", 4, 20, 0, false, false));
footman.sks.addMock("actives.slash", sl9a);
local hillInt = getMockTile(8, 6); hillInt.Level = 1; // dist 3 from footman (5,6)
local foeInt = makeActor(2010, 2, 9, 6); // adjacent to hillInt (dZoc == 1 at hillInt), dist 4 from footman!
local bigEnemies = [foeInt];
for (local bi = 0; bi < 12; ++bi)
    bigEnemies.push(makeActor(2100 + bi, 2, 20, bi));
local infoBig = clone info9a;
infoBig.Brothers = [footman];
infoBig.AllAllies = [footman];
infoBig.Enemies = bigEnemies; // >= 12 enemies => largeBattle == true!
local navInt = {
    createSettings = testNav.createSettings,
    lastDst = null,
    findPath = function(src, dst, settings, flags) {
        this.lastDst = dst;
        return dst != null && dst.ID == hillInt.ID;
    },
    getCostForPath = function(actor, settings, ap, fat) {
        local ok = (this.lastDst != null && this.lastDst.ID == hillInt.ID && 7 <= ap && 16 <= fat);
        return { IsComplete = ok, End = ok ? this.lastDst : null, Tiles = 3, ActionPointsRequired = 7, FatigueRequired = 16 };
    }
};
::Tactical.getNavigator = @() navInt;
local intRes9 = F.findShieldInterceptTile(mockBeh9, footman, infoBig);
assert(intRes9 != null && intRes9.Tile.ID == hillInt.ID);
::Tactical.getNavigator = @() testNav;

// 9b. EmptyHillTrap: dZoc >= 1 blind spot removed, 3-hex unacted reach (ap >= 7), immediate lethal kill exemption
resetGrid();
mockRound = 2;
local bro9b = makeActor(1101, 1, 5, 6);
bro9b.ap = 9;
local sl9b = makeSkill("actives.slash", 4, 10, 1, false, true);
sl9b.getExpectedDamage = @(tgt) { HitpointDamage = 25, DirectDamage = 10 };
bro9b.sks.addMock("actives.slash", sl9b);
local dest9b = getMockTile(6, 6); dest9b.Level = 0;
local crest9b = getMockTile(7, 6); crest9b.Level = 1; // empty L1 crest adjacent to dest9b
local adjFoe9b = makeActor(2101, 2, 6, 7); // adjacent to dest9b -> dest9b has dZoc == 1!
adjFoe9b.hp = 100; adjFoe9b.hpMax = 100;
local hillClimber9b = makeActor(2102, 2, 10, 6); // dist 3 from crest9b, unengaged, unacted, 9 AP
hillClimber9b.ap = 9; hillClimber9b.turnDoneFlag = false;
local info9b = clone info9a;
info9b.Brothers = [bro9b];
info9b.AllAllies = [bro9b];
info9b.Enemies = [adjFoe9b, hillClimber9b];
assert(dest9b.getZoneOfControlCountOtherThan(bro9b.getAlliedFactions()) == 1);
assert(F.isUphillMeleeTrap(dest9b, bro9b, info9b).EmptyHillTrap == true);
// If hillClimber9b already acted (isTurnDone == true), dist 3 > 2 -> EmptyHillTrap == false
hillClimber9b.turnDoneFlag = true;
assert(F.isUphillMeleeTrap(dest9b, bro9b, info9b).EmptyHillTrap == false);
// Restore unacted hillClimber9b, make adjFoe9b dying (immediate lethal kill) -> EmptyHillTrap == false
hillClimber9b.turnDoneFlag = false;
adjFoe9b.hp = 18;
assert(F.isUphillMeleeTrap(dest9b, bro9b, info9b).EmptyHillTrap == false);

// 9c. R1-R2 in-ZoC wait_combo_inzoc (Mode 3 relaxed surround path with 1 crossover & distant d>=2 threat)
resetGrid();
mockRound = 1;
local bro9c = makeActor(1201, 1, 6, 6);
bro9c.ap = 9; bro9c.apMax = 9; bro9c.initVal = 100;
bro9c.hp = 100; bro9c.hpMax = 100; bro9c.bArm = 120; bro9c.hArm = 120;
local sl9c = makeSkill("actives.slash", 4, 10, 1, false, true);
sl9c.getHitchance = @(tgt) 55; // <= 62!
sl9c.getExpectedDamage = @(tgt) { HitpointDamage = 25, DirectDamage = 5 };
bro9c.sks.addMock("actives.slash", sl9c);
local ally9c = makeActor(1202, 1, 4, 6); // dist 3 from adjFoe9c (7,6), unacted Phase-1 melee ally
ally9c.ap = 9; ally9c.initVal = 80; ally9c.turnDoneFlag = false; ally9c.waitSpent = false;
local adjFoe9c = makeActor(2201, 2, 7, 6); // adjacent to bro9c (curSurr == 1), already isTurnDone()
adjFoe9c.hp = 100; adjFoe9c.hpMax = 100; adjFoe9c.turnDoneFlag = true; adjFoe9c.initVal = 110;
local distFoe9c = makeActor(2202, 2, 8, 6); // dist 2 from bro9c (tb.MeleeBeforeSlot == 1) & Init=85 (crossover == 1!)
distFoe9c.ap = 9; distFoe9c.turnDoneFlag = false; distFoe9c.initVal = 85;
local info9c = clone info9a;
info9c.Brothers = [bro9c, ally9c];
info9c.AllAllies = [bro9c, ally9c];
info9c.Enemies = [adjFoe9c, distFoe9c];
info9c.EngagedBrothers = 1;
::Tactical.TurnSequenceBar.m.CurrentEntities = [bro9c, distFoe9c, ally9c];
local w9c = F.evaluateTacticalWait(bro9c, info9c, null);
assert(w9c != null && w9c.Reason == "wait_combo_inzoc");
// Negative check 1: hcMe = 70 (> 62) -> rejected under relaxed Mode 3
sl9c.getHitchance = @(tgt) 70;
assert(F.evaluateTacticalWait(bro9c, info9c, null) == null);
// Negative check 2: Round 3 -> rejected under relaxed Mode 3
sl9c.getHitchance = @(tgt) 55;
mockRound = 3;
assert(F.evaluateTacticalWait(bro9c, info9c, null) == null);
// Negative check 3: Round 1 but adjacent enemy NOT isTurnDone() -> rejected
mockRound = 1;
adjFoe9c.turnDoneFlag = false;
assert(F.evaluateTacticalWait(bro9c, info9c, null) == null);

// 9d. R1 pre-shield solo protrusion veto in isBadOpeningProtrusionOrDescent
resetGrid();
mockRound = 1;
local dps9d = makeActor(1301, 1, 5, 6);
dps9d.hasShFlag = false; dps9d.idealR = 1; dps9d.props.MeleeDefense = 15;
local sh9d1 = makeActor(1302, 1, 4, 5); sh9d1.hasShFlag = true;
local sh9d2 = makeActor(1303, 1, 4, 7); sh9d2.hasShFlag = true;
local foe9d1 = makeActor(2301, 2, 9, 6); foe9d1.ap = 9; foe9d1.turnDoneFlag = false;
local foe9d2 = makeActor(2302, 2, 9, 7); foe9d2.ap = 9; foe9d2.turnDoneFlag = false;
local dest9d = getMockTile(7, 6); // dist 2..3 from both foes -> within walk+strike reach of >= 2 unacted foes
local info9d = clone info9a;
info9d.HoldLine = false;
info9d.EngagedBrothers = 0;
info9d.Brothers = [dps9d, sh9d1, sh9d2];
info9d.AllAllies = [dps9d, sh9d1, sh9d2];
info9d.Enemies = [foe9d1, foe9d2];
assert(F.isBadOpeningProtrusionOrDescent(dps9d, dest9d, null, info9d) == true);
dps9d.props.MeleeDefense = 24; // >= 22 -> allowed
assert(F.isBadOpeningProtrusionOrDescent(dps9d, dest9d, null, info9d) == false);
dps9d.props.MeleeDefense = 15;
info9d.EngagedBrothers = 1; // melee already engaged -> allowed
assert(F.isBadOpeningProtrusionOrDescent(dps9d, dest9d, null, info9d) == false);

// 9e. shouldSuppressEngageMelee (armed ranged with ammo + anti-lag shield tank R1 exemption) & shouldSuppressEngageRanged
resetGrid();
mockRound = 1;
local xbow9e = makeActor(1401, 1, 5, 6);
xbow9e.rangedFlag = true;
xbow9e.items.mainhand = {
    isLoaded = @() true,
    isItemType = @(t) t == ::Const.Items.ItemType.RangedWeapon,
    isWeaponType = @(t) t == ::Const.Items.WeaponType.Crossbow,
    getAmmo = @() 0,
    getAmmoMax = @() 0
};
assert(F.shouldSuppressEngageMelee(xbow9e, null) == true);
// Unloaded + 0 ammo anywhere + switched to melee -> not suppressed by armed-ranged guard
xbow9e.rangedFlag = false;
xbow9e.items.mainhand = {
    isItemType = @(t) t == ::Const.Items.ItemType.MeleeWeapon,
    isWeaponType = @(t) t == ::Const.Items.WeaponType.Sword
};
local info9e = clone info9a;
info9e.HoldLine = false;
F.shouldActorHold <- @(a, b) { Hold = false, Info = info9e, StrikePlan = null };
F.isRangedBaitPhase1Active <- @(i, a) true;
F.evaluateTacticalWait <- function(...) { return null; };
F.canMeaningfullyWait <- @(a) false;
// Anti-lag shield tank (MDef=25) is EXEMPT from isRangedBaitPhase1Active R1 suppression
local tank9e = makeActor(1402, 1, 6, 6);
tank9e.hasShFlag = true; tank9e.props.MeleeDefense = 25; tank9e.initVal = 70;
local fastStr9e = makeActor(1403, 1, 5, 7); fastStr9e.initVal = 95;
local foe9e = makeActor(2401, 2, 10, 6);
info9e.Brothers = [tank9e, fastStr9e];
info9e.AllAllies = [tank9e, fastStr9e];
info9e.Enemies = [foe9e];
assert(F.isShieldAntiLagR1(tank9e, info9e) == true);
assert(F.shouldSuppressEngageMelee(tank9e, null) == false);
// Non-anti-lag shield tank (MDef=12, low armor) IS still suppressed by isRangedBaitPhase1Active
tank9e.props.MeleeDefense = 12; tank9e.bArm = 60; tank9e.hArm = 60;
assert(F.isShieldAntiLagR1(tank9e, info9e) == false);
assert(F.shouldSuppressEngageMelee(tank9e, null) == true);
F.isRangedBaitPhase1Active <- origIsRangedBaitPhase1Active;
F.evaluateTacticalWait <- origEvaluateTacticalWait;
F.canMeaningfullyWait <- origCanMeaningfullyWait;

// shouldSuppressEngageRanged: SafeApproachRound == curRound and dZoc > 0 suppressed
local mockAgent9e = {
    flBeh = { m = { SafeApproachRound = 1 } },
    getBehavior = function(id) { return this.flBeh; }
};
xbow9e.rangedFlag = true;
xbow9e.items.mainhand = {
    isLoaded = @() true,
    isItemType = @(t) t == ::Const.Items.ItemType.RangedWeapon,
    isWeaponType = @(t) t == ::Const.Items.WeaponType.Crossbow,
    getAmmo = @() 10,
    getAmmoMax = @() 10
};
assert(F.shouldSuppressEngageRanged(xbow9e, mockAgent9e, getMockTile(6, 5), null) == true);
mockAgent9e.flBeh.m.SafeApproachRound = -1;
local zocDest9e = getMockTile(9, 6); // adjacent to foe9e (10,6) -> dZoc == 1
assert(F.shouldSuppressEngageRanged(xbow9e, mockAgent9e, zocDest9e, null) == true);

// 9f. Rotation parity (Ranged -> armored Reach-2 self-escape, armored Reach-2 -> Ranged extract, armor-cracked shieldbearer save)
//     and 7b Ranged Advance Fallback (unloaded AP < reload cost, reload-first when AP >= reload, fleeing cleanup ActiveEnemies == 0)
resetGrid();
mockRound = 2;
F.shouldActorHold <- @(a, b) { Hold = false, Info = F.assessBattle(a, b), StrikePlan = null };
F.canMeaningfullyWait <- @(a) false;
F.evaluateTacticalWait <- function(...) { return null; };
F.hasRangedShotAvailable <- @(a, e) false;
F.isUnreachableFleeingTarget <- @(a, f, i = null) false;
F.shouldWoundedRetreat <- @(a, b) false;
F.findBacklineSafeTile <- @(b, a, i) null;
F.findOpeningTerrainTile <- @(b, a, i, c) null;
F.findTacticalTerrainTile <- @(b, a, i) null;
F.findBestRangedMoveThenShoot <- @(b, a, i) null;
F.findRangedMoveThenShootTile <- @(b, a, i) null;
F.findBestReapPlan <- @(b, a, i) null;

// 9f-1: Engaged Ranged self-escapes via Rotation onto adjacent 0-ZoC heavy-armored Reach-2 ally (bArm=220 >= 210, totArm=400 >= 380)
local rngRot = makeActor(1501, 1, 6, 6);
rngRot.rangedFlag = true; rngRot.ap = 9;
rngRot.sks.addMock("actives.rotation", makeSkill("actives.rotation", 3, 25, 1, false, false));
local poleRot = makeActor(1502, 1, 5, 6); // dist 1 from rngRot, 0-ZoC
poleRot.idealR = 2; poleRot.hp = 85; poleRot.hpMax = 100; poleRot.bArm = 220; poleRot.hArm = 180;
local foeRot = makeActor(2501, 2, 7, 6); // adjacent to rngRot -> myZone == 1, poleRot allyZone == 0
F.assessBattle <- @(a, b) {
    Enemies = [foeRot], Brothers = [rngRot, poleRot], AllAllies = [rngRot, poleRot],
    ActiveEnemies = 1, EngagedBrothers = 1, EnemyMiasmaPriests = 0, OpeningPlan = null,
    HoldingHighGroundDef = false, SquadMinLvl = 0, FrontlineMinDist = 1, NoEnemyRanged = true,
    HoldLine = false, IsCrushing = false, IsFavorable = false, IsPressure = false,
    HasUndiscovered = false, FogDiscovered = 0, HillCampStall = false, StallBroken = false,
    LightMeleeVolleyRush = false, EnemyProjectileRanged = 0.0, PlayerRanged = 1.0
};
front.hasNegativeTileEffect <- @(t, a) false;
front.m.Mode = null; front.m.TargetTile = null; front.m.FailedSkills = {}; front.m.FailedSkillRound = -1;
front.m.SafeApproachRound = -1; front.m.BlockedRound = -1; front.m.MovedTileID = -1; front.m.LastRotPartnerID = -1;
local scRot1 = front._onEvaluateInner(rngRot);
assert(scRot1 > 1000.0 && front.m.Mode == "rotate_rescue" && front.m.TargetTile.ID == poleRot.getTile().ID);

// Light mail_shirt Reach-2 Pikeman (bArm = 130, hArm = 140, totArm = 270 < 380) MUST NOT be sacrificed into frontline ZoC
poleRot.bArm = 130; poleRot.hArm = 140;
front.m.Mode = null; front.m.TargetTile = null; front.m.LastRotPartnerID = -1;
front._onEvaluateInner(rngRot);
assert(front.m.Mode != "rotate_rescue");

// 9f-2: Healthy heavy-armored Reach-2 ally (bArm = 220 >= 210, totArm = 400 >= 380, HP = 85% >= 75%) extracts adjacent allyZone == 1 Ranged ally
poleRot.bArm = 220; poleRot.hArm = 180;
poleRot.sks.addMock("actives.rotation", makeSkill("actives.rotation", 3, 25, 1, false, false));
front.m.Mode = null; front.m.TargetTile = null; front.m.LastRotPartnerID = -1;
local scRot2 = front._onEvaluateInner(poleRot);
assert(scRot2 > 900.0 && front.m.Mode == "rotate_rescue" && front.m.TargetTile.ID == rngRot.getTile().ID);

// 9f-3: Healthy frontliner at myZone == 0 extracts armor-cracked shieldbearer (bArm = 25 <= 35, HP = 60% <= 65%, allyZone == 2)
resetGrid();
mockRound = 2;
local freshBro = makeActor(1510, 1, 5, 6);
freshBro.hp = 90; freshBro.hpMax = 100; freshBro.ap = 9;
freshBro.sks.addMock("actives.rotation", makeSkill("actives.rotation", 3, 25, 1, false, false));
local crackedTank = makeActor(1511, 1, 6, 6);
crackedTank.hasShFlag = true; crackedTank.hp = 60; crackedTank.hpMax = 100; crackedTank.bArm = 25;
local fCr1 = makeActor(2511, 2, 7, 6);
local fCr2 = makeActor(2512, 2, 7, 5); // crackedTank has allyZone == 2, freshBro has myZone == 0
F.assessBattle <- @(a, b) {
    Enemies = [fCr1, fCr2], Brothers = [freshBro, crackedTank], AllAllies = [freshBro, crackedTank],
    ActiveEnemies = 2, EngagedBrothers = 1, EnemyMiasmaPriests = 0, OpeningPlan = null,
    HoldingHighGroundDef = false, SquadMinLvl = 0, FrontlineMinDist = 1, NoEnemyRanged = true,
    HoldLine = false, IsCrushing = false, IsFavorable = false, IsPressure = true,
    HasUndiscovered = false, FogDiscovered = 0, HillCampStall = false, StallBroken = false,
    LightMeleeVolleyRush = false, EnemyProjectileRanged = 0.0, PlayerRanged = 0.0
};
front.m.Mode = null; front.m.TargetTile = null;
local scRot3 = front._onEvaluateInner(freshBro);
assert(scRot3 >= 900.0 && front.m.Mode == "rotate_rescue" && front.m.TargetTile.ID == crackedTank.getTile().ID);

// 9f-4: 7b Ranged Advance Fallback for unloaded xbow (AP < reload cost) & fleeing cleanup (ActiveEnemies == 0)
resetGrid();
mockRound = 4;
local xbow7b = makeActor(1520, 1, 5, 6);
xbow7b.rangedFlag = true;
local xbow7bLoaded = false;
xbow7b.items.mainhand = {
    isLoaded = @() xbow7bLoaded,
    isItemType = @(t) t == ::Const.Items.ItemType.RangedWeapon,
    isWeaponType = @(t) t == ::Const.Items.WeaponType.Crossbow,
    getAmmo = @() 10,
    getAmmoMax = @() 10
};
local rel7b = makeSkill("actives.reload_bolt", 4, 10, 0, false, false);
rel7b.isAffordable = @() xbow7b.ap >= 4;
xbow7b.sks.addMock("actives.reload_bolt", rel7b);
local fleeFoe7b = makeActor(2520, 2, 10, 6); // dist 5
fleeFoe7b.mor = ::Const.MoraleState.Fleeing;
F.assessBattle <- @(a, b) {
    Enemies = [fleeFoe7b], Brothers = [xbow7b], AllAllies = [xbow7b],
    ActiveEnemies = 0, EngagedBrothers = 0, EnemyMiasmaPriests = 0, OpeningPlan = null,
    HoldingHighGroundDef = false, SquadMinLvl = 0, FrontlineMinDist = 5, NoEnemyRanged = true,
    HoldLine = false, IsCrushing = false, IsFavorable = false, IsPressure = false,
    HasUndiscovered = false, FogDiscovered = 0, HillCampStall = false, StallBroken = false,
    LightMeleeVolleyRush = false, EnemyProjectileRanged = 0.0, PlayerRanged = 1.0
};
navResult.perFoePath = {}; navResult.pathOk = true; navResult.complete = true; navResult.tiles = 1; navResult.apReq = 2; navResult.fatReq = 4;
::Tactical.getNavigator = @() testNav;

// Unloaded with 6 AP >= reload 4 AP -> let Reload run first (do NOT return 16.0 safe_approach)
xbow7b.ap = 6;
front.m.Mode = null; front.m.TargetTile = null; front.m.SafeApproachRound = -1; front.m.BlockedRound = -1; front.m.MovedTileID = -1;
local sc7bRel = front._onEvaluateInner(xbow7b);
assert(sc7bRel != 16.0);

// Unloaded with 3 AP < reload 4 AP -> safe_approach runs (16.0)
xbow7b.ap = 3;
front.m.Mode = null; front.m.TargetTile = null; front.m.SafeApproachRound = -1; front.m.BlockedRound = -1; front.m.MovedTileID = -1;
local sc7bLow = front._onEvaluateInner(xbow7b);
assert(sc7bLow == 16.0 && front.m.Mode == "safe_approach");

// Loaded xbow in fleeing cleanup (ActiveEnemies == 0, curMinDR == 5) -> safe_approach runs (16.0)
xbow7bLoaded = true;
xbow7b.ap = 9;
front.m.Mode = null; front.m.TargetTile = null; front.m.SafeApproachRound = -1; front.m.BlockedRound = -1; front.m.MovedTileID = -1;
local sc7bFlee = front._onEvaluateInner(xbow7b);
assert(sc7bFlee == 16.0 && front.m.Mode == "safe_approach");
})();

// --- Part 10: Bannerman +3 AP Maximum-Ally-Contact Anchoring (isBannermanOrInspirer, evaluateBannerInspiringPocket, findSmartPolearmTile) ---
(function() {
resetGrid();
mockRound = 6;
local ban10 = makeActor(1601, 1, 12, 13);
ban10.idealR = 2; ban10.ap = 4; ban10.apMax = 9;
ban10.items.mainhand = { getID = @() "tool.faction_banner", isItemType = @(t) false, isWeaponType = @(t) false };
ban10.sks.addMock("perk.inspiring_presence", { isEnabled = @() true, m = { IsForceEnabled = false, IsActive = false } });
local imp10 = makeSkill("actives.impale", 5, 12, 2, false, true);
imp10.isAffordable = @() ban10.ap >= 5;
ban10.sks.addMock("actives.impale", imp10);
assert(F.hasActiveInspiringPresence(ban10) == true);
assert(F.isBannermanOrInspirer(ban10) == true);

local knt10 = makeActor(1602, 1, 13, 12); knt10.hasShFlag = true;
local ftm10 = makeActor(1603, 1, 14, 13); ftm10.hasShFlag = true;
local bill10 = makeActor(1604, 1, 15, 13); bill10.idealR = 2;
local xbow10 = makeActor(1605, 1, 14, 14); xbow10.rangedFlag = true; // adj to (13,13) & engaged ftm10@(14,13)
local foe10 = makeActor(2601, 2, 14, 12);
local info10 = {
    Enemies = [foe10],
    Brothers = [ban10, knt10, ftm10, bill10, xbow10],
    AllAllies = [ban10, knt10, ftm10, bill10, xbow10],
    ActiveEnemies = 1,
    EngagedBrothers = 2
};

local pOuter10 = F.evaluateBannerInspiringPocket(ban10, getMockTile(12, 13), info10);
local pInner10 = F.evaluateBannerInspiringPocket(ban10, getMockTile(13, 13), info10);
assert(pOuter10.Inspired == 1); // only knt10@(13,12)
assert(pInner10.Inspired == 3); // knt10@(13,12) + ftm10@(14,13) + Row-2 xbow10@(14,14) adj to ftm10!
assert(pInner10.Score > pOuter10.Score + 15.0);

// Leftover 4 AP after impale at (12,13) -> findSmartPolearmTile tucks into higher-ally (13,13) pocket!
F.findSameTurnStrikePlan <- @(a, e) null;
F.isAlliedSpearwallKillZoneTile <- @(a, d, i) false;
F.isPreSpearwallForwardScreenTile <- @(a, d, i) false;
F.isUphillMeleeTrap <- @(d, a, i) { IsTrap = false, PolearmTrap = false, EmptyHillTrap = false };
F.evaluateEnemyAoEReach2Risk <- @(a, t, i) 0.0;
F.countScreenBlockersBetween <- @(t, a, ft) { Blockers = 1, Strong = 1 };
local nav10 = {
    createSettings = testNav.createSettings,
    lastDst = null,
    findPath = function(src, dst, settings, flags) { this.lastDst = dst; return true; },
    getCostForPath = function(actor, settings, ap, fat) {
        local d = actor.getTile().getDistanceTo(this.lastDst);
        local costAP = d * 2;
        local ok = (costAP <= ap && d <= 2);
        return { IsComplete = ok, End = ok ? this.lastDst : null, Tiles = d, ActionPointsRequired = costAP, FatigueRequired = d * 4 };
    }
};
::Tactical.getNavigator = @() nav10;
local mockBeh10 = { hasNegativeTileEffect = @(d, a) false };
local tuckT = F.findSmartPolearmTile(mockBeh10, ban10, info10);
assert(tuckT != null && tuckT.SquareCoords.X == 13 && tuckT.SquareCoords.Y == 13);

// Once seated at max-ally pocket (13,13) with 4 AP left -> must return null (hold steady, no wandering!)
getMockTile(12, 13).OccActor = null;
getMockTile(12, 13).IsEmpty = true;
getMockTile(12, 13).IsOccupiedByActor = false;
ban10.tile = getMockTile(13, 13);
ban10.tile.OccActor = ban10;
ban10.tile.IsEmpty = false;
ban10.tile.IsOccupiedByActor = true;
local holdT = F.findSmartPolearmTile(mockBeh10, ban10, info10);
assert(holdT == null);
::Tactical.getNavigator = @() testNav;
})();

// --- Part 11: Gen 91 Block 0 Riposte 2-tile hitchance, planBFb single increment, petStats highDef/Souls/JadeShell ---
(function() {
    resetGrid();
    mockRound = 3;
    // 11a) Verify `evaluateRiposteThreatWindow` does NOT call out-of-range `getHitchance` -> 0 -> 0.05 at df == 2!
    local ripBro = makeActor(1101, 1, 10, 10);
    ripBro.ap = 9;
    ripBro.props.MeleeDefense = 10; // low MDef -> dist-2 80 MSk enemy has 70% hit (30% miss -> 0.75*0.30 = 0.225 < 0.35!)
    ripBro.getInitiative = @() 100;
    ripBro.getOffhandItem <- @() { isItemType = @(t) t == ::Const.Items.ItemType.Shield };
    ripBro.items.getItemAtSlot = @(slot) (slot == ::Const.ItemSlot.Offhand) ? { isItemType = @(t) t == ::Const.Items.ItemType.Shield } : null;
    ripBro.sks.addMock("actives.riposte", makeSkill("actives.riposte", 4, 25, 0, false, false));
    local farFoe = makeActor(1102, 2, 12, 10);
    farFoe.ap = 9;
    farFoe.props.MeleeSkill = 80;
    farFoe.getInitiative = @() 110;
    local eSlash = makeSkill("actives.slash", 4, 10, 1, false, true);
    eSlash.getHitchance = @(tgt) 0; // Simulates vanilla BB out-of-range 0% at dist 2!
    farFoe.sks.addMock("actives.slash", eSlash);
    local infoRip = {
        Enemies = [farFoe], Brothers = [ripBro], AllAllies = [ripBro],
        EngagedBrothers = 0, ActiveEnemies = 1, IsCrushing = false,
        HoldingHighGroundDef = false, HillCampStall = false, NoEnemyRanged = true,
        FrontlineMinDist = 2, SquadMinLvl = 0, OpeningPlan = null,
        EnemyMiasmaPriests = 0, HasUndiscovered = false, FogDiscovered = 0
    };
    local rw = F.evaluateRiposteThreatWindow(ripBro, infoRip);
    assert(!rw.Allow && rw.Reason == "low_incoming_swings");

    // 11b) Verify `bgp_autopilot_frontline.nut` increments `PlanBAtomicFallbacks` exactly ONCE on Riposte rejection.
    local fbBefore = F.Perf.PlanBAtomicFallbacks;
    local capRejReason = null;
    local origRej11 = F.handlePlanBCommandRejected;
    F.handlePlanBCommandRejected <- function(e, ag, st, cmd, reason) {
        capRejReason = reason;
        st.PlanBAtomicCmd = null;
    };
    F.Rollout.ServerOnline = true;
    local st11 = F.battleState();
    st11.PlanBAtomicCmd = { Kind = "riposte", SkillID = "actives.riposte", TargetExtID = -1, DestX = 10, DestY = 10, Round = 3, ActorID = 1101 };
    F.assessBattle <- @(a, b) infoRip;
    front.m.Mode = null;
    try { front._onEvaluateInner(ripBro); } catch (ignoredPostRejectPlanA) {}
    F.handlePlanBCommandRejected <- origRej11;
    assert(F.Perf.PlanBAtomicFallbacks == fbBefore + 1);
    assert(capRejReason == "riposte_window:low_incoming_swings");

    // 11c) Verify `serializeEquippedPetStats` evaluates `highDef` on raw Attributes BEFORE undying_champion 1.1x,
    //      applies Oath x1.15 damage + Swallowed Souls + JadeShell into 21st `pFlags2` element.
    local mockAcc = {
        m = {
            Entity = null,
            Wounds = 0,
            Level = 1,
            Quirks = [],
            Attributes = { Hitpoints = 100, Stamina = 100, Bravery = 80, Initiative = 80, MeleeSkill = 70, RangedSkill = 0, MeleeDefense = 19, RangedDefense = 10 }
        },
        getID = @() "accessory.bgp_pet_pale_lich",
        getType = @() 23,
        getScript = @() "scripts/entity/tactical/enemies/bgp_pet_pale_lich",
        getArmorScript = @() null,
        isUnleashed = @() false
    };
    local flagsMap = {
        "Species.1": 1, "Species.2": 1, "Species.5": 1,
        "Species.9": 1, "Species.10": 1, "Species.11": 1, "Species.12": 1,
        "ChampionRacial": 1, "JadeShell": 1, "Breakthrough": 2
    };
    ::MSU.isEqual <- @(a, b) a == b;
    ::BGP.NecroPet <- { isOwnType = @(t) true };
    ::PaleSovereign <- {
        isActive = @() true,
        isLich = @(a) true,
        isCoffin = @(a) true,
        mainPet = @() mockAcc,
        BreakCost = { MarrowLimit = 3 },
        EliteRaisedKinds = {},
        petGet = @(a, k) (k in flagsMap) ? flagsMap[k] : 0
    };
    local mentor11 = makeActor(1103, 1, 9, 10);
    mentor11.props.getBravery <- @() 80;
    mentor11.items.getItemAtSlot = @(slot) (slot == ::Const.ItemSlot.Accessory) ? mockAcc : null;
    mentor11.sks.addMock("background.bgp_necromancer", { getID = @() "background.bgp_necromancer" });
    mentor11.sks.addMock("perk.bgp_necro_undying_champion", { getID = @() "perk.bgp_necro_undying_champion" });
    local petJson = F.serializeEquippedPetStats(mentor11, mentor11.getSkills(), mentor11.getCurrentProperties());
    // rawMDef=19 (<20) -> lowDef branch (hpM = 1.15*1.15 = 1.3225, NOT 1.15!); HP=(100+30+15)*1.1=160 -> floor(160*1.3225)=211!
    // pFlags2 = 1|2|4|8 = 15 at 21st slot (includes V2.9 f607fc2 PFLAG2_USES_FATIGUE = 8 for Lich King)!
    assert(petJson.find("\"petStats\":[211,211,") != null);
    assert(petJson.find(",15,15]") != null);
    delete ::PaleSovereign;
})();

// ============================================================================
// Part 12: Noble Mirror 4-Bug Tactical Hotfix (Pure-EV Riposte & 2-Rot Relay)
// ============================================================================
(function() {
    resetGrid();
    mockRound = 4;
    local origCompDmg = F.computeSkillExpectedDamage;
    local origCheapest = F.cheapestMeleeSkill;
    // 12a: Pure-EV Riposte allows healthy Shieldman at 38% hit chance (positive EV) and vetoes wounded 22-HP suicide
    local shBro = makeActor(1201, 1, 6, 6);
    shBro.hasShFlag = true; shBro.hp = 90; shBro.hpMax = 90; shBro.bArm = 210; shBro.hArm = 180;
    local ripFoe = makeActor(2201, 2, 7, 6);
    ripFoe.hasShFlag = false; ripFoe.hp = 100; ripFoe.hpMax = 100;
    ripFoe.sks.addMock("effects.riposte", { getID = @() "effects.riposte" });
    local mySlash = makeSkill("actives.slash", 4, 10, 1, false, true);
    local eRipSk = makeSkill("actives.slash", 4, 10, 1, false, true);
    eRipSk.getHitchance <- @(t) (t.getID() == 1201) ? 20 : 75;
    eRipSk.getExpectedDamage <- @(t) (t.getID() == 1201)
        ? { HitpointDamage = 8, DirectDamage = 2, ArmorDamage = 14 }
        : { HitpointDamage = 28, DirectDamage = 8, ArmorDamage = 20 };
    F.cheapestMeleeSkill <- @(a, inc = false) (a.getID() == 2201) ? eRipSk : mySlash;
    F.computeSkillExpectedDamage <- @(a, s, t, ot = null) { Hit = 38, OnHitRawHP = 22.0, OnHitArm = 24.0 };
    local rSafe = F.evaluateRiposteAttackSafety(shBro, ripFoe, mySlash, shBro.getTile());
    assert(rSafe.Allow == true && rSafe.Triggered == true);

    local lowBro = makeActor(1202, 1, 6, 7);
    lowBro.hasShFlag = false; lowBro.hp = 22; lowBro.hpMax = 80; lowBro.bArm = 0; lowBro.hArm = 0;
    F.computeSkillExpectedDamage <- @(a, s, t, ot = null) { Hit = 25, OnHitRawHP = 14.0, OnHitArm = 12.0 };
    local rVeto = F.evaluateRiposteAttackSafety(lowBro, ripFoe, mySlash, lowBro.getTile());
    assert(rVeto.Allow == false && rVeto.Triggered == true);
    F.computeSkillExpectedDamage <- origCompDmg;
    F.cheapestMeleeSkill <- origCheapest;

    // 12b: LastRotPartnerID blocks exact A<->B ping-pong while allowing A<->B then A<->C 2-Rotation relay
    resetGrid();
    mockRound = 3;
    local sh12 = makeActor(1210, 1, 4, 6);
    sh12.hasShFlag = true; sh12.hp = 95; sh12.hpMax = 100; sh12.bArm = 240; sh12.hArm = 200; sh12.ap = 9;
    sh12.fat = 10; sh12.fatMax = 100;
    sh12.sks.addMock("actives.rotation", makeSkill("actives.rotation", 3, 20, 1, false, false));
    local mid12 = makeActor(1211, 1, 5, 6);
    mid12.hp = 85; mid12.hpMax = 100; mid12.bArm = 150; mid12.hArm = 120;
    local hvt12 = makeActor(1212, 1, 6, 6);
    hvt12.rangedFlag = true; hvt12.hp = 55; hvt12.hpMax = 65; hvt12.bArm = 90; hvt12.hArm = 90;
    local foe12 = makeActor(2210, 2, 7, 6);
    F.assessBattle <- @(a, b) {
        Enemies = [foe12], Brothers = [sh12, mid12, hvt12], AllAllies = [sh12, mid12, hvt12],
        ActiveEnemies = 1, EngagedBrothers = 1, EnemyMiasmaPriests = 0, OpeningPlan = null,
        HoldingHighGroundDef = false, SquadMinLvl = 0, FrontlineMinDist = 1, NoEnemyRanged = true,
        HoldLine = false, IsCrushing = false, IsFavorable = false, IsPressure = false,
        HasUndiscovered = false, FogDiscovered = 0, HillCampStall = false, StallBroken = false,
        LightMeleeVolleyRush = false, EnemyProjectileRanged = 0.0, PlayerRanged = 1.0
    };
    front.m.Mode = null; front.m.TargetTile = null; front.m.FailedSkills = {}; front.m.FailedSkillRound = -1;
    front.m.LastRotPartnerID = -1;
    local scRelay = front._onEvaluateInner(sh12);
    assert(scRelay > 850.0 && front.m.Mode == "rotate_rescue" && front.m.TargetTile.ID == mid12.getTile().ID);
    // Block same-partner ping-pong when LastRotPartnerID == mid12.getID()
    front.m.Mode = null; front.m.TargetTile = null; front.m.LastRotPartnerID = mid12.getID();
    front._onEvaluateInner(sh12);
    assert(front.m.Mode != "rotate_rescue" || front.m.TargetTile.ID != mid12.getTile().ID);
})();

// ============================================================================
// Part 13: Zero-Benefit Rally Guard & Pure-EV ZoC Entry (No Hard HP/Armor Cutoff)
// ============================================================================
(function() {
    resetGrid();
    mockRound = 1;
    // 13a: Load hooks_attacks_and_support.nut helper directly or test F.hasRallyBeneficiaryInRange
    local hookTxt = readFileText("rules/perks/mod_bg_unique_perks/autopilot/hooks_attacks_and_support.nut");
    assert(hookTxt.find("hasRallyBeneficiaryInRange") != null);
    local atomicTxt = readFileText("rules/perks/mod_bg_unique_perks/autopilot/frontline_planb_atomic_eval.nut");
    assert(atomicTxt.find("rally_zero_benefit") != null);
    assert(atomicTxt.find("step_negative_ev_zoc_trade") != null);
    assert(atomicTxt.find("move_negative_ev_zoc_trade") != null);
    local execTxt = readFileText("rules/perks/mod_bg_unique_perks/autopilot/frontline_exec_modes.nut");
    assert(execTxt.find("bgp_rot_rescued_round") != null);
    local serTxt = readFileText("rules/perks/mod_bg_unique_perks/autopilot/planb_actor_serializer.nut");
    assert(serTxt.find("rotResc") != null);

    // 13b: Runtime check of F.evaluateZoCEntryTradeEV (wounded low-MDef vs high-MDef Nimble vs lethal finish)
    local origCompDmg = F.computeSkillExpectedDamage;
    local origCheapest = F.cheapestMeleeSkill;
    local origPri = F.primaryRolloutSkill;

    local sgt = makeActor(1301, 1, 12, 12);
    sgt.hasShFlag = false; sgt.hp = 32; sgt.hpMax = 90; sgt.bArm = 10; sgt.hArm = 10;
    sgt.props.getMeleeDefense <- @() 28;
    sgt.props.getMeleeSkill <- @() 75;
    sgt.flags.set("bgp_rot_rescued_round", mockRound);
    local rk = makeActor(2301, 2, 14, 12);
    rk.hp = 130; rk.hpMax = 130; rk.bArm = 260; rk.hArm = 240;
    rk.props.getMeleeSkill <- @() 85;
    rk.props.getMeleeDefense <- @() 15;
    local myAtk = makeSkill("actives.hammer", 4, 12, 1, false, true);
    local rkAtk = makeSkill("actives.slash", 4, 12, 1, false, true);
    rkAtk.getHitchance <- @(t) (t.getID() == 1301) ? 62 : 10;
    F.primaryRolloutSkill <- @(a) myAtk;
    F.cheapestMeleeSkill <- @(a, inc = false) (a.getID() == 2301) ? rkAtk : myAtk;
    F.computeSkillExpectedDamage <- function(a, s, t, ot = null) {
        if (a.getID() == 2301) return { Hit = (t.getID() == 1301 ? 62 : 10), OnHitRawHP = 34.0, OnHitArm = 28.0 };
        return { Hit = 60, OnHitRawHP = 18.0, OnHitArm = 28.0 };
    };
    local dest13 = getMockTile(13, 12);
    local info13 = { Enemies = [rk], Brothers = [sgt, makeActor(1302, 1, 10, 12), makeActor(1303, 1, 10, 13), makeActor(1304, 1, 10, 14)] };
    local evSgt = F.evaluateZoCEntryTradeEV(sgt, dest13, rk, myAtk, false, 2, 4, info13);
    assert(evSgt.Allow == false);

    // High-MDef Nimble duelist (38/80 HP, 20 armor, 65 MDef, 10% enemy hit chance) MUST be allowed!
    local sm = makeActor(1309, 1, 12, 12);
    sm.hasShFlag = false; sm.hp = 38; sm.hpMax = 80; sm.bArm = 20; sm.hArm = 20;
    sm.props.getMeleeDefense <- @() 65;
    sm.props.getMeleeSkill <- @() 90;
    local evSm = F.evaluateZoCEntryTradeEV(sm, dest13, rk, myAtk, true, 2, 4, info13);
    assert(evSm.Allow == true);

    F.computeSkillExpectedDamage <- origCompDmg;
    F.cheapestMeleeSkill <- origCheapest;
    F.primaryRolloutSkill <- origPri;

    // 13c: Rotation rescue must NEVER call .getTile() after rot.use(dest) (C++ switchEntities unplaces both actors mid-swap)
    resetGrid();
    mockRound = 5;
    local origExecTileSafe = true;
    local rUser = makeActor(1320, 1, 10, 10);
    local rPart = makeActor(1321, 1, 11, 10);
    local rFoe = makeActor(2320, 2, 12, 10);
    local rDest = getMockTile(11, 10);
    local rOrig = getMockTile(10, 10);
    rDest.IsOccupiedByActor = true;
    rDest.getEntity <- @() rPart;
    rDest.getZoneOfControlCountOtherThan <- @(f) 1;
    rOrig.getZoneOfControlCountOtherThan <- @(f) 0;
    local rBadTile = {
        ID = -1, Level = 0, IsEmpty = false, IsOccupiedByActor = false,
        getZoneOfControlCountOtherThan = function(f) { origExecTileSafe = false; throw "NATIVE_UNPLACED_TILE_CRASH"; }
    };
    local rotSk = makeSkill("actives.rotation", 3, 20, 1, false, false);
    rotSk.getDelay <- @() 0;
    rotSk.use <- function(t) {
        rUser.placed <- false; rPart.placed <- false;
        rUser.getTile <- @() rBadTile;
        rPart.getTile <- @() rBadTile;
        rUser.ap -= 3;
        return true;
    };
    rUser.getTile <- @() rOrig;
    rPart.getTile <- @() rDest;
    front.m.Mode = "rotate_rescue";
    front.m.Skill = rotSk;
    front.m.TargetTile = rDest;
    front.m.PlanBExecTrack = null;
    front._onExecuteInner(rUser);
    assert(origExecTileSafe == true);
    assert(rPart.flags.has("bgp_rot_rescued_round") && rPart.flags.getAsInt("bgp_rot_rescued_round") == mockRound);
    assert(!rUser.flags.has("bgp_rot_rescued_round"));
})();

print("PASS: Gen 91 Step 0.1 + Step 2 + Part 10-13 Block 0 + Noble Mirror Hotfix Squirrel suite\n");
