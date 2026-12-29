// P5 World-Map Random Event (event.pale_evt_mentor_holy_stare, Section 5.4).
this.pale_evt_mentor_holy_stare_event <- ::inherit("pale_sovereign/classes/pale_flight_event", {
    function create()
    {
        this.m.ID = "event.pale_evt_mentor_holy_stare";
        this.m.Title = "圣兽的凝视";
        this.m.Cooldown = 35.0 * ::World.getTime().SecondsPerDay;
        this.m.Banner = "evt_mentor_holy_stare.jpg";
        this.initFlightScreens();
    }

    function addFlightOptions( _options )
    {
        local _event = this;
        if (_event.chief() != null)
        {
            _options.push({
                Text = "寸步不退，以主宰意志正面压垮这头圣兽的傲骨。",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    local c = _event.chief(), S = _event.ps();
                    local strong = c.getBaseProperties().Bravery >= 80 || (S != null && ("isAscended" in S) && S.isAscended());
                    if (strong)
                    {
                        _event.addStat(c, "Bravery", 2);
                        _event.addXP(c, 220);
                        _event.m.Message = "你迎着那双熔金兽瞳向前踏出半步，深渊般的死寂威压如寒潮倾泻而下。%mountname%紧绷的羽翼剧烈颤抖了片刻，终究发出一声低咽，屈起前膝向你缓缓垂下了高傲的头颅。";
                    }
                    else
                    {
                        _event.lightScratch(c, 0.08);
                        _event.addXP(c, 160);
                        _event.m.Message = "两股截然相反的力量在尺许之间硬撼，残存的祝圣余威震得你腕骨微麻，而%mountname%也被死气逼退两步。虽未当场折服，它眼中的桀骜已消去了大半。";
                    }
                    if (strong) S.uevtHolyCure(_event,55);
                    return "B";
                }
            });
        }
        if (_event.m.Bro2 != null)
        {
            _options.push({
                Text = "唤%bro2%上前套上熟皮遮眼罩，免它徒耗体力。",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    _event.addMood(_event.m.Bro2, 1.0, "主帅体恤坐骑，未对祝圣灵兽强施辣手");
                    _event.addXP(_event.m.Bro2, 120);
                    _event.m.Message = "你收敛袖间死气退开半步，示意%bro2%上前用黑皮眼罩遮住圣兽视线。失去目标的%mountname%喷出一口白气，在熟识的活人拍抚下渐渐安静下来。";
                    return "B";
                }
            });
        }
        if (true)
        {
            _options.push({
                Text = "命匠人打好刻符冥铁脚镣，留作日后魂炉堕圣之备。",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    _event.addAsset("reserve", 2);
                    _event.m.Message = "神圣与否，进了魂炉都不过是一副上好骨架。你命人给栏桩加上浸过尸油的重铁链，顺便清点封存好堕圣所需的辅料，等回堡后再彻底抹去它身上的教团烙印。";
                    return "B";
                }
            });
        }
    }

    function getMainText()
    {
        return "傍晚巡视系兽栏时，原本安静进食的祝圣灵兽【%mountname%】在嗅到你袍角气息的瞬间骤然停住动作。它缓缓转过修长健硕的颈项，双翼边缘根根白羽如钢针般绷紧，喉咙深处滚出闷雷般的低沉轰鸣，一双澄澈如熔金的眼瞳穿过昏暗暮色，不闪不避地死死钉在你袖口下流转的死灵阴气上。\n\n空气里仿佛有看不见的教团圣印残余与你的魂火无声碰撞，周围几头寻常驮畜吓得缩向栏角，连值守的骷髅兵眼眶魂火都被逼得微微摇晃。负责喂料的活人骑手%bro2%赶紧提着遮眼皮罩跑过来待命，却也不敢贸然插进这一人一兽紧绷如弓弦的对峙之间，生怕一个不慎惹怒了圣兽或是触了主帅的霉头，马栏外几名路过的弟兄也纷纷停步屏息。";
    }

    function onUpdateScore()
    {
        this.m.Score = 0;
        if (this.inTownOrBusy())
            return;
        try
        {
            if (!this.isPaleActive()) return;
            local M = this.mounts();
            if (M == null) return;
            local holy = this.collectOwnedMountRecords(@(rec, b) ["sanctum_gryphon", "sanctum_pegasus", "unicorn"].find(rec.Mount) != null || (M.Mounts[rec.Mount].Consecrated && !M.Mounts[rec.Mount].Undead));
            if (holy.len() == 0) return;
            this.m.Score = ::PaleSovereign.EventGrowth.negativeMatches(this.undeadBros(),["trait.pale_zombie_holy_dread","trait.pale_ghost_sanctum_burn"]).len()?10.5:7;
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
            local holy = M != null ? this.collectOwnedMountRecords(@(rec, b) ["sanctum_gryphon", "sanctum_pegasus", "unicorn"].find(rec.Mount) != null || (M.Mounts[rec.Mount].Consecrated && !M.Mounts[rec.Mount].Undead)) : [];
            this.m.MountEntry=this.preferredMount(holy,[]);
            local liv = this.livingBros();
            this.m.Bro2 = (this.m.MountEntry != null && this.m.MountEntry.Rider != null && !this.m.MountEntry.Rider.getFlags().has("undead"))
                ? this.m.MountEntry.Rider
                : (liv.len() > 0 ? ::MSU.Array.rand(liv) : null);
    }
});
