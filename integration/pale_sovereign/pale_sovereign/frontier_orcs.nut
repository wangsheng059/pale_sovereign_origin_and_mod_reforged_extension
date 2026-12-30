local S=::PaleSovereign,F=S.FH,M=S.Mounts;
F.TribalLoot <- {
    orc_bloodfang=["黑铁粗铸锭","misc/orc_black_iron_ingot","WarbandStock",12,"weapons/named/named_orc_axe"],
    orc_mirefang=["飞龙毒腺","misc/wyvern_venom_gland_item","WyvernBrood",8,"weapons/named/named_orc_cleaver"],
    orc_skullsplitter=["狂战赤菇","accessory/berserker_mushrooms_item","BerserkFury",10,"weapons/named/named_orc_cleaver"]
};
F.orcTrophy <- function(k,key,rare=false)
{
    if (!this.isTribe(k)) return false;
    if (key in this.D.Rewards && this.D.Rewards[key].State!="unclaimed") return false;
    local item=::new("scripts/items/"+this.TribalLoot[k][rare?4:1]);
    return this.holdItem(key,[item]);
};
F.tribalCost <- function(h)
{
    local data=this.TribalLoot[h.Kind], cost={};
    cost[data[2]] <- this.bloodStewardDiscount(data[3]);
    return cost;
};
F.tribalExchangeCooldown <- function()
{
    return this.bloodStewardDiscount(this.TribeRules.Exchange);
};
F.tribalTributeBrief <- function(k)
{
    if (k=="orc_bloodfang") return "黑铁粗铸锭 ×2 + 1,200 克朗";
    if (k=="orc_mirefang") return ::Elemental.enabled() ? "飞龙蛋 ×1 + 飞龙强酸涂膏 ×2" : "飞龙蛋 ×1 + 飞龙剧毒涂膏 ×2";
    if (k=="orc_skullsplitter") return "狂战赤菇 ×2 + 1,500 克朗";
    return "";
};
F.tribalTributePack <- function(k)
{
    if (k=="orc_bloodfang") return { Items=[["misc/orc_black_iron_ingot",2]], Crowns=1200 };
    if (k=="orc_mirefang") return { Items=[["misc/fh_wyvern_egg",1],[::Elemental.enabled()?"misc/fh_oil_acid":"misc/wyvern_venom_paste_item",2]], Crowns=0 };
    if (k=="orc_skullsplitter") return { Items=[["accessory/berserker_mushrooms_item",2]], Crowns=1500 };
    return null;
};
F.tribalTribute <- function(h)
{
    if (!this.tribalAudience(h)) return false;
    local a=this.tribeLedger(h.Kind), pack=this.tribalTributePack(h.Kind);
    if (pack==null || (a.Choice!="pending" && a.Choice!="tribute")) return false;
    a.Choice="tribute";
    local uid="tribute."+h.Kind, price=this.tribalCost(h);
    if (uid in this.D.Rewards && this.D.Rewards[uid].State!="unclaimed") return false;
    if (!this.reserve(h,uid,price)) return "已选择索贡。当前库存不足，待补给恢复后可再来领取。";
    local items=[];
    foreach (entry in pack.Items)
        for (local i=0;i<entry[1];++i) items.push(::new("scripts/items/"+entry[0]));
    if (!this.holdItem(uid,items)) {this.cancel(h,uid);return false;}
    if (pack.Crowns>0) ::World.Assets.addMoney(pack.Crowns);
    this.commit(h,uid,null,uid);a.Choice="spent";a.Last=this.D.Day;
    local pending=0;
    if (uid in this.D.Rewards)
        foreach (part in this.D.Rewards[uid].Parts) if (part.State!="delivered") ++pending;
    this.notice("已收取"+this.SideNames[h.Kind]+"高阶贡品包："+this.tribalTributeBrief(h.Kind)+
        (pending>0?"（行囊已满，剩余 "+pending+" 件已安全暂存，腾出空位后自动入袋）":"")+"。",uid);
    return true;
};
F.tribalProtected <- function(it)
{
    try {if (it.m.IsQuestItem) return true;} catch(e) {}
    try {if (it.m.NoSoulInheritClone) return true;} catch(e) {}
    local f=::Elemental.storeGetFlags(it);
    return f!=null && (f.has("FH_QuestID") || f.has("FH_Protected") || f.has("FH_Agreement"));
};
F.tribalItems <- function(h)
{
    local list=[], w=::World.Assets.getStash();
    if (!this.tribalAudience(h) || this.intimidation(h.Kind)<60 || this.tribeLedger(h.Kind).Trade>this.D.Day ||
        !this.quote(h,this.tribalCost(h)) || h.Kind=="orc_bloodfang" && !this.operating(h,2)) return list;
    foreach (it in w.getItems())
    {
        if (::MSU.isNull(it) || this.isCopy(it) || it.isItemType(::Const.Items.ItemType.Legendary) || this.tribalProtected(it)) continue;
        local id=it.getID();
        if (h.Kind=="orc_bloodfang" && (this.orcSteel(it) || id=="misc.mammoth_tusk" || id=="misc.rock_unhold_core")) list.push(it);
        if (h.Kind=="orc_mirefang" && (id=="misc.wyvern_scales" || id=="misc.wyvern_venom_gland" || id=="misc.poison_gland")) list.push(it);
        if (h.Kind=="orc_skullsplitter" && (id=="misc.rock_unhold_core" || id=="misc.mammoth_hide" || this.orcSteel(it))) list.push(it);
    }
    return list;
};
F.mireNestCandidates <- function(inID)
{
    local all=[
        ["misc.fh_wyvern_egg","misc/fh_wyvern_egg","飞龙蛋"],
        ["misc.wyvern_venom_gland","misc/wyvern_venom_gland_item","飞龙毒腺"],
        ["misc.wyvern_scales","misc/wyvern_scales_item","飞龙鳞片"]
    ];
    local out=[];
    foreach (row in all) if (row[0]!=inID) out.push(row);
    return out;
};
F.mireNestHint <- function(inID)
{
    local list=this.mireNestCandidates(inID), text="";
    foreach (i,row in list) text+=(i==0?"":"或")+row[2];
    return text;
};
F.mireNestPick <- function(a,inID)
{
    local list=this.mireNestCandidates(inID);
    if (!list.len()) return ["misc.fh_wyvern_egg","misc/fh_wyvern_egg","飞龙蛋"];
    if (list.len()==2) return (a.Seed%5<2)?list[0]:list[1];
    if (a.Seed%4==0) return list[0];
    return list[1+(a.Seed%2)];
};
F.tribalTrade <- function(h,item,alternate)
{
    if (this.tribalItems(h).find(item)==null) return false;
    local k=h.Kind, a=this.tribeLedger(k), stash=::World.Assets.getStash(), id=this.next("exchange"), out=this.TribalLoot[k][1], gotName=this.TribalLoot[k][0];
    if (k=="orc_bloodfang" && alternate) {out="weapons/greenskins/orc_axe_2h";gotName="兽人双手重斧";}
    if (k=="orc_mirefang")
    {
        out=::Elemental.enabled()?"misc/fh_oil_acid":"misc/wyvern_venom_paste_item";
        gotName=::Elemental.enabled()?"飞龙强酸涂膏":"飞龙剧毒涂膏";
        if (alternate && this.operating(h,0))
        {
            local pick=this.mireNestPick(a,item.getID());
            out=pick[1];gotName=pick[2];
        }
    }
    if (k=="orc_skullsplitter" && alternate) {out="weapons/greenskins/orc_flail_2h";gotName="兽人双手链枷";}
    if (!this.reserve(h,id,this.tribalCost(h))) return false;
    stash.remove(item);
    if (stash.getItems().find(item)!=null) {this.cancel(h,id);return false;}
    local ok=false;
    try {ok=this.fixedPrize(id,out);} catch(e) {stash.add(item);this.cancel(h,id);throw e;}
    if (!ok) {stash.add(item);this.cancel(h,id);return false;}
    this.commit(h,id,null,id);
    a.Trade=this.D.Day+this.tribalExchangeCooldown();a.Last=this.D.Day;a.Seed=::Math.rand(0,1000000);
    this.notice("交易已成，换得"+gotName+"。"+this.SideNames[k]+"仍与你敌对，附近敌军仍会攻击。",id);
    return true;
};
F.tribalCoffins <- function(k)
{
    local pets=[], out=[], player=::World.getPlayerRoster();
    foreach (it in ::World.Assets.getStash().getItems()) if (!::MSU.isNull(it)) pets.push(it);
    foreach (a in player.getAll())
    {
        local it=a.getItems().getItemAtSlot(::Const.ItemSlot.Accessory);
        if (!::MSU.isNull(it)) pets.push(it);
    }
    foreach (it in pets)
    {
        local m=M.Pets.getPetMeta(it);
        if (!("FH_OriginUID" in m) || !("FH_Tribe" in m) || !("FH_OriginRole" in m) || m.FH_Tribe!=k || m.FH_OriginRole!="warlord") continue;
        if (!("FH_Raised" in m) || m.FH_Raised!="1" || ("show."+m.FH_OriginUID) in this.D.Front.Records) continue;
        out.push(it);
    }
    return out;
};
F.tribalReturn <- function(h,item)
{
    if (!S.isActive() || !this.tribalAudience(h) || this.tribalCoffins(h.Kind).find(item)==null) return false;
    local z=this.frontierState(), a=this.tribeLedger(h.Kind), key="show."+M.Pets.getPetMetaField(item,"FH_OriginUID"), fear=::Math.rand(0,1)==0;
    if (key in z.Records) return false;
    z.Records[key] <- {Kind=h.Kind,Day=this.D.Day,Fear=fear};
    if (fear)
    {
        this.tribeChange(h.Kind,key,10,"畏惧亡者");
        a.Avoid=::Math.max(a.Avoid,this.D.Day+6);
        return "旧日的军阀睁开双眼。营门前的战士退后了。威慑 +10，普通巡逻避让 6 天。";
    }
    a.Revenge=key;
    return "亵渎先祖的复仇。部落将派出复仇队，军阀的遗骸仍在你的棺椁中。";
};
F.neighborTribe <- function(h,route=false)
{
    local best=null, near=999.0;
    foreach (key in this.Tribes)
    {
        local other=this.getHub(key);
        if (h==other || !this.freshHome(other) || other.Siege) continue;
        local length=this.wildDistance(this.site(h).getTile(),this.site(other).getTile());
        if (length==null || length>=near || route && (length<14 || length>32)) continue;
        best=other;near=length;
    }
    return best;
};
F.pitReply <- function(p,key)
{
    if (!this.pitValid(p) || p.Phase!=0) return false;
    local h=this.getHub(p.Home), a=this.tribeLedger(p.Home);
    if (key=="pass") {p.Ignored=true;p.Invited=true;return true;}
    if (key=="slay")
    {
        a.Revenge=p.UID;p.Done=true;p.Invited=true;
        return true;
    }
    if (key!="poison" || !S.isActive() && !this.signed()) return false;
    local rival=this.neighborTribe(h);
    if (rival==null) return false;
    local amount=::Math.floor(this.available(h,"WarbandStock")*0.20).tointeger();
    if (amount<=0 || !this.debit(h,p.UID+".mushrooms",{WarbandStock=amount},false,"Lost")) return false;
    this.tribalWar(this.isCrisis("greenskins")?12:15,"赤菇挑衅",p.Home,rival.Kind);
    p.Done=true;p.Invited=true;
    return true;
};
// A scout order identifies the source fort or the actual patrol. It does
// not grant the remote trader, champion challenge or tribute interactions.
F.guideIntel <- function(h,g)
{
    local z=this.frontierState();
    if (h==null || g==null || !("Scout" in z)) return false;
    foreach (id in [h.ID,g.ID])
    {
        local key="s"+id, ref="p"+id;
        if (!(key in z.Scout) || z.Scout[key]<=this.D.Day) continue;
        if (ref in this.D.Court.Intel)
        {
            local info=this.D.Court.Intel[ref];
            if (info.Until<=this.D.Day || !this.validTrick(info)) continue;
            if ("ScoutedGroup" in info && info.ScoutedGroup!=g.UID) continue;
        }
        return true;
    }
    return false;
};
F.guidePatrol <- function(h,g)
{
    if (!this.signed() || !this.on("OrcHub") || !this.freshHome(h) || !this.isTribe(h.Kind)
        || h.Siege || this.site(h).isInCombat() || this.D.Encounter!=null || this.Active!=null
        || ::World.State.getPlayer().isInCombat() || g==null || !(g.UID in this.D.Parties)
        || this.D.Parties[g.UID]!=g || g.Source!=h.UID || g.Owner!=h.Owner || g.Epoch!=h.Epoch
        || g.Kind!="patrol" || g.Mission!="patrol" || g.State!="outbound" || g.Recall || g.CrisisEpoch!=0
        || "Guide" in g || this.locked(g.UID) || !this.guideIntel(h,g)) return null;
    local p=this.liveGroup(g.UID);
    return p!=null && !p.isInCombat() && p.getFaction()==h.Owner ? p : null;
};
F.guideBlock <- function(h,g,target)
{
    local party=this.guidePatrol(h,g);
    if (party==null) return "情报已过期，或巡军已改变任务。";
    if (!this.freshHome(target) || h.UID==target.UID || !this.isTribe(target.Kind)
        || target.Siege || this.site(target).isInCombat()) return "目标巨垒不可用。";
    local id="guide."+h.UID+"."+target.UID;
    if (id in this.D.Front.Records && this.D.Front.Records[id]>this.D.Day)
        return "第 "+this.D.Front.Records[id]+" 天后可再次挑拨。";
    // These patrols already exist. Only the false-flag contract needs
    // a staging corridor of a prescribed length.
    return this.wildDistance(party.getTile(),this.site(target).getTile())==null ? "巡军无法抵达目标巨垒。" : "";
};
F.dispatchTribalGuide <- function(h,g,target)
{
    if (this.guideBlock(h,g,target)!="") return false;
    local party=this.liveGroup(g.UID), s=this.site(target);
    if (!this.route(party,s.getTile(),g,true)) return false;
    this.tribalWar(15,"假旗栽赃",h.Kind,target.Kind);
    g.Guide <- {Target=target.UID,Epoch=target.Epoch,Until=this.D.Day+15,Pact=this.D.Court.Epoch};
    g.Target=s.getID();g.Destination=g.Target;g.Mission="guide";g.Chase=null;
    g.LastMove=this.D.Day;g.LastTile=this.worldTileKey(party.getTile());
    g.Replans <- 0;
    g.Ends=::Math.max(g.Ends,g.Guide.Until);
    this.D.Front.Records["guide."+h.UID+"."+target.UID] <- g.Guide.Until;
    return true;
};
F.guideTick <- function(h,g,p,dest,near)
{
    local r=g.Guide, enemy=this.getHub(r.Target);
    if (!this.signed() || !this.on("OrcHub") || "Pact" in r && r.Pact!=this.D.Court.Epoch || g.Recall
        || !this.freshHome(enemy) || this.allied(h,enemy) || enemy.Epoch!=r.Epoch || dest==null || dest.getID()!=enemy.ID
        || this.D.Day>=r.Until || this.wildDistance(p.getTile(),dest.getTile())==null)
    {delete g.Guide;this.goHome(g,p);return;}
    if (near && !p.isInCombat() && !dest.isInCombat()) {delete g.Guide;this.assaultTarget(h,g,p,enemy);}
};
F.dropProof <- function(victim,killer)
{
    if (victim==null || ::MSU.isNull(victim)) return;
    local f=victim.getFlags();
    foreach (key in ["FH_NoCredit","FH_Defector","FH_NoSoul","FH_DuelMirror","bgp_necro_minion","FH_Summoned","FH_MaterialGiven","PaleSummoned"])
        if (f.has(key)) return;
    local species=f.get("FH_Species"), bag=[];
    if (this.on("BarbarianHub") && (species=="wild_tundra_mammoth" || species=="barbarian_tundra_mammoth"))
        bag=["misc/mammoth_tusk","misc/mammoth_hide"];
    if (this.on("OrcHub") && (species=="wild_rock_unhold" || species=="orc_rock_unhold")) bag.push("misc/rock_unhold_core");
    if (this.on("OrcHub") && (victim.ClassName=="orc_warlord" || f.get("FH_Role")=="warlord" || f.has("FH_Tribe") && f.has("FH_Boss")))
        bag.push("misc/orc_black_iron_ingot");
    if (!bag.len()) return;
    local props=::Tactical.State.getStrategicProperties();
    if (props==null) return;
    f.set("FH_MaterialGiven",true);
    if (!("FH_FrLoot" in props)) props.FH_FrLoot <- {};
    local key=f.has("FH_OriginUID")?"unit."+f.get("FH_OriginUID"):this.next("trophy");
    props.FH_FrLoot[key] <- bag;
};
S.Mod.hook("scripts/states/tactical_state",function(q)
{
    q.onBattleEnded = @(__original) function(...)
    {
        local p=::Tactical.State.getStrategicProperties();
        if (F.Enabled && p!=null && "FH_FrLoot" in p)
        {
            local result=::Tactical.Entities.getCombatResult();
            if (result==::Const.Tactical.CombatResult.EnemyDestroyed || result==::Const.Tactical.CombatResult.EnemyRetreated)
                foreach (key,items in p.FH_FrLoot) foreach (i,path in items) F.fixedPrize("fr."+key+"."+i,path);
            p.FH_FrLoot.clear();
        }
        local args=[this];args.extend(vargv);
        return __original.acall(args);
    };
});

