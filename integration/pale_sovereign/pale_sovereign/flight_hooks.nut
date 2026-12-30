// Pale Sovereign V4.0 Flight Lifecycle & Cross-System Interaction Hooks (Late Queue).
// Implements §2.1–§2.9.5: tile-level ZoC isolation, teleport step backfilling, Raise Dead flying mount support,
// battle-start/unleash/coffin airborne lifecycle, hover upkeep & forced landing, Wingspan Exposure,
// bidirectional LOS & same-layer scatter, air-to-air level-independent melee & surrounding,
// net/web ranged hit roll & crash fall, head-vs-body stun aloft, Alp sleep crash, and flaming arrows.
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

local enumeratedDirs = {};
local scriptExists = function( _path )
{
    if (typeof _path != "string" || _path == "")
        return false;
    local slashIdx = -1;
    for (local i = _path.len() - 1; i >= 0; --i)
    {
        if (_path.slice(i, i + 1) == "/")
        {
            slashIdx = i;
            break;
        }
    }
    if (slashIdx <= 0)
        return false;
    local dir = _path.slice(0, slashIdx);
    if (!(dir in enumeratedDirs))
    {
        local set = {};
        local files = null;
        try { files = ::IO.enumerateFiles(dir); } catch (e) { files = null; }
        if (files != null)
            foreach (f in files)
                set[f] <- true;
        enumeratedDirs[dir] <- set;
    }
    return _path in enumeratedDirs[dir];
};

local hookIfExists = function( _path, _fn )
{
    if (scriptExists(_path))
        mod.hook(_path, _fn);
};

// 1. Register flight MSU settings on the "Mounts" page (after mounts_ui has created the page).
F.registerSettings();

F.InBackfillSteps <- false;
F.PetBattleStates <- {};
F.NextPetBattleKey <- 1;

F.getPetBattleKey <- function( _item, _create = true )
{
    local it = unwrap(_item);
    if (it == null)
        return "";
    local curKey = "";
    try { curKey = it.m.PaleFlightPetKey; } catch (e0) { curKey = ""; }
    if (curKey == null || curKey == "")
    {
        if (!_create) return "";
        try
        {
            it.m.PaleFlightPetKey <- "pfpet-" + (this.NextPetBattleKey++);
            curKey = it.m.PaleFlightPetKey;
        }
        catch (e1) { return ""; }
    }
    return curKey;
};

// Stamp unified SizeClass onto all 63 registered mounts (37 ground + 26 flying, including hellwolf_king = 7)
// and ensure any undead mount registered after mount_modules/undead_mount_{fire,holy}.nut automatically receives FireLossMult/HolyMountMult.
foreach (existMid, existDef in M.Mounts)
{
    if (!("SizeClass" in existDef) || existDef.SizeClass == null || (existMid in F.MountSizeOverrides))
        existDef.SizeClass <- F.getMountSizeValue(existMid);
}

if ("registerMount" in M)
{
    local origRegisterMount = M.registerMount;
    M.registerMount = function( _id, _def )
    {
        local ret = origRegisterMount.call(this, _id, _def);
        if (_id in this.Mounts)
        {
            local def = this.Mounts[_id];
            if (!("SizeClass" in def) || def.SizeClass == null)
                def.SizeClass <- F.getMountSizeValue(_id);
            if (def.Undead)
            {
                local fireMult = ("UndeadFireMult" in this) ? this.UndeadFireMult : 1.5;
                local fireproof = (("FireproofMounts" in this) && (_id in this.FireproofMounts)) || _id == "ash_vulture";
                if (!fireproof)
                {
                    def.FireLossMult = fireMult;
                    local fireLine = "易燃：坐骑火焰抗性 −" + ::Math.round((fireMult - 1.0) * 100) + "%";
                    if (def.TraitText.find(fireLine) == null)
                        def.TraitText.push(fireLine);
                }
            }
        }
        return ret;
    };
}

// ───────────────────────── §2.9.5 ③ Raise Dead Flying Mount Support ─────────────────────────
if ("Raise" in M && M.Raise != null)
{
    local R = M.Raise;
    local flyingRaiseMap = {
        cave_bat = "vampiric_bat_mount",
        sky_hunter_bat = "vampiric_bat_mount",
        desert_eagle = "undead_eagle",
        tamed_eagle = "undead_eagle",
        frost_eagle_mount = "undead_eagle",
        golden_eagle = "bone_eagle",
        carrion_vulture = "ash_vulture",
        pegasus = "undead_pegasus",
        royal_pegasus = "bone_pegasus",
        wyvern_young = "undead_wyvern_young",
        wyvern_tamed = "undead_wyvern",
        tamed_gryphon = "undead_gryphon",
        royal_gryphon = "dread_gryphon"
    };
    foreach (k, v in flyingRaiseMap)
        R.LivingToUndead[k] <- v;

    // Cap raised temporary mount durability at min(origDurMax, undeadDurMax) * 45%, and force grounded stance with 0 cooldown.
    local origPreviewRaise = R.previewRaise;
    R.previewRaise = function( _user, _tile, _isSoulBind = false )
    {
        local out = origPreviewRaise.call(this, _user, _tile, _isSoulBind);
        if (out != null && out.Valid && out.Mounted)
        {
            local pair = this.getEligiblePair(_user, _tile);
            if (pair != null && ("OrigMountID" in pair) && (pair.OrigMountID in M.Mounts) && ("RaisedMountID" in pair) && (pair.RaisedMountID in M.Mounts))
            {
                local isChamp = "MountChamp" in pair && pair.MountChamp;
                local origMax = M.maxDurabilityOf(pair.OrigMountID, false, isChamp, pair);
                local undeadMax = M.maxDurabilityOf(pair.RaisedMountID, false, isChamp, pair);
                local cappedMax = ::Math.min(origMax, undeadMax);
                out.MountDurMax = cappedMax;
                out.MountDur = ::Math.max(1, M.floor(cappedMax * this.MountRaisePct).tointeger());
            }
        }
        return out;
    };

    local origAttachRaisedTempMount = R.attachRaisedTempMount;
    R.attachRaisedTempMount = function( _entity, _pair, _entry = null )
    {
        local ok = origAttachRaisedTempMount.call(this, _entity, _pair, _entry);
        if (ok && _entity != null && _pair != null)
        {
            local ent = unwrap(_entity);
            local mState = M.getState(ent);
            if (mState != null && ("OrigMountID" in _pair) && (_pair.OrigMountID in M.Mounts) && ("RaisedMountID" in _pair) && (_pair.RaisedMountID in M.Mounts))
            {
                local isChamp = "MountChamp" in _pair && _pair.MountChamp;
                local origMax = M.maxDurabilityOf(_pair.OrigMountID, false, isChamp, _pair);
                local undeadMax = M.maxDurabilityOf(_pair.RaisedMountID, false, isChamp, _pair);
                local cappedMax = ::Math.min(origMax, undeadMax);
                mState.Record.DurMax = cappedMax;
                mState.Record.Dur = ::Math.max(1, M.floor(cappedMax * this.MountRaisePct).tointeger());
            }
            F.initializeRevivedFlyer(ent);
        }
        return ok;
    };
}

// Eternal Guards are spawned as new pet entities. They bypass the normal
// resurrection callback, so finish initialization after the owner restores HP.
if ("BGP" in ::getroottable() && "Champion" in ::BGP && "reviveFromData" in ::BGP.Champion)
{
    local originalRevive = ::BGP.Champion.reviveFromData;
    ::BGP.Champion.reviveFromData = function( _user, _corpseTile, _spawnTile, _data, _hasCorpse )
    {
        local entity = originalRevive.call(this, _user, _corpseTile, _spawnTile, _data, _hasCorpse);
        F.initializeRevivedFlyer(entity);
        return entity;
    };
}

// Both independent flyers and mounted coffins can leave the map. Keep their
// battle state separate from permanent item data and from the rider's fatigue.
local snapshotPetFlight = function( _actor, _flight, _mount = null )
{
    return {
        Stance = _flight.Stance,
        StanceCooldownUntil = _flight.StanceCooldownUntil,
        LastUpkeepRound = _flight.LastUpkeepRound,
        WingInjured = F.hasWingInjury(_actor),
        ScavengeUses = _flight.ScavengeUses,
        MountFat = _mount == null ? 0 : _mount.MountFat,
        Fatigue = _actor.getFatigue(),
        Hitpoints = _actor.getHitpoints(),
        HitpointsMax = _actor.getHitpointsMax()
    };
};

local resumePetFlight = function( _actor, _prior, _mount = null )
{
    F.grantFlightSkills(_actor);
    local st = F.ensureState(_actor);
    if (_prior != null)
    {
        st.StanceCooldownUntil = _prior.StanceCooldownUntil;
        st.ScavengeUses = _prior.ScavengeUses;
        if ("LastUpkeepRound" in _prior) st.LastUpkeepRound = _prior.LastUpkeepRound;
        if ("Fatigue" in _prior)
            _actor.setFatigue(::Math.min(_actor.getFatigueMax(), _prior.Fatigue));
        if (_mount != null)
            _mount.MountFat = ::Math.max(0, ::Math.min(_mount.MountFatMax, _prior.MountFat));
        // The AC item keeps rounded percent wounds. A same-battle recall must
        // not heal, compound wounds or slide past the wing injury threshold.
        else if ("Hitpoints" in _prior && _prior.Hitpoints > 0 && _prior.HitpointsMax == _actor.getHitpointsMax())
            _actor.setHitpoints(_prior.Hitpoints);
    }
    local grounded = !F.isEnabled() || F.refreshWingInjury(_actor, true)
        || (_mount != null && "Overweight" in _mount && _mount.Overweight)
        || (_prior != null && _prior.Stance == "grounded" && F.getRound() < _prior.StanceCooldownUntil);
    if (grounded)
        F.landActor(_actor, "reset", null, 0);
    else if (!F.isAirborne(_actor))
        F.enterAirborne(_actor, { Instant = true, IsTakeOff = false, CooldownTurns = 0, Reason = "unleash" });
    else
        F.syncTileOccupationAndBush(_actor);
    return st;
};

// ───────────────────────── Coffin Pet BattleState Persistence (§2.3 & §2.4) ─────────────────────────
if ("Coffins" in M && M.Coffins != null)
{
    local C = M.Coffins;
    local origSyncBack = C.syncBackFromEntity;
    C.syncBackFromEntity = function( _entity, _reason = "sync" )
    {
        local ent = unwrap(_entity);
        local mState = ent != null ? M.getState(ent) : null;
        local fState = ent != null ? F.getState(ent) : null;
        local savedFlight = null;
        local key = (mState != null && "CoffinKey" in mState) ? mState.CoffinKey : "";
        if (mState != null && fState != null && key != "" && F.isFlyingRider(ent))
            savedFlight = snapshotPetFlight(ent, fState, mState);
        local ok = origSyncBack.call(this, _entity, _reason);
        if (savedFlight != null && key != "" && key in this.BattleStates)
            this.BattleStates[key].FlightState <- savedFlight;
        return ok;
    };

    local origAttachCoffin = C.attachCoffinMount;
    C.attachCoffinMount = function( _entity, _petItem )
    {
        local key = _petItem != null ? this.getCoffinKey(_petItem) : "";
        local priorBS = (key != "" && key in this.BattleStates && "FlightState" in this.BattleStates[key])
            ? this.BattleStates[key].FlightState
            : null;
        local mState = origAttachCoffin.call(this, _entity, _petItem);
        local ent = unwrap(_entity);
        if (mState != null && ent != null && F.isFlyingRider(ent))
        {
            local fState = resumePetFlight(ent, priorBS, mState);
            if (key != "" && key in this.BattleStates)
                this.BattleStates[key].FlightState <- snapshotPetFlight(ent, fState, mState);
        }
        return mState;
    };
}

