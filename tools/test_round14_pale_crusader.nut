// Standalone Squirrel unit test for Round 14 (#148-#163) wire serializers, gates, and atomic exec.
// Loads the real autopilot serializers/evaluators and the real read-only integration/pale_sovereign scripts
// against isolated mocks to verify exact JSON field emissions and ground-truth skill rules.
// Run with sq.exe from mod_src or mod_src/tools.

local sqRoot = "";
try {
    local f = ::file("rules/perks/mod_bg_unique_perks/autopilot/planb_actor_serializer.nut", "r");
    f.close();
} catch (e) {
    sqRoot = "../";
}

local fails = [];
local passes = 0;
function check(cond, msg) {
    if (cond) {
        ++passes;
    } else {
        fails.push(msg);
        ::print("FAIL: " + msg + "\n");
    }
}

function assertHas(str, needle, label) {
    check(str.find(needle) != null, label + " (expected " + needle + " in " + str + ")");
}

function assertNotHas(str, needle, label) {
    check(str.find(needle) == null, label + " (unexpected " + needle + " in " + str + ")");
}

// --- Minimal Battle Brothers environment mocks ---
local mockRound = 3;
local mockEntities = [];
local mockPlayerRoster = [];
local mockChief = null;
local mockMainPet = null;
local mockTiles = {};

function makeTileKey(x, y) { return x + ":" + y; }
function hexDist(x1, y1, x2, y2) {
    local dq = x1 - x2;
    local dr = (y1 - (x1 >> 1)) - (y2 - (x2 >> 1));
    local ds = -dq - dr;
    local a = dq < 0 ? -dq : dq;
    local b = dr < 0 ? -dr : dr;
    local c = ds < 0 ? -ds : ds;
    local m = a > b ? a : b;
    return m > c ? m : c;
}

class MockTile {
    ID = 0;
    SquareCoords = null;
    Level = 0;
    Type = 0;
    IsBadTerrain = false;
    IsDiscovered = true;
    IsVisibleForPlayer = true;
    IsOccupiedByActor = false;
    IsCorpseSpawned = false;
    IsEmpty = true;
    IsHidingEntity = false;
    Properties = null;
    Entity = null;
    Items = null;
    constructor(x, y, id) {
        this.ID = id;
        this.SquareCoords = { X = x, Y = y };
        local store = {};
        this.Properties = {
            Effect = null,
            has = @(k) (k in store),
            get = @(k) (k in store ? store[k] : null),
            set = @(k, v) (store[k] <- v)
        };
    }
    function getEntity() { return this.Entity; }
    function getDistanceTo(other) {
        if (other == null) return 99;
        return hexDist(this.SquareCoords.X, this.SquareCoords.Y, other.SquareCoords.X, other.SquareCoords.Y);
    }
    function hasNextTile(d) { return this.getNextTile(d) != null; }
    function getNextTile(d) {
        local x = this.SquareCoords.X;
        local y = this.SquareCoords.Y;
        local even = (x % 2 == 0);
        local offs = even
            ? [[0, -1], [1, -1], [1, 0], [0, 1], [-1, 0], [-1, -1]]
            : [[0, -1], [1, 0], [1, 1], [0, 1], [-1, 1], [-1, 0]];
        local nx = x + offs[d][0];
        local ny = y + offs[d][1];
        local k = makeTileKey(nx, ny);
        return (k in mockTiles) ? mockTiles[k] : null;
    }
    function hasLineOfSightTo(other, vis) { return true; }
    function spawnDetail(...) { return { Scale = 1.0 }; }
    function getZoneOfControlCountOtherThan(factions) { return 0; }
}

for (local gx = 0; gx < 10; ++gx) {
    for (local gy = 0; gy < 10; ++gy) {
        mockTiles[makeTileKey(gx, gy)] <- MockTile(gx, gy, gx * 100 + gy);
    }
}

class MockFlags {
    Data = null;
    constructor() { this.Data = {}; }
    function has(k) { return (k in this.Data); }
    function get(k) { return (k in this.Data) ? this.Data[k] : null; }
    function getAsInt(k) { return (k in this.Data) ? this.Data[k].tointeger() : 0; }
    function set(k, v) { this.Data[k] <- v; }
}

class MockProps {
    Hitpoints = 100;
    Stamina = 100;
    Bravery = 50;
    Initiative = 100;
    MeleeSkill = 70;
    RangedSkill = 60;
    MeleeDefense = 15;
    RangedDefense = 10;
    Vision = 7;
    Reach = 2;
    ActionPoints = 9;
    FatigueRecoveryRate = 15;
    FatigueEffectMult = 1.0;
    FatigueOnSkillUse = 0;
    DamageRegularMin = 20;
    DamageRegularMax = 30;
    DamageRegularMult = 1.0;
    DamageTotalMult = 1.0;
    DamageArmorMult = 1.0;
    DamageDirectAdd = 0.0;
    DamageDirectMult = 0.3;
    DamageReceivedTotalMult = 1.0;
    DamageReceivedRangedMult = 1.0;
    DamageReceivedMeleeMult = 1.0;
    DamageReceivedRegularMult = 1.0;
    DamageReceivedArmorMult = 1.0;
    DamageReceivedDirectMult = 1.0;
    DamageReceivedFireMult = 1.0;
    MeleeDamageMult = 1.0;
    RangedDamageMult = 1.0;
    DamageDirectMeleeAdd = 0.0;
    DamageDirectRangedAdd = 0.0;
    DamageAgainstMult = [1.0, 1.5];
    OffensiveReachIgnore = 0;
    DefensiveReachIgnore = 0;
    SurroundedBonus = 5.0;
    SurroundedBonusMult = 1.0;
    SurroundedDefense = 0.0;
    HitChance = [75, 25];
    IsImmuneToCriticals = false;
    IsImmuneToStun = false;
    IsImmuneToKnockBackAndGrab = false;
    IsImmuneToRoot = false;
    IsImmuneToDisarm = false;
    IsImmuneToDaze = false;
    IsImmuneToBleeding = false;
    IsImmuneToPoison = false;
    IsImmuneToHeadshots = false;
    IsImmuneToFire = false;
    IsImmuneToZoneOfControl = false;
    IsImmuneToSurrounding = false;
    IsAffectedByInjuries = true;
    IsAffectedByNight = false;
    IsResistantToPhysicalStatuses = false;
    IsRooted = false;
    IsStunned = false;
    NegativeStatusEffectDuration = 0;
    SkillCostAdjustments = [];
    MV_ForbiddenMoraleStates = [];
    function getMeleeSkill() { return this.MeleeSkill; }
    function getRangedSkill() { return this.RangedSkill; }
    function getMeleeDefense() { return this.MeleeDefense; }
    function getRangedDefense() { return this.RangedDefense; }
    function getBravery() { return this.Bravery; }
    function getVision() { return this.Vision; }
    function getReach() { return this.Reach; }
    function getFatigueRecoveryRate() { return this.FatigueRecoveryRate; }
    function getHitchance(part) { return this.HitChance[part]; }
}

