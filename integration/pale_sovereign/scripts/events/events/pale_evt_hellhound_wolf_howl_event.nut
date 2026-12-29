// P5 World-Map Random Event (event.pale_evt_hellhound_wolf_howl, Section 5.4).
this.pale_evt_hellhound_wolf_howl_event <- ::inherit("pale_sovereign/classes/pale_flight_event", {
    function create()
    {
        this.m.ID = "event.pale_evt_hellhound_wolf_howl";
        this.m.Title = "地狱犬与冥狼的夜半争嚎";
        this.m.Cooldown = 28.0 * ::World.getTime().SecondsPerDay;
        this.m.Banner = "evt_mount_hellhound_howl.jpg";
        this.initFlightScreens();
    }

    function addFlightOptions( _options )
    {
        local _event = this;
        if (true)
        {
            _options.push({
                Text = "冷声喝止争头恶习，将它们拆开重分东西警戒位。",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    if (_event.m.Bro1 != null) _event.addStat(_event.m.Bro1, "Bravery", 1);
                    foreach (b in _event.allBros())
                        if (b.getHitpoints() < b.getHitpointsMax())
                            b.setHitpoints(::Math.min(b.getHitpointsMax(), b.getHitpoints() + 8));
                    _event.m.Message = "一道冷冽号令压下群兽喉间的低吼，%mountname%夹起燃着幽火的尾巴退归各自桩位。周围荒野早已百兽辟易，全团后半夜睡得格外踏实安稳。";
                    _event.trainMount(["wolf_loner", "hound_biting_reins"],["wolf_pack_bond", "hound_cold_flame"],50);
                    return "B";
                }
            });
        }
        if (::World.Assets.getFood() >= 5)
        {
            _options.push({
                Text = "让活人敲着铁盆分丢碎骨与杂肉，拿伙夫规矩镇场。（5 食物）",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    _event.takeFood(5);
                    _event.addMoodAllLiving(1.0, "拿铁盆碎肉把冥狼恶犬训得服服帖帖");
                    _event.m.Message = "伙夫拎着铁勺把行军锅敲得当当乱响，往雪地里抛下几块带血冻肉与碎骨。凶神恶煞的冥狼与地狱犬顿时顾不上争头，乖乖蹲下接食，看得活人弟兄啧啧称奇。";
                    return "B";
                }
            });
        }
        if (true)
        {
            _options.push({
                Text = "放任群兽沿外圈巡嚎一宿，替大营清场威慑宵小。",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    _event.addMoodAllLiving(-0.5, "被冥狼与地狱犬彻夜争嚎吵得睡眠不足");
                    _event.addAsset("money", ::Math.rand(190, 290));
                    _event.addAsset("tools", 10);
                    _event.m.Message = "群兽彻夜幽嚎把活人吵得眼圈发青，但次日拔营时，斥候在二里外的坡后捡到了整套丢弃的盗匪辎重与钱袋——显然有伙不开眼的毛贼被这阵势吓破了胆，连家当都不要便连夜逃了。";
                    _event.trainMount([],["wolf_wood_runner", "hound_ghost_trail"],50);
                    return "B";
                }
            });
        }
    }

    function getMainText()
    {
        return "一轮惨白满月升上荒原脊线时，系兽区忽然爆发出两声截然不同却同样渗人的长嚎。鼻吻间缭绕着幽蓝冷焰的【%mountname%】弓起脊骨，冲着另一头不肯低头的凶恶狼犬亮出森白獠牙，低沉咆哮与凄厉狼嗥在空旷寒夜里层层回荡，分明是在按野兽的老规矩争抢整支狼群的领头席位。\n\n这阵挟着冥府寒意的争嚎穿透帐布，震得营地里的活人弟兄翻来覆去捂耳难眠；可方圆几里内的野狼与夜枭却被吓得鸦雀无声，连草丛里原本窥伺营火的绿眼睛都逃得干干净净。%bro1%揉着布满血丝的眼眶走出帐篷，苦着脸请示要不要去给这帮亡灵恶犬立立规矩，还是索性拿吃食压住它们，省得天亮行军时全团活人都顶着一对黑眼圈。";
    }

    function onUpdateScore()
    {
        this.m.Score = 0;
        if (this.inTownOrBusy())
            return;
        try
        {
            if (::World.getTime().IsDaytime) return;
            local t = this.playerTileType(), T = ::Const.World.TerrainType;
            if ([T.Plains, T.Steppe, T.Snow, T.Tundra, T.SnowyForest, T.Hills, T.Forest].find(t) == null) return;
            local M = this.mounts();
            if (M == null) return;
            local hounds = this.collectOwnedMountRecords(@(rec, b) ["hellhound", "hellwolf_king", "undead_direwolf", "frenzied_hellwolf"].find(rec.Mount) != null || (M.Mounts[rec.Mount].Undead && M.Mounts[rec.Mount].Family == "wolf"));
            if (hounds.len() == 0) return;
            this.m.Score = this.mountTraitWeight(hounds,["wolf_loner", "hound_biting_reins"],7);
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
            local hounds = M != null ? this.collectOwnedMountRecords(@(rec, b) ["hellhound", "hellwolf_king", "undead_direwolf", "frenzied_hellwolf"].find(rec.Mount) != null || (M.Mounts[rec.Mount].Undead && M.Mounts[rec.Mount].Family == "wolf")) : [];
            this.m.MountEntry=this.preferredMount(hounds,["wolf_loner", "hound_biting_reins"]);
            local all = this.allBros();
            this.m.Bro1 = (this.m.MountEntry != null && this.m.MountEntry.Rider != null) ? this.m.MountEntry.Rider : (all.len() > 0 ? ::MSU.Array.rand(all) : null);
    }
});
