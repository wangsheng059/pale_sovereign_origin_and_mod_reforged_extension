local E=::Elemental;
E.HolyWeapons <- {};
foreach (x in [["sword",10,14,4],["mace",10,14,4],["warhammer",10,14,4],["flail",10,14,4],
    ["monk_staff",9,13,4],["censer_staff",9,13,4],["greatsword",15,21,6],["great_hammer",15,21,6],
    ["lance",12,17,5],["crossbow",12,16,5],["inquisitor_crossbow",14,19,6]])
{
    E.HolyWeapons["weapon.pale_crusader_"+x[0]] <- [x[1],x[2],x[3]];
    E.HolyWeapons["weapon.named_pale_crusader_"+x[0]] <- [x[1]+3,x[2]+3,x[3]];
}
E.HolyWeapons["weapon.pale_crusader_high_censer_staff"] <- [13,17,5];
E.HolyWeapons["weapon.pale_crusader_dawnstar_sword"] <- [20,26,8];
E.HolyWeapons["weapon.pale_crusader_judgement_crossbow"] <- [18,24,8];
E.HolyWeapons["weapon.pale_crusader_radiant_scepter"] <- [17,23,7];
E.Relics <- {
    ["weapon.pale_fh_khan_cleaver"]=["Ice",14,22], ["weapon.pale_fh_bloodfang_cleaver"]=["Acid",10,15],
    ["weapon.pale_fh_mirefang_axe"]=["Acid",10,16], ["weapon.pale_fh_conqueror_blade"]=["Necro",12,18],
    ["weapon.pale_ancient_nether_polearm"]=["Necro",14,22]
};
E.OilNames <- ["烈焰火油膏","寒羽冰霜膏","雷霆矿石淬粉","飞龙强酸涂膏","祝圣圣油","冥霜死灵骨油"];
E.OilBounds <- [[6,10,0],[5,9,0],[5,9,0],[8,12,0],[6,10,4],[5,9,0]];
E.Oiled <- [];
E.part <- function(school,lo,hi,source,vs=0,stack=true,pct=-1)
{
    return {School=school,Col=this.Keys.find(school),Lo=lo,Hi=hi,Source=source,Undead=vs,Stack=stack,Armor=pct};
};
E.better <- function(p,q)
{
    return p.Lo+p.Hi > q.Lo+q.Hi || (p.Lo+p.Hi == q.Lo+q.Hi && p.Lo>q.Lo);
};
E.mergePart <- function(parts,p,limit=2)
{
    foreach (i,q in parts)
        if (p.Col==q.Col)
        {
            if (!this.better(p,q)) return false;
            parts[i]=p;
            return true;
        }
    if (parts.len()>=limit) return false;
    parts.push(p);
    return true;
};
E.flag <- function(f,k,def=0) { return f!=null && f.has(k) ? f.getAsInt(k) : def; };
E.fixedChannels <- function(it,actor=null,oil=true)
{
    local parts=[];
    if (!this.valid(it) || !this.enabled()) return parts;
    local id=it.getID(), f=this.storeGetFlags(it);
    if (id in this.HolyWeapons && "isConsecratedItem" in ::PaleSovereign && ::PaleSovereign.isConsecratedItem(it))
    {
        local t=this.HolyWeapons[id];
        parts.push(this.part("Holy",t[0],t[1],"祝圣",t[2]));
    }
    if (id in this.Relics)
    {
        local t=this.Relics[id];
        parts.push(this.part(t[0],t[1],t[2],"传奇"));
    }
    foreach (k in this.Schools)
    {
        local prefix="Elem_"+k, val=this.flag(f,prefix+"Dmg");
        local lo=this.flag(f,prefix+"Min",val), hi=this.flag(f,prefix+"Max",val);
        if (hi>0) this.mergePart(parts,this.part(k,lo,hi,"淬炼"));
    }
    local r=::BBFusion.field(it,"BBF",null);
    if (r!=null && r.Kind=="weapon")
        foreach(k in this.Schools)
        {
            local v=::BBFusion.value(r.Stats,"ELEM_"+k.toupper());
            if (v>0) this.mergePart(parts,this.part(k,v,v,"词条"));
        }
    if (oil && this.flag(f,"PaleOilUses")>0)
    {
        local idx=this.flag(f,"PaleOil")-1, replace=this.flag(f,"PaleOilReplace");
        if (replace>0) for(local j=parts.len()-1;j>=0;--j) if (parts[j].Col==replace) parts.remove(j);
        if (idx>=0 && idx<6) this.mergePart(parts,this.oilPart(idx));
    }
    return parts;
};
E.oilPart <- function(i)
{
    local t=this.OilBounds[i];
    return this.part(this.Schools[i],t[0],t[1],this.OilNames[i],t[2]);
};
E.canOil <- function(it,i,replace=0)
{
    if (!this.enabled() || !this.valid(it) || i<0 || i>=6 || !it.isItemType(::Const.Items.ItemType.Weapon)) return false;
    local parts=this.fixedChannels(it,null,false), p=this.oilPart(i), replaced=false;
    foreach (q in parts)
    {
        if (p.Col==q.Col) return this.better(p,q) && !replace;
        if (q.Col==replace) replaced=true;
    }
    return parts.len()<2 ? !replace : replaced;
};
E.coat <- function(it,i,replace=0)
{
    if (!this.canOil(it,i,replace)) return false;
    local f=this.storeEnsureFlags(it);
    if (f==null) return false;
    f.set("PaleOil",i+1); f.set("PaleOilReplace",replace); f.set("PaleOilUses",5);
    this.Oiled.push(it.weakref());
    return true;
};
E.clearOil <- function(it)
{
    local f=this.storeGetFlags(it);
    if (f!=null) foreach (k in ["PaleOil","PaleOilUses","PaleOilReplace"]) if (f.has(k)) f.remove(k);
};
E.temper <- function(it,school,lo,hi)
{
    if (!this.enabled() || this.Schools.find(school)==null || hi<lo || lo<=0) return false;
    local list=this.fixedChannels(it,null,false);
    if (!this.mergePart(list,this.part(school,lo,hi,"淬炼"))) return false;
    local f=this.storeEnsureFlags(it);
    if (f==null) return false;
    f.set("Elem_"+school+"Min",lo); f.set("Elem_"+school+"Max",hi);
    return true;
};
E.rollNamed <- function(it)
{
    if (!this.enabled() || !it.isItemType(::Const.Items.ItemType.Named) || this.flag(this.storeGetFlags(it),"Elem_WeaponRolled")) return;
    local f=this.storeEnsureFlags(it);
    if (f==null) return;
    f.set("Elem_WeaponRolled",1);
    if (::Math.rand(1,100)>10) return;
    local i=::Math.rand(0,5), two=it.isItemType(::Const.Items.ItemType.TwoHanded);
    if (this.temper(it,this.Schools[i],two ? 4 : 3,two ? 6 : 5)) f.set("Elem_PrimaryType",this.Schools[i]);
};
E.getWeaponElementalData <- function(it)
{
    return {Damages=this.fixedChannels(it)};
};
E.setWeaponElementalData <- function(it,values)
{
    local f=this.storeEnsureFlags(it);
    foreach (k in this.Schools)
    {
        foreach (suffix in ["Min","Max","Dmg"]) if (f.has("Elem_"+k+suffix)) f.remove("Elem_"+k+suffix);
        if (k in values && values[k]>0) this.temper(it,k,values[k],values[k]);
    }
};
E.hitWeapon <- function(a,sk)
{
    if (!this.valid(a) || !this.valid(sk) || !sk.isAttack()) return null;
    local it=null;
    try { if (!sk.m.IsWeaponSkill) return null; it=sk.getItem(); } catch (e) { return null; }
    if (!this.valid(it) && sk.getID()=="actives.pale_crusader_holy_smite") it=this.equipped(a,::Const.ItemSlot.Mainhand);
    if (!this.valid(it) || !it.isItemType(::Const.Items.ItemType.Weapon)) return null;
    foreach (slot in [::Const.ItemSlot.Mainhand,::Const.ItemSlot.Offhand])
    {
        local worn=this.equipped(a,slot);
        if (worn!=null && ::MSU.isEqual(worn,it)) return worn;
    }
    return null;
};
E.itemTooltip <- function(it,tt)
{
    if (!this.enabled()) return;
    local r=::BBFusion.field(it,"BBF",null);
    if (r!=null)
        foreach (i,k in this.Keys)
        {
            local v=::BBFusion.value(r.Stats,"RES_"+k.toupper());
            if (v) tt.push({id=9100+i,type="text",icon="ui/fh/resist/"+k.tolower()+".png",text=this.Names[i]+"抗性 "+::MSU.Text.colorNegative("+"+v+"%")});
        }
    if (!it.isItemType(::Const.Items.ItemType.Weapon))
    {
        local cons=this.consecration(it);
        if (cons!=null)
            foreach (i,k in [6,7,1]) if (cons[i]>0)
                tt.push({id=9200+k,type="text",icon="ui/fh/resist/"+this.Keys[k].tolower()+".png",text=this.Names[k]+"抗性 +"+cons[i]+"%"+(k==7?"（祝圣防具合计最多 +25%）":"")});
        if (it.getSlotType()==::Const.ItemSlot.Body && this.metalArmor(it))
            tt.push({id=9210,type="text",icon="ui/fh/resist/thunder.png",text="金属重甲，雷电抗性 −15%"});
        return;
    }
    local pos=tt.len();
    foreach (i,line in tt)
        if (("icon" in line && line.icon!=null && line.icon.find("regular_damage")!=null) || ("id" in line && line.id==64)) { pos=i+1; break; }
    foreach (p in this.fixedChannels(it))
    {
        local bounds=p.Lo==p.Hi ? ""+p.Lo : p.Lo+"–"+p.Hi;
        local isAffix=p.Source=="词条";
        local amount=isAffix ? ::MSU.Text.colorNegative("+"+bounds) : "+"+bounds;
        local sourceTag=isAffix ? "" : "（"+p.Source+"）";
        local label=this.Names[p.Col]+"附伤 "+amount+sourceTag+(p.Undead ? "，对亡灵另加 "+p.Undead : "");
        tt.insert(pos++,{id=9120+p.Col,type="text",icon="ui/fh/resist/"+p.School.tolower()+".png",text=label});
    }
    local uses=this.flag(this.storeGetFlags(it),"PaleOilUses");
    if (uses) tt.insert(pos,{id=9140,type="text",text="油膏剩余 "+uses+" 次，本场战斗有效。"});
};
