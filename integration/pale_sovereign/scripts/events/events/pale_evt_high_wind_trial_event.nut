this.pale_evt_high_wind_trial_event <- ::inherit("pale_sovereign/classes/pale_flight_event", {
    function create()
    {
        this.m.ID="event.pale_evt_high_wind_trial";
        this.m.Title="山风试翼";
        this.m.Cooldown=30.0*::World.getTime().SecondsPerDay;
        this.m.Banner="evt_flight_high_wind.jpg";
        this.initFlightScreens();
    }

    function candidates()
    {
        local M=this.mounts(), tt=::Const.World.TerrainType;
        if (M==null || !this.flightEnabled() || [tt.Mountains,tt.Hills,tt.Tundra].find(this.playerTileType())==null) return [];
        return this.collectOwnedMountRecords(@(r,b) b!=null && r.Rides && ::PaleSovereign.Flight.isFlyingMount(r.Mount));
    }
    function canShoot(b)
    {
        local w=b!=null?b.getMainhandItem():null;
        return w!=null && w.isItemType(::Const.Items.ItemType.RangedWeapon);
    }

    function getMainText()
    {
        return "风从两道山脊的豁口穿过，把旗面扯得像鼓皮一样紧。%bro1%将一把干草撒向崖外。草屑先往下坠，随即飞上了头顶。\n\n%mountname%试探着张开翅膀。山风足以把整副鞍具托上天，也足以把一名生手摔在碎石滩上。";
    }

    function onUpdateScore()
    {
        this.m.Score=0;
        if (this.inTownOrBusy()) return;
        local rows=this.candidates();
        if (!rows.len()) return;
        this.m.Score=this.mountTraitWeight(rows,["raptor_ground_shy","fly_brittle_wings","wyvern_slothful"],7);
        foreach (e in rows) if (e.Rider.getSkills().hasSkill("trait.pale_vertigo"))
        {
            if (this.m.Score==7) this.m.Score*=1.3;
            break;
        }
    }

    function onPrepare()
    {
        this.m.Message="";
        this.m.Effects=[];
        local rows=this.candidates();
        local fearful=rows.filter(@(_,e) e.Rider.getSkills().hasSkill("trait.pale_vertigo"));
        if (fearful.len()) rows=fearful;
        local entry=this.preferredMount(rows,["raptor_ground_shy","fly_brittle_wings","wyvern_slothful"]);
        this.m.MountEntry=entry;
        this.m.Bro1=entry==null?null:entry.Rider;
        this.m.Bro2=null;
    }

    function addFlightOptions(options)
    {
        local _event=this,a=::World.Assets,entry=this.m.MountEntry;
        if (entry==null)
        {
            options.push({ Text="重新整队，继续前进。", function getResult(e){ return 0; } });
            return;
        }
        if (a.getArmorParts()>=4)
            options.push({
                Text="加固鞍带，迎风绕崖试飞。（4 工具）",
                function getResult(_event)
                {
                    _event.m.Effects=[];
                    _event.addAsset("tools",-4);
                    local S=_event.ps(), rider=_event.m.Bro1;
                    if (!S.EventGrowth.undead(rider) || !S.uevtRemoveOne(_event,rider,["trait.pale_vertigo"])) _event.addXP(rider,180);
                    _event.trainMount(["raptor_ground_shy","wyvern_slothful"],["fly_tailwind","fly_broad_wings"],35);
                    _event.m.Message="第一圈，骑手死死抓着鞍桥。第二圈，它已能迎风转身。第三圈归来时，翅尖贴着营旗掠过，风里只剩一道干净的弧线。";
                    return "B";
                }
            });
        if (a.getAmmo()>=10 && _event.canShoot(_event.m.Bro1))
            options.push({
                Text="借着横风，试射崖下的草靶。（10 弹药）",
                function getResult(_event)
                {
                    _event.m.Effects=[];
                    _event.addAsset("ammo",-10);
                    local S=_event.ps(), r=_event.m.Bro1;
                    if (S.EventGrowth.undead(r) && S.isArcher(r))
                        S.uevtCleanseOrTeach(_event,r,["archer_shaky_wrist"],["archer_wing_clipper","sky_watcher"],35);
                    else _event.addXP(r,150);
                    _event.trainMount([],["raptor_keen_eye","pegasus_cloud_step"],30);
                    _event.m.Message="第一箭偏了好几步。%bro1%等到坐骑收翼才再度放箭，草靶终于应声摇晃。";
                    return "B";
                }
            });
        if (true)
            options.push({
                Text="下山找个背风坡，让飞兽歇一天。",
                function getResult(_event)
                {
                    _event.m.Effects=[];
                    _event.repairTrainingMounts(true,25);
                    _event.m.Message="山脚的草洼里没有风。马夫用热布敷过每一副翅根，磨破的皮肉也都重新裹好。";
                    return "B";
                }
            });
    }
});
