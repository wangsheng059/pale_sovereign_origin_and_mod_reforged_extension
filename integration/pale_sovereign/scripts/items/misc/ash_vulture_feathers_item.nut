// Ash Vulture crafting material
this.ash_vulture_feathers_item <- ::inherit("scripts/items/item", {
    m = {},

    function create()
    {
        this.item.create();
        this.m.ID = "misc.ash_vulture_feathers";
        this.m.Name = "灰烬黑羽";
        this.m.Description = "常年盘旋于焦土火场上的野生腐鹫黑褐翎羽，羽片覆满细密耐火矿灰，火星溅落其上即刻熄灭。";
        this.m.Icon = "misc/ash_vulture_feathers.png";
        this.m.SlotType = ::Const.ItemSlot.None;
        this.m.ItemType = ::Const.Items.ItemType.Misc | ::Const.Items.ItemType.Crafting;
        this.m.IsDroppedAsLoot = true;
        this.m.Value = 500;
    }

    function playInventorySound( _eventType )
    {
        ::Sound.play("sounds/cloth_01.wav", ::Const.Sound.Volume.Inventory);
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
