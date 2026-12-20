// 冠军吞魂特质，编号和说明见 pale_sovereign/souls.nut 的 S.Souls
this.pale_pet_trait <- ::inherit("scripts/skills/skill", {
    m = { Species = 0, Intercepted = false, PendingInterception = false, FirstHitRound = -1, DavkulKills = 0, PendingBansheeMelee = false },
    function create()
    {
        this.m.Type = ::Const.SkillType.Trait;
        this.m.IsSerialized = false;
        this.m.IsStacking = false;
    }

    function configure( _species )
    {
        local soul = ::PaleSovereign.Souls[_species];
        this.m.Species = _species;
        this.m.ID = "trait.pale_soul_" + _species;
        this.m.Name = soul.Name;
        this.m.Description = soul.Desc;
        this.m.Icon = soul.Icon + ".png";
        this.m.IconDisabled = soul.Icon + "_sw.png";
    }

    function heal( _pct )
    {
        local actor = this.getContainer().getActor();
        if (!actor.isAlive() || actor.isDying())
            return;
        local amount = ::Math.max(1, ::Math.floor(actor.getHitpointsMax() * _pct));
        actor.setHitpoints(::Math.min(actor.getHitpointsMax(), actor.getHitpoints() + amount));
        actor.setDirty(true);
    }

    function onUpdate( _properties )
    {
        switch (this.m.Species)
        {
            case 1:
                _properties.IsSpecializedInShields = true;
                break;
            case 2:
                _properties.MeleeSkill += 5;
                _properties.MeleeDamageMult *= 1.1;
                break;
            case 5:
                _properties.MeleeSkill += 5;
                _properties.MeleeDefense += 5;
                _properties.Bravery += 10;
                break;
            case 6:
                _properties.Bravery += 15;
                break;
            case 8:
                if (this.getContainer().getActor().getHitpoints() * 2 < this.getContainer().getActor().getHitpointsMax())
                    _properties.MeleeDamageMult *= 1.25;
                break;
            case 9:
                _properties.Hitpoints += 30;
                _properties.IsImmuneToKnockBackAndGrab = true;
                break;
            case 11:
                _properties.Hitpoints += 15;
                _properties.DamageReceivedRangedMult *= 0.75;
                break;
            case 12:
                _properties.MeleeDefense += 7;
                _properties.RangedDefense += 7;
                break;
            case 14:
                _properties.MeleeSkill += 7;
                _properties.Initiative += 10;
                break;
            case 15:
                _properties.MeleeDefense += 5;
                _properties.DamageReceivedMeleeMult *= 0.9;
                break;
            case 16:
                _properties.Initiative += 20;
                _properties.MeleeSkill += 3;
                break;
            case 17:
                _properties.DamageReceivedTotalMult *= 0.85;
                break;
            case 18:
                _properties.DamageArmorMult *= 1.10;
                break;
            case 19:
                _properties.Bravery += 20;
                break;
            case 20:
                _properties.RangedSkill += 10;
                _properties.DamageDirectAdd += 0.10;
                break;
            case 21:
                _properties.Bravery += 20;
                if (this.m.DavkulKills > 0)
                    _properties.DamageTotalMult *= (1.0 + 0.08 * ::Math.min(4, this.m.DavkulKills));
                break;
            case 22:
                _properties.Initiative += 15;
                _properties.Bravery += 15;
                break;
            case 23:
                _properties.Bravery += 15;
                _properties.MeleeDefense += 5;
                break;
            case 24:
                _properties.Hitpoints += 20;
                _properties.Stamina += 10;
                break;
            case 25:
                _properties.HitChance[::Const.BodyPart.Head] += 15;
                _properties.DamageAgainstMult[::Const.BodyPart.Head] += 0.20;
                break;
        }
    }

    function onCombatStarted()
    {
        this.m.Intercepted = false;
        this.m.PendingInterception = false;
        this.m.FirstHitRound = -1;
        this.m.DavkulKills = 0;
        this.m.PendingBansheeMelee = false;
        if (this.m.Species == 19)
            this.syncClericSoulAura();
        else if (this.m.Species == 22)
            this.syncBansheeSoulAura();
    }

    function syncClericSoulAura()
    {
        if (this.m.Species != 19 || !("State" in ::Tactical) || ::Tactical.State == null || !("Entities" in ::Tactical) || ::Tactical.Entities == null)
            return;
        local actor = this.getContainer().getActor();
        if (actor == null || ::MSU.isNull(actor) || !actor.isAlive() || !actor.isPlacedOnMap())
            return;
        foreach (a in ::Tactical.Entities.getAllInstancesAsArray())
        {
            if (a == null || ::MSU.isNull(a) || !a.isAlive() || a.isDying() || !a.isPlacedOnMap())
                continue;
            if (!a.isAlliedWith(actor) || !::PaleSovereign.isUndeadTarget(a))
                continue;
            if (!a.getSkills().hasSkill("effects.pale_soul_cleric_aura"))
                a.getSkills().add(::new("scripts/skills/effects/pale_soul_cleric_aura_effect"));
            else
                a.setDirty(true);
        }
    }

    function syncBansheeSoulAura( _refreshOnly = false )
    {
        if (this.m.Species != 22 || !("State" in ::Tactical) || ::Tactical.State == null || !("Entities" in ::Tactical) || ::Tactical.Entities == null)
            return;
        local container = this.getContainer();
        local actor = container != null ? container.getActor() : null;
        if (actor == null || ::MSU.isNull(actor))
            return;
        if (!_refreshOnly && (!actor.isAlive() || !actor.isPlacedOnMap()))
            return;
        foreach (a in ::Tactical.Entities.getAllInstancesAsArray())
        {
            if (a == null || ::MSU.isNull(a) || !a.isAlive() || a.isDying() || !a.isPlacedOnMap())
                continue;
            if (a.isAlliedWith(actor))
                continue;
            if (!_refreshOnly && !a.getSkills().hasSkill("effects.pale_soul_banshee_aura"))
                a.getSkills().add(::new("scripts/skills/effects/pale_soul_banshee_aura_effect"));
            else if (a.getSkills().hasSkill("effects.pale_soul_banshee_aura"))
                a.setDirty(true);
        }
    }

    function onMovementFinished( _tile )
    {
        if (this.m.Species == 19)
            this.syncClericSoulAura();
        else if (this.m.Species == 22)
            this.syncBansheeSoulAura();
    }

    function onDeath( _fatalityType )
    {
        if (this.m.Species == 22)
            this.syncBansheeSoulAura(true);
    }

    function hasNegativeEffectOnTarget( _target )
    {
        if (_target == null || ::MSU.isNull(_target))
            return false;
        local sk = _target.getSkills();
        if (sk == null)
            return false;
        foreach (id in [
            "effects.pale_crusader_indicted", "effects.bgp_curse_of_ages", "effects.bgp_fly_swarm",
            "effects.pale_blind", "effects.bleeding", "effects.poison", "effects.spider_poison",
            "effects.goblin_poison", "effects.dazed", "effects.rf_dazed", "effects.staggered",
            "effects.stunned", "effects.rooted", "effects.net", "effects.web", "effects.overwhelmed"
        ])
        {
            if (sk.hasSkill(id))
                return true;
        }
        return _target.getMoraleState() < ::Const.MoraleState.Steady;
    }

    function onAnySkillUsed( _skill, _targetEntity, _properties )
    {
        if (_skill == null || !_skill.isAttack() || _targetEntity == null || ::MSU.isNull(_targetEntity))
            return;
        if (this.m.Species == 20 && this.hasNegativeEffectOnTarget(_targetEntity))
            _properties.DamageTotalMult *= 1.15;
        else if (this.m.Species == 23)
        {
            if (_targetEntity.getMoraleState() < ::Const.MoraleState.Steady
                || _targetEntity.getHitpoints() * 2 < _targetEntity.getHitpointsMax())
                _properties.DamageTotalMult *= 1.15;
        }
        else if (this.m.Species == 25)
        {
            if (_targetEntity.getHitpoints() * 2 < _targetEntity.getHitpointsMax())
            {
                _properties.DamageDirectAdd += 0.10;
                _properties.DamageTotalMult *= 1.15;
            }
        }
    }

    function onTurnStart()
    {
        if (this.m.Species == 10)
            this.heal(0.1);
        else if (this.m.Species == 19)
            this.syncClericSoulAura();
        else if (this.m.Species == 22)
            this.syncBansheeSoulAura();
        else if (this.m.Species == 23)
            this.heal(0.05);
    }

    function onTargetHit( _skill, _target, _part, _hp, _armor )
    {
        if (_skill == null || !_skill.isAttack())
            return;
        if (this.m.Species == 3 && _hp >= 1)
        {
            local actor = this.getContainer().getActor();
            actor.setHitpoints(::Math.minf(actor.getHitpointsMax(), actor.getHitpoints() + ::Math.max(1, ::Math.floor(_hp * 0.25))));
        }
        else if (this.m.Species == 6 && _target != null && !::MSU.isNull(_target) && _target.isAlive() && !_target.isDying())
        {
            local blind = _target.getSkills().getSkillByID("effects.pale_blind");
            if (blind == null)
                _target.getSkills().add(::new("scripts/skills/effects/pale_blind_effect"));
            else
                blind.m.Turns = 1;
        }
        else if ((this.m.Species == 21 || this.m.Species == 22) && _hp >= 1 && _target != null && !::MSU.isNull(_target) && _target.isAlive() && !_target.isDying())
        {
            if (_target.getMoraleState() != ::Const.MoraleState.Ignore)
                _target.checkMorale(-1, -10, ::Const.MoraleCheckType.MentalAttack);
        }
        else if (this.m.Species == 24 && !_skill.isRanged() && _target != null && !::MSU.isNull(_target) && _target.isAlive() && !_target.isDying())
        {
            local slot = _part == ::Const.BodyPart.Head ? ::Const.ItemSlot.Head : ::Const.ItemSlot.Body;
            local armorItem = _target.getItems() != null ? _target.getItems().getItemAtSlot(slot) : null;
            if (armorItem != null)
            {
                local curArmor = armorItem.getCondition();
                if (curArmor > 0)
                {
                    local shred = ::Math.min(30, ::Math.max(1, ::Math.floor(curArmor * 0.10)));
                    armorItem.setCondition(::Math.max(0, curArmor - shred));
                    _target.setDirty(true);
                }
            }
        }
    }

    function onTargetKilled( _target, _skill )
    {
        if (this.m.Species == 7)
        {
            local actor = this.getContainer().getActor();
            actor.setActionPoints(::Math.min(actor.getActionPointsMax(), actor.getActionPoints() + 3));
            actor.setDirty(true);
        }
        else if (this.m.Species == 13)
            this.heal(0.2);
        else if (this.m.Species == 21)
        {
            this.m.DavkulKills = ::Math.min(4, this.m.DavkulKills + 1);
            local actor = this.getContainer().getActor();
            if (actor != null && !::MSU.isNull(actor))
                actor.setDirty(true);
        }
    }

    function onBeforeDamageReceived( _attacker, _skill, _hit, _properties )
    {
        this.m.PendingBansheeMelee = false;
        if (this.m.Species == 18 && _attacker != null && !::MSU.isNull(_attacker) && _skill != null && _skill.isAttack()
            && ("State" in ::Tactical) && ::Tactical.State != null && ::Time.getRound() != this.m.FirstHitRound)
        {
            _properties.DamageReceivedTotalMult *= 0.85;
        }
        else if (this.m.Species == 22 && _attacker != null && !::MSU.isNull(_attacker) && _skill != null && _skill.isAttack() && !_skill.isRanged())
        {
            this.m.PendingBansheeMelee = true;
        }
        else if (this.m.Species == 24 && _attacker != null && !::MSU.isNull(_attacker) && _skill != null && _skill.isAttack()
            && ("State" in ::Tactical) && ::Tactical.State != null && ::Time.getRound() <= 2)
        {
            _properties.DamageReceivedTotalMult *= 0.85;
        }
        this.m.PendingInterception = false;
        if (this.m.Species != 4 || this.m.Intercepted || _attacker == null || ::MSU.isNull(_attacker) || _skill == null || !_skill.isAttack())
            return;
        local container = this.getContainer();
        local actor = container != null ? container.getActor() : null;
        local chief = ::PaleSovereign.chief();
        if (actor == null || ::MSU.isNull(actor) || chief == null || ::MSU.isNull(chief) || !chief.isAlive() || !chief.isPlacedOnMap()
            || actor.getTile().getDistanceTo(chief.getTile()) != 1 || _attacker.isAlliedWith(actor))
            return;
        this.m.PendingInterception = true;
        _hit.DamageRegular *= 0.5;
        _hit.DamageArmor *= 0.5;
    }

    function onDamageReceived( _attacker, _hp, _armor )
    {
        if (this.m.Species == 18 && ("State" in ::Tactical) && ::Tactical.State != null)
            this.m.FirstHitRound = ::Time.getRound();
        if (this.m.PendingBansheeMelee)
        {
            this.m.PendingBansheeMelee = false;
            if (_attacker != null && !::MSU.isNull(_attacker) && _attacker.isAlive() && !_attacker.isDying()
                && _attacker.getMoraleState() != ::Const.MoraleState.Ignore)
            {
                _attacker.checkMorale(-1, -10, ::Const.MoraleCheckType.MentalAttack);
            }
        }
        if (this.m.PendingInterception)
            this.m.Intercepted = true;
        this.m.PendingInterception = false;
    }
});