F.startRescue <- function(k,rivals)
{
    local h=this.getHub(k), H=::HumanSlaveCapture;
    local data=H.frontCandidates("rescue");
    if (data==null || data.Tribe!=k || !this.tribalAudience(h,H.rescueRadius())) return false;
    local victim=k=="orc_mirefang"?this.getHub("orc_bloodfang"):h;
    if (!this.freshHome(victim)) victim=this.getHub("orc_skullsplitter");
    if (!this.freshHome(victim)) return false;
    local other=rivals?this.neighborTribe(victim):null;
    if (rivals && other==null) return false;
    local v=this.link("PitConvoy",victim);v.UID=this.next("convoy");
    local b=this.formBattle(v,0);
    b.CaptiveConvoy <- {Host=k,Origin=victim.UID,Other=rivals?other.UID:"",Day=this.D.Day};
    b.ThreeWay=rivals;
    local guards=victim.Kind=="orc_bloodfang"?[["warrior",4],["berserker",3],["warlord",1]]:[["bone_flayer",5],["ironscar_ravager",2]];
    if (!this.addSide(b,victim,rivals?victim.Owner: ::Const.Faction.Enemy,guards)) return false;
    if (rivals && !this.addSide(b,other,other.Owner,[[this.supplyRole[other.Kind],6]])) {this.cancelUnspent(b);return false;}
    this.D.Events[v.UID] <- v;
    if (!this.assemble(b)) {delete this.D.Events[v.UID];return false;}
    return true;
};
F.rescueValid <- function(b)
{
    local r=b.CaptiveConvoy, camp=this.getHub(r.Host);
    if (!this.on("OrcHub") || !this.freshHome(camp) || this.travelDist(this.site(camp))>::HumanSlaveCapture.rescueRadius()
        || camp.Siege || this.site(camp).isInCombat() || !::HumanSlaveCapture.rescueReady()) return false;
    foreach (record in b.Holds)
    {
        local h=this.getHub(record.Home);
        if (!this.freshHome(h) || h.Epoch!=record.Epoch || h.Owner!=record.Owner || !(record.UID in h.Holds)) return false;
    }
    return true;
};
F.finishRescue <- function(b,won)
{
    if (!b.Started) return;
    ::World.Flags.set("HSC.PitConvoyNext",this.D.Day+10);
    if (!won) return;
    local H=::HumanSlaveCapture, captives=[];
    foreach (i,script in ["farmhand_background","daytaler_background"])
    {
        local meta={__origin_faction="unknown",__origin_script="peasant",__origin_role="convoy_captive",
            __origin_uid=b.UID+"."+i,__origin_task=b.UID,__convoy_until=(this.D.Day+10).tostring(),__captured_day=this.D.Day.tostring()};
        captives.push(H.createCaptiveItem({Background=script,BackgroundName=i==0?"农夫":"日佣工",Champion=false,Brushes=meta}));
    }
    this.holdItem(b.UID+".persons",captives);
    this.fixedPrize(b.UID+".ore","misc/orc_black_iron_ingot");
    this.notice("夺下了囚笼和一块黑铁粗铸锭。新俘虏十天内不再触发同类事件。",b.UID);
};
F.reduceNightGuard <- function(b,a)
{
    if (this.D.Front!=null && "Pit" in this.D.Front && this.D.Front.Pit!=null && this.D.Front.Pit.Raid==a.UID) return false;
    local removed=0, keep=[], cap=b.Units.len()/5, h=this.getHub(::split(a.UID,"/")[0]);
    if (h==null || cap<=0 || b.Holds.len()!=1) return false;
    foreach (u in b.Units)
    {
        if (removed<cap && "Role" in u && !u.Boss && !("Fixed" in u) && !("Party" in u)) {++removed;continue;}
        keep.push(u);
    }
    local hold=b.Holds[0], cost=this.listCost(keep,h);
    if (!removed || cost==null || !(hold.UID in h.Holds)) return false;
    local full=this.listCost(b.Units,h);
    this.cancel(h,hold.UID);
    if (!this.reserve(h,hold.UID,cost)) {this.reserve(h,hold.UID,full);return false;}
    b.Units=keep;b.RaidIntel <- {Home=h.UID,ID=a.HSC_Raid};
    return true;
};
// Annotate minor vanilla orc clans and the three warlord tribes on world tooltips
// without mutating entity IDs, faction IDs, banners, or camp flags.
F.annotateOrcTooltip <- function(entity,tt)
{
    if (tt==null || typeof tt!="array" || tt.len()==0 || !this.Enabled || !this.on("OrcHub")
        || this.D==null || !("Front" in this.D) || this.D.Front.Tribes.len()!=3) return tt;
    if (entity==null || ::MSU.isNull(entity)) return tt;
    local fid=0;
    try { fid=entity.getFaction(); } catch (e) { return tt; }
    local tag="", desc="";
    if (this.nativeOrcBand(entity))
    {
        tag="无主散部";
        desc="无主散部（不计三部威慑，沿用原版守军与战利品规则）。";
    }
    else
    {
        local k=this.tribeID(fid);
        if (k==null) return tt;
        tag=this.SideNames[k];
        desc="隶属"+tag+"（交锋与摧毁设施计入"+tag+"威慑）。";
    }
    foreach (entry in tt)
        if (entry!=null && typeof entry=="table" && "id" in entry && entry.id==9412) return tt;
    if (tt[0]!=null && typeof tt[0]=="table" && "type" in tt[0] && tt[0].type=="title"
        && "text" in tt[0] && typeof tt[0].text=="string" && tt[0].text.find(tag)==null)
        tt[0].text=tt[0].text+" · "+tag;
    local pos=tt.len()>1 && tt[1]!=null && typeof tt[1]=="table" && "type" in tt[1] && tt[1].type=="description" ? 2 : 1;
    tt.insert(pos,{id=9412,type="text",icon="ui/icons/special.png",text=desc});
    return tt;
};
S.Mod.hook("scripts/entity/world/location",function(q)
{
    q.getTooltip = @(__original) function()
    {
        return F.annotateOrcTooltip(this,__original());
    };
});
S.Mod.hook("scripts/entity/world/party",function(q)
{
    q.getTooltip = @(__original) function()
    {
        return F.annotateOrcTooltip(this,__original());
    };
});
