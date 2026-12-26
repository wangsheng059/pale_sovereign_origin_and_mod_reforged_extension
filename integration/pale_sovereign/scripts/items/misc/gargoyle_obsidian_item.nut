// Gargoyle crafting material
this.gargoyle_obsidian_item <- ::inherit("scripts/items/item", {
    m = {},

    function create()
    {
        this.item.create();
        this.m.ID = "misc.gargoyle_obsidian";
        this.m.Name = "石像鬼黑曜片";
        this.m.Description = "石像鬼碎裂后残留的黑曜岩片，内部遍布吸能蜂窝石纹，能将重锤与高处坠落的钝击力道卸散大半。";
        this.m.Icon = "misc/gargoyle_obsidian.png";
        this.m.SlotType = ::Const.ItemSlot.None;
        this.m.ItemType = ::Const.Items.ItemType.Misc | ::Const.Items.ItemType.Crafting;
        this.m.IsDroppedAsLoot = true;
        this.m.Value = 900;
    }

    function playInventorySound( _eventType )
    {
        ::Sound.play("sounds/combat/armor_halfplate_impact_01.wav", ::Const.Sound.Volume.Inventory);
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
