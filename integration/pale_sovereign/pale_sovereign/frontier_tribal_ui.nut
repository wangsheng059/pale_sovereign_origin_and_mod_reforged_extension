local S=::PaleSovereign,F=S.FH,B=F.WindowBuilders;
F.footSelector <- function(site,mode)
{
    if (site==null || ::MSU.isNull(site)) return false;
    local w=this.Window;
    w.Picks.clear();w.Form=mode;
    return this.windowPage("footLineup","徒步应战",site.getID().tostring());
};
F.uiChallenge <- function(m,site)
{
    local z=this.frontierState();
    if (z.War || z.NorthRelation>=15) return;
    local r=this.uiLine(m,"parley.power","营外力量挑战","胜利后北地关系 +10","选一名弟兄徒步应战，保留真实战损。","champions");
    this.uiButton(r,"选人",@() F.footSelector(site,"parley"));
};
B.footLineup <- function(m,w)
{
    local site=F.entity(w.Object.tointeger()), ids=clone w.Picks, mode=w.Form;
    local cap=mode=="parley"?1:mode=="blood_champ"?2:3;
    if (site==null) return;
    local modeSpec=("BloodArenaSpecs" in F && mode in F.BloodArenaSpecs) ? F.BloodArenaSpecs[mode] : null;
    local arenaFee=modeSpec!=null && "bloodArenaFee" in F ? F.bloodArenaFee(mode) : (modeSpec!=null ? modeSpec.Fee : 0);
    local desc="不允许骑乘、起飞、放宠和外援。"+
        (mode=="pit"?"须连胜两轮，第二轮沿用第一轮存活者。":modeSpec!=null?"报名费 "+arenaFee+" 克朗（"+modeSpec.Cooldown+" 天冷却）。"+modeSpec.Desc:"战斗会产生真实伤亡。");
    local block=ids.len()==0?"请先选择战士。":(modeSpec!=null && "bloodArenaBlock" in F ? F.bloodArenaBlock(site,mode) : "");
    local r=F.uiLine(m,"register",modeSpec!=null?modeSpec.Name:"徒步应战",ids.len()+" / "+cap+" 人",desc,"champions");
    m.banner="ui/events/pale/fh_pit.jpg";
    F.uiButton(r,"开始挑战",@() F.openFootChallenge(site,mode,ids),
        modeSpec!=null?F.uiCash(arenaFee,"实际出战者可能受伤或死亡。"):"实际出战者可能受伤或死亡。",block,null,true);
    F.uiButton(r,"清空选择",function(){w.Picks.clear();return true;});
    foreach (a in ::World.getPlayerRoster().getAll()) if (F.duelEligible(a)) F.uiEntrant(m,w,a,cap);
};
F.uiReturnWarlord <- function(m,h,it)
{
    local id=S.Mounts.Pets.getPetMetaField(it,"FH_OriginUID");
    local r=this.uiLine(m,"return."+id,"死者归营",it.getName(),"旧日军阀的遗骸可能吓退巡逻，也可能引来带冠军的复仇队。每人只可展示一次。","champions");
    r.art="ui/events/pale/fh_orc_return.jpg";
    this.uiButton(r,"展示棺椁",@() F.tribalReturn(h,it),"追兵可能来夺回遗骸。宠物在实际战斗中仍有阵亡风险。","",h);
};
F.uiTribeOffer <- function(m,h,it)
{
    local name=this.TribalLoot[h.Kind][0], k=h.Kind, iron=k=="orc_bloodfang", acid=k=="orc_mirefang";
    if (acid) name="强酸油膏";
    local cdDays="tribalExchangeCooldown" in this ? this.tribalExchangeCooldown() : this.TribeRules.Exchange;
    local r=this.uiLine(m,this.nextWindowItem(it),iron && S.isActive()?"以骨换铁":"营外交换",it.getName(),
        "交出这件物品，换取"+name+"。成交后有 "+cdDays+" 天冷却。附近敌军仍会攻击。","Armory");
    r.art=this.frontArt(k);
    this.uiButton(r,name,@() F.tribalTrade(h,it,false),"交出 "+it.getName()+"，换取"+name+"。","",h);
    if (!acid || this.operating(h,0))
    {
        local altDesc=acid
            ? "交出 "+it.getName()+"，换取"+this.mireNestHint(it.getID())+"（绝不返还同类材料）。\n飞龙蛋可在剥制师炼制 3 瓶强酸涂膏，或投入古堡魂炉作替料。"
            : "交出 "+it.getName()+"，换取一件兽人重型武器。";
        this.uiButton(r,acid?"飞龙巢材":"绿皮重兵",@() F.tribalTrade(h,it,true),altDesc,"",h);
    }
};
F.nextWindowItem <- function(item)
{
    return "item."+::World.Assets.getStash().getItems().find(item);
};
F.uiPitTarget <- function(m,p,h,a)
{
    local s=this.entity(a.ID);
    if (s==null) return;
    local r=this.uiLine(m,"pit."+a.UID,"趁乱奇袭",this.Facilities[h.Kind][a.Index].Name,
        "外围可调守军减少 25%，前两回合主动值 −25。首领和本营守军不变。","construction",this.travelDist(s));
    this.uiLocate(r,s.getTile());
    this.uiButton(r,"趁乱出击",@() F.pitRaid(p,a),"只在本届血斗首次奇袭有效。",this.raidBlock(h,a),h,true);
};
F.uiPit <- function(m,h,p)
{
    if (!this.pitValid(p,false) || p.Home!=h.UID || p.Phase!=0) return;
    local site=this.site(h), range=this.pitValid(p), warning="附近敌军仍会攻击。";
    local r=this.uiLine(m,p.UID,"血斗坑夺位 · "+h.Name,"还有 "+(p.End-this.D.Day)+" 天 · 接触半径 "+p.Radius+" 格",
        "选 1–3 名战士徒步连战两轮。两轮全胜获得重兵、黑铁、克朗、威慑 +20，普通巡逻避让 12 天。"+warning,"champions",this.travelDist(site),p.End);
    r.art="ui/events/pale/fh_pit_envoy.jpg";r.highlight=true;
    this.uiLocate(r,site.getTile());
    this.uiButton(r,"让最强的出来",@() F.footSelector(site,"pit"),"",range?"":"走到血斗坑 "+p.Radius+" 格内才能用");
    if (!range) return;
    if (S.isActive() || this.signed())
    {
        local num=::Math.floor(this.available(h,"WarbandStock")*0.20).tointeger(), foe=this.neighborTribe(h);
        this.uiButton(r,"给老大捎赤菇",@() F.pitReply(p,"poison"),"消耗本部可动用的 "+num+" 点部落战团，挑动真实血战。",
            num<=0 || foe==null?"缺少可扣库存或没有可达的宿敌。":"",h);
    }
    this.uiButton(r,"我没兴趣",@() F.pitReply(p,"pass"));
    this.uiButton(r,"斩杀使者",@() F.pitReply(p,"slay"),"终止本届接触，招致一次复仇行动。","",h);
    foreach (a in h.Children) if (this.pitTarget(h,a)) this.uiPitTarget(m,p,h,a);
};
F.uiTribeGuide <- function(m,h,g,other)
{
    local reason=this.guideBlock(h,g,other), epoch=other.Epoch, pact=this.D.Court.Epoch;
    local p=this.liveGroup(g.UID), path=p==null?null:this.wildDistance(p.getTile(),this.site(other).getTile());
    local route=h.Name+" → "+other.Name+(path==null?"":"，巡军还需行进 "+path+" 格");
    local r=this.uiLine(m,"guide."+g.UID+"."+other.UID,"驱虎吞狼",g.Name+" → "+other.Name,
        route+"。\n已取得王庭侦察情报。无须靠近巨垒，可在此远程改道。巡军须能抵达目标，部落血战持续 15 天。","supply");
    r.art="ui/events/pale/fh_guide.jpg";
    this.uiButton(r,"改道",@() other.Epoch==epoch && F.D.Court.Epoch==pact && F.dispatchTribalGuide(h,g,other),
        "诱导"+g.Name+"袭击"+other.Name+"？接敌前若密约失效或目标消失，将解除诱导。",reason,h);
};
F.uiGuideOffers <- function(m,h,row)
{
    if (!this.signed() || !this.on("OrcHub")) return;
    row.body+="\n驱虎吞狼　侦察这座巨垒或它的巡军后，可以直接在这里改道。";
    local count=0, scout=false;
    foreach (g in this.D.Parties)
    {
        if (g.Source!=h.UID || g.Kind!="patrol" || !this.guideIntel(h,g)) continue;
        scout=true;
        if (this.guidePatrol(h,g)==null) continue;
        foreach (key in this.Tribes)
        {
            local other=this.getHub(key);
            if (other==h || !this.freshHome(other)) continue;
            this.uiTribeGuide(m,h,g,other);
            ++count;
        }
    }
    if (count==0)
    {
        local z=this.frontierState(), id="s"+h.ID;
        if (scout || "Scout" in z && id in z.Scout && z.Scout[id]>this.D.Day)
            row.body+="\n情报有效，暂无可调动的在途巡军或有效目标。";
    }
};
F.uiTribe <- function(m,k)
{
    local a=this.tribeLedger(k), score=this.intimidation(k), d=this.D.Day, mood=this.tribeMood(score);
    local row=this.uiLine(m,"tribe."+k,this.SideNames[k],"威慑 "+score+" · "+mood,
        "威慑档位\n20　难缠的敌人：战意略微受压\n40　值得挑战的对手：首回合压制弱兵\n60　令人畏惧的强者：开放营外交换\n80　绿皮口中的屠夫：战前压制决心，军阀可能挑战\n100　部落梦魇：一次专属挑战或索取贡品\n\n原版兽人小部落是无主散部，不计三部威慑。",
        "capital_"+k,9999,a.Last+10,"敌对");
    row.rel=["foe","敌对"];
    row.art=this.frontArt(k);
    row.facts=[["威慑",score+" / 100，"+mood,"最近变化　"+a.LastChange],["下次衰减","第 "+(a.Last+10)+" 天，威慑 −3",""],
        ["巡逻避让",a.Avoid>d?"到第 "+a.Avoid+" 天":"没有","只对普通巡逻队有效，附近敌军仍会攻击"],
        ["营外交换",a.Trade>d?"第 "+a.Trade+" 天恢复":score<60?"需要威慑 60":"可以向使者问价",""],
        ["军阀挑战",a.Challenge>d?"第 "+a.Challenge+" 天以后":"威慑 80 以上可能发生",""]];
    return row;
};
// Offers that reach the company away from the tribe's own page.
F.uiTribeTalk <- function(m,h,row)
{
    local z=this.frontierState();
    if ("Pit" in z && z.Pit!=null) this.uiPit(m,h,z.Pit);
    this.uiGuideOffers(m,h,row);
};
F.tribalPanel <- function(m,k)
{
    if (this.Tribes.find(k)==null) return;
    local h=this.getHub(k), a=this.tribeLedger(k), row=this.uiTribe(m,k);
    if (h==null) return;
    if (this.site(h)!=null && this.uiKnown(h)) this.uiLocate(row,this.site(h).getTile());
    this.uiTribeTalk(m,h,row);
    if (!this.tribalAudience(h)) return;
    if (a.Choice=="pending" || a.Choice=="tribute")
    {
        local packBrief=this.tribalTributeBrief(k);
        local r=this.uiLine(m,"first."+k,"部落梦魇","本战役仅此一次","专属挑战和索取贡品只能选一项。挑战落败也会消耗这次机会。\n本部落贡品包："+packBrief+"。","champions");
        if (a.Choice=="pending") this.uiButton(r,"专属挑战",@() F.footSelector(F.site(h),"tribute"));
        this.uiButton(r,"索取贡品",@() F.tribalTribute(h),"确认后锁定本部落高阶物资包："+packBrief+"。\n行囊满仓时自动暂存待领，绝不遗失。","",h);
    }
    foreach (it in this.tribalItems(h)) this.uiTribeOffer(m,h,it);
    if (!S.isActive()) return;
    foreach (it in this.tribalCoffins(k)) this.uiReturnWarlord(m,h,it);
};
B.tribal <- function(m,w) { F.tribalPanel(m,w.Object); };
