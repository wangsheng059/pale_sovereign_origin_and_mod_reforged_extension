// Physical Immunity ("物理抗性") for Unrooted Ghosts: negates the first N incoming damaging hits per battle.
// Multi-hit attacks (e.g. 3-headed flail) only have their first hit negated; preview queries never consume charges.
this.pale_ghost_ward_effect <- ::inherit("scripts/skills/skill", {
    m = {
        Charges = 1,
        MaxCharges = 1,
        BlockingHit = false
    },

    function create()
    {
        this.m.ID = "effects.pale_ghost_ward";
        this.m.Name = "物理抗性";
        this.m.Description = "稀薄的灵雾包裹着无根幽魂的形体，能够彻底化去每场战斗中前几次受击造成的伤害。面对多段攻击技能时，仅免除首段伤害。";
        this.m.Icon = "skills/pale_ghost_ward_status.png";
        this.m.IconDisabled = "skills/pale_ghost_ward_status_sw.png";
        this.m.IconMini = "pale_ghost_ward_mini";
        this.m.Overlay = "pale_ghost_ward_mini";
        this.m.Type = ::Const.SkillType.StatusEffect;
        this.m.Order = ::Const.SkillOrder.First;
        this.m.IsActive = false;
        this.m.IsStacking = false;
        this.m.IsSerialized = false;
        this.m.IsRemovedAfterBattle = false;
        this.m.SoundOnUse = [
            "sounds/enemies/ghost_death_01.wav",
            "sounds/enemies/ghost_death_02.wav"
        ];
    }

    function computeStartingCharges()
    {
        local charges = 1;
        local actor = this.getContainer() != null ? this.getContainer().getActor() : null;
        if (actor != null && !::MSU.isNull(actor))
        {
            if (actor.getSkills().hasSkill("effects.pale_void_duality"))
                charges += 1;
            if (::PaleSovereign.isActive() && ::PaleSovereign.followerRank("banshee") >= 3)
                charges += 1;
        }
        return charges;
    }

    function getIcon()
    {
        return this.m.Charges > 0 ? this.m.Icon : this.m.IconDisabled;
    }

    function getIconMini()
    {
        return this.m.Charges > 0 ? "pale_ghost_ward_mini" : "";
    }

    function getTooltip()
    {
        local ret = this.skill.getTooltip();
        local cur = ::Tactical.isActive() ? this.m.Charges : this.computeStartingCharges();
        if (cur > 0)
            ret.push({ id = 10, type = "text", icon = "ui/icons/special.png", text = "当前剩余免疫层数：" + ::MSU.Text.colorPositive("" + cur) + " 层（每层免疫 1 次受击伤害；多段技能仅免除首段）。" });
        else
            ret.push({ id = 10, type = "text", icon = "ui/icons/warning.png", text = ::MSU.Text.colorNegative("当前层数已耗尽（0 层）。") });
        return ret;
    }

    function refreshWard( _nonStacking = true )
    {
        if (_nonStacking && this.m.Charges > 0)
            return false;
        this.m.Charges = _nonStacking ? 1 : (this.m.Charges + 1);
        if (this.m.Charges > this.m.MaxCharges)
            this.m.MaxCharges = this.m.Charges;
        local actor = this.getContainer() != null ? this.getContainer().getActor() : null;
        if (actor != null && !::MSU.isNull(actor) && actor.isPlacedOnMap())
        {
            actor.setDirty(true);
            if (!actor.isHiddenToPlayer())
                ::Tactical.EventLog.log(::Const.UI.getColorizedEntityName(actor) + " 凝结了 1 层【物理抗性】（当前 " + this.m.Charges + " 层）");
        }
        return true;
    }

    function onCombatStarted()
    {
        local start = this.computeStartingCharges();
        this.m.Charges = start;
        this.m.MaxCharges = start;
        this.m.BlockingHit = false;
    }

    function onCombatFinished()
    {
        this.skill.onCombatFinished();
        this.m.Charges = 1;
        this.m.MaxCharges = 1;
        this.m.BlockingHit = false;
    }

    function onBeforeDamageReceived( _attacker, _skill, _hitInfo, _properties )
    {
        if (this.m.Charges <= 0 || _hitInfo == null)
            return;
        // Guard against hover-preview buildPropertiesForBeingHit calls outside real hits/attacks.
        local hitInfo = null;
        local atkInfo = null;
        try { hitInfo = ::Tactical.State.MV_getCurrentHitInfo(); } catch (e) { hitInfo = null; }
        try { atkInfo = ::Tactical.State.MV_getCurrentAttackInfo(); } catch (e) { atkInfo = null; }
        if (hitInfo == null && atkInfo == null)
            return;
        if (_skill != null && _skill.getID() == "actives.cascade" && _skill.m.PaleWardSegment > 0)
            return;
        if (_hitInfo.DamageRegular <= 0 && _hitInfo.DamageArmor <= 0)
            return;
        _properties.DamageReceivedTotalMult = 0.0;
        this.m.BlockingHit = true;
    }

    function onDamageReceived( _attacker, _damageHitpoints, _damageArmor )
    {
        if (!this.m.BlockingHit)
            return;
        this.m.BlockingHit = false;
        this.m.Charges = ::Math.max(0, this.m.Charges - 1);

        local actor = this.getContainer() != null ? this.getContainer().getActor() : null;
        if (actor == null || ::MSU.isNull(actor))
            return;
        actor.setDirty(true);
        if (!actor.isHiddenToPlayer())
        {
            ::Tactical.EventLog.log(::Const.UI.getColorizedEntityName(actor) + " 的【物理抗性】化去了此次攻击（剩余 " + this.m.Charges + " 层）");
            if (this.m.SoundOnUse.len() > 0)
                ::Sound.play(this.m.SoundOnUse[::Math.rand(0, this.m.SoundOnUse.len() - 1)], ::Const.Sound.Volume.Skill * 0.85, actor.getPos());
            if (actor.isPlacedOnMap())
            {
                try
                {
                    local effect = {
                        Delay = 0,
                        Quantity = 10,
                        LifeTimeQuantity = 10,
                        SpawnRate = 100,
                        Brushes = ["bust_ghost_fog_02"],
                        Stages = [
                            { LifeTimeMin = 0.5, LifeTimeMax = 0.8, ColorMin = ::createColor("ffffff80"), ColorMax = ::createColor("a8d8ff80"), ScaleMin = 0.45, ScaleMax = 0.75, RotationMin = 0, RotationMax = 359, VelocityMin = 25, VelocityMax = 65, DirectionMin = ::createVec(-1.0, -0.5), DirectionMax = ::createVec(1.0, 1.0), SpawnOffsetMin = ::createVec(-15, -15), SpawnOffsetMax = ::createVec(15, 15), ForceMin = ::createVec(0, 0), ForceMax = ::createVec(0, 0) },
                            { LifeTimeMin = 0.3, LifeTimeMax = 0.5, ColorMin = ::createColor("ffffff00"), ColorMax = ::createColor("a8d8ff00"), ScaleMin = 0.8, ScaleMax = 1.1, RotationMin = 0, RotationMax = 359, VelocityMin = 10, VelocityMax = 30, DirectionMin = ::createVec(-1.0, -0.5), DirectionMax = ::createVec(1.0, 1.0), ForceMin = ::createVec(0, 0), ForceMax = ::createVec(0, 0) }
                        ]
                    };
                    ::Tactical.spawnParticleEffect(false, effect.Brushes, actor.getTile(), effect.Delay, effect.Quantity, effect.LifeTimeQuantity, effect.SpawnRate, effect.Stages);
                }
                catch (e) {}
            }
        }
    }
});
