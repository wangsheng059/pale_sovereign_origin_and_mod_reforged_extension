local H=::HumanSlaveCapture;
H.trialCount <- function()
{
    if (!this.isPale()) return 8;
    return this.countCaptives()<5 && ::PaleSovereign.get("Reserve")>=10?4:5;
};
H.trialName <- function() {return this.isPale()?"冥府献祭坑":"战团地下死斗";};
H.trialTerms <- function()
{
    return this.isPale()?"五名俘虏，或四名俘虏和十份防腐尸骸。每十二天可举行一次。":"八名俘虏。每二十天可举行一次。";
};
H.prepareFoot <- function(players,id)
{
    if (!("NorthMod" in ::getroottable()) || !("beginFoot" in ::NorthMod)) return false;
    foreach (a in players) if (!this.isHumanCandidate(a,true) || !::NorthMod.duelSafe(a)) return false;
    foreach (a in players) if (!::NorthMod.beginFoot(a,id)) {::NorthMod.endFoot();return false;}
    return true;
};
H.finishFoot <- function()
{
    if ("NorthMod" in ::getroottable() && "endFoot" in ::NorthMod) ::NorthMod.endFoot();
};
H.trialCommit <- function()
{
    local t=this.Trial;
    if (!t.Active || "FrontPaid" in t && t.FrontPaid) return;
    t.FrontPaid <- true;t.FrontKills <- 0;
    if (t.Items.len()==4 && this.isPale()) ::PaleSovereign.changeReserve(-10);
    ::World.Flags.set("HSC.Pit.Next",this.getDayCount()+(this.isPale()?12:20));
};
H.trialRecovery <- function(win)
{
    local t=this.Trial;
    this.finishFoot();
    if (!("FrontPaid" in t) || !t.FrontPaid) return;
    t.FrontPaid=false;
    if (win && this.isPale())
    {
        ::PaleSovereign.changeReserve(::Math.min(t.FrontKills,t.Items.len()));
        if (::Math.rand(1,100)<=25) ::PaleSovereign.pendingItem("misc/pale_jade_item",1);
    }
};
H.assignOriginKit <- function(actor,def)
{
    if (actor==null || def==null) return;
    local flags=actor.getFlags(), f=this.front();
    flags.set("FH_NoCapture",true);flags.set("FH_NoSoul",true);
    flags.set("FH_NoCredit",true);flags.set("PaleNoResurrection",true);
    if (!("Item" in def) || def.Item==null) return;
    flags.set("HSC_PitVictim",true);
    local k=this.captiveField(def.Item,"origin_faction"), script=this.captiveField(def.Item,"origin_script");
    if (f==null || k=="") return;
    local kit={north="weapons/arming_sword",south="weapons/scimitar",barbarian="weapons/barbarians/crude_axe",holy="weapons/warhammer"};
    if (!(k in kit)) return;
    local path=script=="rr_barbarian_ironbreaker"?"weapons/barbarians/skull_hammer":kit[k];
    local hand=actor.getItems().getItemAtSlot(::Const.ItemSlot.Mainhand);
    if (hand!=null) actor.getItems().unequip(hand);
    f.give(actor,path);
    if (def.Champion && k=="barbarian") f.giveSkill(actor,"perks/perk_adrenaline");
    if (def.Champion && k=="holy") f.giveSkill(actor,"perks/perk_berserk");
    actor.getSkills().update();
};
H.revengeParty <- function(bro=null)
{
    local origin="", mother="", captives=this.getChampionCaptives(), f=this.front();
    if (bro!=null && this.isChampionBro(bro))
    {
        local flags=bro.getFlags();
        if (flags.has("HSC__origin_faction")) origin=flags.get("HSC__origin_faction");
        if (flags.has("HSC__origin_house")) mother=flags.get("HSC__origin_house");
    }
    if (origin=="" && captives.len())
    {
        origin=this.captiveField(captives[0],"origin_faction");mother=this.captiveField(captives[0],"origin_house");
    }
    return this.originAvengers(origin,mother);
};
H.originAvengers <- function(origin,mother="")
{
    local f=this.front(), defs=[], entities=[], h=null, labels={north="贵族巡边快队",south="沙海追袭队",barbarian="寒岭鹰狼猎队",holy="圣廷猎巫快队"};
    if (f!=null && origin in labels)
    {
        if (origin=="holy" || origin=="barbarian") h=f.getHub(origin);
        else foreach (candidate in f.hubs()) if (candidate.Kind==origin && mother!="" && candidate.Owner.tostring()==mother)
        {h=candidate;break;}
        if (h!=null && !f.freshHome(h)) h=null;
    }
    if (h!=null)
    {
        local plan=origin=="barbarian"?[["eagle_rider",2,"frost_eagle_mount"],["wolf_marauder",3,"tamed_direwolf"],["ironbreaker",2],["chosen",2]]:
            origin=="holy"?[["hunter",3],["templar",2,"sanctum_pegasus"],["monk",3],["priest",1]]:
            origin=="north"?[["scout",3,"pegasus"],["knight",2,"knight_warhorse"],["foot",4]]:
            [["eagle",3,"desert_eagle"],["assassin",2],["conscript",4]];
        local token=f.next("revenge"), members=[];
        foreach (row in plan) for (local n=0;n<row[1];++n)
        {
            local role=row[0] in f.Troop[origin]?row[0]:f.supplyRole[origin], mount=row.len()>2?row[2]:"";
            if (mount!="" && (!(mount in ::PaleSovereign.Mounts.Mounts) || !::PaleSovereign.Mounts.Enemies.isEnemyMountsEnabled()
                || ::PaleSovereign.Flight.isFlyingMount(mount) && !::PaleSovereign.Flight.isEnabled() || !f.supplied(h,f.beastPool(h,mount)))) mount="";
            members.push(f.unit(h,role,mount,members.len()==0));
        }
        local cost=f.listCost(members,h);
        if (cost!=null && f.reserve(h,token,cost))
        {
            foreach (u in members)
            {
                local t=f.troop(h,u,::Const.Faction.Enemy);
                if (t==null) continue;
                t.Faction <- ::Const.Faction.Enemy;
                t.Party <- null;
                entities.push(t);
            }
            if (entities.len()) return {Entities=entities,Defs=defs,Hold=token,Home=h.UID};
            f.cancel(h,token);
        }
    }
    local troops=origin=="barbarian"?["BarbarianChampion","BarbarianMarauder"]:origin=="south"?["Assassin","Conscript"]:
        origin=="holy"?["PaleCrusaderHunter","PaleCrusaderTemplar","Mercenary"]:origin=="north"?["Knight","NobleFootman"]:["Mercenary","BanditRaider"];
    for (local i=0;i<8;++i)
    {
        local unit=this.createEliteEnemy([troops[i%troops.len()],"Mercenary","BanditRaider"],i,i==0,"sellsword_background",origin in labels?labels[origin]:"受雇追兵",defs);
        if (unit!=null) entities.push(unit);
    }
    return {Entities=entities,Defs=defs,Hold="",Home=""};
};
H.launchRevenge <- function(event,party,combat,victory="Victory",defeat="Defeat",players=null)
{
    if (party==null || !party.Entities.len()) return false;
    local f=this.front();
    foreach (unit in party.Entities)
    {
        local orig="Callback" in unit?unit.Callback:null;
        unit.Callback <- function(a,tag)
        {
            if (orig!=null) orig(a,tag);
            foreach (flag in ["FH_NoCapture","NoCapture","FH_NoSoul","FH_NoCredit","PaleNoResurrection"]) a.getFlags().set(flag,true);
        };
    }
    event.registerToShowAfterCombat(victory,defeat);
    local ok=this.startEventCombat({CombatID=combat,Entities=party.Entities,Defs=party.Defs,ProhibitLoot=false,
        ProhibitFlee=false,NoCapture=true,Players=players});
    if (party.Hold!="" && f!=null)
    {
        local h=f.getHub(party.Home);
        if (ok) f.commit(h,party.Hold,null,combat);else f.cancel(h,party.Hold);
    }
    return ok;
};
H.inspectionSite <- function()
{
    local f=this.front(), s=this.getTown();
    if (s!=null && !::MSU.isNull(s) && s.isAlive()) return s;
    if (f==null) return null;
    foreach (h in f.hubs())
    {
        local p=f.site(h);
        if (p!=null && f.travelDist(p)<=1 && (h.Route=="necropolis" || h.Kind=="barbarian" && f.northService(p,15))) return p;
    }
    if (f.on("BarbarianHub"))
    {
        local fac=f.factionOf(["Barbarians"]);
        if (fac!=null) foreach (p in fac.getSettlements()) if (f.northService(p,15)) return p;
    }
    return null;
};
H.inspection <- function(s)
{
    if (s==null || ::MSU.isNull(s) || !s.isAlive()) return "";
    local f=this.front(), h=f==null?null:f.of(s);
    if (this.isPale() && (::PaleSovereign.isCastle(s) || h!=null && h.Route=="necropolis" ||
        "Conquest" in ::getroottable() && !s.isLocation() && ::Conquest.isOwnedByPlayer(s))) return "salt";
    local fac=::World.FactionManager.getFaction(s.getFaction());
    if (fac==null) return "";
    local type=fac.getType();
    if (type==::Const.FactionType.Barbarians && f!=null && f.northService(s,15)) return "barbarian";
    if (type==::Const.FactionType.OrientalCityState) return "south";
    if (type==::Const.FactionType.NobleHouse || h!=null && h.Kind=="north") return "north";
    if (!s.isLocation() && s.getOwner()!=null && !::MSU.isNull(s.getOwner()) && s.getOwner().getType()==::Const.FactionType.NobleHouse) return "north";
    return "";
};

