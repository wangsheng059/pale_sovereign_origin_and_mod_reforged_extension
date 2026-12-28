// P5 World-Map Random Event (event.pale_evt_mentor_bone_cracks, Section 5.4).
this.pale_evt_mentor_bone_cracks_event <- ::inherit("pale_sovereign/classes/pale_flight_event", {
    function create()
    {
        this.m.ID = "event.pale_evt_mentor_bone_cracks";
        this.m.Title = "龙骨上的应力裂痕";
        this.m.Cooldown = 32.0 * ::World.getTime().SecondsPerDay;
        this.m.Banner = "evt_mentor_bone_cracks.jpg";
        this.initFlightScreens();
    }

    function addFlightOptions( _options )
    {
        local _event = this;
        if (_event.ps().get("Reserve") >= 2 && ::World.Assets.getArmorParts() >= 10)
        {
            _options.push({
                Text = "亲手催动魂火熔接骨缝，并重缠双股黑铁丝加固。（2 防腐尸骸、10 工具）",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    _event.addAsset("reserve", -2);
                    _event.addAsset("tools", -10);
                    if (_event.m.MountEntry != null) _event.repairSingleMountAndArmor(_event.m.MountEntry, 999, 999);
                    if (_event.chief() != null) _event.addXP(_event.chief(), 230);
                    _event.m.Message = "你将精纯骨粉填入暗裂，掌心幽蓝魂火灼烧而过，新旧骨质在低沉嗡鸣中熔铸如一。再用韧铁丝将翼鞍铆口逐一锁死，%mountname%振翅试扇之下，骨骼比初缚时更为坚不可摧。";
                    _event.trainMount(["fly_brittle_wings", "undead_loose_joints"],["fly_broad_wings", "wyvern_old_scales", "wyvern_boiler_gland"],40);
                    return "B";
                }
            });
        }
        if (::World.Assets.getMoney() >= 300)
        {
            _options.push({
                Text = "拨出银钱采买上等松脂与铅锡焊料，连带整修全团鞍甲。（300 克朗）",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    _event.addAsset("money", -300);
                    if (_event.m.MountEntry != null) _event.repairSingleMountAndArmor(_event.m.MountEntry, 80, 999);
                    _event.repairAllMountArmors(999);
                    _event.m.Message = "滚烫的松脂掺入铅锡灌满骨节暗缝，随军匠人趁热将营里所有松动受损的坐骑鞍甲统统重铆了一遍，确保明日开战再无后顾之忧。";
                    return "B";
                }
            });
        }
        if (true)
        {
            _options.push({
                Text = "在魂册上记明裂痕方位，嘱咐骑手暂缓猛冲，待回古堡再修。",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    if (_event.chief() != null) _event.addXP(_event.chief(), 110);
                    _event.m.Message = "野外炉火终究不及古堡魂炉周全。你在翼根裂口处抹了一道警示白灰，记入名册，留待日后回返大本营时再行彻底重铸。";
                    return "B";
                }
            });
        }
    }

    function getMainText()
    {
        return "深夜营火渐熄，随军炉台也已封灰冷却。你独自提着骨灯绕过寂静的辎重车阵，停在体型庞大的亡灵飞兽【%mountname%】跟前。白日里几番高空急坠与重物猛撞虽未叫这具不知疼痛的巨骸退缩半步，但借着冷白月色贴近检视时，你敏锐地在它主翼骨与肩臼咬合的承力处摸到了三道细如发丝的暗裂。\n\n指腹注入一缕微弱死气轻轻一探，骨缝深处便传来干涩松动的细响，连固定鞍甲的几枚黑铁铆钉也已被俯冲风压震得歪斜。活人马夫瞧不出亡灵巨骨内部的隐患，若置之不理，下回从高空俯冲砸进敌阵时，整扇骨翼只怕会当场折断崩解；可若要在这荒郊野岭连夜修补，总免不了动用储备骨料或是采买焊锡松脂。这具沉默的庞然巨骸垂首立在寒月之下，静待主宰决断。";
    }

    function onUpdateScore()
    {
        this.m.Score = 0;
        if (this.inTownOrBusy())
            return;
        try
        {
            if (!this.isPaleActive() || !this.flightEnabled() || ::World.getTime().IsDaytime) return;
            local M = this.mounts();
            if (M == null) return;
            local heavyUd = this.collectOwnedMountRecords(@(rec, b) M.Mounts[rec.Mount].Undead && ("Flight" in ::PaleSovereign) && ::PaleSovereign.Flight.isFlyingMount(rec.Mount) && M.Mounts[rec.Mount].Tier >= 3);
            if (heavyUd.len() == 0) return;
            this.m.Score = this.mountTraitWeight(heavyUd,["fly_brittle_wings", "undead_loose_joints"],7);
        }
        catch (e)
        {
            this.m.Score = 0;
        }
    }

    function onPrepare()
    {
        this.m.Effects = [];
        this.m.Message = "";
            this.m.Bro1 = this.chief();
            local M = this.mounts();
            local heavyUd = M != null ? this.collectOwnedMountRecords(@(rec, b) M.Mounts[rec.Mount].Undead && ("Flight" in ::PaleSovereign) && ::PaleSovereign.Flight.isFlyingMount(rec.Mount) && M.Mounts[rec.Mount].Tier >= 3) : [];
            this.m.MountEntry=this.preferredMount(heavyUd,["fly_brittle_wings", "undead_loose_joints"]);
    }
});