class MockSkillContainer {
    m = null;
    Actor = null;
    constructor(actor) {
        this.Actor = actor;
        this.m = { Skills = [] };
    }
    function getActor() { return this.Actor; }
    function add(sk) {
        sk.setContainer(this);
        this.m.Skills.push(sk);
    }
    function hasSkill(id) { return this.getSkillByID(id) != null; }
    function getSkillByID(id) {
        foreach (s in this.m.Skills) {
            if (s != null && !s.isGarbage() && s.getID() == id) return s;
        }
        return null;
    }
    function removeByID(id) {
        for (local i = this.m.Skills.len() - 1; i >= 0; --i) {
            if (this.m.Skills[i] != null && this.m.Skills[i].getID() == id) {
                this.m.Skills.remove(i);
                return;
            }
        }
    }
    function removeByType(t) {
        for (local i = this.m.Skills.len() - 1; i >= 0; --i) {
            if (this.m.Skills[i] != null && (this.m.Skills[i].m.Type & t) != 0)
                this.m.Skills.remove(i);
        }
    }
    function getAllSkillsOfType(t) {
        local out = [];
        foreach (s in this.m.Skills) {
            if (s != null && !s.isGarbage() && (s.m.Type & t) != 0) out.push(s);
        }
        return out;
    }
    function collectGarbage() {}
    function update() {}
    function isBusy() { return false; }
}

class MockItems {
    Slots = null;
    constructor() { this.Slots = {}; }
    function getItemAtSlot(slot) { return (slot in this.Slots) ? this.Slots[slot] : null; }
    function setItemAtSlot(slot, item) { this.Slots[slot] <- item; }
    function getAllItemsAtSlot(slot) { return []; }
    function getActionCost(list) { return 0; }
    function isActionAffordable(list) { return true; }
}

class MockItem {
    m = null;
    constructor(id, types = 0, desecrated = false) {
        this.m = {
            ID = id,
            ItemType = types,
            IsPaleDesecrated = desecrated,
            RegularDamage = 30,
            RegularDamageMax = 45,
            ArmorDamageMult = 1.0,
            DirectDamageMult = 0.3,
            DirectDamageAdd = 0.0,
            ChanceToHitHead = 0,
            RangeMax = 1,
            Reach = 0
        };
    }
    function getID() { return this.m.ID; }
    function isItemType(t) { return (this.m.ItemType & t) != 0; }
    function isWeaponType(t) { return false; }
    function getRangeMax() { return this.m.RangeMax; }
    function getReach() { return this.m.Reach; }
    function getAmmoMax() { return 0; }
    function getUpgrade() { return null; }
    function getShieldDamage() { return 0; }
    function getStaminaModifier() { return 0; }
    function isLoaded() { return true; }
    function getRegularDamage() { return this.m.RegularDamage; }
    function getRegularDamageMax() { return this.m.RegularDamageMax; }
    function getArmorDamageMult() { return this.m.ArmorDamageMult; }
}

class MockActor {
    ID = 0;
    Faction = 1;
    ClassName = "human";
    ClassNameHash = 1;
    Tile = null;
    HP = 100;
    HPMax = 100;
    Fat = 40;
    FatMax = 100;
    AP = 9;
    APMax = 9;
    Morale = 3;
    Skills = null;
    Flags = null;
    Items = null;
    Props = null;
    Bg = null;
    TurnStarted = false;
    TurnDone = false;
    WaitSpent = false;
    m = null;
    constructor(id, faction, tile) {
        this.ID = id;
        this.Faction = faction;
        this.Tile = tile;
        if (tile != null) {
            tile.Entity = this;
            tile.IsOccupiedByActor = true;
            tile.IsEmpty = false;
        }
        this.Skills = MockSkillContainer(this);
        this.Flags = MockFlags();
        this.Items = MockItems();
        this.Props = MockProps();
        this.m = { TilesMoved = 0, ExcludedInjuries = [] };
    }
    function getID() { return this.ID; }
    function getFaction() { return this.Faction; }
    function getType() { return -1; }
    function getTile() { return this.Tile; }
    function isAlive() { return this.HP > 0; }
    function isDying() { return false; }
    function isPlacedOnMap() { return this.Tile != null; }
    function isHiddenToPlayer() { return false; }
    function isAlliedWith(other) {
        local of = (typeof other == "integer") ? other : other.getFaction();
        local a0 = (this.Faction == ::Const.Faction.Player || this.Faction == ::Const.Faction.PlayerAnimals);
        local b0 = (of == ::Const.Faction.Player || of == ::Const.Faction.PlayerAnimals);
        return a0 == b0;
    }
    function getAlliedFactions() {
        if (this.Faction == ::Const.Faction.Player || this.Faction == ::Const.Faction.PlayerAnimals)
            return [::Const.Faction.Player, ::Const.Faction.PlayerAnimals];
        return [this.Faction];
    }
    function getSkills() { return this.Skills; }
    function getFlags() { return this.Flags; }
    function getItems() { return this.Items; }
    function getBackground() { return this.Bg; }
    function getMainhandItem() { return this.Items.getItemAtSlot(::Const.ItemSlot.Mainhand); }
    function getOffhandItem() { return this.Items.getItemAtSlot(::Const.ItemSlot.Offhand); }
    function getCurrentProperties() { return this.Props; }
    function getBaseProperties() { return this.Props; }
    function getHitpoints() { return this.HP; }
    function setHitpoints(v) { this.HP = v; }
    function getHitpointsMax() { return this.HPMax; }
    function getHitpointsPct() { return this.HP.tofloat() / ::Math.maxf(1.0, this.HPMax.tofloat()); }
    function getArmor(p) { return 0; }
    function getArmorMax(p) { return 0; }
    function getFatigue() { return this.Fat; }
    function setFatigue(v) { this.Fat = v; }
    function getFatigueMax() { return this.FatMax; }
    function getActionPoints() { return this.AP; }
    function getActionPointsMax() { return this.APMax; }
    function getInitiative() { return 100; }
    function getMoraleState() { return this.Morale; }
    function checkMorale(dir, diff) { this.Morale = ::Math.min(4, this.Morale + dir); }
    function isArmedWithRangedWeapon() { return false; }
    function isDisarmed() { return false; }
    function isWaitActionSpent() { return this.WaitSpent; }
    function isTurnStarted() { return this.TurnStarted; }
    function isTurnDone() { return this.TurnDone; }
    function isPlayerControlled() { return this.Faction == ::Const.Faction.Player; }
    function getXPValue() { return 200; }
    function getLevel() { return 7; }
    function getActionPointCosts() { return [0, 2, 2, 2, 3, 2, 2]; }
    function getFatigueCosts() { return [0, 4, 4, 4, 6, 4, 4]; }
    function getLevelFatigueCost() { return 4; }
    function getSprite(name) { return { Visible = true }; }
    function setDirty(v) {}
    function getName() { return "Actor" + this.ID; }
    function onDamageReceived(attacker, skill, hit) {
        this.HP = ::Math.max(0, this.HP - hit.DamageRegular);
    }
}

