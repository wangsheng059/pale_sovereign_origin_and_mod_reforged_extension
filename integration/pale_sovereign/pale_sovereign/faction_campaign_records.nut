local S=::PaleSovereign,F=S.FH;

// Only discard settled, serial-numbered work. Permanent outcomes and all
// reservations remain in their owning ledgers. Never recalculate balances.
F.archiveOrders <- function(day)
{
    local d=this.D;
    if (d.Encounter!=null || this.Active!=null) return;
    if (!("Archive" in d)) d.Archive <- {Shipments={}, Battles=0, Receipts=0, Totals={}, Day=-1};
    local ar=d.Archive;
    if (ar.Day==day) return;
    local protectedIDs={}, visit=null;
    visit=function(obj,depth)
    {
        if (typeof obj=="string") { if(obj!="") protectedIDs[obj] <- true; return; }
        if (depth<=0 || typeof obj!="array" && typeof obj!="table") return;
        foreach(k,v in obj)
        {
            if (typeof k=="string") protectedIDs[k] <- true;
            visit(v,depth-1);
        }
    };
    foreach (obj in [d.Parties,d.Plans,d.Locks,d.ActiveContracts,d.Contracts,d.Events,d.Contacts,d.Cases,
        d.Requests,d.Rewards,d.Court,d.Patrols,d.Retinue,d.Aftermath,d.Shops,d.Filed,d.Tourney,d.QuestTargets,d.MissionLog]) visit(obj,7);
    if ("Front" in d)
    {
        // Prune dead localFrontier records before archiving and skip walking their nested member rosters.
        if ("Camps" in d.Front)
        {
            foreach (uid, r in clone d.Front.Camps)
            {
                local obj = this.entity(r.ID);
                if (obj == null || obj.getFlags().get("FH_LocalID") != uid) delete d.Front.Camps[uid];
                else protectedIDs[uid] <- true;
            }
        }
        foreach (fk, fv in d.Front)
            if (fk != "Camps" && fk != "Draws") visit(fv, 5);
    }
    foreach (h in d.Hubs)
    {
        foreach (key in ["Holds","Children","Plan","FirstKills","Away","Roster"]) if (key in h) visit(h[key],5);
        if ("ShopHistory" in h) h.ShopHistory=h.ShopHistory.filter(@(_,r) day-r.Day<15);
    }
    local budget=512;
    foreach(id,rec in clone d.Captured)
    {
        local p="Bandit" in rec && rec.Outcome==""?this.entity(rec.Bandit):null;
        if (budget>0 && day-rec.Day>30 && !(id in protectedIDs) && !(rec.Shipment in protectedIDs) &&
            (p==null || p.getFlags().get("FH_CapturedCargoID")!=id))
        {
            delete d.Captured[id]; --budget;
        }
        else visit(rec,3);
    }
    visit=null;
    foreach (id,sh in clone d.Shipments)
    {
        if (budget>0 && sh.State!="outbound" && sh.State!="returning" && sh.End>=0 && day-sh.End>30 &&
            !(id in protectedIDs) && !(sh.PartyUID in protectedIDs))
        {
            ar.Shipments[sh.State] <- (sh.State in ar.Shipments?ar.Shipments[sh.State]:0)+1;
            delete d.Shipments[id]; --budget;
        }
        else
        {
            protectedIDs[id] <- true;
            protectedIDs[sh.PartyUID] <- true;
            protectedIDs[sh.Payment] <- true;
        }
    }
    foreach (id,r in clone d.History)
    {
        if (budget<=0) break;
        if (id in protectedIDs || !("Day" in r) || day-r.Day<=60 || "Job" in r || "Key" in r) continue;
        if (("BattleUID" in r && (!("State" in r) || r.State!="proposed") && (!("Bosses" in r) || r.Bosses.len()==0))
            || id.find("field.")==0 || "Party" in r && "Value" in r && !(r.Party in protectedIDs))
        {
            ++ar.Battles; delete d.History[id]; --budget;
        }
    }
    foreach (id,r in clone d.Receipts)
    {
        if (budget<=0) break;
        if (day-r.Day<=60 || id in protectedIDs || r.Product in protectedIDs || id in d.Rewards || id in d.History) continue;
        if (id.find("withdraw.")==0 || id.find("tribute.")==0 || id.find("reward.")==0) continue;
        local key=r.Hub+"."+("Reason" in r?r.Reason:"Spent");
        if (!(key in ar.Totals)) ar.Totals[key] <- {};
        this.plus(ar.Totals[key],r.Paid);
        ++ar.Receipts; delete d.Receipts[id]; --budget;
    }
    ar.Day=day;
};

