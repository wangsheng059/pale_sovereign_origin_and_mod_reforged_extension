// P5 World-Map Random Event (event.pale_evt_eagle_eyrie, Section 5.4).
this.pale_evt_eagle_eyrie_event <- ::inherit("pale_sovereign/classes/pale_flight_event", {
    function create()
    {
        this.m.ID = "event.pale_evt_eagle_eyrie";
        this.m.Title = "孤崖鹰巢";
        this.m.Cooldown = 45.0 * ::World.getTime().SecondsPerDay;
        this.m.Banner = "evt_flight_eagle_eyrie.jpg";
        this.initFlightScreens();
    }

    function addFlightOptions( _options )
    {
        local _event = this;
        if (::World.Assets.getMoney() >= 1250)
        {
            _options.push({
                Text = "掏出重金买下这头已认缰的巨鹰。（1,250 克朗）",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    local isSouth = [::Const.World.TerrainType.Desert, ::Const.World.TerrainType.Oasis].find(_event.playerTileType()) != null;
                    _event.addAsset("money", -1250);
                    _event.giveMount(isSouth ? "desert_eagle" : "tamed_eagle");
                    _event.m.Message = "你数出足额银币拍进驯鹰人粗糙的掌心。他利落地教了你们两声收翼口哨，连同那副磨损的牛皮脚绊一并交割清楚。解下眼罩的巨鹰振翅跃上鞍架，锐利的黄眼冷冷扫过全队。";
                    return "B";
                }
            });
        }
        if (_event.m.Bro1 != null && ::World.Assets.getMoney() >= 650 && _event.hasBgIn(_event.m.Bro1, ["background.hunter", "background.poacher", "background.beast_slayer", "background.nomad", "background.nomad_ranged", "background.houndmaster"]))
        {
            _options.push({
                Text = "让%bro1%攀崖协助安抚鹰巢，折价换取巨鹰。（650 克朗）",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    local isSouth = [::Const.World.TerrainType.Desert, ::Const.World.TerrainType.Oasis].find(_event.playerTileType()) != null;
                    _event.addAsset("money", -650);
                    _event.giveMount(isSouth ? "desert_eagle" : "tamed_eagle",100,["raptor_keen_eye","fly_tailwind"],["negative"]);
                    _event.addXP(_event.m.Bro1, 180);
                    _event.m.Message = "%bro1%裹上厚麻布攀上风口岩缝，顺着风向喂下带血的碎肉，稳稳替母鹰解开了缠爪的荆棘。驯鹰人见他手法老道，爽快免去一半价钱，将那头矫健的巨鹰交由战团带走。";
                    return "B";
                }
            });
        }
        if (::World.Assets.getMoney() >= 320)
        {
            _options.push({
                Text = "只花小钱买下背篓里的整束巨鹰羽毛。（320 克朗）",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    _event.addAsset("money", -320);
                    _event.giveItem("misc/eagle_feathers_item");
                    _event.m.Message = "眼下战团不便多养一张吃肉的嘴，你只挑走了那一束羽轴坚韧的巨鹰羽毛。驯鹰人吹响骨哨收起皮绳，很快消失在孤崖背阴的碎石道里。";
                    return "B";
                }
            });
        }
        if (true)
        {
            _options.push({
                Text = "摆手谢过，顺着山道继续行军。",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    _event.m.Message = "你朝岩檐下的驯鹰人微微颔首，没有在崖底多作耽搁。待队伍走出老远，半空仍能听见那头猛禽穿云裂石般的短促啼鸣。";
                    return "B";
                }
            });
        }
    }

    function getMainText()
    {
        return "山风从陡峭的砂岩断崖顶上灌下来，夹着干枯荆棘与猛禽粪石特有的浓烈腥气。队伍拐过碎石嶙峋的山脊弯道时，一名左臂套着三层厚牛皮护套的荒野驯鹰人正蹲在风蚀岩檐下，含着骨哨压住肩头躁动的巨鹰。那头猛禽翼展足有寻常猎犬两倍宽，黄褐主羽在烈日下泛着粗粝的古铜光泽，锋利钩喙边缘还挂着刚撕碎的岩羊血丝。\n\n驯鹰人斜眼打量了一番你们旗杆下的兵刃与甲胄，伸手把脚边另一只戴着熟皮眼罩的年轻成鹰往背风岩缝里拉了拉：“崖顶老巢今年出了两头好苗子，寻常行商可喂不起这号顿顿见血的主儿。你们若有懂手艺的猎手能攀上去帮我把受惊的母鹰安抚住，或者干脆掏得起真金白银，这头已经认缰的巨鹰便归你们牵走；若嫌养着费肉，我背篓里还有几束刚换下来的上好巨鹰羽毛。”";
    }

    function onUpdateScore()
    {
        this.m.Score = 0;
        if (this.inTownOrBusy())
            return;
        try
        {
            if (!this.flightEnabled() || ::World.getTime().Days < 15) return;
            local t = this.playerTileType(), T = ::Const.World.TerrainType;
            if ([T.Hills, T.Mountains, T.Steppe, T.Desert, T.Oasis, T.Badlands].find(t) == null) return;
            if (::World.Assets.getMoney() < 350 && this.livingBros().len() == 0) return;
            this.m.Score = 6;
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
            local hunters = this.livingBros().filter(@(_, b) self.hasBgIn(b, ["background.hunter", "background.poacher", "background.beast_slayer", "background.nomad", "background.nomad_ranged", "background.houndmaster"]));
            this.m.Bro1 = hunters.len() > 0 ? ::MSU.Array.rand(hunters) : (this.allBros().len() > 0 ? ::MSU.Array.rand(this.allBros()) : null);
    }
});
