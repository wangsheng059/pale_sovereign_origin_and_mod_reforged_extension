this.ancient_obelisk_shard <- ::inherit("scripts/items/item",{
    m={},
    function create()
    {
        this.item.create();
        this.m.ID="misc.ancient_obelisk_shard";this.m.Name="黑石冥金残片";
        this.m.Description="从古代黑石尖碑上剥下的冥金，可在缚魂锻台铸成古帝军备。";
        this.m.SlotType=::Const.ItemSlot.None;
        this.m.ItemType=::Const.Items.ItemType.Misc | ::Const.Items.ItemType.Crafting;
        this.m.Value=1050;this.m.IsDroppedAsLoot=true;
        this.m.Icon="misc/ancient_obelisk_shard.png";this.m.IconLarge=this.m.Icon;
    }
    function getTooltip()
    {
        return [{id=1,type="title",text=this.getName()},{id=2,type="description",text=this.getDescription()},
            {id=3,type="image",image=this.getIcon()},{id=66,type="text",text=this.getValueString()}];
    }
});
