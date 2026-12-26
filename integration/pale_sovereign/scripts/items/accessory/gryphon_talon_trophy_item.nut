// Taxidermist Accessory #8: (+6 Resolve, +5 hit & +10% damage vs Airborne targets)
this.gryphon_talon_trophy_item <- ::inherit("scripts/items/accessory/accessory", {
    m = {},

    function create()
    {
        this.accessory.create();
        this.m.ID = "accessory.gryphon_talon_trophy";
        this.m.Name = "狮鹫猎空爪坠";
        this.m.Description = "以皮绳串联狮鹫弯爪与巨鹰飞羽制成的猎空者战利挂饰。佩戴者在仰射或迎击盘旋高空的猎物时眼神格外沉着凶狠。";
        this.m.SlotType = ::Const.ItemSlot.Accessory;
        this.m.IsDroppedAsLoot = true;
        this.m.ShowOnCharacter = false;
        this.m.Value = 2000;
        this.m.StaminaModifier = 0;
        this.m.Variant = ::Math.rand(1, 4);
        this.updateVariant();
    }

    function updateVariant()
    {
        local v = this.m.Variant < 10 ? "0" + this.m.Variant : "" + this.m.Variant;
        this.m.IconLarge = "";
        this.m.Icon = "accessory/gryphon_talon_trophy_" + v + ".png";
    }

    function getTooltip()
    {
        local result = this.accessory.getTooltip();
        result.push({
            id = 11,
            type = "text",
            icon = "ui/icons/bravery.png",
            text = ::MSU.Text.colorPositive("+6") + " 决心"
        });
        result.push({
            id = 12,
            type = "text",
            icon = "ui/icons/hitchance.png",
            text = "对【升空】目标攻击时命中率 " + ::MSU.Text.colorPositive("+5%") + "，伤害 " + ::MSU.Text.colorPositive("+10%")
        });
        return result;
    }

    function onUpdateProperties( _properties )
    {
        this.accessory.onUpdateProperties(_properties);
        _properties.Bravery += 6;
    }

    function onAnySkillUsed( _skill, _targetEntity, _properties )
    {
        if (_targetEntity == null || ::MSU.isNull(_targetEntity))
            return;
        if ("PaleSovereign" in ::getroottable() && "Flight" in ::PaleSovereign && ::PaleSovereign.Flight.isAirborne(_targetEntity))
        {
            _properties.MeleeSkill += 5;
            _properties.RangedSkill += 5;
            _properties.DamageTotalMult *= 1.10;
        }
    }
});
