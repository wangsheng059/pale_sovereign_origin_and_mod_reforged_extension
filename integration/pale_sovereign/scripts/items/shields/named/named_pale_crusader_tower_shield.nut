// Named Consecrated Crusader shield: named_pale_crusader_tower_shield
this.named_pale_crusader_tower_shield <- ::inherit("scripts/items/shields/named/named_shield", {
    m = {
        IsPaleCrusaderConsecrated = true,
        IsPaleDesecrated = false,
        PaleBraveryBonus = 9
    },

    function create()
    {
        this.named_shield.create();
        this.m.Variant = 1;
        this.updateVariant();
        this.m.ID = "shield.named_pale_crusader_tower_shield";
        this.m.NameList = ["圣廷叹息之墙", "永昼圣徽塔盾", "裁决铁壁大盾", "不屈圣殿塔盾"];
        this.m.Description = "铭刻不灭祝圣祷文的名匠圣盾，哪怕面对狂暴重击亦稳若磐石。";
        this.m.AddGenericSkill = true;
        this.m.ShowOnCharacter = true;
        this.m.Value = 5400;
        this.m.MeleeDefense = 27;
        this.m.RangedDefense = 28;
        this.m.StaminaModifier = -18;
        this.m.Condition = 102;
        this.m.ConditionMax = 102;
        this.randomizeValues();
    }

    function updateVariant()
    {
        this.m.Sprite = "pc_tower_shield";
        this.m.SpriteDamaged = "pc_tower_shield_damaged";
        this.m.ShieldDecal = "shield_kite_01_destroyed";
        this.m.IconLarge = "pale/pc_tower_shield_140.png";
        this.m.Icon = "pale/pc_tower_shield_70.png";
    }

    function onEquip()
    {
        this.named_shield.onEquip();
        this.addSkill(::new("scripts/skills/actives/shieldwall"));
        this.addSkill(::new("scripts/skills/actives/knock_back"));
    }

    function getTooltip()
    {
        local ret = this.named_shield.getTooltip();
        return ::PaleSovereign.appendConsecratedTooltip(this, ret, this.m.PaleBraveryBonus, null);
    }

    function onUpdateProperties( _properties )
    {
        this.named_shield.onUpdateProperties(_properties);
        _properties.Bravery += this.m.PaleBraveryBonus;
    }

    function onBeforeDamageReceived( _attacker, _skill, _hitInfo, _properties )
    {
        this.named_shield.onBeforeDamageReceived(_attacker, _skill, _hitInfo, _properties);
        ::PaleSovereign.applyDesecratedHolyPenalty(this, _skill, _properties);
    }

    function onPaleDesecrate()
    {
        this.m.PaleBraveryBonus = ::Math.floor(this.m.PaleBraveryBonus / 2);
    }

    function onSerialize( _out )
    {
        this.named_shield.onSerialize(_out);
        _out.writeU8(this.m.IsPaleDesecrated ? 1 : 0);
    }

    function onDeserialize( _in )
    {
        this.named_shield.onDeserialize(_in);
        if (_in.readU8() != 0)
        {
            this.m.IsPaleDesecrated = true;
            this.m.IsPaleCrusaderConsecrated = false;
            this.onPaleDesecrate();
        }
    }
});
