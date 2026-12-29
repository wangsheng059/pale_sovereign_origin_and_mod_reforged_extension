local S=::PaleSovereign,F=S.FH,M=S.Mounts;
F.lightRiders <- function()
{
    local result=[];
    foreach (a in ::World.getPlayerRoster().getAll())
    {
        if (a==null || !a.isAlive() || a.getPlaceInFormation()>17) continue;
        local r=M.getBoundRecord(a);
        if (r==null || !r.Rides || r.Dur<=0 || !(r.Mount in M.Mounts)) continue;
        if (S.Flight.isFlyingMount(r.Mount) || M.getWeight(a)<=30) result.push(a);
    }
    return result;
};
F.patrolTarget <- function( v, k )
{
    local target=this.entity(v.FacilityID);
    if (!this.holyAlive() || target==null) return null;
    foreach (g in this.D.Parties)
    {
        if (g.Source!="holy" || g.Recall || g.PatrolRole!="" || this.locked(g.UID,v.UID) || g.Cargo!="") continue;
        local p=this.liveGroup(g.UID);
        if (p==null || p.isInCombat() || p.getTile().getDistanceTo(target.getTile())>8) continue;
        foreach (u in g.Members)
            if (u.Alive && u.Role==k) return g;
    }
    return null;
};
F.jobChoiceBlock <- function( v, choice )
{
    if (!this.checkContractLink(v)) return "hidden";
    local k=v.Key, h=this.getHub(v.Home), target=this.getHub(v.Rival), a=this.findChild(target,v.Child);
    if (k=="C10") return this.bidBlock(v,choice);
    if (k=="C3" && choice==2 && !S.isActive() || k=="C5" && choice==2 && !S.isActive() ||
        k=="C9" && choice==1 && !S.isActive() || k=="C8" && choice==1 && !this.signed()) return "hidden";
    if (k=="C2" && choice==0 && ::World.getPlayerRoster().getSize()>=::World.Assets.getBrothersMax()) return "名册已满，无法接应驯蝠手。";
    if (k=="C3" && choice==2 && !this.courtAlive()) return "hidden";
    if (k=="C6" && choice==1 && this.patrolTarget(v,"templar")==null) return "hidden";
    if (k=="C7" && choice==1 && this.lightRiders().len()==0) return "阵中没有能出战的飞行骑兵或轻骑。";
    local count=k=="C8" && choice==0?2:k=="C6" && choice==1?1:0;
    if (count>0 && this.raidQuote(target,a,count,v.UID)==null) return "剩余的坐骑与遗骨不足，无法保证交付。";
    if (this.D.Encounter!=null) return "请先完成当前战斗。";
    return "";
};
F.partitionTide <- function( v,b,p )
{
    local g=this.D.Parties[v.Party], n=0;
    foreach (u in g.Members) if (u.Alive && !u.Boss) ++n;
    if (n<4) return false;
    b.OriginalTide <- n;
    b.TideGoal <- (n+3)/4;
    local spiders=0;
    foreach (u in g.Members) if (u.Alive && u.Role=="spider") ++spiders;
    if (spiders==0 || !this.takeCompany(b,p,::Const.Faction.Enemy,::Math.min(2,spiders),["spider"])) return false;
    local left=b.TideGoal-b.Units.len();
    if (left>0) this.takeCompany(b,p,::Const.Faction.Enemy,left,["rider","skirmisher","ambusher","overseer"]);
    return b.Units.len()>0;
};
F.tideLoss <- function( v,b )
{
    if (!(v.Party in this.D.Parties) || !("TideGoal" in b)) return;
    local g=this.D.Parties[v.Party], p=this.liveGroup(v.Party);
    if (p==null) return;
    local n=0;
    foreach (u in g.Members) if (u.Alive && !u.Boss) ++n;
    local difference=b.TideGoal-(b.OriginalTide-n);
    foreach (u in g.Members)
    {
        if (difference<=0) break;
        if (!u.Alive || u.Boss) continue;
        u.Alive=false;u.InService=false;
        this.refundMount(u,true);
        --difference;
    }
    this.writeTroops(g,p);
    g.Power=this.formationPower(g.Members);
};
F.jobBattle <- function( v,b )
{
    local j=this.jobActive();
    if (j==null || j.UID!=v.Job || j.State!="active") return false;
    local k=v.Key, option=b.Choice, h=this.getHub(v.Home), other=this.getHub(v.Rival), a=this.findChild(other,v.Child);
    local holy=this.getHub("holy"), court=this.getHub("court"), p=this.entity(v.Target);
    local enemy=::Const.Faction.Enemy, ally=::Const.Faction.PlayerAnimals;
    if (j.Ambush)
    {
        local t=::World.getTileSquare(j.AtX,j.AtY);
        if (!this.forest(t) || !this.land(t)) return false;
        b.AtX <- j.AtX; b.AtY <- j.AtY;
    }
    switch (k)
    {
        case "G1": case "G2": case "G4":
            b.Scene="hunt";
            return this.takeCompany(b,p,enemy);
        case "G5":
            b.ThreeWay=true;
            return this.takeCompany(b,p,v.TargetFaction) && this.takeCompany(b,this.entity(v.OtherID),v.OtherFaction);
        case "G6":
            b.Night=true;
            return this.addSide(b,h,enemy,[["skirmisher",4],["overseer",2],["ambusher",3],["shaman",1]]);
        case "C1":
        {
            b.Scene="hunt";
            if (option==1) { b.Armor=40; b.Percent=50; }
            if (option==0 && !this.addSide(b,holy,enemy,[["hunter",3],["oath",2],["priest",1]])) return false;
            if (!this.addFree(b,"WildGiantSpider",1,enemy,"暗洞蛛母")) return false;
            local mother=b.Units[b.Units.len()-1];
            mother.UID=v.Unit;
            if (option==0) mother.Wave <- 2;
            return option==0 || this.addFree(b,"Spider",2,enemy);
        }
        case "C2":
            b.Night=option==0;
            return this.takeCompany(b,p,enemy);
        case "C3":
        {
            b.Night=true;
            b.ThreeWay=option==2;
            if (!this.takeCompany(b,p,option==2?h.Owner:ally,0,null,option!=2)) return false;
            if (!this.addSide(b,court,option==2?court.Owner:enemy,[["bat_rider",3,"cave_bat"],["ambusher",2]])) return false;
            return this.addSide(b,other,option==2?other.Owner:enemy,[["knight",2,"knight_warhorse"],["squire",2]]);
        }
        case "C4": return this.partitionTide(v,b,p);
        case "C5":
        {
            local undead=this.factionOf(["Undead","AncientDead"]);
            if (undead==null) return false;
            b.ThreeWay=option==1;
            if (option==1) { b.Percent=70;b.Armor=70; }
            return this.takeCompany(b,p,option==0?ally:v.TargetFaction,0,null,option==0) &&
                (option==2 || this.addFree(b,"SkeletonHeavy",7,option==0?enemy:undead.getID()) &&
                this.addFree(b,"SkeletonPriest",1,option==0?enemy:undead.getID()));
        }
        case "C6":
        {
            b.Night=true; b.Scene="aerie";
            if (option==1)
            {
                local g=this.patrolTarget(v,"templar");
                if (g==null || !this.pledgeRaid(v,other,a,1) || !this.takeCompany(b,this.liveGroup(g.UID),enemy)) return false;
                this.D.Locks[g.UID] <- v.UID;
                v.Guard=g.UID;
            }
            return this.facilityDefense(b,other,a);
        }
        case "C7":
            if (option==1) return this.lightRiders().len()>0 && this.takeCompany(b,p,enemy,3);
            return this.takeCompany(b,p,enemy) && this.addSide(b,holy,enemy,[["templar",2,"sanctum_pegasus"],["oath",3],["hunter",2],["priest",1]]);
        case "C8":
        {
            b.Night=true; b.Scene="aerie";
            if (!this.pledgeRaid(v,holy,a,2) || !this.facilityDefense(b,holy,a)) return false;
            local offset=b.Units.len();
            if (!this.addSide(b,holy,enemy,[["templar",3],["monk",2],["priest",1]])) return false;
            for (local i=offset;i<b.Units.len();++i) b.Units[i].Wave <- 10;
            b.Holds[b.Holds.len()-1].Wave <- 10;
            return true;
        }
        case "C9":
        {
            if (this.on("UndeadHub"))
            {
                if (!this.managedObjective(v)) return false;
                local aided=this.holyAlive() && this.on("CrusaderLink") && this.freshHome(holy);
                if (aided && this.addSide(b,holy,S.isActive()?holy.Owner:ally,[["templar",3],["oath",2],["priest",1]],!S.isActive()))
                    b.ThreeWay=S.isActive();
                return this.frontierGuards(b,this.getHub(this.obelisk(v.Token).Source),{Index=0},b.ThreeWay?v.OtherFaction:enemy);
            }
            b.ThreeWay=option==1;
            local faction=option==0?enemy:v.OtherFaction;
            return this.addFree(b,"RF_SkeletonLegatus",1,faction) && this.addFree(b,"SkeletonPriest",1,faction) &&
                this.addFree(b,"SkeletonHeavy",8,faction) &&
                this.addSide(b,holy,option==0?ally:holy.Owner,[["templar",3],["oath",2],["priest",1]],option==0);
        }
    }
    return false;
};
F.handoverBrood <- function( j,v,keep )
{
    if (!("Creature" in v) || v.Creature=="") return false;
    local rec=M.unpack(v.Creature);
    if (rec==null || rec.UID!=v.Unit || rec.Mount!="giant_spider") return false;
    if (keep)
    {
        rec.Dur=::Math.max(1,rec.DurMax*30/100);
        rec.OwnershipState="saddled";
        if (!this.packMountPrize(j.UID+".mother",rec)) return false;
    }
    v.Creature="";
    this.D.History["Brood."+v.Unit] <- { Job=j.UID, Kept=keep, Day=this.D.Day };
    return true;
};
F.jobChoice <- function( v, option )
{
    if (v.Key=="C10") return this.bidChoice(v,option);
    if (this.jobChoiceBlock(v,option)!="") return this.storyGone(v.Key);
    local j=this.jobActive(), k=v.Key,h=this.getHub(v.Home);
    j.Dispatched=true;
    if (k=="C1" && option==2)
    {
        if (!this.handoverBrood(j,v,true)) return this.storyGone(k);
        this.postItem(v,"silk","misc/spider_silk_item",2);
        this.closeAgreement(j,"betray");
        return "暗洞蛛母已上鞍，当前耐久为上限的 30%。带回两份蛛丝，王庭信用度下降 15 点。";
    }
    if (k=="C3" && option==1)
    {
        this.relate(v.RivalOwner,12,"截走皇家飞马幼驹");
        this.closeAgreement(j,"betray",0,-20,false,3800);
        local owner=::World.FactionManager.getFaction(v.HomeOwner);
        if (owner!=null && owner.isAlliedWithPlayer()) owner.setPlayerRelation(0.0);
        return "买办接过缰绳，付清 3,800 克朗。原雇主已经下令缉捕战团。";
    }
    if (k=="C4" && option==1)
    {
        this.closeAgreement(j,"partial",40);
        return "战团撤回主堡。地精潮仍按原兵力前进，雇主照约支付四成酬劳。";
    }
    if (k=="C8" && option==1)
    {
        h.PoisonUntil <- this.D.Day+10;
        this.closeAgreement(j,"success",100);
        return "十天内，圣教军讨伐团的坐骑开战耐久上限降低 25%。";
    }
    if (!this.prepareAction(v,option))
    {
        this.linkTargets(v);
        return "当前兵力或补给不足，无法发起战斗。请在军情中重试。";
    }
    v.Claimed=true;
    return "";
};
F.tamerReward <- function( j )
{
    if (j.UID+".tamer" in this.D.Rewards) return false;
    if (::World.getPlayerRoster().getSize()>=::World.Assets.getBrothersMax()) return false;
    local def=this.Hires.goblin_bat_tamer, gear=["armor/fh_"+def.Armor,"helmets/fh_goblin_cap"];
    gear.extend(def.Gear);
    local bro=S.spawnBrother("goblin_bat_tamer_background",gear,-1,false,null,true);
    if (bro==null) return false;
    this.fitGoblin(bro,"goblin_bat_tamer",true);
    S.castleTrain(bro,::Math.max(0,3-bro.getLevel()));
    ::World.Assets.updateFormation(true);
    local entry=this.prize(j.UID+".tamer","recruit");
    entry.State="delivered";entry.Person <- bro.getID();
    return true;
};
F.incrementCrisis <- function( j, key, pct )
{
    local stamp="CrisisMilestone."+j.Crisis+"."+j.Key;
    if (!this.isCrisis(key) || j.Crisis!=this.D.Crises.Epoch || stamp in this.D.History) return false;
    local fm=::World.FactionManager, ge=fm.getGreaterEvil();
    if (ge.Phase!=::Const.World.GreaterEvilPhase.Live || this.crisisName(ge.Type)!=key) return false;
    local value=::Math.maxf(0.0,ge.Strength*pct*0.01);
    this.D.History[stamp] <- { Day=this.D.Day, Paid=value, Job=j.UID };
    if (value>0) fm.addGreaterEvilStrength(-value);
    return true;
};
F.finishJobBattle <- function( v,b,result )
{
    local j=this.jobActive();
    if (j==null || j.UID!=v.Job || j.Battle!=b.UID || j.Link!=v.UID) return false;
    if (result!="victory") return this.closeAgreement(j,result=="void"?"void":"loss");
    if (!this.stillOwned(v,"Home") || v.Rival!="" && !this.stillOwned(v,"Rival")) return this.closeAgreement(j,"expired");
    local k=v.Key,h=this.getHub(v.Home), other=this.getHub(v.Rival), o=b.Choice;
    local pct=100, extra=0, relation=6;
    switch (k)
    {
        case "G1": case "G2": case "G5":
            if (b.Deaths.len()==0) return this.closeAgreement(j,"loss");
            break;
        case "G4":
            if (!("CapturedBat" in b)) return this.closeAgreement(j,"loss");
            this.D.History["Bat."+b.CapturedBat] <- { Day=this.D.Day, Job=j.UID };
            this.credit(h,"BatBrood",20,"Delivered");
            break;
        case "G6":
        {
            local choices=["bat","spider","wolf"].filter(@(_,key) key!=F.D.Court.Faction);
            this.D.Court.Faction=choices[o%choices.len()];
            this.D.Court.Coup <- this.D.Day+30;
            this.refreshCourtFlags();
            break;
        }
        case "C1":
            if (!(v.Unit in b.Entered) || !(v.Unit in b.Deaths) || !this.handoverBrood(j,v,false)) return this.closeAgreement(j,"loss");
            if (o==1) {pct=70;relation=0;}
            else
            {
                this.credit(h,"SpiderBrood",80,"Delivered");
                this.postItem(v,"holy","weapons/pale_crusader_mace");
            }
            break;
        case "C2":
            if (!this.isCrisis("greenskins") || v.Epoch!=this.D.Crises.Epoch || !this.signed()) return this.closeAgreement(j,"partial",50);
            if (o==0)
            {
                if (!this.tamerReward(j)) this.D.Filed["tamer."+j.UID] <- j.UID;
            }
            else
            {
                this.postItem(v,"scale","misc/wyvern_scales_item");
                this.opinion(j.UID+".direct","battle",[0,12]);
            }
            this.atomicGoblinCrisisPivot("coup");
            break;
        case "C3":
        {
            if (!this.shipInMotion(v)) return this.closeAgreement(j,"expired");
            if (o==2)
            {
                this.relate(other.Owner,-20,"幼驹车队全军覆没");
                this.mountPrize(j.UID+".foal","pegasus");
                S.changeReserve(12);
                return this.closeAgreement(j,"betray");
            }
            j.Progress=1; j.Battle=""; j.Status="伏兵已退，待铁笼马车进城交货";
            this.tagAgreement(this.nativeJob(j),j);
            ::World.Contracts.updateActiveContract();
            this.notice("守住了铁笼马车。跟随它进城领取尾款。",j.UID);
            this.D.Locks[v.Cargo] <- v.UID;
            return true;
        }
        case "C4":
            this.tideLoss(v,b); pct=160; relation=18; break;
        case "C5":
        {
            local rec=this.D.Captured[v.Capture];
            if (rec.Outcome!="" || rec.Powder<80) return this.closeAgreement(j,"expired");
            rec.Outcome=o==2?"stolen":o==1?"half":"returned";
            if (o==2)
            {
                this.postItem(v,"fire","tools/fire_bomb_item",3);
                this.postItem(v,"salt","trade/salt_item",2);
                this.mountPrize(j.UID+".serpent","serpent_mount");
                S.changeReserve(10);
                return this.closeAgreement(j,"betray");
            }
            rec.Unloaded <- this.credit(h,"AlchemyPowder",o==1?40:80,"Delivered");
            if (o==1)
            {
                this.postItem(v,"ancient","loot/ancient_gold_coins_item");
                this.postItem(v,"nomad","loot/silver_bowl_item");
            }
            break;
        }
        case "C6":
        {
            if (!this.sameFacility(v,other)) return this.closeAgreement(j,"partial",50);
            if (o==1)
            {
                if (!this.claimRaid(v,["sanctum_pegasus"])) return this.closeAgreement(j,"void");
                this.postItem(v,"holy","weapons/pale_crusader_sword");
                extra=1500;
            }
            else
            {
                local a=this.findChild(other,v.Child);
                if (!this.damageManagedFacility(a.UID,"player")) return this.closeAgreement(j,"partial",50);
                this.raidPrize(other,a,true);
            }
            this.relate(other.Owner,-20,"夜袭皇家鹰巢塔");
            this.incrementCrisis(j,"holy",5);
            break;
        }
        case "C7":
        {
            if (!this.shipInMotion(v,true) || !this.resolveShipment(this.D.Shipments[v.Cargo],"captured")) return this.closeAgreement(j,"expired");
            if (o==1) this.mountPrize(j.UID+".levy","sanctum_pegasus");
            else
            {
                this.postItem(v,"holy","weapons/pale_crusader_mace");
                S.changeReserve(12);
                this.D.Filed["prisoner."+j.UID] <- j.UID;
                this.notice("线人已经脱险。可在冥府军令中选择接纳一名获救者，或换取一处藏宝营地的方位。",j.UID);
            }
            break;
        }
        case "C8":
        {
            if (!this.claimRaid(v,["sanctum_pegasus","sanctum_pegasus"])) return this.closeAgreement(j,"void");
            local a=this.findChild(h,v.Child);
            a.FixedDays <- 15;
            local armor=M.newArmorRecord("blessed_barding",{Source="faction"});
            M.storeRecord(armor,true);
            break;
        }
        case "C9":
        {
            if (!this.isCrisis("undead") || v.Epoch!=this.D.Crises.Epoch) return this.closeAgreement(j,"expired");
            if (this.on("UndeadHub"))
            {
                if (!this.managedObjective(v) || !this.raidObelisk(v.Token)) return this.closeAgreement(j,"expired");
                pct=0;relation=0;
                break;
            }
            local loc=this.entity(v.Target);
            if (loc==null || loc.getFlags().get("FH_QuestID")!=v.Token) return this.closeAgreement(j,"expired");
            loc.die();
            if (o==0) {this.incrementCrisis(j,"undead",20);relation=25;}
            else
            {
                if (this.fixedPrize("ObeliskCore."+v.Epoch,"misc/pale_jade_item",2,true)) S.changeReserve(18);
                relation=0; pct=0;
            }
            break;
        }
    }
    return this.closeAgreement(j,"success",pct,relation,false,extra);
};
F.captureDestination <- function( user,target )
{
    if (!this.Enabled || this.D.Encounter==null || this.D.Encounter.Key!="G4" || user==null || target==null || ::MSU.isNull(target)) return null;
    local b=this.D.Encounter,id=target.getFlags().get("FH_TaskUnit");
    if (id==null || !(id in b.Entered) || target.getID()!=b.Entered[id] || "CapturedBat" in b) return null;
    foreach (u in b.Units)
        if (u.UID==id && "Script" in u && u.Script.find("vampiric_bat")!=null)
            return { Battle=b.UID, Target=target.getID(), Unit=id, User=user };
    return null;
};
F.onQuestCapture <- function( target,reason,proof )
{
    if (!this.Enabled || this.D.Encounter==null || proof==null) return false;
    local b=this.D.Encounter;
    if (b.Key!="G4" || b.UID!=proof.Battle || "CapturedBat" in b || !(proof.Unit in b.Entered) || b.Entered[proof.Unit]!=proof.Target) return false;
    // Hand in exactly the new live catch. Never consume an older pet of the same species.
    local gear=proof.User.getItems(), stash=::World.Assets.getStash(), slot=::Const.ItemSlot.Accessory;
    if (!("Item" in proof) || proof.Item==null || target==null || target.getID()!=proof.Target) return false;
    local prize=proof.Item;
    if (gear.getItemAtSlot(slot)==prize)
    {
        gear.unequip(prize);
        if (gear.getItemAtSlot(slot)==prize) return false;
    }
    else if (stash.getItems().find(prize)==null) return false;
    if (stash.getItems().find(prize)!=null) stash.remove(prize);
    if (stash.getItems().find(prize)!=null) return false;
    ++::AC.Claims.Report.Handed;
    b.CapturedBat <- proof.Unit;
    b.CaptureMethod <- reason;
    b.Deaths[proof.Unit] <- true;
    ::Tactical.EventLog.log("捕获的吸血巨蝠已交给王庭驯兽手。");
    return true;
};
F.releaseMother <- function( b )
{
    if (b==null || b.Key!="C1" || b.Choice!=0 || b.Stage!="running" || "Released" in b ||
        ::Tactical.Entities.getInstancesOfFaction(::Const.Faction.Player).len()==0) return false;
    foreach (u in b.Units)
    {
        if ("Fixed" in u || !(u.UID in b.Entered)) continue;
        local a=::Tactical.getEntityByID(b.Entered[u.UID]);
        if (a!=null && !::MSU.isNull(a) && a.isAlive() && !a.isDying() && a.isPlacedOnMap()) return false;
    }
    local cells=this.edgeSlots(true);
    if (cells.len()==0) return false;
    b.Released <- true;
    foreach (u in b.Units)
    {
        if (!("Wave" in u) || u.Wave!=2) continue;
        local tile=cells[0], t=this.storyUnit(b,u);
        local a=::Tactical.spawnEntity(t.Script,tile.Coords.X,tile.Coords.Y);
        if (a==null || ::MSU.isNull(a)) {delete b.Released;return false;}
        ::Tactical.Entities.setupEntity(a,t);
        a.getSkills().onCombatStarted();
        a.setActionPoints(0);
        a.setDirty(true);
        return true;
    }
    return false;
};
F.poisonColumn <- function( a )
{
    local h=this.getHub("holy");
    if (h==null || !("PoisonUntil" in h) || h.PoisonUntil<=this.D.Day || !M.isMounted(a)) return;
    local p=::Tactical.State.getStrategicProperties();
    if (p==null || this.Active!=null || "FH_Encounter" in p || a.getFaction()!=h.Original) return;
    if (a.getFlags().has("FH_Poisoned")) return;
    local r=M.getState(a).Record;
    if (r==null) return;
    a.getFlags().set("FH_Poisoned",true);
    r.Dur=::Math.min(r.Dur,r.DurMax*75/100);
};
F.claimPrisoner <- function( id, choice )
{
    local key="prisoner."+id;
    if (!S.isActive() || !(key in this.D.Filed) || !(id in this.D.Contracts) || this.D.Contracts[id].State!="success") return false;
    if (choice==2)
    {
        local dest=this.nearestTreasure();
        if (dest==null) return false;
        dest.setDiscovered(true);
        this.trackParty(dest,id,"线人提供的藏宝营地");
        this.notice("线人在地图上圈出了"+dest.getName()+"。",id);
    }
    else
    {
        if (choice<0 || choice>1 || ::World.getPlayerRoster().getSize()>=::World.Assets.getBrothersMax()) return false;
        local bro=S.spawnBrother(choice==0?"apprentice_background":"graverobber_background",[],-1,false);
        if (bro==null) return false;
        if (choice==0) bro.getFlags().set("FH_NecromancerApprentice",true);
        ::World.Assets.updateFormation(true);
    }
    delete this.D.Filed[key];
    return true;
};
