// Standalone Squirrel unit test for Gen 90 Step 0.1:
// 1) weapon.onDamageDealt skips durability loss for non-weapon body attacks and disarmed actors;
// 2) double_grip.onTargetHit skips Dazed application for non-weapon body attacks;
// 3) pale_tier_attack.onAnySkillUsed strips Reforged & vanilla special.double_grip bonuses cleanly;
// 4) validatePlanBFollowUpLive & bgp_autopilot_frontline cleanly execute move_engage -> follow_up: "wait".
// Run with sq.exe from mod_src.

::BGP <- {
    HooksMod = { queue = function(...) {}, hook = function(k, fn) {} },
    Autopilot = { Frontline = { isCasterRole = @(u) false, isRangedRole = @(u) false } },
    hasShield = @(u) false
};
::Autopilot <- { conf = @(k) true };
::MSU <- {
    isNull = @(u) u == null,
    isKindOf = @(obj, name) obj != null && ("__kind" in obj) && obj.__kind == name
};
::Const <- {
    ItemSlot = { Accessory = 8, Bag = 3, Mainhand = 1, Offhand = 2 },
    SkillType = { Active = 1, Passive = 2 },
    SkillOrder = { OffensiveTargeted = 50, VeryLast = 100 },
    BodyPart = { Body = 0, Head = 1 },
    Items = {
        ItemType = { MeleeWeapon = 1, Weapon = 2, TwoHanded = 4 },
        WeaponType = { Axe = 1, Cleaver = 2, Dagger = 3, Flail = 4, Hammer = 5, Mace = 6, Spear = 7, Sword = 8 }
    },
    Faction = { Player = 1 },
    MoraleState = { Fleeing = 0 },
    Movement = { AutoEndTurnBelowAP = 2 },
    AI = { Behavior = { Score = { Zero = 0 } } }
};
::Math <- { maxf = @(a, b) a > b ? a : b, max = @(a, b) a > b ? a : b, min = @(a, b) a < b ? a : b, floor = floor };
::Hooks <- { QueueBucket = { VeryLate = 1 }, hasMod = @(k) false };
::Time <- { getRound = @() 2 };

// --- Part 1 & 2: Test pale_tier_attack.nut double_grip & weapon stripping ---
local basePassive = {
    m = {},
    function create() {
        this.m.Type <- 0;
        this.m.Order <- 0;
        this.m.IsActive <- false;
        this.m.IsTargeted <- false;
        this.m.IsAttack <- false;
        this.m.IsWeaponSkill <- true;
        this.m.IsIgnoredAsAOO <- false;
        this.m.IsShowingProjectile <- false;
        this.m.MinRange <- 0;
    }
};
::inherit <- function(path, obj) {
    if (path == "scripts/skills/effects/pale_tier_passive") {
        obj.pale_tier_passive <- basePassive;
    }
    return obj;
};
dofile("integration/pale_sovereign/scripts/skills/actives/pale_tier_attack.nut");

local mockWeapon = {
    __kind = "weapon",
    m = { ArmorDamageMult = 1.25, DirectDamageAdd = 0.10, ChanceToHitHead = 15, Reach = 4, Condition = 50.0 },
    function isItemType(t) { return t == ::Const.Items.ItemType.MeleeWeapon || t == ::Const.Items.ItemType.Weapon; }
};
local mockDisarmed = false;
local mockCanDG = true;
local mockDGMode = "reforged_axe";
local mockDGSkill = {
    function canDoubleGrip() { return mockCanDG; }
    function applyBonusOnUpdate(p) {
        if (mockDGMode == "reforged_axe") {
            p.MeleeDamageMult *= 1.15;
            p.DamageDirectAdd += 0.15;
            p.HitChance[::Const.BodyPart.Head] += 20;
        } else if (mockDGMode == "reforged_flail") {
            p.Reach += 1;
            p.MeleeDamageMult *= 1.10;
            p.HitChance[::Const.BodyPart.Head] += 10;
            p.DamageDirectAdd += 0.20;
        } else if (mockDGMode == "reforged_cleaver") {
            p.MeleeDamageMult *= 1.30;
        }
    }
};
local mockDGSkillVanilla = {
    function canDoubleGrip() { return mockCanDG; }
};
local activeDG = mockDGSkill;
local mockActorSkills = {
    function getSkillByID(id) { return id == "special.double_grip" ? activeDG : null; }
};
local mockActor = {
    function getMainhandItem() { return mockWeapon; }
    function isDisarmed() { return mockDisarmed; }
    function getSkills() { return mockActorSkills; }
};
local mockContainer = {
    function getActor() { return mockActor; }
};

