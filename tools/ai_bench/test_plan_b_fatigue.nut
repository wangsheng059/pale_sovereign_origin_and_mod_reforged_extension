// From mod_src run: sq tools/ai_bench/test_plan_b_fatigue.nut
// Load the complete client in a standalone Squirrel VM with two visible actors.
::MSU <- { isNull = @(x) x == null };
::Hooks <- { hasMod = @(id) false, QueueBucket = { VeryLate = 4 } };
local actorHook = null;
::BGP <- {
    Autopilot = { Frontline = {} },
    HooksMod = { hook = function(path, fn) { if(path=="scripts/entity/tactical/actor") actorHook=fn; }, queue = @(deps, fn, bucket = 0) null },
    hasShield = @(a) false
};
::Time <- { getRound = @() 2 };
::Math <- {
    min = @(a,b) a < b ? a : b, max = @(a,b) a > b ? a : b,
    abs = @(n) n < 0 ? -n : n, round = @(n) floor(n + 0.5),
    ceil = @(n) ::ceil(n)
};
::Const <- {
    Faction = { Player = 1 }, ItemSlot = { Mainhand = 1, Offhand = 2, Bag = 3 },
    BodyPart = { Body = 1, Head = 2 }, SkillType = { Active = 1 },
    Items = { ItemType = { TwoHanded = 1 } }
};
dofile("rules/perks/mod_bg_unique_perks/autopilot/micro_rollout.nut");
local F = ::BGP.Autopilot.Frontline;
F.FeatureSwitches <- { G82LivingTactics = false };
F.battleState <- @() { PlanBSquadRound = 0, PlanBSquadFocusID = -1, PlanBSquadLineAnchor = 0, PlanBRegimeIdx = 0 };
F.isCasterRole <- @(a) false;
F.primaryRolloutSkill <- @(a) null;
F.PlanB.Audit4Table = true;

local skills = { hasSkill = @(sid) false, getSkillByID = @(sid) null, getAllSkillsOfType = @(t) [] };
local items = {
    getItemAtSlot = @(slot) null, getActionCost = @(items) 4, isActionAffordable = @(items) true,
    getAllItemsAtSlot = @(slot) [
        { getID = @() "tool.throwing_net" }, { getID = @() "weapon.whip" }, { getID = @() "tool.fire_bomb" }
    ]
};
function makeActor(id, allied) {
    local tile = { ID = id, SquareCoords = { X = id - 1, Y = 0 }, Level = 0, IsVisibleForPlayer = true,
        IsOccupiedByActor = true, IsDiscovered = false, hasLineOfSightTo = @(t,v) true,
        getDistanceTo = @(t) ::Math.abs(id - 1 - t.SquareCoords.X) };
    local props = {
        FatigueEffectMult = 1.0, IsRooted = false, IsImmuneToRoot = false, IsImmuneToDisarm = false,
        IsImmuneToStun = false, IsImmuneToKnockBackAndGrab = false, IsImmuneToDaze = false,
        IsImmuneToBleeding = false, IsStunned = false,
        IsSpecializedInThrowing = false, IsSpecializedInCleavers = false,
        getVision = @() 7,
        getMeleeSkill = @() 80, getRangedSkill = @() 40, getMeleeDefense = @() 10, getRangedDefense = @() 5
    };
    local flags = { undead = allied, function has(key) { return key == "undead" && this.undead; } };
    return {
        ClassName = "unit", getID = @() id, getSkills = @() skills, getItems = @() items,
        getFlags = @() flags, getCurrentProperties = @() props, getTile = @() tile,
        isAlive = @() true, isDying = @() false, isPlacedOnMap = @() true, isHiddenToPlayer = @() false,
        isAlliedWith = @(other) allied, isDisarmed = @() false, isArmedWithRangedWeapon = @() false,
        isWaitActionSpent = @() false, isTurnStarted = @() true, isTurnDone = @() false,
        getMainhandItem = @() allied ? null : { isItemType = @(t) false },
        getHitpoints = @() 90, getHitpointsMax = @() 90, getArmor = @(part) 0, getArmorMax = @(part) 0,
        getActionPoints = @() 9, getActionPointsMax = @() 9, getInitiative = @() 100, getMoraleState = @() 3,
        getActionPointCosts = @() [0,0,2,0,3,0,4], getFatigueCosts = @() [0,0,4,0,6,0,14],
        fat = 0, function getFatigue() { return this.fat; }, getFatigueMax = @() 100
    };
}
local actor = makeActor(1, true), target = makeActor(2, false);
::Tactical <- {
    Entities = { getAllInstances = @() [[actor], [target]] }, getMapSize = @() { X = 2, Y = 1 },
    getTileSquare = @(x,y) x == 0 ? actor.getTile() : target.getTile(), TurnSequenceBar = null
};

