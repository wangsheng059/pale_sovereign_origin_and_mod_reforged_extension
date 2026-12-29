this.fh_wyvern_egg <- ::inherit("scripts/items/item",{
    m={},
    function create()
    {
        this.item.create();
        this.m.ID="misc.fh_wyvern_egg";this.m.Name="飞龙蛋";
        this.m.Description="灰绿的硬壳封住了浓稠的毒液。这是一件炼金材料，不能直接孵化为坐骑。";
        this.m.SlotType=::Const.ItemSlot.None;
        this.m.ItemType=::Const.Items.ItemType.Misc | ::Const.Items.ItemType.Crafting;
        this.m.Value=1500;this.m.IsDroppedAsLoot=true;
        this.m.Icon="misc/fh_wyvern_egg.png";this.m.IconLarge=this.m.Icon;
    }
    function getTooltip()
    {
        return [{id=1,type="title",text=this.getName()},{id=2,type="description",text=this.getDescription()},
            {id=3,type="image",image=this.getIcon()},{id=66,type="text",text=this.getValueString()}];
    }
});
