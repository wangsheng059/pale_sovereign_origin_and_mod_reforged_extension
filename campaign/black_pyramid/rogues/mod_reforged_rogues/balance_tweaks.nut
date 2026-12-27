// =============================================================================
//  БАЛАНС СПАВНА — старые локации проходимее, бродячие отряды НЕ тронуты.
//  Работаем точечно по юнитам/стоимости, а НЕ через глобальный WorldScalingMax
//  (он множит и бродячих тоже). Легко править/убрать — всё в одном файле.
// =============================================================================
// 0) Отдельный потолок масштаба для ЛОКАЦИЙ (лагеря/логова). Бродячие/контракты
//    по-прежнему тянут глобальный WorldScalingMax из твоего _config.nut, а лагеря
//    режутся отдельно по LocationScalingMax. Переопредели его в _config.nut при желании.
if ("Hardened" in ::getroottable() && "Global" in ::Hardened && !("LocationScalingMax" in ::Hardened.Global))
	::Hardened.Global.LocationScalingMax <- 2.0;

if ("Spawns" in ::Reforged && "UnitBlocks" in ::Reforged.Spawns)
{
	// 1) МУМИИ (= троуп Vampire, BP подменил его скрипт на мумию) — не больше 3 в бою.
	//    Вешаем HardMax=3 на обычную мумию в вампирских блоках. Лорды уже кепнуты (1/2).
	foreach (blockID in ["UnitBlock.RF.Vampire", "UnitBlock.RF.VampireOnly"])
	{
		if (!(blockID in ::Reforged.Spawns.UnitBlocks)) continue;
		local blk = ::Reforged.Spawns.UnitBlocks[blockID];
		if (!("DynamicDefs" in blk) || !("Units" in blk.DynamicDefs)) continue;
		foreach (u in blk.DynamicDefs.Units)
			if (("BaseID" in u) && u.BaseID == "Unit.RF.Vampire" && !("HardMax" in u))
				u.HardMax <- 3;
	}

	// 2) Мумия — сильный юнит, а стоила всего 50 (как 3 скелета SkeletonLight по 16).
	//    Поднимаем, чтобы лагеря/отряды покупали их меньше (и больше тратили на 3 мумии).
	if ("Vampire" in ::Const.World.Spawn.Troops)
	{
		::Const.World.Spawn.Troops.Vampire.Cost = 80;      // было 50
		::Const.World.Spawn.Troops.Vampire.Strength = 80;  // было 50
	}

	::logInfo("[Reforged Rogues] balance: mummies capped HardMax=3, cost 50->80.");
}
