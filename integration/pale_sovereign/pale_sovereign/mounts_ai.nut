// Pale Sovereign Cavalry System: Tactical Heuristic AI (Section 6.4 & 10.3).
// Campaign-wide for all factions (enemies, allies, pets, and heuristic Autopilot).
// Never gate core cavalry or anti-cavalry AI logic behind ::PaleSovereign.isActive().
local S = ::PaleSovereign, M = S.Mounts, mod = S.Mod;

// Register the unified mounted/anti-cavalry tactical behavior idempotently.
if (!("PaleMountedCharge" in ::Const.AI.Behavior.ID))
{
    local order = ::Const.AI.Behavior.Order.AttackDefault - 1;
    if (order < 1)
        order = 1;
    ::MSU.AI.addBehavior("PaleMountedCharge", "Pale.MountedCharge", order, ::Const.AI.Behavior.Score.Attack);
}

local AI = {
    BehaviorIDKey = "PaleMountedCharge",
    BehaviorScript = "scripts/ai/tactical/behaviors/ai_pale_mounted_charge",
    SkillIDs = {
        Charge = M.ChargeID,
        SpectralCharge = "actives.pale_spectral_charge",
        Slay = M.SlayID,
        Wheel = M.WheelID,
        Bite = "actives.pale_mount_bite",
        SerpentBite = "actives.pale_mount_serpent_bite",
        Devour = "actives.pale_mount_devour",
        Web = "actives.pale_mount_web"
    },
    DebugLog = false,
    LastDecisions = {}
};
M.AI <- AI;

// ------------------------- Safe Entity & Visibility Helpers -------------------------

AI.unwrap <- function( _obj )
{
    if (_obj == null || ::MSU.isNull(_obj))
        return null;
    return _obj instanceof ::WeakTableRef ? _obj.get() : _obj;
};

AI.isEntityValid <- function( _entity )
{
    local actor = this.unwrap(_entity);
    if (actor == null)
        return false;
    try
    {
        return actor.isAlive() && !actor.isDying() && actor.isPlacedOnMap();
    }
    catch (e)
    {
        return false;
    }
};

AI.isPlayerAlliedFaction <- function( _actor )
{
    local fac = _actor.getFaction();
    return fac == ::Const.Faction.Player || fac == ::Const.Faction.PlayerAnimals;
};

// Known opponents are live objects. A prior sighting is not permission to
// read the current position, turn status or equipment of a hidden opponent.
AI.mayTrackCurrentOpponent <- function( actor, foe )
{
    return !this.isPlayerAlliedFaction(actor) || (!foe.isHiddenToPlayer() && foe.getTile().IsVisibleForPlayer);
};

// Strict visibility guard: never allow skill.use on tiles invisible to the acting entity.
AI.isTileVisibleForAI <- function( _actor, _tile )
{
    if (_tile == null || _actor == null)
        return false;
    if (!_tile.IsVisibleForEntity)
        return false;
    if (this.isPlayerAlliedFaction(_actor))
    {
        if (!_tile.IsVisibleForPlayer)
            return false;
        if (_tile.IsOccupiedByActor)
        {
            local occ = this.unwrap(_tile.getEntity());
            if (occ != null && !occ.isAlliedWith(_actor) && occ.isHiddenToPlayer())
                return false;
        }
    }
    return true;
};

AI.isNavigating <- function()
{
    try { return ::Tactical.getNavigator().IsTravelling; }
    catch (e) { return false; }
};

AI.isUnderAutopilot <- function( _actor )
{
    if (_actor == null)
        return false;
    try
    {
        if ("Autopilot" in ::getroottable() && ::Autopilot != null)
            return ::Autopilot.isUnderAIControl(_actor);
    }
    catch (e) {}
    return false;
};

// Player-side AI riders include both Autopilot-controlled brothers and AI-controlled PlayerAnimals (Lich King & undead pets).
AI.isFriendlyAIRider <- function( _actor )
{
    if (this.isUnderAutopilot(_actor))
        return true;
    try
    {
        return _actor != null && _actor.getFaction() == ::Const.Faction.PlayerAnimals;
    }
    catch (e) {}
    return false;
};

AI.getTileFireHazard <- function( _tile )
{
    if (_tile == null)
        return false;
    try
    {
        local props = _tile.Properties;
        if (props != null && "Effect" in props && props.Effect != null)
        {
            local etype = "";
            if ("Type" in props.Effect && typeof props.Effect.Type == "string")
                etype = props.Effect.Type;
            if (etype.find("fire") != null || etype.find("flame") != null || etype.find("burn") != null)
                return true;
        }
    }
    catch (e) {}
    return false;
};

// 蛛魔每吃一次火多掉耐久，亡灵坐骑吃 150% 火伤：原版走位也不许停在火里
AI.isFireShy <- function( _state )
{
    return _state.Family.ID == "spider" || _state.Mount.FireLossMult > 1.0;
};

AI.hasNegativeTile <- function( _behavior, _tile, _actor )
{
    if (_tile == null)
        return true;
    local bad = false;
    if (_behavior != null)
    {
        try { bad = _behavior.hasNegativeTileEffect(_tile, _actor); }
        catch (e) { bad = false; }
    }
    if (bad)
        return true;
    try
    {
        if (_tile.Properties != null && _tile.Properties.IsMarkedForImpact)
            return true;
    }
    catch (e2) {}
    return this.getTileFireHazard(_tile);
};

AI.buildNavSettings <- function( _actor )
{
    local nav = ::Tactical.getNavigator();
    local settings = nav.createSettings();
    settings.ActionPointCosts = _actor.getActionPointCosts();
    settings.FatigueCosts = _actor.getFatigueCosts();
    settings.FatigueCostFactor = 0.0;
    settings.ActionPointCostPerLevel = _actor.getLevelActionPointCost();
    settings.FatigueCostPerLevel = _actor.getLevelFatigueCost();
    settings.MaxLevelDifference = _actor.getMaxTraversibleLevels();
    settings.AllowZoneOfControlPassing = false;
    settings.ZoneOfControlCost = ::Const.AI.Behavior.ZoneOfControlAPPenalty;
    settings.AlliedFactions = _actor.getAlliedFactions();
    settings.Faction = _actor.getFaction();
    return settings;
};

// Compute single-step AP cost for BFS refund estimation (terrain cost + uphill level cost).
// Returns 0 when terrain is marked impassable in _costs.
AI.computeStepAP <- function( _fromTile, _toTile, _costs, _levelAP, walker=null )
{
    local baseCost = 2;
    if (_costs != null && _toTile != null && _toTile.Type >= 0 && _toTile.Type < _costs.len())
    {
        baseCost = walker==null ? _costs[_toTile.Type] : M.mammothStepAP(walker,_toTile,_costs[_toTile.Type]);
        if (baseCost <= 0)
            return 0;
    }
    local lvlDiff = (_fromTile != null && _toTile != null) ? ::Math.max(0, _toTile.Level - _fromTile.Level) : 0;
    return baseCost + lvlDiff * _levelAP;
};

// Compute guaranteed non-overestimating light-cavalry AP refund earned from moving _stepTiles steps
// with total AP cost _stepAP. Matches P1 M.onMoved: only the first 2 normal steps of the turn
// refund min(1, max(0, stepAP - 1)). When _exactStepRefund is supplied from per-step BFS, use it.
AI.getExpectedLightRefund <- function( _actor, _state, _stepTiles, _stepAP, _exactStepRefund = null )
{
    if (_state == null || !_state.Riding || !M.isLight(_actor) || _stepTiles <= 0 || _stepAP <= 0)
        return 0;
    local remainingSlots = ::Math.max(0, 2 - _state.Turn.Refunded);
    if (remainingSlots <= 0)
        return 0;
    local eligibleSteps = ::Math.min(remainingSlots, _stepTiles);
    if (_exactStepRefund != null)
        return ::Math.max(0, ::Math.min(eligibleSteps, _exactStepRefund));
    if (_stepTiles == 1)
        return ::Math.min(eligibleSteps, M.lightRefund(_stepAP));
    // Verify minimum positive terrain AP cost on this actor so mixed 1-AP + 3-AP paths never overestimate refund.
    local minTerrainAP = 2;
    try
    {
        local costs = _actor.getActionPointCosts();
        if (costs != null)
        {
            minTerrainAP = 99;
            foreach (c in costs)
                if (c > 0 && c < minTerrainAP)
                    minTerrainAP = c;
            if (minTerrainAP == 99)
                minTerrainAP = 2;
        }
    }
    catch (e) { minTerrainAP = 2; }
    if (minTerrainAP >= 2)
        return eligibleSteps;
    // Strict non-overestimating lower bound when 1-AP terrain exists and no per-step breakdown is available.
    return 0;
};

AI.getSpectralChargeSkill <- function( _actor )
{
    if (_actor == null)
        return null;
    local skills = _actor.getSkills();
    if ("SpectralChargeID" in M && M.SpectralChargeID != null)
    {
        local sk = skills.getSkillByID(M.SpectralChargeID);
        if (sk != null)
            return sk;
    }
    foreach (sid in ["actives.pale_spectral_charge", "actives.pale_phantom_charge", "actives.pale_spirit_charge", "actives.pale_soul_charge"])
    {
        local sk = skills.getSkillByID(sid);
        if (sk != null)
            return sk;
    }
    return null;
};

// ------------------------- Role, Family & Escort Context -------------------------

AI.findMentor <- function( _actor )
{
    if (_actor == null)
        return null;
    if ("chief" in S)
    {
        try
        {
            local c = this.unwrap(S.chief());
            if (this.isEntityValid(c) && c.isAlliedWith(_actor))
                return c;
        }
        catch (e) {}
    }
    try
    {
        foreach (fac, list in ::Tactical.Entities.getAllInstances())
        {
            foreach (u in list)
            {
                local ent = this.unwrap(u);
                if (this.isEntityValid(ent) && ent.isAlliedWith(_actor) && M.isMentor(ent))
                    return ent;
            }
        }
    }
    catch (e2) {}
    return null;
};

AI.isLichKing <- function( _actor )
{
    if (_actor == null)
        return false;
    try
    {
        if ("isChampionAI" in S && S.isChampionAI(_actor) && S.isLich(S.mainPet()))
            return true;
    }
    catch (e) {}
    try
    {
        local skills = _actor.getSkills();
        if (skills.hasSkill("effects.pale_barrow_dread"))
            return true;
    }
    catch (e2) {}
    return false;
};

AI.isHeavyReloadWeapon <- function( _weapon )
{
    if (_weapon == null || _weapon == -1)
        return false;
    local wid = _weapon.getID();
    if (wid in M.LightCrossbows)
        return false;
    if (_weapon.isWeaponType(::Const.Items.WeaponType.Crossbow))
        return true;
    try
    {
        if ("Firearm" in ::Const.Items.WeaponType && _weapon.isWeaponType(::Const.Items.WeaponType.Firearm))
            return true;
    }
    catch (e) {}
    return false;
};

AI.getRoleProfile <- function( _actor )
{
    local state = M.getState(_actor);
    local isMounted = state != null && state.Riding;
    local isCavalry = M.isCavalry(_actor);
    local isWalker = M.isWalker(_actor);
    local famID = isMounted ? state.Family.ID : null;
    local mountID = isMounted ? state.Mount.ID : null;
    local tier = isMounted ? state.Mount.Tier : 0;
    local isLight = isMounted ? M.isLight(_actor) : false;
    local isSpectral = isMounted && state.Rider == "spectral";
    local mainItem = _actor.getItems().getItemAtSlot(::Const.ItemSlot.Mainhand);
    local isRanged = _actor.isArmedWithRangedWeapon();
    local isHeavyReload = isRanged && this.isHeavyReloadWeapon(mainItem);
    local hasMelee = M.getMainhandMelee(_actor) != null;

    local cName = "";
    try { cName = _actor.ClassName; } catch (e) { cName = ""; }
    local etype = -1;
    try { etype = _actor.getType(); } catch (e2) { etype = -1; }
    local isCrusader = false;
    try
    {
        if ("isCrusaderActor" in S && S.isCrusaderActor(_actor))
            isCrusader = true;
    }
    catch (e3) {}
    local isAncient = false;
    try
    {
        isAncient = _actor.getFlags().has("skeleton") || cName.find("skeleton") != null || cName.find("ancient") != null;
    }
    catch (e4) {}
    local isNobleHeavy = isMounted && famID == "horse" && !isLight && !isCrusader && !isAncient && !this.isPlayerAlliedFaction(_actor);
    local isFormation = false;
    try
    {
        if ("isFormationUndead" in S && S.isFormationUndead(_actor))
            isFormation = true;
    }
    catch (e5) {}

    return {
        IsMounted = isMounted,
        Caster = isMounted ? this.Casters.school(_actor) : null,
        IsCavalry = isCavalry,
        IsWalker = isWalker,
        State = state,
        FamilyID = famID,
        MountID = mountID,
        Tier = tier,
        IsLight = isLight,
        IsSpectral = isSpectral,
        IsRanged = isRanged,
        IsHeavyReloadRanged = isHeavyReload,
        HasMelee = hasMelee,
        IsLichKing = this.isLichKing(_actor),
        IsFormationUndead = isFormation,
        IsCrusader = isCrusader,
        IsNobleHeavy = isNobleHeavy,
        IsAncientEmpire = isAncient && !isLight && !this.isPlayerAlliedFaction(_actor),   // 只有重骑跟着方阵走；轻装骷髅骑手照常游击
        IsOrcBoar = isMounted && famID == "boar",
        IsGoblinSpider = isMounted && famID == "spider",
        IsRiderArcher = isMounted && isRanged,
        ClassName = cName,
        EntityType = etype
    };
};

AI.collectVisibleEnemies <- function( _behavior, _actor )
{
    local out = [];
    local seen = {};
    local agent = _behavior != null ? _behavior.getAgent() : null;
    if (agent != null)
    {
        foreach (op in agent.getKnownOpponents())
        {
            local foe = this.unwrap(op.Actor);
            if (!this.isEntityValid(foe) || !foe.isAttackable() || foe.isAlliedWith(_actor))
                continue;
            local tile = foe.getTile();
            if (!this.isTileVisibleForAI(_actor, tile))
                continue;
            local id = foe.getID();
            if (!(id in seen))
            {
                seen[id] <- true;
                out.push(foe);
            }
        }
    }
    if (out.len() == 0)
    {
        // Fallback for standalone controlled test invocations without a populated KnownOpponents list.
        try
        {
            foreach (fac, list in ::Tactical.Entities.getAllInstances())
            {
                foreach (u in list)
                {
                    local foe = this.unwrap(u);
                    if (!this.isEntityValid(foe) || !foe.isAttackable() || foe.isAlliedWith(_actor))
                        continue;
                    local tile = foe.getTile();
                    if (!this.isTileVisibleForAI(_actor, tile))
                        continue;
                    local id = foe.getID();
                    if (!(id in seen))
                    {
                        seen[id] <- true;
                        out.push(foe);
                    }
                }
            }
        }
        catch (e) {}
    }
    return out;
};

AI.collectAllies <- function( _actor )
{
    local cache = this.cacheFor(_actor);
    if (cache != null)
        return cache.Allies.map(@(_entry) _entry.Actor);
    local out = [], myID = _actor.getID();
    foreach (list in ::Tactical.Entities.getAllInstances())
        foreach (u in list)
        {
            local ally = this.unwrap(u);
            if (this.isEntityValid(ally) && ally.getID() != myID && ally.isAlliedWith(_actor))
                out.push(ally);
        }
    return out;
};

AI.countAlliesNear <- function( _actor, _tile, _range )
{
    local count = 0;
    foreach (ally in this.collectAllies(_actor))
        if (ally.getTile().getDistanceTo(_tile) <= _range)
            ++count;
    return count;
};

AI.minAllyDist <- function( _actor, _tile, _walkersOnly = false )
{
    local best = 99;
    foreach (ally in this.collectAllies(_actor))
        if (!_walkersOnly || M.isWalker(ally))
            best = ::Math.min(best, ally.getTile().getDistanceTo(_tile));
    return best;
};

AI.hasAlliedInfantryContact <- function( _actor )
{
    local cache = this.cacheFor(_actor);
    if (cache != null)
        return cache.WalkerContact;
    foreach (ally in this.collectAllies(_actor))
        if (M.isWalker(ally) && ally.getTile().hasZoneOfControlOtherThan(ally.getAlliedFactions()))
            return true;
    return false;
};

// Detect enemy cavalry that can threaten/charge a VIP tile (e.g., Mentor) this round.
AI.getIncomingCavalryThreats <- function( _vip, _enemies )
{
    local threats = [];
    if (!this.isEntityValid(_vip))
        return threats;
    local vipTile = _vip.getTile();
    foreach (foe in _enemies)
    {
        if (!M.isCavalry(foe) || foe.getMoraleState() == ::Const.MoraleState.Fleeing || foe.getCurrentProperties().IsStunned)
            continue;
        local dist = foe.getTile().getDistanceTo(vipTile);
        local st = M.getState(foe);
        if (st != null && st.Riding && st.Family.Charge != null && M.getChargeBlock(foe) == null)
        {
            local cRange = M.chargeRange(st);
            if (dist <= cRange + 3)
            {
                local directPlans = M.planCharge(foe, vipTile, foe.getTile());
                local landingIDs = {};
                foreach (pl in directPlans)
                    landingIDs[pl.Landing.ID] <- pl.Landing;
                if (directPlans.len() > 0 || dist <= cRange + 2)
                {
                    threats.push({
                        Actor = foe,
                        Distance = dist,
                        DirectCharge = directPlans.len() > 0,
                        LandingTiles = landingIDs
                    });
                }
            }
        }
        else if (dist <= 4)
        {
            threats.push({
                Actor = foe,
                Distance = dist,
                DirectCharge = false,
                LandingTiles = {}
            });
        }
    }
    return threats;
};

// Build Mentor / master escort context for Lich King and player-side mounts (Section 10.3).
AI.getMasterContext <- function( _actor, _role, _enemies )
{
    local ctx = {
        HasMentor = false,
        Mentor = null,
        MentorTile = null,
        MentorHurt = false,
        ThreatLevel = 0,          // 0 safe, 1 approaching (<=3), 2 close (<=2) or cav charge threat, 3 immediate ZoC / crisis
        DirectThreatIDs = {},
        AdjacentThreats = [],
        IncomingCav = [],
        BlockLandingIDs = {}
    };
    if (!this.isPlayerAlliedFaction(_actor) || M.isMentor(_actor))
        return ctx;
    local mentor = this.findMentor(_actor);
    if (!this.isEntityValid(mentor))
        return ctx;

    local mTile = mentor.getTile();
    local mIndicted = mentor.getSkills().hasSkill("effects.pale_crusader_indicted");
    local mZoc = mTile.getZoneOfControlCountOtherThan(mentor.getAlliedFactions());
    local mHurt = mIndicted || mentor.getHitpointsPct() <= 0.70 || mZoc >= 2;
    ctx.HasMentor = true;
    ctx.Mentor = mentor;
    ctx.MentorTile = mTile;
    ctx.MentorHurt = mHurt;

    foreach (foe in _enemies)
    {
        if (foe.getMoraleState() == ::Const.MoraleState.Fleeing)
            continue;
        local d = foe.getTile().getDistanceTo(mTile);
        if (!S.Flight.sameLayer(foe, mentor))
        {
            if (S.Flight.AI.canFlyerThreatenTile(foe, mTile, foe.isTurnDone()) && this.actsBeforeNextTurn(foe, mentor))
            {
                ctx.ThreatLevel = ::Math.max(ctx.ThreatLevel, mHurt ? 3 : 2);
                ctx.DirectThreatIDs[foe.getID()] <- mHurt ? 3 : 2;
            }
            continue;
        }
        if (d == 1 && ::Math.abs(foe.getTile().Level - mTile.Level) <= 1)
        {
            ctx.ThreatLevel = 3;
            ctx.DirectThreatIDs[foe.getID()] <- 3;
            ctx.AdjacentThreats.push(foe);
        }
        else if (d == 2 && ::Math.abs(foe.getTile().Level - mTile.Level) <= 1)
        {
            if (ctx.ThreatLevel < (mHurt ? 3 : 2))
                ctx.ThreatLevel = mHurt ? 3 : 2;
            ctx.DirectThreatIDs[foe.getID()] <- 2;
        }
        else if (d == 3 && foe.getTile().getZoneOfControlCountOtherThan(foe.getAlliedFactions()) == 0)
        {
            if (ctx.ThreatLevel < 1)
                ctx.ThreatLevel = 1;
            ctx.DirectThreatIDs[foe.getID()] <- 1;
        }
    }

    ctx.IncomingCav = this.getIncomingCavalryThreats(mentor, _enemies);
    foreach (ct in ctx.IncomingCav)
    {
        if (ct.DirectCharge)
        {
            if (ctx.ThreatLevel < 2)
                ctx.ThreatLevel = 2;
            ctx.DirectThreatIDs[ct.Actor.getID()] <- ::Math.max(2, (ct.Actor.getID() in ctx.DirectThreatIDs) ? ctx.DirectThreatIDs[ct.Actor.getID()] : 2);
            foreach (tid, tObj in ct.LandingTiles)
                ctx.BlockLandingIDs[tid] <- tObj;
        }
    }
    return ctx;
};

