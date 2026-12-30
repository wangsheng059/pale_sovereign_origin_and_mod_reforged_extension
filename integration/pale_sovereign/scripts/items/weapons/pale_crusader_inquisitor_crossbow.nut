// Consecrated Crusader crossbow: 审判官圣银劲弩
this.pale_crusader_inquisitor_crossbow <- ::inherit("scripts/items/weapons/heavy_crossbow", {
    m = {
        IsPaleCrusaderConsecrated = true,
        IsPaleDesecrated = false,
        PaleBraveryBonus = 6
    },

    function create()
    {
        this.heavy_crossbow.create();
        this.m.ID = "weapon.pale_crusader_inquisitor_crossbow";
        this.m.Name = "审判官圣银劲弩";
        this.m.Description = "猎巫人冠军专用的加长轨道圣银劲弩，百步之外一矢穿心。";
        this.m.IconLarge = "pale/pc_inquisitor_crossbow_140.png";
        this.m.Icon = "pale/pc_inquisitor_crossbow_70.png";
        this.m.ArmamentIcon = "icon_pc_inquisitor_crossbow";
        this.m.Value = 5200;
        this.m.Condition = 80.0;
        this.m.ConditionMax = 80.0;
        this.m.RangeMin = 1;
        this.m.RangeMax = 7;
        this.m.RangeIdeal = 7;
        this.m.StaminaModifier = -14;
        this.m.RegularDamage = 72;
        this.m.RegularDamageMax = 92;
        this.m.DirectDamageMult = 0.75;
        this.m.ArmorDamageMult = 1.25;
        this.m.AdditionalAccuracy = 5;
        this.m.ChanceToHitHead = 10;
        this.m.Reach = 0;
    }

    // Callers probe with "isLoaded" in weapon, which cannot see an inherited method.
    function isLoaded() { return this.heavy_crossbow.isLoaded(); }

    function addSkill( _skill )
    {
        if (_skill != null && _skill.getID() == "actives.shoot_bolt" && this.m.RangeMax > 6)
            _skill.m.MaxRange = this.m.RangeMax;
        this.heavy_crossbow.addSkill(_skill);
    }

    function getTooltip()
    {
        local ret = this.heavy_crossbow.getTooltip();
        return ::PaleSovereign.appendConsecratedTooltip(this, ret, this.m.PaleBraveryBonus, [{ icon = "ui/icons/vision.png", text = "有效射程提升至 [color=" + ::Const.UI.Color.PositiveValue + "]7[/color] 格" }]);
    }

    function onUpdateProperties( _properties )
    {
        this.heavy_crossbow.onUpdateProperties(_properties);
        _properties.Bravery += this.m.PaleBraveryBonus;
    }

    function onBeforeDamageReceived( _attacker, _skill, _hitInfo, _properties )
    {
        this.heavy_crossbow.onBeforeDamageReceived(_attacker, _skill, _hitInfo, _properties);
        ::PaleSovereign.applyDesecratedHolyPenalty(this, _skill, _properties);
    }

    function onPaleDesecrate()
    {
        this.m.PaleBraveryBonus = ::Math.floor(this.m.PaleBraveryBonus / 2);
    }

    function onSerialize( _out )
    {
        this.heavy_crossbow.onSerialize(_out);
        _out.writeU8(this.m.IsPaleDesecrated ? 1 : 0);
    }

    function onDeserialize( _in )
    {
        this.heavy_crossbow.onDeserialize(_in);
        if (_in.readU8() != 0)
        {
            this.m.IsPaleDesecrated = true;
            this.m.IsPaleCrusaderConsecrated = false;
            this.onPaleDesecrate();
        }
    }
});
