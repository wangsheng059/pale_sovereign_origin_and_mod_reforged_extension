// Barrow Crows Primary Melee Skill: (4 AP, 8 Fatigue, same-layer usable BOTH air->air and ground->ground; 20-30 dmg, 20% direct, 50% armor)
this.pale_crow_peck <- ::inherit("scripts/skills/skill", {
    m = {},

    function create()
    {
        this.m.ID = "actives.pale_crow_peck";
        this.m.Name = "啄扰";
        this.m.Description = "成群冢鸦一拥而上乱啄目标的甲缝与面部（同为空中或同为地面均可使用）。";
        this.m.Icon = "skills/pale_crow_peck.png";
        this.m.IconDisabled = "skills/pale_crow_peck_sw.png";
        this.m.Overlay = "pale_crow_peck";
        this.m.SoundOnUse = [
            "sounds/pale/flight/crow_swarm_idle_01.wav",
            "sounds/pale/flight/crow_swarm_idle_02.wav"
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
        this.m.DirectDamageMult = 0.20;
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
        _properties.DamageRegularMin += 20;
        _properties.DamageRegularMax += 30;
        _properties.DamageArmorMult *= 0.50;
    }

    function onUse( _user, _targetTile )
    {
        this.spawnAttackEffect(_targetTile, "AttackEffectClaws" in ::Const.Tactical ? ::Const.Tactical.AttackEffectClaws : ::Const.Tactical.AttackEffectSlash);
        return this.attackEntity(_user, _targetTile.getEntity());
    }
});
