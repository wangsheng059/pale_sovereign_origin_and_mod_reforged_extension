local S=::PaleSovereign,F=S.FH,C=::Conquest,B=F.WindowBuilders;
F.SideNames <- { court="地精王庭", north="北方", south="南方", holy="圣廷" };
F.PoolTitles <- { Stockpile="巢都储备", BatBrood="蝠群", WolfPack="狼群", SpiderBrood="蛛群", Armory="军械", Manpower="兵源",
    WarhorsePool="战马", SkyAeriePool="飞行骑兵", SpiceGold="香料金", AlchemyPowder="炼金火药", CamelSerpentPool="蛇驼", EaglePool="巨鹰",
    Zeal="狂热", SanctifiedArmory="祝圣军械", SanctumAerie="圣廷飞行骑兵", EmergencyRepairFund="应急维修专款", StrategicCrowns="首都战略储备" };
F.uiAmount <- function( key,n )
{
    if (key=="StrategicCrowns" || key=="EmergencyRepairFund") return n+" 克朗";
    local u=::Math.abs(n);
    return (n<0?"−":"")+(u/4)+["",".25",".5",".75"][u%4];
};
F.uiOrigin <- function( h )
{
    if (h==null || !this.uiKnown(h)) return "未确认据点";
    return h.Name;
};
F.uiDayWatch <- function( h,d )
{
    if (!("Yesterday" in h))
    {
        h.Yesterday <- clone h.Balance;
        h.Delta <- {};
    }
    foreach (key,n in h.Balance) { h.Delta[key] <- n-h.Yesterday[key];h.Yesterday[key]=n; }
};
F.Hooks.Day.push(@(h,d) F.uiDayWatch(h,d));
F.batScouts <- function()
{
    local out=[],h=this.getHub("court");
    if (!this.canCourt("monopoly","bat") || !this.courtAlive() || !S.Flight.isEnabled() || !this.operating(h,0)) return out;
    local fac=::World.FactionManager.getFaction(h.Owner);
    if (fac==null) return out;
    foreach (p in fac.getUnits())
    {
        if (p==null || ::MSU.isNull(p) || !p.isAlive() || !p.isParty() || p.isInCombat()) continue;
        foreach (t in p.getTroops())
        {
            if (t.Script!="scripts/entity/tactical/enemies/goblin_bat_rider" && t.Script!="scripts/entity/tactical/enemies/goblin_sky_hunter" &&
                !("FH_Profile" in t && (t.FH_Profile.Mount=="sky_hunter_bat" || t.FH_Profile.Mount=="cave_bat"))) continue;
            out.push(p);
            break;
        }
    }
    return out;
};
F.aerialSource <- function( p,scouts,eagles,limit )
{
    local t=p.getTile();
    if (eagles && (t.SquareCoords.Y<limit || this.dune(t))) return "葬鹰远征坛";
    foreach (observer in scouts)
    {
        if (observer.getID()==p.getID() || observer.getFaction()==p.getFaction()) continue;
        if (observer.isAbleToSee(p)) return "夜蝠派";
    }
    return "";
};
F.aerialWatch <- function( journal, hr )
{
    // Only run for an earned service. Store sightings, never a live position or a hidden destination.
    if (!("Aerial" in journal)) journal.Aerial <- {};
    local seen=journal.Aerial;
    foreach (uid,r in clone seen)
        if (hr-r.Time>=24 || this.entity(r.ID)==null)
        {
            if (journal.Follow==uid) journal.Follow="";
            delete seen[uid];
        }
    if (!S.isActive() || !S.Flight.isEnabled()) return;
    local scouts=this.batScouts(), eagles=false;
    foreach (h in this.hubs("south"))
    {
        if (!h.Frozen) continue;
        local town=this.site(h);
        if (town!=null && town.getFlags().get("ConquestUpgrade")=="eagle_altar" && S.conquestSpec(town).Capital) { eagles=true; break; }
    }
    if (!eagles && scouts.len()==0) return;
    local limit=::World.getMapSize().Y*3/10, player=::World.State.getPlayer();
    foreach (fac in ::World.FactionManager.getFactions())
    {
        if (fac==null || ::MSU.isNull(fac)) continue;
        foreach (p in fac.getUnits())
        {
            if (p==null || ::MSU.isNull(p) || !p.isAlive() || !p.isParty() || p.getID()==player.getID() || p.isAlliedWithPlayer()) continue;
            local uid="sight."+p.getID(),g=p.getFlags().get("FH_Group");
            if (g!=null && g in journal.Reports && journal.Reports[g].Time==hr)
            {
                if (uid in seen) delete seen[uid];
                continue;
            }
            local source=this.aerialSource(p,scouts,eagles,limit);
            if (source=="") continue;
            local pt=p.getTile().SquareCoords, n=p.getTroops().len(), low=::Math.max(1,n-n%4);
            seen[uid] <- { ID=p.getID(),Name=p.getName(),Source=source,Time=hr,X=pt.X,Y=pt.Y,Hint=low+"–"+(low+4) };
        }
    }
};
F.uiAerial <- function( m,uid,r )
{
    local t=::World.getTileSquare(r.X,r.Y),ago=this.D.Day*24+::World.getTime().Hours-r.Time;
    if (ago>=24) return;
    local txt=r.Source+" · "+(ago==0?"空中目击":"最后目击");
    local desc="观测于第 "+(r.Time/24)+" 天 "+(r.Time%24)+" 时。估计 "+r.Hint+" 人。\n仅定位到上报位置，24 小时后失效。";
    local row=this.uiLine(m,uid,r.Name,txt,desc,"scout",t.getDistanceTo(::World.State.getPlayer().getTile()),r.Time/24+1,r.Source);
    this.uiLocate(row,t,r.Source+"目击 · "+r.Name);
};
F.uiWatch <- function()
{
    if (!this.windowReady()) return;
    local journal=this.milPage(),hr=this.D.Day*24+::World.getTime().Hours;
    if (journal.Last==hr) return;
    journal.Last=hr;
    foreach (uid,obs in clone journal.Reports)
    {
        if (obs.Lost || !(uid in this.D.Parties))
        {
            if (!obs.Lost) { obs.Lost=true; obs.Time=hr; }
            if (journal.Follow==uid) { journal.Follow="";this.notify("追踪目标已经离场。"); }
            if (hr-obs.Time>72) delete journal.Reports[uid];
        }
    }
    foreach (uid,g in this.D.Parties)
    {
        local p=this.liveGroup(uid);
        if (p==null || g.Kind=="escort" || !this.uiVisible(p)) continue;
        local h=this.getHub(g.Source), dest=this.entity(g.Destination), t=p.getTile().SquareCoords;
        if (h==null) continue;
        local seen=dest!=null && (dest.isDiscovered() || this.uiVisible(dest));
        local n=p.getTroops().len(), lower=::Math.max(1,n-(n%4)), label=p.getName();
        if (!this.uiKnown(h)) label=this.SideNames[h.Kind]+"部队";
        local end=seen?dest.getName():"去向不明", eta=0;
        if (seen && "Trip" in g && g.Trip.To==this.worldTileKey(dest.getTile()))
            eta=::Math.max(1,(g.Trip.Hours+g.Trip.At-hr+23)/24);
        journal.Reports[uid] <- { Name=label, Side=this.SideNames[h.Kind], X=t.X,Y=t.Y, Time=hr, State=g.State, Kind=g.Kind,
            Source=this.uiOrigin(h), Target=end, ETA=eta, Hint=lower+"–"+(lower+4), Lost=false, Cargo=g.Cargo!="" };
    }
    this.aerialWatch(journal,hr);
};
F.Hooks.Hour.push(@() F.uiWatch());
B.help <- function( m,w )
{
    m.hint="在 MSU 设置的快捷键页可修改或解除绑定。返回可继续查看军情。";
    local keys=F.uiKey("open_faction_intel"),book=F.uiKey("open_ledger"),assault=F.uiKey("assault"),patrol=F.uiKey("command_patrol");
    F.uiLine(m,"intro","战区军情","["+keys+"]　查看情报与行动","点击大地图上的军情按钮即可使用。选择一条消息查看来源、时限和建议。定位只移动视角，追踪置顶最新目击，不会自动行军。没有新消息时，旧标记会过期。\n\n"+(F.uiConflict()?"军情键已冲突，请改绑。":"军情键可在 MSU 设置中绑定。"),"intel");
    local tour=F.uiLine(m,"guide","重看引导","三步看懂军情窗口","左边选类别，中间选一条，右边办理。引导只作说明，不会改动任何设置。","returning");
    F.uiButton(tour,"重看引导",function()
    {
        local w=F.Window;
        w.Stack.clear();
        w.Guide=true;
        return F.windowPage("news",F.tabLabel("news"),"","",false);
    });
    F.uiLine(m,"book",S.isActive()?"亡者营地":"坐骑整备","["+book+"]　打开或关闭",S.isActive()?"亡者营地首页可切换到军情页，返回后继续查账。坐骑整备提供装备对比、确定与撤销。":"拥有坐骑、鞍甲、待领坐骑或已骑乘的队员时可打开整备。换装后确定生效，撤销放弃草稿。","available");
    F.uiLine(m,"town","攻城与领地","["+assault+"]　靠近城镇至 1 格内","在城镇或相邻格打开攻城预览或领地管理。查看不宣战。要塞使用原有入口。受管设施请从据点页查看。","sites");
    if (S.isActive()) F.uiLine(m,"command","巡逻队军令","["+patrol+"]　靠近队伍至 2 格内","可征调或归建。付费队预付 300 克朗和 1 防腐尸骸。军事贡赋免付 7 天，仍占名额。"+(S.patrolSharesConquestKey()?"当前与攻城共用快捷键，同页分组显示。":"当前与攻城分别绑定。"),"military");
    F.uiLine(m,"night","设施与夜袭","据点与设施 → 设施 → 地图定位","先找出设施，再靠近目标。夜袭和破坏受昼夜、距离、起源及委托限制。离开城镇前检查装备和粮食。","cut");
    if (S.isActive() && F.on("GoblinPaleDiplomacy"))
    {
        local c=F.D.Court;
        local text="商业声望达到 "+c.Renown+" 或拥有一座古堡。";
        text+="到已发现的王庭 2 格内请求觐见，昼夜均可。";
        if (F.on("CrisisLink")) text+="也可在夜间的空旷野外等候使者，扎营时仍有机会。";
        if (c.RefuseUntil>F.D.Day) text+="拒绝后需等到第 "+c.RefuseUntil+" 天。";
        if (c.AlertUntil>F.D.Day) text+="王庭戒备至第 "+c.AlertUntil+" 天。";
        text+="接到邀请后，亲手击败兽人飞龙骑手或圣廷高级将领，带投名状到王庭签约。";
        if ("HumanSlaveCapture" in ::getroottable()) text+="\n《暗夜牙行》需已签密约、夜间、仓库至少两名有效俘虏，并开启俘虏事件。";
        F.uiLine(m,"help.pact","暗夜密约与牙行",F.signed()?"已签约":c.Invited?"已获邀":"尚未获邀",text,"signet");
    }
    if (S.isActive() && F.on("OrcHub"))
    {
        local text="《驱虎吞狼》需已签密约。委托王庭侦察兽人巨垒或其巡军，在情报有效期内在「据点与设施」远程改道。";
        if ("HumanSlaveCapture" in ::getroottable() && "rescueRadius" in ::HumanSlaveCapture)
            text+="\n《颅堆血斗场的活靶》需开启俘虏事件，携带至少两名有效俘虏进入兽人巨垒 "+::HumanSlaveCapture.rescueRadius()+" 格内。冷却 10 天，刚救出的俘虏 10 天内不计。";
        F.uiLine(m,"help.orcs","兽人部落事件","侦察情报与俘虏",text,"supply");
    }
    if (S.isActive() && F.on("CrisisLink"))
        F.uiLine(m,"help.signet","弱势家族内应与圣廷焚巢","贵族内战 · 王庭求援",
            "贵族内战期间，缺兵或失去附属设施的家族可能派来内应。收下纹章戒后在「合同与比武」追踪车队，须在十天内截获。\n签署暗夜密约后，圣廷焚巢队出发时可在「领地与盟约」的王庭条目里主动截击，关闭敌方骑兵仍可步战。","distress");
    F.uiLine(m,"shortcuts","返回与改键","Esc 退一级，右上角 × 关闭","确认框默认取消。可在模组设置的「亡灵主宰」和「征战与攻城」页修改快捷键。输入文字和其他剧情中不响应。","returning");
};
F.NewsText <- { vengeance="复仇战报", change="战后余波", trader="行商来访", warning="远征预警", distress="限时求援", escape="败逃消息", tournament="皇家比武", relief="增援到达", restore="复国动向", supply="调拨在途",
    loss="战损", crisis="天灾动向", captured="领地易主", formation="大军集结", mobilized="动员", army="部队出动", raid="设施遇袭", war="战争动向" };
