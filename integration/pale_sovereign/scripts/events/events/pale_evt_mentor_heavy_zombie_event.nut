// P5 World-Map Random Event (event.pale_evt_mentor_heavy_zombie, Section 5.4).
this.pale_evt_mentor_heavy_zombie_event <- ::inherit("pale_sovereign/classes/pale_flight_event", {
    function create()
    {
        this.m.ID = "event.pale_evt_mentor_heavy_zombie";
        this.m.Title = "尸山巨像与断轴大车";
        this.m.Cooldown = 20.0 * ::World.getTime().SecondsPerDay;
        this.m.Banner = "evt_mentor_heavy_zombie.jpg";
        this.initFlightScreens();
    }

    function addFlightOptions( _options )
    {
        local _event = this;
        if (_event.m.Bro2 != null && (_event.ps().get("Reserve") >= 1 || _event.livingBros().filter(@(_, b) _event.hasCraftKey(b, ["tailor"])).len() > 0))
        {
            _options.push({
                Text = "当场取浸蜡防腐粗线替它重缝肩背，加固崩裂肌腱。（1 防腐尸骸，裁缝在队免耗）",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    local tailors = _event.livingBros().filter(@(_, b) _event.hasCraftKey(b, ["tailor"]));
                    local hasTailor = tailors.len() > 0;
                    if (!hasTailor) _event.addAsset("reserve", -1);
                    local u = _event.m.Bro2;
                    u.setHitpoints(u.getHitpointsMax());
                    _event.addStat(u, "Hitpoints", 2);
                    _event.addXP(u, 170);
                    if (hasTailor)
                    {
                        _event.addXP(tailors[0], 130);
                        _event.m.Message = "随军裁缝" + tailors[0].getName() + "掏出双股油蜡牛筋线，以十字锁边针法把%bro2%崩开的肩胛缝得严丝合缝，没费半点额外骨肉储备，反令这尊巨像皮肉更为紧实耐劈。";
                    }
                    else
                    {
                        _event.m.Message = "你命人填补新肌、引魂火锁紧双层防腐麻线。%bro2%满身黑泥地活动了一下重缝后的粗壮臂膀，皮肉骨骼较先前更加厚重结实。";
                    }
                    ::PaleSovereign.uevtCleanseOrTeach(_event,u,["zombie_holy_dread","zombie_leaden_gait"],["zombie_bulwark_mass","zombie_crooked_neck"],65);
                    return "B";
                }
            });
        }
        if (true)
        {
            _options.push({
                Text = "趁它稳稳扛住车厢底盘，命工匠迅速抽换备轴并拆收废铁。",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    _event.addAsset("tools", 10);
                    if (_event.m.Bro2 != null) _event.addXP(_event.m.Bro2, 120);
                    _event.m.Message = "有这尊不知疲倦的人形千斤顶托着车底，匠人们不到半刻钟便换好了新木轴，还把旧轴上包箍的熟铁片尽数拆作军备工具。";
                    return "B";
                }
            });
        }
        if (true)
        {
            _options.push({
                Text = "省下储备不作大修，只抹上尸油让伤口自行慢慢收口。",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    if (_event.chief() != null) _event.addXP(_event.chief(), 100);
                    _event.m.Message = "常驻重尸本就不知痛楚。你只命人在翻卷皮肉处抹了一把防雨黑油，队伍便推着修好的大车赶在天黑前走出了泥沼。";
                    return "B";
                }
            });
        }
    }

    function getMainText()
    {
        return "暴雨冲垮了低洼处的旧土路，满载防腐尸骸与铁器辎重的主力大车在半坡烂泥坑里咔嚓一声压断了后轴。沉重车厢当场歪斜着陷进半人深的粘稠黄泥，十几名活人佣兵挂上麻绳喊破了喉咙，脚底打滑摔成滚地葫芦，大车却纹丝不动，眼看天黑前就要被困死在荒野泥坡上。\n\n未等你开口催促，队列后方体魄犹如攻城重锤的【%bro2%】忽然迈着沉闷步伐踏入泥坑。这具高大魁梧的重型行尸一声不吭地弯腰钻进车厢底盘下，拿宽阔灰青的脊背硬生生顶住横梁，在一阵令人牙酸的骨骼重压与麻线崩裂声中，竟凭一己蛮力将整辆大车稳稳扛离了泥潭，只是肩背几道承力缝线也随之崩开翻卷，露出底下浸着黑血的粗壮肌腱。";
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
            local heavyZ = this.undeadBros().filter(@(_, b) ["bloated_corpse", "fallen_hero", "dread_corpse_lord", "corpse_colossus"].find(self.undeadBranchOf(b)) != null || (self.isPermanentZombieBro(b) && self.undeadTierOf(b) >= 2));
            if (heavyZ.len() == 0) return;
            this.m.Score = this.growthWeight(heavyZ,["trait.pale_zombie_holy_dread", "trait.pale_zombie_leaden_gait"],8);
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
            local heavyZ = this.undeadBros().filter(@(_, b) ["bloated_corpse", "fallen_hero", "dread_corpse_lord", "corpse_colossus"].find(self.undeadBranchOf(b)) != null || (self.isPermanentZombieBro(b) && self.undeadTierOf(b) >= 2));
            this.m.Bro2 = heavyZ.len() > 0 ? this.preferredBro(heavyZ,["trait.pale_zombie_holy_dread", "trait.pale_zombie_leaden_gait"]) : (this.undeadBros().len() > 0 ? this.undeadBros()[0] : null);
    }
});
