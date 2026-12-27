// -----------------------------------------------------------------------------------------
// 1. Register our six perks into ::Const.Perks.LookupMap.
//    We do this INLINE (not in a scripts/config/*.nut file) because BB's preload.nut
//    auto-scans scripts/config/ before ::Const.Perks exists, which would crash.
// -----------------------------------------------------------------------------------------
local function green( _text ) { return ::Const.UI.getColorized(_text + "", ::Const.UI.Color.PositiveValue); }
local function red( _text )   { return ::Const.UI.getColorized(_text + "", ::Const.UI.Color.NegativeValue); }

local function registerPerk( _perk )
{
	_perk.Row <- 0;                    // unused by DPF, kept for vanilla UI compatibility
	_perk.Unlocks <- 0;                // same
	_perk.Description <- _perk.Tooltip;
	::Const.Perks.LookupMap[_perk.ID] <- _perk;
}

registerPerk({
	ID = "perk.bp_aug.quick"
	Script = "scripts/skills/perks/perk_bp_aug_quick"
	Name = "迅捷"
	Tooltip = "天生敏捷。主动值上限提高+10%（在疲劳惩罚生效前计算）。"
	Icon = "ui/perks/BP_Augmenteds/perk_560.png"
	IconDisabled = "ui/perks/BP_Augmenteds/perk_560_sw.png"
});

registerPerk({
	ID = "perk.bp_aug.ahead_of_the_curve"
	Script = "scripts/skills/perks/perk_bp_aug_ahead_of_the_curve"
	Name = "先发制人"
	Tooltip = "有时，取胜的最佳方式就是先发制人。获得相当于当前主动值10%的额外近战技能和远程技能，两项加成各自最高为+20。加成会随战斗中的当前主动值变化，并随着疲劳累积而降低。"
	Icon = "ui/perks/BP_Augmenteds/perk_561.png"
	IconDisabled = "ui/perks/BP_Augmenteds/perk_561_sw.png"
});

registerPerk({
	ID = "perk.bp_aug.poke_and_kite"
	Script = "scripts/skills/perks/perk_bp_aug_poke_and_kite"
	Name = "刺击游走"
	Tooltip = "利用主动优势造成更高伤害。获得相当于当前主动值8%的额外最低与最高伤害，最高加成+15。加成会随战斗中的当前主动值变化，并随着疲劳累积而降低。"
	Icon = "ui/perks/BP_Augmenteds/perk_562.png"
	IconDisabled = "ui/perks/BP_Augmenteds/perk_562_sw.png"
});

registerPerk({
	ID = "perk.bp_aug.doctrine_endurance"
	Script = "scripts/skills/perks/perk_bp_aug_doctrine_endurance"
	Name = "坚忍教义"
	Tooltip = "信念是抵御痛苦的良药。额外获得相当于当前决心12%的生命伤害与护甲伤害减免。并且免疫击晕。"
	Icon = "ui/perks/BP_Augmenteds/perk_563.png"
	IconDisabled = "ui/perks/BP_Augmenteds/perk_563_sw.png"
});

registerPerk({
	ID = "perk.bp_aug.close_combat_archer"
	Script = "scripts/skills/perks/perk_bp_aug_close_combat_archer"
	Name = "近战弓手"
	Tooltip = "娴熟的弓手即使陷入近身混战，也能闪避攻击并用弓反击。弓可以在被敌人近战接敌时使用，弩不适用。当持近战武器的敌人相邻并威胁你时，你的远程技能降低10点，直到威胁解除（敌人被击晕、逃跑或无法继续接战也会解除）。"
	Icon = "ui/perks/BP_Augmenteds/perk_564.png"
	IconDisabled = "ui/perks/BP_Augmenteds/perk_564_sw.png"
});

registerPerk({
	ID = "perk.bp_aug.shadow_reaper"
	Script = "scripts/skills/perks/perk_bp_aug_shadow_reaper"
	Name = "暗影收割者"
	Tooltip = "如幽灵般穿梭于黑暗之间。夜间战斗时，近战技能、远程技能、最大主动值和决心提高10%，每回合额外恢复3点疲劳。"
	Icon = "ui/perks/BP_Augmenteds/perk_565.png"
	IconDisabled = "ui/perks/BP_Augmenteds/perk_565_sw.png"
});

