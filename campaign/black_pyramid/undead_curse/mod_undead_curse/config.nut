// Числа баланса мода. Позже — вынести часть в настройки MSU.
::UndeadCurse.Const <- {
	FlagRot = "uc.Rot",               // Тлен, хранится во флагах брата (переживает сохранение)
	FlagPoolBonus = "uc.PoolBonus",   // буст пула, фиксируется при превращении
	FlagForm = "uc.Form",
	FlagFormLevel = "uc.FormLevel",   // уровень брата в момент превращения (лимит приспешников скелета)
	FlagFormAwakening = "uc.FormAwakening",   // ждёт событие пробуждения после выбора формы
	FlagBittenDay = "uc.BittenDay",                       // день укуса некросавантом (для события заражения)
	FlagBiteInjury = "uc.BiteInjury",                     // ID травмы от укуса; событие ждёт, что она ещё не зажила
	FlagBitePermCount = "uc.BitePermCount",               // число увечий до смертельного удара вампира
	FlagCrisisInfectionUsed = "uc.CrisisInfectionUsed",   // флаг мира: событие уже было в этом кризисе
	FlagCurseDue = "uc.CurseDue",                         // на брате: игровое время (сек), когда придёт событие заражения
	CurseDelayHoursMin = 18,                               // задержка события после боя, игровых часов (от)
	CurseDelayHoursMax = 25,                               //                                          (до)
	RitualMedicineCost = 25,
	ThirstMedicinePerDay = 1,         // Жажда: медикаменты в день вместо еды (с заражения)
	FlagHungryHum = "uc.HungryHum",   // Голод: пропуск первого хода в следующем бою
	FlagStabilizedUntil = "uc.StabilizedUntil",   // до какого дня стабилизатор анатома гасит Жажду
	FlagCampfireCalm = "uc.CampfireCalmUntil",     // охотник «проверил» — конфликт утих до этого дня

	PoolBonusFromHitpointsMult = 1.0, // буст пула = базовые ХП брата × это число
	RotCapPct = 0.6,                  // потолок Тлена от полного пула
	RotHealPerDay = 15,               // сколько Тлена снимает один день с медикаментами
	RotHealMedicineCost = 2,          // медикаментов в день на лечение Тлена
	NineLivesFatiguePct = 0.5,        // Nine Lives у нежити: выносливость до 50% пула
	InjuryThresholdMult = 1.33,       // порог травм, как у нежити в Reforged (rf_undead_injury_receiver)
	FormWeaponDamageMult = 1.05,      // бонус урона оружием своей формы

	Necrosavant = {
		LeechPct = 0.25, LeechRangedPct = 0.10,   // Кровавый Раж: доля урона по кровоточащим; вплотную 25%, издалека 10%
		BleedDamage = 5,                          // любое оружие некросаванта открывает рану один раз (как секач без специализации)
		LeechSounds = ["sounds/enemies/vampire_life_drain_01.wav", "sounds/enemies/vampire_life_drain_02.wav", "sounds/enemies/vampire_life_drain_03.wav"],
		FlightRange = 2, FlightAPCost = 4, FlightFatigueCost = 10,
		NightDamageMult = 1.10,                   // Дитя Ночи
		BiteAPCost = 6, BiteFatigueCost = 15,     // Укус Некросаванта
		BiteDifficulty = -40,                     // штраф к проверкам (ванильное очарование: −35, вплотную −40)
		BiteHarvestBonus = -10                    // заряд Жатвы душ: проверка тяжелее
	},
	Mummy = {
		ShellBody = 320, ShellHead = 300,
		DamageReceivedMult = 0.75,    // стартово 25% вместо 35%
		ShellRegenPct = 0.10,         // доля скорлупы за ход без атаки
		ShroudsRestorePct = 0.05,     // пул мумии восстанавливается только в стойке Пелен, за ход
		ShroudsSkipBonusPct = 0.10,   // +10%, если в стойке пропустила ход (итого 15%)
		MiasmaChance = 10,            // врождённые миазмы: % после попадания по мумии
		MiasmaChancePerk = 20,        // с перком Могильные миазмы
		MiasmaRounds = 2,
		InfectAPCost = 9, InfectFatigueCost = 10,   // Заразить труп
		ShroudsAPCost = 3,            // включить Погребальные Пелены
		ShroudsAPPenalty = 2,         // −ОД за ход в стойке
		ShroudsMoveAPCost = 2,        // +ОД за клетку пути в стойке (≈ вдвое)
		ShroudsRegenMult = 0.5,       // восстановление бинтов в ходы с атакой
		FireDamageMult = 1.25,        // горючие пелены: +25% урона от огня
	},
	Skeleton = {
		// Brother raised as a skeleton after death ("Risen"): XP multiplier; he cannot raise the dead
		// and of the undead perk tree only Living Dead and Skeleton Form are open to him.
		RisenXPMult = 0.5,
		MinionScript = "scripts/entity/tactical/enemies/skeleton_light",
		MinionScripts = ["scripts/entity/tactical/enemies/skeleton_light", "scripts/entity/tactical/enemies/skeleton_medium", "scripts/entity/tactical/enemies/skeleton_heavy"],
		MinionLevelBattles = [20, 50, 100],   // уровень приспешника по пережитым боям: 2, 3, 4
		// Характеристики приспешника по уровню (задаются целиком поверх skeleton_light).
		MinionLevels = [
			{ Init = 80,  Melee = 65, MeleeDef = 15, RangedDef = 10, HP = 60 },
			{ Init = 85,  Melee = 75, MeleeDef = 20, RangedDef = 15, HP = 75 },
			{ Init = 85,  Melee = 80, MeleeDef = 25, RangedDef = 20, HP = 85 },
			{ Init = 100, Melee = 85, MeleeDef = 30, RangedDef = 25, HP = 90 }
		],
		// Броня по уровню (без шлема): 2 — как у древнего вспомогательного воина, 3–4 — древняя кольчуга.
		MinionArmor = ["", "scripts/items/armor/ancient/ancient_ripped_cloth", "scripts/items/armor/ancient/ancient_mail", "scripts/items/armor/ancient/ancient_mail"],
		BoneBagWeight = 5,                 // вес «Мешка с костями»
		MinionCap = 4,                     // максимум под контролем на поле
		ControlBase = 1, ControlDominion = 1, ControlSoulHarvest = 2,   // контроль: база, +Власть Могилы, +Жатва душ
		MinionShield = "scripts/items/shields/wooden_shield_old",           // ветхий круглый (ступень 1)
		MinionShieldAdvanced = "scripts/items/shields/worn_heater_shield",  // потёртый геральдический (ступени 2–3)
		RaiseAPCost = 6, RaiseFatigueCost = 20,      // поднять нового приспешника или павшего брата — тяжело
		SummonAPCost = 3, SummonFatigueCost = 5,     // вызвать уже готового из сумки — легче
		RibsDamageMult = 0.75, CorpseRestorePct = 0.05, RiseCharges = 1, RiseChargesUnarmored = 2, RiseChargesResonance = 2, RisePoolPct = 0.5
	},
	PerkResonance = "perk.uc_necrotic_resonance",

	BlockedSkills = ["actives.recover"],
};

