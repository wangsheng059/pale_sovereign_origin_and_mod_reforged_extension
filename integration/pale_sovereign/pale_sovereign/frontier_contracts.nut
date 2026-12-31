// Contracts carry an immutable UID. The actual targets remain in the campaign.
local S=::PaleSovereign,F=S.FH;
F.FrontSpecs <- {
    n1={Script="fr_north_break_trolls",Name="粉碎冰原巨魔",Goal="击溃冰霜巨魔或野生岩石巨魔部队",Pay=1600,Skulls=1,Days=14,Art="winter"},
    n2={Script="fr_north_capture_mammoth",Name="绳索与象牙",Goal="前往标记的兽群，须活体用网驯捕一头野生冻原猛犸（击杀或亡灵复活会导致任务失效）",Pay=2600,Skulls=2,Days=18,Art="winter"},
    n3={Script="fr_north_snow_hunt",Name="白雪下的鳞片",Goal="追猎林德蠕龙或雪原异兽",Pay=3450,Skulls=3,Days=18,Art="winter"},
    n4={Script="fr_north_raid_merchants",Name="贵族的辎重",Goal="劫掠一支北方贵族商队",Pay=1900,Skulls=2,Days=12,Art="oil_merchant"},
    n5={Script="fr_north_ambush_patrol",Name="无声的哨岗",Goal="伏击贵族巡边队",Pay=2700,Skulls=2,Days=14,Art="winter"},
    n6={Script="fr_north_feud",Name="雪线上的血斗",Goal="击溃发誓复仇的部落战士",Pay=2100,Skulls=2,Days=12,Art="winter"},
    n7={Script="fr_north_repulse_greenskins",Name="冻土上的绿皮",Goal="驱逐来袭的兽人或地精",Pay=2200,Skulls=2,Days=14,Art="winter"},
    n8={Script="fr_north_escort_herd",Name="穿越长夜",Goal="护送极北兽群前往霜鬃大帐，保持在五格内",Pay=2450,Skulls=2,Days=22,Art="winter"},
    n9={Script="fr_north_burn_aerie",Name="折断家鹰的翅膀",Goal="摧毁北方贵族仍在运转的鹰巢塔",Pay=4000,Skulls=3,Days=18,Art="winter"},
    n10={Script="fr_north_hunt_lord",Name="叛王的首级",Goal="讨伐率亲兵叛逃的蛮王",Pay=4450,Skulls=3,Days=17,Art="winter"},
    bc1={Script="fr_bc_break_vanguard",Name="截击极北猛犸先锋",Goal="击溃在途的极北铁蹄远征军",Pay=3800,Skulls=2,Days=21,Art="winter"},
    bc2={Script="fr_bc_burn_mammoth_pen",Name="奇袭冻原猛犸围栏",Goal="击败守军并焚毁标记的围栏",Pay=3800,Skulls=2,Days=21,Art="winter"},
    bc3={Script="fr_bc_defend_northern_keep",Name="死守北境主堡防线",Goal="击退围攻北境主堡的极北围城军并守住主堡",Pay=4800,Skulls=3,Days=26,Art="winter"},
    bc4={Script="fr_bc_slay_frostmane_khan",Name="斩首霜鬃大汗",Goal="击败霜鬃大汗 · 哈尔瓦尔本人",Pay=6500,Skulls=3,Days=28,Art="winter"},
    uc1={Script="fr_uc_siphon_obelisk",Name="夺取并虹吸黑石尖碑",Goal="夺取尖碑并粉碎，或完成十天虹吸",Pay=0,Skulls=2,Days=28,Art="obelisk"},
    uc2={Script="fr_uc_intercept_crusade",Name="伏击圣廷终焉清剿队",Goal="截击赶赴黑石尖碑或古堡的终焉圣焰远征队",Pay=0,Skulls=3,Days=18,Art="obelisk"},
    uc3={Script="fr_uc_usurp_legion_banner",Name="篡夺古帝前锋军旗",Goal="击溃古帝军团长所率的黑石冥界镇压军",Pay=0,Skulls=3,Days=18,Art="decree"},
    oil={Script="fr_bc_oil_escort",Name="焦毛与火油的价码",Goal="护送炼金商抵达北方主堡，保持在五格内",Pay=2100,Skulls=2,Days=24,Art="oil_merchant"},
    tr11={Script="fr_north_crisis_1_1",Name="王旗易主 · 截击前哨斥候",Goal="伏击越过雪线的贵族先遣斥候队，夺回边哨军情",Pay=1750,Skulls=1,Days=18,Art="winter"},
    tr12={Script="fr_north_crisis_1_2",Name="王旗易主 · 切断军粮补给",Goal="截断深入冻土的贵族辎重与增援部队，逼退南军战线",Pay=2500,Skulls=2,Days=18,Art="winter"},
    tr13={Script="fr_north_crisis_1_3",Name="王旗易主 · 斩落铁甲督旗",Goal="迎击带精锐骑士或冠军指挥的贵族主力精锐队，打断北伐锋芒",Pay=3250,Skulls=3,Days=18,Art="winter"},
    tr21={Script="fr_north_crisis_2_1",Name="野猪越岭 · 清剿山口斥候",Goal="伏击翻越雪岭的绿皮前哨斥候队，护住北地边哨",Pay=1750,Skulls=1,Days=18,Art="winter"},
    tr22={Script="fr_north_crisis_2_2",Name="野猪越岭 · 狙断绿皮劫掠潮",Goal="拦截直扑牧场与营寨的绿皮掠袭主力，守住雪原防线",Pay=2500,Skulls=2,Days=18,Art="winter"},
    tr23={Script="fr_north_crisis_2_3",Name="野猪越岭 · 阵斩兽潮督军",Goal="击溃由军阀或冠军统领的绿皮精锐指挥队，瓦解山口攻势",Pay=3250,Skulls=3,Days=18,Art="winter"},
    tr31={Script="fr_north_crisis_3_1",Name="墓园来客 · 清除冻土游尸",Goal="伏击渗入雪线边哨的亡灵前哨游荡队，查明死雾来向",Pay=1750,Skulls=1,Days=18,Art="winter"},
    tr32={Script="fr_north_crisis_3_2",Name="墓园来客 · 阻断古墓行军",Goal="截击沿冰谷北上的亡灵推进军团，阻止其污染冻土祖地",Pay=2500,Skulls=2,Days=18,Art="winter"},
    tr33={Script="fr_north_crisis_3_3",Name="墓园来客 · 粉碎冥军将旗",Goal="迎击由高阶死灵统帅或冠军率领的亡灵精锐主力，斩断冥界指挥链",Pay=3250,Skulls=3,Days=18,Art="winter"},
    tr41={Script="fr_north_crisis_4_1",Name="沙海来信 · 伏击镀金斥候",Goal="伏击远探北境边哨的南方城邦先遣斥候，截下城邦密报",Pay=1750,Skulls=1,Days=18,Art="winter"},
    tr42={Script="fr_north_crisis_4_2",Name="沙海来信 · 截击远征商军",Goal="截击北上的南方城邦护军与火器纵队，阻其越过雪线",Pay=2500,Skulls=2,Days=18,Art="winter"},
    tr43={Script="fr_north_crisis_4_3",Name="沙海来信 · 击破金月督帅旗",Goal="迎击由城邦军官或冠军统领的南方精锐指挥队，迫使远征军撤返",Pay=3250,Skulls=3,Days=18,Art="winter"},
    tr51={Script="fr_north_crisis_5_1",Name="冻河崩雷 · 伏击北境哨骑",Goal="伏击刺探霜鬃动向的北方家族边哨斥候队，封锁雪线军情",Pay=1750,Skulls=1,Days=18,Art="winter"},
    tr52={Script="fr_north_crisis_5_2",Name="冻河崩雷 · 击退北伐解围军",Goal="截击集结反扑的北方家族联军部队，解除霜鬃大帐侧翼威胁",Pay=2500,Skulls=2,Days=18,Art="winter"},
    tr53={Script="fr_north_crisis_5_3",Name="冻河崩雷 · 斩旗北境精锐督队",Goal="击溃由精锐骑士或冠军压阵的北方主力指挥队，奠定冻河胜局",Pay=3250,Skulls=3,Days=18,Art="winter"}
};

