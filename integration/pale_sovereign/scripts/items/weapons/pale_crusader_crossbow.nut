// Consecrated Crusader crossbow: 猎魔精工重弩
this.pale_crusader_crossbow <- ::inherit("scripts/items/weapons/heavy_crossbow", {
    m = {
        IsPaleCrusaderConsecrated = true,
        IsPaleDesecrated = false,
        PaleBraveryBonus = 5
    },

    function create()
    {
        this.heavy_crossbow.create();
        this.m.ID = "weapon.pale_crusader_crossbow";
        this.m.Name = "猎魔精工重弩";
        this.m.Description = "猎巫人制式精钢滑轮重弩，弩臂刻有祝圣符文，专破邪祟与护甲。";
        this.m.IconLarge = "pale/pc_crossbow_140.png";
        this.m.Icon = "pale/pc_crossbow_70.png";
        this.m.ArmamentIcon = "icon_pc_crossbow";
        this.m.Value = 2600;
        this.m.Condition = 80.0;
        this.m.ConditionMax = 80.0;
        this.m.RangeMin = 1;
        this.m.RangeMax = 6;
        this.m.RangeIdeal = 6;
        this.m.StaminaModifier = -12;
        this.m.RegularDamage = 58;
        this.m.RegularDamageMax = 78;
        this.m.DirectDamageMult = 0.75;
        this.m.ArmorDamageMult = 0.8;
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
        return ::PaleSovereign.appendConsecratedTooltip(this, ret, this.m.PaleBraveryBonus, null);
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