// ───────────────────────── Mount Table Wrappers (Fatigue, Step, Surround, Startle, Split, Dismount) ─────────────────────────
local origRecoverMountFat = M.recoverMountFatigue;
M.recoverMountFatigue = function( _actor )
{
    if (F.isAirborne(_actor))
        return;
    return origRecoverMountFat.call(this, _actor);
};

local origHalveMountFat = M.halveMountFatigue;
M.halveMountFatigue = function( _actor )
{
    if (F.isAirborne(_actor))
        return;
    return origHalveMountFat.call(this, _actor);
};

// Raptor family airborne steady-shot: moved Jolt is -15% aloft (falls back to grounded Family.Jolt -20% when grounded).
local origGetShotJolt = M.getShotJolt;
M.getShotJolt = function( _state, rider=null )
{
    if (rider==null && _state!=null && "Riding" in _state && _state.Riding) rider=F.findRiderOfMountState(_state);
    if (_state!=null && "Riding" in _state && _state.Riding && _state.Turn.Moved && _state.Family.ID=="raptor" && rider!=null && F.isAirborne(rider))
        return this.Traits.jolt(_state.Record,_state.Family,true,true) + this.oldSaddle(rider);
    return origGetShotJolt.call(this,_state,rider);
};

local origCalcStepMountFat = M.calcStepMountFatigue;
M.calcStepMountFatigue = function( _actor, _tile, _levelDifference = 0, details=null )
{
    if (F.InBackfillSteps)
        return 0;
    local raw=F.isAirborne(_actor)?F.AirborneFatigueCosts[0]:origCalcStepMountFat.call(this, _actor, _tile, _levelDifference);
    return this.Traits.step(_actor,this.getState(_actor),_tile,raw,details);
};

// Same-layer countAdjacentEnemies: isolates airborne riders from ground bogging & ground wheel-about lock.
local origCountAdjEnemies = M.countAdjacentEnemies;
M.countAdjacentEnemies = function( _actor )
{
    if (!F.anyAirborne())
        return origCountAdjEnemies.call(this, _actor);
    _actor = unwrap(_actor);
    if (_actor == null || !_actor.isPlacedOnMap())
        return 0;
    local myAir = F.isAirborne(_actor);
    local tile = _actor.getTile(), count = 0;
    for (local i = 0; i < 6; ++i)
    {
        if (!tile.hasNextTile(i))
            continue;
        local next = tile.getNextTile(i);
        if (!next.IsOccupiedByActor)
            continue;
        if (!myAir && ::Math.abs(next.Level - tile.Level) > 1)
            continue;
        local other = next.getEntity();
        if (other != null && other.isAlive() && !other.isDying() && !other.isAlliedWith(_actor) && F.isAirborne(other) == myAir)
            ++count;
    }
    return count;
};

// Airborne pegasus is immune to camel StartlesHorses while aloft; landing within 2 tiles triggers normally (§2.8).
local origIsStartled = M.isStartled;
M.isStartled = function( _actor )
{
    if (F.isAirborne(_actor))
        return false;
    return origIsStartled.call(this, _actor);
};

local origIsStartledAt = M.isStartledAt;
M.isStartledAt = function( _actor, _tile )
{
    if (!this.Battle.HasStartler)
        return false;
    if (!F.anyAirborne())
        return origIsStartledAt.call(this, _actor, _tile);
    // Only grounded camels project startle onto grounded tiles.
    foreach (faction in ::Tactical.Entities.getAllInstances())
        foreach (other in faction)
        {
            if (!this.isMounted(other) || !other.isPlacedOnMap() || other.isAlliedWith(_actor) || F.isAirborne(other))
                continue;
            if (this.getState(other).Family.StartlesHorses && other.getTile().getDistanceTo(_tile) <= 2)
                return true;
        }
    return false;
};

// Airborne mount destruction -> 100% Full crash fall to rider (unless SuppressDismountFall is set during 50/50 crash).
// Precompute preFallFull BEFORE origDismount detaches the mount & saddle so Full = 24 + 2*W retains the rider's mounted W!
local origDismount = M.dismount;
M.dismount = function( _actor, _reason = "destroyed" )
{
    local wasAirborne = F.isAirborne(_actor);
    local fState = F.getState(_actor);
    local suppress = fState != null && fState.SuppressDismountFall;
    local preFallFull = (wasAirborne && _reason == "destroyed" && !suppress && _actor != null && _actor.isAlive())
        ? F.calcFullFallDamage(_actor)
        : null;
    local ret = origDismount.call(this, _actor, _reason);
    if (wasAirborne)
    {
        if (_reason == "destroyed" && !suppress && _actor != null && _actor.isAlive())
            F.crashLand(_actor, "destroyed", null, preFallFull);
        else
            F.landActor(_actor, "dismount", null, 0);
    }
    return ret;
};

// Re-entrant helper to temporarily hide cross-layer tiles from C++ TacticalTile.IsOccupiedByActor getter.
local withHiddenOccupiedTiles = function( _tiles, _fn )
{
    if (_tiles == null || _tiles.len() == 0)
        return _fn();
    local added = [];
    foreach (t in _tiles)
    {
        if (t != null && !(t.ID in F.HiddenOccupiedTiles))
        {
            F.HiddenOccupiedTiles[t.ID] <- true;
            added.push(t.ID);
        }
    }
    local ret = null;
    try
    {
        ret = _fn();
    }
    catch (e)
    {
        foreach (id in added)
            if (id in F.HiddenOccupiedTiles)
                delete F.HiddenOccupiedTiles[id];
        throw e;
    }
    foreach (id in added)
        if (id in F.HiddenOccupiedTiles)
            delete F.HiddenOccupiedTiles[id];
    return ret;
};

// The tactical state is a WeakTableRef. The native fire helper creates persistent
// terrain and can also hit its occupant immediately, including a flyer above it.
F.igniteGround <- function( _tile, _user )
{
    if (_tile == null || _user == null)
        return;
    local state = unwrap(::Tactical.State);
    if (state == null)
        return;
    local aloft = _tile.IsOccupiedByActor && F.isAirborne(_tile.getEntity());
    state.spawnFireOnTile(_tile, _user.isPlayerControlled(), !aloft);
    if (_tile.Properties.Effect!=null && _tile.Properties.Effect.Type=="fire")
        _tile.Properties.Effect.FHOwner <- _user.weakref();
};

// ───────────────────────── §2.9.5 ① Tile-Level ZoC & IsOccupiedByActor Override (::TacticalTile) ─────────────────────────
if ("TacticalTile" in ::getroottable())
{
    local origIsOccupiedByActor = ::TacticalTile.__getTable.IsOccupiedByActor;
    ::TacticalTile.__getTable.IsOccupiedByActor <- {
        function IsOccupiedByActor()
        {
            if (F.HiddenOccupiedTiles.len() > 0 && (this.ID in F.HiddenOccupiedTiles))
                return false;
            return origIsOccupiedByActor();
        }
    }.IsOccupiedByActor;
    local factionMatchesOtherThan = function( _eFaction, _filter )
    {
        if (typeof _filter == "array")
            return _filter.find(_eFaction) == null;
        return _eFaction != _filter;
    };

    local countAirborneZoCAtTile = function( _tile, _filter, _isOtherThan )
    {
        local count = 0;
        for (local d = 0; d < 6; ++d)
        {
            if (!_tile.hasNextTile(d))
                continue;
            local nt = _tile.getNextTile(d);
            if (!nt.IsOccupiedByActor)
                continue;
            local e = nt.getEntity();
            if (e == null || ::MSU.isNull(e) || !e.isAlive() || !F.isAirborne(e))
                continue;
            if (!e.hasZoneOfControl() || e.getSkills().hasSkill(F.RiderStunnedAloftID))
                continue;
            local ef = e.getFaction();
            local match = _isOtherThan ? factionMatchesOtherThan(ef, _filter) : (ef == _filter);
            if (match)
                ++count;
        }
        return count;
    };

    local shouldQueryAirborneZoC = function( _tile )
    {
        if (!F.anyAirborne())
            return false;
        if (_tile.IsOccupiedByActor)
            return F.isAirborne(_tile.getEntity());
        local active = null;
        try { active = ::Tactical.TurnSequenceBar.getActiveEntity(); } catch (e) { active = null; }
        return active != null && F.isAirborne(active);
    };

    local origHasZoCOtherThan = ::TacticalTile.hasZoneOfControlOtherThan;
    ::TacticalTile.hasZoneOfControlOtherThan <- function( _faction )
    {
        if (!shouldQueryAirborneZoC(this))
            return origHasZoCOtherThan.call(this, _faction);
        return countAirborneZoCAtTile(this, _faction, true) > 0;
    };

    local origGetZoCCountOtherThan = ::TacticalTile.getZoneOfControlCountOtherThan;
    ::TacticalTile.getZoneOfControlCountOtherThan <- function( _faction )
    {
        if (!shouldQueryAirborneZoC(this))
            return origGetZoCCountOtherThan.call(this, _faction);
        return countAirborneZoCAtTile(this, _faction, true);
    };

    local origGetZoCCount = ::TacticalTile.getZoneOfControlCount;
    ::TacticalTile.getZoneOfControlCount <- function( _faction )
    {
        if (!shouldQueryAirborneZoC(this))
            return origGetZoCCount.call(this, _faction);
        return countAirborneZoCAtTile(this, _faction, false);
    };

    // Probe A (§2.1.2): C++ TacticalTile.hasLineOfSightTo blocks throw_net & enemy ai_attack_bow behind trees/+3 hills
    // even when IsVisibleForEntity == true; airborne endpoints have unobstructed sky LOS within _maxVision!
    local origHasLineOfSightTo = ::TacticalTile.hasLineOfSightTo;
    ::TacticalTile.hasLineOfSightTo <- function( _targetTile, _maxVision )
    {
        if (F.anyAirborne() && _targetTile != null)
        {
            local fromAir = this.IsOccupiedByActor && F.isAirborne(this.getEntity());
            local toAir = _targetTile.IsOccupiedByActor && F.isAirborne(_targetTile.getEntity());
            if (fromAir || toAir)
                return this.getDistanceTo(_targetTile) <= _maxVision;
        }
        return origHasLineOfSightTo.call(this, _targetTile, _maxVision);
    };
}

F.hasLayerZoneOfControl <- function( _actor )
{
    _actor = unwrap(_actor);
    if (_actor == null || !_actor.isPlacedOnMap())
        return false;
    return _actor.getTile().hasZoneOfControlOtherThan(_actor.getAlliedFactions());
};

// ───────────────────────── Bidirectional LOS & Blocked Tiles (§2.1.2 & §2.8) ─────────────────────────
local origGetBlockedTiles = ::Const.Tactical.Common.getBlockedTiles;
::Const.Tactical.Common.getBlockedTiles = function( _fromTile, _toTile, _faction, _visibleOnly = false )
{
    if (!F.anyAirborne())
        return origGetBlockedTiles(_fromTile, _toTile, _faction, _visibleOnly);
    // Shooting an airborne target has ZERO line-of-fire obstruction.
    if (_toTile != null && _toTile.IsOccupiedByActor && F.isAirborne(_toTile.getEntity()))
        return [];
    local raw = origGetBlockedTiles(_fromTile, _toTile, _faction, _visibleOnly);
    if (raw == null || raw.len() == 0)
        return raw;
    // Ground-to-ground shots never get blocked by or diverted into overhead airborne units.
    local filtered = [];
    foreach (t in raw)
    {
        if (t != null && t.IsOccupiedByActor && F.isAirborne(t.getEntity()))
            continue;
        filtered.push(t);
    }
    return filtered;
};