F.frontJob <- function()
{
    if (!this.Enabled || this.D==null || !("Front" in this.D)) return null;
    local z=this.D.Front;
    return "Job" in z && z.Job in z.Contracts && z.Contracts[z.Job].State=="active"?z.Contracts[z.Job]:null;
};
F.frontText <- function(j)
{
    local s=this.entity(j.Target);
    return j.Goal+"。"+(s!=null?"目标为"+s.getName()+"，相距 "+this.travelDist(s)+" 格。":"")+
        (j.Pay>0?"报酬 "+j.Pay+" 克朗。":"")+j.Bonus+"第 "+j.End+" 天前完成。";
};
F.northernKeys <- function()
{
    local keys=["n1","n2","n3","n4","n5","n6","n7","n8","n9","n10"];
    if (this.on("CrisisLink") && "Live" in this.D.Crises)
    {
        local crisis=this.D.Crises, phase=["none","noble","greenskins","undead","holy","barbarian"].find(crisis.Live);
        if (phase!=null && phase>0)
        {
            local z=this.frontierState(), uid="drama."+crisis.Epoch, step=uid in z.Records?z.Records[uid]+1:1;
            if (step<=3) keys.insert(0,"tr"+phase+step);
        }
    }
    return keys;
};
F.isEliteTarget <- function(p)
{
    if (p==null || ::MSU.isNull(p)) return false;
    foreach (t in p.getTroops())
    {
        if ("Variant" in t && t.Variant>0) return true;
        if ("FH_Profile" in t && (t.FH_Profile.Champion || t.FH_Profile.Boss)) return true;
        if ("Script" in t && t.Script!=null)
        {
            local sc=t.Script;
            foreach (tag in ["knight","marshal","officer","warlord","legatus","centurion","vampire_lord","necromancer","goblin_overseer","draugr_hero","assassin","gryphon_knight"])
                if (sc.find(tag)!=null) return true;
        }
    }
    return false;
};
F.crisisSpawnSpec <- function(key)
{
    local group=key.slice(2,3).tointeger(), step=key.slice(-1).tointeger();
    if (step==1)
    {
        if (group==2) return {Name="绿皮山口斥候队",Brush="figure_orc_01",Rows=[["GoblinAmbusher",3],["OrcYoung",3]],Types=["Orcs","Goblins"]};
        if (group==3) return {Name="冻土亡灵游荡队",Brush=this.worldFigures.undead,Rows=[["SkeletonMedium",4],["ZombieYeoman",3]],Types=["Undead"]};
        if (group==4) return {Name="沙海城邦先遣斥候",Brush="figure_southern_01",Rows=[["Conscript",4],["NomadArcher",2]],Types=["OrientalCityState","Bandits"]};
        return {Name="北境家族边哨斥候",Brush="figure_noble_01",Rows=[["Footman",4],["Arbalester",2]],Types=["NobleHouse","Bandits"]};
    }
    if (group==2) return {Name="兽潮精锐督军队",Brush="figure_orc_01",Rows=[["OrcWarlord",1],["OrcWarrior",4],["OrcBerserker",3]],Types=["Orcs"],Champ="OrcWarrior"};
    if (group==3) return {Name="古帝冥军指挥队",Brush=::doesBrushExist("figure_rf_skeleton_centurion")?"figure_rf_skeleton_centurion":this.worldFigures.undead,Rows=[["RF_SkeletonCenturion",1],["SkeletonHeavy",5],["SkeletonPriest",1]],Types=["Undead"],Champ="RF_SkeletonCenturion"};
    if (group==4) return {Name="镀金城邦督帅精锐",Brush="figure_southern_01",Rows=[["Officer",1],["ConscriptPolearm",4],["Gunner",2]],Types=["OrientalCityState","Bandits"],Champ="Officer"};
    return {Name="北方家族精锐督队",Brush="figure_noble_01",Rows=[["Knight",1],["Footman",5],["Arbalester",2]],Types=["NobleHouse","Bandits"],Champ="Knight"};
};
F.promoteCrisisChampion <- function(p,templateKey)
{
    if (p==null || ::MSU.isNull(p) || !(templateKey in ::Const.World.Spawn.Troops)) return;
    local def=::Const.World.Spawn.Troops[templateKey];
    if (!("NameList" in def) || def.NameList==null || def.NameList.len()==0) return;
    foreach (t in p.getTroops())
    {
        if ("FH_QuestKey" in t && t.FH_QuestKey==templateKey)
        {
            t.Variant <- 1;
            if (!("Name" in t) || t.Name=="") t.Name <- def.NameList[::Math.rand(0,def.NameList.len()-1)];
            p.updateStrength();
            return;
        }
    }
};
F.northHunt <- function(key)
{
    local list=[], types=::Const.FactionType, chain=key.find("tr")==0, step=chain?key.slice(-1).tointeger():0;
    foreach (f in ::World.FactionManager.getFactions())
    {
        if (f==null || ::MSU.isNull(f)) continue;
        local tp=f.getType(), noble=tp==types.NobleHouse, hostile=tp==types.Orcs || tp==types.Goblins;
        if ((key=="n4" || key=="n5") && !noble || key=="n7" && !hostile) continue;
        if (key=="n1" || key=="n2" || key=="n3") if (tp!=types.Beasts) continue;
        if (chain)
        {
            local group=key.slice(2,3).tointeger(), matches=group==1?noble:group==2?hostile:group==3?tp==types.Undead:group==4?tp==types.OrientalCityState:noble;
            if (!matches || f.isAlliedWithPlayer() && !noble) continue;
        }
        foreach (p in f.getUnits())
        {
            if (::MSU.isNull(p) || !p.isAlive() || p.isInCombat() || p.getTroops().len()==0 || p.getFlags().has("FH_QuestID")
                || p.getFlags().has("FH_Focus") || p.getFlags().has("FH_CrisisTask")) continue;
            local flags=p.getFlags(), caravan=flags.get("IsCaravan")==true || flags.has("FH_Cargo") || flags.get("IsCaravanGuarded")==true;
            if (key=="n4" && !caravan || key=="n5" && (caravan || !flags.has("IsPatrol") && !flags.has("FH_Group"))) continue;
            local found=false;
            foreach (t in p.getTroops()) if ("Script" in t && t.Script!=null)
            {
                if (key=="n1" && (t.Script.find("unhold_frost")!=null || t.Script.find("wild_rock_unhold")!=null)) found=true;
                if (key=="n2" && t.Script.find("wild_tundra_mammoth")!=null) found=true;
                if (key=="n3" && (t.Script.find("lindwurm")!=null || t.Script.find("wild_eagle")!=null || t.Script.find("wild_gryphon")!=null)) found=true;
            }
            if (!found && (key=="n1" || key=="n2" || key=="n3")) continue;
            if (step==3 && !this.isEliteTarget(p)) continue;
            local rank=0;
            if (step==1) rank=p.getTroops().len()<=12 ? 0 : 1;
            else if (step==2) rank=(caravan || p.getTroops().len()>=8) ? 0 : 1;
            list.push({Party=p,Rank=rank,Dist=this.travelDist(p)});
        }
    }
    list.sort(@(a,b) a.Rank!=b.Rank ? a.Rank<=>b.Rank : a.Dist<=>b.Dist);
    return list.len()?list[0].Party:null;
};
F.remoteFrontOrder <- function(k)
{
    return S.isActive() && (k=="bc1" || k=="bc3" || k=="uc2");
};
F.paleOrderOffice <- function()
{
    if (!S.isActive()) return null;
    local here=S.castleHere();
    if (here!=null) return here;
    local best=null, low=99999;
    foreach (town in S.castles())
    {
        if (town==null || ::MSU.isNull(town) || !town.isAlive()) continue;
        local d=this.travelDist(town);
        if (d<low) {best=town;low=d;}
    }
    return best!=null ? best : ::World.State.getPlayer();
};
F.canFrontJob <- function(k,site)
{
    if (!(k in this.FrontSpecs) || site==null || ::MSU.isNull(site) || !site.isAlive() || site.isInCombat() ||
        this.frontJob()!=null || this.jobActive()!=null || ::World.Contracts.getActiveContract()!=null || this.D.Encounter!=null) return false;
    local z=this.frontierState(), spec=this.FrontSpecs[k], story=k.find("tr")==0;
    if (k in z.Cooldowns && z.Cooldowns[k]>this.D.Day) return false;
    if (k.slice(0,1)=="n" || story)
    {
        if (!this.northService(site,spec.Skulls>=3?70:15)) return false;
        if (story && this.northernKeys().find(k)==null) return false;
        if (k=="n8" && (!this.freshHome(this.getHub("barbarian")) || site.getID()==this.getHub("barbarian").ID)) return false;
        if (k=="n9" && !this.on("NobleCitadels")) return false;
        return true;
    }
    if (k=="oil")
    {
        local c=this.campaign("barbarian");
        return c!=null && !(k in c.Orders);
    }
    local c=this.campaign(k.find("uc")==0?"undead":"barbarian");
    if (c==null || k in c.Orders) return false;
    if (S.isActive())
    {
        if (this.remoteFrontOrder(k)) return site==::World.State.getPlayer() || S.isCastle(site);
        return S.isCastle(site) && this.travelDist(site)<=1;
    }
    local h=this.of(site);
    return k.find("bc")==0 && this.freshHome(h) && h.Kind=="north" && this.tolerates(h);
};
F.chooseFrontTarget <- function(k,site)
{
    local c=this.campaign(), h=this.getHub("barbarian");
    if (k=="n9" || k=="bc2")
    {
        if (k=="n9")
        {
            h=null;
            foreach (n in this.hubs()) if (n.Kind=="north" && this.freshHome(n) && this.child(n,0)!=null)
                if (h==null || this.travelDist(this.site(n))<this.travelDist(this.site(h))) h=n;
        }
        if (!this.freshHome(h)) return null;
        local a=this.child(h,0);
        if (a==null || !a.Active || this.locked(a.UID)) return null;
        return {Target=this.entity(a.ID),Ref=a.UID,Home=h.UID,Damage=a.Damage};
    }
    if (k=="n6" || k=="n10") return {Target=site,Spawn=true};
    if (k=="n8" || k=="oil")
    {
        local destination=k=="n8"?this.site(h):site;
        return destination==null?null:{Target=destination,Escort=true};
    }
    if (k.slice(0,1)=="n" || k.find("tr")==0)
    {
        local found=this.northHunt(k);
        if (found!=null) return {Target=found};
        if (k.find("tr")==0 && (k.slice(-1)=="1" || k.slice(-1)=="3")) return {Target=site,Spawn=true,CrisisSpawn=true};
        return {Target=null};
    }
    if (c==null) return null;
    if (k=="bc4")
    {
        local g=::World.FactionManager.getGreaterEvil(), r=this.D.Crises;
        if (c.Refuge || !this.freshHome(h) || "barbarian_khan_boss" in this.D.Front.Bosses
            || g.Strength>0.55*::Const.Factions.GreaterEvilStartStrength && (r.Nests<3 || r.Vanguards<2)) return null;
        local target=this.site(h);
        if ("barbarian_khan_boss" in h.Away) target=this.liveGroup(h.Away.barbarian_khan_boss);
        return {Target=target,Ref="barbarian_khan_boss"};
    }
    if (k=="bc3")
    {
        if (c.Siege=="") return null;
        local front=c.Fronts[c.Siege];
        if (front.Closed || S.isActive() && front.Rout=="" || !S.isActive() && front.Rout!="") return null;
        local keep=this.entity(front.Keep);
        if (!S.isActive() && (keep==null || keep.getFaction()!=front.Faction)) return null;
        if (!front.Waves.len()) return null;
        if (!S.isActive() && front.Waves.len()>=2 && front.Waves[0] in c.Tasks && c.Tasks[front.Waves[0]].Result=="breach") return null;
        local task=c.Tasks[S.isActive()?front.Rout:front.Waves.top()];
        if (!this.validFrontTask(task.UID) || this.frontGroup(task)==null) return null;
        return {Target=this.entity(task.Party),Ref=front.UID,Siege=front.UID};
    }
    if (k=="uc1")
    {
        local o=this.nextObelisk();
        return o==null?null:{Target=this.entity(o.ID),Ref=o.UID};
    }
    if (k=="uc3" && !this.hasImperium(30) || k=="uc2" && !this.holyAlive()) return null;
    local role=k=="bc1"?"BarbarianVanguard":k=="uc2"?"CrusaderPurge":"ImperialLegion";
    foreach (r in c.Tasks)
    {
        if (r.Role!=role || r.Result!="") continue;
        local g=this.frontGroup(r);
        if (g==null || this.entity(g.ID).isInCombat()) continue;
        if (k=="uc3" && g.Members.filter(@(_,u) u.Alive && u.Role=="legatus").len()==0) continue;
        return {Target=this.entity(g.ID),Ref=r.UID};
    }
    return null;
};

