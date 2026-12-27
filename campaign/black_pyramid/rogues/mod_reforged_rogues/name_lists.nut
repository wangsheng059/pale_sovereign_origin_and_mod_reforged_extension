// =============================================================================
//  Name lists for the 10 brigand archetypes.
//  Each list is a flat array of "%randomname% <suffix>" entries.
//  The game rolls a random name and plugs it in; suffix is the distinguishing
//  title for this archetype.
// =============================================================================

{
	local buildList = function(_suffixes) {
		local out = [];
		foreach (suf in _suffixes) out.push("%randomname% " + suf);
		return out;
	};

	// 1) Veteran Brawler — ex-mercenary with a two-handed weapon, notched and scarred
	::Const.Strings.RR_VeteranTitles <- buildList([
		"缺口者",   "伤痕者",   "劈砍者",     "裂颅者",
		"血手",  "老铁",      "破碎者",   "双刃",
		"掠夺者",    "沉默者",    "铁颚",       "不屈者",
	]);

	// 2) Heavy Deserter — veteran soldier turned outlaw, heavy armor and shield
	::Const.Strings.RR_DeserterTitles <- buildList([
		"逃兵",  "背誓者", "寒钢",   "叛徒",
		"流亡者",     "叛乱者",    "铁壁",    "堕落者",
		"逃亡者",  "灰斗篷",       "叛逆者","弃民",
	]);

	// 3) Crossbowman — patient sniper, often ex-mercenary or ex-guard
	::Const.Strings.RR_CrossbowmanTitles <- buildList([
		"弩矢手", "鹰眼",       "无声射手","寒指",
		"耐心者",   "穿腹者",       "红矢",    "神射手",
		"狙击手",    "一针见血",        "守望者",   "钢指",
	]);

	// 4) Stalker — dual-wielding killer, very fast, hunts isolated targets
	::Const.Strings.RR_StalkerTitles <- buildList([
		"潜行者",   "快手",     "毒蛇",     "双牙",
		"暗影",     "夜影",    "割喉者", "血语",
		"沟渠之鬼",    "短刃",      "笑面者",    "剃刀笑脸",
	]);

	// 5) Captain — brigand commander, rallies others, leads from the front
	::Const.Strings.RR_CaptainTitles <- buildList([
		"队长",   "战争领主",   "战旗",        "黑旗",
		"铁嗓",     "猎犬之主","指挥官","守卫者",
		"鸦盔",      "灰烬者",     "恐惧",     "无地之主",
	]);

	// 6) Duelist — pit-fighter who never dropped either blade
	::Const.Strings.RR_DuelistTitles <- buildList([
		"决斗者",   "双钢",   "双锋",      "角斗士",
		"交叉之刃",    "格挡者",     "双双成对",   "不屈者",
		"剑术家",    "铁十字",     "胜者",    "不败者",
	]);

	// 7) Blade Dancer — street duelist who turned speed into art
	::Const.Strings.RR_BladeDancerTitles <- buildList([
		"刀锋舞者",    "银刃",   "旋风",     "迅手",
		"疾影",      "刀锋回旋",     "踏步者",      "风刃",
		"快钢",    "华舞",  "双影",     "不可触及者",
	]);

	// 8) Blademaster — he spent years learning this; it shows
	::Const.Strings.RR_BlademasterTitles <- buildList([
		"剑术大师","双手皆能",   "双重死亡",    "技艺",
		"招式",      "剑圣","活刃","不灭之式",
		"双噬",      "不屈追猎者","臻于完美", "最后一课",
	]);

	// 9) Skirmisher — opens with javelins, finishes in melee
	::Const.Strings.RR_SkirmisherTitles <- buildList([
		"投掷者",    "铁雨",      "先见血",    "标枪手",
		"散兵","迅捷变位",   "开路者",    "红矛",
		"齐射",    "精准投掷",    "终结者",    "双重打击",
	]);

	// 10) Ironbreaker — tribesman who learned that iron is not a shield; it is a target.
	//     Internal key is RR_IronbreakerTitles (was RR_BerserkerTitles).
	//     The entity still registers as RR_BanditBerserker for save compatibility,
	//     but its display name and titles are fully renamed.
	::Const.Strings.RR_IronbreakerTitles <- buildList([
		"破铁者","破甲者",  "解甲者","无畏者",
		"粉碎者",   "铁器杀手",   "铿锵者",   "凹痕制造者",
		"重甲粉碎者",   "碾压者", "锤生者",    "铁之灾厄",
	]);
}

