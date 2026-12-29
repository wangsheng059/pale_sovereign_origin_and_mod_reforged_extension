// P5 World-Map Random Event (event.pale_evt_mentor_wolfking_howl, Section 5.4).
this.pale_evt_mentor_wolfking_howl_event <- ::inherit("pale_sovereign/classes/pale_flight_event", {
    function create()
    {
        this.m.ID = "event.pale_evt_mentor_wolfking_howl";
        this.m.Title = "冥府狼王的孤嚎";
        this.m.Cooldown = 32.0 * ::World.getTime().SecondsPerDay;
        this.m.Banner = "evt_mentor_wolfking_howl.jpg";
        this.initFlightScreens();
    }

    function addFlightOptions( _options )
    {
        local _event = this;
        if (_event.chief() != null)
        {
            _options.push({
                Text = "催动灵魂锁链重重一拽，教它记住谁才是这支狼群唯一的主宰。",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    _event.addStat(_event.chief(), "Bravery", 2);
                    if (_event.m.Bro2 != null) _event.addXP(_event.m.Bro2, 180);
                    else _event.addXP(_event.chief(), 180);
                    _event.m.Message = "无形锁链在骨颅深处轰然收紧，%mountname%竖立的背鬃寸寸伏平，前爪深深抠入积雪，终究将硕大头颅贴在了你的靴尖之前。往后战阵之上，它再不敢有半分迟疑。";
                    _event.trainMount(["wolf_loner", "hound_biting_reins"],["wolf_pack_bond", "hound_cold_flame"],50);
                    return "B";
                }
            });
        }
        if (true)
        {
            _options.push({
                Text = "解开颈环放它入深林驰骋半宿，宣泄猎杀本能。",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    _event.giveItem("supplies/cured_venison_item");
                    _event.giveItem("misc/werewolf_pelt_item");
                    _event.addMoodAllLiving(1.0, "清晨白捡了冥狼猎回的肥美野味与兽皮");
                    _event.m.Message = "锁扣弹开的刹那，%mountname%化作一道灰黑残影没入雪林。破晓拔营前，它满吻冰霜地准时归队，往伙夫帐前丢下一头咬断喉管的肥鹿与一张完整狼皮。";
                    return "B";
                }
            });
        }
        if (true)
        {
            _options.push({
                Text = "抱臂立在雪地里，静静听它对着寒月嚎完这一宿。",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    if (_event.chief() != null) _event.addXP(_event.chief(), 140);
                    if (_event.m.MountEntry != null) _event.repairSingleMountAndArmor(_event.m.MountEntry, 50, 0);
                    _event.m.Message = "你并未用咒印打断这头死兽残存的故土记忆。一曲凄冷孤嚎散入松涛之后，%mountname%自行收敛凶威，安静地走回桩位卧下待命。";
                    _event.trainMount([],["wolf_wood_runner", "hound_ghost_trail"],50);
                    return "B";
                }
            });
        }
    }

    function getMainText()
    {
        return "北境雪林的满月冷得像一块磨亮的生铁。万籁俱寂的子夜时分，主帅营帐门外忽然传来一阵极低、极沉的喉间呜咽。你挑开厚重帐帘迈步而出，只见体型硕大的【%mountname%】并未待在系兽桩旁，而是独自伏在帐前十步外的雪坡上，昂首对着苍白寒月无声张合着森森巨口。\n\n即便早已被死灵秘术抽尽生机、锁入魂链，这头生前统御荒原群狼的霸主骨子里仍残留着不肯彻底泯灭的头狼野性。察觉到你的脚步停在身后，它缓缓转过燃烧着两点幽火的硕大狼颅，颈间铁鬃根根竖立，没有扑击，却也未曾立刻伏首，在雪地上与你展开了一场无声的意志角力，远处的黑松林也在寒风中飒飒低响，仿佛群山都在窥视这头冥狼霸主究竟会不会向死灵之主低头。";
    }

    function onUpdateScore()
    {
        this.m.Score = 0;
        if (this.inTownOrBusy())
            return;
        try
        {
            if (!this.isPaleActive() || ::World.getTime().IsDaytime) return;
            local t = this.playerTileType(), T = ::Const.World.TerrainType;
            if ([T.Forest, T.SnowyForest, T.Snow, T.Tundra, T.Mountains, T.Hills, T.AutumnForest].find(t) == null) return;
            local M = this.mounts();
            if (M == null) return;
            local wolves = this.collectOwnedMountRecords(@(rec, b) ["hellwolf_king", "frenzied_hellwolf", "hellhound", "undead_direwolf"].find(rec.Mount) != null);
            if (wolves.len() == 0) return;
            this.m.Score = this.mountTraitWeight(wolves,["wolf_loner", "hound_biting_reins"],7);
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
            local wolves = M != null ? this.collectOwnedMountRecords(@(rec, b) ["hellwolf_king", "frenzied_hellwolf", "hellhound", "undead_direwolf"].find(rec.Mount) != null) : [];
            this.m.MountEntry=this.preferredMount(wolves,["wolf_loner", "hound_biting_reins"]);
            this.m.Bro2 = (this.m.MountEntry != null && this.m.MountEntry.Rider != null) ? this.m.MountEntry.Rider : null;
    }
});
