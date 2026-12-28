// P5 World-Map Random Event (event.pale_evt_mentor_smith_miner_mason, Section 5.4).
this.pale_evt_mentor_smith_miner_mason_event <- ::inherit("pale_sovereign/classes/pale_flight_event", {
    function create()
    {
        this.m.ID = "event.pale_evt_mentor_smith_miner_mason";
        this.m.Title = "铁砧上的缚魂锁链与矿盐窖";
        this.m.Cooldown = 32.0 * ::World.getTime().SecondsPerDay;
        this.m.Banner = "evt_mentor_smith_miner.jpg";
        this.initFlightScreens();
    }

    function addFlightOptions( _options )
    {
        local _event = this;
        if (_event.ps().get("Reserve") >= 1 && _event.m.Bro2 != null)
        {
            _options.push({
                Text = "允其所请，亲注一缕本源魂火入盐槽助他完成冷淬。（1 防腐尸骸）",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    _event.addAsset("reserve", -1);
                    _event.addAsset("tools", 15);
                    _event.giveItem("trade/salt_item");
                    _event.addStat(_event.m.Bro2, "Stamina", 2);
                    _event.addXP(_event.m.Bro2, 180);
                    _event.m.Message = "赤红链坯浸入混着魂火的岩盐水槽，腾起一片幽青白雾。淬出的锁链坚韧非凡且自带防腐寒意，余下的提纯矿盐与甲片备件更是装满了整只工具箱。";
                    return "B";
                }
            });
        }
        if (::World.Assets.getMoney() >= 200)
        {
            _options.push({
                Text = "拨发银钱向沿途矿场采买上等精煤与紫铜锭备料。（200 克朗）",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    _event.addAsset("money", -200);
                    _event.giveItem("trade/copper_ingots_item");
                    _event.addAsset("tools", 12);
                    _event.m.Message = "足额银钱换来成色极佳的精铜与无烟硬煤，%bro2%连夜开炉锻出大批备用铆扣，多出的整块铜锭也妥善收入军资库中。";
                    return "B";
                }
            });
        }
        if (_event.m.Bro2 != null)
        {
            _options.push({
                Text = "提起成链试了试分量，当众嘉奖他锻造手艺扎实稳妥。",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    _event.addMood(_event.m.Bro2, 2.0, "锻造与采石手艺得到主帅亲口嘉许");
                    _event.addStat(_event.m.Bro2, "Bravery", 1);
                    _event.m.Message = "得到主帅肯定，%bro2%咧开大嘴干劲十足，把营里所有松动的车箍与铁锁又仔细加固了一遍。";
                    return "B";
                }
            });
        }
    }

    function getMainText()
    {
        return "宿营地角落的随军行炉烧得通红，风箱呼呼作响。出身苦力匠行的【%bro2%】正赤着满是汗灰的臂膀，用长铁钳从炭火里夹出一截锻打成型的黄铜缚魂锁链坯，铁砧边还码着一木箱色泽青白的高纯岩盐晶块与打磨规整的嵌符青石条。\n\n听见你的脚步停在炉边，他抹了一把额头黑汗，拿铁锤敲了敲发暗的链环直叹气：“大人，凡间木炭火力终归差了一口气！打出来的铁扣锁锁普通行尸还行，真套上飞龙、巨兽那号大家伙的硬骨头，冷热一激就容易崩裂。若是能借您指尖那股不灭冷火往矿盐水里走上一遭淬火，这批链甲包管十年不锈，连带着修补鞍甲的备件也能多打出好几副！”炉膛里的红炭映着他满脸期盼的汗光，风箱余风吹得铁砧旁的盐晶簌簌发亮。";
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
            local crafters = this.livingBros().filter(@(_, b) self.hasCraftKey(b, ["smith", "miner", "mason"]));
            if (crafters.len() == 0) return;
            this.m.Score = 8;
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
            local crafters = this.livingBros().filter(@(_, b) self.hasCraftKey(b, ["smith", "miner", "mason"]));
            this.m.Bro2 = crafters.len() > 0 ? ::MSU.Array.rand(crafters) : (this.livingBros().len() > 0 ? this.livingBros()[0] : null);
    }
});
