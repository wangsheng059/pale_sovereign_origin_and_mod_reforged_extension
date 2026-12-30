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
F.fieldMechanismCandidate <- function(b, h)
{
    if (b==null || h==null || b.Kind!="party" || ("ThreeWay" in b && b.ThreeWay)) return null;
    local key="", chance=0, tribe=h.Kind;
    if (b.Group!=null && "Parties" in this.D && b.Group in this.D.Parties)
    {
        local g=this.D.Parties[b.Group];
        if (this.missionClass(g.Kind)>=3)
        {
            if (tribe=="orc_mirefang" && this.operating(h,2)) { key="totem"; chance=45; }
            else if (tribe=="orc_skullsplitter" && this.operating(h,0)) { key="mushroom"; chance=45; }
            else if (g.Kind=="joint" && "Contributors" in g)
            {
                local pool=[];
                if (g.Contributors.find("orc_mirefang")!=null)
                {
                    local mf=this.getHub("orc_mirefang");
                    if (mf!=null && !mf.Destroyed && !mf.Frozen && this.operating(mf,2)) pool.push("totem");
                }
                if (g.Contributors.find("orc_skullsplitter")!=null)
                {
                    local ss=this.getHub("orc_skullsplitter");
                    if (ss!=null && !ss.Destroyed && !ss.Frozen && this.operating(ss,0))
                    {
                        foreach (ptr in b.Actors)
                        {
                            local u=ptr.get();
                            if (u!=null && !::MSU.isNull(u) && u.isAlive() && !u.isAlliedWithPlayer() && u.getSkills().hasSkill("racial.orc_scarhide"))
                            { pool.push("mushroom"); break; }
                        }
                    }
                }
                if (pool.len()>0) { key=pool[pool.len()==1?0 : ::Math.rand(0,pool.len()-1)]; chance=45; }
            }
        }
    }
    else if (tribe=="orc_mirefang" || tribe=="orc_skullsplitter")
    {
        if (!this.operating(h,tribe=="orc_mirefang"?2:0)) return null;
        if ("LocalID" in b && "Front" in this.D && b.LocalID in this.D.Front.Camps)
        {
            local rec=this.D.Front.Camps[b.LocalID], ent=this.entity(rec.ID);
            if (rec.Guard)
            {
                local tid="SiteType" in b ? b.SiteType : "";
                if (tid=="" && ent!=null && !::MSU.isNull(ent)) { try { tid=ent.getTypeID(); } catch (e) {} }
                if (this.tentCity(tid)) { key=tribe=="orc_mirefang"?"totem":"mushroom"; chance=65; }
            }
            else
            {
                local large=rec.Members.len()>=18 || b.Enlisted.len()>=18;
                if (!large && ent!=null && !::MSU.isNull(ent))
                {
                    try { large=ent.getFlags().get("IsCrisisArmy")==true || ent.getTroops().len()>=18; } catch (e) {}
                }
                if (large) { key=tribe=="orc_mirefang"?"totem":"mushroom"; chance=45; }
            }
        }
        else if ("SiteType" in b && this.tentCity(b.SiteType))
        {
            key=tribe=="orc_mirefang"?"totem":"mushroom";
            chance=65;
        }
    }
    return chance>0 && key!="" ? {Key=key, Chance=chance} : null;
};
F.installObjectives <- function(b)
{
    if (b==null || "Objectives" in b || b.Completed || b.Kind!="assault" && b.Kind!="location" && b.Kind!="party") return;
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
    local keys=[];
    if (b.Kind=="party")
    {
        local cand=this.fieldMechanismCandidate(b,h);
        if (cand==null) return;
        local roll=("ObjectiveRoll" in b) ? b.ObjectiveRoll : ::Math.rand(1,100);
        if (roll>cand.Chance) return;
        keys.push(cand.Key);
    }
    else
    {
        keys=this.isFrontier(h.Kind)?this.frontierObjectives(h):({north=["banner"],south=["powder"],court=["brood"],holy=["altar"]})[h.Kind];
        if ((h.Kind=="north" || h.Kind=="south") && S.Flight.isEnabled() && this.operating(h,0)) keys.push("roost");
    }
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
                if (!this.openTile(t) || t.Properties.Effect!=null || (t.Properties.has("Corpse") && t.Properties.get("Corpse")!=null)) continue;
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
