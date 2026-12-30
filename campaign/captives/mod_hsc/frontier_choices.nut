local H=::HumanSlaveCapture;
H.FrontStories <- {
    ransom=["圣银赎金与火刑柱","ransom","举白旗的教士把一方浸过圣油的白布放到火盆前。他从头到尾只看着那个戴镣铐的冠军。\n\n“按你们的规矩定价吧。若是到日落还没有答复，白旗就会换成火把。”"],
    snow=["雪原血价","winter","长矛插在雪地中央。披狼皮的使者把一串磨亮的象牙推过来，开口念出俘虏的家名。他说，在冻河以北，一个人的命有几种付法。"],
    broker=["暗夜牙行","night_market","一个鼻梁上缝着银线的地精藏在你的货车底下。他拍拍封蜡的暗夜密约，一面核对笼子里的人头，一面问你想要材料，还是让某座主堡的军需官丢了差事。"],
    scroll=["秘法残卷与元素启迪","night_market","俘虏从衣襟里拆出一张缝了两层的羊皮纸。几种配方挤在纸边，正中画着火焰、雪花与闪电的符号。雨水正在洗去最后几行墨迹。"],
    key=["冥界审魂 · 黑石秘钥","obelisk","一缕低沉的合唱透过黑石传来。女妖递来一片黑色薄片。只要把死去守卫的真名刻在上面，祭司的第一道命令就永远传不出去。"],
    rescue=["颅堆血斗场的活靶","pit","两名兽人拖着穿过囚笼的粗铁链，正把车队赶往血斗坑。笼子里传来一句人话。越过山脊，另一部落的哨兵也正在盯着这头猎物。"]
};
H.isOrigin <- function(it,who)
{
    return this.captiveField(it,"origin_uid")!="" && this.captiveField(it,"origin_faction")==who;
};
H.isScholar <- function(it,key=false)
{
    local script=this.captiveField(it,"origin_script");
    if (script=="" || script=="zombie_treasure_hunter") return false;
    if (["mod_cultist_priest","mod_cultist_high_priest","necromancer","rf_necromancer"].find(script)!=null) return true;
    if (key) return script=="pale_crusader_high_priest" && this.isOrigin(it,"holy") || script=="tomb_raider" || script=="graverobber";
    return (script=="engineer" || script=="southern_engineer") && this.isOrigin(it,"south");
};
H.stolenKey <- function()
{
    if (!this.isPale()) return false;
    local types=::Const.Companions.TypeList, items=[];
    foreach (it in ::World.Assets.getStash().getItems()) if (!::MSU.isNull(it)) items.push(it);
    foreach (a in this.getAliveBrothers())
    {
        local pet=a.getItems().getItemAtSlot(::Const.ItemSlot.Accessory);
        if (!::MSU.isNull(pet)) items.push(pet);
    }
    foreach (it in items)
    {
        if ("BGP_zombie_treasure_hunter" in types)
            try {if (it.m.Type==types.BGP_zombie_treasure_hunter && ::BGP.NecroPet.isOwnType(it.m.Type)) return true;} catch(e) {}
        if (it.getID()=="misc.fh_treasure_key" && it.ClassName=="fh_treasure_key") return true;
    }
    return false;
};
// The encounter already owns the world screen when it validates the
// convoy. Check the same captives without requiring the screen to be idle.
H.rescueRadius <- function() { return this.isPale()?9:5; };
H.rescueCandidate <- function(it,day)
{
    local meta=this.prisonerMeta(it);
    return "__origin_uid" in meta && "__origin_script" in meta && meta.__origin_script!="zombie_treasure_hunter"
        && (!("__convoy_until" in meta) || meta.__convoy_until.tointeger()<=day);
};
H.rescueReady <- function()
{
    local day=this.getDayCount(), count=0;
    if (::World.Flags.getAsInt("HSC.PitConvoyNext")>day) return false;
    foreach (it in this.getStashCaptives()) if (this.rescueCandidate(it,day) && ++count>=2) return true;
    return false;
};
H.frontCandidates <- function(k)
{
    local f=this.front(), pale=this.isPale(), all=this.getStashCaptives(), valid=[], day=this.getDayCount();
    if (f==null || !this.canRunStoryEvents() || f.D.Encounter!=null || f.Active!=null) return null;
    if (k=="ransom" && (!f.on("CrusaderLink") || !f.holyAlive())) return null;
    if (k=="snow" && (!f.on("BarbarianHub") || ::World.Flags.getAsInt("HSC.SnowNext")>day)) return null;
    if (k=="broker" && (!pale || !f.signed() || !this.isNight())) return null;
    if (k=="rescue" && (!f.on("OrcHub") || ::World.Flags.getAsInt("HSC.PitConvoyNext")>day)) return null;
    if (k=="key" && (!pale || f.campaign("undead")==null)) return null;
    foreach (it in all)
    {
        local meta=this.prisonerMeta(it);
        if (!("__origin_uid" in meta) || !("__origin_script" in meta) || meta.__origin_script=="zombie_treasure_hunter") continue;
        if (k=="ransom" && (!it.m.HSC_Champion || !this.isOrigin(it,"holy"))) continue;
        if (k=="snow" && !this.isOrigin(it,"barbarian")) continue;
        if ((k=="scroll" || k=="key") && !this.isScholar(it,k=="key")) continue;
        if (k=="rescue" && !this.rescueCandidate(it,day)) continue;
        if (k=="broker" && "__broker_done" in meta) continue;
        valid.push(it);
    }
    local relic=k=="key" && this.stolenKey();
    if (!relic && valid.len()<(k=="broker" || k=="rescue"?2:1)) return null;
    if (k=="key")
    {
        local h=f.getHub("undead"), any=false, c=f.campaign("undead");
        if (f.freshHome(h) && !(("secret."+h.UID) in c.Scores)) any=true;
        foreach (o in c.Obelisks) if (o.State=="open" && f.liveObelisk(c,o) && !(("secret."+o.UID) in c.Scores)) any=true;
        if (!any) return null;
    }
    local who="";
    if (k=="rescue")
    {
        local closest=this.rescueRadius()+1;
        foreach (type in f.Tribes)
        {
            local h=f.getHub(type);
            if (!f.tribalAudience(h,closest-1)) continue;
            who=type;
            closest=f.travelDist(f.site(h));
        }
        if (who=="") return null;
    }
    valid.sort(@(a,b) H.prisonerWeight(b,k)<=>H.prisonerWeight(a,k));
    return {Items=valid,Relic=relic,Tribe=who,Focus=valid.len()?this.captiveField(valid[0],"origin_uid"):""};
};
H.prisonerWeight <- function(it,k)
{
    local value=this.captiveQuality(it)*10;
    if (k=="snow" && ["barbarian_champion","barbarian_chosen","rr_barbarian_ironbreaker"].find(this.captiveField(it,"origin_script"))!=null) value+=40;
    if (k=="broker" && it.m.HSC_Champion && (this.isOrigin(it,"north") || this.isOrigin(it,"barbarian"))) value+=80;
    return value+::Math.min(9,it.m.HSC_Level);
};
H.frontScore <- function(k)
{
    local d=this.frontCandidates(k);
    if (d==null) return 0;
    if (k=="snow") return this.prisonerWeight(d.Items[0],k)>=40?80:30;
    return k=="ransom"?70:k=="key"?60:k=="broker"?80:k=="rescue" && this.isPale()?70:30;
};
H.firstStudent <- function()
{
    if (!::Elemental.enabled()) return null;
    foreach (a in this.getLivingHumanCandidates()) if (this.eligibleElement(a)) return a;
    return null;
};
H.fearStudent <- function()
{
    foreach (a in this.getLivingHumanCandidates()) foreach (key in ["fire","ice","thunder"])
        if (this.safeHasSkill(a,"trait.elem_fear_"+key)) return {Bro=a,ID="trait.elem_fear_"+key};
    return null;
};
H.workOrder <- function()
{
    if (!this.isPale()) return null;
    local S=::PaleSovereign, now=S.worldHours();
    foreach (s in S.castles()) foreach (slot in S.activeCastleForgeSlots(s)) if (slot.End>now)
        return {Town=s.getID(),Slot=slot.Slot,Job=slot.Job,End=slot.End,Name=slot.Recipe.Name};
    return null;
};
H.blackmailTarget <- function()
{
    local f=this.front(), day=this.getDayCount();
    if (f==null || !f.signed()) return null;
    foreach (h in f.hubs())
    {
        if (h.Kind!="north" && !f.isTribe(h.Kind) || !f.freshHome(h) || f.site(h).isAlliedWithPlayer()) continue;
        local key="extort."+h.UID, z=f.frontierState();
        if (key in z.Cooldowns && z.Cooldowns[key]>day) continue;
        local price={};
        foreach (pool,qty in h.Balance)
        {
            local cost=::Math.min(f.available(h,pool),::Math.floor(qty*0.15).tointeger());
            if (cost>0) price[pool] <- cost;
        }
        if (price.len()) return {Key=key,Home=h.UID,Name=h.Name,Price=price,Epoch=h.Epoch};
    }
    return null;
};
H.frontOffer <- function(screen,e,label,action,ref="")
{
    local once=e.m.Focus, k=e.m.Key, tribe=e.m.Tribe;
    this.choice(screen,label,function(event)
    {
        local d=H.frontCandidates(k);
        if (d==null || d.Focus!=once || d.Tribe!=tribe) return false;
        return H.settleStory(event,k,action,d,ref);
    });
};
H.prepareStory <- function(e,screen)
{
    local k=e.m.Key, data=this.FrontStories[k], f=this.front(), d=this.frontCandidates(k);
    screen.Options.clear();
    screen.Text="[img]gfx/ui/events/pale/fh_"+data[1]+".jpg[/img]"+data[2];
    if (d!=null)
    {
        e.m.Focus=d.Focus;e.m.Tribe=d.Tribe;
        if (k=="ransom")
        {
            this.frontOffer(screen,e,"交还冠军，索取祝圣名器。","arms");
            this.frontOffer(screen,e,"交还冠军，换取圣油。","oil");
            this.frontOffer(screen,e,"释放冠军，改善与圣廷的关系。","favor");
            this.frontOffer(screen,e,this.isPale()?"伏击夜袭劫囚的救赎队。":"撕毁条件，迎战猎巫快队。","fight");
            if (this.isPale() && ::PaleSovereign.castles().len())
            {
                this.frontOffer(screen,e,"在古堡献祭，准备迎击圣廷。","sacrifice");
                if (::World.getPlayerRoster().getSize()<::World.Assets.getBrothersMax()) this.frontOffer(screen,e,"转化为常驻亡灵，准备迎击圣廷。","convert");
            }
        }
        if (k=="snow")
        {
            if (f.isCrisis("barbarian")) this.frontOffer(screen,e,"查明先锋路线或猛犸围栏的守备空档。","route");
            else
            {
                this.frontOffer(screen,e,"交还北地俘虏，索取血价和部落认可。","release");
                if (this.getLivingHumanCandidates().len()) this.frontOffer(screen,e,"押上这名俘虏，进行一对一徒步血斗。","duel");
            }
        }
        if (k=="broker")
        {
            this.frontOffer(screen,e,"交出两名俘虏，换两份血蝠翼膜。","membrane");
            this.frontOffer(screen,e,"交出两名俘虏，换取飞龙强酸涂膏。","acid");
            this.frontOffer(screen,e,"交出两名俘虏，王庭信用度 +10。","credit");
            if (this.prisonerWeight(d.Items[0],k)>=80)
            {
                local target=this.blackmailTarget();
                if (target!=null) this.frontOffer(screen,e,"交出冠军，破坏"+target.Name+"的可动用库存。","sabotage",target.Home+"."+target.Epoch);
                this.frontOffer(screen,e,"交出冠军，换取"+(::Elemental.enabled()?"强酸附魔武器。":"同档常规武器。"),"weapon");
            }
        }
        if (k=="scroll")
        {
            local student=this.firstStudent(), fear=this.fearStudent(), job=this.workOrder();
            if (student!=null) this.frontOffer(screen,e,"让"+student.getName()+"领悟元素之道。","teach",student.getID().tostring());
            else if (::Elemental.enabled() && fear!=null) this.frontOffer(screen,e,"帮助"+fear.Bro.getName()+"克服元素恐惧。","fear",fear.Bro.getID().tostring());
            this.frontOffer(screen,e,::Elemental.enabled()?"收缴两到三份随机元素油膏。":"收缴常规炼金材料。","powder");
            if (job!=null) this.frontOffer(screen,e,"魂火灌炉 · "+job.Name+"，提前至多 48 小时。","forge",job.Town+"."+job.Slot+"."+job.Job+"."+job.End);
        }
        if (k=="key")
        {
            local c=f.campaign("undead"), h=f.getHub("undead");
            if (d.Relic) screen.Text+="\n\n只核验棺椁或遗物，使用后仍归战团。";
            if (f.freshHome(h) && !(("secret."+h.UID) in c.Scores)) this.frontOffer(screen,e,"破解黑石方尖碑。","key",h.UID);
            foreach (o in c.Obelisks) if (o.State=="open" && f.liveObelisk(c,o) && !(("secret."+o.UID) in c.Scores))
                this.frontOffer(screen,e,"破解"+f.entity(o.ID).getName()+"。","key",o.UID);
        }
        if (k=="rescue")
        {
            this.frontOffer(screen,e,"正面截击，救出活靶。","rescue");
            if (f.neighborTribe(f.getHub(d.Tribe))!=null) this.frontOffer(screen,e,"引来敌对部落，在混战中夺走囚笼。","rivals");
        }
    }
    screen.Options.push({Text="暂且离开。",function getResult(event){return 0;}});
};

