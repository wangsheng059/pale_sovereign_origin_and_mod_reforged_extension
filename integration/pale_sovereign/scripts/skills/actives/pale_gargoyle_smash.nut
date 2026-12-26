// Gargoyle Primary Melee Skill: (4 AP, 10 Fatigue, same-layer air & ground; 38-54 Blunt dmg, 35% direct, 105% armor)
this.pale_gargoyle_smash <- ::inherit("scripts/skills/skill", {
    m = {},

    function create()
    {
        this.m.ID = "actives.pale_gargoyle_smash";
        this.m.Name = "砸击";
        this.m.Description = "石像鬼抡起沉重的黑曜岩拳爪猛砸敌人，石质重拳能轻易震裂甲片与骨骼。";
        this.m.Icon = "skills/pale_gargoyle_smash.png";
        this.m.IconDisabled = "skills/pale_gargoyle_smash_sw.png";
        this.m.Overlay = "pale_gargoyle_smash";
        this.m.SoundOnUse = [
            "sounds/combat/bash_01.wav",
            "sounds/combat/bash_02.wav"
        ];
        this.m.SoundOnHit = [
            "sounds/combat/bash_hit_01.wav",
            "sounds/combat/bash_hit_02.wav"
        ];
        this.m.Type = ::Const.SkillType.Active;
        this.m.Order = ::Const.SkillOrder.OffensiveTargeted;
        this.m.IsSerialized = false;
        this.m.IsActive = true;
        this.m.IsTargeted = true;
        this.m.IsStacking = false;
        this.m.IsAttack = true;
        this.m.IsWeaponSkill = false;
        this.m.InjuriesOnBody = ::Const.Injury.BluntBody;
        this.m.InjuriesOnHead = ::Const.Injury.BluntHead;
        if (this.m.DamageType == null)
            this.m.DamageType = ::MSU.Class.DamageType();
        this.m.DamageType.clear();
        this.m.DamageType.add(::Const.Damage.DamageType.Blunt);
        this.m.DirectDamageMult = 0.35;
        this.m.ActionPointCost = 4;
        this.m.FatigueCost = 10;
        this.m.MinRange = 1;
        this.m.MaxRange = 1;
        this.m.ChanceSmash = 35;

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
        _properties.DamageRegularMin += 38;
        _properties.DamageRegularMax += 54;
        _properties.DamageArmorMult *= 1.05;
    }

    function onUse( _user, _targetTile )
    {
        this.spawnAttackEffect(_targetTile, ::Const.Tactical.AttackEffectBash);
        return this.attackEntity(_user, _targetTile.getEntity());
    }
});
