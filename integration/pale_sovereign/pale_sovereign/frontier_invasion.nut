// Extend the election only. Phase timing, score decay, saves and cleanup
// remain owned by the native faction manager.
local S=::PaleSovereign, F=S.FH, W=::Const.World, t=W.GreaterEvilType, bit=W.GreaterEvilTypeBit, p=W.GreaterEvilPhase;
if (t.Random!=0 || t.None==5 || t.CivilWar!=1 || t.Greenskins!=2 || t.Undead!=3 || t.HolyWar!=4)
    throw "Frontier: incompatible crisis enumeration";
t.BarbarianInvasion <- 5;
bit.BarbarianInvasion <- 16;
local rr=::Const.Strings.RumorsGreaterEvil;
while (rr.len()<=5) rr.push([]);
rr[5]=["在北边，结冰的河面一夜之间碎成了冰渣。雪线下全是象蹄印。","昨天有个孩子问我，老鹰怎么会骑着人。等他娘抬头，屋顶上已经落了三柄飞斧。",
    "各家领主把私仇搁在了一边。霜鬃的军旗已经过河，南来的火油一罐比一罐贵。"];
F.offerWinter <- function()
{
    foreach (k in ["CrisisLink","BarbarianHub","BarbarianCrisis"])
        if (!S.MSU.ModSettings.getSetting("FactionRework_"+k).getValue()) return false;
    return true;
};
S.Mod.hook("scripts/ui/screens/menu/modules/new_campaign_menu_module",function(q)
{
    // The main menu opens this panel directly in JS. Its shown notification reaches SQ.
    q.onModuleShown = @(__original) function()
    {
        local result=__original();
        this.m.JSHandle.asyncCall("fhSetWinterCrisis",F.offerWinter());
        return result;
    };
    q.parseSettingsFromJS = @(__original) function(_settings)
    {
        if ("lateGameCrisis" in _settings && _settings.lateGameCrisis==5 && !F.offerWinter()) _settings.lateGameCrisis=0;
        return __original(_settings);
    };
});
F.crisisCandidates <- function(used,last,houses,cities,winter)
{
    local options=[], all=[];
    foreach (row in [[1,bit.CivilWar,houses],[2,bit.Greenskins,true],[3,bit.Undead,true],
        [4,bit.HolyWar,houses && cities],[5,bit.BarbarianInvasion,winter]])
    {
        if (!row[2] || row[0]==last) continue;
        all.push(row[0]);
        if ((used & row[1])==0) options.push(row[0]);
    }
    return {Pool=options.len()>0?options:all,Reset=options.len()==0};
};
S.Mod.hook("scripts/factions/faction_manager",function(q)
{
    q.updateGreaterEvil = @(__original) function()
    {
        local g=this.getGreaterEvil(), phase=g.Phase, type=g.Type;
        if (!F.on("BarbarianCrisis"))
        {
            if (type==5 && phase==p.NotSet) g.Type=t.Random;
            return __original();
        }
        if (phase==p.NotSet && type==t.Random && g.NextPhaseTime>0.0 && g.NextPhaseTime<=::Time.getVirtualTimeF()
            && ::World.State.getPlayer().getStrength()>=160)
        {
            local pick=F.crisisCandidates(g.TypesUsed,g.LastType,this.isNoblesFeuding(),::Const.DLC.Desert && this.isCityStateExisting(),true);
            if (pick.Reset) g.TypesUsed=0;
            g.Type=pick.Pool[::Math.rand(0,pick.Pool.len()-1)];
        }
        local result=__original();
        if (phase==p.Live && type==5 && g.Phase==p.NotSet && g.LastType==5)
            g.TypesUsed=g.TypesUsed | bit.BarbarianInvasion;
        if (phase!=g.Phase && !F.Loading && !F.IsPreSim) F.crisisTick();
        return result;
    };
});
S.Mod.hook("scripts/states/world/asset_manager",function(q)
{
    q.getGameFinishData = @(__original) function(_gameWon)
    {
        local result=__original(_gameWon);
        if (result!=null && ::World.FactionManager.getGreaterEvil().LastType==5 && result.Image=="ui/screens/retirement_03.jpg")
            result.Text="多年以后，北境的商队仍在渡河前停下来，向冰面撒一把盐。老兵们说那是给死在霜鬃军旗下的人。你还记得冻河崩裂时的声音，也记得最后一面雪旗倒下时，城墙上再没人有力气欢呼。\n\n"+result.Text;
        return result;
    };
});
S.Mod.hook("scripts/entity/world/entity_manager",function(q)
{
    q.onWorldEntityDestroyed = @(__original) function(_entity,_isLocation)
    {
        local ge=::World.FactionManager.getGreaterEvil(), prior=ge.Strength;
        local valid=F.isCrisis("barbarian") && ge.Type==5 && ge.Phase==p.Live && ::Tactical.isVisible()
            && !::World.State.getPlayer().isAlliedWith(_entity) && ::World.State.getPlayer().getTile().getDistanceTo(_entity.getTile())<=2;
        local fac=valid?::World.FactionManager.getFaction(_entity.getFaction()):null;
        local id=valid?_entity.getFlags().get("FH_Group"):null;
        local result=__original(_entity,_isLocation);
        if (!valid || fac==null || fac.getType()!=::Const.FactionType.Barbarians) return result;
        local key="winter.kill."+F.D.Crises.Epoch+"."+_entity.getID(), z=F.frontierState();
        if (key in z.Records || _entity.getFlags().has("FH_UID") || _entity.getFlags().has("FH_Facility")) return result;
        local weight=_isLocation?::Const.Factions.GreaterEvilStrengthOnLocationDestroyed: ::Const.Factions.GreaterEvilStrengthOnPartyDestroyed;
        local paid=::Math.maxf(0.0,prior-ge.Strength);
        if (paid< -weight) ::World.FactionManager.addGreaterEvilStrength(weight+paid);
        z.Records[key] <- {Before=prior,Native=prior-ge.Strength};
        if (id!=null && id in F.D.Parties) F.D.Parties[id].WinterKill <- z.Records[key];
        return result;
    };
});