// ───────────────────────── Fire AI Estimate Alignment (§2.8) ─────────────────────────
if ("FireAI" in S && S.FireAI != null)
{
    local FAI = S.FireAI;
    local origFireEstimate = FAI.estimate;
    FAI.estimate = function( _skill, _target )
    {
        if (!F.isAirborne(_target) || _skill == null || _skill.getID() != this.ArrowID)
            return origFireEstimate.call(this, _skill, _target);

        // Airborne target takes immediate 1.0 burn on arrow impact without ground fire stay ticks.
        local prevCanIgnite = this.canIgnite;
        this.canIgnite = @(_t) false;
        local out = origFireEstimate.call(this, _skill, _target);
        this.canIgnite = prevCanIgnite;
        return out;
    };
}

// ───────────────────────── Tactical Cleanup Hook ─────────────────────────
mod.hook("scripts/states/tactical_state", function(q)
{
    q.onFinish = @(__original) function()
    {
        F.resetBattleState();
        __original();
    };
});

F.startEntryFlight <- function(actor)
{
    if (!this.isEnabled() || !actor.isAlive() || !this.isFlyer(actor)) return;
    local flags=actor.getFlags(), state=M.getState(actor);
    if (flags.has("FH_FirstRoundGround") || flags.has("PaleForceStartGrounded") || flags.has("PaleAutoResurrected") ||
        ("Raise" in M && M.Raise.InPlayerRaise) || (state!=null && "Overweight" in state && state.Overweight) || this.refreshWingInjury(actor,true))
    {
        if (this.isAirborne(actor)) this.landActor(actor,"reset",null,0);
        return;
    }
    if (!this.isAirborne(actor)) this.enterAirborne(actor,{ Instant=true, IsTakeOff=false, CooldownTurns=0, Reason="battle_start" });
};
mod.hook("scripts/skills/skill_container", function(q)
{
    q.onCombatStarted = @(__original) function()
    {
        __original();
        local actor = unwrap(this.getActor());
        if (actor == null)
            return;
        F.ensureEnemyGhostWard(actor);
        F.grantFlightSkills(actor);
        F.startEntryFlight(actor);
    };

    // High-angle shot +5 accuracy air-to-ground, Raptor +5% bow/throwing dmg, and Gryphon Talon Trophy +5/+10% vs airborne.
    // Hooked on skill_container.buildPropertiesForUse because vanilla weapon skills (e.g. quick_shot) override onAnySkillUsed without super-chaining.
    q.buildPropertiesForUse = @(__original) function( _caller, _targetEntity )
    {
        local p = __original(_caller, _targetEntity);
        if (!F.isEnabled() || p == null)
            return p;
        local sk = unwrap(_caller);
        if (sk == null || !sk.isAttack())
            return p;
        local actor = unwrap(this.getActor());
        if (actor == null)
            return p;

        local target = unwrap(_targetEntity);
        local targetAir = target != null && F.isAirborne(target);
        local highAngle=F.highAngleHit(actor,target,sk);
        if (highAngle!=0) M.addHitChance(p,highAngle,true);

        // Raptor family innate +5% bow/throwing damage (independent of accuracy).
        if (F.isFlyingRider(actor) && F.getFlyerFamilyID(actor) == "raptor" && sk.isRanged())
        {
            local it = sk.getItem();
            if (it != null && !::MSU.isNull(it) && (it.isWeaponType(::Const.Items.WeaponType.Bow) || it.isWeaponType(::Const.Items.WeaponType.Throwing)))
                p.DamageRegularMult *= 1.05;
        }

        // Gryphon Talon Trophy: +5 hit & +10% damage against Airborne targets (§6.4.2 #8).
        if (targetAir && (actor.getSkills().hasSkill("accessory.gryphon_talon_trophy") || actor.getSkills().hasSkill("effects.gryphon_talon_trophy")))
        {
            if (sk.isRanged())
                p.RangedSkill += 5;
            else
                p.MeleeSkill += 5;
            p.DamageRegularMult *= 1.10;
        }
        return p;
    };

    // Solo flyer dive onto landing Spearwall (2.00x) or Brace (1.60x) incoming counter-damage (§2.5).
    q.buildPropertiesForDefense = @(__original) function( _caller, _skill )
    {
        local p = __original(_caller, _skill);
        if (p != null && F.CurrentSoloDiveReaction != null)
        {
            local actor = unwrap(this.getActor());
            if (actor != null && ::MSU.isEqual(actor, F.CurrentSoloDiveReaction.Beast))
            {
                if (F.CurrentSoloDiveReaction.Kind == "spearwall")
                    p.DamageReceivedTotalMult *= F.DiveSpearwallMult;
                else if (F.CurrentSoloDiveReaction.Kind == "brace")
                    p.DamageReceivedTotalMult *= F.DiveBraceMult;
            }
        }
        return p;
    };
});

local hookActorFn = function( _q, _key, _makeFn )
{
    if (_q.contains(_key, true))
        _q[_key] = @(__original) _makeFn(__original);
    else
        _q[_key] = @(__native) _makeFn(__native);
};

