local S=::PaleSovereign,F=S.FH;
F.ObjectiveDefs <- {
    banner=["家族战旗","守军及后续援军各进行一次决心 −15 的士气检定。","fh_staff"],
    roost=["鹰巢信标","后续飞行骑兵推迟两回合入场。","fh_beacon_north"],
    powder=["火药车","迫击炮停止新一轮射击。相邻所有单位承受 15–25 点爆炸伤害。","fh_powder"],
    brood=["育卵巢","阻止大萨满召唤蝠群，后续蝠骑推迟两回合入场。","fh_brood"],
    altar=["圣火主祭坛","圣域不再提供对亡灵的额外伤害。","fh_altar"]
};
F.brokenObjective <- function(key)
{
    local b=this.Active;
    return b!=null && "Objectives" in b && key in b.Objectives && b.Objectives[key].Broken;
};
F.objectiveAt <- function(tile)
{
    local b=this.Active;
    if (b!=null && !b.Completed && tile!=null && "Objectives" in b)
        foreach(o in b.Objectives) if (!o.Broken && o.Tile.ID==tile.ID && !tile.IsEmpty && !tile.IsOccupiedByActor) return o;
    return null;
};
F.addObjective <- function(b,key,tile,h,existing=false)
{
    if (tile==null || key in b.Objectives || !existing && !this.openTile(tile)) return false;
    local row=this.ObjectiveDefs[key], brush=row[2];
    if (key=="banner")
    {
        local num=::World.FactionManager.getFaction(h.Original).getBanner(), id="faction_banner_"+(num<10?"0":"")+num;
        if (::doesBrushExist(id)) brush=id;
    }
    if (key=="roost" && h.Kind=="south") brush="fh_beacon_south";
    if (!existing)
    {
        if (!::doesBrushExist(brush)) return false;
        local obj=tile.spawnObject("entity/tactical/objects/tactical_fh_objective");
        if (obj==null || ::MSU.isNull(obj)) return false;
        obj.configure(row[0],row[1],brush);
    }
    local art=key=="roost"?(h.Kind=="south"?"beacon_south":"beacon_north"):key;
    b.Objectives[key] <- {Key=key,Tile=tile,Broken=false,Brush=brush,Art=art,HP=key=="totem"?110:1,Armor=key=="totem"?60:0};
    return true;
};
F.installObjectives <- function(b)
{
    if (b==null || "Objectives" in b || b.Completed || b.Kind!="assault" && b.Kind!="location") return;
    local h=this.getHub(b.Hub);
    if (h==null || h.Destroyed || h.Frozen) return;
    local guards=[];
    foreach (ptr in b.Actors)
    {
        local a=ptr.get();
        if (a!=null && !::MSU.isNull(a) && a.isAlive() && a.isPlacedOnMap() && !a.isAlliedWithPlayer()) guards.push(a.getTile());
    }
    if (!guards.len()) return;
    b.Objectives <- {};
    local keys=this.isFrontier(h.Kind)?this.frontierObjectives(h):({north=["banner"],south=["powder"],court=["brood"],holy=["altar"]})[h.Kind];
    if ((h.Kind=="north" || h.Kind=="south") && S.Flight.isEnabled() && this.operating(h,0)) keys.push("roost");
    local names=[];
    foreach(key in keys)
    {
        if (key=="altar" && "AltarTile" in b && !b.AltarTile.IsEmpty && !b.AltarTile.IsOccupiedByActor)
            this.addObjective(b,key,b.AltarTile,h,true);
        foreach (tile in guards)
        {
            if (key in b.Objectives) break;
            for (local i=0;i<6;++i)
            {
                if (!tile.hasNextTile(i)) continue;
                local t=tile.getNextTile(i), exits=0, safe=true;
                if (!this.openTile(t) || t.Properties.Effect!=null || ("Corpse" in t.Properties && t.Properties.Corpse!=null)) continue;
                foreach(o in b.Objectives) if (o.Tile.getDistanceTo(t)<4) safe=false;
                if (!safe) continue;
                for (local j=0;j<6;++j) if (t.hasNextTile(j))
                {
                    local p=t.getNextTile(j);
                    if (this.openTile(p) && ::Math.abs(p.Level-t.Level)<=1) ++exits;
                }
                if (exits>=4 && this.addObjective(b,key,t,h)) break;
            }
        }
        if (key in b.Objectives) names.push(this.ObjectiveDefs[key][0]);
    }
    if (!names.len()) return;
    foreach(a in ::Tactical.Entities.getInstancesOfFaction(::Const.Faction.Player))
        if (a.isAlive() && !a.getSkills().hasSkill("actives.fh_sabotage"))
            a.getSkills().add(::new("scripts/skills/actives/fh_sabotage"));
    foreach (name in names) ::Tactical.EventLog.log("可破坏目标　"+name+"。靠近后使用「破坏工事」。");
};
F.shakeGuard <- function(a)
{
    if (a!=null && !::MSU.isNull(a) && a.isAlive() && !a.isAlliedWithPlayer() &&
        a.getMoraleState()!=::Const.MoraleState.Ignore && !a.getFlags().has("FH_BannerShock"))
    {
        a.getFlags().set("FH_BannerShock",true);
        a.checkMorale(-1,-15);
    }
};
// A detail has no actor, collision or corpse. Its lifetime is the current map.
F.objectiveDebris <- function(o)
{
    local tile=o.Tile;
    tile.spawnDetail("fh_ruin_"+o.Art,0,false);
    if (o.Key=="mushroom") { this.frontFX(tile,"mushroom_burst"); return; }
    if (o.Key=="totem") return;
    if (!S.Flight.isFXEnabled() || !tile.IsVisibleForPlayer) return;
    local color=::createColor("ffffff");
    local flash=function(brush,y,scale,delay,life)
    {
        ::Tactical.spawnSpriteEffect(brush,color,tile,0,y,0.35,scale,delay,55,life);
    };
    if (o.Key=="banner")
    {
        flash(o.Brush,-28,0.78,0,165);
        return;
    }
    if (o.Key=="brood") { flash("fh_fx_silk",2,1.03,0,295); return; }
    if (o.Key=="powder") flash("fh_fx_blast",0,1.0,0,185);
    flash("fh_fx_wisps",6,o.Key=="altar"?0.68:0.92,o.Key=="powder"?125:0,390);
};
F.breakObjective <- function(actor,tile,skill)
{
    local o=this.objectiveAt(tile), b=this.Active;
    if (o==null || actor.getFaction()!=::Const.Faction.Player || !this.canSabotage(actor,actor.getTile(),tile)) return false;
    if ((o.Key=="totem" || o.Key=="mushroom") && !this.damageMechanism(o,actor)) return true;
    o.Broken=true;
    tile.removeObject();
    this.objectiveDebris(o);
    ::Tactical.EventLog.log(actor.getName()+"破坏了"+this.ObjectiveDefs[o.Key][0]+"。");
    if (o.Key=="banner") foreach (ptr in b.Actors) this.shakeGuard(ptr.get());
    if (o.Key=="roost" || o.Key=="brood")
    {
        b.DelayUntil <- ::Math.max(::Time.getRound(),b.Next)+2;
        local front=[], back=[];
        foreach (t in b.PendingWaves)
            if (this.delayAir(t)) back.push(t); else front.push(t);
        front.extend(back);
        b.PendingWaves=front;
    }
    if (o.Key=="powder")
    {
        local targets=[];
        for (local i=0;i<6;++i)
            if (tile.hasNextTile(i) && tile.getNextTile(i).IsOccupiedByActor) targets.push(tile.getNextTile(i).getEntity());
        foreach(a in targets)
        {
            if (::MSU.isNull(a) || !a.isAlive() || !a.isPlacedOnMap()) continue;
            local hit=clone ::Const.Tactical.HitInfo;
            hit.DamageRegular=::Math.rand(15,25); hit.DamageArmor=hit.DamageRegular; hit.DamageDirect=0.25;
            hit.BodyPart=::Const.BodyPart.Body; hit.BodyDamageMult=1.0; hit.Tile=a.getTile();
            a.onDamageReceived(null,skill,hit);
        }
    }
    return true;
};
F.delayAir <- function(t)
{
    if (!("FH_Profile" in t)) return false;
    local d=t.FH_Profile;
    return d.Mount!="" && S.Flight.isFlyingMount(d.Mount) && (this.brokenObjective("roost") || this.brokenObjective("brood"));
};
S.Mod.hook("scripts/skills/actives/fire_mortar_skill",function(q)
{
    q.isUsable = @(__original) function()
    {
        if (F.brokenObjective("powder") && !this.isWaitingOnImpact() && !this.getContainer().getActor().isAlliedWithPlayer()) return false;
        return __original();
    };
});
