// Solo Wyvern Primary Melee Skill: (4 AP, same-layer air & ground; Young 46-64 32%/105%, Adult 62-88 38%/120%)
this.pale_wyvern_bite <- ::inherit("scripts/skills/skill", {
    m = {
        IsAdult = false
    },

    function create()
    {
        this.m.ID = "actives.pale_wyvern_bite";
        this.m.Name = "撕咬";
        this.m.Description = "双足飞龙张开锯齿巨颚凶猛撕扯目标，强劲的咬合力足以撕裂皮肉与铁甲。";
        this.m.Icon = "skills/pale_wyvern_bite.png";
        this.m.IconDisabled = "skills/pale_wyvern_bite_sw.png";
        this.m.Overlay = "pale_wyvern_bite";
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
        this.m.DirectDamageMult = 0.32;
        this.m.ActionPointCost = 4;
        this.m.FatigueCost = 10;
        this.m.MinRange = 1;
        this.m.MaxRange = 1;
        this.m.ChanceDecapitate = 35;
        this.m.ChanceDisembowel = 35;

        if ("PaleSovereign" in ::getroottable() && "Flight" in ::PaleSovereign && "registerSkillLayerRule" in ::PaleSovereign.Flight)
        {
            ::PaleSovereign.Flight.registerSkillLayerRule(this.m.ID, "same_layer");
        }
    }

    function setAdult( _v )
    {
        this.m.IsAdult = _v;
        this.m.DirectDamageMult = _v ? 0.38 : 0.32;
        this.m.FatigueCost = _v ? 12 : 10;
    }

    function getTooltip()
    {
        return this.getDefaultTooltip();
    }

    function onUpdate( _properties )
    {
        if (this.m.IsAdult)
        {
            _properties.DamageRegularMin += 62;
            _properties.DamageRegularMax += 88;
            _properties.DamageArmorMult *= 1.20;
        }
        else
        {
            _properties.DamageRegularMin += 46;
            _properties.DamageRegularMax += 64;
            _properties.DamageArmorMult *= 1.05;
        }
    }

    function onUse( _user, _targetTile )
    {
        this.spawnAttackEffect(_targetTile, "AttackEffectClaws" in ::Const.Tactical ? ::Const.Tactical.AttackEffectClaws : ::Const.Tactical.AttackEffectSlash);
        return this.attackEntity(_user, _targetTile.getEntity());
    }
});
