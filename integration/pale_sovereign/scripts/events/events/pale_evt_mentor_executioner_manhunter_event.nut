// P5 World-Map Random Event (event.pale_evt_mentor_executioner_manhunter, Section 5.4).
this.pale_evt_mentor_executioner_manhunter_event <- ::inherit("pale_sovereign/classes/pale_flight_event", {
    function create()
    {
        this.m.ID = "event.pale_evt_mentor_executioner_manhunter";
        this.m.Title = "镣铐、囚车与刽子手的眼力";
        this.m.Cooldown = 32.0 * ::World.getTime().SecondsPerDay;
        this.m.Banner = "evt_mentor_executioner.jpg";
        this.initFlightScreens();
    }

    function addFlightOptions( _options )
    {
        local _event = this;
        if (::World.Assets.getMoney() >= 50 && _event.m.Bro2 != null)
        {
            _options.push({
                Text = "这番粗野实话倒比伪善者顺耳，赏一壶烈酒任其挑拣上等骨料。（50 克朗）",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    _event.addAsset("money", -50);
                    _event.addAsset("reserve", 4);
                    _event.addMood(_event.m.Bro2, 2.5, "识骨眼力深得主帅赏识，痛饮烈酒");
                    _event.addStat(_event.m.Bro2, "MeleeSkill", 1);
                    _event.addXP(_event.m.Bro2, 170);
                    _event.m.Message = "一壶烧刀子下肚，%bro2%干劲冲天地带人将杂骨剔净、精选出四副筋骨完好的上乘防腐尸骸。和这号天生亲近死气的恶汉打交道，确实省心痛快。";
                    return "B";
                }
            });
        }
        if (_event.livingBros().len() >= 2)
        {
            _options.push({
                Text = "命他去给新入队胆怯的活人讲讲刑场与死人堆里的破胆规矩。",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    local S = _event.ps();
                    local rookies = _event.livingBros().filter(@(_, b) (_event.m.Bro2 == null || b.getID() != _event.m.Bro2.getID()) && !(S != null && ("isAcclimated" in S) && S.isAcclimated(b)));
                    local target = rookies.len() > 0 ? ::MSU.Array.rand(rookies) : _event.m.Bro2;
                    if (target != null)
                    {
                        _event.giveAcclimated(target);
                        _event.addStat(target, "Bravery", 2);
                    }
                    _event.m.Message = "%bro2%拎着镣铐把几个面色发白的新丁拉到尸车旁，连吓带骂地传授了半宿死人不如活人险恶的江湖道理，倒真叫新兵蛋子把心底的怯气练硬了。";
                    return "B";
                }
            });
        }
        if (true)
        {
            _options.push({
                Text = "既说看准了风水，便派他带铁锹去摸查附近那座无名荒坟。",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    _event.giveItem("loot/ancient_gold_coins_item");
                    _event.giveItem("weapons/ancient/ancient_sword");
                    if (_event.m.Bro2 != null) _event.addXP(_event.m.Bro2, 160);
                    _event.m.Message = "老贼看坟的眼力果然毒辣，不到一个时辰便从荒坡塌墓里摸出一柄刃口尚锋的古代直剑与几枚压舌金古币，满载而归。";
                    return "B";
                }
            });
        }
    }

    function getMainText()
    {
        return "战后清点尸车与铁栅囚笼时，几名寻常佣兵躲得远远的，唯独干惯了刀头舔血与掘坟勾当的【%bro2%】正叼着草茎蹲在车辕旁，拿带钩铁尺熟稔地敲打着几具新收骨架的琵琶骨与腿骨，跟旁边同行打赌哪具胚子生前练过重兵器、哪片向阳荒坡底下埋着带甲下葬的军官。\n\n见你披袍走近，这浑身煞气的汉子半点也不怵你周身死气，反倒咧嘴露出黄牙笑道：“大人别听圣教军那帮伪君子瞎嚷嚷！好铁不打钉，好汉死了烂在泥里喂蛆才是暴殄天物——瞧这副宽肩厚肋的架子，只要您点个头，小的今晚就能替您把成色最硬的几副骨料挑出来分门别类码齐，顺道还能替队里那几个见了骨头就腿软的新丁紧紧皮！”旁边几名老油条也跟着低声哄笑附和。";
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
            local S = this.ps();
            local rough = this.livingBros().filter(@(_, b) self.hasCraftKey(b, ["executioner", "manhunter", "graverobber"]) || (S != null && ("isProDeath" in S) && S.isProDeath(b)));
            if (rough.len() == 0) return;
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
            local S = this.ps();
            local rough = this.livingBros().filter(@(_, b) self.hasCraftKey(b, ["executioner", "manhunter", "graverobber"]) || (S != null && ("isProDeath" in S) && S.isProDeath(b)));
            this.m.Bro2 = rough.len() > 0 ? ::MSU.Array.rand(rough) : (this.livingBros().len() > 0 ? this.livingBros()[0] : null);
    }
});