H.provideResolution <- function(event)
{
    event.m.FHMessage <- "";
    event.m.Screens.push({ID="FH_Resolution",Text="",Image="",List=[],Characters=[],Options=[{Text="继续前进。",function getResult(e){return 0;}}],
        function start(e) {this.Text="[img]gfx/ui/events/pale/fh_night_market.jpg[/img]"+e.m.FHMessage;}});
};
H.choice <- function(screen,label,fn)
{
    screen.Options.push({Text=label,function getResult(e)
    {
        local note=fn(e);
        if (note==true) return 0;
        e.m.FHMessage=typeof note=="string"?note:"军情或人选已经改变。这次没有交割。";
        return "FH_Resolution";
    }});
};
H.eligibleElement <- function(bro)
{
    if (!this.isHumanCandidate(bro) || bro.getLevel()<1 || bro.getLevel()>=6 || bro.getFlags().has("HSC_ElementStudied")) return false;
    local tree=bro.getPerkTree();
    return tree!=null && !tree.hasPerkGroup("pg.elem") && ::World.Flags.getAsInt("HSC.ElementNext")<=this.getDayCount();
};
H.grantElement <- function(bro)
{
    if (!::Elemental.enabled() || !this.eligibleElement(bro)) return false;
    local tree=bro.getPerkTree();
    tree.addPerkGroup("pg.elem");
    if (!tree.hasPerkGroup("pg.elem")) return false;
    bro.getFlags().set("HSC_ElementStudied",true);
    ::World.Flags.set("HSC.ElementNext",this.getDayCount()+20);
    return true;
};
H.woundReward <- function(bro)
{
    local f=bro.getFlags();
    if (!::Elemental.enabled() || !f.has("HSC_InjurySource") || ["necro","davkul","elemental"].find(f.get("HSC_InjurySource"))==null) return "";
    if (this.eligibleElement(bro) && ::Math.rand(1,100)<=50 && this.grantElement(bro)) return bro.getName()+"领悟了元素之道。";
    if (f.has("HSC_WoundWard")) return "";
    f.set("HSC_WoundWard",true);bro.getSkills().update();
    return bro.getName()+"能够辨别法术残留的气味。魔法抗性 +3%。";
};
H.nightGuard <- function()
{
    if (!("BGP" in ::getroottable()) || !("NecroPet" in ::BGP)) return false;
    local items=[];
    foreach (a in this.getAliveBrothers())
    {
        local it=a.getItems().getItemAtSlot(::Const.ItemSlot.Accessory);
        if (it!=null) items.push(it);
    }
    foreach (it in ::World.Assets.getStash().getItems()) if (it!=null) items.push(it);
    foreach (it in items)
    {
        local type=null;
        try {type=it.m.Type;} catch(e) {}
        if (type==null || typeof type!="integer") continue;
        if (::BGP.NecroPet.isOwnType(type) && it.getID().find("accessory.")==0) return true;
        if ("WildGiantSpider" in ::Const.Companions.TypeList && type==::Const.Companions.TypeList.WildGiantSpider && it.getID().find("accessory.")==0) return true;
    }
    return false;
};
H.inspectionDeal <- function(kind,mode,event=null)
{
    local f=this.front(), s=this.inspectionSite(), items=this.getStashCaptives(), S=::PaleSovereign;
    if (kind!=this.inspection(s) || items.len()<3) return false;
    local value=0;
    foreach (it in items) value+=this.getCaptiveValue(it);
    if (kind=="south")
    {
        if (mode=="oil" && !::Elemental.enabled() || !this.consumeExact(items)) return false;
        if (mode=="oil") {S.pendingItem("misc/fh_oil_fire",::Math.max(2,items.len()));return "商人收走囚笼，留下了密封的烈焰火油膏。";}
        local price=::Math.round(value*1.25).tointeger();this.gainMoney(price);
        return "城邦商人将整车俘虏买下，付了 "+price+" 克朗。";
    }
    if (kind=="barbarian" && f!=null)
    {
        if (mode=="duel" && event!=null) return this.snowWager(event,items[0]);
        local uid=this.captiveField(items[0],"origin_uid");
        if (!this.consumeExact([items[0]])) return false;
        f.northChange("inspection."+uid,5,"督军验货");
        return "督军收下那名俘虏，示意守卫放行。北地关系 +5。";
    }
    return false;
};
H.oldOptions <- function(k,screen,event)
{
    local pale=this.isPale(), f=this.front(), S=::PaleSovereign;
    if (k==1 && pale)
    {
        if (this.getNonChampionCaptives().len()>=2)
            this.choice(screen,"处决两名普通俘虏并防腐，收取 2–4 份防腐尸骸。",function(e)
            {
                local list=H.getNonChampionCaptives();
                if (!H.isPale() || list.len()<2 || !H.consumeExact([list[0],list[1]])) return false;
                local n=::Math.rand(2,4);S.changeReserve(n);
                return "防腐师扎紧盐袋，军需官在粮册上划掉了两个名字。获得 "+n+" 份防腐尸骸。";
            });
        if (S.followerLevel("embalmer")>0 || S.followerLevel("blood_steward")>0)
            this.choice(screen,"交给防腐师或血宴管家整顿队列，不另支粮饷。",function(e)
            {
                if (!H.isPale() || S.followerLevel("embalmer")<1 && S.followerLevel("blood_steward")<1) return false;
                foreach (a in H.getLivingHumanCandidates()) a.improveMood(0.6,"营地恢复秩序");
                return "重新点过口粮，火堆边的抱怨声渐渐消失了。";
            });
    }
    if (k==2 && event.m.Bro!=null)
    {
        foreach (a in this.getAliveBrothers()) if (this.getBrotherSkillID(a).find("goblin")!=null && !S.isUndead(a))
        {
            screen.Text+="\n\n"+a.getName()+"拍着空碗说，『他要真有良心，怎么不把他的肉汤分给他们？』\n『你昨晚喝了我的那份。』"+event.m.Bro.getName()+"答道。";
            break;
        }
        if (pale) this.choice(screen,"亮出苍白印戒，命他自己作决定。",function(e)
        {
            local bro=e.m.Bro;
            if (!H.isPale() || H.getLivingHumanCandidates(true).find(bro)==null) return false;
            if (H.resolveCheck(bro,60)) {H.addCalm(bro,10);return "他没有低头，依然守完了这一夜。";}
            H.addSkill(bro,"trait.pale_acclimated","scripts/skills/traits/pale_undead_acclimated_trait");
            return "印戒落在桌上。他沉默地拿起碗，仿佛已经见怪不怪。";
        });
    }
    if (k==3 && this.nightGuard()) this.choice(screen,"放出亡灵宠物或暗洞巨蛛巡夜。",function(e)
    {
        if (!H.nightGuard()) return false;
        return "黑暗里传来细碎的爬行声。最先摸到刀的人松开了手，看守把俘虏重新锁好。无人受伤。";
    });
    if (k==5)
    {
        local kind=this.inspection(event.m.Town);
        if (kind=="north") return;
        screen.Options.clear();
        if (kind=="salt") screen.Text="[img]gfx/ui/events/pale/fh_night_market.jpg[/img]守军在门口排成两列，把俘虏押往盐窖。军需官核对了全部名册，没有人盘查你的货车。";
        if (kind=="south")
        {
            screen.Text="[img]gfx/ui/events/pale/fh_ransom.jpg[/img]城邦奴隶贸易官翻过每一个人的手掌，最后指向门旁的油罐。『全部买下。你要钱，还是军需品？』";
            this.choice(screen,"整批出售，按估价的 125% 收款。",@(e) H.inspectionDeal("south","sell"));
            if (::Elemental.enabled()) this.choice(screen,"换取烈焰火油膏。",@(e) H.inspectionDeal("south","oil"));
        }
        if (kind=="barbarian")
        {
            screen.Text="[img]gfx/ui/events/pale/fh_winter.jpg[/img]部落督军仔细看过车上的俘虏，提议用一场徒步决斗解决这笔买卖。";
            this.choice(screen,"交出一名俘虏，北地关系 +5。",@(e) H.inspectionDeal("barbarian","give"));
            this.choice(screen,"以一名俘虏为赌注，派出一名弟兄。",@(e) H.inspectionDeal("barbarian","duel",e));
        }
        screen.Options.push({Text="继续赶路。",function getResult(e){return 0;}});
    }
    if (k==7 || k==8)
    {
        if (pale)
        {
            if (screen.Options.len()>=2) screen.Options.remove(screen.Options.len()-2);
            if (S.castles().len()>0) this.choice(screen,"押回古堡盐窖，以死灵寒气镇煞。",@(e) H.quellFrenzy(e.m.Bro,false));
            if (S.followerLevel("banshee")>0) this.choice(screen,"由女妖剥离狂躁。",@(e) H.quellFrenzy(e.m.Bro,true));
        }
        else foreach (a in this.getLivingHumanCandidates()) if (this.safeHasSkill(a,"perk.elem_empower") || this.hasBackgroundIn(a,["monk","oath","paladin","priest"]))
        {
            this.choice(screen,"请队里的僧侣、守誓者或元素师出面。",@(e) H.quellFrenzy(e.m.Bro,false));break;
        }
    }
    if (k==9) this.intelligenceChoices(screen,event);
    if (k==10 && pale && S.countItems("misc.pale_chain")>0)
        this.choice(screen,"消耗一根缚魂锁链，强行分开他们。",function(e)
        {
            if (!H.isPale() || !H.isChampionBro(e.m.ChampA) || !H.isChampionBro(e.m.ChampB) || !S.takeItems("misc.pale_chain",1)) return false;
            H.addCalm(e.m.ChampA,5);H.addCalm(e.m.ChampB,5);
            return "锁链在两把武器之间绷紧。火星落尽，双方各退一步，没人受伤。";
        });
};
H.quellFrenzy <- function(a,voice)
{
    if (a==null || !a.isAlive()) return false;
    if (this.isPale() && (voice?::PaleSovereign.followerLevel("banshee")<1: ::PaleSovereign.castles().len()==0)) return false;
    this.removeSkill(a,"trait.hsc_flesh_tearer");this.addCalm(a,15);
    return a.getName()+"的手终于不再发抖。地下死斗留下的狂躁暂时平息了。";
};

