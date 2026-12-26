// Giant Eagle / Frost Eagle Grounded Secondary Melee Skill: (4 AP, ground-only; 32-46 / 34-48 dmg, 25% direct, 90% armor + 1 stack bleeding_effect)
this.pale_eagle_scratch <- ::inherit("scripts/skills/skill", {
    m = {
        IsFrost = false
    },

    function create()
    {
        this.m.ID = "actives.pale_eagle_scratch";
        this.m.Name = "抓挠";
        this.m.Description = "巨鹰在近身搏斗中蹬出钩爪连续撕扯，划开甲缝令猎物血流不止。";
        this.m.Icon = "skills/pale_eagle_scratch.png";
        this.m.IconDisabled = "skills/pale_eagle_scratch_sw.png";
        this.m.Overlay = "pale_eagle_scratch";
        this.m.SoundOnUse = [
            "sounds/enemies/werewolf_claw_01.wav",
            "sounds/enemies/werewolf_claw_02.wav"
        ];
        this.m.SoundOnHit = [
            "sounds/enemies/werewolf_claw_hit_01.wav",
            "sounds/enemies/werewolf_claw_hit_02.wav"
        ];
        this.m.Type = ::Const.SkillType.Active;
        this.m.Order = ::Const.SkillOrder.OffensiveTargeted + 2;
        this.m.IsSerialized = false;
        this.m.IsActive = true;
        this.m.IsTargeted = true;
        this.m.IsStacking = false;
        this.m.IsAttack = true;
        this.m.IsWeaponSkill = false;
        this.m.InjuriesOnBody = ::Const.Injury.CuttingBody;
        this.m.InjuriesOnHead = ::Const.Injury.CuttingHead;
        if (this.m.DamageType == null)
            this.m.DamageType = ::MSU.Class.DamageType();
        this.m.DamageType.clear();
        this.m.DamageType.add(::Const.Damage.DamageType.Cutting);
        this.m.DirectDamageMult = 0.25;
        this.m.ActionPointCost = 4;
        this.m.FatigueCost = 10;
        this.m.MinRange = 1;
        this.m.MaxRange = 1;

        if ("PaleSovereign" in ::getroottable() && "Flight" in ::PaleSovereign && "registerSkillLayerRule" in ::PaleSovereign.Flight)
        {
            ::PaleSovereign.Flight.registerSkillLayerRule(this.m.ID, "ground_only");
        }
    }

    function setFrost( _v )
    {
        this.m.IsFrost = _v;
    }

    function isUsable()
    {
        local actor = this.getContainer().getActor();
        if (actor != null && "PaleSovereign" in ::getroottable() && "Flight" in ::PaleSovereign && ::PaleSovereign.Flight.isAirborne(actor))
            return false;
        return this.skill.isUsable();
    }

    function getTooltip()
    {
        local ret = this.getDefaultTooltip();
        ret.push({
            id = 7,
            type = "text",
            icon = "ui/icons/special.png",
            text = "造成足够生命值伤害时施加【流血】效果"
        });
        return ret;
    }

    function onAnySkillUsed( _skill, _targetEntity, _properties )
    {
        if (_skill != this)
            return;
        if (this.m.IsFrost)
        {
            _properties.DamageRegularMin = _properties.DamageRegularMin - 38 + 34;
            _properties.DamageRegularMax = _properties.DamageRegularMax - 54 + 48;
            _properties.DamageArmorMult = (_properties.DamageArmorMult / 0.95) * 0.90;
        }
        else
        {
            _properties.DamageRegularMin = _properties.DamageRegularMin - 36 + 32;
            _properties.DamageRegularMax = _properties.DamageRegularMax - 52 + 46;
            _properties.DamageArmorMult = (_properties.DamageArmorMult / 0.85) * 0.90;
        }
    }

    function onTargetHit( _skill, _targetEntity, _bodyPart, _damageInflictedHitpoints, _damageInflictedArmor )
    {
        if (_skill != this || _targetEntity == null || ::MSU.isNull(_targetEntity) || !_targetEntity.isAlive() || _targetEntity.isDying())
            return;
        if (!_targetEntity.getCurrentProperties().IsImmuneToBleeding && _damageInflictedHitpoints >= ::Const.Combat.MinDamageToApplyBleeding)
        {
            _targetEntity.getSkills().add(::new("scripts/skills/effects/bleeding_effect"));
        }
    }

    function onUse( _user, _targetTile )
    {
        this.spawnAttackEffect(_targetTile, "AttackEffectClaws" in ::Const.Tactical ? ::Const.Tactical.AttackEffectClaws : ::Const.Tactical.AttackEffectSlash);
        return this.attackEntity(_user, _targetTile.getEntity());
    }
});
