// From mod_src run: sq tools/ai_bench/test_plan_b_fatigue.nut
// Load the complete client in a standalone Squirrel VM with two visible actors.
::MSU <- { isNull = @(x) x == null };
::Hooks <- { hasMod = @(id) false };
::BGP <- { Autopilot = { Frontline = {} }, HooksMod = { hook = @(path, fn) null }, hasShield = @(a) false };
::Time <- { getRound = @() 2 };
::Math <- {
    min = @(a,b) a < b ? a : b, max = @(a,b) a > b ? a : b,
    abs = @(n) n < 0 ? -n : n, round = @(n) floor(n + 0.5)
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
    local tile = { SquareCoords = { X = id - 1, Y = 0 }, Level = 0, IsVisibleForPlayer = true,
        IsOccupiedByActor = true, IsDiscovered = false, hasLineOfSightTo = @(t,v) true,
        getDistanceTo = @(t) ::Math.abs(id - 1 - t.SquareCoords.X) };
    local props = {
        FatigueEffectMult = 1.0, IsRooted = false, IsImmuneToRoot = false, IsImmuneToDisarm = false,
        IsImmuneToStun = false, IsImmuneToKnockBackAndGrab = false, IsImmuneToDaze = false,
        IsImmuneToBleeding = false, IsStunned = false, getVision = @() 7,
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

foreach (undead in [true, false])
{
    actor.getFlags().undead = undead;
    foreach (uses in [true, false])
    {
        actor.getCurrentProperties().FatigueEffectMult = uses ? 1.0 : 0.0;
        foreach (room in [0, 14, 15, 19, 20])
        {
            actor.fat = 100 - room;
            local payload = F.serializePublicLiveJsonStr(actor, null, false, 1);
            local first = payload.slice(payload.find("\"actors\":["), payload.find("},{\"id\":2"));
            assert(first.find("\"usesFat\":" + (uses ? "true" : "false")) != null);
            assert(first.find("\"mvC\":[2,4,3,6,4,14]") != null);
            local legal = payload.slice(payload.find("\"liveLegal\":["));
            foreach (sid, cost in { throw_net = 15, disarm = 20, fire_bomb = 20 })
                assert((legal.find("\"skill_id\":\"bag:" + sid + "\"") != null) == (!uses || room >= cost));
        }
    }
}
print("PASS: 20 client payloads, 60 bag action checks\n");
