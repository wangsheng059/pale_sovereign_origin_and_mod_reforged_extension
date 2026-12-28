// P5 World-Map Random Event (event.pale_evt_mentor_sky_gaze, Section 5.4).
this.pale_evt_mentor_sky_gaze_event <- ::inherit("pale_sovereign/classes/pale_flight_event", {
    function create()
    {
        this.m.ID = "event.pale_evt_mentor_sky_gaze";
        this.m.Title = "俯瞰群山的一瞥";
        this.m.Cooldown = 40.0 * ::World.getTime().SecondsPerDay;
        this.m.Banner = "evt_mentor_sky_gaze.jpg";
        this.initFlightScreens();
    }

    function addFlightOptions( _options )
    {
        local _event = this;
        if (_event.chief() != null)
        {
            _options.push({
                Text = "借高空视野默记群山关隘、暗道与各城补给走向。",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    local c = _event.chief();
                    _event.addStat(c, "Bravery", 2);
                    _event.addXP(c, 240);
                    _event.m.Message = "你悬停于云隙之间，将数十里内的险隘伏击点、水源渡口与商队车辙一一烙印入脑。待收翼落回阵前时，接下来半月的行军方略已成竹在胸。";
                    _event.trainMount(["raptor_ground_shy"],["fly_tailwind", "fly_broad_wings"],35);
                    return "B";
                }
            });
        }
        if (_event.chief() != null)
        {
            _options.push({
                Text = "凭风俯望这片终将易主的旧疆土，令全军仰望主帅旗影。",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    local c = _event.chief();
                    local S = _event.ps();
                    local asc = S != null && ("isAscended" in S) && S.isAscended();
                    _event.addStat(c, "Initiative", 1);
                    _event.addStat(c, "Bravery", 1);
                    _event.addMoodAllLiving(1.0, "仰望主帅驭飞兽凌驾群山之巅的威仪");
                    if (asc)
                    {
                        _event.m.Message = "你立于鞍上低语：“凡王筑墙以拒岁月，殊不知苍穹与白骨皆无尽期。”云层下仰头望见的活人佣兵纷纷按剑低首，深知自己追随的已是凌驾凡俗王权的不朽之主。";
                    }
                    else
                    {
                        _event.m.Message = "你迎着凛冽山风轻抚鞍桥：“总有一日，那些高墙里的钟声都要为苍白旗帜而鸣。”地面队列里仰头观望的活人弟兄士气大振，连行军脚步都加快了几分。";
                    }
                    return "B";
                }
            });
        }
    }

    function getMainText()
    {
        local S = this.ps();
        if (S != null && ("isAscended" in S) && S.isAscended())
            return "山脊罡风呼啸着卷过千仞冰峰，你微抬白骨指节，座下【%mountname%】巨翼轰然舒展，驮着已褪尽凡胎的苍白主宰直上云霄。高空足以冻僵活人血脉的酷寒穿行于你的冠冕与骨袍之间，却激不起半点喘息与战栗，天地间唯有双翼破风的雷鸣在群峰间回响。\n\n垂目俯视，山隘间行进的苍白军团犹如一条沉默蔓延的冥府骨河，严整阵列在雪原上拉出森冷阴影；极目远眺，凡人诸侯赖以苟安的坚城高墙与烽火台，在苍白主宰不朽的幽蓝魂瞳里渺小得如同孩童堆砌的沙砾。百年王朝更迭不过云影掠地，整片旧疆土的命脉已在你掌下纤毫毕现，山道上无论活人佣兵还是森森骸骨，皆在云下巨翼投落的阴影中肃然前行，仰望着统御生死的君王凌空巡疆。";
        return "山脊冷风呼啸着掠过陡峭隘口，你轻磕镫环，座下【%mountname%】双翼猛振，驮着你破开铅灰色的低垂云雾直上高天。耳畔嘈杂的车轮声与凡人喘息迅速远去，天地间只余高空凛冽的罡风与宽大翼膜拍击气流的沉稳声响。\n\n垂目俯瞰，崎岖山道上蜿蜒前行的苍白军团已化作一条细长的白骨长蛇，玄黑战旗在雪线与苍松之间如墨点浮动；更远处的平原尽头，凡人领主的城堡与村落灯火微弱如豆，城墙与壕沟在千尺高空下不过是泥地上几道浅浅划痕。尚存血肉温热的胸膛在稀薄寒风里缓缓起伏，山河形势与生死棋局从未如此刻般一目了然，连地面仰首观望的活人部属也停下脚步，屏息望着云端的主帅身影，等待高天之上落下的下一道号令。";
    }

    function onUpdateScore()
    {
        this.m.Score = 0;
        if (this.inTownOrBusy())
            return;
        try
        {
            if (!this.isPaleActive() || !this.flightEnabled()) return;
            local c = this.chief(), M = this.mounts();
            if (c == null || M == null) return;
            local rec = M.getBoundRecord(c);
            if (rec == null || !M.isKnown(rec) || rec.Wreck || rec.Dur <= 0) return;
            if (!("Flight" in ::PaleSovereign) || !::PaleSovereign.Flight.isFlyingMount(rec.Mount)) return;
            local t = this.playerTileType(), T = ::Const.World.TerrainType;
            if ([T.Mountains, T.Hills, T.Snow, T.Tundra, T.SnowyForest].find(t) == null) return;
            this.m.Score = this.mountTraitWeight([{Record=rec,Rider=c,Item=null}],["raptor_ground_shy"],8);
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
            local c = this.chief(), M = this.mounts();
            this.m.Bro1 = c;
            if (c != null && M != null)
            {
                local rec = M.getBoundRecord(c);
                if (rec != null && M.isKnown(rec))
                    this.m.MountEntry = { Record = rec, Rider = c, Item = null };
            }
            if (this.m.MountEntry == null && M != null)
            {
                local anyFly = this.collectOwnedMountRecords(@(r, b) ("Flight" in ::PaleSovereign) && ::PaleSovereign.Flight.isFlyingMount(r.Mount));
                if (anyFly.len() > 0) this.m.MountEntry = anyFly[0];
            }
    }
});
