local S=::PaleSovereign,F=S.FH,M=S.Mounts,B=F.WindowBuilders;
foreach (k,label in {TribalWarband="部众",MammothHerd="猛犸群",FrostEaglePool="寒岭巨鹰",WarbandStock="部落战团",BoarHerd="战猪群",
    RockTrollCage="岩石巨魔",ShamanTotem="巫骨图腾",WyvernBrood="飞龙巢群",BogTrollCage="沼泽巨魔",BerserkFury="狂战怒火",LegionCohort="军团兵员",
    SoulEssence="灵魂精华",NecroSteedPool="亡灵地面坐骑",NecroAirPool="亡灵空中坐骑"}) F.PoolTitles[k] <- label;
foreach (id,text in {mammoth_bones="以猛犸遗骨和皮革充实古堡。",frost_wings="炼制寒羽冰霜膏，收集寒岭霜羽。",rock_pit="从矿岩提取结晶巨魔岩核与黑铁。",
    dragon_bones="供给飞龙鳞片与强酸油膏。",blood_furnace="以赤疤秘法冶炼黑铁。",imperial_foundry="收集黑石冥金残片，供应古帝铸甲工事。",nether_dragon="修复骸龙祭坛，收集魂玉与冥金。"})
    F.BranchBrief[id] <- text;
