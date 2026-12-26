// Pale Sovereign V4.0 Unified 4-Quadrant Flight Charge, Spectral Dive, Airborne Wheel-About & Solo Beast Pounce (Late Queue).
// Implements §2.5: reuses pale_mounted_charge, pale_spectral_charge, pale_wheel_about, and drives pale_beast_charge.
local S = ::PaleSovereign;
local M = S.Mounts;
local F = S.Flight;
local mod = S.Mod;

local unwrap = function( _obj )
{
    if (_obj == null)
        return null;
    try { if (::MSU.isNull(_obj)) return null; } catch (e) {}
    try { if (_obj instanceof ::WeakTableRef) return _obj.get(); } catch (e) {}
    try { if (typeof _obj == "weakref") return _obj.ref(); } catch (e) {}
    return _obj;
};

// Scoped charge mode context used while planning or resolving a charge ("ground" | "dive" | "air" | null).
F.CurrentPlanMode <- null;

// ───────────────────────── Fly-Over Obstacle Scanner for HUD & Ground Marks ─────────────────────────
F.scanFlyOverObstacles <- function( _path )
{
    local summary = {
        ObstacleCount = 0,
        Trees = 0,
        Walls = 0,
        Rocks = 0,
        Water = 0,
        Units = 0,
        Tiles = []
    };
    if (_path == null || _path.len() <= 1)
        return summary;

    local TT = ::Const.Tactical.TerrainType;
    for (local i = 0; i < _path.len() - 1; ++i)
    {
        local t = _path[i];
        if (t == null)
            continue;
        local isObs = false;
        if (t.IsOccupiedByActor)
        {
            ++summary.Units;
            isObs = true;
        }
        else if (t.Type == TT.DeepWater || t.Type == TT.ShallowWater)
        {
            ++summary.Water;
            isObs = true;
        }
        else if (t.Type == TT.Forest)
        {
            ++summary.Trees;
            isObs = true;
        }
        else if (t.Type == TT.Impassable || !t.IsEmpty)
        {
            // Distinguish trees/foliage vs walls/fortifications vs rocks via tile subtype/objects conservatively.
            local sub = t.Subtype;
            local TS = ::Const.Tactical.TerrainSubtype;
            local isTreeSub = (("Forest" in TS) && sub == TS.Forest)
                || (("SnowyForest" in TS) && sub == TS.SnowyForest)
                || (("LeaveForest" in TS) && sub == TS.LeaveForest)
                || (("AutumnForest" in TS) && sub == TS.AutumnForest);
            if (isTreeSub)
                ++summary.Trees;
            else if (t.Type == TT.PavedGround || t.Type == TT.FlatGround)
                ++summary.Walls;
            else
                ++summary.Rocks;
            isObs = true;
        }
        if (isObs)
        {
            ++summary.ObstacleCount;
            summary.Tiles.push(t);
        }
    }
    return summary;
};

F.decorateChargePlan <- function( _actor, _state, _plan, _mode, _isSpectral = false )
{
    if (_plan == null)
        return null;
    local famID = _state != null ? _state.Family.ID : F.getFlyerFamilyID(_actor);
    local st = _state == null ? F.getState(_actor) : null;
    local ramKey = (_state != null && _state.Mount != null) ? _state.Mount.ID : ((st != null && st.IsSoloFlyer && st.SoloKey != "") ? st.SoloKey : famID);
    local isFlyer = _state != null ? F.isFlyingMount(_state.Mount.ID) : F.isFlyer(_actor);
    local ramMult = 1.00;
    if (isFlyer)
        ramMult = _mode == "dive" ? F.getRamMult(ramKey, "dive") : (_mode == "air" ? 1.00 : F.getRamMult(ramKey, "grounded"));
    else if (_state != null && _state.Mount != null)
        ramMult = F.getGroundSizeRamMult(_state.Mount.ID);

    _plan.ChargeMode <- _mode;
    _plan.RamMult <- ramMult;
    _plan.GroundSizeRamMult <- isFlyer ? 1.00 : ramMult;
    _plan.FlyOverObstacles <- (_mode == "dive" || _mode == "air") ? F.scanFlyOverObstacles(_plan.Path) : { ObstacleCount = 0, Trees = 0, Walls = 0, Rocks = 0, Water = 0, Units = 0, Tiles = [] };
    _plan.SpearwallMult <- _mode == "dive" ? F.DiveSpearwallMult : M.SpearwallMult;
    _plan.BraceMult <- _mode == "dive" ? F.DiveBraceMult : M.BraceMult;

    local postHover = null;
    if (_mode == "air" && _state != null && F.isFlyingRider(_actor))
    {
        local cFat = M.getChargeMountFatigue(_actor, _isSpectral);
        postHover = F.getHoverTurnsLeft(_actor, _state.MountFat + cFat);
    }
    _plan.PostHoverTurns <- postHover;
    return _plan;
};

// ───────────────────────── Charge Range, Cost, Block & Ram Extensions ─────────────────────────
local origChargeRange = M.chargeRange;
M.chargeRange = function( _state, _actor = null )
{
    if (_state == null || !("Family" in _state) || _state.Family == null || _state.Family.Charge == null)
        return 0;
    if (!("Mount" in _state) || _state.Mount == null || !F.isFlyingMount(_state.Mount.ID))
        return origChargeRange.call(this, _state);

    local armor = this.getArmorDef(_state);
    local heavyPen = (armor != null && (armor.ChargeRange < 0 || this.ArmorClasses[armor.Class].ChargeRange < 0)) ? -1 : 0;

    // Resolve rider if not passed explicitly (checks M.Battle.Riders and active tactical entities).
    local rider = unwrap(_actor);
    if (rider == null)
        rider = F.findRiderOfMountState(_state);

    if (rider != null && F.isAirborne(rider))
    {
        local mid = _state.Mount.ID;
        local baseAir = (mid == "royal_pegasus" || mid == "sanctum_pegasus" || mid == "bone_pegasus") ? 5 : 4;
        local wingPen = F.hasWingInjury(rider) ? -1 : 0;
        return ::Math.max(2, baseAir + heavyPen + wingPen);
    }

    // Grounded flying mount: capped at 3 tiles (2 with heavy wing barding).
    return ::Math.max(2, 3 + heavyPen);
};

local origChargeCost = M.chargeCost;
M.chargeCost = function( _state, _actor = null, _swingAP = 4 )
{
    local cost = origChargeCost.call(this, _state, _actor, _swingAP);
    if (cost == null || _state == null || !("Mount" in _state) || _state.Mount == null || !F.isFlyingMount(_state.Mount.ID))
        return cost;

    local rider = unwrap(_actor);
    local armor = this.getArmorDef(_state);
    local active = this.getActiveArmor(_state);
    local armorFat = (armor != null && (armor.ChargeFatigue > 0 || active != null)) ? armor.ChargeFatigue : 0;

    if (rider != null && F.isAirborne(rider))
    {
        // Airborne charge: +1 AP (6-8 AP), base mount fatigue 20 + barding (2/3/6) (§2.5).
        cost.AP = ::Math.min(this.ChargeAPMax + 1, cost.AP + 1);
        local airMountFat = ::Math.max(0, 20 + armorFat);
        cost.Fatigue = airMountFat;
        cost.MountFatigue = airMountFat;
    }
    else
    {
        // Grounded flying mount: 25 (light flying rider) or 29 (heavy/T4 gryphon rider) + barding (2/3/6).
        local isHeavyFlyer = (_state.Family.ID == "gryphon" && _state.Mount.Tier >= 4) || (rider != null && !this.isLight(rider));
        local groundBaseFat = isHeavyFlyer ? 29 : 25;
        local gFat = ::Math.max(0, groundBaseFat + armorFat);
        cost.Fatigue = gFat;
        cost.MountFatigue = gFat;
    }
    return cost;
};

local origGetChargeBlock = M.getChargeBlock;
M.getChargeBlock = function( _actor )
{
    local block = origGetChargeBlock.call(this, _actor);
    if (block != null)
        return block;
    // Note: takeoff-turn lock blocks ONLY air-to-ground dive (air-to-air charge is still allowed on takeoff turn!),
    // so getChargeBlock stays null when at least air-to-air is legal; target-specific dive lock is checked in planCharge
    // and exposed via F.getChargeTargetBlock(_actor, _targetEntity) for UI tooltips.
    return null;
};

F.getChargeTargetBlock <- function( _actor, _targetEntity )
{
    _actor = unwrap(_actor);
    _targetEntity = unwrap(_targetEntity);
    if (!this.isEnabled() || _actor == null || _targetEntity == null)
        return null;
    local userAir = this.isAirborne(_actor);
    local targetAir = this.isAirborne(_targetEntity);
    if (!userAir && targetAir)
        return "目标在空中，落地后冲不到";
    if (userAir && !targetAir && !this.canDiveChargeThisTurn(_actor))
    {
        if ("isArenaChargeLocked" in M && M.isArenaChargeLocked())
            return "竞技场第 1 回合禁止冲锋";
        return "本回合刚起飞，下回合才能俯冲";
    }
    return null;
};