F.startNorthEscort <- function(id,k,site,dest)
{
    local h=k=="oil"?this.of(dest):this.getHub("barbarian");
    if (!this.freshHome(h) || site==dest || this.wildDistance(site.getTile(),dest.getTile())==null) return null;
    local members=this.makeFoot(h,5), cost=this.listCost(members,h);
    if (cost==null || !this.reserve(h,id,cost)) return null;
    local g=this.newParty(h,site,dest,"herd",k=="oil"?"南境炼金商队":"极北兽群",members);
    if (g==null) {this.cancel(h,id);return null;}
    this.commit(h,id,null,g.UID);
    g.NorthEscort <- id;
    g.Power=this.formationPower(members);g.StartPower=g.Power;
    g.ShipmentID <- this.next("convoy");
    g.Mission=k;
    local party=this.entity(g.ID);
    party.getFlags().set("FH_NorthShipment",g.ShipmentID);
    return party;
};
F.northEscortTick <- function(h,g,party,dest,near)
{
    local j=this.frontJob();
    if (j==null || j.UID!=g.NorthEscort || j.Shipment!=g.ShipmentID) {this.goHome(g,party);return;}
    local inRange=this.travelDist(party)<=5;
    if (j.SeenDay!=this.D.Day)
    {
        j.SeenDay=this.D.Day;++j.Days;
        if (inRange) ++j.Escorted;
    }
    if (!near) return;
    j.Done=inRange && j.Escorted*2>=j.Days && dest.getID()==j.Destination;
    if (j.Done && j.Key=="n8") this.credit(h,"MammothHerd",22);
    if (!j.Done) j.Failed=true;
    this.endParty(g);
};
F.touchFrontJob <- function(j,m)
{
    local p=this.entity(j.Target);
    if (p!=null)
    {
        this.trackParty(p,j.UID,j.Title);
        if (p.isLocation() && !p.isDiscovered()) p.setDiscovered(true);
        if (p.isParty()) foreach (t in p.getTroops()) t.FH_FrontContract <- j.UID;
    }
    if (m==null) return;
    m.m.Name=j.Title;
    m.m.BulletpointsObjectives=[j.Goal,p==null?"军情有变，请查看战区军令":p.getName()+"  ·  第 "+j.End+" 天前完成"];
    m.m.BulletpointsPayment=[j.Pay>0?j.Pay+" 克朗，已预支 "+j.Advance+" 克朗":j.Bonus];
    m.m.Payment.Pool=::Math.max(1,j.Pay)*1.0;
    m.m.Payment.Advance=j.Advance/m.m.Payment.Pool/::Const.Contracts.Settings.PaymentInAdvanceMult;
    m.m.Payment.Completion=(j.Pay-j.Advance)/m.m.Payment.Pool/::Const.Contracts.Settings.PaymentOnCompletionMult;
};
F.issueFrontJob <- function(k,site)
{
    if (!this.canFrontJob(k,site)) return false;
    local spec=this.FrontSpecs[k], quote=this.chooseFrontTarget(k,site);
    if (quote==null || quote.Target==null || ::MSU.isNull(quote.Target)) return false;
    local z=this.frontierState(), c=this.campaign(), native=k.slice(0,1)=="n", chain=k.find("tr")==0, winter=k.find("bc")==0;
    local issuer=::World.FactionManager.getFaction(site.getFaction());
    if (issuer==null || issuer.getID()<=0) return false;
    local m=::new("scripts/contracts/contracts/"+spec.Script+"_contract"), id=this.next("commission"), p=quote.Target;
    if ("Spawn" in quote)
    {
        local tile=this.questPlot(site,"feud");
        if ("CrisisSpawn" in quote && quote.CrisisSpawn)
        {
            local cspec=this.crisisSpawnSpec(k), enemy=this.factionOf(cspec.Types);
            if (enemy==null) enemy=this.factionOf(["Bandits"]);
            p=this.questParty(tile,enemy,cspec.Name,cspec.Rows,cspec.Brush,id);
            if (p!=null)
            {
                p.getFlags().set("FH_Disowned",id);
                if ("Champ" in cspec) this.promoteCrisisChampion(p,cspec.Champ);
            }
        }
        else
        {
            local enemy=this.factionOf(["Bandits"]);
            local rows=k=="n10"?[["FH_BarbarianLord",1],["BarbarianChampion",3],["BarbarianMarauder",5]]:[["BarbarianMarauder",5],["BarbarianThrall",4]];
            p=this.questParty(tile,enemy,k=="n10"?"叛逃蛮王与亲兵":"北地血仇追兵",rows,"figure_barbarian_01",id);
            if (p!=null) p.getFlags().set("FH_Disowned",id);
        }
    }
    if ("Escort" in quote) p=this.startNorthEscort(id,k,k=="oil"?::World.State.getPlayer():site,p);
    if (p==null || ::MSU.isNull(p)) return false;
    local value=k=="bc1"?::Math.rand(3200,4500):spec.Pay;
    local j={UID=id,Key=k,Title=spec.Name,Issuer=site.getID(),Employer=issuer.getID(),Target=p.getID(),Owner=p.getFaction(),
        Ref="Ref" in quote?quote.Ref:"",Source="Home" in quote?quote.Home:"",Damage="Damage" in quote?quote.Damage:0,
        Day=this.D.Day,End=this.D.Day+spec.Days,State="active",Goal=spec.Goal,Bonus="",Advance=native?value/5:0,Pay=value,
        North=native || chain,Chain=chain,Crisis=native?0:this.D.Crises.Epoch,Participated=false,Defeated=false,Done=false,Failed=false,Tame=false,
        Spawned="Spawn" in quote,Shipment=p.getFlags().has("FH_NorthShipment")?p.getFlags().get("FH_NorthShipment"):"",
        Destination=quote.Target.getID(),SeenDay=-1,Days=0,Escorted=0,Group=p.getFlags().has("FH_Group")?p.getFlags().get("FH_Group"):"",Native=0};
    if (k=="bc1")
    {
        if (S.isActive()) j.Title="猎食极北先锋骨象";
        j.Bonus="另得火油罐两件"+(S.isActive()?"和 20 份防腐尸骸。":"。");
    }
    else if (k=="bc2") j.Bonus="首次烧毁围栏可缴获冻原猛犸。预计削减剩余强度 "+(this.D.Crises.Nests>=2?4:8)+"%，按实际摧毁顺序结算。";
    else if (k=="bc3" && S.isActive()) {j.Title="趁乱猎食北境溃军";j.Goal="截灭这支正在撤离的极北溃军";j.Bonus="另得 20 份防腐尸骸。";}
    else if (k=="bc3") j.Bonus="另得一件名器。";
    else if (k=="bc4") j.Bonus="大汗首通战利品与自由攻打共用。";
    else if (k=="uc1") j.Bonus="每碑只结算一次威压、魂玉和残片。";
    else if (k=="uc2") j.Bonus="冥界威压 +10，祝圣名器和 25 份防腐尸骸。";
    else if (k=="uc3") j.Bonus="冥界威压合计最多 +20，黑石冥金残片三份。古帝军团锁魂减免一枚魂玉，最低为零。";
    z.Contracts[id] <- j;z.Job <- id;
    m.setFaction(j.Employer);m.setHome(site);m.setOrigin(site);
    local roster=::World.getRoster(j.Employer);
    if (roster!=null && roster.getSize()>0) m.setEmployerID(roster.getAll()[0].getID());
    m.m.Flags.set("FH_Contract",id);m.m.Flags.set("FH_Skulls",spec.Skulls);
    m.m.DifficultyMult=[0.0,0.8,1.0,1.25][spec.Skulls];
    this.touchFrontJob(j,m);
    local api=::World.Contracts;
    api.addContract(m);j.Native=m.getID();api.setActiveContract(m);
    if (api.getActiveContract()==null || api.getActiveContract().getID()!=j.Native)
    {
        j.State="void";z.Job="";this.clearFocus(j.Target,id);api.removeContract(m);
        if (j.Spawned && !p.isInCombat()) p.die();
        if (j.Shipment!="" && j.Group in this.D.Parties) this.endParty(this.D.Parties[j.Group]);
        return false;
    }
    if (j.Advance>0) ::World.Assets.addMoney(j.Advance);
    if (!j.North && c!=null)
    {
        c.Orders[k] <- id;
        if (k=="oil" && "OilReserve" in c && c.OilReserve!=null) c.OilReserve.Used=true;
    }
    m.start();
    this.notice("已接取《"+j.Title+"》。"+this.frontText(j),id);
    return true;
};
F.closeFrontJob <- function(id,result,manual=false)
{
    local j=this.frontJob();
    if (j==null || j.UID!=id || j.State!="active") return false;
    local z=this.D.Front, win=result=="success", m=::World.Contracts.getActiveContract(), key=j.Key, c=this.campaign();
    j.State=result;j.Settled <- this.D.Day;z.Job="";
    local interrupted=result=="expired" && !manual && (j.Crisis!=0 || key=="n9" || key=="n8");
    local pct=j.Participated?75:j.Shipment!="" && j.Days>0 && j.Escorted*2>=j.Days?50:25;
    local final=win?j.Pay-j.Advance:interrupted?j.Pay*pct/100:result=="expired" && j.Participated?j.Pay/4:0;
    local refund=!win && j.Advance>0?::Math.min(j.Advance,::World.Assets.getMoney()):0;
    j.Final <- final;j.Refund <- refund;
    if (final!=refund) ::World.Assets.addMoney(final-refund);
    this.clearFocus(j.Target,j.UID);
    local p=this.entity(j.Target);
    if (p!=null && j.Spawned && !p.isInCombat() && p.getFlags().get("FH_Disowned")==j.UID) p.die();
    if (j.Shipment!="" && j.Group in this.D.Parties) this.D.Parties[j.Group].Recall=true;
    if (j.North)
    {
        z.Cooldowns[key] <- this.D.Day+(win?10:3);
        if (win) this.northChange(id,this.FrontSpecs[key].Skulls==3?10:5,"完成北地委托");
        else if (result=="cancel") this.northChange(id,-10,"弃约");
        if (j.Chain && win) z.Records["drama."+j.Crisis] <- key.slice(-1).tointeger();
    }
    else if (win)
    {
        if (key=="bc1") this.fixedPrize(id+".oil","tools/fire_bomb_item",2);
        if (S.isActive() && (key=="bc1" || key=="bc3")) S.changeReserve(20);
        if (key=="bc3" && !S.isActive()) this.frontNamed(id+".gift");
        if (key=="oil") this.relate(j.Employer,10,"护送炼金商");
        if (key=="uc2") { this.frontNamed(id+".relic","holy");S.changeReserve(25); }
        if (key=="uc3")
        {
            this.fixedPrize(id+".shards","misc/ancient_obelisk_shard",3);
            S.set("FH.LegionStandard",1);
        }
    }
    if (!win && c!=null && key in c.Orders && c.Orders[key]==id) delete c.Orders[key];
    if (!manual && m!=null && m.getID()==j.Native && m.m.Flags.get("FH_Contract")==id) ::World.Contracts.finishActiveContract(!win && !interrupted);
    local verdict=win?"履约":result=="cancel"?"弃约":result=="expired"?"军情已变，结案":"未能完成";
    this.notice("《"+j.Title+"》"+verdict+"。结清 "+final+" 克朗，退回预付 "+refund+" 克朗。",id);
    return true;
};

