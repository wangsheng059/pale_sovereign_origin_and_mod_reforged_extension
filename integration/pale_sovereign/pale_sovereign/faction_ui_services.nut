local S=::PaleSovereign,F=S.FH,M=S.Mounts,B=F.WindowBuilders;
F.plainItem <- function( item )
{
    if (item==null || ::MSU.isNull(item)) return "";
    local text=item.getName(), printed=0;
    foreach (line in item.getTooltip())
    {
        if (!("text" in line) || typeof line.text!="string" || line.text=="" || line.text==text || line.text.len()>540) continue;
        if ("type" in line && (line.type=="title" || line.type=="description" || line.type=="hint")) continue;
        text+="\n"+line.text;
        if (++printed>=16) break;
    }
    local start=text.find("[");
    while (start!=null)
    {
        local end=text.find("]",start+1);
        if (end==null) break;
        text=text.slice(0,start)+text.slice(end+1);
        start=text.find("[",start);
    }
    return text;
};
F.merchantNear <- function( h )
{
    return this.freshHome(h) && !h.Siege && this.travelDist(this.site(h))<=1 &&
        (h.Kind=="court"?this.canCourt("market"):this.tolerates(h) || this.hasInsider(h));
};
F.uiProduct <- function( m,h,k,marks=false )
{
    local info=this.goodInfo(h,k),t=this.D.Tourney;
    if (info==null) return;
    local batch=this.stockBatch(h,"order"), stamp=batch.ShopBatchID, why=this.orderBlock(h,k,marks), stock=why=="";
    local price=marks?this.TicketPrice[k]:info.Price, unit=marks?" 枚凭证":" 克朗";
    local lot=this.findGoods(h,k),item=this.goodObject(lot), rowID=(marks?"mark.":"buy.")+k;
    local body="本批可购　"+(stock?1:0)+"　补货　第 "+batch.Due+" 天";
    if (info.Type=="mount")
    {
        local def=M.Mounts[k];
        body+="\n"+info.Tier+" 阶 · "+M.Families[def.Family].Name+"　耐久 "+def.Durability+"\n体型 "+S.Flight.getMountSizeValue(k)+"　"+(info.Air?"飞行":"地面");
        if ("Description" in def) body+="\n"+def.Description;
    }
    else if (info.Type=="armor")
    {
        local def=M.Armors[k];
        if ("Durability" in def) body+="\n耐久　"+def.Durability;
        if ("Description" in def) body+="\n"+def.Description;
    }
    if (item!=null) body+="\n\n本批实物\n"+this.plainItem(item);
    if (marks)
    {
        body+="\n持有凭证　"+t.Marks+" 枚";
        if (k=="royal_gryphon") body+="\n整个战役仅可兑换一次。";
        if (t.Claimed && k=="royal_gryphon") why="已经兑换过皇家狮鹫。";
        if (why=="" && t.Marks<price) why="比武凭证不足。";
    }
    else if (why=="" && ::World.Assets.getMoney()<price) why="克朗不足。";
    if (why!="") body+="\n"+why;
    local row=this.uiLine(m,rowID,info.Label,price+unit+" · "+(stock?"可供 1 件":"暂缺"),body,marks?"ticket":info.Air?"aerial":info.Type=="mount"?"WarhorsePool":"Armory",0,batch.Due,this.SideNames[h.Kind]);
    if (item!=null) row.face=item.getIcon();
    else if (info.Type=="mount") row.face="ui/items/"+M.Mounts[k].Icon;
    this.uiButton(row,marks?"使用凭证":"购买",function()
    {
        local now=F.goodInfo(h,k);
        if (now==null || !F.merchantNear(h) || (!marks && price!=now.Price) || lot!=F.findGoods(h,k)) return false;
        return F.purchase(h,k,stamp,marks);
    },(marks?"比武凭证　"+t.Marks+" → "+(t.Marks-price):this.uiCash(price))+"\n从"+h.Name+"领取"+info.Label+"，占用本期配额。",why,h,false,stamp);
};
B.store <- function( m,w )
{
    local h=F.getHub(w.Object);
    if (h==null || !F.merchantNear(h) || !(h.Kind in F.Catalog)) { m.empty="请前往未受围困且允许交易的据点。";return; }
    if (h.Kind=="south")
    {
        m.banner=F.uiArt("gardens");
        m.hint="竞技场　"+(F.operating(h,0) && h.Balance.EaglePool>=60?"巨鹰骑手可出场":"巨鹰骑手停赛")+" · "+(F.operating(h,1)?"猛兽局可用":"蛇驼兽苑停产")+"。赛事不抽走真实库存。";
    }
    if (h.Kind=="north") m.banner=F.uiArt("tournament");
    if (F.hasInsider(h)) m.hint="腐化内应已打开暗门。交易使用本城当期配额，仍需达到声望要求。";
    if (h.Kind=="court") m.banner=F.uiArt("hall");
    foreach (key in F.Catalog[h.Kind]) F.uiProduct(m,h,key);
    if (h.Kind=="south" && S.isActive() && "NightTrade" in h && h.NightTrade==h.Epoch)
    {
        local row=F.uiLine(m,"salt","夜市炼金交易","每 7 天一次","用 900 克朗或一件贵重战利品换取 3 袋矿盐和 2 罐火油。","salt_works");
        local why="NextExchange" in h && h.NextExchange>F.D.Day?"第 "+h.NextExchange+" 天再来。":!F.operating(h,2)?"炼金坊停产。":"";
        F.uiButton(row,"支付克朗",@() F.tradeSouthern(h,true),F.uiCash(900,"获得 3 袋矿盐、2 罐火油。"),m.cash<900?"克朗不足。":why,h);
        local loot=F.southernBarter();
        F.uiButton(row,"用战利品换",@() F.southernBarter()==loot && F.tradeSouthern(h,false),"交出"+(loot==null?"一件战利品":loot.getName())+"，换取 3 袋矿盐、2 罐火油。",loot==null?"行囊中没有符合条件的战利品。":why,h);
    }
};
B.tickets <- function( m,w )
{
    local h=F.getHub(w.Object);
    if (h==null || h.Kind!="north" || !F.merchantNear(h)) return;
    m.banner=F.uiArt("tournament");
    m.hint="比武凭证　"+F.D.Tourney.Marks+" 枚。每一批货只允许交付一次。";
    foreach (key in ["war_lance","mail_barding","knight_warhorse","heavy_lance","royal_pegasus","named_lance","tamed_gryphon","royal_gryphon"]) F.uiProduct(m,h,key,true);
};
F.uiEventGame <- function( m,h,key )
{
    local t=this.D.Tourney,spec=this.Games[key],cage=key=="cage", title=spec[0], end=cage?99999:t.Deadline;
    local fallback=!S.Flight.isEnabled() || !M.Enemies.isEnemyMountsEnabled();
    local text="主办地　"+h.Name+"\n人数　"+spec[2]+" 人　　开放　第 "+spec[1]+" 天\n奖金　"+spec[3]+" 克朗　　凭证 "+spec[5]+" 枚\n";
    if (!cage) text+="本届截止　第 "+end+" 天\n";
    text+="第一回合禁止冲锋。参赛者使用临时阵容，赛后不保留受伤和装备损耗。";
    if (fallback && ["sky","crown","final","cage"].find(key)!=null) text+="\n飞行对手已替换为地面骑兵。";
    local r=this.uiLine(m,key,title,spec[2]+" 人 · "+spec[3]+" 克朗",text,({duel="duel",lance="lancers",sky="aerial",final="teams",crown="champions",cage="duel"})[key],
        this.travelDist(this.site(h)),end,this.SideNames[h.Kind]);
    this.uiButton(r,"选择参赛者",function()
    {
        if (F.contestBlock(h,key)!="") return false;
        F.Window.Picks=[];
        F.Window.Form=key;
        return F.windowPage("lineup",title,h.UID);
    },"",this.contestBlock(h,key),h);
    this.uiLocate(r,this.site(h).getTile(),h.Name,false);
};
B.games <- function( m,w )
{
    local t=F.D.Tourney;
    m.banner=F.uiArt("tournament");
    if ("Host" in t && t.Host!="" && F.uiKnown(F.getHub(t.Host)))
        foreach (k in ["duel","lance","sky","final","crown"]) F.uiEventGame(m,F.getHub(t.Host),k);
    foreach (h in F.hubs())
    {
        if ((h.Kind!="north" && h.Kind!="south") || !F.uiKnown(h) || !F.tolerates(h)) continue;
        local north=h.Kind=="north",s=F.site(h),dist=F.travelDist(s);
        local row=F.uiLine(m,h.UID,h.Name,(north?"军械与凭证":"皇家御苑")+" · "+dist+" 格",
            north?"现有 "+t.Marks+" 枚比武凭证。皇家狮鹫仅可兑换一次。":"御苑出售坐骑和翼鞍。",north?"ticket":"EaglePool",dist,99999,F.SideNames[h.Kind]);
        if (!north) row.art=F.uiArt("gardens");
        local block=dist>1?"请先靠近城镇至 1 格内。":h.Siege?"城镇被围困。":"";
        F.uiLink(row,north?"查看货架":"南方御苑","store",h.UID,h,block);
        if (north) F.uiLink(row,"兑换凭证","tickets",h.UID,h,block);
        F.uiLocate(row,s.getTile(),h.Name,false);
    }
    m.hint="Marks" in t?"已持有 "+t.Marks+" 枚比武凭证。每届只发一次主赛奖励。":"还未收到赛讯。";
};
F.uiEntrant <- function( m,w,a,n )
{
    local id=a.getID(), picks=w.Picks, checked=picks.find(id)!=null, b=a.getCurrentProperties();
    local r=this.uiLine(m,"bro."+id,(checked?"✓ ":"")+a.getName(),a.getLevel()+" 级 · "+(M.isMounted(a)?"骑乘":"步战"),
        "生命值　"+a.getHitpoints()+" / "+a.getHitpointsMax()+"\n近战技能　"+b.MeleeSkill+"\n远程技能　"+b.RangedSkill+"\n决心　"+b.Bravery,"teams");
    this.uiButton(r,checked?"移出队列":"加入队列",function()
    {
        if (F.traveller(id)==null) return false;
        local i=picks.find(id);
        if (i!=null) picks.remove(i);
        else if (picks.len()<n) picks.push(id);
        else return false;
        return true;
    },"",!checked && picks.len()>=n?"参赛名额已满。":"");
};
B.lineup <- function( m,w )
{
    local h=F.getHub(w.Object), key=w.Form;
    if (h==null || !(key in F.Games)) return;
    local spec=F.Games[key], ids=clone w.Picks, names="";
    foreach (id in ids) if (F.traveller(id)!=null) names+=(names==""?"":"、")+F.traveller(id).getName();
    local row=F.uiLine(m,"register","登记出战","已选 "+ids.len()+" / "+spec[2]+" 人",names==""?"请依次选择参赛者。":names,"champions");
    row.highlight=true;
    m.banner=F.uiArt(key=="cage"?"hall":"tournament");
    F.uiButton(row,"开始比赛",@() F.newContest(h,key,ids),spec[0]+"\n"+names+"\n首回合禁止冲锋，胜场奖金 "+spec[3]+" 克朗。",F.contestBlock(h,key,ids),h,true);
    F.uiButton(row,"清空选择",function(){ w.Picks.clear();return true; });
    foreach (bro in ::World.getPlayerRoster().getAll()) if (F.traveller(bro.getID())!=null) F.uiEntrant(m,w,bro,spec[2]);
    m.hint="已选 "+ids.len()+" / "+spec[2]+" 人。选好后点击首行「登记出战」。";
};
F.atCourt <- function()
{
    local h=this.getHub("court");
    return this.on("GoblinPaleDiplomacy") && h!=null && this.travelDist(this.site(h))<=1;
};
F.threshold <- function( value, steps )
{
    foreach (x in steps) if (value<x) return "下一门槛 "+x;
    return "最高档";
};
F.uiPurge <- function(m,h,v)
{
    local nest=this.purgeName(v), day=this.D.Day, c=this.D.Court;
    local due=c.Duty!=null && c.Duty.UID==v.Party?c.Duty.Deadline:0;
    local row=this.uiLine(m,"purge."+v.Party,"圣廷焚巢 · "+nest,v.TargetName+"正在进军",
        "收到"+nest+"的急报。现在可以驰援分巢，或利用圣廷分兵截取补给。敌军返程、被召回或分巢失守后机会消失。"+
        (due>0?"\n保护义务截止至第 "+due+" 天。":""),"distress",0,due>0?due:day,"地精王庭");
    row.highlight=true;
    row.art=this.uiArt("distress");
    this.uiButton(row,"截击焚巢队",@() F.openPurge(v),"","",h,true,v.Party+"."+v.Child+"."+v.Damage);
};
B.order <- function( m,w )
{
    local h=F.getHub("court"),c=F.D.Court;
    if (h==null || h.Destroyed || !F.on("GoblinPaleDiplomacy")) return;
    local home=F.site(h), near=F.atCourt(), reason=near?"":"需要靠近王庭至 1 格内。";
    m.banner=F.uiArt("hall");
    if (h.Route=="necropolis")
    {
        local row=F.uiLine(m,h.UID,h.Name,"暗夜骸蝠巢都","亡者占据巢都，三巢不再提供活体服务。","capital_court");
        F.uiLink(row,"治理与专精","rule",h.UID,h);
        return;
    }
    if (!F.signed())
    {
        if (!c.Invited && !F.canRequestAudience()) return;
        local row=F.uiLine(m,"audience","暗夜密约",c.Invited?"使者正在等候投名状":"请求觐见地精国王",
            "击杀兽人飞龙骑手或圣廷高级将领，在王庭交出投名状。签约后永久放弃首次攻克王庭的保底巨蛛，取得三枚共享传奇魂玉，承担分巢保护义务。"+
            (c.Proof!=""?"\n已取得　"+c.Proof:""),"signet");
        if (!c.Invited) F.uiButton(row,"请求觐见",@() F.canRequestAudience() && F.invitation(true),"接下王庭的邀请。取得投名状后才能签署密约。",reason,h);
        else F.uiButton(row,"签署密约",@() F.atCourt() && F.signPact(),"签约后永久放弃保底巨蛛。初次签约信用度 40、威慑度 30，需承担分巢保护义务。",!near?reason:c.Proof==""?"尚未取得投名状。":"",h);
        if (F.uiKnown(h)) F.uiLocate(row,home.getTile(),h.Name,false);
        if (near) F.uiButton(row,"强攻王庭",@() F.assaultCourt(h),"进入真实攻城战。焚毁或改造将永久关闭王庭活体服务。","",h,true);
        return;
    }
    local status=F.Houses[c.Faction], text="当权派系　"+status+"\n"+(h.State in F.CourtState?F.CourtState[h.State]:"三巢休整")+"\n";
    foreach (k in F.Pools.court) if (k!="") text+="\n"+F.PoolTitles[k]+"　"+F.uiAmount(k,h.Balance[k])+" / "+F.uiAmount(k,h.Cap[k]);
    text+="\n\n"+(F.hasAdvisor()?"暗洞蝠语者已驻营。夜间我方飞行骑兵的滞空消耗额外减 1，毒坊八折，每 5 天获一张加强投网。":"信用度或威慑度达到 90 可请来暗洞蝠语者。");
    if (c.Notice!="") text+="\n"+c.Notice;
    local r=F.uiLine(m,"hall","暗影议事厅",status+" · "+(F.submission()?"威慑附庸":"暗夜密约"),text,"advisor");
    r.bars.push(["信用度  "+c.Trust+"　"+F.threshold(c.Trust,[40,50,60,70,80,90]),c.Trust,false]);
    r.bars.push(["威慑度  "+c.Dread+"　"+F.threshold(c.Dread,[50,70,90]),c.Dread,true]);
    F.uiLocate(r,home.getTile(),h.Name,false);
    F.uiLink(r,"王庭密令","jobs",h.UID,h,!near?reason:!F.canCourt("order")?"需信用度 40 或威慑度 70。":"");
    F.uiButton(r,"撕毁密约",@() F.atCourt() && F.breakPact(),"中止贡赋、随军、顾问、兽棚、拍卖与暗算，王庭戒备 10 天。已取得的弟兄与物资保留，保底巨蛛不会恢复。",reason,h);
    if (F.on("CrisisLink")) foreach (g in F.D.Parties)
    {
        if (g.Kind!="purge") continue;
        local v=F.purgeLink(g);
        if (v!=null) F.uiPurge(m,h,v);
    }
    local tax=F.uiLine(m,"tribute","贡赋与保护","下次可领　"+F.uiWhen(c.NextTribute),"每 15 天三选一。军事贡赋协防 7 天，占用 1 个随军名额。","military");
    tax.icon="tribute_clock";
    tax.clocks <- F.tributeClocks(c,true);
    F.uiLink(tax,"选取贡赋","tribute",h.UID,h,reason);
    if (c.Duty!=null)
    {
        local ref=c.Duty.UID,a=F.findChild(h,c.Duty.Target),p=F.entity(c.Duty.ID);
        tax.highlight=true;
        tax.icon="distress";
        tax.art=F.uiArt("distress");
        if (a!=null) tax.sub=F.Facilities.court[a.Index].Name+" · 第 "+c.Duty.Deadline+" 天截止";
        tax.body=(a!=null?F.Facilities.court[a.Index].Name:"分巢")+"遭袭 · 第 "+c.Duty.Deadline+" 天截止\n拦截来敌，或撤贡抵扣。";
        if (a!=null && F.entity(a.ID)!=null && F.entity(a.ID).isDiscovered()) F.uiLocate(tax,F.entity(a.ID).getTile(),"受袭分巢",false);
        F.uiButton(tax,"撤贡抵扣",@() F.resolveDuty(ref,"waive"),"下次贡赋推迟至第 "+(::Math.max(c.NextTribute,F.D.Day)+15)+" 天。",c.TributePaid==F.D.Day?"今天已领取贡赋。":"",h);
    }
    local den=F.uiLine(m,"stables","三兽棚与招募","异兽、棺椁、随军和地精弟兄","兽棚按实际库存调配。弟兄每 7 天轮换。付费随军首日预扣军资。","tribute_beast");
    F.uiLink(den,"三兽棚","store",h.UID,h,!near?reason:F.canCourt("market")?"":"黑市资格不足。");
    F.uiLink(den,"地精弟兄","hires",h.UID,h,!near?reason:!F.canCourt("brother")?"信用度达到 50 时开放。":"");
    F.uiLink(den,"雇佣分队","hireArmy",h.UID,h,reason);
    F.uiLink(den,"棺椁和物资","bazaar",h.UID,h,!near?reason:!F.canCourt("market")?"黑市尚未开放。":"");
    local trade=F.uiLine(m,"fair","黑市与拍卖",c.Auction!=null?"拍卖进行中":"下期　"+F.uiWhen(c.NextAuction),
        "每 18 天开拍一次，持续 5 天。加价只补差额。退出竞价时，买主可能携带实物离城。","signet");
    F.uiLink(trade,"拍卖","auction",h.UID,h,c.Auction==null?"拍卖尚未开始。":reason);
    F.uiLink(trade,"交易物资","bazaar",h.UID,h,!near?reason:!F.canCourt("market")?"黑市资格不足。":"");
    F.uiLink(trade,"交付材料","trade",h.UID,h,!near?reason:!F.canCourt("market")?"黑市资格不足。":"");
    local coup=F.uiLine(m,"houses","掌权派系",status,"蛛王派掌控巨蛛繁育、黑曜壳甲和毒尸弹。夜蝠派提供翼膜、共享目击和防空协防。狼骑派掌控地精潮突击队和大队狼骑。派系服务需要信用度 80。","party_"+c.Faction);
    F.uiLink(coup,"派系与援军","houseService",h.UID,h,!F.canCourt("aid")?"需要信用度 70。":reason);
    F.uiLink(coup,"政变密令","jobs",h.UID,h,reason);
    local action=F.uiLine(m,"tricks","斗笼与暗算","地下夜战与斥候战前服务","侦察 300 克朗，单项暗算 1,200 克朗，联合暗算 2,000 克朗。侦察兽人巨垒或其巡军，成功后可解锁兽人《驱虎吞狼》。情报有效 3 天。\n《暗夜牙行》在夜间来访，需开启俘虏事件并押有至少两名有效俘虏。","sabotage");
    F.uiLink(action,"选择目标","marks",h.UID,h,F.canCourt("market")?"":"黑市尚未开放。");
    if (c.Ambush!=null && !c.Ambush.Used) action.body+="\n已委托　"+c.Ambush.Name+"，有效至第 "+c.Ambush.Until+" 天。";
    F.uiEventGame(m,h,"cage");
};
F.tributeClocks <- function(c,forced)
{
    local d=this.D.Day, ready=::Math.max(c.Suspension,c.TributePaid==d?d+1:d);
    local when=@(x) x<=d?"今日可领":"第 "+x+" 天";
    local clocks=[["普通贡赋",when(::Math.max(ready,c.NextTribute))]];
    if (forced)
    {
        local next=::Math.max(ready,"NextForced" in c?c.NextForced:0);
        clocks.push(["强制索取",c.Dread<90?"威慑度需 90":next>=c.NextTribute?"领取普通贡赋后再议":when(next)]);
        if (c.Dread>=90 && next>=c.NextTribute && next>d) clocks.top()[1]="第 "+next+" 天冷却结束";
    }
    return clocks;
};
F.uiTribute <- function( m,h,key,name,body,icon )
{
    local c=this.D.Court,d=this.D.Day,force=c.NextTribute>d && this.canCourt("forced") && key!="military";
    local waiting=force && "NextForced" in c && d<c.NextForced;
    local why=!this.atCourt()?"需前往王庭。":waiting?"下次强制索取在第 "+c.NextForced+" 天，普通贡赋照常。":d<c.Suspension?"贡赋暂停至第 "+c.Suspension+" 天。":d==c.TributePaid?"今天已经领过。":!force && d<c.NextTribute?"下次贡赋在第 "+c.NextTribute+" 天。":"";
    local r=this.uiLine(m,key,name,(waiting?this.uiWhen(c.NextTribute):force?"强制索取":this.uiWhen(c.NextTribute)),body,icon);
    r.clocks <- this.tributeClocks(c,key!="military");
    this.uiButton(r,force?"强制索取":"领取贡赋",@() F.atCourt() && F.tribute(key,"",force),
        body+(force?"\n信用度 −8，威慑度 +10。强制索取冷却 15 天。":"\n下一次贡赋推迟至第 "+(d+15)+" 天。"),why,h);
};
F.uiDetachment <- function( m,h,key,free )
{
    local c=this.D.Court,d=this.D.Day,count=0,tag=this.Detachment[key];
    for (local i=1;i<tag.len();++i) count+=tag[i][2];
    local text=free?"七天免维持，仍占 1 个名额，到期归建，阵亡不补。":"预付首日，随后每天 300 克朗和 1 防腐尸骸。阵亡不补。\n"+S.retinueHireText();
    local row=this.uiLine(m,"aux."+key,tag[0],count+" 人 · "+(free?"协防七天":"付费随军"),text,"party_"+(key=="vanguard"?"wolf":key));
    local why=this.retinueQuote(key,free);
    if (why=="" && free && (d<c.Suspension || d<c.NextTribute || c.TributePaid==d)) why="本期贡赋尚不可领。";
    this.uiButton(row,free?"军事贡赋":"雇佣分队",@() F.atCourt() && (free?F.tribute("military",key):F.hireEscort(key)!=null),
        free?text+"下一期在第 "+(d+15)+" 天。":this.uiCash(300,text+"\n防腐尸骸　"+S.get("Reserve")+" → "+(S.get("Reserve")-1)),why,h);
};
B.tribute <- function( m,w )
{
    local h=F.getHub("court");
    if (!F.signed() || !F.atCourt()) return;
    m.banner=F.uiArt("hall");
    F.uiTribute(m,h,"poison","毒术贡赋","获得一份剧毒涂膏和一张加强投网。","poison");
    F.uiTribute(m,h,"beast","异兽贡赋","领走一份蛛丝与一头随机一至二阶坐骑。","tribute_beast");
    foreach (key in ["bat","spider","wolf"]) F.uiDetachment(m,h,key,true);
};
B.hireArmy <- function( m,w )
{
    if (!F.signed() || !F.atCourt()) return;
    m.banner=F.uiArt("hall");
    foreach (key in ["bat","spider","wolf"]) F.uiDetachment(m,F.getHub("court"),key,false);
};
F.hireRow <- function( m,h,offer )
{
    local bro=this.offeredBro(offer.Token);
    if (bro==null || offer.Hired) return;
    local def=this.Hires[offer.Key], p=bro.getCurrentProperties();
    local body=def.Text+"\n\n近战技能　"+p.MeleeSkill+"　远程技能　"+p.RangedSkill+"\n决心　"+p.Bravery+"　主动值　"+p.Initiative+
        "\n日薪　"+def.Pay+" 克朗　食物　2\n可穿地精轻装。";
    local row=this.uiLine(m,offer.Token,offer.Name+" · "+def.Label,offer.Price+" 克朗 · 至第 "+offer.Until+" 天",body,"advisor");
    local block=m.cash<offer.Price?"克朗不足。": ::World.getPlayerRoster().getSize()>=::World.Assets.getBrothersMax()?"名册已满。":"";
    this.uiButton(row,"签下弟兄",@() F.atCourt() && F.signBrother(offer.Token),this.uiCash(offer.Price,"加入正式名册，按日领取薪水与口粮。"),block,h,false,offer.Token);
};
B.hires <- function( m,w )
{
    if (!F.signed() || !F.atCourt() || !F.canCourt("brother") || F.rollHires()==null) return;
    m.banner=F.uiArt("hall");
    foreach (offer in F.D.Court.Recruits) F.hireRow(m,F.getHub("court"),offer);
    m.hint="第 "+F.D.Court.NextHire+" 天更新招募名册。";
};
F.uiBazaarRow <- function( m,h,key )
{
    local c=this.D.Court, def=this.Bazaar[key], price=this.bazaarPrice(key),day=c.LastStock;
    local why=this.tradeBlock(key);
    local row=this.uiLine(m,key,def[0],price+" 克朗 · 剩余 "+(key in c.Inventory?c.Inventory[key]:0),"第 "+c.SupplyDue+" 天补货。\n"+(why==""?"由王庭兽池和库藏实际供货。":why),"signet",0,c.SupplyDue);
    this.uiButton(row,"购买",@() F.bazaarPrice(key)==price && F.buyBazaar(key,day),this.uiCash(price,"本批减少 1 份 "+def[0]+"。"),why,h,false,day);
};
B.bazaar <- function( m,w )
{
    if (!F.canCourt("market") || !F.atCourt()) return;
    m.banner=F.uiArt("hall");
    foreach (key,item in F.Bazaar) F.uiBazaarRow(m,F.getHub("court"),key);
};
F.uiTradeRow <- function( m,h,key )
{
    local entry=this.TradeIns[key], item=this.tradeCandidate(key), id=item==null?0:item.getInstanceID(),reason=item==null?"行囊中没有这件材料。":"";
    local row=this.uiLine(m,key,entry[0],entry[3]+" 克朗 · 赠送可补充"+this.PoolTitles[entry[2]],"交出一份材料，或按实价卖给王庭。",entry[2]);
    this.uiButton(row,"出售",@() F.sellMaterial(key,id),this.uiCash(-entry[3],"从行囊中取出一份"+entry[0]+"。"),reason,h);
    this.uiButton(row,"赠送",@() F.sellMaterial(key,id,true),"交出一份"+entry[0]+"。补充"+this.PoolTitles[entry[2]]+"，信用度 +1。",h.Balance[entry[2]]>=h.Cap[entry[2]]?"该项库存已满。":reason,h);
};
B.trade <- function( m,w )
{
    if (!F.canCourt("market") || !F.atCourt()) return;
    foreach (key,t in F.TradeIns) F.uiTradeRow(m,F.getHub("court"),key);
};
F.uiBidRow <- function( m,h,lot )
{
    local item=this.saleObject(lot.UID), delta=lot.Next-lot.Paid, price=lot.Next, why=this.canBid(lot)?"":"拍卖已结束，或没有接收名额。";
    local r=this.uiLine(m,lot.UID,lot.Title,lot.State=="open"?"下一口价 "+lot.Next+" 克朗":lot.State=="travelling"?"买主已离城":"落槌",
        "已付　"+lot.Paid+" 克朗\n本次追加　"+delta+" 克朗\n第 "+lot.Ends+" 天结束。\n"+(item!=null?this.plainItem(item):""),"signet",0,lot.Ends);
    if (lot.State!="open") return;
    if (item!=null) r.face=item.getIcon();
    this.uiButton(r,"继续出价",@() F.raiseBid(lot.UID,price),this.uiCash(delta,"已付 "+lot.Paid+"，追加后累计 "+price+" 克朗。"),delta>m.cash?"克朗不足。":why,h,false,price);
    this.uiButton(r,"放弃竞价",@() F.passBid(lot.UID,price),this.uiCash(-lot.Paid,"退还已付，拍品随买主离城。拦截买主会损失 15 点信用度。"),why,h,false,price);
};
B.auction <- function( m,w )
{
    if (!F.canCourt("market") || !F.atCourt() || F.D.Court.Auction==null) return;
    m.banner=F.uiArt("hall");
    foreach (id in F.D.Court.Auction.Lots) F.uiBidRow(m,F.getHub("court"),F.D.AuctionLots[id]);
};
B.marks <- function( m,w )
{
    if (!F.canCourt("market")) return;
    local list=::World.EntityManager.getLocations(), seen={};
    foreach (h in F.hubs()) if (F.site(h)!=null && F.uiKnown(h) && F.trickTarget(F.site(h))) seen[h.ID] <- F.site(h);
    foreach (s in list) if (s!=null && !::MSU.isNull(s) && F.trickTarget(s) && F.uiVisible(s)) seen[s.getID()] <- s;
    foreach (uid,g in F.D.Parties)
    {
        local p=F.liveGroup(uid);
        if (F.trickTarget(p) && F.uiVisible(p)) seen[p.getID()] <- p;
    }
    foreach (id,p in seen)
    {
        local r=F.uiLine(m,"trick."+id,p.getName(),"距我 "+F.travelDist(p)+" 格",F.uiTroops(p),"scout",F.travelDist(p));
        F.uiLink(r,"侦察与暗算","scheme",id.tostring(),F.of(p));
    }
};
