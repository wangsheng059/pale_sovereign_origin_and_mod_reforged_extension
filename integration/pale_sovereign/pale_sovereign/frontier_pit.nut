local S=::PaleSovereign,F=S.FH,N=::NorthMod;
F.duelEligible <- function(a)
{
    if (a==null || ::MSU.isNull(a) || !a.isAlive() || a.getHitpoints()<=0 || a.getFlags().has("FH_NoDuel")) return false;
    if (a.getFlags().has("FH_DuelMirror") || a.getFlags().has("FH_Defector")) return false;
    return a.getID()!=0 && ::World.getPlayerRoster().getAll().find(a)!=null;
};
F.tribalAudience <- function(h,range=1)
{
    return h!=null && this.on("OrcHub") && this.isTribe(h.Kind) && this.freshHome(h) && !h.Siege && !this.site(h).isInCombat()
        && this.travelDist(this.site(h))<=range && !::World.State.getPlayer().isInCombat() && this.D.Encounter==null && this.Active==null;
};
F.duelValid <- function(d,queued=false)
{
    if (d==null || d.Done || !("Duel" in this.D.Front) || this.D.Front.Duel!=d) return false;
    local home=this.entity(d.Site);
    if (home==null || home.getFaction()!=d.Owner || home.isInCombat() || !queued && this.D.Encounter!=null) return false;
    if (d.Code=="parley") return this.northService(home,0,true);
    local h=this.getHub(d.Home);
    if (!this.freshHome(h) || h.Siege || h.Epoch!=d.Epoch || h.ID!=d.Site) return false;
    if (d.Code=="pit")
    {
        local pit=this.D.Front.Pit;
        return pit!=null && pit.UID==d.Pit && d.Start<pit.End && this.travelDist(home)<=pit.Radius;
    }
    return this.travelDist(home)<=1;
};
F.openFootChallenge <- function(site,mode,seats)
{
    if (site==null || this.D.Encounter!=null || this.Active!=null || seats.len()<1 || seats.len()>(mode=="parley"?1:3)) return false;
    local z=this.frontierState(), h=this.of(site), id=this.next("frontduel"), pit="Pit" in z?z.Pit:null;
    if ("Duel" in z && z.Duel!=null && !z.Duel.Done) return false;
    if (mode=="pit" && (!this.pitValid(pit) || pit.Home!=h.UID || pit.Phase!=0)) return false;
    if (mode=="tribute" && (!this.tribalAudience(h) || this.tribeLedger(h.Kind).Choice!="pending")) return false;
    if (mode=="parley" && (!this.northService(site,0,true) || z.NorthRelation>=15 || z.War)) return false;
    local seen={};
    foreach (key in seats)
    {
        local a=this.traveller(key);
        if (key in seen || !this.duelEligible(a) || !N.duelSafe(a)) return false;
        seen[key] <- true;
    }
    local d={UID=id,Code=mode,Start=this.D.Day,Seats=clone seats,Site=site.getID(),Owner=site.getFaction(),Home=h==null?"":h.UID,
        Epoch=h==null?0:h.Epoch,Round=1,Done=false,Pit=mode=="pit"?pit.UID:"",Battle="",Deaths=[],History=[]};
    z.Duel <- d;
    foreach (key in seats) if (!N.beginFoot(this.traveller(key),id)) {d.Done=true;N.endFoot();return false;}
    if (!this.queueFootRound(d)) {d.Done=true;N.endFoot();return false;}
    if (mode=="pit") {pit.Phase=1;pit.Invited=true;}
    if (mode=="tribute") this.tribeLedger(h.Kind).Choice="challenge";
    return true;
};
F.queueFootRound <- function(d)
{
    if (!this.duelValid(d) || d.Battle!="") return false;
    local site=this.entity(d.Site), v=this.link("FrontDuel",null,null,site);
    v.UID=this.next("round");v.Token=d.UID;
    local b=this.formBattle(v,0), enemy=::Const.Faction.Enemy, h=this.getHub(d.Home);
    b.Duel <- d.UID;b.Seats <- [];
    foreach (id in d.Seats) if (this.duelEligible(this.traveller(id))) b.Seats.push(id);
    if (!b.Seats.len()) return false;
    local n=b.Seats.len(), rows=[];
    if (d.Code=="parley") rows=[["BarbarianMarauder",1]];
    else if (d.Code=="tribute") rows=[["OrcWarlord",1],["OrcWarrior",n]];
    else if (d.Round==1) rows=[["OrcYoung",n],["OrcBerserker",1]];
    else rows=[["OrcWarlord",1],[h.Kind=="orc_skullsplitter"?"OrcBoneFlayer":"OrcWarrior",::Math.max(0,n-1)]];
    foreach (row in rows) if (row[1]>0 && !this.addFree(b,row[0],row[1],enemy)) return false;
    this.D.Events[v.UID] <- v;
    if (!this.assemble(b)) {delete this.D.Events[v.UID];return false;}
    d.Battle=b.UID;
    return true;
};
F.duelProps <- function(b,p)
{
    local d=this.D.Front.Duel;
    if (!this.duelValid(d,true) || d.Battle!=b.UID) return false;
    p.IsUsingSetPlayers=true;p.IsArenaMode=true;p.IsLootingProhibited=true;p.Players=[];
    p.FH_FootDuel <- true;
    foreach (id in b.Seats)
    {
        local a=this.traveller(id);
        if (!this.duelEligible(a) || a.getFlags().get("FH_FootDuel")!=d.UID) return false;
        p.Players.push(a);
    }
    return p.Players.len()>0;
};
F.finishFootRound <- function(b,won)
{
    local z=this.D.Front,d=z.Duel;
    if (d==null || d.Done || d.Battle!=b.UID || d.UID!=b.Duel) return;
    local alive=0;
    foreach (id in d.Seats)
        if (this.duelEligible(this.traveller(id))) ++alive;
        else if (d.Deaths.find(id)==null) d.Deaths.push(id);
    d.History.push({Battle=b.UID,Won=won,Survivors=alive});
    d.Battle="";
    if (won && alive>0 && d.Code=="pit" && d.Round==1)
    {
        d.Round=2;
        if (z.Pit!=null && z.Pit.UID==d.Pit) z.Pit.Phase=2;
        this.notice("首轮获胜。活下来的弟兄继续徒步迎战擂主，伤势与装备损耗保留。",d.UID);
        if (this.queueFootRound(d)) return;
        won=false;
    }
    d.Done=true;
    N.endFoot();
    if (d.Code=="parley")
    {
        if (won && alive>0) this.northChange(d.UID,10,"公开挑战获胜");
        return;
    }
    local a=this.tribeLedger(d.Home);
    if (d.Code=="tribute") a.Choice="spent";
    if (d.Code=="pit" && z.Pit!=null && z.Pit.UID==d.Pit) z.Pit.Done=true;
    if (!won || alive==0)
    {
        if (b.Started) this.tribeChange(d.Home,d.UID,-15,"血斗败退");
        return;
    }
    if (d.Code=="pit")
    {
        ::World.Assets.addMoney(1800);
        this.tribeChange(d.Home,d.UID,20,"血斗坑夺位");
        a.Avoid=::Math.max(a.Avoid,this.D.Day+12);
        this.fixedPrize(d.UID+".iron","misc/orc_black_iron_ingot");
        this.orcTrophy(d.Home,d.UID+".weapon",true);
        this.notice("擂主倒下。获得 1,800 克朗、绿皮重兵及黑铁粗铸锭，本部普通巡逻避让 12 天。",d.UID);
    }
    else { this.orcTrophy(d.Home,d.UID+".prize",true);a.Last=this.D.Day; }
};
F.Hooks.Rebind.push(function()
{
    local z=F.frontierState();
    if (!("Duel" in z) || z.Duel==null || z.Duel.Done)
    {if (!N.holdFoot()) N.endFoot();return;}
    local d=z.Duel;
    if (F.D.Encounter!=null && "Duel" in F.D.Encounter && F.D.Encounter.Duel==d.UID) return;
    if (d.Round==2 && d.Battle=="" && F.queueFootRound(d)) return;
    d.Done=true;N.endFoot();
});
F.pitRaid <- function(p,a)
{
    if (!this.pitValid(p) || p.Phase!=0 || p.Raid!="" || a==null || !a.Active) return false;
    local h=this.getHub(p.Home);
    if (!this.pitTarget(h,a) || this.findChild(h,a.UID)!=a || this.raidBlock(h,a)!="") return false;
    p.Raid=a.UID;
    if (!this.startRaid(a.UID)) {p.Raid="";return false;}
    local b=this.D.Encounter;
    b.PitRaid <- p.UID;
    local n=b.Units.len()/4;
    for (local i=b.Units.len()-1;i>=0 && n>0;--i)
    {
        local u=b.Units[i];
        if (!("Role" in u) || u.Boss || "Fixed" in u || "Party" in u) continue;
        b.Units.remove(i);--n;
    }
    foreach (hold in b.Holds)
    {
        local source=this.getHub(hold.Home);
        local cost=this.listCost(b.Units.filter(@(_,u) "SourceHubUID" in u && u.SourceHubUID==hold.Home),source);
        if (cost==null) continue;
        this.cancel(source,hold.UID);
        if (!this.reserve(source,hold.UID,cost)) {this.finishEncounter(b,"void");p.Raid="";return false;}
    }
    p.Phase=3;p.Done=true;
    return true;
};
F.pitTarget <- function(h,a)
{
    return h!=null && a.Active && (h.Kind=="orc_bloodfang" || h.Kind=="orc_mirefang" && a.Index!=2 || h.Kind=="orc_skullsplitter" && a.Index==1);
};

F.Hooks.Update.push(function()
{
    if (!F.on("OrcHub") || F.IsPreSim || F.Loading || F.Creating || F.Active!=null || !("Front" in F.D)) return;
    local z=F.D.Front;
    if (!("Pit" in z) || z.Pit==null || !F.pitValid(z.Pit)) return;
    local p=z.Pit;
    if (!p.Invited && F.intimidation(p.Home)>=40)
    {
        p.Invited=true;
        F.queueFrontStory("pit_envoy",p.UID);
    }
    if ("OpenPit" in z && z.OpenPit==p.UID && F.Window==null && F.openPanel(F.site(F.getHub(p.Home)),"tribal","pit"))
        delete z.OpenPit;
});
