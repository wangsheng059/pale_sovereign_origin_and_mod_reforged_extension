// Flamewing Wyvern Boss trophy material
this.flamewing_wyvern_remains_item <- ::inherit("scripts/items/item", {
    m = {},

    function create()
    {
        this.item.create();
        this.m.ID = "misc.flamewing_wyvern_remains";
        this.m.Name = "炎翼龙骸";
        this.m.Description = "黑色金字塔熔火饲育的炎翼双足飞龙死后余温不散的焦红胸骨与赤鳞甲片，敲击时发出金铁般的轰鸣，唯有一流名匠方能锻成防火重盾。";
        this.m.Icon = "misc/flamewing_wyvern_remains.png";
        this.m.SlotType = ::Const.ItemSlot.None;
        this.m.ItemType = ::Const.Items.ItemType.Misc | ::Const.Items.ItemType.Crafting;
        this.m.IsDroppedAsLoot = true;
        this.m.Value = 4000;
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
