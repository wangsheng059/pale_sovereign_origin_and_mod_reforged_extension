local S=::PaleSovereign, F=S.FH, M=S.Mounts;
F.questPlot <- function( s, k )
{
    local origin=s.getTile(), x=origin.SquareCoords.X, y=origin.SquareCoords.Y, size=::World.getMapSize();
    local best=null, rank=100000;
    for (local i=::Math.max(0,x-16);i<::Math.min(size.X,x+17);++i)
    for (local j=::Math.max(0,y-16);j<::Math.min(size.Y,y+17);++j)
    {
        local t=::World.getTileSquare(i,j), d=origin.getDistanceTo(t);
        if (d<5 || d>15 || !this.safePlot(t)) continue;
        local prefer=k=="C2"?this.terrainIn(t,["Hills","Highlands"]):k=="C9"?this.terrainIn(t,["Badlands","Steppe","Desert"]):this.forest(t);
        local score=(prefer?0:1000)+d*30+t.ID%30;
        if (score<rank) {rank=score;best=t;}
    }
    return best;
};
F.BatPackFigure <- "figure_vampiric_bat";
// Legacy quest parties may have been saved with no body. Validate both IDs
// before touching a world entity because party IDs can be reused.
F.restoreQuestFigures <- function()
{
    local job=this.jobActive(), key="", figure="";
    if (job!=null && job.Key=="G4")
    {
        key=job.Link;
        figure=this.BatPackFigure;
    }
    else
    {
        job=this.frontJob();
        if (job==null || (job.Key!="tr31" && job.Key!="tr33") || !("Spawned" in job) || !job.Spawned) return;
        key=job.UID;
        figure=this.crisisSpawnSpec(job.Key).Brush;
    }
    local p=this.entity(job.Target);
    if (p!=null && p.isParty() && p.getFlags().get("FH_QuestID")==key && ::doesBrushExist(figure))
        p.getSprite("body").setBrush(figure);
};
F.Hooks.Rebind.push(@() F.restoreQuestFigures());
F.questParty <- function( tile, fac, name, rows, brush, id )
{
    if (tile==null || fac==null || this.IsPreSim) return null;
    foreach (r in rows) if (!(r[0] in ::Const.World.Spawn.Troops)) return null;
    local p=::World.spawnEntity("scripts/entity/world/party",tile.Coords);
    if (p==null) return null;
    p.getFlags().set("PaleFlightSpawnInjected",true);
    p.getFlags().set("FH_QuestID",id);
    p.setFaction(fac.getID());
    p.setName(name);
    p.setDescription(name+"驻守在此。接近后可在军情中查看详情。");
    p.setAlwaysAttackPlayer(false);
    p.m.IsAttackableByAI=true;
    if (::doesBrushExist(brush)) p.getSprite("body").setBrush(brush);
    foreach (r in rows)
    for (local i=0;i<r[1];++i)
    {
        local troop=clone ::Const.World.Spawn.Troops[r[0]];
        troop.FH_QuestKey <- r[0];
        troop.FH_QuestID <- id;
        ::Const.World.Common.addTroop(p,{Type=troop},false,0);
    }
    p.updateStrength();
    p.setOriginalStrength(p.getStrength());
    fac.addUnit(p);
    foreach (key in [::Const.World.AI.Behavior.ID.Flee,::Const.World.AI.Behavior.ID.Attack])
    {
        local behavior=p.getController().getBehavior(key);
        if (behavior!=null) behavior.setEnabled(false);
    }
    return p;
};
F.externalTargets <- function( k )
{
    local list=[], fm=::World.FactionManager;
    foreach (fac in fm.getFactions())
    {
        if (fac==null || ::MSU.isNull(fac) || fac.isAlliedWithPlayer()) continue;
        if (k=="G1" && fac.getType()!=::Const.FactionType.Orcs) continue;
        foreach (p in fac.getUnits())
        {
            if (p==null || ::MSU.isNull(p) || !p.isAlive() || p.isInCombat() || p.getTroops().len()==0) continue;
            local f=p.getFlags();
            if (f.has("FH_Focus") || f.has("FH_QuestID") || f.has("FH_Cargo") || f.has("FH_PatrolBoss")) continue;
            local legal=k=="G5";
            if (!legal)
            {
                foreach(t in p.getTroops())
                if ("Script" in t && t.Script.find(k=="G1"?"orc_wyvern_rider":"vampiric_bat")!=null) {legal=true;break;}
            }
            if (legal) list.push(p);
        }
    }
    list.sort(@(a,b) F.travelDist(a)<=>F.travelDist(b));
    return list;
};
F.garrisonOpponent <- function( h, kind )
{
    local near=null, dist=100000;
    foreach(other in this.hubs(kind))
    {
        if (other==h || !this.freshHome(other)) continue;
        local n=this.site(other).getTile().getDistanceTo(this.site(h).getTile());
        if (!this.allied(other,h)) n-=2000;
        if (n<dist) {near=other;dist=n;}
    }
    return near;
};
F.foalSource <- function( h )
{
    local site=this.site(h), best=null, dist=999;
    foreach(s in ::World.EntityManager.getSettlements())
    {
        if (s==site || !s.isAlive() || !s.isActive() || S.isCastle(s) || !::World.FactionManager.isAllied(h.Owner,s.getFaction())) continue;
        local n=site.getTile().getDistanceTo(s.getTile());
        if (n>=6 && n<dist) {best=s;dist=n;}
    }
    return best;
};
F.jobFaction <- function( k, h )
{
    if (k=="C7" || k=="C8")
    {
        local town=S.castleHere();
        return town==null?null: ::World.FactionManager.getFaction(town.getFaction());
    }
    return h==null?null: ::World.FactionManager.getFaction(h.Owner);
};
F.jobActive <- function()
{
    local id=this.D.ContractID;
    return id!="" && id in this.D.Contracts && this.D.Contracts[id].State=="active"?this.D.Contracts[id]:null;
};
F.jobOpen <- function( k,h )
{
    if (!this.Enabled || !this.on("CrisisLink") || !(k in this.JobTypes) || h==null || !this.freshHome(h)) return false;
    local t=this.JobTypes[k], d=this.D.Day;
    if (this.jobActive()!=null || ::World.Contracts.getActiveContract()!=null || d<t.First || h.Siege) return false;
    if (!(t.Issuer==h.Kind || t.Issuer=="pale" && h.Kind=="holy" || t.Issuer=="crisis" && h.Kind!="holy")) return false;
    if (h.Kind=="court" && (!this.courtAlive() || !this.canCourt("order"))) return false;
    if ((h.Kind=="north" || h.Kind=="south") && !this.tolerates(h)) return false;
    if (h.Kind=="holy" && (!this.holyAlive() || !S.isActive() || S.castleHere()==null)) return false;
    if (["G1","G2","G4","C3","C6","C7","C8"].find(k)!=null && !S.Flight.isEnabled()) return false;
    if (["G1","G2","C3","C6","C7","C8"].find(k)!=null && !M.Enemies.isEnemyMountsEnabled()) return false;
    if ((["G2","C1"].find(k)!=null || k=="C9" && !this.on("UndeadHub")) && !this.holyAlive()) return false;
    local crisis=this.D.Crises;
    if (k=="C2" || k=="C4")
    {
        if (!this.isCrisis("greenskins") || crisis.Pivot || !this.courtAlive()) return false;
        if (k=="C2" && (!("Since" in crisis) || d-crisis.Since<10 || ("C2."+crisis.Epoch) in this.D.History)) return false;
    }
    if (k=="C9" && (!this.isCrisis("undead") || (this.on("UndeadHub")?this.nextObelisk()==null:("Obelisk."+crisis.Epoch) in this.D.History))) return false;
    if (k=="C6" && !this.isCrisis("holy")) return false;
    if (k=="G6" && "Coup" in this.D.Court && this.D.Court.Coup>d) return false;
    local stamp="next."+k+"."+h.UID;
    return !(stamp in this.D.Filed) || this.D.Filed[stamp]<=d;
};
F.linkTarget <- function( v, p, g=null )
{
    if (p==null) return null;
    v.Target=p.getID();
    v.TargetName=p.getName();
    v.TargetFaction=p.getFaction();
    if (g!=null) { v.Party=g.UID; v.Cargo=g.Cargo; }
    return v;
};
F.jobTarget <- function( k, h )
{
    if (!this.jobOpen(k,h)) return null;
    local v=this.link(k,h), fm=::World.FactionManager, c=this.D.Court;
    switch (k)
    {
        case "G1": case "G4": case "G5":
        {
            local list=this.externalTargets(k);
            if (k=="G5")
            {
                foreach (i,p in list)
                for (local j=i+1;j<list.len();++j)
                {
                    local q=list[j];
                    if (fm.isAllied(p.getFaction(),q.getFaction()) || p.getTile().getDistanceTo(q.getTile())>30) continue;
                    v.OtherID=q.getID(); v.OtherFaction=q.getFaction();
                    return this.linkTarget(v,p);
                }
                return null;
            }
            if (list.len()!=0) return this.linkTarget(v,list[0]);
            if (k=="G4" && this.child(h,0)!=null && this.factionOf(["Beasts"])!=null) return v;
            return null;
        }
        case "G2": case "C4":
        {
            foreach(g in this.D.Parties)
            {
                if (g.Recall || g.State!="outbound" || g.Battle!="" || this.locked(g.UID)) continue;
                local p=this.liveGroup(g.UID);
                if (p==null || p.isInCombat() || p.getFlags().has("FH_Focus")) continue;
                if (k=="C4")
                {
                    if (g.Kind=="tide" && g.Source=="court" && g.Target==this.site(h).getID()) return this.linkTarget(v,p,g);
                }
                else if (g.Source=="holy" && g.Kind=="scout")
                    foreach (u in g.Members) if (u.Alive && u.Mount!="" && S.Flight.isFlyingMount(u.Mount)) return this.linkTarget(v,p,g);
            }
            return null;
        }
        case "G3": case "C7":
        {
            local g=this.findCargo(k=="G3"?"nest":"levy");
            if (g==null) return null;
            if (k=="C7") this.stamp(v,"Rival",this.getHub(g.Source));
            return this.linkTarget(v,this.liveGroup(g.UID),g);
        }
        case "G6":
            return this.linkTarget(v,this.site(h));
        case "C1":
        {
            local a=this.child(h,2);
            if (a==null || this.locked(a.UID)) return null;
            return this.link(k,h,a,this.entity(a.ID));
        }
        case "C2": case "C9":
        {
            if (k=="C9" && this.on("UndeadHub"))
            {
                local point=this.nextObelisk();
                if (point==null) return null;
                v.Token=point.UID;v.ManagedObelisk <- true;v.OtherFaction=point.Owner;
                return this.linkTarget(v,this.entity(point.ID));
            }
            local owner=k=="C2"?this.overseerFaction():this.factionOf(["Undead","AncientDead"]);
            if (owner==null) return null;
            v.OtherFaction=owner.getID();
            v.Token=k+"."+v.Epoch;
            if (v.Token in this.D.QuestTargets)
            {
                local obj=this.entity(this.D.QuestTargets[v.Token]);
                return obj!=null && obj.getFlags().get("FH_QuestID")==v.Token?this.linkTarget(v,obj):null;
            }
            return v;
        }
        case "C3":
        {
            local a=this.child(h,0), other=this.garrisonOpponent(h,"north"), origin=this.foalSource(h);
            if (a==null || other==null || origin==null || !this.courtAlive()) return null;
            v=this.link(k,h,a);
            v.Anchor=origin.getID();
            this.stamp(v,"Rival",other);
            return v;
        }
        case "C5":
            foreach (id,rec in this.D.Captured)
            {
                if (!("Bandit" in rec) || rec.Outcome!="" || this.locked(id) || rec.Employer!=h.UID || rec.Epoch!=h.Epoch) continue;
                local p=this.entity(rec.Bandit);
                if (p==null || p.getFlags().get("FH_CapturedCargoID")!=id || p.isInCombat()) continue;
                v.Capture=id;
                return this.linkTarget(v,p);
            }
            return null;
        case "C6": case "C8":
            foreach(target in this.hubs(k=="C6"?"north":"holy"))
            {
                if (!this.freshHome(target) || k=="C6" && this.allied(h,target)) continue;
                local a=this.child(target,0);
                if (a==null || this.locked(a.UID)) continue;
                v=this.link(k,h,a,this.entity(a.ID));
                this.stamp(v,"Rival",target);
                return v;
            }
            return null;
    }
    return null;
};
F.deployObjective <- function( v )
{
    local k=v.Key,h=this.getHub(v.Home),s=this.site(h);
    if (k=="C9" && this.on("UndeadHub")) return this.managedObjective(v);
    if (v.Target!=0) return this.sameEnemy(v);
    if (s==null) return false;
    if (k=="C3")
    {
        local source=this.entity(v.Anchor), troops=this.makeFoot(h,4);
        local hold="foal."+v.UID;
        if (source==null || !this.reserve(h,hold,this.listCost(troops,h))) return false;
        local g=this.newParty(h,source,s,"supply","皇家飞马幼驹车队",troops);
        if (g==null) { this.cancel(h,hold);return false; }
        this.commit(h,hold,null,g.UID);
        local sh=this.shipment(h,h,{SkyAeriePool=80,Armory=16},g);
        sh.Foal <- v.UID;
        sh.Gate <- false;
        sh.Origin <- v.Anchor;
        this.linkTarget(v,this.liveGroup(g.UID),g);
        return true;
    }
    local tile=this.questPlot(s,k), p=null;
    if (tile==null) return false;
    if (k=="C2")
    {
        p=this.makeOverseer(tile,v);
    }
    if (k=="C9" && !this.on("UndeadHub"))
    {
        p=::World.spawnLocation("scripts/entity/world/locations/fh_siphon_obelisk_location",tile.Coords);
        if (p!=null)
        {
            p.setFaction(v.OtherFaction);
            p.getFlags().set("FH_QuestID",v.Token);
            p.onSpawned();
            p.setDiscovered(true);
        }
    }
    if (k=="G4")
    {
        v.Token=v.UID;
        p=this.questParty(tile,this.factionOf(["Beasts"]),"血洞巨蝠群",[["VampiricBat",5]],this.BatPackFigure,v.Token);
    }
    if (p==null) return false;
    this.D.QuestTargets[v.Token] <- p.getID();
    this.linkTarget(v,p);
    return true;
};
F.ensureOverseer <- function()
{
    if (!this.isCrisis("greenskins") || this.D.Crises.Pivot || !this.courtAlive()) return;
    local key="C2."+this.D.Crises.Epoch;
    if (key in this.D.QuestTargets || key in this.D.History) return;
    local orc=this.overseerFaction();
    if (orc==null) return;
    local v=this.link("C2",this.getHub("court"));
    v.OtherFaction=orc.getID();
    v.Token=key;
    this.deployObjective(v);
};
F.linkTargets <- function( v, enabled=true )
{
    foreach (id in [v.Target,v.OtherID])
    {
        if (id==0) continue;
        local p=this.entity(id);
        if (p==null || !enabled && p.getFlags().get("FH_Focus")!=v.UID) continue;
        if (enabled) this.trackParty(p,v.UID,this.JobTypes[v.Key].Name);
        else this.clearFocus(id,v.UID);
        if (!p.isParty()) { if (enabled && p.isLocation()) p.setDiscovered(true);continue; }
        if (enabled)
        {
            if (!p.isVisibleInFogOfWar()) { p.getFlags().set("FH_AddedVisibility",true);p.setVisibleInFogOfWar(true); }
            if (p.getFlags().has("FH_QuestID") || p.getFlags().has("FH_Group")) { p.getFlags().set("FH_AddedImportance",true);p.setImportant(true); }
        }
        else
        {
            if (p.getFlags().has("FH_AddedVisibility")) { p.setVisibleInFogOfWar(false);p.getFlags().remove("FH_AddedVisibility"); }
            if (p.getFlags().has("FH_AddedImportance")) { p.setImportant(false);p.getFlags().remove("FH_AddedImportance"); }
        }
    }
    if (enabled)
    {
        foreach (key in [v.Key=="C3"?"":v.Child,v.Party,v.Cargo,v.Capture,v.Token])
            if (key!="") this.D.Locks[key] <- v.UID;
    }
    else this.unlockAction(v);
};
F.holderOf <- function( v )
{
    if (!(v.Capture in this.D.Captured)) return null;
    local r=this.D.Captured[v.Capture], p=this.entity(v.Target);
    if (!("Bandit" in r) || r.Outcome!="" || r.Bandit!=v.Target || r.Employer!=v.Home || r.Epoch!=v.HomeEpoch ||
        p==null || p.getFlags().get("FH_CapturedCargoID")!=v.Capture) return null;
    return p;
};
F.seizePowder <- function( sh, p )
{
    if (sh.State!="captured" || !(sh.CapturedCargoID in this.D.Captured) || p==null || ::MSU.isNull(p) || !p.isAlive()) return false;
    local h=this.getHub(sh.SourceHubUID), r=this.D.Captured[sh.CapturedCargoID], flags=p.getFlags();
    if (h==null || h.Kind!="south" || !this.validSide(sh,"Source") || flags.has("FH_CapturedCargoID") || "Bandit" in r) return false;
    local owner=::World.FactionManager.getFaction(p.getFaction());
    if (owner==null || owner.getType()!=::Const.FactionType.Bandits && !("OrientalBandits" in ::Const.FactionType && owner.getType()==::Const.FactionType.OrientalBandits)) return false;
    foreach (it in sh.Items)
    {
        if (it.PoolID!="AlchemyPowder" || it.Amount<80) continue;
        r.Powder <- it.Amount;
        r.Bandit <- p.getID();
        r.Employer <- h.UID;
        r.Epoch <- h.Epoch;
        flags.set("FH_CapturedCargoID",sh.CapturedCargoID);
        this.layer(p,"fh_captured","fh_party_captured");
        return true;
    }
    return false;
};
F.foalReceipt <- function( sh, it )
{
    local v=sh.Foal in this.D.Events?this.D.Events[sh.Foal]:null;
    if (it.PoolID!="SkyAeriePool" || v!=null && this.sameFacility(v)) return false;
    sh.Gate=true;
    it.Accepted=0;
    it.Returned <- it.Amount;
    it.Receipt="returned";
    return true;
};
