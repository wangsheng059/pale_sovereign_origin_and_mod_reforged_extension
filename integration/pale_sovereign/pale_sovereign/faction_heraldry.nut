local S=::PaleSovereign,F=S.FH;
F.layer <- function( entity, slot, brush, atX=0, atY=0 )
{
    if (entity==null || ::MSU.isNull(entity)) return;
    if (brush=="" || !::doesBrushExist(brush))
    {
        if (entity.hasSprite(slot)) entity.getSprite(slot).Visible=false;
        return;
    }
    local s=entity.hasSprite(slot)?entity.getSprite(slot):entity.addSprite(slot);
    s.setBrush(brush);
    s.Visible=true;
    if (atX!=0 || atY!=0) entity.setSpriteOffset(slot,::createVec(atX,atY));
};
// Scale only custom map locations and managed facilities. The body is the pickable world sprite.
F.BuildingScale <- 1.5;
F.BuildingReach <- ::Math.ceil(F.BuildingScale).tointeger();
F.largeBuilding <- function(s)
{
    if (s==null || ::MSU.isNull(s)) return false;
    local f=s.getFlags();
    if (f.has("FH_ManagedFacility") || f.has("FH_Post")) return true;
    local h=this.of(s);
    return h!=null && this.isLocation(h);
};
F.buildingReach <- function(s)
{
    return this.largeBuilding(s) ? this.BuildingReach : 1;
};
F.atBuilding <- function(s)
{
    return s!=null && !::MSU.isNull(s) && this.travelDist(s)<=this.buildingReach(s);
};
F.scaleBuilding <- function(s)
{
    // Absolute values prevent compounding after a rebuild, load or ownership change.
    foreach (key in ["body","fh_frame","fh_crest","fh_war_banner"])
        if (s.hasSprite(key)) s.getSprite(key).Scale=this.BuildingScale;
};
// The engine normally picks a location from the original tile, independent of sprite scale.
// Retain the native entity priority and sample its actual footprint in inverse-scaled space.
F.pickBuilding <- function(native, pos, radius)
{
    local hits=native.call(::World,pos,radius);
    if (radius!=1 || hits==null || hits.len()!=0) return hits;
    local best=null, score=0.0;
    foreach (s in ::World.getAllEntitiesAtPos(pos,120.0*this.BuildingScale))
    {
        if (s==null || ::MSU.isNull(s) || !s.isAlive() || s.isParty() || !this.largeBuilding(s)) continue;
        // A discovered camp can remain drawn in fog even when its troops are hidden.
        if (!s.isDiscovered() || s.isHiddenToPlayer() && !s.isVisibleInFogOfWar()) continue;
        local center=s.getPos(), x=pos.X-center.X, y=pos.Y-center.Y;
        local dist=x*x+4.0*y*y;
        if (best!=null && dist>=score) continue;
        local probe=::createVec(center.X+x/this.BuildingScale,center.Y+y/this.BuildingScale);
        foreach (item in native.call(::World,probe,radius))
            if (item!=null && item.getID()==s.getID()) {best=s;score=dist;break;}
    }
    if (best!=null) hits.push(best);
    return hits;
};
F.withBuildingPick <- function(fn,args)
{
    if (!this.Enabled || this.Loading || this.Creating || this.IsPreSim || this.PickingBuilding)
        return fn.acall(args);
    local native=::World.getAllEntitiesAndOneLocationAtPos, result=null;
    this.PickingBuilding=true;
    ::World.getAllEntitiesAndOneLocationAtPos=function(pos,radius){return F.pickBuilding(native,pos,radius);};
    try {result=fn.acall(args);}
    catch(e)
    {
        ::World.getAllEntitiesAndOneLocationAtPos=native;
        this.PickingBuilding=false;
        throw e;
    }
    ::World.getAllEntitiesAndOneLocationAtPos=native;
    this.PickingBuilding=false;
    return result;
};
F.PickingBuilding <- false;
S.Mod.hook("scripts/states/world_state",function(q)
{
    q.onMouseInput = @(__original) function(mouse)
    {
        if (mouse.getID()!=1 && mouse.getID()!=2 && mouse.getID()!=6) return __original(mouse);
        return F.withBuildingPick(__original,[this,mouse]);
    };
    q.updateCursorAndTooltip = @(__original) function()
    {
        return F.withBuildingPick(__original,[this]);
    };
});
F.markCapital <- function( h, s )
{
    if (s==null || h.Destroyed) return;
    local flags=s.getFlags(), role=flags.get("ConquestRole");
    this.layer(s,"fh_crest","fh_mark_capital_"+h.Kind);
    if (this.isLocation(h)) this.scaleBuilding(s);
    if (["border_keep","gilded_necropolis","goblin_necropolis"].find(role)!=null && S.conquestSpec(s).Capital)
    {
        if (!flags.has("FH_SiteBrush") && s.getSprite("body").getBrush()!=null)
            flags.set("FH_SiteBrush",s.getSprite("body").getBrush().Name);
        if (::doesBrushExist("fh_city_"+role)) s.getSprite("body").setBrush("fh_city_"+role);
    }
    else if (flags.has("FH_SiteBrush"))
    {
        local old=flags.get("FH_SiteBrush");
        if (::doesBrushExist(old)) s.getSprite("body").setBrush(old);
        flags.remove("FH_SiteBrush");
    }
};
F.markCompany <- function( g, p )
{
    if (p==null) return;
    local h=this.getHub(g.Source);
    if (h==null) return;
    local kind=g.Kind;
    if (g.PatrolRole!="") kind=g.PatrolRole;
    else if (kind=="supply") kind=g.Target==this.getHolyID()?"levy":h.Kind=="south"?"gold":"arms";
    else if (kind=="auction") kind="captured";
    else if (kind=="expedition" || kind=="counter" || kind=="reconquest" || kind=="tide" || kind=="purge")
        kind=h.Kind=="court"?"tide":h.Kind=="holy"?"levy":h.Kind;
    if (::doesBrushExist("fh_party_"+kind))
        p.getSprite("body").setBrush("fh_party_"+kind);
    this.layer(p,"fh_return",g.State=="returning"?"fh_state_return":"");
    if (g.Contributors.len()>1)
    {
        local second=this.getHub(g.Contributors[1]);
        local fac=second!=null?::World.FactionManager.getFaction(second.Owner):null;
        if (fac!=null)
        {
            local banner=fac.getBannerSmall();
            if (banner!=null && banner!="") this.layer(p,"fh_coalition",banner,21,4);
        }
    }
    p.getFlags().set("FH_Emblem",kind);
    if (["wing_raid","wolves","tide","hunt"].find(g.Kind)!=null) p.getFlags().set("FH_Scene","hunt");
};
F.getHolyID <- function()
{
    local h=this.getHub("holy");
    return h==null?0:h.ID;
};
F.Hooks.Rebind.push(function()
{
    foreach (g in F.D.Parties) F.markCompany(g,F.entity(g.ID));
});
F.Hooks.Ownership.push(function(h,tx){ F.markCapital(h,F.site(h)); });
F.Hooks.Day.push(function(h,d){ if (h.Frozen) F.markCapital(h,F.site(h)); });
F.effect <- function( kind, tile, user=null )
{
    if (!S.Flight.isFXEnabled() || tile==null || !tile.IsVisibleForPlayer || !::Tactical.isActive()) return;
    local color=::createColor("ffffff"), ab="fh_fx_"+kind;
    if (!::doesBrushExist(ab+"1")) return;
    if (kind=="net" && user!=null && !::MSU.isNull(user) && user.isPlacedOnMap() && !user.isHiddenToPlayer() && user.getTile().ID!=tile.ID)
        ::Tactical.spawnProjectileEffect(ab+"1",user.getTile(),tile,0.85,0.95,true,false);
    else ::Tactical.spawnSpriteEffect(ab+"1",color,tile,0,0,0.55,1.0,15,45,85);
    ::Tactical.spawnSpriteEffect(ab+"2",color,tile,0,0,0.24,1.16,110,130,210);
    ::Tactical.spawnSpriteEffect(ab+"3",color,tile,0,0,0.05,1.38,275,80,220);
};