H.captiveQuality <- function(it)
{
    if (it.m.HSC_Champion) return 2;
    local role=this.captiveField(it,"origin_script");
    return it.m.HSC_Level>=6 || role.find("knight")!=null || role.find("officer")!=null || role.find("chosen")!=null?1:0;
};
H.intelligenceTarget <- function(it)
{
    local f=this.front(), from=this.captiveField(it,"origin_faction"), mother=this.captiveField(it,"origin_house");
    if (f==null || from=="" || from=="unknown") return null;
    foreach (h in f.hubs()) if (f.freshHome(h) && h.Kind==from && (mother=="" || h.Original.tostring()==mother))
    {
        foreach (sh in f.D.Shipments)
            if (sh.SourceHubUID==h.UID && sh.State=="outbound" && f.liveGroup(sh.PartyUID)!=null)
                return {Group=sh.PartyUID,Site=f.liveGroup(sh.PartyUID),Home=h};
        foreach (a in h.Children)
            if (a.Active && !("HSC_Raid" in a) && f.entity(a.ID)!=null)
                return {Group="",Site=f.entity(a.ID),Home=h,Facility=a};
    }
    return null;
};
H.intelligenceChoices <- function(screen,event)
{
    local items=this.getStashCaptives(), f=this.front();
    screen.Options.clear();
    items.sort(@(a,b) H.captiveQuality(b)<=>H.captiveQuality(a));
    local it=items.len()?items[0]:null;
    if (it!=null)
    {
        local info=this.intelligenceTarget(it);
        if (info==null) foreach (c in items) if (this.intelligenceTarget(c)!=null) {it=c;break;}
        local id=this.captiveField(it,"origin_uid");
        screen.Text="[img]gfx/ui/events/pale/fh_night_market.jpg[/img]"+it.getName()+"听着炭盆里木头炸裂的声音，指尖在地图上停了下来。他说他只知道一条路，剩下的要看你肯付出什么。";
        if (this.getDayCount()>=::World.Flags.getAsInt("HSC.Cache.Next"))
            this.choice(screen,"追问秘宝窟。失去此人，战团 25 天内不能再次追查。",function(e)
            {
                local p=H.frontPrisoner(id);
                if (p==null || H.getDayCount()<::World.Flags.getAsInt("HSC.Cache.Next")) return false;
                local camp=H.spawnTreasureCamp(H.captiveQuality(p));
                if (camp==null || camp.Location==null) return "没有找到安全的道路。俘虏仍在仓库里。";
                H.consumeExact([p]);
                ::World.Flags.set("HSC.Cache.Next",H.getDayCount()+25);
                return "你的斥候查明了"+camp.Location.getName()+"的位置。地图上已作标记。";
            });
        if (this.intelligenceTarget(it)!=null) this.choice(screen,"查问母国军情。以自由换取补给或夜袭情报。",function(e)
        {
            local p=H.frontPrisoner(id);
            if (p==null) return false;
            local intel=H.intelligenceTarget(p);
            if (intel==null || !H.consumeExact([p])) return false;
            if (intel.Group!="")
            {
                f.trackParty(intel.Site,"HSC."+id,"审讯获得的补给情报");
                intel.Site.setVisibleInFogOfWar(true);
                return "补给车队正在赶路。它的位置已标在地图上。";
            }
            intel.Site.setDiscovered(true);
            intel.Facility.HSC_Raid <- id;
            return intel.Site.getName()+"的换岗时间已查明。下一场夜袭的可调守军减少 20%。";
        });
        if (this.isPale() && ::PaleSovereign.get("Reserve")>=8 && ::PaleSovereign.followerLevel("banshee")>0)
            this.choice(screen,"请女妖摄魂。消耗 8 份防腐尸骸，遗体归入盐窖。",function(e)
            {
                local p=H.frontPrisoner(id), S=::PaleSovereign;
                if (p==null || !H.isPale() || S.get("Reserve")<8 || S.followerLevel("banshee")<1 || !H.consumeExact([p])) return false;
                S.changeReserve(-8);S.changeReserve(1);
                if (f!=null && f.campaign("undead")!=null && f.nextObelisk()!=null)
                {
                    local o=f.nextObelisk();
                    f.entity(o.ID).setDiscovered(true);o.Revealed <- true;
                    return "女妖找到了黑石尖碑法阵的薄弱处。下一战祭司首轮沉默，普通古帝士兵军魂动摇。";
                }
                return "女妖抽走了最后一段记忆。看守将完整的遗体送回盐窖。";
            });
    }
    screen.Options.push({Text="带他回去。",function getResult(e){return 0;}});
};

H.provideFrontOutcome <- function(event)
{
    foreach (won in [true,false])
    {
        local victory=won;
        event.m.Screens.push({ID=victory?"FH_Won":"FH_Lost",Text="",Image="",List=[],Characters=[],
            Options=[{Text="收队。",function getResult(e){return 0;}}],
            function start(e)
            {
                this.Text="[img]gfx/ui/events/pale/fh_"+(e.m.Key=="snow"?"winter":"ransom")+".jpg[/img]"+H.afterFrontFight(e,victory);
            }
        });
    }
};