::MSU <- {
    isNull = @(x) x == null,
    isEqual = @(a, b) a == b,
    Text = { colorPositive = @(s) s, colorNegative = @(s) s }
};
::Math <- {
    abs = @(n) n < 0 ? -n : n,
    min = @(a, b) a < b ? a : b,
    max = @(a, b) a > b ? a : b,
    maxf = @(a, b) a > b ? a : b,
    minf = @(a, b) a < b ? a : b,
    floor = floor,
    ceil = @(n) ::ceil(n),
    round = @(n) floor(n + 0.5),
    rand = @(a, b) a
};
::Time <- { getRound = @() mockRound, getRealTimeF = @() 0.0, getExactTime = @() 0.0 };
::IO <- { scriptFilenameByHash = @(h) "scripts/entity/tactical/humans/soldier" };
::UI <- { getColorizedEntityName = @(a) a.getName() };
::Const <- {
    EntityType = { Necromancer = 1 },
    Faction = { Player = 1, PlayerAnimals = 3, PaleCrusaders = 10, NobleHouse = 5 },
    FactionType = { NobleHouse = 1, OrientalCityState = 2, COUNT = 10 },
    FactionColor = [],
    FactionBase = [],
    FactionAlliance = [],
    FactionTrait = { Actions = [] },
    Music = { BattleTracks = [], NobleTracks = [] },
    ItemSlot = { Mainhand = 1, Offhand = 2, Bag = 3, Ammo = 4, Head = 5, Body = 6, Accessory = 8 },
    Items = {
        ItemType = { MeleeWeapon = 1, Weapon = 2, TwoHanded = 4, Ammo = 8, Shield = 16, RangedWeapon = 32, Named = 64, Legendary = 128 },
        WeaponType = { Polearm = 1, Cleaver = 2, Mace = 4, Hammer = 8, Sword = 16, Spear = 32, Flail = 64, Firearm = 128, Dagger = 256, Axe = 512, Bow = 1024, Crossbow = 2048, Throwing = 4096 },
        AmmoType = { Arrows = 1, Bolts = 2, Powder = 3 }
    },
    SkillType = { Active = 1, StatusEffect = 2, Trait = 4, DamageOverTime = 8 },
    SkillOrder = { Background = 1, Item = 10, NonTargeted = 20, UtilityTargeted = 30, OffensiveTargeted = 40, VeryLast = 100 },
    BodyPart = { Body = 0, Head = 1 },
    Damage = { DamageType = { Blunt = 1 } },
    Injury = { BurningBody = [], BluntBody = [], BluntHead = [], CuttingBody = [], CuttingHead = [] },
    MoraleState = { Fleeing = 0, Breaking = 1, Wavering = 2, Steady = 3, Confident = 4, Ignore = 5 },
    FatalityType = { None = 0 },
    Tactical = {
        TerrainType = { Swamp = 5, ShallowWater = 6, DeepWater = 7 },
        HitInfo = { DamageRegular = 0, DamageArmor = 0, DamageDirect = 0.0, DamageFatigue = 0, BodyPart = 0, BodyDamageMult = 1.0, Injuries = null, InjuryThresholdMult = 1.0, FatalityChanceMult = 1.0, Tile = null },
        AttackEffectChop = 1
    },
    UI = { Color = { PositiveValue = "#0f0", NegativeValue = "#f00" }, getColorizedEntityName = @(a) a.getName() },
    DefaultMovementAPCost = [2, 2, 2, 2, 3, 2, 2]
};

// Base skill stub matching BB `scripts/skills/skill`.
local skillBase = {
    m = {
        ID = "", Name = "", Description = "", Icon = "", IconDisabled = "", IconMini = "", Overlay = "",
        Type = 0, Order = 0, IsActive = false, IsTargeted = false, IsTargetingActor = true,
        IsAttack = false, IsWeaponSkill = false, IsRanged = false, IsVisibleTileNeeded = false,
        IsIgnoredAsAOO = false, IsSerialized = false, IsStacking = false, IsHidden = false,
        IsRemovedAfterBattle = false, IsUsingHitchance = false, IsDoingForwardMove = false,
        IsShowingProjectile = false, IsShieldRelevant = true,
        ActionPointCost = 0, FatigueCost = 0, FatigueCostMult = 1.0, MinRange = 0, MaxRange = 1,
        MaxLevelDifference = 4, DirectDamageMult = 0.0, KilledString = "", SoundOnUse = [],
        HitChanceBonus = 0, DamageType = { add = @(t) null }, Item = null, Container = null, Garbage = false
    },
    function setContainer(c) { this.m.Container = c; }
    function create() {}
    function getContainer() { return this.m.Container; }
    function getID() { return this.m.ID; }
    function getName() { return this.m.Name; }
    function isHidden() { return this.m.IsHidden; }
    function isGarbage() { return this.m.Garbage; }
    function isAttack() { return this.m.IsAttack; }
    function isAOE() { return false; }
    function isRanged() { return this.m.IsRanged; }
    function isTargeted() { return this.m.IsTargeted; }
    function isUsable() { return true; }
    function isAffordable() {
        local a = this.getContainer().getActor();
        return a.getActionPoints() >= this.getActionPointCost()
            && (a.getFlags().has("undead") || a.getFatigue() + this.getFatigueCost() <= a.getFatigueMax());
    }
    function getActionPointCost() { return this.m.ActionPointCost; }
    function getFatigueCost() { return this.m.FatigueCost; }
    function getMinRange() { return this.m.MinRange; }
    function getMaxRange() { return this.m.MaxRange; }
    function getBaseValue(k) { return (k in this.m) ? this.m[k] : 0; }
    function getItem() { return this.m.Item; }
    function removeSelf() { this.m.Garbage = true; this.getContainer().removeByID(this.m.ID); }
    function spawnIcon(...) {}
    function spawnAttackEffect(...) {}
    function addResources() {}
    function getTooltip() { return []; }
    function getDefaultTooltip() { return []; }
    function getDefaultUtilityTooltip() { return []; }
    function onCombatFinished() {}
    function onVerifyTarget(origin, target) {
        if (origin == null || target == null) return false;
        local d = origin.getDistanceTo(target);
        return d >= this.m.MinRange && d <= this.m.MaxRange;
    }
    function isUsableOn(target, origin = null) {
        if (!this.isUsable() || !this.isAffordable()) return false;
        if (origin == null) origin = this.getContainer().getActor().getTile();
        return this.onVerifyTarget(origin, target);
    }
    function use(target) {
        local a = this.getContainer().getActor();
        return this.onUse(a, target);
    }
    function attackEntity(user, target) { return true; }
};

function cloneDeep(obj) {
    local out = {};
    foreach (k, v in obj) {
        if (typeof v == "table") out[k] <- cloneDeep(v);
        else if (typeof v == "array") out[k] <- clone v;
        else out[k] <- v;
    }
    return out;
}

local scriptRegistry = {};
::inherit <- function(path, body) {
    local baseTbl = cloneDeep(skillBase);
    if (body != null) {
        foreach (k, v in body) {
            if (k == "m" && typeof v == "table") {
                foreach (mk, mv in v) baseTbl.m[mk] <- mv;
            } else {
                baseTbl[k] <- v;
            }
        }
    }
    // Keep `this.skill` pointing to base methods used by real scripts.
    baseTbl.skill <- skillBase;
    baseTbl.bandage_ally_skill <- skillBase;
    return baseTbl;
};

::new <- function(path) {
    if (!(path in scriptRegistry)) {
        local env = {};
        ::dofile(sqRoot + "integration/pale_sovereign/" + path + ".nut");
        // Newly loaded script registers itself as a key on root table (basename).
        local slash = null;
        for (local i = path.len() - 1; i >= 0; --i) {
            if (path.slice(i, i + 1) == "/") { slash = i; break; }
        }
        local baseName = slash != null ? path.slice(slash + 1) : path;
        scriptRegistry[path] <- ::getroottable()[baseName];
    }
    local proto = scriptRegistry[path];
    local inst = cloneDeep(proto);
    local sup = {};
    foreach (sk, sv in skillBase) {
        if (typeof sv == "function") sup[sk] <- sv.bindenv(inst);
    }
    inst.skill <- sup;
    inst.bandage_ally_skill <- sup;
    inst.character_trait <- sup;
    if ("create" in inst) inst.create();
    return inst;
};

