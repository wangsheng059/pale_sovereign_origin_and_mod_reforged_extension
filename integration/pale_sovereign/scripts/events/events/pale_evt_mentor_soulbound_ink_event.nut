// P5 World-Map Random Event (event.pale_evt_mentor_soulbound_ink, Section 5.4).
this.pale_evt_mentor_soulbound_ink_event <- ::inherit("pale_sovereign/classes/pale_flight_event", {
    function create()
    {
        this.m.ID = "event.pale_evt_mentor_soulbound_ink";
        this.m.Title = "认出旧主笔迹的锁魂者";
        this.m.Cooldown = 20.0 * ::World.getTime().SecondsPerDay;
        this.m.Banner = "evt_mentor_soulbound_ink.jpg";
        this.initFlightScreens();
    }

    function addFlightOptions( _options )
    {
        local _event = this;
        if (_event.m.Bro2 != null)
        {
            _options.push({
                Text = "顺着墨迹辨认字形，平静念出它生前的名姓与昔日战功。",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    local u = _event.m.Bro2;
                    _event.addStat(u, "Bravery", 2);
                    if (u.getBaseProperties().RangedSkill > u.getBaseProperties().MeleeSkill)
                        _event.addStat(u, "RangedSkill", 1);
                    else
                        _event.addStat(u, "MeleeSkill", 1);
                    _event.m.Message = "当那个尘封已久的旧名讳从你唇间吐出时，%bro2%眼眶里的魂火猛地凝成两簇澄澈幽焰。它后退半步，以生前最标准的军中大礼单拳叩胸，握刃的姿态比往日更添几分凌厉杀气。";
                    local sig=::PaleSovereign.uevtSignature(u);
                    if (sig!=null) ::PaleSovereign.uevtGiveTrait(_event,u,sig,65);
                    return "B";
                }
            });
        }
        if (_event.chief() != null && _event.m.Bro2 != null)
        {
            _options.push({
                Text = "当面撕下那角旧纸投入炭盆：“死人不需要旧名字。”",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    _event.addStat(_event.chief(), "Bravery", 1);
                    _event.addXP(_event.m.Bro2, 220);
                    _event.m.Message = "火舌瞬间吞没了那行早已作古的番号。%bro2%眼中的波动随灰烬一同熄灭，重新化作一具纯粹而冷酷的杀戮兵刃，无声退回帐门阴影之中。";
                    ::PaleSovereign.uevtCleanseOrTeach(_event,_event.m.Bro2,["sb_soul_burn"],[],50);
                    return "B";
                }
            });
        }
        if (true)
        {
            _options.push({
                Text = "按手札记载的方位，派它带两名幽灵去翻检附近的旧战场。",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    _event.giveItem("loot/ancient_gold_coins_item");
                    _event.addAsset("reserve", 1);
                    _event.m.Message = "凭着残存的地形直觉，%bro2%在雨夜荒坡下精准刨出了一处昔日同袍掩埋的铁皮军饷盒与一具尚未腐朽的遗骨，天亮前便原封不动地呈到了你案前。";
                    return "B";
                }
            });
        }
    }

    function getMainText()
    {
        return "夜雨敲打着行军主帐的油布顶棚，你坐在灯下翻检一册早年从古墓与旧兵营搜集来的残破手札，核对着几处失传的军团编制。奉命入帐添炭警戒的【%bro2%】走到木案三步外时，原本规律沉稳的金属脚步声忽然戛然而止。\n\n你抬眼望去，只见这具平日里除了厮杀号令外对万事万物皆无反应的精锐亡灵，此刻正死死低垂着骨颅，两点剧烈摇曳的魂火钉死在泛黄纸页右下角——那里有一行被黑墨横划涂抹掉的旧兵团番号与副将花押。它握着兵器的白骨指节发出极其细微的咔咔紧绷声，似乎那道发黑的旧墨迹勾起了它生前尚未彻底磨灭的一缕残魂记忆，帐内炭火也随之发出一声轻微爆响，整间大帐静得只剩下帐外沥沥雨声。";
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
            local sb = this.undeadBros().filter(@(_, b) b.getFlags().has("PaleSoulbound") || (self.isSkeletonBro(b) && self.undeadTierOf(b) >= 3));
            if (sb.len() == 0) return;
            this.m.Score = this.growthWeight(sb,["trait.pale_sb_soul_burn"],8);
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
            local sb = this.undeadBros().filter(@(_, b) b.getFlags().has("PaleSoulbound"));
            if (sb.len() == 0) sb = this.undeadBros().filter(@(_, b) self.isSkeletonBro(b) && self.undeadTierOf(b) >= 3);
            this.m.Bro2 = sb.len() > 0 ? this.preferredBro(sb,["trait.pale_sb_soul_burn"]) : (this.undeadBros().len() > 0 ? this.undeadBros()[0] : null);
    }
});