// ------------------------- Combat Outcome & Baseline Estimators -------------------------

AI.querySafeTargetValue <- function( _behavior, _actor, _target, _skill = null )
{
    local val = 1.0;
    if (_behavior != null)
    {
        local ratings = null, id = 0;
        local cache = _actor == null ? null : this.cacheFor(_actor);
        if (cache != null && "PlanASurvey" in cache && _behavior == cache.Behavior && _skill != null && _target != null)
        {
            local bySkill = cache.PlanASurvey.Values;
            if (!(_skill in bySkill)) bySkill[_skill] <- {};
            ratings = bySkill[_skill];
            id = _target.getID();
            if (id in ratings) return ratings[id];
        }
        try { val = _behavior.queryTargetValue(_actor, _target, _skill); }
        catch (e) { return 1.0; }
        if (ratings != null) ratings[id] <- val <= 0.0 ? 0.0 : val;
    }
    else if (_skill != null && _target != null)
    {
        // Headless fallback (no behavior hook active): mirror single web/net rules once.
        try
        {
            local sid = _skill.getID();
            if (sid == M.SlayID && _actor != null && (!M.isWalker(_actor) || M.isCavalry(_actor)))
                return 0.0;
            if ((sid == "actives.throw_net" || sid == "actives.rf_net_pull" || sid == this.SkillIDs.Web) && M.getNetBlock(_target) != null)
                return 0.0;
            if (sid == this.SkillIDs.Web)
            {
                local tState = M.getState(_target);
                if (tState != null && tState.Riding)
                {
                    if (this.isChargeCapable(_target) && M.chargeCooldownLeft(tState) == 0)
                        val *= 1.50;
                    else if (M.countAdjacentEnemies(_target) >= 2)
                        val *= 0.60;
                }
            }
        }
        catch (e) {}
    }
    if (val <= 0.0)
        val = 0.0;
    return val;
};

AI.isHighValueBackliner <- function( _target )
{
    if (_target == null)
        return false;
    local skills = _target.getSkills();
    if (_target.isArmedWithRangedWeapon())
        return true;
    foreach (sid in ["actives.raise_undead", "actives.bgp_necro_raise", "actives.horror", "actives.miasma",
        "actives.root", "actives.insect_swarm", "actives.hex", "actives.sleep", "actives.rally_the_troops",
        "actives.pale_crusader_redemption", "actives.pale_crusader_sanctify", "actives.pale_crusader_indictment",
        "actives.pale_weaken", "actives.orc_shaman_skull_crack"])
    {
        if (skills.hasSkill(sid))
            return true;
    }
    return false;
};

AI.isHighValueUndead <- function( _target )
{
    if (_target == null)
        return false;
    if (M.isMentor(_target) || this.isLichKing(_target))
        return true;
    local skills = _target.getSkills();
    if (skills.hasSkill("racial.pale_ghost") || skills.hasSkill("racial.ghost") || skills.hasSkill("effects.pale_barrow_dread"))
        return true;
    if (_target.getFlags().has("PalePermanentUndead"))
        return _target.getHitpointsMax() >= 85 || _target.getArmorMax(::Const.BodyPart.Body) >= 180;
    return false;
};

// Inspect whether a push of _pushTiles from _landing through _targetTile will slam into an obstacle/unit.
AI.predictWallSlam <- function( _target, _landing, _targetTile, _pushTiles )
{
    if (_pushTiles <= 0 || _target == null || _landing == null || _targetTile == null)
        return { CanPush = false, Blocked = false, FallLevels = 0 };
    local props = _target.getCurrentProperties();
    if (props.IsRooted || props.IsImmuneToKnockBackAndGrab || M.hasPhysicalMount(_target))
        return { CanPush = false, Blocked = false, FallLevels = 0 };

    local dir = _landing.getDirectionTo(_targetTile);
    if (_pushTiles == 1)
    {
        foreach (offset in [0, 5, 1])
        {
            local way = (dir + offset) % 6;
            if (_targetTile.hasNextTile(way))
            {
                local nt = _targetTile.getNextTile(way);
                if (nt.IsEmpty && nt.Level - _targetTile.Level <= 1)
                    return { CanPush = true, Blocked = false, FallLevels = ::Math.max(0, _targetTile.Level - nt.Level - 1) };
            }
        }
        return { CanPush = false, Blocked = true, FallLevels = 0 };
    }

    local cur = _targetTile, moved = 0, blocked = false;
    for (local i = 0; i < _pushTiles; ++i)
    {
        if (!cur.hasNextTile(dir))
        {
            blocked = true;
            break;
        }
        local nt = cur.getNextTile(dir);
        if (!nt.IsEmpty || nt.Level - cur.Level > 1)
        {
            blocked = true;
            break;
        }
        cur = nt;
        ++moved;
    }
    return { CanPush = moved > 0, Blocked = blocked, FallLevels = ::Math.max(0, _targetTile.Level - cur.Level - 1) };
};

// Estimate incoming passive brace risk for a charge plan (respecting BlocksSpears x0.75).
AI.estimateBraceInfo <- function( _actor, _state, _plan )
{
    local out = { CanBrace = false, HitProb = 0.0, ExpectedIncoming = 0.0 };
    if (!_plan.Brace)
        return out;
    local target = _plan.Target;
    local braceSkill = M.getBraceSkill(target);
    if (braceSkill == null)
        return out;
    out.CanBrace = true;
    local hit = 50;
    try { hit = braceSkill.getHitchance(_actor); } catch (e) { hit = 50; }
    out.HitProb = ::Math.maxf(0.05, ::Math.minf(0.95, hit * 0.01));
    local dmg = 45.0;
    try
    {
        local exp = braceSkill.getExpectedDamage(_actor);
        dmg = exp.HitpointDamage + exp.DirectDamage + exp.ArmorDamage * 0.35;
    }
    catch (e2) { dmg = 45.0; }
    local activeArmor = M.getActiveArmor(_state);
    if (activeArmor != null && activeArmor.BlocksSpears)
        dmg *= 0.75;
    out.ExpectedIncoming = dmg * out.HitProb;
    return out;
};

// Weapon-stage hit chance at the landing tile (shared with the HUD) and expected damage, cached per target and landing situation.
AI.estimateChargeWeapon <- function( _actor, _state, _plan, _attack )
{
    local target = _plan.Target, id = target.getID(), cache = this.cacheFor(_actor);
    local pTier = ("PincerTier" in _plan) ? _plan.PincerTier : (_plan.Pincer ? 1 : 0);
    local key = id + ":" + _plan.Landing.Level + ":" + M.countHostilesAround(_actor, _plan.Landing) + ":" + pTier + ":" + _plan.Startled + ":" + (_actor.getTile().getDistanceTo(_plan.TargetTile) == 1);
    if (cache != null && key in cache.Hit)
        return cache.Hit[key];
    local out = { Hit = 55, HP = 35.0, Armor = 35.0 };
    try { out.Hit = M.getChargeWeaponHitchance(_actor, target, _plan); }
    catch (e) { try { out.Hit = _attack.getHitchance(target); } catch (e2) { out.Hit = 55; } }
    if (cache != null && id in cache.Weapon)
    {
        out.HP = cache.Weapon[id].HP;
        out.Armor = cache.Weapon[id].Armor;
    }
    else
    {
        try
        {
            local exp = _attack.getExpectedDamage(target);
            out.HP = exp.HitpointDamage + exp.DirectDamage;
            out.Armor = exp.ArmorDamage;
        }
        catch (e3) {}
        if (cache != null)
            cache.Weapon[id] <- { HP = out.HP, Armor = out.Armor };
    }
    if (cache != null)
        cache.Hit[key] <- out;
    return out;
};

// Simulate two-stage charge outcome aligned 1:1 with mounts_charge.nut (Section 3.4, 3.7, 12 #58).
AI.estimateChargeOutcome <- function( _actor, _state, _plan )
{
    local target = _plan.Target;
    local rules = _state.Family.Charge;
    local braceInfo = this.memo(_actor, "brace:" + target.getID(), @() AI.estimateBraceInfo(_actor, _state, _plan));
    local expRam = braceInfo.CanBrace
        ? (braceInfo.HitProb * _plan.Braced.Total + (1.0 - braceInfo.HitProb) * _plan.Ram.Total)
        : _plan.Ram.Total * 1.0;

    // Stage 1: guaranteed ram damage to body (20% direct, 100% armor).
    local tBodyArmor = target.getArmor(::Const.BodyPart.Body);
    local tHP = target.getHitpoints();
    local ramDirect = expRam * 0.2;
    local ramOverflow = ::Math.maxf(0.0, expRam * 0.8 - tBodyArmor);
    local ramRiderHP = ramDirect + ramOverflow;
    local ramWear = ::Math.minf(tBodyArmor * 1.0, expRam);
    local targetStaysMounted = M.isCavalry(target);
    local ramDismounts = false;
    local mountDurLeft = 0;

    if (M.hasPhysicalMount(target))
    {
        local tState = M.getState(target);
        local splitRes = M.split({
            HP = M.floor(ramRiderHP),
            Wear = M.floor(ramWear),
            Share = M.shareOf(tState.Family.ID, tState.Rider, tState.Record.Mount,tState.Record),
            Durability = tState.Record.Dur,
            Saddle = tState.Record.ArmorVal,
            Direct = 0.2,
            Kind = "normal",
            LossMult = 1.0
        });
        ramRiderHP = splitRes.RiderHP * 1.0;
        mountDurLeft = tState.Record.Dur - splitRes.DurabilityLoss;
        if (splitRes.DurabilityLoss >= tState.Record.Dur)
        {
            targetStaysMounted = false;
            ramDismounts = true;
        }
    }

    if (::Elemental.enabled())
    {
        ramRiderHP*=1.0-::Elemental.sheet(target).Values[0]*0.01;
        if (::Elemental.has(target,"effects.pale_guard_shield")) ramRiderHP=0.0;
    }
    local ramKills = ramRiderHP >= tHP;

    // Stage 2: weapon attack using post-ram target identity (Section 3.4 & 12 #58).
    local weaponExpDmg = 0.0;
    local weaponHitProb = 0.0;
    local weaponOnHit = 0.0;
    local trampleExp = 0.0;
    local attackSkill = AI.previewSwing(_actor);
    if (!ramKills && attackSkill != null)
    {
        local estimate = this.estimateChargeWeapon(_actor, _state, _plan, attackSkill);
        local hit = estimate.Hit, rawHP = estimate.HP, rawArm = estimate.Armor;
        // Adjust if target dismounts before weapon stage (spear loses its +5 anti-cavalry hit).
        local desc = M.describeAttack(attackSkill, _actor);
        if (ramDismounts && desc.Spear && desc.Piercing)
            hit -= 5;
        weaponHitProb = ::Math.maxf(0.05, ::Math.minf(0.95, hit * 0.01));

        // If target dismounts during ram, weapon stage drops anti-cavalry multiplier.
        if (ramDismounts && desc.Melee)
        {
            local antiMult = M.antiCavalryMult(desc.Spear || desc.Polearm, true, desc.Piercing, desc.Long);
            if (antiMult > 1.0)
            {
                rawHP /= antiMult;
                rawArm /= antiMult;
            }
        }
        rawArm *= rules.ArmorDamageMult;
        local mainWep = M.getMainhandMelee(_actor);
        local lanceShieldBreakBonus = 0.0;
        if (M.isLance(mainWep))
        {
            local lDist = ::Math.max(2, _plan.Distance);
            rawHP *= 1.0 + lDist * M.LanceChargeDmgPerTile * 0.01;
            rawArm *= 1.0 + lDist * M.LanceChargeArmorPerTile * 0.01;
            if (("isConsecratedItem" in S) && S.isConsecratedItem(mainWep) && ("isUndeadTarget" in S) && S.isUndeadTarget(target))
                rawHP *= 1.15;
            // Even when blocked by a shield, a couched lance slams the shield for 40-75 damage (high shield-shatter value).
            local tShield = target.getOffhandItem();
            if (tShield != null && tShield != -1 && tShield.isItemType(::Const.Items.ItemType.Shield) && tShield.getCondition() > 0)
            {
                local sRng = M.getLanceShieldDamageRange(mainWep);
                local avgSh = (sRng[0] + sRng[1]) * 0.5;
                local shDef = M.getTargetShieldDefense(target, attackSkill);
                local blockProb = ::Math.minf(1.0 - weaponHitProb, ::Math.maxf(0.0, shDef * 0.02));
                local shatterFactor = tShield.getCondition() <= avgSh ? 1.35 : 0.85;
                lanceShieldBreakBonus = blockProb * avgSh * 0.45 * shatterFactor;
            }
        }
        if (::Elemental.enabled())
        {
            local estimateHit=::Elemental.preview(_actor,target,attackSkill,rawHP,rawArm,::Math.maxf(0.0,tBodyArmor-ramWear),rawHP+rawArm);
            rawHP=estimateHit.HP;
            rawArm=estimateHit.Wear;
            lanceShieldBreakBonus+=(estimateHit.Extra+estimateHit.Mount*0.45)*weaponHitProb;
        }
        weaponOnHit = rawHP + ::Math.minf(ramWear, rawArm) * 0.25; // the ram already stripped part of the armor in front of the weapon
        weaponExpDmg = (rawHP + rawArm * 0.35) * weaponHitProb + lanceShieldBreakBonus;

        if (M.hasPerk(_actor, "Trample") && _plan.Distance >= rules.TrampleMin)
        {
            local trRange = M.TrampleDamage[_state.Mount.Tier];
            if (trRange != null)
                trampleExp = (trRange[0] + trRange[1]) * 0.5 * weaponHitProb;
        }
    }

    local pushInfo;
    if (_state.Family.ID=="mammoth")
    {
        local line=::PaleSovereign.FH.mammothLine(_actor,target,_plan.Landing,true);
        pushInfo={CanPush=line.Steps>0,Blocked=line.Mode=="wall",FallLevels=line.Fall,
            Friendly=line.Other!=null && _actor.isAlliedWith(line.Other),ActorHit=line.Mode=="actor",Steps=line.Steps};
    }
    else pushInfo=this.predictWallSlam(target, _plan.Landing, _plan.TargetTile, rules.Push);
    // Kill chance = P(weapon connects) x P(ram + on-hit damage covers the remaining hitpoints, +-25% roll spread).
    local lethal = 1.0;
    if (!ramKills)
    {
        local need = ::Math.maxf(1.0, tHP - ramRiderHP), onHit = weaponOnHit + (weaponHitProb > 0.0 ? trampleExp / weaponHitProb * 0.45 : 0.0);
        lethal = weaponHitProb * ::Math.maxf(0.0, ::Math.minf(1.0, (onHit / need - 0.75) / 0.5));
    }
    // Horse/boar pushes cannot move a rider, but resolvePull() costs him 10 durability or throws him off outright.
    local pullDismount = 0.0;
    if (_state.Family.ID!="mammoth" && rules.Push > 0 && targetStaysMounted && !ramKills && M.hasPhysicalMount(target) && !target.getCurrentProperties().IsRooted)
    {
        local tState = M.getState(target), pull = M.pullRule(tState);
        pullDismount = (mountDurLeft * 100 < pull.Threshold * tState.Record.DurMax || mountDurLeft <= pull.Loss) ? weaponHitProb : 0.0;
    }
    return {
        BraceInfo = braceInfo,
        ExpectedRam = expRam,
        RamKills = ramKills,
        RamDismounts = ramDismounts,
        TargetStaysMounted = targetStaysMounted,
        WeaponHitProb = weaponHitProb,
        WeaponExpectedDmg = weaponExpDmg,
        TrampleExpected = trampleExp,
        TotalExpectedDmg = ramRiderHP + ::Math.minf(ramWear, expRam) * 0.35 + weaponExpDmg + trampleExp, // 冲撞掉的护甲与武器伤害同一折算
        LethalChance = lethal,
        PullDismount = pullDismount,
        PushInfo = pushInfo
    };
};

// Estimate the best ordinary (non-charge, non-slay) attack currently available to _actor so special actions
// are always compared against standing attacks and waiting (Section 10.3 #2).
AI.estimateNormalBaseline <- function( _behavior, _actor, _role, _enemies )
{
    local out = { Score = 0.0, BestSkill = null, BestTarget = null, LethalTarget = null, ExpectedDmg = 0.0, HitChance = 0 };
    local cache = this.cacheFor(_actor);
    local view = cache != null && "PlanASurvey" in cache && cache.Behavior == _behavior
        && cache.PlanASurvey.Visible == _enemies ? cache.PlanASurvey : null;
    if (view != null)
    {
        if ("Baseline" in view) return view.Baseline;
        if (!this.DebugLog && !this.PlanA.needsBaseline(_actor, _role)) return out;
    }
    local origin = _actor.getTile();
    local scoreBase = ::Const.AI.Behavior.Score.Attack;
    local skills = _actor.getSkills().m.Skills;

    foreach (sk in skills)
    {
        if (sk == null || sk.isGarbage() || !sk.isActive() || !sk.isAttack() || !sk.isTargeted() || sk.isHidden())
            continue;
        local sid = sk.getID();
        if (sid == M.ChargeID || sid == M.SlayID || sid == this.SkillIDs.Bite || sid == this.SkillIDs.SerpentBite
            || sid == this.SkillIDs.Web || sid == this.SkillIDs.SpectralCharge)
            continue;
        if (!sk.isUsable() || !sk.isAffordable())
            continue;
        local minR = sk.getMinRange(), maxR = sk.getMaxRange() + (sk.isRanged() ? origin.Level : 0);
        foreach (foe in _enemies)
        {
            local ft = foe.getTile();
            local d = origin.getDistanceTo(ft);
            if (d < minR || d > maxR || !sk.isUsableOn(ft))
                continue;
            local tv = this.querySafeTargetValue(_behavior, _actor, foe, sk);
            local hit = 50;
            try { hit = sk.getHitchance(foe); } catch (e) { hit = 50; }
            local dmg = 30.0;
            try
            {
                local exp = sk.getExpectedDamage(foe);
                dmg = exp.HitpointDamage + exp.DirectDamage;
            }
            catch (e2) {}
            local sc = scoreBase * ::Math.maxf(0.4, tv);
            if (dmg >= foe.getHitpoints() && hit >= 45)
                sc *= 1.35;
            if (sc > out.Score)
            {
                out.Score = sc;
                out.BestSkill = sk;
                out.BestTarget = foe;
                out.ExpectedDmg = dmg * (hit * 0.01);
                out.HitChance = hit;
                if (dmg >= foe.getHitpoints() && hit >= 45)
                    out.LethalTarget = foe;
            }
        }
    }
    if (view != null) view.Baseline <- out;
    return out;
};