// Same-layer Pincer pinning: ground allies pin ground targets (including for air-to-ground dives!);
// airborne allies pin airborne targets for air-to-air charges.
local origCanPin = M.canPin;
M.canPin = function( _ally, _target )
{
    if (!F.anyAirborne())
        return origCanPin.call(this, _ally, _target);
    if (_ally == null || _target == null || !F.sameLayer(_ally, _target))
        return false;
    if (F.isAirborne(_target))
    {
        return _ally.isAlive() && !_ally.isDying() && _ally.isPlacedOnMap() && _ally.hasZoneOfControl()
            && !_ally.getSkills().hasSkill(F.RiderStunnedAloftID)
            && _ally.getMoraleState() != ::Const.MoraleState.Fleeing && !_ally.getCurrentProperties().IsStunned
            && _ally.getTile().getDistanceTo(_target.getTile()) == 1;
    }
    return origCanPin.call(this, _ally, _target);
};

// Inject MountID & SizeValue into ramInput so Scheme 2 ground size ram multiplier resolves per-mount overrides (e.g. hellwolf_king = 7 -> 1.00x).
local origRamInput = M.ramInput;
M.ramInput = function( _actor, _state, _distance, _turned, _startled, _pincerTier = 0 )
{
    local inp = origRamInput.call(this, _actor, _state, _distance, _turned, _startled, _pincerTier);
    if (inp != null && _state != null && ("Mount" in _state) && _state.Mount != null)
    {
        inp.MountID <- _state.Mount.ID;
        inp.SizeValue <- F.getMountSizeValue(_state.Mount.ID);
    }
    return inp;
};

// Ram-only multiplier & distance-table override (§2.5 flying 3-stance ram mult + #128 Scheme 2 ground mount size ram mult;
// NEVER multiplies weapon swing; preserves 120°/180° pincer!).
local origRam = M.ram;
M.ram = function( _in )
{
    local out = origRam.call(this, _in);
    if (_in == null)
        return out;

    local famKey = ("Family" in _in && typeof _in.Family == "string") ? _in.Family : "";
    if (!F.isFlyingFamily(famKey))
    {
        // Scheme 2 Ground Cavalry Ram Size Multiplier: GroundSizeRamMult = 1.00 + (SizeValue - 7) * 0.05
        local sizeVal = 7;
        if ("SizeValue" in _in && _in.SizeValue != null)
            sizeVal = _in.SizeValue.tointeger();
        else if ("MountID" in _in && typeof _in.MountID == "string" && _in.MountID != "")
            sizeVal = F.getMountSizeValue(_in.MountID);
        else if (famKey != "")
        {
            if (famKey in this.Families && "SizeClass" in this.Families[famKey] && this.Families[famKey].SizeClass != null)
                sizeVal = this.Families[famKey].SizeClass;
            else if (famKey in F.GroundFamilySizes)
                sizeVal = F.GroundFamilySizes[famKey];
        }
        local groundSizeMult = 1.00 + (sizeVal - 7) * 0.05;
        out.SizeValue <- sizeVal;
        out.GroundSizeRamMult <- groundSizeMult;
        if (::Math.absf(groundSizeMult - 1.00) > 0.0001)
        {
            out.Total = this.floor(out.Total * groundSizeMult).tointeger();
            out.BaseTotal = this.floor(out.BaseTotal * groundSizeMult).tointeger();
            out.PincerBonus = out.Total - out.BaseTotal;
        }
        return out;
    }

    local mode = ("ChargeMode" in _in && _in.ChargeMode != null) ? _in.ChargeMode : F.CurrentPlanMode;
    if (mode == null)
        mode = "ground";

    local distTable = (mode == "dive" || mode == "air") ? F.AirChargeDistDamage : F.GroundedFlyerChargeDistDamage;
    local family = (_in.Family in this.Families) ? this.Families[_in.Family] : null;
    local turnDowngrades = (family != null && family.Charge != null) ? family.Charge.TurnDowngrades : true;

    local last = distTable.len() - 1;
    local wheelBonus = ("WheelBonus" in _in) && _in.WheelBonus;
    local turned = ("Turned" in _in) && _in.Turned;
    local startled = ("Startled" in _in) && _in.Startled;
    local braced = ("Braced" in _in) && _in.Braced;
    local step = _in.Distance + (wheelBonus ? 1 : 0);
    if (step > last)
        step = last;
    if (turned && turnDowngrades)
        step -= 1;
    local distVal = (step >= 2 && step < distTable.len()) ? distTable[step] : 0;
    if (startled && family != null && family.IsHorse && mode == "ground")
        distVal = distVal / 2;

    if (braced)
    {
        out.Distance = 0;
    }
    else
    {
        out.Distance = distVal;
    }

    local rawBase = out.Distance + out.Tier + out.Weight + out.Speed;
    local ramKey = ("MountID" in _in && typeof _in.MountID == "string" && _in.MountID != "") ? _in.MountID : _in.Family;
    local ramMult = mode == "dive" ? F.getRamMult(ramKey, "dive") : (mode == "air" ? 1.00 : F.getRamMult(ramKey, "grounded"));
    out.BaseTotal = ::Math.max(0, ::Math.round(rawBase * ramMult).tointeger());

    local pTier = (!braced && "PincerTier" in _in && _in.PincerTier != null) ? _in.PincerTier : 0;
    if (pTier < 0) pTier = 0;
    else if (pTier > 2) pTier = 2;
    out.PincerTier = pTier;
    local pMult = pTier == 2 ? 1.50 : (pTier == 1 ? 1.25 : 1.0);
    out.Total = pMult > 1.0 ? this.floor(out.BaseTotal * pMult).tointeger() : out.BaseTotal;
    out.PincerBonus = out.Total - out.BaseTotal;
    return out;
};

// ───────────────────────── 4-Quadrant Charge Path Tracing & Planning (§2.5) ─────────────────────────
// Grounded charges (all cavalry, ground & grounded-flyer) may pass beneath Airborne units on intermediate steps!
F.traceGroundChargeWithPassUnder <- function( _actor, _family, _origin, _dir, _length, _turnAt, _newDir )
{
    local path = [], tile = _origin, dir = _dir;
    local charge = _family.Charge, terrain = ::Const.Tactical.TerrainType;
    for (local i = 0; i < _length; ++i)
    {
        if (i == _turnAt)
            dir = _newDir;
        if (!tile.hasNextTile(dir))
            return null;
        local next = tile.getNextTile(dir);
        local isFinal = (i == _length - 1);
        local occOk = next.IsEmpty || (!isFinal && next.IsOccupiedByActor && this.isAirborne(next.getEntity()));
        if (!occOk || ::Math.abs(next.Level - tile.Level) > 1 || (_actor.isPlayerControlled() && !next.IsVisibleForPlayer))
            return null;
        local terrOk = (next.Type in M.ChargeTerrain) || (next.Type == terrain.Forest && charge.Forest) || (next.Type == terrain.Swamp && charge.Swamp);
        if (!terrOk)
            return null;
        path.push(next);
        tile = next;
    }
    return { Path = path, Dir = dir };
};

// Airborne charge corridor (Dive & Air-to-Air): midpoints check F.canFlyThrough, landing checks F.canHoverAt.
F.traceAirborneCharge <- function( _actor, _origin, _dir, _length, _turnAt, _newDir, _allowHostileAirMidpoints = false )
{
    local path = [], tile = _origin, dir = _dir;
    for (local i = 0; i < _length; ++i)
    {
        if (i == _turnAt)
            dir = _newDir;
        if (!tile.hasNextTile(dir))
            return null;
        local next = tile.getNextTile(dir);
        local isFinal = (i == _length - 1);
        if (isFinal)
        {
            if (!this.canHoverAt(next) || (_actor.isPlayerControlled() && !next.IsVisibleForPlayer))
                return null;
        }
        else
        {
            if (!this.canFlyThrough(next, _actor, _allowHostileAirMidpoints))
                return null;
        }
        path.push(next);
        tile = next;
    }
    return { Path = path, Dir = dir };
};

F.countSameLayerHostilesAtTile <- function( _actor, _tile, _targetLayerAirborne )
{
    local count = 0;
    for (local i = 0; i < 6; ++i)
    {
        if (!_tile.hasNextTile(i))
            continue;
        local next = _tile.getNextTile(i);
        if (!next.IsOccupiedByActor)
            continue;
        if (!_targetLayerAirborne && ::Math.abs(next.Level - _tile.Level) > 1)
            continue;
        local e = next.getEntity();
        if (e != null && e.isAlive() && !e.isAlliedWith(_actor) && this.isAirborne(e) == _targetLayerAirborne)
            ++count;
    }
    return count;
};

