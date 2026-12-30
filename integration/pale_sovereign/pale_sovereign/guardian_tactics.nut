// The mentor's main coffin can hold any undead. Only apply guard doctrine
// to an actual Barrow Guard or its promoted form, never to a ward recipient.
local S=::PaleSovereign, M=S.Mounts;
S.GuardAI <- {};
local G=S.GuardAI;

G.kind <- function(it)
{
    if (it==null || it.m.PaleID==0) return "";
    if (S.isLich(it)) return "foot";
    return S.petGet(it,"AuxBase")!=0 || it.m.PaleID==S.get("StarterID") ? "guard" : "";
};

G.stage <- function(a)
{
    if (!S.isChampionAI(a) || !::Autopilot.conf("bgpSmartFrontline")) return "";
    local kind=this.kind(S.mainPet());
    return kind=="foot" && M.isMounted(a) ? "rider" : kind;
};

// The item predicts deployment only. Weight, a lost horse and a broken
// saddle can still force a foot deployment, so never cache it on the actor.
G.arrival <- function(it)
{
    local kind=this.kind(it);
    if (kind!="foot" || !("Coffins" in M)) return kind;
    local d=M.Coffins.readData(it);
    if (!d.Rides || d.BrokenLock) return kind;
    local key=M.Coffins.getCoffinKey(it), states=M.Coffins.BattleStates;
    if (key in states && (states[key].Dismounted || states[key].Destroyed || states[key].Dur<=0)) return kind;
    local rec=M.Coffins.getActiveRecord(d);
    return rec!=null && !rec.Wreck && rec.Dur>0 && M.isKnown(rec) ? "rider" : kind;
};

G.screen <- function(c,t,crisis,value)
{
    if (!("GuardArrival" in c.Cache)) c.Cache.GuardArrival <- this.arrival(S.mainPet());
    local kind=c.Cache.GuardArrival;
    if (kind=="") return value;
    local support=0, screeners=0, exits=0, frontExits=0, urgent=0, ranged=0, closing=0, rush=0, minD=99;
    local nearest=null;
    foreach(e in c.Enemies)
    {
        if (!e.IsVisibleForPlayer || !e.IsOccupiedByActor) continue;
        local foe=e.getEntity();
        if (foe==null || ::MSU.isNull(foe) || !foe.isAlive() || foe.isDying() || foe.isHiddenToPlayer()
            || foe.isAlliedWith(c.Actor) || foe.getMoraleState()==::Const.MoraleState.Fleeing) continue;
        local d=t.getDistanceTo(e);
        if (d<minD) {minD=d;nearest=e;}
        if (d<=1 && ::Math.abs(e.Level-t.Level)<=1) ++closing;
        if (foe.isTurnDone() || foe.getCurrentProperties().IsStunned) continue;
        if (d<=2) ++urgent;
        if (d<=8 && foe.isArmedWithRangedWeapon()) ++ranged;
        if (d>=2 && d<=9 && ((M.isMounted(foe) || S.Flight.isAirborne(foe)) && M.AI.canRiderChargeTile(foe,t,false)
            || d<=3 && ::BGP.Autopilot.Frontline.readyFrontierRush(foe,t))) ++rush;
    }
    if (nearest==null) return value;
    foreach(n in ::std.Tile.iterAdjacent(t))
    {
        if (n.ID==c.Origin.ID || !n.IsVisibleForPlayer || ::Math.abs(n.Level-t.Level)>1) continue;
        if (n.IsEmpty)
        {
            if (c.Behavior.hasNegativeTileEffect(n,c.Actor)) continue;
            ++exits;
            if (n.getDistanceTo(nearest)<minD) ++frontExits;
        }
        else if (n.IsOccupiedByActor && n.getEntity().isAlliedWith(c.Actor))
        {
            ++support;
            if (n.getDistanceTo(nearest)<minD && n.getEntity().hasZoneOfControl()) ++screeners;
        }
    }
    local backed=::Math.min(2,support), blocks=t.ID in crisis.ChargeLanes;
    local rescue=crisis.MeleeDist<=1 || blocks && c.Actor.getHitpointsPct()<0.55;
    if (kind=="guard")
    {
        // Put the fragile spear behind a friendly shoulder. The last open
        // approach to a critically wounded mentor is worth an interception.
        local safe=2.0*backed+0.35*::Math.min(3,exits)+(minD>=3?1.8:0.0)
            -2.6*closing-1.35*urgent-3.0*::Math.min(2,rush)-(support==0?1.6:0.0)
            -0.45*::Math.min(2,ranged)-(t.IsBadTerrain?1.5:0.0);
        if (!rescue && (rush>0 || minD<=5))
        {
            local shift=minD-::BGP.Autopilot.nearest(c.Enemies,c.Origin);
            // Prefer cover in the actual direction of the incoming rider.
            local cover=::Math.min(2,screeners)*1.8-(rush>0?0.75*frontExits:0.0);
            value=4.8+0.25*(value-4.8)+safe+2.6*shift+cover+(blocks?1.5:0.0);
        }
        else value+=safe*(rescue?0.25:0.50);
    }
    else if (kind=="rider" && !rescue)
    {
        // Preserve a run-up instead of spawning pinned behind an ally.
        value+=0.90*::Math.min(2,frontExits)+(frontExits==0?-3.0:0.0)
            +(minD>=2 && minD<=4?1.50:0.0)-3.20*closing-0.55*urgent
            -0.70*rush+0.35*backed-(t.IsBadTerrain?1.30:0.0);
    }
    else if (kind=="foot")
        value+=0.85*backed+(closing==1?1.35:0.0)-1.40*::Math.max(0,closing-1)
            +0.55*::Math.min(2,frontExits)-(t.IsBadTerrain?0.8:0.0);
    // Even an exposed release can be the only legal rescue.
    return ::Math.maxf(0.5,value);
};

G.stepFactor <- function(kind,a,t,enemy,masterTile,spareHits)
{
    local zones=t.getZoneOfControlCountOtherThan(a.getAlliedFactions());
    local covered=false;
    foreach(n in ::std.Tile.iterAdjacent(t))
    {
        if (!n.IsOccupiedByActor || n.ID==a.getTile().ID || ::Math.abs(t.Level-n.Level)>1) continue;
        local ally=n.getEntity();
        if (ally.isAlliedWith(a) && ally.hasZoneOfControl()) {covered=true;break;}
    }
    local gap=masterTile==null ? 0 : masterTile.getDistanceTo(t);
    local breach=masterTile!=null && masterTile.getDistanceTo(enemy.getTile())<=1;
    local factor=1.0+0.19*::Math.min(2,spareHits);
    if (breach) factor*=1.60;
    if (kind=="guard")
    {
        if (!covered && zones>0 && !breach) factor*=a.getHitpointsPct()<0.65?0.38:0.65;
        if (gap>2 && !breach) factor*=0.66;
        if (enemy.getHitpointsPct()<=0.35 || enemy.isTurnDone()) factor*=1.22;
    }
    else
    {
        if (gap>3 && !breach) factor*=0.78;
        if (zones>1 && (!covered || a.getHitpointsPct()<0.5)) factor*=0.66;
        if (!enemy.isTurnDone() && !enemy.getCurrentProperties().IsStunned) factor*=1.13;
    }
    return factor;
};
