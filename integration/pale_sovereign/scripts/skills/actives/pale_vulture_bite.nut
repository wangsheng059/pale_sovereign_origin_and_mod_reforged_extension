// Ash Vulture Primary Melee Skill: (4 AP, same-layer air & ground; 32-46 dmg, 25% direct, 80% armor)
this.pale_vulture_bite <- ::inherit("scripts/skills/skill", {
    m = {},

    function create()
    {
        this.m.ID = "actives.pale_vulture_bite";
        this.m.Name = "啄咬";
        this.m.Description = "荒野腐鹫伸出带倒钩的粗壮长喙狠狠撕扯猎物皮肉。";
        this.m.Icon = "skills/pale_vulture_bite.png";
        this.m.IconDisabled = "skills/pale_vulture_bite_sw.png";
        this.m.Overlay = "pale_vulture_bite";
        this.m.SoundOnUse = [
            "sounds/combat/puncture_01.wav",
            "sounds/combat/puncture_02.wav"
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
        this.m.InjuriesOnBody = ::Const.Injury.CuttingBody;
        this.m.InjuriesOnHead = ::Const.Injury.CuttingHead;
        if (this.m.DamageType == null)
            this.m.DamageType = ::MSU.Class.DamageType();
        this.m.DamageType.clear();
        this.m.DamageType.add(::Const.Damage.DamageType.Cutting);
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
        return this.getDefaultTooltip();
    }

    function onUpdate( _properties )
    {
        _properties.DamageRegularMin += 32;
        _properties.DamageRegularMax += 46;
        _properties.DamageArmorMult *= 0.80;
    }

    function onUse( _user, _targetTile )
    {
        this.spawnAttackEffect(_targetTile, "AttackEffectClaws" in ::Const.Tactical ? ::Const.Tactical.AttackEffectClaws : ::Const.Tactical.AttackEffectSlash);
        return this.attackEntity(_user, _targetTile.getEntity());
    }
});
