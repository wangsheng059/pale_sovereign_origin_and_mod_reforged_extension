// P5 World-Map Random Event (event.pale_evt_sand_vulture, Section 5.4).
this.pale_evt_sand_vulture_event <- ::inherit("pale_sovereign/classes/pale_flight_event", {
    function create()
    {
        this.m.ID = "event.pale_evt_sand_vulture";
        this.m.Title = "沙海驯鹫人";
        this.m.Cooldown = 40.0 * ::World.getTime().SecondsPerDay;
        this.m.Banner = "evt_flight_sand_vulture.jpg";
        this.initFlightScreens();
    }

    function addFlightOptions( _options )
    {
        local _event = this;
        if (::World.Assets.getMoney() >= 950 && ::World.Assets.getFood() >= 12)
        {
            _options.push({
                Text = "付足银钱与肉干，买下这头葬沙腐鹫。（950 克朗、12 食物）",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    _event.addAsset("money", -950);
                    _event.takeFood(12);
                    _event.giveMount("carrion_vulture",100,["vulture_carrion_nose","vulture_thermal"]);
                    _event.m.Message = "驯鹫人接过钱袋与风干肉块，反手解开石柱上的铁环。那头葬沙腐鹫抖落羽间黄沙，喉间滚出低沉的咕噜声，温顺地跟在了战团辎重侧翼。";
                    return "B";
                }
            });
        }
        if (_event.m.Bro1 != null && ::World.Assets.getMoney() >= 450)
        {
            _options.push({
                Text = "列阵驱散尾随的沙盗，替他解围换取腐鹫。（450 克朗）",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    _event.addAsset("money", -450);
                    _event.giveMount("carrion_vulture");
                    _event.addXP(_event.m.Bro1, 150);
                    if (::Math.rand(1, 100) <= 35) _event.lightScratch(_event.m.Bro1, 0.10);
                    _event.m.Message = "你们分出几名精锐绕过沙脊突袭，几轮箭矢与重刃便将窥伺的沙盗撵得丢盔弃甲。驯鹫人守诺收下折半的押金，把披好笼头的葬沙腐鹫交到了%bro1%手里。";
                    return "B";
                }
            });
        }
        if (::World.Assets.getMoney() >= 280)
        {
            _options.push({
                Text = "买下一束焦边黑羽留作工匠材料。（280 克朗）",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    _event.addAsset("money", -280);
                    _event.giveItem("misc/ash_vulture_feathers_item");
                    _event.m.Message = "你只掏钱换走了他鞍袋里收集的灰烬黑羽。羽毛边缘焦卷却轻韧耐火，拿去剥制师铺子或炉台都派得上用场。";
                    return "B";
                }
            });
        }
        if (true)
        {
            _options.push({
                Text = "不沾这股尸臭，绕开断垣赶路。",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    _event.m.Message = "风里混杂的腐肉腥气令人反胃，你示意队伍压低帽檐绕过废墟。身后三头腐鹫齐齐歪过秃颈，目送你们没入热浪翻滚的沙脊。";
                    return "B";
                }
            });
        }
    }

    function getMainText()
    {
        return "正午滚烫的热风卷着黄沙，拍打在干涸古驿站倾颓的土砖断垣上。残墙投下的窄小阴影里拴着三头脖颈赤裸、满身沙尘的庞大腐鹫，它们低垂着铁钩般的阴冷弯喙，正慢条斯理地啄食一具风干发黑的骆驼胁骨，粗壮趾爪在沙砾上刮出刺耳声响。一名用黑麻布把脸裹得只剩双眼的沙海驯鹫人盘腿坐在坍塌石柱上，手里掂着一把切腐肉的豁口弯刀。\n\n见你们没有立刻拔刀的意思，他用沙哑干涩的喉音开了口：“城邦里的贵人嫌腐鹫晦气，不准这宝贝进集市，可真到了断水死人的深沙海里，它比娇贵的战马扛造十倍。我这头刚套上熟皮笼头的葬沙腐鹫可以匀给你们——要么拿克朗和肉干来换，要么替我把沙丘背面那伙盯了我半宿的沙盗赶跑；若只想买几根耐火的灰烬黑羽，也随你们挑。”";
    }

    function onUpdateScore()
    {
        this.m.Score = 0;
        if (this.inTownOrBusy())
            return;
        try
        {
            if (!this.flightEnabled() || ::World.getTime().Days < 18) return;
            local t = this.playerTileType(), T = ::Const.World.TerrainType;
            if ([T.Desert, T.Badlands, T.Oasis].find(t) == null) return;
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
            local all = this.allBros();
            this.m.Bro1 = all.len() > 0 ? ::MSU.Array.rand(all) : null;
    }
});
