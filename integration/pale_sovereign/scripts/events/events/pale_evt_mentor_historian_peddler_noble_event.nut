// P5 World-Map Random Event (event.pale_evt_mentor_historian_peddler_noble, Section 5.4).
this.pale_evt_mentor_historian_peddler_noble_event <- ::inherit("pale_sovereign/classes/pale_flight_event", {
    function create()
    {
        this.m.ID = "event.pale_evt_mentor_historian_peddler_noble";
        this.m.Title = "古币拓片与行商的账本";
        this.m.Cooldown = 34.0 * ::World.getTime().SecondsPerDay;
        this.m.Banner = "evt_mentor_historian_noble.jpg";
        this.initFlightScreens();
    }

    function addFlightOptions( _options )
    {
        local _event = this;
        if (_event.chief() != null && _event.m.Bro2 != null)
        {
            _options.push({
                Text = "依拓片纪年深挖古墓秘辛，起出埋藏的旧帝国遗珍。",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    _event.giveItem("loot/ancient_gold_coins_item");
                    _event.giveItem("loot/signet_ring_item");
                    _event.addXP(_event.chief(), 240);
                    _event.addXP(_event.m.Bro2, 240);
                    _event.m.Message = "你们按拓片暗记在附近荒丘老树下掘开一处封石密匣，不仅起出成袋古代金币与贵族印戒，匣底陪葬的古卷更令你们双双获益匪浅。";
                    return "B";
                }
            });
        }
        if (_event.m.Bro2 != null)
        {
            _options.push({
                Text = "交由%bro2%动用人脉暗中周旋，将旧债暗记折算成大笔现钱。",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    local payout = ::Math.rand(360, 540);
                    _event.addAsset("money", payout);
                    _event.addStat(_event.m.Bro2, "Bravery", 1);
                    _event.m.Message = "%bro2%修书一封通过过路商队递入城邦老钱庄，对方验过拓片印记二话不说，乖乖奉上一大袋足色克朗买断了这桩陈年旧账。";
                    return "B";
                }
            });
        }
        if (_event.m.Bro2 != null)
        {
            _options.push({
                Text = "将拓片与古币一并封存归档，留作日后古堡魂炉扩建典籍。",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    _event.addMood(_event.m.Bro2, 1.0, "考据出的古墓拓片被主帅郑重收入秘典");
                    _event.addStat(_event.m.Bro2, "Bravery", 2);
                    if (_event.chief() != null) _event.addXP(_event.chief(), 150);
                    _event.m.Message = "你将拓片录入魂炉秘卷妥善收好。%bro2%见自己的学识能入主宰法眼，行事愈发尽心竭力。";
                    return "B";
                }
            });
        }
    }

    function getMainText()
    {
        return "傍晚点算战利品的烛案前，博闻强识的【%bro2%】正小心翼翼地摊开一张用木炭刚从荒野断碑上拓印下来的古铭文纸，旁边还摆着几枚纹饰古拙的旧银币与一本翻烂皮角的各地商路密账。见你走入帐中，他压低声音指着拓片右下角一处天平叠双剑的暗记，眼底闪着精明的光。\n\n“大人请看，这道印记外人只当是死人墓里的陪葬花纹，其实却是早年南北部落与城邦老钱庄通用的军饷窖藏暗码！”他一边拨弄算筹一边献策，“咱们若是顺着碑文记载去深挖古墓秘辛，定能起出失传古物；若是把这纸债契暗记托关系转卖给认旧账的豪商钱庄，不出三日就能换回一大笔现成克朗，全凭大人一句话定夺。”烛火映在古币斑驳的铜绿上，透着几分诱人的旧朝余泽。";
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
            local crafters = this.livingBros().filter(@(_, b) self.hasCraftKey(b, ["historian", "peddler", "noble"]));
            if (crafters.len() == 0) return;
            this.m.Score = 13;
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
            local crafters = this.livingBros().filter(@(_, b) self.hasCraftKey(b, ["historian", "peddler", "noble"]));
            this.m.Bro2 = crafters.len() > 0 ? ::MSU.Array.rand(crafters) : (this.livingBros().len() > 0 ? this.livingBros()[0] : null);
    }
});
