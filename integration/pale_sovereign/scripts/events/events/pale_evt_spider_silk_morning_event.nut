// P5 World-Map Random Event (event.pale_evt_spider_silk_morning, Section 5.4).
this.pale_evt_spider_silk_morning_event <- ::inherit("pale_sovereign/classes/pale_flight_event", {
    function create()
    {
        this.m.ID = "event.pale_evt_spider_silk_morning";
        this.m.Title = "蛛丝缠鞍的清晨";
        this.m.Cooldown = 28.0 * ::World.getTime().SecondsPerDay;
        this.m.Banner = "evt_mount_spider_silk.jpg";
        this.initFlightScreens();
    }

    function addFlightOptions( _options )
    {
        local _event = this;
        if (true)
        {
            _options.push({
                Text = "叫猎手与弓匠挑最韧的主丝割下，拿去加固弓弦和鞍带。",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    _event.addAsset("tools", 9);
                    _event.repairAllMountArmors(20);
                    _event.giveItem("misc/spider_silk_item");
                    _event.m.Message = "懂行的猎手用抹了油的薄刃顺着网脉轻轻一挑，将整束洁白柔韧的蛛丝缠上木轴。拿这号好丝掺进麻线修补裂开的鞍带与备弦，比铁匠铺买的牛筋还要结实耐用。";
                    _event.trainMount(["spider_dry_gland"],["spider_sticky_silk"],35);
                    return "B";
                }
            });
        }
        if (true)
        {
            _options.push({
                Text = "趁蛛魔刚吐完丝慵懒温顺，清理螯肢收集余毒与药料。",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    _event.giveItem("misc/poison_gland_item");
                    _event.addAsset("medicine", 5);
                    if (_event.m.Bro1 != null) _event.addXP(_event.m.Bro1, 120);
                    _event.m.Message = "%bro1%用木叉轻轻托起蛛魔的毒螯，将凝在尖端的琥珀色毒液刮入陶瓶，又收拢了网角粘住的几味林间草药，算是一桩意外之喜。";
                    _event.trainMount([],["spider_cliff_crawler"],30);
                    return "B";
                }
            });
        }
        if (true)
        {
            _options.push({
                Text = "直接举火把烧净乱丝，给这畜生立下规矩。",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    _event.addMoodAllLiving(1.0, "烧净了让人头皮发麻的满营蛛网");
                    _event.m.Message = "几支松明火把凑上去，黏腻的惨白蛛网滋啦作响地化作灰烬。蛛魔畏火缩回笼鞍角落，营地里的活人弟兄总算松了口气。";
                    return "B";
                }
            });
        }
    }

    function getMainText()
    {
        return "破晓时分的潮湿白雾还未从林间散尽，宿营地鞍架那边便爆出一连串气急败坏的骂娘声。昨夜寒露骤降，队里豢养的蛛魔坐骑【%mountname%】竟趁着守夜换岗的空当爬上木桩，吐丝把大半片临时马厩与十几副战备鞍具里三层外三层地织进了一张惨白黏稠的巨网里，露珠挂在韧丝上闪着渗人的寒光。\n\n早起备鞍的%bro1%迷迷糊糊一脚踩进垂地的粗牵引丝，牛皮靴底当场被粘死在老树根上，情急之下拔剑去劈，反倒连铁剑带皮鞘一块儿被缠成了白茧。那头肇事的八足巨蛛却安安稳稳缩在网心梳理着带毛螯肢，八只幽黑复眼无辜地映着一众束手无策的佣兵，丝毫没觉得自己给全团拔营惹出了多大麻烦。再不动手清理，日头升上树梢都休想把鞍架解出来。";
    }

    function onUpdateScore()
    {
        this.m.Score = 0;
        if (this.inTownOrBusy())
            return;
        try
        {
            local M = this.mounts();
            if (M == null) return;
            local spiders = this.collectOwnedMountRecords(@(rec, b) M.Mounts[rec.Mount].Family == "spider");
            if (spiders.len() == 0) return;
            this.m.Score = this.mountTraitWeight(spiders,["spider_dry_gland"],6);
        }
        catch (e)
        {
            this.m.Score = 0;
        }
    }

    function onPrepare()
    {
        local self = this;
        this.m.Effects = [];
        this.m.Message = "";
            local M = this.mounts();
            local spiders = M != null ? this.collectOwnedMountRecords(@(rec, b) M.Mounts[rec.Mount].Family == "spider") : [];
            this.m.MountEntry=this.preferredMount(spiders,["spider_dry_gland"]);
            local liv = this.livingBros();
            local hunters = liv.filter(@(_, b) self.hasBgIn(b, ["background.hunter", "background.poacher", "background.bowyer", "background.beast_slayer"]));
            this.m.Bro1 = hunters.len() > 0 ? ::MSU.Array.rand(hunters) : (liv.len() > 0 ? ::MSU.Array.rand(liv) : (this.allBros().len() > 0 ? this.allBros()[0] : null));
    }
});
