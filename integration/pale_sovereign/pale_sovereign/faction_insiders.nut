// The signet is an offer until the player accepts. Scoring, opening the
// event and inspecting the map must not debit a pool, spawn a unit or lock cargo.
local S=::PaleSovereign, F=S.FH;

F.openSignetHome <- function(h)
{
    if (!this.isCrisis("noble") || !this.freshHome(h) || h.Kind!="north" || !this.weakHouse(h)
        || "Insider" in h && h.Insider==h.Epoch) return false;
    foreach (r in this.D.Contacts)
        if (r.Home==h.UID && r.Epoch==h.Epoch && r.Crisis==this.D.Crises.Epoch && r.End>this.D.Day) return false;
    return true;
};
F.signetSource <- function(issuer,h)
{
    return this.freshHome(issuer) && this.freshHome(h) && h.Kind=="north"
        && (h.UID==issuer.UID || !this.allied(h,issuer));
};
F.signetShipment <- function(issuer,sh,except="")
{
    if (sh==null || sh.State!="outbound" && sh.State!="returning" || sh.Items.len()==0 || "Foal" in sh || "Agreement" in sh
        || this.locked(sh.ShipmentID,except) || this.locked(sh.PartyUID,except)
        || !this.validSide(sh,"Source") || !this.signetSource(issuer,this.getHub(sh.SourceHubUID))) return null;
    local p=this.liveGroup(sh.PartyUID);
    if (p==null || p.isInCombat() || p.getTroops().len()==0 || p.getFaction()!=sh.SourceOwnerUID) return null;
    local g=this.D.Parties[sh.PartyUID];
    if (g.Kind!="supply" || g.Cargo!=sh.ShipmentID || g.Source!=sh.SourceHubUID || g.Epoch!=sh.SourceEpoch
        || g.State!=sh.State || g.PatrolRole!="" || "Action" in g || "SignetRun" in g && g.SignetRun.UID!=except) return null;
    foreach (item in sh.Items) if (item.Amount>0 && item.Receipt=="") return g;
    return null;
};
F.findSignetCargo <- function(h)
{
    if (h==null) return null;
    local best=null, weight=-1;
    foreach (sh in this.D.Shipments)
    {
        local g=this.signetShipment(h,sh);
        if (g==null) continue;
        local score=(sh.State=="outbound"?8:0)+(g.Source!=h.UID?4:0);
        foreach (it in sh.Items) if (it.PoolID=="Armory" && it.Amount>0) {score+=2;break;}
        if (score>weight) {weight=score;best=g;}
    }
    return best;
};

