this.fh_weapon_oil <- ::inherit("scripts/items/item",{
    m={Index=-1,Key=""},
    function setup(key,i)
    {
        this.item.create();
        this.m.Index=i;
        this.m.Key=key;
        this.m.ID="misc.fh_oil_"+key;
        this.m.Name=::Elemental.OilNames[i];
        this.m.SlotType=::Const.ItemSlot.Bag;
        this.m.ItemType=::Const.Items.ItemType.Misc;
        this.m.IsAllowedInBag=true;this.m.IsDroppedAsLoot=true;this.m.Value=280;
        this.m.Icon="misc/fh_oil_"+key+".png";
        this.m.IconLarge=this.m.Icon;
        this.m.Description="将它放进背包，可在战斗中涂在手中武器上。最多维持五次命中，战斗结束失效。";
    }
    function getTooltip()
    {
        local d=::Elemental.oilPart(this.m.Index);
        return [{id=1,type="title",text=this.getName()},{id=2,type="description",text=this.getDescription()},
            {id=3,type="image",image=this.getIcon()},{id=66,type="text",text=this.getValueString()},
            {id=9,type="text",icon="ui/icons/special.png",text=d.Lo+"–"+d.Hi+" 点"+::Elemental.Names[d.Col]+"伤害"+(d.Undead>0?"，对亡灵另加 "+d.Undead+" 点":"")+"。"},
            {id=10,type="text",icon="ui/icons/special.png",text="未命中、仅盾牌格挡不计次。同一行动多击只扣一次。双持或双系武器可按角标区分主/副手与临时覆盖的元素，同系已更强时无需涂抹。"}];
    }
    function onPutIntoBag()
    {
        this.item.onPutIntoBag();
        if (!::Elemental.enabled()) return;
        foreach (hand in [::Const.ItemSlot.Mainhand,::Const.ItemSlot.Offhand])
        {
            local direct=::new("scripts/skills/actives/fh_apply_oil");
            direct.setup(this,hand,0);
            this.addSkill(direct);
            for (local col=2;col<8;++col)
            {
                if (col==this.m.Index+2) continue;
                local alt=::new("scripts/skills/actives/fh_apply_oil");
                alt.setup(this,hand,col);
                this.addSkill(alt);
            }
        }
    }
    function playInventorySound(type) { this.Sound.play("sounds/inventory/potion_pickup_01.wav",::Const.Sound.Volume.Inventory); }
});