local profiles = [
    {
        specThr = false, specClv = false,
        costs = { throw_net = 25, disarm = 30, fire_bomb = 20 }
    },
    {
        specThr = true, specClv = true,
        costs = { throw_net = 19, disarm = 23, fire_bomb = 20 }
    }
];
local rooms = [0, 14, 15, 18, 19, 20, 22, 23, 24, 25, 29, 30];
local nPayloads = 0;
local nChecks = 0;

foreach (prof in profiles)
{
    local cpA = actor.getCurrentProperties();
    cpA.IsSpecializedInThrowing = prof.specThr;
    cpA.IsSpecializedInCleavers = prof.specClv;
    foreach (undead in [true, false])
    {
        actor.getFlags().undead = undead;
        foreach (uses in [true, false])
        {
            cpA.FatigueEffectMult = uses ? 1.0 : 0.0;
            foreach (room in rooms)
            {
                actor.fat = 100 - room;
                local payload = F.serializePublicLiveJsonStr(actor, null, false, 1);
                local first = payload.slice(payload.find("\"actors\":["), payload.find("},{\"id\":2"));
                assert(first.find("\"usesFat\":" + (uses ? "true" : "false")) != null);
                assert(first.find("\"mvC\":[2,4,3,6,4,14]") != null);
                assert(first.find("\"bagNetC\":[4,5," + (uses ? prof.costs.throw_net : 0) + "]") != null);
                assert(first.find("\"bagDisC\":[4,5," + (uses ? prof.costs.disarm : 0) + "]") != null);
                local legal = payload.slice(payload.find("\"liveLegal\":["));
                foreach (sid, cost in prof.costs)
                {
                    assert((legal.find("\"skill_id\":\"bag:" + sid + "\"") != null) == (!uses || room >= cost));
                    ++nChecks;
                }
                ++nPayloads;
            }
        }
    }
}
// Reforged: an empty offhand can add a second, independent cleaver discount.
::Hooks.hasMod = @(id) id == "mod_reforged";
::Const.Items.WeaponType <- { Cleaver=1, Axe=2, Dagger=3, Flail=4, Hammer=5, Mace=6, Spear=7, Sword=8 };
local whip = {
    getID = @() "weapon.battle_whip",
    getBlockedSlotType = @() 0,
    isDoubleGrippable = @() true,
    isWeaponType = @(t) t == ::Const.Items.WeaponType.Cleaver
};
local hasGrip = true, off = null;
skills.hasSkill = @(id) hasGrip && id == "special.double_grip";
items.getAllItemsAtSlot = @(slot) [whip];
items.getItemAtSlot = @(slot) slot == ::Const.ItemSlot.Offhand ? off : null;
local propW = actor.getCurrentProperties();
propW.FatigueEffectMult = 1.0;
foreach (example in [[false,true,null,23], [true,true,null,17], [false,true,{},30],
                     [true,true,{},23], [false,false,null,30]])
{
    propW.IsSpecializedInCleavers = example[0];
    hasGrip = example[1];
    off = example[2];
    local expected = example[3];
    foreach (room in [expected-1, expected])
    {
        actor.fat = 100-room;
        local data = F.serializePublicLiveJsonStr(actor, null, false, 1);
        local srcRow = data.slice(data.find("\"actors\":["), data.find("},{\"id\":2"));
        assert(srcRow.find("\"bagDisC\":[4,5," + expected + "]") != null);
        assert((data.slice(data.find("\"liveLegal\":[")).find("\"skill_id\":\"bag:disarm\"") != null) == (room == expected));
    }
}