// Groups of the threat page. "old" stays out of the default list.
F.NewsGroups <- { todo="只看待办", crisis="天灾进度", old="旧战报" };
F.addSignal <- function( m,n )
{
    local loc=n.TargetID>0?this.entity(n.TargetID):null, known=loc!=null && (loc.isDiscovered() || this.uiVisible(loc));
    local h=this.getHub(n.Hub), stale=this.D.Day>n.Until, alarm=!stale && (n.Key=="warning" || n.Key=="distress");
    local title=n.Key in this.NewsText?this.NewsText[n.Key]:"战区消息";
    local who=n.Source, where=known?n.Target:"边境", left=stale?"已过期":this.uiLeft(n.Until);
    local when="第 "+n.Until+" 天"+(stale?"，已过期":"，"+left), facts=[["日期","第 "+n.Day+" 天",""]], body="";
    if (n.Key=="warning") facts=[["谁出兵",who,""],["打哪里",where,known?"":"目标还没探明"],["出发",when,""],["能做什么","警戒补给线","也可以先袭击军械或飞行骑兵设施"]];
    else if (n.Key=="distress") facts=[["谁求援",who,""],["在哪里",where,known?"":"地点还没探明"],["截止",when,""],["能做什么","到王庭议事厅核对受袭分巢",""]];
    else if (n.Key=="tournament") facts=[["主办地",where,""],["换届",when,""],["能做什么","在主办地登记出战名单",""]];
    else if (["vengeance","change","trader","restore","captured"].find(n.Key)!=null) body=n.Mission;
    else facts.extend([["来源",who,""],["有效",when,"请和最近一次目击对照着看"]]);
    local r=this.uiLine(m,n.UID,title+" · "+where,(where==who?"":who+"　")+left,body,stale?"expired":alarm?"threat":"intel",known?this.travelDist(loc):9999,n.Until,alarm?this.NewsGroups.todo:"");
    r.facts=facts;
    if (!stale && ["trader","change","vengeance","distress"].find(n.Key)!=null) r.icon=n.Key;
    if (["trader","vengeance","distress"].find(n.Key)!=null) r.art=this.uiArt(n.Key);
    if (n.Key=="change" && !stale)
    {
        local source=this.getHub(n.ActionUID);
        if (source!=null && source.Kind=="north") r.icon="deserters";
        if (source!=null && source.Kind=="court") r.icon="strays";
    }
    r.highlight=alarm;
    if (!stale && known) this.uiLocate(r,loc.getTile());
    if (!stale && h!=null && this.uiKnown(h))
    {
        this.uiLink(r,"查看补给线","facilities",h.UID,h);
        this.uiButton(r,n.Key=="trader"?"查看行商":n.Key=="warning"?"查看出兵据点":"查看据点",@() F.windowPage("sites",F.tabLabel("sites"),"",n.Hub));
    }
    if (n.Key=="tournament") this.uiLink(r,"比武赛程","jobs");
    if (n.Key=="distress" && !stale)
    {
        local active="ActionUID" in n && n.ActionUID in this.D.Parties && this.purgeLink(this.D.Parties[n.ActionUID])!=null;
        local focus=active?"purge."+n.ActionUID:"tribute";
        this.uiButton(r,"王庭求援",@() F.windowPage("order","王庭议事","court",focus));
    }
};
// The invasion itself, with the obelisks of this round.
F.uiCrisis <- function( m )
{
    local c="campaign" in this?this.campaign():null, from=m.rows.len(), d=this.D.Crises;
    if (c==null) return;
    local winter=c.Kind=="barbarian", force=::Math.round(::World.FactionManager.getGreaterEvil().Strength);
    local r=this.uiLine(m,"crisis."+d.Epoch,winter?"野蛮人入侵":"冥界王权","第 "+d.Epoch+" 轮 · 剩余强度 "+force,"","threat");
    r.art=this.frontArt(c.Kind);
    r.facts=[["剩余强度",force.tostring(),"减到 0，这一轮就结束"]];
    if (winter) r.facts.extend([["已毁设施",d.Nests+" / 3",""],["击溃先锋",d.Vanguards+" / 2","每次都按当时的剩余强度结算"]]);
    else
    {
        r.icon="skills/fh_imperium.png";
        r.facts.extend([["冥界威压",c.Pressure+" / 100",""],["到 30","导师诅咒疲劳 −25%",""],["到 60","篡令夺军与黑石冥金锻造",""],["到 85","普通古帝士兵开战时军魂动摇",""]]);
        foreach (o in c.Obelisks) if (this.liveObelisk(c,o)) this.uiWell(m,o);
    }
    for (local i=from;i<m.rows.len();++i) m.rows[i].group=this.NewsGroups.crisis;
};
F.uiHistory <- function( m )
{
    local from=m.rows.len();
    for (local i=this.D.MissionLog.len()-1;i>=0;--i)
    {
        local n=this.D.MissionLog[i];
        this.uiLine(m,"event."+i,"第 "+n.Day+" 天 · 战报",n.Message,n.Message,"intel");
    }
    foreach (uid,j in this.D.Cases) if (j.Stage=="closed" && (j.Announced || j.Active))
    {
        local r=this.uiLine(m,uid,j.Name+" · "+(j.Night?"无灯夜":"灯下点名"),"第 "+j.ClosedDay+" 天结案",this.lampOutcome(j),"bowl");
        if (j.CampUntil>this.lampHours() && this.entity(j.KnownSite)!=null) this.uiLocate(r,this.entity(j.KnownSite).getTile(),"目击地点",false);
    }
    for (local i=from;i<m.rows.len();++i) m.rows[i].group=this.NewsGroups.old;
};
B.news <- function( m,w )
{
    m.all="最近消息";
    m.later=F.NewsGroups.old;
    if (m.filter==F.NewsGroups.todo) m.order=2;
    F.uiSignets(m);
    foreach (r in m.rows) r.group="";
    m.hint="仅显示已知地点和近期目击。旧战报和天灾进度用左上角的筛选切换。";
    for (local pass=0;pass<=1;++pass)
    {
        for (local i=F.D.News.len()-1;i>=0 && m.rows.len()<60;--i)
        {
            local n=F.D.News[i], important=(n.Key=="warning" || n.Key=="distress") && n.Until>=F.D.Day;
            if (important!=(pass==0) || n.Until<F.D.Day-3) continue;
            F.addSignal(m,n);
        }
        if (pass==0) F.uiCrisis(m);
    }
    foreach (uid,j in F.D.Cases) if (j.Announced && j.Stage!="closed" && j.Outcome=="")
    {
        local row=F.uiLine(m,uid,j.Night?"无灯夜":"灯下点名",j.Name+" · 线索 "+j.Clues+"/3","守夜人正在等人回村。线索将在第 "+j.DueDay+" 天失效。","bowl",F.travelDist(F.entity(j.TargetTownUID)),j.DueDay);
        F.uiLink(row,"查看详情","case",uid);
    }
    if (m.rows.len()==0)
    {
        local r=F.uiLine(m,"first","没有紧急军报","留意附近部队与商路","向各城镇打听消息，或选「据点与设施」查看已知补给线。","intel");
        F.uiLink(r,"查看据点","sites");
        F.uiLink(r,"附近行动","local");
    }
    F.uiHistory(m);
};
F.uiForce <- function( p )
{
    local id="p"+p.getID(),c=this.D.Court;
    if ("Intel" in c && id in c.Intel && c.Intel[id].Until>this.D.Day && this.validTrick(c.Intel[id]))
    {
        local r=c.Intel[id],n=r.Data;
        return ["兵力",n.Total+" 人，骑乘 "+n.Mounted+"，飞行骑兵 "+n.Flight+"，冠军 "+n.Champions,"暗洞蝠群第 "+r.Day+" 天侦察"];
    }
    if (!this.uiVisible(p)) return ["兵力","还不清楚","走到看得见的地方，就能估出人数"+(this.canCourt("market")?"。也可以请王庭派蝠群侦察":"")];
    local n=this.inspectSquad(p);
    return ["兵力","目击估计 "+::Math.max(1,n.Total-3)+"–"+(n.Total+3)+" 人",n.Flight>0?"有空中单位":"没看到空中单位"];
};
F.uiTroops <- function( p )
{
    local f=this.uiForce(p);
    return f[0]+"　"+f[1]+"。\n"+f[2]+"。";
};
// How a side stands towards the company right now: tag colour, tag, value, list group, what it means.
F.uiTie <- function( fac )
{
    if (fac==null) return ["calm","无主","没有势力占据","中立",""];
    if (!fac.isAlliedWithPlayer()) return ["foe","敌对","敌对","敌对","野外部队会来攻击"];
    local n=::Math.round(fac.getPlayerRelation());
    return [n>=70?"pact":"calm",n>=70?"友好":"中立",(n>=70?"友好，":"中立，")+n+" / 100",n>=70?"友好与盟约":"中立","野外部队不会主动攻击"];
};
F.uiStance <- function( h )
{
    if (h.Route=="necropolis" || !this.isLocation(h) && C.isOwnedByPlayer(this.site(h))) return ["own","己方","你的领地","己方",""];
    if (!this.occupied(h))
    {
        if (h.Kind=="court" && this.signed()) return ["pact","盟约","暗夜密约有效","友好与盟约","可以到王庭议事"];
        if (h.Kind=="barbarian" && this.on("BarbarianHub"))
        {
            local n=this.frontierState().NorthRelation, tag=this.northStanding(n);
            if (!this.northNeutral()) return ["foe",tag=="血仇"?tag:"敌对",tag+"，"+n+" / 100","敌对","北地人会来攻击"];
            return [n>=50?"pact":"calm",tag,tag+"，"+n+" / 100",n>=50?"友好与盟约":"中立","可以进营往来"];
        }
    }
    return this.uiTie(::World.FactionManager.getFaction(h.Owner));
};
F.TownReason <- "走到城下 1 格内才能用";
F.SiteReason <- "走到 2 格内才能用";
F.hasInsider <- function( h )
{
    return S.isActive() && h!=null && h.Kind=="north" && "Insider" in h && h.Insider==h.Epoch && this.freshHome(h);
};
F.gateReady <- function( h )
{
    return this.hasInsider(h) && "Gate" in h && h.Gate==h.Epoch && (!("GateUsed" in h) || h.GateUsed!=h.Epoch);
};
F.uiInsider <- function( row,h,d )
{
    if (!this.hasInsider(h)) return;
    local ready=this.gateReady(h), spent="GateUsed" in h && h.GateUsed==h.Epoch;
    local distance=d>1?this.TownReason:"";
    row.body+="\n腐化内应　"+(spent?"已经调离卫兵，仍可从暗门购物。":ready?"下次攻城时将迟滞后队。":"可从暗门购物，也可令内应迟滞后队一次。");
    this.uiLink(row,"暗门购物","store",h.UID,h,distance!=""?distance:h.Siege?"围城期间暗门封闭。":"");
    if (spent) return;
    this.uiButton(row,ready?"撤回密令":"内应迟滞后队",function()
    {
        if (!F.hasInsider(h) || F.travelDist(F.site(h))>1 || ready!=F.gateReady(h) || "GateUsed" in h && h.GateUsed==h.Epoch) return false;
        h.Gate <- ready?-1:h.Epoch;
        return ready?"密令已撤回。":"密令已送达。实际攻城前可撤回。";
    },ready?"撤回命令，保留这次机会。":"下次攻城时守军一次入场，超过 24 人的部分在前三回合无法行动。实际开战后消耗这次机会。",distance,h);
};
F.siteIcon <- function( h )
{
    // Use the coat of arms assigned by this campaign, even if the keep is occupied.
    if (h.Kind=="north" || h.Kind=="south")
    {
        local f=::World.FactionManager.getFaction(h.Original);
        if (f!=null)
        {
            local icon=f.getUIBanner();
            if (icon!=null && icon!="") return icon;
        }
    }
    return "capital_"+h.Kind;
};
F.uiSitesRow <- function( m,h )
{
    local s=this.site(h);
    if (s==null || !this.uiKnown(h)) return null;
    local taken=this.occupied(h), owner=::World.FactionManager.getFaction(h.Owner), tie=this.uiStance(h), count=0, total=h.Children.len();
    foreach (a in h.Children) if (a.Active) ++count;
    local desc="", facts=[["控制方",owner==null?"无主":owner.getName(),""],["关系",tie[2],tie[4]]];
    if (total>0) facts.push(["设施",total+" 座，"+(count==total?"都在运作":count==0?"全部停工":"其中 "+count+" 座在运作"),""]);
    facts.push(this.uiForce(s));
    local own=h.Route=="necropolis" || !this.isLocation(h) && C.isOwnedByPlayer(s);
    if (own || this.uiVisible(s))
    {
        if (!taken && "DefenseLine" in h && h.Kind in this.Lines) facts.push(["驻防",this.Lines[h.Kind].Guard[h.DefenseLine][0],""]);
        if (!own && (!h.Frozen || taken && this.guardCount(h)>0)) desc+="\n"+this.assaultPreview(h);
        if (own) facts.push(["资金","战略储备和战团钱袋分账","冻结的资金不能领取"]);
        else if (taken) facts.extend([["原主",this.houseName(h.Original),""],["反攻",!("Retake" in h)?"没看到集结":h.Retake.Party!=""?"复国军正在途中":h.Retake.Warned && h.Reconquest>this.D.Day?"预计第 "+h.Reconquest+" 天出发":"没看到集结",""]]);
        else facts.push(["动向",h.Plan==null?"没看到集结":"正在集结",""]);
    }
    if ("ShortageUntil" in h && this.D.Day<h.ShortageUntil) facts.push(["物价","军械与鞍甲涨价 10%","第 "+h.ShortageUntil+" 天恢复"]);
    if ("RefugeUntil" in h && this.D.Day<h.RefugeUntil) facts.push(["协防","圣廷余部协防至第 "+h.RefugeUntil+" 天",""]);
    local trader=s.getFlags().getAsInt("FH_TraderUntil");
    if (own && S.conquestSpec(s).Capital && s.getFlags().has("FH_StableFrom") && this.D.Day>=s.getFlags().getAsInt("FH_StableFrom")+10)
        facts.push(["亡灵驻防",h.Kind=="court"?"巢都已稳固":"守城战增援 2 名古代亡灵",""]);
    local commanders=this.commanderInfo(h);
    local loc=this.travelDist(s), row=this.uiLine(m,h.UID,h.Name,this.uiWhere(s),desc,this.siteIcon(h),loc,99999,tie[3]);
    row.rel=[tie[0],tie[1]];
    row.flag=h.Siege?"被围困":taken?"被占领":h.Frozen?"停产":"";
    row.facts=facts;
    if (commanders!="") row.commanders <- commanders;
    if (this.isFrontier(h.Kind)) this.frontierButtons(row,h,s,loc,own);
        else if (h.Kind!="holy") row.art=this.uiArt(h.Kind+(::World.getTime().IsDaytime?"_day":"_night"));
    this.uiLocate(row,s.getTile());
    this.uiLink(row,"设施","facilities",h.UID,h);
    if (own && trader>this.D.Day && s.getFlags().get("FH_TradeUsed")!=true && h.Kind in this.traderStock && S.conquestSpec(s).Capital)
    {
        local stock=this.traderStock[h.Kind];
        row.market <- stock[1]+" ×"+stock[2]+"　350 克朗\n第 "+trader+" 天离开";
        row.art=this.uiArt("trader");
        this.uiButton(row,"行商交易",@() F.capitalTrade(h,s,trader),stock[1]+" ×"+stock[2]+"，350 克朗。第 "+trader+" 天离开。",
            h.Siege?"围城中无法交易。":loc>1?this.TownReason : ::World.Assets.getMoney()<350?"克朗不足。":"",h);
    }
    if (own) this.uiLink(row,"资源与预留","balances",h.UID,h);
    if (!this.isLocation(h))
    {
        this.uiButton(row,own?"领地管理":"攻城预览",@() F.travelDist(s)<=1 && C.openSite(s),"",loc>1?this.TownReason:"",h,true);
        if (this.hasInsider(h)) this.uiInsider(row,h,loc);
        else this.uiShelves(row,h,loc);
    }
    if (this.signed() && h.Kind=="court") this.uiLink(row,"议事厅","order",h.UID,h);
    if (this.canCourt("market") && this.trickTarget(s)) this.uiLink(row,"侦察与暗算","scheme",s.getID().tostring(),h);
    return row;
};
B.sites <- function( m,w )
{
    m.all="全部关系";
    m.hint="只列出已经发现的据点。方向以战团所在位置为准。";
    foreach (h in F.hubs())
    {
        local row=F.uiSitesRow(m,h);
        if (row!=null && F.isTribe(h.Kind) && "uiTribeTalk" in F) F.uiTribeTalk(m,h,row);
    }
    if ("uiFarKin" in F) F.uiFarKin(m);
    F.uiBlank(m,"还没有发现据点","这里列出贵族主堡、南方城邦和各族营地。\n沿道路走近，看见后就会列在这里。","附近行动","local");
};
F.raidBlock <- function( h,a )
{
    if (h==null || !this.freshHome(h) || a==null || !a.Active || this.entity(a.ID)==null) return "这座设施现在不能攻击。";
    if (this.locked(a.UID)) return "已有委托或战事锁定了这里。";
    if (h.Kind=="court" && this.signed() || h.Kind=="holy" && !this.holyAlive()) return "当前关系不允许袭击。";
    if (h.Kind!="court" && !this.isFrontier(h.Kind) && a.Index==0 && (!S.isActive() || ::World.getTime().IsDaytime)) return !S.isActive()?"只有亡灵主宰起源能夜袭这里":this.atBuilding(this.entity(a.ID))?"入夜后才能用":"夜里走到 2 格内才能用";
    if (!this.atBuilding(this.entity(a.ID))) return !this.isFrontier(h.Kind) && h.Kind!="court" && a.Index==0?"夜里走到 2 格内才能用":this.SiteReason;
    return "";
};
// What razing each facility does. One "label|value|note" per line.
F.FacilityEffects <- {
    noble_royal_aerie="守军|主堡少 6 名飞行骑兵|贵族飞马骑士 5、皇家狮鹫骑士 1\n补给|截断发往圣廷的空运\n首次拆毁|1–2 只皇家飞马或狮鹫|启用飞行时才有，亡灵起源得到残骸",
    noble_warhorse_stud="补给|战马断供\n敌军|野外不再出动重骑和飞行骑兵",
    noble_armory_foundry="守军|护甲不再自动修复，精锐断了军械\n敌军|主堡暂停派出高级骑兵",
    noble_levy_manor="守军|主堡少 5 人|重步兵 4、戟兵 1\n补员|主堡守军补员速度减半",
    southern_eagle_spire="守军|城邦少 3 名巨鹰射手\n竞技场|巨鹰局停办\n首次拆毁|1–2 只沙漠巨鹰或黄金巨鹰|启用飞行时才有，亡灵起源得到残骸",
    southern_serpent_menagerie="补给|蛇驼断供\n敌军|南方骑兵编组不再出动\n竞技场|猛兽局停办",
    southern_alchemy_works="守军|城邦少 3 名炮兵|臼炮 1、工程师 2\n敌军|火炮编组暂停\n兑换|炼金坊材料兑换暂停",
    southern_spice_oasis="守军|主城少 5 人|征召兵 2、负债者 3\n产出|香料金断绝",
    goblin_court_nest_bat="守军|王庭少 5 人|地精猎空蝠骑 1、地精暗洞蝠骑手 2、地精伏击者 2\n首领|大萨满战中不能召蝠\n天灾|绿皮天灾强度减少|按拆毁顺序，减去本轮剩余强度的 8%、8%、4%",
    goblin_court_nest_wolf="守军|王庭少 6 人|狼骑 3、地精伏击者 3\n天灾|绿皮天灾强度减少|按拆毁顺序，减去本轮剩余强度的 8%、8%、4%",
    goblin_court_nest_spider="守军|王庭少 8 人|蛛骑 2、暗洞巨蛛 3、地精伏击者 3\n天灾|绿皮天灾强度减少|按拆毁顺序，减去本轮剩余强度的 8%、8%、4%",
    "crusader_hub.pegasus_sanctuary":"补给|圣廷飞马和狮鹫断供\n首次拆毁|1–2 只圣廷飞马或狮鹫|启用飞行时才有，亡灵起源得到残骸",
    "crusader_hub.consecration_forge":"补给|祝圣军械断供，护甲不再修复\n敌军|圣廷飞行骑兵大队不再出动",
    "crusader_hub.inquisition_abbey":"守军|少 4 名苦修僧侣\n补给|狂热断产，圣殿骑士不再补员",
    barbarian_mammoth_pen="守军|少 4 人|其中有猛犸和冰霜巨魔\n敌军|霜鬃大汗与猛犸骑手全部失去坐骑\n首次拆毁|必得 1 头冻原猛犸坐骑\n每次拆毁|猛犸象牙\n关系|北地关系 −15\n天灾|野蛮人入侵强度减少|按拆毁顺序，减去本轮剩余强度的 8%、8%、4%",
    barbarian_frost_aerie="守军|少 4 人\n敌军|寒岭鹰骑和巨鹰降为步战掷斧手|守军和外派队伍都算\n每次拆毁|2 份寒岭霜羽\n关系|北地关系 −15\n天灾|野蛮人入侵强度减少|按拆毁顺序，减去本轮剩余强度的 8%、8%、4%",
    barbarian_war_totem="守军|少 4 人|破铁者 2、战歌者 2\n产出|部众和储备金断绝\n关系|北地关系 −15\n天灾|野蛮人入侵强度减少|按拆毁顺序，减去本轮剩余强度的 8%、8%、4%",
    bloodfang_boar_pen="守军|少 4 名战猪骑手\n敌军|铁颚督军与血牙重骑全部失去坐骑\n威慑|血牙部 +8",
    bloodfang_rock_pit="守军|少 4 人|岩石巨魔 1、狂战士 3\n敌军|岩石巨魔不再外派和补充\n威慑|血牙部 +8",
    bloodfang_forge="守军|少 4 名兽人战士\n每次拆毁|1 块黑铁粗铸锭\n兑换|停产期间，血牙部不换铁\n威慑|血牙部 +8",
    mirefang_wyvern_nest="守军|少 4 人|野生双足飞龙 2、兽人翼袭手 2\n敌军|腐鳞龙酋失去坐骑，飞龙单位降为步战兽人\n每次拆毁|1 份飞龙鳞片\n兑换|飞龙巢材交换暂停\n威慑|腐鳞毒沼氏族 +8",
    mirefang_bog_pit="守军|少 4 人|锁链沼泽巨魔 1、兽人战士 3\n敌军|沼泽巨魔不再外派和补充\n威慑|腐鳞毒沼氏族 +8",
    mirefang_totem="守军|少 4 人|萨满 1、狂战士 3\n敌军|萨满不再外派\n机关|守军没有战前巫骨图腾\n威慑|腐鳞毒沼氏族 +8",
    skullsplitter_pit="守军|少 4 人|铁疤狂暴巨兵 1、赤疤剥皮手 3\n机关|守军没有战前狂战赤菇\n每次拆毁|1 份狂战赤菇\n威慑|赤疤狂战群 +8",
    skullsplitter_boar_pen="守军|少 4 名赤疤狂猪掠骑\n敌军|狂猪掠骑全部失去坐骑，降为赤疤剥皮手|本营和外派队伍都算\n威慑|赤疤狂战群 +8",
    skullsplitter_slag="守军|少 4 名赤疤剥皮手\n产出|每天少 200 克朗战略储备金\n威慑|赤疤狂战群 +8",
    undead_siphon_obelisk="守军|少 4 人|死灵学者 2、古代军团士兵 2\n敌军|古代祭司和死灵领主不再外派\n首领|古帝守战召唤由 2 次减为 1 次\n天灾|亡灵天灾剩余强度 −12%|粉碎或虹吸完成时结算",
    undead_legion_foundry="守军|少 8 名精锐|古代仪仗兵 6、古代十夫长 2\n敌军|半数外派精锐降为古代军团士兵|古代仪仗兵，和持长柄的古代资深老兵\n每次拆毁|1 份黑石冥金残片",
    undead_chariot_ossuary="守军|少 4 人|石像鬼 2、骑骸骨战马的古代仪仗兵 2\n敌军|征服者与军团长、百夫长全部失去坐骑\n每次拆毁|1 份黑石冥金残片"
};
F.uiChild <- function( m,h,a )
{
    local p=this.entity(a.ID);
    if (p==null || !p.isDiscovered() && !this.uiVisible(p) && !(h.Kind=="court" && this.signed()) && !h.Frozen) return;
    if (h.Kind=="undead" && this.obelisk(a.UID)!=null) return this.uiWell(m,this.obelisk(a.UID));
    local def=this.Facilities[h.Kind][a.Index], status=a.Active?"正常运作":a.Job==null?"等工兵来修":a.Job.Due==0?"工兵在路上":"修到第 "+a.Job.Due+" 天", income="", tie=this.uiStance(h);
    foreach (key,n in def.Income) income+=(income==""?"":"、")+this.PoolTitles[key]+" "+this.uiAmount(key,n);
    if (def.Gold>0) income+=(income==""?"":"、")+"战略储备 "+def.Gold+" 克朗";
    local facts=[["所属",h.Name,""],["状态",status,""],["每日产出",income==""?"没有":income,h.Kind=="court"?"送到王庭以后才能动用":""],["被毁以后","产出中断，不再补员","工兵抵达后，2 至 5 天修好"]];
    local row=this.uiLine(m,a.UID,def.Name,status+" · "+this.uiWhere(p),"",a.Active?"sites":"construction",this.travelDist(p),a.Job==null?99999:a.Job.Due,tie[3]);
    row.rel=[tie[0],tie[1]];
    row.facts=facts;
    if (def.Role in this.FacilityEffects) row.sheets <- [["概况",facts],["拆毁回报",this.uiFacts(this.FacilityEffects[def.Role])]];
    this.uiLocate(row,p.getTile());
    this.uiButton(row,h.Kind!="court" && !this.isFrontier(h.Kind) && a.Index==0?"夜袭":"攻击设施",@() F.raidBlock(h,a)=="" && F.startRaid(a.UID),
        "攻击"+def.Name+"会进入实战，可能招致报复。获胜后破坏设施，中断补给。",this.raidBlock(h,a),h,true);
};
B.facilities <- function( m,w )
{
    local h=F.getHub(w.Object);
    if (h==null || !F.uiKnown(h)) return;
    foreach (a in h.Children) F.uiChild(m,h,a);
    m.empty="尚未查明设施位置。";
};
B.balances <- function( m,w )
{
    local h=F.getHub(w.Object), s=F.site(h);
    if (s==null || h.Route!="necropolis" && (F.isLocation(h) || !C.isOwnedByPlayer(s))) return;
    foreach (key,n in h.Balance)
    {
        local sent=0;
        foreach (a in F.D.Shipments) if (a.TargetHubUID==h.UID && a.State=="outbound")
            foreach (item in a.Items) if (item.To==key) sent+=item.Amount;
        local fmt=@(v) F.uiAmount(key,v);
        local body="已预留　"+fmt(h.Reserved[key])+"\n可动用　"+fmt(h.Frozen?0:F.available(h,key))+
            "\n今日净变化　"+fmt("Delta" in h && key in h.Delta?h.Delta[key]:0)+"\n在途　"+fmt(sent);
        F.uiLine(m,h.UID+"_"+key,F.PoolTitles[key],fmt(n)+" / "+fmt(h.Cap[key]),body,key);
    }
};
F.uiMovement <- function( m,uid,obs )
{
    local p=this.liveGroup(uid), tracked=p!=null && this.uiVisible(p), hr=this.D.Day*24+::World.getTime().Hours;
    local faded=obs.Lost || hr-obs.Time>=24;
    local status=obs.Lost?"已离场":faded?"目击过期":tracked?"已确认":"最后目击";
    local tile=::World.getTileSquare(obs.X,obs.Y), d=tile.getDistanceTo(::World.State.getPlayer().getTile());
    local label=obs.Name, desc="第 "+(obs.Time/24)+" 天 "+(obs.Time%24)+" 时\n"+obs.Source+" → "+obs.Target+
        "\n"+(obs.State=="returning"?"返航":"行进中")+"，护卫估计 "+obs.Hint+" 人。";
    if (!faded && obs.ETA>0) desc+="\n按上次所见路线估计，约 "+obs.ETA+" 天抵达。";
    if (obs.Cargo) desc+="\n运送战略物资。截击能阻断这次调拨。";
    if (tracked && uid in this.D.Parties)
    {
        local g=this.D.Parties[uid];
        local source=this.getHub(g.Source);
        if (source!=null && "Line" in g)
        {
            local lines=this.isFrontier(source.Kind)?this.FrontierLines[source.Kind]:this.Lines[source.Kind].Field;
            if (g.Line>=0 && g.Line<lines.len()) desc+="\n编制　"+lines[g.Line][0];
        }
        if (g.Cargo in this.D.Shipments)
        {
            local sh=this.D.Shipments[g.Cargo];
            foreach (x in sh.Items) desc+="\n"+this.PoolTitles[x.PoolID]+"　"+this.uiAmount(x.PoolID,x.Amount);
        }
        desc+="\n"+this.uiTroops(p);
    }
    local row=this.uiLine(m,uid,label,status+(faded?"":" · "+this.uiBearing(tile))+" · 去"+obs.Target,desc,faded?"expired":obs.State=="returning"?"returning":"supply",faded?9999:d,obs.Time/24+1,obs.Side);
    if (faded) return;
    this.uiLocate(row,tile,"第 "+(obs.Time/24)+" 天目击 · "+label);
    if (!tracked) return;
    local g=this.D.Parties[uid],h=this.getHub(g.Source);
    if (this.canCourt("market") && this.trickTarget(p)) this.uiLink(row,"侦察与暗算","scheme",p.getID().tostring(),h);
    if (p.isAlliedWithPlayer() && g.Kind!="auction")
    {
        if (g.Cargo!="") this.uiLink(row,"查看护送委托","jobs");
    }
    else if (g.PatrolRole=="" && g.Kind!="escort")
        this.uiButton(row,"截击",@() F.uiVisible(F.liveGroup(uid)) && F.intercept(uid),
            "对"+label+"发动截击。战斗会造成真实伤亡，未夺得的货物不会入库。",d>2?this.SiteReason:this.locked(uid)?"该队伍已被委托锁定。":"",h,true);
};
B.units <- function( m,w )
{
    local journal=F.milPage();
    foreach (uid,r in journal.Reports) F.uiMovement(m,uid,r);
    if ("Aerial" in journal) foreach (uid,r in journal.Aerial) F.uiAerial(m,uid,r);
    F.uiBlank(m,"近期未见军队","靠近道路和城镇，更容易遇到军队和运输队。\n看见后会记在这里，离开视野只留最后一次目击。\n目击记录 24 小时后失效。","查看据点","sites");
};
F.uiScheme <- function( m,p,key )
{
    local d=this.Tricks[key], h=this.of(p), until=key=="scout"?3:5, caption=d[0];
    local hint=key=="scout"?"清点队伍的战斗员、骑兵、空军和冠军。侦察兽人巨垒或其巡军，成功后可解锁兽人《驱虎吞狼》。":"5 天内与目标的第一次战斗生效。目标被第三方击破可退还 75% 费用。";
    local r=this.uiLine(m,key,caption,d[1]+" 克朗 · 冷却 "+d[2]+" 天",p.getName()+"\n"+hint+"\n有效期 "+until+" 天。",({scout="scouting",toxin="toxins",saddle="cut_saddle",both="sabotage"})[key]);
    local pid=p.getID(),owner=p.getFaction();
    this.uiButton(r,"委托王庭",@() F.entity(pid)!=null && F.entity(pid).getFaction()==owner && F.trickTarget(F.entity(pid)) && F.payTrick(F.entity(pid),key),
        p.getName()+"\n"+this.uiCash(d[1],hint+"冷却 "+d[2]+" 天。"),this.trickBlock(p,key),h);
};
B.scheme <- function( m,w )
{
    if (!F.canCourt("market")) return;
    local p=F.entity(w.Object.tointeger());
    if (!F.trickTarget(p)) {m.empty="目标已经离场。";return;}
    foreach (key in ["scout","toxin","saddle","both"]) F.uiScheme(m,p,key);
    m.hint=F.uiTroops(p);
};
F.uiTown <- function( m,s,near )
{
    if (s==null || !C.canTarget(s) || !s.isDiscovered() && !this.uiVisible(s)) return;
    local d=this.travelDist(s), h=this.of(s), own=C.isOwnedByPlayer(s), f=s.getFlags();
    local uid=s.getID(), epoch=f.getAsInt("FH_Epoch"), owner=C.ownerID(s);
    local title=own?"管理领地":"攻城预览", spec=S.conquestSpec(s);
    local body=own?"己方领地。"+(spec.Governed?"治理方式　"+spec.Label:"")+"\n战团、首都与维修专款分别结算。":
        "只打开攻城预览。查看驻军、预计增援与地形后，再决定是否宣战。";
    if (own && !spec.Undead)
    {
        body+="\n繁荣度 "+C.getProsperity(s)+"/"+C.MaxProsperity;
        if (C.getProsperity(s)<C.MaxProsperity)
        {
            body+="　贸易 "+f.getAsInt("ConquestTrade")+"/"+("tradeThreshold" in C ? C.tradeThreshold() : 6);
            if (f.getAsInt("ConquestNextTrade")>this.D.Day) body+="\n下次贸易提升最早第 "+f.getAsInt("ConquestNextTrade")+" 天";
        }
    }
    local tie=own?["own","己方","你的领地","",""]:h!=null?this.uiStance(h):this.uiTie(::World.FactionManager.getFaction(owner));
    local row=this.uiLine(m,"town."+uid,s.getName(),"城镇 · "+this.uiWhere(s),body,h!=null?this.siteIcon(h):own?"sites":"siege",d,99999,"城镇");
    row.rel=[tie[0],tie[1]];
    row.facts=[["关系",tie[2],tie[4]]];
    if (h!=null && !own) row.facts.push(this.uiForce(s));
    this.uiButton(row,title,function()
    {
        local target=F.entity(uid);
        if (target==null || F.travelDist(target)>1 || C.ownerID(target)!=owner || target.getFlags().getAsInt("FH_Epoch")!=epoch) return false;
        return C.openSite(target);
    },"",d>1?this.TownReason:"",h,true);
    if (h!=null && spec.Capital) this.uiLink(row,"治理与专精","rule",h.UID,h);
    if (this.hasInsider(h)) this.uiInsider(row,h,d);
    else if (h!=null) this.uiShelves(row,h,d);
    if (near && "townHasSmith" in this && this.townHasSmith(s) && (this.on("OrcHub") || S.countItems("misc.orc_black_iron_ingot")>0))
        this.uiLink(row,"黑铁改兵","ironRefit",uid.tostring(),h,this.townSmithReady(s)?"":"需与城镇非敌对且未受围困。");
    if (h!=null && this.jobActive()==null) this.uiLink(row,"当地委托","jobs",h.UID,h);
    this.uiLocate(row,s.getTile(),s.getName(),false);
};
F.uiPatrol <- function( m,p )
{
    local id=p.getID(), d=this.travelDist(p), isFollowing=S.isPaleRetinueParty(p), key=p.getFlags().get("FH_Retinue"), r=null;
    if (typeof key=="string" && key in this.D.Retinue) r=this.D.Retinue[key];
    local free=r!=null && r.Mode=="tribute",h=r==null?null:this.getHub(r.Source);
    local desc="来源　"+(h==null?"玩家领地":this.uiOrigin(h))+"\n"+(free?"军事贡赋 · 今日 0，维持 0，仍占 1 队。\n到期日　第 "+r.Until+" 天。":
        "每日维持　300 克朗、1 防腐尸骸。\n"+(isFollowing?"已随军，归建后不再扣款。":"征调预付首日维持费。"));
    if (p.getFlags().get("Stronghold_Mercenaries")==true)
    {
        local finish=p.getFlags().getAsInt("PalePaidRetinueEnd");
        desc="来源　亡灵古堡冥卫团\n按要塞价格一次付清。"+(finish>0?"\n预计第 "+finish+" 天归建。":"");
    }
    if (isFollowing && p.getFlags().get("PalePatrolFollowing")==true && !free && p.getFlags().getAsInt("PalePaidRetinueEnd")>0)
        desc+="\n第 "+p.getFlags().getAsInt("PalePaidRetinueEnd")+" 天归建。";
    local hire=S.retinueHireStatus();
    desc+="\n"+S.retinueHireText(hire);
    desc+="\n当前名额　"+this.RetinueRegistry.list().len()+" / "+this.RetinueRegistry.limit();
    local row=this.uiLine(m,"ret."+id,p.getName(),"随军 · "+this.uiWhere(p)+" · "+(isFollowing?"已出征":S.retinueHireWait()>0?"冷却中":"可征调"),desc,"military",d,free?r.Until:99999,"随军");
    local block=d>2?this.SiteReason:!isFollowing && hire.Block!=""?hire.Block:!isFollowing && (S.get("Reserve")<1 || ::World.Assets.getMoney()<300)?"需要 300 克朗和 1 防腐尸骸。":"";
    this.uiButton(row,isFollowing?"归建":"随军出征",function()
    {
        local a=F.entity(id);
        if (a==null || F.travelDist(a)>2 || isFollowing!=S.isPaleRetinueParty(a)) return false;
        return isFollowing?S.releasePatrolToCastle(a):S.requisitionPatrol(a);
    },isFollowing?"遣返这支队伍，释放 1 个随军名额。":this.uiCash(300,"防腐尸骸　"+S.get("Reserve")+" → "+(S.get("Reserve")-1)+"\n此后每日收取相同费用。"+S.retinueHireText(hire)),block,h);
    this.uiLocate(row,p.getTile(),p.getName(),false);
};
B["local"] <- function( m,w )
{
    local towns=0,patrols=0, fromKey=w.Stack.len()==0 && !w.Tabbed;
    if ("nearFrontier" in F) F.nearFrontier(m,w);
    if (w.Source!="command_patrol" || !fromKey)
    foreach (s in ::World.EntityManager.getSettlements())
    {
        if (s==null || ::MSU.isNull(s) || !s.isAlive() || F.travelDist(s)>1 || !C.canTarget(s)) continue;
        F.uiTown(m,s,true);
        ++towns;
    }
    if (S.isActive() && (w.Source!="assault" || !fromKey))
        foreach (p in S.getNearbyCommandableParties(2)) { F.uiPatrol(m,p);++patrols; }
    if (!fromKey || w.Source=="" || w.Source=="book")
    {
        local h=F.getHub("court");
        if (h!=null && F.atBuilding(F.site(h)) && (F.signed() || h.Route=="necropolis" || "Invited" in F.D.Court && F.D.Court.Invited || F.canRequestAudience()))
        {
            local row=F.uiLine(m,h.UID,h.Name,"王庭 · "+F.uiWhere(F.site(h)),"在此与三巢议事，或查看领地。","capital_court");
            F.uiLink(row,"王庭议事厅","order",h.UID,h);
        }
    }
    local key=w.Source=="command_patrol"?"command_patrol":"assault";
    m.hint="["+F.uiKey(key)+"] 附近行动　城镇 "+towns+(S.isActive()?" · 随军 "+patrols:"");
    local reach=["城镇　走到 1 格以内","新据点与设施　走到 2 格以内"];
    if (S.isActive()) reach.push("可指挥的队伍　走到 2 格以内");
    F.uiBlank(m,"附近没有可操作的目标","走近以后，能做的事会列在这里","查看据点","sites",reach);
};
B.allies <- function( m,w )
{
    m.all="全部事务";
    if (F.courtOpen())
    {
        local banner=m.banner, hall=F.uiArt("hall");
        F.uiCourt(m);
        foreach (r in m.rows) { r.group="王庭"; if (r.art=="") r.art=hall; }
        m.banner=banner;
        m.hint="攻下的城镇和随军队伍也列在这一页。";
    }
    foreach (s in C.getOwnedSettlements()) F.uiTown(m,s,false);
    local h=F.getHub("court");
    if (h!=null && h.Route=="necropolis")
    {
        local r=F.uiLine(m,h.UID,h.Name,"暗夜骸蝠巢都","巢都专精可更换，另需消耗 20 防腐尸骸。","capital_court");
        F.uiLink(r,"治理与专精","rule",h.UID,h);
    }
    if (S.isActive()) foreach (p in F.RetinueRegistry.list(false)) if (S.isCommandableCastleParty(p) || S.isPaleRetinueParty(p)) F.uiPatrol(m,p);
    local key=F.uiKey("assault"), bound=key.find("未绑定")==null;
    local b=F.uiBlank(m,"还没有领地或随军队伍","攻下城镇后，在这里管理它和它的巡逻队","附近行动","local",[
        "走到想打的城镇 1 格以内",
        bound?"按 "+key+" 打开攻城预览\n也可以从「附近行动」进去":"从「附近行动」打开攻城预览",
        "看清守军、外援和地形再宣战\n只看预览不会宣战"
    ],true);
    if (S.isActive())
    {
        b.head="领地能带来什么";
        b.art=F.uiArt("north_day");
        b.body="每座领地使防腐尸骸上限 +"+S.conquestTownReserveBonus(null)+"。\n统治城镇保留税收。首次屠城得 20 点防腐尸骸，但失去税收。\n巡逻队可以征调随军，每天花 "+S.PatrolDailyMoneyCost+" 克朗和 "+S.PatrolDailyCorpseCost+" 点防腐尸骸。";
    }
};
F.BranchBrief <- {
    death_forge="每 8 天获得 1 枚古代魂玉，可用于冥铁骑枪。骸骨坐骑修复所需的克朗和防腐尸骸减少 25%，材料照常。",
    sky_altar="每 10 天交替获得 1 份狮鹫羽翼或 1 枚古代魂玉。飞行亡灵坐骑的维护减半。",
    eagle_altar="每 8 天交替获得 1 份巨鹰羽毛或灰烬黑羽。南方空中侦察报告列在「运输与军队」。",
    salt_works="每 7 天获得 2 袋矿盐、1 罐火油和 1 份蛇皮。",
    bat="每 6 天获得 1 份血蝠翼膜和 1 份飞龙鳞片，用于血翼巨蝠和飞龙皮鞍。",
    spider="每 6 天获得 3 份蛛丝和 1 份毒腺。骸骨巨蛛修复所需的克朗和防腐尸骸减半，材料照常。",
    wolf="每 6 天获得 3 份恐狼毛皮和 1 份地狱犬骸骨。当地冥狼巡逻队移速提高 15%。"
};
F.uiBranch <- function( m,h,s,key )
{
    local f=s.getFlags(), old=f.get("ConquestUpgrade"), set=old==key, cost=old==null?0:20;
    local d=this.Upgrades[key],n=this.travelDist(s), block=n>this.buildingReach(s)?(this.buildingReach(s)>1?this.SiteReason:this.TownReason):set?"当前正在使用这一专精。":old!=null && h.Kind!="court"?"此城已经选择专精。":cost>S.get("Reserve")?"防腐尸骸不足。":"";
    local row=this.uiLine(m,key,d[0],(set?"当前专精":"改造费　"+cost+" 防腐尸骸"),this.BranchBrief[key]+"\n巡逻队　"+this.UndeadPatrol[key][0]+"\n失守后停产，专精效果终止。",key,n);
    if (set) row.body+="\n下次交付　"+this.uiWhen(f.getAsInt("FH_NextWorkshop"));
    row.art=this.isFrontier(h.Kind)?this.frontArt(h.Kind):this.uiArt(h.Kind+(::World.getTime().IsDaytime?"_day":"_night"));
    this.uiButton(row,"采用专精",@() F.atBuilding(s) && f.get("ConquestUpgrade")==old && F.setUpgrade(s,key),
        d[0]+"\n防腐尸骸　"+S.get("Reserve")+" → "+(S.get("Reserve")-cost)+"\n"+(h.Kind=="court"?"下次改换消耗 20 防腐尸骸。":"本次选择无法撤回。"),block,h);
    this.uiLink(row,"首都储备","balances",h.UID,h);
};
B.rule <- function( m,w )
{
    local h=F.getHub(w.Object),s=F.site(h),spec=S.conquestSpec(s);
    if (spec.Capital) foreach (key in spec.Upgrades) F.uiBranch(m,h,s,key);
};
