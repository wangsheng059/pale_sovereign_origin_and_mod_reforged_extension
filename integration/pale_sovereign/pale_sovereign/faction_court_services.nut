local S=::PaleSovereign,F=S.FH,B=F.WindowBuilders;
F.PassCourt <- false;
F.assaultCourt <- function( h )
{
    local s=this.site(h);
    if (!this.atCourt() || s==null || h.Route!="hostile" || !s.isAttackable() || this.Active!=null) return false;
    this.PassCourt=true;
    local ready=false;
    try { ready=::World.State.enterLocation(s); }
    catch (e) { this.PassCourt=false; throw e; }
    this.PassCourt=false;
    return ready;
};
F.Detachment.vanguard <- ["狼骑先锋",["rider","dire_mount_wolf",7],["rider","tamed_direwolf",2],["ambusher","",3]];
F.courtOrders <- function( key, h, point )
{
    if (!this.signed() || !this.atCourt() || !this.freshHome(h) || h.Siege || point==null || !point.isAlive() || h.Kind!="court") return "请先到达王庭，确认密约仍然有效。";
    local c=this.D.Court;
    if (key in c.Cooldown && c.Cooldown[key]>this.D.Day) return "下次可用　"+this.uiWhen(c.Cooldown[key]);
    if (key=="assault" || key=="joint")
    {
        if (key=="assault" && !this.canCourt("monopoly","wolf") || key=="joint" && !this.canCourt("joint")) return "尚未获得派兵资格。";
        local flags=point.getFlags(),victim=this.getHub(flags.get("FH_Parent"));
        if (victim==null || victim.Frozen || !this.uiKnown(victim) || !this.enemyHub(h,victim) || !point.isDiscovered()) return "目标地点或敌对关系已失效。";
        local a=this.findChild(victim,flags.get("FH_FacilityUID"));
        if (a==null || !a.Active || a.ID!=point.getID() || this.locked(a.UID)) return "设施已停产或另有委托。";
        if (!this.canDispatch(h,key=="joint"?"expedition":"raid",point)) return "王庭出兵名额或时机不合适。";
    }
    else
    {
        if (!this.canCourt("aid") || !S.isCastle(point)) return "目的地需要由战团持有的古堡。";
        if (key=="skyAid" && (!this.canCourt("monopoly","bat") || !this.operating(h,0) || !S.Flight.isEnabled())) return "需夜蝠派掌权、蝠巢完好且启用飞行。";
        if (!this.canDispatch(h,"raid",point)) return "当前没有可用的驰援名额。";
    }
    return "";
};
F.sendCourtOrder <- function( key, id )
{
    local target=this.entity(id),h=this.getHub("court"),c=this.D.Court;
    if (this.courtOrders(key,h,target)!="") return false;
    if (key=="assault" || key=="joint")
    {
        local a=target.getFlags().get("FH_FacilityUID"),k=key=="joint"?"expedition":"raid";
        local op=this.buildOperation(h,k,target);
        if (op==null) return false;
        op.RaidSlot <- a;
        op.Treaty <- c.Epoch;
        if (op.Day<=this.D.Day && this.launchPlan(op)==null) return false;
        c.Cooldown[key] <- this.D.Day+15;
        this.notice("王庭接受军令，将向"+target.getName()+"进军。",op.UID);
        return true;
    }
    local choice=key=="skyAid"?"bat":"spider", v=this.Detachment[choice],members=[];
    foreach (i,line in v)
    {
        if (i==0) continue;
        for (local n=0;n<line[2];++n)
        {
            local u=this.unit(h,line[0],line[1]);
            if (!this.readyRole(h,u)) return false;
            u.Friendly <- true;
            members.push(u);
        }
    }
    local cost=this.listCost(members,h),uid=this.next("aid");
    if (cost==null || !this.reserve(h,uid,cost)) return false;
    local g=this.newParty(h,this.site(h),target,"raid",key=="skyAid"?"夜蝠猎空联军":"王庭驰援队",members,uid);
    if (g==null) {this.cancel(h,uid);return false;}
    this.commit(h,uid,null,uid);
    g.Treaty <- c.Epoch;
    g.Rescue <- true;
    g.Ends=this.journeyLimit(g,14);
    g.State="relief";
    g.Until <- 0;
    local p=this.entity(g.ID);
    p.setVisibleInFogOfWar(true);
    p.getFlags().set("FH_CourtAid",true);
    c.Cooldown[key] <- this.D.Day+15;
    this.notice("援军已从王庭出发，目的地为"+target.getName()+"。",uid);
    return true;
};
F.reliefTick <- function( g,p,dest,near )
{
    if (!this.signed() || g.Treaty!=this.D.Court.Epoch || !S.isCastle(dest) || this.D.Day>=g.Ends || g.Recall)
        return this.goHome(g,p);
    if (near && g.Until==0)
    {
        g.Until=this.D.Day+7;
        g.Ends=g.Until;
        g.State="stationed";
        p.getController().clearOrders();
        p.setPath(null);
        p.setOrders("协防古堡");
        this.notice("王庭援军已抵达"+dest.getName()+"，协防至第 "+g.Until+" 天。",g.UID);
    }
    if (g.Until>0 && !near) this.route(p,dest.getTile());
    return true;
};
F.uiCourtMission <- function( m,h,key,place,caption )
{
    local id=place.getID(), d=this.travelDist(place), title=key=="assault"?"地精潮突击队":key=="joint"?"联合远征":key=="skyAid"?"对空猎空协防联军":"地精精锐援军";
    local line=key=="assault" || key=="joint"?"按军令预留和派遣王庭兵力。只有实际获胜才能破坏设施。":"王庭出兵前往古堡，抵达后协防 7 天。";
    local row=this.uiLine(m,key+"."+id,caption,title,line+"\n调用王庭库存。战团克朗不变，冷却 15 天。",key=="skyAid"?"aerial":"military",d);
    this.uiButton(row,"下令出兵",@() F.sendCourtOrder(key,id),title+"\n"+caption+"\n"+line+"王庭实付，当前战团不扣款。",this.courtOrders(key,h,place),h);
};
B.houseService <- function( m,w )
{
    if (!F.signed() || !F.atCourt()) return;
    local h=F.getHub("court"), c=F.D.Court;
    m.banner=F.uiArt("hall");
    if (F.canCourt("monopoly","spider"))
    {
        local row=F.uiLine(m,"queen","蛛王派","定向繁育与改良","繁育暗洞巨蛛、锻造黑曜壳甲，或为天灾改造毒尸弹。","party_spider");
        F.uiLink(row,"繁育与鞍甲","store",h.UID,h);
        F.uiLink(row,"改良毒尸弹","bazaar",h.UID,h);
    }
    if (F.canCourt("monopoly","bat"))
    {
        local row=F.uiLine(m,"bat","夜蝠派","斥候与翼膜","在军情页共享飞行骑兵的目击报告。离开视野后保留最后一次记录。","party_bat");
        F.uiLink(row,"购买翼膜","bazaar",h.UID,h);
        F.uiLink(row,"查看目击","units");
    }
    if (F.canCourt("monopoly","wolf")) F.uiDetachment(m,h,"vanguard",false);
    if (F.canCourt("aid")) foreach (s in S.castles())
    {
        F.uiCourtMission(m,h,"aid",s,s.getName());
        if (F.canCourt("monopoly","bat")) F.uiCourtMission(m,h,"skyAid",s,s.getName());
    }
    if (F.canCourt("joint") || F.canCourt("monopoly","wolf"))
    foreach (victim in F.hubs())
    {
        if (victim.Frozen || !F.uiKnown(victim) || !F.enemyHub(h,victim)) continue;
        foreach (a in victim.Children)
        {
            local s=F.entity(a.ID);
            if (!a.Active || s==null || !s.isDiscovered()) continue;
            local name=victim.Name+" · "+F.Facilities[victim.Kind][a.Index].Name;
            if (F.canCourt("monopoly","wolf")) F.uiCourtMission(m,h,"assault",s,name);
            if (F.canCourt("joint")) F.uiCourtMission(m,h,"joint",s,name);
        }
    }
    m.empty="没有能驰援的古堡或已探明的敌对设施。";
};
