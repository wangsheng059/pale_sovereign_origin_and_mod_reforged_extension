// Consecrated Crusader weapon: 圣裁战锤
this.pale_crusader_warhammer <- ::inherit("scripts/items/weapons/warhammer", {
    m = {
        IsPaleCrusaderConsecrated = true,
        IsPaleDesecrated = false,
        PaleBraveryBonus = 5
    },

    function create()
    {
        this.warhammer.create();
        this.m.ID = "weapon.pale_crusader_warhammer";
        this.m.Name = "圣裁战锤";
        this.m.Description = "圣殿骑士配备的破甲单手战锤，尾端鸦喙能轻易撕裂厚重板甲。";
        this.m.IconLarge = "pale/pc_warhammer_140.png";
        this.m.Icon = "pale/pc_warhammer_70.png";
        this.m.ArmamentIcon = "icon_pc_warhammer";
        this.m.Value = 2800;
        this.m.Condition = 80.0;
        this.m.ConditionMax = 80.0;
        this.m.StaminaModifier = -10;
        this.m.RegularDamage = 35;
        this.m.RegularDamageMax = 48;
        this.m.DirectDamageMult = 0.5;
        this.m.ArmorDamageMult = 2.35;
        this.m.AdditionalAccuracy = 0;
        this.m.ChanceToHitHead = 5;
        this.m.FatigueOnSkillUse = 0;
        this.m.Reach = 4;
    }

    function addSkill( _skill )
    {
        if (_skill != null && _skill.getID() == "actives.hammer")
            _skill.m.FatigueCost = ::Math.max(1, _skill.m.FatigueCost - 1);
        this.warhammer.addSkill(_skill);
    }

    function getTooltip()
    {
        local ret = this.warhammer.getTooltip();
        return ::PaleSovereign.appendConsecratedTooltip(this, ret, this.m.PaleBraveryBonus, [{ icon = "ui/icons/fatigue.png", text = "基础攻击技能疲劳消耗 [color=" + ::Const.UI.Color.PositiveValue + "]-1[/color]" }]);
    }

    function onUpdateProperties( _properties )
    {
        this.warhammer.onUpdateProperties(_properties);
        _properties.Bravery += this.m.PaleBraveryBonus;
    }

    function onBeforeDamageReceived( _attacker, _skill, _hitInfo, _properties )
    {
        this.warhammer.onBeforeDamageReceived(_attacker, _skill, _hitInfo, _properties);
        ::PaleSovereign.applyDesecratedHolyPenalty(this, _skill, _properties);
    }

    function onPaleDesecrate()
    {
        this.m.PaleBraveryBonus = ::Math.floor(this.m.PaleBraveryBonus / 2);
    }

    function onSerialize( _out )
    {
        this.warhammer.onSerialize(_out);
        _out.writeU8(this.m.IsPaleDesecrated ? 1 : 0);
    }

    function onDeserialize( _in )
    {
        this.warhammer.onDeserialize(_in);
        if (_in.readU8() != 0)
        {
            this.m.IsPaleDesecrated = true;
            this.m.IsPaleCrusaderConsecrated = false;
            this.onPaleDesecrate();
        }
    }
});