// Count safe escape tiles around a landing tile (for post-charge survivability check).
AI.countEscapeTiles <- function( _actor, _landing, _wheelRange )
{
    local count = 0, allies = _actor.getAlliedFactions();
    for (local d = 0; d < 6; ++d)
    {
        if (!_landing.hasNextTile(d))
            continue;
        local n = _landing.getNextTile(d);
        if (!n.IsEmpty || ::Math.abs(n.Level - _landing.Level) > 1)
            continue;
        if (!n.hasZoneOfControlOtherThan(allies))
            ++count;
        else if (_wheelRange >= 2)
        {
            for (local d2 = 0; d2 < 6; ++d2)
            {
                if (!n.hasNextTile(d2))
                    continue;
                local n2 = n.getNextTile(d2);
                if (n2.IsEmpty && ::Math.abs(n2.Level - n.Level) <= 1 && !n2.hasZoneOfControlOtherThan(allies))
                {
                    ++count;
                    break;
                }
            }
        }
    }
    return count;
};

// ------------------------- 1. Charge Plan Scorer & Searcher -------------------------

AI.scoreChargePlan <- function( _behavior, _actor, _plan, _stepAP, _stepFat, _role, _masterCtx, _baseline )
{
    local state = _role.State;
    local family = state.Family;
    local rules = family.Charge;
    local target = _plan.Target;
    local landing = _plan.Landing;
    local attackSkill = AI.previewSwing(_actor);
    local scoreBase = ::Const.AI.Behavior.Score.Attack;

    local res = {
        Score = 0.0,
        Value = 0.0,
        Risk = 0.0,
        FamilyBonus = 0.0,
        EscortBonus = 0.0,
        Priority = "normal",
        RejectReason = "",
        Outcome = null
    };

    if (this.memo(_actor, "negative:" + landing.ID, @() AI.hasNegativeTile(_behavior, landing, _actor)))
    {
        res.RejectReason = "negative_landing_tile";
        return res;
    }

    local outcome = this.estimateChargeOutcome(_actor, state, _plan);
    res.Outcome = outcome;

    local tv = this.memo(_actor, "target:" + target.getID(), @() AI.querySafeTargetValue(_behavior, _actor, target, attackSkill));
    if (tv <= 0.0)
    {
        res.RejectReason = "zero_target_value";
        return res;
    }

    local air = "ChargeMode" in _plan && _plan.ChargeMode == "air";
    local adjEnemies = this.memo(_actor, "landing_count:" + landing.ID + ":" + air,
        @() S.Flight.countSameLayerHostilesAtTile(_actor, landing, air));
    if (_role.Caster!=null && !this.Casters.acceptCharge(_actor,_plan,outcome,adjEnemies))
    {
        res.RejectReason="caster_keeps_distance";
        return res;
    }
    // Core offensive value: target value + expected 2-stage damage + pincer + lethal + utility effects.
    local value = tv * this.Tactics.ChargeTarget + outcome.TotalExpectedDmg * this.Tactics.DamageValue;
    if (this.isPlayerAlliedFaction(_actor)) value += this.PlanA.intercept(_actor, target, air, outcome, landing);
    value += this.Tactics.ChargeFocus * this.getFocusWorth(_actor, target, outcome.TotalExpectedDmg) * this.Tactics.DamageValue;
    value += (outcome.RamKills ? this.Tactics.ChargeKill + 0.10 : this.Tactics.ChargeKill) * outcome.LethalChance;
    if (outcome.RamDismounts)
        value += 0.55;
    value += 0.75 * outcome.PullDismount;
    local pTier = ("PincerTier" in _plan) ? _plan.PincerTier : (_plan.Pincer ? 1 : 0);
    if (pTier == 2)
        value += 0.80;
    else if (pTier == 1)
        value += 0.45;
    else
        value += this.memo(_actor, "setup:" + target.getID() + ":" + landing.ID, @() AI.getPincerSetup(_actor, target, landing));
    if (M.hasPerk(_actor, "Trample"))
        value += 0.35 * outcome.LethalChance; // Trample refunds 2 AP on kill
    if (M.hasPerk(_actor, "Hooves"))
        value += 0.15 * ::Math.min(3, adjEnemies);

    // Risk deductions (Section 6.4 & 10.3).
    local risk = 0.0;
    if (_plan.Hazard > 0)
    {
        if (rules.IgnorePushback || ("IgnorePushback" in _plan && _plan.IgnorePushback))
            risk += _plan.Hazard * 0.45; // Damage remains, but the wall cannot cancel impact by repelling the charger.
        else
            risk += _plan.Hazard * 2.20; // Repelled charge cancels both ram & weapon!
    }
    if (outcome.BraceInfo.CanBrace)
    {
        local ramLoss = (_plan.Ram.Total - _plan.Braced.Total) * outcome.BraceInfo.HitProb;
        risk += 0.55 + outcome.BraceInfo.ExpectedIncoming * 0.022 + ramLoss * 0.025;
    }
    if (_plan.Zones > 0 && !rules.IgnoreZoneOfControl)
        risk += _plan.Zones * 0.70;
    if (_plan.Startled && family.IsHorse)
        risk += 0.45;

    // Landing bogging & encirclement evaluation via P1 M.bog().
    local hasCombat = M.hasPerk(_actor, "Combat");
    local bogInfo = M.bog(family.Reach, adjEnemies, state.Mount.BogTolerance, hasCombat,state.Record);
    local durPct = state.Record.DurMax > 0 ? (state.Record.Dur * 1.0 / state.Record.DurMax) : 1.0;
    local pullRule = M.pullRule(state);
    local lowMountDur = state.Record.Dur * 100 < pullRule.Threshold * state.Record.DurMax;

    local pressure = this.memo(_actor, "landing_pressure:" + landing.ID + ":" + air,
        @() AI.landingPressure(_actor, landing, air, lowMountDur));
    risk += pressure * (1.0 - 0.55 * outcome.LethalChance) * (durPct < 0.50 ? 1.35 : 1.0);
    if (_actor.getFlags().has("FH_Boss") || _actor.getFlags().has("PaleCrusaderBoss"))
    {
        local backed=this.memo(_actor,"escort_cover:"+landing.ID,@() AI.countAlliesNear(_actor,landing,2))>0;
        if (!backed && adjEnemies>=2)
            risk+=(adjEnemies-1)*(durPct<=0.5 || _actor.getHitpointsPct()<0.45?0.80:0.44)*(1.0-0.60*outcome.LethalChance);
        if (backed && !target.isTurnDone()) value+=0.20;
        if (this.isHighValueBackliner(target) && !target.isTurnDone()) value+=0.32;
        if (target.getMoraleState()==::Const.MoraleState.Fleeing && !backed) risk+=0.70;
        if ("ChargeMode" in _plan && _plan.ChargeMode=="dive" && _actor.getSkills().hasSkill("effects.pale_fh_aerie_dive") &&
            !target.getSkills().hasSkill("effects.staggered") && !target.isTurnDone()) value+=0.36;
    }
    if (!target.isTurnDone() && !target.getCurrentProperties().IsStunned)
    {
        value += 0.40 * outcome.LethalChance;
        if (this.isHighValueBackliner(target)) value += 0.24;
    }
    if (air && M.getMountFatigueAvailable(_actor) - _stepFat - AI.previewChargeCost(state, _actor).MountFatigue < S.Flight.getHoverFatigue(_actor))
        risk += 1.40;

    if (bogInfo.Level == 1)
        risk += 0.30;
    else if (bogInfo.Level == 2)
        risk += 0.95;
    else if (bogInfo.Level >= 3)
        risk += 1.85 + 0.40 * (adjEnemies - 4); // >= 4 adjacent blocks Wheel About too! Each further foe costs another 5 defense.

    if (lowMountDur)
    {
        risk += 0.50 + adjEnemies * 0.25;
        if (M.isBracing(target))
            risk += 0.45;
    }

    // Escape route & isolation check.
    local escapes = this.memo(_actor, "escape:" + landing.ID, @() AI.countEscapeTiles(_actor, landing, family.WheelRange));
    if (escapes == 0 && adjEnemies >= 2)
        risk += 0.55;
    local allyDist = this.memo(_actor, "ally:" + landing.ID, @() AI.minAllyDist(_actor, landing, false));
    if (allyDist >= 5 && allyDist < 99 && adjEnemies >= 2)
        risk += 0.45 + (allyDist - 4) * 0.15;

    // Lone dives: free enemies around the landing minus allies there or riders able to follow up this round.
    risk += this.Tactics.LoneRisk * this.memo(_actor, "alone:" + landing.ID, @() AI.countUnsupported(_behavior, _actor, _role, landing));
    // Combined arms: while our infantry line has not made contact, do not outrun it.
    risk += this.Tactics.LineGap * this.memo(_actor, "line:" + landing.ID, @() AI.getLineGap(_actor, landing));

    // Step cost & fatigue drain penalty (plus preserve follow-up attack AP when charging directly).
    risk += _stepAP * 0.08 + _stepFat * 0.008;
    // AP and fatigue left at the landing tile buy a full follow-up swing: worth a second weapon hit.
    local chCost2 = AI.previewChargeCost(state, _actor);
    // Price both rider fatigue (10 + weapon-1 cost) and mount fatigue (step + charge gallop cost).
    if (chCost2 != null)
        risk += this.getFatiguePrice(_actor, chCost2.RiderFatigue) + this.getMountFatiguePrice(_actor, chCost2.MountFatigue + _stepFat);
    if (chCost2 != null && attackSkill != null)
    {
        local apLeft = _actor.getActionPoints() - _stepAP - chCost2.AP, fatLeft = _actor.getFatigueMax() - _actor.getFatigue() - chCost2.RiderFatigue;
        value += this.getChargeFollowUp(_behavior, _actor, _role, _plan, outcome, apLeft, fatLeft, M.getMountFatigueAvailable(_actor) - _stepFat - chCost2.MountFatigue) * 0.012;
        // 圣教军：武器命中又添一层圣怒，落地可以接圣击
        if (_role.IsCrusader && !outcome.RamKills)
        {
            local holy = this.getSmiteFollowUp(_actor, apLeft, fatLeft);
            if (holy > 0)
                value += apLeft >= attackSkill.getActionPointCost() ? holy * outcome.WeaponHitProb * 0.012 : 0.15 + (outcome.WeaponExpectedDmg + holy * outcome.WeaponHitProb) * outcome.WeaponHitProb * 0.012;
        }
    }
    local hpPct = _actor.getHitpointsPct();
    if (hpPct < 0.45)
        risk += (0.45 - hpPct) * 1.8;
    if (this.isAllIn(_actor))
        risk *= 0.2;

    // ---------------- 7-Family Differentiated Preferences (Section 6.4) ----------------
    local famBonus = 0.0;
    local fid = family.ID;

    if (fid == "horse")
    {
        // High-impact straight charge, flank pincer, formation breaking (push off high ground / break shieldwall).
        if (!_plan.Turned && _plan.Distance >= 3)
            famBonus += 0.35 + (_plan.Distance - 3) * 0.20;
        if (_plan.Turned && rules.TurnDowngrades)
            famBonus -= 0.18;
        if (target.getSkills().hasSkill("effects.shieldwall") || target.getSkills().hasSkill("effects.riposte"))
            famBonus += outcome.PushInfo.CanPush ? 0.35 : -0.15;
        if (outcome.PushInfo.FallLevels > 0)
            famBonus += 0.30;
        if (M.isBracing(target) && !_plan.Pincer)
            famBonus -= 0.35;

        // Noble heavy cav: avoid R1 lone suicide dive before infantry contact.
        if (_role.IsNobleHeavy && ::Time.getRound() <= 2 && !_plan.Pincer
            && !this.hasAlliedInfantryContact(_actor) && allyDist >= 4)
        {
            famBonus -= 1.35;
        }
        // Crusader heavy cav: prioritize high-value undead & stay supported by priests/shields/unicorn aura.
        if (_role.IsCrusader)
        {
            if (this.isHighValueUndead(target))
                famBonus += 0.55;
            if (this.countAlliesNear(_actor, landing, 3) >= 1)
                famBonus += 0.20;
            else if (::Time.getRound() <= 2)
                famBonus -= 0.45;
        }
        // Ancient empire cav: stay within phalanx support range (<= 4 tiles of walking allies).
        if (_role.IsAncientEmpire)
        {
            local walkerDist = this.minAllyDist(_actor, landing, true);
            if (walkerDist <= 4)
                famBonus += 0.25;
            else if (walkerDist < 99)
                famBonus -= 0.35 * (walkerDist - 4);
        }
    }
    else if (fid == "wolf")
    {
        // Flanking, forest charge advantage, hunting wounded / ranged / fleeing targets, bleed value.
        local onForest = landing.Type == ::Const.Tactical.TerrainType.Forest || _actor.getTile().Type == ::Const.Tactical.TerrainType.Forest;
        if (onForest)
            famBonus += 0.35;
        if (target.getHitpointsPct() <= 0.60)
            famBonus += 0.50;
        if (this.isHighValueBackliner(target))
            famBonus += 0.55;
        if (target.getMoraleState() == ::Const.MoraleState.Fleeing)
            famBonus += 0.30;
        if (!target.getCurrentProperties().IsImmuneToBleeding)
            famBonus += 0.20;
        // Avoid grinding head-on into heavy shield tanks.
        if (target.isArmedWithShield() && target.getArmor(::Const.BodyPart.Body) >= 180 && target.getHitpointsPct() > 0.70)
            famBonus -= 0.45;
        if (adjEnemies >= 3)
            famBonus -= 0.40;
    }
    else if (fid == "hyena")
    {
        // Armor-shredding charge (+30% armor dmg), bleeding/wounded harassment, ranged hunting.
        local tArm = target.getArmor(::Const.BodyPart.Body);
        if (tArm >= 80 && tArm <= 280)
            famBonus += 0.40;
        if (target.getHitpointsPct() <= 0.60 || this.isHighValueBackliner(target))
            famBonus += 0.45;
        if (target.getMoraleState() == ::Const.MoraleState.Fleeing)
            famBonus += 0.25;
        if (adjEnemies >= 3)
            famBonus -= 0.35;
    }
    else if (fid=="mammoth")
    {
        local info=outcome.PushInfo;
        famBonus+=info.Friendly?-1.8:info.Blocked?1.1:info.ActorHit?0.8:info.Steps*0.2+info.FallLevels*0.4;
    }
    else if (fid == "boar")
    {
        // Fearless of swamps, prioritizes wall-slam stun targets, lowers innate-immune targets (Section 6.4).
        if (landing.Type == ::Const.Tactical.TerrainType.Swamp)
            famBonus += 0.30;
        local tProps = target.getCurrentProperties();
        if (outcome.PushInfo.Blocked && !tProps.IsImmuneToStun && !tProps.IsStunned && !tProps.IsImmuneToKnockBackAndGrab && !tProps.IsRooted)
            famBonus += 0.85; // Guaranteed stun-on-block opportunity!
        else if (outcome.PushInfo.CanPush)
            famBonus += 0.25 + outcome.PushInfo.FallLevels * 0.25;
        if (tProps.IsImmuneToKnockBackAndGrab || tProps.IsImmuneToStun)
            famBonus -= 0.55;
        // Heavy armor / frontline breaker bonus.
        if (target.getArmor(::Const.BodyPart.Body) >= 150)
            famBonus += 0.20;
    }
    else if (fid == "camel")
    {
        // High-saddle anti-bogging & approaching enemy horses to trigger Startled aura!
        if (state.Mount.BogTolerance > 0 && adjEnemies == 2)
            famBonus += 0.25;
        local enemyHorsesNear = 0;
        foreach (fac, list in ::Tactical.Entities.getAllInstances())
        {
            foreach (u in list)
            {
                local foe = this.unwrap(u);
                if (!this.isEntityValid(foe) || foe.isAlliedWith(_actor))
                    continue;
                local fs = M.getState(foe);
                if (fs != null && fs.Riding && fs.Family.IsHorse && foe.getTile().getDistanceTo(landing) <= 2)
                    ++enemyHorsesNear;
            }
        }
        if (enemyHorsesNear > 0)
            famBonus += 0.50 * ::Math.min(2, enemyHorsesNear);
        // Protect friendly ranged backliners.
        foreach (ally in this.collectAllies(_actor))
        {
            if (ally.isArmedWithRangedWeapon() && ally.getTile().getDistanceTo(landing) <= 3)
            {
                famBonus += 0.25;
                break;
            }
        }
    }
    else if (fid == "hellhound")
    {
        // Bypass ZoC & spearwall to assassinate fragile backline / casters; apply Grave Chill to unacted threats.
        if (this.isHighValueBackliner(target))
            famBonus += 0.85;
        if (!target.isTurnDone() && !target.getSkills().hasSkill("effects.rf_grave_chill"))
            famBonus += 0.25;
        if (_plan.Zones > 0)
            famBonus += 0.20; // Capitalizing on ZoC-bypass flank!
        if (adjEnemies >= 3)
            famBonus -= 0.50; // Fragile 40-durability mount
    }

    else if (fid == "serpent")
    {
        // 转向不减威力、破甲 +15%、沼泽里不受阻：挑重甲、绕后找射手，落在泥地里
        if (landing.Type == ::Const.Tactical.TerrainType.Swamp)
            famBonus += 0.20;
        if (target.getArmor(::Const.BodyPart.Body) >= 100)
            famBonus += 0.20;
        if (this.isHighValueBackliner(target))
            famBonus += 0.40;
        if (adjEnemies >= 3)
            famBonus -= 0.30;
    }

    if (fid == "gryphon" || fid == "pegasus" || fid == "wyvern")
    {
        if (air && fid == "gryphon") famBonus += 0.45;
        if (fid == "pegasus" && _plan.Pincer) famBonus += 0.35;
        if (fid == "wyvern" && target.getSkills().hasSkill("effects.pale_wyvern_poison")) famBonus += 0.30;
        if (adjEnemies <= 1 && this.isHighValueBackliner(target)) famBonus += 0.30;
    }
    if (fid == "giant_bat" && S.Flight.isFlyer(target) && S.Flight.getSizeValue(target) >= 9)
        famBonus -= 1.40;

    // ---------------- Lich King & Mentor Escort Priority (Section 10.3) ----------------
    local escortBonus = 0.0;
    if (_masterCtx.HasMentor && _masterCtx.MentorTile != null)
    {
        local mTile = _masterCtx.MentorTile;
        local tDist = target.getTile().getDistanceTo(mTile);
        local lDist = landing.getDistanceTo(mTile);
        local tid = target.getID();
        local tThreat = (tid in _masterCtx.DirectThreatIDs) ? _masterCtx.DirectThreatIDs[tid] : 0;

        if (_role.IsLichKing)
        {
            // Charge only into a pocket the mounted king can leave or hold.
            // Do not penalize a necessary interception beside the mentor.
            if (tThreat<2 && _actor.getFaction()==::Const.Faction.PlayerAnimals && "GuardAI" in S && S.GuardAI.stage(_actor)=="rider")
            {
                local isolated=allyDist>2 && lDist>3;
                if (isolated && adjEnemies>=2 && (escapes==0 || durPct<0.45 || _actor.getHitpointsPct()<0.5))
                    risk+=(adjEnemies-1)*0.92*(1.0-0.65*outcome.LethalChance);
                if (lDist<=3 && adjEnemies<=2 && (escapes>0 || allyDist<=1)) escortBonus+=0.32;
                if (!isolated && !target.isTurnDone() && this.isHighValueBackliner(target)) escortBonus+=0.28;
            }
            // Priority 1 (Highest): Mentor faces direct threat -> peel/eliminate threats beside Mentor!
            if (tThreat >= 3)
            {
                escortBonus += outcome.LethalChance >= 0.45 ? 2.60 : 1.90;
                res.Priority = "mentor_emergency";
                risk *= 0.45; // Accept combat risk to save Mentor
            }
            else if (tThreat == 2)
            {
                escortBonus += _masterCtx.MentorHurt ? 1.65 : 1.10;
                res.Priority = "mentor_intercept";
                risk *= 0.65;
            }
            else if (_masterCtx.ThreatLevel >= 2)
            {
                // Mentor IS threatened, but this charge targets someone else -> strongly discourage abandoning Mentor!
                if (lDist > 3)
                {
                    res.RejectReason = "mentor_in_danger_elsewhere";
                    return res;
                }
                escortBonus -= 0.85;
            }
            else
            {
                // Mentor is safe: favor pincer charges on defensible landings; never chase fleeing foes far away!
                if (target.getMoraleState() == ::Const.MoraleState.Fleeing && lDist > 4)
                {
                    res.RejectReason = "lich_no_far_flee_chase";
                    return res;
                }
                if (lDist <= 4)
                    escortBonus += 0.25; // Keep Barrow Dread / Command aura coverage
                else if (lDist >= 6)
                    escortBonus -= 0.40 * (lDist - 5);
                if (_plan.Pincer && adjEnemies <= 2)
                    escortBonus += 0.30;
            }
        }
        else
        {
            // Non-Lich player-side mounts still value protecting Mentor when threatened.
            if (tThreat >= 2)
                escortBonus += 0.90;
            else if (_masterCtx.ThreatLevel >= 3 && lDist > 5)
                escortBonus -= 0.45;
        }
    }

    local net = value + famBonus + escortBonus - risk;
    res.Value = value;
    res.Risk = risk;
    res.FamilyBonus = famBonus;
    res.EscortBonus = escortBonus;

    // Must clear minimum positive net value so suicidal or trivial charges are skipped.
    if (net <= 0.35)
    {
        res.RejectReason = "low_net_value";
        return res;
    }

    local finalScore = scoreBase * ::Math.maxf(0.0, net);
    // Compare against ordinary standing attack baseline (Section 10.3 #2): never force charge when standing strike is clearly superior.
    if (_baseline != null && _baseline.Score > 0.0 && res.Priority == "normal")
    {
        if (_baseline.LethalTarget != null && outcome.LethalChance < _baseline.HitChance * 0.01)
            finalScore *= 0.78;
        if (finalScore <= _baseline.Score * 0.98)
        {
            res.RejectReason = "beaten_by_normal_attack";
            return res;
        }
    }

    res.Score = finalScore;
    return res;
};