::World <- {
    getPlayerRoster = @() { getAll = @() mockPlayerRoster }
};

::Tactical <- {
    isActive = @() true,
    State = { getStrategicProperties = @() null },
    TurnSequenceBar = { m = { CurrentEntities = [], AllEntities = [] }, canEntityWait = @(a) false },
    EventLog = { log = @(msg) null },
    getMapSize = @() { X = 10, Y = 10 },
    getTileSquare = @(x, y) (makeTileKey(x, y) in mockTiles) ? mockTiles[makeTileKey(x, y)] : null,
    isValidTileSquare = @(x, y) (makeTileKey(x, y) in mockTiles),
    Entities = {
        getAllInstancesAsArray = @() mockEntities,
        getAllInstances = @() [mockEntities],
        getInstancesOfFaction = @(f) mockEntities.filter(@(_, a) a.getFaction() == f),
        isAlliedWith = @(f1, f2) (f1 == f2)
    }
};

// Mock PaleSovereign ground-truth predicates.
::PaleSovereign <- {
    isHeadlessRider = @(a) false,
    Oath = { None = 0, Champion = 1, Scourge = 2 },
    Battle = {},
    isActive = @() true,
    oath = @() 2,
    chief = @() mockChief,
    isChief = @(a) (mockChief != null && a != null && a.getID() == mockChief.getID()),
    isUndead = @(a) (a != null && a.getFlags().has("PalePermanentUndead")),
    isSoulbound = @(a) (a != null && a.getFlags().has("PaleSoulbound")),
    isGhost = @(a) (a != null && a.getFlags().has("PaleGhost")),
    isRangedSkeleton = @(a) (a != null && a.getFlags().has("PaleRanged")),
    isChampionActor = @(a) (a != null && (mockMainPet == a || a.getFlags().has("PaleGuard"))),
    isPaleUndeadActor = @(a) (a != null && (a.getFlags().has("undead") || a.getFlags().has("PaleRaised") || a.getFlags().has("PalePermanentUndead") || ::PaleSovereign.isChampionActor(a))),
    isFriendlyUndead = @(a) (a != null && a.isAlliedWith(::Const.Faction.Player) && ::PaleSovereign.isPaleUndeadActor(a)),
    isUndeadTarget = @(a) (a != null && (a.getFlags().has("undead") || a.getFlags().has("PalePermanentUndead") || a.getFlags().has("PaleSoulbound") || a.getFlags().has("PaleRaised") || a.getFlags().has("PaleGhost") || a.getFlags().has("BGP_Guard") || ::PaleSovereign.isChampionActor(a))),
    isNecroHandler = function(a) {
        if (a == null || this.isUndead(a)) return false;
        local bg = a.getBackground();
        if (bg == null) return false;
        return ["background.graverobber", "background.anatomist", "background.bgp_necromancer", "background.pale_necromancer"].find(bg.getID()) != null;
    },
    isDesecratedItem = @(it) (it != null && it.m.IsPaleDesecrated == true),
    scourgeRefineKind = @(a) (a.getFlags().has("PaleRanged") ? "archer" : "skeleton"),
    leaderAura = @(a) (a.getFlags().has("PaleLeader") ? a.getFlags().getAsInt("PaleLeader") : 0),
    directDamage = function(u, sk, t, amt) { t.HP = ::Math.max(0, t.HP - ::Math.floor(amt)); },
    playCrusaderSkillFX = function(...) {},
    playActorArt = function(...) {},
    soulSpecies = @(scr) 0,
    soulClassOfScript = @(scr) null,
    soulClassOfCorpse = @(c) null
};

::Hooks <- {
    QueueBucket = { VeryLate = 1, Last = 2 },
    hasMod = @(id) false
};
::BGP <- {
    HooksMod = {
        hook = function(path, fn) {},
        queue = function(deps, fn, bucket = 0) {}
    },
    Autopilot = {
        Frontline = {
            FeatureSwitches = { G82LivingTactics = true },
            PlanB = { Audit4Table = false, WideBudget = false },
            State = { PlanBSquadRound = -1, PlanBSquadFocusID = -1, PlanBSquadLineAnchor = 0, PlanBRegimeIdx = 0 },
            Perf = { PlanBAtomicFallbacks = 0 },
            function battleState() { return this.State; },
            function primaryRolloutSkill(u) { return null; },
            function secondaryRolloutSkill(u) { return null; },
            function planBUsesFatigue(cp) { return true; },
            function isCasterRole(u) { return u.getFlags().has("PaleChief"); },
            function isRangedRole(u) { return false; },
            function isPlanBHvtCasterOrSniper(u) { return false; },
            function isPlanBHighThreat(u) { return false; },
            function isUnleashPetSkillID(id) { return false; },
            function hasValidUnleashTile(sk, t) { return false; },
            function getSwordmasterStance(sks) { return 0; },
            function probeAttackSkillMods(ask, asid, cp, ahb, baseAvg, baseTotM, baseArmM) {
                return { ahb = ahb, dmgPct = 100, armPct = 100, dirPct = 30, admg = 0 };
            },
            function getPlanBTurnPrevTiles(a) { return []; },
            function getRaiseTemplateStats(s) { return null; },
            function handlePlanBCommandRejected(...) {},
            function isMechTargeted(sk) { return sk.isTargeted(); }
        }
    },
    hasShield = @(u) false,
    Necro = {
        getWill = @(u) 20,
        spellDurationBonus = @(u) 1,
        getCorpse = @(t) (t != null && t.Properties.has("Corpse") ? t.Properties.get("Corpse") : null),
        getInfo = @(c) null,
        isGuardCorpse = @(c) ("BGP_Guard" in c),
        isUnconsciousCorpse = @(c) (("Unconscious" in c) && c.Unconscious),
        isPendingResurrection = @(c) false,
        isConsecratedCorpse = @(c) false,
        getRaisePlan = @(a, c) null,
        consumeCorpse = @(c) (c.BGP_Consumed <- true),
        removeCorpse = function(t) { t.IsCorpseSpawned = false; t.Properties.set("Corpse", null); }
    }
};
::Autopilot <- { conf = @(k) (k == "paleAutoCorpseShotLimit" ? 3 : true) };

// Load real autopilot modules under test (micro_rollout auto-loads planb_*.nut cleanly).
::dofile(sqRoot + "rules/perks/mod_bg_unique_perks/autopilot/micro_rollout.nut");
::dofile(sqRoot + "rules/perks/mod_bg_unique_perks/autopilot/frontline_planb_atomic_eval.nut");

local F = ::BGP.Autopilot.Frontline;

function serializeActor(u, vis, rootID) {
    local ctx = {
        u = u, ut = u.getTile(), tx = u.getTile().SquareCoords.X, ty = u.getTile().SquareCoords.Y,
        isAlly = u.isAlliedWith(::Const.Faction.Player), uSk = u.getSkills(), uFlags = u.getFlags(),
        cp = u.getCurrentProperties(), actor = u, agent = null, rootID = rootID,
        curRound = mockRound, mapW = 10, mapH = 10, visIds = {}, visActors = vis,
        cmbIsActive = false, offTrUnspent = false
    };
    foreach (va in vis) ctx.visIds[va.getID()] <- true;
    return F.serializeActorCoreJson(ctx) + F.serializeActorPerksR6Json(ctx) + F.serializeActorSkillsJson(ctx) + "}";
}

