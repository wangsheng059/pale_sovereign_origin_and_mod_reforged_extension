::UndeadCurse.PerkDefBuilders <- [];
// Описания перков ветки. Иконки лежат в gfx/ui/perks (perk_593 … perk_619, у каждой есть _sw-вариант).
// Общий текст перка и трейта «Живой Мертвец» (у трейта вместо «Брат» — имя бойца).
::UndeadCurse.getLivingDeadText <- @() ::UndeadCurse.L("The first step of becoming undead.\n\nOnce a form is chosen, the undead become immune to fear, poison, bleeding, charm, hexes and sleep.\n\nUndead perks only work once a form is chosen; taking them earlier is an investment in the future.\n\nOnce a form is chosen, fatigue becomes hitpoints. Damage drains Fatigue, and when it runs out, the undead perish.\n\nEach form grants one innate passive and one innate active skill. The passive works with any equipment. The active requires suitable armor — the conditions are listed in the form's description.\n\nThe other undead skills have their own conditions, or none at all.\n\n[color=", "Первая ступень превращения в нежить.\n\nПосле выбора формы нежить получает иммунитет к страху, яду, кровотечению, очарованию, проклятьям и сну.\n\nПерки нежити работают только после выбора формы; если брать их до выбора формы — это инвестиция в будущее.\n\nПосле выбора формы выносливость становится здоровьем. Урон отнимает Выносливость, когда она кончается — нежить погибает.\n\nКаждая форма даёт один врождённый пассивный и один врождённый активный навык. Пассивный работает при любом снаряжении. Активный требует подходящей брони — условия написаны в описании формы.\n\nОстальные навыки нежити имеют свои условия или не имеют их вовсе.\n\n[color=", "成为不死者的第一步。\n\n选择一种形态后，不死者将免疫恐惧、中毒、流血、魅惑、诅咒和睡眠效果。\n\n不死者专属特技只有在选择形态后才会生效；提前学习相当于为未来投资。\n\n选择形态后，疲劳值将转化为生命值。受到伤害会消耗疲劳值；疲劳值耗尽时，不死者便会死亡。\n\n每种形态都会赋予一个天生被动技能和一个天生主动技能。被动技能不受装备限制；主动技能需要满足相应护甲条件，具体要求见形态说明。\n\n其他不死者技能也可能有各自的使用条件，也有一些没有额外限制。\n\n[color=") + ::Const.UI.Color.NegativeValue + ::UndeadCurse.L("]Undead abilities do not affect other undead.[/color]", "]Способности нежити не действуют на другую нежить.[/color]", "]不死者的能力不会影响其他不死者。[/color]");

::UndeadCurse.PerkDefBuilders.push(function() { return [
	{
		ID = "perk.uc_living_dead",
		Script = "scripts/skills/perks/perk_uc_living_dead",
		Name = ::UndeadCurse.L("Living Dead", "Живой Мертвец", "活死人"),
		Tooltip = ::UndeadCurse.L("This brother is touched by an ancient curse of the undead. ", "Брат затронут древним проклятьем нежити. ", "这名雇佣兵受到了古老的不死诅咒。 ") + ::UndeadCurse.getLivingDeadText(),
		Icon = "ui/perks/perk_593.png",
		IconDisabled = "ui/perks/perk_593_sw.png"
	}
]; });

// Перки форм: только одна форма нежити.
::UndeadCurse.FormPerkIDs <- ["perk.uc_form_mummy", "perk.uc_form_necrosavant", "perk.uc_form_skeleton"];
::UndeadCurse.verifyFormPrerequisites <- function( _player, _tooltip )
{
	// Уровень не проверяем: 7-й ряд и так открывается только после 6 потраченных очков.
	foreach (id in ::UndeadCurse.FormPerkIDs)
	{
		if (_player.getSkills().hasSkill(id))
		{
			_tooltip.push({ id = 3, type = "hint", icon = "ui/icons/icon_locked.png", text = ::UndeadCurse.L("A form has already been chosen", "Форма уже выбрана", "已经选择了一种形态") });
			return false;
		}
	}
	return true;
}

