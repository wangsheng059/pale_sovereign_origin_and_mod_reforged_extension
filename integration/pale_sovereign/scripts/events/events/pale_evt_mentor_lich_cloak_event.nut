// P5 World-Map Random Event (event.pale_evt_mentor_lich_cloak, Section 5.4).
this.pale_evt_mentor_lich_cloak_event <- ::inherit("pale_sovereign/classes/pale_flight_event", {
    function create()
    {
        this.m.ID = "event.pale_evt_mentor_lich_cloak";
        this.m.Title = "登阶后的体温";
        this.m.Cooldown = 9999.0 * ::World.getTime().SecondsPerDay;
        this.m.Banner = "evt_mentor_lich_cloak.jpg";
        this.initFlightScreens();
    }

    function addFlightOptions( _options )
    {
        local _event = this;
        if (_event.chief() != null && _event.m.Bro2 != null)
        {
            _options.push({
                Text = "接过干斗篷披在冰冷骨肩上，向这位老部下微微颔首。",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    _event.addStat(_event.m.Bro2, "Bravery", 3);
                    _event.addMood(_event.m.Bro2, 3.0, "主帅登阶尸妖王后依然接纳了旧部递上的御寒斗篷");
                    _event.addMoodAllLiving(1.0, "风雪夜的一袭斗篷让全军活人深感主帅未弃旧情");
                    _event.addXP(_event.chief(), 350);
                    _event.m.Message = "厚实羊毛覆上森冷肩甲，虽无体温，却压住了风雪夜里最后一丝隔绝人鬼的疏离。%bro2%眼底浮起难掩的激动，按胸肃立——纵使主帅已成不朽尸妖王，这支战团的魂仍在一处。";
                    return "B";
                }
            });
        }
        if (_event.chief() != null && _event.m.Bro2 != null)
        {
            _options.push({
                Text = "抬起骨指将斗篷轻轻推回他怀中：“留着自己披，活人莫染了风寒。”",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    _event.addStat(_event.m.Bro2, "Bravery", 2);
                    _event.addMood(_event.m.Bro2, 3.0, "尸妖王主帅亲口叮嘱老部下莫染风寒");
                    _event.addMoodAllLiving(1.5, "主帅虽褪凡胎，仍体恤麾下活人冷暖");
                    _event.addStat(_event.chief(), "Bravery", 1);
                    _event.m.Message = "%bro2%怔怔抱着尚带火气的斗篷，随即重重点头披上双肩。次日拔营时，活人队列里的士气比盛夏烈阳还要炽烈几分。";
                    return "B";
                }
            });
        }
    }

    function getMainText()
    {
        return "登阶蜕去凡躯之后的第一个深冬寒夜，荒原上飘起了夹着冰粒的细雪。巡视完外围魂桩归来，你习惯性地像往昔还是血肉之躯时那样，走到中军篝火旁伸出右手烤火——直到橘红火舌舔过那五根惨白晶莹、再无半点皮肉血脉的指骨，你才恍然发觉，世间烈焰早已烤不暖尸妖王分毫，亦再无冷暖痛痒可言。\n\n身后雪地里响起熟悉的靴声。随你出生入死多时的老部下【%bro2%】默默走近火堆，双手捧着一件烘得干爽厚实的羊毛军斗篷递到你身侧，迎着你幽蓝深邃的眼眶魂火，略显笨拙地低声开口：“……大人如今自然是不怕冷了。夜里雪大，披着就当挡挡落雪和烟灰吧。”周围几名尚未睡下的活人佣兵也远远望着篝火边这一幕，目光里既有敬畏，也有一丝试探旧情的忐忑。";
    }

    function onUpdateScore()
    {
        this.m.Score = 0;
        if (this.inTownOrBusy())
            return;
        try
        {
            if (!this.isPaleActive()) return;
            local S = this.ps();
            if (S == null || !("isAscended" in S) || !S.isAscended()) return;
            if (::World.Flags.getAsInt("PaleEvt.MentorLichCloakFired") > 0) return;
            local liv = this.livingBros().filter(@(_, b) b.getLevel() >= 4);
            if (liv.len() == 0) return;
            this.m.Score = 25;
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
            ::World.Flags.set("PaleEvt.MentorLichCloakFired", 1);
            this.m.Bro1 = this.chief();
            local liv = this.livingBros();
            liv.sort(@(a, b) b.getLevel() <=> a.getLevel());
            this.m.Bro2 = liv.len() > 0 ? liv[0] : null;
    }
});
