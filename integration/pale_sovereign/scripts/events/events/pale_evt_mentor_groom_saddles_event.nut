// P5 World-Map Random Event (event.pale_evt_mentor_groom_saddles, Section 5.4).
this.pale_evt_mentor_groom_saddles_event <- ::inherit("pale_sovereign/classes/pale_flight_event", {
    function create()
    {
        this.m.ID = "event.pale_evt_mentor_groom_saddles";
        this.m.Title = "给亡骨备鞍的南境马夫";
        this.m.Cooldown = 32.0 * ::World.getTime().SecondsPerDay;
        this.m.Banner = "evt_mentor_groom_saddles.jpg";
        this.initFlightScreens();
    }

    function addFlightOptions( _options )
    {
        local _event = this;
        if (::World.Assets.getArmorParts() >= 10 && _event.m.Bro2 != null)
        {
            _options.push({
                Text = "好眼力，拨出备料将这套衬毡防磨垫法推广至全团坐骑。（10 工具）",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    _event.addAsset("tools", -10);
                    _event.repairAllMountArmors(999);
                    if (_event.m.MountEntry != null) _event.repairSingleMountAndArmor(_event.m.MountEntry, 999, 999);
                    _event.addStat(_event.m.Bro2, "Stamina", 2);
                    _event.addMood(_event.m.Bro2, 2.0, "改良亡骨鞍垫的手艺获主帅推广全军");
                    _event.m.Message = "%bro2%领着几名帮手忙活了大半宿，给营中所有坐骑鞍甲统统垫上耐磨厚毡并重紧铆扣，全团鞍具焕然一新，再无高速冲阵崩断肚带之虞。";
                    _event.trainMount(["undead_loose_joints", "undead_sluggish"],["undead_soulfire", "horse_draft_blood"],30);
                    return "B";
                }
            });
        }
        if (_event.chief() != null && _event.m.Bro2 != null)
        {
            _options.push({
                Text = "留在灯下听他细数南北商路上的良驹谱系与飞兽奇闻。",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    _event.addXP(_event.chief(), 180);
                    _event.addXP(_event.m.Bro2, 180);
                    _event.addStat(_event.m.Bro2, "Bravery", 2);
                    _event.m.Message = "从沙海腐鹫到北境寒鹰，老马夫走南闯北攒下的相兽心得句句实在。一番夜谈下来，他对你的敬畏愈深，你对各类异兽骨骼的发力关窍亦多了几分把握。";
                    return "B";
                }
            });
        }
        if (_event.m.Bro2 != null)
        {
            _options.push({
                Text = "将库里多余的几副旧皮条赐他练手，勉励他好生看顾槽头。",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    _event.addXP(_event.m.Bro2, 160);
                    _event.addMood(_event.m.Bro2, 1.0, "获主帅赏赐皮料勉励");
                    _event.m.Message = "%bro2%欢喜地收下备用皮条，弯腰行了一记南境抚胸礼，转头又提灯仔细检查下一副骨鞍去了。";
                    return "B";
                }
            });
        }
    }

    function getMainText()
    {
        return "夜巡经过鞍具棚时，头缠旧布巾的南境老手【%bro2%】正提着风灯守在木架前，见你走近，忙恭敬地请你过去查验一具刚改好衬垫的亡灵坐骑【%mountname%】。他掀起厚实的皮鞍侧翼，露出底下用双层粗毛毡与浸油软革加缝的弧形护垫，正好严丝合缝地包住了亡灵脊骨与翼根突出的尖锐骨刺。\n\n“大人明鉴，死骨坐骑虽然不用喂草饮水、跑上三天三夜也不喘半口气，可这一身嶙峋白骨比刀子还磨皮带！”他拍着改良后的鞍桥诚恳说道，“寻常骑手只管催兽猛冲，不出三仗肚带就得被骨茬割断。小的按早年走沙漠大商队伺候瘦骆驼的老法子加了衬毡，保准鞍甲稳当百倍，就看营里要不要拨点皮料工具推广开来。”旁边的亡灵巨兽安静伏立，新垫好的鞍桥纹丝不动。";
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
            local M = this.mounts();
            if (M == null) return;
            local udM = this.collectOwnedMountRecords(@(rec, b) M.Mounts[rec.Mount].Undead);
            local grooms = this.livingBros().filter(@(_, b) self.hasCraftKey(b, ["groom"]));
            if (udM.len() == 0 || grooms.len() == 0) return;
            this.m.Score = this.mountTraitWeight(udM,["undead_loose_joints", "undead_sluggish"],8);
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
            local udM = M != null ? this.collectOwnedMountRecords(@(rec, b) M.Mounts[rec.Mount].Undead) : [];
            this.m.MountEntry=this.preferredMount(udM,["undead_loose_joints", "undead_sluggish"]);
            local grooms = this.livingBros().filter(@(_, b) self.hasCraftKey(b, ["groom"]));
            this.m.Bro2 = grooms.len() > 0 ? ::MSU.Array.rand(grooms) : (this.livingBros().len() > 0 ? this.livingBros()[0] : null);
    }
});