// Остальная ветка.
::UndeadCurse.PerkDefBuilders.push(function() { return [
	{
		ID = "perk.uc_horrifying_presence",
		Script = "scripts/skills/perks/perk_uc_horrifying_presence",
		Name = ::UndeadCurse.L("Horrifying Visage", "Ужасающий Лик", "恐怖面容"),
		Tooltip = ::UndeadCurse.L("+10 Threat on adjacent tiles. Allies get this debuff too unless you have Restraint of Dust. Works without a helmet or with a helmet that has no vision penalty.", "+10 к угрозе на соседних клетках. Союзники также получают этот дебафф, если нет перка Обуздание Праха. Работает без шлема или в шлеме, у которого нет минуса к обзору.", "相邻格内所有活物的威胁值提高 10。若未学习“尘埃束缚”，盟友也会受到此减益。未戴头盔或佩戴不降低视野的头盔时均可生效。"),
		Icon = "ui/perks/perk_603.png",
		IconDisabled = "ui/perks/perk_603_sw.png"
	},
	{
		ID = "perk.uc_grave_miasma",
		Script = "scripts/skills/perks/perk_uc_grave_miasma",
		Name = ::UndeadCurse.L("Grave Miasma", "Могильные миазмы", "墓穴瘴气"),
		Tooltip = "[color=" + ::Const.UI.Color.NegativeValue + ::UndeadCurse.L("]Mummy only.[/color] The chance to release miasma when the mummy is hit rises from the innate 10% to 20%.", "]Только мумия.[/color] Шанс выпустить миазмы после попадания по мумии растёт с врождённых 10% до 20%.", "]仅木乃伊生效。[/color] 木乃伊受到攻击时释放瘴气的概率由基础 10% 提高至 20%。"),
		Icon = "ui/perks/perk_598.png",
		IconDisabled = "ui/perks/perk_598_sw.png"
	},
	{
		ID = "perk.uc_child_of_night",
		Script = "scripts/skills/perks/perk_uc_child_of_night",
		Name = ::UndeadCurse.L("Child of the Night", "Дитя Ночи", "夜之子"),
		Tooltip = "[color=" + ::Const.UI.Color.NegativeValue + ::UndeadCurse.L("]Necrosavant only.[/color] +10% damage at night. Blood Flight reaches 1 tile farther — by day and by night, if the vampire wears no armor at all.", "]Только некросавант.[/color] Ночью +10% урона. Кровавый полёт достаёт на 1 клетку дальше — днём и ночью, если вампир полностью без брони.", "]仅死灵吸血鬼生效。[/color] 夜间伤害提高 10%。若完全不穿护甲，白天和夜晚的“血之飞行”距离均增加 1 格。"),
		Icon = "ui/perks/perk_611.png",
		IconDisabled = "ui/perks/perk_611_sw.png"
	},
	{
		ID = "perk.uc_grave_cold",
		Script = "scripts/skills/perks/perk_uc_grave_cold",
		Name = ::UndeadCurse.L("Grave Chill", "Могильный Холод", "墓穴寒意"),
		Tooltip = ::UndeadCurse.L("All adjacent living, allies included: damage equal to 5% of their maximum hitpoints at the end of each turn, 15 at most.", "Всем живым вплотную, включая союзников: урон 5% от их максимального здоровья в конце каждого хода, не больше 15.", "每回合结束时，对所有相邻的活物（包括盟友）造成相当于其最大生命值 5% 的伤害，最高 15 点。"),
		Icon = "ui/perks/perk_606.png",
		IconDisabled = "ui/perks/perk_606_sw.png"
	},
	{
		ID = "perk.uc_wave_of_terror",
		Script = "scripts/skills/perks/perk_uc_wave_of_terror",
		Name = ::UndeadCurse.L("Wave of Terror", "Волна Ужаса", "恐惧浪潮"),
		Tooltip = ::UndeadCurse.L("Active skill: a morale check for all living creatures adjacent to you. Allies are affected too. It stops affecting allies once the Restraint of Dust perk is taken.", "Активный навык: проверка морали у всех живых существ рядом с вами. Затрагивает и союзников. Действие на союзников прекращается, если взят перк Обуздание Праха.", "主动技能：对所有相邻的活物进行士气检定，盟友也会受到影响。学习“尘埃束缚”后，该技能不再影响盟友。"),
		Icon = "ui/perks/perk_604.png",
		IconDisabled = "ui/perks/perk_604_sw.png"
	},
	{
		ID = "perk.uc_decrepitude",
		Script = "scripts/skills/perks/perk_uc_decrepitude",
		Name = ::UndeadCurse.L("Decrepitude", "Одряхление", "衰朽"),
		Tooltip = ::UndeadCurse.L("An enemy that hits the undead brother in melee has a 15% chance to be cursed: −10 to all attributes except hitpoints, and −25% maximum hitpoints. Triggers once per battle on each target. [color=", "Враг, попавший по брату-нежити в ближнем бою, с шансом 15% получает проклятие: −10 ко всем характеристикам, кроме здоровья, и −25% максимума здоровья. На каждую цель срабатывает один раз за бой. [color=", "敌人在近战中命中不死者时，有 15% 概率受到诅咒：除生命值外的所有属性 −10，最大生命值 −25%。每场战斗对每个目标最多触发一次。[color=") + ::Const.UI.Color.NegativeValue + ::UndeadCurse.L("]Also affects allies who hit the dead brother.[/color]", "]Действует и на своих, кто попал по мертвецу.[/color]", "]盟友攻击这名亡者时也会受到影响。[/color]"),
		Icon = "ui/perks/perk_605.png",
		IconDisabled = "ui/perks/perk_605_sw.png"
	},
	{
		ID = "perk.uc_rot_restraint",
		Script = "scripts/skills/perks/perk_uc_rot_restraint",
		Name = ::UndeadCurse.L("Restraint of Dust", "Обуздание Праха", "尘埃束缚"),
		Tooltip = ::UndeadCurse.L("Horrifying Visage, Grave Chill, Wave of Terror, miasma and Decrepitude no longer affect allies. Without this perk, all of these hit your own at full strength.", "Ужасающий Лик, Могильный Холод, Волна Ужаса, миазмы и Одряхление больше не действуют на союзников. Без этого перка все штрафы по своим работают в полную силу.", "恐怖面容、墓穴寒意、恐惧浪潮、瘴气和衰朽不再影响盟友。未学习此特技时，这些效果都会完整作用于己方。"),
		Icon = "ui/perks/perk_597.png",
		IconDisabled = "ui/perks/perk_597_sw.png"
	},
	{
		ID = "perk.uc_consume_life",
		Script = "scripts/skills/perks/perk_uc_consume_life",
		Name = ::UndeadCurse.L("Consume Life", "Поглощение жизни", "吞噬生命"),
		Tooltip = ::UndeadCurse.L("Active skill: during the next turn, every enemy finished off replenishes the undead's fatigue by 50% of the target's maximum hitpoints. If no enemy is finished off that turn, the effect is wasted.", "Активный навык: в следующий ход каждое добивание противника восполняет выносливость нежити на 50% от максимального здоровья цели. Если не смог добить ни одного противника за ход — эффект сгорает.", "主动技能：在下一回合中，每击杀一名敌人，便恢复相当于目标最大生命值 50% 的疲劳值。若该回合没有击杀敌人，效果便会浪费。"),
		Icon = "ui/perks/perk_610.png",
		IconDisabled = "ui/perks/perk_610_sw.png"
	},
	{
		ID = "perk.uc_necrotic_resonance",
		Script = "scripts/skills/perks/perk_uc_necrotic_resonance",
		Name = ::UndeadCurse.L("Necrotic Resonance", "Некротический резонанс", "死灵共鸣"),
		Tooltip = ::UndeadCurse.L("Necrosavant: subjugation from Necrosavant's Bite (from Dominion of the Grave) lasts a turn longer. Mummy: the mummy's miasma clouds last a turn longer. Skeleton: +1 charge of Rise from the Bones — only without armor and helmet (does not work if the skeleton wears any armor or helmet).", "Некросавант: подчинение от Укуса Некросаванта (из перка Власть Могилы) действует на ход дольше. Мумия: облака миазм мумии действуют на ход дольше. Скелет: +1 заряд «Восстать из костей» — если скелет без брони и шлема (если на скелете есть броня или шлем — не работает).", "死灵吸血鬼：由“墓穴支配”的“死灵吸血鬼之噬”造成的支配效果延长 1 回合。木乃伊：木乃伊的瘴气云持续时间延长 1 回合。骷髅： “骸骨复起”额外获得 1 次使用次数，但必须不穿护甲且不戴头盔；穿戴任意护甲或头盔时不生效。"),
		Icon = "ui/perks/perk_601.png",
		IconDisabled = "ui/perks/perk_601_sw.png"
	},
	{
		ID = "perk.uc_soul_harvest",
		Script = "scripts/skills/perks/perk_uc_soul_harvest",
		Name = ::UndeadCurse.L("Soul Harvest", "Жатва душ", "灵魂收割"),
		Tooltip = ::UndeadCurse.L("Kills build up to 3 soul charges (lost after battle); charges are not spent. At 3 charges — Skeleton: keeps 2 more minions on the field; Mummy: its miasma clouds last a turn longer; Necrosavant: Necrosavant's Bite is more successful — the subjugation roll against the target gets a bonus.", "Убийства копят до 3 зарядов душ (после боя сгорают); заряды не тратятся. При 3 зарядах — Скелет: держит на поле на 2 приспешников больше; Мумия: облака её миазм держатся на ход дольше; Некросавант: Укус Некросаванта более успешен — бросок на подчинение цели проходит с бонусом.", "击杀敌人最多积累 3 层灵魂充能（战斗结束后清空），充能不会被消耗。达到 3 层时：骷髅可额外维持 2 个仆从；木乃伊的瘴气云延长 1 回合；死灵吸血鬼的“死灵吸血鬼之噬”更容易成功，对目标的支配检定获得加成。"),
		Icon = "ui/perks/perk_602.png",
		IconDisabled = "ui/perks/perk_602_sw.png"
	},
	{
		ID = "perk.uc_dominion",
		Script = "scripts/skills/perks/perk_uc_dominion",
		Name = ::UndeadCurse.L("Dominion of the Grave", "Власть Могилы", "墓穴支配"),
		Tooltip = ::UndeadCurse.L("Skeleton: keeps 1 more minion on the field; minions rise with a shield and guard their creator as bodyguards. Necrosavant: the Necrosavant's Bite active — an adjacent enemy falls under your control if it fails a Resolve check. Mummy: the Infect Corpse active (9 AP) — flies swarm over a corpse on an adjacent tile, and at the start of the mummy's next turn a miasma cloud rises there; it stacks with the mummy's own miasma.", "Скелет: держит на поле на 1 приспешника больше; приспешники встают со щитом и держатся у создателя как телохранители. Некросавант: активка Укус Некросаванта — враг вплотную попадает под контроль, если проваливает бросок на решимость. Мумия: активка Заразить труп (9 ОД) — над трупом на соседней клетке вьются мухи, а в начале следующего хода мумии поднимается облако миазм; оно складывается с миазмами самой мумии.", "骷髅：可额外维持 1 个仆从；仆从会持盾复起，并作为护卫保护召唤者。死灵吸血鬼：主动技能“死灵吸血鬼之噬”——相邻敌人若未通过决心检定，便会被你控制。木乃伊：主动技能“感染尸体”（9 行动点）——相邻格尸体上会聚集苍蝇，并在木乃伊下一回合开始时生成一团瘴气；该瘴气可与木乃伊自身的瘴气叠加。"),
		Icon = "ui/perks/perk_614.png",
		IconDisabled = "ui/perks/perk_614_sw.png"
	},
	{
		ID = "perk.uc_deferred_death",
		Script = "scripts/skills/perks/perk_uc_deferred_death",
		Name = ::UndeadCurse.L("Deferred Death", "Отсроченная смерть", "延迟死亡"),
		Tooltip = "[color=" + ::Const.UI.Color.NegativeValue + ::UndeadCurse.L("]Skeleton only.[/color] A living brother nearby who takes a killing blow stays “On the Edge” with 1 hitpoint; if he is not bandaged during his next turn, he dies.", "]Только скелет.[/color] Живой брат рядом при смертельном ударе остаётся «На краю» с 1 ХП; если в его следующий ход его не перевяжут — он умирает.", "]仅骷髅形态生效。[/color] 附近的活着的雇佣兵受到致命一击时，会以 1 点生命值进入“濒死边缘”状态；若其下一回合结束前未被包扎，便会死亡。"),
		Icon = "ui/perks/perk_599.png",
		IconDisabled = "ui/perks/perk_599_sw.png"
	},
	{
		ID = "perk.uc_form_mummy",
		Script = "scripts/skills/perks/perk_uc_form_mummy",
		Name = ::UndeadCurse.L("Mummy Form", "Форма мумии", "木乃伊形态"),
		Tooltip = ::UndeadCurse.L("Final form. Passive (always): Mummy Wraps — magic-soaked wraps protect any body part without armor: 320 on the body and 300 on the head, and reduce damage taken there. No dodging in wraps: Nimble does not apply to hits on wrapped parts, but Battle Forged counts the wraps as armor; 10% chance to release miasma when hit. Active: Funeral Shrouds — only without armor and helmet: the shrouds are wound straight over the wraps. Only one undead form can be chosen.", "Окончательная форма. Пассивка (всегда): Бинты Мумии — пропитанные магией бинты защищают ту часть тела, где нет брони: 320 тело и 300 голова, и снижают урон по ней. В бинтах не увернёшься: Ловкач не действует на удары по забинтованным частям, зато Боевая закалка считает бинты бронёй; 10% шанс выпустить миазмы после попадания по себе. Активка: Погребальные Пелены — только без брони и без шлема: пелены накладываются прямо на бинты. Можно выбрать только одну форму нежити.", "最终形态。被动技能（始终生效）：“木乃伊裹布”——浸透魔力的裹布可保护未穿护甲的部位：躯干护甲值 320、头部护甲值 300，并降低这些部位受到的伤害。裹布无法闪避： “灵巧”不会减免裹布部位受到的攻击，但“钢铁意志”会将裹布视为护甲；受击时有 10% 概率释放瘴气。主动技能：“葬礼裹尸布”——仅在不穿护甲且不戴头盔时可用，裹尸布会直接缠绕在裹布外。只能选择一种不死形态。"),
		Icon = "ui/perks/perk_594.png",
		IconDisabled = "ui/perks/perk_594_sw.png",
		verifyPrerequisites = ::UndeadCurse.verifyFormPrerequisites
	},
	{
		ID = "perk.uc_form_necrosavant",
		Script = "scripts/skills/perks/perk_uc_form_necrosavant",
		Name = ::UndeadCurse.L("Necrosavant Form", "Форма некросаванта", "死灵吸血鬼形态"),
		Tooltip = ::UndeadCurse.L("Final form. Passive (always): Blood Frenzy — heals by hitting bleeding targets (25% of damage, 10% at range). Active: Blood Flight for 2 tiles — light armor only (body up to 10 weight, helmet up to 5). In heavier armor the necrosavant cannot take flight. Only one undead form can be chosen.", "Окончательная форма. Пассивка (всегда): Кровавый Раж — отхил по кровоточащим целям (25% урона, издалека 10%). Активка: Кровавый полёт на 2 клетки — только в лёгкой броне (тело до 10 веса, шлем до 5). В более тяжёлой броне некросавант не взлетит. Можно выбрать только одну форму нежити.", "最终形态。被动技能（始终生效）：“血之狂乱”——攻击流血目标时恢复生命值，恢复量为造成伤害的 25%（远程攻击为 10%）。主动技能：“血之飞行”，移动距离 2 格；仅可穿轻型护甲（躯干护甲重量不超过 10，头盔不超过 5）。护甲过重时无法飞行。只能选择一种不死形态。"),
		Icon = "ui/perks/perk_595.png",
		IconDisabled = "ui/perks/perk_595_sw.png",
		verifyPrerequisites = ::UndeadCurse.verifyFormPrerequisites
	},
	{
		ID = "perk.uc_form_skeleton",
		Script = "scripts/skills/perks/perk_uc_form_skeleton",
		Name = ::UndeadCurse.L("Skeleton Form", "Форма скелета", "骷髅形态"),
		Tooltip = ::UndeadCurse.L("Final form. Passive (always): Rise from the Bones — once per battle in any armor, twice without armor and helmet (3 times with Necrotic Resonance). Active: Raise the Dead. Does not work with a shield. Only one undead form can be chosen.", "Окончательная форма. Пассивка (всегда): Восстать из костей — в любой броне 1 раз за бой, без брони и шлема 2 раза (3 с Некротическим резонансом). Активка: Поднять Мёртвого. Не работает со щитом. Можно выбрать только одну форму нежити.", "最终形态。被动技能（始终生效）：“骸骨复起”——每场战斗可使用 1 次；不穿护甲且不戴头盔时可使用 2 次（拥有“死灵共鸣”时为 3 次）。主动技能：“复起亡者”。持盾时无法使用。只能选择一种不死形态。"),
		Icon = "ui/perks/perk_609.png",
		IconDisabled = "ui/perks/perk_609_sw.png",
		verifyPrerequisites = ::UndeadCurse.verifyFormPrerequisites
	}
]; });

