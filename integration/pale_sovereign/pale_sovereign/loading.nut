local S = ::PaleSovereign;
local originKey = "Pale.Origin";
local covers = [
    {
        Image = "pale_sovereign_loading.jpg",
        Opening = "荒冢的石门早已合拢。你握着枯骨法杖重返人间，两道誓约正在暗影中静候抉择。"
    },
    {
        Image = "pale_sovereign_champion_loading.jpg",
        Opening = "冰河上空，元帅的剑锋迎着朝阳一闪。皇家狮鹫收拢双翼，锁魂者举起了盾。"
    },
    {
        Image = "pale_sovereign_scourge_loading.jpg",
        Opening = "炎翼双足飞龙的吐息照亮了黑色金字塔。你举起枯骨法杖，身旁的亡者迎着火光向前一步。"
    },
    {
        Image = "pale_sovereign_camp_loading.jpg",
        Opening = "王庭的木门在雨夜里缓缓升起。地精王胯下的巨蛛踏入浅滩，蝠骑已越过了树梢。"
    }
];
local lastCover = null;
local unseen = [];
local tips = [
    "学会首个路线独有特技时即永久立誓，另一条路线独有特技随之锁定，立誓前请先想清楚。",
    "攻破任意普通野外营地时，缚魂锁链、古代魂玉与「封魂灵匣（无根幽魂）」均按该营地红装出现概率各自独立掉落；攻破古代遗址后会自动弹出「遗址古藏」结算战利品。",
    "打赢一仗的战场会自动登记为营地地点。立誓后，站在 2 格以内打开亡者营地，就能在那里征召一次常驻亡灵。",
    "立誓后，每征召 1 名常驻亡灵默认消耗 4 点防腐尸骸；完成野心「死者的队列」后降为 3 点。",
    "战胜后，天灾路线每 2 具遗骸封存 1 点防腐尸骸，未立誓与勇士路线每 3 具封存 1 点。初始上限 60 点，可通过野心、飞升、亡灵古堡、盐窖与占领城镇不断扩容。",
    "常驻亡灵免食免薪。若队中有受伤的常驻亡灵，每日会自动为每名受伤常驻亡灵消耗 1 点防腐尸骸，各修补 30% 最大生命值（野心与随从可提至 45%），全量亡灵坐骑与骨修鞍甲亦共享每日防腐；停留在建有盐窖的古堡时免消耗。",
    "夜战中，亡灵法师导师额外获得 +20 决心，大地图夜间视野惩罚减半。",
    "勇士路线中，使用缚魂锁链标记强敌（不限血量），击杀并获胜后即可为棺中勇士注魂或承誓。",
    "天灾路线中，全团成员均可消耗 1 点防腐尸骸投掷尸弹，落地的尸体可复活或直接引爆。",
    "学会立誓路线的第 6 层特技后，打开亡者营地选择「处置营中异事」，初生骷髅法杖将随誓约发生蜕变。",
    "荒坟守卫与导师并肩打赢 10 场后，2 枚古代魂玉可将它晋升为尸妖王。立誓后，击杀敌方冠军有 25% 概率掉落古代魂玉。",
    "勇士路线中，常驻亡灵达到 7 级后可在亡者营地进行中阶与高阶升阶（骷髅/行尸消耗 1 枚古代魂玉 + 12 点防腐尸骸 + 500 克朗；无根幽魂消耗 1 枚古代魂玉 + 1 颗幽灵之泪 + 500 克朗；天灾路线不可升阶）。",
    "亡者营地与尸骸工坊能消耗防腐尸骸急修伤势、替换或拆解特质、做优质拼装与加固尸车扩充仓库；古堡盐窖可消耗防腐尸骸与矿盐施加防腐秘仪。",
    "古代魂玉可用于晋升尸妖王与古堡魂炉淬炼；勇士路线还可用于常驻亡灵升阶、魂玉铭刻与灵阶突破，天灾路线还可用于册封魂玉统领与锁魂者破限。",
    "在亡灵古堡修建魂炉后，可用古堡独占配方（最多 33 种）洗骨、重铸承誓武器、传承棺魂、镶嵌宝石眼窝、亵渎重铸圣器、炼制武器涂膏，或锻造与缚骨高阶亡灵坐骑及鞍甲。",
    "活人兄弟贴着常驻亡灵时远程防御 +5，「自信」士气的活人可鼓舞身旁常驻亡灵；8 级以上活人战死（未被斩首或砸烂）后还能在亡者营地里转为常驻亡灵（勇士路线直接转为中阶）。",
    "亡灵法师导师若战死，这支战团的复仇便到此为止。",
    "在亡者营地打开「坐骑整备」可统一为兄弟、常驻亡灵与亡灵宠物棺椁配骑、披甲或上鞍（94 种亡灵宠物中 48 种能骑乘、18 种能上鞍、28 种只能步战）；活物坐骑每匹每日耗 2 点食物，亡灵坐骑每 2 天耗 1 点防腐尸骸（多数亡灵坐骑火焰抗性 −50%）。",
    "在「亡灵主宰」起源中，第 31 天起野怪与营地资源随天数持续递增，极后期溢出转化为额外冠军与「苍白宿敌淬炼」；可在 MSU「起源难度」中随时调节或关闭。",
    "弓弩和投网是对付飞行单位的主要手段：腾空单位远程防御 −20 且无遮挡，投网命中即可把非巨型的空中目标直接拽落。",
    "俯冲会落地，且 2 回合内飞不起来；落点若有敌方矛墙，俯冲承伤翻倍（×2.00）。",
    "负重越大滞空越短，背包和饰品栏的宠物也算在滞空重量里；需要长途滞空时记得减轻随身负重。"
];

