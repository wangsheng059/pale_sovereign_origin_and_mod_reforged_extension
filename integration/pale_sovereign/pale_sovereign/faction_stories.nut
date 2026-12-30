local S=::PaleSovereign,F=S.FH,M=S.Mounts;
foreach (path in ["accessory/poison_item","accessory/cat_potion_item","tools/fire_bomb_item","trade/salt_item","misc/gryphon_feathers_item",
    "misc/eagle_feathers_item","misc/wyvern_scales_item","misc/wyvern_venom_gland_item","weapons/pale_war_lance","weapons/pale_crusader_sword",
    "weapons/pale_crusader_mace","loot/ancient_gold_coins_item","trade/copper_ingots_item","supplies/cured_venison_item"])
    if (S.SharedRewardItems.find(path)==null) S.SharedRewardItems.push(path);
F.storyBlock <- function( v, option )
{
    local k=v.Key, pale=S.isActive(), w=::World.Assets;
    if (option<0 || option>=this.Stories[k].Options.len()) return "hidden";
    if (!this.isCurrentStory(v)) return "hidden";
    if (k.slice(0,1)=="C") return this.jobChoiceBlock(v,option);
    if (k=="E2" && !this.sameFacility(v) && v.Child!="" && option!=1) return "hidden";
    if (k=="E2" && option==2 && !pale || k=="E11" && option==2 && !pale) return "hidden";
    if (k=="E3" && option==1 && S.get("Reserve")<2) return "还缺防腐尸骸";
    if (k=="E5")
    {
        if (option==0 && pale || option==1 && !pale) return "hidden";
        if (option!=2 && !M.Enemies.isEnemyMountsEnabled()) return "敌方骑兵未启用";
        if (option==1)
        {
            local h=this.getHub(v.Home), a=this.findChild(h,v.Child);
            if (this.raidQuote(h,a,1,v.UID)==null) return "塔中已无可取回的飞马";
        }
    }
    if (k=="E7" && (option==0 && !pale || option==1 && pale)) return "hidden";
    if (k=="E8" && option==1 && w.getMoney()<450) return "需要 450 克朗";
    if (k=="E9" && option==0 && w.getMoney()<900 && S.countItems("loot.silver_bowl")<1) return "需要 900 克朗或一件银碗";
    if (k=="E10" && option==0 && !this.sameFacility(v)) return "hidden";
    return "";
};
F.addMood <- function( gain, text )
{
    foreach (bro in ::World.getPlayerRoster().getAll())
        if (!bro.getFlags().has("undead") && bro.isAlive())
        {
            if (gain>0) bro.improveMood(gain,text);
            else bro.worsenMood(-gain,text);
        }
};
F.deferHunt <- function( n )
{
    S.set("CrusaderNextHuntHour",::Math.max(S.worldHours(),S.get("CrusaderNextHuntHour"))+24*n);
};
F.trackParty <- function( p, uid, label )
{
    if (p==null || ::MSU.isNull(p)) return;
    if (p.hasSprite("selection")) p.getSprite("selection").Visible=true;
    p.getFlags().set("FH_Focus",uid);
    p.getFlags().set("FH_TrackingLabel",label);
};
F.clearFocus <- function( id, uid )
{
    local p=this.entity(id);
    if (p==null || p.getFlags().get("FH_Focus")!=uid) return;
    if (p.hasSprite("selection")) p.getSprite("selection").Visible=false;
    p.getFlags().remove("FH_Focus");
    p.getFlags().remove("FH_TrackingLabel");
};
F.storyChoice <- function( v, option )
{
    if (v==null || !this.isCurrentStory(v)) return this.storyGone(v==null?"":v.Key);
    local reason=this.storyBlock(v,option);
    if (reason!="") return reason=="hidden"?this.storyGone(v.Key):reason;
    local k=v.Key;
    if (k.slice(0,1)=="C") return this.jobChoice(v,option);
    local h=this.getHub(v.Home), a=this.findChild(h,v.Child), w=::World.Assets, c=this.D.Court, r="", d=this.D.Day;
    local fight=k=="E2" && option==0 || k=="E5" && option!=2 || k=="E7" && option==0 || k=="E10" && option==0 ||
        k=="E11" && option==2 || k=="E12" && option==0;
    if (fight)
    {
        if (!this.prepareAction(v,option)) return "出兵所需的军械、坐骑或人手已经不足。本次行动取消，预留物资已退回。";
        v.Claimed=true;
        return "";
    }
    switch(k)
    {
        case "E1":
            if (!this.invitation(option==0)) return this.storyGone(k);
            r=option==0?"王庭坐标已记下。亲手击败兽人飞龙骑手或圣教军头目，带着投名状前往王庭。":"活人们松了一口气。你们沿路收殓了 5 点防腐尸骸。";
            break;
        case "E2":
            if (option==2) { S.changeReserve(8); this.postItem(v,"silk","misc/spider_silk_item"); r="你收殓了 8 点防腐尸骸和一份蛛丝。"; }
            else { this.postItem(v,"silk","misc/spider_silk_item",2); this.postItem(v,"venom","accessory/poison_item"); r="你取回两份蛛丝和一份剧毒涂膏。"; }
            break;
        case "E3":
        {
            local bro=this.traveller(v.Person), flags=bro.getFlags();
            if (option==0)
            {
                w.addMoney(150);
                this.postItem(v,"venom","accessory/poison_item");
                bro.worsenMood(0.5,"偷舔防腐盐被扣了饷银");
                flags.set("FH_Disciplined",true);
                r="账上收回 150 克朗。毒匠把最后一罐剧毒涂膏放在桌边。";
            }
            if (option==1)
            {
                if (!S.changeReserve(-2)) return "没有足够的防腐尸骸。";
                flags.set("PaleUndeadWins",flags.getAsInt("PaleUndeadWins")+1);
                bro.improveMood(1.5,"获准调制全团的夜行毒油");
                c.Oil <- true;
                r="下场战斗全团远程技能提高 5 点，投网也受益。";
            }
            if (option==2)
            {
                c.Discipline <- true;
                flags.set("FH_BruiseUntil",d+2);
                foreach (u in S.humans()) u.getFlags().set("FH_Disciplined",true);
                bro.getSkills().update();
                r="淤伤持续两天，疲劳值上限降低 5 点。此后营中很少再有人敢偷盐。";
            }
            break;
        }
        case "E4":
            if (option==2) { r="骨筒丢进了火里。这次不介入绿皮的内斗。"; break; }
            if (::World.Contracts.getActiveContract()!=null || this.D.ContractID!="")
            {
                this.D.Filed.C2 <- { Epoch=v.Epoch, Bargain=option==1 };
                r="密令留在议事厅。先履行手头的合同，再来领预付款。";
            }
            else if ("acceptJob" in this && this.acceptJob("C2",h,option==1)!=null)
                r=option==1?"地精咬牙交出 1,500 克朗预支款。督战队的位置已标明。":"你接下了密令，王庭已指出督战队所在。";
            else r="密使没能找到合适的伏击地点，王庭没有付钱。";
            break;
        case "E5":
            if (!this.damageManagedFacility(v.Child,"raid")) return this.storyGone(k);
            a.FixedDays <- 12;
            r="鹰巢塔的火光渐渐熄灭。工兵赶到后还要十二天才能重建。";
            break;
        case "E6":
            if (option==0)
            {
                this.D.Locks[v.Cargo] <- v.UID;
                this.D.Contacts[v.UID] <- { UID=v.UID, Home=v.Home, End=d+10, Target=v.Target, Cargo=v.Cargo, Epoch=h.Epoch, Owner=h.Owner, Crisis=v.Epoch };
                this.trackParty(this.entity(v.Target),v.UID,"持戒内应");
                r="纹章戒已收下。十天内截断"+v.TargetName+"的军械，内应就会为你开门。";
            }
            else
            {
                S.changeReserve(6);
                this.postItem(v,"antique","loot/silver_bowl_item");
                r="你搜出一只银碗，献祭坑里多了 6 点防腐尸骸。";
            }
            break;
        case "E7":
            w.addMoney(600); this.relate(h.Owner,8,"调停圣廷征税争执");
            r="领主付了 600 克朗，家族关系提高 8 点。";
            break;
        case "E8":
            if (option==0)
            {
                local skill=0;
                foreach (bro in ::World.getPlayerRoster().getAll())
                {
                    local bp=bro.getCurrentProperties();
                    skill=::Math.max(skill,::Math.max(bp.RangedSkill,::Math.floor(bp.Initiative*0.65).tointeger()));
                }
                if (skill>=65+v.Seed%26)
                {
                    w.addMoney(1400);
                    this.relate(h.Owner,10,"赢下御苑的赌约");
                    h.EagleCoupon <- 1;
                    r="鹰主当众认输。你得到 1,400 克朗，城邦关系提高 10 点，还得到一张御苑巨鹰轻鳞甲折扣券。";
                }
                else r="羽毛擦着靶边飘了过去。驯鹰人守住了自己的钱袋。";
            }
            else if (option==1)
            {
                w.addMoney(-450);
                this.postItem(v,"plumes","misc/eagle_feathers_item",2);
                this.postItem(v,"cat","accessory/cat_potion_item");
                r="换得两份巨鹰羽毛和一瓶灵猫药水。";
            }
            break;
        case "E9":
            if (option==0)
            {
                if (w.getMoney()>=900) w.addMoney(-900);
                else if (!S.takeItems("loot.silver_bowl",1)) return "商人没有等到约定的货款。";
                this.postItem(v,"salt","trade/salt_item",3);
                this.postItem(v,"fire","tools/fire_bomb_item",2);
                h.NightTrade <- h.Epoch;
                r="三袋矿盐和两枚火油罐已经装车。暗影商馆今后会接待你的战团。";
            }
            else if (option==1) { h.WeakWatch <- h.Epoch; r="换防时刻记在了纸上。夜袭此地时，守军人数减少 15%。"; }
            else h.Refused <- d+20;
            break;
        case "E10":
        {
            if (option!=1 || !this.samePurge(v) || !this.damageManagedFacility(a.UID,"raid")) return this.storyGone(k);
            local pool=this.Facilities.court[a.Index].Beast, n=::Math.min(60,this.available(h,pool,true));
            if (n>0) {local cost={}; cost[pool] <- n; this.debit(h,v.UID+".loss",cost,true,"Lost");}
            // This raid was resolved here. Do not let the same expedition
            // automatically burn a second nest upon reaching the ruined site.
            if (v.Party in this.D.Parties) this.D.Parties[v.Party].Recall=true;
            if (!this.resolveDuty(v.Party,"neglect")) this.opinion(v.Party,"neglect");
            this.deferHunt(4);
            S.changeReserve(12);
            r=this.purgeName(v)+"失守。你从补给车中收回 12 点防腐尸骸，圣廷下一次追猎推迟四天。";
            break;
        }
        case "E11":
        {
            local rival=this.getHub(v.Rival);
            this.relate(h.Owner,option==0?10:-8,"沙丘交战");
            this.relate(rival.Owner,option==0?-8:10,"沙丘交战");
            if (option==0)
            {
                this.postItem(v,"fire","tools/fire_bomb_item",2);
                this.postItem(v,"plumes","misc/eagle_feathers_item");
                r="你护送北军撤离，带回两枚火油罐和一份巨鹰羽毛。";
            }
            else
            {
                w.addMoney(1200);
                this.postItem(v,"lance","weapons/pale_war_lance");
                r="南方佣金共 1,200 克朗。你还拿到一支军用骑枪。";
            }
            break;
        }
        case "E12":
            S.changeReserve(18); w.addMoney(450); this.deferHunt(3);
            this.postItem(v,"antique","loot/ancient_gold_coins_item");
            r="收回 18 点防腐尸骸、450 克朗和一袋古金币，圣廷追猎推迟三天。";
            break;
    }
    v.Claimed=true;
    v.Route=option+1;
    return r;
};
F.finishStoryFight <- function( v, b, won )
{
    local h=this.getHub(v.Home), c=this.D.Court;
    if (v.Key=="E10" && b.Started && v.Party in this.D.Parties)
        this.D.Parties[v.Party].PurgeFought <- true;
    if (!won || !this.stillOwned(v,"Home"))
    {
        this.notice("战斗未达成目标，未发放战利品。",b.UID);
        return;
    }
    switch(v.Key)
    {
        case "E2":
        {
            local n=::Math.min(48,this.available(h,"SpiderBrood",true));
            if (n>0) this.debit(h,v.UID+".brood",{SpiderBrood=n},true,"Lost");
            this.postItem(v,"silk","misc/spider_silk_item");
            this.postItem(v,"gland","misc/poison_gland_item");
            this.notice("巨蛛群已清除。你带回了蛛丝和毒腺。",b.UID);
            break;
        }
        case "E5":
            if (!this.sameFacility(v)) break;
            if (b.Choice==0)
            {
                ::World.Assets.addMoney(1800);
                this.credit(h,"SkyAeriePool",40,"Delivered");
                this.relate(h.Owner,12,"守住皇家鹰巢塔");
                this.notice("守塔成功。家族支付了 1,800 克朗，补入 10 点飞马库存。",b.UID);
            }
            else if (this.claimRaid(v,["royal_pegasus"]))
            {
                this.relate(h.Owner,-25,"趁夜毁坏皇家鹰巢塔");
                this.postItem(v,"talons","misc/gryphon_feathers_item");
                this.notice("皇家鹰巢塔已毁，飞马遗骨和狮鹫羽翼交给了导师。",b.UID);
            }
            break;
        case "E7":
            if (this.holyAlive() && v.Cargo in this.D.Shipments && this.resolveShipment(this.D.Shipments[v.Cargo],"captured"))
            {
                this.startRift(h,v.UID);
                this.postItem(v,"holy","weapons/pale_crusader_mace");
                ::World.Assets.addArmorParts(20);
                this.notice(h.Name+"中止向圣廷派兵，裂痕持续 25 天。",b.UID);
            }
            break;
        case "E10":
            if (!this.signed() || !this.sameFacility(v) || b.Choice!=0 || !b.Started || v.Party in c.Paid
                || "PactEpoch" in v && v.PactEpoch!=c.Epoch) break;
            if (!this.resolveDuty(v.Party,"purge_rescue") && !this.opinion(v.Party,"purge_rescue")) break;
            this.postItem(v,"holy","weapons/pale_crusader_sword");
            this.mountPrize(v.UID+".horse","sanctum_pegasus");
            if (v.Party in this.D.Parties) this.D.Parties[v.Party].Recall=true;
            this.notice(this.purgeName(v)+"得以保全。地精信用度提高 18 点。",b.UID);
            break;
        case "E11":
            if (!this.stillOwned(v,"Rival")) break;
            this.mountPrize(v.UID+".horse","pegasus");
            this.mountPrize(v.UID+".eagle","desert_eagle");
            S.changeReserve(16);
            this.notice("运回飞马和巨鹰残骸各一具，收殓了 16 点防腐尸骸。",b.UID);
            break;
        case "E12":
            this.holdItem(v.UID+".named",[::new("scripts/items/weapons/named/named_pale_crusader_sword")]);
            this.fixedPrize("UndeadClash."+v.Epoch,"misc/pale_jade_item",1,true);
            this.notice("从古帝战旗之下带回了祝圣武器。",b.UID);
            break;
    }
};
F.closeContact <- function( id, victory )
{
    if (!(id in this.D.Contacts)) return false;
    local r=this.D.Contacts[id], h=this.getHub(r.Home);
    this.clearFocus(r.Target,id);
    if (r.Cargo in this.D.Locks && this.D.Locks[r.Cargo]==id) delete this.D.Locks[r.Cargo];
    delete this.D.Contacts[id];
    if (!victory || !this.freshHome(h) || h.Epoch!=r.Epoch || h.Owner!=r.Owner ||
        this.D.Day>r.End || !this.isCrisis("noble") || this.D.Crises.Epoch!=r.Crisis) return false;
    h.Insider <- h.Epoch;
    this.notice("纹章戒带来了回信。"+h.Name+"的内应已经就位。到主堡附近可从暗门购物，或让内应迟滞一次攻城增援。",id);
    return true;
};
F.Hooks.Day.push(function(h,d)
{
    foreach (uid,r in clone F.D.Contacts)
        if (r.Home==h.UID && (r.End<d || r.Epoch!=h.Epoch || !F.isCrisis("noble") || r.Crisis!=F.D.Crises.Epoch))
            F.closeContact(uid,false);
    if (h.Kind=="court" && F.signed())
        foreach (g in F.D.Parties)
        {
            if (g.Source=="holy" && g.Kind=="purge" && g.Facility!="" && g.State!="returning" && !g.Recall)
                F.requestRelief(h,F.findChild(h,g.Facility),g);
        }
});
F.Hooks.Ownership.push(function(h,tx)
{
    foreach (uid,r in clone F.D.Contacts) if (r.Home==h.UID) F.closeContact(uid,false);
});
F.Hooks.Update.push(function()
{
    if (F.signed() && "Duty" in F.D.Court && F.D.Court.Duty!=null) F.checkProtection(F.D.Day);
});
F.oilActive <- false;
S.Mod.hook("scripts/skills/backgrounds/character_background",function(q)
{
    q.onUpdate = @(__original) function( props )
    {
        __original(props);
        if (!F.Enabled || F.D==null || this.getContainer()==null) return;
        local a=this.getContainer().getActor();
        if (a==null || ::MSU.isNull(a)) return;
        local flags=a.getFlags();
        if (flags.getAsInt("FH_BruiseUntil")>F.D.Day) props.Stamina-=5;
        if (flags.get("FH_Disciplined")==true) ++props.Bravery;
        if (F.oilActive && a.getFaction()==::Const.Faction.Player) props.RangedSkill+=5;
    };
});
S.Mod.hook("scripts/states/tactical_state",function(q)
{
    q.initMap = @(__original) function()
    {
        F.oilActive=F.Enabled && "Oil" in F.D.Court && F.D.Court.Oil && (F.D.Encounter==null || !F.D.Encounter.Temp);
        local r=__original();
        if (F.oilActive)
        {
            F.D.Court.Oil=false;
            foreach (a in ::Tactical.Entities.getInstancesOfFaction(::Const.Faction.Player)) a.getSkills().update();
        }
        return r;
    };
    q.onBattleEnded = @(__original) function( ... )
    {
        F.oilActive=false;
        local args=[this]; args.extend(vargv); return __original.acall(args);
    };
});
