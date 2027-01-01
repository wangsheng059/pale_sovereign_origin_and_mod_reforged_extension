local S=::PaleSovereign,F=S.FH;
F.TribeRules <- { Weak=0.75, Exchange=20, Challenge=25, DecayDays=10, DecayPoints=3, RoundLimit=12, Invite=40, Tribute=100 };
F.initNorthRelation <- function()
{
    local z=this.frontierState();
    if (z.NorthRelation>=0) return;
    local origin=::World.Assets.getOrigin(), id=origin==null?"":origin.getID();
    z.NorthRelation=S.isActive() ? 0 : id=="scenario.barbarian_raiders" ? 55 :
        id.find("barbarian")!=null?45:id.find("noble")!=null || id.find("knight")!=null?10:15;
    ::World.Flags.set("NorthRelation",z.NorthRelation);
};
F.northStanding <- @(v) v>=85?"血盟":v>=70?"敬重":v>=50?"友好":v>=30?"中立":v>=15?"戒备":"血仇";
F.northNeutral <- function()
{
    if (!this.on("BarbarianHub") || !("Front" in this.D)) return false;
    local z=this.D.Front;
    if (this.isCrisis("barbarian") && !("BloodPact" in z && z.BloodPact)) return false;
    return z.NorthRelation>=15 && (!z.War || ("BloodPact" in z && z.BloodPact));
};
F.NorthCamps <- ["location.barbarian_shelter","location.barbarian_camp","location.barbarian_sanctuary"];
F.campValid <- function(site)
{
    return site!=null && !::MSU.isNull(site) && site.isAlive() && !site.getFlags().has("FH_Post")
        && !site.getFlags().has("FH_UID") && !site.getFlags().has("FH_ManagedFacility")
        && !site.getFlags().has("IsPlayerBase") && site.getTypeID()!="location.nem_stone_heroes";
};
F.northService <- function(s,threshold=0,parley=false)
{
    if (!this.on("BarbarianHub") || s==null || ::MSU.isNull(s) || !s.isAlive() || s.isInCombat() || !this.atBuilding(s)) return false;
    local h=this.of(s), faction=::World.FactionManager.getFaction(s.getFaction());
    if (faction==null || faction.getType()!=::Const.FactionType.Barbarians || h!=null && (h.Frozen || h.Siege || h.Destroyed)) return false;
    if (h==null && this.NorthCamps.find(s.getTypeID())==null) return false;
    local z=this.frontierState();
    return (!z.War || z.BloodPact) && (parley || this.northNeutral()) && z.NorthRelation>=threshold;
};
F.syncNorth <- function()
{
    if (!this.on("BarbarianHub") || !("Front" in this.D) || this.D.Front.NorthRelation<0) return;
    local fac=this.factionOf(["Barbarians"]), neutral=this.northNeutral();
    if (fac==null) return;
    local relation=neutral?::Math.max(50,this.D.Front.NorthRelation):0;
    if (fac.getPlayerRelation()!=relation) fac.setPlayerRelation(relation*1.0);
    this.directAlliance(fac,::Const.Faction.Player,neutral);
    local player=::World.FactionManager.getFaction(::Const.Faction.Player);
    this.directAlliance(player,fac.getID(),neutral);
    local h=this.getHub("barbarian"), site=this.site(h);
    if (site!=null && !h.Frozen) site.m.IsAttackable=!neutral;
    foreach (c in fac.getSettlements())
        if (this.campValid(c) && this.NorthCamps.find(c.getTypeID())!=null) c.getFlags().set("FH_NorthCamp",true);
    foreach (p in fac.getUnits())
    {
        if (p==null || ::MSU.isNull(p) || !p.isAlive() || p.isInCombat() || p.getFlags().has("FH_MissionHostile")) continue;
        if (p.getFlags().has("IsContractParty") || p.getFlags().has("IsQuestParty")) continue;
        p.setAlwaysAttackPlayer(!neutral);
    }
};
// Blood Steward Lv 5: -15% cost/stakes across North trade/hire/services, Orc trade, and Blood-Pact Arena.
F.bloodStewardDiscount <- function(price)
{
    if (price <= 0) return 0;
    if (S.isActive() && S.followerLevel("blood_steward") >= 5)
        return ::Math.max(1, ::Math.round(price * 0.85).tointeger());
    return price;
};
F.northParleyPrice <- function(gift)
{
    return this.bloodStewardDiscount(gift ? 300 : 500);
};
F.decayStepDays <- function()
{
    // Blood Steward Lv 4: -25% natural decay rate on Orc intimidation (10d -> 13d per 3-pt step).
    return (S.isActive() && S.followerLevel("blood_steward") >= 4) ? 13 : this.TribeRules.DecayDays;
};
// Keep the confirmation preview and the ledger on the same modifier.
F.northDelta <- function(delta)
{
    if (delta>0 && S.isActive() && S.followerLevel("blood_steward")>=6)
        return ::Math.max(delta+1,::Math.round(delta*1.20).tointeger());
    return delta;
};
// The camp exchange is independent of the travelling Snow Blood Price event.
F.northCaptives <- function(site)
{
    local z=this.frontierState(), out={Block="",Items=[],Before=z.NorthRelation,After=::Math.min(100,z.NorthRelation+this.northDelta(5))};
    local H="HumanSlaveCapture" in ::getroottable()?::HumanSlaveCapture:null;
    if (!this.northService(site,0,true)) out.Block="营地已关闭，或已离开营地。";
    else if (z.War || this.isCrisis("barbarian")) out.Block="野蛮人入侵期间暂停交还俘虏。";
    else if (z.NorthRelation>=100) out.Block="北地关系已达上限。";
    else if (H==null || !("isOrigin" in H) || !("consumeExact" in H)) out.Block="俘虏系统未启用。";
    else if (this.D.Encounter!=null || this.Active!=null || H.Trial!=null && H.Trial.Active ||
        H.EventCombat!=null && (H.EventCombat.Active || H.EventCombat.Armed)) out.Block="请先结束当前战斗或试炼。";
    else
    {
        local seen={};
        foreach (it in H.getStashCaptives())
        {
            if (!H.isOrigin(it,"barbarian")) continue;
            local uid=H.captiveField(it,"origin_uid"), script=H.captiveField(it,"origin_script");
            if (script=="" || script=="zombie_treasure_hunter" || uid in seen || ("return."+uid) in z.Relations) continue;
            seen[uid] <- true;
            out.Items.push({Item=it,UID=uid,Name=it.getName()});
        }
        if (!out.Items.len()) out.Block="仓库中没有可交还的北地野蛮人俘虏。";
    }
    return out;
};
F.returnNorthCaptive <- function(site,entry,before,after)
{
    local offer=this.northCaptives(site);
    if (offer.Block!="") return offer.Block;
    if (offer.Before!=before || offer.After!=after) return "北地关系已变，请重新确认。";
    foreach (live in offer.Items)
    {
        if (live.UID!=entry.UID || live.Item!=entry.Item || live.Name!=entry.Name) continue;
        if (!::HumanSlaveCapture.consumeExact([live.Item])) break;
        this.northChange("return."+live.UID,5,"交还俘虏");
        return "已交还"+live.Name+"。北地关系 "+before+" → "+after+"。";
    }
    return "所选俘虏已不在仓库中，未交还其他人。";
};
F.northChange <- function(uid,delta,why)
{
    if (!this.on("BarbarianHub")) return false;
    local z=this.frontierState(), old=z.NorthRelation;
    if (uid in z.Relations)
    {
        local before=z.Relations[uid].Delta;
        if (delta>=0 || delta>=before) return false;
        delta-=before;
    }
    delta=this.northDelta(delta);
    local score=::Math.max(0,::Math.min(100,old+delta));
    if (old>=15 && score<15) z.TrucePaid=false;
    if (z.War && delta<0 && why!="弃约") z.BloodPact=false;
    z.NorthRelation=score;
    z.Relations[uid] <- {Day=this.D.Day,Reason=why,Delta=score-old+(uid in z.Relations?z.Relations[uid].Delta:0),Score=score};
    ::World.Flags.set("NorthRelation",score);
    this.syncNorth();
    return true;
};
F.northParley <- function(s,gift)
{
    local z=this.frontierState(), price=this.northParleyPrice(gift), assets=::World.Assets;
    if (!this.northService(s,0,true) || assets.getMoney()<price || z.War) return false;
    if (gift ? (z.NorthRelation<15 || z.NorthRelation>=100 || z.GiftDay+10>this.D.Day) : (z.TrucePaid || z.NorthRelation>=15)) return false;
    if (!this.northChange(this.next("parley"),gift?5:15-z.NorthRelation,gift?"献礼":"议和")) return false;
    assets.addMoney(-price);
    if (gift) z.GiftDay=this.D.Day; else z.TrucePaid=true;
    return true;
};
F.isContractTarget <- function(site)
{
    if (site==null || ::MSU.isNull(site)) return false;
    local c=::World.Contracts.getActiveContract();
    if (c==null) return false;
    try
    {
        if ("Destination" in c.m && c.m.Destination!=null && !::MSU.isNull(c.m.Destination) && c.m.Destination.getID()==site.getID())
            return true;
    }
    catch (e) {}
    try
    {
        foreach (d in c.RF_getDestinations())
            if (d!=null && !::MSU.isNull(d) && d.getID()==site.getID()) return true;
    }
    catch (e2) {}
    return false;
};
F.northBreakAndRaid <- function(site)
{
    if (!this.on("BarbarianHub") || site==null || ::MSU.isNull(site) || !site.isAlive() || site.isInCombat()) return false;
    local z=this.frontierState(), f=::World.FactionManager.getFaction(site.getFaction());
    if (f==null || f.getType()!=::Const.FactionType.Barbarians) return false;
    if (!this.northNeutral()) return "北地当前已处于敌对状态，可直接点击营地进攻。";
    local drop=::Math.max(1,z.NorthRelation-10);
    if ("BloodPact" in z && z.BloodPact) z.BloodPact=false;
    this.northChange(this.next("break_truce"),-drop,"强攻北地营地");
    site.m.IsAttackable=true;
    this.syncNorth();
    return "已撕毁北地停战，北地关系降至 "+z.NorthRelation+"（血仇）。现在可直接点击"+site.getName()+"发起进攻。";
};
F.tribeLedger <- function(k)
{
    local z=this.frontierState();
    if (!(k in z.Records)) z.Records[k] <- {Last=this.D.Day, Avoid=0, Trade=0, Challenge=0, Choice="", ScoreEvents={},
        LastChange="尚无战果", LastScore=0, ReturnWins=0, Tribute="", Revenge="", Retaliation=0, Seed=::Math.rand(1,1000000)};
    return z.Records[k];
};
F.decayScore <- function(value,start,day)
{
    local step=("decayStepDays" in this) ? this.decayStepDays()
        : (("isActive" in S && S.isActive() && "followerLevel" in S && S.followerLevel("blood_steward")>=4) ? 13 : this.TribeRules.DecayDays);
    local ticks=::Math.max(0,day-start)/step;
    return {Score=::Math.max(0,value-ticks*this.TribeRules.DecayPoints),Since=start+ticks*step};
};
F.intimidation <- function(k)
{
    if (!this.on("OrcHub") || !this.isTribe(k)) return 0;
    local z=this.frontierState(), a=this.tribeLedger(k), dated=this.decayScore(z.Intimidation[k],a.Last,this.D.Day);
    z.Intimidation[k]=dated.Score;
    a.Last=dated.Since;
    return dated.Score;
};
F.tribeChange <- function(k,key,delta,reason,active=true)
{
    if (!this.on("OrcHub") || !this.isTribe(k)) return false;
    local a=this.tribeLedger(k);
    if (key in a.ScoreEvents) return false;
    if (delta>0 && S.isActive() && S.followerLevel("blood_steward")>=6)
    {
        local boosted=::Math.max(delta+1,::Math.round(delta*1.15).tointeger());
        // Preserve the single-battle field score ceiling (RoundLimit = 12).
        if (typeof key=="string" && key.len()>=6 && key.slice(key.len()-6)==".field")
            boosted=::Math.min(this.TribeRules.RoundLimit,boosted);
        delta=boosted;
    }
    local old=this.intimidation(k), v=::Math.max(0,::Math.min(100,old+delta));
    this.D.Front.Intimidation[k]=v;
    if (active) a.Last=this.D.Day;
    a.LastChange=reason+" "+(delta>0?"+":"")+delta+"（第 "+this.D.Day+" 天）";
    a.ScoreEvents[key] <- {Day=this.D.Day,Change=delta,Score=v};
    if (v==100 && a.Choice=="") a.Choice="pending";
    return true;
};
F.tribeMood <- @(v) v>=100?"部落梦魇":v>=80?"绿皮口中的屠夫":v>=60?"令人畏惧的强者":v>=40?"值得挑战的对手":v>=20?"难缠的敌人":"猎物";
F.tribePursuit <- function(k,weak,own,enemy,regular=true)
{
    if (!regular || !this.on("OrcHub")) return true;
    local score=this.intimidation(k);
    if (this.tribeLedger(k).Avoid>this.D.Day || score>=80 && weak) return false;
    if (score<20) return true;
    return own>=enemy*(score>=60?1.0:this.TribeRules.Weak);
};
F.canHunt <- function(h,g,player)
{
    if (h.Kind=="barbarian" && this.northNeutral()) return false;
    if (!this.isTribe(h.Kind) || ["patrol","scout","border"].find(g.Kind)==null || g.CrisisEpoch>0 || g.Mission!="" && g.Mission!=g.Kind) return true;
    local power=0.0, low=true;
    foreach (u in g.Members)
    {
        if (!u.Alive || !u.InService) continue;
        if (u.Boss) return true;
        if (u.Champion || u.Elite || u.Role=="warlord" || u.Role=="rock_guard" || u.Role=="bog_guard") low=false;
        power+=this.measureUnit(u);
    }
    return this.tribePursuit(h.Kind,low,power,player.getStrength());
};
F.realKiller <- function(a)
{
    if (a==null || ::MSU.isNull(a)) return false;
    local f=null;
    try { f=a.getFlags(); } catch(ignored) { return false; }
    foreach (key in ["FH_NoCredit","FH_Defector","FH_DuelMirror","FH_Summoned","PaleSummoned","PaleTemporary"]) if (f.get(key)==true) return false;
    return a.getFaction()==::Const.Faction.Player || a.getFaction()==::Const.Faction.PlayerAnimals || a.isPlayerControlled();
};
F.killCredit <- function(victim,killer)
{
    if (this.Active==null || victim==null || !this.realKiller(killer) || victim.getFlags().has("FH_NoCredit")) return;
    local id=victim.getFlags().get("FH_UnitUID"), b=this.Active;
    if (id==null || !(id in b.Outcomes)) return;
    local x=b.Outcomes[id];
    x.PlayerKill <- true;
    x.Champion <- victim.m.IsMiniboss && !x.Boss;
    if ("frontierNodeKill" in this) this.frontierNodeKill(victim,killer,x);
};
F.finishScores <- function(h,b,r)
{
    this.frontBattleResult(h,b,r);
    local byTribe={}, z=this.frontierState(), win=r.Valid && r.Outcome=="victory", retreat=r.Outcome=="defeat" || r.Outcome=="retreat";
    foreach (uid,q in b.Outcomes)
    {
        if (!q.Dead || !("PlayerKill" in q) || !q.PlayerKill) continue;
        local home=this.getHub(q.Source);
        if (home==null) continue;
        local k=home.Kind;
        if (q.Boss && q.Role in this.FrontierLeaders) this.frontierDeath(home,b,q,win);
        if (!this.isTribe(k) || q.Boss) continue;
        if (!(k in byTribe)) byTribe[k] <- {Bonus=0,Elite=false};
        local a=byTribe[k];
        a.Bonus+=q.Role=="warlord"?6:q.Champion?4:0;
        if (q.Role=="rock_guard" || q.Role=="bog_guard" || q.Role=="wyvern_rider" || q.Role=="dragon_beast") a.Elite=true;
    }
    if (this.isTribe(h.Kind) && retreat) this.tribeChange(h.Kind,b.UID+".rout",-15,"战败");
    if (!win) return;
    foreach (k,row in byTribe)
    {
        local pts=0;
        if (b.Kind=="party" && b.Group!=null && b.Group in this.D.Parties)
        {
            local g=this.D.Parties[b.Group];
            pts=this.missionClass(g.Kind)>=3?5:2;
        }
        if ("LocalID" in b && b.LocalID in z.Camps && !z.Camps[b.LocalID].Guard) pts=2;
        if (row.Elite) pts+=5;
        pts=::Math.min(this.TribeRules.RoundLimit,pts+row.Bonus);
        this.tribeChange(k,b.UID+".field",pts,"战场交锋");
    }
    if (b.Kind=="location" || b.Kind=="assault")
    {
        if (h.Kind=="barbarian") this.northChange(b.UID,-100,"霜鬃大帐陷落");
        if (this.isTribe(h.Kind))
        {
            this.tribeChange(h.Kind,h.UID+".taken."+h.Epoch,40,"攻陷巨垒");
            this.tribeCollapse(h);
        }
    }
};
F.tribeCollapse <- function(h)
{
    if (!this.isCrisis("greenskins")) return;
    if (this.milestone("tribe."+h.Kind,"tribe")) this.tribalWar(12,"争霸内讧");
};
F.tribalCalendar <- function()
{
    local z=this.frontierState();
    if (!this.on("OrcHub")) return;
    this.syncTribes();
    if (!("PitNext" in z)) { z.PitNext <- this.D.Day+::Math.rand(25,35);z.Pit <- null; }
    if (z.Pit!=null && !this.pitValid(z.Pit,false) && (!("Duel" in z) || z.Duel==null || z.Duel.Done)) z.Pit=null;
    foreach (k in this.Tribes) this.intimidation(k);
    if (z.Pit!=null || z.PitNext>this.D.Day) return;
    local all=[], user=::World.State.getPlayer();
    foreach (k in this.Tribes)
    {
        local h=this.getHub(k), s=this.site(h);
        if (s!=null && this.freshHome(h) && !h.Siege && !s.isInCombat() && this.wildDistance(user.getTile(),s.getTile())!=null) all.push(h);
    }
    if (!all.len()) { z.PitNext=this.D.Day+1;return; }
    local h=all[::Math.rand(0,all.len()-1)];
    z.Pit={UID=this.next("pit"),Home=h.UID,Epoch=h.Epoch,Radius=::Math.rand(3,5),End=this.D.Day+6,Invited=false,
        Ignored=false,Raid="",Phase=0,Done=false,Invitation=""};
    this.site(h).setDiscovered(true);
    z.PitNext=this.D.Day+::Math.rand(25,35);
    this.notice(h.Name+"的血斗坑立起骨旗，六天内可到营外应约。附近敌军仍会攻击。",z.Pit.UID);
};
F.pitValid <- function(p,near=true)
{
    if (p==null || p.Done || this.D.Day>=p.End) return false;
    local h=this.getHub(p.Home), s=this.site(h);
    if (s==null || h.Epoch!=p.Epoch || h.Siege || !this.freshHome(h) || s.isInCombat()) return false;
    if (!near) return true;
    return this.travelDist(s)<=p.Radius && !::World.State.getPlayer().isInCombat() && this.Active==null && this.D.Encounter==null;
};
F.OrcCamps <- ["location.orc_camp","location.orc_sea_of_tents","location.orc_cave","location.orc_hideout","location.orc_ruins","location.orc_fortress","location.orc_settlement"];
F.ordinaryCamp <- function(site,orc)
{
    if (!this.campValid(site) || site.getFlags().has("IsContractLocation") || site.getFlags().has("IsQuestLocation")) return false;
    return (orc ? this.OrcCamps : this.NorthCamps).find(site.getTypeID())!=null;
};
// Ordinary camps are streamed by the engine. Fill only a missing local roster;
// never roll over casualties, touch scripted sites, or pre-charge every distant camp.
F.ensureCampGuard <- function(site)
{
    if (!this.Enabled || this.D==null || !this.D.Stages[1] || this.Loading || this.IsPreSim || this.Creating ||
        site==null || ::MSU.isNull(site) || !site.isAlive() || site.isParty() || site.isInCombat()) return false;
    local id=site.getTypeID(), orc=this.OrcCamps.find(id)!=null;
    if (!orc && this.NorthCamps.find(id)==null) return false;
    if (!this.ordinaryCamp(site,orc) || !site.m.IsSpawningDefenders || site.m.DefenderSpawnList==null ||
        site.getTroops().len()!=0 || site.m.Resources<=0) return false;
    local faction=::World.FactionManager.getFaction(site.getFaction());
    if (faction==null || faction.getType()!=(orc?::Const.FactionType.Orcs : ::Const.FactionType.Barbarians)) return false;
    site.createDefenders();
    return site.getTroops().len()>0;
};
F.GuardTile <- null;
F.Hooks.Rebind.push(function(){F.GuardTile=null;});
F.Hooks.Update.push(function()
{
    if (F.Loading || F.IsPreSim || F.Creating || ::Tactical.isActive()) return;
    local player=::World.State.getPlayer();
    if (player==null || ::MSU.isNull(player)) return;
    local tile=player.getTile(), key=tile.SquareCoords.X+tile.SquareCoords.Y*65536;
    if (F.GuardTile==key) return;
    F.GuardTile=key;
    foreach (s in ::World.getAllEntitiesAtPos(player.getPos(),540.0))
    {
        if (s==null || ::MSU.isNull(s) || !s.isAlive() || s.isParty() || !s.isLocation()) continue;
        if (s.getTile().getDistanceTo(tile)<=2) F.ensureCampGuard(s);
    }
});
F.registerTribeCamp <- function(owner,site)
{
    if (!this.Enabled || this.Loading || this.IsPreSim || !("Front" in this.D) || this.D.Front.Tribes.len()!=3) return;
    local k=this.tribeID(owner.getID());
    if (k==null || !this.ordinaryCamp(site,true)) return;
    local flags=site.getFlags();
    flags.set("FH_Tribe",k);
    this.scanOrcCampBiome(site);
};
S.Mod.hook("scripts/factions/orc_faction",function(q)
{
    q.addSettlement = @(__original) function(_s,_owner=false)
    {
        local value=__original(_s,_owner);
        F.registerTribeCamp(this,_s);
        return value;
    }
});
// Freeze a map-wide ordinary-camp target once. The remainder rotates by
// campaign so that no tribe always wins the extra building slot.
F.tribePlan <- function()
{
    local z=this.frontierState();
    if ("CampPlan" in z) return z.CampPlan;
    local seed=this.tribeLedger(this.Tribes[0]).Seed, rotate=this.tribeLedger(this.Tribes[1]).Seed%3;
    local total=20+(seed%6), plan={Total=total,Limits={},Filled=false,Initial=0,Added=0};
    foreach (i,k in this.Tribes) plan.Limits[k] <- total/3+(((i+3-rotate)%3)<(total%3)?1:0);
    z.CampPlan <- plan;
    return plan;
};
F.tribeNormalLimit <- function(k)
{
    return this.tribePlan().Limits[k];
};
F.activeCamps <- function(faction)
{
    local count=0;
    local seen={}, orc=faction.getType()==::Const.FactionType.Orcs;
    foreach (s in faction.getSettlements())
    {
        if (!this.ordinaryCamp(s,orc) || s.getFaction()!=faction.getID() || s.getID() in seen) continue;
        seen[s.getID()] <- true;
        ++count;
    }
    return count;
};
F.campLimit <- function(faction)
{
    if (!this.Enabled || this.IsPreSim || !this.D.Stages[1]) return null;
    if (faction.getType()==::Const.FactionType.Barbarians && this.on("BarbarianHub")) return this.isCrisis("barbarian")?20:14;
    local k=this.tribeID(faction.getID());
    if (k==null) return null;
    return this.isCrisis("greenskins")?10:this.tribeNormalLimit(k);
};
F.Hooks.Hour.push(function()
{
    if (!("Front" in F.D)) return;
    local z=F.D.Front;
    if (z.LastDay==F.D.Day) return;
    z.LastDay=F.D.Day;
    F.tribalCalendar();
    F.syncNorth();
});
F.Hooks.Update.push(function()
{
    if (F.on("BarbarianHub") && !F.Loading && !F.IsPreSim) ::NorthMod.pollReward();
});
F.Hooks.Damage.push(function(h,a,cause)
{
    if (cause!="player" && cause!="sabotage") return;
    if (F.isTribe(h.Kind)) F.tribeChange(h.Kind,a.UID+"."+a.Damage,8,"摧毁附属设施");
    if (h.Kind=="barbarian") F.northChange(a.UID+"."+a.Damage,-15,"亵渎祖地");
});
// Let native simulation finish before substituting the three shared dispatch budgets.
F.NativeOrcJobs <- ["send_orc_marauders_action","send_orc_roamers_action","send_orc_ambushes_action","send_orc_ambushers_action"];
F.tribalActionReady <- function(fac,id)
{
    if (this.activeCamps(fac)<2) return false;
    local z=this.frontierState(), h=this.getHub(this.tribeID(fac.getID()));
    local retryKey=h!=null?h.UID+"."+id:"";
    return this.freshHome(h) && !(id in z.Cooldowns && z.Cooldowns[id]>this.D.Day)
        && !(retryKey!="" && retryKey in z.Cooldowns && z.Cooldowns[retryKey]>this.D.Day);
};
foreach (path in ::IO.enumerateFiles("scripts/factions/actions/"))
{
    local name=::split(path,"/").top(), dispatch=F.NativeOrcJobs.find(name)!=null;
    if (!dispatch && name.find("build_")==null && name.find("establish_")==null) continue;
    S.Mod.hook(path,function(q)
    {
        q.onUpdate = @(__original) function(_faction)
        {
            local limit=F.campLimit(_faction);
            if (limit==null) return __original(_faction);
            if (!dispatch)
            {
                if (F.activeCamps(_faction)>=limit) { this.m.Score=0;return; }
                return __original(_faction);
            }
            if (F.tribeID(_faction.getID())==null) return __original(_faction);
            this.m.Score=F.tribalActionReady(_faction,name)?12:0;
        }
        if (!dispatch) q.onExecute = @(__original) function(_faction)
        {
            local limit=F.campLimit(_faction);
            if (limit!=null && F.activeCamps(_faction)>=limit) return;
            return __original(_faction);
        }
        if (dispatch) q.onExecute = @(__original) function(_faction)
        {
            local k=F.tribeID(_faction.getID());
            if (k==null || F.IsPreSim) return __original(_faction);
            if (!F.tribalActionReady(_faction,name)) return;
            local h=F.getHub(k), target=F.localDestination(h,true);
            if (target!=null && F.frontierDispatch(h,"patrol",target)!=null)
                F.frontierState().Cooldowns[name] <- F.D.Day+::Math.max(1,::Math.ceil(this.m.Cooldown/::World.getTime().SecondsPerDay).tointeger());
            else if (h!=null)
                F.frontierState().Cooldowns[h.UID+"."+name] <- F.D.Day+2;
        }
    });
}