// Search both direct in-place charges and step-then-charge plans using P1 M.getChargeBlock & M.planCharge.
// 不够划算、但也不算冒险的冲锋先记着：要是这一回合反正要走过去贴身，就用它贴上去，别白丢了撞击。
// 一旦贴住人就不能再冲，留着冷却没有意义
AI.keepSpareCharge <- function( _actor, _diag, _eval, _plan, _option )
{
    if (!("Spare" in _diag) || _eval.RejectReason != "low_net_value" || _plan.Hazard > 0 || _plan.Zones > 0 || _eval.Outcome.BraceInfo.CanBrace)
        return;
    local net = _eval.Value + _eval.FamilyBonus + _eval.EscortBonus - _eval.Risk;
    if (net < -0.60 || _diag.Spare != null && net <= _diag.Spare.Net || M.countHostilesAround(_actor, _plan.Landing) > 2)
        return;
    _option.Net <- net;
    _option.Score = ::Const.AI.Behavior.Score.Attack * 0.35;
    _diag.Spare = _option;
};

AI.findBestChargeOption <- function( _behavior, _actor, _role, _masterCtx, _baseline, _enemies, _failedKeys, _diag )
{
    if (!_role.IsMounted || _role.State.Family.Charge == null)
        return null;
    local block = M.getChargeBlock(_actor);
    if (block != null)
    {
        _diag.RejectedReasons.push("charge_block:" + block);
        return null;
    }
    local skill = _actor.getSkills().getSkillByID(M.ChargeID);
    if (skill == null || skill.isHidden() || !skill.isUsable() || M.getSkillBlock(skill) != null)
    {
        _diag.RejectedReasons.push("charge_skill_unusable");
        return null;
    }

    local state = _role.State;
    if ("RaisedNoChargeRound" in state && state.RaisedNoChargeRound == ::Time.getRound())
    {
        _diag.RejectedReasons.push("raised_no_charge_round");
        return null;
    }
    if (M.getMainhandMelee(_actor) == null)
        return null;
    local cost = AI.previewChargeCost(state, _actor);
    if (cost == null)
        return null;

    local curAP = _actor.getActionPoints();
    local maxAP = _actor.getActionPointsMax();
    local riderFatAvail = _actor.getFatigueMax() - _actor.getFatigue();
    local mountFatAvail = M.getMountFatigueAvailable(_actor);
    if (curAP < cost.AP || riderFatAvail < cost.RiderFatigue || mountFatAvail < cost.MountFatigue)
    {
        // Even with light-cav refund, check whether moving can yield enough AP; wait: moving spends AP first,
        // so if curAP < cost.AP only light cav with stepCost <= curAP and curAP - stepCost + refund >= cost.AP can work!
        // Note: a 2-AP step refunds 1 AP so net AP NEVER increases; thus curAP < cost.AP can NEVER reach cost.AP!
        _diag.RejectedReasons.push("charge_unaffordable");
        return null;
    }

    local origin = _actor.getTile();
    local allies = _actor.getAlliedFactions();
    local range = M.chargeRange(state);
    local best = null;
    local startledAtOrigin = state.Family.IsHorse && M.isStartledAt(_actor, origin);

    // Pass 1: In-place direct charge (startTile = origin).
    // Horses startled by an enemy camel within 2 tiles cannot initiate a charge from origin (Section 4.1).
    if (startledAtOrigin)
        _diag.RejectedReasons.push("startled_at_origin");
    else
    {
        foreach (foe in _enemies)
        {
            local ft = foe.getTile();
            local d = origin.getDistanceTo(ft);
            if (d < 2 || d > range + 1)
                continue;
            local plans = this.planBestPerLanding(_actor, ft, origin);
            foreach (plan in plans)
            {
                ++_diag.CandidatesCount;
                local key = "charge:" + M.ChargeID + ":" + ft.ID + ":" + plan.Landing.ID + ":" + origin.ID;
                if (_failedKeys != null && (key in _failedKeys))
                    continue;
                local ev = this.scoreChargePlan(_behavior, _actor, plan, 0, 0, _role, _masterCtx, _baseline);
                if (ev.Score <= 0.0)
                {
                    if (ev.RejectReason != "" && _diag.RejectedReasons.len() < 8)
                        _diag.RejectedReasons.push(ev.RejectReason);
                    this.keepSpareCharge(_actor, _diag, ev, plan, {
                        Mode = "charge", Key = key, Skill = skill, SkillID = M.ChargeID, Target = foe, TargetID = foe.getID(), TargetTile = ft,
                        StepTile = null, LandingTile = plan.Landing, Plan = plan, Score = 0.0, Priority = ev.Priority, PaidAP = cost.AP
                    });
                    continue;
                }
                if (best == null || ev.Score > best.Score)
                {
                    best = {
                        Mode = "charge",
                        Key = key,
                        Skill = skill,
                        SkillID = M.ChargeID,
                        Target = foe,
                        TargetID = foe.getID(),
                        TargetTile = ft,
                        StepTile = null,
                        LandingTile = plan.Landing,
                        Plan = plan,
                        Score = ev.Score,
                        Priority = ev.Priority,
                        PaidAP = cost.AP
                    };
                }
            }
        }
    }

    // Pass 2: Step-then-charge ("move a few tiles, then charge") with exact AP + light-cav refund + fatigue budget.
    // Max possible spare AP budget (counting up to 2 light-cav refunded AP).
    local maxRefundPossible = M.isLight(_actor) ? ::Math.max(0, 2 - state.Turn.Refunded) : 0;
    local spareAPMax = (curAP + maxRefundPossible) - cost.AP;
    local spareMountFat = mountFatAvail - cost.MountFatigue;
    if (spareAPMax >= 2 && spareMountFat >= 0 && !origin.hasZoneOfControlOtherThan(allies))
    {
        local maxStepRadius = ::Math.min(3, ::Math.max(1, (spareAPMax / 2).tointeger()));
        local apCosts = null;
        local lvlAP = 0;
        try
        {
            apCosts = _actor.getActionPointCosts();
            lvlAP = _actor.getLevelActionPointCost();
        }
        catch (e) { apCosts = null; lvlAP = 0; }
        local remRefundSlots = M.isLight(_actor) ? ::Math.max(0, 2 - state.Turn.Refunded) : 0;

        // Collect candidate reachable empty non-ZoC start tiles within maxStepRadius using per-step BFS,
        // tracking minimum AP and worst-case (minimum) light-cavalry refund per (tileID, depth) pair.
        local startTiles = [];
        local addedStarts = {};
        local pathStats = {};
        local queue = [{ Tile = origin, Depth = 0, PathAP = 0, Refund = 0 }];
        local qIdx = 0;
        while (qIdx < queue.len())
        {
            local cur = queue[qIdx++];
            if (cur.Depth >= maxStepRadius)
                continue;
            for (local dir = 0; dir < 6; ++dir)
            {
                if (!cur.Tile.hasNextTile(dir))
                    continue;
                local nt = cur.Tile.getNextTile(dir);
                if (!nt.IsEmpty || ::Math.abs(nt.Level - cur.Tile.Level) > _actor.getMaxTraversibleLevels())
                    continue;
                if (nt.hasZoneOfControlOtherThan(allies) || this.hasNegativeTile(_behavior, nt, _actor))
                    continue;
                local stepAP = this.computeStepAP(cur.Tile, nt, apCosts, lvlAP, _actor);
                if (stepAP <= 0)
                    continue;
                local nextDepth = cur.Depth + 1;
                local nextAP = cur.PathAP + stepAP;
                if (nextAP > curAP)
                    continue;
                local stepGain = (cur.Depth < remRefundSlots) ? M.lightRefund(stepAP) : 0;
                local nextRefund = cur.Refund + stepGain;
                local rk = nt.ID + ":" + nextDepth;
                local improved = false;
                if (!(rk in pathStats))
                {
                    pathStats[rk] <- { MinAP = nextAP, MinRefund = nextRefund };
                    improved = true;
                }
                else
                {
                    local rec = pathStats[rk];
                    if (nextAP < rec.MinAP)
                    {
                        rec.MinAP = nextAP;
                        rec.MinRefund = nextRefund;
                        improved = true;
                    }
                    else if (nextAP == rec.MinAP && nextRefund < rec.MinRefund)
                    {
                        rec.MinRefund = nextRefund;
                        improved = true;
                    }
                }
                if (!improved)
                    continue;

                if (!(nt.ID in addedStarts))
                {
                    addedStarts[nt.ID] <- true;
                    // Only keep tiles that put at least one visible enemy in charge reach [2, range + 1].
                    local canReachAny = false;
                    foreach (foe in _enemies)
                    {
                        local df = nt.getDistanceTo(foe.getTile());
                        if (df >= 2 && df <= range + 1)
                        {
                            canReachAny = true;
                            break;
                        }
                    }
                    if (canReachAny && M.countSpearwalls(_actor, nt) == 0 && !(state.Family.IsHorse && M.isStartledAt(_actor, nt)))
                        startTiles.push(nt);
                }
                if (queue.len() < 256)
                    queue.push({ Tile = nt, Depth = nextDepth, PathAP = nextAP, Refund = nextRefund });
            }
        }

        // Only 16 start tiles get a full plan search: take the longest runs at the best targets first, not BFS order.
        if (startTiles.len() > 16)
        {
            local ranked = [];
            foreach (tile in startTiles)
            {
                local rank = 0.0;
                foreach (foe in _enemies)
                {
                    local df = tile.getDistanceTo(foe.getTile());
                    if (df >= 3 && df <= range + 1)
                        rank = ::Math.maxf(rank, (df - 1.0) / range + this.getTargetWeight(_behavior, _actor, foe) - M.countHostilesAround(_actor, tile) * 0.1);
                }
                ranked.push({ Tile = tile, Rank = rank - origin.getDistanceTo(tile) * 0.08 });
            }
            ranked.sort(@(_a, _b) _b.Rank <=> _a.Rank);
            startTiles = ranked.map(@(_entry) _entry.Tile);
        }

        if (startTiles.len() > 0)
        {
            local nav = ::Tactical.getNavigator();
            local settings = this.buildNavSettings(_actor);
            local evaluatedStarts = 0, vision = _actor.getCurrentProperties().getVision();
            foreach (stTile in startTiles)
            {
                if (evaluatedStarts >= 16)
                    break;
                if (!nav.findPath(origin, stTile, settings, 0))
                    continue;
                local pathCost = nav.getCostForPath(_actor, settings, curAP, mountFatAvail);
                if (!pathCost.IsComplete || pathCost.End == null || pathCost.End.ID != stTile.ID || pathCost.Tiles < 1)
                    continue;
                local reqAP = pathCost.ActionPointsRequired;
                local reqFat = pathCost.FatigueRequired;
                if (reqAP > curAP || reqFat > spareMountFat)
                    continue;
                local rk = stTile.ID + ":" + pathCost.Tiles;
                local exactRefund = (rk in pathStats && pathStats[rk].MinAP == reqAP) ? pathStats[rk].MinRefund : null;
                local refund = this.getExpectedLightRefund(_actor, state, pathCost.Tiles, reqAP, exactRefund);
                local postMoveAP = ::Math.min(maxAP, curAP - reqAP + refund);
                if (postMoveAP < cost.AP)
                    continue;
                ++evaluatedStarts;

                foreach (foe in _enemies)
                {
                    local ft = foe.getTile();
                    local df = stTile.getDistanceTo(ft);
                    if (df < 2 || df > range + 1)
                        continue;
                    // The use phase needs sight of the target from the start tile, or the step is wasted.
                    if (!stTile.hasLineOfSightTo(ft, vision))
                        continue;
                    local plans = this.planBestPerLanding(_actor, ft, stTile);
                    foreach (plan in plans)
                    {
                        ++_diag.CandidatesCount;
                        local key = "move_charge:" + M.ChargeID + ":" + ft.ID + ":" + plan.Landing.ID + ":" + stTile.ID;
                        if (_failedKeys != null && (key in _failedKeys))
                            continue;
                        local stepPenaltyAP = (reqAP - refund) + (stTile.getDistanceTo(ft) > origin.getDistanceTo(ft) ? 2 : 0);
                        local ev = this.scoreChargePlan(_behavior, _actor, plan, stepPenaltyAP, reqFat, _role, _masterCtx, _baseline);
                        if (ev.Score <= 0.0)
                        {
                            if (ev.RejectReason != "" && _diag.RejectedReasons.len() < 8)
                                _diag.RejectedReasons.push("step_" + ev.RejectReason);
                            this.keepSpareCharge(_actor, _diag, ev, plan, {
                                Mode = "move_charge", Key = key, Skill = skill, SkillID = M.ChargeID, Target = foe, TargetID = foe.getID(), TargetTile = ft,
                                StepTile = stTile, LandingTile = plan.Landing, Plan = plan, Score = 0.0, Priority = ev.Priority, PaidAP = reqAP - refund + cost.AP
                            });
                            continue;
                        }
                        if (best == null || ev.Score > best.Score)
                        {
                            best = {
                                Mode = "move_charge",
                                Key = key,
                                Skill = skill,
                                SkillID = M.ChargeID,
                                Target = foe,
                                TargetID = foe.getID(),
                                TargetTile = ft,
                                StepTile = stTile,
                                LandingTile = plan.Landing,
                                Plan = plan,
                                Score = ev.Score,
                                Priority = ev.Priority,
                                PaidAP = reqAP - refund + cost.AP
                            };
                        }
                    }
                }
            }
        }
    }

    return best;
};

// ------------------------- 2. Spectral Charge (if available) -------------------------

AI.findBestSpectralChargeOption <- function( _behavior, _actor, _role, _masterCtx, _baseline, _enemies, _failedKeys, _diag )
{
    if (!_role.IsMounted || !_role.IsSpectral)
        return null;
    local skill = this.getSpectralChargeSkill(_actor);
    if (skill == null || skill.isHidden() || !skill.isUsable() || !skill.isAffordable() || M.getSkillBlock(skill) != null)
        return null;
    local specBlock = ("Content" in M && M.Content != null && "getSpectralChargeBlock" in M.Content)
        ? M.Content.getSpectralChargeBlock(_actor)
        : M.getChargeBlock(_actor);
    if (specBlock != null)
        return null;
    if ("RaisedNoChargeRound" in _role.State && _role.State.RaisedNoChargeRound == ::Time.getRound())
        return null;

    local origin = _actor.getTile();
    if (_role.State.Family.IsHorse && M.isStartledAt(_actor, origin))
    {
        _diag.RejectedReasons.push("spectral_startled_at_origin");
        return null;
    }

    local scoreBase = ::Const.AI.Behavior.Score.Attack;
    local chargeAtk = AI.previewSwing(_actor), T = this.Tactics;
    local mountLeft = M.getMountFatigueAvailable(_actor) - M.MountFatSpectralCharge, apLeft = _actor.getActionPoints() - skill.getActionPointCost();
    local fatigueLeft = _actor.getFatigueMax() - _actor.getFatigue() - skill.getFatigueCost();
    local price = this.getFatiguePrice(_actor, skill.getFatigueCost()) + this.getMountFatiguePrice(_actor, M.MountFatSpectralCharge);
    local best = null;

    foreach (foe in _enemies)
    {
        local ft = foe.getTile(), blow = chargeAtk != null ? this.getBlow(_actor, chargeAtk, foe) : null;
        if (!skill.isUsableOn(ft))
            continue;
        local plans = null;
        try { plans = skill.getPlans(ft, origin); }
        catch (e)
        {
            try
            {
                local pl = skill.getPlan(ft, origin);
                if (pl != null) plans = [pl];
            }
            catch (e2) { plans = null; }
        }
        if (plans == null || plans.len() == 0)
            continue;

        local baseHit = 65;
        if (chargeAtk != null)
        {
            try { baseHit = chargeAtk.getHitchance(foe); }
            catch (e3) { baseHit = 65; }
        }
        local tv = this.querySafeTargetValue(_behavior, _actor, foe, skill);
        local armFactor = foe.getArmor(::Const.BodyPart.Body) >= 150 ? 0.45 : 0.15;
        local backlinerBonus = this.isHighValueBackliner(foe) ? 0.35 : 0.0;
        local tid = foe.getID();
        local tThreat = (_masterCtx.HasMentor && (tid in _masterCtx.DirectThreatIDs)) ? _masterCtx.DirectThreatIDs[tid] : 0;

        foreach (plan in plans)
        {
            ++_diag.CandidatesCount;
            local landing = ("Landing" in plan) ? plan.Landing : null;
            if (landing == null || this.hasNegativeTile(_behavior, landing, _actor))
                continue;
            local key = "spectral_charge:" + skill.getID() + ":" + ft.ID + ":" + landing.ID + ":" + origin.ID;
            if (_failedKeys != null && (key in _failedKeys))
                continue;

            local passed = ("PassedEnemies" in plan && plan.PassedEnemies != null) ? plan.PassedEnemies.len() : 0;
            local passDmg = ("PassDamage" in plan) ? plan.PassDamage : 0;
            local soulImpact = ("SoulImpact" in plan) ? plan.SoulImpact : 0;
            local weaponBonus = ("WeaponBonus" in plan) ? plan.WeaponBonus : 0;
            local pincer = ("Pincer" in plan) ? plan.Pincer : false;
            local pTier = ("PincerTier" in plan) ? plan.PincerTier : (pincer ? 1 : 0);
            local startled = ("Startled" in plan) ? plan.Startled : false;
            local hazard = ("Hazard" in plan) ? plan.Hazard : 0;
            local brace = ("Brace" in plan) ? plan.Brace : false;

            local hitChance = baseHit;
            try { hitChance = M.getChargeWeaponHitchance(_actor, foe, plan); }
            catch (eSH)
            {
                local pInfo = pTier > 0 ? M.getPincerBonus(pTier, foe, chargeAtk) : null;
                hitChance = ::Math.max(5, ::Math.min(95, baseHit + (pInfo != null ? (pInfo.Hit + pInfo.ShieldBypass) : 0)));
            }
            local hitProb = hitChance * 0.01;
            // Brace can negate WeaponBonus on arrival (MC.arriveSpectralCharge); discount expected weapon bonus under brace.
            local effWeaponBonus = brace ? (weaponBonus * 0.40) : weaponBonus;
            // 主手这一击本身的伤害也要算进来：打得死人的那一下远比蹭一下值钱
            local raw = (blow != null ? blow.Raw : 0.0) + soulImpact + effWeaponBonus * 0.65;
            local lethal = hitProb * ::Math.maxf(0.0, ::Math.minf(1.0, (raw / ::Math.max(1, foe.getHitpoints()) - 0.75) / 0.5));
            local lethalSpectral = lethal >= 0.45;

            local val = tv * 1.05
                + passed * (0.40 + passDmg * 0.025)
                + (hitProb * soulImpact) * 0.032
                + (hitProb * effWeaponBonus) * 0.024
                + (blow != null ? hitProb * blow.Damage * T.DamageValue : 0.0) + 0.95 * lethal
                + this.getChargeFollowUp(_behavior, _actor, _role, { Landing = landing, Target = foe }, { LethalChance = lethal }, apLeft, fatigueLeft, mountLeft) * 0.012
                + (pTier == 2 ? 0.70 : (pTier == 1 ? 0.40 : 0.0))
                + armFactor + backlinerBonus;
            local air = "ChargeMode" in plan && plan.ChargeMode == "air";
            local risk = hazard * 2.0 + (brace ? 0.55 : 0.0) + (startled ? 0.60 : 0.0)
                + S.Flight.countSameLayerHostilesAtTile(_actor, landing, air) * 0.28;
            risk += this.memo(_actor, "spectral_pressure:" + landing.ID + ":" + air,
                @() AI.landingPressure(_actor, landing, air, false)) * (1.0 - 0.55 * lethal);
            if (!foe.isTurnDone()) val += 0.40 * lethal;
            // 落点有没有人接应、脱没脱离本阵、体力与残血：与普通冲锋同一套风险
            risk += T.LoneRisk * this.memo(_actor, "alone:" + landing.ID, @() AI.countUnsupported(_behavior, _actor, _role, landing));
            risk += T.LineGap * this.memo(_actor, "line:" + landing.ID, @() AI.getLineGap(_actor, landing));
            risk += price;
            if (_actor.getHitpointsPct() < 0.45)
                risk += (0.45 - _actor.getHitpointsPct()) * 1.8;
            if (this.isAllIn(_actor))
                risk *= 0.2;

            // Mentor escort priority alignment (Section 10.3).
            local prio = "normal";
            local escortBonus = 0.0;
            if (_masterCtx.HasMentor && _masterCtx.MentorTile != null)
            {
                local lDist = landing.getDistanceTo(_masterCtx.MentorTile);
                if (_role.IsLichKing)
                {
                    if (tThreat >= 3)
                    {
                        escortBonus += lethalSpectral ? 2.40 : 1.85;
                        prio = "mentor_emergency";
                        risk *= 0.45;
                    }
                    else if (tThreat == 2)
                    {
                        escortBonus += _masterCtx.MentorHurt ? 1.55 : 1.05;
                        prio = "mentor_intercept";
                        risk *= 0.65;
                    }
                    else if (_masterCtx.ThreatLevel >= 2)
                    {
                        if (lDist > 3)
                            continue;
                        escortBonus -= 0.80;
                    }
                }
                else if (tThreat >= 2)
                {
                    escortBonus += 0.85;
                }
            }

            local net = val + escortBonus - risk;
            if (net <= 0.35)
                continue;
            local sc = scoreBase * net;

            // Compare against standing attack baseline (Section 10.3 #2): skip when normal attack is clearly superior.
            if (_baseline != null && _baseline.Score > 0.0 && prio == "normal")
            {
                if (_baseline.LethalTarget != null && !lethalSpectral)
                    sc *= 0.78;
                if (sc <= _baseline.Score * 0.98)
                {
                    _diag.RejectedReasons.push("spectral_beaten_by_normal_attack");
                    continue;
                }
            }

            if (best == null || sc > best.Score)
            {
                best = {
                    Mode = "spectral_charge",
                    Key = key,
                    Skill = skill,
                    SkillID = skill.getID(),
                    Target = foe,
                    TargetID = foe.getID(),
                    TargetTile = ft,
                    StepTile = null,
                    LandingTile = landing,
                    Plan = plan,
                    Score = sc,
                    Priority = prio,
                    PaidAP = skill.getActionPointCost()
                };
            }
        }
    }
    return best;
};

