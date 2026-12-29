// P5 World-Map Random Event (event.pale_evt_serpent_shedding, Section 5.4).
this.pale_evt_serpent_shedding_event <- ::inherit("pale_sovereign/classes/pale_flight_event", {
    function create()
    {
        this.m.ID = "event.pale_evt_serpent_shedding";
        this.m.Title = "冥蛇蜕皮与古墓冷火";
        this.m.Cooldown = 30.0 * ::World.getTime().SecondsPerDay;
        this.m.Banner = "evt_mount_serpent_shed.jpg";
        this.initFlightScreens();
    }

    function addFlightOptions( _options )
    {
        local _event = this;
        if (_event.m.Bro1 != null)
        {
            _options.push({
                Text = "趁蛇蜕尚未风干脆裂，由%bro1%小心卷起整张大蛇皮。",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    _event.giveItem("misc/serpent_skin_item");
                    _event.addAsset("money", ::Math.rand(120, 220));
                    _event.m.Message = "%bro1%屏住呼吸，等%mountname%游开半丈后迅速用木轴将整张冷泽蛇蜕完整卷起，连同石缝边散落的几片金粉鳞甲一并收进皮囊，足可在集市换上一笔好价钱。";
                    return "B";
                }
            });
        }
        if (true)
        {
            _options.push({
                Text = "顺着巨蛇吐信点指的方位，撬开风化古碑底座的暗格。",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    _event.giveItem("loot/ancient_gold_coins_item");
                    if (_event.isPaleActive()) _event.addAsset("reserve", 1);
                    if (::Math.rand(1, 100) <= 20 && _event.m.Bro1 != null) _event.lightScratch(_event.m.Bro1, 0.09);
                    _event.m.Message = "撬棍插入石缝轻轻一别，朽坏的铜簧啪地崩断，露出碑底一方陪葬小龛。里头散落着几枚压手古币与干枯祭骨，难怪对死气敏感的巨蛇会在此盘桓不去。";
                    return "B";
                }
            });
        }
        if (true)
        {
            _options.push({
                Text = "约束众人退回火堆旁，不去惊扰它夜间换鳞。",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    local target = (_event.m.MountEntry != null && _event.m.MountEntry.Rider != null) ? _event.m.MountEntry.Rider : _event.m.Bro1;
                    if (target != null)
                    {
                        _event.addXP(target, 150);
                        _event.addMood(target, 1.0, "坐骑顺利蜕皮，鳞甲愈发坚韧");
                    }
                    if (_event.m.MountEntry != null) _event.repairSingleMountAndArmor(_event.m.MountEntry, 40, 0);
                    _event.m.Message = "你抬手示意巡夜士卒绕道而行。%mountname%在静谧寒夜里彻底蜕尽旧皮，新鳞在晨光下紧密顺滑，驮着骑手行军时更添了几分迅捷凶悍。";
                    _event.trainMount(["serpent_cold_blooded"],["serpent_old_scales", "serpent_coiled"],55);
                    return "B";
                }
            });
        }
    }

    function getMainText()
    {
        return "荒原入夜后寒气陡生，风沙吹过半埋在沙砾里的古墓断碑，发出低沉空洞的呜咽。巡夜经过鞍棚外围时，你们发现队里的巨蛇坐骑【%mountname%】并未盘在草垫上歇息，而是悄无声息地游到了断碑背风处，借着粗糙石棱一寸寸褪去周身旧鳞。月色照在刚剥离的半透明完整蛇蜕上，泛着一层冷冽如铁的幽青光泽；若是经魂火重塑的墓蛇，颈甲鳞缝间更是渗出细碎的暗金磷粉。\n\n几名值守的骷髅士卒木然驻足在三步外，眼眶魂火随着巨蛇吐信的节律微微跳动。%bro1%压低嗓音凑过来，指了指石碑旁整张尚未被夜风吹裂的蛇皮，又示意巨蛇分叉长信正反复轻触着断碑底座一道被黄沙掩住的古老暗缝，不知底下是埋着旧朝陪葬的古币，还是早年防盗墓贼设下的暗簧。";
    }

    function onUpdateScore()
    {
        this.m.Score = 0;
        if (this.inTownOrBusy())
            return;
        try
        {
            if (::World.getTime().IsDaytime) return;
            local t = this.playerTileType(), T = ::Const.World.TerrainType;
            if ([T.Desert, T.Badlands, T.Steppe, T.Oasis, T.Hills, T.Plains].find(t) == null) return;
            local M = this.mounts();
            if (M == null) return;
            local serp = this.collectOwnedMountRecords(@(rec, b) M.Mounts[rec.Mount].Family == "serpent");
            if (serp.len() == 0) return;
            this.m.Score = this.mountTraitWeight(serp,["serpent_cold_blooded"],7);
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
            local serp = M != null ? this.collectOwnedMountRecords(@(rec, b) M.Mounts[rec.Mount].Family == "serpent") : [];
            this.m.MountEntry=this.preferredMount(serp,["serpent_cold_blooded"]);
            local liv = this.livingBros();
            local hunters = liv.filter(@(_, b) self.hasBgIn(b, ["background.hunter", "background.poacher", "background.beast_slayer", "background.nomad", "background.anatomist"]));
            this.m.Bro1 = hunters.len() > 0 ? ::MSU.Array.rand(hunters) : (this.allBros().len() > 0 ? ::MSU.Array.rand(this.allBros()) : null);
    }
});
