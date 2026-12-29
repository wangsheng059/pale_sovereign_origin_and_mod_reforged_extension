// P5 World-Map Random Event (event.pale_evt_rain_rotted_wings, Section 5.4).
this.pale_evt_rain_rotted_wings_event <- ::inherit("pale_sovereign/classes/pale_flight_event", {
    function create()
    {
        this.m.ID = "event.pale_evt_rain_rotted_wings";
        this.m.Title = "雨夜发胀的腐龙膜";
        this.m.Cooldown = 25.0 * ::World.getTime().SecondsPerDay;
        this.m.Banner = "evt_flight_rain_rotted.jpg";
        this.initFlightScreens();
    }

    function addFlightOptions( _options )
    {
        local _event = this;
        if (::World.Assets.getMedicine() >= 8)
        {
            _options.push({
                Text = "架起火盆，耗费药草与蜂蜡熏蒸封边。（8 医药）",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    _event.addAsset("medicine", -8);
                    if (_event.m.MountEntry != null) _event.repairSingleMountAndArmor(_event.m.MountEntry, 25, 20);
                    _event.addMoodAllLiving(0.5, "腐臭翼膜被药烟封蜡压住");
                    _event.m.Message = "你命人支起炭盆熬化蜂蜡与苦艾，将发胀的翼膜接缝逐寸烘干涂封。苦涩的药烟很快压下了酸腐恶臭，加固后的革膜反倒比先前更耐雨水冲刷。";
                    _event.trainMount(["fly_brittle_wings", "undead_loose_joints"],["undead_salted"],50);
                    return "B";
                }
            });
        }
        if (true)
        {
            _options.push({
                Text = "省下药材捏鼻硬扛，行军打仗哪有不闻臭味的道理。",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    foreach (b in _event.livingBros())
                    {
                        if (_event.hasBgIn(b, ["background.butcher", "background.gravedigger", "background.graverobber", "background.anatomist"]))
                            _event.addMood(b, 0.5, "对着满营腐臭谈笑自若");
                        else
                            _event.addMood(b, -1.0, "雨夜被发胀腐膜的恶臭熏得难以下咽");
                    }
                    _event.m.Message = "你没有为这点臭气浪费珍贵的军医药草。寻常活人弟兄捂着鼻子苦熬了一宿，倒是那几个屠夫与掘墓汉子吃得津津有味，还顺手替大伙儿多喝了半锅肉汤。";
                    return "B";
                }
            });
        }
    }

    function getMainText()
    {
        return "连绵了整整两昼夜的冷雨把沼泽边缘的泥道泡成了一锅黑粥。湿冷潮气顺着油布棚顶直往里钻，系在辎重车侧翼的【%mountname%】被雨水浸透了全身，半腐的灰褐残膜与死皮渐渐发白泡胀，用粗铁丝与麻绳穿缀起来的骨翼接缝处不断渗出浑浊尸水，一股令人窒息的酸腐恶臭贴着地面水雾笼罩了整片宿营地。\n\n几名刚从锅边盛了热肉汤的活人佣兵才喝了一口，便扔下木碗扶着树干干呕起来，连马厩另一头的驮畜都不安地直打响鼻。唯独队里几个屠夫与掘墓出身的老油条面不改色，还拿木勺敲着碗边打趣，问要不要趁热给这头大家伙刮两刀腐油下来添灯。若不趁早熏干封住破口，再淋上半宿冷雨，那两扇拼缝起来的骨翼怕是连鞍带都要一并沤烂。";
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
            if ([T.Swamp, T.Forest, T.LeaveForest, T.AutumnForest].find(t) == null && ::World.getTime().IsDaytime) return;
            local M = this.mounts();
            if (M == null) return;
            local rotMounts = this.collectOwnedMountRecords(@(rec, b) M.Mounts[rec.Mount].Undead && (M.Mounts[rec.Mount].Family == "wyvern" || rec.Mount.find("rotten") != null || M.Mounts[rec.Mount].Family == "vulture" || M.Mounts[rec.Mount].Family == "giant_bat"));
            if (rotMounts.len() == 0 || this.livingBros().len() == 0) return;
            this.m.Score = this.mountTraitWeight(rotMounts,["undead_miasma", "undead_loose_joints", "fly_brittle_wings"],7);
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
            local M = this.mounts();
            local rotMounts = M != null ? this.collectOwnedMountRecords(@(rec, b) M.Mounts[rec.Mount].Undead) : [];
            this.m.MountEntry=this.preferredMount(rotMounts,["undead_miasma", "undead_loose_joints", "fly_brittle_wings"]);
            local pro = this.livingBros().filter(@(_, b) self.hasBgIn(b, ["background.butcher", "background.gravedigger", "background.graverobber", "background.anatomist"]));
            this.m.Bro1 = pro.len() > 0 ? ::MSU.Array.rand(pro) : (this.livingBros().len() > 0 ? this.livingBros()[0] : null);
    }
});