F.commanderRecord <- function(h,role)
{
    if (!("Commanders" in h)) h.Commanders <- {};
    if (!(role in h.Commanders)) h.Commanders[role] <- {Wins=0,Last="",Day=0,Title="",Fallen="",Avenged=false,Dead=false,Escapes=0};
    return h.Commanders[role];
};
F.rememberCommanders <- function(b,result)
{
    foreach (id,o in b.Outcomes)
    {
        if (!o.Boss || !(id in b.Enlisted) || !("Source" in o)) continue;
        local h=this.getHub(o.Source);
        if (h==null) continue;
        local r=this.commanderRecord(h,o.Role), escaped="Escaped" in o, dead=o.Dead && !escaped;
        if ("Fallen" in o && r.Fallen=="") r.Fallen=o.Fallen;
        r.Day=this.D.Day;
        r.Last=dead?"阵亡":escaped?"负伤撤离":result.Outcome=="defeat" || result.Outcome=="retreat"?"击退战团":"撤退";
        r.Dead=dead;
        if (escaped) ++r.Escapes;
        if (!dead && !escaped && (result.Outcome=="defeat" || result.Outcome=="retreat") && ++r.Wins>=2 && r.Title=="")
            r.Title=this.isFrontier(h.Kind)?this.SideNames[h.Kind]:({north="铁垒",south="沙海之刃",holy="圣火守望者",court="噬骨者"})[h.Kind];
        if (dead && r.Fallen!="" && !r.Avenged && "PlayerKill" in o && "Name" in o)
        {
            r.Avenged=true;
            this.report("vengeance",h,this.site(h),this.D.Day+15,0,o.Name+"已伏诛。战团为"+r.Fallen+"报了仇。",b.UID);
        }
    }
};
F.recordKill <- function(victim,killer)
{
    local b=this.Active;
    if (b==null || killer==null || ::MSU.isNull(killer)) return;
    local id=victim.getFlags().get("FH_UnitUID"), who=killer.getFlags().get("FH_UnitUID");
    if (id!=null && id in b.Outcomes && b.Outcomes[id].Boss && this.realKiller(killer)) b.Outcomes[id].PlayerKill <- true;
    if (who!=null && who in b.Outcomes && b.Outcomes[who].Boss && victim.getFaction()==::Const.Faction.Player &&
        victim.isPlayerControlled() && !("Fallen" in b.Outcomes[who])) b.Outcomes[who].Fallen <- victim.getName();
};
F.commanderInfo <- function(h)
{
    local text="";
    if ("Commanders" in h) foreach(role,r in h.Commanders)
    {
        local name=role in this.BossData?this.BossData[role].Name:role in this.Border?this.Border[role].Name:"红衣主教";
        text+="\n"+name+(r.Title==""?"":"「"+r.Title+"」")+"　"+r.Wins+" 胜 · 第 "+r.Day+" 天"+r.Last;
        if (r.Fallen!="") text+=r.Avenged?"（已复仇）":"（击杀了"+r.Fallen+"）";
    }
    return text;
};
F.rearmBoss <- function(h,u,day)
{
    if (!u.Boss || !u.Alive || u.Mount=="" || u.Durability!=0 || day-u.LastHit<5) return false;
    local pool=this.beastPool(h,u.Mount);
    if (pool==null || !this.supplied(h,pool)) return false;
    local cost={};
    cost[pool] <- ((this.isFrontier(h.Kind)?this.FrontierPrices[h.Kind][u.Mount][1]:this.BeastPrice[u.Mount][1])*3+1)/2;
    if (!this.debit(h,"remount."+u.UID+"."+u.LastHit,cost,true)) return false;
    u.Durability=1000; u.ArmorHP=1000; u.WoundedWing=false;
    if ("MountTraits" in u) u.MountTraits.clear();
    return true;
};
