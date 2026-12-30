// Passive promotion talents for Unrooted Ghost Tier-2 and Tier-3 branches:
// grief_echo (wailing_wraith), cold_pierce (soul_reaver), mist_ward (frost_shade), void_duality (void_walker).
this.pale_ghost_tier_effect <- ::inherit("scripts/skills/effects/pale_tier_passive", {
    m = { LastMistRefreshRound = 1, MeleeAttacker = null },

    function onCombatStarted()
    {
        this.m.LastMistRefreshRound = 1;
    }

    function getTooltip()
    {
        local ret = this.skill.getTooltip();
        if (this.m.TierTalent == "mist_ward" && ::Tactical.isActive())
        {
            local r = ::Time.getRound();
            local nextR = this.m.LastMistRefreshRound + 3;
            local rem = ::Math.max(0, nextR - r);
            ret.push({ id = 10, type = "text", icon = "ui/icons/special.png", text = rem == 0 ? "本回合刷新物理护盾。" : "距下次刷新物理护盾还有 " + rem + " 回合。" });
        }
        return ret;
    }

    // Called by Horrific Wail / Banshee Wail whenever a target fails a morale check triggered by this ghost's skill.
    function onGhostMoraleCheckFailed( _target )
    {
        if (this.m.TierTalent != "grief_echo" || this.getContainer() == null)
            return;
        local actor = this.getContainer().getActor();
        if (actor == null || ::MSU.isNull(actor) || _target == null || ::MSU.isNull(_target) || !_target.isAlive() || _target.isDying())
            return;
        { if (::Elemental.enabled()) ::Elemental.deal(_target,actor,this,7,12,"echo",0,false); else ::PaleSovereign.directDamage(actor, this, _target, 12); }
    }

    // Spread Reforged Grieving Malaise to shaken/below enemies within 3 tiles.
    function spreadGriefMalaise( _actor )
    {
        if (_actor == null || ::MSU.isNull(_actor) || !_actor.isPlacedOnMap())
            return;
        local myTile = _actor.getTile();
        foreach (faction in ::Tactical.Entities.getAllInstances())
        {
            foreach (e in faction)
            {
                if (e == null || !e.isAlive() || e.isDying() || !e.isPlacedOnMap() || e.isAlliedWith(_actor))
                    continue;
                if (myTile.getDistanceTo(e.getTile()) > 3)
                    continue;
                local m = e.getMoraleState();
                if (m != ::Const.MoraleState.Ignore && m < ::Const.MoraleState.Steady)
                {
                    if (!e.getSkills().hasSkill("effects.rf_grieving_malaise"))
                    {
                        try { e.getSkills().add(::new("scripts/skills/effects/rf_grieving_malaise_effect")); } catch (err) {}
                    }
                }
            }
        }
    }

    function onAnySkillUsed( _skill, _targetEntity, _properties )
    {
        if (this.m.TierTalent == "cold_pierce" && _skill != null && _skill.isAttack() && !_skill.isRanged())
            _properties.DamageDirectAdd += 0.10;
    }

    function onTargetHit( _skill, _targetEntity, _bodyPart, _damageInflictedHitpoints, _damageInflictedArmor )
    {
        if (this.m.TierTalent != "cold_pierce" || _skill == null || !_skill.isAttack() || _skill.isRanged())
            return;
        if (_targetEntity == null || ::MSU.isNull(_targetEntity) || !_targetEntity.isAlive() || _targetEntity.isDying())
            return;
        local actor = this.getContainer().getActor();
        if (actor == null || ::MSU.isNull(actor) || _targetEntity.isAlliedWith(actor))
            return;
        local unacted = !_targetEntity.isTurnStarted() && !_targetEntity.isTurnDone();
        local m = _targetEntity.getMoraleState();
        local shaken = m != ::Const.MoraleState.Ignore && m < ::Const.MoraleState.Steady;
        if (unacted || shaken)
            { if (::Elemental.enabled()) ::Elemental.deal(_targetEntity,actor,this,3,6,"direct",0,true); else ::PaleSovereign.directDamage(actor, this, _targetEntity, 6); }
    }

    function onTargetKilled( _targetEntity, _skill )
    {
        if (this.m.TierTalent != "grief_echo" || this.getContainer() == null)
            return;
        local actor = this.getContainer().getActor();
        if (actor == null || ::MSU.isNull(actor) || _targetEntity == null || ::MSU.isNull(_targetEntity) || !::BGP.wasEnemyKill(actor, _targetEntity))
            return;
        this.spreadGriefMalaise(actor);
    }

    function onTurnStart()
    {
        if (this.m.TierTalent != "mist_ward" || this.getContainer() == null || !::Tactical.isActive())
            return;
        local r = ::Time.getRound();
        if (r - this.m.LastMistRefreshRound >= 3)
        {
            this.m.LastMistRefreshRound = r;
            local ward = this.getContainer().getSkillByID("effects.pale_ghost_ward");
            if (ward != null)
                ward.refreshWard(true);
        }
    }

    function applyVoidChill( _attacker )
    {
        if (_attacker == null || ::MSU.isNull(_attacker) || !_attacker.isAlive() || _attacker.isDying() || !_attacker.isPlacedOnMap())
            return;
        local actor = this.getContainer() != null ? this.getContainer().getActor() : null;
        if (actor == null || ::MSU.isNull(actor) || !actor.isPlacedOnMap() || _attacker.isAlliedWith(actor))
            return;
        if (actor.getTile().getDistanceTo(_attacker.getTile()) > 1)
            return;
        try
        {
            local existing = _attacker.getSkills().getSkillByID("effects.rf_grave_chill");
            if (existing != null)
                existing.m.TurnsLeft = 2;
            else
                _attacker.getSkills().add(::new("scripts/skills/effects/rf_grave_chill_effect"));
        }
        catch (e) {}
    }

    function onMissed( _attacker, _skill )
    {
        if (_attacker == null || ::MSU.isNull(_attacker) || _skill == null || _skill.isRanged())
            return;
        local actor = this.getContainer() != null ? this.getContainer().getActor() : null;
        if (actor == null || ::MSU.isNull(actor) || _attacker.isAlliedWith(actor))
            return;
        if (this.m.TierTalent == "mist_ward" && actor.isPlacedOnMap() && _attacker.isPlacedOnMap()
            && actor.getTile().getDistanceTo(_attacker.getTile()) <= 2)
        {
            try
            {
                _attacker.setFatigue(::Math.min(_attacker.getFatigueMax(), _attacker.getFatigue() + 8));
                _attacker.setDirty(true);
            }
            catch (e) {}
        }
    }

    function onBeforeDamageReceived( _attacker, _skill, _hitInfo, _properties )
    {
        this.m.MeleeAttacker = _attacker != null && _skill != null && _skill.isAttack() && !_skill.isRanged() ? _attacker.getID() : null;
    }

    function onDamageReceived( _attacker, _damageHitpoints, _damageArmor )
    {
        local source = this.m.MeleeAttacker;
        this.m.MeleeAttacker = null;
        if (this.m.TierTalent == "void_duality" && _attacker != null && source == _attacker.getID())
            this.applyVoidChill(_attacker);
    }
});
