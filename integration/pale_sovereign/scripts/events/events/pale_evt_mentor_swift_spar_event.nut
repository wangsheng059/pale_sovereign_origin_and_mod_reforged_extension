// P5 World-Map Random Event (event.pale_evt_mentor_swift_spar, Section 5.4).
this.pale_evt_mentor_swift_spar_event <- ::inherit("pale_sovereign/classes/pale_flight_event", {
    function create()
    {
        this.m.ID = "event.pale_evt_mentor_swift_spar";
        this.m.Title = "墓影与骨刃的午夜拆招";
        this.m.Cooldown = 30.0 * ::World.getTime().SecondsPerDay;
        this.m.Banner = "evt_mentor_swift_spar.jpg";
        this.initFlightScreens();
    }

    function addFlightOptions( _options )
    {
        local _event = this;
        if (_event.m.Bro2 != null)
        {
            _options.push({
                Text = "缓步上前，以指尖冷火点破并顺通它肩骨转折处的滞涩。",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    _event.addStat(_event.m.Bro2, "Initiative", 2);
                    _event.addXP(_event.m.Bro2, 180);
                    _event.m.Message = "一缕微凉魂火精准没入肩臼死角，烧融了卡住发力的多余骨刺。%bro2%旋身再劈时，收刀换招快如电光石火，再无半分迟滞。";
                    return "B";
                }
            });
        }
        if (_event.livingBros().len() > 0 && _event.m.Bro2 != null)
        {
            _options.push({
                Text = "命缠上木鞘，准许旁观技痒的活人精锐上前与它实打实喂上两招。",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    local liv = _event.livingBros();
                    liv.sort(@(a, b) b.getBaseProperties().MeleeSkill <=> a.getBaseProperties().MeleeSkill);
                    local duelist = liv[0];
                    _event.addXP(duelist, 190);
                    _event.addXP(_event.m.Bro2, 180);
                    _event.addMood(duelist, 1.0, "午夜与高阶迅捷亡灵酣畅喂招切磋");
                    _event.m.Message = duelist.getName() + "大笑着裹布上场，与%bro2%在月下兔起鹘落地拆了十余合快剑。活人诡变与死人狠辣彼此印证，收刃时一人一鬼皆大有所获。";
                    return "B";
                }
            });
        }
        if (true)
        {
            _options.push({
                Text = "轻叩木杖命其收刃归列，免得刀光惊扰大营歇息。",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    if (_event.m.Bro2 != null) _event.addStat(_event.m.Bro2, "MeleeDefense", 1);
                    _event.m.Message = "杖声刚落，%bro2%疾劈而出的寒刃便稳稳停在半寸之外，随即干脆利落地还刀入鞘，悄然隐入夜哨阴影。";
                    return "B";
                }
            });
        }
    }

    function getMainText()
    {
        return "子夜营地万籁俱寂，唯独外围晒谷场的平整空地上不时迸出几星幽冷火花。你循着极轻的破风声踱步出帐，只见麾下迅捷系精锐亡灵【%bro2%】正提着寒刃在月下独自拆招演武——没有半声活人剑客的吐纳喘息，唯有迅疾如鬼魅的滑步、折身与斜劈，刃锋擦过空气竟拉出凄厉短促的锐啸。\n\n几名睡不着觉的活人老兵抱剑站在火光边缘看得目不转睛，既惊叹于死物竟能留存如此凌厉的杀人剑路，又暗自心惊那不知疲倦的出刀速度。而在你敏锐的死灵灵觉注视下，%bro2%每逢反手回撩时，右肩胛骨臼与锁魂丝衔接处仍有半息不易察觉的生硬滞涩，旁边一名手痒的活人老手更是握着剑柄跃跃欲试，只等主帅点头便想上前讨教两招死人剑法。";
    }

    function onUpdateScore()
    {
        local self = this;
        this.m.Score = 0;
        if (this.inTownOrBusy())
            return;
        try
        {
            if (!this.isPaleActive() || ::World.getTime().IsDaytime) return;
            local swift = this.undeadBros().filter(@(_, b) ["bone_blade", "frenzied_corpse", "tomb_blademaster", "carnage_fiend"].find(self.undeadBranchOf(b)) != null || (b.getBaseProperties().Initiative >= 105 && self.undeadTierOf(b) >= 2));
            if (swift.len() == 0) return;
            this.m.Score = 12;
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
            local swift = this.undeadBros().filter(@(_, b) ["bone_blade", "frenzied_corpse", "tomb_blademaster", "carnage_fiend"].find(self.undeadBranchOf(b)) != null || (b.getBaseProperties().Initiative >= 105 && self.undeadTierOf(b) >= 2));
            this.m.Bro2 = swift.len() > 0 ? ::MSU.Array.rand(swift) : (this.undeadBros().len() > 0 ? this.undeadBros()[0] : null);
    }
});
