// Dedicated Phase-1 Tactical Wait behavior for Pale Sovereign undead (`PlayerAnimals`):
// 1. Eternal Champion Lich King (high Initiative ~150-170 > Mentor ~120) Waits in Phase 1 when Mentor has not acted yet
//    and can apply Possession (+3 AP) and/or Necro Infusion (+2 immediate AP) this round, waking up in Phase 2 with up to 14 AP!
// 2. Pre-contact Formation Summons (`!CompanyContact`, `myZone == 0`) Wait at score 60 (below PaleFormation 300 / Attack / Shieldwall,
//    strictly above ai_idle 1) once in screen position so they counter-engage in Phase 2 instead of wasting their turn on Idle!
// Strictly respects `perk.rf_exploit_opening` (never Waiting when an active Exploit Opening counter-window is open).
this.pale_undead_wait <- ::inherit("scripts/ai/tactical/behavior", {
    m = {},

    function create()
    {
        this.m.ID = ::Const.AI.Behavior.ID.PaleUndeadWait;
        this.m.Order = ::Const.AI.Behavior.Order.PaleUndeadWait;
        this.behavior.create();
    }

    function onEvaluate( _entity )
    {
        if (!::Autopilot.conf("bgpSmartFrontline"))
            return ::Const.AI.Behavior.Score.Zero;
        local S = ::PaleSovereign;
        if (!S.isFormationUndead(_entity))
            return ::Const.AI.Behavior.Score.Zero;
        if (_entity.isWaitActionSpent() || !::Tactical.TurnSequenceBar.canEntityWait(_entity)
            || ::BGP.Autopilot.Frontline.losesWaitWindow(_entity))
            return ::Const.AI.Behavior.Score.Zero;
        if (_entity.getActionPoints() < 4 || _entity.getCurrentProperties().IsStunned
            || _entity.getMoraleState() == ::Const.MoraleState.Fleeing
            || ::Tactical.State.isAutoRetreat() || ::Tactical.Entities.isEnemyRetreating())
            return ::Const.AI.Behavior.Score.Zero;

        // Never spend Wait when `perk.rf_exploit_opening` has a live counter-opening (`!isHidden()` means `Opponents.len() > 0`),
        // because Reforged clears `m.Opponents` on `onWaitTurn`!
        local expSk = _entity.getSkills().getSkillByID("perk.rf_exploit_opening");
        if (expSk != null && !expSk.isHidden())
            return ::Const.AI.Behavior.Score.Zero;

        // Only the actual mentor can deliver the support. A previously
        // deferred mentor already in the FIFO will still act before us.
        local chief = S.chief();
        if (chief == null || ::MSU.isNull(chief)) return ::Const.AI.Behavior.Score.Zero;
        local mentorPending = false;
        try {
            foreach (e in ::Tactical.TurnSequenceBar.m.CurrentEntities)
            {
                if (e != null && !::MSU.isNull(e) && e.getID() == chief.getID() && e.getID() != _entity.getID()
                    && e.isAlive() && !e.isDying() && !e.isTurnDone())
                {
                    mentorPending = true;
                    break;
                }
            }
        } catch (err) {}
        if (!mentorPending)
            return ::Const.AI.Behavior.Score.Zero;

        local myTile = _entity.getTile();
        local myZone = myTile.getZoneOfControlCountOtherThan(_entity.getAlliedFactions());
        local isChamp = S.isChampionAI(_entity);
        local chiefAlive = chief != null && !::MSU.isNull(chief) && chief.isAlive() && !chief.isDying() && chief.isPlacedOnMap();
        local isEternalChamp = isChamp && chiefAlive && !chief.getSkills().hasSkill("actives.bgp_corpse_explosion");

        // Case A: Eternal Champion Lich King yields Phase 1 at full AP ONLY when out of melee reach (`myZone == 0 && minEnemyDist >= 4`)
        // so Lich loses ZERO Phase-1 attacks/peels against fast chargers while receiving Mentor's Possess + Infusion -> 14 AP same round!
        if (isEternalChamp && myZone == 0 && _entity.getActionPoints() >= _entity.getActionPointsMax())
        {
            local minEnemyDist = 99;
            local stage=S.GuardAI.stage(_entity);
            local urgent=false;
            foreach (opponent in this.getAgent().getKnownOpponents())
            {
                if (!::MSU.isNull(opponent.Actor))
                {
                    local foe = opponent.Actor.get();
                    if (foe.isAlive() && !foe.isDying() && foe.isPlacedOnMap() && foe.getMoraleState() != ::Const.MoraleState.Fleeing)
                    {
                        if (foe.isHiddenToPlayer() || !foe.getTile().IsVisibleForPlayer) continue;
                        local fd = myTile.getDistanceTo(foe.getTile());
                        // Foot kings prefer to receive the enemy on their own line
                        // and keep a full counterattack after the mentor's support.
                        if ((stage=="rider" || stage=="guard") && !foe.isTurnDone() && fd<=9 &&
                            ((S.Mounts.isMounted(foe) || S.Flight.isAirborne(foe)) && S.Mounts.AI.canRiderChargeTile(foe,myTile,false)
                            || stage=="rider" && S.Mounts.AI.canRiderChargeTile(_entity,foe.getTile(),false)
                            && S.Mounts.AI.isHighValueBackliner(foe))) urgent=true;
                        if (fd < minEnemyDist) minEnemyDist = fd;
                    }
                }
            }
            if (!urgent && minEnemyDist >= 4 && !chief.isTurnDone() && chief.getActionPoints() >= 3
                && !chief.getCurrentProperties().IsStunned
                && chief.getMoraleState() != ::Const.MoraleState.Fleeing)
            {
                local chiefTile = chief.getTile();
                local chiefInZoC = chiefTile.getZoneOfControlCountOtherThan(chief.getAlliedFactions()) > 0;
                if (!chiefInZoC)
                {
                    local cSkills = chief.getSkills();
                    local pSk = cSkills.getSkillByID("actives.possess_undead");
                    local needPossess = !_entity.getSkills().hasSkill("effects.possessed_undead")
                        && !cSkills.hasSkill("effects.possessing_undead")
                        && pSk != null && !pSk.isHidden() && pSk.isUsable() && pSk.isAffordable()
                        && (stage=="" ? myTile.getDistanceTo(chiefTile)<=pSk.getMaxRange()+1 : pSk.isUsableOn(myTile));

                    local iSk = cSkills.getSkillByID("actives.bgp_necro_infusion");
                    local rnd = ::Time.getRound();
                    local infUsed = false;
                    if (iSk != null && ("BGPAutoInfuseRound" in iSk.m) && iSk.m.BGPAutoInfuseRound == rnd
                        && iSk.m.BGPAutoInfuseTargets != null && (_entity.getID() in iSk.m.BGPAutoInfuseTargets))
                        infUsed = true;
                    local needInfuse = !_entity.getSkills().hasSkill("effects.bgp_necro_infusion")
                        && !infUsed && iSk != null && !iSk.isHidden() && iSk.isUsable() && iSk.isAffordable()
                        && (stage=="" ? myTile.getDistanceTo(chiefTile)<=iSk.getMaxRange()+1 : iSk.isUsableOn(myTile))
                        && (rnd <= 3 || _entity.getHitpointsPct() <= 0.60);

                    if (needPossess || needInfuse)
                        return 1600.0;
                }
            }
        }

        return ::Const.AI.Behavior.Score.Zero;
    }

    function onExecute( _entity )
    {
        ::Tactical.TurnSequenceBar.entityWaitTurn(_entity);
        return true;
    }
});
