::HumanSlaveCapture <-
{
	ID = "hsc_human_slave_capture",
	Version = "6.0.0",
	DisplayName = "亡灵主宰·俘虏与试炼",

	Config =
	{
		// 文本语言："中文" 或 "English"（模组设置里可随时切换）
		Language = "中文",

		// 普通击杀后的捕获几率（百分比）
		CaptureChance = 10,
		// 被网住（effects.net）的敌人被击杀后的捕获几率（百分比）
		NetCaptureChance = 90,

		// 奴隶等级范围
		MinLevel = 1,
		MaxLevel = 9,
		// “高等级”区间
		HighLevelMin = 7,
		HighLevelMax = 9,
		// 第多少天时高等级概率达到峰值
		DaysToPeak = 100,
		// 峰值时，等级落在 HighLevelMin~HighLevelMax 的概率（百分比）
		HighLevelChanceAtPeak = 50,

		// 在正常特技点数之外额外获得的特技点数范围
		MinExtraPerkPoints = 0,
		MaxExtraPerkPoints = 3,
		// 随机获得的背景特质数量范围
		MinTraits = 1,
		MaxTraits = 2,
		// 是否保留敌人的冠军特质（racial.champion）
		KeepChampion = true,
		// 是否复制敌人的外貌
		CopyAppearance = true,
		// v5：招募时清空俘虏自带的全部装备（武器/盾牌/护甲/头盔）
		StripRecruitEquipment = true,

		// 单场战斗最多收获的奴隶数量
		MaxCapturesPerBattle = 12,

		// 俘虏先作为货物放进仓库（true），还是直接加入战团（false）
		RecruitToStash = true,
		// 仓库空间不足时，是否直接让俘虏加入战团
		FallbackToRosterIfStashFull = true,

		// 招募时获得的临时伤数量范围
		MinTempInjuries = 2,
		MaxTempInjuries = 8,
		// 永久伤概率（百分比，二者互斥）
		PermanentInjuryChance1 = 40,
		PermanentInjuryChance2 = 10,
		// 获得“害怕”状态的概率（百分比）
		FearChance = 60,
		// 初始属性随机浮动范围（每项属性 ±该值）
		AttributeVariance = 15,
		// 八重试炼所需的最少俘虏数量
		TrialCaptiveCount = 8,
		// 八重试炼可选兄弟的数量上限
		TrialMaxSelectable = 6,
		// 八重试炼实际可派出的兄弟数量上限
		TrialMaxParticipants = 3,

		// v4：是否启用 8 个平衡事件
		EnableStoryEvents = true,
		// v4：撕肉者每回合结束时的触发概率（百分比）
		FleshTearerChance = 40,
		// v4：「承诺收手」等选项暂停捕获的天数
		CaptureSuspendDays = 30,

		// 是否向 log.html 输出调试信息
		Debug = false
	},

	// 本场战斗已判定捕获、但尚未在战斗结束后结算的敌人
	Pending = [],

	// MSU 模组设置对象（没有 MSU 时为 null，全部回退到 Config）
	MSUMod = null,
	// MSU 设置项的原文（用于切换语言后刷新名称与说明）
	MSUSettings = [],
	MSUSettingPage = null,
	MSUSettingLang = null,

	// 八重试炼的临时状态
	Trial =
	{
		Active = false,
		Participants = [],
		Items = [],
		LastWinner = null,
		// 每个冠军俘虏按其背景缓存好的 11 级成长与特技
		ChampionData = {},
		// 8 名试炼敌人的生成定义
		EnemyDefs = [],
		Spawned = 0,
		Padded = false,
		PadAttempts = 0,
		ItemsRemoved = false
	},

	// v4：事件战斗的临时状态
	EventCombat =
	{
		// 已经排好队列、等待战斗真正开始的标记
		Armed = false,
		// 战斗已经真正开始
		Active = false,
		// 本场战斗禁止捕获
		NoCapture = false,
		CombatID = "",
		// 事件战斗结束后需要继续用到的数据（事件 onClear 会清空事件自己的 m 表）
		Fought = [],
		TargetBro = null
	},

	// 没有 World.Flags 时的退路
	CaptureSuspendedUntil = 0,

	// 敌人没有玩家那样的“背景”技能，这里按敌人单位类型推断一个最接近的背景。
	// 顺序很重要：越具体的规则越靠前。
	BackgroundRules =
	[
		["kings_guard", "kings_guard_background"],
		["hedge_knight", "hedge_knight_background"],
		["knight", "hedge_knight_background"],
		["swordmaster", "swordmaster_background"],
		["noble_footman", "retired_soldier_background"],
		["noble_billman", "retired_soldier_background"],
		["noble_greatsword", "retired_soldier_background"],
		["noble_sergeant", "retired_soldier_background"],
		["noble_arbalester", "retired_soldier_background"],
		["noble_man_at_arms", "retired_soldier_background"],
		["noble", "adventurous_noble_background"],
		["vizier", "adventurous_noble_background"],
		["councilman", "adventurous_noble_background"],
		["envoy", "adventurous_noble_background"],
		["regent", "adventurous_noble_background"],
		["officer", "retired_soldier_background"],
		["standard_bearer", "militia_background"],
		["conscript", "militia_background"],
		["militia", "militia_background"],
		["thrall", "slave_barbarian_background"],
		["barbarian", "barbarian_background"],
		["nomad_archer", "nomad_ranged_background"],
		["nomad_slinger", "slave_background"],
		["nomad", "nomad_background"],
		["bandit_marksman", "poacher_background"],
		["bandit_poacher", "poacher_background"],
		["bandit", "slave_background"],
		["raider", "raider_background"],
		["mercenary", "sellsword_background"],
		["sellsword", "sellsword_background"],
		["caravan", "caravan_hand_background"],
		["peasant_southern", "daytaler_southern_background"],
		["peasant", "daytaler_background"],
		["daytaler", "daytaler_background"],
		["cultist", "cultist_background"],
		["assassin_southern", "assassin_southern_background"],
		["assassin", "assassin_background"],
		["gladiator", "gladiator_background"],
		["executioner_southern", "executioner_southern_background"],
		["executioner", "executioner_background"],
		["deserter", "deserter_background"],
		["witchhunter", "witchhunter_background"],
		["bounty_hunter", "sellsword_background"],
		["houndmaster", "houndmaster_background"],
		["beastmaster", "beast_hunter_background"],
		["manhunter", "manhunter_background"],
		["paladin", "old_paladin_background"],
		["oathbringer", "old_paladin_background"],
		["firstborn", "old_paladin_background"],
		["crusader", "crusader_background"],
		["anatomist", "anatomist_background"],
		["desert_devil", "assassin_southern_background"],
		["desert_stalker", "assassin_southern_background"],
		["master_archer", "hunter_background"],
		["hunter", "hunter_background"],
		["poacher", "poacher_background"],
		["arbalester", "poacher_background"],
		["marksman", "poacher_background"],
		["slinger", "poacher_background"],
		["archer", "poacher_background"],
		["drummer", "minstrel_background"],
		["minstrel", "minstrel_background"],
		["madman", "flagellant_background"],
		["flagellant", "flagellant_background"],
		["engineer", "mason_background"],
		["gunner", "sellsword_background"],
		["slave_northern", "slave_barbarian_background"],
		["slave_barbarian", "slave_barbarian_background"],
		["slave", "slave_background"],
		["beggar", "beggar_background"],
		["vagabond", "vagabond_background"],
		["thief", "thief_background"],
		["graverobber", "graverobber_background"],
		["shepherd", "shepherd_background"],
		["farmhand", "farmhand_background"],
		["farmer", "farmhand_background"],
		["mason", "mason_background"],
		["miner", "miner_background"],
		["lumberjack", "lumberjack_background"],
		["tailor", "tailor_background"],
		["butcher", "butcher_background"],
		["monk", "monk_background"],
		["priest", "monk_background"],
		["historian", "historian_background"],
		["apprentice", "apprentice_background"],
		["squire", "squire_background"],
		["bastard", "bastard_background"],
		["wildman", "wildman_background"]
	]
};
