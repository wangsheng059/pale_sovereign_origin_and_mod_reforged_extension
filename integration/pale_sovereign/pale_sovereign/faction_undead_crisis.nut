local S=::PaleSovereign,F=S.FH,E=::Elemental;
F.hasImperium <- function(threshold)
{
    local c=this.campaign("undead");
    return S.isActive() && c!=null && c.Pressure>=threshold;
};
F.imperium <- function(key,amount,source)
{
    local c=this.campaign("undead");
    if (c==null || !S.isActive() || key in c.Scores) return false;
    local prior=c.Pressure;
    c.Pressure=::Math.min(100,::Math.max(0,prior+amount));
    c.Scores[key] <- {Day=this.D.Day,Value=c.Pressure-prior,Source=source};
    this.notice(source+"。冥界威压 "+prior+" → "+c.Pressure+"。",key);
    return true;
};
F.siphoning <- function()
{
    local c=this.campaign("undead");
    if (c==null || !S.isActive()) return false;
    foreach (o in c.Obelisks) if (o.State=="siphoning" && this.liveObelisk(c,o)) return true;
    return false;
};
F.liveObelisk <- function(c,o)
{
    if (c==null || o==null || c.Epoch!=o.Epoch) return false;
    local h=this.getHub(o.Source), s=this.entity(o.ID);
    return this.freshHome(h) && h.Epoch==o.HomeEpoch && h.Owner==o.Owner && s!=null && s.getFlags().get("FH_Obelisk")==o.UID;
};
F.addObelisk <- function(c,h,s,key,main)
{
    if (s==null || key in c.Obelisks || c.Obelisks.len()>=3) return;
    local item={UID=key,Source=h.UID,HomeEpoch=h.Epoch,Epoch=c.Epoch,Owner=h.Owner,ID=s.getID(),Main=main,
        State="open",Start=-1,Last=-1,End=-1,Player=false,Legion="",Purge="",Choice="",Crusade=this.on("CrusaderLink") && this.holyAlive()};
    c.Obelisks[key] <- item;
    s.getFlags().set("FH_Obelisk",key);
    s.getFlags().set("FH_ObeliskEpoch",c.Epoch);
    s.m.IsAttackable=false;
    if (main) this.findChild(h,key).Obelisk <- "open";
};
F.openObelisks <- function(c,h)
{
    if (!this.freshHome(h)) return;
    local a=this.child(h,0);
    if (a!=null && a.Active) this.addObelisk(c,h,this.entity(a.ID),a.UID,true);
    local center=this.site(h).getTile(), selected=[];
    for (local i=1;i<=2;++i)
    {
        local tile=this.frontierPlot("revival",selected,center,7,36);
        if (tile==null) break;
        local s=this.outpost(tile,"古代黑石尖碑 · "+(i==1?"日暮台":"残月台"),h.Owner,"fh_undead_0","obelisk");
        if (s==null) continue;
        selected.push(tile);
        this.addObelisk(c,h,s,"obelisk."+c.Epoch+"."+s.getID(),false);
    }
};
F.obelisk <- function(uid)
{
    local c=this.campaign("undead");
    if (c==null || !(uid in c.Obelisks)) return null;
    local a=c.Obelisks[uid];
    return this.liveObelisk(c,a)?a:null;
};
F.nextObelisk <- function()
{
    local c=this.campaign("undead"), best=null;
    if (c!=null) foreach (uid,o in c.Obelisks)
    {
        if (o.State!="open" || !this.liveObelisk(c,o) || this.locked(uid)) continue;
        if (best==null || o.Main || !best.Main && o.ID<best.ID) best=o;
    }
    return best;
};
F.obeliskVisual <- function(o,state)
{
    local h=this.getHub(o.Source), s=this.entity(o.ID), a=this.findChild(h,o.UID);
    o.State=state;
    if (a!=null) {a.Obelisk <- state;a.Job=null;}
    if (s==null) return;
    local id=state=="siphoning"?"fh_obelisk_active":state=="depleted"?"fh_obelisk_spent":state=="ruined"?"fh_obelisk_broken":"fh_undead_0";
    s.getSprite("body").setBrush(id);
    this.scaleBuilding(s);
    if (state=="siphoning") s.m.Description="黑石虹吸正在输送防腐尸骸。保护这座尖碑直至第 "+o.End+" 天。";
    if (state=="depleted" || state=="ruined") s.m.Description="灵脉已经枯竭。碑座下再也听不到低语。";
    if (!o.Main)
    {
        local z=this.frontierState(), key="s"+o.ID;
        if (key in z.Landmarks) z.Landmarks[key].Brush=id;
    }
};
F.obeliskTaken <- function(c,uid,who)
{
    if (c==null || !(uid in c.Obelisks)) return false;
    local o=c.Obelisks[uid];
    if (!this.liveObelisk(c,o) || o.State!="open") return false;
    o.Player=who=="player" || who=="sabotage";
    if (!o.Player) {this.obeliskVisual(o,"ruined");return true;}
    this.obeliskVisual(o,"decision");
    if (!S.isActive()) return this.chooseObelisk(uid,false);
    this.queueFrontStory("well",uid);
    return true;
};
F.chooseObelisk <- function(uid,siphon)
{
    local o=this.obelisk(uid), c=this.campaign("undead");
    if (o==null || !o.Player || o.State!="decision") return false;
    if (!siphon) return this.completeObelisk(c,o,false);
    if (!S.isActive() || S.get("Reserve")<20) return false;
    S.changeReserve(-20);
    o.Start=this.D.Day;o.End=o.Start+10;o.Last=o.Start;
    this.obeliskVisual(o,"siphoning");
    this.defendSiphon(c,o);
    this.notice("死灵虹吸已启动。守住尖碑十天，期间每个黎明可收取 6 份防腐尸骸。",uid);
    return true;
};
F.defendSiphon <- function(c,o)
{
    local source=this.getHub(o.Source), point=this.entity(o.ID);
    if (o.Legion in c.Tasks && c.Tasks[o.Legion].Result=="expired" && c.Tasks[o.Legion].Party==0) o.Legion="";
    if (o.Purge in c.Tasks && c.Tasks[o.Purge].Result=="expired" && c.Tasks[o.Purge].Party==0) o.Purge="";
    if (o.Legion=="")
    {
        local r=this.frontCommand(source,point,"ImperialLegion","黑石冥界镇压军","raid",o.UID);
        if (r!=null) o.Legion=r.UID;
    }
    if (o.Crusade && this.holyAlive() && o.Purge=="")
    {
        local r=this.frontCommand(this.getHub("holy"),point,"CrusaderPurge","终焉圣焰远征队","purge",o.UID);
        if (r!=null) o.Purge=r.UID;
    }
    if (o.Legion!="" && o.Purge!="" && o.Choice=="") this.queueFrontStory("obelisk",o.UID);
};
F.stopSiphonOrders <- function(c,o)
{
    foreach (key in [o.Legion,o.Purge]) if (key in c.Tasks) this.endFrontTask(c.Tasks[key],"withdrawn");
};
F.cancelSiphon <- function(c,o,ending)
{
    local a=this.findChild(this.getHub(o.Source),o.UID), s=this.entity(o.ID);
    this.stopSiphonOrders(c,o);
    if (o.State=="siphoning" || o.State=="decision")
    {
        this.obeliskVisual(o,"aborted");
        if (a!=null) {a.Active=false;a.Retry=this.D.Day+1;a.Obelisk="open";}
        this.notice("黑石灵脉被切断。已送达的物资保留，未完成的虹吸停止。",o.UID);
    }
    if (ending && s!=null)
    {
        s.getFlags().remove("FH_Obelisk");s.getFlags().remove("FH_ObeliskEpoch");
        if (!o.Main)
        {
            local z=this.frontierState();
            delete z.Landmarks["s"+o.ID];
            if (!s.isInCombat()) s.die();
            else z.Landmarks["retire"+o.ID] <- {ID=o.ID,Role="retire",Brush="",Name=s.getName()};
        }
        else if (a!=null && !("Retired" in a)) {a.Obelisk <- "open";this.paintFacility(this.getHub(o.Source),a,s);}
    }
};
F.completeObelisk <- function(c,o,siphon)
{
    if (!this.liveObelisk(c,o) || !o.Player || (siphon ? o.State!="siphoning" || o.Last<o.End : o.State!="decision")) return false;
    local key="obelisk."+c.Epoch+"."+o.UID, a=this.findChild(this.getHub(o.Source),o.UID);
    if (key in this.D.History) return false;
    this.D.History[key] <- {Day=this.D.Day,Siphon=siphon};
    this.stopSiphonOrders(c,o);
    if (a!=null) { if (a.Active) this.damageManagedFacility(a.UID,"depleted");a.Active=false;a.Retired <- true; }
    this.obeliskVisual(o,siphon?"depleted":"ruined");
    this.milestone(o.UID,"obelisk");
    this.imperium(key,25,siphon?"虹吸尖碑":"粉碎尖碑");
    this.fixedPrize(key+".jade","misc/pale_jade_item",1);
    this.fixedPrize(key+".shards","misc/ancient_obelisk_shard",siphon?3:2);
    if (!siphon && ::Math.rand(1,100)<=75) this.frontNamed(key+".arms","ancient");
    this.checkFrontJobs();
    return true;
};
F.imperialDay <- function(c,h,d)
{
    foreach (uid,o in c.Obelisks)
    {
        if (o.State!="siphoning" && o.State!="decision" && o.State!="open") continue;
        if (!this.liveObelisk(c,o)) {this.cancelSiphon(c,o,false);o.State="expired";continue;}
        if (o.State!="siphoning") continue;
        this.defendSiphon(c,o);
        while (o.Last<d && o.Last<o.End)
        {
            ++o.Last;
            S.changeReserve(6);
        }
        if (o.Last>=o.End) this.completeObelisk(c,o,true);
    }
    if (!this.freshHome(h)) {this.finishFallback("undead");return;}
    if (d<c.Next) return;
    local goal=c.Refuge?this.site(this.getHub("undead")):null;
    if (goal==null) goal=this.frontTarget(h,"north");
    if (goal==null) goal=this.frontTarget(h,"south");
    if (goal!=null && this.frontCommand(h,goal,"ImperialLegion","黑石冥界镇压军")!=null) c.Next=d+9;
    else c.Next=d+2;
};