F.countLandingSpearwalls <- function( _actor, _landingTile, _endsGrounded )
{
    if (!_endsGrounded)
        return 0;
    local count = 0;
    for (local i = 0; i < 6; ++i)
    {
        if (!_landingTile.hasNextTile(i))
            continue;
        local next = _landingTile.getNextTile(i);
        if (!next.IsOccupiedByActor || ::Math.abs(next.Level - _landingTile.Level) > 1)
            continue;
        local e = next.getEntity();
        if (e != null && e.isAlive() && !e.isAlliedWith(_actor) && !this.isAirborne(e) && e.getSkills().hasSkill("effects.spearwall"))
            ++count;
    }
    return count;
};

local origPlanCharge = M.planCharge;
M.planCharge = function( _actor, _targetTile, _origin = null )
{
    if (!F.isEnabled() || _actor == null || _targetTile == null || !_targetTile.IsOccupiedByActor)
        return origPlanCharge.call(this, _actor, _targetTile, _origin);

    local state = this.getState(_actor);
    if (state == null || state.Family.Charge == null)
        return [];

    local target = _targetTile.getEntity();
    local attack = this.getChargeAttack(_actor);
    if (target == null || !target.isAlive() || !target.isAttackable() || target.isAlliedWith(_actor) || attack == null)
        return [];

    local userAir = F.isAirborne(_actor);
    local targetAir = F.isAirborne(target);

    // Quadrant 1: Grounded -> Airborne is STRICTLY FORBIDDEN for all cavalry (§2.5).
    if (!userAir && targetAir)
        return [];

    // Quadrant 2: Grounded -> Grounded (allow passing beneath airborne units + grounded-flyer 0.50-0.75x ram).
    if (!userAir && !targetAir)
    {
        if (!F.anyAirborne() && !F.isFlyingMount(state.Mount.ID))
        {
            local rawPlans = origPlanCharge.call(this, _actor, _targetTile, _origin);
            foreach (p in rawPlans)
                F.decorateChargePlan(_actor, state, p, "ground", false);
            return rawPlans;
        }

        local plans = [];
        local origin = _origin == null ? _actor.getTile() : _origin;
        local family = state.Family, charge = family.Charge, range = this.chargeRange(state, _actor);
        local allies = _actor.getAlliedFactions();
        local zonesAllowed = charge.IgnoreZoneOfControl ? 99 : charge.PassZones + state.Mount.PassZones + (this.hasPerk(_actor, "Hooves") ? 1 : 0);
        local walkers = this.getPincerWalkers(_actor, target), brace = this.canBrace(target, _actor);
        local distance = origin.getDistanceTo(_targetTile);
        if (distance > range + 1)
            return plans;

        local prevMode = F.CurrentPlanMode;
        F.CurrentPlanMode = "ground";
        for (local dir = 0; dir < 6; ++dir)
        {
            for (local length = ::Math.max(2, distance - 1); length <= ::Math.min(range, distance); ++length)
            {
                if (!origin.hasNextTile(dir) || origin.getNextTile(dir).getDistanceTo(_targetTile) > length)
                    continue;
                local turns = [[-1, dir]];
                if (charge.Turn != "none")
                    for (local at = charge.Turn == "last" ? length - 1 : 1; at < length; ++at)
                    {
                        turns.push([at, (dir + 1) % 6]);
                        turns.push([at, (dir + 5) % 6]);
                    }
                foreach (turn in turns)
                {
                    local line = F.traceGroundChargeWithPassUnder(_actor, family, origin, dir, length, turn[0], turn[1]);
                    if (line == null)
                        continue;
                    local landing = line.Path.top();
                    if (landing.getDistanceTo(_targetTile) != 1 || ::Math.abs(landing.Level - _targetTile.Level) > 1)
                        continue;
                    local facing = (landing.getDirectionTo(_targetTile) - line.Dir + 6) % 6;
                    if ((facing != 0 && facing != 1 && facing != 5) || !attack.onVerifyTarget(landing, _targetTile))
                        continue;
                    local zones = 0;
                    for (local i = 0; i < length - 1; ++i)
                        if (line.Path[i].getZoneOfControlCountOtherThan(allies) > 0)
                            ++zones;
                    if (zones > zonesAllowed)
                        continue;
                    local startled = this.isStartledAt(_actor, landing) && !this.isStartledAt(_actor, origin);
                    local pincerTier = this.getPincerTier(walkers, target, landing), pincer = pincerTier > 0;
                    local hazard = charge.IgnoreSpearwall ? 0 : F.countLandingSpearwalls(_actor, landing, true);
                    local input = this.ramInput(_actor, state, length, turn[0] >= 0, startled, pincerTier);
                    input.Range = range;
                    input.ChargeMode <- "ground";
                    local ram = this.ram(input);
                    input.Braced = true;
                    local plan = {
                        Target = target, TargetTile = _targetTile, Landing = landing, Path = line.Path, Distance = length,
                        Turned = turn[0] >= 0, TurnAt = turn[0], Startled = startled, Zones = zones, Hazard = hazard,
                        Brace = brace, Pincer = pincer, PincerTier = pincerTier, Ram = ram, Braced = this.ram(input), Score = 0
                    };
                    F.decorateChargePlan(_actor, state, plan, "ground", false);
                    plan.Score = ram.Total * 10 + (pincerTier == 2 ? 60 : (pincerTier == 1 ? 30 : 0))
                        - hazard * 150 - (charge.IgnoreZoneOfControl ? 0 : zones * 80)
                        - F.countSameLayerHostilesAtTile(_actor, landing, false) * 15 - length;
                    plans.push(plan);
                }
            }
        }
        F.CurrentPlanMode = prevMode;
        plans.sort(@(_a, _b) _b.Score <=> _a.Score);
        return plans;
    }

    // Quadrant 3 (Airborne -> Airborne) & Quadrant 4 (Airborne -> Grounded Dive).
    local mode = targetAir ? "air" : "dive";
    if (mode == "dive" && !F.canDiveChargeThisTurn(_actor))
        return [];

    local plans = [];
    local origin = _origin == null ? _actor.getTile() : _origin;
    local family = state.Family, charge = family.Charge, range = this.chargeRange(state, _actor);
    local distance = origin.getDistanceTo(_targetTile);
    if (distance > range + 1)
        return plans;

    local walkers = this.getPincerWalkers(_actor, target);
    local brace = mode == "dive" ? this.canBrace(target, _actor) : false;
    local maxLandingLvlDiff = mode == "air" ? 3 : 1;

    local prevMode = F.CurrentPlanMode;
    F.CurrentPlanMode = mode;
    for (local dir = 0; dir < 6; ++dir)
    {
        for (local length = ::Math.max(2, distance - 1); length <= ::Math.min(range, distance); ++length)
        {
            if (!origin.hasNextTile(dir) || origin.getNextTile(dir).getDistanceTo(_targetTile) > length)
                continue;
            local turns = [[-1, dir]];
            if (charge.Turn != "none")
                for (local at = charge.Turn == "last" ? length - 1 : 1; at < length; ++at)
                {
                    turns.push([at, (dir + 1) % 6]);
                    turns.push([at, (dir + 5) % 6]);
                }
            foreach (turn in turns)
            {
                local line = F.traceAirborneCharge(_actor, origin, dir, length, turn[0], turn[1], false);
                if (line == null)
                    continue;
                local landing = line.Path.top();
                if (landing.getDistanceTo(_targetTile) != 1 || ::Math.abs(landing.Level - _targetTile.Level) > maxLandingLvlDiff)
                    continue;
                local facing = (landing.getDirectionTo(_targetTile) - line.Dir + 6) % 6;
                if (facing != 0 && facing != 1 && facing != 5)
                    continue;

                // Validate weapon reach from landing tile (on dive, rider lands grounded at landing tile so simulate grounded stance during verify;
                // on air-to-air, both are airborne so skill.onVerifyTarget allows Level diff <= 9).
                local fState = F.getState(_actor);
                local prevStance = fState != null ? fState.Stance : null;
                local prevVis = attack.m.IsVisibleTileNeeded;
                local prevLvl = attack.m.MaxLevelDifference;
                attack.m.IsVisibleTileNeeded = false;
                if (mode == "air")
                    attack.m.MaxLevelDifference = 9;
                else if (mode == "dive" && fState != null)
                    fState.Stance = "grounded";
                local atkOk = false;
                try { atkOk = attack.onVerifyTarget(landing, _targetTile); }
                catch (eV)
                {
                    if (fState != null && prevStance != null)
                        fState.Stance = prevStance;
                    attack.m.IsVisibleTileNeeded = prevVis;
                    attack.m.MaxLevelDifference = prevLvl;
                    throw eV;
                }
                if (fState != null && prevStance != null)
                    fState.Stance = prevStance;
                attack.m.IsVisibleTileNeeded = prevVis;
                attack.m.MaxLevelDifference = prevLvl;
                if (!atkOk)
                    continue;

                // Airborne ignores ground transit ZoC; air-to-air counts hostile airborne ZoC along midpoints.
                local zones = 0;
                if (mode == "air")
                {
                    for (local i = 0; i < length - 1; ++i)
                        if (F.countSameLayerHostilesAtTile(_actor, line.Path[i], true) > 0)
                            ++zones;
                    local zonesAllowed = charge.IgnoreZoneOfControl ? 99 : charge.PassZones + state.Mount.PassZones + (this.hasPerk(_actor, "Hooves") ? 1 : 0);
                    if (zones > zonesAllowed)
                        continue;
                }

                local startled = mode == "dive" && this.isStartledAt(_actor, landing);
                local pincerTier = this.getPincerTier(walkers, target, landing), pincer = pincerTier > 0;
                local hazard = (mode == "dive" && !charge.IgnoreSpearwall) ? F.countLandingSpearwalls(_actor, landing, true) : 0;
                local input = this.ramInput(_actor, state, length, turn[0] >= 0, startled, pincerTier);
                input.Range = range;
                input.ChargeMode <- mode;
                local ram = this.ram(input);
                input.Braced = true;
                local plan = {
                    Target = target, TargetTile = _targetTile, Landing = landing, Path = line.Path, Distance = length,
                    Turned = turn[0] >= 0, TurnAt = turn[0], Startled = startled, Zones = zones, Hazard = hazard,
                    Brace = brace, Pincer = pincer, PincerTier = pincerTier, Ram = ram, Braced = this.ram(input), Score = 0
                };
                F.decorateChargePlan(_actor, state, plan, mode, false);
                local endLayerAir = mode == "air";
                plan.Score = ram.Total * 10 + (pincerTier == 2 ? 60 : (pincerTier == 1 ? 30 : 0))
                    - hazard * 200 - zones * 80 - F.countSameLayerHostilesAtTile(_actor, landing, endLayerAir) * 15 - length;
                plans.push(plan);
            }
        }
    }
    F.CurrentPlanMode = prevMode;
    plans.sort(@(_a, _b) _b.Score <=> _a.Score);
    return plans;
};