foreach (path in ["send_barbarian_ambushers_action","send_barbarian_roamers_action"])
    S.Mod.hook("scripts/factions/actions/"+path,function(q)
    {
        q.onUpdate = @(__original) function(_faction)
        {
            if (!F.isCrisis("barbarian") || F.IsPreSim) return __original(_faction);
            this.m.Score=0;
            local z=F.frontierState();
            if ("Winter" in z && z.Winter.Halt || _faction.getUnits().len()>=7 || F.activeCamps(_faction)<2) return;
            foreach (camp in _faction.getSettlements())
                if (F.campValid(camp) && camp.getResources()>0 && camp.getLastSpawnTime()+300<::Time.getVirtualTimeF())
                { this.m.Score=18;break; }
        };
    });
F.frontierGuards <- function(b,h,a,enemy)
{
    local i=a.Index, k=h.Kind, squads={
        barbarian=[["chosen",3],["marauder",4],["skald",1],[i==0?"battle_mammoth":i==1?"eagle_beast":"ironbreaker",i==0?1:2]],
        orc_bloodfang=[["warrior",4],["berserker",3],[i==1?"rock_guard":"warlord",1]],
        orc_mirefang=[["warrior",3],["berserker",3],["shaman",1],[i==0?"dragon_whelp":i==1?"bog_guard":"warrior",1]],
        orc_skullsplitter=[["bone_flayer",5],["scar_snatcher",2],[i==0?"ironscar_ravager":"crimson_chanter",1]],
        undead=[["honor_guard",4],["legion_med",4],["veteran_pole",2],[i==0?"priest":"centurion",1]]
    };
    local rows=squads[k];
    foreach (j,row in rows)
        if (!(row[0] in this.Troop[k]) || !this.frontierReady(h,this.unit(h,row[0]))) rows[j]=[this.supplyRole[k],row[1]];
    if (this.addSide(b,h,enemy,rows)) return true;
    return this.addSide(b,h,enemy,[[this.supplyRole[k],4]]);
};
F.clearFrontPost <- function(h)
{
    if (h==null || !("Transient" in h) || h.Destroyed) return;
    local s=this.site(h);
    h.Frozen=true;h.Destroyed=true;
    this.dropCampaignPlan(h);
    foreach (g in clone this.D.Parties) if (g.Source==h.UID) this.partyLost(g,false);
    if (s!=null && !s.isInCombat()) s.die();
    else if (s!=null) this.frontierState().Landmarks["retire"+h.ID] <- {ID=h.ID,Role="retire",Name=h.Name,Brush=""};
};
F.frontPost <- function(k,epoch)
{
    local id="refuge."+epoch, old=this.getHub(k);
    if (this.getHub(id)!=null) return this.getHub(id);
    local winter=k=="barbarian", fac=old!=null?::World.FactionManager.getFaction(old.Original):this.factionOf([winter?"Barbarians":"Undead"]);
    if (fac==null) return null;
    local t=this.frontierPlot(winter?"exile":"revival",[]);
    if (t==null) return null;
    local s=::World.spawnLocation("scripts/entity/world/locations/fh_frontier_hold_location",t.Coords);
    if (s==null) return null;
    s.setFaction(fac.getID());
    s.m.Name=winter?"流亡雪帐":"古帝复辟黑石垒";
    s.onSpawned();
    local h=this.addHub(k,id,s,fac.getID(),true);
    this.guardInit(h);
    this.notice(h.Name+"升起了新的军旗。旧君主未曾归来。",h.UID);
    return h;
};
F.finishFallback <- function(k)
{
    if (!this.isCrisis(k)) return;
    local z=this.frontierState();
    if (!("Campaign" in z) || !z.Campaign.Refuge || this.freshHome(this.getHub(z.Campaign.Source))) return;
    foreach (g in this.D.Parties)
        if (g.CrisisEpoch==this.D.Crises.Epoch && g.State!="closing" && g.Source==z.Campaign.Source) return;
    local fm=::World.FactionManager, ge=fm.getGreaterEvil();
    if (this.crisisName(ge.Type)==k && ge.Strength>0) fm.addGreaterEvilStrength(-ge.Strength);
};
F.frontCrisis <- function(c)
{
    local z=this.frontierState(), k=c.Live, winter=k=="barbarian";
    if (!winter && (k!="undead" || !this.on("UndeadHub"))) return;
    local h=this.getHub(k), lost=!this.freshHome(h);
    if (lost) h=this.frontPost(k,c.Epoch);
    z.Campaign <- {Epoch=c.Epoch,Kind=k,Source=h==null?k:h.UID,Refuge=lost,Start=this.D.Day,Next=this.D.Day+1,Tasks={},Occupied={},
        Scores={},Orders={},Notes={},Fronts={},Pressure=0,Obelisks={},Siege="",Fired={},Fallback=h==null,Ends=0};
    if (winter)
    {
        z.Winter <- {Halt=false,Khan=false,Camp=false,Sieges=0,Occupations=0,Merchant=false,LastVillage=0};
        z.War=true;z.BloodPact <- z.NorthRelation>=85;
        z.Winter.Before <- z.NorthRelation;
        this.syncNorth();
        local j=this.frontJob();
        if (j!=null && j.North && !z.BloodPact) this.closeFrontJob(j.UID,"expired");
        this.queueFrontStory("winter","winter."+c.Epoch);
        this.notice("冻河崩雷。霜鬃战旗已越过雪线，北方主堡悬赏截击极北先锋。","winter");
    }
    else
    {
        this.openObelisks(z.Campaign,h);
        if (S.isActive()) this.queueFrontStory("decree","decree."+c.Epoch);
    }
    if (h==null) this.finishFallback(k);
};
F.campaign <- function(k="")
{
    if (!this.Enabled || this.D==null || !("Front" in this.D) || !("Campaign" in this.D.Front)) return null;
    local c=this.D.Front.Campaign;
    return c.Epoch==this.D.Crises.Epoch && this.isCrisis(c.Kind) && (k=="" || c.Kind==k) ? c:null;
};
F.sackKhan <- function(h,cause)
{
    local c=this.campaign("barbarian");
    if (c==null || h.UID!=c.Source || c.Refuge) return;
    local w=this.D.Front.Winter;
    if (cause=="khan") { w.Khan=true;w.Halt=true; }
    if (cause=="camp") w.Camp=true;
    this.milestone(h.UID,"khan");
    if (w.Khan && w.Camp)
    {
        local ge=::World.FactionManager.getGreaterEvil();
        if (ge.Strength>0) ::World.FactionManager.addGreaterEvilStrength(-ge.Strength);
    }
};
F.occupyWinterVillage <- function(town)
{
    local c=this.campaign("barbarian");
    if (c==null || town==null || ::MSU.isNull(town) || town.getSize()>1 || town.isMilitary() || town.isSouthern() || town.isInCombat()) return false;
    local key="t"+town.getID();
    if (key in c.Occupied || town.getFlags().get("IsPlayerBase")==true) return false;
    c.Occupied[key] <- {ID=town.getID(),Faction=town.getFaction(),Day=this.D.Day};
    town.getFlags().set("FH_WinterOccupation",c.Epoch);
    town.addSituation(::new("scripts/entity/world/settlements/situations/fh_barbarian_occupied_situation"));
    ++this.D.Front.Winter.Occupations;
    this.notice(town.getName()+"已变成霜鬃前哨。南境火油军售抬高了当地补给价格。",key);
    return true;
};

