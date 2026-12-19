// Legendary Crusader 2H Greatsword: 净世晨星 (Guaranteed drop from Grandmaster Valerian)
this.pale_crusader_dawnstar_sword <- ::inherit("scripts/items/weapons/greatsword", {
    m = {
        IsPaleCrusaderConsecrated = true,
        IsPaleDesecrated = false,
        PaleBraveryBonus = 10
    },

    function create()
    {
        this.greatsword.create();
        this.m.ID = "weapon.pale_crusader_dawnstar_sword";
        this.m.Name = "净世晨星";
        this.m.Description = "圣廷大团长瓦勒里安执掌的传奇双手圣剑。剑格镶嵌璀璨晨星圣石，每一次挥斩都如破晓烈阳般势不可挡。";
        this.m.IconLarge = "pale/pc_dawnstar_sword_140.png";
        this.m.Icon = "pale/pc_dawnstar_sword_70.png";
        this.m.ArmamentIcon = "icon_pc_dawnstar_sword";
        this.m.ItemType = this.m.ItemType | ::Const.Items.ItemType.Named | ::Const.Items.ItemType.Legendary;
        this.m.IsIndestructible = true;
        this.m.Value = 15000;
        this.m.Condition = 100.0;
        this.m.ConditionMax = 100.0;
        this.m.StaminaModifier = -14;
        this.m.RegularDamage = 105;
        this.m.RegularDamageMax = 130;
        this.m.DirectDamageMult = 0.42;
        this.m.ArmorDamageMult = 1.30;
        this.m.AdditionalAccuracy = 10;
        this.m.FatigueOnSkillUse = -2;
        this.m.Reach = 6;
    }

    function onEquip()
    {
        this.greatsword.onEquip();
        this.addSkill(::new("scripts/skills/effects/pale_crusader_dawnstar_effect"));
    }

    function getTooltip()
    {
        local ret = this.greatsword.getTooltip();
        local extra = [
            { icon = "ui/icons/fatigue.png", text = "每次击杀敌人立即恢复穿戴者 [color=" + ::Const.UI.Color.PositiveValue + "]10[/color] 点疲劳值并提振士气" }
        ];
        return ::PaleSovereign.appendConsecratedTooltip(this, ret, this.m.PaleBraveryBonus, extra);
    }

    function onUpdateProperties( _properties )
    {
        this.greatsword.onUpdateProperties(_properties);
        _properties.Bravery += this.m.PaleBraveryBonus;
    }

    function onBeforeDamageReceived( _attacker, _skill, _hitInfo, _properties )
    {
        this.greatsword.onBeforeDamageReceived(_attacker, _skill, _hitInfo, _properties);
        ::PaleSovereign.applyDesecratedHolyPenalty(this, _skill, _properties);
    }

    function onPaleDesecrate()
    {
        this.m.PaleBraveryBonus = 0;
    }

    function onSerialize( _out )
    {
        this.greatsword.onSerialize(_out);
        _out.writeU8(this.m.IsPaleDesecrated ? 1 : 0);
    }

    function onDeserialize( _in )
    {
        this.greatsword.onDeserialize(_in);
        if (_in.readU8() != 0)
        {
            this.m.IsPaleDesecrated = true;
            this.m.IsPaleCrusaderConsecrated = false;
            this.onPaleDesecrate();
        }
    }
});
