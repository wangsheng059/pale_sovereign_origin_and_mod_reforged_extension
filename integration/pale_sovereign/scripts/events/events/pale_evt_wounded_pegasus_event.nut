// P5 World-Map Random Event (event.pale_evt_wounded_pegasus, Section 5.4).
this.pale_evt_wounded_pegasus_event <- ::inherit("pale_sovereign/classes/pale_flight_event", {
    function create()
    {
        this.m.ID = "event.pale_evt_wounded_pegasus";
        this.m.Title = "落魄贵族的负伤飞马";
        this.m.Cooldown = 90.0 * ::World.getTime().SecondsPerDay;
        this.m.Banner = "evt_flight_wounded_pegasus.jpg";
        this.initFlightScreens();
    }

    function addFlightOptions( _options )
    {
        local _event = this;
        if (::World.Assets.getMoney() >= 800 && ::World.Assets.getMedicine() >= 25)
        {
            _options.push({
                Text = "耗费伤药与抚恤金救治飞马，厚葬流亡骑士。（800 克朗、25 医药）",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    _event.addAsset("money", -800);
                    _event.addAsset("medicine", -25);
                    _event.giveMount("pegasus", 70,["pegasus_ward_wing","pegasus_cloud_step"],["pegasus_delicate"]);
                    _event.addMoodAllLiving(1.0, "救治了流亡骑士托付的飞马");
                    _event.m.Message = "你将银币塞进骑士冰冷的手心作买墓之资，命医护用净布与草药仔细清洗缝合飞马撕裂的翼根。骑士咽下最后一口气后，被埋在界碑之下；那匹飞马低头蹭了蹭新坟，终究顺从地随战团踏上征途。";
                    return "B";
                }
            });
        }
        if (_event.isPaleActive() && _event.ps().get("Reserve") >= 6)
        {
            _options.push({
                Text = "【亡灵主宰】静待其咽气，当场收殓缚骨化为亡灵飞马。（6 防腐尸骸）",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    _event.addAsset("reserve", -6);
                    _event.giveMount("undead_pegasus", 85,["pegasus_ward_wing","undead_soulfire"]);
                    _event.addMoodAllLiving(-1.0, "亲眼目睹负伤飞马被活活熬死缚骨");
                    if (_event.chief() != null) _event.addXP(_event.chief(), 200);
                    _event.m.Message = "你抬手止住欲上前包扎的活人，只冷冷立在泥地里静候生机断绝。待一人一马的喘息彻底归于死寂，幽蓝魂火顺着骨杖灌入尚带余温的马躯——灰白残翼再度缓缓张开，化作一匹不知疲倦的亡灵飞马。";
                    return "B";
                }
            });
        }
        if (true)
        {
            _options.push({
                Text = "替骑士合上眼，只收拢散落的零星军资离去。",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    _event.addAsset("tools", 6);
                    _event.m.Message = "战团眼下抽不出多余的良药救治重伤飞兽。你替断气的流亡骑士合上双目，拾起泥地里尚能拆用的几块铁扣与鞍具，任那匹哀鸣的飞马守在旧主墓旁。";
                    return "B";
                }
            });
        }
    }

    function getMainText()
    {
        return "北方旷野的秋雨刚歇，泥泞古道旁歪斜的石界碑下靠坐着一名胸甲凹陷的流亡骑士。他腹部的暗红血水早已浸透了撕裂的家族罩袍，身旁却还卧着一匹沾满泥浆的素白飞马——马翼外侧被重弩撕开一道寸许长的血口，每当有人踏过泥水靠近，这匹伤马仍吃力地半张双翼，用前蹄刨动烂泥护住气息奄奄的主人。\n\n骑士听见甲叶碰撞的脚步声，艰难地抬起失血灰白的脸，冻僵的指节死死扣着断剑剑柄：“封地烧光了……追兵的弩手也没能留住它。咳……你们若是讲规矩的佣兵，拿干净伤药替它敷上翼根，给它找个配得上鞍镫的骑手，别叫这匹良驹烂在野狗和乌鸦嘴里……”他的喘息声越来越轻，而飞马垂落的羽尖仍在冷风里止不住地发抖。";
    }

    function onUpdateScore()
    {
        this.m.Score = 0;
        if (this.inTownOrBusy())
            return;
        try
        {
            if (!this.flightEnabled() || ::World.getTime().Days < 25) return;
            if (::World.Flags.getAsInt("PaleEvt.WoundedPegasusFired") >= 2) return;
            local t = this.playerTileType(), T = ::Const.World.TerrainType;
            if ([T.Plains, T.Hills, T.Steppe, T.Forest, T.LeaveForest, T.AutumnForest].find(t) == null) return;
            this.m.Score = 6;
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
            ::World.Flags.set("PaleEvt.WoundedPegasusFired", ::World.Flags.getAsInt("PaleEvt.WoundedPegasusFired") + 1);
            local liv = this.livingBros();
            this.m.Bro1 = liv.len() > 0 ? ::MSU.Array.rand(liv) : (this.allBros().len() > 0 ? this.allBros()[0] : null);
    }
});
