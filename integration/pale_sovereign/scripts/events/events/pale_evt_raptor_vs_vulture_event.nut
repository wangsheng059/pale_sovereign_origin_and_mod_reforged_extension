// P5 World-Map Random Event (event.pale_evt_raptor_vs_vulture, Section 5.4).
this.pale_evt_raptor_vs_vulture_event <- ::inherit("pale_sovereign/classes/pale_flight_event", {
    function create()
    {
        this.m.ID = "event.pale_evt_raptor_vs_vulture";
        this.m.Title = "高空争食的巨鹰与腐鹫";
        this.m.Cooldown = 30.0 * ::World.getTime().SecondsPerDay;
        this.m.Banner = "evt_flight_raptor_vulture.jpg";
        this.initFlightScreens();
    }

    function addFlightOptions( _options )
    {
        local _event = this;
        if (_event.m.Bro1 != null)
        {
            _options.push({
                Text = "命%bro1%吹哨调度，借机演练高低空协同与仰射预判。",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    _event.addXP(_event.m.Bro1, 200);
                    _event.addStat(_event.m.Bro1, "Initiative", 1);
                    _event.m.Message = "%bro1%吹响长短交替的骨哨，引导巨鹰在高处压迫盘旋、腐鹫在低空兜圈拦截。一轮演练下来，不仅两头猛禽各自归位，%bro1%对空中高速目标的起手时机也敏锐了一截。";
                    _event.trainMount([],["raptor_hook_talons", "raptor_keen_eye", "vulture_thermal", "vulture_carrion_nose"],30);
                    return "B";
                }
            });
        }
        if (true)
        {
            _options.push({
                Text = "抛两块碎肉将它们引开分食，顺手拾拢散落的完整飞羽。",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    local pickEagle = ::Math.rand(0, 1) == 0;
                    local pick = pickEagle ? "misc/eagle_feathers_item" : "misc/ash_vulture_feathers_item";
                    _event.giveItem(pick);
                    _event.m.Message = "你命人往东西两侧各抛出一块带骨杂肉，两头争强好胜的猛禽立刻收翼俯冲各自进食。弟兄们顺着草丛走了一圈，白捡回一束品相完好的" + (pickEagle ? "巨鹰羽毛" : "灰烬黑羽") + "。";
                    return "B";
                }
            });
        }
    }

    function getMainText()
    {
        return "刚经历过厮杀的荒原上空血腥味尚未散尽，战团歇脚整备时放出去巡风的巨鹰与腐鹫却在半空掐出了真火。性情桀骜凌厉的巨鹰占着高处冷气流，一次次收拢双翼如利箭般俯冲而下，凶狠驱赶试图靠近残尸碎肉的腐鹫；而皮糙肉厚的腐鹫丝毫不肯退让，借着地面腾起的上升暖风敏捷翻身，亮出铁钩般的弯喙与粗爪向上反扑。两团庞大的黑褐翼影在低垂云层下反复交错撞击，尖厉鹰啼与沙哑喉音此起彼伏，半空飘落数根刚硬修长的飞羽。\n\n营地里的射手与驯兽手纷纷搭凉棚仰头观望，%bro1%眯起眼用手比划着两头猛禽借风折返的轨迹，感叹这等天然的高低空缠斗身法，平时立多少草靶子都练不出来，就看要不要吹哨拿它们练上一轮。";
    }

    function onUpdateScore()
    {
        this.m.Score = 0;
        if (this.inTownOrBusy())
            return;
        try
        {
            if (!this.flightEnabled()) return;
            local M = this.mounts();
            local hasRap = (M != null && this.collectOwnedMountRecords(@(rec, b) M.Mounts[rec.Mount].Family == "raptor").len() > 0)
                || this.collectOwnedPets(@(it, h, f) f != null && (f.key == "wild_eagle" || f.key == "frost_eagle")).len() > 0;
            local hasVul = (M != null && this.collectOwnedMountRecords(@(rec, b) M.Mounts[rec.Mount].Family == "vulture").len() > 0)
                || this.collectOwnedPets(@(it, h, f) f != null && f.key == "bp_ash_vulture").len() > 0;
            if (!hasRap || !hasVul) return;
            local raptors=this.collectOwnedMountRecords(@(r,b) ["raptor","vulture"].find(M.Mounts[r.Mount].Family)!=null);
            this.m.Score = raptors.len()?this.mountTraitWeight(raptors,["raptor_ground_shy", "vulture_timid"],7):7;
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
        local M=this.mounts();
        local raptors=this.collectOwnedMountRecords(@(r,b) ["raptor","vulture"].find(M.Mounts[r.Mount].Family)!=null);
        this.m.MountEntry=this.preferredMount(raptors,["raptor_ground_shy", "vulture_timid"]);
        this.m.Message = "";
            local all = this.allBros();
            local archers = all.filter(@(_, b) b.getBaseProperties().RangedSkill >= 55 || self.hasBgIn(b, ["background.hunter", "background.poacher", "background.houndmaster", "background.nomad_ranged"]));
            this.m.Bro1 = archers.len() > 0 ? ::MSU.Array.rand(archers) : (all.len() > 0 ? ::MSU.Array.rand(all) : null);
    }
});