registerPerk({
	ID = "perk.bp_aug.disguise_master"
	Script = "scripts/skills/perks/perk_bp_aug_disguise_master"
	Name = "伪装大师"
	Tooltip = "获得主动技能“伪装”。只要3格内没有敌人，就可以随时激活，使自己融入周围地形。距离敌人超过2格时，敌人无法发现你，也不会攻击你；敌人进入2格以内必定发现你。攻击（无论命中与否）或受到伤害都会立刻解除伪装。脱离伪装后的首次攻击伤害提高40%。若同时拥有“暗影收割者”，敌人的发现距离缩短至1格。"
	Icon = "ui/perks/BP_Augmenteds/perk_580.png"
	IconDisabled = "ui/perks/BP_Augmenteds/perk_580_sw.png"
});

registerPerk({
	ID = "perk.bp_aug.body_fortress"
	Script = "scripts/skills/perks/perk_bp_aug_body_fortress"
	Name = "肉体堡垒"
	Tooltip = "强健的体魄会削弱穿透身体护甲的伤害。每点当前生命值使穿透护甲的生命伤害降低0.14%，最高减免20%（143点生命值时达到上限）。效果依据当前生命值而非最大生命值计算；受伤后减伤也会降低。示例：70生命值减伤10%，100为14%，120为17%，140为20%。与其他伤害减免以乘算方式叠加。"
	Icon = "ui/perks/BP_Augmenteds/perk_574.png"
	IconDisabled = "ui/perks/BP_Augmenteds/perk_574_sw.png"
	verifyPrerequisites = function( _player, _tooltip )
	{
		// Hard-gate: must own Brawny to pick this.
		// NOTE (v1.5.85): a brief v1.5.84 experiment moved this gate to
		// perk.colossus on the theory that two gated perks in one branch
		// caused the purchase bug. That theory was wrong — the real cause was
		// an unguarded _properties access in body_fortress.onUpdate (fixed in
		// the perk script). Gate restored to the original Brawny.
		if (_player.getSkills().hasSkill("perk.brawny")) return true;
		_tooltip.push({
			id = 3,
			type = "hint",
			icon = "ui/icons/icon_locked.png",
			text = "需要特技：[color=" + ::Const.UI.Color.NegativeValue + "]强健体魄[/color]"
		});
		return false;
	}
});

registerPerk({
	ID = "perk.bp_aug.tactician"
	Script = "scripts/skills/perks/perk_bp_aug_tactician"
	Name = "战术家"
	Tooltip = "有些人只是战斗，而有些人真正精于战斗。士气处于自信状态时，每闪避一次敌方攻击（近战或远程）获得3层；每被敌方攻击命中一次失去4层。每层使当前装备武器的最低和最高伤害各提高1%，最多提高40%。战斗结束时层数清零；士气低于自信时也会立即清零。"
	Icon = "ui/perks/BP_Augmenteds/perk_579.png"
	IconDisabled = "ui/perks/BP_Augmenteds/perk_579_sw.png"
});

registerPerk({
	ID = "perk.bp_aug.last_chance"
	Script = "scripts/skills/perks/perk_bp_aug_last_chance"
	Name = "最后机会"
	Tooltip = "处境越糟，你反而越冷静。当别人视野收窄、双手发抖时，你的双手却愈发稳健。\n\n"
		+ "当生命值低于" + green("45%") + "时，每比该阈值少1点生命值，就获得" + green("+1近战防御") + "和" + green("+1远程防御")
		+ "。加成上限为" + green("+20") + "，对于生命值较高的角色，上限为" + green("45%阈值的三分之二") + "，两者取较高者（例如100生命值的冠军最高可达" + green("+29") + "）。\n\n"
		+ "生命值低于" + green("20%") + "时，你还会免疫" + green("新受伤") + "的效果，以及通常由受伤引起的" + green("士气损失") + "。"
	Icon = "ui/perks/BP_Augmenteds/perk_577.png"
	IconDisabled = "ui/perks/BP_Augmenteds/perk_577_sw.png"
	verifyPrerequisites = function( _player, _tooltip )
	{
		// Hard-gate: must own Battle Forged. Pattern mirrors the
		// Body Fortress check, which uses perk.brawny.
		if (_player.getSkills().hasSkill("perk.battle_forged")) return true;
		_tooltip.push({
			id = 3,
			type = "hint",
			icon = "ui/icons/icon_locked.png",
			text = "需要特技：[color=" + ::Const.UI.Color.NegativeValue + "]锻造战甲[/color]"
		});
		return false;
	}
});

