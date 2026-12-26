// Solo Gryphon Primary Melee Skill: (4 AP, same-layer air & ground; 56-82 dmg, 40% direct, 110% armor)
this.pale_gryphon_claw <- ::inherit("scripts/skills/skill", {
    m = {},

    function create()
    {
        this.m.ID = "actives.pale_gryphon_claw";
        this.m.Name = "爪击";
        this.m.Description = "狮鹫挥动弯曲如钢钩的前爪猛烈撕抓目标，兼具恐怖的破甲与撕裂威力。";
        this.m.Icon = "skills/pale_gryphon_claw.png";
        this.m.IconDisabled = "skills/pale_gryphon_claw_sw.png";
        this.m.Overlay = "pale_gryphon_claw";
        this.m.SoundOnUse = [
            "sounds/enemies/werewolf_claw_01.wav",
            "sounds/enemies/werewolf_claw_02.wav",
            "sounds/enemies/werewolf_claw_03.wav"
        ];
        this.m.SoundOnHit = [
            "sounds/enemies/werewolf_claw_hit_01.wav",
            "sounds/enemies/werewolf_claw_hit_02.wav",
            "sounds/enemies/werewolf_claw_hit_03.wav"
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
        this.m.FatigueCost = 10;
        this.m.MinRange = 1;
        this.m.MaxRange = 1;
        this.m.ChanceDecapitate = 35;
        this.m.ChanceDisembowel = 40;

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
        _properties.DamageRegularMin += 56;
        _properties.DamageRegularMax += 82;
        _properties.DamageArmorMult *= 1.10;
    }

    function onUse( _user, _targetTile )
    {
        this.spawnAttackEffect(_targetTile, "AttackEffectClaws" in ::Const.Tactical ? ::Const.Tactical.AttackEffectClaws : ::Const.Tactical.AttackEffectSlash);
        return this.attackEntity(_user, _targetTile.getEntity());
    }
});
