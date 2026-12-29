// P5 World-Map Random Event (event.pale_evt_mentor_t2_ghost, Section 5.4).
this.pale_evt_mentor_t2_ghost_event <- ::inherit("pale_sovereign/classes/pale_flight_event", {
    function create()
    {
        this.m.ID = "event.pale_evt_mentor_t2_ghost";
        this.m.Title = "镜中消散的幽刃";
        this.m.Cooldown = 20.0 * ::World.getTime().SecondsPerDay;
        this.m.Banner = "evt_mentor_t2_ghost.jpg";
        this.initFlightScreens();
    }

    function addFlightOptions( _options )
    {
        local _event = this;
        if (_event.chief() != null && _event.m.Bro2 != null)
        {
            _options.push({
                Text = "亲自分出一缕本源魂火精气，替它重锻凝实灵核。",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    _event.addStat(_event.m.Bro2, "Initiative", 2);
                    _event.addStat(_event.m.Bro2, "Bravery", 1);
                    _event.addXP(_event.m.Bro2, 180);
                    _event.m.Message = "你割舍一缕精纯魂火点入铜盆水镜，%bro2%涣散的雾躯骤然向内收束，化作一道比先前更加迅捷凝练的寒影，虽叫你精神微倦，这柄幽冥利刃却已脱胎换骨。";
                    local spirit=_event.m.Bro2, phase=["spectral_knight","void_walker"].find(_event.undeadBranchOf(spirit))!=null;
                    ::PaleSovereign.uevtCleanseOrTeach(_event,spirit,["ghost_sanctum_burn","vertigo"],[phase?"ghost_phase_ride":"ghost_mist_shield"],65);
                    return "B";
                }
            });
        }
        if (_event.ps().get("Reserve") >= 1 && _event.m.Bro2 != null)
        {
            _options.push({
                Text = "抽出一具尸骸中残存的怨魂碎片喂入铜盆补形。（1 防腐尸骸）",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    _event.addAsset("reserve", -1);
                    _event.addXP(_event.m.Bro2, 240);
                    _event.m.Message = "随着尸骸中封存的残魂被铜盆冷火抽离吞噬，%bro2%明灭不定的轮廓迅速饱满清晰，周身寒意较往日更盛三分。";
                    return "B";
                }
            });
        }
        if (true)
        {
            _options.push({
                Text = "挥袖覆灭水镜，令其退入林间冷雾自行慢慢聚拢。",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    if (_event.chief() != null) _event.addXP(_event.chief(), 110);
                    _event.m.Message = "能撑过自行凝魂的磨砺，才配留在勇士路线的战阵之中。你拂袖散去水波，任由%bro2%潜回夜雾深处汲取阴寒地气慢慢自愈。";
                    return "B";
                }
            });
        }
    }

    function getMainText()
    {
        return "后半夜寒风掠过荒野，你在营帐外支起三足铜盆，注入一汪井水作镜，例行查验麾下灵体战卒的魂核稳固。当唤出中阶灵体【%bro2%】的刹那，铜盆水面上映出的惨白身影却未像往常那样凝实如刃，反而在夜风吹拂下剧烈明灭扭曲，半透明的雾状边缘不断逸散出细碎冰晶，险些当场溃散回无主白雾。\n\n连番恶战中的兵刃冲击与阳世风日暴晒，显然让这具尚未晋入高阶的纯粹灵体损耗了太多本源怨力。%bro2%悬在铜盆上方发出断断续续、宛如裂帛般的低鸣，本能地向你掌心温养的魂火靠拢过来，只待你施法决断如何替它稳住濒临涣散的形体，铜盆四周的枯草已在它逸散的阴寒下结了一圈白霜，水镜里的倒影随着寒风一阵紧似一阵地晃动。";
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
            local S = this.ps();
            if (S == null || !("oath" in S) || !("Oath" in S) || S.oath() != S.Oath.Champion) return;
            local g2 = this.undeadBros().filter(@(_, b) ["wailing_wraith", "soul_reaver", "frost_shade"].find(self.undeadBranchOf(b)) != null || (self.isGhostBro(b) && self.undeadTierOf(b) == 2));
            if (g2.len() == 0) return;
            this.m.Score = this.growthWeight(g2,["trait.pale_ghost_sanctum_burn", "trait.pale_vertigo"],8);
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
            local g2 = this.undeadBros().filter(@(_, b) ["wailing_wraith", "soul_reaver", "frost_shade"].find(self.undeadBranchOf(b)) != null || (self.isGhostBro(b) && self.undeadTierOf(b) == 2));
            if (g2.len() == 0) g2 = this.undeadBros().filter(@(_, b) self.isGhostBro(b));
            this.m.Bro2 = g2.len() > 0 ? this.preferredBro(g2,["trait.pale_ghost_sanctum_burn", "trait.pale_vertigo"]) : null;
    }
});