// -----------------------------------------------------------------------------------------
// 2. Inject each perk into the desired Reforged PerkGroup at the desired tier.
//    Format: "pg.rf_*" -> [ [tier_index_0_to_6, "perk.id"], ... ]
//
//    Timing note: by the time mod_reforged runs its AfterHooks bucket and calls
//    ::DynamicPerks.PerkGroups.add for each of its groups, DPF's VeryLate bucket has
//    already initialized PerkGroupIDs=[] on every perk in LookupMap - including ours,
//    because we registered in Normal (which runs before VeryLate).
// -----------------------------------------------------------------------------------------
if (::mods_getRegisteredMod("mod_reforged"))
{
	local groupToPerks = {
		"pg.rf_fast"        : [[3, "perk.bp_aug.quick"]]                   // tier 4 (stacks with Dynamic Duo, ~50/50 pick)
		"pg.rf_soldier"     : [[5, "perk.bp_aug.ahead_of_the_curve"]]      // tier 6
		"pg.rf_agile"       : [[6, "perk.bp_aug.poke_and_kite"]]           // tier 7 (stacks with Battle Flow, ~50/50 pick)
		"pg.rf_noble"       : [[6, "perk.bp_aug.doctrine_endurance"]]      // tier 7
		"pg.rf_bow"         : [[5, "perk.bp_aug.close_combat_archer"]]     // tier 6
		"pg.rf_knave"       : [[5, "perk.bp_aug.disguise_master"],       // tier 6 (one before The Shadow Reaper)
		                       [6, "perk.bp_aug.shadow_reaper"]]           // tier 7
		// v1.5.84: both perks back on tier 7 (row [6]). The earlier worry that
		// a shared row itself caused the bug was wrong — splitting them into
		// rows [3] and [6] in v1.5.83 did NOT fix it (bug still reproduced on
		// tier 4). The remaining hypothesis (user's) is that the bug came from
		// TWO gated perks in the SAME branch. That double-gate is now gone:
		// last_chance is gated on Battle Forged (Heavy Armor), body_fortress is
		// gated on Colossus (Tough branch). Two perks coexisting in one tier of
		// one branch is allowed by the tree structure.
		"pg.rf_heavy_armor" : [[6, "perk.bp_aug.body_fortress"],
		                       [6, "perk.bp_aug.last_chance"]]             // both tier 7; gates now in different branches
		"pg.rf_swift"       : [[3, "perk.bp_aug.tactician"]]               // tier 4 — alongside vanilla Offhand Training
	};

	local originalAdd = ::DynamicPerks.PerkGroups.add;
	::DynamicPerks.PerkGroups.add = function( _perkGroup )
	{
		if (_perkGroup.getID() in groupToPerks)
		{
			local tree = _perkGroup.m.Tree;
			foreach (pair in groupToPerks[_perkGroup.getID()])
			{
				tree[pair[0]].push(pair[1]);
			}
		}
		originalAdd(_perkGroup);
	}
}

::include("black_pyramid_local/aug_visibility");
::include("black_pyramid_local/aug_combat");