mod.hook("scripts/entity/tactical/actor", function(q)
{
    // A plain infantry query must not throw an exception for a missing slot.
    q.m.PaleFlightState <- null;

    q.onPlacedOnMap = @(__original) function()
    {
        __original();
        F.ensureEnemyGhostWard(this);
        F.grantFlightSkills(this);
        if (!F.isEnabled() || !this.isAlive())
            return;

        if (F.isFlyer(this))
        {
            local st = F.getState(this);
            local flags = this.getFlags();
            local isRaisedOrReformed = ("Raise" in M && M.Raise.InPlayerRaise)
                || flags.has("PaleAutoResurrected")
                || flags.has("PaleForceStartGrounded");
            if (isRaisedOrReformed)
            {
                F.landActor(this, "resurrect", null, 0);
            }
            else if (st == null || (!("InitializedOnMap" in st) || !st.InitializedOnMap))
            {
                st = F.ensureState(this);
                st.InitializedOnMap <- true;
                F.startEntryFlight(this);
            }
            F.syncTileOccupationAndBush(this);
            F.refreshAirborneVisibilityFor(this);
        }
    };

    hookActorFn(q, "onResurrected", function( _orig )
    {
        return function( ... )
        {
            local args = [this];
            args.extend(vargv);
            local ret = _orig.acall(args);
            F.initializeRevivedFlyer(this);
            return ret;
        };
    });

    q.onTurnStart = @(__original) function()
    {
        __original();
        if (!F.isEnabled() || !this.isAlive())
            return;

        F.refreshAirborneVisibilityFor(this);
        if (!F.isFlyer(this))
            return;

        local st = F.ensureState(this);
        local round = F.getRound();
        if (st.LastUpkeepRound == round)
            return;
        st.LastUpkeepRound = round;

        // Flying riders pay HoverFatigue from MountFat once per round; unable to pay -> non-lethal Forced Landing (-2 AP x 2 turns).
        if (F.isFlyingRider(this) && F.isAirborne(this))
        {
            local hoverCost = F.getHoverFatigue(this);
            local mState = M.getState(this);
            if (mState != null)
            {
                if (mState.MountFat + hoverCost > mState.MountFatMax)
                {
                    mState.MountFat = mState.MountFatMax;
                    F.crashLand(this, "forced", null);
                }
                else if (hoverCost > 0)
                {
                    M.addMountFatigue(this, hoverCost);
                }
            }
        }
    };

    q.onTurnResumed = @(__original) function()
    {
        __original();
        if (F.isEnabled() && this.isAlive())
            F.refreshAirborneVisibilityFor(this);
    };

    // Probe A (§2.1.2): C++ updateVisibility / updateVisibilityForFaction wipes tile.IsVisibleForEntity back to false;
    // post-hook both via Modern Hooks @(__native)/@(__original) to immediately restore airborne visibility & enemy AI KnownOpponents.
    hookActorFn(q, "updateVisibility", function( _orig )
    {
        return function( ... )
        {
            local args = [this];
            args.extend(vargv);
            local ret = _orig.acall(args);
            if (F.anyAirborne() && this.isAlive())
                F.refreshAirborneVisibilityFor(this);
            return ret;
        };
    });

    hookActorFn(q, "updateVisibilityForFaction", function( _orig )
    {
        return function( ... )
        {
            local args = [this];
            args.extend(vargv);
            local ret = _orig.acall(args);
            if (F.anyAirborne() && this.isAlive())
                F.refreshAirborneVisibilityFor(this);
            return ret;
        };
    });

    q.onTurnEnd = @(__original) function()
    {
        // Airborne units ignore ground fire / miasma tile tick at end of turn (§2.8 & §2.9.1 #9).
        local tile = (F.isAirborne(this) && this.isPlacedOnMap()) ? this.getTile() : null;
        local savedEffect = null;
        if (tile != null && tile.Properties != null && tile.Properties.Effect != null)
        {
            savedEffect = tile.Properties.Effect;
            tile.Properties.Effect = null;
        }
        try
        {
            __original();
        }
        catch (e)
        {
            if (savedEffect != null)
                tile.Properties.Effect = savedEffect;
            throw e;
        }
        if (savedEffect != null)
            tile.Properties.Effect = savedEffect;
        if (F.isAirborne(this))
            F.stripGroundTerrainEffects(this);
    };

    hookActorFn(q, "setZoneOfControl", function( _orig )
    {
        return function( ... )
        {
            local tileArg = vargv.len() >= 1 ? vargv[0] : null;
            if (F.isAirborne(this))
            {
                local ret = _orig.acall([this, tileArg, false]);
                if (tileArg != null)
                    try { tileArg.removeZoneOfOccupation(this.getFaction()); } catch (e) {}
                return ret;
            }
            local args = [this];
            args.extend(vargv);
            return _orig.acall(args);
        };
    });

    // §2.9.5 ② Teleport step backfilling via F.FlyPath.
    q.onMovementStart = @(__original) function( _tile, _numTiles )
    {
        if (F.isAirborne(this) && _tile != null)
            F.restoreBushTile(_tile);

        if (F.FlyPath != null && F.FlyPath.ActorID == this.getID())
        {
            local fp = F.FlyPath;
            F.FlyPath = null;
            __original(_tile, fp.Tiles.len());
            local prevBackfill = F.InBackfillSteps;
            F.InBackfillSteps = ("SkipMountStepFatigue" in fp) && fp.SkipMountStepFatigue;
            foreach (stepTile in fp.Tiles)
                this.m.Skills.onMovementStep(stepTile, 0);
            F.InBackfillSteps = prevBackfill;
            return;
        }
        __original(_tile, _numTiles);
    };

    // Airborne riders do not receive the ground riding discount. Preview
    // the pending step without committing the mount's fractional remainder.
    q.getFatigueCosts = @(__original) function()
    {
        local state = this.m.PaleMountState;
        if (state == null || !state.Riding || !F.isAirborne(this))
            return __original();
        local step = M.Traits.step(this, state, null, F.AirborneFatigueCosts[0]);
        return array(F.AirborneFatigueCosts.len(), step);
    };

    q.onMovementStep = @(__original) function( _tile, _levelDifference )
    {
        if (F.isAirborne(this))
        {
            // Normal walking step while airborne: check air-to-air ZoC disengagement from previous tile & force 0 level diff.
            local prevTile = this.isPlacedOnMap() ? this.getTile() : null;
            if (!F.InBackfillSteps && prevTile != null && _tile != null && prevTile.ID != _tile.ID
                && (M.Battle == null || M.Battle.FreeMove != this.getID()))
            {
                F.restoreBushTile(prevTile);
                if (!F.triggerAirborneLeaveAoO(this, prevTile))
                    return false;
            }
            local ret = __original(_tile, 0);
            F.stripGroundTerrainEffects(this);
            if (_tile != null)
                F.suppressBushOnTile(_tile);
            return ret;
        }
        return __original(_tile, _levelDifference);
    };

    q.onMovementFinish = @(__original) function( _tile )
    {
        if (F.FlyPath != null && F.FlyPath.ActorID == this.getID())
        {
            local fp = F.FlyPath;
            F.FlyPath = null;
            local startTile = ("OriginTile" in fp && fp.OriginTile != null) ? fp.OriginTile : _tile;
            this.m.Skills.onMovementStart(startTile, fp.Tiles.len());
            local prevBackfill = F.InBackfillSteps;
            F.InBackfillSteps = ("SkipMountStepFatigue" in fp) && fp.SkipMountStepFatigue;
            try
            {
                foreach (stepTile in fp.Tiles)
                    this.m.Skills.onMovementStep(stepTile, 0);
            }
            catch (eStep)
            {
                F.InBackfillSteps = prevBackfill;
                throw eStep;
            }
            F.InBackfillSteps = prevBackfill;
        }
        __original(_tile);
        if (F.isEnabled() && this.isAlive())
        {
            F.syncTileOccupationAndBush(this);
            F.refreshAirborneVisibilityFor(this);
        }
    };

    q.onDamageReceived = @(__original) function( _attacker, _skill, _hitInfo )
    {
        local myID = this.getID();
        local airborne = F.isAirborne(this);
        // §2.9.1 #12: Airborne units knocked back across cliffs take zero terrain elevation-drop damage.
        // Allow null-source elemental transfers (e.g. rf_soul_link / E.deal carrying FHElem / FHHit / FHSurface).
        local isElementalHit = _hitInfo != null && (
            ("FHElem" in _hitInfo && _hitInfo.FHElem != null)
            || ("FHHit" in _hitInfo && _hitInfo.FHHit != null)
            || ("FHSurface" in _hitInfo && _hitInfo.FHSurface != null)
        );
        if (airborne && _attacker == null && _skill == null && !isElementalHit && !F.getState(this).SuppressDismountFall)
            return 0;
        // §2.9.4 #2: Ground-only delayed/direct blasts (fire_mortar_skill, corpse_explosion, throw_fire_bomb) never hit Airborne units.
        if (airborne && _skill != null && F.classifySkill(_skill) == "ground_only")
            return 0;

        local previousPart = myID in F.LastHitBodyPart ? F.LastHitBodyPart[myID] : null;
        if (airborne)
            F.LastHitBodyPart[myID] <- _hitInfo.BodyPart;
        _hitInfo.PaleProjBaseDmg <- _hitInfo.DamageRegular;

        F.InLiveDamageReceivedDepth += 1;
        local ret = 0;
        local caughtDmg = null;
        try
        {
            ret = __original(_attacker, _skill, _hitInfo);
        }
        catch (eDmg)
        {
            caughtDmg = eDmg;
        }
        F.InLiveDamageReceivedDepth = ::Math.max(0, F.InLiveDamageReceivedDepth - 1);
        // A mace can add its stun after attackEntity returns. Keep only that
        // skill's hit until use finishes, never a fall, nested hit or failure.
        if (airborne && (caughtDmg != null || _skill == null || F.ActiveHitSkill == null || !::MSU.isEqual(F.ActiveHitSkill, _skill)))
        {
            if (previousPart != null) F.LastHitBodyPart[myID] <- previousPart;
            else if (myID in F.LastHitBodyPart) delete F.LastHitBodyPart[myID];
        }
        if (caughtDmg != null)
            throw caughtDmg;
        if (this.isAlive() && F.isFlyer(this))
            F.refreshWingInjury(this);
        return ret;
    };

    q.onDeath = @(__original) function( _killer, _skill, _tile, _fatalityType )
    {
        local myID = this.getID();
        F.clearEagleMarkOfCaster(this, "death");
        if (myID in F.Aloft)
            delete F.Aloft[myID];
        if (_tile != null)
            F.restoreBushTile(_tile);
        if (this.isPlacedOnMap() && this.getTile() != null)
            F.restoreBushTile(this.getTile());
        __original(_killer, _skill, _tile, _fatalityType);
    };

    // Block Wait during pale_rider_stunned_aloft (§2.6) and for solo flyers (§2.4 / §7.5).
    hookActorFn(q, "isWaitActionSpent", function( _orig )
    {
        return function( ... )
        {
            if (F.isEnabled())
            {
                if (this.getSkills().hasSkill(F.RiderStunnedAloftID))
                    return true;
                if (F.isSoloFlyer(this))
                    return true;
            }
            local args = [this];
            args.extend(vargv);
            return _orig.acall(args);
        };
    });

    // Block tile travel when rider is head-stunned aloft (§2.6: rider cannot steer movement; 16 terrain slots).
    hookActorFn(q, "getActionPointCosts", function( _orig )
    {
        return function( ... )
        {
            if (F.isEnabled() && this.getSkills().hasSkill(F.RiderStunnedAloftID))
                return [99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99];
            local args = [this];
            args.extend(vargv);
            return _orig.acall(args);
        };
    });

    // §2.8 & §2.1.2: Strictly same-layer surround count (air-to-air ignores ground Level difference; includes same-layer rf_long_reach).
    q.getSurroundedCount = @(__original) function()
    {
        if (!F.anyAirborne() || !this.isPlacedOnMap())
            return __original();

        local p = this.getCurrentProperties();
        local immuneSurr = false;
        try { immuneSurr = p.IsImmuneToSurrounding == true; } catch (eIS) { immuneSurr = false; }
        if (immuneSurr)
            return 0;

        local myAir = F.isAirborne(this);
        local myTile = this.getTile();
        local counted = {};
        local total = 0;

        for (local d = 0; d < 6; ++d)
        {
            if (!myTile.hasNextTile(d))
                continue;
            local nt = myTile.getNextTile(d);
            if (!nt.IsOccupiedByActor)
                continue;
            if (!myAir && ::Math.abs(nt.Level - myTile.Level) > 1)
                continue;
            local e = nt.getEntity();
            if (e == null || ::MSU.isNull(e) || !e.isAlive() || e.isDying() || e.isAlliedWith(this))
                continue;
            if (F.isAirborne(e) != myAir || !e.hasZoneOfControl() || e.isNonCombatant() || e.getSkills().hasSkill(F.RiderStunnedAloftID))
                continue;
            counted[e.getID()] <- true;
            ++total;
        }

        // Same-layer distance-2 Reforged perk.rf_long_reach check.
        try
        {
            foreach (lrEnemy in ::Tactical.Entities.getHostileActors(this.getFaction(), myTile, 2, true))
            {
                if (lrEnemy == null || ::MSU.isNull(lrEnemy) || (lrEnemy.getID() in counted) || F.isAirborne(lrEnemy) != myAir)
                    continue;
                if (!lrEnemy.hasZoneOfControl() || lrEnemy.isNonCombatant() || lrEnemy.getSkills().hasSkill(F.RiderStunnedAloftID))
                    continue;
                if (!myAir && !lrEnemy.getTile().hasLineOfSightTo(myTile, lrEnemy.getCurrentProperties().getVision()))
                    continue;
                local lrPerk = lrEnemy.getSkills().getSkillByID("perk.rf_long_reach");
                if (lrPerk == null || !lrPerk.isEnabled())
                    continue;
                foreach (lrSkill in lrEnemy.getSkills().getAllSkillsOfType(::Const.SkillType.Active))
                {
                    if (lrPerk.isSkillValid(lrSkill) && lrSkill.verifyTargetAndRange(myTile, lrEnemy.getTile()))
                    {
                        counted[lrEnemy.getID()] <- true;
                        ++total;
                        break;
                    }
                }
            }
        }
        catch (eLR) {}

        local startAt = 0;
        try { startAt = p.StartSurroundCountAt; } catch (eS) { startAt = 0; }
        return ::Math.max(0, total - 1 - startAt);
    };

    // §2.9.4 #1: Same-layer adjacency morale check isolation via Modular Vanilla threat/support hooks.
    q.MV_getMoraleCheckThreat = @(__original) function( _change, _type )
    {
        if (!F.anyAirborne() || !this.isPlacedOnMap())
            return __original(_change, _type);

        local self = this;
        local myAir = F.isAirborne(this);
        local adjacentOpponents = ::Tactical.Entities.getAdjacentActors(this.getTile()).filter(
            @(_, _a) _a != null && !::MSU.isNull(_a) && _a.isAlive() && !_a.isAlliedWith(self)
                && _a.getMoraleState() != ::Const.MoraleState.Fleeing && F.isAirborne(_a) == myAir
        );

        local threatBonus = 0;
        foreach (o in adjacentOpponents)
            threatBonus += o.getCurrentProperties().Threat;

        return adjacentOpponents.len() * ::Const.Morale.OpponentsAdjacentMult + threatBonus;
    };

    q.MV_getMoraleCheckSupport = @(__original) function( _change, _type )
    {
        if (!F.anyAirborne() || !this.isPlacedOnMap())
            return __original(_change, _type);
        if (_change > 0)
            return 0;

        local self = this;
        local myAir = F.isAirborne(this);
        return ::Tactical.Entities.getAdjacentActors(this.getTile()).filter(
            @(_, _a) _a != null && !::MSU.isNull(_a) && _a.isAlive() && _a.isAlliedWith(self)
                && _a.getMoraleState() != ::Const.MoraleState.Fleeing && F.isAirborne(_a) == myAir
        ).len() * ::Const.Morale.AlliesAdjacentMult;
    };
});

// ───────────────────────── Base Skill Hook (§2.2 Matrix, Scatter, Air-to-Air Melee, High-angle shots, Raptor) ─────────────────────────
local verifyOnLayer = function( _self, _verify, _from, _to, _levels, _skipVisibility )
{
    local level = _self.m.MaxLevelDifference, vis = _self.m.IsVisibleTileNeeded;
    local ok = false, error = null;
    _self.m.MaxLevelDifference = _levels;
    if (_skipVisibility) _self.m.IsVisibleTileNeeded = false;
    try { ok = _verify.call(_self, _from, _to); }
    catch (e) { error = e; }
    _self.m.MaxLevelDifference = level;
    _self.m.IsVisibleTileNeeded = vis;
    if (error != null) throw error;
    return ok;
};