local atk = clone ::pale_tier_attack;
atk.m = {
    DamageLow = 0, DamageHigh = 0, ArmorEfficiency = 1.0,
    Type = 0, Order = 0, IsActive = false, IsTargeted = false,
    IsAttack = false, IsWeaponSkill = true, IsIgnoredAsAOO = false,
    IsShowingProjectile = false, MinRange = 0
};
atk.create();
atk.m.DamageLow = 40;
atk.m.DamageHigh = 60;
atk.m.ArmorEfficiency = 1.4;
atk.getContainer <- @() mockContainer;
assert(!atk.m.IsWeaponSkill);

local function approxEq(a, b) {
    local d = a - b;
    return (d < 0 ? -d : d) < 0.0001;
}

// Case 1A: Reforged Axe double_grip (1.15x melee, +0.15 dir, +20 head) + weapon Reach 4
mockDisarmed = false;
mockCanDG = true;
mockDGMode = "reforged_axe";
activeDG = mockDGSkill;
local props = {
    DamageArmorMult = 1.25,
    DamageDirectAdd = 0.25, // 0.10 wep + 0.15 dg
    HitChance = [75, 60],   // 25 base + 15 wep + 20 dg
    MeleeDamageMult = 1.15,
    Reach = 4,
    DamageRegularMin = 0,
    DamageRegularMax = 0
};
atk.onAnySkillUsed(atk, null, props);
assert(approxEq(props.MeleeDamageMult, 1.0));
assert(approxEq(props.DamageDirectAdd, 0.0));
assert(props.HitChance[::Const.BodyPart.Head] == 25);
assert(props.Reach == 0);
assert(approxEq(props.DamageArmorMult, 1.4));
assert(props.DamageRegularMin == 40 && props.DamageRegularMax == 60);

// Case 1B: Reforged Flail double_grip (+1 reach, 1.1x melee, +10 head, +0.20 dir)
mockDGMode = "reforged_flail";
local propsFlail = {
    DamageArmorMult = 1.25,
    DamageDirectAdd = 0.30,
    HitChance = [75, 50],
    MeleeDamageMult = 1.10,
    Reach = 5, // 4 wep + 1 dg
    DamageRegularMin = 0,
    DamageRegularMax = 0
};
atk.onAnySkillUsed(atk, null, propsFlail);
assert(approxEq(propsFlail.MeleeDamageMult, 1.0));
assert(approxEq(propsFlail.DamageDirectAdd, 0.0));
assert(propsFlail.HitChance[::Const.BodyPart.Head] == 25);
assert(propsFlail.Reach == 0);

// Case 1C: Vanilla double_grip (no applyBonusOnUpdate -> 1.25x fallback)
activeDG = mockDGSkillVanilla;
local propsVan = {
    DamageArmorMult = 1.25,
    DamageDirectAdd = 0.10,
    HitChance = [75, 40],
    MeleeDamageMult = 1.25,
    Reach = 4,
    DamageRegularMin = 0,
    DamageRegularMax = 0
};
atk.onAnySkillUsed(atk, null, propsVan);
assert(approxEq(propsVan.MeleeDamageMult, 1.0));
assert(approxEq(propsVan.DamageDirectAdd, 0.0));
assert(propsVan.HitChance[::Const.BodyPart.Head] == 25);

// Case 1D: Disarmed (canDoubleGrip == false, Reach not added by weapon)
mockDisarmed = true;
mockCanDG = false;
activeDG = mockDGSkill;
local propsDis = {
    DamageArmorMult = 1.25,
    DamageDirectAdd = 0.10,
    HitChance = [75, 40],
    MeleeDamageMult = 1.0,
    Reach = 0,
    DamageRegularMin = 0,
    DamageRegularMax = 0
};
atk.onAnySkillUsed(atk, null, propsDis);
assert(approxEq(propsDis.MeleeDamageMult, 1.0));
assert(propsDis.Reach == 0);

