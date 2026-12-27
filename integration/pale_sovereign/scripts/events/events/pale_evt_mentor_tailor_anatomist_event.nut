// P5 World-Map Random Event (event.pale_evt_mentor_tailor_anatomist, Section 5.4).
this.pale_evt_mentor_tailor_anatomist_event <- ::inherit("pale_sovereign/classes/pale_flight_event", {
    function create()
    {
        this.m.ID = "event.pale_evt_mentor_tailor_anatomist";
        this.m.Title = "裁缝针脚与解剖刀";
        this.m.Cooldown = 32.0 * ::World.getTime().SecondsPerDay;
        this.m.Banner = "evt_mentor_tailor_anatomist.jpg";
        this.initFlightScreens();
    }

    function addFlightOptions( _options )
    {
        local _event = this;
        if (_event.m.Bro2 != null)
        {
            _options.push({
                Text = "大加赞赏，当场采纳这套改良锁边缝法与防腐膏配比。",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    _event.addAsset("reserve", 3);
                    _event.giveItem("misc/pale_marrow_paste_item");
                    _event.giveAcclimated(_event.m.Bro2);
                    _event.addMood(_event.m.Bro2, 2.5, "独门缝尸与解剖手艺获主帅采纳推广");
                    _event.addXP(_event.m.Bro2, 190);
                    _event.m.Message = "按新配比收拢的边角骨肉当场多炼出三份防腐尸骸与一罐上好骨髓膏。%bro2%得意地擦亮薄刀，在亡灵军团里彻底找到了施展看家本领的舞台。";
                    return "B";
                }
            });
        }
        if (::World.Assets.getMoney() >= 100)
        {
            _options.push({
                Text = "拨出一笔专款，为工坊添置上等钢针、蜡线与柳叶薄刀。（100 克朗）",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    _event.addAsset("money", -100);
                    _event.addAsset("medicine", 12);
                    _event.addAsset("tools", 10);
                    _event.addMoodAllLiving(1.0, "随军外科与缝补工坊器械齐备，伤病无忧");
                    _event.m.Message = "成套精钢针剪与消毒药布入库，%bro2%不光把行尸躯壳修整得结结实实，连活人弟兄战后缝合疗伤的损耗也省下了大把。";
                    return "B";
                }
            });
        }
        if (_event.chief() != null && _event.m.Bro2 != null)
        {
            _options.push({
                Text = "亲自出手示范如何以低温魂火灼封切口，与凡人手艺印证。",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    _event.addXP(_event.chief(), 190);
                    _event.addXP(_event.m.Bro2, 190);
                    _event.m.Message = "幽蓝冷火顺着细密针脚轻轻一燎，翻卷腐肉瞬间收口定型。一法一艺彻夜切磋，主仆二人对血肉构装的领悟皆精进了一截。";
                    return "B";
                }
            });
        }
    }

    function getMainText()
    {
        return "入夜后的随军工坊棚里灯火通明，没有半点寻常人面对死尸的畏缩，反倒透着一股热火朝天的匠人劲头。你推门走入时，手艺精湛的【%bro2%】正捏着弯头钢针与浸蜡粗麻线，在木架上将一具常驻行尸崩开的肩胛皮肉缝得密实整齐、滴水不漏，针脚细密得堪比贵族礼服。\n\n案板旁还摊着几份刚剔理干净的筋膜与软骨样本，他见你进棚，非但没有惊慌，反而兴致勃勃地举起薄刃小刀向你比划起来——说是只要顺着活人屠宰与外科接骨的老路数斜切肌腱再走双股暗线，不光行尸挥刀更顺溜，每修三具躯壳还能省下近半罐封口防腐膏料，就看大人愿不愿意把这套新针脚在全军推广开来。棚角挂着的几盏牛油灯把师徒二人的影子拉得老长。";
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
            local crafters = this.livingBros().filter(@(_, b) self.hasCraftKey(b, ["tailor", "anatomist", "butcher"]));
            if (crafters.len() == 0) return;
            this.m.Score = 13;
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
            local crafters = this.livingBros().filter(@(_, b) self.hasCraftKey(b, ["tailor", "anatomist", "butcher"]));
            this.m.Bro2 = crafters.len() > 0 ? ::MSU.Array.rand(crafters) : (this.livingBros().len() > 0 ? this.livingBros()[0] : null);
    }
});
