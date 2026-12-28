// P5 World-Map Random Event (event.pale_evt_wings_fright, Section 5.4).
this.pale_evt_wings_fright_event <- ::inherit("pale_sovereign/classes/pale_flight_event", {
    function create()
    {
        this.m.ID = "event.pale_evt_wings_fright";
        this.m.Title = "腐息惊翼";
        this.m.Cooldown = 25.0 * ::World.getTime().SecondsPerDay;
        this.m.Banner = "evt_flight_wings_fright.jpg";
        this.initFlightScreens();
    }

    function addFlightOptions( _options )
    {
        local _event = this;
        if (_event.m.Bro1 != null)
        {
            _options.push({
                Text = "以松脂与艾草掩去腐味，由%bro1%慢慢顺毛安抚。",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    local bonus = _event.hasBgIn(_event.m.Bro1, ["background.hunter", "background.houndmaster", "background.beast_slayer", "background.nomad", "background.poacher"]) ? 2 : 1;
                    _event.addStat(_event.m.Bro1, "Bravery", bonus);
                    _event.addMood(_event.m.Bro1, 1.0, "稳妥安抚了受惊的飞行坐骑");
                    _event.m.Message = "%bro1%点燃混着松脂的干草堆在鞍棚上风处，等浓烈的松香压过尸臭，才一点点贴近%mountname%颤抖的颈侧低声安抚。半刻钟后，高扬的巨翼终于缓缓收拢贴回脊背。";
                    _event.trainMount(["living_skittish", "vulture_timid"],["fly_tailwind"],30);
                    return "B";
                }
            });
        }
        if (_event.chief() != null)
        {
            _options.push({
                Text = "亲自上前，以死灵低语强行压服飞兽本能。",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    if (_event.m.Bro2 != null) _event.addStat(_event.m.Bro2, "Bravery", 1);
                    else _event.addStat(_event.chief(), "Bravery", 1);
                    _event.addMoodAllLiving(-0.5, "被死灵低语散发的寒意震慑");
                    _event.m.Message = "你提杖走到飞兽鼻尖前，喉间吐出一串冰冷晦涩的古墓音节。%mountname%瞳孔骤缩，喉咙里卡着半声悲鸣僵在原地，连周遭活人弟兄也忍不住打了个寒噤。";
                    return "B";
                }
            });
        }
        if (true)
        {
            _options.push({
                Text = "把活兽鞍棚迁到上风口百步外分营系绳。",
                function getResult( _event )
                {
                    _event.m.Effects = [];
                    if (_event.m.Bro1 != null) _event.addXP(_event.m.Bro1, 100);
                    _event.m.Message = "你命人拔起木桩，将活体飞兽统统牵去上风口的坡地上单独扎棚，与亡灵哨位隔开一段安全距离。营地后半夜总算重归安宁。";
                    return "B";
                }
            });
        }
    }

    function getMainText()
    {
        return "入夜扎营后没过多久，系兽桩那边忽然炸开一阵凄厉的嘶鸣与铁链绷响。山谷里的夜风打了个旋儿，把外圈值守行尸与骸骨身上的陈腐冷气直直灌进了下风口的鞍棚。嗅到死气的【%mountname%】猛地扬起前躯疯狂扑翼，掀起的气浪把半堆篝火吹得火星乱窜，手臂粗的木桩在泥土里被拽得寸寸松动，皮笼头勒出了道道白印。\n\n几名负责巡夜的常驻亡灵毫无知觉地驻足在十步开外，空洞眼窝里映着跳动的红炭火光，反倒叫受惊的活体飞兽愈发狂躁。%bro1%死死攥着勒进掌心的铁环皮缰，脚后跟在泥地里犁出两道深沟，冲着主帐方向急喊着再不想个法子压住它，今晚不是拴链崩断就是翼骨扭折。帐外几名刚睡下的活人也被扑翼风声惊醒，提着刀剑站在火光边不知所措。";
    }

    function onUpdateScore()
    {
        this.m.Score = 0;
        if (this.inTownOrBusy())
            return;
        try
        {
            if (!this.isPaleActive() || !this.flightEnabled()) return;
            local M = this.mounts();
            if (M == null) return;
            local liveFly = this.collectOwnedMountRecords(@(rec, b) !M.Mounts[rec.Mount].Undead && ("Flight" in ::PaleSovereign) && ::PaleSovereign.Flight.isFlyingMount(rec.Mount));
            local uds = this.undeadBros();
            local liv = this.livingBros();
            if (liveFly.len() == 0 || uds.len() == 0 || liv.len() == 0) return;
            this.m.Score = this.mountTraitWeight(liveFly,["living_skittish", "vulture_timid", "raptor_ground_shy"],7);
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
            local liveFly = M != null ? this.collectOwnedMountRecords(@(rec, b) !M.Mounts[rec.Mount].Undead && ("Flight" in ::PaleSovereign) && ::PaleSovereign.Flight.isFlyingMount(rec.Mount)) : [];
            this.m.MountEntry=this.preferredMount(liveFly,["living_skittish", "vulture_timid", "raptor_ground_shy"]);
            local liv = this.livingBros();
            local tamers = liv.filter(@(_, b) self.hasBgIn(b, ["background.hunter", "background.houndmaster", "background.beast_slayer", "background.nomad", "background.caravan_hand", "background.poacher"]));
            this.m.Bro1 = (this.m.MountEntry != null && this.m.MountEntry.Rider != null && !this.m.MountEntry.Rider.getFlags().has("undead"))
                ? this.m.MountEntry.Rider
                : (tamers.len() > 0 ? ::MSU.Array.rand(tamers) : (liv.len() > 0 ? ::MSU.Array.rand(liv) : null));
            local uds = this.undeadBros();
            this.m.Bro2 = uds.len() > 0 ? ::MSU.Array.rand(uds) : null;
    }
});