// ------------------------- 3. Wheel About Evaluator -------------------------

AI.findBestWheelAboutOption <- function( _behavior, _actor, _role, _masterCtx, _baseline, _enemies, _failedKeys, _diag )
{
    if (!_role.IsMounted)
        return null;
    local state = _role.State;
    if (state.Turn.Charged || state.Turn.Wheeled || state.Turn.Disengaged)
        return null;
    local skill = _actor.getSkills().getSkillByID(M.WheelID);
    if (skill == null || skill.isHidden() || !skill.isUsable() || !skill.isAffordable() || M.getSkillBlock(skill) != null)
        return null;

    local origin = _actor.getTile();
    local adjEnemies = M.countAdjacentEnemies(_actor);
    if (adjEnemies >= 4)
        return null;
    local props = _actor.getCurrentProperties();
    if (props.IsRooted || props.IsStunned)
        return null;

    local isRangedEngaged = _role.IsRanged && adjEnemies >= 1;
    if (adjEnemies == 0)
        return null;

    // Lich King must not wheel away if Mentor is adjacent to the same threat and wheeling exposes Mentor!
    if (_role.IsLichKing && _masterCtx.HasMentor && _masterCtx.ThreatLevel >= 3)
        return null;

    local maxR = skill.getMaxRange();
    local allies = _actor.getAlliedFactions();
    local apAfter = _actor.getActionPoints() - skill.getActionPointCost();
    local scoreBase = ::Const.AI.Behavior.Score.Attack;
    local best = null;

    // Collect valid empty non-ZoC tiles within maxR (1..2).
    local candTiles = {};
    for (local d1 = 0; d1 < 6; ++d1)
    {
        if (!origin.hasNextTile(d1))
            continue;
        local t1 = origin.getNextTile(d1);
        if (t1.IsEmpty && ::Math.abs(t1.Level - origin.Level) <= 1)
        {
            candTiles[t1.ID] <- t1;
            if (maxR >= 2)
            {
                for (local d2 = 0; d2 < 6; ++d2)
                {
                    if (!t1.hasNextTile(d2))
                        continue;
                    local t2 = t1.getNextTile(d2);
                    if (t2.ID != origin.ID && t2.IsEmpty && ::Math.abs(t2.Level - t1.Level) <= 1)
                        candTiles[t2.ID] <- t2;
                }
            }
        }
    }

    local destinations = [];
    foreach (tid, dest in candTiles)
    {
        if (dest.hasZoneOfControlOtherThan(allies) || this.hasNegativeTile(_behavior, dest, _actor))
            continue;
        if (!this.isTileVisibleForAI(_actor, dest) || !skill.isUsableOn(dest))
            continue;
        if (_role.IsLichKing && _masterCtx.HasMentor && dest.getDistanceTo(_masterCtx.MentorTile) >= 6)
            continue;
        ++_diag.CandidatesCount;
        local key = "wheel_about:" + M.WheelID + ":" + dest.ID;
        if (_failedKeys != null && (key in _failedKeys))
            continue;

        destinations.push(dest);
    }

    if (this.cacheFor(_actor) != null)
        this.cacheFor(_actor).WheelTiles <- destinations;
    // Melee riders: attack first when AP allows both, then disengage only if it sets up a charge or relieves a bad fight.
    if (!isRangedEngaged)
    {
        local pick = destinations.len() == 0 ? null : this.scoreMeleeWheel(_behavior, _actor, _role, _baseline, skill, destinations);
        if (pick == null)
            return null;
        return {
            Mode = "wheel_about", Key = "wheel_about:" + M.WheelID + ":" + pick.Tile.ID, Skill = skill, SkillID = M.WheelID, Target = null, TargetID = -1,
            TargetTile = pick.Tile, StepTile = null, LandingTile = pick.Tile, Plan = null, Score = scoreBase * pick.Value, Priority = "normal", PaidAP = skill.getActionPointCost()
        };
    }

    // 回马之后还要射一箭、再走开：射箭耗骑手疲劳，走位耗坐骑疲劳
    local foes = this.profileFoes(_behavior, _actor, _role), shotAP = 0, reach = 0, riderRoom = _actor.getFatigueMax() - _actor.getFatigue(), shotFatigue = 0;
    local wheelMountFat = ("getMountFatigueCost" in skill) ? skill.getMountFatigueCost() : (M.isLight(_actor) ? M.MountFatWheelLight : M.MountFatWheelHeavy);
    local mountRoomAfterWheel = ::Math.max(0, M.getMountFatigueAvailable(_actor) - wheelMountFat);
    foreach (shot in _actor.getSkills().m.Skills)
        if (shot != null && !shot.isGarbage() && shot.isActive() && shot.isAttack() && shot.isRanged() && !shot.isHidden() && shot.getActionPointCost() <= apAfter && shot.getFatigueCost() <= riderRoom && (shotAP == 0 || shot.getActionPointCost() < shotAP))
        {
            shotAP = shot.getActionPointCost();
            shotFatigue = shot.getFatigueCost();
            reach = shot.getMaxRange();
        }
    foreach (dest in destinations)
    {
        local key = "wheel_about:" + M.WheelID + ":" + dest.ID;
        local val = 1.65 + adjEnemies * 0.45, canShoot = false;
        if (shotAP > 0)
            foreach (foe in foes)
                if (dest.getDistanceTo(foe.Tile) >= 2 && dest.getDistanceTo(foe.Tile) <= reach)
                {
                    canShoot = true;
                    break;
                }
        val -= 1.2 * this.Tactics.DamageValue * this.getExitHarm(_behavior, _actor, foes, dest, canShoot ? apAfter - shotAP : apAfter, mountRoomAfterWheel);
        if (canShoot)
            val += 0.25;
        // Bonus if wheeling reaches >= 2 net displacement from StartTile for Running Shot!
        if (M.hasPerk(_actor, "Archery") && state.Turn.StartTile != null
            && state.Turn.StartTile.getDistanceTo(dest) >= 2 && apAfter >= 4)
            val += 0.55;

        // Prefer safer elevation and allied proximity; avoid stepping near spearwalls or fire (spiders!).
        val += (dest.Level - origin.Level) * 0.15;
        if (this.countAlliesNear(_actor, dest, 2) >= 1)
            val += 0.18;
        if (_role.IsGoblinSpider && this.getTileFireHazard(dest))
            val -= 2.0;
        if (_role.IsLichKing && _masterCtx.HasMentor && _masterCtx.MentorTile != null)
        {
            local md = dest.getDistanceTo(_masterCtx.MentorTile);
            if (md <= 3) val += 0.30;
            else if (md >= 6) val -= 0.65;
        }

        local sc = scoreBase * val;
        if (sc > 0.0 && (_baseline == null || sc > _baseline.Score * 0.92))
        {
            if (best == null || sc > best.Score)
            {
                best = {
                    Mode = "wheel_about",
                    Key = key,
                    Skill = skill,
                    SkillID = M.WheelID,
                    Target = null,
                    TargetID = -1,
                    TargetTile = dest,
                    StepTile = null,
                    LandingTile = dest,
                    Plan = null,
                    Score = sc,
                    Priority = "normal",
                    PaidAP = skill.getActionPointCost()
                };
            }
        }
    }

    return best;
};

// ------------------------- 4. Mount Family Skills (Bite / Devour / Web) -------------------------

AI.findBestMountBiteOption <- function( _behavior, _actor, _role, _masterCtx, _baseline, _enemies, _failedKeys, _diag )
{
    if (!_role.IsMounted)
        return null;
    local skill = _actor.getSkills().getSkillByID(this.SkillIDs.Bite);
    if (skill == null || skill.isHidden() || !skill.isUsable() || !skill.isAffordable() || M.getSkillBlock(skill) != null)
        return null;

    local origin = _actor.getTile();
    local scoreBase = ::Const.AI.Behavior.Score.Attack;
    local curAP = _actor.getActionPoints();
    local mainMelee = M.getMainhandMelee(_actor), room = _actor.getFatigueMax() - _actor.getFatigue();
    local best = null;

    foreach (foe in _enemies)
    {
        local ft = foe.getTile();
        if (origin.getDistanceTo(ft) != 1 || !this.isTileVisibleForAI(_actor, ft) || !skill.isUsableOn(ft))
            continue;
        ++_diag.CandidatesCount;
        local key = "mount_bite:" + this.SkillIDs.Bite + ":" + ft.ID;
        if (_failedKeys != null && (key in _failedKeys))
            continue;

        local tv = this.querySafeTargetValue(_behavior, _actor, foe, skill);
        local hit = 60;
        try { hit = skill.getHitchance(foe); } catch (e) { hit = 60; }
        local expHP = 15.0 + _role.Tier * 5.0;
        try
        {
            local exp = skill.getExpectedDamage(foe);
            expHP = exp.HitpointDamage + exp.DirectDamage;
        }
        catch (e2) {}

        local biteAP = skill.getActionPointCost();
        local isFreeBite = biteAP == 0;
        local val = ::Math.maxf(0.5, tv) * (0.65 + (hit * 0.006));
        local isLethal = expHP >= foe.getHitpoints() && hit >= 45;
        if (isFreeBite)
            val += 1.40; // Frenzied Hellwolf free 0-AP bite: spend immediately!
        if (isLethal)
            val += 1.15;
        else if (foe.getHitpointsPct() <= 0.45)
            val += 0.35;
        // Variant synergies matching pale_mount_bite.nut.
        if (_role.MountID == "tamed_direwolf" && (foe.getSkills().hasSkill("effects.bleeding") || foe.getSkills().hasSkill("effects.pale_mounted_bleed")))
            val += 0.35;
        else if (_role.MountID == "undead_direwolf" && !foe.isTurnDone())
            val += 0.20;
        // 剩下的行动点和体力挥不动武器时，撕咬是白赚的；咬了就少砍一刀时，要咬得比砍更疼才咬
        local swing = mainMelee == null ? null : AI.previewSwing(_actor);
        local swings = swing == null || !swing.isUsableOn(ft) ? 0 : ::Math.min(curAP / ::Math.max(1, swing.getActionPointCost()), room / ::Math.max(1, swing.getFatigueCost()));
        if (swings == 0)
            val += 0.65;
        else if (!isFreeBite && !isLethal && ::Math.min((curAP - biteAP) / ::Math.max(1, swing.getActionPointCost()), (room - skill.getFatigueCost()) / ::Math.max(1, swing.getFatigueCost())) < swings)
        {
            local bite = this.getSkillHurt(skill, foe), chop = this.getSkillHurt(swing, foe);
            if (bite.Damage * bite.Hit <= chop.Damage * chop.Hit)
                continue;
            val += 0.65;
        }
        if (foe.getSkills().hasSkill("effects.pale_prey"))
            val += 0.30;

        local sc = scoreBase * val;
        // If we have enough AP for a stronger non-lethal main weapon attack, let normal attack go first unless Bite is free, lethal, or leftover AP.
        if (_baseline != null && _baseline.Score > 0.0 && !isFreeBite && !isLethal && curAP >= 5 && sc <= _baseline.Score)
            continue;

        if (best == null || sc > best.Score)
        {
            best = {
                Mode = "mount_bite",
                Key = key,
                Skill = skill,
                SkillID = this.SkillIDs.Bite,
                Target = foe,
                TargetID = foe.getID(),
                TargetTile = ft,
                StepTile = null,
                LandingTile = null,
                Plan = null,
                Score = sc,
                Priority = "normal",
                PaidAP = skill.getActionPointCost()
            };
        }
    }
    return best;
};

AI.findBestSerpentBiteOption <- function( _behavior, _actor, _role, _masterCtx, _baseline, _enemies, _failedKeys, _diag )
{
    if (!_role.IsMounted)
        return null;
    local skill = _actor.getSkills().getSkillByID(this.SkillIDs.SerpentBite);
    if (skill == null || skill.isHidden() || !skill.isUsable() || !skill.isAffordable() || M.getSkillBlock(skill) != null)
        return null;

    local origin = _actor.getTile();
    local scoreBase = ::Const.AI.Behavior.Score.Attack;
    local curAP = _actor.getActionPoints();
    local mainMelee = M.getMainhandMelee(_actor), room = _actor.getFatigueMax() - _actor.getFatigue();
    local best = null;

    foreach (foe in _enemies)
    {
        local ft = foe.getTile();
        local d = origin.getDistanceTo(ft);
        if (d < 1 || d > 2 || !this.isTileVisibleForAI(_actor, ft) || !skill.isUsableOn(ft))
            continue;
        ++_diag.CandidatesCount;
        local key = "mount_serpent_bite:" + this.SkillIDs.SerpentBite + ":" + ft.ID;
        if (_failedKeys != null && (key in _failedKeys))
            continue;

        local tv = this.querySafeTargetValue(_behavior, _actor, foe, skill);
        local hit = 60;
        try { hit = skill.getHitchance(foe); } catch (e) { hit = 60; }
        local expHP = _role.Tier >= 3 ? 28.0 : 22.0;
        try
        {
            local exp = skill.getExpectedDamage(foe);
            expHP = exp.HitpointDamage + exp.DirectDamage;
        }
        catch (e2) {}

        local biteAP = skill.getActionPointCost();
        local val = ::Math.maxf(0.5, tv) * (0.72 + (hit * 0.006));
        local isLethal = expHP >= foe.getHitpoints() && hit >= 45;
        if (isLethal)
            val += 1.20;
        else if (foe.getHitpointsPct() <= 0.45)
            val += 0.35;
        // Prioritize poisoning non-immune, unpoisoned targets (especially before Necropolis Knight strikes).
        local canPoison = !foe.getCurrentProperties().IsImmuneToPoison && !foe.getSkills().hasSkill("effects.pale_mount_serpent_venom_status");
        if (canPoison)
            val += (_actor.getSkills().hasSkill("effects.pale_necropolis_ride") ? 0.55 : 0.35);
        local swing = mainMelee == null ? null : AI.previewSwing(_actor);
        local swings = swing == null || !swing.isUsableOn(ft) ? 0 : ::Math.min(curAP / ::Math.max(1, swing.getActionPointCost()), room / ::Math.max(1, swing.getFatigueCost()));
        if (swings == 0)
            val += 0.70;
        else if (!isLethal && ::Math.min((curAP - biteAP) / ::Math.max(1, swing.getActionPointCost()), (room - skill.getFatigueCost()) / ::Math.max(1, swing.getFatigueCost())) < swings)
        {
            local bite = this.getSkillHurt(skill, foe), chop = this.getSkillHurt(swing, foe);
            local venomBonus = canPoison ? 12.0 : 0.0;
            if (bite.Damage * bite.Hit + venomBonus <= chop.Damage * chop.Hit)
                continue;
            val += 0.55;
        }
        if (foe.getSkills().hasSkill("effects.pale_prey"))
            val += 0.30;

        local sc = scoreBase * val;
        if (_baseline != null && _baseline.Score > 0.0 && !isLethal && curAP >= 5 && !canPoison && sc <= _baseline.Score)
            continue;

        if (best == null || sc > best.Score)
        {
            best = {
                Mode = "mount_bite",
                Key = key,
                Skill = skill,
                SkillID = this.SkillIDs.SerpentBite,
                Target = foe,
                TargetID = foe.getID(),
                TargetTile = ft,
                StepTile = null,
                LandingTile = null,
                Plan = null,
                Score = sc,
                Priority = "normal",
                PaidAP = biteAP
            };
        }
    }
    return best;
};

