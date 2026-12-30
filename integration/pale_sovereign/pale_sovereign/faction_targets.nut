local S=::PaleSovereign,F=S.FH;
F.terrainIn <- function( tile, types )
{
    if (tile==null) return false;
    foreach (key in types)
        if (key in ::Const.World.TerrainType && tile.Type==::Const.World.TerrainType[key]) return true;
    return false;
};
F.forest <- @(tile) this.terrainIn(tile,["Swamp","Forest","LeaveForest","SnowyForest","ForestAutumn","AutumnForest"]);
F.dune <- @(tile) this.terrainIn(tile,["Desert","DesertHills","Oasis"]);
F.frontier <- function( tile )
{
    local sand=this.dune(tile), grass=this.terrainIn(tile,["Steppe","Badlands","Hills","Plains"]);
    for (local i=0;i<6;++i)
    {
        if (!tile.hasNextTile(i)) continue;
        local n=tile.getNextTile(i);
        sand=sand || this.dune(n);
        grass=grass || this.terrainIn(n,["Steppe","Badlands","Hills","Plains"]);
    }
    return sand && grass;
};
F.courtAlive <- function()
{
    local h=this.getHub("court");
    return this.on("GoblinEcology") && h!=null && !h.Frozen && this.site(h)!=null;
};
F.holyAlive <- function()
{
    local h=this.getHub("holy");
    return this.on("CrusaderLink") && h!=null && !h.Frozen && S.isCrusadersEnabled() && S.crusaderStage()!=2 && this.site(h)!=null;
};
F.freshHome <- function( h )
{
    return h!=null && !h.Destroyed && !h.Frozen && h.Owner==h.Original && this.site(h)!=null;
};
F.child <- function( h, index, active=true )
{
    if (h==null || h.Destroyed) return null;
    foreach (a in h.Children)
        if (a.Index==index && (!active || a.Active) && this.entity(a.ID)!=null) return a;
    return null;
};
F.travelDist <- function( dest )
{
    if (dest==null || ::MSU.isNull(dest)) return 9999;
    return dest.getTile().getDistanceTo(::World.State.getPlayer().getTile());
};
F.tolerates <- function( h )
{
    if (!this.freshHome(h)) return false;
    local fac=::World.FactionManager.getFaction(h.Owner);
    return fac!=null && fac.isAlliedWithPlayer();
};
F.factionOf <- function( names )
{
    foreach (key in names)
    {
        if (!(key in ::Const.FactionType)) continue;
        local list=::World.FactionManager.getFactionsOfType(::Const.FactionType[key]);
        if (list!=null && list.len()>0) foreach (fac in list) if (fac!=null && !::MSU.isNull(fac)) return fac;
    }
    return null;
};
F.traveller <- function( uid )
{
    foreach (bro in ::World.getPlayerRoster().getAll())
        if (bro.getID()==uid && bro.isAlive()) return bro;
    return null;
};
F.liveGroup <- function( uid )
{
    if (uid=="" || !(uid in this.D.Parties)) return null;
    local g=this.D.Parties[uid], p=this.entity(g.ID);
    return p==null || g.State=="closing" || p.getFlags().get("FH_Group")!=g.UID ? null : p;
};
F.locked <- function( key, actor="" )
{
    return key!="" && key in this.D.Locks && this.D.Locks[key]!=actor;
};
F.stamp <- function( record, key, h )
{
    record[key] <- h==null?"":h.UID;
    record[key+"Owner"] <- h==null?0:h.Owner;
    record[key+"Epoch"] <- h==null?-1:h.Epoch;
};
F.stillOwned <- function( record,key, requireFresh=true )
{
    if (!(key in record) || record[key]=="") return false;
    local h=this.getHub(record[key]);
    return h!=null && h.Owner==record[key+"Owner"] && h.Epoch==record[key+"Epoch"] && this.site(h)!=null && (!requireFresh || !h.Frozen);
};
F.link <- function( key, h=null, a=null, p=null, g=null )
{
    local v={ Key=key, UID="", Day=this.D.Day, Seed=0, Epoch="Epoch" in this.D.Crises?this.D.Crises.Epoch:0,
        Child=a==null?"":a.UID, FacilityID=a==null?0:a.ID, Damage=a==null?0:a.Damage,
        Target=p==null?0:p.getID(), TargetFaction=p==null?0:p.getFaction(), Party=g==null?"":g.UID,
        Cargo=g==null?"":g.Cargo, Capture="", Person=0, OtherID=0, OtherFaction=0, TargetName=p==null?"":p.getName(),
        Guard="", Job="", Anchor=0, Battle="", Claimed=false, Side="", Pledge="", Paid=0, Route=0, Extra=0, Token="", Hold="", Unit="", Mark="" };
    this.stamp(v,"Home",h);
    this.stamp(v,"Rival",null);
    return v;
};
F.sameFacility <- function( v, housing=null )
{
    local h=housing==null?this.getHub(v.Home):housing, a=this.findChild(h,v.Child);
    return a!=null && a.Active && a.ID==v.FacilityID && a.Damage==v.Damage && this.entity(a.ID)!=null;
};
F.sameEnemy <- function( v )
{
    local p=this.entity(v.Target);
    if (p==null || p.getFaction()!=v.TargetFaction || v.Party!="" && this.liveGroup(v.Party)==null) return false;
    if (v.Party!="" && p.getFlags().get("FH_Group")!=v.Party) return false;
    return true;
};
F.weakHouse <- function( h )
{
    if (!this.freshHome(h)) return false;
    if (h.Balance.Manpower<180) return true;
    foreach (a in h.Children) if (!a.Active) return true;
    return false;
};
F.findCargo <- function( role, issuer=null )
{
    foreach (id,sh in this.D.Shipments)
    {
        if (sh.State!="outbound" && (role!="levy" || sh.State!="returning") || this.locked(id)) continue;
        local h=this.getHub(sh.SourceHubUID), dest=this.getHub(sh.TargetHubUID);
        if (this.liveGroup(sh.PartyUID)==null || !this.freshHome(h) || dest==null) continue;
        if (role=="levy" && h.Kind=="north" && dest.Kind=="holy" && (issuer==null || h==issuer)) return this.D.Parties[sh.PartyUID];
        if (role=="arms" && h.Kind=="north" && dest.Kind=="north" && issuer!=null && issuer!=h && !this.allied(h,issuer))
            foreach (i in sh.Items) if (i.PoolID=="Armory") return this.D.Parties[sh.PartyUID];
        if (role=="nest" && h.Kind=="court" && sh.Slot!="") return this.D.Parties[sh.PartyUID];
    }
    return null;
};
F.shipInMotion <- function( v, both=false )
{
    if (!(v.Cargo in this.D.Shipments) || !this.sameEnemy(v)) return false;
    local sh=this.D.Shipments[v.Cargo];
    return sh.PartyUID==v.Party && (sh.State=="outbound" || both && sh.State=="returning");
};
// Bind the hall action to the live expedition, not the order that may
// precede it by several days. The ordinary army and shipment loops own travel.
F.PurgeSelection <- null;
F.purgeLink <- function(g,lock="")
{
    if (!this.on("CrisisLink") || !this.signed() || !this.holyAlive() || g==null
        || g.Source!="holy" || g.Kind!="purge" || g.State=="returning" || g.Recall
        || g.UID in this.D.Court.Paid || "PurgeFought" in g || this.locked(g.UID,lock)) return null;
    local h=this.getHub("court"), holy=this.getHub("holy");
    if (!this.freshHome(h) || h.Route!="pact" || g.Owner!=holy.Owner || g.Epoch!=holy.Epoch) return null;
    local a=this.findChild(h,g.Facility);
    if (a==null && g.Facility=="")
        foreach (slot in h.Children) if (slot.ID==g.Target) {a=slot;break;}
    if (a==null || !a.Active || a.ID!=g.Target || a.ID!=g.Destination || this.entity(a.ID)==null) return null;
    local p=this.liveGroup(g.UID);
    if (p==null || p.getFaction()!=holy.Owner || p.getID()!=g.ID || p.isInCombat() || p.getTroops().len()==0) return null;
    local v=this.link("E10",h,a,p,g);
    v.PactEpoch <- this.D.Court.Epoch;
    return v;
};
F.samePurge <- function(v)
{
    if (v==null || !(v.Party in this.D.Parties) || !this.stillOwned(v,"Home") || !this.sameFacility(v)
        || !this.sameEnemy(v) || "PactEpoch" in v && v.PactEpoch!=this.D.Court.Epoch) return false;
    local live=this.purgeLink(this.D.Parties[v.Party],v.UID);
    return live!=null && live.Child==v.Child && live.Target==v.Target && live.FacilityID==v.FacilityID;
};
F.purgeName <- function(v)
{
    local a=this.findChild(this.getHub("court"),v.Child);
    return a==null?"王庭分巢":this.Facilities.court[a.Index].Name;
};
F.openPurge <- function(v)
{
    if (this.PurgeSelection!=null || this.D.Encounter!=null || this.Active!=null || !this.samePurge(v)) return false;
    this.PurgeSelection=v;
    local ok=false;
    try {ok=this.triggerEvent("E10");}
    catch(e) {this.PurgeSelection=null;throw e;}
    this.PurgeSelection=null;
    return ok;
};
F.requestRelief <- function( h, a, group )
{
    if (h==null || h.Kind!="court" || !this.signed() || group==null || a==null || !a.Active
        || !(group.UID in this.D.Parties) || this.D.Parties[group.UID]!=group
        || group.Target!=a.ID || group.Facility!=a.UID || this.liveGroup(group.UID)==null) return;
    if (!this.requestProtection(a,group.UID,group.ID)) return;
    this.report("distress",h,this.entity(a.ID),this.D.Court.Duty.Deadline,group.ID,"relief",group.UID);
};
F.frEventID <- function( key )
{
    if (key=="C10") return "event.event_merc_bidding_war";
    return "event."+(key.slice(0,1)=="C"?"fr_":"")+this.Stories[key].Script;
};
F.triggerEvent <- function( key )
{
    if (!this.on("CrisisLink") || !(key in this.Stories)) return false;
    return ::World.Events.fire(this.frEventID(key),false);
};
F.worldStory <- function( k )
{
    if (!this.on("CrisisLink") || this.Loading || this.IsPreSim || this.Creating || this.D.Encounter!=null || !(k in this.Stories)) return null;
    if (!S.isActive() && ["E1","E3","E4","E6","E9","E10","E12"].find(k)!=null) return null;
    if (!S.Flight.isEnabled() && ["E4","E5","E8","E11"].find(k)!=null) return null;
    local player=::World.State.getPlayer();
    if (player==null || ::MSU.isNull(player)) return null;
    local tile=player.getTile(), day=this.D.Day, night=!::World.getTime().IsDaytime;
    local court=this.getHub("court"), holy=this.getHub("holy"), c=this.D.Court;
    if (k=="E1")
    {
        if (!this.inviteReady() || tile.IsOccupied) return null;
        return this.link(k,court);
    }
    if (k=="E2")
    {
        if (!this.courtAlive() || !this.forest(tile)) return null;
        local a=this.child(court,2);
        if (court.State!="molt" && (a==null || this.travelDist(this.entity(a.ID))>6)) return null;
        return this.link(k,court,a);
    }
    if (k=="E3")
    {
        if (!night || !this.on("GoblinEcology")) return null;
        foreach (bro in S.humans()) if (bro.isAlive() && S.isGoblinBrother(bro))
        {
            local v=this.link(k);
            v.Person=bro.getID();
            return v;
        }
        return null;
    }
    if (k=="E4")
    {
        if (!this.signed() || !this.isCrisis("greenskins") || day<this.D.Crises.Since+10 || this.D.Crises.Pivot ||
            ("C2."+this.D.Crises.Epoch) in this.D.History) return null;
        return this.link(k,court);
    }
    if (k=="E5" || k=="E6" || k=="E7")
    {
        foreach (h in this.hubs("north"))
        {
            if (!this.freshHome(h)) continue;
            if (k=="E5")
            {
                local a=this.child(h,0);
                if (a==null || !night || !this.courtAlive() || this.locked(a.UID) || this.travelDist(this.entity(a.ID))>4) continue;
                return this.link(k,h,a);
            }
            if (k=="E6")
            {
                if (!this.isCrisis("noble") || !this.weakHouse(h) || "Insider" in h && h.Insider==h.Epoch) continue;
                local g=this.findCargo("arms",h);
                if (g!=null) return this.link(k,h,null,this.liveGroup(g.UID),g);
            }
            if (k=="E7")
            {
                if (!this.holyAlive() || S.crusaderStage()!=1 || this.inRift(h.Owner) || h.State!="levy" || this.travelDist(this.site(h))>6) continue;
                local g=this.findCargo("levy",h);
                if (g!=null) return this.link(k,h,null,this.liveGroup(g.UID),g);
            }
        }
        return null;
    }
    if (k=="E8" || k=="E9")
    {
        foreach (h in this.hubs("south"))
        {
            if (!this.tolerates(h)) continue;
            if (k=="E8")
            {
                local a=this.child(h,0);
                if (a==null || this.travelDist(this.entity(a.ID))>5 || h.State!="eagle_season" && h.State!="arena") continue;
                return this.link(k,h,a);
            }
            if (this.dune(tile) && this.travelDist(this.site(h))<=8 && (!("Refused" in h) || h.Refused<=day)) return this.link(k,h);
        }
        return null;
    }
    if (k=="E10")
    {
        if (this.PurgeSelection!=null) return this.samePurge(this.PurgeSelection)?this.PurgeSelection:null;
        foreach (g in this.D.Parties)
        {
            local link=this.purgeLink(g);
            if (link!=null) return link;
        }
        return null;
    }
    if (k=="E11")
    {
        if (!this.frontier(tile) || !this.isCrisis("holy")) return null;
        foreach (n in this.hubs("north")) foreach (s in this.hubs("south"))
            if (this.freshHome(n) && this.freshHome(s) && !this.allied(n,s))
            {
                local v=this.link(k,n);
                this.stamp(v,"Rival",s);
                return v;
            }
        return null;
    }
    if (k=="E12" && this.isCrisis("undead") && this.holyAlive())
    {
        local ancient=this.factionOf(["Undead","AncientDead"]);
        if (ancient==null) return null;
        local v=this.link(k,holy);
        v.OtherFaction=ancient.getID();
        return v;
    }
    return null;
};
F.storyScore <- function( k )
{
    if (k=="E10" || !this.on("CrisisLink") || !this.D.Stages[1] || this.worldStory(k)==null) return 0;
    if (k=="E3" && "Discipline" in this.D.Court) return 1;
    return k=="E4"?100:k=="E1"?95:k=="E6"?70:k=="E3"?8:20;
};
F.storyGone <- function( k )
{
    if (k=="E1") return "骨筒里只剩一封空信，王庭的使者早已离去。";
    if (k=="E5") return "山道尽头只剩废墟余烬。队伍踏过冷灰，转头下了山。";
    if (k=="E3") return "偷盐的地精早已离开了队伍，帐下无人应声。";
    if (k=="E9") return "商人已走。如今要谈这座城的生意，得去找接管城门的人。";
    return "局势已变，这桩事已经作罢。战团没有付出任何代价。";
};
F.beginStory <- function( k )
{
    local v=k.slice(0,1)=="C"?this.contractLink(k):this.worldStory(k);
    if (v==null) return null;
    if (v.UID!="") return v;
    v.UID=this.next("story");
    v.Seed=::Math.rand(1,2147483000);
    this.D.Events[v.UID] <- v;
    return v;
};
F.storyLabel <- function( v, choice, label )
{
    if (v.Key=="E10") return choice==0 ? "驰援"+this.purgeName(v)+"，拦截焚巢队" : "放弃"+this.purgeName(v)+"，趁机截取圣廷补给";
    if (v.Key=="C10" && choice==0) return label+"（履约酬劳 +15%）";
    if (v.Job!="" && v.Job in this.D.Contracts)
    {
        local j=this.D.Contracts[v.Job], k=v.Key;
        if (k=="C3" && choice==1) return label+"（固定 3,800 克朗）";
        if ((k=="C4" || k=="C1" || k=="C3" || k=="C9") && choice<=1 && !(k=="C9" && choice==1))
        {
            local pct=k=="C4"?(choice==0?160:40):k=="C1" && choice==1?70:100;
            return label+"（总计 "+this.wage(j,pct)+" 克朗）";
        }
    }
    return label;
};
F.isCurrentStory <- function( v )
{
    if (v==null || !this.on("CrisisLink") || v.Claimed || v.UID=="" || !(v.UID in this.D.Events) || this.D.Events[v.UID]!=v) return false;
    local k=v.Key,h=this.getHub(v.Home), c=this.D.Court;
    if (k.slice(0,1)=="C") return this.checkContractLink(v);
    if (!S.isActive() && ["E1","E3","E4","E6","E9","E10","E12"].find(k)!=null) return false;
    if (k=="E3")
    {
        local bro=this.traveller(v.Person);
        return bro!=null && S.isGoblinBrother(bro);
    }
    if (!this.stillOwned(v,"Home")) return false;
    if (!S.Flight.isEnabled() && ["E4","E5","E8","E11"].find(k)!=null) return false;
    if (["E4","E6","E11","E12"].find(k)!=null && this.D.Crises.Epoch!=v.Epoch) return false;
    if (k=="E1") return this.inviteReady(false);
    if (k=="E2") return this.courtAlive() && this.forest(::World.State.getPlayer().getTile());
    if (k=="E4") return this.signed() && this.isCrisis("greenskins") && !this.D.Crises.Pivot && !(("C2."+v.Epoch) in this.D.History);
    if (k=="E5") return this.courtAlive() && this.sameFacility(v) && !this.locked(v.Child,v.UID);
    if (k=="E6") return this.isCrisis("noble") && this.shipInMotion(v) && !this.locked(v.Cargo,v.UID);
    if (k=="E7") return this.holyAlive() && !this.inRift(h.Owner) && this.shipInMotion(v) && !this.locked(v.Cargo,v.UID);
    if (k=="E8") return this.sameFacility(v) && this.tolerates(h);
    if (k=="E9") return this.tolerates(h);
    if (k=="E10") return this.samePurge(v);
    if (k=="E11") return this.isCrisis("holy") && this.stillOwned(v,"Rival");
    if (k=="E12") return this.isCrisis("undead") && this.holyAlive() && ::World.FactionManager.getFaction(v.OtherFaction)!=null;
    return false;
};
