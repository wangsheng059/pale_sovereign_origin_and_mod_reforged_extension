// P5 World-Map Random Event (event.pale_evt_mentor_t3_ghost, Section 5.4).
this.pale_evt_mentor_t3_ghost_event <- ::inherit("pale_sovereign/classes/pale_flight_event", {
    function create()
    {
        this.m.ID = "event.pale_evt_mentor_t3_ghost";
        this.m.Title = "冥镰与哀嚎的共鸣";
        this.m.Cooldown = 35.0 * ::World.getTime().SecondsPerDay;
        this.m.Banner = "evt_mentor_t3_ghost.jpg";
        this.initFlightScreens();
    }

    function addFlightOptions( _options )
    {
        local _event = this;
        if (_event.chief() != null && _event.m.Bro2 != null)
        {
            _options.push({
                Text = "高举骨杖踏上寒坡，将月蚀阴潮尽数导引汇入它的灵核。",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    local S = _event.ps();
                    local hasBanshee = S != null && ("followerLevel" in S) && S.followerLevel("banshee") >= 1;
                    _event.addStat(_event.m.Bro2, "Bravery", 2);
                    _event.addXP(_event.m.Bro2, hasBanshee ? 280 : 200);
                    if (hasBanshee)
                    {
                        _event.addXP(_event.chief(), 180);
                        _event.m.Message = "骨杖引动漫天寒霜灌入%bro2%体内，随军女妖亦自暗影中现身，以清越凄绝的和鸣替你稳住共鸣尾音。血月复明之时，这尊高阶灵体的怨魄凝练得犹如实质寒铁。";
                    }
                    else
                    {
                        _event.m.Message = "你以骨杖为引将漫坡霜气尽数压入%bro2%胸膛灵核。刺耳低鸣化作一声穿云清啸，待残月重现，它周身流转的幽冥锋芒已更上一层台阶。";
                    }
                    local spirit=_event.m.Bro2, phase=["spectral_knight","void_walker"].find(_event.undeadBranchOf(spirit))!=null;
                    ::PaleSovereign.uevtCleanseOrTeach(_event,spirit,["ghost_sanctum_burn","vertigo"],[phase?"ghost_phase_ride":"ghost_mist_shield"],40);
                    return "B";
                }
            });
        }
        if (true)
        {
            _options.push({
                Text = "沉声喝令其立刻收敛外溢灵压，莫叫刺骨阴寒冻伤活人部属。",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    _event.addMoodAllLiving(1.0, "主帅及时喝止高阶幽灵外溢的蚀骨灵压");
                    if (_event.m.Bro2 != null) _event.addStat(_event.m.Bro2, "Initiative", 1);
                    _event.m.Message = "军令如山，%bro2%翻滚的雾影立时向内紧束，迫人的低频寒啸戛然而止。帐内活人弟兄长舒一口白气，对主帅约束群鬼的手腕愈发信服。";
                    return "B";
                }
            });
        }
        if (_event.chief() != null)
        {
            _options.push({
                Text = "立于霜风边缘默观不语，将月蚀灵体潮汐的脉络详录于册。",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    _event.addXP(_event.chief(), 240);
                    _event.m.Message = "你仔细记下血月盈亏间纯粹灵体力量涨落的每一处节点。这番难得一见的天然冥潮推演，令你对勇士路线统御群魂的法门体悟更深。";
                    return "B";
                }
            });
        }
    }

    function getMainText()
    {
        return "暗红地影一点点吞噬残月，月蚀之夜的荒原温度骤降，连枯草尖上都凝出了一层惨白薄霜。营地百步外的背风坡顶上，你麾下历经魂炉蜕变的高阶纯灵体【%bro2%】正悬浮于离地尺许的寒雾之中，彻底褪去了凡间甲胄拖累的幽影随着天象阴潮起伏舒展。\n\n一阵低沉到几乎撕裂活人耳膜的冥界共鸣自它灵核深处荡开，所过之处火把顿暗，连你垂在身侧的袍角也肉眼可见地爬满细碎冰晶。内圈营帐里的活人佣兵纷纷捂住胸口面露骇色，而这尊强大的幽冥战灵正仰望暗红血月，处在灵力暴涨却最易失控外溢的关口，只需你一杖引流或是喝止，便能定下今夜冥潮的走向。旷野上的寒雾已被无形声浪搅成了急旋的白涡，连坡下的火盆都暗得只剩一点青星。";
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
            local g3 = this.undeadBros().filter(@(_, b) ["mourning_banshee", "nether_reaper", "void_walker", "spectral_knight"].find(self.undeadBranchOf(b)) != null || (self.isGhostBro(b) && self.undeadTierOf(b) >= 3));
            if (g3.len() == 0) return;
            this.m.Score = this.growthWeight(g3,["trait.pale_ghost_sanctum_burn", "trait.pale_vertigo"],8);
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
            local g3 = this.undeadBros().filter(@(_, b) ["mourning_banshee", "nether_reaper", "void_walker", "spectral_knight"].find(self.undeadBranchOf(b)) != null || (self.isGhostBro(b) && self.undeadTierOf(b) >= 3));
            if (g3.len() == 0) g3 = this.undeadBros().filter(@(_, b) self.isGhostBro(b));
            this.m.Bro2 = g3.len() > 0 ? this.preferredBro(g3,["trait.pale_ghost_sanctum_burn", "trait.pale_vertigo"]) : null;
    }
});