// Для нежити травмы только костные. Список собран из групп Reforged RF_Undead/RF_Skeleton
// за вычетом костных травм (нос, рёбра, челюсть).
::Const.Injury.ExcludedInjuries.add("UC_Undead", [
	"injury.rf_black_eye", "injury.bruised_leg", "injury.crushed_windpipe", "injury.severe_concussion",
	"injury.rf_heat_stroke", "injury.inhaled_flames", "injury.burnt_face", "injury.burnt_legs", "injury.burnt_hands",
	"injury.cut_artery", "injury.cut_throat", "injury.exposed_ribs", "injury.grazed_neck", "injury.ripped_ear",
	"injury.split_nose", "injury.cut_achilles_tendon", "injury.cut_arm_sinew", "injury.cut_leg_muscles",
	"injury.deep_abdominal_cut", "injury.deep_chest_cut", "injury.sprained_ankle",
	"injury.grazed_kidney", "injury.pierced_cheek", "injury.pierced_lung", "injury.pierced_side",
	"injury.pierced_arm_muscles", "injury.pierced_chest", "injury.pierced_leg_muscles", "injury.stabbed_guts",
	"injury.cut_arm", "injury.deep_face_cut", "injury.pierced_hand", "injury.split_hand", "injury.split_shoulder", "injury.infection"
]);

