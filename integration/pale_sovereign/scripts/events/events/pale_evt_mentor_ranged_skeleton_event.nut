// P5 World-Map Random Event (event.pale_evt_mentor_ranged_skeleton, Section 5.4).
this.pale_evt_mentor_ranged_skeleton_event <- ::inherit("pale_sovereign/classes/pale_flight_event", {
    function create()
    {
        this.m.ID = "event.pale_evt_mentor_ranged_skeleton";
        this.m.Title = "雾坡上的骨箭校准";
        this.m.Cooldown = 30.0 * ::World.getTime().SecondsPerDay;
        this.m.Banner = "evt_mentor_ranged_skeleton.jpg";
        this.initFlightScreens();
    }

    function addFlightOptions( _options )
    {
        local _event = this;
        if (::World.Assets.getMoney() >= 50 && _event.m.Bro2 != null)
        {
            _options.push({
                Text = "拨款购置一捆防潮好箭杆与机括蜂蜡油膏赏归它用。（50 克朗）",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    _event.addAsset("money", -50);
                    _event.addAsset("ammo", 40);
                    _event.addStat(_event.m.Bro2, "RangedSkill", 1);
                    _event.addXP(_event.m.Bro2, 160);
                    _event.m.Message = "涂满防潮油蜡的笔直重箭装满箭袋，弓弦与弩机亦被保养得滑顺无声。%bro2%抬手试射一箭，破雾钉入百步外的枯树树心，准头愈发骇人。";
                    local archer=_event.m.Bro2, rangedType=_event.undeadBranchOf(archer);
                    local heavy=["tomb_arbalest","barrow_skirmisher","nether_bombardier"].find(rangedType)!=null;
                    ::PaleSovereign.uevtCleanseOrTeach(_event,archer,["archer_shaky_wrist","archer_damp_string"],[heavy?"archer_heavy_draw":"archer_wing_clipper"],40);
                    return "B";
                }
            });
        }
        if (_event.chief() != null && _event.m.Bro2 != null)
        {
            _options.push({
                Text = "借它穿透浓雾的死灵眼力高坡远眺，排查前方路途遗留线索。",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    _event.addXP(_event.chief(), 160);
                    _event.addXP(_event.m.Bro2, 160);
                    _event.addAsset("money", ::Math.rand(135, 215));
                    _event.m.Message = "你顺着%bro2%骨指点出的雾中方位派人下坡搜寻，不仅摸清了前方山道并无伏兵，还在路边弃车草丛里捡回了一只慌乱遗落的商旅钱袋。";
                    ::PaleSovereign.uevtGiveTrait(_event,_event.m.Bro2,"sky_watcher",30);
                    return "B";
                }
            });
        }
        if (true)
        {
            _options.push({
                Text = "在坡顶沉默巡视片刻，拍了拍它冰冷的肩甲折返主帐。",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    if (_event.m.Bro2 != null) _event.addStat(_event.m.Bro2, "RangedDefense", 1);
                    _event.m.Message = "无需多言，这具永远不会手抖、也不会被雾气迷眼的高坡射手，本身便是大军拔营时最稳妥的屏障。";
                    return "B";
                }
            });
        }
    }

    function getMainText()
    {
        return "破晓时分的大雾浓得伸手不见五指，潮湿水汽把整座宿营山谷裹得严严实实，活人斥候走出二十步便连自家旗杆都辨不清方向。你踏着露水登上营地东侧的风口土坡时，却见麾下精锐远程骸骨【%bro2%】早已一动不动地立在陡石边缘，手中重弓或强弩稳稳平举，正对着莽莽白雾一次次空拉校弦。\n\n凡人目力难及的浓雾根本遮不住死灵对生机与风向的感应——它眼眶里两点锐利冷火穿透三百步白雾，每一次白骨指节松弦轻震，箭簇所指的方位都分毫不差地锁死在山下古道的咽喉拐角处。只是连日阴湿露重，它箭囊里的寻常木羽箭杆已有些受潮微弯，弩臂与弓梢的牛筋弦线也挂满了细密水珠，正待大战前再做一番打理。";
    }

    function onUpdateScore()
    {
        local self = this;
        this.m.Score = 0;
        if (this.inTownOrBusy())
            return;
        try
        {
            if (!this.isPaleActive()) return;
            local archers = this.undeadBros().filter(@(_, b) ["crypt_longbow", "tomb_arbalest", "barrow_skirmisher", "death_omen", "nether_bombardier", "arrow_rain_weaver"].find(self.undeadBranchOf(b)) != null || (self.isSkeletonBro(b) && b.getBaseProperties().RangedSkill >= 55));
            if (archers.len() == 0) return;
            this.m.Score = this.growthWeight(archers,["trait.pale_archer_shaky_wrist", "trait.pale_archer_damp_string"],7);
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
            this.m.Bro1 = this.chief();
            local archers = this.undeadBros().filter(@(_, b) ["crypt_longbow", "tomb_arbalest", "barrow_skirmisher", "death_omen", "nether_bombardier", "arrow_rain_weaver"].find(self.undeadBranchOf(b)) != null || (self.isSkeletonBro(b) && b.getBaseProperties().RangedSkill >= 55));
            this.m.Bro2 = archers.len() > 0 ? this.preferredBro(archers,["trait.pale_archer_shaky_wrist", "trait.pale_archer_damp_string"]) : (this.undeadBros().len() > 0 ? this.undeadBros()[0] : null);
    }
});