// ───────────────────────── Charge Execution, Dive Spearwall/Brace (2.00x/1.60x), Safe Repel & Mandatory Landing ─────────────────────────
local origStartCharge = M.startCharge;
M.startCharge = function( _skill, _rider, _plan )
{
    if (_plan != null && _rider != null && _rider.isPlacedOnMap())
    {
        if (!("ChargeMode" in _plan))
            F.decorateChargePlan(_rider, this.getState(_rider), _plan, F.isAirborne(_rider) ? (F.isAirborne(_plan.Target) ? "air" : "dive") : "ground", false);
        if (_plan.ChargeMode == "dive" || _plan.ChargeMode == "air")
        {
            F.restoreBushTile(_rider.getTile());
            F.fire("dive_start", { Actor = _rider, Target = _plan.Target, Plan = _plan });
        }
    }

    local ok = origStartCharge.call(this, _skill, _rider, _plan);
    if (ok && this.Battle != null && this.Battle.Charge != null)
    {
        local c = this.Battle.Charge;
        local mode = (_plan != null && "ChargeMode" in _plan) ? _plan.ChargeMode : "ground";
        c.ChargeMode <- mode;
        if (mode == "dive" || mode == "air")
        {
            // §2.5: Airborne charge flies 1-shot straight to landing tile, never stopping on impassable walls/trees/water!
            c.Stops = [c.Tiles.len() - 1];
        }
        else if (F.anyAirborne())
        {
            // Ground charge passing beneath an airborne unit must never stop mid-way on the occupied tile.
            local cleanStops = [];
            local lastIdx = c.Tiles.len() - 1;
            foreach (idx in c.Stops)
            {
                if (idx == lastIdx || !c.Tiles[idx].IsOccupiedByActor)
                    cleanStops.push(idx);
            }
            if (cleanStops.len() == 0 || cleanStops.top() != lastIdx)
                cleanStops.push(lastIdx);
            c.Stops = cleanStops;
        }
    }
    return ok;
};

// Same-layer hostilesAt during charge arrival: dive checks ground spearwalls at landing; air-to-air checks airborne ZoC only.
local origHostilesAt = M.hostilesAt;
M.hostilesAt = function( _actor )
{
    local c = this.Battle != null ? this.Battle.Charge : null;
    if (c == null || !("ChargeMode" in c) || (!F.anyAirborne() && c.ChargeMode == "ground"))
        return origHostilesAt.call(this, _actor);

    local expectAir = (c.ChargeMode == "air");
    local out = [], tile = _actor.getTile();
    for (local i = 0; i < 6; ++i)
    {
        if (!tile.hasNextTile(i))
            continue;
        local next = tile.getNextTile(i);
        if (!next.IsOccupiedByActor)
            continue;
        if (!expectAir && ::Math.abs(next.Level - tile.Level) > 1)
            continue;
        local e = next.getEntity();
        if (e != null && e.isAlive() && !e.isAlliedWith(_actor) && F.isAirborne(e) == expectAir)
            out.push(e);
    }
    return out;
};

// Dive landing Spearwall (2.00x) and Brace (1.60x) damage multipliers on rider & mount (§2.5 & §3.1 #5).
local origGetHitKind = ("getHitKind" in M) ? M.getHitKind : null;
if (origGetHitKind != null)
{
    M.getHitKind = function( _skill, _target = null )
    {
        local kind = origGetHitKind.call(this, _skill, _target);
        local c = this.Battle != null ? this.Battle.Charge : null;
        if (c != null && ("ChargeMode" in c) && c.ChargeMode == "dive" && _target != null && ::MSU.isEqual(c.Rider, _target))
        {
            if (kind == "spearwall")
                return "dive_spearwall";
            if (kind == "brace")
                return "dive_brace";
        }
        return kind;
    };
}

// Scale rider incoming hit damage on dive spearwall (2.00 / 1.70) and dive brace (1.60 / 1.35).
mod.hook("scripts/skills/racial/pale_mounted_racial", function(q)
{
    q.onBeforeDamageReceived = @(__original) function( _attacker, _skill, _hitInfo, _properties )
    {
        __original(_attacker, _skill, _hitInfo, _properties);
        local rider = this.getRider();
        local c = M.Battle != null ? M.Battle.Charge : null;
        if (rider != null && c != null && ("ChargeMode" in c) && c.ChargeMode == "dive" && ::MSU.isEqual(c.Rider, rider) && _attacker != null && !::MSU.isEqual(_attacker, rider))
        {
            local kind = ("getHitKind" in M) ? M.getHitKind(_skill, rider) : "normal";
            if (kind == "dive_spearwall" && M.SpearwallMult > 0.01)
                _properties.DamageReceivedTotalMult *= (F.DiveSpearwallMult / M.SpearwallMult);
            else if (kind == "dive_brace" && M.BraceMult > 0.01)
                _properties.DamageReceivedTotalMult *= (F.DiveBraceMult / M.BraceMult);

            // Crude Wyvern Barding: -15% damage from dive spearwall/brace (§3.3).
            local mState = M.getState(rider);
            local activeArmor = mState != null ? M.getActiveArmor(mState) : null;
            if (activeArmor != null && activeArmor.ID == "crude_wyvern_barding" && (kind == "dive_spearwall" || kind == "dive_brace"))
                _properties.DamageReceivedTotalMult *= 0.85;
        }
    };
});

// Touchdown on air-to-ground dive BEFORE landing spearwall (2.00x), brace (1.60x), and melee weapon strike resolve!
local origArriveCharge = M.arriveCharge;
M.arriveCharge = function( _charge )
{
    if (_charge != null && ("ChargeMode" in _charge) && _charge.ChargeMode == "dive"
        && _charge.Rider != null && !::MSU.isNull(_charge.Rider) && _charge.Rider.isAlive() && F.isAirborne(_charge.Rider))
    {
        F.landActor(_charge.Rider, "dive", null, 2);
    }
    return origArriveCharge.call(this, _charge);
};

