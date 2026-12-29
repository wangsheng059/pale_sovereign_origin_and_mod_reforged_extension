// P5 World-Map Random Event (event.pale_evt_consecrated_refusal, Section 5.4).
this.pale_evt_consecrated_refusal_event <- ::inherit("pale_sovereign/classes/pale_flight_event", {
    function create()
    {
        this.m.ID = "event.pale_evt_consecrated_refusal";
        this.m.Title = "圣马不肯载枯骨";
        this.m.Cooldown = 35.0 * ::World.getTime().SecondsPerDay;
        this.m.Banner = "evt_mount_consecrated_refusal.jpg";
        this.initFlightScreens();
    }

    function addFlightOptions( _options )
    {
        local _event = this;
        if (_event.m.Bro1 != null)
        {
            _options.push({
                Text = "顺水推舟，将这头圣兽交由%bro1%专职照料看管。",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    _event.addStat(_event.m.Bro1, "Bravery", 2);
                    _event.addMood(_event.m.Bro1, 2.0, "获准照料并驾驭祝圣灵兽");
                    _event.m.Message = "你淡淡点头，准许%bro1%接过那副镶金十字缰绳。活人骑手翻身抚平圣兽的颈鬃，原本紧绷的队伍气氛随之缓和，他望向主帐的眼神也多了几分死心塌地的敬畏。";
                    _event.trainMount([],["pegasus_ward_wing", "gryphon_king_aura", "horse_steady_ranks"],50);
                    return "B";
                }
            });
        }
        if (true)
        {
            _options.push({
                Text = "以黑盐与铁栅将它锁进重笼，留待日后魂炉堕圣。",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    _event.giveItem("trade/salt_item");
                    _event.addAsset("reserve", 2);
                    _event.m.Message = "死者的军团不需要挑三拣四的圣物。你命人撒上混着尸灰的粗矿盐，用双层铁链将它锁入辎重笼车压磨傲气，只等回到古堡魂炉再将其彻底重铸为亡灵座驾。";
                    return "B";
                }
            });
        }
        if (_event.m.MountEntry != null && _event.m.MountEntry.Item != null)
        {
            _options.push({
                Text = "既然水火不容，不如派行商暗中转手换一笔横财。",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    local stash = ::World.Assets.getStash();
                    if (stash != null && _event.m.MountEntry.Item != null) stash.remove(_event.m.MountEntry.Item);
                    _event.addAsset("money", 2600);
                    _event.m.Message = "你让人用黑布罩住笼车，趁夜通过沿途黑市马贩将这头烫手的教团圣兽高价出手。沉甸甸的几袋克朗落进军资箱，远比一头不听号令的畜生实在。";
                    return "B";
                }
            });
        }
    }

    function getMainText()
    {
        return "清晨拔营整队时，马厩一角忽然爆发出一声沉闷如雷的怒嘶。战团新近缴获的那头未堕圣祝圣坐骑【%mountname%】正高高人立而起，雪白羽翼与颈鬃在晨风里剧烈炸开，一股灼热的排斥劲风将试图上前套缰的骷髅士卒硬生生掀退了两步。铁蹄重重踏在冻土上溅起碎石，显然对靠拢过来的死灵气息痛恨到了极点。\n\n然而当活人老兵%bro1%按着剑柄大步上前、一把抄住半空甩动的十字纹缰绳时，这头傲慢暴烈、宁死不肯让枯骨碰触分毫的教团圣兽却忽然收住蹄势。它嗅了嗅活人掌心熟悉的凡人汗味与旧军旅气息，竟温顺地垂下高昂的头颅蹭了蹭他的皮护手。周围几名活人佣兵低声议论起来，都在看你打算如何发落这头不肯向死人低头的圣物。";
    }

    function onUpdateScore()
    {
        this.m.Score = 0;
        if (this.inTownOrBusy())
            return;
        try
        {
            if (!this.isPaleActive()) return;
            local M = this.mounts();
            if (M == null) return;
            local holy = this.collectOwnedMountRecords(@(rec, b) M.Mounts[rec.Mount].Consecrated && !M.Mounts[rec.Mount].Undead);
            local liv = this.livingBros();
            if (holy.len() == 0 || liv.len() == 0) return;
            this.m.Score = this.mountTraitWeight(holy,[],7);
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
            local holy = M != null ? this.collectOwnedMountRecords(@(rec, b) M.Mounts[rec.Mount].Consecrated && !M.Mounts[rec.Mount].Undead) : [];
            this.m.MountEntry=this.preferredMount(holy,[]);
            local liv = this.livingBros();
            local knights = liv.filter(@(_, b) self.hasBgIn(b, ["background.hedge_knight", "background.squire", "background.retired_soldier", "background.monk", "background.adventurous_noble", "background.disowned_noble", "background.sellsword"]));
            this.m.Bro1 = knights.len() > 0 ? ::MSU.Array.rand(knights) : (liv.len() > 0 ? ::MSU.Array.rand(liv) : null);
    }
});
