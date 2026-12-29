this.mammoth_hide <- ::inherit("scripts/items/item",{
    m={},
    function create()
    {
        this.item.create();
        this.m.ID="misc.mammoth_hide";this.m.Name="猛犸厚绒皮";
        this.m.Description="外层的长毛能挡住雪原硬风，内层短绒可为盔甲保暖。";
        this.m.SlotType=::Const.ItemSlot.None;
        this.m.ItemType=::Const.Items.ItemType.Misc | ::Const.Items.ItemType.Crafting;
        this.m.Value=970;this.m.IsDroppedAsLoot=true;
        this.m.Icon="misc/mammoth_hide.png";this.m.IconLarge=this.m.Icon;
    }
    function getTooltip()
    {
        return [{id=1,type="title",text=this.getName()},{id=2,type="description",text=this.getDescription()},
            {id=3,type="image",image=this.getIcon()},{id=66,type="text",text=this.getValueString()}];
    }
});
