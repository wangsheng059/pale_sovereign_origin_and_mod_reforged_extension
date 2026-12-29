// P5 World-Map Random Event (event.pale_evt_mentor_skeleton_lord, Section 5.4).
this.pale_evt_mentor_skeleton_lord_event <- ::inherit("pale_sovereign/classes/pale_flight_event", {
    function create()
    {
        this.m.ID = "event.pale_evt_mentor_skeleton_lord";
        this.m.Title = "骷髅王的旧冠与沉默";
        this.m.Cooldown = 20.0 * ::World.getTime().SecondsPerDay;
        this.m.Banner = "evt_mentor_skeleton_lord.jpg";
        this.initFlightScreens();
    }

    function addFlightOptions( _options )
    {
        local _event = this;
        if (::World.Assets.getArmorParts() >= 10 && ::World.Assets.getMoney() >= 100 && _event.m.Bro2 != null)
        {
            _options.push({
                Text = "拨出精钢磨石与金粉，亲自监修其佩剑刃口与王冠骨饰。（10 工具、100 克朗）",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    _event.addAsset("tools", -10);
                    _event.addAsset("money", -100);
                    _event.addStat(_event.m.Bro2, "Bravery", 2);
                    _event.addXP(_event.m.Bro2, 220);
                    _event.repairAllMountArmors(30);
                    _event.m.Message = "磨石刮去重剑缺口，残冠裂痕亦以铜金嵌补严整。当你将寒光凛冽的佩剑重新按回%bro2%骨掌时，这尊古墓统帅霍然起身，凛冽威仪压得整片夜营鸦雀无声。";
                    local knight=_event.m.Bro2, branch=_event.undeadBranchOf(knight);
                    if (["death_knight","barrow_knight","necropolis_knight"].find(branch)!=null)
                    {
                        local keys=["skel_pole_hand","old_saddle","skel_tight_rein"];
                        if (branch=="necropolis_knight" || branch=="barrow_knight") keys.push("skel_dune_marrow");
                        ::PaleSovereign.uevtGiveTrait(_event,knight,keys,65);
                    }
                    return "B";
                }
            });
        }
        if (true)
        {
            _options.push({
                Text = "以骨杖画地为盘，冷言考校其古帝国军团结阵本能。",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    foreach (u in _event.undeadBros())
                        if (_event.isSkeletonBro(u)) _event.addXP(u, 150);
                    if (_event.chief() != null) _event.addXP(_event.chief(), 160);
                    _event.m.Message = "你在灰烬旁划出数道攻防阵线，%bro2%毫厘不差地以剑尖点出侧翼包抄与盾墙变阵关窍。全营骸骨卫士气机相连，进退攻守愈发默契森严。";
                    local e=_event, participants=_event.undeadBros().filter(@(_,b) e.isSkeletonBro(b));
                    if (participants.len()) ::PaleSovereign.uevtGiveTrait(_event,::MSU.Array.rand(participants),["legion_discipline","skel_pole_hand"],50);
                    return "B";
                }
            });
        }
        if (true)
        {
            _options.push({
                Text = "轻按剑脊受其军礼，抬手示意它退回前锋阵位。",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    if (_event.m.Bro2 != null) _event.addStat(_event.m.Bro2, "MeleeDefense", 1);
                    _event.m.Message = "你指尖轻触冰冷剑脊算作允准。%bro2%沉默收剑入鞘，迈着分毫不乱的沉重步伐重归营门暗影，宛如一尊永不疲倦的铁塔。";
                    return "B";
                }
            });
        }
    }

    function getMainText()
    {
        return "深夜篝火只剩暗红余烬，值夜活人早已退去歇息。主帐前忽然响起金铁甲叶井然有序的轻响——麾下高阶骸骨统帅【%bro2%】顶着斑驳暗金旧冠行至火盆三步外，单膝重重叩入冻土，双手托起那柄在连番硬仗中劈出数道细小豁口的古旧重剑，稳稳横呈于你的膝前。\n\n它既不言语，亦无声息，唯有眼眶内两团幽深魂火静静凝视着地面，俨然仍是千年前古帝国军团副将在大战前夕向帝王请赐兵锋的森严军礼。剑脊上的古老铭文在余烬映照下隐现寒光，周围几具普通骷髅卫士也随之齐刷刷垂矛肃立，静候主宰训示；无形军威顺着夜风弥漫开来，连远处拴马桩上的牲口都安静得不敢作声，整座大营宛如重回昔日古帝国军帐点兵之夜。";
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
            local lords = this.undeadBros().filter(@(_, b) ["skeleton_king", "death_knight", "barrow_knight", "necropolis_knight"].find(self.undeadBranchOf(b)) != null || (self.isSkeletonBro(b) && self.undeadTierOf(b) >= 3));
            if (lords.len() == 0) return;
            this.m.Score = this.growthWeight(lords,[],8);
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
            local lords = this.undeadBros().filter(@(_, b) ["skeleton_king", "death_knight", "barrow_knight", "necropolis_knight"].find(self.undeadBranchOf(b)) != null || (self.isSkeletonBro(b) && self.undeadTierOf(b) >= 3));
            this.m.Bro2 = lords.len() > 0 ? this.preferredBro(lords,[]) : (this.undeadBros().len() > 0 ? this.undeadBros()[0] : null);
    }
});