if ("Content" in M && M.Content != null)
{
    local MC = M.Content;
    if ("arriveSpectralCharge" in MC)
    {
        local origArriveSpectral = MC.arriveSpectralCharge;
        MC.arriveSpectralCharge = function( _charge )
        {
            if (_charge != null && ("ChargeMode" in _charge) && _charge.ChargeMode == "dive"
                && _charge.Rider != null && !::MSU.isNull(_charge.Rider) && _charge.Rider.isAlive() && F.isAirborne(_charge.Rider))
            {
                F.landActor(_charge.Rider, "dive", null, 2);
            }
            return origArriveSpectral.call(this, _charge);
        };
    }
    if ("repelSpectralCharge" in MC)
    {
        local origRepelSpectral = MC.repelSpectralCharge;
        MC.repelSpectralCharge = function( _charge )
        {
            if (_charge == null || !("ChargeMode" in _charge) || (_charge.ChargeMode != "dive" && _charge.ChargeMode != "air"))
                return origRepelSpectral.call(this, _charge);
            _charge.Repelled = true;
            M.log(_charge.Rider, "的灵体俯冲被矛墙逼退，攻击作废");
            for (local i = _charge.Tiles.len() - 2; i >= 0; --i)
            {
                if (F.canHoverAt(_charge.Tiles[i], _charge.Rider))
                {
                    local dest = _charge.Tiles[i];
                    local rider = _charge.Rider, state = _charge.State;
                    rider.setCurrentMovementType(::Const.Tactical.MovementType.Default);
                    M.Battle.FreeMove = rider.getID();
                    state.OwnTeleport = true;
                    ::Tactical.getNavigator().teleport(rider, dest, function( _entity, _tag )
                    {
                        M.Battle.FreeMove = null;
                        state.OwnTeleport = false;
                        if (M.Battle.Charge == _charge)
                            M.endCharge(_charge);
                    }, null, false, 2.0);
                    return;
                }
            }
            M.endCharge(_charge);
        };
    }
}

// Safe repelCharge fallback: walk backwards along Tiles for the first F.canHoverAt(tile) so flyer never lands inside a wall/tree!
local origRepelCharge = M.repelCharge;
M.repelCharge = function( _charge, _index )
{
    if (_charge == null || !("ChargeMode" in _charge) || (_charge.ChargeMode != "dive" && _charge.ChargeMode != "air"))
        return origRepelCharge.call(this, _charge, _index);

    _charge.Repelled = true;
    this.log(_charge.Rider, "俯冲被矛墙逼退，冲势瓦解");
    for (local i = _index - 1; i >= 0; --i)
    {
        if (F.canHoverAt(_charge.Tiles[i], _charge.Rider))
            return this.teleportRider(_charge, _charge.Tiles[i], "endCharge");
    }
    this.endCharge(_charge);
};

// Relax distance-1 level check in M.isTargetFit during air-to-air charges (ground level diff up to 3).
local origIsTargetFit = M.isTargetFit;
M.isTargetFit = function( _charge )
{
    if (_charge != null && ("ChargeMode" in _charge) && _charge.ChargeMode == "air")
    {
        local target = _charge.Target;
        return !::MSU.isNull(target) && target.isAlive() && !target.isDying() && target.isPlacedOnMap()
            && target.getID() == _charge.TargetID && !target.isAlliedWith(_charge.Rider)
            && _charge.Rider.getTile().getDistanceTo(target.getTile()) == 1;
    }
    return origIsTargetFit.call(this, _charge);
};

// Preserve ChargeMode during ramCharge calculation and suppress terror morale on air/dive per §2.5.
local origRamCharge = M.ramCharge;
M.ramCharge = function( _charge )
{
    local prevMode = F.CurrentPlanMode;
    if (_charge != null && "ChargeMode" in _charge)
        F.CurrentPlanMode = _charge.ChargeMode;
    origRamCharge.call(this, _charge);
    F.CurrentPlanMode = prevMode;
};

local origApplyChargeEffects = M.applyChargeEffects;
M.applyChargeEffects = function( _charge )
{
    if (_charge == null || !F.isFlyingRider(_charge.Rider))
        return origApplyChargeEffects.call(this, _charge);

    local mode = ("ChargeMode" in _charge) ? _charge.ChargeMode : "ground";
    local rules = _charge.State.Family.Charge;
    if (mode == "ground")
    {
        // §2.5: Grounded flying mounts do NOT trigger airborne-only dive weapon bonus effects.
        local savedStagger = rules.Stagger, savedPush = rules.Push, savedChill = rules.Chill, savedArmorMult = rules.ArmorDamageMult;
        rules.Stagger = false;
        rules.Push = 0;
        rules.Chill = false;
        rules.ArmorDamageMult = 1.0;
        try { origApplyChargeEffects.call(this, _charge); }
        catch (e)
        {
            rules.Stagger = savedStagger;
            rules.Push = savedPush;
            rules.Chill = savedChill;
            rules.ArmorDamageMult = savedArmorMult;
            throw e;
        }
        rules.Stagger = savedStagger;
        rules.Push = savedPush;
        rules.Chill = savedChill;
        rules.ArmorDamageMult = savedArmorMult;
        return;
    }

    origApplyChargeEffects.call(this, _charge);
};

// Mandatory landing + 2-turn stance cooldown at the end of EVERY air-to-ground dive (hit, miss, or repelled; normal & spectral!).
local origEndCharge = M.endCharge;
M.endCharge = function( _charge )
{
    local rider = _charge != null ? _charge.Rider : null;
    local mode = (_charge != null && "ChargeMode" in _charge) ? _charge.ChargeMode : null;
    origEndCharge.call(this, _charge);

    if (rider != null && !::MSU.isNull(rider) && rider.isAlive() && !rider.isDying())
    {
        if (mode == "dive")
        {
            if (F.isAirborne(rider))
                F.landActor(rider, "dive", null, 2);
        }
        else if (mode == "air" && F.isAirborne(rider))
        {
            F.syncTileOccupationAndBush(rider);
            F.refreshAirborneVisibilityFor(rider);
        }
    }
};

// ───────────────────────── Lance Couched Bonus Cap (4 Tiles on Dive/Air) ─────────────────────────
mod.hook("scripts/skills/actives/pale_lance_thrust", function(q)
{
    q.onAnySkillUsed = @(__original) function( _skill, _targetEntity, _properties )
    {
        local c = M.Battle != null ? M.Battle.Charge : null;
        if (_skill == this && c != null && ("ChargeMode" in c) && (c.ChargeMode == "dive" || c.ChargeMode == "air") && c.Plan != null && c.Plan.Distance > 4)
        {
            local origDist = c.Plan.Distance;
            c.Plan.Distance = 4;
            __original(_skill, _targetEntity, _properties);
            c.Plan.Distance = origDist;
            return;
        }
        __original(_skill, _targetEntity, _properties);
    };
});

