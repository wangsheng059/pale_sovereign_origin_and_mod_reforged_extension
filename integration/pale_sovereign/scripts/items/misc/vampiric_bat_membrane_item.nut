// Vampiric Bat crafting material
this.vampiric_bat_membrane_item <- ::inherit("scripts/items/item", {
    m = {},

    function create()
    {
        this.item.create();
        this.m.ID = "misc.vampiric_bat_membrane";
        this.m.Name = "血蝠翼膜";
        this.m.Description = "暗红半透明的吸血巨蝠薄韧翼膜，密布饱含死血活性的暗脉，是炼制夜视秘药的核心药材。";
        this.m.Icon = "misc/vampiric_bat_membrane.png";
        this.m.SlotType = ::Const.ItemSlot.None;
        this.m.ItemType = ::Const.Items.ItemType.Misc | ::Const.Items.ItemType.Crafting;
        this.m.IsDroppedAsLoot = true;
        this.m.Value = 450;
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