F.frontContact <- function(actor,tame=false)
{
    local j=this.frontJob();
    if (j==null || ::MSU.isNull(actor)) return;
    local t=null;
    try {t=actor.getWorldTroop();} catch (e) {}
    if (t==null || !("FH_FrontContract" in t) || t.FH_FrontContract!=j.UID) return;
    j.Participated=true;
    if (tame && j.Key=="n2" && actor.ClassName=="wild_tundra_mammoth") j.Tame=true;
};
F.changeFrontTarget <- function(j,p)
{
    if (p==null || ::MSU.isNull(p) || j.Target==p.getID()) return;
    this.clearFocus(j.Target,j.UID);
    j.Target=p.getID();j.Owner=p.getFaction();
    this.touchFrontJob(j,::World.Contracts.getActiveContract());
};
F.frontOutcome <- function(j)
{
    local c=this.campaign(), k=j.Key, z=this.D.Front, p=this.entity(j.Target);
    if (j.Done || j.Tame) return "success";
    if (j.Failed) return "loss";
    if (j.Crisis!=0 && (j.Crisis!=this.D.Crises.Epoch || this.D.Crises.Live=="none")) return "expired";
    if (j.North && z.War && !z.BloodPact) return "expired";
    if (k=="n9" || k=="bc2")
    {
        local h=this.getHub(j.Source), a=this.findChild(h,j.Ref);
        if (a==null || a.ID!=j.Target || p==null) return "expired";
        if (a.Damage!=j.Damage) return "LastAttacker" in a && a.LastAttacker=="player" && a.Damage==j.Damage+1?"success":"expired";
    }
    else if (k=="bc4")
    {
        if (j.Ref in z.Bosses)
        {
            local x=z.Bosses[j.Ref];
            if (!x.Player) return "expired";
            if (x.Victory) return "success";
        }
        local home=this.getHub("barbarian");
        if (home==null || home.Destroyed) return "expired";
        this.changeFrontTarget(j,j.Ref in home.Away?this.liveGroup(home.Away[j.Ref]):this.site(home));
        return "";
    }
    else if (k=="bc3")
    {
        if (c==null || !(j.Ref in c.Fronts)) return "expired";
        local f=c.Fronts[j.Ref];
        if (f.Won) return "success";
        if (f.Closed) return "expired";
        if (f.Waves.len())
        {
            local taskKey=S.isActive() && f.Rout!="" ? f.Rout : f.Waves.top();
            local r=c.Tasks[taskKey];
            if (r.Result=="player") j.Participated=true;
            if (S.isActive() && f.Rout!="" && r.Result!="" && r.Result!="player") return "expired";
            this.changeFrontTarget(j,r.Party>0 && r.Result==""?this.entity(r.Party):this.entity(f.Keep));
        }
        return "";
    }
    else if (k=="bc1" || k=="uc2" || k=="uc3")
    {
        if (c==null || !(j.Ref in c.Tasks)) return "expired";
        local r=c.Tasks[j.Ref];
        if (r.Result=="player") return "success";
        if (r.Result!="" || r.Party!=j.Target || this.frontGroup(r)==null) return "expired";
    }
    else if (k=="uc1")
    {
        local o=this.obelisk(j.Ref);
        if (o==null || !o.Player && o.State!="open" || o.ID!=j.Target || o.State=="aborted") return "expired";
        if (o.Player && (o.State=="ruined" || o.State=="depleted")) return "success";
    }
    else if (j.Shipment!="")
    {
        if (p==null || p.getFlags().get("FH_NorthShipment")!=j.Shipment || this.entity(j.Destination)==null) return "expired";
    }
    else
    {
        if (k!="n2" && j.Defeated && j.Participated && p==null) return "success";
    }
    if (p==null || p.getFaction()!=j.Owner) return "expired";
    return "";
};
F.checkFrontJobs <- function()
{
    local j=this.frontJob();
    if (j==null || this.Loading || this.Creating || this.IsPreSim || ::Tactical.isActive()) return;
    local site=this.entity(j.Issuer), m=::World.Contracts.getActiveContract();
    if (site==null && ::World.State.getPlayer()!=null && ::World.State.getPlayer().getID()==j.Issuer) site=::World.State.getPlayer();
    if (m==null || m.getID()!=j.Native || m.m.Flags.get("FH_Contract")!=j.UID)
    {this.closeFrontJob(j.UID,"expired",true);return;}
    local outcome=this.frontOutcome(j);
    if (outcome=="" && (site==null || site.getFaction()!=j.Employer)) outcome="expired";
    if (outcome=="" && j.End<=this.D.Day) outcome="timeout";
    if (outcome!="") this.closeFrontJob(j.UID,outcome);
};
F.expireFrontJobs <- function(epoch)
{
    local j=this.frontJob();
    if (j!=null && j.Crisis==epoch)
    {
        local outcome=this.frontOutcome(j);
        this.closeFrontJob(j.UID,outcome=="success"?outcome:"expired");
    }
};
F.Hooks.Rebind.push(function()
{
    local j=F.frontJob();
    if (j!=null) F.touchFrontJob(j,::World.Contracts.getActiveContract());
});
F.Hooks.Hour.push(@() F.checkFrontJobs());
S.Mod.hook("scripts/entity/world/entity_manager",function(q)
{
    q.onWorldEntityDestroyed = @(__original) function(_entity,_isLocation)
    {
        local j=F.frontJob();
        if (j!=null && _entity.getID()==j.Target && !_isLocation && ::Tactical.isVisible()
            && ::World.State.getPlayer().getTile().getDistanceTo(_entity.getTile())<=2)
        {
            j.Participated=true;
            j.Defeated=true;
        }
        return __original(_entity,_isLocation);
    };
});
