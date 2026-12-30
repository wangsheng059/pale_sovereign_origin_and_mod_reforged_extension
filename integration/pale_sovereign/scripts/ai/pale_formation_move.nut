this.pale_formation_move <- ::inherit("scripts/ai/tactical/behavior", {
    m = { LastStage = "", NextTile = null, Moving = false, Joined = false, BlockedRound = -1, VisitedRound = -1, VisitedTiles = null },

    function create()
    {
        this.m.ID = ::Const.AI.Behavior.ID.PaleFormation;
        this.m.Order = ::Const.AI.Behavior.Order.PaleFormation;
        this.m.VisitedTiles = {};
        this.behavior.create();
    }

    function onTurnStarted()
    {
        this.m.VisitedRound = ::Time.getRound();
        this.m.VisitedTiles = {};
    }

    function settingsFor(actor)
    {
        local settings = ::Tactical.getNavigator().createSettings();
        settings.ActionPointCosts = actor.getActionPointCosts();
        settings.FatigueCosts = actor.getFatigueCosts();
        settings.FatigueCostFactor = 0.0;
        settings.ActionPointCostPerLevel = actor.getLevelActionPointCost();
        settings.FatigueCostPerLevel = actor.getLevelFatigueCost();
        settings.MaxLevelDifference = actor.getMaxTraversibleLevels();
        settings.AllowZoneOfControlPassing = false;
        settings.ZoneOfControlCost = ::Const.AI.Behavior.ZoneOfControlAPPenalty;
        settings.AlliedFactions = actor.getAlliedFactions();
        settings.Faction = actor.getFaction();
        return settings;
    }

    function firstStep(actor, settings, goal, range)
    {
        local nav = ::Tactical.getNavigator(), origin = actor.getTile();
        if (!nav.findPath(origin, goal, settings, range)) return null;
        local path = nav.getCostForPath(actor, settings, actor.getActionPoints(), actor.getFatigueMax() - actor.getFatigue());
        if (path.Tiles < 1 || path.End == null || path.End.ID == origin.ID) return null;
        local first = path.Tiles == 1 ? path.End : path.First;
        return first != null && first.IsEmpty && origin.getDistanceTo(first) == 1 ? first : null;
    }

    function regroup(actor, group, threats, settings)
    {
        local origin = actor.getTile(), nearest = 99;
        local ridgeLevel = 0;
        foreach (t in group.Tiles) {
            nearest = ::Math.min(nearest, t.getDistanceTo(origin));
            if (t.Level > ridgeLevel) ridgeLevel = t.Level;
        }
        local smart = ::Autopilot.conf("bgpSmartFrontline");
        local isDisposable = !::PaleSovereign.isChampionAI(actor);
        local enemyRanged = 0;
        if (smart) {
            foreach (e in threats) {
                local isR = ("IsRanged" in e) ? e.IsRanged : (e.Tile.IsOccupiedByActor && e.Tile.getEntity().isArmedWithRangedWeapon());
                if (isR) ++enemyRanged;
            }
        }
        // Gen 87 Pillar 0A: Synchronize Barrow Guard & skill-summoned formation undead with squad high-ground hold,
        // FALLBACK_REAR, and StallBroken fog advance (never affects corpse-raised undead, which do not use PaleFormation).
        local holdingHighGround = false;
        local fallbackRear = false;
        local fogStallAdvance = false;
        if (smart) {
            try {
                if ("BGP" in ::getroottable() && "Autopilot" in ::BGP && "Frontline" in ::BGP.Autopilot) {
                    local F = ::BGP.Autopilot.Frontline;
                    local fInfo = F.assessBattle(actor, this.getAgent());
                    local fSt = F.battleState();
                    if (fInfo != null) {
                        if (("HoldingHighGroundDef" in fInfo) && fInfo.HoldingHighGroundDef)
                            holdingHighGround = true;
                        if (fInfo.OpeningPlan != null && fInfo.OpeningPlan.Mode == "FALLBACK_REAR")
                            fallbackRear = true;
                    }
                    if (fSt != null && ("StallBroken" in fSt) && fSt.StallBroken)
                        fogStallAdvance = true;
                }
            } catch (eHG) {}
        }
        local defensiveLineLock = (holdingHighGround || fallbackRear);
        // Gen 60/87: Disposable summons screen 1-2 hexes ahead during standard advance,
        // but under HoldingHighGroundDef / FALLBACK_REAR enforce maxLead = 0 and regroup onto the same ridge!
        local maxLead = 0;
        if (smart && !defensiveLineLock) {
            if (isDisposable) maxLead = fogStallAdvance ? 1 : (enemyRanged >= 3 ? 2 : 1);
            else maxLead = 0;
        }
        local maxAnchorDist = (smart && fogStallAdvance && !defensiveLineLock) ? (isDisposable ? 3 : 2) : 3;
        local lead = ::PaleSovereign.formationLead(origin, threats);
        local levelSatisfied = (!holdingHighGround || ridgeLevel <= 0 || origin.Level >= ridgeLevel);
        local nearestCap = (defensiveLineLock || fogStallAdvance) ? 1 : 2;
        local fogCatchupDone = (!fogStallAdvance || defensiveLineLock || threats.len() == 0 || lead >= -1);
        if (lead <= maxLead && nearest <= nearestCap && origin.getDistanceTo(group.Anchor) <= maxAnchorDist
            && levelSatisfied && fogCatchupDone
            && (!smart || !isDisposable || defensiveLineLock || fogStallAdvance || lead >= 1))
            return null;

        local seen = {}, candidates = [];
        foreach (at in group.Tiles) foreach (t in ::PaleSovereign.area(at)) {
            if (t.ID in seen || !t.IsEmpty) continue;
            seen[t.ID] <- true;
            local tLead = ::PaleSovereign.formationLead(t, threats);
            if (tLead > maxLead || !::PaleSovereign.isSafeChampionStep(this, actor, t, origin, 0)) continue;
            if (holdingHighGround && origin.Level >= ridgeLevel && t.Level < origin.Level) continue;
            local screenPref = (smart && isDisposable && !defensiveLineLock && maxLead > 0 && tLead >= 1) ? (-2.4 * tLead) : 0.0;
            local fogCatchPref = (smart && fogStallAdvance && !defensiveLineLock && threats.len() > 0) ? (-1.5 * tLead) : 0.0;
            local elevPref = 0.0;
            if (holdingHighGround && ridgeLevel > 0) {
                if (t.Level >= ridgeLevel) elevPref = -3.5 * t.Level;
                else if (t.Level < origin.Level) elevPref = 14.0;
                else elevPref = 3.5 * (ridgeLevel - t.Level);
            }
            local ancD = t.getDistanceTo(group.Anchor);
            local fogPen = (fogStallAdvance && !defensiveLineLock && ancD > maxAnchorDist) ? (4.5 * (ancD - maxAnchorDist)) : 0.0;
            candidates.push({ Tile = t, Cost = origin.getDistanceTo(t) + 0.75 * ancD + screenPref + fogCatchPref + elevPref + fogPen });
        }
        candidates.sort(@(a, b) a.Cost != b.Cost ? a.Cost <=> b.Cost : a.Tile.ID <=> b.Tile.ID);
        foreach (candidate in candidates) {
            local first = this.firstStep(actor, settings, candidate.Tile, 0);
            if (first != null && ::PaleSovereign.formationLead(first, threats) <= ::Math.max(lead, maxLead)
                && (!holdingHighGround || origin.Level < ridgeLevel || first.Level >= origin.Level)
                && ::PaleSovereign.isSafeChampionStep(this, actor, first, origin, 0)) return first;
        }
        return null;
    }

    function reinforce(actor, threats, settings)
    {
        local origin = actor.getTile(), range = ::Math.max(1, actor.getIdealRange());
        local smart = ::Autopilot.conf("bgpSmartFrontline");
        local isChamp = ::PaleSovereign.isChampionAI(actor);
        local chief = ::PaleSovereign.chief();
        local isEternalChamp = isChamp && chief != null && !::MSU.isNull(chief) && !chief.getSkills().hasSkill("actives.bgp_corpse_explosion");
        // Gen 63 (#10): Keep Scourge's mortal 9-AP coffin pet at `maxZones = 1` during reinforce while Eternal Champion Lich unlocks `2`.
        local maxZones = smart ? (isChamp ? (isEternalChamp && this.m.LastStage=="foot" && actor.getHitpointsPct()>0.55 ? 2 : 1) : 3) : 1;
        // An outlying brother can make contact beyond this unit's personal sight.
        if (threats.len() == 0 && "ContactTile" in ::PaleSovereign.Battle)
            threats.push({ Tile = ::PaleSovereign.Battle.ContactTile, Front = 0 });
        foreach (enemy in threats) {
            if (origin.getDistanceTo(enemy.Tile) <= range && ::Math.abs(origin.Level - enemy.Tile.Level) <= 1) {
                this.m.Joined = true;
                return null;
            }
            local hvtDiscount = 0;
            if (smart && enemy.Tile.IsOccupiedByActor) {
                local foe = enemy.Tile.getEntity();
                local fs = foe.getSkills();
                if (foe.isArmedWithRangedWeapon() || fs.hasSkill("actives.raise_undead")
                    || fs.hasSkill("actives.miasma") || fs.hasSkill("actives.horror")
                    || fs.hasSkill("actives.root") || fs.hasSkill("actives.rally_the_troops"))
                    hvtDiscount = 3;
                else if (enemy.Front <= 2 && (fs.hasSkill("racial.champion") || ::BGP.Autopilot.Frontline.foeOffenseThreat(foe) >= 1.30))
                    hvtDiscount = 2;
            }
            enemy.Cost <- origin.getDistanceTo(enemy.Tile) + (enemy.Front <= 2 ? 0 : 3) - hvtDiscount;
        }
        threats.sort(@(a, b) a.Cost <=> b.Cost);
        foreach (enemy in threats) {
            local first = this.firstStep(actor, settings, enemy.Tile, range);
            if (first != null && ::PaleSovereign.isSafeChampionStep(this, actor, first, origin, maxZones)) return first;
        }
        return null;
    }

    function onEvaluate(actor)
    {
        this.m.NextTile = null;
        this.m.Moving = false;
        local S = ::PaleSovereign;
        if (!S.isFormationUndead(actor)) return 0;
        local stage=S.GuardAI.stage(actor);
        if (stage!=this.m.LastStage)
        {
            this.m.LastStage=stage;
            this.m.Joined=false;
            this.m.BlockedRound=-1;
            this.m.VisitedTiles={};
            this.m.VisitedRound=-1;
        }
        // Retain the formation fallback for a rider without any mounted plan.
        if (stage=="rider")
        {
            local cav=this.getAgent().getBehavior(::Const.AI.Behavior.ID.PaleMountedCharge);
            if (cav!=null && cav.getScore()>0 && (S.Battle.CompanyContact ||
                S.Mounts.AI.mayOverrideFormation(actor,{Priority=cav.m.Priority,Mode=cav.m.Mode,Landing=cav.m.LandingTile}))) return 0;
        }
        if (!S.Battle.CompanyContact) this.m.Joined = false;
        if (this.m.Joined || this.m.BlockedRound == ::Time.getRound() || actor.getCurrentProperties().IsRooted
            || actor.getMoraleState() == ::Const.MoraleState.Fleeing || ::Tactical.State.isAutoRetreat()
            || actor.getActionPoints() < ::Const.Movement.AutoEndTurnBelowAP) return 0;
        local brothers = S.fieldBrothers();
        if (brothers.len() == 0) { S.Battle.CompanyContact = true; return 0; }
        // Once battle contact is made, immediately release disposable formation summons (e.g. summoned skeletons)
        // to native ai_engage_melee so they never stall behind isSafeChampionStep (bad terrain / maxZones=1).
        if (S.Battle.CompanyContact && !S.isChampionAI(actor)) {
            this.m.Joined = true;
            return 0;
        }
        if (actor.getTile().hasZoneOfControlOtherThan(actor.getAlliedFactions())) {
            if (S.Battle.CompanyContact) this.m.Joined = true;
            return 0;
        }
        local group = S.formationGroup(brothers), threats = S.formationThreats(this.getAgent(), group);
        // Gen 61 (`g61_lich_unblock`): Once CompanyContact is active and visible enemies are within 6 hexes of Lich King:
        // - If already in weapon strike range (`<= idealRange`), mark Joined and yield completely to attack behaviors;
        // - If at 2..6 hexes, score PaleFormation at a low fallback (`0.35x` Score.Attack) instead of permanently setting `Joined = true`,
        //   so `ai_engage_melee` (1.0x+) still sprints multiple hexes to attack in the same turn when open, while Lich King NEVER freezes
        //   in `Idle` behind our own packed frontline on Rounds 2-3 when `ai_engage_melee` returns 0!
        local champCloseFallback = false;
        if (S.Battle.CompanyContact && ::Autopilot.conf("bgpSmartFrontline") && S.isChampionAI(actor) && threats.len() > 0) {
            local minThreatD = 99;
            foreach (th in threats) minThreatD = ::Math.min(minThreatD, actor.getTile().getDistanceTo(th.Tile));
            if (minThreatD <= ::Math.max(1, actor.getIdealRange())) {
                this.m.Joined = true;
                return 0;
            }
            if (minThreatD <= 6)
                champCloseFallback = true;
        }
        if (this.m.VisitedRound != ::Time.getRound() || this.m.VisitedTiles == null) {
            this.m.VisitedRound = ::Time.getRound();
            this.m.VisitedTiles = {};
        }
        this.m.VisitedTiles[actor.getTile().ID] <- true;
        local next = S.Battle.CompanyContact ? this.reinforce(actor, threats, this.settingsFor(actor))
            : this.regroup(actor, group, threats, this.settingsFor(actor));
        if (next != null && (next.ID in this.m.VisitedTiles))
            return 0;
        this.m.NextTile = next;
        if (this.m.NextTile == null) return 0;
        local mult = S.Battle.CompanyContact ? (champCloseFallback ? 0.35 : 1.6) : 3.0;
        return ::Const.AI.Behavior.Score.Attack * mult;
    }

    function onExecute(actor)
    {
        if (!::PaleSovereign.isFormationUndead(actor)) return true;
        local nav = ::Tactical.getNavigator();
        if (this.m.IsFirstExecuted) {
            this.m.IsFirstExecuted = false;
            this.m.BlockedRound = ::Time.getRound();
            local tile = this.m.NextTile;
            if (tile == null || !tile.IsEmpty || actor.getTile().getDistanceTo(tile) != 1) return true;
            local settings = this.settingsFor(actor);
            if (!nav.findPath(actor.getTile(), tile, settings, 0)) return true;
            local path = nav.getCostForPath(actor, settings, actor.getActionPoints(), actor.getFatigueMax() - actor.getFatigue());
            if (!path.IsComplete || path.End.ID != tile.ID || path.Tiles != 1) return true;
            this.getAgent().adjustCameraToTarget(tile);
            this.m.Moving = true;
            return false;
        }
        if (this.m.Moving) {
            if (!nav.travel(actor, actor.getActionPoints(), actor.getFatigueMax() - actor.getFatigue())) {
                this.m.Moving = false;
            }
            return false;
        }
        if (this.m.NextTile != null && actor.getTile().ID == this.m.NextTile.ID) this.m.BlockedRound = -1;
        return true;
    }
});
