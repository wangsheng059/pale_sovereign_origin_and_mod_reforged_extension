// P5 World-Map Random Event (event.pale_evt_night_scavengers, Section 5.4).
this.pale_evt_night_scavengers_event <- ::inherit("pale_sovereign/classes/pale_flight_event", {
    function create()
    {
        this.m.ID = "event.pale_evt_night_scavengers";
        this.m.Title = "暗洞蝠与亡灵鸦的夜林拾遗";
        this.m.Cooldown = 30.0 * ::World.getTime().SecondsPerDay;
        this.m.Banner = "evt_flight_night_scavengers.jpg";
        this.initFlightScreens();
    }

    function addFlightOptions( _options )
    {
        local _event = this;
        if (true)
        {
            _options.push({
                Text = "顺着夜禽盘旋的指引摸下深涧，把值钱货囊尽数捞上来。",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    local S = _event.ps();
                    local hasBanshee = S != null && ("followerLevel" in S) && S.followerLevel("banshee") >= 1;
                    local crowns = ::Math.rand(320, 480);
                    _event.addAsset("money", crowns);
                    _event.giveItem("trade/spices_item");
                    local ambushRoll = ::Math.rand(1, 100);
                    if (!hasBanshee && ambushRoll <= (_event.matchingMount(_event.m.MountEntry,["bat_sharp_ears","bat_silent_wings"])?10:25) && _event.m.Bro1 != null)
                    {
                        _event.lightScratch(_event.m.Bro1, 0.12);
                    }
                    if (hasBanshee)
                    {
                        _event.m.Message = "你们刚顺着藤蔓滑入涧底，暗处几名拾荒毛贼正欲放冷箭，随军女妖忽在夜雾中发出一声幽冷哀歌。毛贼骇得魂飞魄散，连滚带爬逃入深林，任由战团将翻车遗落的银币箱与密封香料袋从容搬空。";
                    }
                    else
                    {
                        _event.m.Message = "借着巨蝠与寒鸦在头顶引路，几名好手摸黑潜入涧底，驱散了暗处窥伺的零星毛贼，从翻倒的车厢夹层里起出一袋沉甸甸的克朗与完好的商队货囊。";
                    }
                    _event.trainMount([],["bat_silent_wings", "bat_sharp_ears"],30);
                    return "B";
                }
            });
        }
        if (true)
        {
            _options.push({
                Text = "夜深林险不宜贪多，只捞取崖边外围散落的补给便撤。",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    _event.addAsset("tools", 10);
                    _event.addAsset("ammo", 20);
                    _event.m.Message = "你下令不准深入谷底冒险，只用钩索把挂在崖壁外围的备用工具袋与箭囊拉了上来。队伍迅速收拢火光，稳稳当当地重返主路。";
                    return "B";
                }
            });
        }
    }

    function getMainText()
    {
        return "无月之夜的密林山沟漆黑如墨，松明火把照不出十步便被头顶交错的冷杉枝叶彻底吞没。正当前排探路斥候拄着木棍在湿滑苔石间深一脚浅一脚摸索时，随军夜行的巨蝠与寒鸦忽然齐齐掠向林道右侧的断涧上方，低空兜着圈子盘旋不去。一阵急促拍翼声夹杂着嘶哑断续的鸦鸣穿透寒雾，分明是在涧底嗅到了不寻常的血腥与铁器气味。\n\n几名老兵压低火光趴在陡峭崖口往下张望，借着云缝漏出的一缕微光，隐约瞧见乱石荆棘间翻倒着两辆摔断车轴的商队大车。几只包铁货箱与尚未被野兽拖走的皮囊卡在半腰枯树杈上，而深谷背风暗处似乎还飘着拾荒毛贼留下的火堆余烟。涧底水声潺潺，夜禽仍在树梢上方压低翼尖兜圈，等着你们定夺是趁黑摸下去打捞，还是只取崖边现成的散货。";
    }

    function onUpdateScore()
    {
        this.m.Score = 0;
        if (this.inTownOrBusy())
            return;
        try
        {
            if (!this.flightEnabled() || ::World.getTime().IsDaytime) return;
            local t = this.playerTileType(), T = ::Const.World.TerrainType;
            if ([T.Forest, T.LeaveForest, T.AutumnForest, T.SnowyForest, T.Hills, T.Mountains].find(t) == null) return;
            local M = this.mounts();
            local batMounts = M != null ? this.collectOwnedMountRecords(@(rec, b) M.Mounts[rec.Mount].Family == "giant_bat") : [];
            local nightPets = this.collectOwnedPets(@(it, h, f) f != null && ["vampiric_bat", "pale_barrow_crows", "rf_draugr_frost_raven"].find(f.key) != null);
            if (batMounts.len() == 0 && nightPets.len() == 0) return;
            this.m.Score = batMounts.len()?this.mountTraitWeight(batMounts,[],7):7;
        }
        catch (e)
        {
            this.m.Score = 0;
        }
    }

    function onPrepare()
    {
        this.m.Effects = [];
        this.m.Message = "";
        local M=this.mounts();
        local batMounts = M != null ? this.collectOwnedMountRecords(@(rec, b) M.Mounts[rec.Mount].Family == "giant_bat") : [];
        this.m.MountEntry=this.preferredMount(batMounts,[]);
            local all = this.allBros();
            this.m.Bro1 = all.len() > 0 ? ::MSU.Array.rand(all) : null;
    }
});
