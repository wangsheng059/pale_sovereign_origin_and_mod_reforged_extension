// P5 World-Map Random Event (event.pale_evt_mentor_nightmare_hooves, Section 5.4).
this.pale_evt_mentor_nightmare_hooves_event <- ::inherit("pale_sovereign/classes/pale_flight_event", {
    function create()
    {
        this.m.ID = "event.pale_evt_mentor_nightmare_hooves";
        this.m.Title = "梦魇兽的冷焰蹄印";
        this.m.Cooldown = 32.0 * ::World.getTime().SecondsPerDay;
        this.m.Banner = "evt_mentor_nightmare_hooves.jpg";
        this.initFlightScreens();
    }

    function addFlightOptions( _options )
    {
        local _event = this;
        if (_event.chief() != null && (::World.Assets.getArmorParts() >= 5 || _event.livingBros().filter(@(_, b) _event.hasCraftKey(b, ["smith"])).len() > 0))
        {
            _options.push({
                Text = "亲手卸去变形旧铁，以魂火淬炼新蹄铁重钉入骨。（5 工具，铁匠在队免耗）",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    local smiths = _event.livingBros().filter(@(_, b) _event.hasCraftKey(b, ["smith"]));
                    local hasSmith = smiths.len() > 0;
                    if (!hasSmith) _event.addAsset("tools", -5);
                    if (_event.m.MountEntry != null)
                    {
                        _event.repairSingleMountAndArmor(_event.m.MountEntry, 999, 999);
                        if (_event.m.MountEntry.Rider != null) _event.addStat(_event.m.MountEntry.Rider, "Bravery", 1);
                    }
                    _event.addXP(_event.chief(), 210);
                    if (hasSmith)
                    {
                        local sm = smiths[0];
                        _event.addXP(sm, 140);
                        _event.m.Message = "队中铁匠" + sm.getName() + "壮着胆子捧来废甲锻打的厚钢坯，由你裹上魂火冷焰直接钉入骨蹄，分毫未耗行军备件。重装新蹄的%mountname%踏地无声，鞍甲亦被修整一新。";
                    }
                    else
                    {
                        _event.m.Message = "你徒手拔下烧变形的旧铁，以掌心魂火将新蹄铁淬出幽蓝冷泽，稳稳钉回坚硬蹄骨。%mountname%轻嘶一声踏灭火星，浑身披挂与脚力皆恢复至巅峰。";
                    }
                    _event.trainMount(["undead_sluggish", "undead_loose_joints"],["horse_steady_ranks", "undead_soulfire"],55);
                    return "B";
                }
            });
        }
        if (true)
        {
            _options.push({
                Text = "拿骨刀刮取一瓶凝在蹄缘的冷焰灰烬，留作军医奇药。",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    _event.addAsset("medicine", 9);
                    if (_event.chief() != null) _event.addXP(_event.chief(), 130);
                    _event.m.Message = "你先替它扳正卡住的旧铁，顺手将蹄缘积聚的幽蓝冷灰尽数刮入瓷瓶。这味极寒灰粉拿来拔除腐毒、封住烧伤创口再好不过。";
                    return "B";
                }
            });
        }
        if (true)
        {
            _options.push({
                Text = "拍了拍它冰冷的颈甲，退后观察其自行收束冷火。",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    if (_event.chief() != null) _event.addXP(_event.chief(), 110);
                    _event.m.Message = "得了主人的安抚，%mountname%不再焦躁刨地，蹄下幽蓝冷焰渐渐敛回骨缝深处，荒原夜色随之重归沉寂。";
                    return "B";
                }
            });
        }
    }

    function getMainText()
    {
        return "深夜荒原寒风凛冽，外圈马厩方向却没有半点篝火，反而浮动着一圈妖异的幽蓝微光。那匹凶名赫赫的亡灵重骑【%mountname%】正焦躁地在原地踏步，每一次铁蹄落下，都在干枯草地上烙出一枚焦黑泛蓝的冷焰圆环。连日长途奔袭与冲阵撞击，已将它右前蹄那块凡铁打造的旧蹄铁烧灼挤压得扭曲变形，走动间发出刺耳的金属刮擦声。\n\n寻常活人马夫远远缩在火堆边无人敢近那团蚀骨冥火，连牵缰老手都怕被冷焰冻伤手指。你披上外袍独自穿过夜雾走近，这匹暴戾的冥府战驹立刻停下刨蹄，喷出一口带着硫磺与墓土寒气的白雾，乖顺地抬起缠绕蓝火的前蹄悬在你面前，碗口大的蹄缘上还凝着一层幽幽发光的极寒灰烬。";
    }

    function onUpdateScore()
    {
        this.m.Score = 0;
        if (this.inTownOrBusy())
            return;
        try
        {
            if (!this.isPaleActive() || ::World.getTime().IsDaytime) return;
            local M = this.mounts();
            if (M == null) return;
            local nm = this.collectOwnedMountRecords(@(rec, b) ["nightmare", "hellfire_destrier"].find(rec.Mount) != null);
            if (nm.len() == 0) return;
            this.m.Score = this.mountTraitWeight(nm,["undead_sluggish", "undead_loose_joints"],8);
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
            local M = this.mounts();
            local nm = M != null ? this.collectOwnedMountRecords(@(rec, b) ["nightmare", "hellfire_destrier"].find(rec.Mount) != null) : [];
            this.m.MountEntry=this.preferredMount(nm,["undead_sluggish", "undead_loose_joints"]);
            local smiths = this.livingBros().filter(@(_, b) self.hasCraftKey(b, ["smith"]));
            this.m.Bro2 = smiths.len() > 0 ? ::MSU.Array.rand(smiths) : ((this.m.MountEntry != null && this.m.MountEntry.Rider != null) ? this.m.MountEntry.Rider : null);
    }
});