// ───────────────────────── Spectral Phase Charge 4-Quadrant Support (§2.5) ─────────────────────────
F.planAirborneSpectralCharge <- function( _actor, _targetTile, _origin = null )
{
    local plans = [];
    local state = M.getState(_actor);
    if (state == null || !state.Riding || state.Rider != "spectral" || state.Family.Charge == null || _targetTile == null || !_targetTile.IsOccupiedByActor)
        return plans;

    local target = _targetTile.getEntity();
    local attack = M.getChargeAttack(_actor);
    if (target == null || !target.isAlive() || !target.isAttackable() || target.isAlliedWith(_actor) || attack == null)
        return plans;

    local targetAir = this.isAirborne(target);
    local mode = targetAir ? "air" : "dive";
    if (mode == "dive" && !this.canDiveChargeThisTurn(_actor))
        return plans;

    local origin = _origin == null ? _actor.getTile() : _origin;
    local range = M.chargeRange(state, _actor);
    local distance = origin.getDistanceTo(_targetTile);
    if (distance > range + 1)
        return plans;

    local walkers = M.getPincerWalkers(_actor, target);
    local brace = mode == "dive" ? M.canBrace(target, _actor) : false;
    local maxLandingLvlDiff = mode == "air" ? 3 : 1;
    local passDmg = ::Math.max(1, M.floor(_actor.getCurrentProperties().getBravery() * 0.15).tointeger());
    local impactPct = M.hasPerk(_actor, "Hooves") ? 0.20 : 0.15;
    local soulImpact = ::Math.max(1, M.floor(_actor.getCurrentProperties().getBravery() * impactPct).tointeger());

    local prevMode = this.CurrentPlanMode;
    this.CurrentPlanMode = mode;
    for (local dir = 0; dir < 6; ++dir)
    {
        for (local length = ::Math.max(2, distance - 1); length <= ::Math.min(range, distance); ++length)
        {
            if (!origin.hasNextTile(dir) || origin.getNextTile(dir).getDistanceTo(_targetTile) > length)
                continue;
            local turns = [[-1, dir]];
            if (state.Family.Charge.Turn != "none")
                for (local at = state.Family.Charge.Turn == "last" ? length - 1 : 1; at < length; ++at)
                {
                    turns.push([at, (dir + 1) % 6]);
                    turns.push([at, (dir + 5) % 6]);
                }
            foreach (turn in turns)
            {
                // Air-to-air spectral can phase through up to 2 hostile AIRBORNE enemies (ignoring ground units);
                // Air-to-ground spectral dive phases over everything with 0 transit hits!
                local line = this.traceAirborneCharge(_actor, origin, dir, length, turn[0], turn[1], true);
                if (line == null)
                    continue;
                local landing = line.Path.top();
                if (landing.getDistanceTo(_targetTile) != 1 || ::Math.abs(landing.Level - _targetTile.Level) > maxLandingLvlDiff)
                    continue;
                local facing = (landing.getDirectionTo(_targetTile) - line.Dir + 6) % 6;
                if (facing != 0 && facing != 1 && facing != 5)
                    continue;

                local passedEnemies = [];
                if (mode == "air")
                {
                    local seen = {};
                    local tooMany = false;
                    for (local i = 0; i < length - 1; ++i)
                    {
                        local mt = line.Path[i];
                        if (!mt.IsOccupiedByActor)
                            continue;
                        local occ = mt.getEntity();
                        if (occ != null && occ.isAlive() && !occ.isDying() && !occ.isAlliedWith(_actor) && this.isAirborne(occ))
                        {
                            if (occ.getID() == target.getID() || (occ.getID() in seen))
                            {
                                tooMany = true;
                                break;
                            }
                            seen[occ.getID()] <- true;
                            passedEnemies.push(occ);
                            if (passedEnemies.len() > 2)
                            {
                                tooMany = true;
                                break;
                            }
                        }
                    }
                    if (tooMany)
                        continue;
                }

                local fState = F.getState(_actor);
                local prevStance = fState != null ? fState.Stance : null;
                local prevVis = attack.m.IsVisibleTileNeeded;
                local prevLvl = attack.m.MaxLevelDifference;
                attack.m.IsVisibleTileNeeded = false;
                if (mode == "air")
                    attack.m.MaxLevelDifference = 9;
                else if (mode == "dive" && fState != null)
                    fState.Stance = "grounded";
                local atkOk = false;
                try { atkOk = attack.onVerifyTarget(landing, _targetTile); }
                catch (eV2)
                {
                    if (fState != null && prevStance != null)
                        fState.Stance = prevStance;
                    attack.m.IsVisibleTileNeeded = prevVis;
                    attack.m.MaxLevelDifference = prevLvl;
                    throw eV2;
                }
                if (fState != null && prevStance != null)
                    fState.Stance = prevStance;
                attack.m.IsVisibleTileNeeded = prevVis;
                attack.m.MaxLevelDifference = prevLvl;
                if (!atkOk)
                    continue;

                local startled = mode == "dive" && M.isStartledAt(_actor, landing);
                local ramInput = M.ramInput(_actor, state, length, false, startled);
                ramInput.Weight = 0;
                ramInput.SaddleWeight = 0;
                ramInput.Range = range;
                ramInput.ChargeMode <- mode;
                local ram = M.ram(ramInput);
                local bonusDmg = ram.Distance + ram.Tier;
                local hazard = (mode == "dive" && !state.Family.Charge.IgnoreSpearwall) ? this.countLandingSpearwalls(_actor, landing, true) : 0;
                local pincerTier = M.getPincerTier(walkers, target, landing);
                local plan = {
                    Target = target, TargetTile = _targetTile, Landing = landing, Path = line.Path,
                    Distance = length, Turned = turn[0] >= 0, TurnAt = turn[0],
                    PassedEnemies = passedEnemies, PassDamage = mode == "dive" ? 0 : passDmg, SoulImpact = soulImpact,
                    WeaponBonus = bonusDmg, Startled = startled, Zones = 0, Hazard = hazard,
                    Brace = brace, Pincer = pincerTier > 0, PincerTier = pincerTier, Ram = ram,
                    Braced = { Distance = 0, Tier = 0, Weight = 0, Speed = 0, BaseTotal = 0, PincerTier = 0, PincerBonus = 0, Total = 0 },
                    Spectral = true, Score = 0
                };
                this.decorateChargePlan(_actor, state, plan, mode, true);
                plan.Score = (bonusDmg + soulImpact + passedEnemies.len() * passDmg) * 10
                    + (pincerTier == 2 ? 60 : (pincerTier == 1 ? 30 : 0)) - hazard * 200
                    - this.countSameLayerHostilesAtTile(_actor, landing, mode == "air") * 15 - length;
                plans.push(plan);
            }
        }
    }
    this.CurrentPlanMode = prevMode;
    plans.sort(@(_a, _b) _b.Score <=> _a.Score);
    return plans;
};

mod.hook("scripts/skills/actives/pale_mounted_charge", function(q)
{
    q.getMaxRange = @(__original) function()
    {
        if (this.isHidden())
            return this.m.MaxRange;
        local actor = this.getContainer().getActor();
        return M.chargeRange(this.getState(), actor) + 1;
    };

    q.getActionPointCost = @(__original) function()
    {
        local ap = __original();
        if (!this.isHidden() && this.m.SpectralPhase)
        {
            local actor = this.getContainer().getActor();
            // M.chargeCost already adds +1 AP for airborne riders!
            return ap;
        }
        return ap;
    };

    q.getPlans = @(__original) function( _targetTile, _origin = null )
    {
        if (!this.m.SpectralPhase || !F.isEnabled())
            return __original(_targetTile, _origin);

        local actor = this.getContainer().getActor();
        if (actor == null || _targetTile == null || !_targetTile.IsOccupiedByActor)
            return [];
        local target = _targetTile.getEntity();
        if (target == null)
            return [];

        if (F.isAirborne(actor))
            return F.planAirborneSpectralCharge(actor, _targetTile, _origin);

        // Grounded spectral rider: CANNOT target airborne units; filter any airborne enemies out of PassedEnemies!
        if (F.isAirborne(target))
            return [];
        local plans = __original(_targetTile, _origin);
        local state = this.getState();
        foreach (p in plans)
        {
            if ("PassedEnemies" in p && p.PassedEnemies != null && F.anyAirborne())
            {
                local groundOnly = [];
                foreach (pe in p.PassedEnemies)
                    if (pe != null && !F.isAirborne(pe))
                        groundOnly.push(pe);
                p.PassedEnemies = groundOnly;
            }
            F.decorateChargePlan(actor, state, p, "ground", true);
        }
        return plans;
    };

    q.onUse = @(__original) function( _user, _targetTile )
    {
        if (this.m.SpectralPhase && F.isAirborne(_user) && _targetTile != null && _targetTile.IsOccupiedByActor)
        {
            local target = _targetTile.getEntity();
            local mode = (target != null && F.isAirborne(target)) ? "air" : "dive";
            F.restoreBushTile(_user.getTile());
            local ok = __original(_user, _targetTile);
            if (ok && M.Battle != null && M.Battle.Charge != null)
            {
                M.Battle.Charge.ChargeMode <- mode;
                // Patch spectral repel safe hover tile check dynamically if repelled on dive.
                foreach (idx, t in M.Battle.Charge.Tiles)
                {
                    // Tiles[0] is origin, guaranteed F.canHoverAt; intermediate obstacle tiles won't pass canHoverAt.
                }
            }
            return ok;
        }
        return __original(_user, _targetTile);
    };
});

// ───────────────────────── Airborne Wheel About Obstacle Bypass (§2.5) ─────────────────────────
mod.hook("scripts/skills/actives/pale_wheel_about", function(q)
{
    q.onVerifyTarget = @(__original) function( _originTile, _targetTile )
    {
        local actor = this.getRider();
        if (actor == null || !F.isAirborne(actor))
            return __original(_originTile, _targetTile);

        if (_originTile == null || _targetTile == null)
            return false;
        if (actor.isPlayerControlled() && !_targetTile.IsVisibleForPlayer)
            return false;
        if (!F.canHoverAt(_targetTile) || ::Math.abs(_targetTile.Level - _originTile.Level) > 3)
            return false;
        // Destination cannot be adjacent to any hostile airborne ZoC actor.
        if (F.countSameLayerHostilesAtTile(actor, _targetTile, true) > 0 && _targetTile.hasZoneOfControlOtherThan(actor.getAlliedFactions()))
            return false;

        local distance = _originTile.getDistanceTo(_targetTile);
        local maxRange = this.getMaxRange();
        if (distance < 1 || distance > maxRange)
            return false;
        if (distance == 1)
            return true;
        if (distance != 2)
            return false;

        // 2-tile airborne wheel: middle tile only requires F.canFlyThrough (can vault walls, fences, trees, water, ground enemies!).
        for (local i = 0; i < 6; ++i)
        {
            if (!_originTile.hasNextTile(i))
                continue;
            local middle = _originTile.getNextTile(i);
            if (middle.getDistanceTo(_targetTile) == 1 && F.canFlyThrough(middle, actor, false))
                return true;
        }
        return false;
    };

    q.onUse = @(__original) function( _user, _targetTile )
    {
        local wasAir = F.isAirborne(_user);
        if (wasAir && _user.isPlacedOnMap())
            F.restoreBushTile(_user.getTile());
        local ok = __original(_user, _targetTile);
        if (ok && wasAir)
        {
            ::Time.scheduleEvent(::TimeUnit.Virtual, 150, function( _t )
            {
                if (_user != null && !::MSU.isNull(_user) && _user.isAlive())
                {
                    F.syncTileOccupationAndBush(_user);
                    F.refreshAirborneVisibilityFor(_user);
                }
            }, null);
        }
        return ok;
    };
});

