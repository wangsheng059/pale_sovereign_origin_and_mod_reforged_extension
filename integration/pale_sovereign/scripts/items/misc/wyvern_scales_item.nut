// Wyvern crafting material
this.wyvern_scales_item <- ::inherit("scripts/items/item", {
    m = {},

    function create()
    {
        this.item.create();
        this.m.ID = "misc.wyvern_scales";
        this.m.Name = "飞龙鳞片";
        this.m.Description = "从双足飞龙脊背与胸腹剥下的厚重角质鳞甲，表面覆有油脂般的抗毒蜡层，质地坚韧却远比钢板轻便。";
        this.m.Icon = "misc/wyvern_scales.png";
        this.m.SlotType = ::Const.ItemSlot.None;
        this.m.ItemType = ::Const.Items.ItemType.Misc | ::Const.Items.ItemType.Crafting;
        this.m.IsDroppedAsLoot = true;
        this.m.Value = 1400;
    }

    function playInventorySound( _eventType )
    {
        ::Sound.play("sounds/combat/armor_leather_impact_03.wav", ::Const.Sound.Volume.Inventory);
    }

    function getSellPriceMult()
    {
        try
        {
            return ::World.State.getCurrentTown().getBeastPartsPriceMult();
        }
        catch (_e)
        {
            return 1.0;
        }
    }

    function getBuyPriceMult()
    {
        try
        {
            return ::World.State.getCurrentTown().getBeastPartsPriceMult();
        }
        catch (_e)
        {
            return 1.0;
        }
    }
});
