local S=::PaleSovereign,F=S.FH,M=S.Mounts,N=::NorthMod;
F.BarbarianCampAdapter <- {Camps=F.NorthCamps};
F.HubLocationAdapter.BarbarianCampAdapter <- F.BarbarianCampAdapter;
F.BarbarianCampAdapter.canUse <- function(site,relation=15)
{
    return F.northService(site,relation,relation<15);
};
F.BarbarianCampAdapter.open <- function(site)
{
    if (!this.canUse(site,0)) return false;
    return F.openPanel(null,"northCamp","camp",site.getID().tostring());
};
F.NorthGoods <- {
    fur=["猛犸厚绒皮",30,"item","misc/mammoth_hide",460,"MammothHerd",3,5],
    tusk=["冻原猛犸象牙",30,"item","misc/mammoth_tusk",680,"MammothHerd",4,5],
    harness=["冻原兽皮战鞍",30,"armor","mammoth_hide_war_harness",2350,"MammothHerd",6,8],
    barding=["铁棘战象铠",50,"armor","mammoth_iron_spiked_barding",3750,"MammothHerd",10,12],
    ointment=["寒羽冰霜膏",30,"item","misc/fh_oil_ice",420,"FrostEaglePool",4,4],
    frost=["驯化寒岭巨鹰",50,"mount","frost_eagle_mount",4200,"FrostEaglePool",14,14],
    elephant=["冻原猛犸",50,"mount","tundra_mammoth",5800,"MammothHerd",22,20],
    veteran=["战争猛犸",85,"mount","war_mammoth",9500,"MammothHerd",32,25],
    named=["北地名器",70,"named","",6200,"TribalWarband",18,20]
};
F.NorthHearth <- {
    thrall=["北地奴仆",30,"hire","slave_barbarian_background",450,"TribalWarband",2,3,"thrall"],
    marauder=["野蛮人掠夺者",30,"hire","barbarian_background",1150,"TribalWarband",3,4,""],
    skald=["战歌者",50,"hire","wildman_skald_background",650,"TribalWarband",3,8,"skald",950,14],
    wolf=["恐狼掠夺者",50,"hire","fh_wolf_marauder_background",900,"TribalWarband",4,8,"wolfmaster",1350,18],
    iron=["北地破铁者",50,"hire","fh_ironbreaker_background",2900,"TribalWarband",4,9,""],
    firstborn=["野蛮人先裔",50,"hire","fh_firstborn_background",2200,"TribalWarband",5,9,"",3200,28],
    chosen=["野蛮人神选者",50,"hire","barbarian_chosen_background",4200,"TribalWarband",5,12,"chosen"]
};
F.northPrice <- function(row)
{
    if (row[2]=="hire" && row.len()>10)
    {
        local z=this.frontierState();
        if (!(row[3] in z.HearthPrices)) z.HearthPrices[row[3]] <- ::Math.rand(row[4],row[9]);
        return z.HearthPrices[row[3]];
    }
    return "Warning" in this.D.Crises && this.D.Crises.Warning=="barbarian"?::Math.ceil(row[4]*1.35).tointeger():row[4];
};
F.northBlock <- function(site,key,row)
{
    local h=this.getHub("barbarian"), z=this.frontierState(), stamp="shelf."+key;
    if (!this.northService(site,row[1])) return "需靠近营地，北地关系至少 "+row[1]+"。";
    if (!this.freshHome(h) || h.Siege) return "霜鬃大帐无法供货。";
    if (stamp in z.Stocks && z.Stocks[stamp]>this.D.Day) return "第 "+z.Stocks[stamp]+" 天补货。";
    if (row[5]!="TribalWarband" && !this.supplied(h,row[5])) return row[5]=="MammothHerd"?"猛犸围栏停产。":"巨鹰峭壁停产。";
    if (this.available(h,row[5])<row[6]) return "库存不足，还缺 "+(row[6]-this.available(h,row[5]))+"。";
    if (row[2]=="mount" && !(row[3] in M.Mounts) || row[2]=="armor" && !(row[3] in M.Armors)) return "该货物暂时缺货。";
    if (key=="frost" && !S.Flight.isEnabled()) return "未启用飞行，无法换购寒岭巨鹰。";
    if (row[2]=="hire" && ::World.getPlayerRoster().getSize()>=::World.Assets.getBrothersMax()) return "战团名册已满。";
    if (::World.Assets.getMoney()<this.northPrice(row)) return "克朗不足。";
    return "";
};
F.hireNorth <- function(row,site)
{
    local a=S.spawnBrother(row[3],null);
    if (a==null || ::MSU.isNull(a)) return false;
    a.getFlags().set("FH_NorthOrigin",site.getID());
    a.getFlags().set("FH_Recruit",row[0]);
    if (row.len()>10 && a.getBackground()!=null)
    {
        a.getBackground().m.DailyCost=row[10];
        a.getBackground().m.DailyCostMult=1.0;
    }
    if (row[8]!="") this.giveSkill(a,"traits/"+row[8]+"_trait");
    if (row[3]=="fh_ironbreaker_background") {a.getFlags().set("FH_FormerUnit","rr_barbarian_ironbreaker");this.giveSkill(a,"perks/perk_mastery_hammer");}
    if (row[3]=="fh_firstborn_background") this.giveSkill(a,"racial/fh_barbarian_ancestor");
    if (row[8]=="wolfmaster") this.giveSkill(a,"racial/fh_barbarian_pack");
    a.getSkills().update();
    return true;
};
F.northTrade <- function(site,key,hiring,amount)
{
    local stock=hiring?this.NorthHearth:this.NorthGoods;
    if (!(key in stock)) return false;
    local row=stock[key], z=this.frontierState(), h=this.getHub("barbarian");
    if (amount!=this.northPrice(row) || this.northBlock(site,key,row)!="") return false;
    local id=this.next("north.market"), price={};
    price[row[5]] <- row[6];
    if (!this.reserve(h,id,price)) return false;
    local ok=false;
    try
    {
        if (row[2]=="hire") ok=this.hireNorth(row,site);
        if (row[2]=="named") ok=this.frontNamed(id);
        if (row[2]=="item") ok=this.fixedPrize(id,row[3]);
        if (row[2]=="mount") ok=this.packMountPrize(id,M.newRecord(row[3],{Source="north",FactoryGiven=true}));
        if (row[2]=="armor")
        {
            local rec=M.newArmorRecord(row[3],{Source="north"});
            ok=M.storeRecord(rec,true);
            if (!ok) foreach (r in M.getPending()) if (r.IsArmor && r.Record.UID==rec.UID) ok=true;
        }
    }
    catch (e) {this.cancel(h,id);throw e;}
    if (!ok) {this.cancel(h,id);return false;}
    this.commit(h,id,null,id);
    ::World.Assets.addMoney(-amount);
    this.credit(h,"StrategicCrowns",amount);
    z.Stocks["shelf."+key] <- this.D.Day+row[7];
    if (hiring && row[3] in z.HearthPrices) delete z.HearthPrices[row[3]];
    return true;
};
F.northCraft <- function(site,key,cost)
{
    if (!this.northService(site,30) || ::World.Assets.getMoney()<cost) return false;
    local bp=::World.Crafting.getBlueprint(key);
    if (bp==null || bp.getCost()!=cost || !bp.isQualified() || !bp.isCraftable()) return false;
    bp.craft();
    ::World.Assets.addMoney(-cost);
    ::World.Statistics.getFlags().increment("ItemsCrafted");
    ::World.Ambitions.updateUI();
    return true;
};
F.northInk <- function(site,id,pattern)
{
    if (!this.northService(site,30) || ::World.Assets.getMoney()<30) return false;
    foreach (a in ::World.getPlayerRoster().getAll())
    {
        if (a.getID()!=id || !a.isAlive() || !a.hasSprite("tattoo_head") || !a.hasSprite("tattoo_body") || S.isUndead(a) || S.isSoulbound(a)) continue;
        local brush="tattoo_0"+pattern, body=brush+"_"+a.getSprite("body").getBrush().Name;
        if (pattern!=0 && (!::doesBrushExist(brush+"_head") || !::doesBrushExist(body))) return false;
        foreach (key in ["tattoo_head","tattoo_body"])
        {
            local spr=a.getSprite(key);
            if (pattern==0) spr.resetBrush();
            else spr.setBrush(key=="tattoo_head"?brush+"_head":body);
            spr.Visible=pattern!=0;
        }
        a.getFlags().set("FH_Ink",pattern);
        a.setDirty(true);
        ::World.Assets.addMoney(-30);
        return true;
    }
    return false;
};