// ───────────────────────── Solo Flyer Unified Beast Charge / Pounce (§2.5 & §3.2 #3) ─────────────────────────
F.getBeastPrimaryAttack <- function( _actor )
{
    _actor = unwrap(_actor);
    if (_actor == null)
        return null;
    local best = null;
    foreach (sk in _actor.getSkills().getAllSkillsOfType(::Const.SkillType.Active))
    {
        if (sk == null || sk.isGarbage() || sk.getID() == this.BeastChargeID || !sk.isAttack() || sk.isRanged())
            continue;
        if (sk.getMinRange() > 1)
            continue;
        if (best == null || sk.getActionPointCost() < best.getActionPointCost())
            best = sk;
    }
    return best;
};

F.getBeastChargeRange <- function( _actor )
{
    _actor = unwrap(_actor);
    if (_actor == null)
        return 3;
    if (this.isAirborne(_actor))
    {
        local wingPen = this.hasWingInjury(_actor) ? -1 : 0;
        return ::Math.max(2, 4 + wingPen);
    }
    return 3;
};

F.getBeastChargeCooldownLeft <- function( _actor )
{
    local least = ("isArenaChargeLocked" in M && M.isArenaChargeLocked()) ? 1 : 0;
    local st = this.getState(_actor);
    if (st == null || st.BeastChargeRound == null)
        return least;
    return ::Math.max(least, (st.BeastChargeRound + 2) - this.getRound());
};

F.getBeastChargeBlock <- function( _actor )
{
    _actor = unwrap(_actor);
    if (_actor == null || !this.isSoloFlyer(_actor))
        return "并非独立飞兽";
    if ("isArenaChargeLocked" in M && M.isArenaChargeLocked())
        return "竞技场第 1 回合禁止猛扑";
    local cd = this.getBeastChargeCooldownLeft(_actor);
    if (cd > 0)
        return "还需 " + cd + " 回合";
    local p = _actor.getCurrentProperties();
    if (p.IsRooted)
        return "被定身或套网";
    if (p.IsStunned)
        return "被击晕";
    if (_actor.isPlacedOnMap() && _actor.getTile().hasZoneOfControlOtherThan(_actor.getAlliedFactions()))
        return "已接战";
    return null;
};

F.calcBeastRamDamage <- function( _actor, _distance, _range, _mode, _braced = false, _pincerTier = 0 )
{
    local distTable = (_mode == "dive" || _mode == "air") ? this.AirChargeDistDamage : this.GroundedFlyerChargeDistDamage;
    local step = ::Math.min(_distance, distTable.len() - 1);
    local distVal = step >= 2 ? distTable[step] : 0;
    local bodyMass = this.getBodyPlusSelfWeight(_actor) * 3;
    local tierVal = ::Math.max(4, this.getSizeValue(_actor) * 2);
    local run = ::Math.min(_distance, ::Math.max(1, _range));
    local weightVal = (bodyMass * 35 * run) / (100 * ::Math.max(1, _range));
    local speedVal = (::Math.max(0, _actor.getInitiative()) * M.RamInitPct * run) / (100 * ::Math.max(1, _range));
    if (_braced)
    {
        distVal = 0;
        tierVal = 0;
        speedVal = 0;
        weightVal = weightVal / 2;
    }
    local famID = this.getFlyerFamilyID(_actor);
    local st = this.getState(_actor);
    local ramKey = (st != null && st.IsSoloFlyer && st.SoloKey != "") ? st.SoloKey : famID;
    local ramMult = _mode == "dive" ? this.getRamMult(ramKey, "dive") : (_mode == "air" ? 1.00 : ::Math.maxf(0.70, this.getRamMult(ramKey, "grounded")));
    local baseTotal = ::Math.max(0, ::Math.round((distVal + tierVal + weightVal + speedVal) * ramMult).tointeger());
    local pMult = (!_braced && _pincerTier == 2) ? 1.50 : ((!_braced && _pincerTier == 1) ? 1.25 : 1.0);
    local total = pMult > 1.0 ? M.floor(baseTotal * pMult).tointeger() : baseTotal;
    return {
        Distance = distVal,
        Tier = tierVal,
        Weight = weightVal,
        Speed = speedVal,
        BaseTotal = baseTotal,
        PincerTier = _braced ? 0 : _pincerTier,
        PincerBonus = total - baseTotal,
        Total = total
    };
};

F.planBeastCharge <- function( _actor, _targetTile, _origin = null )
{
    local plans = [];
    _actor = unwrap(_actor);
    if (_actor == null || !this.isSoloFlyer(_actor) || _targetTile == null || !_targetTile.IsOccupiedByActor)
        return plans;
    local target = _targetTile.getEntity();
    if (target == null || !target.isAlive() || !target.isAttackable() || target.isAlliedWith(_actor))
        return plans;

    local userAir = this.isAirborne(_actor);
    local targetAir = this.isAirborne(target);
    if (!userAir && targetAir)
        return plans;
    local mode = !userAir ? "ground" : (targetAir ? "air" : "dive");
    if (mode == "dive" && !this.canDiveChargeThisTurn(_actor))
        return plans;

    local origin = _origin == null ? _actor.getTile() : _origin;
    local range = this.getBeastChargeRange(_actor);
    local distance = origin.getDistanceTo(_targetTile);
    if (distance > range + 1)
        return plans;

    local walkers = M.getPincerWalkers(_actor, target);
    local brace = (mode != "air") ? M.canBrace(target, _actor) : false;
    local maxLandingLvlDiff = mode == "air" ? 3 : 1;
    local dummyFamily = { Charge = { Forest = true, Swamp = true, Turn = "any", TurnDowngrades = true } };

    for (local dir = 0; dir < 6; ++dir)
    {
        for (local length = ::Math.max(2, distance - 1); length <= ::Math.min(range, distance); ++length)
        {
            if (!origin.hasNextTile(dir) || origin.getNextTile(dir).getDistanceTo(_targetTile) > length)
                continue;
            local turns = [[-1, dir]];
            for (local at = 1; at < length; ++at)
            {
                turns.push([at, (dir + 1) % 6]);
                turns.push([at, (dir + 5) % 6]);
            }
            foreach (turn in turns)
            {
                local line = mode == "ground"
                    ? this.traceGroundChargeWithPassUnder(_actor, dummyFamily, origin, dir, length, turn[0], turn[1])
                    : this.traceAirborneCharge(_actor, origin, dir, length, turn[0], turn[1], false);
                if (line == null)
                    continue;
                local landing = line.Path.top();
                if (landing.getDistanceTo(_targetTile) != 1 || ::Math.abs(landing.Level - _targetTile.Level) > maxLandingLvlDiff)
                    continue;
                local facing = (landing.getDirectionTo(_targetTile) - line.Dir + 6) % 6;
                if (facing != 0 && facing != 1 && facing != 5)
                    continue;

                local zones = 0;
                if (mode == "ground")
                {
                    local allies = _actor.getAlliedFactions();
                    for (local i = 0; i < length - 1; ++i)
                        if (line.Path[i].getZoneOfControlCountOtherThan(allies) > 0)
                            ++zones;
                    if (zones > 0)
                        continue;
                }
                else if (mode == "air")
                {
                    for (local i = 0; i < length - 1; ++i)
                        if (this.countSameLayerHostilesAtTile(_actor, line.Path[i], true) > 0)
                            ++zones;
                    if (zones > 0)
                        continue;
                }

                local pincerTier = M.getPincerTier(walkers, target, landing);
                local hazard = (mode != "air") ? this.countLandingSpearwalls(_actor, landing, true) : 0;
                local effDist = ::Math.max(2, length - (turn[0] >= 0 ? 1 : 0));
                local ram = this.calcBeastRamDamage(_actor, effDist, range, mode, false, pincerTier);
                local bracedRam = this.calcBeastRamDamage(_actor, effDist, range, mode, true, 0);
                local plan = {
                    Target = target, TargetTile = _targetTile, Landing = landing, Path = line.Path, Distance = length,
                    Turned = turn[0] >= 0, TurnAt = turn[0], Startled = false, Zones = zones, Hazard = hazard,
                    Brace = brace, Pincer = pincerTier > 0, PincerTier = pincerTier, Ram = ram, Braced = bracedRam, Score = 0
                };
                this.decorateChargePlan(_actor, null, plan, mode, false);
                plan.Score = ram.Total * 10 + (pincerTier == 2 ? 60 : (pincerTier == 1 ? 30 : 0))
                    - hazard * 180 - this.countSameLayerHostilesAtTile(_actor, landing, mode == "air") * 15 - length;
                plans.push(plan);
            }
        }
    }
    plans.sort(@(_a, _b) _b.Score <=> _a.Score);
    return plans;
};

