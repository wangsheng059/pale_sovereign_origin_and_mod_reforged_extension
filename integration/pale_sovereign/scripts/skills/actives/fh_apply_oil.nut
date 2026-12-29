this.fh_apply_oil <- ::inherit("scripts/skills/skill",{
    m={Index=-1,Hand=0,Choice=0},
    function create()
    {
        this.m.ID="actives.fh_apply_oil";this.m.Name="涂抹油膏";
        this.m.Type=::Const.SkillType.Active; this.m.Order=::Const.SkillOrder.NonTargeted;
        this.m.IsActive=true;this.m.IsStacking=true;this.m.IsAttack=false;
        this.m.IsTargeted=false;this.m.IsUsingHitchance=false;this.m.IsSerialized=false;
        this.m.MinRange=0;this.m.MaxRange=0;
        this.m.ActionPointCost=3;this.m.FatigueCost=5;
    }
    function setup(item,hand,choice)
    {
        this.setItem(item);
        this.m.Index=item.m.Index;this.m.Hand=hand;this.m.Choice=choice;
        this.m.ID+="_"+item.m.Key+"_"+hand+"_"+choice;
        this.m.Name=item.getName()+" · "+(hand==::Const.ItemSlot.Mainhand?"主手":"副手");
        this.m.Icon="skills/fh_oil_"+item.m.Key+".png";
        this.m.IconDisabled="skills/fh_oil_"+item.m.Key+"_sw.png";
        this.m.Description=item.getDescription();
    }
    function proposal()
    {
        if (this.getContainer()==null || !::Elemental.enabled() || this.m.Index<0 || this.m.Item==null || ::MSU.isNull(this.m.Item)) return null;
        local a=this.getContainer().getActor(), e=::Elemental, w=e.equipped(a,this.m.Hand);
        if (w==null || !w.isItemType(::Const.Items.ItemType.Weapon)) return null;
        local list=e.fixedChannels(w,a,false), replace=0, same=false;
        foreach (x in list) if (x.Col==this.m.Index+2) same=true;
        if (list.len()==2 && !same) replace=list[this.m.Choice].Col;
        else if (this.m.Choice!=0) return null;
        local fl=e.storeGetFlags(w);
        if (e.flag(fl,"PaleOilUses")>=5 && e.flag(fl,"PaleOil")==this.m.Index+1 && e.flag(fl,"PaleOilReplace")==replace) return null;
        return e.canOil(w,this.m.Index,replace)?{Weapon=w,Replace=replace}:null;
    }
    function isHidden() {return this.proposal()==null;}
    function isUsable() {return this.proposal()!=null && this.skill.isUsable();}
    function getName()
    {
        local p=this.proposal();
        return this.m.Name+(p!=null && p.Replace>0?" · 临时覆盖"+::Elemental.Names[p.Replace]:"");
    }
    function getTooltip()
    {
        local ret=this.getDefaultUtilityTooltip(), p=this.proposal();
        if (p!=null) ret.push({id=32,type="text",icon="ui/icons/special.png",text="目标为"+p.Weapon.getName()+"。"+(p.Replace?"涂层耗尽或战斗结束时恢复"+::Elemental.Names[p.Replace]+"。":"同系只采用数值较强的一份。")});
        return ret;
    }
    function onVerifyTarget(origin,target){return origin!=null && target!=null && origin.ID==target.ID;}
    function onUse(a,tile)
    {
        local p=this.proposal(), item=this.m.Item;
        if (p==null || item==null || ::MSU.isNull(item)) return false;
        if (typeof item=="instance") item=item.get();
        if (item==null || item.getContainer()==null || !::MSU.isEqual(item.getContainer(),a.getItems())) return false;
        if (!::Elemental.coat(p.Weapon,this.m.Index,p.Replace)) return false;
        a.getItems().removeFromBag(item);
        a.getSkills().update();
        return true;
    }
});