AI.findBestMountDevourOption <- function( _behavior, _actor, _role, _masterCtx, _baseline, _enemies, _failedKeys, _diag )
{
    if (!_role.IsMounted)
        return null;
    local state = _role.State;
    local durMissing = state.Record.DurMax - state.Record.Dur;
    local riderMissingHP = (state.Mount.ID == "frenzied_rotten_hyena") ? (_actor.getHitpointsMax() - _actor.getHitpoints()) : 0;
    if (durMissing <= 3 && riderMissingHP < 8)
        return null;
    local skill = _actor.getSkills().getSkillByID(this.SkillIDs.Devour);
    if (skill == null || skill.isHidden() || !skill.isUsable() || !skill.isAffordable() || M.getSkillBlock(skill) != null)
        return null;

    local origin = _actor.getTile();
    local tiles = [origin];
    for (local d = 0; d < 6; ++d)
        if (origin.hasNextTile(d))
            tiles.push(origin.getNextTile(d));

    local healAmount = skill.getHealAmount();
    local effectiveHeal = ::Math.min(durMissing, healAmount);
    local pullRule = M.pullRule(state);
    local belowPull = state.Record.Dur * 100 < pullRule.Threshold * state.Record.DurMax;
    local durPct = state.Record.DurMax > 0 ? (state.Record.Dur * 1.0 / state.Record.DurMax) : 1.0;

    // Check corpse-preservation (allied Necromancer/Mentor) vs corpse-denial (enemy Necromancer) per Section 6.4!
    local alliedNecroNear = false;
    local enemyNecroAlive = false;
    if (_masterCtx.HasMentor && _masterCtx.MentorTile != null && _masterCtx.MentorTile.getDistanceTo(origin) <= 8)
        alliedNecroNear = true;
    foreach (foe in _enemies)
    {
        if (foe.getSkills().hasSkill("actives.raise_undead"))
        {
            enemyNecroAlive = true;
            break;
        }
    }

    local scoreBase = ::Const.AI.Behavior.Score.Attack;
    local best = null;
    foreach (t in tiles)
    {
        if (!t.IsCorpseSpawned || !this.isTileVisibleForAI(_actor, t) || !skill.isUsableOn(t))
            continue;
        local corpse = null;
        try { corpse = t.Properties.get("Corpse"); } catch (e) { corpse = null; }
        if (corpse == null || !("IsConsumable" in corpse) || !corpse.IsConsumable)
            continue;
        ++_diag.CandidatesCount;
        local key = "mount_devour:" + this.SkillIDs.Devour + ":" + t.ID;
        if (_failedKeys != null && (key in _failedKeys))
            continue;

        // Evaluate corpse value for friendly Necromancer (preserve high-value/PaleShot corpses when mount is healthy).
        local preservePenalty = 0.0;
        if (alliedNecroNear && !belowPull && durPct >= 0.65)
        {
            local isShotCorpse = ("PaleShot" in corpse) && corpse.PaleShot;
            preservePenalty = isShotCorpse ? 1.50 : 0.70;
        }
        local denyBonus = enemyNecroAlive ? 0.45 : 0.0;

        local riderHealBonus = riderMissingHP >= 8 ? ::Math.minf(0.60, riderMissingHP * 0.04) : 0.0;
        local val = 0.70 + (effectiveHeal * 0.045) + riderHealBonus + (belowPull ? 1.10 : 0.0) + denyBonus - preservePenalty;
        if (_actor.getActionPoints() <= 4)
            val += 0.45; // Great leftover AP spend
        if (val <= 0.40)
            continue;

        local sc = scoreBase * val;
        if (_baseline != null && _baseline.LethalTarget != null && !belowPull)
            sc *= 0.65;

        if (best == null || sc > best.Score)
        {
            best = {
                Mode = "mount_devour",
                Key = key,
                Skill = skill,
                SkillID = this.SkillIDs.Devour,
                Target = null,
                TargetID = -1,
                TargetTile = t,
                StepTile = null,
                LandingTile = null,
                Plan = null,
                Score = sc,
                Priority = "normal",
                PaidAP = skill.getActionPointCost()
            };
        }
    }
    return best;
};

AI.findBestMountWebOption <- function( _behavior, _actor, _role, _masterCtx, _baseline, _enemies, _failedKeys, _diag )
{
    if (!_role.IsMounted)
        return null;
    local skill = _actor.getSkills().getSkillByID(this.SkillIDs.Web);
    if (skill == null || skill.isHidden() || !skill.isUsable() || !skill.isAffordable() || M.getSkillBlock(skill) != null)
        return null;

    local origin = _actor.getTile();
    local minR = skill.getMinRange(), maxR = skill.getMaxRange();
    local scoreBase = ::Const.AI.Behavior.Score.Attack;
    local best = null;

    foreach (foe in _enemies)
    {
        local ft = foe.getTile();
        local d = origin.getDistanceTo(ft);
        if (d < minR || d > maxR || !this.isTileVisibleForAI(_actor, ft))
            continue;
        // Hard net-immunity & already-rooted filter via P1 M.getNetBlock!
        if (M.getNetBlock(foe) != null || foe.getCurrentProperties().IsRooted)
            continue;
        if (!skill.isUsableOn(ft))
            continue;
        ++_diag.CandidatesCount;
        local key = "mount_web:" + this.SkillIDs.Web + ":" + ft.ID;
        if (_failedKeys != null && (key in _failedKeys))
            continue;

        // Cavalry 1.5x (charge-ready) / 0.6x (bogged >= 2 enemies) weighting is applied once in behavior.queryTargetValue.
        local tv = this.querySafeTargetValue(_behavior, _actor, foe, skill);
        if (tv <= 0.0)
            continue;
        local val = ::Math.maxf(0.35, tv);

        // Priority 2: Heavy 2H melee / champions / free high-mobility flankers (Section 6.4).
        local fMain = M.getMainhandMelee(foe);
        if (fMain != null && fMain.isItemType(::Const.Items.ItemType.TwoHanded))
            val += 0.60;
        if (foe.getSkills().hasSkill("racial.champion"))
            val += 0.45;
        if (foe.getInitiative() >= 110 || (M.isCavalry(foe) && M.countAdjacentEnemies(foe) < 2))
            val += 0.30;
        if (_role.MountID == "venomfang_spider" && !foe.getCurrentProperties().IsImmuneToPoison && foe.getHitpoints() >= 70)
            val += 0.25;
        // Mentor threat boost.
        if (_masterCtx.HasMentor && (foe.getID() in _masterCtx.DirectThreatIDs))
            val += 0.85;
        if (foe.getMoraleState() == ::Const.MoraleState.Fleeing)
            val *= 0.30;

        if (S.Flight.isAirborne(foe))
            val *= S.Flight.getNetHitchance(_actor, foe, skill) * 0.014;
        // Slight conservation bonus: don't waste limited web uses on low-value already-pinned foes.
        if (val < 1.05)
            continue;

        local sc = scoreBase * (val * 1.15);
        if (best == null || sc > best.Score)
        {
            best = {
                Mode = "mount_web",
                Key = key,
                Skill = skill,
                SkillID = this.SkillIDs.Web,
                Target = foe,
                TargetID = foe.getID(),
                TargetTile = ft,
                StepTile = null,
                LandingTile = null,
                Plan = null,
                Score = sc,
                Priority = "normal",
                PaidAP = skill.getActionPointCost()
            };
        }
    }
    return best;
};

// ------------------------- 5. Infantry Anti-Cavalry Slay Mount Evaluator -------------------------

// HARD IRON LAW: Mounted / cavalry units MUST NEVER generate Slay Mount candidates!
AI.findBestSlayMountOption <- function( _behavior, _actor, _role, _masterCtx, _baseline, _enemies, _failedKeys, _diag )
{
    if (!_role.IsWalker || _role.IsCavalry || !M.isWalker(_actor) || M.isCavalry(_actor))
        return null;
    local skill = _actor.getSkills().getSkillByID(M.SlayID);
    if (skill == null || skill.isHidden() || !skill.isUsable() || !skill.isAffordable())
        return null;

    local origin = _actor.getTile();
    local minR = skill.getMinRange(), maxR = skill.getMaxRange();
    local maxLvl = skill.getMaxLevelDifference();
    local scoreBase = ::Const.AI.Behavior.Score.Attack;
    local best = null;

    foreach (foe in _enemies)
    {
        if (!M.hasPhysicalMount(foe))
            continue;
        local ft = foe.getTile();
        local d = origin.getDistanceTo(ft);
        if (d < minR || d > maxR || ::Math.abs(origin.Level - ft.Level) > maxLvl)
            continue;
        if (!this.isTileVisibleForAI(_actor, ft) || !skill.isUsableOn(ft))
            continue;
        ++_diag.CandidatesCount;
        local key = "slay_mount:" + M.SlayID + ":" + ft.ID;
        if (_failedKeys != null && (key in _failedKeys))
            continue;

        local fState = M.getState(foe);
        if (fState == null || !fState.Riding)
            continue;

        local slayHit = 55;
        try { slayHit = skill.getHitchance(foe); } catch (e) { slayHit = 55; }
        if (slayHit < 25)
            continue;

        local rawHP = 40, rawWear = 50;
        try
        {
            local exp = skill.getExpectedDamage(foe);
            rawHP = ::Math.max(1, (exp.HitpointDamage + exp.DirectDamage).tointeger());
            rawWear = ::Math.max(0, exp.ArmorDamage.tointeger());
        }
        catch (e2) {}

        local direct = skill.m.DirectDamageMult;
        local slaySplit = M.split({
            HP = rawHP,
            Wear = rawWear,
            Share = M.shareOf(fState.Family.ID, fState.Rider, fState.Record.Mount,fState.Record),
            Durability = fState.Record.Dur,
            Saddle = fState.Record.ArmorVal,
            Direct = direct,
            Kind = "slay",
            LossMult = 1.0
        });

        local curDur = fState.Record.Dur;
        local pullRule = M.pullRule(fState);
        local wouldDismount = slaySplit.DurabilityLoss >= curDur;
        local pushesBelowPull = !wouldDismount && (curDur - slaySplit.DurabilityLoss) * 100 < pullRule.Threshold * fState.Record.DurMax;

        // Compare dismounting benefit vs direct kill with normal attack (Section 6.4 & 10.3).
        local directKillPreferred = false;
        if (_baseline != null && _baseline.LethalTarget != null && _baseline.LethalTarget.getID() == foe.getID())
            directKillPreferred = true;
        else if (foe.getHitpoints() <= rawHP * 0.85 && !wouldDismount)
            directKillPreferred = true;

        if (directKillPreferred)
        {
            _diag.RejectedReasons.push("slay_prefer_direct_kill");
            continue;
        }

        // Slay Mount halves the rider's hitpoint damage, so weigh it against a plain swing in expected damage:
        // rider damage it still deals, plus what throwing him off is worth (partial progress is worth far less than finishing).
        local worth = this.getDismountWorth(foe), dealt = slaySplit.RiderHP + slaySplit.RiderWear * 0.35;
        dealt += wouldDismount ? worth : worth * 0.55 * slaySplit.DurabilityLoss / ::Math.max(1, curDur);
        if (pushesBelowPull && this.hasPullerNear(_actor, foe))
            dealt += worth * 0.35; // an ally with hook / repel / kick can finish the dismount
        local swing = _baseline != null ? _baseline.BestSkill : null;
        local val = ::Math.maxf(0.4, this.querySafeTargetValue(_behavior, _actor, foe, swing != null ? swing : skill));
        val *= dealt * slayHit * 0.01 / ::Math.maxf(5.0, this.getExpectedHurt(_actor, foe));

        // Lich King / escort priority when walking against enemy cavalry threatening Mentor!
        local prio = "normal";
        if (_masterCtx.HasMentor && (foe.getID() in _masterCtx.DirectThreatIDs))
        {
            val += (_role.IsLichKing ? 1.55 : 0.80) * (wouldDismount ? 1.0 : 0.3);
            prio = _role.IsLichKing ? "mentor_intercept" : "normal";
        }

        local sc = scoreBase * val;
        // Only override normal attack if Slay Mount genuinely beats normal attack value (or forces dismount).
        if (_baseline != null && _baseline.Score > 0.0 && !wouldDismount && sc <= _baseline.Score * 1.02)
            continue;

        if (best == null || sc > best.Score)
        {
            best = {
                Mode = "slay_mount",
                Key = key,
                Skill = skill,
                SkillID = M.SlayID,
                Target = foe,
                TargetID = foe.getID(),
                TargetTile = ft,
                StepTile = null,
                LandingTile = null,
                Plan = null,
                Score = sc,
                Priority = prio,
                PaidAP = skill.getActionPointCost()
            };
        }
    }
    return best;
};

// ------------------------- 6. Tactical Positioning (Camel Screen / Lich Block / Horse-Archer Net Kite) -------------------------

AI.findBestPositioningOption <- function( _behavior, _actor, _role, _masterCtx, _baseline, _enemies, _failedKeys, _diag )
{
    if (_actor.getCurrentProperties().IsRooted || _actor.getCurrentProperties().IsStunned || _actor.getSkills().hasSkill("effects.spearwall"))
        return null;
    local origin = _actor.getTile();
    local allies = _actor.getAlliedFactions();
    if (origin.hasZoneOfControlOtherThan(allies))
        return null;
    local curAP = _actor.getActionPoints();
    if (curAP < 2)
        return null;

    local scoreBase = ::Const.AI.Behavior.Score.Attack;
    local nav = ::Tactical.getNavigator();
    local settings = this.buildNavSettings(_actor);
    local fatAvail = M.isMounted(_actor) ? M.getMountFatigueAvailable(_actor) : (_actor.getFatigueMax() - _actor.getFatigue());

    // Case A: Lich King blocking enemy cavalry charge landing tiles around Mentor (Section 10.3 Priority #2).
    if (_role.IsLichKing && _masterCtx.HasMentor && _masterCtx.BlockLandingIDs.len() > 0)
    {
        local bestBlock = null;
        foreach (tid, tile in _masterCtx.BlockLandingIDs)
        {
            if (!tile.IsEmpty || tile.ID == origin.ID || this.hasNegativeTile(_behavior, tile, _actor))
                continue;
            if (origin.getDistanceTo(tile) > 3)
                continue;
            local key = "move_only:lich_block:" + tile.ID;
            if (_failedKeys != null && (key in _failedKeys))
                continue;
            if (!nav.findPath(origin, tile, settings, 0))
                continue;
            local pCost = nav.getCostForPath(_actor, settings, curAP, fatAvail);
            if (!pCost.IsComplete || pCost.End == null || pCost.End.ID != tile.ID || pCost.Tiles < 1)
                continue;
            local sc = scoreBase * (2.60 - pCost.ActionPointsRequired * 0.08);
            if (_baseline != null && _baseline.Score >= sc)
                continue;
            if (bestBlock == null || sc > bestBlock.Score)
            {
                bestBlock = {
                    Mode = "move_only",
                    Key = key,
                    Skill = null,
                    SkillID = "move_block_charge",
                    Target = null,
                    TargetID = -1,
                    TargetTile = tile,
                    StepTile = tile,
                    LandingTile = tile,
                    Plan = null,
                    Score = sc,
                    Priority = "mentor_intercept",
                    PaidAP = pCost.ActionPointsRequired
                };
            }
        }
        if (bestBlock != null)
            return bestBlock;
    }

    // Case B: Camel cavalry screening within 2 tiles of enemy horse cavalry (especially ahead of friendly archers, Section 6.4).
    if (_role.IsMounted && _role.FamilyID == "camel" && (_baseline == null || _baseline.Score <= 0.0))
    {
        local enemyHorses = [];
        foreach (foe in _enemies)
        {
            local fs = M.getState(foe);
            if (fs != null && fs.Riding && fs.Family.IsHorse && foe.getMoraleState() != ::Const.MoraleState.Fleeing)
                enemyHorses.push(foe);
        }
        if (enemyHorses.len() > 0)
        {
            // Check if already startling an enemy horse from origin.
            local alreadyStartling = false;
            foreach (eh in enemyHorses)
                if (eh.getTile().getDistanceTo(origin) <= 2) { alreadyStartling = true; break; }

            if (!alreadyStartling)
            {
                local friendlyRanged = [];
                foreach (ally in this.collectAllies(_actor))
                    if (ally.isArmedWithRangedWeapon())
                        friendlyRanged.push(ally.getTile());

                local bestScreen = null;
                local visited = {};
                visited[origin.ID] <- 0;
                local q = [{ Tile = origin, Depth = 0 }];
                local qi = 0;
                while (qi < q.len())
                {
                    local cur = q[qi++];
                    if (cur.Depth >= 2)
                        continue;
                    for (local d = 0; d < 6; ++d)
                    {
                        if (!cur.Tile.hasNextTile(d))
                            continue;
                        local nt = cur.Tile.getNextTile(d);
                        if (nt.ID in visited || !nt.IsEmpty || ::Math.abs(nt.Level - cur.Tile.Level) > 1)
                            continue;
                        visited[nt.ID] <- cur.Depth + 1;
                        q.push({ Tile = nt, Depth = cur.Depth + 1 });
                        if (this.hasNegativeTile(_behavior, nt, _actor) || M.countHostilesAround(_actor, nt) >= 3)
                            continue;
                        local horsesCovered = 0;
                        foreach (eh in enemyHorses)
                            if (eh.getTile().getDistanceTo(nt) <= 2)
                                ++horsesCovered;
                        if (horsesCovered == 0)
                            continue;
                        local key = "move_only:camel_screen:" + nt.ID;
                        if (_failedKeys != null && (key in _failedKeys))
                            continue;
                        if (!nav.findPath(origin, nt, settings, 0))
                            continue;
                        local pCost = nav.getCostForPath(_actor, settings, curAP, fatAvail);
                        if (!pCost.IsComplete || pCost.End == null || pCost.End.ID != nt.ID || pCost.Tiles < 1)
                            continue;
                        local screenVal = 1.25 + horsesCovered * 0.45 - M.countHostilesAround(_actor, nt) * 0.20;
                        foreach (rt in friendlyRanged)
                            if (nt.getDistanceTo(rt) <= 3)
                            {
                                screenVal += 0.35;
                                break;
                            }
                        local sc = scoreBase * screenVal;
                        if (bestScreen == null || sc > bestScreen.Score)
                        {
                            bestScreen = {
                                Mode = "move_only",
                                Key = key,
                                Skill = null,
                                SkillID = "move_camel_screen",
                                Target = null,
                                TargetID = -1,
                                TargetTile = nt,
                                StepTile = nt,
                                LandingTile = nt,
                                Plan = null,
                                Score = sc,
                                Priority = "normal",
                                PaidAP = pCost.ActionPointsRequired
                            };
                        }
                    }
                }
                if (bestScreen != null)
                    return bestScreen;
            }
        }
    }

    // Case C: Mounted Archer net-displacement kiting (Section 6.4 & 7: reserve shot/reload AP, strict net displacement, no oscillation).
    if (_role.IsRiderArcher && !_role.IsHeavyReloadRanged && M.hasPerk(_actor, "Archery") && !_role.State.Turn.ShotUsed)
    {
        local state = _role.State;
        local startTile = state.Turn.StartTile != null ? state.Turn.StartTile : origin;
        local curNetDist = startTile.getDistanceTo(origin);
        // Never move again if already reached >= 2 net displacement (prevents pointless oscillation!).
        if (curNetDist < 2 && _enemies.len() > 0)
        {
            // Find primary ranged attack cost.
            local shotAP = 99, shotMaxR = 0, shotMinR = 2;
            foreach (sk in _actor.getSkills().m.Skills)
            {
                if (sk == null || sk.isGarbage() || !sk.isActive() || !sk.isAttack() || !sk.isRanged() || sk.isHidden())
                    continue;
                if (sk.isUsable() && sk.getActionPointCost() < shotAP)
                {
                    shotAP = sk.getActionPointCost();
                    shotMaxR = sk.getMaxRange();
                    shotMinR = sk.getMinRange();
                }
            }
            // 站着就射得到人：一回合能射两箭时先射，再用剩下的行动点撤（findArcherRetreat）。
            // 只射得出一箭时，驰射的伤害加成要抵得过移动后扣掉的命中，才值得先跑位
            local standing = !state.Turn.Moved && _baseline != null && _baseline.BestSkill != null && _baseline.BestSkill.isRanged() && _baseline.HitChance >= 25;
            if (standing && (curAP >= shotAP * 2 || (_baseline.HitChance + M.Traits.jolt(state.Record,state.Family,true,S.Flight.isAirborne(_actor)) - M.Traits.jolt(state.Record,state.Family,false)) * (1.0 + M.RunningShotDamage * 0.01) <= _baseline.HitChance || !M.isRunningShotWeapon(_actor.getMainhandItem())))
                return null;
            local foesNow = this.profileFoes(_behavior, _actor, _role), harmHere = this.getArcherHarm(_actor, foesNow, origin);
            if (shotAP <= 6)
            {
                local maxAP = _actor.getActionPointsMax();
                local apCosts = null;
                local lvlAP = 0;
                try
                {
                    apCosts = _actor.getActionPointCosts();
                    lvlAP = _actor.getLevelActionPointCost();
                }
                catch (e) { apCosts = null; lvlAP = 0; }
                local remRefundSlots = M.isLight(_actor) ? ::Math.max(0, 2 - state.Turn.Refunded) : 0;

                local bestKite = null;
                local kiteTiles = [];
                local addedKite = {};
                local kiteStats = {};
                local q = [{ Tile = origin, Depth = 0, PathAP = 0, Refund = 0 }];
                local qi = 0;
                while (qi < q.len())
                {
                    local cur = q[qi++];
                    if (cur.Depth >= 2)
                        continue;
                    for (local d = 0; d < 6; ++d)
                    {
                        if (!cur.Tile.hasNextTile(d))
                            continue;
                        local nt = cur.Tile.getNextTile(d);
                        if (!nt.IsEmpty || ::Math.abs(nt.Level - cur.Tile.Level) > _actor.getMaxTraversibleLevels())
                            continue;
                        if (nt.hasZoneOfControlOtherThan(allies) || this.hasNegativeTile(_behavior, nt, _actor))
                            continue;
                        local stepAP = this.computeStepAP(cur.Tile, nt, apCosts, lvlAP, _actor);
                        if (stepAP <= 0)
                            continue;
                        local nextDepth = cur.Depth + 1;
                        local nextAP = cur.PathAP + stepAP;
                        if (nextAP > curAP)
                            continue;
                        local stepGain = (cur.Depth < remRefundSlots) ? M.lightRefund(stepAP) : 0;
                        local nextRefund = cur.Refund + stepGain;
                        local rk = nt.ID + ":" + nextDepth;
                        local improved = false;
                        if (!(rk in kiteStats))
                        {
                            kiteStats[rk] <- { MinAP = nextAP, MinRefund = nextRefund };
                            improved = true;
                        }
                        else
                        {
                            local rec = kiteStats[rk];
                            if (nextAP < rec.MinAP)
                            {
                                rec.MinAP = nextAP;
                                rec.MinRefund = nextRefund;
                                improved = true;
                            }
                            else if (nextAP == rec.MinAP && nextRefund < rec.MinRefund)
                            {
                                rec.MinRefund = nextRefund;
                                improved = true;
                            }
                        }
                        if (!improved)
                            continue;

                        if (q.len() < 128)
                            q.push({ Tile = nt, Depth = nextDepth, PathAP = nextAP, Refund = nextRefund });

                        if (!(nt.ID in addedKite))
                        {
                            addedKite[nt.ID] <- true;
                            // Strict net displacement rule: must reach >= 2 tiles away from StartTile!
                            local netD = startTile.getDistanceTo(nt);
                            if (netD >= 2 && netD > curNetDist)
                                kiteTiles.push(nt);
                        }
                    }
                }

                foreach (nt in kiteTiles)
                {
                    // Keep safe spacing from nearest melee enemy (>= 2 tiles) while keeping at least 1 enemy in shot range.
                    local minEnemyD = 99, hasShotTarget = false;
                    foreach (foe in _enemies)
                    {
                        local df = nt.getDistanceTo(foe.getTile());
                        if (df < minEnemyD) minEnemyD = df;
                        if (df >= shotMinR && df <= shotMaxR + nt.Level)
                            hasShotTarget = true;
                    }
                    // 跑位换来的加成很薄，别为它跑到更容易被贴住的地方
                    if (!hasShotTarget || minEnemyD <= 1 || standing && this.getArcherHarm(_actor, foesNow, nt) > harmHere)
                        continue;
                    local key = "move_only:archer_kite:" + nt.ID;
                    if (_failedKeys != null && (key in _failedKeys))
                        continue;
                    if (!nav.findPath(origin, nt, settings, 0))
                        continue;
                    local pCost = nav.getCostForPath(_actor, settings, curAP, fatAvail);
                    if (!pCost.IsComplete || pCost.End == null || pCost.End.ID != nt.ID || pCost.Tiles < 1)
                        continue;
                    local rk = nt.ID + ":" + pCost.Tiles;
                    local exactRefund = (rk in kiteStats && kiteStats[rk].MinAP == pCost.ActionPointsRequired) ? kiteStats[rk].MinRefund : null;
                    local refund = this.getExpectedLightRefund(_actor, state, pCost.Tiles, pCost.ActionPointsRequired, exactRefund);
                    local postAP = ::Math.min(maxAP, curAP - pCost.ActionPointsRequired + refund);
                    if (postAP < shotAP)
                        continue;

                    local kVal = 1.25 + (nt.Level - origin.Level) * 0.20 + (minEnemyD >= 3 ? 0.25 : 0.0) - this.getArcherHarm(_actor, foesNow, nt) * this.Tactics.DamageValue;
                    local sc = scoreBase * kVal;
                    if (_baseline != null && sc <= _baseline.Score * 0.95)
                        continue;
                    if (bestKite == null || sc > bestKite.Score)
                    {
                        bestKite = {
                            Mode = "move_only",
                            Key = key,
                            Skill = null,
                            SkillID = "move_running_shot",
                            Target = null,
                            TargetID = -1,
                            TargetTile = nt,
                            StepTile = nt,
                            LandingTile = nt,
                            Plan = null,
                            Score = sc,
                            Priority = "normal",
                            PaidAP = pCost.ActionPointsRequired - refund
                        };
                    }
                }
                if (bestKite != null)
                    return bestKite;
            }
        }
    }

    return null;
};

