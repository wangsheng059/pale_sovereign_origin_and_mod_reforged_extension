// P5 World-Map Random Event (event.pale_evt_grooming_bones, Section 5.4).
this.pale_evt_grooming_bones_event <- ::inherit("pale_sovereign/classes/pale_flight_event", {
    function create()
    {
        this.m.ID = "event.pale_evt_grooming_bones";
        this.m.Title = "给骸马梳毛的马夫";
        this.m.Cooldown = 30.0 * ::World.getTime().SecondsPerDay;
        this.m.Banner = "evt_mount_grooming_bones.jpg";
        this.initFlightScreens();
    }

    function addFlightOptions( _options )
    {
        local _event = this;
        if (::World.Assets.getArmorParts() >= 5 && _event.m.Bro1 != null)
        {
            _options.push({
                Text = "拨给他几件皮具工具，准他兼管全团鞍具保养。（5 工具）",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    _event.addAsset("tools", -5);
                    _event.repairAllMountArmors(35);
                    _event.addStat(_event.m.Bro1, "Stamina", 2);
                    _event.giveAcclimated(_event.m.Bro1);
                    _event.m.Message = "%bro1%欢天喜地地领了油膏与熟皮条，连夜把营里每一副松脱的鞍甲扣环都重新铆紧。经他打理过的亡灵坐骑跑起来骨节顺畅，连半声杂响都听不见。";
                    _event.trainMount(["undead_loose_joints", "undead_sluggish"],["undead_soulfire", "horse_draft_blood"],50);
                    return "B";
                }
            });
        }
        if (::World.Assets.getMoney() >= 50 && _event.m.Bro1 != null)
        {
            _options.push({
                Text = "赏他一壶好麦酒，夸一句老本行没丢。（50 克朗）",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    _event.addAsset("money", -50);
                    _event.addStat(_event.m.Bro1, "Bravery", 1);
                    _event.addMoodAllLiving(1.0, "主帅嘉奖了尽职照料坐骑的同袍");
                    _event.m.Message = "你抛给他五十克朗买酒御寒。%bro1%憨厚地咧嘴行礼，营地里的活人弟兄见连枯骨坐骑都被照料得井井有条，心头那点阴森隔阂也淡了不少。";
                    return "B";
                }
            });
        }
        if (true)
        {
            _options.push({
                Text = "点头赞许两句，嘱咐他早些歇息。",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    if (_event.m.Bro1 != null) _event.addMood(_event.m.Bro1, 1.0, "手艺得到了认可");
                    _event.m.Message = "你拍了拍%mountname%涂过松油、泛着微光的鞍桥，嘱咐%bro1%别熬太晚，随后提灯继续巡视外围岗哨。";
                    return "B";
                }
            });
        }
    }

    function getMainText()
    {
        return "晚饭过后，宿营地边缘的拴马桩旁还亮着一盏孤零零的昏黄牛角灯。你披衣巡营经过时，瞧见马夫出身的%bro1%正挽着袖口蹲在一头亡灵坐骑【%mountname%】脚边，一手提着硬鬃刷，一手攥着浸满松油的粗麻布，一寸寸仔细擦拭着早已没剩几根毛皮的惨白肋骨，擦完又拿锥子替它把磨出毛边的皮肚带重新收紧了一扣。\n\n旁边路过抱柴的佣兵笑他给一副不会喘气的死骨头白费力气，%bro1%却头也不抬地吹掉刷子上的灰白骨屑：“管它活马死马，上了战场都是驮着弟兄卖命的伙计。骨缝里要是卡了碎石沙砾，冲起来照样磨断鞍带害死骑手。既然拴在咱们槽头，死了也得走得体体面面。”直到发现你驻足在灯影外聆听，他才有些局促地站起身在围裙上擦了擦手。";
    }

    function onUpdateScore()
    {
        local self = this;
        this.m.Score = 0;
        if (this.inTownOrBusy())
            return;
        try
        {
            local M = this.mounts();
            if (M == null) return;
            local udMounts = this.collectOwnedMountRecords(@(rec, b) M.Mounts[rec.Mount].Undead);
            local grooms = this.livingBros().filter(@(_, b) self.hasBgIn(b, ["background.farmhand", "background.caravan_hand", "background.squire", "background.vagabond", "background.daytaler", "background.messenger", "background.nomad"]));
            if (udMounts.len() == 0 || grooms.len() == 0) return;
            this.m.Score = this.mountTraitWeight(udMounts,["undead_loose_joints", "undead_sluggish"],6);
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
            local M = this.mounts();
            local udMounts = M != null ? this.collectOwnedMountRecords(@(rec, b) M.Mounts[rec.Mount].Undead) : [];
            this.m.MountEntry=this.preferredMount(udMounts,["undead_loose_joints", "undead_sluggish"]);
            local grooms = this.livingBros().filter(@(_, b) self.hasBgIn(b, ["background.farmhand", "background.caravan_hand", "background.squire", "background.vagabond", "background.daytaler", "background.messenger", "background.nomad"]));
            this.m.Bro1 = grooms.len() > 0 ? ::MSU.Array.rand(grooms) : (this.livingBros().len() > 0 ? this.livingBros()[0] : (this.allBros().len() > 0 ? this.allBros()[0] : null));
    }
});
