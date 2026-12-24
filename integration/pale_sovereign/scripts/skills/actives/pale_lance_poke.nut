// Secondary Lance active skill: 短握刺击 (Short-Grip Lance Poke).
// Mirrors Reforged's ordinary spear Thrust: 4 AP / 12 Fatigue / 1 tile / +10% hitchance.
// Ignored as AOO so Charge & AOO always bind to primary pale_lance_thrust.
this.pale_lance_poke <- ::inherit("scripts/skills/skill", {
    m = {
        MeleeSkillAdd = 10
    },

    function create()
    {
        this.m.ID = "actives.pale_lance_poke";
        this.m.Name = "短握刺击";
        this.m.Description = "将骑枪向后短握，如同普通单手矛般向近身敌人稳定刺出。命中率提高，不触发夹枪冲锋加成，也不额外损耗骑枪耐久。";
        this.m.KilledString = "刺穿了";
        this.m.Icon = "skills/pale_lance_poke.png";
        this.m.IconDisabled = "skills/pale_lance_poke_sw.png";
        this.m.Overlay = "pale_lance_poke";
        this.m.SoundOnUse = [
            "sounds/combat/thrust_01.wav",
            "sounds/combat/thrust_02.wav",
            "sounds/combat/thrust_03.wav"
        ];
        this.m.SoundOnHit = [
            "sounds/combat/thrust_hit_01.wav",
            "sounds/combat/thrust_hit_02.wav",
            "sounds/combat/thrust_hit_03.wav"
        ];
        this.m.Type = ::Const.SkillType.Active;
        this.m.Order = ::Const.SkillOrder.OffensiveTargeted + 1;
        this.m.IsSerialized = false;
        this.m.IsActive = true;
        this.m.IsTargeted = true;
        this.m.IsStacking = false;
        this.m.IsAttack = true;
        this.m.IsIgnoredAsAOO = true;
        this.m.IsWeaponSkill = true;
        this.m.InjuriesOnBody = ::Const.Injury.PiercingBody;
        this.m.InjuriesOnHead = ::Const.Injury.PiercingHead;
        this.m.DirectDamageMult = 0.25;
        this.m.ActionPointCost = 4;
        this.m.FatigueCost = 12;
        this.m.MinRange = 1;
        this.m.MaxRange = 1;
        this.m.DamageType.clear();
        this.m.DamageType.add(::Const.Damage.DamageType.Piercing);
    }

    function getRawItem()
    {
        local it = this.getItem();
        if (it == null || ::MSU.isNull(it))
            return null;
        return it instanceof ::WeakTableRef ? it.get() : it;
    }

    function isUsable()
    {
        local raw = this.getRawItem();
        if (raw == null || raw.getCondition() <= 0)
            return false;
        return this.skill.isUsable();
    }

    function onAfterUpdate( _properties )
    {
        if (_properties.IsSpecializedInSpears)
            this.m.FatigueCostMult *= ::Const.Combat.WeaponSpecFatigueMult;
    }

    function getTooltip()
    {
        local ret = this.getDefaultTooltip();
        local raw = this.getRawItem();
        if (raw != null && raw.getCondition() <= 0)
        {
            ret.push({
                id = 5,
                type = "text",
                icon = "ui/tooltips/warning.png",
                text = ::MSU.Text.colorNegative("骑枪已折断，本场战斗无法使用（请切换备用武器，战后修复）")
            });
        }
        ret.push({
            id = 6,
            type = "text",
            icon = "ui/icons/hitchance.png",
            text = "命中率提高 " + ::MSU.Text.colorPositive("+" + this.m.MeleeSkillAdd + "%")
        });
        local actor = this.getContainer() != null ? this.getContainer().getActor() : null;
        if (actor != null && !::PaleSovereign.Mounts.isMounted(actor))
        {
            ret.push({
                id = 7,
                type = "text",
                icon = "ui/tooltips/warning.png",
                text = "步战短握骑枪：伤害 " + ::MSU.Text.colorNegative("-15%")
            });
        }
        return ret;
    }

    function onAnySkillUsed( _skill, _targetEntity, _properties )
    {
        if (_skill != this)
            return;
        _properties.MeleeSkill += this.m.MeleeSkillAdd;
        local actor = this.getContainer().getActor();
        if (actor != null && !::PaleSovereign.Mounts.isMounted(actor))
            _properties.DamageTotalMult *= ::PaleSovereign.Mounts.LancePokeFootDmgMult;
    }

    function onUse( _user, _targetTile )
    {
        this.spawnAttackEffect(_targetTile, ::Const.Tactical.AttackEffectThrust);
        return this.attackEntity(_user, _targetTile.getEntity());
    }
});