// Option A only: prevent drive_away_barbarians contracts from targeting neutral/truced North camps.
// Accepted old-save contracts remain valid and rely on the existing break-truce button in frontier_ui.nut.
F.isNorthNeutralCamp <- function(site)
{
    if (!this.northNeutral() || site==null) return false;
    if (site instanceof ::WeakTableRef) site=site.get();
    if (site==null || ::MSU.isNull(site) || !site.isAlive()) return false;
    local fac=::World.FactionManager.getFaction(site.getFaction());
    if (fac==null || fac.getType()!=::Const.FactionType.Barbarians) return false;
    local h=this.of(site);
    return (h!=null && h.Kind=="barbarian") || this.NorthCamps.find(site.getTypeID())!=null;
};
F.isBlockedNorthBarbarianContract <- function(_contract)
{
    if (!this.northNeutral() || _contract==null || ::MSU.isNull(_contract)) return false;
    local ctype="";
    try { ctype=_contract.getType(); } catch (e) { return false; }
    if (ctype!="contract.drive_away_barbarians") return false;
    try
    {
        if (this.isNorthNeutralCamp(_contract.m.Destination)) return true;
    }
    catch (e1) {}
    try
    {
        if (this.isNorthNeutralCamp(_contract.m.Location)) return true;
    }
    catch (e2) {}
    try
    {
        foreach (d in _contract.RF_getDestinations())
            if (this.isNorthNeutralCamp(d)) return true;
    }
    catch (e3) {}
    return false;
};
foreach (dir in ["scripts/factions/actions/", "scripts/factions/contracts/"])
{
    local list=[];
    try { list=::IO.enumerateFiles(dir); } catch (eDir) { continue; }
    foreach (path in list)
    {
        if (::split(path,"/").top()!="drive_away_barbarians_action") continue;
        S.Mod.hook(path,function(q)
        {
            q.onUpdate = @(__original) function(_faction)
            {
                if (F.northNeutral())
                {
                    this.m.Score=0;
                    return;
                }
                return __original(_faction);
            }
            q.onExecute = @(__original) function(_faction)
            {
                if (F.northNeutral()) return;
                return __original(_faction);
            }
        });
    }
}
S.Mod.hook("scripts/contracts/contract_manager",function(q)
{
    q.addContract = @(__original) function(_contract,_isNewContract=true)
    {
        if (_isNewContract && F.isBlockedNorthBarbarianContract(_contract)) return;
        return __original(_contract,_isNewContract);
    }
});
S.Mod.hook("scripts/contracts/contracts/drive_away_barbarians_contract",function(q)
{
    q.isValid = @(__original) function()
    {
        if (!__original()) return false;
        local isAct=false;
        try
        {
            local act=::World.Contracts.getActiveContract();
            isAct=(act!=null && !::MSU.isNull(act) && act.getID()==this.getID());
        }
        catch (e1) {}
        if (!isAct)
        {
            try { if (this.isActive()) isAct=true; } catch (e2) {}
        }
        if (!isAct && F.isBlockedNorthBarbarianContract(this)) return false;
        return true;
    }
});