// ============================================================
// 1. #148: wkAOE always emitted as true AND false
// ============================================================
local chief = MockActor(1, ::Const.Faction.Player, mockTiles[makeTileKey(1, 1)]);
chief.Flags.set("PaleChief", true);
chief.Bg = { getID = @() "background.pale_necromancer" };
mockChief = chief;
local wkNorm = ::new("scripts/skills/actives/pale_weaken");
wkNorm.m.Scourge = false;
wkNorm.m.MaxRange = 5;
wkNorm.m.ActionPointCost = 5;
chief.Skills.add(wkNorm);
mockEntities = [chief];
local jWkF = serializeActor(chief, mockEntities, chief.ID);
assertHas(jWkF, "\"wkAOE\":false", "#148 normal pale_weaken emits wkAOE:false");
assertHas(jWkF, "\"isPaleChief\":true", "#151 emits isPaleChief:true");
assertHas(jWkF, "\"isNecHnd\":true", "#152 emits isNecHnd:true for living pale_necromancer");
assertHas(jWkF, "\"isCrusUd\":false", "#154 living Mentor emits isCrusUd:false");

wkNorm.m.Scourge = true;
wkNorm.m.MaxRange = 6;
wkNorm.m.ActionPointCost = 4;
local jWkT = serializeActor(chief, mockEntities, chief.ID);
assertHas(jWkT, "\"wkAOE\":true", "#148 scourge pale_weaken emits wkAOE:true");

// ============================================================
// 2. #149 Scourge Formation + #150 Jade Leader + #151 Jade Undying/Shell/Shackle
// ============================================================
local ldr = MockActor(2, ::Const.Faction.Player, mockTiles[makeTileKey(2, 1)]);
ldr.Flags.set("PalePermanentUndead", true);
ldr.Flags.set("PaleLeader", 2);
ldr.Flags.set("undead", true);
ldr.Skills.add(::new("scripts/skills/effects/pale_jade_leader_effect"));
local formM = ::new("scripts/skills/effects/pale_scourge_formation_effect");
ldr.Skills.add(formM);

local arch = MockActor(3, ::Const.Faction.Player, mockTiles[makeTileKey(4, 1)]);
arch.Flags.set("PalePermanentUndead", true);
arch.Flags.set("PaleRanged", true);
arch.Flags.set("undead", true);
arch.Skills.add(::new("scripts/skills/effects/pale_scourge_formation_effect"));
arch.Skills.add(::new("scripts/skills/effects/pale_jade_leader_aura_effect"));
arch.Skills.add(::new("scripts/skills/effects/pale_leader_echo_effect"));

local sbUnit = MockActor(4, ::Const.Faction.Player, mockTiles[makeTileKey(2, 2)]);
sbUnit.Flags.set("PalePermanentUndead", true);
sbUnit.Flags.set("PaleSoulbound", true);
sbUnit.Flags.set("undead", true);
local shEff = ::new("scripts/skills/effects/pale_jade_shell_effect");
shEff.m.Spent = true;
sbUnit.Skills.add(shEff);
local juEff = ::new("scripts/skills/effects/pale_jade_undying_effect");
juEff.m.Spent = false;
sbUnit.Skills.add(juEff);
local skEff = ::new("scripts/skills/effects/pale_shackle_effect");
skEff.m.Spent = false;
sbUnit.Skills.add(skEff);
local jgEff = ::new("scripts/skills/effects/pale_jade_guard_effect");
jgEff.m.Turns = 2;
sbUnit.Skills.add(jgEff);

// Generic non-Pale champion vs Pale exclusive champion
local genChamp = MockActor(5, ::Const.Faction.Player, mockTiles[makeTileKey(0, 0)]);
genChamp.Skills.add({ m = { ID = "racial.champion", Type = 4, IsHidden = false, Garbage = false }, getID = @() "racial.champion", isGarbage = @() false, isHidden = @() false, setContainer = @(c) null });

local paleChamp = MockActor(6, ::Const.Faction.Player, mockTiles[makeTileKey(0, 1)]);
paleChamp.Flags.set("PaleGuard", true);
paleChamp.Skills.add({ m = { ID = "effects.acid_splash", Type = 2, IsHidden = false, Garbage = false }, getID = @() "effects.acid_splash", isGarbage = @() false, isHidden = @() false, setContainer = @(c) null });

local enemyMark = MockActor(7, 10, mockTiles[makeTileKey(3, 1)]);
local shotE = ::new("scripts/skills/effects/pale_shot_mark_effect");
shotE.m.Turns = 2;
enemyMark.Skills.add(shotE);
enemyMark.Skills.add(::new("scripts/skills/effects/pale_doom_mark_effect"));

mockEntities = [chief, ldr, arch, sbUnit, genChamp, paleChamp, enemyMark];

local jLdr = serializeActor(ldr, mockEntities, ldr.ID);
assertHas(jLdr, "\"sfElig\":true", "#149 melee eligible");
assertHas(jLdr, "\"sfArch\":false", "#149 melee sfArch:false");
assertHas(jLdr, "\"sfN\":1", "#149 melee sees 1 adj friendly undead (sbUnit)");
assertHas(jLdr, "\"jLead\":2", "#150 leader emits jLead:2");
assertHas(jLdr, "\"jLAuraOn\":false", "#150 leader self has jLAuraOn:false");
assertHas(jLdr, "\"isPalePermUd\":true", "#150 leader has isPalePermUd:true");

local jArch = serializeActor(arch, mockEntities, arch.ID);
assertHas(jArch, "\"sfElig\":true", "#149 archer eligible");
assertHas(jArch, "\"sfArch\":true", "#149 archer sfArch:true");
assertHas(jArch, "\"sfN\":2", "#149 archer sees 2 friendly undead within 2 hexes (ldr & sbUnit)");
assertHas(jArch, "\"jLAuraOn\":true", "#150 baked jade leader aura emits jLAuraOn:true");
assertHas(jArch, "\"hasLEcho\":true", "#150 emits hasLEcho:true");

local jSB = serializeActor(sbUnit, mockEntities, sbUnit.ID);
assertNotHas(jSB, "\"sfElig\":true", "#149 soulbound excluded from formation buff");
assertHas(jSB, "\"isPaleUd\":true", "#149 soulbound counts as friendly undead neighbor");
assertHas(jSB, "\"jShellSp\":true", "#151 spent shell emits jShellSp:true");
assertNotHas(jSB, "\"hasJShell\":true", "#151 spent shell omits hasJShell");
assertHas(jSB, "\"jUndy\":1", "#151 unspent undying emits jUndy:1");
assertHas(jSB, "\"shack\":1", "#151 unspent shackle emits shack:1");
assertHas(jSB, "\"jGuardT\":2", "#151 2-turn jade guard emits jGuardT:2");
assertHas(jSB, "\"isCrusUd\":true", "#154 soulbound emits isCrusUd:true");

local jGenCh = serializeActor(genChamp, mockEntities, genChamp.ID);
assertNotHas(jGenCh, "\"isPaleChmp\":true", "#152 generic champion does NOT emit isPaleChmp");

