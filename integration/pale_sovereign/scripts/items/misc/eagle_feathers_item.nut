// Giant Eagle crafting material
this.eagle_feathers_item <- ::inherit("scripts/items/item", {
    m = {},

    function create()
    {
        this.item.create();
        this.m.ID = "misc.eagle_feathers";
        this.m.Name = "巨鹰羽毛";
        this.m.Description = "笔直坚挺的山地巨鹰尾羽与初级飞羽，是上佳的破风箭羽与敏锐药引原料。";
        this.m.Icon = "misc/eagle_feathers.png";
        this.m.SlotType = ::Const.ItemSlot.None;
        this.m.ItemType = ::Const.Items.ItemType.Misc | ::Const.Items.ItemType.Crafting;
        this.m.IsDroppedAsLoot = true;
        this.m.Value = 600;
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
