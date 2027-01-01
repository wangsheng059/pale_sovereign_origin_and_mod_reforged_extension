local S=::PaleSovereign,F=S.FH,C=::Conquest,B=F.WindowBuilders;
F.jobBanner <- function( k )
{
    return "ui/events/pale/fh_"+this.storyArt(this.JobTypes[k].Art)+".jpg";
};
F.jobOffice <- function( h )
{
    if (h.Kind=="holy") return S.isActive() && S.castleHere()!=null;
    return this.atBuilding(this.site(h)) && (h.Kind!="court" || this.signed());
};
F.uiOfferJob <- function( m, k,h, target, bargain=false )
{
    local spec=this.JobTypes[k], d=this.D.Day, quote=this.quoteJob(k,h,bargain), amount=this.wage(quote);
    local details=this.Goals[k]+"\n\n雇主　"+(h.Kind=="holy"?"亡灵古堡":this.uiOrigin(h))+"\n难度　"+quote.Skulls+" 骷髅\n到期　第 "+quote.End+" 天\n预支　"+quote.Advance+" 克朗\n尾款　"+this.expeditionPayment(quote,100)+" 克朗\n押金　0 克朗\n取消需退还预支，雇主关系下降。";
    local r=this.uiLine(m,"offer."+k+"."+h.UID+(bargain?".extra":""),spec.Name+(bargain?" · 议价":""),amount+" 克朗 · "+spec.Days+" 天",details,"contracts",this.travelDist(this.site(h)),quote.End,this.SideNames[h.Kind]);
    r.art=this.jobBanner(k);
    local uid=target.Target, extra=target.OtherID, token=target.Token, cargo=target.Cargo, city=target.Rival;
    this.uiButton(r,"接受委托",function()
    {
        if (!F.jobOffice(h)) return false;
        local v=F.jobTarget(k,h);
        if (v==null || v.Target!=uid || v.OtherID!=extra || v.Token!=token || v.Cargo!=cargo || v.Rival!=city) return "目标或路线已变化，请重新查看委托。";
        local j=F.acceptJob(k,h,bargain);
        if (j==null) return false;
        F.Window.Focus=j.UID;
        return "已接取《"+spec.Name+"》，第 "+j.End+" 天前完成。";
    },this.uiCash(-quote.Advance,"将占用活动合同栏。"+details),"",h,false,quote.End+"."+uid+"."+amount);
};
F.uiActiveJob <- function( m,j )
{
    local k=j.Key,h=this.getHub(j.Home),v=this.D.Events[j.Link],p=this.entity(v.Target),dist=this.travelDist(p);
    local body=this.jobText(j)+"\n雇主　"+(h!=null && h.Kind=="holy"?"亡灵古堡":this.uiOrigin(h))+
        "\n已预支　"+j.Advance+" 克朗\n基础尾款　"+this.expeditionPayment(j,100)+" 克朗\n押金　"+j.Deposit+" 克朗\n取消将退还预支款，雇主关系下降。";
    if (j.Bid!="" && j.Bid in this.D.Events) body+="\n已收到其他阵营的竞价。";
    local row=this.uiLine(m,j.UID,this.JobTypes[k].Name,"执行中 · "+this.uiWhen(j.End),body,"contracts",dist,j.End);
    row.highlight=true;
    row.art=this.jobBanner(k);
    if (p!=null && (p.isDiscovered() || this.uiVisible(p) || p.getFlags().get("FH_QuestID")==v.Token && v.Token!=""))
        this.uiLocate(row,p.getTile(),v.TargetName);
    if (k.slice(0,1)=="G")
        this.uiLink(row,"查看密令","directive",j.UID,h,dist>3?"接近目标至 3 格内。":"");
    else
        this.uiButton(row,"执行委托",@() F.routeJob(j),"",dist>3?"接近目标至 3 格内。":j.Battle!=""?"正在交战。":"",h,true);
    this.uiButton(row,"放弃委托",@() F.cancelAgreement(j.UID,"cancel"),
        this.uiCash(j.Advance-j.Deposit,"取消委托，退回预支款。钱袋不足的部分记为欠款，雇主关系下降。"),j.Battle!=""?"正在交战。":"",h);
};
F.uiPrisoner <- function( m,j,person )
{
    local choice=person==0?"法师学徒":person==1?"掘墓人":"藏宝线索",full=::World.getPlayerRoster().getSize()>=::World.Assets.getBrothersMax();
    local row=this.uiLine(m,"claim."+j.UID+"."+person,"营救者 · "+choice,"一次性安置",person==2?"请线人指出一处真实存在的藏宝营地。":"邀请他以"+choice+"身份加入战团。","rescue");
    this.uiButton(row,"确认安置",@() F.claimPrisoner(j.UID,person),"选择"+choice+"，放弃其他两项安置结果。",person<2 && full?"名册已满。":"");
};
F.uiClaimTamer <- function( m,j )
{
    local row=this.uiLine(m,"pending."+j.UID,"待领 · 驯蝠手","已脱险，等待名额","腾出一个位置后再来接应。","pending");
    this.uiButton(row,"接应驯蝠手",function()
    {
        local id="tamer."+j.UID;
        if (!(id in F.D.Filed) || !F.tamerReward(j)) return false;
        delete F.D.Filed[id];
        return true;
    },"驯蝠手将永久加入战团。",::World.getPlayerRoster().getSize()>=::World.Assets.getBrothersMax()?"名册已满。":"");
};
F.uiSignetTarget <- function(m,r,g)
{
    local p=this.liveGroup(g.UID), h=this.getHub(r.Home), distance=this.travelDist(p), ref=r.UID, id=g.UID;
    local state=g.State=="returning"?"正在返程":"SignetRun" in g?"正在向交接点运送军械":"正在运送补给";
    local row=this.uiLine(m,"signet."+ref,"持戒内应 · "+h.Name,"第 "+r.End+" 天前 · "+this.uiWhere(p),
        "目标　"+g.Name+"（"+state+"）\n靠近至 2 格内截击。必须在车队交割、归队或内战结束前获胜。内应就位后可在主堡附近进入暗市或干扰增援。","signet",distance,r.End,h.Name);
    row.highlight=true;
    this.uiLocate(row,p.getTile(),"内应标记的车队",false);
    this.uiButton(row,"依约截击",@() F.intercept(id,ref),"截击"+g.Name+"？战斗会造成真实伤亡。",p.isInCombat()?"目标正在交战。":distance>2?this.SiteReason:"",h,true,ref+"."+id);
};
F.uiSignets <- function(m)
{
    if (!S.isActive() || !this.isCrisis("noble")) return;
    foreach (uid,r in this.D.Contacts)
    {
        if (!(r.Cargo in this.D.Shipments)) continue;
        local id=this.D.Shipments[r.Cargo].PartyUID;
        if (!(id in this.D.Parties)) continue;
        local g=this.D.Parties[id];
        if (this.signetContact(uid,g)) this.uiSignetTarget(m,r,g);
    }
};
B.jobs <- function( m,w )
{
    F.uiSignets(m);
    if ("listFrontJobs" in F) F.listFrontJobs(m,w);
    local j=F.jobActive();
    if (j!=null) F.uiActiveJob(m,j);
    foreach (uid,rec in F.D.Contracts)
    {
        if ("prisoner."+uid in F.D.Filed && S.isActive()) for (local i=0;i<3;++i) F.uiPrisoner(m,rec,i);
        if ("tamer."+uid in F.D.Filed) F.uiClaimTamer(m,rec);
    }
    if (F.lampsOn()) foreach (uid,l in F.D.Cases)
        if (l.Stage!="closed" && (l.Announced || l.Receipt) && (l.Stage!="testimony" || l.Receipt))
        {
            local town=F.entity(l.TargetTownUID), dist=F.travelDist(town);
            local row=F.uiLine(m,uid,l.Name+" · "+(l.Night?"无灯夜":"灯下点名"),"线索 "+l.Clues+"/3 · "+F.uiWhen(l.DueDay),F.lampSummary(l),"bowl",dist,l.DueDay,"达库尔");
            row.art=F.lampBanner(l);
            F.uiLink(row,"追查案情","case",uid);
            if (town!=null && town.isDiscovered()) F.uiLocate(row,town.getTile(),l.Name);
        }
    if (j==null && ::World.Contracts.getActiveContract()==null)
    foreach (h in F.hubs())
    {
        if (w.Object!="" && h.UID!=w.Object || !F.jobOffice(h)) continue;
        foreach (k,spec in F.JobTypes)
        {
            if (!F.jobOpen(k,h)) continue;
            local v=F.jobTarget(k,h);
            if (v==null) continue;
            local fixed=k=="C2" && "C2" in F.D.Filed && F.D.Filed.C2.Epoch==F.D.Crises.Epoch;
            F.uiOfferJob(m,k,h,v,fixed && F.D.Filed.C2.Bargain);
            if (k=="C2" && !fixed) F.uiOfferJob(m,k,h,v,true);
        }
    }
    local offices=S.isActive()?"主堡、城邦或盟约王庭":"主堡或城邦", busy=::World.Contracts.getActiveContract()!=null;
    m.hint=m.rows.len()>0?"委托占用原合同栏。达库尔追查与原合同并行，不重复发放赏金。":
        busy?"已有活动合同。请先在原合同面板完成或取消。":"附近没有委托。走到"+offices+"，当地委托会列在这里。";
    F.uiTourney(m,w.Object);
    if (busy) m.empty="已有活动合同。请先在原合同面板完成或取消。";
    else F.uiBlank(m,"附近没有委托或求援","先去"+offices+"。\n到了之后，当地委托会列在这里。","查看据点","sites");
};
F.uiExecuteDirective <- function( m,j,v,label,choice,house="" )
{
    local body=this.Goals[j.Key];
    if (house!="") body+="\n获胜后由"+this.Houses[house]+"掌权，30 天内不能再次政变。";
    if (j.Key=="G4") body+="\n首只成功收服的任务巨蝠将直接交给驯兽手。击杀所有巨蝠会让任务失败。";
    if (j.Key=="G5") body+="\n两队互相敌对。避免战团被双方夹击。";
    local r=this.uiLine(m,j.Key+"."+choice,label,"第 "+j.End+" 天前完成",body,"contracts");
    r.art=this.jobBanner(j.Key);
    this.uiButton(r,"执行密令",function()
    {
        if (!F.checkContractLink(v)) return false;
        if (house!="")
        {
            local keys=["bat","spider","wolf"].filter(@(_,x) x!=F.D.Court.Faction);
            if (keys[choice]!=house) return false;
        }
        local message=F.jobChoice(v,choice);
        if (message!="") F.notify(message);
        return F.D.Encounter!=null;
    },body+"\n将进入实战。",this.checkContractLink(v)?"":"请靠近现有目标至 3 格内，确认目标没有交战。",this.getHub(j.Home),true);
};
B.directive <- function( m,w )
{
    local j=F.jobActive();
    if (j==null || j.UID!=w.Object || j.Key.slice(0,1)!="G") {m.empty="密令已失效。";return;}
    local v=F.D.Events[j.Link];
    if (j.Key=="G3")
    {
        local p=F.liveGroup(v.Party), row=F.uiLine(m,"escort."+j.UID,"护送三兽补给商队","护送至王庭","保持在车队附近，直到货单交付。","supply");
        if (p!=null && F.uiVisible(p)) F.uiLocate(row,p.getTile(),"三兽补给商队");
        return;
    }
    if (j.Key=="G6")
    {
        local i=0;
        foreach (key in ["bat","spider","wolf"]) if (key!=F.D.Court.Faction) F.uiExecuteDirective(m,j,v,"拥立"+F.Houses[key],i++,key);
    }
    else F.uiExecuteDirective(m,j,v,F.JobTypes[j.Key].Name,0);
    m.title="王庭密令";
};
F.lampBanner <- function( j )
{
    return "ui/events/pale/fh_davkul_"+(j.Outcome!=""?3:j.Night?2:1)+".jpg";
};
F.lampSummary <- function( j )
{
    local s="线索　"+j.Clues+" / 3　　到期　第 "+j.DueDay+" 天\n守夜　"+j.WatchHours+" / 6 小时　跟踪　"+j.TailHours+" / 6 小时\n";
    if (j.Outcome!="") return s+this.lampOutcome(j)+(j.Contract?"\n已有原委托，只结算情报或保护。":"");
    if (j.Night && j.Network) s+=j.Stage=="warning"?"无灯夜预警至第 "+j.WarningEnd+" 天，原袭击队仍在行动。\n":"两座营地仍在联络。\n";
    if (j.Taken>0) s+="有村民已被掳走，请在押送队回营前截击。\n";
    if (j.Clues>=1)
    {
        local t=this.entity(j.TargetTownUID), p=this.lampParty(j);
        if (j.LastHeading!="") s+="行进方向　"+j.LastHeading+"\n";
        else if (t!=null && p!=null) s+="大致方向　"+this.lampDirection(t.getTile(),p.getTile())+"\n";
    }
    if (j.LastSeenHour>=0 && (j.Clues>=2 || j.MarkUntil>0)) s+="目击　第 "+(j.LastSeenHour/24)+" 天 "+(j.LastSeenHour%24)+" 时"+(this.lampHours()>=j.MarkUntil?"（已过期）":"")+"\n";
    return s;
};
F.uiLampChoice <- function( row,j,key,label,ask="",why="" )
{
    this.uiButton(row,label,@() F.lampChoose(j.CaseUID,key),ask,why);
};
B["case"] <- function( m,w )
{
    if (!F.lampsOn() || !(w.Object in F.D.Cases)) return;
    local j=F.D.Cases[w.Object], now=F.lampHours(), t=F.entity(j.TargetTownUID);
    m.banner=F.lampBanner(j);
    if (j.Stage=="closed") { m.empty="此案已结，结果在「当前威胁」的旧战报里。";return; }
    local r=F.uiLine(m,j.CaseUID,j.Name+" · "+(j.Night?"无灯夜":"灯下点名"),"线索 "+j.Clues+" / 3",F.lampSummary(j),"bowl");
    if (j.Stage=="testimony")
    {
        if (!j.Receipt) {m.empty="等待幸存者安顿下来。";return;}
        local pay=j.Contract?0:j.Night?500:250;
        F.uiLampChoice(r,j,"home",j.Rescued>0?"送人回村":"交还木牌",F.uiCash(-pay,"村庄获得 14 天保护。"+(j.Contract?"保留原委托赏金。":"地方关系 +"+(j.Night?5:3)+"。")));
        F.uiLampChoice(r,j,"lead","请人带路","放弃地方赏金，获得 5 天地点线索。",F.lampLead(j)==null?"没有可用的营地线索。":"");
        F.uiLampChoice(r,j,"pass","就此离开","放弃本次额外奖励。");
        return;
    }
    local far=F.travelDist(t)>2?"需靠近村庄至 2 格内。":"";
    if (j.Clues<2 && (j.PaidMask & 1)==0)
    {
        F.uiLampChoice(r,j,"ask","渡工指路",F.uiCash(120,"本案线索增加一级。"),far!=""?far:m.cash<120?"克朗不足。":"");
        if (S.isActive()) F.uiLampChoice(r,j,"dead","向亡者问路","防腐尸骸　"+S.get("Reserve")+" → "+(S.get("Reserve")-2)+"\n取代一次付费打听。",far!=""?far:S.get("Reserve")<2?"防腐尸骸不足。":"");
    }
    if (!j.Watching && j.Clues<2) F.uiLampChoice(r,j,"watch","留下守夜","在村庄 2 格内扎营，累计守满 6 个夜间小时。",far);
    if (F.D.Day>=61 && !j.Tailing) F.uiLampChoice(r,j,"tail","放长线","在 3–6 格内保持视野，跟随同一支队伍累计 6 小时。");
    if (j.Night && j.Network && j.Taken==0 && (j.PaidMask & 2)==0)
    {
        F.uiLampChoice(r,j,"bridge","守桥","标记袭击队 24 小时。仍需亲自拦截。");
        if (j.Clues>=2)
        {
            F.uiLampChoice(r,j,"swap","交换木牌",F.uiCash(180,"改道不超过 12 小时。没有安全岔道时改为守桥，不收费。"),m.cash<180?"克朗不足。":"");
            if (F.lampPrayer()) F.uiLampChoice(r,j,"prayer","辨认祷词","由在队教徒引开袭击队，不收克朗。");
        }
    }
    if (j.Network && j.Clues>=3 && !j.Cut) F.uiLampChoice(r,j,"cut","断联","追查已发现的营地或祭祀场。摧毁联络点后，已被劫走的人仍需另行解救。");
    if (j.Decision!="pass") F.uiLampChoice(r,j,"pass","暂不介入");
    if (j.LastPoint!=null && now<j.MarkUntil)
    {
        local point=F.uiLine(m,"trail","押送队 · 最近目击","还剩 "+(j.MarkUntil-now)+" 小时","手动前往目击地点追截真实押送队。","witness");
        F.uiLocate(point,::World.getTileSquare(j.LastPoint.X,j.LastPoint.Y),"押送队最后目击",false);
    }
    if (j.Clues>=3 && now<j.CampUntil && F.entity(j.KnownSite)!=null)
    {
        local place=F.uiLine(m,"source","营地线索","仅保留五天","沿踪迹找到的普通营地。","tablet");
        F.uiLocate(place,F.entity(j.KnownSite).getTile(),"营地线索",false);
    }
    if (j.Cut) foreach (id in [j.Partner,j.SiteUID])
    {
        local a=F.entity(id);
        if (a==null || !a.isDiscovered()) continue;
        local row=F.uiLine(m,"cut."+id,a.getName(),"已发现","击破该地点可切断联络。","cut");
        F.uiLocate(row,a.getTile(),a.getName(),false);
    }
};
