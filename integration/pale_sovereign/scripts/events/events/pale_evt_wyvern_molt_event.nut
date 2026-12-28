// P5 World-Map Random Event (event.pale_evt_wyvern_molt, Section 5.4).
this.pale_evt_wyvern_molt_event <- ::inherit("pale_sovereign/classes/pale_flight_event", {
    function create()
    {
        this.m.ID = "event.pale_evt_wyvern_molt";
        this.m.Title = "双足飞龙的褪鳞期";
        this.m.Cooldown = 38.0 * ::World.getTime().SecondsPerDay;
        this.m.Banner = "evt_flight_wyvern_molt.jpg";
        this.initFlightScreens();
    }

    function addFlightOptions( _options )
    {
        local _event = this;
        if (_event.m.Bro1 != null)
        {
            _options.push({
                Text = "命%bro1%戴上双层牛皮手套，趁鲜撬下整块褪鳞。",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    _event.giveItem("misc/wyvern_scales_item");
                    if (::Math.rand(1, 100) <= 15) _event.lightScratch(_event.m.Bro1, 0.08);
                    _event.addXP(_event.m.Bro1, 120);
                    _event.m.Message = "%bro1%瞅准双足飞龙换气的空当，用裹布扁铲顺着鳞根巧劲一撬，完完整整卸下几大片坚硬如铁的飞龙鳞片。飞龙甩尾打了个响鼻，浑身轻松不少，倒也没真下死口。";
                    return "B";
                }
            });
        }
        if (::World.Assets.getMedicine() >= 5)
        {
            _options.push({
                Text = "烧一锅温水混着兽油替它擦洗顺鳞。（5 医药）",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    _event.addAsset("medicine", -5);
                    if (_event.m.MountEntry != null)
                    {
                        _event.repairSingleMountAndArmor(_event.m.MountEntry, 999, 30);
                        if (_event.m.MountEntry.Rider != null) _event.addMood(_event.m.MountEntry.Rider, 1.0, "双足飞龙换出了一身油亮坚韧的新鳞");
                    }
                    else if (_event.m.Bro1 != null)
                    {
                        _event.addMood(_event.m.Bro1, 1.0, "悉心照料了褪鳞期的双足飞龙");
                    }
                    _event.m.Message = "温热兽油顺着新生的青黑鳞甲抹开，残余碎鳞纷纷自行剥落。双足飞龙舒服地眯起竖瞳伏在石边任人擦拭，新长出的密实鳞层在暮色下泛着铁器般的寒光。";
                    _event.trainMount(["wyvern_slothful"],["wyvern_old_scales"],40);
                    return "B";
                }
            });
        }
    }

    function getMainText()
    {
        return "午后烈日偏西歇脚时，系在乱石坡边的活体双足飞龙忽然变得格外烦躁。它不再像往常那样伏在背阴处闭目养神，而是弓起脊背，用胸腹和肩胛死死抵住一块棱角锋利的黑青岩石，喉间滚出拉风箱般沙哑的低吼来回猛蹭。随着令人牙酸的刮擦声，好几片巴掌大小、泛着墨绿冷光的陈旧厚鳞翻卷翘起，鳞缝底下渗出带着刺鼻苦腥味的淡绿黏液。\n\n%bro1%提着长柄铁钳退开两步，盯着岩石边即将整片剥落的胸腹硬鳞直咽口水：“这大家伙到了换老鳞的时候！趁整块旧鳞还没被它自己拿石头蹭碎，戴上厚牛皮手套撬下来便是顶好的制甲硬鳞；若是舍得烧锅温水配兽油替它顺顺底下刚长出来的新鳞，这头凶兽往后几场硬仗怕是能更抗揍，骑手坐着也稳当。”";
    }

    function onUpdateScore()
    {
        local self = this;
        this.m.Score = 0;
        if (this.inTownOrBusy())
            return;
        try
        {
            if (!this.flightEnabled()) return;
            local M = this.mounts();
            local liveWyv = (M != null ? this.collectOwnedMountRecords(@(rec, b) !M.Mounts[rec.Mount].Undead && M.Mounts[rec.Mount].Family == "wyvern") : []);
            local petWyv = this.collectOwnedPets(@(it, h, f) f != null && (f.key == "wild_wyvern" || f.key == "wild_wyvern_young") && !(self.ps() != null && "isCoffin" in self.ps() && self.ps().isCoffin(it)));
            if (liveWyv.len() == 0 && petWyv.len() == 0) return;
            this.m.Score = liveWyv.len()?this.mountTraitWeight(liveWyv,["wyvern_slothful"],7):7;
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
            local liveWyv = M != null ? this.collectOwnedMountRecords(@(rec, b) !M.Mounts[rec.Mount].Undead && M.Mounts[rec.Mount].Family == "wyvern") : [];
            this.m.MountEntry=this.preferredMount(liveWyv,["wyvern_slothful"]);
            local liv = this.livingBros();
            local smiths = liv.filter(@(_, b) self.hasCraftKey(b, ["smith"]) || self.hasBgIn(b, ["background.hunter", "background.beast_slayer"]));
            this.m.Bro1 = smiths.len() > 0 ? ::MSU.Array.rand(smiths) : (liv.len() > 0 ? ::MSU.Array.rand(liv) : (this.allBros().len() > 0 ? this.allBros()[0] : null));
    }
});
