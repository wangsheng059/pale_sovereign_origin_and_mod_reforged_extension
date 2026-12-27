// P5 World-Map Random Event (event.pale_evt_mentor_afterlife_pact, Section 5.4).
this.pale_evt_mentor_afterlife_pact_event <- ::inherit("pale_sovereign/classes/pale_flight_event", {
    function create()
    {
        this.m.ID = "event.pale_evt_mentor_afterlife_pact";
        this.m.Title = "烛火下的身后契";
        this.m.Cooldown = 35.0 * ::World.getTime().SecondsPerDay;
        this.m.Banner = "evt_mentor_afterlife_pact.jpg";
        this.initFlightScreens();
    }

    function addFlightOptions( _options )
    {
        local _event = this;
        if (_event.m.Bro2 != null)
        {
            _options.push({
                Text = "提笔签下身后契：生前付足饷银，死后入土或复生悉凭本人遗愿。",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    _event.addMoodAllLiving(1.0, "主帅亲笔立下尊重活人遗愿的身后契");
                    _event.addStat(_event.m.Bro2, "Bravery", 2);
                    _event.tryRemoveNegTraits(_event.m.Bro2, ["trait.paranoid", "trait.dastard", "trait.craven", "trait.insecure", "trait.superstitious"], 65);
                    _event.m.Message = "鲜红火漆盖上羊皮卷，%bro2%紧绷的肩膀顿时松弛下来，郑重将契书贴身收好。主帅守诺重契的消息传遍营房，活人佣兵们心中最大的后顾之忧彻底落了地。";
                    return "B";
                }
            });
        }
        if (_event.chief() != null && _event.m.Bro2 != null)
        {
            _options.push({
                Text = "迎着烛火微微笑问：“凡人寿数不过数十载，何不随我再看百年风云？”",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    local S = _event.ps(), b = _event.m.Bro2;
                    local bold = (S != null && ("isProDeath" in S) && S.isProDeath(b)) || b.getSkills().hasSkill("trait.fearless") || b.getSkills().hasSkill("trait.brave") || b.getSkills().hasSkill("trait.bloodthirsty") || b.getSkills().hasSkill("trait.determined");
                    if (bold)
                    {
                        _event.addStat(b, "Bravery", 3);
                        _event.addMood(b, 1.0, "被主帅超越生死的胸襟折服");
                        _event.m.Message = "%bro2%愣了片刻，忽地哈哈低笑出声，一把吹灭白烛：“若真能随大人百战不死，做鬼也是桩美差！”他大步退下，眼底战意昂扬。";
                    }
                    else
                    {
                        _event.addMood(b, -1.0, "听出主帅有意在身后将其化作亡灵，心底发寒");
                        _event.addStat(_event.chief(), "Bravery", 1);
                        _event.m.Message = "%bro2%脸色微白地咽了口唾沫，匆匆行礼退出了大帐。你吹熄烛火——生死皆在执棋者一念之间，原也无需向凡人多做虚饰。";
                    }
                    return "B";
                }
            });
        }
        if (_event.m.Bro2 != null)
        {
            _options.push({
                Text = "不置可否，随手抛给他一卷止血包扎手记：“先活过下一仗再操心死后。”",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    _event.addAsset("medicine", 8);
                    _event.addXP(_event.m.Bro2, 160);
                    _event.m.Message = "%bro2%接过写满战地保命良方的手记，哑然失笑地摇了摇头，行了一礼便提烛退回营帐研究药方去了。";
                    return "B";
                }
            });
        }
    }

    function getMainText()
    {
        return "深夜更鼓敲过两响，主帅大帐外忽然响起两声不轻不重的叩门声。活人同袍【%bro2%】一手提着两支未点亮的牛油白烛，一手捧着一卷自己拟好的羊皮短契，神色坦然地走进帐内，将蜡烛稳稳立在你的行军案角点亮。\n\n跳动的昏黄烛火映着他眼角的风霜疤痕。他没有绕半句弯子，开门见山地替营里不少活人弟兄问出了心底最犯嘀咕的那句话：“替您卖命领克朗，弟兄们绝无二话。只是刀剑无眼，万一哪天我老死或是战死在泥沟里，大人是打算照规矩让我入土安息，还是也要拿魂火把我拉起来继续扛盾？”帐外风声微歇，隐约似乎还有两三名活人屏着呼吸在阴影里偷听回音，整座营帐里只听得见牛油灯芯燃烧爆开的细微轻响，连案上的羽毛笔尖都映着两点摇晃的烛光。";
    }

    function onUpdateScore()
    {
        this.m.Score = 0;
        if (this.inTownOrBusy())
            return;
        try
        {
            if (!this.isPaleActive()) return;
            local liv = this.livingBros();
            if (liv.len() == 0) return;
            this.m.Score = 12;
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
            local liv = this.livingBros();
            local thinkers = liv.filter(@(_, b) self.hasBgIn(b, ["background.historian", "background.monk", "background.anatomist", "background.retired_soldier", "background.sellsword", "background.hedge_knight", "background.apprentice"]));
            this.m.Bro2 = thinkers.len() > 0 ? ::MSU.Array.rand(thinkers) : (liv.len() > 0 ? ::MSU.Array.rand(liv) : null);
    }
});
