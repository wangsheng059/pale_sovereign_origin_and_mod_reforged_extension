// Flamewing Wyvern Boss Primary Melee Skill: (4 AP, same-layer; Phase 1: 64-90 40%/125%; Phase 2 Enraged: 74-104 44%/140%)
this.pale_flamewing_bite <- ::inherit("scripts/skills/skill", {
    m = {},

    function create()
    {
        this.m.ID = "actives.pale_flamewing_bite";
        this.m.Name = "重咬";
        this.m.Description = "炎翼双足飞龙以灼红滚烫的熔火巨颚狂暴撕咬目标，折翼狂暴后咬合力更为致命。";
        this.m.Icon = "skills/pale_flamewing_bite.png";
        this.m.IconDisabled = "skills/pale_flamewing_bite_sw.png";
        this.m.Overlay = "pale_flamewing_bite";
        this.m.SoundOnUse = [
            "sounds/enemies/wolf_bite_01.wav",
            "sounds/enemies/wolf_bite_02.wav",
            "sounds/enemies/wolf_bite_03.wav"
        ];
        this.m.SoundOnHit = [
            "sounds/enemies/wolf_bite_02.wav",
            "sounds/enemies/wolf_bite_03.wav",
            "sounds/enemies/wolf_bite_04.wav"
        ];
        this.m.Type = ::Const.SkillType.Active;
        this.m.Order = ::Const.SkillOrder.OffensiveTargeted;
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
        this.m.DirectDamageMult = 0.40;
        this.m.ActionPointCost = 4;
        this.m.FatigueCost = 14;
        this.m.MinRange = 1;
        this.m.MaxRange = 1;
        this.m.ChanceDecapitate = 50;
        this.m.ChanceDisembowel = 50;

        if ("PaleSovereign" in ::getroottable() && "Flight" in ::PaleSovereign && "registerSkillLayerRule" in ::PaleSovereign.Flight)
        {
            ::PaleSovereign.Flight.registerSkillLayerRule(this.m.ID, "same_layer");
        }
    }

    function isPhase2()
    {
        local actor = this.getContainer() != null ? this.getContainer().getActor() : null;
        if (actor == null)
            return false;
        local p2 = false;
        try { p2 = actor.m.IsEnragedPhase2 == true; } catch (_e) { p2 = false; }
        return p2;
    }

    function getTooltip()
    {
        return this.getDefaultTooltip();
    }

    function onUpdate( _properties )
    {
        if (this.isPhase2())
        {
            this.m.DirectDamageMult = 0.44;
            _properties.DamageRegularMin += 74;
            _properties.DamageRegularMax += 104;
            _properties.DamageArmorMult *= 1.40;
        }
        else
        {
            this.m.DirectDamageMult = 0.40;
            _properties.DamageRegularMin += 64;
            _properties.DamageRegularMax += 90;
            _properties.DamageArmorMult *= 1.25;
        }
    }

    function onUse( _user, _targetTile )
    {
        this.spawnAttackEffect(_targetTile, "AttackEffectClaws" in ::Const.Tactical ? ::Const.Tactical.AttackEffectClaws : ::Const.Tactical.AttackEffectSlash);
        return this.attackEntity(_user, _targetTile.getEntity());
    }
});
