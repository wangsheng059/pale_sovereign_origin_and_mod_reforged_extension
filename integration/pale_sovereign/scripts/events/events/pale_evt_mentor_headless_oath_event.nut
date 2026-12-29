// P5 World-Map Random Event (event.pale_evt_mentor_headless_oath, Section 5.4).
this.pale_evt_mentor_headless_oath_event <- ::inherit("pale_sovereign/classes/pale_flight_event", {
    function create()
    {
        this.m.ID = "event.pale_evt_mentor_headless_oath";
        this.m.Title = "无首鞍上的旧誓";
        this.m.Cooldown = 20.0 * ::World.getTime().SecondsPerDay;
        this.m.Banner = "evt_mentor_headless_oath.jpg";
        this.initFlightScreens();
    }

    function addFlightOptions( _options )
    {
        local _event = this;
        if (_event.m.Bro2 != null)
        {
            _options.push({
                Text = "顺着旧誓脉络注入魂火，将它控缰冲阵的死气彻底校准合一。",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    local u = _event.m.Bro2;
                    u.setHitpoints(u.getHitpointsMax());
                    if (_event.m.MountEntry != null) _event.repairSingleMountAndArmor(_event.m.MountEntry, 999, 999);
                    _event.addStat(u, "MeleeSkill", 1);
                    _event.addXP(u, 180);
                    _event.m.Message = "一缕温润而森冷的魂火顺着剑脊渡入鞍缰，将骑手与战驹的死气脉络严丝合缝地熔铸一处。%bro2%收剑归鞘翻身上鞍，人马气机浑然一体，锋芒更胜往昔。";
                    local veteran=u.getSkills().hasSkill("trait.pale_old_saddle");
                    ::PaleSovereign.uevtGiveTrait(_event,u,veteran?"zombie_crooked_neck":"old_saddle",veteran?50:65);
                    _event.removeMountTrait(_event.m.MountEntry,["undead_loose_joints","undead_sluggish"]);
                    return "B";
                }
            });
        }
        if (_event.chief() != null)
        {
            _options.push({
                Text = "出手剥离那缕残存的生前执念，换取分毫不差的绝对服从。",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    _event.addStat(_event.chief(), "Bravery", 1);
                    _event.addXP(_event.chief(), 220);
                    if (_event.m.Bro2 != null) _event.addXP(_event.m.Bro2, 120);
                    _event.m.Message = "你屈指轻弹剑刃，将那缕属于旧主的残余誓言生生震散吸收。%bro2%缓缓垂下阔剑，再无半分多余礼节，化作一具只听你一人号令的无声铁骑。";
                    ::PaleSovereign.uevtCleanseOrTeach(_event,_event.m.Bro2,["vertigo","zombie_holy_dread"],[],50);
                    return "B";
                }
            });
        }
        if (true)
        {
            _options.push({
                Text = "默然驻足，任由这具无头骑士在暮色里行完旧礼。",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    if (_event.m.Bro2 != null) _event.addStat(_event.m.Bro2, "Bravery", 1);
                    _event.m.Message = "你未加干涉，只静静看着无头骑士行礼毕后牵马入栏。纵使血肉与头颅皆已成尘，这份烙进骨髓的沙场仪轨依然令人侧目。";
                    return "B";
                }
            });
        }
    }

    function getMainText()
    {
        return "黄昏停营卸马时，系兽场一角忽有沉重的铁靴踏地声响起。高阶行尸骑兵【%bro2%】并未像寻常亡灵那样原地待命，而是握着缰绳利落地翻身下马，立在相伴冲阵的亡灵战驹侧畔，双手稳稳横举阔剑贴于胸甲之前——尽管胸甲上方只有一截缭绕着青黑死气的空荡断颈，这一记标准的古旧骑士谢鞍礼却做得纹丝不乱。\n\n你驻足凝神探查，敏锐察觉到它残破躯干与战马鞍桥相连的那股死气里，仍死死锁着生前最后一次冲锋陷阵时的执念回响。正是这道不灭的旧誓让它人马合一、悍不畏死，却也在每一次挥剑劈砍后隐隐拉扯着缝合胸腔的锁魂符线；身后的亡灵战马低声打了个冷冽响鼻，仿佛也在等主宰裁决这道旧誓的去留。";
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
            local hr = this.undeadBros().filter(@(_, b) self.undeadBranchOf(b) == "headless_rider" || (S != null && ("isHeadlessRider" in S) && S.isHeadlessRider(b)));
            if (hr.len() == 0) return;
            this.m.Score = this.growthWeight(hr,["trait.pale_vertigo", "trait.pale_zombie_holy_dread"],8);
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
            local S = this.ps();
            local hr = this.undeadBros().filter(@(_, b) self.undeadBranchOf(b) == "headless_rider" || (S != null && ("isHeadlessRider" in S) && S.isHeadlessRider(b)));
            this.m.Bro2 = hr.len() > 0 ? this.preferredBro(hr,["trait.pale_vertigo", "trait.pale_zombie_holy_dread"]) : (this.undeadBros().len() > 0 ? this.undeadBros()[0] : null);
            local M = this.mounts();
            if (this.m.Bro2 != null && M != null)
            {
                local rec = M.getBoundRecord(this.m.Bro2);
                if (rec != null && M.isKnown(rec))
                    this.m.MountEntry = { Record = rec, Rider = this.m.Bro2, Item = null };
            }
    }
});
