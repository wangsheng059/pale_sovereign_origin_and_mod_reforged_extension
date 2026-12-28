// P5 World-Map Random Event (event.pale_evt_bone_wing_watch, Section 5.4).
this.pale_evt_bone_wing_watch_event <- ::inherit("pale_sovereign/classes/pale_flight_event", {
    function create()
    {
        this.m.ID = "event.pale_evt_bone_wing_watch";
        this.m.Title = "不眠的骨翼守夜";
        this.m.Cooldown = 25.0 * ::World.getTime().SecondsPerDay;
        this.m.Banner = "evt_flight_bone_watch.jpg";
        this.initFlightScreens();
    }

    function addFlightOptions( _options )
    {
        local _event = this;
        if (_event.m.Bro1 != null)
        {
            _options.push({
                Text = "让惊魂甫定的%bro1%替骨翼拂去寒露与枯枝，破除惧意。",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    local cured = _event.tryRemoveNegTraits(_event.m.Bro1, ["trait.dastard", "trait.craven", "trait.fainthearted", "trait.superstitious", "trait.insecure"], 55);
                    if (!cured) _event.giveAcclimated(_event.m.Bro1);
                    _event.addStat(_event.m.Bro1, "Bravery", 2);
                    _event.addMood(_event.m.Bro1, 1.0, "得骨翼暗哨救下一命");
                    _event.m.Message = "%bro1%咽了口唾沫，壮着胆子伸手替那具冰冷的骨翼摘去挂在羽架上的枯刺。发觉这头亡灵飞兽只是安静地偏过骨颅任他拾掇，他心底对死物的最后一丝寒意也随之烟消云散。";
                    local wing=_event.m.MountEntry;
                    if (wing!=null) _event.trainMount(["undead_sluggish","fly_brittle_wings"],_event.mounts().Mounts[wing.Record.Mount].Family=="giant_bat"?["bat_silent_wings"]:["fly_broad_wings"],30);
                    return "B";
                }
            });
        }
        if (true)
        {
            _options.push({
                Text = "趁骨翼锁死敌踪，率轻骑顺藤摸瓜端掉匪徒前哨。",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    local loot = ::Math.rand(180, 320);
                    _event.addAsset("money", loot);
                    _event.addAsset("tools", 8);
                    if (_event.m.Bro1 != null) _event.addXP(_event.m.Bro1, 140);
                    _event.m.Message = "亡灵飞兽悄无声息地滑入树冠高处引路，你们没费多少工夫便摸到匪探歇脚的林间暗窝。几名毛贼连鞋都顾不上穿便四散奔逃，把抢来的钱袋和工具箱全留在了火堆旁。";
                    return "B";
                }
            });
        }
    }

    function getMainText()
    {
        return "连日冒雨急行把活人弟兄的精力榨得一干二净。三更天寒露一下，轮到盯防林道暗哨的%bro1%抱着长矛靠在老树根上，沉重的眼皮不知不觉便粘在了一处，连黑林荆棘丛里悄无声息摸近的三道弯腰黑影都没能察觉半分。\n\n就在领头摸营匪探咬住短匕、准备割断警戒绳的刹那，高枝浓影里忽然滑下一片毫无风声的惨白骨翼——营中的亡灵飞兽不知何时立在了哨位上方，冰冷坚硬的骨喙咔嚓、咔嚓连叩三下%bro1%的铁盔顶，眼窝里两点幽青微光死死钉在十步外的灌木丛上。猛然惊醒的%bro1%浑身汗毛倒竖，翻身挺矛大喝，那伙匪探见行迹败露，仓皇丢下探路行囊钻回夜林深处。闻声赶来的巡营弟兄举起火把，只见那具骨翼仍静静立在枯枝上望着匪徒逃窜的方向。";
    }

    function onUpdateScore()
    {
        this.m.Score = 0;
        if (this.inTownOrBusy())
            return;
        try
        {
            if (!this.isPaleActive() || !this.flightEnabled() || ::World.getTime().IsDaytime) return;
            local M = this.mounts();
            local udFly = M != null ? this.collectOwnedMountRecords(@(rec, b) M.Mounts[rec.Mount].Undead && ("Flight" in ::PaleSovereign) && ::PaleSovereign.Flight.isFlyingMount(rec.Mount)) : [];
            local crowPets = this.collectOwnedPets(@(it, h, f) f != null && (f.key == "pale_barrow_crows" || f.key == "rf_draugr_frost_raven" || f.key == "vampiric_bat"));
            local liv = this.livingBros();
            if ((udFly.len() == 0 && crowPets.len() == 0) || liv.len() == 0) return;
            this.m.Score = udFly.len()?this.mountTraitWeight(udFly,["undead_sluggish", "fly_brittle_wings"],7):7;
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
        local M=this.mounts();
        local udFly = M != null ? this.collectOwnedMountRecords(@(rec, b) M.Mounts[rec.Mount].Undead && ("Flight" in ::PaleSovereign) && ::PaleSovereign.Flight.isFlyingMount(rec.Mount)) : [];
        this.m.MountEntry=this.preferredMount(udFly,["undead_sluggish", "fly_brittle_wings"]);
            local liv = this.livingBros();
            local timid = liv.filter(@(_, b) b.getSkills().hasSkill("trait.dastard") || b.getSkills().hasSkill("trait.craven") || b.getSkills().hasSkill("trait.fainthearted") || b.getSkills().hasSkill("trait.superstitious") || b.getSkills().hasSkill("trait.insecure"));
            this.m.Bro1 = timid.len() > 0 ? ::MSU.Array.rand(timid) : (liv.len() > 0 ? ::MSU.Array.rand(liv) : (this.allBros().len() > 0 ? this.allBros()[0] : null));
    }
});