// This uses the same four guards and load as a northern arms shipment.
// The outpost is a handover point. Unclaimed stock returns to its owner.
F.signetLoad <- @() {Armory=24,Manpower=16};
F.signetQuote <- function(issuer,h,slot="")
{
    if (!this.signetSource(issuer,h) || h.Siege || h.Suspended>this.D.Day || h.State=="embargo"
        || !this.lampSupplyReady(h.ID) || this.site(h).isInCombat()) return null;
    local cost=this.signetLoad(), guard=this.priceUnit(h,this.supplyRole[h.Kind]);
    if (guard==null) return null;
    for (local i=0;i<4;++i) this.plus(cost,guard.Cost);
    if (!this.quote(h,cost)) return null;
    local origin=this.site(h), best=null, distance=-1;
    foreach (a in h.Children)
    {
        if (!a.Active || slot!="" && a.UID!=slot || this.locked(a.UID)) continue;
        local dest=this.entity(a.ID);
        if (dest==null || dest.isInCombat() || !this.lampSupplyReady(a.ID) || !this.canDispatch(h,"supply",dest)) continue;
        local dist=this.wildDistance(origin.getTile(),dest.getTile());
        if (dist==null || dist<1 || dist<=distance) continue;
        distance=dist;best=a;
    }
    return best;
};
F.signetOffer <- function()
{
    if (!this.isCrisis("noble")) return null;
    local candidates=[];
    foreach (h in this.hubs("north"))
    {
        if (!this.openSignetHome(h)) continue;
        local g=this.findCargo("arms",h);
        if (g!=null) return this.link("E6",h,null,this.liveGroup(g.UID),g);
        candidates.push(h);
    }
    foreach (h in candidates)
    {
        // Prefer an enemy shipment and only then an inside job against
        // the issuer's own quartermaster. No trade between enemy houses.
        for (local pass=0;pass<2;++pass) foreach (source in this.hubs("north"))
        {
            if ((source==h)!=(pass==1)) continue;
            local a=this.signetQuote(h,source);
            if (a==null) continue;
            local v=this.link("E6",h);
            this.stamp(v,"Rival",source);
            v.Token=a.UID;v.Extra=a.ID;v.Mark=a.Damage;v.TargetName=source.Name+"军械车队";
            return v;
        }
    }
    return null;
};
F.signetReady <- function(v)
{
    local h=this.getHub(v.Home);
    if (!this.openSignetHome(h)) return false;
    if (v.Cargo!="")
        return this.shipInMotion(v,true) && this.signetShipment(h,this.D.Shipments[v.Cargo],v.UID)!=null;
    if (v.Token=="" || !this.stillOwned(v,"Rival")) return false;
    local a=this.signetQuote(h,this.getHub(v.Rival),v.Token);
    return a!=null && a.ID==v.Extra && a.Damage==v.Mark;
};
F.acceptSignet <- function(v)
{
    if (v.Claimed || !this.isCurrentStory(v) || v.UID in this.D.Contacts) return false;
    local h=this.getHub(v.Home), until=this.D.Day+10;
    if (v.Cargo=="")
    {
        local src=this.getHub(v.Rival), a=this.findChild(src,v.Token);
        local sh=this.sendCargo(src,src,this.signetLoad(),v.TargetName,0,a);
        if (sh==null) return false;
        local g=this.D.Parties[sh.PartyUID];
        g.SignetRun <- {UID=v.UID,End=until,Slot=a.UID,Damage=a.Damage,Site=a.ID};
        g.Ends=until;
        v.Target=g.ID;v.TargetFaction=g.Owner;v.Party=g.UID;v.Cargo=sh.ShipmentID;
    }
    this.D.Locks[v.Cargo] <- v.UID;
    this.D.Contacts[v.UID] <- {UID=v.UID,Home=v.Home,End=until,Target=v.Target,Cargo=v.Cargo,
        Party=v.Party,Epoch=h.Epoch,Owner=h.Owner,Crisis=v.Epoch};
    this.trackParty(this.entity(v.Target),v.UID,"持戒内应");
    return true;
};
F.signetContact <- function(id,g)
{
    if (!this.on("CrisisLink") || !S.isActive() || !this.isCrisis("noble") || g==null || !(id in this.D.Contacts)) return false;
    local r=this.D.Contacts[id], h=this.getHub(r.Home);
    if (!this.freshHome(h) || h.Owner!=r.Owner || h.Epoch!=r.Epoch || r.Crisis!=this.D.Crises.Epoch
        || r.End<=this.D.Day || r.Target!=g.ID || r.Cargo!=g.Cargo || "Party" in r && r.Party!=g.UID
        || !(g.Cargo in this.D.Locks) || this.D.Locks[g.Cargo]!=id || !(g.Cargo in this.D.Shipments)) return false;
    local sh=this.D.Shipments[g.Cargo];
    return sh.PartyUID==g.UID && sh.SourceHubUID==g.Source && sh.SourceEpoch==g.Epoch && g.Kind=="supply"
        && this.validSide(sh,"Source") && !this.locked(g.UID,id)
        && (sh.State=="outbound" || sh.State=="returning") && sh.State==g.State && this.liveGroup(g.UID)!=null;
};
F.signetStation <- function(h,g,p,sh,dest)
{
    local r=g.SignetRun, a=this.findChild(h,r.Slot);
    if (a==null || !a.Active || a.Damage!=r.Damage || a.ID!=r.Site || dest==null || dest.getID()!=r.Site
        || !this.signetContact(r.UID,g) || this.D.Day>=r.End || h.Siege || h.Frozen || g.Recall)
    {
        this.closeContact(r.UID,false);
        this.resolveShipment(sh,"returning");
        return true;
    }
    if (p.getTile().getDistanceTo(dest.getTile())>1) return false;
    g.LastMove=this.D.Day;
    return true;
};