// --- Part 3: Test tier_combat.nut weapon.onDamageDealt & double_grip.onTargetHit hooks ---
local hooked = {};
local hookedTree = {};
::PaleSovereign <- {
    Mod = {
        hook = function(path, fn) { hooked[path] <- fn; },
        hookTree = function(path, fn) { hookedTree[path] <- fn; }
    }
};
dofile("integration/pale_sovereign/pale_sovereign/tier_combat.nut");
assert("scripts/items/weapons/weapon" in hooked);
assert("scripts/skills/special/double_grip" in hookedTree);

local origDmgCalls = 0;
local qWep = { onDamageDealt = null };
hooked["scripts/items/weapons/weapon"](qWep);
local wrappedOnDamageDealt = qWep.onDamageDealt(function(_t, _s, _h) { origDmgCalls++; });
local wepObj = { getContainer = @() mockContainer };

mockDisarmed = false;
wrappedOnDamageDealt.call(wepObj, null, { m = { IsWeaponSkill = false } }, null);
assert(origDmgCalls == 0); // Non-weapon skill MUST NOT degrade durability
mockDisarmed = true;
wrappedOnDamageDealt.call(wepObj, null, { m = { IsWeaponSkill = true } }, null);
assert(origDmgCalls == 0); // Disarmed actor MUST NOT degrade durability
mockDisarmed = false;
wrappedOnDamageDealt.call(wepObj, null, { m = { IsWeaponSkill = true } }, null);
assert(origDmgCalls == 1); // Normal weapon skill passes through

local origDGHitCalls = 0;
local qDG = { onTargetHit = null };
hookedTree["scripts/skills/special/double_grip"](qDG);
local wrappedDGHit = qDG.onTargetHit(function(_s, _t, _bp, _hp, _arm) { origDGHitCalls++; });
wrappedDGHit.call({}, { m = { IsWeaponSkill = false } }, null, 0, 20, 0);
assert(origDGHitCalls == 0); // Non-weapon skill MUST NOT trigger Mace double_grip daze
wrappedDGHit.call({}, { m = { IsWeaponSkill = true } }, null, 0, 20, 0);
assert(origDGHitCalls == 1);