H.settleStory <- function(e,k,action,d,ref)
{
    local f=this.front(), S=::PaleSovereign, day=this.getDayCount(), z=f.frontierState(), p=d.Items.len()?d.Items[0]:null;
    local id="HSC."+k+"."+(d.Focus!=""?d.Focus:ref), c=f.campaign();
    if (k=="ransom")
    {
        local holy=f.getHub("holy");
        if (p==null || !p.m.HSC_Champion || !this.isOrigin(p,"holy") || !f.holyAlive()) return false;
        if (action=="fight" || action=="sacrifice" || action=="convert")
        {
            if (action!="fight" && (!this.isPale() || !S.castles().len())) return false;
            if (action=="convert" && ::World.getPlayerRoster().getSize()>=::World.Assets.getBrothersMax()) return false;
            local party=this.originAvengers("holy");
            if (!this.launchRevenge(e,party,"hsc_silver."+d.Focus,"FH_Won","FH_Lost")) return false;
            if (!this.consumeExact([p])) return false;
            if (action!="fight")
            {
                if (action=="convert")
                {
                    local bro=S.createUndead("skeleton");
                    if (bro!=null) bro.getFlags().set("FH_RansomUID",d.Focus);
                }
                S.changeReserve(action=="sacrifice"?35:20);
                if (::Math.rand(1,100)<=75) f.fixedPrize(id+".jade","misc/pale_jade_item",1,true);
            }
            return true;
        }
        if (action=="favor" && holy==null) return false;
        if (!this.consumeExact([p])) return false;
        if (action=="arms") f.frontNamed(id,"holy");
        else if (action=="favor") f.relate(holy.Owner,15,"释放圣廷冠军");
        else f.fixedPrize(id,::Elemental.enabled()?"misc/fh_oil_holy":"tools/fire_bomb_item",2);
        return "教士将白旗卷在臂弯里，带着他的冠军离开了。";
    }
    if (k=="snow")
    {
        if (action=="route")
        {
            if (!f.isCrisis("barbarian") || c==null) return false;
            local site=null, well=null;
            foreach (r in c.Tasks) if (r.Role=="BarbarianVanguard" && f.frontGroup(r)!=null) {site=f.entity(r.Party);break;}
            if (site==null)
            {
                local home=f.getHub("barbarian");
                if (!f.freshHome(home)) return false;
                well=f.child(home,0);
                if (well==null || !well.Active || "HSC_Raid" in well) return false;
                site=f.entity(well.ID);
            }
            if (site==null || !this.consumeExact([p])) return false;
            if (well!=null) {well.HSC_Raid <- id;site.setDiscovered(true);}
            else {f.trackParty(site,id,"极北铁蹄远征军");site.setVisibleInFogOfWar(true);}
        }
        else
        {
            if (f.isCrisis("barbarian")) return false;
            if (action=="duel") return this.snowWager(e,p);
            local strength=this.prisonerWeight(p,k), points=strength>=40?25:strength>=10?20:15;
            if (!this.consumeExact([p])) return false;
            f.northChange(id,points,"雪原血价");
            f.fixedPrize(id+".price",points==25?"misc/mammoth_tusk":points==20?"misc/frost_eagle_plumes_item":"misc/fh_oil_ice");
        }
        ::World.Flags.set("HSC.SnowNext",day+20);
        return action=="route"?"军情已经标在地图上。":"北地使者拆去锁链，照约留下了赎金和信物。";
    }
    if (k=="broker")
    {
        local elite=this.prisonerWeight(p,k)>=80;
        if (!f.signed() || !this.isNight() || d.Items.len()<2) return false;
        if (action=="sabotage" || action=="weapon")
        {
            if (!elite) return false;
            if (action=="sabotage")
            {
                local t=this.blackmailTarget();
                if (t==null || t.Home+"."+t.Epoch!=ref) return false;
                local home=f.getHub(t.Home);
                if (!f.reserve(home,id,t.Price)) return false;
                if (!this.consumeExact([p])) {f.cancel(home,id);return false;}
                f.commit(home,id,null,"hsc");z.Cooldowns[t.Key] <- day+20;
            }
            else
            {
                local it=::new("scripts/items/weapons/named/named_cleaver");
                if (::Elemental.enabled() && ::BBFusion.Diablo.MSU.EnableRandomStats)
                {
                    local stats=::BBFusion.EnsureBakedOnce(it);
                    if (stats!=null)
                    {
                        local keys=[];
                        foreach (key,value in stats) if (key.find("ELEM_")==0 && value>0) keys.push(key);
                        if (keys.len()>=2 && !("ELEM_ACID" in stats)) delete stats[keys[0]];
                        stats.ELEM_ACID <- 12;
                    }
                    else ::Elemental.temper(it,"Acid",10,14);
                }
                if (!f.holdItem(id,[it])) return false;
                this.consumeExact([p]);
            }
        }
        else
        {
            if (!this.consumeExact([p,d.Items[1]])) return false;
            if (action=="credit") f.opinion(id,"hsc",[10,0]);
            else f.fixedPrize(id,action=="membrane"?"misc/vampiric_bat_membrane_item":"misc/wyvern_venom_paste_item",action=="membrane"?2:1);
        }
        return "地精在你的收据上咬出一个三角形的缺口。天亮之前，车辙就被树枝扫平了。";
    }
    if (k=="scroll")
    {
        if (action=="teach")
        {
            local bro=this.firstStudent();
            if (bro==null || bro.getID().tostring()!=ref || !this.grantElement(bro)) return false;
        }
        if (action=="fear")
        {
            local fear=this.fearStudent();
            if (!::Elemental.enabled() || this.firstStudent()!=null || fear==null || fear.Bro.getID().tostring()!=ref) return false;
            this.removeSkill(fear.Bro,fear.ID);
        }
        if (action=="forge")
        {
            local job=this.workOrder();
            if (job==null || job.Town+"."+job.Slot+"."+job.Job+"."+job.End!=ref) return false;
            local place=f.entity(job.Town), now=S.worldHours();
            if (place==null || !S.isCastle(place)) return false;
            place.getFlags().set(S.forgeSlotFlag(job.Slot,"End"),::Math.max(now,job.End-48));
            S.castleForgeTick(place,true,now);
        }
        if (action=="powder")
        {
            local qty=::Math.rand(2,3);
            for (local i=0;i<qty;++i)
                f.fixedPrize(id+"."+i,::Elemental.enabled()?"misc/fh_oil_"+::Elemental.Schools[::Math.rand(0,5)].tolower():"misc/poison_gland_item");
        }
        if (!this.consumeExact([p])) return false;
        return "纸上的墨迹已经洇成一团。你把拆开的镣铐交还给看守。";
    }
    if (k=="key")
    {
        if (c==null || c.Kind!="undead" || ("secret."+ref) in c.Scores) return false;
        if (ref=="undead" ? !f.freshHome(f.getHub(ref)) : f.obelisk(ref)==null || f.obelisk(ref).State!="open") return false;
        if (!d.Relic && !this.consumeExact([p])) return false;
        c.Scores["secret."+ref] <- {Spent=false,Source=d.Relic?"coffin":d.Focus,Day=day};
        f.fixedPrize("secret."+c.Epoch+"."+ref,"misc/ancient_obelisk_shard",::Math.rand(1,2));
        return "祭司的口令已被截断。秘钥只对选定地点的下一战有效。";
    }
    if (k=="rescue") return f.startRescue(d.Tribe,action=="rivals");
    return false;
};
H.snowWager <- function(e,it)
{
    local candidates=this.getLivingHumanCandidates(), f=this.front(), day=this.getDayCount(), key=this.captiveField(it,"origin_uid");
    if (key=="" || f==null || !candidates.len() || f.isCrisis("barbarian") || ::World.Flags.getAsInt("HSC.SnowNext")>day) return false;
    candidates.sort(@(a,b) b.getLevel()<=>a.getLevel());
    local actor=candidates[0], defs=[], unit=this.createEliteEnemy(["BarbarianChampion","BarbarianMarauder"],0,false,"barbarian_background","雪原角斗士",defs);
    if (unit==null || !this.prepareFoot([actor],"hsc_snow")) return false;
    if (!this.launchRevenge(e,{Entities=[unit],Defs=defs,Home="",Hold=""},"hsc_snow_wager","FH_Won","FH_Lost",[actor]))
    {this.finishFoot();return false;}
    e.m.Focus <- key;
    ::World.Flags.set("HSC.SnowNext",day+20);
    this.consumeExact([it]);
    return true;
};
H.afterFrontFight <- function(e,win)
{
    this.finishFoot();
    local f=this.front();
    if (f==null || !win) return "你清点了人手。有人在寻找丢失的武器，更多的人只是埋头包扎。";
    local key=e.m.Key, id="HSC."+key+"."+e.m.Focus+".battle";
    if (key=="snow") {f.northChange(id,20,"雪原血斗");f.fixedPrize(id,"misc/mammoth_tusk");}
    if (key=="ransom") f.frontNamed(id,"holy");
    return key=="snow"?"部落使者放下象牙。北地关系 +20。":"猎巫队死守到最后一刻。你在旗帜下找到一件祝圣名器。";
};