F.frontArt <- function(k)
{
    return "ui/events/pale/fh_"+(k=="undead"?"obelisk":k=="barbarian"?"winter":k=="orc_bloodfang"?"iron_trade":k=="orc_mirefang"?"guide":"pit_envoy")+".jpg";
};
F.frontierButtons <- function(row,h,s,loc,own)
{
    row.art=this.frontArt(h.Kind);
    if ("Transient" in h) {row.body+="\n本轮临时据点，不发永久首通奖励。";return;}
    if (own && S.isActive()) {this.uiLink(row,"改造工坊","rule",h.UID,h);return;}
    if (h.Kind=="barbarian")
    {
        row.body+="\n北地关系　"+this.frontierState().NorthRelation+" / 100 · "+this.northStanding(this.frontierState().NorthRelation);
        this.uiLink(row,"部族营地","northCamp",s.getID().tostring(),h,loc>this.buildingReach(s)?"请靠近至 2 格内。":"");
    }
    if (this.isTribe(h.Kind))
    {
        local n=this.intimidation(h.Kind);
        row.body+="\n部落威慑　"+n+" / 100 · "+this.tribeMood(n);
        this.uiLink(row,"部落往来","tribal",h.UID,h);
    }
    if (h.Kind=="undead") this.uiLink(row,"冥界王权","front",h.UID,h);
};
F.northRow <- function(m,s)
{
    local n=this.frontierState().NorthRelation,dist=this.travelDist(s), target=this.isContractTarget(s);
    local sub="北地关系 "+n+" / 100 · "+this.northStanding(n)+" · "+dist+" 格"+(target?" · 合同目标":"");
    local body="营外交涉、换物、部众火塘、剥制与荣耀决斗。"+(target?"\n当前活跃合同以此营地为目标；若处于停战关系，可在此强攻破盟。":"");
    local row=this.uiLine(m,"camp."+s.getID(),s.getName(),sub,body,"capital_barbarian",dist,99999,"北地部族");
    row.art=this.frontArt("barbarian");
    if (target) { row.highlight=true; row.tagged=true; }
    this.uiLink(row,"营地服务","northCamp",s.getID().tostring(),null,this.northService(s,0,true)?"":"无法进入。请靠近至 "+this.buildingReach(s)+" 格内，并检查当前敌意或围城。");
    if (this.northNeutral())
        this.uiButton(row,"强攻营地（破盟）",@() F.northBreakAndRaid(s),
            "当前与北地处于停战/友好状态（关系 "+n+"/100），无法直接攻击"+s.getName()+"。\n确认后将撕毁停战，北地关系降至 10（血仇），北地营地与巡逻队转为敌对；之后可直接点击营地开战。",
            s.isInCombat()?"该营地正在战斗中。":"",this.of(s));
    this.uiLocate(row,s.getTile());
};
F.nearFrontier <- function(m,w)
{
    if (this.on("BarbarianHub"))
    {
        local f=this.factionOf(["Barbarians"]), home=this.site(this.getHub("barbarian"));
        if (home!=null && this.atBuilding(home) && !this.getHub("barbarian").Frozen) this.northRow(m,home);
        if (f!=null) foreach (s in f.getSettlements()) if (s!=home && this.campValid(s) && this.NorthCamps.find(s.getTypeID())!=null && this.travelDist(s)<=1) this.northRow(m,s);
    }
    foreach (h in this.hubs())
    {
        if (!this.isFrontier(h.Kind) || !this.freshHome(h)) continue;
        local p=this.site(h);
        if (this.isTribe(h.Kind) && this.atBuilding(p)) this.uiSitesRow(m,h);
        foreach (a in h.Children)
        {
            local loc=this.entity(a.ID);
            if (loc!=null && this.atBuilding(loc)) this.uiChild(m,h,a);
        }
    }
    local c=this.campaign("undead");
    if (c!=null) foreach (o in c.Obelisks)
        if (this.liveObelisk(c,o) && this.atBuilding(this.entity(o.ID))) this.uiWell(m,o);
    if ("townHasSmith" in this && (this.on("OrcHub") || S.countItems("misc.orc_black_iron_ingot")>0))
    {
        foreach (s in ::World.EntityManager.getSettlements())
        {
            if (s==null || ::MSU.isNull(s) || !s.isAlive() || this.travelDist(s)>1 || ::Conquest.canTarget(s) || !this.townHasSmith(s)) continue;
            local ingots=S.countItems("misc.orc_black_iron_ingot");
            local r=this.uiLine(m,"iron."+s.getID(),s.getName()+" · 黑铁改兵","黑铁 "+ingots+" 块 · "+this.travelDist(s)+" 格",
                "消耗 1 块黑铁粗铸锭改装行囊中的兽人武器：额外挥击疲劳 −40%，装备负重 −20%，伤害上限 −5%。","Armory",this.travelDist(s),99999,"城镇");
            this.uiLink(r,"黑铁改兵","ironRefit",s.getID().tostring(),null,this.townSmithReady(s)?"":"当前不可使用铁匠铺。");
        }
    }
};
F.uiNorthOffer <- function(m,site,key,row,hiring)
{
    local amount=this.northPrice(row), capital=key in this.NorthCapitalOnly;
    local detail=this.PoolTitles[row[5]]+" −"+row[6]+"，"+row[7]+" 天后补货。"+(capital?"\n仅限霜鬃大帐（全北地共享冷却）。":"\n本营独立补货。");
    if (hiring && row.len()>10) detail+="\n基础日薪 "+row[10]+" 克朗。";
    local icon="capital_barbarian";
    if (row[2]=="mount" && row[3] in M.Mounts) icon="ui/items/"+M.Mounts[row[3]].Icon;
    if (row[2]=="armor" && row[3] in M.Armors) icon="ui/items/"+M.Armors[row[3]].Icon;
    if (row[2]=="item") icon="ui/items/"+row[3]+".png";
    local warnUp=!hiring && "Warning" in this.D.Crises && this.D.Crises.Warning=="barbarian";
    local bloodDisc=S.isActive() && S.followerLevel("blood_steward")>=5;
    local r=this.uiLine(m,"trade."+key,row[0],amount+" 克朗 · 关系 "+row[1],
        detail+(warnUp?"\n入侵预警期涨价 35%。":"")+(bloodDisc?"\n血宴管家 5 级：费用 −15%。":""),
        icon);
    this.uiButton(r,hiring?"招募":"换购",@() F.northTrade(site,key,hiring,amount),this.uiCash(amount,detail),
        this.northBlock(site,key,row),this.getHub("barbarian"),false,key+"."+amount);
};
B.ironRefit <- function(m,w)
{
    local site=F.entity(w.Object.tointeger());
    if (site==null || !F.ironServiceReady(site)) { m.empty="当前地点无法提供黑铁削柄配重服务。"; return; }
    local ingots=S.countItems("misc.orc_black_iron_ingot"), shown=0;
    m.title="黑铁改兵";
    m.hint=site.getName()+" · 持有黑铁粗铸锭 "+ingots+" 块 · 每件兽人武器仅可改装一次（额外挥击疲劳 −40%，装备负重 −20%，伤害上限 −5%）。";
    foreach (it in ::World.Assets.getStash().getItems())
    {
        if (!F.ironEligible(it)) continue;
        local weapon=it;
        local fat=::BBFusion.field(weapon,"FatigueOnSkillUse");
        local desc="当前伤害 "+weapon.m.RegularDamage+"–"+weapon.m.RegularDamageMax+"，装备负重 "+weapon.m.StaminaModifier+
            (fat>0?"，额外挥击疲劳 +"+fat:"")+"。\n消耗 1 块黑铁粗铸锭：额外挥击疲劳 −40%，装备负重 −20%，伤害上限 −5%。每件武器终生仅可改装一次。";
        local r=F.uiLine(m,"grip."+shown,weapon.getName(),"消耗 1 黑铁粗铸锭",desc,"Armory");
        F.uiButton(r,"削柄配重",@() F.refitIronAt(site,weapon),
            "消耗 1 块黑铁粗铸锭改装【"+weapon.getName()+"】。\n额外挥击疲劳 −40%，装备负重 −20%，伤害上限 −5%。\n该武器终生仅可改装一次，无法撤销。",
            ingots<1?"缺少黑铁粗铸锭。":"");
        ++shown;
    }
    if (shown==0) m.empty="战团行囊中暂无可改装的兽人武器（需先卸下放入行囊；已改装武器不可重复改装）。";
};
B.northBlood <- function(m,w)
{
    local site=F.entity(w.Object.tointeger());
    if (site==null || !F.northService(site,85)) { m.empty="需要靠近北地营地，且北地关系达到 85（血盟）。"; return; }
    m.title="血盟荣典";
    m.hint=site.getName()+" · 北地血盟（关系 85+）专属协防征召与荣耀试炼。";
    m.banner=F.frontArt("barbarian");
    local active=F.bloodAidActive();
    if (active!=null)
    {
        local cur=F.uiLine(m,"blood.active",active.Name,"随军中 · 至第 "+active.Until+" 天",
            "北地血盟协防队正随军行动，可跨天灾参战。提前遣返将归还存活单位至霜鬃大帐。","military",0,active.Until,"北地部族");
        F.uiButton(cur,"遣返协防",@() F.releaseBloodAid(false),"提前遣返血盟协防队，不退还已付军费。");
    }
    foreach (k in ["blood_mammoth","blood_eagle"])
    {
        local squadKey=k, spec=F.BloodPactSquads[squadKey], fee=F.bloodAidFee(squadKey);
        local row=F.uiLine(m,"aid."+squadKey,spec.Name,fee+" 克朗 · 随军 "+spec.Days+" 天 · 冷却 "+spec.Cooldown+" 天",spec.Desc,"military");
        F.uiButton(row,"征召协防",@() F.summonBloodPactAid(site,squadKey),F.uiCash(fee,spec.Desc),
            F.bloodAidBlock(site,squadKey),F.getHub("barbarian"),false,squadKey+"."+fee);
    }
    foreach (k in ["blood_champ","blood_beast"])
    {
        local arenaKey=k, spec=F.BloodArenaSpecs[arenaKey], fee=F.bloodArenaFee(arenaKey);
        local row=F.uiLine(m,"arena."+arenaKey,spec.Name,fee+" 克朗 · 1–"+spec.Cap+" 人 · 冷却 "+spec.Cooldown+" 天",spec.Desc,"champions");
        F.uiButton(row,"选人应战",@() F.footSelector(site,arenaKey),"",F.bloodArenaBlock(site,arenaKey));
    }
};
F.uiNorthCaptive <- function(m,site,r)
{
    local offer=this.northCaptives(site);
    this.uiLink(r,"交还俘虏","northCaptives",site.getID().tostring(),this.of(site),offer.Block);
};
B.northCaptives <- function(m,w)
{
    local site=F.entity(w.Object.tointeger()), offer=F.northCaptives(site);
    m.banner=F.frontArt("barbarian");
    if (offer.Block!="") {m.empty=offer.Block;return;}
    local note="北地关系 "+offer.Before+" → "+offer.After;
    foreach (candidate in offer.Items)
    {
        local entry=candidate, before=offer.Before, after=offer.After;
        local row=F.uiLine(m,"return."+entry.UID,entry.Name,note,
            "交还后，该俘虏将离开战团，无法再招募或索取赎金。此次不领取《雪原血价》的信物。","capital_barbarian");
        F.uiButton(row,"交还",@() F.returnNorthCaptive(site,entry,before,after),
            "将"+entry.Name+"交还给部族？\n"+note+"。交还后无法收回。","",F.of(site),false,entry.UID+"."+before+"."+after);
    }
};
B.northCamp <- function(m,w)
{
    local site=F.entity(w.Object.tointeger()), z=F.frontierState(), n=z.NorthRelation;
    if (site==null || !F.northService(site,0,true)) {m.empty="营地已关闭，或已离开营地。";return;}
    m.title=site.getName();m.banner=F.frontArt("barbarian");
    local rep=n<15?"血仇":n<30?"戒备":n<50?"中立":n<70?"友好":n<85?"敬重":"血盟";
    local r=F.uiLine(m,"relation","营外交涉",rep+" · 北地关系 "+n+" / 100",
        "15 解除敌意并可接普通委托。30 开放换物（含黑铁改兵）、剥制和基础招募。50 开放战兽与资深战士。70 开放荣耀决斗、高级合同和名器。85 开放战争猛犸与血盟荣典（协防队与冠军/巨兽局）。","capital_barbarian");
    if (n<15) F.uiButton(r,"议和",@() F.northParley(site,false),F.uiCash(F.northParleyPrice(false),"关系升至 15。每次血仇只可议和一次。"),z.TrucePaid || z.War?"当前不能议和。":"");
    else F.uiButton(r,"献礼",@() F.northParley(site,true),F.uiCash(F.northParleyPrice(true),"北地关系 +5。"),F.D.Day<z.GiftDay+10?"第 "+(z.GiftDay+10)+" 天可再次献礼。":n>=100?"关系已经到顶。":"");
    if (F.northNeutral())
        F.uiButton(r,"强攻营地（破盟）",@() F.northBreakAndRaid(site),
            "当前与北地处于停战/友好状态（关系 "+n+"/100），无法直接攻击"+site.getName()+"。\n确认后将撕毁停战，北地关系降至 10（血仇），北地营地与巡逻队转为敌对；之后可直接点击营地开战。",
            site.isInCombat()?"该营地正在战斗中。":"",F.of(site));
    F.uiNorthCaptive(m,site,r);
    if ("uiChallenge" in F) F.uiChallenge(m,site);
    foreach (entry in [["northTrade","北地换物场",30,"trader"],["northHire","部众火塘",30,"TribalWarband"],["northCraft","北地剥制师",30,"membrane"],
        ["northBarber","战纹理发师",30,"ui/backgrounds/background_58.png"],["northJobs","部落委托",15,"contracts"],["northBlood","血盟荣典",85,"coupon"]])
    {
        local row=F.uiLine(m,entry[0],entry[1],"关系 "+entry[2]+" 开放","",entry[3]);
        F.uiLink(row,"查看",entry[0],w.Object,null,n<entry[2]?"北地关系不足。":"");
    }
    local circle=F.uiLine(m,"glory","荣耀决斗圈","白昼 · 关系 70","徒步决斗。不得带坐骑、宠物或外援。","champions");
    F.uiButton(circle,"进入",@() ::NorthMod.openCircle(site),"",n<70?"需要北地关系 70。":!::World.getTime().IsDaytime?"只在白昼开放。":"",null,true);
};
B.northTrade <- function(m,w)
{
    local p=F.entity(w.Object.tointeger());
    if (p==null) return;
    foreach (k,row in F.NorthGoods) F.uiNorthOffer(m,p,k,row,false);
    if (F.on("OrcHub") || S.countItems("misc.orc_black_iron_ingot")>0)
    {
        local ingots=S.countItems("misc.orc_black_iron_ingot"), elig=0;
        foreach (it in ::World.Assets.getStash().getItems()) if (F.ironEligible(it)) ++elig;
        local ir=F.uiLine(m,"trade.iron_refit","黑铁削柄配重","黑铁 "+ingots+" · 关系 30",
            "消耗 1 块黑铁粗铸锭改装行囊中的兽人武器：额外挥击疲劳 −40%，装备负重 −20%，伤害上限 −5%。行囊可改 "+elig+" 件。","Armory");
        F.uiLink(ir,"改装武器","ironRefit",w.Object,null,!F.northService(p,30)?"需要北地关系 30 并靠近营地。":ingots<1?"缺少黑铁粗铸锭。":elig<=0?"行囊中无可改装兽人武器。":"");
    }
};
B.northHire <- function(m,w)
{
    local p=F.entity(w.Object.tointeger());
    foreach (k,row in F.NorthHearth) F.uiNorthOffer(m,p,k,row,true);
};
F.blueprintLine <- function(m,site,data)
{
    if (!("ID" in data) || !("Name" in data)) return;
    local key=data.ID, bp=::World.Crafting.getBlueprint(key), cost=this.northCraftPrice(bp), items=[];
    if ("Ingredients" in data) foreach (material in data.Ingredients)
        if ("Name" in material) items.push(material.Name+("Amount" in material?" ×"+material.Amount:""));
    local materials="";
    foreach (i,name in items) materials+=(i==0?"":"、")+name;
    local row=this.uiLine(m,key,data.Name,cost+" 克朗",items.len()?materials:"材料按当前剥制师配方消耗。","Armory");
    this.uiButton(row,"制作",@() F.northCraft(site,key,cost),this.uiCash(cost,"立即消耗这份配方所需的材料。"),
        !bp.isCraftable()?"制作材料不足。": ::World.Assets.getMoney()<cost?"克朗不足。":"");
};
B.northCraft <- function(m,w)
{
    local p=F.entity(w.Object.tointeger());
    if (!F.northService(p,30)) return;
    foreach (data in ::World.Crafting.getQualifiedBlueprintsForUI()) F.blueprintLine(m,p,data);
    m.empty="未有可见配方。请先取得野兽材料。";
};
F.inkRow <- function(m,p,a)
{
    local f=a.getFlags(), id=a.getID(), n=f.getAsInt("FH_Ink");
    if (S.isUndead(a) || S.isSoulbound(a) || !a.hasSprite("tattoo_body") || !a.hasSprite("tattoo_head")) return;
    local inkFee=this.northInkPrice();
    local row=this.uiLine(m,"ink."+id,a.getName(),n==0?"未选北地战纹":"北地战纹 "+n,"头部和身体使用同组纹样，每次收费 "+inkFee+" 克朗。","champions");
    for (local k=0;k<=9;++k)
    {
        local number=k;
        if (k>0 && (!::doesBrushExist("tattoo_0"+k+"_head") || !::doesBrushExist("tattoo_0"+k+"_"+a.getSprite("body").getBrush().Name))) continue;
        this.uiButton(row,k==0?"清除战纹":"战纹 "+k,@() F.northInk(p,id,number),this.uiCash(inkFee),k==n && k!=0?"正在使用。":"");
    }
};
B.northBarber <- function(m,w)
{
    local site=F.entity(w.Object.tointeger());
    if (F.northService(site,30)) foreach (a in ::World.getPlayerRoster().getAll()) F.inkRow(m,site,a);
};