local function loadingData( _newCampaign )
{
    // Lead with the Flamewing on a fresh campaign. Draw without replacement
    // on reload and never repeat the previous image across deck boundaries.
    if (_newCampaign || unseen.len()==0) unseen=clone covers;
    local options=unseen.filter(@(_,entry) entry!=lastCover);
    local cover=_newCampaign?covers[2]:options[::Math.rand(0,options.len()-1)];
    unseen.remove(unseen.find(cover));
    lastCover=cover;
    return {
        imagePath = "ui/screens/" + cover.Image,
        text = _newCampaign ? cover.Opening : tips[::Math.rand(0, tips.len() - 1)],
        PaleSovereignTitle = _newCampaign ? "亡灵主宰" : "亡者手记"
    };
}

local function isPaleSave( _filename )
{
    foreach (meta in ::PersistenceManager.queryStorages())
        if (meta.getFileName() == _filename)
            return meta.getString(originKey) == S.ID;
    return false;
}

S.Mod.hook("scripts/states/main_menu_state", function(q)
{
    q.loading_screen_onQueryData = @(__original) function()
    {
        local filename = this.m.SelectedCampaignFileName;
        if (filename != null)
            return isPaleSave(filename) ? loadingData(false) : __original();

        local settings = this.m.NewCampaignSettings;
        return settings != null && settings.StartingScenario.getID() == S.ID
            ? loadingData(true) : __original();
    };
});

S.Mod.hook("scripts/states/world_state", function(q)
{
    q.loading_screen_onQueryData = @(__original) function()
    {
        if (this.m.ExitGame)
            return __original();

        local filename = this.m.CampaignToLoadFileName;
        if (filename != null)
            return isPaleSave(filename) ? loadingData(false) : __original();

        if (this.m.CombatProperties == null && this.m.EngageCombatPos == null)
            return __original();

        local scene = S.battleLoadingScene(this.m.CombatProperties, this.m.EngageCombatPos, S.isActive());
        return scene != null ? S.battleLoadingData(true, scene) : __original();
    };

    q.onBeforeSerialize = @(__original) function( _out )
    {
        __original(_out);
        if (S.isActive())
            _out.getMetaData().setString(originKey, S.ID);
    };
});

S.Mod.hook("scripts/states/tactical_state", function(q)
{
    q.m.PaleBattleLoadingScene <- null;

    q.setStrategicProperties = @(__original) function( _properties )
    {
        local result = __original(_properties);
        this.m.PaleBattleLoadingScene = _properties != null ? S.battleLoadingScene(_properties, null, S.isActive()) : null;
        return result;
    };

    q.loading_screen_onQueryData = @(__original) function()
    {
        return !this.m.IsExitingToMenu && !this.isScenarioMode() && this.m.PaleBattleLoadingScene != null
            ? S.battleLoadingData(false, this.m.PaleBattleLoadingScene) : __original();
    };
});