F.retireFront <- function(epoch)
{
    local z=this.frontierState();
    if (!("Campaign" in z) || z.Campaign.Epoch!=epoch) return;
    local c=z.Campaign;
    foreach (r in c.Occupied)
    {
        local s=this.entity(r.ID);
        if (s==null || s.getFlags().get("FH_WinterOccupation")!=epoch) continue;
        s.removeSituationByID("situation.fh_barbarian_occupied");
        s.getFlags().remove("FH_WinterOccupation");
    }
    foreach (a in c.Obelisks) this.cancelSiphon(c,a,true);
    if (c.Refuge) this.clearFrontPost(this.getHub(c.Source));
    foreach (task in c.Tasks) this.endFrontTask(task,"expired");
    this.expireFrontJobs(epoch);
    if (c.Kind=="barbarian" && "Winter" in z) {z.War=false;z.BloodPact <- false;delete z.Winter;}
    delete z.Campaign;
    this.syncNorth();
};
F.frontTarget <- function(h,kind,small=false)
{
    if (!this.freshHome(h)) return null;
    if (!small) {local target=this.strategicTarget(h,999,kind);if (target!=null && this.freshHome(target) && !target.Siege) return this.site(target);}
    local origin=this.site(h).getTile(), best=null, low=99999.0;
    local candidates=[];
    if (small)
    {
        foreach (s in ::World.EntityManager.getSettlements())
            if (s.getSize()<=1 && !s.isSouthern() && !s.isMilitary() && !s.getFlags().has("FH_WinterOccupation")
                && !s.isInCombat() && !s.getFlags().has("IsPlayerBase")) candidates.push(s);
    }
    else foreach (u in this.hubs())
        if (this.freshHome(u) && u.Kind==kind && !u.Siege && !this.allied(h,u)) candidates.push(this.site(u));
    foreach (s in candidates)
    {
        local d=this.wildDistance(origin,s.getTile());
        if (d!=null && d<low) {best=s;low=d;}
    }
    return best;
};
F.frontCommand <- function(h,goal,role,title,op="expedition",at="")
{
    local c=this.campaign();
    if (c==null || goal==null || !this.freshHome(h)) return null;
    if (h.Kind=="holy" && (!this.holyAlive() || !this.on("CrusaderLink"))) return null;
    local plan=this.buildOperation(h,op,goal,null,true);
    if (plan==null) return null;
    local id=plan.UID, task={UID=id,Epoch=c.Epoch,Role=role,Source=h.UID,Target=goal.getID(),TargetFaction=goal.getFaction(),
        HomeEpoch=h.Epoch,At=at,Plan=plan.UID,Group="",Party=0,Day=this.D.Day,Limit=this.D.Day+38,Status="reserved",Result="",Hold=0,Name=title};
    c.Tasks[id] <- task;
    plan.FrontTask <- id;
    plan.SpecialOrder <- role;
    plan.Title <- title;
    if (plan.Day<=this.D.Day && this.launchPlan(plan)==null) {task.Status="cancelled";return null;}
    return task;
};
F.validFrontTask <- function(id)
{
    local c=this.campaign();
    if (c==null || !(id in c.Tasks)) return false;
    local r=c.Tasks[id], home=this.getHub(r.Source), target=this.entity(r.Target);
    if (!this.freshHome(home) || r.HomeEpoch!=home.Epoch || target==null || target.getFaction()!=r.TargetFaction || r.Limit<this.D.Day) return false;
    if (home.Kind=="holy" && !this.holyAlive()) return false;
    if (r.At!="" && r.At in c.Obelisks && c.Obelisks[r.At].State!="siphoning") return false;
    if (r.At!="" && r.At in c.Fronts && c.Fronts[r.At].Closed) return false;
    return r.Status=="reserved" || r.Status=="march" || r.Status=="arrived" || r.Status=="retreat";
};
F.bindFrontTask <- function(plan,g)
{
    local c=this.campaign();
    if (c==null || !(plan.FrontTask in c.Tasks)) return;
    local r=c.Tasks[plan.FrontTask], party=this.entity(g.ID);
    r.Group=g.UID;r.Party=g.ID;r.Status="march";g.FrontTask <- r.UID;
    g.Name=r.Name;
    if (party!=null)
    {
        party.setName(g.Name);
        party.getFlags().set("FH_CrisisTask",r.UID);
        party.getFlags().set("FH_CrisisEpoch",c.Epoch);
    }
    this.notice(r.Name+"已经出发。",g.UID);
};
F.frontGroup <- function(r)
{
    if (r==null || !this.validFrontTask(r.UID) || r.Group=="" || !(r.Group in this.D.Parties)) return null;
    local g=this.D.Parties[r.Group], p=this.entity(g.ID);
    return p!=null && g.ID==r.Party && p.getFlags().get("FH_Group")==r.Group && g.CrisisEpoch==r.Epoch?g:null;
};
F.endFrontTask <- function(task,outcome)
{
    if (task==null || task.Result!="") return;
    task.Result=outcome;task.Status="closed";
    if (task.Plan in this.D.Plans) this.cancelPlan(this.D.Plans[task.Plan]);
    if (task.Group in this.D.Parties && outcome!="player" && outcome!="lost") this.D.Parties[task.Group].Recall=true;
};
F.lostFrontTask <- function(h,g,intercepted)
{
    local c=this.campaign();
    if (c!=null && "FrontTask" in g && g.FrontTask in c.Tasks) this.endFrontTask(c.Tasks[g.FrontTask],"lost");
    if (h==null || !("Away" in h)) return;
    foreach (u in g.Members)
    {
        if (!(u.Role in this.FrontierLeaders) || !(u.Role in h.Away) || h.Away[u.Role]!=g.UID) continue;
        if (!intercepted && u.Alive && !h.Destroyed && h.Owner==g.Owner && h.Epoch==g.Epoch)
        { this.frontierReturned(h,g);break; }
        this.frontBossLost(h,u,g.UID);
    }
};
F.frontBossLost <- function(h,u,id)
{
    if (h==null || !(u.Role in this.FrontierLeaders)) return;
    local z=this.frontierState();
    if (u.Role in z.Bosses) return;
    z.Bosses[u.Role] <- {Home=h.UID,Battle=id,Day=this.D.Day,Player=false,Victory=false,State="lost"};
    if (u.Role in h.Away) delete h.Away[u.Role];
    foreach (r in h.Roster) if (r.UID==u.UID) {r.Alive=false;r.InService=false;r.HP=0;}
    if (u.Role=="barbarian_khan_boss") this.sackKhan(h,"khan");
    if (this.isTribe(h.Kind)) this.tribeCollapse(h);
};
F.frontBattleResult <- function(h,b,result)
{
    if (!result.Valid) return;
    local c=this.campaign(), won=result.Outcome=="victory";
    foreach (key,q in b.Outcomes) if (q.Dead && q.Boss && q.Role in this.FrontierLeaders && (!("PlayerKill" in q) || !q.PlayerKill))
    {
        local home=this.getHub(q.Source), who=this.findUnit(q.Source,key);
        if (home!=null && who!=null) this.frontBossLost(home,who,b.UID);
    }
    if (c==null || !won || b.Unresolved || b.PendingWaves.len()>0) return;
    foreach (g in clone this.D.Parties)
    {
        if (!("FrontTask" in g) || !(g.FrontTask in c.Tasks) || g.UID!=b.Group && g.Battle!=b.UID) continue;
        local task=c.Tasks[g.FrontTask], seen=false, alive=0, legate=false;
        if (task.Result!="" || task.Epoch!=c.Epoch) continue;
        foreach (u in g.Members)
        {
            if (u.UID in b.Outcomes) seen=true;
            if (u.Role=="legatus") legate=true;
            if (u.Alive) ++alive;
        }
        if (!seen || alive>0 && !this.retreatThreshold(g)) continue;
        task.Player <- true;task.Battle <- b.UID;
        if (task.Role=="BarbarianVanguard")
        {
            local q="WinterKill" in g?g.WinterKill:null;
            this.milestone(task.UID,"vanguard",q==null?null:q.Before,q==null?0.0:q.Native);
        }
        if (task.At in c.Fronts) this.settleNorthernBattle(c,c.Fronts[task.At],task);
        if (task.Role=="ImperialLegion") this.imperium(task.UID+".army",15,"击破黑石冥界镇压军");
        if (task.Role=="CrusaderPurge") this.imperium(task.UID,10,"截击终焉圣焰远征队");
        task.Legate <- legate;
        this.endFrontTask(task,"player");
        this.checkFrontJobs();
    }
};

