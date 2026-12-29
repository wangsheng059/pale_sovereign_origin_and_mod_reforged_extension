// P5 World-Map Random Event (event.pale_evt_stubborn_boar, Section 5.4).
this.pale_evt_stubborn_boar_event <- ::inherit("pale_sovereign/classes/pale_flight_event", {
    function create()
    {
        this.m.ID = "event.pale_evt_stubborn_boar";
        this.m.Title = "泥沼里倔强的铁鬃战猪";
        this.m.Cooldown = 28.0 * ::World.getTime().SecondsPerDay;
        this.m.Banner = "evt_mount_stubborn_boar.jpg";
        this.initFlightScreens();
    }

    function addFlightOptions( _options )
    {
        local _event = this;
        if (::World.Assets.getFood() >= 8)
        {
            _options.push({
                Text = "拿发酸的果干与杂粮把它哄出泥坑。（8 食物）",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    _event.takeFood(8);
                    local coins = ::Math.rand(170, 290);
                    _event.addAsset("money", coins);
                    _event.giveItem("shields/ancient/auxiliary_shield");
                    _event.m.Message = "闻到酸甜果干的气味，战猪哼哧着从泥底一拱而起，长獠牙上竟还勾着一面锈迹斑斑的古旧圆盾和一只浸水的烂皮钱袋！看来先前有哪个倒霉蛋陷在这口泥潭里没能爬出来。";
                    _event.trainMount(["boar_reckless"],["boar_thick_hide"],50);
                    return "B";
                }
            });
        }
        if (true)
        {
            _options.push({
                Text = "省下口粮，拿长矛杆敲着猪臀强行拽上路。",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    if (_event.m.MountEntry != null && _event.m.MountEntry.Record != null && _event.m.MountEntry.Record.ArmorVal > 5)
                    {
                        _event.m.MountEntry.Record.ArmorVal = ::Math.max(1, _event.m.MountEntry.Record.ArmorVal - 5);
                        local M = _event.mounts();
                        if (M != null)
                        {
                            if (_event.m.MountEntry.Rider != null) M.saveRecord(_event.m.MountEntry.Rider, _event.m.MountEntry.Record);
                            else if (_event.m.MountEntry.Item != null) _event.m.MountEntry.Item.setRecord(_event.m.MountEntry.Record);
                        }
                    }
                    _event.m.Message = "七八条汉子喊着号子拿矛杆连敲带撬，总算把这头暴躁喷鼻的泥猪拖回干地。挣扎间扯松了两根鞍带，好在没耽误大队的行军时辰。";
                    _event.trainMount([],["boar_red_eye"],40);
                    return "B";
                }
            });
        }
        if (true)
        {
            _options.push({
                Text = "任它在泥里滚足半刻钟，全队顺势歇脚休整。",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    foreach (b in _event.allBros())
                        if (b.getHitpoints() < b.getHitpointsMax())
                            b.setHitpoints(::Math.min(b.getHitpointsMax(), b.getHitpoints() + 6));
                    _event.addMoodAllLiving(0.5, "行军途中借机歇了口气");
                    _event.m.Message = "你索性传令原地歇脚饮水。等那头战猪裹了一身厚实防虫的凉泥浆心满意足地爬上岸，弟兄们也歇够了脚力，精神抖擞地重新开拔。";
                    return "B";
                }
            });
        }
    }

    function getMainText()
    {
        return "队伍跋涉穿过一片芦苇丛生、积水发黑的低洼泥沼时，系在侧翼的【%mountname%】忽然抽动鼻吻，像嗅到了泥底下藏着什么稀罕物，猛一甩头挣脱牵绳，轰隆一声扎进路旁半人深的烂泥塘里痛快打起了滚。粘稠腥臭的黑泥眨眼间糊满了它钢针般的背鬃与弯曲獠牙，任凭%bro1%踩在岸边草墩上扯破嗓子拉拽皮缰，这头几百斤重的倔强蛮畜只是哼哼唧唧地四蹄乱刨，把肚皮彻底埋进凉泥里死活不肯起身。\n\n几名过来搭手的壮汉拽得满脸通红也没能挪动它半步；队里那几具不知脏臭的行尸干脆木然跨进齐膝深的泥坑，弯腰去硬抬滚滑的猪肚子，反倒被甩了一脸黑泥水，惹得路旁拄矛歇脚的弟兄们扶着膝盖笑出了眼泪，都在等你看是拿吃食哄还是硬拖上来。";
    }

    function onUpdateScore()
    {
        this.m.Score = 0;
        if (this.inTownOrBusy())
            return;
        try
        {
            local t = this.playerTileType(), T = ::Const.World.TerrainType;
            if ([T.Swamp, T.Forest, T.LeaveForest, T.AutumnForest].find(t) == null) return;
            local M = this.mounts();
            if (M == null) return;
            local boars = this.collectOwnedMountRecords(@(rec, b) M.Mounts[rec.Mount].Family == "boar");
            if (boars.len() == 0) return;
            this.m.Score = this.mountTraitWeight(boars,["boar_reckless"],7);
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
            local boars = M != null ? this.collectOwnedMountRecords(@(rec, b) M.Mounts[rec.Mount].Family == "boar") : [];
            this.m.MountEntry=this.preferredMount(boars,["boar_reckless"]);
            local all = this.allBros();
            this.m.Bro1 = (this.m.MountEntry != null && this.m.MountEntry.Rider != null) ? this.m.MountEntry.Rider : (all.len() > 0 ? ::MSU.Array.rand(all) : null);
    }
});
