this.mammoth_tusk <- ::inherit("scripts/items/item",{
    m={},
    function create()
    {
        this.item.create();
        this.m.ID="misc.mammoth_tusk";this.m.Name="冻原猛犸象牙";
        this.m.Description="一圈圈生长纹在断口聚拢。剥制师能把它锯成护肩，魂炉也能用它铸造骸骨猛犸。";
        this.m.SlotType=::Const.ItemSlot.None;
        this.m.ItemType=::Const.Items.ItemType.Misc | ::Const.Items.ItemType.Crafting;
        this.m.Value=1100;this.m.IsDroppedAsLoot=true;
        this.m.Icon="misc/mammoth_tusk.png";this.m.IconLarge=this.m.Icon;
    }
    function getTooltip()
    {
        return [{id=1,type="title",text=this.getName()},{id=2,type="description",text=this.getDescription()},
            {id=3,type="image",image=this.getIcon()},{id=66,type="text",text=this.getValueString()}];
    }
});
