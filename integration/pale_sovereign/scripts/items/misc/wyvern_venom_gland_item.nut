// Wyvern crafting material
this.wyvern_venom_gland_item <- ::inherit("scripts/items/item", {
    m = {},

    function create()
    {
        this.item.create();
        this.m.ID = "misc.wyvern_venom_gland";
        this.m.Name = "飞龙毒腺";
        this.m.Description = "双足飞龙颔下与尾根取出的肿胀毒囊，隔着厚韧囊皮仍能闻到刺鼻腥苦。老练的剥制师能将其熬成见血封喉的飞龙剧毒涂膏。";
        this.m.Icon = "misc/wyvern_venom_gland.png";
        this.m.SlotType = ::Const.ItemSlot.None;
        this.m.ItemType = ::Const.Items.ItemType.Misc | ::Const.Items.ItemType.Crafting;
        this.m.IsDroppedAsLoot = true;
        this.m.Value = 1150;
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
