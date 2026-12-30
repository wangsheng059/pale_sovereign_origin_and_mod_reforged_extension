this.fh_apply_oil <- ::inherit("scripts/skills/skill",{
    m={Index=-1,Hand=0,ReplaceCol=0},
    function create()
    {
        this.m.ID="actives.fh_apply_oil";this.m.Name="涂抹油膏";
        this.m.Type=::Const.SkillType.Active; this.m.Order=::Const.SkillOrder.NonTargeted;
        this.m.IsActive=true;this.m.IsStacking=true;this.m.IsAttack=false;
        this.m.IsTargeted=false;this.m.IsUsingHitchance=false;this.m.IsSerialized=false;
        this.m.MinRange=0;this.m.MaxRange=0;
        this.m.ActionPointCost=3;this.m.FatigueCost=5;
    }
    function setup(item,hand,replaceCol=0)
    {
        this.setItem(item);
        this.m.Index=item.m.Index;this.m.Hand=hand;this.m.ReplaceCol=replaceCol;
        local slotTag=hand==::Const.ItemSlot.Mainhand ? "main" : "off";
        local repTag=replaceCol>=2 ? ::Elemental.Keys[replaceCol].tolower() : "0";
        this.m.ID="actives.fh_apply_oil_"+item.m.Key+"_"+slotTag+"_"+repTag;
        this.m.Order=::Const.SkillOrder.NonTargeted+(hand==::Const.ItemSlot.Mainhand ? 0 : 10)+replaceCol;
        this.m.Name=item.getName()+"（"+(hand==::Const.ItemSlot.Mainhand?"主手":"副手")+(replaceCol>=2?" · 替"+::Elemental.Names[replaceCol]:"")+"）";
        this.m.Icon="skills/fh_oil_"+item.m.Key+".png";
        this.m.IconDisabled="skills/fh_oil_"+item.m.Key+"_sw.png";
        this.m.Description=item.getDescription();
    }
    function proposal()
    {
        if (this.getContainer()==null || !::Elemental.enabled() || this.m.Index<0 || this.m.Item==null || ::MSU.isNull(this.m.Item)) return null;
        local a=this.getContainer().getActor(), e=::Elemental, w=e.equipped(a,this.m.Hand);
        if (w==null || !w.isItemType(::Const.Items.ItemType.Weapon)) return null;
        local list=e.fixedChannels(w,a,false), same=false, hasReplace=false;
        foreach (x in list)
        {
            if (x.Col==this.m.Index+2) same=true;
            if (this.m.ReplaceCol>=2 && x.Col==this.m.ReplaceCol) hasReplace=true;
        }
        if (this.m.ReplaceCol>=2)
        {
            if (list.len()<2 || same || !hasReplace) return null;
        }
        else if (list.len()>=2 && !same) return null;
        local fl=e.storeGetFlags(w);
        if (e.flag(fl,"PaleOilUses")>=5 && e.flag(fl,"PaleOil")==this.m.Index+1 && e.flag(fl,"PaleOilReplace")==this.m.ReplaceCol) return null;
        return e.canOil(w,this.m.Index,this.m.ReplaceCol) ? {Weapon=w,Replace=this.m.ReplaceCol,Channels=list} : null;
    }
    function isHidden()
    {
        if (this.isGarbage() || this.proposal()==null) return true;
        local c=this.getContainer();
        if (c!=null && !::MSU.isNull(c))
        {
            // Never call getAllSkillsOfType() here: vanilla getAllSkillsOfType() invokes !skill.isHidden(), causing infinite mutual recursion.
            foreach (sk in c.getAllSkillsByID(this.m.ID))
            {
                if (sk==this) break;
                if (sk.proposal()!=null) return true;
            }
        }
        return false;
    }
    function isUsable() {return this.proposal()!=null && this.skill.isUsable();}
    function getName()
    {
        return this.m.Name;
    }
    function getTooltip()
    {
        local ret=this.getDefaultUtilityTooltip(), p=this.proposal();
        if (p!=null)
        {
            local e=::Elemental, d=e.oilPart(this.m.Index), slotName=this.m.Hand==::Const.ItemSlot.Mainhand?"主手":"副手";
            local wName=p.Weapon.getName();
            if ("PaleSovereign" in ::getroottable() && "stripBBCodeSimple" in ::PaleSovereign) wName=::PaleSovereign.stripBBCodeSimple(wName);
            local curText="";
            foreach (idx,ch in p.Channels)
                curText+=(idx==0?"":"、")+e.Names[ch.Col]+" "+(ch.Lo==ch.Hi?""+ch.Lo:ch.Lo+"–"+ch.Hi);
            ret.push({id=31,type="text",icon="ui/icons/special.png",text="目标："+slotName+" · "+wName+(curText!=""?"（当前："+curText+"）":"（当前无固定元素）")+"。"});
            if (p.Replace>=2)
            {
                local keep="";
                foreach (ch in p.Channels) if (ch.Col!=p.Replace) keep+=(keep==""?"":"、")+e.Names[ch.Col];
                ret.push({id=32,type="text",icon="ui/fh/resist/"+e.Keys[p.Replace].tolower()+".png",text="临时覆盖【"+e.Names[p.Replace]+"】→【"+e.Names[d.Col]+" "+d.Lo+"–"+d.Hi+"】"+(keep!=""?"，保留【"+keep+"】":"")+"。涂层耗尽或战后恢复"+e.Names[p.Replace]+"。"});
            }
            else
            {
                ret.push({id=32,type="text",icon="ui/fh/resist/"+e.Keys[d.Col].tolower()+".png",text="涂抹【"+e.Names[d.Col]+" "+d.Lo+"–"+d.Hi+"】"+(d.Undead>0?"（对亡灵另加 "+d.Undead+"）":"")+"，维持 5 次命中，同系只取较强一份。"});
            }
        }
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
        local slotName=this.m.Hand==::Const.ItemSlot.Mainhand?"主手":"副手";
        local oilName=item.getName();
        a.getItems().removeFromBag(item);
        a.getSkills().update();
        if (::Tactical.isActive())
            ::Tactical.EventLog.log(::Const.UI.getColorizedEntityName(a)+" 将"+oilName+"涂抹在"+slotName+"武器上"+(p.Replace>=2?"（临时覆盖"+::Elemental.Names[p.Replace]+"）":"")+"。");
        return true;
    }
});