// --- Part 4: Test Plan B move_engage -> follow_up: "wait" execution ---
local destTile = { ID = 55, Level = 0, SquareCoords = { X = 6, Y = 5 }, Properties = { Effect = null }, IsEmpty = true, IsOccupiedByActor = false, IsDiscovered = true, IsVisibleForPlayer = true, getZoneOfControlCountOtherThan = @(f) 1, hasNextTile = @(d) false };
local curTile = { ID = 54, Level = 0, SquareCoords = { X = 5, Y = 5 }, Properties = { Effect = null }, getDistanceTo = @(t) 1, getZoneOfControlCountOtherThan = @(f) 0, hasNextTile = @(d) d == 0, getNextTile = @(d) destTile };
local atT = curTile;
local navW = {
    findPath = @(a, b, c, d) true,
    getCostForPath = @(a, s, ap, fat) { IsComplete = true, End = destTile, Tiles = 1 },
    travel = function(actor, ap, fat) { atT = destTile; actor.ap = 7; return false; }
};
local skW = { hasSkill = @(k) false, getSkillByID = @(k) null, getAllSkillsOfType = @(k) [] };
local itemsW = { getItemAtSlot = @(k) null, getAllItemsAtSlot = @(k) [] };
local propW = { IsStunned = false, IsRooted = false, IsImmuneToFire = false, FatigueEffectMult = 1.0 };
local waitCalls = 0;
local actorW = {
    m = {}, ap = 9, waitSpent = false,
    getSkills = @() skW, getItems = @() itemsW, getFaction = @() 1,
    isAlive = @() true, isDying = @() false, isPlacedOnMap = @() true, getID = @() 300,
    getMoraleState = @() 3, getTile = @() atT, getFatigue = @() 0, getFatigueMax = @() 100,
    getHitpointsPct = @() 1.0,
    isWaitActionSpent = function() { return this.waitSpent; },
    getActionPointsMax = @() 9,
    getActionPoints = function() { return this.ap; },
    getAlliedFactions = @() [],
    getCurrentProperties = @() propW,
    isArmedWithRangedWeapon = @() false,
    isHiddenToPlayer = @() true
};
::Tactical <- {
    State = { isAutoRetreat = @() false },
    TurnSequenceBar = {
        canEntityWait = @(e) !e.isWaitActionSpent(),
        entityWaitTurn = function(e) { waitCalls++; e.waitSpent = true; }
    },
    getNavigator = @() navW,
    getEntityByID = @(id) null,
    isValidTileSquare = @(x, y) x == 6 && y == 5,
    getTileSquare = @(x, y) destTile,
    getMapSize = @() { X = 20, Y = 20 }
};
dofile("rules/perks/mod_bg_unique_perks/autopilot/micro_rollout.nut");
dofile("rules/perks/scripts/ai/bgp_autopilot_frontline.nut");
local F = ::BGP.Autopilot.Frontline;
F.Rollout.ServerOnline = true;
local stW = { PlanBAtomicCmd = null, PlanBAtomicDone = {}, PlanBMacroRounds = {}, PlanBFollowUp = null };
F.battleState <- @() stW;
local foeW = clone actorW;
foeW.getID = @() 400;
foeW.getTile = @() { ID = 56, Level = 0, SquareCoords = { X = 7, Y = 5 }, IsVisibleForPlayer = true };
foeW.isAlliedWith <- @(x) false;
F.assessBattle <- @(a, b) { Enemies = [foeW], Brothers = [actorW], HoldingHighGroundDef = false, SquadMinLvl = 0 };
F.planBStateSig = @(a) "sig_w";
F.navSettings <- @(a, n) {};
F.applyRoleAndBagParity <- function(a, b, c) {};
F.shouldActorHold <- @(a, b) { Info = { Enemies = [foeW], Brothers = [actorW] } };
F.canMeaningfullyWait <- @(a) true;
F.evaluateTacticalWait <- function(...) { return null; };
F.Perf <- { PlanBAtomicOverrides = 0, PlanBAtomicFallbacks = 0, PlanBFollowUpDrops = 0 };
F.recordPlanBExecAudit = function(...) {};
local parkedW = 0;
F.markPlanBParkedTile <- function(a, t) { parkedW++; };

local fuWaitCmd = { Kind = "wait", SkillID = "", TargetExtID = -1, DestX = 6, DestY = 5, Round = 2, ActorID = 300, FromFollowUp = true };
local step1Cmd = { Kind = "move_engage", SkillID = "", TargetExtID = -1, DestX = 6, DestY = 5, Round = 2, ActorID = 300, ParkAfterMove = false, FollowUp = fuWaitCmd };
stW.PlanBAtomicCmd = step1Cmd;
local frontW = ::bgp_autopilot_frontline;
frontW.getAgent <- @() { adjustCameraToTarget = @(t) null, declareAction = @() null };
assert(frontW._onEvaluateInner(actorW) == 5600);
frontW.m.IsFirstExecuted <- true;
assert(!frontW.onExecute(actorW));
assert(frontW.onExecute(actorW));
assert(parkedW == 0); // ParkAfterMove == false for move_engage -> wait!
assert(stW.PlanBFollowUp != null && stW.PlanBFollowUp.Cmd.Kind == "wait");
local vFu = F.validatePlanBFollowUpLive(actorW, stW.PlanBFollowUp, destTile);
assert(vFu.Ok);
stW.PlanBAtomicCmd = stW.PlanBFollowUp.Cmd;
stW.PlanBFollowUp = null;
assert(frontW._onEvaluateInner(actorW) == 5600);
frontW.m.IsFirstExecuted <- true;
assert(frontW.onExecute(actorW));
assert(waitCalls == 1 && actorW.waitSpent);
// Negative check: once waitSpent == true, validatePlanBFollowUpLive rejects wait
local vFu2 = F.validatePlanBFollowUpLive(actorW, { ActorID = 300, Round = 2, WaitSpent = 1, ExpectedX = 6, ExpectedY = 5, VisEnemySig = "", Cmd = fuWaitCmd }, destTile);
assert(!vFu2.Ok && vFu2.Reason == "fu_wait_spent");

print("PASS: Gen 90 Step 0.1 Squirrel checks\n");
