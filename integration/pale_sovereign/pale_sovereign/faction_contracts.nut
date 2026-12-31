local S=::PaleSovereign,F=S.FH,M=S.Mounts;
F.Goals <- {
    G1="找到并击破被标记的兽人飞龙队", G2="在圣廷斥候返程前将其截杀", G3="随三兽补给商队回到王庭", G4="在捕获回执中交出一只血洞巨蝠",
    G5="靠近两支敌军中的一支，引他们相互交战", G6="在王庭暗笼中击溃掌权者的亲卫，拥立另一派",
    C1="前往毒沼蛛巢，取回活蛛或完好的毒腺", C2="在崖口击破飞龙督战队", C3="护送铁笼马车返回主堡", C4="在地精潮到达前截击先遣队",
    C5="追上携带失窃臼炮的盗匪队", C6="摧毁皇家鹰巢塔", C7="阻止征调车队向圣廷交货", C8="突袭圣廷飞马圣厩", C9="摧毁古代黑石尖碑"
};
F.quoteJob <- function( k,h,bargain=false )
{
    local spec=this.JobTypes[k], d=this.D.Day;
    local j={ UID="", Key=k, Base=spec.Base, Rate=this.clockBonus(d), Advance=0, Final=0, Refund=0, Deposit=0, Due=0,
        Start=d, End=d+spec.Days, Skulls=d>=100?spec.Max:spec.Skulls, State="proposed", Battle="", Link="", Native=0, Employer=0,
        Home=h.UID, Owner=h.Owner, Epoch=h.Epoch, Crisis=this.D.Crises.Epoch, Honor=false, Ambush=false, Bid="", Dispatched=false,
        LastAsk=-1, Status="", Target=0, Percent=0, Award=0, Extra=0, Reason="", Stage=0, Progress=0, Pledge=0 };
    local pct=[0,0,15,20][j.Skulls];
    j.Advance=k=="C2" && bargain?1500:(this.wage(j)*pct+50)/100;
    return j;
};
F.nativeJob <- function( j )
{
    local m=::World.Contracts.getActiveContract();
    return m!=null && j!=null && m.getID()==j.Native && m.m.Flags.get("FH_Agreement")==j.UID?m:null;
};
F.jobText <- function( j )
{
    local v=this.D.Events[j.Link], text=this.Goals[j.Key];
    local p=this.entity(v.Target);
    if (p!=null) text+="。目标为"+p.getName()+"，相距 "+this.travelDist(p)+" 格";
    if (j.Status!="") text+="。"+j.Status;
    return text+"。第 "+j.End+" 天前完成。";
};
F.tagAgreement <- function( m,j )
{
    m.m.BulletpointsObjectives=[this.Goals[j.Key],this.D.Events[j.Link].TargetName+"　期限至第 "+j.End+" 天"];
    m.m.BulletpointsPayment=["总额 "+this.wage(j)+" 克朗，已预支 "+j.Advance+" 克朗"];
    m.m.Payment.Pool=this.wage(j)*1.0;
    m.m.Payment.Advance=j.Advance*1.0/m.m.Payment.Pool/::Const.Contracts.Settings.PaymentInAdvanceMult;
    m.m.Payment.Completion=this.expeditionPayment(j,100)*1.0/m.m.Payment.Pool/::Const.Contracts.Settings.PaymentOnCompletionMult;
    if (j.Status!="") m.m.BulletpointsObjectives.push(j.Status);
};
F.acceptJob <- function( k, h, bargain=false )
{
    local v=this.jobTarget(k,h);
    if (v==null) return null;
    local fac=this.jobFaction(k,h), site=h.Kind=="holy"?S.castleHere():this.site(h);
    if (fac==null || site==null || fac.getID()<=0) return null;
    local issued=this.D.Filed;
    if (k=="C2" && "C2" in issued && issued.C2.Epoch==this.D.Crises.Epoch) bargain=issued.C2.Bargain;
    local j=this.quoteJob(k,h,bargain), spec=this.JobTypes[k], api=::World.Contracts;
    local m=::new("scripts/contracts/contracts/"+spec.Script+"_contract");
    v.UID=this.next("task");v.Seed=::Math.rand(1,2147483000);
    if (!this.deployObjective(v)) return null;
    if (k=="C1")
    {
        local brood=M.newRecord("giant_spider",{Source="faction",FactoryGiven=true});
        brood.OwnershipState="wild";
        v.Unit=brood.UID;
        v.Creature <- M.pack(brood);
    }
    j.UID=this.next("agreement");
    j.State="active"; j.Link=v.UID; j.Target=v.Target; j.Employer=fac.getID();
    j.Issuer <- site.getID();
    v.Job=j.UID;
    this.D.Events[v.UID] <- v;
    this.D.Contracts[j.UID] <- j;
    this.D.ContractID=j.UID;
    m.setFaction(fac.getID());
    m.setHome(site);
    m.setOrigin(site);
    local roster=::World.getRoster(fac.getID());
    if (roster!=null && roster.getSize()>0) m.setEmployerID(roster.getAll()[0].getID());
    m.m.Flags.set("FH_Agreement",j.UID);
    m.m.Flags.set("FH_Skulls",j.Skulls);
    m.m.DifficultyMult=[0.0,0.8,1.0,1.25][j.Skulls];
    this.tagAgreement(m,j);
    api.addContract(m);
    j.Native=m.getID();
    api.setActiveContract(m);
    if (this.nativeJob(j)==null)
    {
        j.State="void"; this.D.ContractID=""; api.removeContract(m);
        if (k=="C3" && v.Cargo in this.D.Shipments) this.resolveShipment(this.D.Shipments[v.Cargo],"lost");
        return null;
    }
    this.linkTargets(v);
    if (k=="C2" && "C2" in issued) delete issued.C2;
    if (k=="C3") this.D.Shipments[v.Cargo].Agreement <- j.UID;
    if (k=="C7" || k=="C8") site.getFlags().set("FH_MilitaryOrder",j.UID);
    if (j.Advance>0) ::World.Assets.addMoney(j.Advance);
    m.start();
    this.notice("已接取《"+spec.Name+"》。"+this.jobText(j)+"预支 "+j.Advance+" 克朗。",j.UID);
    return j;
};
F.adjustEmployer <- function( j, amount, outcome )
{
    if (j.Home=="court")
    {
        local pair=outcome=="betray"?[-15,5]:outcome=="loss"?[-8,0]:[-8,0];
        if (amount>0) pair=j.Key=="C2"?[20,20]:j.Key=="C1"?[12,5]:j.Skulls>=3?[10,5]:[6,2];
        if (j.Honor && amount>0) pair[0]+=6;
        this.opinion(j.UID,outcome,pair);
    }
    else if (j.Home!="holy") this.relate(j.Employer,amount+(j.Honor && amount>0?6:0),this.JobTypes[j.Key].Name);
};
F.closeAgreement <- function( j, reason, pct=0, relation=0, manual=false, extra=0 )
{
    if (j==null || j.State!="active" || j.UID!=this.D.ContractID) return false;
    local w=::World.Assets, success=reason=="success" || reason=="partial", v=this.D.Events[j.Link], m=this.nativeJob(j);
    local penalty=reason=="cancel" || reason=="timeout" || reason=="loss" || reason=="betray";
    j.State=reason;
    j.Reason=reason;
    j.Percent=pct;
    j.Award=this.wage(j,pct);
    j.Final=this.expeditionPayment(j,pct);
    j.Extra=extra;
    j.Closed <- this.D.Day;
    this.D.ContractID="";
    v.Claimed=true;
    this.linkTargets(v,false);
    if (j.Bid!="" && j.Bid in this.D.Events) {this.D.Events[j.Bid].Claimed=true;this.D.Events[j.Bid].Closed=true;}
    if (j.Deposit>0) w.addMoney(j.Deposit);
    if (reason=="cancel" || reason=="timeout" || reason=="expired" && !j.Dispatched)
    {
        j.Refund=::Math.min(j.Advance,::Math.max(0,w.getMoney()));
        j.Due=j.Advance-j.Refund;
        if (j.Refund>0) w.addMoney(-j.Refund);
    }
    if (success && j.Ambush && j.Bid in this.D.Events && this.D.Events[j.Bid].Fought)
    {
        j.Extra+=800;
        S.changeReserve(10);
    }
    if (j.Final+j.Extra>0) w.addMoney(j.Final+j.Extra);
    if (penalty && relation==0) relation=reason=="betray"?-20:reason=="timeout"?-8:-5;
    if (relation!=0) this.adjustEmployer(j,relation,reason);
    if (j.Home=="holy")
    {
        local town=this.entity(j.Issuer);
        if (town!=null && town.getFlags().get("FH_MilitaryOrder")==j.UID) town.getFlags().remove("FH_MilitaryOrder");
    }
    if (j.Key=="C3" && v.Cargo in this.D.Shipments)
    {
        local sh=this.D.Shipments[v.Cargo];
        if (sh.State=="outbound" || sh.State=="returning") this.resolveShipment(sh,reason=="betray"?"captured":"lost");
    }
    if (j.Key=="C1" && "Creature" in v) v.Creature="";
    if (j.Key=="C9" && success && !this.on("UndeadHub")) this.D.History["Obelisk."+j.Crisis] <- { Day=this.D.Day, UID=j.UID };
    if (j.Key=="C2" && success) this.D.History["C2."+j.Crisis] <- { Day=this.D.Day, UID=j.UID };
    this.D.Filed["next."+j.Key+"."+j.Home] <- this.D.Day+(success?7:1);
    if (m!=null && !manual) ::World.Contracts.finishActiveContract(!success);
    local labels={success="履约",partial="提前结案",cancel="放弃",timeout="逾期",loss="战败",betray="违约",expired="目标失效",void="撤销"};
    local txt="《"+this.JobTypes[j.Key].Name+"》"+labels[reason]+"。预付 "+j.Advance+"，尾款 "+j.Final+"，另付 "+j.Extra+"，收回 "+j.Refund+" 克朗。";
    if (j.Due>0) txt+="仍欠 "+j.Due+" 克朗，将从后续收入收回。";
    this.notice(txt,j.UID);
    return true;
};
F.cancelAgreement <- function( id, cause="cancel", manual=false )
{
    if (!this.Enabled || id==null || !(id in this.D.Contracts)) return false;
    local j=this.D.Contracts[id];
    if (j.Battle!="" && this.D.Encounter!=null && this.D.Encounter.Job==id)
    {
        if (this.D.Encounter.Started) return false;
        local b=this.D.Encounter;
        this.D.Encounter=null;
        this.cancelUnspent(b);
    }
    return this.closeAgreement(j,cause,0,0,manual);
};
F.detachAgreement <- function( id )
{
    if (id==null || !(id in this.D.Contracts) || this.D.Contracts[id].State!="active") return;
    this.cancelAgreement(id,"expired",true);
};
F.cargoResult <- function( sh )
{
    // A normal delivery or loss can end the mission before the ten-day limit.
    if (sh.ShipmentID in this.D.Locks)
    {
        local id=this.D.Locks[sh.ShipmentID];
        if (id in this.D.Contacts && this.D.Contacts[id].Cargo==sh.ShipmentID) this.closeContact(id,false);
    }
    local j=this.jobActive();
    if (j==null || j.Battle!="") return;
    local v=this.D.Events[j.Link];
    if (v.Cargo!=sh.ShipmentID) return;
    if (j.Key=="G3" && sh.State=="delivered" && (j.Dispatched || this.travelDist(this.entity(sh.PartyUID in this.D.Parties?this.D.Parties[sh.PartyUID].ID:0))<=3))
        this.closeAgreement(j,"success",100,6);
    else if (j.Key=="C3" && sh.State=="delivered" && j.Progress==1)
    {
        local h=this.getHub(j.Home);
        h.Priority <- this.D.Day+7;
        this.closeAgreement(j,"success",100,15);
    }
    else this.closeAgreement(j,"expired");
};
F.jobState <- function( j,v )
{
    if (j==null || j.State!="active" || !this.on("CrisisLink") || !this.stillOwned(v,"Home") ||
        this.nativeJob(j)==null || j.Link!=v.UID || this.D.ContractID!=j.UID) return "expired";
    local k=j.Key, h=this.getHub(j.Home), t=this.entity(v.Target);
    if (this.D.Day>=j.End) return "timeout";
    if (h.Kind=="court" && (!this.courtAlive() || !this.signed())) return "expired";
    if (h.Kind=="holy" && (!S.isActive() || !this.holyAlive() || !S.isCastle(this.entity(j.Issuer)))) return "expired";
    if ((["C1","G2"].find(k)!=null || k=="C9" && !this.on("UndeadHub")) && !this.holyAlive()) return "expired";
    if (k=="C4" && this.D.Crises.Pivot) return "scattered";
    if (k=="C2" || k=="C4")
    {
        if (!this.courtAlive() || !this.isCrisis("greenskins") || j.Crisis!=this.D.Crises.Epoch || this.D.Crises.Pivot) return "expired";
    }
    if (k=="C9" && (!this.isCrisis("undead") || j.Crisis!=this.D.Crises.Epoch)) return "expired";
    if (k=="C6" && (!this.isCrisis("holy") || j.Crisis!=this.D.Crises.Epoch)) return "expired";
    if (v.Rival!="" && !this.stillOwned(v,"Rival")) return "expired";
    if (this.locked(v.Party,v.UID) || this.locked(v.Cargo,v.UID) || this.locked(v.Capture,v.UID)) return "expired";
    if (k=="C1" && !this.sameFacility(v)) return "expired";
    if (k=="C6" || k=="C8")
    {
        if (!this.sameFacility(v,this.getHub(v.Rival))) return k=="C6"?"other":"expired";
        if (this.locked(v.Child,v.UID)) return "expired";
    }
    if (k=="C5" && this.holderOf(v)==null)
    {
        if (!(v.Capture in this.D.Captured) || this.D.Captured[v.Capture].Outcome!="") return "expired";
        return t==null?"salvage":"expired";
    }
    if (k=="G5")
    {
        local q=this.entity(v.OtherID);
        if (q==null || q.getFaction()!=v.OtherFaction || ::World.FactionManager.isAllied(v.TargetFaction,v.OtherFaction)) return "expired";
    }
    if ((k=="C3" || k=="C7" || k=="G3") && !this.shipInMotion(v,k=="C7")) return "expired";
    if (k=="C9" && this.on("UndeadHub") && !this.managedObjective(v)) return "expired";
    if ((k=="C9" && !this.on("UndeadHub") || k=="C2") && (t==null || t.getFlags().get("FH_QuestID")!=v.Token)) return "expired";
    if (!this.sameEnemy(v)) return k=="G1" || k=="G2" || k=="C4"?"other":"expired";
    if ((k=="C4" || k=="G2") && (this.D.Parties[v.Party].Recall || this.D.Parties[v.Party].State!="outbound")) return "expired";
    return "";
};
F.expireContracts <- function( source="" )
{
    local j=this.jobActive();
    if (j==null || j.Battle!="") return false;
    local v=this.D.Events[j.Link], reason=this.jobState(j,v);
    if (source=="crisis" && ["C2","C4","C6","C9"].find(j.Key)!=null && reason=="") reason="expired";
    if (reason=="") return false;
    if (reason=="expired" && j.Key=="C8" && v.Child!="")
    {
        local rival=this.getHub(v.Rival), a=rival==null?null:this.findChild(rival,v.Child);
        if (a!=null && a.Damage>v.Damage && a.ID==v.FacilityID) return this.closeAgreement(j,"partial",25);
    }
    if (reason=="scattered") return this.closeAgreement(j,"partial",60);
    if (reason=="salvage")
    {
        this.D.Captured[v.Capture].Outcome="salvaged";
        return this.closeAgreement(j,"partial",50);
    }
    if (reason=="other" || reason=="expired" && j.Key=="C2" && j.Dispatched) return this.closeAgreement(j,"partial",50);
    return this.closeAgreement(j,reason);
};
F.contractLink <- function( k )
{
    if (k=="C10") return this.biddingLink();
    local j=this.jobActive();
    if (j==null || j.Key!=k || !(j.Link in this.D.Events)) return null;
    local v=this.D.Events[j.Link];
    return this.checkContractLink(v)?v:null;
};
F.checkContractLink <- function( v )
{
    if (v.Key=="C10") return this.validBid(v);
    local j=this.jobActive();
    if (j==null || j.UID!=v.Job || j.Battle!="" || v.Claimed || this.jobState(j,v)!="") return false;
    local p=this.entity(v.Target);
    return p!=null && this.travelDist(p)<=3 && (!p.isParty() || !p.isInCombat());
};
F.routeJob <- function( j )
{
    if (j==null || j.Battle!="" || this.D.Encounter!=null || this.expireContracts()) return false;
    local v=this.D.Events[j.Link], p=this.entity(v.Target);
    if (p==null || this.travelDist(p)>3 || !this.checkContractLink(v)) return false;
    j.Dispatched=true;
    if (j.Key=="G3") { j.Progress+=1; return true; }
    if ("askBid" in this && this.askBid(j,v)) return true;
    if (j.Key.slice(0,1)=="C") return this.triggerEvent(j.Key);
    if ("openDirective" in this) return this.openDirective(j,v);
    return false;
};
F.lastJobCheck <- -1;
F.Hooks.Update.push(function()
{
    if (F.IsPreSim || F.Creating || F.Loading || ::Tactical.isActive() || F.D.Encounter!=null) return;
    local frame=::Time.getFrame();
    if (frame>=F.lastJobCheck && frame-F.lastJobCheck<15) return;
    F.lastJobCheck=frame;
    if (!F.on("CrisisLink")) return;
    F.ensureOverseer();
    foreach (j in F.D.Contracts)
    {
        if (j.Due<=0) continue;
        local n=::Math.min(::World.Assets.getMoney(),j.Due);
        if (n<=0) break;
        ::World.Assets.addMoney(-n);
        j.Due-=n; j.Refund+=n;
    }
    local j=F.jobActive();
    if (j==null || F.expireContracts() || j.Battle!="" || !S.canOpenManualEvent()) return;
    local hour=F.D.Day*24+::World.getTime().Hours;
    if (j.LastAsk==hour || j.Progress==1 && j.Key=="C3") return;
    local v=F.D.Events[j.Link], dist=F.travelDist(F.entity(v.Target));
    if (dist>3) return;
    if (F.routeJob(j)) j.LastAsk=hour;
});
F.Hooks.Rebind.push(function()
{
    F.lastJobCheck=-1;
    local j=F.jobActive();
    if (j!=null && j.Link in F.D.Events) F.linkTargets(F.D.Events[j.Link]);
});