F.getBeastChargeHitchance <- function( _actor, _targetEntity, _plan = null )
{
    _actor = unwrap(_actor);
    _targetEntity = unwrap(_targetEntity);
    if (_actor == null || _targetEntity == null || !_targetEntity.isAttackable())
        return 0;
    local atk = this.getBeastPrimaryAttack(_actor);
    if (atk != null)
    {
        try { return atk.getHitchance(_targetEntity); } catch (e) {}
    }
    local ms = _actor.getCurrentProperties().getMeleeSkill();
    local md = _targetEntity.getCurrentProperties().getMeleeDefense();
    return ::Math.max(5, ::Math.min(95, ms - md));
};

F.startBeastCharge <- function( _skill, _beast, _plan )
{
    _beast = unwrap(_beast);
    if (_beast == null || _plan == null || !_beast.isAlive() || !_beast.isPlacedOnMap())
        return false;

    local st = this.ensureState(_beast);
    local round = this.getRound();
    st.BeastChargeRound = round;
    st.NoMeleeTurns = 0;

    local mode = ("ChargeMode" in _plan) ? _plan.ChargeMode : (this.isAirborne(_beast) ? (this.isAirborne(_plan.Target) ? "air" : "dive") : "ground");
    local origin = _beast.getTile();
    local tiles = [origin];
    foreach (t in _plan.Path)
        tiles.push(t);

    if (mode == "dive" || mode == "air")
    {
        this.restoreBushTile(origin);
        this.fire("dive_start", { Actor = _beast, Target = _plan.Target, Plan = _plan });
    }

    local container = _beast.getSkills();
    container.setBusy(true);
    _beast.setCurrentMovementType(::Const.Tactical.MovementType.Default);
    if (M.Battle != null)
        M.Battle.FreeMove = _beast.getID();

    ::Tactical.getNavigator().teleport(_beast, _plan.Landing, function( _entity, _tag )
    {
        if (M.Battle != null)
            M.Battle.FreeMove = null;
        F.resolveBeastChargeLanding(_skill, _entity, _plan, tiles, mode);
    }, null, false, 2.2);
    return true;
};

F.resolveBeastChargeLanding <- function( _skill, _beast, _plan, _tiles, _mode )
{
    _beast = unwrap(_beast);
    if (_beast == null)
        return;
    local container = _beast.getSkills();
    local target = _plan.Target;

    local finishBeast = function()
    {
        F.CurrentSoloDiveReaction = null;
        if (_beast != null && !::MSU.isNull(_beast) && _beast.isAlive())
        {
            if (_mode == "dive" && F.isAirborne(_beast))
                F.landActor(_beast, "dive", null, 2);
            else if (_mode == "air" && F.isAirborne(_beast))
            {
                F.syncTileOccupationAndBush(_beast);
                F.refreshAirborneVisibilityFor(_beast);
            }
            _beast.getSkills().update();
            _beast.setDirty(true);
        }
        if (container != null && !::MSU.isNull(container))
            container.setBusy(false);
    };

    if (!_beast.isAlive() || _beast.isDying() || !_beast.isPlacedOnMap())
    {
        finishBeast();
        return;
    }

    // Touchdown at landing tile before landing spearwall (2.00x), brace (1.60x), and claw/bite melee strike resolve!
    if (_mode == "dive" && F.isAirborne(_beast))
        F.landActor(_beast, "dive", null, 2);

    // 1. Check landing spearwalls when ending on ground (ground or dive).
    if (_mode != "air")
    {
        local myTile = _beast.getTile();
        for (local d = 0; d < 6; ++d)
        {
            if (!myTile.hasNextTile(d))
                continue;
            local nt = myTile.getNextTile(d);
            if (!nt.IsOccupiedByActor || ::Math.abs(nt.Level - myTile.Level) > 1)
                continue;
            local enemy = nt.getEntity();
            if (enemy == null || !enemy.isAlive() || enemy.isAlliedWith(_beast) || F.isAirborne(enemy))
                continue;
            if (!enemy.getSkills().hasSkill("effects.spearwall") || !enemy.onMovementInZoneOfControl(_beast, true))
                continue;
            local prevReact = F.CurrentSoloDiveReaction;
            if (_mode == "dive")
                F.CurrentSoloDiveReaction = { Beast = _beast, Kind = "spearwall" };
            local isHit = false;
            try { isHit = enemy.onAttackOfOpportunity(_beast, true); }
            catch (eSW) { F.CurrentSoloDiveReaction = prevReact; throw eSW; }
            F.CurrentSoloDiveReaction = prevReact;
            if (!_beast.isAlive() || _beast.isDying())
            {
                finishBeast();
                return;
            }
            if (isHit && !_beast.getCurrentProperties().IsImmuneToKnockBackAndGrab)
            {
                // Repelled: retreat to nearest valid hover/stand tile along incoming path (origin guaranteed), then finish!
                for (local i = _tiles.len() - 2; i >= 0; --i)
                {
                    if (F.canHoverAt(_tiles[i], _beast))
                    {
                        ::Tactical.getNavigator().teleport(_beast, _tiles[i], function( _e, _t ) { finishBeast(); }, null, false, 2.0);
                        return;
                    }
                }
                finishBeast();
                return;
            }
        }
    }

    if (target == null || ::MSU.isNull(target) || !target.isAlive() || target.isDying() || !target.isPlacedOnMap()
        || _beast.getTile().getDistanceTo(target.getTile()) != 1)
    {
        finishBeast();
        return;
    }

    // 2. Check target spear/polearm Brace on ground/dive.
    local braced = false;
    if (_mode != "air" && M.canBrace(target, _beast))
    {
        local bSk = M.getBraceSkill(target);
        if (bSk != null)
        {
            local prevReact2 = F.CurrentSoloDiveReaction;
            if (_mode == "dive")
                F.CurrentSoloDiveReaction = { Beast = _beast, Kind = "brace" };
            local hitBrace = false;
            try { hitBrace = bSk.useForFree(_beast.getTile()); }
            catch (eBR) { F.CurrentSoloDiveReaction = prevReact2; throw eBR; }
            F.CurrentSoloDiveReaction = prevReact2;
            if (hitBrace)
                braced = true;
        }
        if (!_beast.isAlive() || _beast.isDying())
        {
            finishBeast();
            return;
        }
    }

    // 3. Ram impact stage (100% hit to body).
    local ram = braced ? _plan.Braced : _plan.Ram;
    if (ram != null && ram.Total > 0 && target.isAlive())
    {
        ::Tactical.getShaker().shake(target, _beast.getTile(), 3);
        local hit = M.makeHit(ram.Total, 0.25);
        hit.Injuries = ::Const.Injury.BluntBody;
        hit.InjuryThresholdMult = 1.0;
        target.onDamageReceived(_beast, _skill, hit);
    }

    // 4. Free natural primary melee claw/bite strike (or built-in claw fallback for minimal test dummies).
    if (_beast.isAlive() && !_beast.isDying() && target.isAlive() && !target.isDying())
    {
        local atk = F.getBeastPrimaryAttack(_beast);
        if (atk != null)
        {
            atk.useForFree(target.getTile());
        }
        else if (_skill != null)
        {
            _skill.attackEntity(_beast, target);
        }
    }

    // Gargoyle airborne pounce 45% 1T stun (§6.3).
    local st = F.getState(_beast);
    if (st != null && st.SoloKey == "bp_gargoyle" && (_mode == "dive" || _mode == "air")
        && target.isAlive() && !target.getCurrentProperties().IsImmuneToStun && ::Math.rand(1, 100) <= 45)
    {
        target.getSkills().add(::new("scripts/skills/effects/stunned_effect"));
    }

    finishBeast();
};