// Имя и иконка формы (трейт «Живой Мертвец» после выбора формы скрыт, текст совпадает с описанием происхождения).
::UndeadCurse.buildFormLook <- function()
{
	::UndeadCurse.Const.FormLook <- {
		uc_form_skeleton_effect = {
			Name = ::UndeadCurse.L("Skeleton", "Скелет", "骷髅"), Icon = "ui/perks/perk_609.png",
			Text = ::UndeadCurse.L(" is a skeleton. He was once a man. Now only bones are left of him. But these bones are surprisingly hard to kill.", " — скелет. Он когда-то был человеком. Теперь от него остались лишь кости. Но эти кости на удивление живучие.", "是一具骷髅。他曾经也是人，如今只剩下一副骨架，但这些骨头意外地难以摧毁。")
		},
		uc_form_mummy_effect = {
			Name = ::UndeadCurse.L("Mummy", "Мумия", "木乃伊"), Icon = "ui/perks/perk_594.png",
			Text = ::UndeadCurse.L(" is a mummy. He smells of incense and the grave.", " — мумия. Он пахнет ладаном и могилой.", "是一具木乃伊，身上散发着熏香与坟墓的气味。")
		},
		uc_form_necrosavant_effect = {
			Name = ::UndeadCurse.L("Necrosavant", "Некросавант", "死灵吸血鬼"), Icon = "ui/perks/perk_595.png",
			Text = ::UndeadCurse.L(" is a necrosavant. He drinks the blood of others and casts no reflection.", " — некросавант. Пьёт чужую кровь и не отражается в зеркалах.", "是一名死灵吸血鬼。他啜饮他人的鲜血，镜中也映不出他的身影。")
		}
	};
}
::UndeadCurse.buildFormLook();

// Звуки форм (из ванильных файлов врагов). Пустой список — форма молчит в этом событии,
// чтобы из нежити не доносились человеческие стоны и крики.
::UndeadCurse.Const.VampireSounds <- {
	DamageReceived = ["sounds/enemies/vampire_hurt_01.wav", "sounds/enemies/vampire_hurt_02.wav", "sounds/enemies/vampire_hurt_03.wav"],
	Death = ["sounds/enemies/vampire_death_01.wav", "sounds/enemies/vampire_death_02.wav", "sounds/enemies/vampire_death_03.wav"],
	Idle = ["sounds/enemies/vampire_idle_01.wav", "sounds/enemies/vampire_idle_02.wav", "sounds/enemies/vampire_idle_03.wav"]
};
::UndeadCurse.Const.FormSounds <- {
	uc_form_necrosavant_effect = ::UndeadCurse.Const.VampireSounds,
	uc_form_mummy_effect = ::UndeadCurse.Const.VampireSounds,   // как в Black Pyramid: мумия наследует звуки некросаванта
	uc_form_skeleton_effect = {   // из ванильного scripts/entity/tactical/skeleton.nut; Move звучит через раз (хук playSound)
		DamageReceived = ["sounds/enemies/skeleton_hurt_01.wav", "sounds/enemies/skeleton_hurt_02.wav", "sounds/enemies/skeleton_hurt_03.wav", "sounds/enemies/skeleton_hurt_04.wav", "sounds/enemies/skeleton_hurt_06.wav"],
		Death = ["sounds/enemies/skeleton_death_01.wav", "sounds/enemies/skeleton_death_02.wav", "sounds/enemies/skeleton_death_03.wav", "sounds/enemies/skeleton_death_04.wav", "sounds/enemies/skeleton_death_05.wav", "sounds/enemies/skeleton_death_06.wav"],
		Resurrect = ["sounds/enemies/skeleton_rise_01.wav", "sounds/enemies/skeleton_rise_02.wav", "sounds/enemies/skeleton_rise_03.wav", "sounds/enemies/skeleton_rise_04.wav"],
		Idle = ["sounds/enemies/skeleton_idle_01.wav", "sounds/enemies/skeleton_idle_02.wav", "sounds/enemies/skeleton_idle_03.wav", "sounds/enemies/skeleton_idle_04.wav", "sounds/enemies/skeleton_idle_05.wav", "sounds/enemies/skeleton_idle_06.wav"],
		Move = ["sounds/enemies/skeleton_idle_01.wav", "sounds/enemies/skeleton_idle_02.wav", "sounds/enemies/skeleton_idle_03.wav", "sounds/enemies/skeleton_idle_04.wav", "sounds/enemies/skeleton_idle_05.wav", "sounds/enemies/skeleton_idle_06.wav"]
	}
};
// Человеческие голосовые события, которые у нежити глушим (если такие есть в игре).
::UndeadCurse.Const.MutedHumanSounds <- ["Fatigue", "Flee", "NoDamageReceived", "Other1", "Other2", "Other3"];

