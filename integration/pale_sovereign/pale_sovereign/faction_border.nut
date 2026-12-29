local S=::PaleSovereign, F=S.FH;
F.Border <- {
    grandmaster = { Label="大团长巡边军", Name="瓦勒里安", Cost=95, Template="PaleCrusaderCrusade", Troop="PaleCrusaderBossGrandmaster" },
    witch_master = { Label="首席猎巫人巡边队", Name="马尔科姆", Cost=90, Template="PaleCrusaderInquisition", Troop="PaleCrusaderBossChiefWitchHunter" }
};
F.borderState <- function( role )
{
    if (!(role in this.D.Patrols)) this.D.Patrols[role] <- { State="hq", UID="", Next=this.D.Day+10, EscapeNotice=[], Lost=false };
    return this.D.Patrols[role];
};
F.borderMark <- function( role )
{
    local r=this.borderState(role), prefix="CrusaderBoss."+role+".";
    ::World.Flags.set(prefix+"State",r.State);
    ::World.Flags.set(prefix+"Next",r.Next);
    ::World.Flags.set(prefix+"EscapeNotice",r.EscapeNotice.len());
};
F.troopRole <- function( h, t )
{
    foreach (key,code in this.Troop[h.Kind])
        if (code in ::Const.World.Spawn.Troops && ::Const.World.Spawn.Troops[code].Script==t.Script) return key;
    return h.Kind=="holy"?"aux":this.supplyRole[h.Kind];
};
F.prepareBorder <- function( h, role )
{
    if (h==null || h.Destroyed || h.Frozen || h.Siege || !this.on("CrusaderLink") || S.crusaderStage()!=1 || !(role in this.Border)) return null;
    local r=this.borderState(role), spec=this.Border[role], origin=this.site(h), fac=S.getCrusaderFaction();
    if (r.State!="hq" || r.Lost || this.D.Day<r.Next || fac==null || origin==null || role in h.Away || fac.getUnits().len()>=S.crusaderPartyCaps().MaxUnits) return null;
    local dest=this.localDestination(h);
    if (dest==null || !this.canDispatch(h,"border",dest)) return null;
    local period=this.period(this.D.Day), budget=::Math.min(400,180+this.D.Day*2), cost=budget-spec.Cost;
    local boss=null;
    foreach (u in h.Roster) if (u.Role==role && u.Alive) { boss=clone u; break; }
    if (boss==null) return null;
    boss.UID=this.next("patrol_boss");
    boss.UnitUID=boss.UID;
    if (role=="grandmaster") boss.Mount=S.Flight.isEnabled()?"sanctum_gryphon":"unicorn";
    local group=this.newParty(h,origin,dest,"border",spec.Label,[boss]);
    if (group==null) return null;
    local party=this.entity(group.ID), old=this.SpawnCtx, error=null;
    group.PatrolRole=role;
    boss.PatrolID <- group.UID;
    group.Mission="border";
    group.Limit <- period[9];
    group.Chase <- null;
    group.Intel <- null;
    group.Ends=this.D.Day+8;
    this.SpawnCtx={ SpawnTxID=group.UID,RosterID=group.UID,SourceHubUID=h.UID,PoolAuth=false,Fixed=true };
    try
    {
        local members=[], ts=party.getTroops();
        ts.clear();
        ::Const.World.Common.assignTroops(party,::Const.World.Spawn[spec.Template],cost,0);
        S.enforceCrusaderPatrolAuxRatio(party,cost);
        local T=::Const.World.Spawn.Troops;
        foreach (t in party.getTroops())
        {
            if (members.len()>=period[1][1]-1) break;
            local key=this.troopRole(h,t);
            if (this.isBoss(key)) continue;
            local unit=this.unit(h,key,"","Variant" in t && t.Variant!=0);
            unit.BaseScript <- t.Script;
            unit.BasePower <- t.Strength;
            if ("ID" in t && typeof t.ID=="integer") unit.WorldID <- t.ID;
            members.push(unit);
        }
        ::Const.World.Common.addTroop(party,{Type=T[spec.Troop]},false,0);
        members.push(boss);
        local price=this.listCost(members,h);
        if (members.len()<period[1][0] || price==null || !this.roleCap(h,1,0,100,price) || !this.reserve(h,group.UID,price)) error="budget";
        else
        {
            group.Members=members;
            group.OriginSize=members.len();
            this.writeTroops(group,party);
            if (party.getTroops().len()!=members.len()) error="members";
            else
            {
                party.getFlags().set("PaleBossPatrol",role);
                this.markCompany(group,party);
                party.getFlags().remove("PaleInquisitionSquad");
                party.setMovementSpeed(96.0);
                group.Power=this.formationPower(members);
                group.StartPower=group.Power;
                this.commit(h,group.UID,null,group.UID);
                r.State="patrol";
                r.UID=group.UID;
                h.Away[role] <- group.UID;
                this.refreshLocation(h);
                this.borderMark(role);
            }
        }
    }
    catch (e) { error=e; }
    this.SpawnCtx=old;
    if (error!=null)
    {
        this.cancel(h,group.UID);
        this.endParty(group);
        if (error!="budget" && error!="members") throw error;
        return null;
    }
    return group;
};
F.endPatrol <- function( group, lost, notify, victor="敌军" )
{
    if (group==null || !(group.PatrolRole in this.Border)) return false;
    local role=group.PatrolRole, r=this.borderState(role), h=this.getHub("holy");
    if (r.State!="patrol" || r.UID!=group.UID || h==null) return false;
    local key=role+"."+group.UID+"."+group.Battle;
    if (key in this.D.History) return false;
    this.D.History[key] <- { Day=this.D.Day, Lost=lost, Role=role };
    local p=this.entity(group.ID);
    if (p!=null) p.getFlags().remove("PaleBossPatrol");
    foreach (u in group.Members) if (u.Role==role) { u.Alive=false; u.InService=false; }
    group.PatrolRole="";
    if (p!=null && !p.isInCombat()) p.getSprite("body").setBrush("figure_noble_01");
    if (role in h.Away) delete h.Away[role];
    r.UID="";
    r.State="hq";
    if (lost) r.Next=this.D.Day+20;
    if (!r.Lost && !h.Destroyed && S.crusaderStage()!=2)
    {
        foreach (u in h.Roster)
            if (u.Role==role)
            {
                u.Alive=true;
                u.InService=true;
                u.HP=1000;
                u.Head=1000;
                u.Body=1000;
                local lostMount=false;
                foreach (member in group.Members)
                    if (member.Role==role && member.Mount!="" && member.Durability==0) lostMount=true;
                if (lostMount) { u.LastHit=this.D.Day; u.Durability=0; u.ArmorHP=0; }
                else if (u.Durability>0) { u.Durability=1000; u.ArmorHP=1000; }
            }
        if (notify && lost)
            r.EscapeNotice.push({ ID=key, Role=role, Name=this.Border[role].Name, Victor=victor, Day=this.D.Day });
        this.refreshLocation(h);
    }
    this.borderMark(role);
    return true;
};
F.recallBorder <- function( h )
{
    if (h==null || h.Kind!="holy") return;
    foreach (role,id in clone h.Away)
    {
        if (!(id in this.D.Parties)) continue;
        local g=this.D.Parties[id], p=this.entity(g.ID);
        if (p!=null && p.isInCombat()) ::World.Combat.abortCombatWithParty(p);
        this.endPatrol(g,false,false);
        foreach (u in g.Members) if (u.Alive && !u.Boss) this.refundMount(u);
        this.endParty(g);
    }
};
F.patrolDay <- function( h, day )
{
    if (!this.on("CrusaderLink") || !S.isCrusadersEnabled() || S.crusaderStage()!=1) return;
    foreach (role,_ in this.Border)
    {
        local state=this.borderState(role);
        if (state.Lost || state.State!="hq" || day<state.Next) continue;
        if (::Math.rand(1,100)<=35) this.prepareBorder(h,role);
        state.Next=day+10;
        this.borderMark(role);
    }
};
F.borderRetreat <- function( actor, killer=null, knockdown=false )
{
    local flags=actor.getFlags(), mark=flags.get("FH_PatrolBoss");
    if (!this.on("CrusaderLink") || mark==null || !(mark in this.D.Parties)) return false;
    local g=this.D.Parties[mark], role=g.PatrolRole;
    if (!(role in this.Border) || flags.get("FH_Role")!=role) return false;
    if (knockdown)
    {
        local skill=actor.getSkills().getSkillByID("perk.pale_crusader_undying_saint");
        if (skill!=null && skill.tryCheatDeath()) return true;
    }
    if (flags.get("FH_Escaped")==true) return false;
    flags.set("FH_Escaped",true);
    if (knockdown && killer!=null && !::MSU.isNull(killer) && killer.getFaction()==::Const.Faction.Player)
    {
        local xp=actor.getXPValue(), pct=::Const.XP.XPForKillerPct;
        local brothers=::Tactical.Entities.getInstancesOfFaction(::Const.Faction.Player);
        killer.addXP(::Math.floor(xp*pct));
        foreach (bro in brothers)
            if (!bro.getCurrentProperties().IsAllyXPBlocked && !(brothers.len()==1 && bro.getSkills().hasSkill("trait.oath_of_distinction")))
                bro.addXP(::Math.max(1,::Math.floor(xp*(1.0-pct)/brothers.len())));
    }
    if (!actor.isHiddenToPlayer())
        ::Tactical.EventLog.log(this.Border[role].Name+(knockdown?" 被亲卫从战场上救走了。":" 率先逃回了净世圣廷。"));
    g.Escaped <- true;
    this.snapActor(actor,true);
    if (knockdown) actor.retreat();
    return true;
};
F.resolveBorderBattle <- function( g, victory )
{
    if (g==null || !(g.PatrolRole in this.Border)) return;
    if (victory || "Escaped" in g && g.Escaped) this.endPatrol(g,true,victory,"player");
};
F.onGroupLost <- function( g, intercepted )
{
    if (g.PatrolRole in this.Border)
    {
        local player=this.Active!=null && (this.Active.Group==g.UID || g.Battle==this.Active.UID);
        this.endPatrol(g,intercepted,intercepted,player?"player":"Opponent" in g?g.Opponent:"一支来路不明的人马");
    }
    if ("loseFollowers" in this) this.loseFollowers(g,intercepted);
    if (g.Kind=="auction") this.auctionLotLost(g,false);
};
F.checkOffscreen <- function( g, p )
{
    if (p==null || ::MSU.isNull(p) || !(g.UID in this.D.Parties)) return;
    local left={}, boss=false;
    foreach (t in p.getTroops())
    {
        if (!("FH_UnitUID" in t)) continue;
        left[t.FH_UnitUID] <- true;
        if (t.FH_Profile.Role==g.PatrolRole) boss=true;
    }
    foreach (u in g.Members)
        if (u.Alive && !(u.UID in left))
        {
            u.Alive=false;
            if (!u.Boss) this.refundMount(u,true);
            else if (u.Role in this.FrontierLeaders) this.frontBossLost(this.getHub(u.SourceHubUID),u,g.UID);
        }
    if (g.PatrolRole in this.Border && !boss)
        this.endPatrol(g,true,left.len()==0,"Opponent" in g?g.Opponent:"一支来路不明的人马");
    g.Power=this.formationPower(g.Members);
};
F.offscreenParticipants <- function( combat )
{
    local watched={};
    foreach (faction,army in combat.Factions)
        foreach (p in army)
        {
            if (p==null || ::MSU.isNull(p)) continue;
            local id=p.getFlags().get("FH_Group");
            if (id==null || !(id in this.D.Parties)) continue;
            local g=this.D.Parties[id];
            if (g.Battle=="") g.Battle=this.next("offscreen");
            foreach (i,rivals in combat.Factions)
            {
                if (i==faction || ::World.FactionManager.isAllied(faction,i)) continue;
                foreach (rival in rivals)
                {
                    if (rival==null || ::MSU.isNull(rival) || rival.getTroops().len()==0) continue;
                    g.Opponent <- rival.getName();
                g.Captor <- rival.getID();
                    break;
                }
            }
            watched[id] <- g;
        }
    return watched;
};
F.retireCommand <- function()
{
    if (!this.on("CrusaderLink")) return;
    local h=this.getHub("holy");
    if (h==null) return;
    foreach (role,spec in this.Border)
    {
        local r=this.borderState(role);
        r.Lost=true;
        if (r.UID in this.D.Parties)
        {
            local g=this.D.Parties[r.UID];
            this.endPatrol(g,false,false);
            this.endParty(g);
        }
        foreach (u in h.Roster) if (u.Role==role) { u.Alive=false; u.InService=false; }
        this.borderMark(role);
    }
};
F.peekEscape <- function()
{
    if (!this.on("CrusaderLink")) return null;
    local result=null;
    foreach (role,r in this.D.Patrols)
        if (r.EscapeNotice.len()>0 && (result==null || result.Day>r.EscapeNotice[0].Day))
            result=r.EscapeNotice[0];
    return result;
};
F.popEscape <- function()
{
    local notice=this.peekEscape();
    if (notice==null || ::World.State.isPaused() || ::World.Assets.isCamping() || !::World.Events.canFireEvent(true,true)) return false;
    this.Escape <- notice;
    if (!::World.Events.fire("event.fr_crusader_boss_escape",false)) return false;
    this.borderState(notice.Role).EscapeNotice.remove(0);
    this.borderMark(notice.Role);
    return true;
};
F.Hooks.Day.push(function(h,d){ if (h.Kind=="holy" && !F.IsPreSim && !h.Frozen && !h.Destroyed && !h.Siege && h.Suspended<=d) F.patrolDay(h,d); });
F.Hooks.Init.push(function(h){ if (h.Kind=="holy") foreach (role,_ in F.Border) F.borderMark(role); });
F.Hooks.Rebind.push(function()
{
    if (!F.on("CrusaderLink")) return;
    foreach (role,r in F.D.Patrols)
    {
        if (r.State=="patrol" && r.UID in F.D.Parties)
        {
            local p=F.entity(F.D.Parties[r.UID].ID);
            if (p!=null) p.getFlags().set("PaleBossPatrol",role);
        }
        F.borderMark(role);
    }
});
S.Mod.hook("scripts/entity/world/combat_manager",function(q)
{
    q.tickCombat = @(__original) function( _combat )
    {
        if (!F.Enabled || F.D.Parties.len()==0) return __original(_combat);
        local watched=F.offscreenParticipants(_combat);
        local dead=_combat.Stats.Dead;
        local result=__original(_combat);
        if (dead!=_combat.Stats.Dead) foreach (uid,g in watched)
            if (uid in F.D.Parties) F.checkOffscreen(g,F.entity(g.ID));
        return result;
    };
});
S.Mod.hook("scripts/entity/tactical/actor",function(q)
{
    q.retreat = @(__original) function()
    {
        if (F.Enabled && this.getFlags().has("FH_PatrolBoss")) F.borderRetreat(this);
        return __original();
    };
});
