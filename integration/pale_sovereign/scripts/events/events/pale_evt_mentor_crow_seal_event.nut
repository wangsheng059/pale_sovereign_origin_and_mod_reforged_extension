// P5 World-Map Random Event (event.pale_evt_mentor_crow_seal, Section 5.4).
this.pale_evt_mentor_crow_seal_event <- ::inherit("pale_sovereign/classes/pale_flight_event", {
    function create()
    {
        this.m.ID = "event.pale_evt_mentor_crow_seal";
        this.m.Title = "鸦群衔回的旧印";
        this.m.Cooldown = 32.0 * ::World.getTime().SecondsPerDay;
        this.m.Banner = "evt_mentor_crow_seal.jpg";
        this.initFlightScreens();
    }

    function addFlightOptions( _options )
    {
        local _event = this;
        if (_event.chief() != null)
        {
            _options.push({
                Text = "以指尖冷焰焚去泥垢，读取银戒内镌刻的旧帝国铭文。",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    local c = _event.chief();
                    _event.addXP(c, 220);
                    _event.addStat(c, "Bravery", 1);
                    local S = _event.ps();
                    if (S != null && ("isAscended" in S) && S.isAscended())
                    {
                        _event.giveItem("loot/ancient_gold_coins_item");
                        _event.m.Message = "幽青冷火舔净残蜡，苍白主宰的灵觉瞬间穿透百年岁月，不仅将旧军团调兵暗语尽数纳入记忆，更顺着残魂感应命群鸦从塌墓石缝里刨出了一袋陪葬古币。";
                    }
                    else
                    {
                        _event.m.Message = "幽冷魂火将黑泥与残蜡化作轻烟，戒圈内侧的古帝国密文清晰浮现。你默记下这段失传的封号与军礼，肩头老鸦低鸣一声，振翅重归铅云。";
                    }
                    return "B";
                }
            });
        }
        if (_event.ps().get("Reserve") >= 1)
        {
            _options.push({
                Text = "捻碎一捧骨粉犒赏鸦群，将银戒擦净折算成军饷。（1 防腐尸骸）",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    _event.addAsset("reserve", -1);
                    _event.addAsset("money", ::Math.rand(260, 390));
                    _event.m.Message = "你从骨囊里捻出一撮混着死气的碎骨粉撒向半空，鸦群欢噪着争相啄食。那枚成色极佳的古银印戒随后在沿途商贩手里换回了一袋实打实的克朗。";
                    return "B";
                }
            });
        }
        if (_event.m.Bro2 != null)
        {
            _options.push({
                Text = "随手将擦干净的古银戒抛给旁观发呆的%bro2%。",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    _event.addMood(_event.m.Bro2, 2.0, "意外获赐主帅随手赏下的古银印戒");
                    _event.addStat(_event.m.Bro2, "Bravery", 1);
                    _event.m.Message = "%bro2%手忙脚乱地接住银戒，见你只是淡淡颔首并未收回，顿时喜出望外地将戒指套上拇指。连日与亡灵同行的阴郁一扫而空，腰杆都挺直了三分。";
                    return "B";
                }
            });
        }
    }

    function getMainText()
    {
        return "铅灰色的低云压着荒原古道，几座早已塌平封土的无名荒冢散布在枯草丛间。队伍行至断碑附近时，随军盘旋的寒鸦忽然发出一阵嘶哑急促的群鸣，其中一只生着半截白骨羽翼的老鸦收翅俯冲而下，轻巧地落上你的肩头。它歪着露出骨茬的脑袋，松开铁青色鸟喙，将一枚裹着黑泥与暗红残蜡的古帝国银戒吐进你摊开的掌心。\n\n余下数只荒坟鸦在头顶低空盘旋成环，黑羽簌簌飘落。戒面内侧镌刻着早已被教团史册抹去的旧军团徽记，干裂火漆里似乎还封存着百年前传令官未能送达的一缕残魂执念，身旁几名活人佣兵好奇地探头打量着这枚死鸟献上的古物，肩头那只老鸦也偏着半露白骨的脑袋，黑眼珠一眨不眨地等着你的赏赐或训令。";
    }

    function onUpdateScore()
    {
        this.m.Score = 0;
        if (this.inTownOrBusy())
            return;
        try
        {
            if (!this.isPaleActive() || !this.flightEnabled()) return;
            local crows = this.collectOwnedPets(@(it, h, f) f != null);
            if (crows.len() == 0) return;
            this.m.Score = 7;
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
            local liv = this.livingBros();
            this.m.Bro2 = liv.len() > 0 ? ::MSU.Array.rand(liv) : null;
    }
});
