this.orc_black_iron_ingot <- ::inherit("scripts/items/item",{
    m={},
    function create()
    {
        this.item.create();
        this.m.ID="misc.orc_black_iron_ingot";this.m.Name="黑铁粗铸锭";
        this.m.Description="可在城镇铁匠铺、北地换物场或古堡锻台改装一件兽人武器。";
        this.m.SlotType=::Const.ItemSlot.None;
        this.m.ItemType=::Const.Items.ItemType.Misc | ::Const.Items.ItemType.Crafting;
        this.m.Value=1200;this.m.IsDroppedAsLoot=true;
        this.m.Icon="misc/orc_black_iron_ingot.png";this.m.IconLarge=this.m.Icon;
    }
    function getTooltip()
    {
        return [{id=1,type="title",text=this.getName()},{id=2,type="description",text=this.getDescription()},
            {id=3,type="image",image=this.getIcon()},{id=66,type="text",text=this.getValueString()}];
    }
});
