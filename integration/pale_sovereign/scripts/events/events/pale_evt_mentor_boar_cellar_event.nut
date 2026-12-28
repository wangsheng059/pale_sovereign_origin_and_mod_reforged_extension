// P5 World-Map Random Event (event.pale_evt_mentor_boar_cellar, Section 5.4).
this.pale_evt_mentor_boar_cellar_event <- ::inherit("pale_sovereign/classes/pale_flight_event", {
    function create()
    {
        this.m.ID = "event.pale_evt_mentor_boar_cellar";
        this.m.Title = "铁鬃尸猪的泥坑战利品";
        this.m.Cooldown = 30.0 * ::World.getTime().SecondsPerDay;
        this.m.Banner = "evt_mentor_boar_cellar.jpg";
        this.initFlightScreens();
    }

    function addFlightOptions( _options )
    {
        local _event = this;
        if (_event.chief() != null)
        {
            _options.push({
                Text = "当场抽离泥水阴气，将这具硬朗遗骸炼为优质防腐尸骸。",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    _event.addAsset("reserve", 3);
                    _event.addXP(_event.chief(), 180);
                    _event.m.Message = "地窖淤泥隔绝了空气，将这具老兵骸骨浸养得坚逾硬木。你挥杖点火烘干腐泥、封入防腐咒印，转眼便为尸车添了三份上等骨材。";
                    return "B";
                }
            });
        }
        if (true)
        {
            _options.push({
                Text = "命匠人拆解旧铁甲充作备件，把战利品杂饰清点折现。",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    _event.addAsset("tools", 10);
                    _event.addAsset("money", ::Math.rand(185, 275));
                    _event.m.Message = "弟兄们麻利地卸下遗骸身上尚可锻打的熟铁胸板，又从烂皮袋里倒出一把银币和兽人铜环，算是一笔白捡的行军外快。";
                    return "B";
                }
            });
        }
        if (true)
        {
            _options.push({
                Text = "挑出最厚的几块护胸铁片，交给骑手加固这头功臣的猪铠。",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    if (_event.m.MountEntry != null) _event.repairSingleMountAndArmor(_event.m.MountEntry, 40, 999);
                    if (_event.m.Bro2 != null) _event.addMood(_event.m.Bro2, 1.0, "自家坐骑立功获赏，猪铠加固一新");
                    _event.m.Message = "铁匠把厚实的旧胸甲裁成弧形护板铆在%mountname%肩颈要害处。披上新甲片的巨猪得意地哼哼两声，下回冲阵撞盾只怕更加凶横。";
                    _event.trainMount(["boar_reckless"],["boar_tusk_breaker", "boar_thick_hide"],35);
                    return "B";
                }
            });
        }
    }

    function getMainText()
    {
        return "途经一片早年毁于战火的荒村废墟时，队里那头臭气熏天的重骑【%mountname%】忽然发了蛮性。它无视牵绳阻拦，低头亮出两根粗大泛黄的弯曲獠牙，轰隆一声撞塌了路旁半堵摇摇欲坠的石砌地窖矮墙，连猪带鞍跌进积满黑臭泥水的废窖底翻拱起来。\n\n正当几名佣兵骂骂咧咧地凑到窖口准备下绳拉拽时，这头蛮力惊人的巨猪却甩着满头黑泥自己爬上了断阶——它血盆大口里死死叼着一具披着残破旧铁甲的战死者遗骸，铁鬃缝隙与獠牙尖上还挂着一只装满绿皮兽人铜饰和碎银的烂皮袋。你踱步走近窖边，一眼便看出那具泡在冷泥里的骨架质地竟出奇完整，身上的旧铁甲拆下来也足够铁匠敲打几件好活计，而那头立了功的巨猪正甩着泥尾巴等你发落。";
    }

    function onUpdateScore()
    {
        this.m.Score = 0;
        if (this.inTownOrBusy())
            return;
        try
        {
            if (!this.isPaleActive()) return;
            local t = this.playerTileType(), T = ::Const.World.TerrainType;
            if ([T.Swamp, T.Badlands, T.Plains, T.Steppe, T.Forest, T.LeaveForest, T.AutumnForest].find(t) == null) return;
            local M = this.mounts();
            if (M == null) return;
            local boars = this.collectOwnedMountRecords(@(rec, b) M.Mounts[rec.Mount].Family == "boar");
            if (boars.len() == 0) return;
            this.m.Score = this.mountTraitWeight(boars,["boar_reckless"],7);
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
            local M = this.mounts();
            local boars = M != null ? this.collectOwnedMountRecords(@(rec, b) M.Mounts[rec.Mount].Family == "boar") : [];
            this.m.MountEntry=this.preferredMount(boars,["boar_reckless"]);
            this.m.Bro2 = (this.m.MountEntry != null && this.m.MountEntry.Rider != null) ? this.m.MountEntry.Rider : (this.livingBros().len() > 0 ? this.livingBros()[0] : null);
    }
});