mod.hook("scripts/skills/skill", function(q)
{
    q.m.PaleLockedLayer <- null;

    q.getActorOwnerSafe <- function()
    {
        local c = this.getContainer();
        if (c == null || ::MSU.isNull(c))
            return null;
        return unwrap(c.getActor());
    };

    q.isUsable = @(__original) function()
    {
        if (F.isEnabled())
        {
            local actor = this.getActorOwnerSafe();
            if (actor != null)
            {
                local id = this.getID();
                // §2.6: Rider head-stunned aloft allows ONLY F.MountInnateSkills (including pale_land & pale_eagle_mark).
                if (actor.getSkills().hasSkill(F.RiderStunnedAloftID))
                {
                    if (!(id in F.MountInnateSkills))
                        return false;
                    local prevAllow = F.AllowWhitelistedStunSkill;
                    F.AllowWhitelistedStunSkill = true;
                    local ok = false;
                    try { ok = __original(); }
                    catch (e) { F.AllowWhitelistedStunSkill = prevAllow; throw e; }
                    F.AllowWhitelistedStunSkill = prevAllow;
                    return ok;
                }

                if (F.isAirborne(actor))
                {
                    // Solo flyers cannot use Recover aloft (§2.4 & §7.7.3 ⑩).
                    if (id == "actives.recover" && F.isSoloFlyer(actor))
                        return false;
                    if (id == "actives.spearwall" || (id in F.AirborneBlockedSkills))
                        return false;
                    if (this.isActive() && F.classifySkill(this) == "ground_only")
                        return false;
                    // Ally-targeted potion/consumable feed skills (MaxRange == 1, non-attack utility) are blocked aloft while self-drink (MaxRange == 0) is allowed (§2.9.4 #5).
                    local canAir = false;
                    try { canAir = this.m.CanTargetAirborne == true; } catch (eCA) { canAir = false; }
                    if (this.isActive() && !this.isAttack() && this.isTargeted() && this.m.MaxRange == 1
                        && !(id in F.SkillLayerRules) && !canAir)
                        return false;
                }
            }
        }
        return __original();
    };

    // Raptor T3 airborne +1 bow/throwing range (§3.2).
    q.getMaxRange = @(__original) function()
    {
        local r = __original();
        if (F.isEnabled() && this.isActive() && this.isAttack() && this.isRanged())
        {
            local actor = this.getActorOwnerSafe();
            if (actor != null && F.isAirborne(actor) && F.isFlyingRider(actor))
            {
                local mState = M.getState(actor);
                if (mState != null && mState.Family.ID == "raptor" && mState.Mount.Tier >= 3)
                {
                    local it = this.getItem();
                    if (it != null && !::MSU.isNull(it) && (it.isWeaponType(::Const.Items.WeaponType.Bow) || it.isWeaponType(::Const.Items.WeaponType.Throwing)))
                        r += 1;
                }
            }
        }
        return r;
    };

    // Enforce §2.2 Skill Layer Classification & §2.1.2 Air-to-Air equal-elevation melee verification.
    q.onVerifyTarget = @(__original) function( _originTile, _targetTile )
    {
        if (!F.isEnabled() || _originTile == null || _targetTile == null || !this.isActive())
            return __original(_originTile, _targetTile);

        local actor = this.getActorOwnerSafe();
        if (actor == null)
            return __original(_originTile, _targetTile);

        local userAir = F.isAirborne(actor);
        local hasTargetActor = _targetTile.IsOccupiedByActor && _targetTile.getEntity() != null;
        local targetEntity = hasTargetActor ? _targetTile.getEntity() : null;
        local targetAir = targetEntity != null && F.isAirborne(targetEntity);
        local rule = F.classifySkill(this);

        if (rule == "ground_only")
        {
            if (userAir || targetAir)
                return false;
            return __original(_originTile, _targetTile);
        }

        if (rule == "same_layer")
        {
            if (hasTargetActor && userAir != targetAir)
                return false;
            // Air-to-air melee ignores ground Level difference and intermediate ground hill LOS (§2.1.2).
            if (userAir && (!hasTargetActor || targetAir))
            {
                if (this.m.IsVisibleTileNeeded && actor.isAlliedWithPlayer() && !_targetTile.IsVisibleForPlayer)
                    return false;
                return verifyOnLayer(this, __original, _originTile, _targetTile, 9, true);
            }
            return __original(_originTile, _targetTile);
        }

        if (rule == "net_air_roll")
        {
            if (targetEntity != null && F.isGiantNetImmune(targetEntity))
                return false;
            if (targetAir)
            {
                if (this.m.IsVisibleTileNeeded && actor.isAlliedWithPlayer() && !_targetTile.IsVisibleForPlayer)
                    return false;
                return verifyOnLayer(this, __original, _originTile, _targetTile, ::Math.max(2, this.m.MaxLevelDifference), true);
            }
            return __original(_originTile, _targetTile);
        }

        if (rule == "kraken_grab" || rule == "ranged_single" || rule == "ranged_cone_line"
            || rule == "flask_single_air" || rule == "cross_layer_daze" || rule == "cross_layer_both" || rule == "spell_cross_layer")
        {
            if (userAir || targetAir)
            {
                if (this.m.IsVisibleTileNeeded && actor.isAlliedWithPlayer() && !_targetTile.IsVisibleForPlayer)
                    return false;
                return verifyOnLayer(this, __original, _originTile, _targetTile, ::Math.max(4, this.m.MaxLevelDifference), targetAir);
            }
        }

        return __original(_originTile, _targetTile);
    };

    // Air-to-air equal-elevation melee hitchance: cancel ground tile Level bonus/malus (§2.1.2).
    q.MV_getHitchance = @(__original) function( _targetEntity, _considerDiversion = true, _propertiesForUse = null, _propertiesForDefense = null )
    {
        local hit = __original(_targetEntity, _considerDiversion, _propertiesForUse, _propertiesForDefense);
        if (!F.anyAirborne() || this.isRanged() || _targetEntity == null || ::MSU.isNull(_targetEntity))
            return hit;
        local actor = this.getActorOwnerSafe();
        if (actor != null && F.isAirborne(actor) && F.isAirborne(_targetEntity) && actor.isPlacedOnMap() && _targetEntity.isPlacedOnMap())
        {
            local lvlDiff = _targetEntity.getTile().Level - actor.getTile().Level;
            if (lvlDiff != 0)
            {
                local applied = lvlDiff < 0
                    ? ::Const.Combat.LevelDifferenceToHitBonus
                    : (::Const.Combat.LevelDifferenceToHitMalus * lvlDiff);
                local minHit = 5, maxHit = 95;
                try { minHit = ::Const.Combat.MV_HitChanceMin; } catch (e1) {}
                try { maxHit = ::Const.Combat.MV_HitChanceMax; } catch (e2) {}
                hit = ::Math.max(minHit, ::Math.min(maxHit, hit - applied));
            }
        }
        return hit;
    };

    // Gate multi-tile AoEs (melee swings, handgonne, firelance, ground bombs/mortars) to their target layer during use.
    q.use = @(__original) function( _targetTile, _forFree = false )
    {
        F.SkillUseSeq += 1;
        local actor = this.getActorOwnerSafe();
        local air = F.anyAirborne(), gate = null;
        local riderStunned = air && actor != null && actor.getSkills().hasSkill(F.RiderStunnedAloftID) && (this.getID() in F.MountInnateSkills);
        if (air && actor != null && this.isActive())
        {
            local rule = F.classifySkill(this);
            if (rule == "same_layer")
                gate = F.isAirborne(actor);
            else if (rule == "ranged_cone_line")
                gate = _targetTile != null && _targetTile.IsOccupiedByActor && F.isAirborne(_targetTile.getEntity());
            else if (rule == "ground_only")
                gate = false;
        }

        local prevAllow = F.AllowWhitelistedStunSkill, prevGate = F.ActiveLayerGate;
        local prevParts = F.LastHitBodyPart, prevSkill = F.ActiveHitSkill;
        local prevLock = this.m.PaleLockedLayer;
        local ok = false, error = null;
        if (riderStunned) F.AllowWhitelistedStunSkill = true;
        if (air)
        {
            F.LastHitBodyPart = {};
            F.ActiveHitSkill = this;
        }
        F.ActiveLayerGate = gate;
        this.m.PaleLockedLayer = gate;
        local previousAction = ::Elemental.enterAction(this,_targetTile,_forFree);
        try { ok = __original(_targetTile, _forFree); }
        catch (e) { error = e; }
        F.ActiveLayerGate = prevGate;
        F.AllowWhitelistedStunSkill = prevAllow;
        F.LastHitBodyPart = prevParts;
        F.ActiveHitSkill = prevSkill;
        if (!ok || error != null) this.m.PaleLockedLayer = prevLock;
        ::Elemental.leaveAction(previousAction,this,actor,ok && error==null);
        if (error != null) throw error;
        return ok;
    };

    // Delayed projectiles resolve outside use(). A synchronous strike instead
    // shares its enclosing use scope, including its post-attack effects.
    q.onScheduledTargetHit = @(__original) function( _info )
    {
        if (!F.anyAirborne() || _info == null || !("Skill" in _info) || _info.Skill == null
            || (F.ActiveHitSkill != null && ::MSU.isEqual(_info.Skill, F.ActiveHitSkill)))
            return __original(_info);
        local prevParts = F.LastHitBodyPart, prevSkill = F.ActiveHitSkill;
        F.LastHitBodyPart = {};
        F.ActiveHitSkill = _info.Skill;
        local ret = null, error = null;
        try { ret = __original(_info); }
        catch (e) { error = e; }
        F.LastHitBodyPart = prevParts;
        F.ActiveHitSkill = prevSkill;
        if (error != null) throw error;
        return ret;
    };

    // §2.1.2: Same-layer divertAttack scatter & AoE layer gate.
    q.divertAttack = @(__original) function( _user, _targetEntity )
    {
        if (!F.anyAirborne())
            return __original(_user, _targetEntity);
        local prevIn = F.InDivertAttack;
        local prevAir = F.DivertTargetAirborne;
        F.InDivertAttack = true;
        F.DivertTargetAirborne = F.isAirborne(_targetEntity);
        local ret = null, error = null;
        try { ret = __original(_user, _targetEntity); }
        catch (e) { error = e; }
        F.InDivertAttack = prevIn;
        F.DivertTargetAirborne = prevAir;
        if (error != null) throw error;
        return ret;
    };

    q.attackEntity = @(__original) function( _user, _targetEntity, _allowDiversion = true )
    {
        if (F.anyAirborne() && _targetEntity != null && !::MSU.isNull(_targetEntity))
        {
            local targetAir = F.isAirborne(_targetEntity);
            // Missed shot scatter landing on opposite-layer neighbor misses completely (§2.1.2).
            if (!_allowDiversion && F.InDivertAttack && targetAir != F.DivertTargetAirborne)
            {
                if (this.m.SoundOnMiss.len() != 0 && _targetEntity.isPlacedOnMap())
                    ::Sound.play(this.m.SoundOnMiss[::Math.rand(0, this.m.SoundOnMiss.len() - 1)], ::Const.Sound.Volume.Skill, _targetEntity.getPos());
                return false;
            }
            // Enforce melee AoE / handgonne / firelance / ground bomb layer isolation (including delayed scheduled callbacks).
            local gate = F.ActiveLayerGate;
            if (gate == null)
            {
                local locked = this.m.PaleLockedLayer;
                if (locked != null)
                {
                    local rule = F.classifySkill(this);
                    if (rule == "same_layer" || rule == "ranged_cone_line" || rule == "ground_only")
                        gate = locked;
                }
            }
            if (gate != null && targetAir != gate)
                return false;
        }
        return __original(_user, _targetEntity, _allowDiversion);
    };
});

