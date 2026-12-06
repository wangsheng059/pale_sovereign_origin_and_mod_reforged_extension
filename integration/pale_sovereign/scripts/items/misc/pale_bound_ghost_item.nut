// Bound Ghost Casket ("封魂灵匣（无根幽魂）"): drops from normal wild camps at camp named-item chance.
// Right-click in stash to recruit a Level 1 permanent Unrooted Ghost.
this.pale_bound_ghost_item <- ::inherit("scripts/items/item", {
    m = {},

    function create()
    {
        this.item.create();
        this.m.ID = "misc.pale_bound_ghost";
        this.m.Name = "封魂灵匣（无根幽魂）";
        this.m.Description = "一只以古铜符箍紧锁的苍白灵匣，缝隙里不断渗出微凉的幽雾。里面封着一缕尚未散尽、却仍握得住兵刃的无根幽魂。在仓库中右键使用可将其收编为 1 级常驻「无根幽魂」，也可在商店出售。";
        this.m.Icon = "pale/bound_ghost.png";
        this.m.IconLarge = "pale/bound_ghost.png";
        this.m.SlotType = ::Const.ItemSlot.None;
        this.m.ItemType = ::Const.Items.ItemType.Usable;
        this.m.IsUsable = true;
        this.m.IsAllowedInBag = false;
        this.m.IsDroppedAsLoot = false;
        this.m.Value = 250;
    }

    function getSellPrice()
    {
        return 250;
    }

    function getTooltip()
    {
        return [
            { id = 1, type = "title", text = this.getName() },
            { id = 2, type = "description", text = this.getDescription() },
            { id = 66, type = "text", text = this.getValueString() },
            { id = 3, type = "image", image = this.getIcon() },
            { id = 65, type = "text", icon = "ui/icons/special.png", text = "右键使用：收编 1 名常驻「无根幽魂」（需要名册空位；可握武器、禁穿护甲与副手）" }
        ];
    }

    function onUse( _actor, _item = null )
    {
        return ::PaleSovereign.recruitBoundGhost(this);
    }
});