// Поглощение жизни: чавкающий звук секача по плоти (ванильный cleave.nut, SoundsA).
::UndeadCurse.Const.ConsumeLifeSounds <- [
	"sounds/combat/cleave_hit_hitpoints_01.wav",
	"sounds/combat/cleave_hit_hitpoints_02.wav",
	"sounds/combat/cleave_hit_hitpoints_03.wav"
];

// Мини-иконки статусов над бойцом — кисти из собственного атласа мода (brushes/mod_bp_undead_curse.brush).
::UndeadCurse.Const.MiniIcons <- {
	RiseFromBones = "perk_uc_rise_from_the_bones_mini",
	OnTheEdge = "perk_uc_on_the_edge_mini",
	Subjugated = "perk_uc_subject_to_anothers_will_mini",
	Decrepitude = "perk_uc_decrepitude_mini",
	FuneralShrouds = "perk_uc_funeral_shrouds_mini",
	Hunger = "perk_uc_hunger_mini",
	HorrifyingPresence = "perk_uc_horrifying_presence_mini"
};

// Условия врождённых активок форм (вес = −StaminaModifier предмета).
::UndeadCurse.Const.FormGear <- {
	NecroBodyWeight = 10, NecroHeadWeight = 5,
	MummyBodyWeight = 20, MummyMinVision = -1
};

// Постоянные увечья мягких тканей — снимаются при превращении (костные остаются:
// broken_knee, broken_elbow_joint, maimed_foot, missing_finger, missing_hand, missing_eye).
::UndeadCurse.Const.SoftPermanentInjuries <- [
	"injury.missing_ear", "injury.missing_nose", "injury.collapsed_lung_part",
	"injury.weakened_heart", "injury.brain_damage", "injury.traumatized"
];

// Пассивки ветки.
::UndeadCurse.Const.Perks <- {
	GraveColdPct = 0.05, GraveColdCap = 15,            // Могильный Холод: доля макс. ХП в конце хода, потолок
	DreadResolve = 10, DreadMinVision = 0,             // Ужасающий Лик: −решимость соседям; шлем без минуса к обзору
	DecrepitudeChance = 15, DecrepitudeStat = 10, DecrepitudeHPMult = 0.75,   // Одряхление
	SoulHarvestMax = 3,                                // Жатва душ: заряды
	WaveAPCost = 9, WaveFatigueCost = 15,              // Волна Ужаса
	ConsumeAPCost = 9, ConsumeLifePct = 0.5            // Поглощение жизни: 9 ОД, 50% макс. ХП жертвы
};
::UndeadCurse.Const.GraveColdSounds <- ["sounds/enemies/rf_frostbound_effect_01.wav", "sounds/enemies/rf_frostbound_effect_02.wav"];

