// Solo Vampiric Bat Primary Melee Skill: (4 AP, same-layer air & ground; 28-40 dmg, 25% direct, 75% armor, heals 40% of HP damage dealt)
this.pale_bat_bite <- ::inherit("scripts/skills/skill", {
    m = {},

    function create()
    {
        this.m.ID = "actives.pale_bat_bite";
        this.m.Name = "吸血咬";
        this.m.Description = "吸血巨蝠以惨白獠牙刺穿猎物血管痛饮鲜血，回复所造成生命值伤害的 40%。";
        this.m.Icon = "skills/pale_bat_bite.png";
        this.m.IconDisabled = "skills/pale_bat_bite_sw.png";
        this.m.Overlay = "pale_bat_bite";
        this.m.SoundOnUse = [
            "sounds/enemies/vampire_hurt_01.wav",
            "sounds/enemies/vampire_hurt_02.wav"
        ];
        this.m.SoundOnHit = [
            "sounds/combat/puncture_hit_01.wav",
            "sounds/combat/puncture_hit_02.wav"
        ];
        this.m.Type = ::Const.SkillType.Active;
        this.m.Order = ::Const.SkillOrder.OffensiveTargeted;
        this.m.IsSerialized = false;
        this.m.IsActive = true;
        this.m.IsTargeted = true;
        this.m.IsStacking = false;
        this.m.IsAttack = true;
        this.m.IsWeaponSkill = false;
        this.m.InjuriesOnBody = ::Const.Injury.PiercingBody;
        this.m.InjuriesOnHead = ::Const.Injury.PiercingHead;
        if (this.m.DamageType == null)
            this.m.DamageType = ::MSU.Class.DamageType();
        this.m.DamageType.clear();
        this.m.DamageType.add(::Const.Damage.DamageType.Piercing);
        this.m.DirectDamageMult = 0.25;
        this.m.ActionPointCost = 4;
        this.m.FatigueCost = 8;
        this.m.MinRange = 1;
        this.m.MaxRange = 1;

        if ("PaleSovereign" in ::getroottable() && "Flight" in ::PaleSovereign && "registerSkillLayerRule" in ::PaleSovereign.Flight)
        {
            ::PaleSovereign.Flight.registerSkillLayerRule(this.m.ID, "same_layer");
        }
    }

    function getTooltip()
    {
        local ret = this.getDefaultTooltip();
        ret.push({
            id = 7,
            type = "text",
            icon = "ui/icons/health.png",
            text = "回复所造成生命值伤害的 " + ::MSU.Text.colorPositive("40%")
        });
        return ret;
    }

    function onUpdate( _properties )
    {
        _properties.DamageRegularMin += 28;
        _properties.DamageRegularMax += 40;
        _properties.DamageArmorMult *= 0.75;
    }

    function onTargetHit( _skill, _targetEntity, _bodyPart, _damageInflictedHitpoints, _damageInflictedArmor )
    {
        if (_damageInflictedHitpoints <= 0)
            return;
        if (_skill != this && (_skill == null || _skill.getID() != "actives.pale_beast_charge"))
            return;
        if (_targetEntity != null && !::MSU.isNull(_targetEntity) && _targetEntity.getCurrentProperties().IsImmuneToBleeding)
            return;

        local actor = this.getContainer() != null ? this.getContainer().getActor() : null;
        if (actor == null || ::MSU.isNull(actor) || !actor.isAlive() || actor.isDying())
            return;

        local amount=_damageInflictedHitpoints;
        if (::Elemental.enabled() && ::Elemental.valid(_targetEntity))
        {
            local rec=::Elemental.forTarget(::Elemental.getAction(_skill),_targetEntity);
            if ("PhysicalApplied" in rec) amount=rec.PhysicalApplied;
        }
        if (amount<=0) return;
        local heal=::Math.max(1,::Math.floor(amount*0.40));
        local oldHP = actor.getHitpoints();
        if (oldHP < actor.getHitpointsMax())
        {
            actor.setHitpoints(::Math.min(actor.getHitpointsMax(), oldHP + heal));
            actor.onUpdateInjuryLayer();
            if (!actor.isHiddenToPlayer())
            {
                this.spawnIcon("status_effect_57", actor.getTile());
            }
        }
    }

    function onUse( _user, _targetTile )
    {
        this.spawnAttackEffect(_targetTile, "AttackEffectClaws" in ::Const.Tactical ? ::Const.Tactical.AttackEffectClaws : ::Const.Tactical.AttackEffectSlash);
        return this.attackEntity(_user, _targetTile.getEntity());
    }
});
