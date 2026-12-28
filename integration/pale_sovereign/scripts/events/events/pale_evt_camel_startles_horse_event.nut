// P5 World-Map Random Event (event.pale_evt_camel_startles_horse, Section 5.4).
this.pale_evt_camel_startles_horse_event <- ::inherit("pale_sovereign/classes/pale_flight_event", {
    function create()
    {
        this.m.ID = "event.pale_evt_camel_startles_horse";
        this.m.Title = "沙海驼铃惊战马";
        this.m.Cooldown = 30.0 * ::World.getTime().SecondsPerDay;
        this.m.Banner = "evt_mount_camel_horse.jpg";
        this.initFlightScreens();
    }

    function addFlightOptions( _options )
    {
        local _event = this;
        if (::World.Assets.getFood() >= 5)
        {
            _options.push({
                Text = "添一份好草料配粗盐砖，让战马与骆驼并槽混喂练胆。（5 食物）",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    _event.takeFood(5);
                    if (_event.m.Bro1 != null) { _event.addXP(_event.m.Bro1, 120); _event.addStat(_event.m.Bro1, "Bravery", 1); }
                    if (_event.m.Bro2 != null && (_event.m.Bro1 == null || _event.m.Bro2.getID() != _event.m.Bro1.getID())) { _event.addXP(_event.m.Bro2, 120); _event.addStat(_event.m.Bro2, "Bravery", 1); }
                    _event.m.Message = "你让人把拌了碎盐的甜干草铺在同一排长槽里，逼着两名骑手一左一右按住自家坐骑同槽进食。起初战马还直打响鼻，啃完半槽草料后便也习惯了身旁的驼铃声。";
                    _event.trainMount(["living_skittish"],["horse_steady_ranks"],35);
                    return "B";
                }
            });
        }
        if (_event.livingBros().filter(@(_, b) _event.hasCraftKey(b, ["groom"]) || _event.hasBgIn(b, ["background.houndmaster", "background.farmhand"])).len() > 0)
        {
            _options.push({
                Text = "让队里熟谙商队牲口习性的老手现场调教。",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    if (_event.m.Bro1 != null) _event.addMood(_event.m.Bro1, 1.0, "马驼混营的麻烦顺利解决");
                    if (_event.m.Bro2 != null) _event.addMood(_event.m.Bro2, 1.0, "马驼混营的麻烦顺利解决");
                    _event.m.Message = "老马夫笑着上前抓了两把混着汗味的旧草垫在马鼻前晃了晃，又拿麻布包住叮当乱响的驼铃舌。三两下老道手法便叫两边牲口安安静静趴窝反刍，两名骑手也讪笑着握了手。";
                    local M=_event.mounts(), pairs=_event.collectOwnedMountRecords(@(r,b) ["horse","pegasus","camel"].find(M.Mounts[r.Mount].Family)!=null);
                    _event.trainMount(["living_skittish","camel_stubborn"],["horse_steady_ranks","camel_steady_gait"],35,_event.preferredMount(pairs,["living_skittish","camel_stubborn"]));
                    return "B";
                }
            });
        }
        if (true)
        {
            _options.push({
                Text = "喝止争吵，按上下风向拉大马厩与驼棚的间距。",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    _event.m.Message = "你沉着脸喝退围观人群，立下战马栓上风、骆驼系下风的行营规矩。两边骑手各自闷头牵开牲口，总算没在营里闹出笑话。";
                    return "B";
                }
            });
        }
    }

    function getMainText()
    {
        return "黄昏卸鞍喂料时分，宿营地北侧的拴马桩那边忽然闹腾得人仰马翻。几峰刚从水洼饮饱水的战驼慢悠悠晃着铜铃经过下风口，那股沙海役畜特有的浓烈臊味一顺风飘过来，旁边并排拴着的北方战马立刻竖直双耳连连暴退，急促响鼻与惊嘶声此起彼伏，乱踢的前蹄险些把整排木制草料槽掀上天。\n\n爱马如命的%bro1%心疼自家坐骑受惊掉膘，冲着牵驼过来的%bro2%破口大骂，嫌那长脖子怪畜生走到哪儿都带一身刺鼻臭汗；%bro2%也毫不示弱地拍着驼鞍反唇相讥，嘲笑北方大马娇气得连半点风沙味都受不住。眼看南北两派骑手挽起袖口就要动老拳，周围看热闹的佣兵已经起哄围了一大圈，连草料筐都被撞翻了两只。";
    }

    function onUpdateScore()
    {
        this.m.Score = 0;
        if (this.inTownOrBusy())
            return;
        try
        {
            local M = this.mounts();
            if (M == null) return;
            local horses = this.collectOwnedMountRecords(@(rec, b) M.Mounts[rec.Mount].Family == "horse" || M.Mounts[rec.Mount].Family == "pegasus");
            local camels = this.collectOwnedMountRecords(@(rec, b) M.Mounts[rec.Mount].Family == "camel");
            if (horses.len() == 0 || camels.len() == 0 || this.allBros().len() < 2) return;
            this.m.Score = this.mountTraitWeight(this.combineMounts(horses,camels),["living_skittish", "camel_stubborn"],7);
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
            local M = this.mounts();
            local horses = M != null ? this.collectOwnedMountRecords(@(rec, b) M.Mounts[rec.Mount].Family == "horse" || M.Mounts[rec.Mount].Family == "pegasus") : [];
            local camels = M != null ? this.collectOwnedMountRecords(@(rec, b) M.Mounts[rec.Mount].Family == "camel") : [];
            this.m.MountEntry=this.preferredMount(horses,["living_skittish"]);
            local all = this.allBros();
            this.m.Bro1 = (horses.len() > 0 && horses[0].Rider != null) ? horses[0].Rider : (all.len() > 0 ? all[0] : null);
            this.m.Bro2 = (camels.len() > 0 && camels[0].Rider != null && (this.m.Bro1 == null || camels[0].Rider.getID() != this.m.Bro1.getID()))
                ? camels[0].Rider
                : (all.len() > 1 ? all[1] : this.m.Bro1);
    }
});