F.managedObjective <- function(v)
{
    if (!("ManagedObelisk" in v) || !v.ManagedObelisk || !this.isCrisis("undead") || v.Epoch!=this.D.Crises.Epoch) return false;
    local o=this.obelisk(v.Token);
    return o!=null && o.ID==v.Target && o.State=="open" && this.sameEnemy(v);
};
F.raidObelisk <- function(uid)
{
    local o=this.obelisk(uid);
    if (o==null || o.State!="open") return false;
    if (o.Main) return this.damageManagedFacility(uid,"player");
    return this.obeliskTaken(this.campaign("undead"),uid,"player");
};
F.overseerFaction <- function() { return this.tribeFaction("orc_mirefang"); };
F.overseerSlots <- function(d,budget,fly)
{
    local young=d<=100?5:d<=150?1:0, warriors=d<=100?3:5, berserk=8-warriors-young;
    local air=fly && d>=50 && budget>=210, grown=air && d>=85 && budget>=300;
    return [young,warriors+(air?0:4),berserk,air?(grown?2:4):0,grown?2:0];
};
F.makeOverseer <- function(tile,v)
{
    local fac=this.overseerFaction(), home=this.getHub("orc_mirefang");
    if (fac==null || fac.getID()!=v.OtherFaction) return null;
    local d=this.D.Day, raw=12*(d<=30?16:d<=60?22:d<=100?28:36), managed=this.on("OrcHub");
    local flight=S.Flight.isEnabled() && S.Mounts.Enemies.isEnemyMountsEnabled() && (!managed || this.freshHome(home) && this.operating(home,0));
    local id=v.Token+".mount", slots=this.overseerSlots(d,raw,flight);
    local held=false;
    if (managed && slots[3]>0)
    {
        held=this.reserve(home,id,{WyvernBrood=16*slots[3]+24*slots[4]});
        if (!held && slots[4]>0)
        {
            slots=this.overseerSlots(d,210,true);
            held=this.reserve(home,id,{WyvernBrood=16*slots[3]});
        }
        if (!held) slots=this.overseerSlots(d,raw,false);
    }
    local rows=[], names=["OrcYoung","OrcWarrior","OrcBerserker","OrcSkyRaider","OrcWyvernRider"];
    foreach (i,n in slots) if (n>0) rows.push([names[i],n]);
    local ground=slots[3]==0;
    local party=this.questParty(tile,fac,ground?"兽人地面督战队":"兽人飞龙督战队",rows,"figure_orc_04",v.Token);
    if (held) {if (party!=null) this.commit(home,id,null,v.Token);else this.cancel(home,id);}
    if (party!=null)
    {
        party.getFlags().set("FH_FixedRoster",true);
        party.getFlags().set("FH_OverseerGround",ground);
        if (managed) party.getFlags().set("FH_Tribe","orc_mirefang");
    }
    return party;
};
F.frontNamed <- function(id,kind="")
{
    local path=kind=="ancient"?"weapons/named/named_khopesh":kind=="holy"?S.randomNamed(S.CrusaderNamedWeapons):S.randomNamed(::Const.Items.NamedWeapons);
    if (path==null || path=="") return false;
    if (path.find("scripts/items/")==0) path=path.slice(14);
    return this.fixedPrize(id,path);
};
F.imperialSoldier <- function(a)
{
    if (!this.frontLive(a) || a.m.IsMiniboss) return false;
    local f=a.getFlags();
    return f.get("FH_Kind")=="undead" && !f.has("FH_Defector") && !f.has("FH_Boss") &&
        ["aux_light","legion_med","honor_guard","veteran_pole","praetorian","charred_elite"].find(f.get("FH_Role"))!=null;
};
F.primeImperial <- function(a)
{
    local c=this.campaign("undead"), flags=a.getFlags();
    if (c==null || flags.get("FH_Kind")!="undead" || flags.has("FH_Defector")) return;
    local b=this.Active, uid="", oath=false;
    if (b!=null && b.Hub=="undead" && (b.Kind=="location" || b.Kind=="assault")) uid="undead";
    else if (this.D.Encounter!=null)
    {
        b=this.D.Encounter;
        if (b.Link in this.D.Events)
        {
            local v=this.D.Events[b.Link];
            if (v.Token in c.Obelisks) uid=v.Token;
            else if (v.Child in c.Obelisks) uid=v.Child;
        }
    }
    if (uid=="") return;
    if (!("ImperialSecret" in b))
    {
        local key="secret."+uid, o=uid in c.Obelisks?c.Obelisks[uid]:null;
        b.ImperialSecret <- key in c.Scores && !c.Scores[key].Spent || o!=null && "Revealed" in o && o.Revealed;
        if (b.ImperialSecret)
        {
            if (key in c.Scores) c.Scores[key].Spent=true;
            if (o!=null) o.Revealed <- false;
        }
    }
    if (b.ImperialSecret && flags.get("FH_Role")=="priest" && ::Time.getRound()<=1)
    {
        flags.set("FH_MuteFirst",true);
        this.frontStatus(a,"imperial_silence",1);
    }
    if ((b.ImperialSecret || uid=="undead" && this.hasImperium(85)) && this.imperialSoldier(a) && !flags.has("FH_Shaken"))
    {flags.set("FH_Shaken",true);this.frontStatus(a,"shaken",2);}
};
foreach (name in ["horror_skill","miasma_skill"])
    S.Mod.hook("scripts/skills/actives/"+name,function(q)
    {
        q.isUsable = @(__original) function()
        {
            local a=this.getContainer().getActor();
            if (!::MSU.isNull(a) && a.getFlags().has("FH_MuteFirst") && ::Time.getRound()<=1) return false;
            return __original();
        };
    });
