// P5 World-Map Random Event (event.pale_evt_mentor_snow_wall, Section 5.4).
this.pale_evt_mentor_snow_wall_event <- ::inherit("pale_sovereign/classes/pale_flight_event", {
    function create()
    {
        this.m.ID = "event.pale_evt_mentor_snow_wall";
        this.m.Title = "暴雪中的无声盾墙";
        this.m.Cooldown = 32.0 * ::World.getTime().SecondsPerDay;
        this.m.Banner = "evt_mentor_snow_wall.jpg";
        this.initFlightScreens();
    }

    function addFlightOptions( _options )
    {
        local _event = this;
        if (_event.m.Bro2 != null)
        {
            _options.push({
                Text = "迈进风雪，亲手替前排的%bro2%拂去积雪并扣紧松脱的肩甲。",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    _event.addStat(_event.m.Bro2, "MeleeDefense", 1);
                    _event.addXP(_event.m.Bro2, 180);
                    _event.addMoodAllLiving(1.0, "风雪夜目睹主帅亲手为挡风亡灵整理甲胄");
                    _event.m.Message = "你拂落%bro2%盔顶厚雪，将冻硬的皮扣重新勒紧在它锁骨之上。亡灵卫士纹丝不动地稳擎重盾，帐边旁观的活人弟兄望向这排死人同袍的眼神却悄然多了几分敬重。";
                    return "B";
                }
            });
        }
        if (::World.Assets.getArmorParts() >= 5)
        {
            _options.push({
                Text = "趁它们列阵不动，取工具逐一检修冻僵的骨节与甲片缝线。（5 工具）",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    _event.addAsset("tools", -5);
                    _event.repairAllMountArmors(25);
                    foreach (u in _event.undeadBros()) _event.addXP(u, 90);
                    _event.m.Message = "你领着匠人提灯走过无声盾墙，用铁钳与蜡线把几处被冰霜撑裂的甲扣与骨缝逐一锁固。待天明雪停，整排亡灵前卫的披挂反而比战前更为严整。";
                    return "B";
                }
            });
        }
        if (true)
        {
            _options.push({
                Text = "传令活人全员退入背风内帐烤火歇息，外圈防务尽交亡灵。",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    _event.addMoodAllLiving(1.0, "暴雪寒夜有亡灵盾墙挡风值守，得以安稳熟睡");
                    foreach (b in _event.livingBros())
                        if (b.getHitpoints() < b.getHitpointsMax())
                            b.setHitpoints(::Math.min(b.getHitpointsMax(), b.getHitpoints() + 10));
                    _event.m.Message = "活人弟兄感激地抱紧毛毯缩回暖帐酣睡，只留一圈不畏严寒的苍白卫士在暴风雪中静立到天明，次日全队伤疲尽消。";
                    return "B";
                }
            });
        }
    }

    function getMainText()
    {
        return "入夜后北风骤紧，鹅毛大雪裹着冰碴横扫荒原，吹得行军帐篷的牛皮拉绳吱呀乱响。连打了几场硬仗的活人佣兵们蜷在火堆旁瑟瑟发抖，连抬头添柴都嫌刮脸生疼。半夜风势稍歇，你掀开主帐门帘外出巡看，眼前的景象却叫跟在身后的活人老兵顿时屏住了呼吸。\n\n无人下达过半句口令，营中以【%bro2%】为首的数具常驻骷髅与行尸竟在主帐迎风一侧齐齐列成半弧，双手死死擎着残缺斑驳的旧木盾与铁盾，用不知寒冷的僵硬躯干替主帐与内圈篝火挡住了刺骨暴风。积雪早已没过它们的护胫、堆满肩甲与头盔，一排排沉默的灰白身影宛如雪夜里铸就的铁石城垣，看得火堆边几名活人佣兵神色复杂，一时竟无人说话。";
    }

    function onUpdateScore()
    {
        this.m.Score = 0;
        if (this.inTownOrBusy())
            return;
        try
        {
            if (!this.isPaleActive()) return;
            local t = this.playerTileType(), T = ::Const.World.TerrainType;
            if ([T.Snow, T.SnowyForest, T.Tundra, T.Mountains, T.Hills].find(t) == null && ::World.getTime().IsDaytime) return;
            if (this.undeadBros().len() < 3 || this.livingBros().len() == 0) return;
            this.m.Score = 13;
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
            this.m.Bro1 = this.chief();
            local uds = this.undeadBros();
            this.m.Bro2 = uds.len() > 0 ? ::MSU.Array.rand(uds) : null;
    }
});
