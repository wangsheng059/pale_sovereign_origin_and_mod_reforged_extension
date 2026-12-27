// ============================================================
// Black Pyramid: Smith — texts
//
// Every entry is [ English, Russian ]. ::BPSmith.T("Key") picks the language
// through ::Elemental.L (the Black Pyramid language switch) at call time.
// "%s" placeholders are filled with ::BPSmith.Tf("Key", arg1, arg2, ...).
// ============================================================

::BPSmith.Strings <- {
	// ── Perks ──
	ApprenticeName = ["学徒", "学徒"],
	ApprenticeDesc = [
		"在锻炉旁度过的数小时，教会此人观察、倾听与学习。获得[color=%positive%]+5%[/color]经验值，并开启铁匠技能路线。\n\n[color=%negative%]此技能只能作为第一个技能选择：一旦将技能点花在其他技能上，就无法再选择。此技能不能重置。[/color]",
		"在锻炉旁度过的数小时，教会此人观察、倾听与学习。获得[color=%positive%]+5%[/color]经验值，并开启铁匠技能路线。\n\n[color=%negative%]此技能只能作为第一个技能选择：一旦将技能点花在其他技能上，就无法再选择。此技能不能重置。[/color]"
	],
	SmithName = ["铁匠", "铁匠"],
	SmithDesc = [
		"真正精通锤与铁砧的工匠。额外获得[color=%positive%]+5%[/color]经验（与学徒技能合计[color=%positive%]+10%[/color]）。达到%s级后，此人便可在设有武器匠铺的城镇使用店内铁砧，将武器熔炼成金属锭，或根据设计图锻造新武器。\n\n若队伍中有多名铁匠，则由等级最高者负责锻造。",
		"真正精通锤与铁砧的工匠。额外获得[color=%positive%]+5%[/color]经验（与学徒技能合计[color=%positive%]+10%[/color]）。达到%s级后，此人便可在设有武器匠铺的城镇使用店内铁砧，将武器熔炼成金属锭，或根据设计图锻造新武器。\n\n若队伍中有多名铁匠，则由等级最高者负责锻造。"
	],
	// The same text on a brother who has already reached the level (no %s here).
	SmithDescReady = [
		"真正精通锤与铁砧的工匠。额外获得[color=%positive%]+5%[/color]经验（与学徒技能合计[color=%positive%]+10%[/color]）。此人已懂得使用设有武器匠铺的城镇中的铁砧，可以将武器熔炼成金属锭，或根据设计图锻造新武器。\n\n若队伍中有多名铁匠，则由等级最高者负责锻造。",
		"真正精通锤与铁砧的工匠。额外获得[color=%positive%]+5%[/color]经验（与学徒技能合计[color=%positive%]+10%[/color]）。此人已懂得使用设有武器匠铺的城镇中的铁砧，可以将武器熔炼成金属锭，或根据设计图锻造新武器。\n\n若队伍中有多名铁匠，则由等级最高者负责锻造。"
	],
	ApprenticeTooLate = ["已锁定：学徒只能作为第一个技能选择——此角色已经花费过技能点", "已锁定：学徒只能作为第一个技能选择——此角色已经花费过技能点"],
	SmithRequiresApprentice = ["需要学徒技能", "需要学徒技能"],
	SmithBlocked = ["这双手已不复当年：此人再也无法操作铁砧，也无法通过锻造继续成长。", "这双手已不复当年：此人再也无法操作铁砧，也无法通过锻造继续成长。"],
	SmithGrowthInfo = [
		"锻造工作也能磨炼铁匠本人：每次锻造有 [color=%positive%]%s[/color] 的概率（名器为 [color=%positive%]%s[/color]，淬炼为 [color=%positive%]%s[/color]）永久获得以下一项提升：决心+1–2、最大疲劳值+1–2，或近战技能+1。",
		"锻造工作也能磨炼铁匠本人：每次锻造有 [color=%positive%]%s[/color] 的概率（名器为 [color=%positive%]%s[/color]，淬炼为 [color=%positive%]%s[/color]）永久获得以下一项提升：决心+1–2、最大疲劳值+1–2，或近战技能+1。"
	],
	SmithExhaustInfo = [
		"锻造后，铁匠会[color=%negative%]精疲力尽[/color]（最大疲劳值降低40%，持续1–3天）。连续锻造不会叠加效果。",
		"锻造后，铁匠会[color=%negative%]精疲力尽[/color]（最大疲劳值降低40%，持续1–3天）。连续锻造不会叠加效果。"
	],
	ExhaustedDone = ["%s已精疲力尽。", "%s已精疲力尽。"],
	SmithGrowthTotal = ["锻炉磨炼：%s", "锻炉磨炼：%s"],
	GrowthDone = ["%s在铁砧旁变得更强健：%s。", "%s在铁砧旁变得更强健：%s。"],
	GrowBravery    = ["决心", "决心"],
	GrowStamina    = ["最大疲劳值", "最大疲劳值"],
	GrowMeleeSkill = ["近战技能", "近战技能"],
	SmithTooLow = ["达到%s级后即可操作铁砧。", "达到%s级后即可操作铁砧。"],
	SmithReady = ["可以操作铁砧。锻造伤害加成上限：最高[color=%positive%]+%s%[/color]。", "可以操作铁砧。锻造伤害加成上限：最高[color=%positive%]+%s%[/color]。"],
	GroupName = ["铁匠", "铁匠"],

	// ── Items ──
	IngotName = ["金属锭", "金属锭"],
	IngotDesc = [
		"由普通武器熔炼而成的优质金属锭。铁匠只需四块金属锭和一张设计图，就能锻造一把新武器。",
		"用普通武器熔炼出的优质钢锭。铁匠只需四块金属锭和一张设计图，就能锻造一把新武器。"
	],
	FineIngotName = ["高级金属锭", "高级金属锭"],
	FineIngotDesc = [
		"由名器熔炼而成的上乘金属锭。四块高级金属锭和一张设计图足以锻造一把名器。",
		"用名器熔炼出的上乘钢锭。四块高级金属锭和一张设计图足以锻造一把名器。"
	],
	SchematicName = ["设计图：%s", "设计图：%s"],
	SchematicDesc = [
		"记录武器细节与尺寸的精密图纸。铁匠可以在铁砧旁依图锻造武器：普通金属锭可锻造普通武器，高级金属锭则可锻造名器。",
		"记录武器细节与尺寸的精密图纸。铁匠可以在铁砧旁依图锻造武器：普通金属锭可锻造普通武器，高级金属锭则可锻造名器。"
	],
	SchematicSource = ["来源：%s。", "来源：%s。"],
	SchematicUnknown = ["未知武器", "未知武器"],
	UnknownEnemy = ["未知敌人", "未知敌人"],

	// ── Forged weapon tooltip ──
	ForgedBy = ["由铁匠%s锻造", "由铁匠%s锻造"],
	ForgedBonus = ["锻造加成：最小伤害+%s（+%s%），最大伤害+%s（+%s%）", "锻造加成：最小伤害+%s（+%s%），最大伤害+%s（+%s%）"],

	// ── Anvil window ──
	AnvilTitle = ["铁砧", "铁砧"],
	AnvilSubTitle = ["熔炼、锻造、淬炼名器并铸造黄金", "熔炼、锻造、淬炼名器并铸造黄金"],
	AnvilHeader = ["铁砧", "铁砧"],
	StashHeader = ["物资箱", "物资箱"],
	ButtonSmelt = ["熔炼", "熔炼"],
	ButtonForge = ["锻造", "锻造"],
	ButtonBack = ["返回", "返回"],
	NameLabel = ["名称", "名称"],
	SmithLine = ["铁匠：%s（等级%s），伤害加成最高+%s%", "铁匠：%s（等级%s），伤害加成最高+%s%"],
	HintEmpty = ["放入一把武器以进行熔炼，或放入四块金属锭和一张设计图以进行锻造。", "放入一把武器以进行熔炼，或放入四块金属锭和一张设计图以进行锻造。"],
	HintCantSmelt = ["此物品无法熔炼。", "此物品无法熔炼。"],
	HintSmelt = ["熔炼后获得：%s。", "熔炼后获得：%s。"],
	HintNeedIngots = ["锻造需要%s块相同种类的金属锭（当前%s块）。", "锻造需要%s块相同种类的金属锭（当前%s块）。"],
	HintNeedSchematic = ["锻造需要一张设计图。", "锻造需要一张设计图。"],
	HintClearTop = ["请先取走顶部槽位中的物品：锻造完成的武器会放在这里。", "请先取走顶部槽位中的物品：锻造完成的武器会放在这里。"],
	HintForgeRegular = ["准备就绪：可锻造一把伤害加成最高+%s%的普通武器。", "准备就绪：可锻造一把伤害加成最高+%s%的普通武器。"],
	HintForgeFamed = ["准备就绪：可锻造一把名器。", "准备就绪：可锻造一把名器。"],
	HintMixed = ["金属锭必须属于同一种类。", "金属锭必须属于同一种类。"],
	HintNoSmith = ["队伍中没有能够操作铁砧的铁匠。", "队伍中没有能够操作铁砧的铁匠。"],
	SlotTaken = ["该槽位已被占用。", "该槽位已被占用。"],
	NotForAnvil = ["此物品无法在铁砧上使用。", "此物品无法在铁砧上使用。"],
	StashFull = ["物资箱已满。", "物资箱已满。"],
	ConfirmSmeltTitle = ["熔炼一把有历史的武器？", "熔炼一把有历史的武器？"],
	ConfirmSmeltText = [
		"[color=%negative%]%s[/color]有自己的历史：队伍编年史中记录的击杀与持有者、忠诚武器加成，或铁匠的锻造成果。熔炼会将其永久摧毁。",
		"[color=%negative%]%s[/color]有自己的历史：队伍编年史中记录的击杀与持有者、忠诚武器加成，或铁匠的锻造成果。熔炼会将其永久摧毁。"
	],

	// ── Tempering / casting ──
	ButtonTemper = ["淬炼", "淬炼"],
	ButtonCast = ["铸造", "铸造"],
	TemperTooltip = ["使用两份林德蠕龙之血和一块金锭，淬炼顶部槽位中的名器：随机提升一项属性。", "使用两份林德蠕龙之血和一块金锭，淬炼顶部槽位中的名器：随机提升一项属性。"],
	CastTooltip = ["将黄金物品熔铸成金锭。重量：王冠和圣杯为3，金币为2，石块、贵重物品和徽记为1。累计重量达到%s即可铸成一块金锭，超出的部分会损失。", "将黄金物品熔铸成金锭。重量：王冠和圣杯为3，金币为2，石块、贵重物品和徽记为1。累计重量达到%s即可铸成一块金锭，超出的部分会损失。"],
	HintTemperNeedWeapon = ["淬炼：请将一把名器放入顶部槽位。", "淬炼：请将一把名器放入顶部槽位。"],
	HintTemperNotFamed = ["只有名器才能淬炼。", "只有名器才能淬炼。"],
	HintTemperNeed = ["淬炼需要%s份林德蠕龙之血（当前%s份）和%s块金锭（当前%s块）。", "淬炼需要%s份林德蠕龙之血（当前%s份）和%s块金锭（当前%s块）。"],
	HintTemperReady = ["准备就绪：淬炼%s。", "准备就绪：淬炼%s。"],
	HintTemperNothing = ["这把武器没有可通过淬炼提升的属性。", "这把武器没有可通过淬炼提升的属性。"],
	HintCastWeight = ["黄金重量：%s / %s。", "黄金重量：%s / %s。"],
	HintCastReady = ["准备就绪：可铸造一块金锭。", "准备就绪：可铸造一块金锭。"],
	HintCastExcess = ["准备就绪：可铸造一块金锭。[color=%negative%]超出的%s重量将会损失。[/color]", "准备就绪：可铸造一块金锭。[color=%negative%]超出的%s重量将会损失。[/color]"],
	HintMixedKinds = ["金属锭、淬炼材料和黄金物品不能同时放在铁砧上。", "金属锭、淬炼材料和黄金物品不能同时放在铁砧上。"],
	HintTooManyBlood = ["两份林德蠕龙之血就足够了。", "两份林德蠕龙之血就足够了。"],
	HintTooManyGold = ["一块金锭就足够了。", "一块金锭就足够了。"],
	TemperDone = ["已淬炼：%s。", "已淬炼：%s。"],
	TemperLine = ["已淬炼（%s）：%s", "已淬炼（%s）：%s"],
	TemperDmg = ["伤害%s", "伤害%s"],
	TemperArmor = ["护甲伤害%s", "护甲伤害%s"],
	TemperShield = ["盾牌伤害%s", "盾牌伤害%s"],
	TemperHead = ["命中头部概率%s", "命中头部概率%s"],
	TemperAcc = ["命中精度%s", "命中精度%s"],
	TemperStam = ["重量%s", "重量%s"],

	HintToAnvil = ["放到铁砧上", "放到铁砧上"],
	HintToStash = ["放回物资箱", "放回物资箱"],

	// ── Shop button ──
	AnvilButtonTitle = ["铁砧", "铁砧"],
	AnvilButtonText = ["将武器熔炼成金属锭，并根据设计图锻造新武器。", "将武器熔炼成金属锭，并根据设计图锻造新武器。"],
	AnvilButtonNoSmith = [
		"需要一名等级达到%s、拥有铁匠技能且身体状况良好的队员：不能缺失手掌或手指，肘关节不能受损，脑部也不能受伤。",
		"需要一名等级达到%s、拥有铁匠技能且身体状况良好的队员：不能缺失手掌或手指，肘关节不能受损，脑部也不能受伤。"
	],
	SmeltTooltip = ["将顶部槽位中的武器熔炼成金属锭。", "将顶部槽位中的武器熔炼成金属锭。"],
	ForgeTooltip = ["使用四块金属锭和设计图锻造武器。新武器会出现在顶部槽位。", "使用四块金属锭和设计图锻造武器。新武器会出现在顶部槽位。"],
	// ── Apprentice's Note ──
	NoteName = ["学徒笔记", "学徒笔记"],
	NoteDesc = [
		"旧日大师亲手写下的褶皱笔记：既有学徒第一年在锻炉旁应该学到的一切，也有一些不该告诉他们的诀窍。",
		"旧日大师亲手写下的褶皱笔记：既有学徒第一年在锻炉旁应该学到的一切，也有一些不该告诉他们的诀窍。"
	],
	NoteAnvil = [
		"[color=%positive%]铁砧[/color]：位于任何城镇的武器匠铺。拥有铁匠技能的队员达到%s级后即可使用。",
		"[color=%positive%]铁砧[/color]：位于任何城镇的武器匠铺。拥有铁匠技能的队员达到%s级后即可使用。"
	],
	NoteSmelt = [
		"[color=%positive%]熔炼[/color]：普通武器→金属锭；名器→高级金属锭。木材、布料、乐器和旗帜无法熔炼。",
		"[color=%positive%]熔炼[/color]：普通武器→金属锭；名器→高级金属锭。木材、布料、乐器和旗帜无法熔炼。"
	],
	NoteForge = [
		"[color=%positive%]锻造[/color]：%s块同类金属锭＋一张武器设计图。普通金属锭可锻造带伤害加成的普通武器，高级金属锭可锻造名器。",
		"[color=%positive%]锻造[/color]：%s块同类金属锭＋一张武器设计图。普通金属锭可锻造带伤害加成的普通武器，高级金属锭可锻造名器。"
	],
	NoteTemper = [
		"[color=%positive%]淬炼[/color]：一把名器＋%s份林德蠕龙之血＋%s块金锭。每次淬炼都会随机提升武器的一项属性。",
		"[color=%positive%]淬炼[/color]：一把名器＋%s份林德蠕龙之血＋%s块金锭。每次淬炼都会随机提升武器的一项属性。"
	],
	NoteCast = [
		"[color=%positive%]铸造黄金[/color]：将总重量达到%s的黄金物品铸成金锭。镶宝石王冠和黄金圣杯重量为3，古代金币为2，闪亮石块、变形贵重品和哥布林军衔徽记为1。",
		"[color=%positive%]铸造黄金[/color]：将总重量达到%s的黄金物品铸成金锭。镶宝石王冠和黄金圣杯重量为3，古代金币为2，闪亮石块、变形贵重品和哥布林军衔徽记为1。"
	],
	NoteSchematics = [
		"[color=%positive%]设计图[/color]：从被击败的持械敌人身上获得——普通敌人掉落较少，首领和冠军掉落较多。",
		"[color=%positive%]设计图[/color]：从被击败的持械敌人身上获得——普通敌人掉落较少，首领和冠军掉落较多。"
	],
	NotePouch = [
		"[color=%positive%]学徒工具袋[/color]：每名学徒都有一个，学徒可放%s格材料，铁匠可放%s格。选中角色后，物资箱筛选按钮旁会显示铁砧按钮。",
		"[color=%positive%]学徒工具袋[/color]：每名学徒都有一个，学徒可放%s格材料，铁匠可放%s格。选中角色后，物资箱筛选按钮旁会显示铁砧按钮。"
	],
	NoteInfo = [
		"本笔记仅供参考，不提供任何实际效果；阅读后可出售或丢弃。",
		"本笔记仅供参考，不提供任何实际效果；阅读后可出售或丢弃。"
	],
	// ── Apprentice's Pouch ──
	PouchTitle = ["学徒工具袋", "学徒工具袋"],
	PouchTooltip = [
		"铁匠专用的材料袋，可存放金属锭、高级金属锭、金锭、设计图和林德蠕龙之血，其他物品无法放入。\n\n学徒：%s格；铁匠：%s格。不增加携带重量，也无法在战斗中使用。\n\n可在物资箱与工具袋之间拖动材料，或右键点击。在铁砧界面中，会打开负责锻造的铁匠的工具袋：将材料拖到铁砧上或右键点击即可。\n\n如果队员离开队伍或失去铁匠技能，超出容量的物品会转移到物资箱。",
		"铁匠专用的材料袋，可存放金属锭、高级金属锭、金锭、设计图和林德蠕龙之血，其他物品无法放入。\n\n学徒：%s格；铁匠：%s格。不增加携带重量，也无法在战斗中使用。\n\n可在物资箱与工具袋之间拖动材料，或右键点击。在铁砧界面中，会打开负责锻造的铁匠的工具袋：将材料拖到铁砧上或右键点击即可。\n\n如果队员离开队伍或失去铁匠技能，超出容量的物品会转移到物资箱。"
	],
	PouchFull = ["工具袋已满。", "工具袋已满。"],
	PouchHintToStash = ["放入物资箱", "放入物资箱"],
	PouchHintToAnvil = ["放到铁砧上", "放到铁砧上"],
	PouchAnvilEmpty = ["铁匠的工具袋是空的。", "铁匠的工具袋是空的。"],
	NameTooltip = ["可选：为锻造的武器命名。", "可选：为锻造的武器命名。"]
};

::BPSmith.T <- function( _key )
{
	if (!(_key in ::BPSmith.Strings)) return _key;
	local s = ::BPSmith.Strings[_key];
	local text = ::Elemental.L(s[0], s[1]);
	text = ::MSU.String.replace(text, "%positive%", ::Const.UI.Color.PositiveValue, true);
	text = ::MSU.String.replace(text, "%negative%", ::Const.UI.Color.NegativeValue, true);
	return text;
};

// Fill "%s" placeholders in order.
::BPSmith.Tf <- function( _key, ... )
{
	local text = ::BPSmith.T(_key);
	foreach (a in vargv)
	{
		local idx = text.find("%s");
		if (idx == null) break;
		text = text.slice(0, idx) + a + text.slice(idx + 2);
	}
	return text;
};
