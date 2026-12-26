// Solo Wyvern Skill: (4 AP, 1T CD; Young: 16 Fat, range 1-3 air / 1-2 ground, 24-36 dmg, 30% direct, 90% armor;
// Adult: 18 Fat, range 1-4 air / 1-3 ground, 34-50 dmg, 35% direct, 100% armor; applies pale_wyvern_poison_effect)
this.pale_wyvern_spit <- ::inherit("scripts/skills/skill", {
    m = {
        CooldownLeft = 0,
        IsAdult = false
    },

    function create()
    {
        this.m.ID = "actives.pale_wyvern_spit";
        this.m.Name = "喷吐毒液";
        this.m.Description = "双足飞龙仰颈喷出腐蚀性剧毒粘液，升空时射程更远，命中后令猎物陷入【双足飞龙剧毒】。";
        this.m.Icon = "skills/pale_wyvern_spit.png";
        this.m.IconDisabled = "skills/pale_wyvern_spit_sw.png";
        this.m.Overlay = "pale_wyvern_spit";
        this.m.SoundOnUse = [
            "sounds/enemies/dlc2/giant_spider_poison_01.wav",
            "sounds/enemies/dlc2/giant_spider_poison_02.wav"
        ];
        this.m.SoundOnHit = [
            "sounds/combat/acid_flask_impact_01.wav",
            "sounds/combat/acid_flask_impact_02.wav"
        ];
        this.m.Type = ::Const.SkillType.Active;
        this.m.Order = ::Const.SkillOrder.OffensiveTargeted + 8;
        this.m.IsSerialized = false;
        this.m.IsActive = true;
        this.m.IsTargeted = true;
        this.m.IsStacking = false;
        this.m.IsAttack = true;
        this.m.IsRanged = true;
        this.m.IsWeaponSkill = false;
        this.m.IsIgnoredAsAOO = true;
        this.m.IsShowingProjectile = false;
        this.m.IsUsingHitchance = true;
        this.m.IsDoingForwardMove = false;
        this.m.InjuriesOnBody = ::Const.Injury.PiercingBody;
        this.m.InjuriesOnHead = ::Const.Injury.PiercingHead;
        if (this.m.DamageType == null)
            this.m.DamageType = ::MSU.Class.DamageType();
        this.m.DamageType.clear();
        this.m.DamageType.add(::Const.Damage.DamageType.Piercing);
        this.m.DirectDamageMult = 0.30;
        this.m.ActionPointCost = 4;
        this.m.FatigueCost = 16;
        this.m.MinRange = 1;
        this.m.MaxRange = 3;
        this.m.MaxLevelDifference = 4;

        if ("PaleSovereign" in ::getroottable() && "Flight" in ::PaleSovereign)
        {
            if ("registerSkillLayerRule" in ::PaleSovereign.Flight)
                ::PaleSovereign.Flight.registerSkillLayerRule(this.m.ID, "ranged_single");
            if ("NoHighAngleShotBonusSkills" in ::PaleSovereign.Flight)
                ::PaleSovereign.Flight.NoHighAngleShotBonusSkills[this.m.ID] <- true;
        }
    }

    function addResources()
    {
        this.skill.addResources();
        if ("PaleSovereign" in ::getroottable() && "addFlightSkillFXResources" in ::PaleSovereign)
            ::PaleSovereign.addFlightSkillFXResources();
    }

    function setAdult( _v )
    {
        this.m.IsAdult = _v;
        this.m.FatigueCost = _v ? 18 : 16;
        this.m.DirectDamageMult = _v ? 0.35 : 0.30;
    }

    function onAfterUpdate( _properties )
    {
        local actor = this.getContainer() != null ? this.getContainer().getActor() : null;
        local airborne = actor != null && "PaleSovereign" in ::getroottable() && "Flight" in ::PaleSovereign && ::PaleSovereign.Flight.isAirborne(actor);
        if (this.m.IsAdult)
            this.m.MaxRange = airborne ? 4 : 3;
        else
            this.m.MaxRange = airborne ? 3 : 2;
    }

    function onCombatStarted()
    {
        this.m.CooldownLeft = 0;
    }

    function onTurnStart()
    {
        if (this.m.CooldownLeft > 0)
            this.m.CooldownLeft -= 1;
    }

    function isUsable()
    {
        if (this.m.CooldownLeft > 0)
            return false;
        return this.skill.isUsable();
    }

    function getTooltip()
    {
        local ret = this.getRangedTooltip(this.getDefaultTooltip());
        ret.push({
            id = 8,
            type = "text",
            icon = "ui/icons/special.png",
            text = "命中施加 3 回合【双足飞龙剧毒】（每回合 10 点毒伤，主动值 −10）"
        });
        if (this.m.CooldownLeft > 0)
            ret.push({ id = 9, type = "text", icon = "ui/tooltips/warning.png", text = ::MSU.Text.colorNegative("还需冷却 " + this.m.CooldownLeft + " 回合") });
        return ret;
    }

    function onAnySkillUsed( _skill, _targetEntity, _properties )
    {
        if (_skill != this)
            return;
        if (this.m.IsAdult)
        {
            _properties.DamageRegularMin += 34;
            _properties.DamageRegularMax += 50;
            _properties.DamageArmorMult *= 1.00;
        }
        else
        {
            _properties.DamageRegularMin += 24;
            _properties.DamageRegularMax += 36;
            _properties.DamageArmorMult *= 0.90;
        }
        _properties.RangedSkill += 10;
    }

    function onTargetHit( _skill, _targetEntity, _bodyPart, _damageInflictedHitpoints, _damageInflictedArmor )
    {
        if (_skill != this || _targetEntity == null || ::MSU.isNull(_targetEntity) || !_targetEntity.isAlive() || _targetEntity.isDying())
            return;
        if (!_targetEntity.getCurrentProperties().IsImmuneToPoison)
        {
            _targetEntity.getSkills().add(::new("scripts/skills/effects/pale_wyvern_poison_effect"));
        }
    }

    function onUse( _user, _targetTile )
    {
        if (!_targetTile.IsOccupiedByActor)
            return false;
        local target = _targetTile.getEntity();
        this.m.CooldownLeft = 1;

        if (!_user.isHiddenToPlayer() || _targetTile.IsVisibleForPlayer)
        {
            local brush = ::doesBrushExist("pale_proj_wyvern_venom") ? "pale_proj_wyvern_venom" : ::Const.ProjectileSprite[::Const.ProjectileType.Rock][0];
            try { ::Tactical.spawnProjectileEffect(brush, _user.getTile(), _targetTile, 1.0, 1.25, true, false); } catch (_e) {}
        }
        if ("PaleSovereign" in ::getroottable() && "playFlightSkillFX" in ::PaleSovereign)
            ::PaleSovereign.playFlightSkillFX("wyvern_spit", _user.isPlacedOnMap() ? _user.getTile() : null, _targetTile);

        return this.attackEntity(_user, target);
    }
});