local jPaleCh = serializeActor(paleChamp, mockEntities, paleChamp.ID);
assertHas(jPaleCh, "\"isPaleChmp\":true", "#152 Pale-exclusive champion emits isPaleChmp:true");
assertHas(jPaleCh, "\"mpDotMask\":2", "#152 acid effect emits mpDotMask:2");
assertHas(jPaleCh, "\"isCrusUd\":true", "#154 Pale champion emits isCrusUd:true");

local jEnM = serializeActor(enemyMark, mockEntities, enemyMark.ID);
assertHas(jEnM, "\"shotMarkT\":2", "#150 shot mark emits shotMarkT:2");
assertHas(jEnM, "\"doomMarkOn\":true", "#150 doom mark emits doomMarkOn:true");

// Verify #152 Marrow Paste caretaker (3 AP, 31 HP) vs normal (4 AP, 8 HP on 32 max)
local pasteSk = ::new("scripts/skills/actives/pale_marrow_paste_skill");
chief.Skills.add(pasteSk);
pasteSk.onAfterUpdate(chief.Props);
check(pasteSk.getActionPointCost() == 3, "#152 caretaker AP=3");
check(::Math.max(1, ::Math.floor(100 * pasteSk.getHealPct())) == 31, "#152 caretaker heal on 100 max=31");
local normUser = MockActor(8, ::Const.Faction.Player, mockTiles[makeTileKey(0, 2)]);
local pasteSk2 = ::new("scripts/skills/actives/pale_marrow_paste_skill");
normUser.Skills.add(pasteSk2);
pasteSk2.onAfterUpdate(normUser.Props);
check(pasteSk2.getActionPointCost() == 4, "#152 normal AP=4");
check(::Math.max(1, ::Math.floor(32 * pasteSk2.getHealPct())) == 8, "#152 normal heal on 32 max=8");

// ============================================================
// 3. #153-#163 Crusader serializer + ground-truth gates + atomic exec
// ============================================================
local crus = MockActor(20, 10, mockTiles[makeTileKey(5, 5)]);
crus.Items.setItemAtSlot(::Const.ItemSlot.Body, MockItem("armor.pale_crusader_judgement_coat", 0));
local xbow = MockItem("weapon.pale_crusader_judgement_crossbow", ::Const.Items.ItemType.RangedWeapon, true);
crus.Items.setItemAtSlot(::Const.ItemSlot.Mainhand, xbow);

local san = ::new("scripts/skills/actives/pale_crusader_sanctify_skill");
san.m.IsHighPriest = true; san.m.CooldownLeft = 2;
crus.Skills.add(san);
local mer = ::new("scripts/skills/actives/pale_crusader_mercy_skill");
mer.m.CooldownLeft = 0;
crus.Skills.add(mer);
local red = ::new("scripts/skills/actives/pale_crusader_redemption_skill");
red.m.UsesLeft = 0; red.m.CooldownLeft = 3;
crus.Skills.add(red);
local ble = ::new("scripts/skills/actives/pale_crusader_blessing_skill");
ble.m.IsHighPriest = true; ble.m.CooldownLeft = 1;
crus.Skills.add(ble);
local ins = ::new("scripts/skills/actives/pale_crusader_inspiration_skill");
ins.m.UsesLeft = 2;
crus.Skills.add(ins);
local cln = ::new("scripts/skills/actives/pale_crusader_cleanse_ally_skill");
cln.m.CooldownLeft = 0;
crus.Skills.add(cln);
local flg = ::new("scripts/skills/actives/pale_crusader_flagellate_skill");
flg.m.CooldownLeft = 0;
crus.Skills.add(flg);
local ind = ::new("scripts/skills/actives/pale_crusader_indictment_skill");
ind.m.UsesLeft = 1; ind.m.LastRoundUsed = 3; ind.m.FromJudgementCrossbow = true;
crus.Skills.add(ind);
local smt = ::new("scripts/skills/actives/pale_crusader_holy_smite_skill");
crus.Skills.add(smt);
local wr = ::new("scripts/skills/effects/pale_crusader_wrath_effect");
wr.m.Stacks = 2;
crus.Skills.add(wr);

// Add Radiant Scepter source + buff to bearer (test IsActiveAura=false still emits radScepOn:true).
crus.Skills.add(::new("scripts/skills/effects/pale_crusader_radiant_scepter_effect"));
local rsBuffBearer = ::new("scripts/skills/effects/pale_crusader_radiant_scepter_buff");
rsBuffBearer.m.IsActiveAura = false;
crus.Skills.add(rsBuffBearer);

// Add all active Crusader buff/debuff/cleanse effects to test serialization.
local crusAlly = MockActor(21, 10, mockTiles[makeTileKey(5, 6)]);
crusAlly.Items.setItemAtSlot(::Const.ItemSlot.Body, MockItem("armor.pale_crusader_cardinal_vestment", 0));
crusAlly.Skills.add(::new("scripts/skills/effects/pale_crusader_sanctified_effect"));
crusAlly.Skills.add(::new("scripts/skills/effects/pale_crusader_light_shield_effect"));
crusAlly.Skills.add(::new("scripts/skills/effects/pale_crusader_baptism_burn_effect"));
local blE = ::new("scripts/skills/effects/pale_crusader_blessed_effect");
blE.m.MeleeBonus = 20; blE.m.TurnsLeft = 2;
crusAlly.Skills.add(blE);
crusAlly.Skills.add(::new("scripts/skills/effects/pale_crusader_holy_prayer_effect"));
crusAlly.Skills.add(::new("scripts/skills/effects/pale_crusader_cleansed_zeal_effect"));
crusAlly.Skills.add(::new("scripts/skills/effects/pale_crusader_flagellate_fervor_effect"));
crusAlly.Skills.add(::new("scripts/skills/effects/pale_crusader_indicted_effect"));
crusAlly.Skills.add(::new("scripts/skills/effects/pale_crusader_radiant_scepter_buff"));
crusAlly.Skills.add({ m = { ID = "effects.poison", Type = 2, IsHidden = false, Garbage = false }, getID = @() "effects.poison", isGarbage = @() false, isHidden = @() false, setContainer = @(c) null });
crusAlly.Skills.add({ m = { ID = "effects.bgp_fly_swarm", Type = 2, IsHidden = false, Garbage = false }, getID = @() "effects.bgp_fly_swarm", isGarbage = @() false, isHidden = @() false, setContainer = @(c) null });
crusAlly.Skills.add({ m = { ID = "effects.rf_dazed", TurnsLeft = 2, Type = 2, IsHidden = false, Garbage = false }, getID = @() "effects.rf_dazed", isGarbage = @() false, isHidden = @() false, setContainer = @(c) null });

// Far ally at distance 5 (outside Radiant Scepter 4-hex aura).
local crusFar = MockActor(22, 10, mockTiles[makeTileKey(5, 0)]);
crusFar.Skills.add(::new("scripts/skills/effects/pale_crusader_radiant_scepter_buff"));

