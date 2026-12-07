// Consecrated Crusader weapon: 净罪重钉头锤
this.pale_crusader_mace <- ::inherit("scripts/items/weapons/winged_mace", {
    m = {
        IsPaleCrusaderConsecrated = true,
        IsPaleDesecrated = false,
        PaleBraveryBonus = 5
    },

    function create()
    {
        this.winged_mace.create();
        this.m.ID = "weapon.pale_crusader_mace";
        this.m.Name = "净罪重钉头锤";
        this.m.Description = "锤头铸成圣焰棱翼状的沉重单手钉头锤，专司敲碎重甲与异端骨骼。";
        this.m.IconLarge = "pale/pc_mace_140.png";
        this.m.Icon = "pale/pc_mace_70.png";
        this.m.ArmamentIcon = "icon_pc_mace";
        this.m.Value = 2200;
        this.m.Condition = 80.0;
        this.m.ConditionMax = 80.0;
        this.m.StaminaModifier = -11;
        this.m.RegularDamage = 42;
        this.m.RegularDamageMax = 60;
        this.m.DirectDamageMult = 0.45;
        this.m.ArmorDamageMult = 1.15;
        this.m.AdditionalAccuracy = 0;
        this.m.ChanceToHitHead = 5;
        this.m.FatigueOnSkillUse = 0;
        this.m.Reach = 4;
    }

    function addSkill( _skill )
    {
        if (_skill != null && _skill.getID() == "actives.bash")
            _skill.m.FatigueCost = ::Math.max(1, _skill.m.FatigueCost - 1);
        this.winged_mace.addSkill(_skill);
    }

    function getTooltip()
    {
        local ret = this.winged_mace.getTooltip();
        return ::PaleSovereign.appendConsecratedTooltip(this, ret, this.m.PaleBraveryBonus, [{ icon = "ui/icons/fatigue.png", text = "基础攻击技能疲劳消耗 [color=" + ::Const.UI.Color.PositiveValue + "]-1[/color]" }]);
    }

    function onUpdateProperties( _properties )
    {
        this.winged_mace.onUpdateProperties(_properties);
        _properties.Bravery += this.m.PaleBraveryBonus;
    }

    function onBeforeDamageReceived( _attacker, _skill, _hitInfo, _properties )
    {
        this.winged_mace.onBeforeDamageReceived(_attacker, _skill, _hitInfo, _properties);
        ::PaleSovereign.applyDesecratedHolyPenalty(this, _skill, _properties);
    }

    function onPaleDesecrate()
    {
        this.m.PaleBraveryBonus = ::Math.floor(this.m.PaleBraveryBonus / 2);
    }

    function onSerialize( _out )
    {
        this.winged_mace.onSerialize(_out);
        _out.writeU8(this.m.IsPaleDesecrated ? 1 : 0);
    }

    function onDeserialize( _in )
    {
        this.winged_mace.onDeserialize(_in);
        if (_in.readU8() != 0)
        {
            this.m.IsPaleDesecrated = true;
            this.m.IsPaleCrusaderConsecrated = false;
            this.onPaleDesecrate();
        }
    }
});
