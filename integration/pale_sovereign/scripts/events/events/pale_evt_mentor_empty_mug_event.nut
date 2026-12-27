// P5 World-Map Random Event (event.pale_evt_mentor_empty_mug, Section 5.4).
this.pale_evt_mentor_empty_mug_event <- ::inherit("pale_sovereign/classes/pale_flight_event", {
    function create()
    {
        this.m.ID = "event.pale_evt_mentor_empty_mug";
        this.m.Title = "前活人兄弟的空酒杯";
        this.m.Cooldown = 35.0 * ::World.getTime().SecondsPerDay;
        this.m.Banner = "evt_mentor_empty_mug.jpg";
        this.initFlightScreens();
    }

    function addFlightOptions( _options )
    {
        local _event = this;
        if (_event.m.Bro1 != null && _event.m.Bro2 != null)
        {
            _options.push({
                Text = "走上前端起那只木杯，按军中旧礼将麦酒缓洒入土。",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    _event.addMoodAllLiving(1.0, "主帅以军礼敬重战死复生的昔日袍泽");
                    _event.addStat(_event.m.Bro1, "Bravery", 2);
                    _event.addStat(_event.m.Bro2, "Bravery", 2);
                    _event.m.Message = "微苦的酒香渗入篝火旁的泥土。你淡淡开口道：“活着领饷，死后同袍，这一杯他受得起。”%bro1%眼眶微热地一饮而尽，身旁的%bro2%也仿佛听懂了一般，握紧兵刃沉稳归列。";
                    return "B";
                }
            });
        }
        if (_event.chief() != null && _event.m.Bro1 != null)
        {
            _options.push({
                Text = "冷言提醒%bro1%莫做无用多情之事：“他早已听不懂祝酒词了。”",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    _event.addMood(_event.m.Bro1, -1.0, "向复生故友敬酒却被主帅冷言点破生死之隔");
                    _event.addStat(_event.chief(), "Bravery", 1);
                    _event.addXP(_event.chief(), 180);
                    _event.m.Message = "一句冷冰冰的实话如冷水浇头，%bro1%张了张嘴，默默收回那只无人能饮的满杯。死灵军团的铁律不容活人沉溺旧梦，篝火旁很快恢复了肃穆。";
                    return "B";
                }
            });
        }
        if (::World.Assets.getMoney() >= 100)
        {
            _options.push({
                Text = "当场掏钱加赏一桶上好麦酒，准全军共同缅怀战死同袍。（100 克朗）",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    _event.addAsset("money", -100);
                    _event.addMoodAllLiving(2.0, "痛饮主帅加赏的麦酒，与生死同袍共度良夜");
                    _event.m.Message = "一整桶烈性麦酒拍开泥封，活人弟兄纷纷举杯向周围静立值守的昔日战友遥敬。恐惧在酒香与旧谊里化作同生共死的悍勇，整支队伍的心气空前凝聚。";
                    return "B";
                }
            });
        }
    }

    function getMainText()
    {
        return "领饷分酒的夜晚，营火旁难得热闹了几分。曾在好几场死仗里活下来的老兵%bro1%拎着木酒壶，摇摇晃晃地走到篝火外围的阴影处，往一只缺了口的旧木杯里倒满了起泡的麦酒，顺着木箱推到了【%bro2%】面前——那具如今披着冷甲、不再呼吸的常驻亡灵，生前正是与他背靠背挡过刀枪的活人同袍。\n\n周围的说笑声渐渐低了下去。%bro2%低头望着木杯里晃动的火光，竟迟缓地抬起只剩白骨与干筋的右手，拿指尖轻轻碰了碰杯沿，随即木然转过头望向恰巧巡营走近的你。%bro1%握着酒壶僵在半空，借着酒劲哑声嘟囔了一句，不知该不该替死去的兄弟喝掉这杯酒，火堆旁十几双活人的眼睛也齐刷刷落在了你的身上，看这位统御生死的导师会如何看待老兵之间这点残存的旧情。";
    }

    function onUpdateScore()
    {
        this.m.Score = 0;
        if (this.inTownOrBusy())
            return;
        try
        {
            if (!this.isPaleActive()) return;
            local former = this.undeadBros().filter(@(_, b) b.getFlags().has("PaleFormerLiving"));
            local liv = this.livingBros();
            if (former.len() == 0 || liv.len() == 0) return;
            this.m.Score = 14;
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
            local liv = this.livingBros();
            liv.sort(@(a, b) b.getLevel() <=> a.getLevel());
            this.m.Bro1 = liv.len() > 0 ? liv[0] : this.chief();
            local former = this.undeadBros().filter(@(_, b) b.getFlags().has("PaleFormerLiving"));
            this.m.Bro2 = former.len() > 0 ? ::MSU.Array.rand(former) : (this.undeadBros().len() > 0 ? this.undeadBros()[0] : null);
    }
});
