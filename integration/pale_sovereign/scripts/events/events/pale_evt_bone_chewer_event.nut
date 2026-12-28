// P5 World-Map Random Event (event.pale_evt_bone_chewer, Section 5.4).
this.pale_evt_bone_chewer_event <- ::inherit("pale_sovereign/classes/pale_flight_event", {
    function create()
    {
        this.m.ID = "event.pale_evt_bone_chewer";
        this.m.Title = "啃骨的猎手";
        this.m.Cooldown = 25.0 * ::World.getTime().SecondsPerDay;
        this.m.Banner = "evt_pet_bone_chewer.jpg";
        this.initFlightScreens();
    }

    function addFlightOptions( _options )
    {
        local _event = this;
        if (::World.Assets.getFood() >= 10)
        {
            _options.push({
                Text = "割一块带筋鲜肉把腿骨换回来。（10 食物）",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    _event.takeFood(10);
                    _event.addMoodAllLiving(1.0, "夜半看了一场滑稽的人兽夺骨戏");
                    _event.m.Message = "你笑着让人从伙夫车上切下一条生肉抛过去。那畜生立刻松口扑向鲜肉，%bro1%慢吞吞地捡回满是牙印的胫骨，拿破布擦净口水重新卡回膝臼，引得篝火旁哄笑成一片。";
                    return "B";
                }
            });
        }
        if (_event.isPaleActive() && _event.ps().get("Reserve") >= 1)
        {
            _options.push({
                Text = "从尸车里丢一根闲置杂骨给它当磨牙棒。（1 防腐尸骸）",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    _event.addAsset("reserve", -1);
                    if (_event.m.Bro1 != null) _event.addXP(_event.m.Bro1, 120);
                    _event.m.Message = "你让人从尸骸储备车里抽出一截没人要的粗大腿骨扔进角落。猛兽欢快地叼着新骨头趴下啃咬，%bro1%总算得以安生装好小腿返回哨位。";
                    return "B";
                }
            });
        }
        if (true)
        {
            _options.push({
                Text = "不管闲事，任由%bro1%自己拿铁盾敲它脑门讨回来。",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    if (_event.m.Bro1 != null) _event.addStat(_event.m.Bro1, "MeleeSkill", 1);
                    _event.m.Message = "%bro1%追了三圈后似乎摸清了这畜生的扑跃路数，冷不丁横过铁盾往它脑门上结结实实拍了一记。吃痛的猛兽呜咽着吐出腿骨逃回窝棚，这具骷髅老兵出手的准头倒更利落了几分。";
                    if (::Math.rand(1,100)<=40) _event.removeMountTrait(_event.m.MountEntry,["living_glutton","hyena_bully"]);
                    return "B";
                }
            });
        }
    }

    function getMainText()
    {
        return "后半夜的营火旁忽然响起一阵急促又古怪的咔哒声，既不像林间夜枭，也不像暗哨换岗的脚步。几名裹着毯子还没睡熟的活人弟兄探出脑袋张望，险些把刚喝进嘴里的麦酒喷出来——趁着骷髅老兵%bro1%坐在木箱上拆下旧护胫检修的工夫，营里那头精力过剩的活体猛兽竟偷偷摸过来，一口叼走了它搁在脚边的左小腿骨，夹着尾巴蹿到火堆另一头津津有味地磨起了牙。\n\n%bro1%惨白的下颌骨开合了两下，发出一串毫无情绪的空响。它干脆一手提着圆盾、一手拄着倒转的长矛杆，单脚一蹦一跳地追过去，伸出五根白森森的指骨去抠那畜生的嘴；那家伙却当是在陪它扑咬玩耍，叼着腿骨围着辎重车左右横跳，逗得一圈守夜活人捂着肚子直抽气，就看你出不出面管这桩荒唐官司。";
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
            local skels = this.undeadBros().filter(@(_, b) self.isSkeletonBro(b));
            if (skels.len() == 0) return;
            local M = this.mounts();
            local liveBeasts = M != null ? this.collectOwnedMountRecords(@(rec, b) !M.Mounts[rec.Mount].Undead && ["wolf", "hyena", "wyvern", "gryphon"].find(M.Mounts[rec.Mount].Family) != null) : [];
            local livePets = this.collectOwnedPets(@(it, h, f) !(self.ps() != null && "isCoffin" in self.ps() && self.ps().isCoffin(it)));
            if (liveBeasts.len() == 0 && livePets.len() == 0) return;
            this.m.Score = liveBeasts.len()?this.mountTraitWeight(liveBeasts,["living_glutton", "hyena_bully"],6):6;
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
        local M=this.mounts();
        local liveBeasts = M != null ? this.collectOwnedMountRecords(@(rec, b) !M.Mounts[rec.Mount].Undead && ["wolf", "hyena", "wyvern", "gryphon"].find(M.Mounts[rec.Mount].Family) != null) : [];
        this.m.MountEntry=this.preferredMount(liveBeasts,["living_glutton", "hyena_bully"]);
            local skels = this.undeadBros().filter(@(_, b) self.isSkeletonBro(b));
            this.m.Bro1 = skels.len() > 0 ? ::MSU.Array.rand(skels) : (this.allBros().len() > 0 ? this.allBros()[0] : null);
    }
});
