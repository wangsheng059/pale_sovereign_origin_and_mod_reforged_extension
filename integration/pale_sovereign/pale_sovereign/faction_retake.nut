// 主堡被 AI 阵营夺走之后：占领军留守、原主的复国军反攻、战后归还。玩家占下主堡时整套流程取消。
local S=::PaleSovereign, F=S.FH, C=::Conquest;
F.RetakeRules <- { Interval=[6,8], Warn=5, Tries=2, Least=12, Heal=200 };
F.nextRetakeDay <- function( day )
{
    local span=this.RetakeRules.Interval;
    return day+::Math.rand(span[0],span[1]);
};

// A north or south citadel held by an AI faction other than its founder.
F.occupied <- function( h )
{
    if (h==null || !h.Frozen || h.Destroyed || this.isLocation(h)) return false;
    local s=this.site(h);
    return s!=null && !C.isOwnedByPlayer(s);
};
// The side a citadel fights on. An occupied one belongs to its captor.
F.citadelSide <- function( h )
{
    if (!this.occupied(h)) return h.Kind;
    local fac=::World.FactionManager.getFaction(h.Owner);
    if (fac==null) return "";
    local t=fac.getType();
    return t==::Const.FactionType.OrientalCityState?"south":t==::Const.FactionType.NobleHouse?"north":"";
};
F.occupiers <- function( h )
{
    return "Occupiers" in h ? h.Occupiers.filter(@(_,u) u.Alive && u.InService) : [];
};
F.houseName <- function( id )
{
    local fac=::World.FactionManager.getFaction(id);
    return fac==null?"原主":fac.getName();
};
F.retakeNews <- function( h, until, text, key="restore" )
{
    local s=this.site(h);
    this.report(key,h,s,until,0,text,h.UID);
    if (s!=null && s.isDiscovered() && "notify" in this) this.notify(text);
};
// The winning army becomes the new garrison. Its members keep their wounds and losses.
F.garrison <- function( h, g )
{
    h.Occupiers <- g.Members.filter(@(_,u) u.Alive);
    h.LastBattle=this.D.Day;
    this.endParty(g);
};
// Returns true when the attacking army stays in the citadel.
F.seizeCitadel <- function( h, g, victim, id )
{
    local site=this.site(victim), mine=::World.FactionManager.getFaction(h.Owner);
    if (site==null || mine==null) return false;
    if (this.occupied(victim) && (h.Owner==victim.Original || mine.isAlliedWith(victim.Original)))
    {
        // An ally of the founder drives the occupiers out and hands the walls back.
        if (this.freeCitadel(victim,id,"retake")) this.retakeNews(victim,this.D.Day+5,mine.getName()+"击退占领军，"+victim.Name+"已交还"+this.houseName(victim.Original)+"。");
        return false;
    }
    local tx={ TxID=id, SiteUID=C.describeSite(site).SiteUID, OldOwnerUID=victim.Owner, NewOwnerUID=h.Owner, ExpectedEpoch=victim.Epoch, Cause="offscreen" };
    if (C.transferSite(site,mine,tx).Status!="committed") return false;
    victim.Reconquest=this.nextRetakeDay(this.D.Day);
    victim.Retake <- { Epoch=victim.Epoch, Tries=0, Warned=false, Party="" };
    this.garrison(victim,g);
    this.retakeNews(victim,this.D.Day+5,mine.getName()+"攻占"+victim.Name+"，留下 "+victim.Occupiers.len()+" 人驻守。原主可能反攻。","captured");
    return true;
};
// Hand the citadel back to its founder. Members of a victorious army fill the empty posts.
F.freeCitadel <- function( h, id, cause, members=null )
{
    local site=this.site(h), heir=::World.FactionManager.getFaction(h.Original);
    if (site==null || heir==null || !this.occupied(h)) return false;
    local tx={ TxID=id, SiteUID=C.describeSite(site).SiteUID, OldOwnerUID=h.Owner, NewOwnerUID=h.Original, ExpectedEpoch=h.Epoch, Cause=cause };
    if (C.transferSite(site,heir,tx).Status!="committed") return false;
    h.LastBattle=this.D.Day;
    if (members!=null) foreach (u in members)
    {
        if (!u.Alive) continue;
        u.SourceEpoch=h.Epoch;
        this.refundMount(u,false);
        if (u.Boss || u.Champion) continue;
        foreach (slot in h.Roster)
            if (!slot.Alive && slot.Role==u.Role && !slot.Boss && !slot.Champion && slot.Mount=="" && slot.Facility<0)
            {
                slot.HP=u.HP; slot.Head=u.Head; slot.Body=u.Body;
                slot.Alive=true; slot.InService=true; slot.LastHit=this.D.Day;
                break;
            }
    }
    return true;
};
// The founder fights on with whatever is left in the lost citadel's ledger. Accounts are shared tables.
F.exile <- function( h )
{
    local v=clone h, floor={};
    foreach (k,_ in h.Floor) floor[k] <- 0;
    v.Floor=floor;
    v.Owner=h.Original;
    v.Name=this.houseName(h.Original);
    v.Frozen=false;
    v.Siege=false;
    return v;
};
F.exileTowns <- function( h )
{
    local fac=::World.FactionManager.getFaction(h.Original), s=this.site(h), list=[];
    if (fac==null || s==null) return list;
    foreach (t in fac.getSettlements())
    {
        if (t==null || ::MSU.isNull(t) || !t.isAlive() || t.getID()==h.ID || !::isKindOf(t,"settlement")
            || t.getFlags().get("IsPlayerBase")==true || C.ownerID(t)!=h.Original) continue;
        list.push({ Town=t, Dist=t.getTile().getDistanceTo(s.getTile()) });
    }
    list.sort(@(a,b) a.Dist<=>b.Dist);
    return list.map(@(row) row.Town);
};
F.launchRetake <- function( h, towns )
{
    local v=this.exile(h), d=this.D.Day, r=this.RetakeRules, site=this.site(h), band=this.period(d)[3];
    local want=::Math.rand(::Math.max(r.Least,band[0]),::Math.max(r.Least,band[1]));
    local line=this.pickLine(v,"reconquest",true), top=this.tier(v,d,true);
    for (local n=want;n>=r.Least;--n)
    for (local tier=top;tier>=0;--tier)
    {
        local q=this.template(v,"reconquest",n,tier,100,line);
        if (q==null) continue;
        this.reinforceLine(v,"reconquest",q);
        local id=this.next("order"), cost=clone q.Cost;
        cost.StrategicCrowns <- this.Levy[tier];
        if (!this.reserve(v,id,cost,true)) continue;
        foreach (town in towns)
        {
            local g=this.newParty(v,town,site,"reconquest",v.Name+"复国军",q.Members,id);
            if (g==null) continue;
            this.commit(v,id,null,g.UID);
            g.Pure <- false;
            g.PlanBanned <- false;
            g.Away <- 0;
            g.Contact <- null;
            g.Mission="reconquest";
            g.Objective="reconquest";
            g.CrisisEpoch="Epoch" in this.D.Crises?this.D.Crises.Epoch:0;
            g.StartPower=q.Power;
            g.Power=q.Power;
            g.Tier=tier;
            g.Ends=this.journeyLimit(g,26);
            h.LastMobilized=d;
            return { Group=g, Town=town };
        }
        this.cancel(v,id);
        return null;
    }
    return null;
};
// Count the retry from the loss itself, even if the daily tick has already run.
F.retakeLost <- function( h, uid )
{
    if (h==null || !("Retake" in h) || h.Retake.Epoch!=h.Epoch || h.Retake.Party!=uid || uid=="") return;
    local r=h.Retake, d=this.D.Day;
    r.Party="";
    r.Warned=false;
    if (!this.occupied(h) || !this.isCrisis("noble") && !this.isCrisis("holy")) return;
    local retry=r.Tries<this.RetakeRules.Tries;
    h.Reconquest=retry?this.nextRetakeDay(d):0;
    this.retakeNews(h,d+5,this.houseName(h.Original)+(retry?"的复国军溃散，约第 "+h.Reconquest+" 天再次反攻。":"的复国军再次溃散，战争结束前无力反攻。"));
};
F.retakeDay <- function( h, d )
{
    if (this.IsPreSim || !this.occupied(h)) return;
    local rule=this.RetakeRules, site=this.site(h), house=this.houseName(h.Original);
    foreach (u in this.occupiers(h)) u.HP=::Math.min(1000,u.HP+rule.Heal);
    if (!("Retake" in h))
    {
        // Older saves stored only the day of an AI capture. A town lost by the player has no such day.
        if (h.Reconquest<=0) return;
        h.Retake <- { Epoch=h.Epoch, Tries=0, Warned=false, Party="" };
        if (h.Reconquest<d+rule.Warn) h.Reconquest=this.nextRetakeDay(d);
    }
    if (site.isInCombat()) return;
    local r=h.Retake;
    if (!this.isCrisis("noble") && !this.isCrisis("holy"))
    {
        if (this.freeCitadel(h,"treaty."+h.UID+"."+h.Epoch,"treaty"))
            this.retakeNews(h,d+5,"战事平息，占领军撤离，"+h.Name+"归还"+house+"。");
        return;
    }
    if (r.Party!="")
    {
        if (r.Party in this.D.Parties) return;
        // Recover a missing party from an older save without scheduling it twice.
        this.retakeLost(h,r.Party);
        return;
    }
    if (r.Tries>=rule.Tries || h.Siege) return;
    if (!r.Warned && h.Reconquest>d+rule.Interval[1]) h.Reconquest=this.nextRetakeDay(d);
    local heir=::World.FactionManager.getFaction(h.Original), towns=this.exileTowns(h);
    if (heir==null || heir.isAlliedWith(h.Owner) || towns.len()==0) return;
    if (!r.Warned)
    {
        if (d<h.Reconquest-rule.Warn) return;
        r.Warned=true;
        h.Reconquest=::Math.max(h.Reconquest,d+rule.Warn);
        this.retakeNews(h,h.Reconquest,house+"正在"+towns[0].getName()+"集结复国军，预计第 "+h.Reconquest+" 天出发，反攻"+h.Name+"。");
        return;
    }
    if (d<h.Reconquest) return;
    ++r.Tries;
    local sent=this.launchRetake(h,towns);
    if (sent==null)
    {
        r.Tries=rule.Tries;
        this.retakeNews(h,d+5,house+"军械与人手耗尽，放弃反攻"+h.Name+"。");
        return;
    }
    r.Party=sent.Group.UID;
    this.retakeNews(h,sent.Group.Ends,house+"的 "+sent.Group.Members.len()+" 名复国军已从"+sent.Town.getName()+"出发，反攻"+h.Name+"。");
};
F.retakeTick <- function( h, g, p, near )
{
    if (!this.occupied(h) || g.Recall || this.retreatThreshold(g) || g.Ends<=this.D.Day+1) { this.partyLost(g,false); return; }
    local site=this.site(h), id="retake."+g.UID;
    if (!near || p.isInCombat() || site.isInCombat()) return;
    if (id in this.D.History) { this.partyLost(g,false); return; }
    local members=g.Members, defenders=this.battleList(h);
    local r=this.offscreen(id,members,defenders,this.environment(site.getTile()),this.wallFactor(h));
    local joined=this.Active!=null && (this.Active.Group==g.UID || this.Active.Hub==h.UID);
    if (!this.commitLoss(r,members,defenders,joined)) return;
    h.LastBattle=this.D.Day;
    // The transfer ends this order together with every other order of the old epoch.
    if (r.AttackerWins && this.freeCitadel(h,id,"retake",members))
        this.retakeNews(h,this.D.Day+5,this.houseName(h.Original)+"的复国军夺回"+h.Name+"，生产与巡逻恢复。");
    else this.partyLost(g,false);
};
F.Hooks.Init.push(function(h){ h.Reconquest <- 0; });
F.Hooks.Day.push(@(h,d) F.retakeDay(h,d));
F.Hooks.Ownership.push(function(h,tx)
{
    if (F.isLocation(h)) return;
    if ("Occupiers" in h)
    {
        // Leaving under a treaty saves the mounts. A garrison driven out by force loses them.
        foreach (u in h.Occupiers) if (u.Alive) F.refundMount(u,tx.Cause!="treaty");
        delete h.Occupiers;
    }
    if ("Retake" in h) delete h.Retake;
    h.Reconquest=0;
    local id="t"+h.ID;
    if ("TownDefenses" in F.D && id in F.D.TownDefenses) delete F.D.TownDefenses[id];
});