// =====================================================================================
// 4. Two-Weapon Fighter perk
//    - registers a new perk + a new PerkGroup `pg.bp_aug.two_weapon` (background-locked)
//    - hooks item_container.equip to allow 1H melee weapons into the offhand slot
//    - hooks actor.onAnySkillExecutedFully for the 15% / 100% follow-up attack
// =====================================================================================
registerPerk({
	ID = "perk.bp_aug.two_weapon_fighter"
	Script = "scripts/skills/perks/perk_bp_aug_two_weapon_fighter"
	Name = "双武器斗士"
	Tooltip = "让双手同样擅长战斗。主手已装备武器且副手空闲时，可在背包或物资箱中右键点击单手近战武器，将其装备到副手，其技能可与主手武器一同使用。"
		+ "\n\n双持两把近战武器时，每次近战攻击伤害" + green("+20%") + "（双手均适用）。"
		+ "\n\n用" + green("任意一只手") + "的武器进行基础攻击后，有" + green("20%") + "概率用" + green("另一只手") + "的武器追加一次基础攻击（右手攻击则左手追击，左手攻击则右手追击，与武器在哪只手无关）。消耗疲劳，不消耗行动点。"
		+ "\n\n" + green("注意：") + "双持时“双手握持”的加成不会生效，其加成由上述+20%伤害取代。"
		+ "\n\n副手不能装备盾牌、网、旗帜或手榴弹等非武器物品；远程主手武器不适用。追击仅由基础攻击触发，不会由斩首、还击等特殊技能触发。"
		+ "\n\n" + green("特质联动：")
		+ "\n - " + green("巨人") + "角色力气极大，双手武器在他手中视同单手：他可以在" + "每只手" + "各持一把双手近战武器（例如巨剑+战锤）。只要任意一只手持有双手武器，" + red("+20%") + "双持伤害便不再生效（双手武器的组合本身已经足够强大）。"
		+ "\n - " + green("矮小") + "角色身形过小，无法使用双手" + green("近战") + "武器（巨剑、长柄战锤、重型锤等），无论主手还是副手，即使拥有该特技也不行。双手" + green("远程") + "武器（弓、弩、重型投掷武器）则不受限制：拉弓或架弩并不需要魁梧的身躯。"
	Icon = "ui/perks/BP_Augmenteds/perk_566.png"
	IconDisabled = "ui/perks/BP_Augmenteds/perk_566_sw.png"
});

registerPerk({
	ID = "perk.bp_aug.florentine_stance"
	Script = "scripts/skills/perks/perk_bp_aug_florentine_stance"
	Name = "佛罗伦萨双刃架势"
	Tooltip = "精通双刃格斗。处于“双武器架势”时，额外获得相当于当前决心12%的近战防御（最高+15），并使副手追击概率提高5%（从20%提高至25%）。"
	Icon = "ui/perks/BP_Augmenteds/perk_567.png"
	IconDisabled = "ui/perks/BP_Augmenteds/perk_567_sw.png"
});

registerPerk({
	ID = "perk.hr.woe_of_iron"
	Script = "scripts/skills/perks/perk_hr_woe_of_iron"
	Name = "铁之苦难"
	Tooltip = "铁甲不是盾牌，而是靶子。每次近战命中都会造成额外护甲伤害，数值相当于目标当前护甲耐久的8%（护甲越厚、损坏越少，额外伤害越高）。对无护甲目标无效。"
	Icon = "ui/perks/BP_Augmenteds/perk_568.png"
	IconDisabled = "ui/perks/BP_Augmenteds/perk_568_sw.png"
});

// =====================================================================================
// 5. Martial Arts Master branch (pg.bp_aug.martial_arts_master)
//    Tier 3: perk.bp_aug.monk_training - gate, no lock
//    Tier 5: perk.bp_aug.ghost_step    - locked behind monk_training
//    Tier 6: perk.bp_aug.spiritual_armor - locked behind monk_training
//    Tier 7: perk.bp_aug.qi_energy     - locked behind monk_training, also grants
//                                         active skill Laying on Hands
//
//    Locks are enforced via verifyPrerequisites - returns false (and pushes
//    a tooltip line) when the actor doesn't already have monk_training.
//    Pattern lifted from Reforged perk_defs.nut (Swordmaster mutual locks).
// =====================================================================================

// Helper closure to avoid copy-pasting the same prerequisite check three times.
local function makeRequiresPerk( _requiredPerkID, _humanName )
{
	return function( _player, _tooltip ) {
		foreach (s in _player.getSkills().m.Skills)
		{
			if (!s.isGarbage() && s.getID() == _requiredPerkID) return true;
		}
		_tooltip.push({
			id = 3,
			type = "hint",
			icon = "ui/icons/icon_locked.png",
			text = "已锁定：需要先解锁特技“" + _humanName + "”"
		});
		return false;
	};
}

