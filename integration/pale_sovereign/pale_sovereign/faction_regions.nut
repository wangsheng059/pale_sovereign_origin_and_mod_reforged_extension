local S=::PaleSovereign,F=S.FH;
// One bounded aftermath per actual loss. The entity tag prevents reuse of a
// world ID from removing somebody else's party during expiry.
F.spawnStragglers <- function(h,origin)
{
    local north=h.Kind=="north", manager=::World.FactionManager;
    local fac=manager.getFactionOfType(north?::Const.FactionType.Bandits : ::Const.FactionType.Beasts);
    local tile=this.departure(origin);
    if (fac==null || tile==null) return false;
    local names=north?[["Footman",3],["Billman",1],["BanditRaider",3],["Arbalester",1]]:[["WildGiantSpider",1],["Direwolf",4]];
    foreach (entry in names) if (!(entry[0] in ::Const.World.Spawn.Troops)) return false;
    local p=::World.spawnEntity("scripts/entity/world/party",tile.Coords);
    if (p==null) return false;
    p.getFlags().set("PaleFlightSpawnInjected",true);
    p.getFlags().set("FH_Strays",h.UID);
    p.setName(north?"溃散的家族逃兵":"失巢蛛狼群");
    p.setDescription(north?"失去主堡的军士和强盗结伴劫掠。":"从王庭逃出的巨蛛和座狼在废墟附近捕猎。");
    p.setFaction(fac.getID());
    p.getSprite("body").setBrush(north?"fh_party_deserters":"fh_party_strays");
    foreach (entry in names) for (local i=0;i<entry[1];++i)
        ::Const.World.Common.addTroop(p,{Type=::Const.World.Spawn.Troops[entry[0]]},false,0);
    p.updateStrength();
    p.setOriginalStrength(p.getStrength());
    p.setLooting(false);
    p.setUsingGlobalVision(false);
    fac.addUnit(p);
    p.getController().addOrder(::new("scripts/ai/world/orders/roam_order"));
    h.Strays <- {ID=p.getID(),Until=this.D.Day+10,X=tile.SquareCoords.X,Y=tile.SquareCoords.Y};
    return true;
};
F.regionDay <- function(day)
{
    foreach(h in this.D.Hubs)
    {
        if ("Strays" in h)
        {
            local r=h.Strays, p=this.entity(r.ID), home=::World.getTileSquare(r.X,r.Y);
            if (p==null || p.getFlags().get("FH_Strays")!=h.UID) delete h.Strays;
            else if (!p.isInCombat())
            {
                if (day>=r.Until) { delete h.Strays; p.die(); }
                else if (p.getTile().getDistanceTo(home)>6) this.route(p,home);
                else if (!p.getController().getOrders().len()) p.getController().addOrder(::new("scripts/ai/world/orders/roam_order"));
            }
        }
        if (h.Destroyed || !("RefugeUntil" in h) || h.RefugeUntil>day || h.Siege || this.Active!=null) continue;
        h.Roster=h.Roster.filter(@(_,u) !("HolyRefuge" in u));
        delete h.RefugeUntil;
    }
};
F.regionalLoss <- function(h,site)
{
    if (site==null || this.IsPreSim || this.Loading || "NextShock" in h && this.D.Day<h.NextShock) return;
    h.NextShock <- this.D.Day+20;
    local until=this.D.Day+10, msg="";
    if (h.Kind=="court" || h.Kind=="north")
    {
        if ("Strays" in h || !this.spawnStragglers(h,site)) return;
        msg=h.Kind=="court"?"蛛狼群逃出王庭，将在废墟附近游荡十天。":"逃兵在主堡附近集结，将在十天内散去。";
    }
    if (h.Kind=="south")
    {
        until=this.D.Day+15;
        foreach(other in this.hubs("south"))
        {
            if (h==other || other.Frozen || this.site(other)==null || site.getTile().getDistanceTo(this.site(other).getTile())>50) continue;
            other.ShortageUntil <- until;
            other.Due.Supply=::Math.min(other.Due.Supply,this.D.Day+1);
        }
        msg="附近城邦改道调运物资，军械与鞍甲涨价 10%，持续十五天。";
    }
    if (h.Kind=="holy")
    {
        local best=null, dist=999;
        foreach(n in this.hubs("north"))
        {
            local s=this.site(n);
            if (n.Frozen || n.Siege || s==null || "RefugeUntil" in n) continue;
            local d=site.getTile().getDistanceTo(s.getTile());
            if (d<dist) { best=n; dist=d; }
        }
        if (best==null) return;
        until=this.D.Day+20;
        best.RefugeUntil <- until;
        foreach(k in ["PaleCrusaderBattleMonk","PaleCrusaderWitchHunter","PaleCrusaderPriest"])
        {
            local u=this.unit(best,"foot"), def=::Const.World.Spawn.Troops[k];
            u.BaseScript <- def.Script; u.BasePower <- def.Strength; u.HolyRefuge <- true;
            best.Roster.push(u);
        }
        msg="圣廷余部退守"+best.Name+"，协防二十天。";
    }
    this.report("change",h,site,until,0,msg,h.UID);
};
F.Hooks.Ownership.push(function(h,tx)
{
    if (h.Kind!="north" && h.Kind!="south") return;
    local site=F.site(h);
    if(site==null) return;
    local f=site.getFlags();
    foreach(k in ["FH_StableFrom","FH_TraderUntil","FH_NextTrader","FH_TradeUsed"]) f.remove(k);
    if (tx.OldOwnerUID==h.Original && h.Owner!=h.Original) F.regionalLoss(h,site);
});
F.capitalDay <- function(town,day)
{
    local h=this.of(town), f=town.getFlags();
    if (h==null || !S.conquestSpec(town).Capital) return;
    if (!f.has("FH_StableFrom")) f.set("FH_StableFrom",day);
    if (h.Siege || day-f.getAsInt("FH_StableFrom")<10 || day<f.getAsInt("FH_NextTrader")) return;
    f.set("FH_NextTrader",day+20);
    f.set("FH_TraderUntil",day+4);
    f.set("FH_TradeUsed",false);
    this.report("trader",h,town,day+3,0,"行商带来当地物资。在据点与设施页靠近城镇交易，每次停留限购一份。",h.UID);
};
F.traderStock <- {north=["misc/gryphon_feathers_item","狮鹫羽毛",1],south=["misc/eagle_feathers_item","巨鹰羽毛",1],court=["misc/spider_silk_item","蛛丝",3]};
F.capitalTrade <- function(h,site,until)
{
    local f=site.getFlags();
    if (this.of(site)!=h || !S.conquestSpec(site).Capital || h.Siege || this.travelDist(site)>1 ||
        this.D.Day>=until || f.getAsInt("FH_TraderUntil")!=until || f.get("FH_TradeUsed")==true || ::World.Assets.getMoney()<350) return false;
    local row=this.traderStock[h.Kind];
    f.set("FH_TradeUsed",true);
    ::World.Assets.addMoney(-350);
    S.pendingItem(row[0],row[2]);
    return true;
};
F.capitalGuard <- function(site,entities)
{
    if (!this.Enabled || !S.conquestSpec(site).Capital) return;
    local h=this.of(site), f=site.getFlags();
    if (h==null || !f.has("FH_StableFrom") || this.D.Day-f.getAsInt("FH_StableFrom")<10) return;
    foreach (key in h.Kind=="north"?["RF_SkeletonHeavyElite","SkeletonHeavyPolearm"]:["SkeletonHeavy","SkeletonHeavyPolearm"])
    {
        local t=clone ::Const.World.Spawn.Troops[key];
        t.Faction <- ::Const.Faction.PlayerAnimals;
        t.PaleAlly <- true;
        t.PaleMountDecided <- true;
        t.Variant <- 0;
        t.Callback <- function(a,tag){S.lockAllyLoot(a);a.getFlags().set("FH_NoCapture",true);};
        entities.push(t);
    }
};
