this.rock_unhold_core <- ::inherit("scripts/items/item",{
    m={},
    function create()
    {
        this.item.create();
        this.m.ID="misc.rock_unhold_core";this.m.Name="结晶巨魔岩核";
        this.m.Description="重锤敲下的结晶岩壳，剥制师能将它磨成厚重的护甲衬板。";
        this.m.SlotType=::Const.ItemSlot.None;
        this.m.ItemType=::Const.Items.ItemType.Misc | ::Const.Items.ItemType.Crafting;
        this.m.Value=950;this.m.IsDroppedAsLoot=true;
        this.m.Icon="misc/rock_unhold_core.png";this.m.IconLarge=this.m.Icon;
    }
    function getTooltip()
    {
        return [{id=1,type="title",text=this.getName()},{id=2,type="description",text=this.getDescription()},
            {id=3,type="image",image=this.getIcon()},{id=66,type="text",text=this.getValueString()}];
    }
});