// IsAffordablePreview for flight skills consuming mount fatigue.
foreach (flightSkName in ["pale_take_off", "pale_fly_over"])
{
    hookIfExists("scripts/skills/actives/" + flightSkName, function(q)
    {
        q.isAffordablePreview = @(__original) function()
        {
            local actor = this.getActorSafe();
            if (actor == null || !F.isFlyingRider(actor))
                return __original();
            return __original() && M.getPreviewMountFatigueAvailable(actor) >= this.getMountFatigueCost();
        };
    });
}

// Recover tooltip & airborne solo-flyer disable text (§7.7.3 ⑩).
hookIfExists("scripts/skills/actives/recover_skill", function(q)
{
    q.getTooltip = @(__original) function()
    {
        local ret = __original();
        if (!F.isEnabled())
            return ret;
        local c = this.getContainer();
        local actor = (c != null && !::MSU.isNull(c)) ? unwrap(c.getActor()) : null;
        if (actor == null || !F.isAirborne(actor))
            return ret;

        if (F.isFlyingRider(actor))
        {
            foreach (entry in ret)
            {
                if ("id" in entry && entry.id == 22)
                {
                    entry.text = "[color=" + ::Const.UI.Color.NegativeValue + "]在空中只减自己的疲劳，坐骑要落地才歇得过来[/color]";
                    return ret;
                }
            }
            ret.push({ id = 22, type = "text", icon = "ui/icons/fatigue.png", text = "[color=" + ::Const.UI.Color.NegativeValue + "]在空中只减自己的疲劳，坐骑要落地才歇得过来[/color]" });
        }
        else if (F.isSoloFlyer(actor))
        {
            ret.push({ id = 23, type = "text", icon = "ui/tooltips/warning.png", text = ::MSU.Text.colorNegative("在空中不能用") });
        }
        return ret;
    };
});

// ───────────────────────── Nets, Spider Web, Kingfisher & Kraken Tentacle (§2.8 & §2.9.4 #3 & #119 Rule B) ─────────────────────────
if ("getNetBlock" in M)
{
    local origGetNetBlock = M.getNetBlock;
    M.getNetBlock = function( _target )
    {
        local block = origGetNetBlock.call(this, _target);
        if (block != null)
            return block;
        if (F.isEnabled() && _target != null && F.isGiantNetImmune(_target))
            return "体型过大，网不住";
        return null;
    };
}

// All-Origin Unified Ghost Physical Ward auto-attachment on non-player racial.ghost & ghost_knight units (#119 Rule C & #170).
hookIfExists("scripts/skills/racial/ghost_racial", function(q)
{
    // Owned racial ghosts (notably companion Hollenhunds) can be excluded
    // from the enemy ward. Give them the passive without adding free charges.
    q.onBeforeDamageReceived = @(__original) function( _attacker, _skill, _hitInfo, _properties )
    {
        __original(_attacker, _skill, _hitInfo, _properties);
        local c = this.getContainer();
        if (c == null || c.hasSkill("effects.pale_ghost_ward") || c.hasSkill("racial.alp")) return;
        local actor = c.getActor();
        if (actor == null || ::MSU.isNull(actor)) return;
        if (!F.hasGhostResistance(actor, c)) return;
        if (!::Elemental.enabled() && F.isGhostWardPhysicalHit(_attacker, _skill, _hitInfo))
            _properties.DamageReceivedTotalMult *= 0.50;
    };

    q.onAdded = @(__original) function()
    {
        __original();
        local c = this.getContainer();
        local actor = (c != null && !::MSU.isNull(c)) ? unwrap(c.getActor()) : null;
        if (actor != null)
            F.ensureEnemyGhostWard(actor);
    };
});
// Change the actual ghost phase only. The living body shares its entity type.
hookIfExists("scripts/entity/tactical/enemies/ghost_knight", function(q)
{
    q.onInit = @(__original) function()
    {
        __original();
        this.getBaseProperties().MeleeDefense -= 6;
        F.ensureEnemyGhostWard(this);
        this.getSkills().update();
    };
});
hookIfExists("scripts/entity/tactical/enemies/rf_hollenhund", function(q)
{
    q.onInit = @(__original) function()
    {
        __original();
        // Wild and raised hounds share the same baseline before pet scaling.
        this.getBaseProperties().MeleeDefense -= 5;
        this.getSkills().update();
    };
});
mod.hook("scripts/skills/skill_container", function(q)
{
    q.onCombatStarted = @(__original) function()
    {
        local actor = unwrap(this.getActor());
        if (actor != null)
            F.ensureEnemyGhostWard(actor);
        __original();
    };
});
hookIfExists("scripts/skills/racial/alp_racial", function(q)
{
    q.onAdded = @(__original) function()
    {
        __original();
        local c = this.getContainer();
        if (c != null && !::MSU.isNull(c) && c.hasSkill("effects.pale_ghost_ward"))
            c.removeByID("effects.pale_ghost_ward");
    };
});

hookIfExists("scripts/skills/actives/rf_net_pull_skill", function(q)
{
    q.onVerifyTarget = @(__original) function( _originTile, _targetTile )
    {
        if (F.isEnabled() && _targetTile != null && _targetTile.IsOccupiedByActor && F.isGiantNetImmune(_targetTile.getEntity()))
            return false;
        return __original(_originTile, _targetTile);
    };

    q.onUse = @(__original) function( _user, _targetTile )
    {
        if (F.isEnabled() && _targetTile != null && _targetTile.IsOccupiedByActor && F.isGiantNetImmune(_targetTile.getEntity()))
            return false;
        return __original(_user, _targetTile);
    };
});

hookIfExists("scripts/skills/actives/throw_net", function(q)
{
    q.onVerifyTarget = @(__original) function( _originTile, _targetTile )
    {
        if (!F.isEnabled() || _targetTile == null || !_targetTile.IsOccupiedByActor)
            return __original(_originTile, _targetTile);
        local target = _targetTile.getEntity();
        if (target == null)
            return __original(_originTile, _targetTile);
        if (F.isGiantNetImmune(target))
            return false;
        if (!F.isAirborne(target))
            return __original(_originTile, _targetTile);

        local prevLvl = this.m.MaxLevelDifference;
        this.m.MaxLevelDifference = ::Math.max(2, prevLvl);
        local ok = __original(_originTile, _targetTile);
        this.m.MaxLevelDifference = prevLvl;
        return ok;
    };

    q.getHitchance = @(__original) function( _targetEntity )
    {
        if (F.isEnabled() && _targetEntity != null && F.isAirborne(_targetEntity))
            return F.getNetHitchance(this.getContainer().getActor(), _targetEntity, this);
        return __original(_targetEntity);
    };

    q.MV_getHitchance = @(__original) function( _targetEntity, _considerDiversion = true, _propertiesForUse = null, _propertiesForDefense = null )
    {
        if (F.isEnabled() && _targetEntity != null && F.isAirborne(_targetEntity))
            return F.getNetHitchance(this.getContainer().getActor(), _targetEntity, this);
        return __original(_targetEntity, _considerDiversion, _propertiesForUse, _propertiesForDefense);
    };

    q.onUse = @(__original) function( _user, _targetTile )
    {
        if (!F.isEnabled() || _targetTile == null || !_targetTile.IsOccupiedByActor)
            return __original(_user, _targetTile);
        local target = _targetTile.getEntity();
        if (target == null)
            return __original(_user, _targetTile);
        if (F.isGiantNetImmune(target) || M.getNetBlock(target) != null)
            return false;
        if (!F.isAirborne(target))
            return __original(_user, _targetTile);

        // Roll ranged accuracy vs airborne target unless triggered from Kingfisher's already-hit melee strike.
        if (!F.InKingfisherNet)
        {
            local chance = F.getNetHitchance(_user, target, this);
            local roll = ::Math.rand(1, 100);
            if (roll > chance)
            {
                local netItem = _user.getItems().getItemAtSlot(::Const.ItemSlot.Offhand);
                if (netItem != null && netItem != -1)
                    netItem.removeSelf();
                if (this.m.SoundOnMiss.len() != 0)
                    ::Sound.play(this.m.SoundOnMiss[::Math.rand(0, this.m.SoundOnMiss.len() - 1)], ::Const.Sound.Volume.Skill, _targetTile.Pos);
                if (!_user.isHiddenToPlayer() && !target.isHiddenToPlayer())
                    ::Tactical.EventLog.log(::Const.UI.getColorizedEntityName(_user) + " 向空中投网未命中 " + ::Const.UI.getColorizedEntityName(target) + "（命中率 " + chance + "%，掷出 " + roll + "）");
                return false;
            }
        }

        local ok = __original(_user, _targetTile);
        if (target.isAlive() && F.isAirborne(target))
            F.crashLand(target, "net", _user);
        return ok;
    };
});

hookIfExists("scripts/skills/actives/pale_mount_web", function(q)
{
    q.m.IsUsingHitchance = true;

    q.getHitchance = @(__original) function( _targetEntity )
    {
        if (F.isEnabled() && _targetEntity != null && F.isAirborne(_targetEntity))
            return F.getNetHitchance(this.getContainer().getActor(), _targetEntity, this);
        return 100;
    };

    q.MV_getHitchance = @(__original) function( _targetEntity, _considerDiversion = true, _propertiesForUse = null, _propertiesForDefense = null )
    {
        if (F.isEnabled() && _targetEntity != null && F.isAirborne(_targetEntity))
            return F.getNetHitchance(this.getContainer().getActor(), _targetEntity, this);
        return 100;
    };

    q.onVerifyTarget = @(__original) function( _originTile, _targetTile )
    {
        if (F.isEnabled() && _targetTile != null && _targetTile.IsOccupiedByActor && F.isGiantNetImmune(_targetTile.getEntity()))
            return false;
        return __original(_originTile, _targetTile);
    };

    q.onUse = @(__original) function( _user, _targetTile )
    {
        if (!F.isEnabled() || _targetTile == null || !_targetTile.IsOccupiedByActor)
            return __original(_user, _targetTile);
        local target = _targetTile.getEntity();
        if (target == null)
            return __original(_user, _targetTile);
        if (F.isGiantNetImmune(target) || M.getNetBlock(target) != null)
            return false;
        if (!F.isAirborne(target))
            return __original(_user, _targetTile);
        local state = this.getState();
        if (state == null || !state.Riding)
            return false;

        local chance = F.getNetHitchance(_user, target, this);
        local roll = ::Math.rand(1, 100);
        if (roll > chance)
        {
            this.payUse(_user, state);
            if (!_user.isHiddenToPlayer() && !target.isHiddenToPlayer())
                ::Tactical.EventLog.log(::Const.UI.getColorizedEntityName(_user) + " 的蛛网未命中空中的 " + ::Const.UI.getColorizedEntityName(target) + "（命中率 " + chance + "%，掷出 " + roll + "）");
            return false;
        }

        local ok = __original(_user, _targetTile);
        if (target.isAlive() && F.isAirborne(target))
            F.crashLand(target, "net", _user);
        return ok;
    };
});

hookIfExists("scripts/skills/perks/perk_rf_kingfisher", function(q)
{
    q.onApplyNet = @(__original) function( _tag )
    {
        if (_tag != null && "Target" in _tag && _tag.Target != null && !::MSU.isNull(_tag.Target))
        {
            if (F.isGiantNetImmune(_tag.Target) || M.getNetBlock(_tag.Target) != null)
                return;
            if ("User" in _tag && _tag.User != null && !F.sameLayer(_tag.User, _tag.Target))
                return;
        }
        local prevKF = F.InKingfisherNet;
        F.InKingfisherNet = true;
        try { __original(_tag); }
        catch (e) { F.InKingfisherNet = prevKF; throw e; }
        F.InKingfisherNet = prevKF;
    };
});

