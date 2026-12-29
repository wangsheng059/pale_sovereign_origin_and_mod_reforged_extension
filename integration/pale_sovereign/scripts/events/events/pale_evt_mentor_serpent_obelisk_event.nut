// P5 World-Map Random Event (event.pale_evt_mentor_serpent_obelisk, Section 5.4).
this.pale_evt_mentor_serpent_obelisk_event <- ::inherit("pale_sovereign/classes/pale_flight_event", {
    function create()
    {
        this.m.ID = "event.pale_evt_mentor_serpent_obelisk";
        this.m.Title = "鎏金墓蛇的旧碑铭";
        this.m.Cooldown = 35.0 * ::World.getTime().SecondsPerDay;
        this.m.Banner = "evt_mentor_serpent_obelisk.jpg";
        this.initFlightScreens();
    }

    function addFlightOptions( _options )
    {
        local _event = this;
        if (_event.chief() != null)
        {
            _options.push({
                Text = "顺着墓蛇点出的咒印脉络，亲自破译方尖碑残铭。",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    _event.giveItem("loot/ancient_gold_coins_item");
                    _event.addXP(_event.chief(), 220);
                    local hists = _event.livingBros().filter(@(_, b) _event.hasCraftKey(b, ["historian"]));
                    if (hists.len() > 0)
                    {
                        local h = hists[0];
                        _event.giveItem("loot/ancient_gold_coins_item");
                        _event.addXP(h, 200);
                        _event.m.Message = "你以魂火映出暗纹，随军学者" + h.getName() + "立刻认出这是古帝国军需官的密库纪年，协助你打开碑侧双重暗匣，多起出一整袋成色完好的古代金币与死灵手记！";
                    }
                    else
                    {
                        _event.m.Message = "魂火顺着楔形凹槽游走一圈，封门的残咒应声瓦解。碑腹石匣内静静躺着一袋压手的古帝国金币，被你连同碑上记载的缚魂古诀一并收入囊中。";
                    }
                    _event.trainMount([],["serpent_coiled","serpent_old_scales"],50);
                    local partner=_event.m.MountEntry!=null?_event.m.MountEntry.Rider:null;
                    if (partner!=null && (_event.isSkeletonBro(partner) || _event.undeadBranchOf(partner)=="necropolis_knight"))
                        ::PaleSovereign.uevtGiveTrait(_event,partner,"skel_dune_marrow",50);
                    return "B";
                }
            });
        }
        if (true)
        {
            _options.push({
                Text = "命士卒顺着碑底裂缝掘开沙层，起出下方的殉葬残骸。",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    _event.addAsset("reserve", 3);
                    _event.m.Message = "铁锹掘开三尺干沙，碑座下方果然埋着数具用沥青与麻布封存得严严实实的古墓卫士骨殖，正好充入战团的防腐尸骸储备。";
                    return "B";
                }
            });
        }
        if (true)
        {
            _options.push({
                Text = "古碑咒印吉凶难料，吹哨唤回墓蛇立刻拔营离去。",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    if (_event.chief() != null) _event.addXP(_event.chief(), 90);
                    _event.m.Message = "你以骨杖轻叩沙地，%mountname%顺从地松开碑身滑回队伍侧翼。荒漠深处埋着的旧朝鬼祟数不胜数，犯不着为了一截残碑节外生枝。";
                    return "B";
                }
            });
        }
    }

    function getMainText()
    {
        return "黄沙掩埋的古驿道旁斜立着半截残破的古帝国黑石方尖碑，碑面早已被千百年的风沙磨得字迹漫漶。队伍停下饮水休整时，由古墓骸骨缚成的那条【%mountname%】忽然脱离队列，蜿蜒游上滚烫的沙丘，将修长粗壮的骨躯一圈圈盘绕在方尖碑底座上。\n\n你提杖走近细看，只见这头旧日墓穴守卫正昂起镶着残金纹饰的扁平蛇颅，用骨信一下下轻触碑身北侧三道深凹的楔形刻槽。随着它本能的叩击，沙土之下竟隐隐浮起一缕沉睡数百年的阴冷咒印波动，仿佛碑底仍封存着古帝国军团撤离前未及销毁的密藏与殉葬骨殖，连周遭燥热的风沙到了碑旁都莫名冷了几分。几名跟过来查看的佣兵握紧铁锹停在坡下，等你在破碑取宝与抽身远走之间拿个主意。";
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
            if ([T.Desert, T.Badlands, T.Steppe, T.Oasis, T.Hills].find(t) == null) return;
            local M = this.mounts();
            if (M == null) return;
            local necroSerp = this.collectOwnedMountRecords(@(rec, b) ["necroserpent", "gilded_necroserpent"].find(rec.Mount) != null || (M.Mounts[rec.Mount].Undead && M.Mounts[rec.Mount].Family == "serpent"));
            if (necroSerp.len() == 0) return;
            this.m.Score = this.mountTraitWeight(necroSerp,[],7);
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
            local necroSerp = M != null ? this.collectOwnedMountRecords(@(rec, b) ["necroserpent", "gilded_necroserpent"].find(rec.Mount) != null || (M.Mounts[rec.Mount].Undead && M.Mounts[rec.Mount].Family == "serpent")) : [];
            this.m.MountEntry=this.preferredMount(necroSerp,[]);
            local hists = this.livingBros().filter(@(_, b) self.hasCraftKey(b, ["historian"]));
            this.m.Bro2 = hists.len() > 0 ? hists[0] : null;
    }
});
