// Gryphon crafting material
this.gryphon_talons_item <- ::inherit("scripts/items/item", {
    m = {},

    function create()
    {
        this.item.create();
        this.m.ID = "misc.gryphon_talons";
        this.m.Name = "狮鹫利爪";
        this.m.Description = "弯曲如钢钩的狮鹫前爪，足以在高空俯冲时撕裂铁甲。将其悬挂腰间既是猎空者的荣耀，也能震慑心神。";
        this.m.Icon = "misc/gryphon_talons.png";
        this.m.SlotType = ::Const.ItemSlot.None;
        this.m.ItemType = ::Const.Items.ItemType.Misc | ::Const.Items.ItemType.Crafting;
        this.m.IsDroppedAsLoot = true;
        this.m.Value = 1200;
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