hookIfExists("scripts/skills/actives/kraken_ensnare_skill", function(q)
{
    q.onUse = @(__original) function( _user, _targetTile )
    {
        local target = (_targetTile != null && _targetTile.IsOccupiedByActor) ? _targetTile.getEntity() : null;
        local wasAirborne = target != null && F.isAirborne(target);
        local ok = __original(_user, _targetTile);
        if (wasAirborne && target != null && target.isAlive() && !target.getCurrentProperties().IsImmuneToRoot)
            F.crashLand(target, "net", _user);
        return ok;
    };

    // Guard delayed ~750ms onNetSpawn callback if synchronous crash-fall killed the flyer or either actor died/despawned.
    if (q.contains("onNetSpawn", true))
    {
        q.onNetSpawn = @(__original) function( _data )
        {
            if (_data == null)
                return;
            local c = this.getContainer();
            if (c == null || ::MSU.isNull(c))
                return;
            local owner = unwrap(c.getActor());
            if (owner == null || !owner.isAlive() || owner.isDying() || !owner.isPlacedOnMap())
                return;

            if (typeof _data == "table")
            {
                foreach (ek in ["TargetEntity", "Target", "User", "Entity"])
                {
                    if (ek in _data)
                    {
                        local ent = unwrap(_data[ek]);
                        if (ent == null || !ent.isAlive() || ent.isDying() || !ent.isPlacedOnMap())
                            return;
                    }
                }
                foreach (tk in ["TargetTile", "Tile"])
                {
                    if (tk in _data)
                    {
                        local t = _data[tk];
                        if (t == null || !t.IsOccupiedByActor)
                            return;
                        local te = unwrap(t.getEntity());
                        if (te == null || !te.isAlive() || te.isDying() || !te.isPlacedOnMap())
                            return;
                    }
                }
            }
            else
            {
                local occupied = false;
                local te = null;
                try
                {
                    occupied = _data.IsOccupiedByActor;
                    if (occupied)
                        te = unwrap(_data.getEntity());
                }
                catch (eTile)
                {
                    return;
                }
                if (!occupied || te == null || !te.isAlive() || te.isDying() || !te.isPlacedOnMap())
                    return;
            }
            return __original(_data);
        };
    }
});

// ───────────────────────── Flasks Single-Tile Air Hit & Ground Delayed AoEs (§2.8 & §2.9.4 #2) ─────────────────────────
// Projectiles schedule their splash after onUse returns. Apply the filter to
// the actual impact callback so it also handles a target changing altitude.
local impactExclusions = function( _center, _flask )
{
    local hidden = [];
    if (_center == null) return hidden;
    local air = _center.IsOccupiedByActor && F.isAirborne(_center.getEntity());
    if (!_flask && air) hidden.push(_center);
    for (local d = 0; d < 6; ++d)
    {
        if (!_center.hasNextTile(d)) continue;
        local tile = _center.getNextTile(d);
        if (tile.IsOccupiedByActor && ((_flask && air) || F.isAirborne(tile.getEntity())))
            hidden.push(tile);
    }
    return hidden;
};

local hookImpact = function( _name, _method, _flask )
{
    hookIfExists("scripts/skills/actives/" + _name, function(q)
    {
        q[_method] = @(__original) function( _data )
        {
            local tile = _data != null && "TargetTile" in _data ? _data.TargetTile : null;
            // The base flask resolves its center unconditionally, including
            // when the intended recipient has moved or died in flight.
            if (_flask && (tile == null || !tile.IsOccupiedByActor)) return;
            if (!F.anyAirborne() || tile == null)
                return __original(_data);
            local skill = this;
            return withHiddenOccupiedTiles(impactExclusions(tile, _flask), @() __original.call(skill, _data));
        };
    });
};
hookImpact("throw_holy_water", "onApplyEffect", true);
hookImpact("throw_acid_flask", "onApplyAcid", true);
hookImpact("rf_throw_grave_chill_bomb_skill", "onApply", true);
hookImpact("throw_fire_bomb_skill", "onApply", false);
hookImpact("throw_smoke_bomb_skill", "onApply", false);
hookImpact("corpse_explosion_skill", "onApply", false);

hookIfExists("scripts/skills/actives/bgp_corpse_explosion_skill", function(q)
{
    q.onUse = @(__original) function( _user, _targetTile )
    {
        if (!F.anyAirborne()) return __original(_user, _targetTile);
        local skill = this;
        return withHiddenOccupiedTiles(impactExclusions(_targetTile, false), @() __original.call(skill, _user, _targetTile));
    };
});

// Mortars apply morale and shell shock before damage. Keep impact decals
// and terrain cleanup on all affected tiles, even underneath an airborne unit.
hookIfExists("scripts/skills/actives/fire_mortar_skill", function(q)
{
    q.onImpact = @(__original) function( _tag )
    {
        if (!F.anyAirborne()) return __original(_tag);
        local hidden = [];
        foreach (tile in _tag.m.AffectedTiles)
            if (tile.IsOccupiedByActor && F.isAirborne(tile.getEntity())) hidden.push(tile);
        local skill = this;
        return withHiddenOccupiedTiles(hidden, @() __original.call(skill, _tag));
    };
});

// Flaming Arrows 2-stage burn: immediate arrow burn aloft + ground fire below; fire morale check only affects same-layer neighbors (§2.8).
hookIfExists("scripts/skills/actives/rf_flaming_arrows_skill", function(q)
{
    q.onTargetHit = @(__original) function( _skill, _targetEntity, _bodyPart, _damageInflictedHitpoints, _damageInflictedArmor )
    {
        if (!F.anyAirborne() || _skill != this || _targetEntity == null || this.m.TargetTile == null)
            return __original(_skill, _targetEntity, _bodyPart, _damageInflictedHitpoints, _damageInflictedArmor);

        local targetAir = F.isAirborne(_targetEntity);
        local tile = this.m.TargetTile;
        local hidden = [];
        for (local d = 0; d < 6; ++d)
        {
            if (!tile.hasNextTile(d))
                continue;
            local nt = tile.getNextTile(d);
            if (nt.IsOccupiedByActor && F.isAirborne(nt.getEntity()) != targetAir)
                hidden.push(nt);
        }
        local selfObj = this;
        return withHiddenOccupiedTiles(hidden, function()
        {
            return __original.call(selfObj, _skill, _targetEntity, _bodyPart, _damageInflictedHitpoints, _damageInflictedArmor);
        });
    };
});

// ───────────────────────── Head vs Body Stun Aloft & Alp Sleep Crash (§2.6) ─────────────────────────
hookIfExists("scripts/skills/effects/stunned_effect", function(q)
{
    q.onAdded = @(__original) function()
    {
        local c = this.getContainer();
        local actor = (c != null && !::MSU.isNull(c)) ? unwrap(c.getActor()) : null;
        if (actor == null || F.InStunSwap || !F.isAirborne(actor))
            return __original();

        local apBefore = actor.getActionPoints();
        __original();

        local part = (actor.getID() in F.LastHitBodyPart) ? F.LastHitBodyPart[actor.getID()] : -1;
        local turns = 1;
        try { turns = this.m.TurnsLeft; } catch (eTL) { turns = 1; }

        if (F.isFlyingRider(actor) && part == ::Const.BodyPart.Head)
        {
            // Head-hit stun on flying rider: keep aloft, preserve remaining AP, swap to pale_rider_stunned_aloft.
            local prevSwap = F.InStunSwap;
            F.InStunSwap = true;
            try
            {
                this.removeSelf();
                local existing = actor.getSkills().getSkillByID(F.RiderStunnedAloftID);
                if (existing != null)
                {
                    try { existing.setTurns(::Math.max(existing.getTurns(), turns)); } catch (eST) {}
                }
                else
                {
                    local aloftStun = ::new("scripts/skills/effects/pale_rider_stunned_aloft_effect");
                    aloftStun.setTurns(turns);
                    actor.getSkills().add(aloftStun);
                }
                actor.setActionPoints(apBefore);
            }
            catch (e) { F.InStunSwap = prevSwap; throw e; }
            F.InStunSwap = prevSwap;
            if (actor.isPlayerControlled() && !actor.isHiddenToPlayer())
                ::Tactical.EventLog.log(::Const.UI.getColorizedEntityName(actor) + " 头部震晕，但坐骑仍在高空盘旋（仍可施放坐骑原生技能或「落地」）");
        }
        else
        {
            // Body stun on flying rider or any stun on solo flyer -> 50% Full crash fall + forced landing + keep stunned.
            F.crashLand(actor, "stun", null);
        }
    };
});

hookIfExists("scripts/skills/effects/sleeping_effect", function(q)
{
    q.onAdded = @(__original) function()
    {
        __original();
        local c = this.getContainer();
        local actor = (c != null && !::MSU.isNull(c)) ? unwrap(c.getActor()) : null;
        if (actor != null && F.isAirborne(actor))
            F.crashLand(actor, "sleep", null);
    };

    q.onDamageReceived = @(__original) function( ... )
    {
        local c = this.getContainer();
        local actor = (c != null && !::MSU.isNull(c)) ? unwrap(c.getActor()) : null;
        local st = actor != null ? F.getState(actor) : null;
        if (st != null && st.SuppressSleepWake)
            return;
        local args = [this];
        args.extend(vargv);
        return __original.acall(args);
    };

    q.onBeforeDamageReceived = @(__original) function( ... )
    {
        local c = this.getContainer();
        local actor = (c != null && !::MSU.isNull(c)) ? unwrap(c.getActor()) : null;
        local st = actor != null ? F.getState(actor) : null;
        if (st != null && st.SuppressSleepWake)
            return;
        local args = [this];
        args.extend(vargv);
        return __original.acall(args);
    };
});

// ───────────────────────── Companions Unleash / Leash Airborne Rules & PetBattleStates (§2.3 & §2.8, AfterHooks per guide §1.3) ─────────────────────────
local hookUnleashSkillObj = function( q )
{
    q.getUnleashPetItem <- function( _actor )
    {
        local it = null;
        try { it = unwrap(this.m.Item); } catch (e0) { it = null; }
        if (it == null)
        {
            try { it = unwrap(this.getItem()); } catch (e1) { it = null; }
        }
        if (it == null && _actor != null)
        {
            local acc = _actor.getItems().getItemAtSlot(::Const.ItemSlot.Accessory);
            if (acc != null && acc != -1)
                it = acc;
        }
        return it;
    };

    q.canUnleashWhileAirborne <- function( _actor )
    {
        if (_actor == null || !F.isAirborne(_actor))
            return true;
        local it = this.getUnleashPetItem(_actor);
        if (it == null)
            return false;
        return F.isFlyingCompanionItem(it);
    };

    q.isUsable = @(__original) function()
    {
        local c = this.getContainer();
        local actor = (c != null && !::MSU.isNull(c)) ? unwrap(c.getActor()) : null;
        if (actor != null && F.isAirborne(actor) && !this.canUnleashWhileAirborne(actor))
            return false;
        return __original();
    };

    q.onUse = @(__original) function( _user, _targetTile )
    {
        local petItem = this.getUnleashPetItem(_user);
        local pKey = petItem != null ? F.getPetBattleKey(petItem, false) : "";
        local prior = (pKey != "" && pKey in F.PetBattleStates) ? F.PetBattleStates[pKey] : null;
        local ok = __original(_user, _targetTile);
        if (ok && _targetTile != null && _targetTile.IsOccupiedByActor)
        {
            local spawned = _targetTile.getEntity();
            if (spawned != null && F.isSoloFlyer(spawned) && !F.isFlyingRider(spawned))
                resumePetFlight(spawned, prior);
        }
        return ok;
    };
};