mockEntities = [chief, crus, crusAlly, crusFar];
local jCr = serializeActor(crus, mockEntities, crus.ID);
assertHas(jCr, "\"isHighPr\":true", "#153/#156 emits isHighPr:true");
assertHas(jCr, "\"crSanCd\":2", "#153 emits crSanCd:2");
assertHas(jCr, "\"crMerCd\":0", "#154 emits explicit crMerCd:0");
assertHas(jCr, "\"crRedCd\":3", "#155 emits crRedCd:3");
assertHas(jCr, "\"crRedU\":0", "#155 emits explicit crRedU:0");
assertHas(jCr, "\"crBleCd\":1", "#156 emits crBleCd:1");
assertHas(jCr, "\"crInsU\":2", "#157 emits crInsU:2");
assertHas(jCr, "\"crClnCd\":0", "#158 emits explicit crClnCd:0");
assertHas(jCr, "\"crFlgCd\":0", "#159 emits explicit crFlgCd:0");
assertHas(jCr, "\"crIndU\":1", "#160 emits crIndU:1");
assertHas(jCr, "\"crIndLR\":3", "#160 emits crIndLR:3");
assertHas(jCr, "\"crIndXbow\":true", "#160 desecrated xbow emits crIndXbow:true");
assertHas(jCr, "\"crWrath\":2", "#161 emits crWrath:2");
assertHas(jCr, "\"jCoat\":true", "#162 emits jCoat:true");
assertHas(jCr, "\"radScep\":true", "#163 emits radScep:true");
assertHas(jCr, "\"radScepOn\":true", "#163 bearer emits radScepOn:true even with IsActiveAura=false");

local jCrA = serializeActor(crusAlly, mockEntities, crusAlly.ID);
assertHas(jCrA, "\"cardVest\":true", "#163 emits cardVest:true");
assertHas(jCrA, "\"crSancT\":2", "#153 emits crSancT:2");
assertHas(jCrA, "\"crLShT\":1", "#154 emits crLShT:1");
assertHas(jCrA, "\"crBaptT\":2", "#154 emits crBaptT:2");
assertHas(jCrA, "\"crBlesT\":2,\"crBlesM\":20", "#156 emits crBlesT:2 and crBlesM:20");
assertHas(jCrA, "\"crPrayT\":2", "#157 emits crPrayT:2");
assertHas(jCrA, "\"crZealT\":2", "#158 emits crZealT:2");
assertHas(jCrA, "\"crFervT\":2", "#159 emits crFervT:2");
assertHas(jCrA, "\"crIndT\":2", "#160 emits crIndT:2");
assertHas(jCrA, "\"hasGenPois\":true", "#155/#156/#158 emits hasGenPois:true");
assertHas(jCrA, "\"hasFlySwarm\":true", "#158 emits hasFlySwarm:true");
assertHas(jCrA, "\"rfDazeT\":2", "#154/#156/#158 emits rfDazeT:2");
assertHas(jCrA, "\"mpDotMask\":4", "#152 baptism_burn sets burn bit (4)");
assertHas(jCrA, "\"radScepOn\":true", "#163 dist=1 ally emits radScepOn:true");

local jCrFar = serializeActor(crusFar, mockEntities, crusFar.ID);
assertHas(jCrFar, "\"radScepOn\":false", "#163 dist=5 ally emits radScepOn:false");

// Verify ground-truth gates directly:
// #154 mercy: ally OK, normal living enemy rejected, undead enemy OK
local livingFoe = MockActor(30, ::Const.Faction.Player, mockTiles[makeTileKey(5, 4)]);
livingFoe.Flags.set("human", true);
local udFoe = MockActor(31, ::Const.Faction.Player, mockTiles[makeTileKey(6, 5)]);
udFoe.Flags.set("PalePermanentUndead", true);
check(mer.isUsableOn(crusAlly.getTile(), crus.getTile()), "#154 mercy allows ally");
check(!mer.isUsableOn(livingFoe.getTile(), crus.getTile()), "#154 mercy rejects living non-undead enemy");
check(mer.isUsableOn(udFoe.getTile(), crus.getTile()), "#154 mercy allows undead enemy");

// #155 redemption: <65% strictly
red.m.UsesLeft = 3; red.m.CooldownLeft = 0;
crusAlly.HP = 64; crusAlly.HPMax = 100;
check(red.isUsableOn(crusAlly.getTile(), crus.getTile()), "#155 redemption allows 64/100");
crusAlly.HP = 65;
check(!red.isUsableOn(crusAlly.getTile(), crus.getTile()), "#155 redemption rejects 65/100");

// #156 blessing & #158 cleanse_ally: no self
ble.m.CooldownLeft = 0;
check(!ble.isUsableOn(crus.getTile(), crus.getTile()), "#156 blessing rejects self");
check(ble.isUsableOn(crusAlly.getTile(), crus.getTile()), "#156 blessing allows ally");
cln.m.CooldownLeft = 0;
check(!cln.isUsableOn(crus.getTile(), crus.getTile()), "#158 cleanse_ally rejects self");
check(cln.isUsableOn(crusAlly.getTile(), crus.getTile()), "#158 cleanse_ally allows adj ally");

// #157 inspiration: no +2 AP, -22 Fat
crusAlly.AP = 3; crusAlly.Fat = 55;
ins.onUse(crus, crusAlly.getTile());
check(crusAlly.AP == 3 && crusAlly.Fat == 33, "#157 inspiration keeps AP=3 and sets Fat=33");

// #159 flagellate: HP > 15 gate
crus.HP = 15;
check(!flg.isUsable(), "#159 flagellate rejects HP=15");
crus.HP = 16;
check(flg.isUsable(), "#159 flagellate allows HP=16");

// #160 indictment: same-round blocked, next round allowed, xbow HP>4
mockRound = 3;
check(!ind.isUsable(), "#160 indictment blocks same round (LastRoundUsed=3)");
mockRound = 4; crus.HP = 4;
check(!ind.isUsable(), "#160 desecrated xbow indictment blocks HP=4");
crus.HP = 5;
check(ind.isUsable(), "#160 desecrated xbow indictment allows next round HP=5");

// #161 holy_smite: melee mainhand + >=2 wrath stacks
crus.Items.setItemAtSlot(::Const.ItemSlot.Mainhand, MockItem("weapon.sword", ::Const.Items.ItemType.MeleeWeapon));
wr.m.Stacks = 1;
check(!smt.isUsable(), "#161 holy_smite rejects 1 wrath stack");
wr.m.Stacks = 2;
check(smt.isUsable(), "#161 holy_smite allows 2 wrath stacks with melee weapon");

// ============================================================
// 4. #153 corpse array indices 30-31 (isPaleSoul, isSanctifiable) + skTileOk + atomic exec
// ============================================================
local ctNormal = mockTiles[makeTileKey(7, 5)];
ctNormal.IsCorpseSpawned = true;
ctNormal.Properties.set("Corpse", { IsResurrectable = false });
local ctSoul = mockTiles[makeTileKey(7, 6)];
ctSoul.IsCorpseSpawned = true;
ctSoul.Properties.set("Corpse", { IsResurrectable = true, PaleSoul = 999 });
local ctGuard = mockTiles[makeTileKey(7, 4)];
ctGuard.IsCorpseSpawned = true;
ctGuard.Properties.set("Corpse", { IsResurrectable = true, BGP_Guard = true });

