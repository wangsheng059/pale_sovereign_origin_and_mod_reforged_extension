// =============================================================================
//  ЧЁРНЫЕ/ОБЫЧНЫЕ СКЕЛЕТЫ — новые undead-роли, подселяются к нежити.
//  Регистрация через ::Reforged.Entities.addEntity (как и остальные роли),
//  faction = Undead, статы пока ЗАГЛУШКА (точные — следующим заходом).
//  Юниты кладутся в существующие скелетные блоки Reforged.
// =============================================================================
if ("Entities" in ::Reforged && "Spawns" in ::Reforged && "Units" in ::Reforged.Spawns
    && "UnitBlocks" in ::Reforged.Spawns && ("UnitBlock.RF.SkeletonFrontline" in ::Reforged.Spawns.UnitBlocks))
{
	local liveMaxEntityID = function()
	{
		local mx = 0;
		foreach (k, v in ::Const.EntityType) if (typeof v == "integer" && v > mx) mx = v;
		return mx;
	};

	// Заглушка статов (сущности пока используют статы SkeletonLight через onInit;
	// этот блок нужен формально для регистрации, точные статы навесим позже).
	local st = function(_hp, _str)
	{
		return { XP = 100, ActionPoints = 9, Hitpoints = _hp, Bravery = 100, Stamina = 120,
		         MeleeSkill = 65, RangedSkill = 60, MeleeDefense = 5, RangedDefense = 5,
		         Initiative = 100, Morale = 0 };
	};

	local addSkel = function(_key, _script, _name, _plural, _icon, _row, _str, _actorDef)
	{
		::Reforged.Entities.addEntity(
			_key, _name, _plural, _icon, ::Const.FactionType.Undead,
			{ Variant = 0, Strength = _str, Cost = _str, Row = _row,
			  Script = "scripts/entity/tactical/enemies/" + _script, NameList = ::Const.Strings.AncientDeadNames, TitleList = null },
			_actorDef, liveMaxEntityID() + 1
		);
	};

	// key                      name            plural               orientation icon                     row str  stats
	addSkel("RR_SkeletonChief", "rr_skeleton_chief",       "骷髅首领",   "骷髅首领",   "rf_skeleton_heavy_orientation",        0, 120, st(90, 120));
	addSkel("RR_SkeletonWarrior", "rr_skeleton_warrior",     "骷髅战士",    "骷髅战士",   "rf_skeleton_medium_elite_orientation", 0, 75, st(55, 75));
	addSkel("RR_SkeletonSkullWarrior", "rr_skeleton_skullwarrior","骷髅战士",    "骷髅战士",    "rf_skeleton_medium_elite_orientation", 0, 75, st(55, 75));
	addSkel("RR_SkeletonArcher", "rr_skeleton_archer",      "骷髅弓箭手",  "骷髅弓箭手", "rf_skeleton_decanus_orientation",      1, 60, st(50, 60));
	addSkel("RR_SkeletonBerserker", "rr_skeleton_berserker",   "骷髅狂战士", "骷髅狂战士","rf_skeleton_decanus_orientation",      1, 65, st(50, 65));
	addSkel("RR_SkeletonAsh", "rr_skeleton_ash",         "灰烬",          "灰烬",           "rf_skeleton_centurion_orientation",    1, 85, st(55, 85));
	addSkel("RR_SkeletonAncient", "rr_skeleton_ancient", "衰朽骷髅", "衰朽骷髅", "rf_skeleton_medium_elite_orientation", 0, 30, st(90, 30));
	addSkel("RR_SkeletonExecutioner", "rr_skeleton_executioner", "骷髅刽子手", "骷髅刽子手", "rf_skeleton_medium_elite_orientation", 0, 45, st(100, 45));

	// Units (с явным Cost — чтобы не упал цикл регистрации Reforged)
	local mkUnit = function(_uid, _troop, _cost)
	{
		::Reforged.Spawns.Units[_uid] <- { ID = _uid, Troop = _troop, Figure = "figure_skeleton_01", Cost = _cost };
		if ("RRUnitDefs" in ::ReforgedRogues) ::ReforgedRogues.RRUnitDefs.push(clone ::Reforged.Spawns.Units[_uid]);
	};
	mkUnit("Unit.RR.SkeletonChief",       "RR_SkeletonChief",       120);
	mkUnit("Unit.RR.SkeletonWarrior",     "RR_SkeletonWarrior",     75);
	mkUnit("Unit.RR.SkeletonSkullWarrior","RR_SkeletonSkullWarrior",75);
	mkUnit("Unit.RR.SkeletonArcher",      "RR_SkeletonArcher",      60);
	mkUnit("Unit.RR.SkeletonBerserker",   "RR_SkeletonBerserker",   65);
	mkUnit("Unit.RR.SkeletonAsh",         "RR_SkeletonAsh",         85);
	mkUnit("Unit.RR.SkeletonAncient",     "RR_SkeletonAncient",     30);
	mkUnit("Unit.RR.SkeletonExecutioner","RR_SkeletonExecutioner",45);

	// Подселение в существующие скелетные блоки нежити.
	// ──────────────────────────────────────────────────────────────────────
	//  Чёрные скелеты — ОТДЕЛЬНАЯ гейтнутая группа по бандитскому принципу:
	//  свой блок с взвешенными юнитами (StartingResourceMin + HardMax) подмешивается
	//  в undead-партии с RatioMax/ExclusionChance. Undead-партии имеют разную вложенность
	//  (плоские UnitBlocks / под-партии Parties / Variants), поэтому рекурсивно находим
	//  все массивы UnitBlocks на любой глубине.
	// ──────────────────────────────────────────────────────────────────────
	::Reforged.Spawns.UnitBlocks["UnitBlock.RR.CharredSkeletonsFront"] <- {
		ID = "UnitBlock.RR.CharredSkeletonsFront",
		DynamicDefs = {
			Units = ::MSU.Class.WeightedContainer([
				[3, { BaseID = "Unit.RR.SkeletonAncient",      StartingResourceMin = 120 }],
				[2, { BaseID = "Unit.RR.SkeletonWarrior",      StartingResourceMin = 250, HardMax = 3 }],
				[2, { BaseID = "Unit.RR.SkeletonSkullWarrior", StartingResourceMin = 250, HardMax = 2 }],
				[1, { BaseID = "Unit.RR.SkeletonChief",        StartingResourceMin = 350, HardMax = 1 }],
				[2, { BaseID = "Unit.RR.SkeletonExecutioner", StartingResourceMin = 250, HardMax = 2 }],
			])
		}
	};
	::Reforged.Spawns.UnitBlocks["UnitBlock.RR.CharredSkeletonsBack"] <- {
		ID = "UnitBlock.RR.CharredSkeletonsBack",
		DynamicDefs = {
			Units = ::MSU.Class.WeightedContainer([
				[2, { BaseID = "Unit.RR.SkeletonArcher",    StartingResourceMin = 250, HardMax = 2 }],
				[2, { BaseID = "Unit.RR.SkeletonBerserker", StartingResourceMin = 250, HardMax = 2 }],
				[1, { BaseID = "Unit.RR.SkeletonAsh",       StartingResourceMin = 350, HardMax = 1 }],
			])
		}
	};

	local frontRef = { BaseID = "UnitBlock.RR.CharredSkeletonsFront", RatioMax = 0.22, StartingResourceMin = 250, ExclusionChance = 40 };
	local backRef  = { BaseID = "UnitBlock.RR.CharredSkeletonsBack",  RatioMax = 0.12, StartingResourceMin = 300, ExclusionChance = 55 };

	local injected = 0;
	local injectArr = function(_arr) {
		foreach (b in _arr) if (("BaseID" in b) && b.BaseID == "UnitBlock.RR.CharredSkeletonsFront") return false;
		_arr.push(clone frontRef);
		_arr.push(clone backRef);
		return true;
	};

	// Варианты партии хранятся в MSU.Class.WeightedContainer; .toArray() отдаёт сами
	// объекты (определения вариантов). Для подстраховки — поддержка и обычного массива.
	local getVariants = function(_wc) {
		if (typeof _wc == "array") return _wc;
		try { return _wc.toArray(); } catch (_e) { return []; }
	};

	local walk = null;
	walk = function(_node, _depth) {
		if (_depth > 8 || typeof _node != "table") return;
		if ("DynamicDefs" in _node && typeof _node.DynamicDefs == "table") {
			local dd = _node.DynamicDefs;
			if ("UnitBlocks" in dd && typeof dd.UnitBlocks == "array") { if (injectArr(dd.UnitBlocks)) injected = injected + 1; }
			if ("Parties" in dd && typeof dd.Parties == "array") foreach (sp in dd.Parties) walk(sp, _depth + 1);
		}
		if ("Variants" in _node) foreach (v in getVariants(_node.Variants)) walk(v, _depth + 1);
	};

	foreach (pid in ["UndeadArmy", "Vampires", "VampiresAndSkeletons", "UndeadScourge", "SubPartyPrae", "SubPartyPraeHonor"])
		if (pid in ::Reforged.Spawns.Parties) walk(::Reforged.Spawns.Parties[pid], 0);

	::logInfo("[Reforged Rogues] charred skeletons injected as gated block into " + injected + " undead unit-block arrays.");

	::logInfo("[Reforged Rogues] 6 skeleton roles registered + injected into undead blocks.");
}