// ------------------------- 6b. Lance Weapon Switching (AI & Autopilot) -------------------------
// Prevents broken/dismounted/bogged-down lance riders from poking weakly, and swaps back to an intact
// lance in open space when a valid charge is ready this turn (max 1 switch per round per actor).
AI.LanceSwitchRound <- {};
M.on("battle.start", function( _ctx ) { AI.LanceSwitchRound = {}; });

AI.getItemSwitchAP <- function( _actor )
{
    local qh = _actor.getSkills().getSkillByID("perk.quick_hands");
    if (qh != null)
    {
        local spent = false;
        try { spent = qh.m.IsSpent == true; } catch (e) { spent = false; }
        if (!spent)
            return 0;
    }
    local cost = 4;
    try { cost = ::Const.Combat.ItemActionAPCost; } catch (e2) { cost = 4; }
    return cost;
};

AI.weaponAvgDamage <- function( _wep )
{
    if (_wep == null || _wep == -1)
        return 0.0;
    local dMin = 0, dMax = 0;
    try { dMin = _wep.m.RegularDamage; dMax = _wep.m.RegularDamageMax; } catch (e) { return 0.0; }
    return (dMin + dMax) * 0.5;
};

AI.findBestBagBackupMelee <- function( _actor )
{
    local items = _actor.getItems();
    if (items == null)
        return null;
    local off = items.getItemAtSlot(::Const.ItemSlot.Offhand);
    local hasShield = off != null && off != -1 && off.isItemType(::Const.Items.ItemType.Shield);
    local bag = items.getAllItemsAtSlot(::Const.ItemSlot.Bag);
    if (bag == null || bag.len() == 0)
        return null;
    local best = null, bestScore = -1.0;
    foreach (it in bag)
    {
        if (it == null || it == -1 || !it.isItemType(::Const.Items.ItemType.MeleeWeapon) || M.isLance(it))
            continue;
        if (it.getCondition() <= 0)
            continue;
        local is2H = it.isItemType(::Const.Items.ItemType.TwoHanded);
        if (hasShield && is2H)
            continue;
        local sc = this.weaponAvgDamage(it) + (is2H ? 5.0 : 0.0);
        if (sc > bestScore)
        {
            bestScore = sc;
            best = it;
        }
    }
    return best;
};

AI.findIntactBagLance <- function( _actor )
{
    local items = _actor.getItems();
    if (items == null)
        return null;
    local bag = items.getAllItemsAtSlot(::Const.ItemSlot.Bag);
    if (bag == null || bag.len() == 0)
        return null;
    local best = null, bestScore = -1.0;
    foreach (it in bag)
    {
        if (it == null || it == -1 || !M.isLance(it) || it.getCondition() <= 0)
            continue;
        local sc = this.weaponAvgDamage(it);
        if (sc > bestScore)
        {
            bestScore = sc;
            best = it;
        }
    }
    return best;
};

AI.evaluateLanceSwitch <- function( _behavior, _actor, _role, _enemies, _failedKeys )
{
    if (_actor.getFlags().has("FH_Close")) return null;
    local id = _actor.getID(), round = ::Time.getRound();
    if ((id in this.LanceSwitchRound) && this.LanceSwitchRound[id] == round)
        return null;
    local ap = _actor.getActionPoints();
    local switchAP = this.getItemSwitchAP(_actor);
    if (ap < switchAP)
        return null;

    local main = M.getMainhandMelee(_actor);
    local origin = _actor.getTile();
    local allies = _actor.getAlliedFactions();
    local engaged = origin != null && origin.hasZoneOfControlOtherThan(allies);
    local scoreBase = ::Const.AI.Behavior.Score.Attack;

    // Case 1: Holding a Lance -> switch to backup melee when broken, dismounted, or bogged down in melee.
    if (M.isLance(main))
    {
        local backup = this.findBestBagBackupMelee(_actor);
        if (backup == null)
            return null;
        local key = "switch_lance:to_backup:" + backup.getInstanceID();
        if (_failedKeys != null && (key in _failedKeys))
            return null;

        local forced = M.isLanceBroken(main) || !_role.IsMounted;
        if (forced)
        {
            return {
                Mode = "switch_lance", Key = key, Skill = null, SkillID = "switch_lance",
                Target = null, TargetID = -1, TargetTile = origin, StepTile = null, LandingTile = null,
                SwapItem = backup, Plan = null, Score = scoreBase * 2.40, Priority = "lance_switch", PaidAP = switchAP
            };
        }

        // Mounted, intact lance, bogged in ZOC, cannot charge now, and backup hits noticeably harder in close quarters.
        // 自动战斗（Plan A）及我方亡灵宠物骑手（含尸妖王）按贴身平刺的实际伤害比；敌人仍按武器面板比
        local auto = this.isFriendlyAIRider(_actor);
        if (engaged && M.getChargeBlock(_actor) != null && this.weaponAvgDamage(backup) > this.weaponAvgDamage(main) * (auto ? M.LanceCloseDmgMult : 1.0) + 4.0)
        {
            // Do not waste AP switching if we can still Wheel About to re-charge next turn, unless we have Quick Hands or enough AP to swing.
            local canWheel = false;
            local wSk = _actor.getSkills().getSkillByID(M.WheelID);
            if (wSk != null && !wSk.isHidden() && wSk.isUsable() && wSk.isAffordable())
                canWheel = true;
            // 自动战斗：回马也换不来下回合的冲锋，就别为它留着骑枪；这时哪怕换完没行动点出手，也先换好
            local stuck = auto && !this.getChargeOutlook(_actor, _role, 0, wSk != null && !wSk.isHidden() ? wSk.getMountFatigueCost() : 0).Ready;
            if (stuck || !canWheel && (switchAP == 0 || ap - switchAP >= 4))
            {
                return {
                    Mode = "switch_lance", Key = key, Skill = null, SkillID = "switch_lance",
                    Target = null, TargetID = -1, TargetTile = origin, StepTile = null, LandingTile = null,
                    SwapItem = backup, Plan = null, Score = scoreBase * 1.45, Priority = "lance_switch", PaidAP = switchAP
                };
            }
        }
        return null;
    }

    // Case 2: Mounted with backup weapon in hand and an intact Lance in Bag -> swap back to Lance when a charge is ready right now!
    if (_role.IsMounted && !engaged && !M.isArenaChargeLocked() && _enemies != null && _enemies.len() > 0)
    {
        local state = _role.State;
        if (state == null || state.Family.Charge == null || state.Turn.Charged || state.Turn.Wheeled || state.Turn.Disengaged)
            return null;
        if (M.chargeCooldownLeft(state, _actor) > 0)
            return null;
        if (_actor.getCurrentProperties().IsRooted)
            return null;
        if (state.Family.IsHorse && M.isStartledAt(_actor, origin))
            return null;
        local chargeCost = AI.previewChargeCost(state, _actor);
        if (chargeCost == null || ap - switchAP < ::Math.max(5, chargeCost.AP))
            return null;
        local needRiderFat = ::Math.max(chargeCost.RiderFatigue, M.ChargeRiderFatigueBase + 14);
        if ((_actor.getFatigueMax() - _actor.getFatigue()) < needRiderFat)
            return null;
        local mountCost = M.getChargeMountFatigue(_actor, false);
        if (M.getMountFatigueAvailable(_actor) < mountCost)
            return null;
        local bagLance = this.findIntactBagLance(_actor);
        if (bagLance == null)
            return null;
        local key = "switch_lance:to_lance:" + bagLance.getInstanceID();
        if (_failedKeys != null && (key in _failedKeys))
            return null;

        local maxDist = M.chargeRange(state) + 1;
        local hasTargetInRange = false;
        foreach (foe in _enemies)
        {
            if (foe == null || !foe.isPlacedOnMap())
                continue;
            local d = origin.getDistanceTo(foe.getTile());
            if (d >= 2 && d <= maxDist)
            {
                local plans = M.planCharge(_actor, foe.getTile(), origin);
                if (plans.len() > 0)
                {
                    hasTargetInRange = true;
                    break;
                }
            }
        }
        if (hasTargetInRange)
        {
            return {
                Mode = "switch_lance", Key = key, Skill = null, SkillID = "switch_lance",
                Target = null, TargetID = -1, TargetTile = origin, StepTile = null, LandingTile = null,
                SwapItem = bagLance, Plan = null, Score = scoreBase * 1.95, Priority = "lance_switch", PaidAP = switchAP
            };
        }
    }

    return null;
};

// ------------------------- 7. Master Decision Evaluator -------------------------

AI.evaluateActor <- function( _behavior, _entity, _failedKeys = null, _view = null )
{
    local actor = this.unwrap(_entity);
    if (!this.isEntityValid(actor))
        return null;
    if (actor.getMoraleState() == ::Const.MoraleState.Fleeing || actor.getCurrentProperties().IsStunned)
        return null;
    if (::Tactical.State.isAutoRetreat())
        return null;

    local role = this.getRoleProfile(actor);
    if (_view != null) _view.Role <- role;
    local holdingLance = M.isLance(M.getMainhandMelee(actor));
    // Fast exit for non-mounted units when no riders exist on the battlefield (unless holding a dismounted/broken Lance).
    local hasRiders = M.Battle != null && M.Battle.HasRiders;
    if (!role.IsMounted && !hasRiders && !holdingLance)
        return null;

    local enemies = this.collectVisibleEnemies(_behavior, actor);
    if (_view != null) _view.Visible <- enemies;
    if (enemies.len() == 0 && !role.IsMounted && !holdingLance)
        return null;

    this.openCache(_behavior, actor, enemies);
    // The optional view lives only inside the calling flight evaluator. Never
    // carry a target, cost or location into a subsequent action.
    if (_view != null) _view.Cache <- this.Cache;
    local ret = null, error = null;
    try { ret = this.chooseOption(_behavior, actor, role, enemies, _failedKeys); }
    catch (e) { error = e; }
    this.closeCache();
    if (error != null)
        throw error;
    return ret;
};

AI.chooseOption <- function( _behavior, actor, role, enemies, _failedKeys )
{
    local diag = {
        Round = ::Time.getRound(),
        ActorID = actor.getID(),
        Family = role.FamilyID != null ? role.FamilyID : "walker",
        Mode = "none",
        SkillID = "",
        TargetID = -1,
        OriginTileID = actor.getTile().ID,
        StepTileID = -1,
        LandingTileID = -1,
        Score = 0.0,
        BaselineScore = 0.0,
        CandidatesCount = 0,
        RejectedReasons = [],
        PaidAP = 0,
        Hold = false,
        StandShot = false,
        Spare = null
    };

    local masterCtx = this.getMasterContext(actor, role, enemies);
    local baseline = this.estimateNormalBaseline(_behavior, actor, role, enemies);
    diag.BaselineScore = baseline.Score;

    local best = null;
    local consider = function( _cand )
    {
        if (_cand != null && _cand.Score > 0.0 && (best == null || _cand.Score > best.Score))
            best = _cand;
    };

    local lanceSwitch = this.evaluateLanceSwitch(_behavior, actor, role, enemies, _failedKeys);
    local isSwapToLance = lanceSwitch != null && lanceSwitch.Key.find("switch_lance:to_lance:") == 0;
    if (lanceSwitch != null && !isSwapToLance)
        consider(lanceSwitch);

    if (role.IsMounted)
    {
        local charge = this.findBestChargeOption(_behavior, actor, role, masterCtx, baseline, enemies, _failedKeys, diag);
        consider(charge);
        if (role.Caster==null) consider(this.findBestSpectralChargeOption(_behavior, actor, role, masterCtx, baseline, enemies, _failedKeys, diag));
        else consider(this.Casters.screen(_behavior,actor,role,enemies,_failedKeys));
        // When a rider holding a backup 1H weapon can swap to an intact Bag Lance AND immediately charge this turn,
        // prioritize swapping to the Lance over charging with the backup weapon (except during Mentor emergencies).
        if (isSwapToLance)
        {
            if (best != null && (best.Mode == "charge" || best.Mode == "move_charge") && best.Priority != "mentor_emergency")
                lanceSwitch.Score = ::Math.maxf(lanceSwitch.Score, best.Score + 5.0);
            consider(lanceSwitch);
        }
        // 出刀、撕咬、回马留到最后按整回合一起比
        local blows = [
            this.findBestWheelAboutOption(_behavior, actor, role, masterCtx, baseline, enemies, _failedKeys, diag),
            this.findBestMountBiteOption(_behavior, actor, role, masterCtx, baseline, enemies, _failedKeys, diag),
            this.findBestSerpentBiteOption(_behavior, actor, role, masterCtx, baseline, enemies, _failedKeys, diag)
        ];
        if (role.IsRanged)
            foreach (blow in blows)
                consider(blow);
        consider(this.findBestMountDevourOption(_behavior, actor, role, masterCtx, baseline, enemies, _failedKeys, diag));
        consider(this.findBestMountWebOption(_behavior, actor, role, masterCtx, baseline, enemies, _failedKeys, diag));
        consider(this.findBestPositioningOption(_behavior, actor, role, masterCtx, baseline, enemies, _failedKeys, diag));
        consider(this.findArcherShot(_behavior, actor, role, baseline, enemies, _failedKeys, diag));
        consider(this.findArcherRetreat(_behavior, actor, role, masterCtx, baseline, enemies, _failedKeys, diag));
        local rite = this.findBestCrusaderOption(_behavior, actor, role, baseline, enemies, _failedKeys, diag);
        consider(rite);
        local policy = this.planRiderTurn(_behavior, actor, role, masterCtx, best, _failedKeys, diag);
        consider(policy.Option);
        diag.Hold = policy.Hold;
        local strike = this.findBestStrikeOption(_behavior, actor, role, baseline, enemies, _failedKeys, diag), top = baseline.Score;
        if (!role.IsRanged)
        {
            foreach (blow in blows)
                if (blow != null)
                    top = ::Math.maxf(top, blow.Score);
            local turn = this.planMeleeTurn(_behavior, actor, role, strike, top, enemies, _failedKeys, diag);
            if (turn == null)
                foreach (blow in blows)
                    consider(blow);
            else if (turn != strike)
            {
                strike = null;
                consider(turn);
            }
        }
        consider(strike);
        // 用完不耽误自己冲锋或出刀的激励先放：冲出去以后就够不着队友了
        if (rite != null && best != rite && "First" in rite && rite.First)
        {
            rite.Score = ::Math.maxf(best.Score, baseline.Score) + 1.0;
            best = rite;
        }
        // 没有别的打算、又不原地等：接下来就是原版接敌走过去贴身，那不如冲过去
        if (best == null && !diag.Hold && !role.IsRanged && diag.Spare != null)
            consider(diag.Spare);
        // 射手站着就有靶子可射：先射，不为了换位白扣命中
        diag.StandShot = role.IsRanged && !role.State.Turn.Moved && baseline.BestSkill != null && baseline.BestSkill.isRanged() && baseline.HitChance >= 25;
    }
    else if (role.IsWalker && !role.IsCavalry)
    {
        consider(this.findBestSlayMountOption(_behavior, actor, role, masterCtx, baseline, enemies, _failedKeys, diag));
        consider(this.findBestUnhorseOption(_behavior, actor, role, masterCtx, baseline, enemies, _failedKeys, diag));
        consider(this.findBestSpearwallOption(_behavior, actor, role, masterCtx, baseline, enemies, _failedKeys, diag));
        consider(this.findWallStep(_behavior, actor, role, baseline, enemies, _failedKeys, diag));
        if (!this.isUnderAutopilot(actor))
            consider(this.findBestStrikeOption(_behavior, actor, role, baseline, enemies, _failedKeys, diag));
        consider(this.findBestPositioningOption(_behavior, actor, role, masterCtx, baseline, enemies, _failedKeys, diag));
    }

    if (this.isPlayerAlliedFaction(actor) && actor.getSkills().hasSkill("actives.throw_net")
        && this.PlanA.controls(actor) && !S.Flight.isEnabled()
        && (best==null || best.Priority!="mentor_emergency" && best.Priority!="mentor_intercept"))
    {
        local net=S.Flight.AI.counterNet(actor,enemies,_failedKeys);
        if (net==null) net=this.PlanA.netStep(_behavior,actor,enemies,_failedKeys);
        consider(net);
    }

    if (best != null)
    {
        diag.Mode = best.Mode;
        diag.SkillID = best.SkillID;
        diag.TargetID = best.TargetID;
        diag.StepTileID = best.StepTile != null ? best.StepTile.ID : -1;
        diag.LandingTileID = best.LandingTile != null ? best.LandingTile.ID : -1;
        diag.Score = best.Score;
        diag.PaidAP = best.PaidAP;
    }

    diag.Spare = null;   // 决定留着给别处查，不带着单位和格子的引用
    this.LastDecisions[actor.getID()] <- diag;
    if (this.DebugLog && best != null)
    {
        local reasons = "";
        foreach (reason in diag.RejectedReasons)
            reasons += (reasons == "" ? " reject=" : ",") + reason;
        ::logInfo("[亡灵主宰·骑兵AI] R" + diag.Round + " id=" + diag.ActorID + " fam=" + diag.Family + " mode=" + diag.Mode + " skill=" + diag.SkillID + " score=" + diag.Score + " baseScore=" + diag.BaselineScore + reasons);
    }

    return best;
};