registerPerk({
	ID = "perk.bp_aug.monk_training"
	Script = "scripts/skills/perks/perk_bp_aug_monk_training"
	Name = "修道院训练"
	Tooltip = "\"我的肉身是圣殿，双拳便是支柱。\"\n\n"
		+ "多年抄写布满尘埃的典籍，让你的指节变得坚硬；无数小时的静默冥想，则教会你将精神力量凝聚于指尖。僧侣为何要挥舞会生锈的钢铁，或会腐朽的木头？你终于明白，人类真正需要的唯一武器就是自己的身体——这是上天赐予的完美器具。\n\n"
		+ "如今，当你将誓言的全部力量灌注于一拳，砸向趾高气扬的佣兵下巴，或是轰进兽人蛮子的肋骨时，那清脆的声响比任何教堂钟声都更悦耳。\n\n"
		+ "处于" + green("僧侣架势") + "时（身体护甲不高于" + green("20")
		+ "，头盔不高于" + green("30") + "，且" + green("双手均未装备武器") + "）：\n"
		+ " - 获得剩余体力" + green("7%") + "的近战防御加成；疲劳越高，加成越低。\n"
		+ " - 获得当前主动值" + green("6%") + "的远程防御加成。\n"
		+ " - 每次基础徒手攻击有" + green("45%") + "概率追加一次徒手攻击；拥有“气之能量”时提高至" + green("70%") + "。追加攻击的命中率降低"
		+ ::Const.UI.getColorized("-5%", ::Const.UI.Color.NegativeValue) + "。\n"
		+ " - 每次徒手追加攻击有" + green("15%") + "概率使目标眩晕。\n"
		+ " - 处于僧侣架势时，触及距离固定为基础值" + green("1") + "（不受体型微小的-1、体型巨大的+1及其他修正影响，最低始终为1）。\n"
		+ " - 每次徒手攻击命中（普通攻击或追加攻击均可），都会在基础值上额外获得" + green("+1触及距离") + "，最多叠加至"
		+ green("+5") + "（有效触及距离最高为6）。攻击未命中会清空加成。层数会保留到敌方回合结束，并在你下回合开始时或战斗结束时重置。\n\n"
		+ "此外，立下僧侣誓言后，你在未穿戴护甲战斗时不会受到" + green("赤身惩罚") + "：对受过训练的僧侣而言，裸露的肉身代表修行，而非弱点。"
	Icon = "ui/perks/BP_Augmenteds/perk_569.png"
	IconDisabled = "ui/perks/BP_Augmenteds/perk_569_sw.png"
});

registerPerk({
	ID = "perk.bp_aug.ghost_step"
	Script = "scripts/skills/perks/perk_bp_aug_ghost_step"
	Name = "幽灵步"
	Tooltip = "\"世间万物皆为幻象，战斗不过是影子的舞蹈。\" "
		+ "你的师父生前常把这句话挂在嘴边——直到某一天，他从上锁的牢房中永远消失。\n\n"
		+ "掌握幽灵步后，你如葬火升起的烟雾般穿行战场。敌人狂怒挥刀，砍中的却只有空气。当重甲骑士在泥泞中挣扎、在头盔里喘不过气时，你只需轻吸一口气，迈出一步，便毫不费力地出现在他的身后。\n\n"
		+ "处于" + green("僧侣架势") + "时：\n"
		+ " - " + green("转向") + "和" + green("步法") + "消耗" + green("0点疲劳") + "与" + green("2行动点") + "。\n"
		+ " - 获得当前主动值" + green("5%") + "的近战防御和远程防御加成。"
	Icon = "ui/perks/BP_Augmenteds/perk_570.png"
	IconDisabled = "ui/perks/BP_Augmenteds/perk_570_sw.png"
	verifyPrerequisites = makeRequiresPerk("perk.bp_aug.monk_training", "修道院训练")
});