foreach (b in ::UndeadCurse.PerkDefBuilders) ::DynamicPerks.Perks.addPerks(b());

// Восставший из мёртвых (поднятый скелетом павший брат): из ветки нежити ему доступны
// только «Живой Мертвец» и «Форма скелета», остальные перки закрыты.
::UndeadCurse.RisenAllowedPerks <- { "perk.uc_living_dead": true, "perk.uc_form_skeleton": true };
::UndeadCurse.wrapRisenPrereq <- function( _orig )
{
	return function( _player, _tooltip )
	{
		if (::UndeadCurse.isRisen(_player))
		{
			_tooltip.push({ id = 3, type = "hint", icon = "ui/icons/icon_locked.png",
				text = ::UndeadCurse.L("Locked: a brother risen from death can only take Living Dead and Skeleton Form", "Закрыто: восставшему из мёртвых доступны только Живой Мертвец и Форма скелета", "已锁定：死而复生的雇佣兵只能学习“活死人”和“骷髅形态”") });
			return false;
		}
		return _orig == null ? true : _orig(_player, _tooltip);
	};
};
foreach (b in ::UndeadCurse.PerkDefBuilders)
{
	foreach (d in b())
	{
		if (d.ID in ::UndeadCurse.RisenAllowedPerks) continue;
		local def = ::Const.Perks.findById(d.ID);
		if (def == null) continue;
		local orig = ("verifyPrerequisites" in def) ? def.verifyPrerequisites : null;
		def.verifyPrerequisites <- ::UndeadCurse.wrapRisenPrereq(orig);
	}
}