hookIfExists("scripts/skills/actives/bgp_unleash_pet", hookUnleashSkillObj);

if (::Hooks.hasMod("mod_AC"))
{
    mod.hook("scripts/companions/onequip/companions_unleash", hookUnleashSkillObj);

    mod.hook("scripts/companions/onequip/companions_leash", function(q)
    {
        q.onUse = @(__original) function( _user, _targetTile )
        {
            local entity = (_targetTile != null && _targetTile.IsOccupiedByActor) ? _targetTile.getEntity() : null;
            if (entity == null || !F.isFlyer(entity))
                return __original(_user, _targetTile);

            local id = entity.getID(), st = F.getState(entity), key = "", saved = null;
            if (st != null && F.isSoloFlyer(entity) && !F.isFlyingRider(entity))
            {
                local item = unwrap(this.m.Item);
                if (item == null) item = unwrap(entity.m.Item);
                key = F.getPetBattleKey(item);
                if (key != "") saved = snapshotPetFlight(entity, st);
            }
            local ok = __original(_user, _targetTile);
            if (ok)
            {
                if (saved != null) F.PetBattleStates[key] <- saved;
                F.clearEagleMarkOfCaster(entity, "leash");
                if (id in F.Aloft) delete F.Aloft[id];
                F.restoreBushTile(_targetTile);
            }
            return ok;
        };
    });
}

// ───────────────────────── §2.9.2 Same-Layer Adjacency Perks & §2.9.1 #18 Ghostlike Tooltip ─────────────────────────
local withSameLayerNeighborsOnly = function( _actor, _fn )
{
    if (!F.anyAirborne() || _actor == null || !_actor.isPlacedOnMap())
        return _fn();
    local myTile = _actor.getTile();
    local myAir = F.isAirborne(_actor);
    local hidden = [];
    for (local d = 0; d < 6; ++d)
    {
        if (!myTile.hasNextTile(d))
            continue;
        local nt = myTile.getNextTile(d);
        if (nt.IsOccupiedByActor && F.isAirborne(nt.getEntity()) != myAir)
            hidden.push(nt);
    }
    return withHiddenOccupiedTiles(hidden, _fn);
};

// The original helper queries must see the same neighbors when called by
// combat, tooltips, or the AI. Avoid wrapping every inherited skill callback.
local layerLimitedQuery = function( _path, _key )
{
    hookIfExists(_path, function(q)
    {
        if (!q.contains(_key, true)) return;
        q[_key] = @(__original) function()
        {
            if (!F.anyAirborne()) return __original();
            local skill = this;
            return withSameLayerNeighborsOnly(this.getActorOwnerSafe(), @() __original.call(skill));
        };
    });
};
layerLimitedQuery("scripts/skills/effects/shieldwall_effect", "getBonus");
layerLimitedQuery("scripts/skills/perks/perk_rf_phalanx", "getAllyCount");
layerLimitedQuery("scripts/skills/perks/perk_rf_strength_in_numbers", "getSkillBonus");
layerLimitedQuery("scripts/skills/perks/perk_rf_strength_in_numbers", "getResolveBonus");
layerLimitedQuery("scripts/skills/perks/perk_rf_entrenched", "isEnabled");
layerLimitedQuery("scripts/skills/actives/rf_cover_ally_skill", "isUsable");
layerLimitedQuery("scripts/skills/perks/perk_rf_ghostlike", "onMovementFinished");

hookIfExists("scripts/skills/perks/perk_rf_dynamic_duo_abstract", function(q)
{
    q.isEnabled = @(__original) function()
    {
        if (!F.anyAirborne()) return __original();
        if (::MSU.isNull(this.m.PartnerSkill) || ::MSU.isNull(this.m.PartnerSkill.getContainer()))
            return false;
        local actor = this.getActorOwnerSafe(), partner = unwrap(this.getPartner());
        if (actor == null || partner == null || !F.sameLayer(actor, partner)) return false;
        local skill = this;
        return withSameLayerNeighborsOnly(actor, @() withSameLayerNeighborsOnly(partner, @() __original.call(skill)));
    };
});

// Cover ends as soon as either participant changes layer. Removing the
// receiver first lets the original skill unlink both sides and the move action.
F.on("stance", function( _ctx )
{
    local actor = unwrap(_ctx.Actor);
    if (actor == null || !actor.isAlive() || _ctx.OldStance == _ctx.NewStance) return;
    local skills = actor.getSkills();
    local receiving = skills.getSkillByID("effects.rf_covered_by_ally");
    local giving = skills.getSkillByID("effects.rf_covering_ally");
    if (receiving != null)
    {
        local provider = unwrap(receiving.m.CoverProvider);
        if (provider == null || !F.sameLayer(provider, actor))
            skills.remove(receiving);
    }
    if (giving != null)
    {
        local ally = unwrap(giving.m.Ally);
        if (ally == null)
            skills.remove(giving);
        else if (!F.sameLayer(actor, ally))
        {
            ally.getSkills().removeByID("effects.rf_covered_by_ally");
            if (skills.hasSkill("effects.rf_covering_ally")) skills.remove(giving);
        }
    }
});

local isOppositeLayer = function( _skill, _other )
{
    if (!F.anyAirborne() || _other == null || ::MSU.isNull(_other)) return false;
    local actor = _skill.getActorOwnerSafe();
    return actor != null && !F.sameLayer(actor, _other);
};

hookIfExists("scripts/skills/perks/perk_rf_formidable_approach", function(q)
{
    q.registerEnemy = @(__original) function( _actor )
    {
        if (!isOppositeLayer(this, _actor)) return __original(_actor);
    };
    q.hasEnemy = @(__original) function( _actor )
    {
        return !isOppositeLayer(this, _actor) && __original(_actor);
    };
});

hookIfExists("scripts/skills/perks/perk_rf_rebuke", function(q)
{
    q.canProc = @(__original) function( _attacker, _skill )
    {
        return !isOppositeLayer(this, _attacker) && __original(_attacker, _skill);
    };
});
hookIfExists("scripts/skills/effects/return_favor_effect", function(q)
{
    q.onMissed = @(__original) function( _attacker, _skill )
    {
        if (!isOppositeLayer(this, _attacker)) return __original(_attacker, _skill);
    };
});
hookIfExists("scripts/skills/effects/rf_follow_up_effect", function(q)
{
    q.proc = @(__original) function( _targetEntity )
    {
        if (!isOppositeLayer(this, _targetEntity)) return __original(_targetEntity);
    };
});
foreach (path in ["scripts/skills/perks/perk_rf_trip_artist", "scripts/skills/effects/rf_trip_artist_effect"])
{
    hookIfExists(path, function(q)
    {
        q.onTargetHit = @(__original) function( _skill, _targetEntity, _bodyPart, _damageInflictedHitpoints, _damageInflictedArmor )
        {
            if (!isOppositeLayer(this, _targetEntity))
                return __original(_skill, _targetEntity, _bodyPart, _damageInflictedHitpoints, _damageInflictedArmor);
        };
    });
}

hookIfExists("scripts/skills/perks/perk_rf_vengeful_spite", function(q)
{
    q.onOtherActorDeath = @(__original) function( _killer, _victim, _skill, _deathTile, _corpseTile, _fatalityType )
    {
        // A dying last flyer may already be absent from the live-air registry.
        local state = F.getState(_victim);
        local airborne = state != null && state.Stance == "airborne" && F.isEnabled();
        if (airborne != F.isAirborne(this.getActorOwnerSafe())) return;
        return __original(_killer, _victim, _skill, _deathTile, _corpseTile, _fatalityType);
    };
});

// §2.9.2: Reforged lone_wolf_effect evaluates q.isInValidPosition() via getInstancesOfFaction + tile distance (bypassing tile.IsOccupiedByActor).
hookIfExists("scripts/skills/effects/lone_wolf_effect", function(q)
{
    if (q.contains("isInValidPosition", true))
    {
        q.isInValidPosition = @(__original) function()
        {
            if (!F.anyAirborne())
                return __original();
            local c = this.getContainer();
            local actor = (c != null && !::MSU.isNull(c)) ? unwrap(c.getActor()) : null;
            if (actor == null || !actor.isPlacedOnMap())
                return false;
            local myTile = actor.getTile();
            local myID = actor.getID();
            local numWithinTwo = 0;
            foreach (ally in ::Tactical.Entities.getInstancesOfFaction(actor.getFaction()))
            {
                if (ally == null || ::MSU.isNull(ally) || ally.getID() == myID || !ally.isAlive() || ally.isDying() || !ally.isPlacedOnMap())
                    continue;
                if (ally.isNonCombatant() || !F.sameLayer(actor, ally))
                    continue;
                local d = ally.getTile().getDistanceTo(myTile);
                if (d == 1)
                    return false;
                if (d == 2)
                {
                    ++numWithinTwo;
                    if (numWithinTwo > 1)
                        return false;
                }
            }
            return true;
        };
    }
});

// §2.9.2: Reforged polearm adjacency lives at scripts/skills/special/rf_polearm_adjacency and evaluates getModifierForSkill.
hookIfExists("scripts/skills/special/rf_polearm_adjacency", function(q)
{
    q.getModifierForSkill = @(__original) function( _skill )
    {
        if (!F.anyAirborne()) return __original(_skill);
        local c = this.getContainer();
        local actor = (c != null && !::MSU.isNull(c)) ? unwrap(c.getActor()) : null;
        local selfObj = this;
        return withSameLayerNeighborsOnly(actor, function() { return __original.call(selfObj, _skill); });
    };
});

// §2.9.1 #18: Suppress redundant ZoC-ignore tooltip line on perk_rf_ghostlike when actor is already Airborne.
hookIfExists("scripts/skills/perks/perk_rf_ghostlike", function(q)
{
    q.onUpdate = @(__original) function( _properties )
    {
        if (!F.anyAirborne())
            return __original(_properties);
        local actor = this.getActorOwnerSafe();
        if (actor == null || !actor.isPlacedOnMap() || !this.isZOCIgnoreEnabled()) return;
        // Only six tiles can contribute. Never clear immunity from another source.
        local tile = actor.getTile(), balance = 0;
        for (local dir = 0; dir < 6; ++dir)
        {
            if (!tile.hasNextTile(dir)) continue;
            local other = tile.getNextTile(dir);
            if (!other.IsOccupiedByActor) continue;
            local unit = other.getEntity();
            if (F.sameLayer(actor, unit)) balance += unit.isAlliedWith(actor) ? 1 : -1;
        }
        if (balance >= 0) _properties.IsImmuneToZoneOfControl = true;
    };

    q.getTooltip = @(__original) function()
    {
        local ret = __original();
        local c = this.getContainer();
        local actor = (c != null && !::MSU.isNull(c)) ? unwrap(c.getActor()) : null;
        if (actor == null || !F.isAirborne(actor) || ret == null)
            return ret;
        local filtered = [];
        foreach (entry in ret)
        {
            if ("text" in entry && typeof entry.text == "string" && entry.text.find("控制区") != null)
                continue;
            filtered.push(entry);
        }
        return filtered;
    };
});