{
	local buildList = function(_suffixes) {
		local out = [];
		foreach (suf in _suffixes) out.push("%randomname% " + suf);
		return out;
	};

	::Const.Strings.RR_DesertHawkTitles <- buildList([
		"苍鹰",      "疾眼",      "铁羽",     "猎隼",
		"尘弹",      "近距弩矢",     "引弓者",      "沙弓",
		"神射手",  "先见",    "针锋",    "天际线",
	]);
	::Const.Strings.RR_DervishTitles <- buildList([
		"苦修旋舞者",   "双月",      "旋舞者",  "双弯刀",
		"沙旋",     "旋转者",  "虔信者",    "刀刃风暴",
		"银旋",    "仪式者",    "忠信者",  "双曲刃",
	]);
	::Const.Strings.RR_SandStalkerTitles <- buildList([
		"暗影",    "沙鬼",     "沉默者",    "夜丘",
		"无形者",    "尘影",    "潜伏者",    "黑沙",
		"空洞者",    "毒蛇",     "暗沙丘",      "海市蜃楼",
	]);
	::Const.Strings.RR_NorthIronbreakerTitles <- buildList([
		"破铁者",   "碎甲者",   "裂甲者", "凿击者",
		"开路者",    "末日之斧",       "破碎者",   "钢铁劈斩",
		"不屈追猎者","护甲克星",     "铁咬",      "楔入者",
	]);
	::Const.Strings.RR_AxeHurlerTitles <- buildList([
		"投掷者",    "掷铁者",     "斧雨",       "投射者",
		"送颅者",     "齐射",    "重投者",     "血红投掷",
		"远投者",  "掷骨者",     "先手",     "弧线",
	]);
}


// Cult of the Hollow Hand name lists
// Wrapped in its own block so local buildList is in scope.
{
	local buildList = function(_suffixes) {
		local out = [];
		foreach (suf in _suffixes) out.push("%randomname% " + suf);
		return out;
	};

	// Hollow Pilgrims — fresh converts, no markings, road-weary
	::Const.Strings.RR_HollowPilgrimTitles <- buildList([
		"朝圣者",      "流浪者",     "尘足",         "磨破双足者",
		"生于旅途",     "乞行者",    "灰烬兄弟",      "寻道者",
		"无印者",     "迷途者",        "灰兜帽",         "乞丐",
	]);

	// Dark Acolytes — young, unmarked, still hungry to prove themselves
	::Const.Strings.RR_DarkAcolyteTitles <- buildList([
		"未染血者",   "受印者",   "灰拳",       "空洞之眼",
		"新肉身",    "虔信者",       "利爪兄弟",     "忏悔者",
		"寒掌",         "觉醒者",     "灰烬兄弟",      "第一课",
	]);

	// Hands of Mercy — Qi turned to healing, not striking; the cult's mender
	::Const.Strings.RR_HandOfMercyTitles <- buildList([
		"修补者",       "慈悲",        "开掌",        "疗愈者",
		"静手",   "药膏兄弟",     "药膏",        "低语者",
		"抚慰者",     "最后一息",  "温和者",       "静水",
	]);

	// Hollow Penitents — stripped of all, tattooed by the brotherhood's rites
	::Const.Strings.RR_HollowPenitentTitles <- buildList([
		"无肉者",    "空壳者",      "骨爪",         "虚无",
		"血绘",       "不死者",      "空洞者",       "伤痕者",
		"赤身者",       "坚忍者",     "烙印者",      "铁皮",
	]);

	// Dark Priors — patient, hooded, the last thing their victims see clearly
	::Const.Strings.RR_DarkPriorTitles <- buildList([
		"黑暗修士长",   "牧者",     "灰斗篷",       "无形者",
		"暗影修士长", "冷意",         "最后一课",  "兜帽者",
		"不屈者",   "黑暗牧者","虚空之声",        "铁修士长",
	]);
}


// Monk champion names — used ONLY by the cult roles that can become champions
// (Dark Acolyte, Hand of Mercy, Dark Prior). Bare names, no title.
::Const.Strings.RR_MonkChampionNames <- [
	"罗睺罗",     "舍利弗",     "摩德伽",     "那伽鲁那",
	"世亲",       "寂天",       "鸠摩罗加",   "莲华",
	"杜尔瓦萨",   "瓦希什瓦",   "迦布罗",     "那罗陀",
	"毗古那",     "婆罗遮跋",   "楼陀罗",     "祈什摩",
];