// New clients must send authoritative targets outside four-table diagnostics too.
F.PlanB.Audit4Table = false;
actor.fat = 0;
::Const.Tactical <- {TerrainType={Swamp=6,ShallowWater=8,DeepWater=9}};
local at = actor.getTile();
at.IsDiscovered = true;
at.IsBadTerrain <- false;
at.IsHidingEntity <- false;
at.IsEmpty <- false;
at.Type <- 1;
at.IsCorpseSpawned <- false;
actor.getActionPointCosts = @() [0,2,2,0,3,0,4];
actor.getFatigueCosts = @() [0,6,4,0,6,0,14];
::Math.maxf <- @(a,b)a>b?a:b;
local va = {m={NumTilesMoved=2,BonusEveryXTiles=2},isSkillValid=@(s)true};
skills.getSkillByID = @(id) id=="perk.rf_vigorous_assault"?va:
    id=="actives.pale_rending_pounce"?{m={UsedRound=2}}:
    id=="actives.rf_en_garde_toggle"?{m={__AdjustRebuke=true,IsOn=true},isEnabled=@()true}:null;
local payload = F.serializePublicLiveJsonStr(actor,null,false,1);
assert(payload.find("\"mvTypes\":[0,0,1,\"B-\"]")!=null);
assert(payload.find("\"mvByType\":[0,0,2,6,2,4")!=null);
assert(payload.find("\"bagDisTargets\":[2]")!=null);
assert(payload.find("\"pounceSpent\":true")!=null && payload.find("\"egReb\":true")!=null);
assert(payload.find("\"vaTiles\":2")!=null);
at.hasLineOfSightTo = @(t,v)false;
assert(F.serializePublicLiveJsonStr(actor,null,false,1).find("\"bagDisTargets\":[]")!=null);

dofile("rules/perks/mod_bg_unique_perks/autopilot/battle_assessment.nut");
local thrust = {m={FatigueCost=15,FatigueCostMult=0.75}, getFatigueCost=@()12,getActionPointCost=@()5};
propW.FatigueOnSkillUse <- 0;
va.m.NumTilesMoved=0;
local cost = {Tiles=2,End=null,ActionPointsRequired=4,FatigueRequired=8};
local after = F.previewSkillCostsAfterMove(actor,thrust,cost);
assert(after.AP==4 && after.Fat==11);
propW.FatigueOnSkillUse=2;
assert(F.previewSkillCostsAfterMove(actor,thrust,cost).Fat==13);
// The navigation trace must observe each step exactly once and leave the return value intact.
F.PlanB.Audit4Table=true;
local cmd={ActorID=1,Round=2,ReqID=10,Kind="step_and_attack"};
local quote={Tiles=4,End=at,ActionPointsRequired=8,FatigueRequired=16};
F.traceNavCost(actor,cmd,quote,thrust,{AP=2,Fat=8});
F.traceNavCost(actor,cmd,quote);
local logged=null, steps=0;
local obj={getID=@()1, onMovementStep=null, onDamageReceived=null,
    getActionPoints=@()9-steps*2, getFatigue=@()steps*6};
actorHook(obj);
obj.onMovementStep=obj.onMovementStep(function(tile,dl){steps++;return true;});
F.activeNavAudit=cmd;
assert(obj.onMovementStep(at,1));
F.activeNavAudit=null;
assert(obj.onMovementStep(at,-1) && steps==2);
::TimeUnit <- {Real=0};
::Time.scheduleEvent <- function(unit,delay,cb,data){logged=data;};
F.recordPlanBExecAudit({},"rejected",cmd,"",-1,-1,-1,"step_post_ap");
assert(logged.find("\"path\":[[0,0,0,1,1,9,7,0,6,1]]")!=null && logged.find("\"climbs\":1")!=null);
assert(logged.find("\"preview_ap\":8")!=null && logged.find("\"travel_tiles\":4")!=null);
assert(logged.find("\"after_fat\":8")!=null && logged.find("\"skill_fat\":12")!=null);
assert(nPayloads == 96 && nChecks == 288);
print("PASS: 96 client payloads, 288 bag action checks\n");