// ------------------------- 8. Agent Injection & Existing Behavior Coordination Hooks -------------------------

AI.ensureAgentBehavior <- function( _agent, _finalize = true )
{
    local agent = this.unwrap(_agent);
    if (agent == null)
        return false;
    local isPlayer = false;
    try
    {
        isPlayer = agent.getID() == ::Const.AI.Agent.ID.Player || agent.ClassName == "player_agent" || agent.ClassName == "bf_player_agent";
    }
    catch (e) { isPlayer = false; }
    if (isPlayer)
        return false;

    local bid = ::Const.AI.Behavior.ID[this.BehaviorIDKey];
    local added = false;
    if (agent.getBehavior(bid) == null)
    {
        local beh = ::new(this.BehaviorScript);
        if (beh != null)
        {
            agent.addBehavior(beh);
            added = true;
        }
    }
    // Ensure BehaviorMult array covers our behavior ID and is non-zero.
    try
    {
        local props = agent.m.Properties;
        if (props != null && "BehaviorMult" in props && props.BehaviorMult != null)
        {
            while (props.BehaviorMult.len() <= bid)
                props.BehaviorMult.push(1.0);
            if (props.BehaviorMult[bid] <= 0.0)
                props.BehaviorMult[bid] = 1.0;
        }
    }
    catch (eBM) {}
    if (added && _finalize)
        agent.finalizeBehaviors();
    return added;
};

mod.hook("scripts/ai/tactical/agent", function(q)
{
    q.m.PaleMountAIFinalizing <- false;

    q.finalizeBehaviors = @(__original) function()
    {
        if (!this.m.PaleMountAIFinalizing)
        {
            this.m.PaleMountAIFinalizing = true;
            try { AI.ensureAgentBehavior(this, false); }
            catch (e) { ::logError("[亡灵主宰·骑兵AI] finalizeBehaviors 注入失败：" + e); }
            this.m.PaleMountAIFinalizing = false;
        }
        return __original();
    };

    q.onTurnStarted = @(__original) function()
    {
        try { AI.ensureAgentBehavior(this, true); }
        catch (e) { ::logError("[亡灵主宰·骑兵AI] onTurnStarted 注入失败：" + e); }
        return __original();
    };

    q.onTurnResumed = @(__original) function()
    {
        try { AI.ensureAgentBehavior(this, true); }
        catch (e) { ::logError("[亡灵主宰·骑兵AI] onTurnResumed 注入失败：" + e); }
        return __original();
    };

    // Final arbitration: emergency Mentor-peel survives formation locks, riders follow the turn plan instead of a weighted lottery.
    q.sortBehaviors = @(__original) function()
    {
        local behavior = this.getBehavior(::Const.AI.Behavior.ID[AI.BehaviorIDKey]);
        if (behavior == null)
            return __original();
        local saved = {
            Score = behavior.m.Score * 1.0, Mode = behavior.m.Mode, Priority = behavior.m.Priority, Landing = behavior.m.LandingTile,
            Hold = behavior.m.Hold, Round = behavior.m.HoldRound
        };
        local ret = __original();
        local changed = false;
        try
        {
            local actor=AI.unwrap(this.getActor());
            if (AI.isEntityValid(actor) && actor.getFaction()==::Const.Faction.PlayerAnimals)
                changed=AI.PlanA.keepCoffinInFight(this,actor);
            changed=AI.resolvePick(this,behavior,saved) || changed;
        }
        catch (e) { ::logError("[亡灵主宰·骑兵AI] 行为仲裁失败：" + e); }
        // pickBehavior() reads SortedBehaviors; Behaviors keeps the evaluation order and must never be re-sorted by score.
        if (changed)
            this.m.SortedBehaviors.sort(@(_a, _b) _b.getScore() <=> _a.getScore());
        return ret;
    };
});

AI.getWalkerAttack <- function( _actor, _skill )
{
    return _skill != null ? _skill : _actor.getSkills().getAttackOfOpportunity();
};

// Unified target value adjustments & hard blocks (Slay Mount for riders, Net immunity for spectral/ghost riders).
mod.hook("scripts/ai/tactical/behavior", function(q)
{
    q.queryTargetValue = @(__original) function( _entity, _target, _skill = null )
    {
        local actor = AI.unwrap(_entity);
        local target = AI.unwrap(_target);
        if (actor == null || target == null)
            return __original(_entity, _target, _skill);

        if (_skill != null)
        {
            local sid = _skill.getID();
            // HARD IRON LAW: Mounted/cavalry units NEVER evaluate Slay Mount!
            if (sid == M.SlayID && (!M.isWalker(actor) || M.isCavalry(actor)))
                return 0.0;
            // HARD NET IMMUNITY LAW: Never evaluate net/web against root-immune spectral or ghost cavalry!
            if ((sid == "actives.throw_net" || sid == "actives.rf_net_pull" || sid == AI.SkillIDs.Web) && M.getNetBlock(target) != null)
                return 0.0;
        }

        local score = __original(_entity, _target, _skill);
        if (score <= 0.0)
            return score;

        if (_skill != null && _skill.isAttack())
            score *= AI.counterCavalryFactor(actor, target, _skill);
        if ("FH" in S && "eliteFocus" in S.FH)
            score *= S.FH.eliteFocus(actor, target, _skill);

        // Spider web target weighting (mirrors pale_mounted_racial net logic for pale_mount_web).
        if (_skill != null && _skill.getID() == AI.SkillIDs.Web)
        {
            local tState = M.getState(target);
            if (tState != null && tState.Riding)
            {
                if (AI.isChargeCapable(target) && M.chargeCooldownLeft(tState) == 0)
                    score *= 1.50;
                else if (M.countAdjacentEnemies(target) >= 2)
                    score *= 0.60;
            }
            return score;
        }

        // Anti-cavalry weighting for walkers with spears / polearms / 2-tile 2H weapons (Section 3.7 & 6.4).
        // Movement behaviors (ai_engage_melee) ask without a skill: judge them by the basic weapon attack so spearmen walk at the riders.
        local attack = AI.getWalkerAttack(actor, _skill);
        if (attack != null && attack.isAttack() && M.isWalker(actor) && M.isCavalry(target))
        {
            local atk = M.describeAttack(attack, actor);
            if (atk.Melee)
            {
                local mult = M.antiCavalryMult(atk.Spear || atk.Polearm, true, atk.Piercing, atk.Long);
                if (mult >= 1.50)
                    score *= 1.25;
                else if (mult >= 1.25)
                    score *= 1.12;
                local tState = M.getState(target);
                if (tState != null && tState.Exposed && atk.Polearm)
                    score *= 1.15; // Polearm intercept (+10% hit) on exposed charger
                // Extra escort boost when a walking defender strikes enemy cavalry threatening Mentor.
                if (AI.isPlayerAlliedFaction(actor))
                {
                    local mentor = AI.findMentor(actor);
                    if (AI.isEntityValid(mentor) && target.getTile().getDistanceTo(mentor.getTile()) <= 4)
                        score *= (AI.isLichKing(actor) ? 1.35 : 1.15);
                }
            }
        }

        // Native wolfriders retain their own behavior tree and have no separate mount record.
        if (M.isVanillaWolfrider(actor))
        {
            if (AI.isHighValueBackliner(target) || target.getHitpointsPct() <= 0.45) score *= 1.25;
            if (M.isBracing(target) && target.getHitpointsPct() > 0.45) score *= 0.72;
        }

        // Family target preferences for ordinary mounted attacks.
        local aState = M.getState(actor);
        if (aState != null && aState.Riding && _skill != null && _skill.isAttack())
        {
            local fid = aState.Family.ID;
            if (fid == "wolf" || fid == "hyena")
            {
                if (target.getHitpointsPct() <= 0.50 || target.isArmedWithRangedWeapon())
                    score *= 1.18;
            }
            else if (fid == "camel")
            {
                local tState = M.getState(target);
                if (tState != null && tState.Riding && tState.Family.IsHorse)
                    score *= 1.25;
            }
            else if (fid == "hellhound")
            {
                if (AI.isHighValueBackliner(target))
                    score *= 1.28;
            }
        }

        return score;
    };
});

// Belt-and-suspenders guard on ai_attack_default: never allow a mounted actor to select pale_slay_mount.
mod.hook("scripts/ai/tactical/behaviors/ai_attack_default", function(q)
{
    q.onEvaluate = @(__original) function( _entity )
    {
        local score = __original(_entity);
        if (score > 0 && this.m.Skill != null && this.m.Skill.getID() == M.SlayID
            && (!M.isWalker(_entity) || M.isCavalry(_entity)))
        {
            this.m.Skill = null;
            this.m.TargetTile = null;
            return ::Const.AI.Behavior.Score.Zero;
        }
        return score;
    };
});

// Walker spearwall boost when charge-ready enemy cavalry (non-spearwall-ignoring) threaten the tile.
mod.hook("scripts/ai/tactical/behaviors/ai_defend_spearwall", function(q)
{
    q.onEvaluate = @(__original) function( _entity )
    {
        if (M.isMounted(_entity))
            return ::Const.AI.Behavior.Score.Zero;   // 骑乘时不能架矛墙
        local score = __original(_entity);
        if (score <= 0 || M.Battle == null || !M.Battle.HasRiders || !M.isWalker(_entity) || !_entity.isPlacedOnMap())
            return score;
        local ag = this.getAgent();
        if (ag == null)
            return score;
        local myTile = _entity.getTile();
        local enemyChargers = 0, comers = 0, isKited = false, usable = false, allies = AI.collectAllies(_entity);
        foreach (op in ag.getKnownOpponents())
        {
            local foe = AI.unwrap(op.Actor);
            if (!AI.isEntityValid(foe) || foe.isAlliedWith(_entity) || !AI.mayTrackCurrentOpponent(_entity, foe)
                || foe.getMoraleState() == ::Const.MoraleState.Fleeing)
                continue;
            local st = M.getState(foe);
            local d = myTile.getDistanceTo(foe.getTile());
            if (foe.isArmedWithRangedWeapon())
            {
                isKited = isKited || st != null && st.Riding;
                continue;
            }
            if (d <= 5)
                ++comers;
            usable = usable || AI.isWallUseful(_entity, myTile, foe, allies);
            if (AI.isChargeCapable(foe) && !st.Family.Charge.IgnoreSpearwall && M.chargeCooldownLeft(st) == 0 && d >= 2 && d <= M.chargeRange(st) + 3)
                ++enemyChargers;
        }
        // 骑射手不冲锋也不贴身：附近没有会走上来的近战敌人时，架矛只是站着挨射
        if (isKited && comers == 0 && enemyChargers == 0)
            return ::Const.AI.Behavior.Score.Zero;
        // 队友挡在前面，或者对方在两格外就打得到人：矛墙刺不到谁
        if (!usable)
            return ::Const.AI.Behavior.Score.Zero;
        if (enemyChargers > 0)
            score *= (1.0 + 0.25 * ::Math.min(3, enemyChargers));
        return score;
    };
});

// Section 3.9: Compare breaking free vs attacking in place for rooted/netted mounted riders.
mod.hook("scripts/ai/tactical/behaviors/ai_break_free", function(q)
{
    q.onEvaluate = @(__original) function( _entity )
    {
        local score = __original(_entity);
        if (score <= 0 || !M.isMounted(_entity) || !_entity.isPlacedOnMap())
            return score;
        local state = M.getState(_entity);
        local myTile = _entity.getTile();
        local adj = M.countAdjacentEnemies(_entity);
        local bfSkill = _entity.getSkills().getSkillByID("actives.break_free");
        local bfChance = 50;
        if (bfSkill != null)
        {
            try { bfChance = bfSkill.getChance(); } catch (e) { bfChance = 50; }
        }
        if (adj == 0)
        {
            // No adjacent melee target while rooted -> strongly prioritize breaking free to restore mobility/charge.
            if (!_entity.isArmedWithRangedWeapon())
                return ::Math.maxf(score, ::Const.AI.Behavior.Score.Attack * 1.45);
            return score;
        }
        // Adjacent enemy exists: check if rider has a high-value or lethal standing melee attack.
        local atk = M.getMainhandMelee(_entity);
        local apLeft = _entity.getActionPoints();
        if (atk != null && bfChance < 55 && apLeft <= 6)
            return ::Math.minf(score, 2.0); // Attack in place instead of burning AP on low-chance break free
        if (adj >= 2 && bfChance >= 65 && state.Record.Dur * 100 < M.pullRule(state).Threshold * state.Record.DurMax)
            return ::Math.maxf(score, ::Const.AI.Behavior.Score.Attack * 1.35);
        return score;
    };
});

// Guard ai_attack_throw_net against ever finalizing a root-immune spectral/ghost rider target (generator-safe evaluate hook).
mod.hook("scripts/ai/tactical/behaviors/ai_attack_throw_net", function(q)
{
    q.evaluate = @(__original) function( _entity )
    {
        local done = __original(_entity);
        if (done && this.m.Score > 0)
        {
            local tgtTile = null;
            try { tgtTile = this.m.TargetTile; } catch (e0) { tgtTile = null; }
            if (tgtTile != null && tgtTile.IsOccupiedByActor)
            {
                local tgt = AI.unwrap(tgtTile.getEntity());
                if (tgt != null && M.getNetBlock(tgt) != null)
                {
                    try { this.m.TargetTile = null; } catch (e1) {}
                    try { this.m.Skill = null; } catch (e2) {}
                    try { this.m.SelectedSkill = null; } catch (e3) {}
                    this.m.Score = 0;
                }
            }
        }
        return done;
    };
});

// 手里或背包里有骑枪时，何时换武器只由 evaluateLanceSwitch 决定。原版“换近战武器”不认识骑枪，
// 会把好枪换成剑、下一次评估又换回来，一回合白花 8 点行动点。空手、被缴械时仍走原版。
AI.isLanceKit <- function( _actor )
{
    local main = M.getMainhandMelee(_actor);
    if (main == null)
        return false;
    if (M.isLance(main))
        return true;
    foreach (it in _actor.getItems().getAllItemsAtSlot(::Const.ItemSlot.Bag))
        if (it != null && it != -1 && M.isLance(it))
            return true;
    return false;
};

mod.hook("scripts/ai/tactical/behaviors/ai_switchto_melee", function(q)
{
    q.onEvaluate = @(__original) function( _entity )
    {
        if (AI.isLanceKit(_entity))
            return ::Const.AI.Behavior.Score.Zero;
        return __original(_entity);
    };
});

// Movement guards for mounted actors (generator-safe evaluate hooks).
mod.hook("scripts/ai/tactical/behaviors/ai_engage_melee", function(q)
{
    q.evaluate = @(__original) function( _entity )
    {
        // 矛墙只刺走进来的人。架好了就守在原地，走过去贴身会让它白架；刚走到长柄手身边的，也别再往前冲
        local id = _entity.getID();
        if (_entity.getSkills().hasSkill("effects.spearwall") || M.Battle != null && id in M.Battle.WallPosts && M.Battle.WallPosts[id] == ::Time.getRound())
        {
            try { this.m.Thread = null; } catch (e) {}
            try { this.m.TargetTile = null; } catch (e1) {}
            this.m.Score = 0;
            return true;
        }
        local state = M.getState(_entity);
        local done = __original(_entity);
        if (done && this.m.Score > 0 && state != null && state.Riding)
        {
            local dest = null;
            try { dest = this.m.TargetTile; } catch (e2) { dest = null; }
            if (dest != null && AI.isFireShy(state) && AI.getTileFireHazard(dest))
            {
                try { this.m.TargetTile = null; } catch (e3) {}
                this.m.Score = 0;
            }
        }
        return done;
    };
});

mod.hook("scripts/ai/tactical/behaviors/ai_engage_ranged", function(q)
{
    q.evaluate = @(__original) function( _entity )
    {
        local state = M.getState(_entity);
        if (state != null && state.Riding)
        {
            // Heavy crossbow & handgonne riders MUST reload BEFORE moving (moving locks reload for the turn, Section 3.1/6.4).
            local main = _entity.getItems().getItemAtSlot(::Const.ItemSlot.Mainhand);
            if (!state.Turn.Moved && AI.isHeavyReloadWeapon(main))
            {
                foreach (rid in ["actives.reload_bolt", "actives.reload_handgonne"])
                {
                    local rsk = _entity.getSkills().getSkillByID(rid);
                    if (rsk != null && !rsk.isHidden() && rsk.isUsable() && rsk.isAffordable())
                    {
                        try { this.m.Thread = null; } catch (e2) {}
                        try { this.m.TargetTile = null; } catch (e3) {}
                        this.m.Score = 0;
                        return true;
                    }
                }
            }
        }
        local done = __original(_entity);
        if (done && this.m.Score > 0 && state != null && state.Riding)
        {
            local dest = null;
            try { dest = this.m.TargetTile; } catch (e4) { dest = null; }
            if (dest != null && AI.isFireShy(state) && AI.getTileFireHazard(dest))
            {
                try { this.m.TargetTile = null; } catch (e5) {}
                this.m.Score = 0;
                return done;
            }
            // Prevent mounted archers from oscillating back toward StartTile after already qualifying for Running Shot.
            if (dest != null && state.Turn.StartTile != null && _entity.isPlacedOnMap() && !state.Turn.ShotUsed
                && state.Turn.StartTile.getDistanceTo(_entity.getTile()) >= 2
                && state.Turn.StartTile.getDistanceTo(dest) < 2)
            {
                try { this.m.TargetTile = null; } catch (e6) {}
                this.m.Score = 0;
            }
        }
        return done;
    };
});