registerPerk({
	ID = "perk.bp_aug.spiritual_armor"
	Script = "scripts/skills/perks/perk_bp_aug_spiritual_armor"
	Name = "灵性护甲"
	Tooltip = "\"坚定的精神，才是更好的盾牌。\"\n\n"
		+ "肉身不过是灵魂暂居的容器，但经年累月的苦修让它变得出奇坚韧。数十年的禁食与严苛苦行并非徒劳。年迈、半盲的院长曾因你在圣诗中犯下最细微的错误而鞭笞你多年；如今，敌人的匕首刺来，也不过像友人轻拍肩膀。你学会了让心智脱离受苦的肉体。刀刃划破皮肤时，你只会想起修道院没有暖炉的寒冬，然后明白：自己经历过更糟的事。\n\n"
		+ "周遭世界充满虚妄、垂死者的哀嚎与污秽身体的恶臭；而你的内心只有废弃牢房的寂静，以及晨祷的回声。当同伴看到血流成河的战场而惊慌失措时，你只是温顺地叹息，记得世间万物终将消逝。\n\n"
		+ "不死生物的凄厉尖叫、古老墓地里的幽魂、兽人的咆哮——没有任何事物能扰乱你的平静。你看着飞向自己头颅的战斧，神情淡然，就像整夜守夜时看待嗡嗡飞过的苍蝇。\n\n"
		+ "处于" + green("僧侣架势") + "时，每点当前决心可使受到的生命伤害降低" + green("0.4%")
		+ "，最高降低" + green("60%") + "（决心达到150时封顶）。此效果不会减少护甲伤害——守护你的是精神，而非衣甲。"
	Icon = "ui/perks/BP_Augmenteds/perk_571.png"
	IconDisabled = "ui/perks/BP_Augmenteds/perk_571_sw.png"
	verifyPrerequisites = makeRequiresPerk("perk.bp_aug.monk_training", "修道院训练")
});

registerPerk({
	ID = "perk.bp_aug.qi_energy"
	Script = "scripts/skills/perks/perk_bp_aug_qi_energy"
	Name = "气之能量"
	Tooltip = "你已领悟万物体内流动的能量奥秘。你的攻击不再只是血肉与血肉的碰撞——"
		+ "每一次动作都在释放你积蓄的精神之力，这股力量能径直穿透任何护甲。\n\n"
		+ "但这股力量如同风中的烛火：身体精力充沛时燃得最旺。越疲惫，你体内的火花就越黯淡。"
		+ "想要一击毙命，就必须保持冷静、体力充沛。愤怒与粗重的喘息，在战斗中可不是好伙伴。\n\n"
		+ "处于" + green("僧侣架势") + "时，每次近战命中都会额外造成" + green("无视护甲的生命伤害")
		+ "，数值为剩余体力的随机" + green("14–18%") + "（每次命中单独计算），最高" + green("+30点生命") + "。疲劳越高，加成越弱——"
		+ "气只会在平静而充沛的身体里自由流动。\n\n"
		+ "同时将“修道院训练”提供的徒手追击概率从45%提高至" + green("70%") + "。\n\n"
		+ "基础徒手攻击后，有" + green("10%") + "概率立即对" + green("随机相邻敌人") + "（原目标除外）追加第三次攻击。该追加攻击消耗疲劳但不消耗行动点，且命中率"
		+ ::Const.UI.getColorized("-10%", ::Const.UI.Color.NegativeValue) + "。\n\n"
		+ "每次徒手攻击（包括追击）额外消耗" + green("+3") + "点疲劳。\n\n"
		+ "同时获得主动技能" + green("覆手疗愈") + "（每回合一次），可治疗盟友并解除中毒、流血和魅惑效果。"
	Icon = "ui/perks/BP_Augmenteds/perk_572.png"
	IconDisabled = "ui/perks/BP_Augmenteds/perk_572_sw.png"
	verifyPrerequisites = makeRequiresPerk("perk.bp_aug.monk_training", "修道院训练")
});

// Mark the perk's PerkGroupIDs so DPF doesn't crash later when adding the group.
// DPF's VeryLate bucket initializes PerkGroupIDs=[] on every perk in LookupMap
// that exists at that moment. Our perk is registered in the Normal bucket, so DPF
// will see it. But just in case the registration order shifts, we set it ourselves.
foreach (id in [
	"perk.bp_aug.two_weapon_fighter",
	"perk.bp_aug.florentine_stance",
	"perk.hr.woe_of_iron",
	"perk.bp_aug.monk_training",
	"perk.bp_aug.ghost_step",
	"perk.bp_aug.spiritual_armor",
	"perk.bp_aug.qi_energy"
])
{
	local def = ::Const.Perks.findById(id);
	if (def != null && !("PerkGroupIDs" in def))
	{
		def.PerkGroupIDs <- [];
	}
}
