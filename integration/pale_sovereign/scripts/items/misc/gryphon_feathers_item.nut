// Gryphon crafting material
this.gryphon_feathers_item <- ::inherit("scripts/items/item", {
    m = {},

    function create()
    {
        this.item.create();
        this.m.ID = "misc.gryphon_feathers";
        this.m.Name = "狮鹫羽翼";
        this.m.Description = "成束的狮鹫主翼飞羽与金褐颈羽，羽轴粗如箭杆且带有凌厉风压，在王室骑士与制甲名匠眼中价值千金。";
        this.m.Icon = "misc/gryphon_feathers.png";
        this.m.SlotType = ::Const.ItemSlot.None;
        this.m.ItemType = ::Const.Items.ItemType.Misc | ::Const.Items.ItemType.Crafting;
        this.m.IsDroppedAsLoot = true;
        this.m.Value = 1450;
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