// Мухи над заражённым трупом — частицы по образцу маркера воскрешения Hardened (HD_Reanimation),
// кисти роя шамана гоблинов (bust_flies_*).
::UndeadCurse.Const.FliesParticles <- [{
	Delay = 0, Quantity = 12, LifeTimeQuantity = 0, SpawnRate = 6,
	Brushes = ["bust_flies_01", "bust_flies_02", "bust_flies_03", "bust_flies_04", "bust_flies_05"],
	Stages = [
		{ LifeTimeMin = 1.0, LifeTimeMax = 1.6, ColorMin = ::createColor("ffffff00"), ColorMax = ::createColor("ffffff00"),
		  ScaleMin = 0.35, ScaleMax = 0.5, RotationMin = 0, RotationMax = 359, TorqueMin = -60, TorqueMax = 60,
		  VelocityMin = 10, VelocityMax = 25, DirectionMin = ::createVec(-1.0, -0.2), DirectionMax = ::createVec(1.0, 0.6),
		  SpawnOffsetMin = ::createVec(-20, -5), SpawnOffsetMax = ::createVec(20, 25) },
		{ LifeTimeMin = 1.0, LifeTimeMax = 1.6, ColorMin = ::createColor("ffffffd0"), ColorMax = ::createColor("ffffffff"),
		  ScaleMin = 0.35, ScaleMax = 0.5, RotationMin = 0, RotationMax = 359, TorqueMin = -60, TorqueMax = 60,
		  VelocityMin = 10, VelocityMax = 25, DirectionMin = ::createVec(-1.0, -0.6), DirectionMax = ::createVec(1.0, 0.6) },
		{ LifeTimeMin = 0.5, LifeTimeMax = 0.8, ColorMin = ::createColor("ffffff00"), ColorMax = ::createColor("ffffff00"),
		  ScaleMin = 0.35, ScaleMax = 0.5, RotationMin = 0, RotationMax = 359 }
	]
}];

// Укус Некросаванта — звук альпа (ванильный sleep_skill).
::UndeadCurse.Const.BiteSounds <- ["sounds/enemies/dlc2/alp_sleep_01.wav", "sounds/enemies/dlc2/alp_sleep_02.wav", "sounds/enemies/dlc2/alp_sleep_03.wav", "sounds/enemies/dlc2/alp_sleep_04.wav", "sounds/enemies/dlc2/alp_sleep_05.wav", "sounds/enemies/dlc2/alp_sleep_06.wav"];

// Мясо и мясные продукты в обозе (ID по имени файла ванильных припасов).
::UndeadCurse.Const.MeatItems <- ["supplies.smoked_ham", "supplies.cured_venison", "supplies.dried_lamb", "supplies.strange_meat", "supplies.cured_rations", "supplies.fermented_unhold_heart"];

::UndeadCurse.Const.EmbalmerRotHeal <- 20;   // бальзамировщик снимает Тлен

// Трейты, которые теряют смысл у нежити и снимаются при превращении.
::UndeadCurse.Const.TraitsRemovedOnTransform <- [
	"trait.gluttonous",   // Обжора — мертвец не ест
	"trait.spartan",      // Спартанец — еда больше не важна
	"trait.drunkard",     // Пьяница — не пьёт
	"trait.fat",          // Толстый — плоти больше нет
	"trait.asthmatic",    // Астматик — не дышит
	"trait.iron_lungs",   // Железные лёгкие — не дышит
	"trait.ailing",       // Хилый — нежить не болеет и не травится
	"trait.bleeder",      // Кровоточивый — нежить не кровоточит
	"trait.fear_undead",      // Боязнь нежити — он сам нежить
	"trait.fear_greenskins",  // Боязнь зеленокожих — нежить не знает страха
	"trait.fear_beasts"       // Боязнь чудовищ — нежить не знает страха
];

// Отладочные логи в log.html. Для релиза выключены: синхронизация ХП срабатывает очень часто.
::UndeadCurse.Const.DebugFatigueLog <- false;   // траты выносливости и синхронизация зеркала ХП
::UndeadCurse.Const.DebugBonesLog <- false;     // груды костей скелета
::UndeadCurse.Const.DebugCurseLog <- true;      // событие заражения: укус, гейты, выбор кандидата (вкл., чтобы видеть работу)
