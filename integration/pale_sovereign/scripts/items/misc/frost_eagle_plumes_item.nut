// Frost Eagle crafting material
this.frost_eagle_plumes_item <- ::inherit("scripts/items/item", {
    m = {},

    function create()
    {
        this.item.create();
        this.m.ID = "misc.frost_eagle_plumes";
        this.m.Name = "寒岭巨鹰羽毛";
        this.m.Description = "寒岭巨鹰在雪峰罡风中锤炼出的霜白厚绒与覆羽，即便浸透冰水也滴水不沾，能隔绝刺骨的严寒与阴寒死气。";
        this.m.Icon = "misc/frost_eagle_plumes.png";
        this.m.SlotType = ::Const.ItemSlot.None;
        this.m.ItemType = ::Const.Items.ItemType.Misc | ::Const.Items.ItemType.Crafting;
        this.m.IsDroppedAsLoot = true;
        this.m.Value = 850;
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
