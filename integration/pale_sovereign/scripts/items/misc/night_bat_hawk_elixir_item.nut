// Taxidermist Consumable #11: (1 battle: ignore night penalty, +1 Vision, +5 RangedSkill; non-stacking with Night Owl Elixir)
this.night_bat_hawk_elixir_item <- ::inherit("scripts/items/item", {
    m = {},

    function create()
    {
        this.item.create();
        this.m.ID = "misc.night_bat_hawk_elixir";
        this.m.Name = "夜蝠鹰眼药水";
        this.m.Description = "以吸血巨蝠薄翼暗脉与巨鹰羽髓萃取调配的猩红秘药。饮下后双目在暗夜中锐利如鹰，效果持续至下一场战斗结束，与夜视药水不可叠加。";
        this.m.SlotType = ::Const.ItemSlot.None;
        this.m.ItemType = ::Const.Items.ItemType.Usable;
        this.m.IsDroppedAsLoot = true;
        this.m.IsAllowedInBag = false;
        this.m.IsUsable = true;
        this.m.IconLarge = "";
        this.m.Icon = "consumables/night_bat_hawk_elixir.png";
        this.m.Value = 700;
    }

    function getTooltip()
    {
        local ret = this.item.getTooltip();
        local effect = ::new("scripts/skills/effects/pale_night_bat_hawk_effect");
        ret.extend(effect.getTooltip().slice(2));
        ret.push({
            id = 65,
            type = "text",
            text = "右键单击或拖动到当前选定的角色上进行饮用。此物品会在使用过程中消耗掉。"
        });
        ret.push({
            id = 66,
            type = "hint",
            icon = "ui/tooltips/warning.png",
            text = "过度使用可能导致疾病"
        });
        return ret;
    }

    function playInventorySound( _eventType )
    {
        ::Sound.play("sounds/bottle_01.wav", ::Const.Sound.Volume.Inventory);
    }

    function onUse( _actor, _item = null )
    {
        ::Sound.play("sounds/combat/drink_0" + ::Math.rand(1, 3) + ".wav", ::Const.Sound.Volume.Inventory);
        _actor.getSkills().removeByID("effects.night_vision");
        _actor.getSkills().removeByID("effects.pale_night_bat_hawk");
        _actor.getSkills().add(::new("scripts/skills/effects/pale_night_bat_hawk_effect"));
        ::Const.Tactical.Common.checkDrugEffect(_actor);
        return true;
    }
});