F.imperialBonus <- function(a,p)
{
    if (S.isActive() && S.get("FH.ImperialThrone")>0 && a.isAlliedWithPlayer() && S.isUndeadTarget(a)) p.Bravery+=10;
    if (a.getFlags().get("FH_Kind")!="undead" || a.getFlags().has("FH_Defector")) return;
    local command=0, priest=false;
    foreach (u in this.nearbyActors(a,4,true))
    {
        if (u==a || u.getFlags().has("FH_Defector") || u.getFlags().get("FH_Kind")!="undead") continue;
        local role=u.getFlags().get("FH_Role"), range=a.getTile().getDistanceTo(u.getTile());
        if (role=="centurion" && range<=2) command=::Math.max(1,command);
        if (role=="legatus") command=2;
        if (role=="priest" && range<=3) priest=true;
    }
    p.MeleeSkill+=command*2;
    if (priest) p.FatigueRecoveryRate+=3;
};
F.frontierPerks <- function(a,s)
{
    if (S.isActive() && S.hasEnchant("imperial") && (S.isUndead(a) || S.isSoulbound(a))) E.add(s,"古帝镇魂诏",0,5);
    if (!this.frontLive(a) || a.getFlags().get("FH_Kind")!="undead" || a.getFlags().has("FH_Defector")) return;
    foreach (u in this.nearbyActors(a,3,true))
        if (u!=a && u.getFlags().get("FH_Role")=="priest" && !u.getFlags().has("FH_Defector"))
        {E.add(s,"祭司护持",1,5);break;}
};
F.frontierNodeKill <- function(a,killer,q)
{
    local c=this.campaign("undead");
    if (c==null || !S.isActive() || this.Active==null || q.Source!=c.Source || a.getFlags().has("FH_Defector")) return;
    local role=q.Role, command=role=="legatus" || role=="vampire_lord";
    local id=a.getFlags().get("FH_UnitUID");
    if (command) this.imperium("node."+id,5,"斩杀古帝统帅");
    if (!this.hasImperium(60) || !command && role!="centurion" && role!="priest" && role!="skeleton_boss") return;
    if (!S.isChief(killer) && !a.getFlags().has("FH_SoulMark")) return;
    local b=this.Active;
    if (!("Turncoats" in b)) b.Turncoats <- [];
    if (b.Turncoats.len()>=2 || !a.isPlacedOnMap()) return;
    local tiles=a.getTile(), friendly=::Const.Faction.PlayerAnimals, picks=[];
    foreach (u in ::Tactical.Entities.getAllInstancesAsArray())
        if (this.imperialSoldier(u) && !u.isAlliedWithPlayer() && u.getTile().getDistanceTo(tiles)<=6) picks.push(u);
    picks.sort(@(x,y) x.getTile().getDistanceTo(tiles)==y.getTile().getDistanceTo(tiles)?x.getID()<=>y.getID():x.getTile().getDistanceTo(tiles)<=>y.getTile().getDistanceTo(tiles));
    foreach (u in picks)
    {
        if (b.Turncoats.len()>=2) break;
        local flags=u.getFlags(), key=flags.get("FH_UnitUID");
        foreach (flag in ["FH_Defector","FH_NoCapture","FH_NoSoul","PaleNoResurrection"]) flags.set(flag,true);
        u.m.XP=0;
        foreach (item in u.getItems().getAllItems()) item.m.IsDroppedAsLoot=false;
        b.Turncoats.push(key);
        u.setFaction(friendly);
        u.getSkills().update();
        if (key in b.Outcomes) b.Outcomes[key].Defector <- true;
        ::Tactical.EventLog.log("篡令夺军。"+u.getName()+"倒转了长矛。");
    }
};
