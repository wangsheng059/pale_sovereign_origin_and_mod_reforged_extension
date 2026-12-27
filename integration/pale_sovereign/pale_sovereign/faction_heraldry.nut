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
F.markCapital <- function( h, s )
{
    if (s==null || h.Destroyed) return;
    local flags=s.getFlags(), role=flags.get("ConquestRole");
    this.layer(s,"fh_crest","fh_mark_capital_"+h.Kind);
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