F.uiWell <- function(m,o)
{
    local s=this.entity(o.ID);
    if (s==null || !s.isDiscovered() && !this.uiVisible(s) && o.State=="open") return;
    local labels={open="待夺取",decision="等待裁决",siphoning="虹吸中",ruined="已崩塌",depleted="已枯竭",aborted="虹吸中断",expired="失效"};
    local d=this.travelDist(s), text=o.Main?"黑石方尖碑的主设施。":"本轮外围尖碑。";
    text+="粉碎或虹吸完成后削减本轮剩余强度的 12%，每处只结算一次。";
    if (o.State=="siphoning")
        text+="\n已送回 "+((o.Last-o.Start)*6)+" 份防腐尸骸。第 "+o.End+" 天枯竭。冰霜和死灵伤害 +12%，魂炉新工单耗时 −30%。多座不叠加。";
    local r=this.uiLine(m,o.UID,s.getName(),labels[o.State]+" · 距离 "+d+" 格",text,"capital_undead",d,o.End<0?99999:o.End,"冥界王权");
    r.art=this.frontArt("undead");
    this.uiLocate(r,s.getTile());
    local reason=d>this.buildingReach(s)?"请靠近至 2 格内。":this.locked(o.UID)?"已有行动锁定此处。":"";
    if (o.State=="open") this.uiButton(r,"夺取尖碑",@() F.wellFight(o.UID),"击败守卫后决定尖碑的命运。",reason,this.getHub(o.Source),true);
    if (o.State=="siphoning" && o.Choice=="ambush")
    {
        local ambushReason=reason, c=this.campaign("undead");
        if (ambushReason=="")
        {
            if (c==null || !this.holyAlive()) ambushReason="圣廷已毁灭，无法触发三方伏击。";
            else
            {
                local legG=o.Legion in c.Tasks?this.frontGroup(c.Tasks[o.Legion]):null;
                local purG=o.Purge in c.Tasks?this.frontGroup(c.Tasks[o.Purge]):null;
                local legP=legG==null?null:this.entity(legG.ID), purP=purG==null?null:this.entity(purG.ID);
                if (legP==null || purP==null) ambushReason="需待古帝军团与圣廷净化军均在场。";
                else if (legP.isInCombat() || purP.isInCombat()) ambushReason="来犯部队正在交战中。";
                else if (legP.getTile().getDistanceTo(s.getTile())>10 || purP.getTile().getDistanceTo(s.getTile())>10)
                    ambushReason="需待两军均进入方尖碑十格内（先到方将驻守 5 天）。";
            }
        }
        this.uiButton(r,"抢占高地",@() F.wellFight(o.UID,true),
            "两支来犯军队都在十格内时，发起三方战斗（先到部队会在碑旁驻守 5 天）。",ambushReason,this.getHub(o.Source),true);
    }
};
F.showFrontCommission <- function(m,site,k)
{
    local spec=this.FrontSpecs[k], p=this.canFrontJob(k,site)?this.chooseFrontTarget(k,site):null;
    local ok=p!=null && p.Target!=null, fee=spec.Pay>0?spec.Pay+" 克朗":"军令战利品";
    local name=spec.Name, goal=spec.Goal;
    if (k=="bc1") {fee="3,200–4,500 克朗";if (S.isActive()) name="猎食极北先锋骨象";}
    if (k=="bc3" && S.isActive()) {name="趁乱猎食北境溃军";goal="截灭本次围城后在边界休整或撤离的极北溃军";}
    if (k=="bc2") goal+="。按已摧毁设施的顺序削减 8%、8%、4%";
    if (k=="uc1") goal+="。军令与地点共用一次奖励";
    if (k=="uc2") goal+="。冥界威压 +10，另获祝圣名器和 25 份防腐尸骸";
    if (k=="uc3") goal+="。冥界威压共 +20，获得 3 份黑石冥金残片及古帝军团锁魂减免";
    if (S.isActive() && S.castleHere()==null && this.remoteFrontOrder(k)) goal+="（野外远程应急军令，可直接承接）";
    local reason=ok?"":spec.Skulls>=3 && k.slice(0,1)=="n" && this.D.Front.NorthRelation<70?"高级委托需北地关系 70。":"暂时没有符合条件的目标，或尚未到达发包地。";
    local detail=goal+"。"+(ok && !("Spawn" in p)?"目标为"+p.Target.getName()+"。":"")+"期限 "+spec.Days+" 天。";
    local row=this.uiLine(m,"job."+k,name,fee+" · "+spec.Skulls+" 骷髅",detail,"contracts",ok?this.travelDist(p.Target):9999,99999,"军令");
    row.art="ui/events/pale/fh_"+spec.Art+".jpg";
    local seen=ok?p.Target.getID():0;
    this.uiButton(row,"接取",function()
    {
        if (!F.canFrontJob(k,site)) return false;
        local current=F.chooseFrontTarget(k,site);
        if (current==null || current.Target==null || current.Target.getID()!=seen) return "目标已变动，请重新核对。";
        return F.issueFrontJob(k,site);
    },detail+"\n这会占用当前合同栏。",reason);
};
B.northJobs <- function(m,w)
{
    local s=F.entity(w.Object.tointeger());
    if (!F.northService(s,15)) return;
    if (F.frontJob()!=null) { F.listFrontJobs(m,w);return; }
    foreach (key in F.northernKeys()) F.showFrontCommission(m,s,key);
};
F.listFrontJobs <- function(m,w)
{
    local j=this.frontJob(), c=this.campaign();
    if (j!=null)
    {
        local p=this.entity(j.Target), row=this.uiLine(m,j.UID,j.Title,"履约中 · "+this.uiWhen(j.End),this.frontText(j),"contracts",
            p==null?9999:this.travelDist(p),j.End,"军令");
        row.art="ui/events/pale/fh_"+this.FrontSpecs[j.Key].Art+".jpg";
        if (p!=null)
        {
            this.uiLocate(row,p.getTile(),p.getName(),false);
            if (j.Key=="n9" || j.Key=="bc2")
            {
                local h=this.getHub(j.Source), a=this.findChild(h,j.Ref);
                this.uiButton(row,"突袭设施",@() F.startRaid(j.Ref),"突袭失败仍会产生真实战损。",this.raidBlock(h,a),h,true);
            }
            if (j.Key=="uc1" && this.obelisk(j.Ref)!=null) this.uiWell(m,this.obelisk(j.Ref));
        }
        this.uiButton(row,"弃约",@() F.closeFrontJob(j.UID,"cancel"),"退回预支 "+j.Advance+" 克朗。"+(j.North?"北地关系 −10。":"军令将中止。"));
        return;
    }
    if (c==null) return;
    if (c.Kind=="barbarian" && "OilReserve" in c && c.OilReserve!=null && !c.OilReserve.Used && !("oil" in c.Orders) && this.D.Day<=c.OilReserve.Until)
    {
        local oilDest=this.entity(c.OilReserve.Site);
        if (oilDest==null) oilDest=this.frontTarget(this.getHub(c.Source),"north");
        if (oilDest!=null)
        {
            if (::World.Contracts.getActiveContract()!=null)
                this.uiLine(m,"job.oil_reserved","预留护送 · 焦毛与火油的价码","保留至第 "+c.OilReserve.Until+" 天 · 需空出合同栏",
                    "炼金商为你预留了火油车队护送窗口（目标："+oilDest.getName()+"）。完成或放弃当前合同后，可在此直接接取。","contracts",this.travelDist(oilDest),c.OilReserve.Until,"军令");
            else this.showFrontCommission(m,oilDest,"oil");
        }
    }
    if (::World.Contracts.getActiveContract()!=null) return;
    local site=null;
    if (S.isActive()) site=S.castleHere();
    else if (c.Kind=="barbarian") foreach (h in this.hubs()) if (h.Kind=="north" && this.freshHome(h) && this.travelDist(this.site(h))<=1) {site=this.site(h);break;}
    if (site==null)
    {
        if (S.isActive())
        {
            local office=this.paleOrderOffice(), remoteKeys=c.Kind=="barbarian"?["bc1","bc3"]:["uc2"];
            if (office!=null) foreach (k in remoteKeys) if (!(k in c.Orders)) this.showFrontCommission(m,office,k);
            this.uiLine(m,"front.office","常驻战区军令","其余军令请前往亡灵古堡。",
                "应急拦截军令可在野外直接承接；其余主线军令仍需前往亡灵古堡核对真实目标后发包。","contracts");
        }
        else if (c.Kind=="barbarian")
            this.uiLine(m,"front.office","战区军令","请前往北方家族主堡。",
                "发布前先核对真实目标。已撤退、被第三方击溃或已结算的目标不会再次发包。","contracts");
        return;
    }
    local keys=c.Kind=="barbarian"?["bc1","bc2","bc3","bc4"]:["uc1","uc2","uc3"];
    foreach (k in keys) if (!(k in c.Orders)) this.showFrontCommission(m,site,k);
};
B.front <- function(m,w)
{
    local z=F.frontierState(), c=F.campaign();
    if (c!=null)
    {
        local winter=c.Kind=="barbarian", ge=::World.FactionManager.getGreaterEvil(), d=F.D.Crises;
        local desc=winter?"已毁设施 "+d.Nests+" / 3　击溃先锋 "+d.Vanguards+" / 2\n进度按每次战果发生前的剩余强度结算。":
            "冥界威压 "+c.Pressure+" / 100\n30  导师诅咒疲劳 −25%\n60  篡令夺军与黑石冥金锻造\n85  普通古帝士兵开战时军魂动摇";
        local r=F.uiLine(m,"crisis."+d.Epoch,winter?"野蛮人入侵":"冥界王权","第 "+d.Epoch+" 轮 · 剩余强度 "+::Math.round(ge.Strength),desc,"threat");
        m.banner=F.frontArt(c.Kind);r.art=m.banner;
        if (!winter) r.icon="skills/fh_imperium.png";
        foreach (o in c.Obelisks) if (F.liveObelisk(c,o)) F.uiWell(m,o);
        F.listFrontJobs(m,w);
    }
    if (F.on("BarbarianHub"))
    {
        local n=z.NorthRelation;
        local r=F.uiLine(m,"winter.relation","北地部族","北地关系 "+n+" / 100",z.War?"霜鬃军南下。只有未破裂的血盟可继续营外往来。":"靠近营地，在附近行动中议和、换物、雇佣、剥制或参加荣耀决斗。","capital_barbarian");
        r.art=F.frontArt("barbarian");
        F.uiLink(r,"附近行动","local");
    }
    foreach (h in F.hubs()) if (F.isFrontier(h.Kind) && F.uiKnown(h) && F.site(h)!=null) F.uiSitesRow(m,h);
    if (F.on("OrcHub") && "tribalPanel" in F) F.tribalPanel(m,"");
};