mockEntities = [crus, crusAlly, udFoe];
local boardJson = F.serializeBoardMapAndTailJson({
    actor = crus, modeMacro = false, reqID = 1, actorParts = ["{}"], visIds = { [20] = true },
    mapW = 10, mapH = 10, minX = 5, maxX = 7, minY = 4, maxY = 6,
    curRound = mockRound, isNight = false, oathVal = 2, freeSkel = 0, freeZomb = 0,
    cPool = 0, csRem = 3, csFree = false, canSChainB = false, sChainThrB = 30, canSBindB = false,
    sbUsedB = false, soulMarkIdB = -1, lichDep = false, rootID = 20, rootUid = 0
});
assertHas(boardJson, "[7,5,95,0,0,0,0,-1,-1,-1,-1,0,0,0,1,0,0,0,0,0,0,0,0,0,0,4,1,0,0,0,0,1]", "#153 non-raisable corpse still emitted with isPaleSoul=0,isSanctifiable=1");
assertHas(boardJson, "[7,6,95,0,0,0,0,-1,-1,-1,-1,0,0,0,1,0,0,0,0,0,0,0,0,0,0,4,1,0,0,0,1,0]", "#153 PaleSoul corpse emits isPaleSoul=1,isSanctifiable=0");
assertHas(boardJson, "[7,4,95,0,1,0,0,-1,-1,-1,-1,0,0,0,1,0,0,0,0,0,0,0,0,0,0,4,1,0,0,0,0,0]", "#153 BGP_Guard corpse emits isPaleSoul=0,isSanctifiable=0");

// Verify sanctify corpse tile appears in skTileOk and secondaryRolloutSkill skips sanctify.
san.m.CooldownLeft = 0;
crus.AP = 9; crus.Fat = 0;
local jCrRoot = serializeActor(crus, mockEntities, crus.ID);
assertHas(jCrRoot, "\"actives.pale_crusader_sanctify\":[[7,5]]", "#153 skTileOk includes purifiable corpse [7,5] and excludes PaleSoul/Guard");
check(F.secondaryRolloutSkill(crus) == null, "#153 secondaryRolloutSkill skips actives.pale_crusader_sanctify");

// Verify frontline_planb_atomic_eval: mercy ally lookup (Player-side) AND sanctify pure corpse-tile dispatch.
local pCrus = MockActor(40, ::Const.Faction.Player, mockTiles[makeTileKey(9, 5)]);
local pAlly = MockActor(41, ::Const.Faction.Player, mockTiles[makeTileKey(9, 6)]);
local pMercy = ::new("scripts/skills/actives/pale_crusader_mercy_skill");
pCrus.Skills.add(pMercy);
local pSan = ::new("scripts/skills/actives/pale_crusader_sanctify_skill");
pCrus.Skills.add(pSan);
mockEntities = [pCrus, pAlly, udFoe];

local evalCtx = { m = { IsPlanBAtomic = false, Mode = null, Skill = null, TargetTile = null } };
local infoMock = { Enemies = [udFoe], Brothers = [pCrus, pAlly] };
local mercyAllyCmd = { Kind = "mon_crusader", SkillID = "actives.pale_crusader_mercy", TargetExtID = 41, DestX = 7, DestY = 0, Round = mockRound };
local cmdSt1 = { BranchHit = false, DestTile = null, Matched = false, RejectReason = "" };
local sc1 = F.frontlineEvalPlanBTargetAndMove.call(evalCtx, pCrus, F, infoMock, pCrus.getTile(), false, false, false, mercyAllyCmd, "mon_crusader", pCrus.getSkills(), true, false, cmdSt1);
check(sc1 == 5800.0 && evalCtx.m.Skill == pMercy && evalCtx.m.TargetTile == pAlly.getTile(), "#154 atomic eval routes mercy to ally target");

local sanctTileCmd = { Kind = "mon_crusader", SkillID = "actives.pale_crusader_sanctify", TargetExtID = -1, DestX = 7, DestY = 5, Round = mockRound };
local cmdSt2 = { BranchHit = false, DestTile = null, Matched = false, RejectReason = "" };
evalCtx.m.Skill = null; evalCtx.m.TargetTile = null;
F.frontlineEvalPlanBTargetAndMove.call(evalCtx, pCrus, F, infoMock, pCrus.getTile(), false, false, false, sanctTileCmd, "mon_crusader", pCrus.getSkills(), true, false, cmdSt2);
local sc2 = F.frontlineEvalPlanBTileSkillAndRegime.call(evalCtx, pCrus, F, null, infoMock, pCrus.getTile(), false, false, false, false, false, F.State, sanctTileCmd, "mon_crusader", pCrus.getSkills(), true, false, cmdSt2);
check(sc2 == 5800.0 && evalCtx.m.Skill == pSan && evalCtx.m.TargetTile == ctNormal, "#153 atomic eval routes sanctify pure corpse tile [7,5]");

// Also verify holy_smite spent 2 stacks on miss? Check ground-truth script behavior directly on pAlly/udFoe.
check(crusAlly.Skills.hasSkill("effects.pale_crusader_holy_prayer"), "#157 inspiration granted holy_prayer");
check(!crus.Skills.hasSkill("effects.pale_crusader_holy_prayer"), "#157 inspiration did not buff caster");
check(jCrRoot.find("\"actives.pale_crusader_mercy\":[21,31]") != null, "#154 root skTgtOk includes ally+undead and excludes self+living");
check(jCrRoot.find("\"actives.pale_crusader_blessing\":[21]") != null, "#156 root skTgtOk excludes self");
check(jCrRoot.find("\"actives.pale_crusader_cleanse_ally\":[21]") != null, "#158 root skTgtOk excludes self");

// A monk's recoil outlasts the miss that caused it and ends with the blow after that.
{
    local monk = MockActor(60, ::Const.Faction.PaleCrusaders, mockTiles[makeTileKey(3, 7)]);
    local foe = MockActor(61, ::Const.Faction.Player, mockTiles[makeTileKey(3, 8)]);
    local vow = ::new("scripts/skills/traits/pale_crusader_penitent_resolve_trait"), id = "effects.pale_crusader_recoil_daze";
    monk.Skills.add(vow);
    local slash = { m = { IsRanged = false }, function isRanged() { return false; }, function getID() { return "actives.slash"; } };
    local shove = { m = { IsRanged = false }, function isRanged() { return false; }, function getID() { return "actives.knock_back"; } };
    // As in `skill.attackEntity`: first the target hears of the miss, then the attacker.
    local miss = function() {
        vow.onMissed(foe, slash);
        foe.Skills.getSkillByID(id).onTargetMissed(slash, monk);
    };
    miss();
    local daze = foe.Skills.getSkillByID(id), props = { MeleeSkill = 60 };
    check(daze != null && foe.getFatigue() == 46, "recoil outlasts the miss that caused it");
    if (daze != null) daze.onUpdate(props);
    check(props.MeleeSkill == 55, "recoil costs 5 melee skill");
    miss();
    check(foe.Skills.hasSkill(id), "another evaded blow renews the recoil");
    foe.Skills.getSkillByID(id).onTargetMissed(slash, monk);
    check(!foe.Skills.hasSkill(id), "the next miss ends the recoil");
    miss();
    foe.Skills.getSkillByID(id).onTargetHit(slash, monk, 0, 10, 0);
    check(!foe.Skills.hasSkill(id), "the next hit ends the recoil");
    // The attacker is not told of a failed shove.
    vow.onMissed(foe, shove);
    check(F.driveJson(foe.Skills).find("\"numb\":1") != null, "recoil is sent to the engine");
    foe.Skills.getSkillByID(id).onTargetMissed(slash, monk);
    check(!foe.Skills.hasSkill(id), "recoil from a shove ends with the next blow");
}

if (fails.len() > 0) {
    ::print("ROUND14_SQ_TEST FAILED (" + fails.len() + " failures, " + passes + " passed)\n");
    throw "test_round14_pale_crusader failed";
}
::print("ROUND14_SQ_TEST PASS (" + passes + " assertions)\n");