F.northernSiege <- function(c,h,keep)
{
    if (keep==null || c.Siege!="" || "BarbarianVanguardBroken" in c.Scores) return null;
    local id=this.next("defence"), f={UID=id,Keep=keep.getID(),Faction=keep.getFaction(),Epoch=c.Epoch,Closed=false,
        Waves=[],Rout="",Assists=[],Won=false,Day=this.D.Day,Next=this.D.Day,Until=this.D.Day+35};
    c.Fronts[id] <- f;c.Siege=id;
    this.advanceSiege(c,h,f);
    return f;
};
F.siegePlayerWon <- function(c,f)
{
    if (f==null || c==null) return false;
    local won=false;
    foreach (id in f.Waves)
    {
        if (!(id in c.Tasks)) continue;
        local res=c.Tasks[id].Result;
        if (res=="breach") return false;
        if (res=="player") won=true;
    }
    return won;
};
F.completeNorthernSiege <- function(c,f,uid)
{
    f.Won=true;f.Closed=true;c.Siege="";
    c.Scores.BarbarianVanguardBroken <- uid;
    this.milestone(f.UID,"siege");
    this.checkFrontJobs();
};
F.advanceSiege <- function(c,h,f)
{
    local day=this.D.Day, keep=this.entity(f.Keep);
    if (f.Closed) return;
    local keepSafe=keep!=null && keep.getFaction()==f.Faction;
    if (!keepSafe || day>f.Until)
    {
        if (keepSafe && !S.isActive() && this.siegePlayerWon(c,f))
        {
            this.completeNorthernSiege(c,f,f.Waves.top());
            return;
        }
        f.Closed=true;c.Siege="";
        foreach (id in f.Waves) this.endFrontTask(c.Tasks[id],"expired");
        return;
    }
    if (day<f.Next) return;
    foreach (id in f.Waves) if (this.validFrontTask(id)) return;
    if (f.Rout!="" || f.Waves.len()>=2)
    {
        if (keepSafe && !S.isActive() && f.Rout=="" && this.siegePlayerWon(c,f))
        {
            this.completeNorthernSiege(c,f,f.Waves.top());
            return;
        }
        f.Closed=true;c.Siege="";return;
    }
    local task=this.frontCommand(h,keep,"WinterSiege","极北围城军 · 第"+(f.Waves.len()+1)+"阵","raid",f.UID);
    f.Next=day+2;
    if (task==null)
    {
        if (keepSafe && !S.isActive() && f.Waves.len()>=1 && this.siegePlayerWon(c,f))
            this.completeNorthernSiege(c,f,f.Waves.top());
        return;
    }
    f.Waves.push(task.UID);
    if (f.Waves.len()!=1) return;
    local home=this.of(keep), holy=this.getHub("holy");
    if (home!=null && home.Kind=="north")
    {
        local relief=this.nearHub(home,true,999,"north");
        if (relief!=null)
        {
            local a=this.frontCommand(relief,keep,"WinterRelief","北境飞行骑兵援军","relief",f.UID);
            if (a!=null) f.Assists.push(a.UID);
        }
        if (this.holyAlive() && this.on("CrusaderLink") && !this.inRift(home.Owner) && this.freshHome(holy)
            && this.allied(holy,home))
        {
            local a=this.frontCommand(holy,keep,"WinterRelief","圣廷北境协防军","relief",f.UID);
            if (a!=null) f.Assists.push(a.UID);
        }
    }
};
F.settleNorthernBattle <- function(c,f,r)
{
    if (f.Closed || r.Role!="WinterSiege" && r.Role!="WinterRout") return;
    local keep=this.entity(f.Keep);
    if (keep==null || keep.getFaction()!=f.Faction) return;
    if (S.isActive())
    {
        if (r.Role!="WinterRout" || f.Rout!=r.UID) return;
    }
    else
    {
        if (r.Role!="WinterSiege" || f.Waves.len()<2 || f.Waves.top()!=r.UID) return;
        if (f.Waves[0] in c.Tasks && c.Tasks[f.Waves[0]].Result=="breach") return;
    }
    this.completeNorthernSiege(c,f,r.UID);
};
F.retreatWinter <- function(c,r,h,g,p)
{
    local f=c.Fronts[r.At], home=this.of(this.entity(f.Keep));
    if (home==null || home.Owner!=f.Faction) return this.goHome(g,p);
    local defenders=this.battleList(home);
    foreach (key in f.Assists)
    {
        local aid=c.Tasks[key], group=this.frontGroup(aid);
        if (group!=null && aid.Status=="arrived") foreach (u in group.Members) if (u.Alive) defenders.push(u);
    }
    local result=this.offscreen("siege."+r.UID,g.Members,defenders,this.environment(this.site(home).getTile()),this.wallFactor(home),0,true);
    if (!this.commitLoss(result,g.Members,defenders,p.isInCombat() || this.site(home).isInCombat())) return;
    g.Power=this.formationPower(g.Members);
    foreach (key in f.Assists)
    {
        local aide=this.frontGroup(c.Tasks[key]);
        if (aide==null) continue;
        aide.Power=this.formationPower(aide.Members);
        if (aide.Power<=0) this.partyLost(aide,true);
        else this.writeTroops(aide,this.entity(aide.ID));
    }
    if (g.Power<=0) { this.partyLost(g,true);return; }
    this.writeTroops(g,p);
    if (!result.AttackerWins && S.isActive() && f.Rout=="")
    {
        f.Rout=r.UID;r.Status="retreat";r.Role="WinterRout";
        r.Hold=this.D.Day+2;
        if (r.Limit<=r.Hold+4) r.Limit=r.Hold+8;
        g.State="holding";
        if (g.Ends<=r.Hold+4) g.Ends=r.Hold+10;
        g.Mission="WinterRout";g.Name="极北溃军";p.setName(g.Name);
        p.getController().clearOrders();
        p.setPath(null);
        p.setOrders("边境休整，准备撤退");
        this.notice("北境主堡击退了围城军。幸存的极北溃军将在边界停留 2 天休整后再撤回霜鬃大帐，可在军情页远程承接截灭军令。",r.UID);
        return;
    }
    else this.endFrontTask(r,result.AttackerWins?"breach":"dispersed");
    this.goHome(g,p);
};
F.specialMarch <- function(h,g,p,dest,near)
{
    if (!("FrontTask" in g)) return false;
    local c=this.campaign();
    if (c==null || !this.validFrontTask(g.FrontTask) || g.Recall) {this.goHome(g,p);return true;}
    local r=c.Tasks[g.FrontTask];
    if (r.Role=="WinterRout")
    {
        if (this.D.Day<r.Hold || p.isInCombat()) return true;
        this.goHome(g,p);
        return true;
    }
    if (!near) return false;
    if (r.Status=="march")
    {
        r.Status="arrived";
        local ambushHold=r.At in c.Obelisks && c.Obelisks[r.At].State=="siphoning" && c.Obelisks[r.At].Choice=="ambush";
        g.State="holding";r.Hold=this.D.Day+(r.Role=="WinterRelief"?11:ambushHold?5:2);
        if (ambushHold)
        {
            if (r.Limit<=r.Hold+2) r.Limit=r.Hold+4;
            if (g.Ends<=r.Hold+2) g.Ends=r.Hold+4;
        }
    }
    if (this.D.Day<r.Hold || p.isInCombat() || dest.isInCombat()) return true;
    if (r.Role=="WinterSiege") { this.retreatWinter(c,r,h,g,p);return true; }
    if (r.Role=="BarbarianVanguard" && this.of(dest)==null && this.occupyWinterVillage(dest)) this.splitOutpost(c,h,g,p,dest);
    if (r.At in c.Obelisks && c.Obelisks[r.At].State=="siphoning") this.cancelSiphon(c,c.Obelisks[r.At],false);
    this.endFrontTask(r,"arrived");
    local foe=this.of(dest);
    if (foe!=null && foe!=h && r.Role!="WinterRelief" && this.enemyHub(h,foe)) this.assaultTarget(h,g,p,foe);
    else this.goHome(g,p);
    return true;
};
F.checkCampaign <- function(c)
{
    local h=this.getHub(c.Source), d=this.D.Day;
    foreach (task in clone c.Tasks)
    {
        if (task.Result!="") continue;
        if (!this.validFrontTask(task.UID) || task.Status=="reserved" && !(task.Plan in this.D.Plans)
            || task.Status!="reserved" && this.frontGroup(task)==null) this.endFrontTask(task,"expired");
    }
    if (c.Kind=="undead") {this.imperialDay(c,h,d);return;}
    local w=this.D.Front.Winter;
    if (w.Halt || !this.freshHome(h)) {this.finishFallback(c.Kind);return;}
    if (d-c.Start>=4 && !w.Merchant)
    {
        w.Merchant=true;
        this.queueFrontStory("oil_merchant","oil."+c.Epoch);
        this.notice("南境火油军售。炼金商的车队已经抵达北方边境。","oil");
    }
    if (c.Siege!="") this.advanceSiege(c,h,c.Fronts[c.Siege]);
    if (d<c.Next) return;
    c.Next=d+2;
    local keep=this.frontTarget(h,"north");
    if (d>=c.Start+5 && c.Siege=="" && !("BarbarianVanguardBroken" in c.Scores)) this.northernSiege(c,h,keep);
    local target=this.frontTarget(h,"north",true);
    if (target==null) target=keep;
    if (c.Refuge && this.site(this.getHub("barbarian"))!=null) target=this.site(this.getHub("barbarian"));
    if (target!=null && this.frontCommand(h,target,"BarbarianVanguard","极北铁蹄远征军")!=null) c.Next=d+9;
};
F.Hooks.Hour.push(function()
{
    if (F.IsPreSim || F.Loading || F.Creating || !F.Enabled || !("Front" in F.D)) return;
    local z=F.D.Front;
    foreach (key,r in clone z.Landmarks) if (r.Role=="retire")
    {
        local site=F.entity(r.ID);
        if (site!=null && site.isInCombat()) continue;
        if (site!=null) site.die();
        delete z.Landmarks[key];
    }
    local c=F.campaign();
    if (c==null || "DayChecked" in c && c.DayChecked==F.D.Day) return;
    c.DayChecked <- F.D.Day;
    F.checkCampaign(c);
});
F.Hooks.Damage.push(function(h,a,cause)
{
    local c=F.campaign();
    if (c==null || h.UID!=c.Source || c.Refuge) return;
    if (c.Kind=="barbarian")
    {
        F.milestone(a.UID,"pen");
        if (!(a.UID in c.Scores)) c.Scores[a.UID] <- cause;
    }
    if (c.Kind=="undead" && a.Index==0 && cause!="depleted") F.obeliskTaken(c,a.UID,cause);
});
