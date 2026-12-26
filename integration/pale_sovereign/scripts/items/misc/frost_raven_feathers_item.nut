// Draugr Frost Raven crafting material
this.frost_raven_feathers_item <- ::inherit("scripts/items/item", {
    m = {},

    function create()
    {
        this.item.create();
        this.m.ID = "misc.frost_raven_feathers";
        this.m.Name = "寒鸦骨羽";
        this.m.Description = "霜翼渡鸦躯体上凝结着墓穴白霜的漆黑骨羽，触手冰寒刺骨，可替代地狱犬遗骨调配尸尘罐与沸血补剂。";
        this.m.Icon = "misc/frost_raven_feathers.png";
        this.m.SlotType = ::Const.ItemSlot.None;
        this.m.ItemType = ::Const.Items.ItemType.Misc | ::Const.Items.ItemType.Crafting;
        this.m.IsDroppedAsLoot = true;
        this.m.Value = 380;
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
