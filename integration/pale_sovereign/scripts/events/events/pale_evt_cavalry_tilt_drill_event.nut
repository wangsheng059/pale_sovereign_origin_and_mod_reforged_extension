this.pale_evt_cavalry_tilt_drill_event <- ::inherit("pale_sovereign/classes/pale_flight_event", {
    function create()
    {
        this.m.ID="event.pale_evt_cavalry_tilt_drill";
        this.m.Title="暮色冲枪";
        this.m.Cooldown=32.0*::World.getTime().SecondsPerDay;
        this.m.Banner="evt_mount_tilt_drill.jpg";
        this.initFlightScreens();
    }

    function candidates()
    {
        local M=this.mounts();
        if (M==null) return [];
        local rows=this.collectOwnedMountRecords(@(r,b) b!=null && r.Rides && !::PaleSovereign.Flight.isFlyingMount(r.Mount) &&
            M.Families[M.Mounts[r.Mount].Family].Charge!=null);
        return rows.len()>=2?rows:[];
    }

    function getMainText()
    {
        return "日头刚挨着地平线，%bro1%和%bro2%便沿着营外的车辙并辔小跑。有人把一捆草扎在折断的长杆上，隔着十步朝他们摇晃。\n\n两头坐骑到了草枪前却一左一右地偏开，差点把看热闹的几个弟兄撞进沟里。";
    }

    function onUpdateScore()
    {
        this.m.Score=0;
        if (this.inTownOrBusy()) return;
        local rows=this.candidates();
        if (!rows.len()) return;
        this.m.Score=this.mountTraitWeight(rows,["horse_spear_shy","boar_reckless","camel_stubborn"],6);
    }

    function onPrepare()
    {
        this.m.Message="";
        this.m.Effects=[];
        local rows=this.candidates();
        local entry=this.preferredMount(rows,["horse_spear_shy","boar_reckless","camel_stubborn"]);
        this.m.MountEntry=entry;
        this.m.Bro1=entry==null?null:entry.Rider;
        this.m.Bro2=null;
        if (entry!=null)
        {
            local other=rows.filter(@(_,e) e.Rider.getID()!=entry.Rider.getID());
            if (other.len()) this.m.Bro2=::MSU.Array.rand(other).Rider;
        }
    }

    function addFlightOptions(options)
    {
        local _event=this,a=::World.Assets,entry=this.m.MountEntry;
        if (entry==null || this.m.Bro2==null)
        {
            options.push({ Text="重新整队，继续前进。", function getResult(e){ return 0; } });
            return;
        }
        if (a.getArmorParts()>=5)
            options.push({
                Text="立起两排草枪，练习迎刺破阵。（5 工具）",
                function getResult(_event)
                {
                    _event.m.Effects=[];
                    _event.addAsset("tools",-5);
                    _event.trainMount(["horse_spear_shy","boar_reckless"],["boar_tusk_breaker","horse_steady_ranks","camel_steady_gait"],35);
                    local S=_event.ps();
                    foreach(r in [_event.m.Bro1,_event.m.Bro2]) if (S.EventGrowth.undead(r))
                        S.uevtGiveTrait(_event,r,_event.isSkeletonBro(r)?["old_saddle","skel_pole_hand"]:["old_saddle"],30);
                    _event.m.Message="草枪一排排倒下。等到最后一趟，骑手已能压低枪杆，贴着彼此的马镫冲过窄窄的缺口。";
                    return "B";
                }
            });
        if (true)
            options.push({
                Text="绑上沙袋，沿车辙练几趟短冲。",
                function getResult(_event)
                {
                    _event.m.Effects=[];
                    foreach(r in [_event.m.Bro1,_event.m.Bro2]) _event.addXP(r,150);
                    _event.trainMount([],["horse_draft_blood","camel_desert_born","living_longwind","undead_leaden"],35);
                    _event.m.Message="两人谁也不肯落后。你在天黑前叫停了这场比试，命人解下沙袋，给皮带和甲扣重新上油。";
                    return "B";
                }
            });
        if (true)
            options.push({
                Text="今天就到这里，省下明日行军的脚力。",
                function getResult(_event)
                {
                    _event.m.Effects=[];
                    _event.repairTrainingMounts(false,20);
                    _event.m.Message="夜色很快吞没了草枪。两名骑手下鞍，和马夫一道检查蹄铁、掌垫和磨损的皮带。";
                    return "B";
                }
            });
    }
});
